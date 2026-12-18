import { PhyloNode, SequenceRecord, TreeResult } from "./models";
import { leafCount } from "./phylogeny";
import { HMMERReport, HMMERDomainHit, hmmerDisplayAccession } from "./hmmer";
import {
  InterProWorkspaceReport,
  InterProDomainHit,
  PublicationDomainPalette,
  domainColorHex,
  autoCurateInterProDomains,
  suggestedDomainShortLabel,
  interProDisplayName
} from "./interpro";
import { GFF3ParseResult, GeneStructureRecord, matchGFF3Record, candidateLookupKeys } from "./gff3";

export type DomainFigureSource = "auto_merged" | "hmmer_only" | "interpro_only";
export type BranchStyle = "rectangular" | "phylogram" | "cladogram";

export interface GeneFamilyFigureConfig {
  showTreePanel: boolean;
  showDomainPanel: boolean;
  showGeneStructurePanel: boolean;
  treeBranchStyle: BranchStyle;
  showBootstrap: boolean;
  minSupportPercent: number;
  alignTipLabels: boolean;
  domainSource: DomainFigureSource;
  palette: PublicationDomainPalette;
  domainShape: "rounded_box" | "capsule" | "sharp_journal";
  rowHeight: number;
  treeWidth: number;
  domainWidth: number;
  structureWidth: number;
  fontSize: number;
  cdsColorHex: string;
  utrColorHex: string;
  intronColorHex: string;
  showPanelLetters: boolean;
  title: string;
}

export interface GeneFamilyDomainBox {
  id: string;
  label: string;
  accession: string;
  start: number;
  end: number;
  colorHex: string;
  source: string;
}

export interface GeneFamilyFigureRow {
  rowIndex: number;
  leafName: string;
  yCenter: number;
  tipX: number;
  proteinLength: number;
  domains: GeneFamilyDomainBox[];
  geneStructure?: GeneStructureRecord;
}

interface PositionedNode {
  id: string;
  name: string;
  isLeaf: boolean;
  branchLength?: number;
  support?: number;
  x: number;
  y: number;
  parentID?: string;
}

interface TreeEdge {
  from: { x: number; y: number };
  to: { x: number; y: number };
}

export interface GeneFamilyFigureLayout {
  canvasWidth: number;
  canvasHeight: number;
  titleY: number;
  panelHeaderY: number;
  topMargin: number;
  treeX: number;
  treePlotWidth: number;
  labelX: number;
  labelColumnWidth: number;
  domainX: number;
  domainPlotWidth: number;
  structureX: number;
  structurePlotWidth: number;
  showTree: boolean;
  showDomain: boolean;
  showStructure: boolean;
  treeNodes: PositionedNode[];
  treeEdges: TreeEdge[];
  treeScaleBarValue: number;
  treeScaleBarLength: number;
  rows: GeneFamilyFigureRow[];
  maxProteinLength: number;
  maxGeneLength: number;
  domainLegendItems: Array<{ label: string; colorHex: string }>;
  rulerY: number;
  legendY: number;
  config: GeneFamilyFigureConfig;
}

export function defaultGeneFamilyFigureConfig(): GeneFamilyFigureConfig {
  return {
    showTreePanel: true,
    showDomainPanel: true,
    showGeneStructurePanel: true,
    treeBranchStyle: "phylogram",
    showBootstrap: true,
    minSupportPercent: 50.0,
    alignTipLabels: true,
    domainSource: "auto_merged",
    palette: "okabe_ito",
    domainShape: "rounded_box",
    rowHeight: 22.0,
    treeWidth: 260.0,
    domainWidth: 270.0,
    structureWidth: 270.0,
    fontSize: 10.0,
    cdsColorHex: "#0072B2",
    utrColorHex: "#999999",
    intronColorHex: "#444444",
    showPanelLetters: true,
    title: ""
  };
}

function lookupKeys(name: string): string[] {
  return candidateLookupKeys(name);
}

function firstMatch<T>(keys: string[], dict: Record<string, T>): T | undefined {
  for (const k of keys) {
    if (dict[k] != null) return dict[k];
  }
  return undefined;
}

function buildHMMERDomainLookup(report: HMMERReport | undefined, palette: PublicationDomainPalette): Record<string, GeneFamilyDomainBox[]> {
  const out: Record<string, GeneFamilyDomainBox[]> = {};
  if (!report) return out;
  const grouped = new Map<string, HMMERDomainHit[]>();
  for (const hit of report.hits) {
    const list = grouped.get(hit.sequenceName) ?? [];
    list.push(hit);
    grouped.set(hit.sequenceName, list);
  }
  for (const [seqName, hits] of grouped) {
    const boxes = hits
      .slice()
      .sort((a, b) => a.envFrom - b.envFrom)
      .map((h) => ({
        id: h.id,
        label: h.hmmName,
        accession: hmmerDisplayAccession(h),
        start: h.envFrom,
        end: h.envTo,
        colorHex: domainColorHex(h.hmmName, palette),
        source: "HMMER"
      }));
    for (const k of lookupKeys(seqName)) out[k] = boxes;
  }
  return out;
}

function buildInterProDomainLookup(report: InterProWorkspaceReport | undefined, palette: PublicationDomainPalette): Record<string, GeneFamilyDomainBox[]> {
  const out: Record<string, GeneFamilyDomainBox[]> = {};
  if (!report) return out;
  for (const analysis of report.analyses) {
    const curatedIDs = autoCurateInterProDomains(analysis);
    const boxes = analysis.hits
      .filter((h) => curatedIDs.has(h.id))
      .sort((a, b) => a.start - b.start)
      .map((h) => {
        const short = suggestedDomainShortLabel(h);
        return {
          id: h.id,
          label: short,
          accession: h.interProAccession ?? h.signatureAccession,
          start: h.start,
          end: h.end,
          colorHex: domainColorHex(short, palette),
          source: h.library
        };
      });
    for (const k of lookupKeys(analysis.sequenceName)) out[k] = boxes;
  }
  return out;
}

function mergeDomainBoxes(primary: GeneFamilyDomainBox[], secondary: GeneFamilyDomainBox[]): GeneFamilyDomainBox[] {
  const result = primary.slice();
  for (const cand of secondary) {
    const overlaps = result.some((ex) => {
      const ov = Math.min(cand.end, ex.end) - Math.max(cand.start, ex.start) + 1;
      if (ov <= 0) return false;
      const minLen = Math.max(1, Math.min(cand.end - cand.start + 1, ex.end - ex.start + 1));
      return ov / minLen >= 0.4;
    });
    if (!overlaps) result.push(cand);
  }
  return result.sort((a, b) => a.start - b.start);
}

function niceStep(raw: number): number {
  if (raw <= 0) return 0.1;
  const exp = Math.floor(Math.log10(raw));
  const base = Math.pow(10, exp);
  const frac = raw / base;
  if (frac <= 1.0) return 1.0 * base;
  if (frac <= 2.0) return 2.0 * base;
  if (frac <= 5.0) return 5.0 * base;
  return 10.0 * base;
}

function collectLeafNodes(root: PhyloNode): PhyloNode[] {
  if (root.children.length === 0) return [root];
  return root.children.flatMap(collectLeafNodes);
}

export function computeGeneFamilyLayout(
  tree: TreeResult,
  hmmerReport: HMMERReport | undefined,
  interProReport: InterProWorkspaceReport | undefined,
  gff3Result: GFF3ParseResult | undefined,
  sequences: SequenceRecord[],
  config: GeneFamilyFigureConfig = defaultGeneFamilyFigureConfig()
): GeneFamilyFigureLayout {
  const leafNodes = collectLeafNodes(tree.root);
  const leafCountVal = Math.max(1, leafNodes.length);
  const rowH = Math.max(14.0, config.rowHeight);
  const fontSz = Math.max(7.5, config.fontSize);
  const hasTitle = config.title.trim().length > 0;
  const titleY = hasTitle ? 26 : 0;
  const panelHeaderY = hasTitle ? 50 : 28;
  const topMargin = panelHeaderY + 22;

  const seqLenByKey: Record<string, number> = {};
  for (const s of sequences) {
    const len = Math.max(1, s.rawSequence.replace(/-/g, "").length);
    for (const k of lookupKeys(s.name)) seqLenByKey[k] = Math.max(seqLenByKey[k] ?? 0, len);
  }
  if (hmmerReport) {
    for (const hit of hmmerReport.hits) {
      for (const k of lookupKeys(hit.sequenceName)) seqLenByKey[k] = Math.max(seqLenByKey[k] ?? 0, hit.sequenceLength);
    }
  }

  const hmmerByKey = buildHMMERDomainLookup(hmmerReport, config.palette);
  const interProByKey = buildInterProDomainLookup(interProReport, config.palette);

  // Aligned rectangular tree geometry
  const treeX = 28;
  const treeWidth = Math.max(140.0, config.treeWidth);
  const depths = new Map<string, number>();
  let maxDepth = 0.0;
  const heightToLeaf = (node: PhyloNode): number => {
    if (node.children.length === 0) return 0;
    return 1 + Math.max(...node.children.map(heightToLeaf));
  };
  const maxTopo = Math.max(1, heightToLeaf(tree.root));
  const walkDepth = (node: PhyloNode, d: number) => {
    depths.set(node.id, d);
    maxDepth = Math.max(maxDepth, d);
    for (const c of node.children) {
      const step = config.treeBranchStyle === "phylogram" ? Math.max(0.0, c.branchLength ?? 0.01) : 1.0;
      walkDepth(c, d + step);
    }
  };
  walkDepth(tree.root, 0.0);
  maxDepth = Math.max(maxDepth, 1e-6);

  const yCoords = new Map<string, number>();
  let leafIdx = 0;
  const assignY = (node: PhyloNode): number => {
    if (node.children.length === 0) {
      const y = topMargin + leafIdx * rowH;
      leafIdx += 1;
      yCoords.set(node.id, y);
      return y;
    }
    const ys = node.children.map(assignY);
    const mid = (ys[0] + ys[ys.length - 1]) / 2.0;
    yCoords.set(node.id, mid);
    return mid;
  };
  assignY(tree.root);

  const treeNodes: PositionedNode[] = [];
  const treeEdges: TreeEdge[] = [];
  const build = (node: PhyloNode, parentID?: string) => {
    const x = treeX + ((depths.get(node.id) ?? 0.0) / maxDepth) * treeWidth;
    const y = yCoords.get(node.id) ?? topMargin;
    treeNodes.push({ id: node.id, name: node.name, isLeaf: node.children.length === 0, branchLength: node.branchLength, support: node.support, x, y, parentID });
    for (const c of node.children) {
      const cx = treeX + ((depths.get(c.id) ?? 0.0) / maxDepth) * treeWidth;
      const cy = yCoords.get(c.id) ?? y;
      treeEdges.push({ from: { x, y }, to: { x, y: cy } });
      treeEdges.push({ from: { x, y: cy }, to: { x: cx, y: cy } });
      build(c, node.id);
    }
  };
  build(tree.root);

  const maxLabelChars = leafNodes.reduce((m, l) => Math.max(m, l.name.length), 0);
  const labelColW = Math.max(110.0, Math.min(260.0, maxLabelChars * fontSz * 0.62 + 18.0));

  const showTree = config.showTreePanel;
  const showDomain = config.showDomainPanel;
  const showStructure = config.showGeneStructurePanel;

  const marginLeft = 28;
  const panelGap = 24;
  let cursorX = marginLeft;
  const treePlotW = showTree ? Math.max(140.0, config.treeWidth) : 0;
  if (showTree) cursorX += treePlotW + 10;
  const labelX = cursorX;
  cursorX += labelColW + panelGap;
  const domainX = cursorX;
  const domainPlotW = showDomain ? Math.max(160.0, config.domainWidth) : 0;
  if (showDomain) cursorX += domainPlotW + panelGap;
  const structureX = cursorX;
  const structurePlotW = showStructure ? Math.max(160.0, config.structureWidth) : 0;
  if (showStructure) cursorX += structurePlotW + 28;
  else cursorX += 20;

  const rows: GeneFamilyFigureRow[] = [];
  let maxProtLen = 100;
  let maxGeneLen = 1000;
  const legendOrder: string[] = [];
  const legendColors: Record<string, string> = {};

  leafNodes.forEach((leaf, idx) => {
    const keys = lookupKeys(leaf.name);
    let domains: GeneFamilyDomainBox[] = [];
    if (config.domainSource === "hmmer_only") {
      domains = firstMatch(keys, hmmerByKey) ?? [];
    } else if (config.domainSource === "interpro_only") {
      domains = firstMatch(keys, interProByKey) ?? [];
    } else {
      const h = firstMatch(keys, hmmerByKey) ?? [];
      const ip = firstMatch(keys, interProByKey) ?? [];
      domains = mergeDomainBoxes(h, ip);
    }

    for (const d of domains) {
      if (!legendColors[d.label]) {
        legendOrder.push(d.label);
        legendColors[d.label] = d.colorHex;
      }
    }

    const gffRec = gff3Result ? matchGFF3Record(leaf.name, gff3Result) : undefined;
    const domMaxEnd = domains.reduce((m, d) => Math.max(m, d.end), 0);
    const protLen = Math.max(firstMatch(keys, seqLenByKey) ?? 0, domMaxEnd, 1);
    if (gffRec) maxGeneLen = Math.max(maxGeneLen, gffRec.geneLength);
    if (protLen > 1) maxProtLen = Math.max(maxProtLen, protLen);

    rows.push({
      rowIndex: idx,
      leafName: leaf.name,
      yCenter: yCoords.get(leaf.id) ?? topMargin + idx * rowH,
      tipX: treeX + ((depths.get(leaf.id) ?? 0.0) / maxDepth) * treeWidth,
      proteinLength: protLen,
      domains,
      geneStructure: gffRec
    });
  });

  const bottomDataY = topMargin + Math.max(0, leafCountVal - 1) * rowH + rowH * 0.65;
  const rulerY = bottomDataY + 14;
  const legendY = rulerY + 34;
  const legendItems = legendOrder.map((label) => ({ label, colorHex: legendColors[label] ?? "#0072B2" }));
  const legendRows = Math.max(1, Math.ceil(Math.max(1, legendItems.length + (showStructure ? 3 : 0)) / 5.0));
  const totalHeight = legendY + legendRows * 20 + 26;
  const totalWidth = Math.max(480.0, cursorX);
  const scaleVal = niceStep(maxDepth / 4.0);

  return {
    canvasWidth: totalWidth,
    canvasHeight: totalHeight,
    titleY,
    panelHeaderY,
    topMargin,
    treeX,
    treePlotWidth: treePlotW,
    labelX,
    labelColumnWidth: labelColW,
    domainX,
    domainPlotWidth: domainPlotW,
    structureX,
    structurePlotWidth: structurePlotW,
    showTree,
    showDomain,
    showStructure,
    treeNodes,
    treeEdges,
    treeScaleBarValue: scaleVal,
    treeScaleBarLength: (scaleVal / maxDepth) * treeWidth,
    rows,
    maxProteinLength: maxProtLen,
    maxGeneLength: maxGeneLen,
    domainLegendItems: legendItems,
    rulerY,
    legendY,
    config
  };
}

function esc(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function isLightHex(hex: string): boolean {
  const cleaned = hex.replace("#", "");
  if (cleaned.length !== 6) return false;
  const val = Number.parseInt(cleaned, 16);
  if (Number.isNaN(val)) return false;
  const r = ((val >> 16) & 0xff) / 255.0;
  const g = ((val >> 8) & 0xff) / 255.0;
  const b = (val & 0xff) / 255.0;
  return 0.299 * r + 0.587 * g + 0.114 * b > 0.62;
}

function renderAxisSVG(x: number, y: number, width: number, maxValue: number, unit: string): string {
  const fmt = (v: number) => v.toFixed(2);
  let out = `\n<line x1="${fmt(x)}" y1="${fmt(y)}" x2="${fmt(x + width)}" y2="${fmt(y)}" stroke="#6B7280" stroke-width="1"/>`;
  const step = Math.max(1, Math.round(niceStep(maxValue / 4.0)));
  for (let v = 0; v <= maxValue; v += step) {
    const tx = x + (v / Math.max(1, maxValue)) * width;
    let lbl: string;
    if (unit === "bp" && maxValue >= 4000) lbl = v === 0 ? "0" : `${(v / 1000).toFixed(1)} kb`;
    else lbl = v === 0 ? "0" : `${v}`;
    out += `\n<line x1="${fmt(tx)}" y1="${fmt(y)}" x2="${fmt(tx)}" y2="${fmt(y + 4)}" stroke="#6B7280" stroke-width="1"/>`;
    out += `\n<text x="${fmt(tx)}" y="${fmt(y + 14)}" text-anchor="middle" class="axis">${lbl}</text>`;
  }
  out += `\n<text x="${fmt(x + width + 4)}" y="${fmt(y + 4)}" class="axis">${unit}</text>`;
  return out;
}

export function renderGeneFamilyFigure(
  tree: TreeResult,
  hmmerReport: HMMERReport | undefined,
  interProReport: InterProWorkspaceReport | undefined,
  gff3Result: GFF3ParseResult | undefined,
  sequences: SequenceRecord[],
  config: GeneFamilyFigureConfig = defaultGeneFamilyFigureConfig()
): string {
  const layout = computeGeneFamilyLayout(tree, hmmerReport, interProReport, gff3Result, sequences, config);
  const cfg = layout.config;
  const w = layout.canvasWidth;
  const h = layout.canvasHeight;
  const fontSz = cfg.fontSize;
  const fmt = (v: number) => v.toFixed(2);

  let svg = [
    '<?xml version="1.0" encoding="UTF-8"?>',
    `<svg xmlns="http://www.w3.org/2000/svg" width="${fmt(w)}" height="${fmt(h)}" viewBox="0 0 ${fmt(w)} ${fmt(h)}">`,
    '<rect width="100%" height="100%" fill="#FFFFFF"/>',
    "<style>",
    `  .title { font-family: Helvetica, Arial, sans-serif; font-size: 13px; font-weight: 700; fill: #111827; }`,
    `  .panel-title { font-family: Helvetica, Arial, sans-serif; font-size: 11px; font-weight: 700; fill: #111827; }`,
    `  .taxon { font-family: Helvetica, Arial, sans-serif; font-size: ${fmt(fontSz)}px; fill: #1F2937; }`,
    `  .support { font-family: Helvetica, Arial, sans-serif; font-size: ${fmt(Math.max(7.0, fontSz - 2.2))}px; fill: #4B5563; }`,
    `  .axis { font-family: Helvetica, Arial, sans-serif; font-size: 8.5px; fill: #4B5563; }`,
    `  .legend { font-family: Helvetica, Arial, sans-serif; font-size: 9px; fill: #1F2937; }`,
    `  .dom-label { font-family: Helvetica, Arial, sans-serif; font-size: 8px; font-weight: 600; }`,
    "</style>"
  ].join("\n");

  if (cfg.title.trim().length > 0) {
    svg += `\n<text x="28" y="${fmt(layout.titleY)}" class="title">${esc(cfg.title)}</text>`;
  }

  let letterIdx = 0;
  const letters = ["A", "B", "C"];
  const nextLetter = (): string => {
    const l = letterIdx < letters.length ? letters[letterIdx] : "";
    letterIdx += 1;
    return cfg.showPanelLetters ? `${l}  ` : "";
  };

  if (layout.showTree) svg += `\n<text x="${fmt(layout.treeX)}" y="${fmt(layout.panelHeaderY)}" class="panel-title">${esc(nextLetter() + "Phylogenetic Tree")}</text>`;
  if (layout.showDomain) svg += `\n<text x="${fmt(layout.domainX)}" y="${fmt(layout.panelHeaderY)}" class="panel-title">${esc(nextLetter() + "Conserved Domains (aa)")}</text>`;
  if (layout.showStructure) svg += `\n<text x="${fmt(layout.structureX)}" y="${fmt(layout.panelHeaderY)}" class="panel-title">${esc(nextLetter() + "Gene Structure (5' → 3')")}</text>`;

  if (layout.showTree) {
    for (const e of layout.treeEdges) {
      svg += `\n<line x1="${fmt(e.from.x)}" y1="${fmt(e.from.y)}" x2="${fmt(e.to.x)}" y2="${fmt(e.to.y)}" stroke="#1F2937" stroke-width="1.25" stroke-linecap="round"/>`;
    }
    if (cfg.showBootstrap) {
      for (const n of layout.treeNodes) {
        if (n.isLeaf || n.support == null) continue;
        const pct = n.support <= 1.0 && n.support >= 0.0 ? n.support * 100.0 : n.support;
        if (pct < cfg.minSupportPercent) continue;
        svg += `\n<text x="${fmt(n.x - 4)}" y="${fmt(n.y - 3)}" text-anchor="end" class="support">${Math.round(pct)}</text>`;
      }
    }
    if (cfg.alignTipLabels && cfg.treeBranchStyle === "phylogram") {
      const guideEnd = layout.labelX - 5;
      for (const row of layout.rows) {
        if (guideEnd > row.tipX + 4) {
          svg += `\n<line x1="${fmt(row.tipX + 2)}" y1="${fmt(row.yCenter)}" x2="${fmt(guideEnd)}" y2="${fmt(row.yCenter)}" stroke="#D1D5DB" stroke-width="0.75" stroke-dasharray="2,2"/>`;
        }
      }
    }
  }

  for (const row of layout.rows) {
    svg += `\n<text x="${fmt(layout.labelX)}" y="${fmt(row.yCenter + fontSz * 0.35)}" class="taxon">${esc(row.leafName)}</text>`;
  }

  if (layout.showDomain) {
    const maxAA = Math.max(1, layout.maxProteinLength);
    const boxH = Math.min(13.0, cfg.rowHeight * 0.58);
    const cornerR = cfg.domainShape === "sharp_journal" ? 0.5 : cfg.domainShape === "capsule" ? boxH / 2.0 : 3.0;
    for (const row of layout.rows) {
      const backboneW = Math.max(2.0, (row.proteinLength / maxAA) * layout.domainPlotWidth);
      svg += `\n<line x1="${fmt(layout.domainX)}" y1="${fmt(row.yCenter)}" x2="${fmt(layout.domainX + backboneW)}" y2="${fmt(row.yCenter)}" stroke="#9CA3AF" stroke-width="1.8" stroke-linecap="round"/>`;
      for (const dom of row.domains) {
        const x1 = layout.domainX + (Math.max(0, dom.start - 1) / maxAA) * layout.domainPlotWidth;
        const x2 = layout.domainX + (dom.end / maxAA) * layout.domainPlotWidth;
        const bw = Math.max(3.0, x2 - x1);
        const by = row.yCenter - boxH / 2.0;
        svg += `\n<rect x="${fmt(x1)}" y="${fmt(by)}" width="${fmt(bw)}" height="${fmt(boxH)}" rx="${fmt(cornerR)}" ry="${fmt(cornerR)}" fill="${dom.colorHex}" stroke="#111827" stroke-opacity="0.28" stroke-width="0.6"/>`;
        if (bw >= 34) {
          const textFill = isLightHex(dom.colorHex) ? "#111827" : "#FFFFFF";
          const shortLbl = dom.label.length > 10 ? dom.label.slice(0, 9) + "…" : dom.label;
          svg += `\n<text x="${fmt(x1 + bw / 2.0)}" y="${fmt(row.yCenter + 2.8)}" text-anchor="middle" fill="${textFill}" class="dom-label">${esc(shortLbl)}</text>`;
        }
      }
    }
  }

  if (layout.showStructure) {
    const maxBP = Math.max(1, layout.maxGeneLength);
    const cdsH = Math.min(11.5, cfg.rowHeight * 0.52);
    const utrH = cdsH * 0.62;
    for (const row of layout.rows) {
      const gs = row.geneStructure;
      if (!gs) {
        svg += `\n<line x1="${fmt(layout.structureX)}" y1="${fmt(row.yCenter)}" x2="${fmt(layout.structureX + 24)}" y2="${fmt(row.yCenter)}" stroke="#E5E7EB" stroke-width="1" stroke-dasharray="2,2"/>`;
        continue;
      }
      const spanW = Math.max(2.0, (gs.geneLength / maxBP) * layout.structurePlotWidth);
      svg += `\n<line x1="${fmt(layout.structureX)}" y1="${fmt(row.yCenter)}" x2="${fmt(layout.structureX + spanW)}" y2="${fmt(row.yCenter)}" stroke="${cfg.intronColorHex}" stroke-width="1.1"/>`;
      for (const seg of gs.segments) {
        const x1 = layout.structureX + (seg.relativeStart / maxBP) * layout.structurePlotWidth;
        const x2 = layout.structureX + (seg.relativeEnd / maxBP) * layout.structurePlotWidth;
        const sw = Math.max(1.8, x2 - x1);
        const isUTR = seg.kind === "five_prime_UTR" || seg.kind === "three_prime_UTR";
        const sh = isUTR ? utrH : cdsH;
        const fill = isUTR ? cfg.utrColorHex : cfg.cdsColorHex;
        const sy = row.yCenter - sh / 2.0;
        svg += `\n<rect x="${fmt(x1)}" y="${fmt(sy)}" width="${fmt(sw)}" height="${fmt(sh)}" rx="1.2" ry="1.2" fill="${fill}" stroke="#111827" stroke-opacity="0.22" stroke-width="0.45"/>`;
      }
    }
  }

  const ry = layout.rulerY;
  if (layout.showTree && cfg.treeBranchStyle === "phylogram") {
    const bx1 = layout.treeX;
    const bx2 = layout.treeX + Math.max(24.0, Math.min(layout.treePlotWidth * 0.65, layout.treeScaleBarLength));
    svg += `\n<line x1="${fmt(bx1)}" y1="${fmt(ry)}" x2="${fmt(bx2)}" y2="${fmt(ry)}" stroke="#1F2937" stroke-width="1.3"/>`;
    svg += `\n<line x1="${fmt(bx1)}" y1="${fmt(ry - 3)}" x2="${fmt(bx1)}" y2="${fmt(ry + 3)}" stroke="#1F2937" stroke-width="1.1"/>`;
    svg += `\n<line x1="${fmt(bx2)}" y1="${fmt(ry - 3)}" x2="${fmt(bx2)}" y2="${fmt(ry + 3)}" stroke="#1F2937" stroke-width="1.1"/>`;
    svg += `\n<text x="${fmt((bx1 + bx2) / 2.0)}" y="${fmt(ry + 13)}" text-anchor="middle" class="axis">${layout.treeScaleBarValue.toPrecision(3)}</text>`;
  }
  if (layout.showDomain) {
    svg += renderAxisSVG(layout.domainX, ry, layout.domainPlotWidth, layout.maxProteinLength, "aa");
  }
  if (layout.showStructure) {
    svg += renderAxisSVG(layout.structureX, ry, layout.structurePlotWidth, layout.maxGeneLength, "bp");
  }

  let lx = layout.treeX;
  let ly = layout.legendY;
  const maxLegendX = w - 120;
  for (const item of layout.domainLegendItems) {
    if (lx > maxLegendX) { lx = layout.treeX; ly += 18; }
    svg += `\n<rect x="${fmt(lx)}" y="${fmt(ly - 8)}" width="12" height="9" rx="2" fill="${item.colorHex}" stroke="#111827" stroke-opacity="0.25" stroke-width="0.5"/>`;
    svg += `\n<text x="${fmt(lx + 16)}" y="${fmt(ly)}" class="legend">${esc(item.label)}</text>`;
    lx += Math.max(72.0, item.label.length * 6.0 + 30.0);
  }
  if (layout.showStructure) {
    const entries: Array<[string, string, number]> = [["CDS", cfg.cdsColorHex, 9.0], ["UTR", cfg.utrColorHex, 5.5]];
    for (const [lbl, hex, bh] of entries) {
      if (lx > maxLegendX) { lx = layout.treeX; ly += 18; }
      svg += `\n<rect x="${fmt(lx)}" y="${fmt(ly - 3.5 - bh / 2.0)}" width="12" height="${fmt(bh)}" rx="1.2" fill="${hex}"/>`;
      svg += `\n<text x="${fmt(lx + 16)}" y="${fmt(ly)}" class="legend">${lbl}</text>`;
      lx += 58;
    }
    if (lx > maxLegendX) { lx = layout.treeX; ly += 18; }
    svg += `\n<line x1="${fmt(lx)}" y1="${fmt(ly - 3.5)}" x2="${fmt(lx + 14)}" y2="${fmt(ly - 3.5)}" stroke="${cfg.intronColorHex}" stroke-width="1.3"/>`;
    svg += `\n<text x="${fmt(lx + 18)}" y="${fmt(ly)}" class="legend">Intron</text>`;
  }

  svg += "\n</svg>\n";
  return svg;
}
