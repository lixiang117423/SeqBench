import { SequenceFeature, uid } from "./models";

export interface InterProDatabaseOption {
  id: string;
  label: string;
  category: string;
  isCorePreset?: boolean;
}

export interface InterProSettings {
  isEnabled: boolean;
  email: string;
  selectedApplications: string[];
  includeGOTerms: boolean;
  includePathways: boolean;
}

export type InterProNucleicStrategy = "longest_orf" | "frame_1" | "ebi_six_frame";

export interface InterProGOTerm {
  id: string;
  name: string;
  category: string;
}

export interface InterProPathway {
  id: string;
  name: string;
  database: string;
}

export interface InterProLocationFragment {
  start: number;
  end: number;
  dcStatus?: string;
}

export interface InterProDomainHit {
  id: string;
  library: string;
  libraryVersion?: string;
  signatureAccession: string;
  signatureName?: string;
  signatureDescription?: string;
  interProAccession?: string;
  interProName?: string;
  interProType?: string;
  start: number;
  end: number;
  evalue?: number;
  score?: number;
  fragments: InterProLocationFragment[];
  goTerms: InterProGOTerm[];
  pathways: InterProPathway[];
  orfIndex?: number;
  orfStrand?: number;
  orfNucleicStart?: number;
  orfNucleicEnd?: number;
}

export interface InterProSequenceAnalysis {
  id: string;
  sourceSequenceID: string;
  sequenceName: string;
  submittedType: string;
  submittedLength: number;
  submittedSequence: string;
  nucleicStrategy?: InterProNucleicStrategy;
  translatedFrame?: number;
  translatedNucleicStart?: number;
  translatedNucleicEnd?: number;
  jobID: string;
  interProScanVersion?: string;
  completedAt: string;
  hits: InterProDomainHit[];
  webResultURL?: string;
}

export interface InterProWorkspaceReport {
  id: string;
  workspaceID: string;
  createdAt: string;
  analyses: InterProSequenceAnalysis[];
}

export const INTERPRO_DATABASE_OPTIONS: InterProDatabaseOption[] = [
  { id: "PfamA", label: "Pfam", category: "Domain/Family", isCorePreset: true },
  { id: "SMART", label: "SMART", category: "Domain/Family", isCorePreset: true },
  { id: "CDD", label: "CDD", category: "Domain/Family", isCorePreset: true },
  { id: "Panther", label: "PANTHER", category: "Domain/Family", isCorePreset: true },
  { id: "SuperFamily", label: "SUPERFAMILY", category: "Structure", isCorePreset: true },
  { id: "Coils", label: "Coils", category: "Region/Motif", isCorePreset: true },
  { id: "TMHMM", label: "TMHMM", category: "Topology", isCorePreset: true },
  { id: "SignalP_EUK", label: "SignalP (Euk)", category: "Topology", isCorePreset: true },
  { id: "Gene3d", label: "Gene3D", category: "Structure" },
  { id: "NCBIfam", label: "NCBIfam", category: "Domain/Family" },
  { id: "PrositeProfiles", label: "PROSITE Profiles", category: "Domain/Family" },
  { id: "PrositePatterns", label: "PROSITE Patterns", category: "Region/Motif" },
  { id: "MobiDBLite", label: "MobiDBLite", category: "Region/Motif" },
  { id: "Phobius", label: "Phobius", category: "Topology" },
  { id: "SignalP", label: "SignalP", category: "Topology" },
  { id: "SignalP_GRAM_POSITIVE", label: "SignalP (Gram+)", category: "Topology" },
  { id: "SignalP_GRAM_NEGATIVE", label: "SignalP (Gram-)", category: "Topology" },
  { id: "PRINTS", label: "PRINTS", category: "Domain/Family" },
  { id: "HAMAP", label: "Hamap", category: "Domain/Family" },
  { id: "PIRSF", label: "PIRSF", category: "Domain/Family" },
  { id: "PIRSR", label: "PIRSR", category: "Region/Motif" },
  { id: "SFLD", label: "SFLD", category: "Domain/Family" },
  { id: "FunFam", label: "FunFam", category: "Domain/Family" },
  { id: "AntiFam", label: "AntiFam", category: "QC" }
];

export const INTERPRO_CORE_PRESET_IDS = INTERPRO_DATABASE_OPTIONS.filter((o) => o.isCorePreset).map((o) => o.id);
export const INTERPRO_ALL_IDS = INTERPRO_DATABASE_OPTIONS.map((o) => o.id);

export function defaultInterProSettings(): InterProSettings {
  return {
    isEnabled: false,
    email: "",
    selectedApplications: INTERPRO_CORE_PRESET_IDS,
    includeGOTerms: true,
    includePathways: true
  };
}

function fnvIndex(key: string, count: number): number {
  let h = 1469598103934665603n;
  for (const ch of key) {
    h ^= BigInt(ch.codePointAt(0) ?? 0);
    h = (h * 1099511628211n) & 0xffffffffffffffffn;
  }
  return Number(h % BigInt(count));
}

export const INTERPRO_PALETTE_HEX = [
  "#0072B2", "#E69F00", "#009E73", "#CC79A7",
  "#56B4E9", "#D55E00", "#7A3F9D", "#667351"
];

export type PublicationDomainPalette = "okabe_ito" | "nature_npg" | "cell_classic" | "pastel_academic";
export type PublicationDomainShape = "rounded_box" | "capsule" | "sharp_journal";

export interface PublicationDomainFigureConfig {
  palette: PublicationDomainPalette;
  shape: PublicationDomainShape;
  showCoordinates: boolean;
  showLegend: boolean;
  showScaleBar: boolean;
  showTermini: boolean;
  barHeight: number;
}

export function defaultPublicationDomainFigureConfig(): PublicationDomainFigureConfig {
  return {
    palette: "okabe_ito",
    shape: "rounded_box",
    showCoordinates: true,
    showLegend: true,
    showScaleBar: true,
    showTermini: true,
    barHeight: 26.0
  };
}

export const PUBLICATION_DOMAIN_PALETTES: Record<PublicationDomainPalette, string[]> = {
  okabe_ito: ["#0072B2", "#E69F00", "#009E73", "#CC79A7", "#56B4E9", "#D55E00", "#7A3F9D", "#667351"],
  nature_npg: ["#E64B35", "#4DBBD5", "#00A087", "#3C5488", "#F39B7F", "#8491B4", "#91D1C2", "#B09C85"],
  cell_classic: ["#AA0033", "#14664B", "#2B5C8F", "#A9713D", "#7A3F9D", "#D97706", "#0F766E", "#64748B"],
  pastel_academic: ["#6BAED6", "#FDAE6B", "#74C476", "#BC80BD", "#FB8072", "#80B1D3", "#B3DE69", "#FDB462"]
};

export function domainColorHex(key: string, palette: PublicationDomainPalette = "okabe_ito"): string {
  const colors = PUBLICATION_DOMAIN_PALETTES[palette];
  return colors[fnvIndex(key, colors.length)];
}

export function interProDisplayName(hit: InterProDomainHit): string {
  if (hit.interProName && hit.interProName.length > 0) return hit.interProName;
  if (hit.signatureName && hit.signatureName.length > 0) return hit.signatureName;
  if (hit.signatureDescription && hit.signatureDescription.length > 0) return hit.signatureDescription;
  return hit.signatureAccession;
}

export function interProDisplayAccession(hit: InterProDomainHit): string {
  return hit.interProAccession ?? hit.signatureAccession;
}

export function interProFormattedEValue(hit: InterProDomainHit): string {
  if (hit.evalue == null) return "-";
  if (hit.evalue === 0) return "0";
  if (hit.evalue < 1e-3 || hit.evalue >= 1e4) return hit.evalue.toExponential(2);
  return hit.evalue.toFixed(4);
}

export function packDomainLanes(hits: InterProDomainHit[]): InterProDomainHit[][] {
  const lanes: InterProDomainHit[][] = [];
  const sorted = hits.slice().sort((a, b) => a.start - b.start || a.end - b.end);
  for (const hit of sorted) {
    let placed = false;
    for (let i = 0; i < lanes.length; i++) {
      const last = lanes[i][lanes[i].length - 1];
      if (last && hit.start > last.end + 1) {
        lanes[i].push(hit);
        placed = true;
        break;
      }
    }
    if (!placed) lanes.push([hit]);
  }
  return lanes;
}

interface JSONLocation {
  start?: number;
  end?: number;
  evalue?: number;
  score?: number;
  "location-fragments"?: Array<{ start?: number; end?: number; "dc-status"?: string }>;
}

interface JSONSignature {
  accession?: string;
  name?: string;
  description?: string;
  signatureLibraryRelease?: { library?: string; version?: string };
  entry?: {
    accession?: string;
    name?: string;
    description?: string;
    type?: string;
    goXRefs?: Array<{ identifier?: string; id?: string; name?: string; category?: string }>;
    pathwayXRefs?: Array<{ identifier?: string; id?: string; name?: string; databaseName?: string }>;
  };
}

interface JSONMatch {
  signature?: JSONSignature;
  evalue?: number;
  score?: number;
  locations?: JSONLocation[];
}

export function parseInterProJSON(
  jsonText: string,
  args: {
    sourceSequenceID: string;
    sequenceName: string;
    submittedType: string;
    submittedLength: number;
    submittedSequence: string;
    nucleicStrategy?: InterProNucleicStrategy;
    translatedFrame?: number;
    translatedNucleicStart?: number;
    translatedNucleicEnd?: number;
    jobID: string;
  }
): InterProSequenceAnalysis {
  const payload = JSON.parse(jsonText) as {
    "interproscan-version"?: string;
    results?: Array<{
      sequence?: string;
      matches?: JSONMatch[];
      openReadingFrames?: Array<{
        start?: number; end?: number; strand?: string;
        protein?: { sequence?: string; matches?: JSONMatch[] };
      }>;
    }>;
  };

  const hits: InterProDomainHit[] = [];
  let maxResolvedLength = args.submittedLength;

  const convertMatch = (match: JSONMatch, orfIndex?: number, orfStrand?: number, orfStart?: number, orfEnd?: number): InterProDomainHit[] => {
    const sig = match.signature;
    if (!sig || !sig.accession || sig.accession.length === 0) return [];
    const acc = sig.accession;
    const sigName = sig.name;
    const sigDesc = sig.description;
    const lib = sig.signatureLibraryRelease?.library ?? "Unknown";
    const libVer = sig.signatureLibraryRelease?.version;
    const entry = sig.entry;
    const entryAccession = entry?.accession;
    const entryName = entry?.name ?? entry?.description;
    const entryType = entry?.type;
    const goTerms: InterProGOTerm[] = (entry?.goXRefs ?? []).flatMap((g) => {
      const gid = g.identifier ?? g.id;
      if (!gid || gid.length === 0) return [];
      return [{ id: gid, name: g.name ?? gid, category: g.category ?? "UNKNOWN" }];
    });
    const pathways: InterProPathway[] = (entry?.pathwayXRefs ?? []).flatMap((p) => {
      const pid = p.identifier ?? p.id;
      if (!pid || pid.length === 0) return [];
      return [{ id: pid, name: p.name ?? pid, database: p.databaseName ?? "Pathway" }];
    });

    const locs = match.locations ?? [];
    if (locs.length === 0) return [];

    return locs.flatMap((loc) => {
      if (loc.start == null || loc.end == null) return [];
      const frags: InterProLocationFragment[] = (loc["location-fragments"] ?? []).flatMap((f) => {
        if (f.start == null || f.end == null) return [];
        return [{ start: Math.min(f.start, f.end), end: Math.max(f.start, f.end), dcStatus: f["dc-status"] }];
      });
      return [{
        id: uid("ipr"),
        library: lib,
        libraryVersion: libVer,
        signatureAccession: acc,
        signatureName: sigName,
        signatureDescription: sigDesc,
        interProAccession: entryAccession,
        interProName: entryName,
        interProType: entryType,
        start: Math.min(loc.start, loc.end),
        end: Math.max(loc.start, loc.end),
        evalue: loc.evalue ?? match.evalue,
        score: loc.score ?? match.score,
        fragments: frags,
        goTerms,
        pathways,
        orfIndex,
        orfStrand,
        orfNucleicStart: orfStart,
        orfNucleicEnd: orfEnd
      }];
    });
  };

  for (const res of payload.results ?? []) {
    if (res.sequence && res.sequence.length > 0 && args.submittedType === "p") {
      maxResolvedLength = Math.max(maxResolvedLength, res.sequence.length);
    }
    for (const match of res.matches ?? []) hits.push(...convertMatch(match));
    for (const [idx, orf] of (res.openReadingFrames ?? []).entries()) {
      const strandVal = (orf.strand ?? "").toUpperCase() === "REVERSE" || orf.strand === "-" ? -1 : 1;
      if (orf.protein?.sequence && orf.protein.sequence.length > 0 && args.submittedType === "n") {
        maxResolvedLength = Math.max(maxResolvedLength, orf.protein.sequence.length);
      }
      for (const match of orf.protein?.matches ?? []) {
        hits.push(...convertMatch(match, idx + 1, strandVal, orf.start, orf.end));
      }
    }
  }

  hits.sort((a, b) => {
    const lHasIPR = a.interProAccession != null;
    const rHasIPR = b.interProAccession != null;
    if (lHasIPR !== rHasIPR) return lHasIPR ? -1 : 1;
    if (a.start !== b.start) return a.start - b.start;
    if (a.end !== b.end) return b.end - a.end;
    const lEv = a.evalue ?? Number.POSITIVE_INFINITY;
    const rEv = b.evalue ?? Number.POSITIVE_INFINITY;
    if (lEv !== rEv) return lEv - rEv;
    return a.library.localeCompare(b.library) || a.signatureAccession.localeCompare(b.signatureAccession);
  });

  return {
    id: uid("ipra"),
    sourceSequenceID: args.sourceSequenceID,
    sequenceName: args.sequenceName,
    submittedType: args.submittedType,
    submittedLength: Math.max(1, maxResolvedLength),
    submittedSequence: args.submittedSequence,
    nucleicStrategy: args.nucleicStrategy,
    translatedFrame: args.translatedFrame,
    translatedNucleicStart: args.translatedNucleicStart,
    translatedNucleicEnd: args.translatedNucleicEnd,
    jobID: args.jobID,
    interProScanVersion: payload["interproscan-version"],
    completedAt: new Date().toISOString(),
    hits,
    webResultURL: `https://www.ebi.ac.uk/interpro/result/InterProScan/${args.jobID}/`
  };
}

function domainTier(hit: InterProDomainHit): number {
  const lib = hit.library.toUpperCase();
  const entryType = (hit.interProType ?? "").toUpperCase();
  if (entryType === "FAMILY" || lib === "PANTHER" || lib === "PIRSF" || lib === "HAMAP" || lib === "SFLD" || lib === "FUNFAM") return 4;
  if (entryType === "HOMOLOGOUS_SUPERFAMILY" || lib === "SUPERFAMILY" || lib === "GENE3D") return 3;
  if (lib === "COILS" || lib === "TMHMM" || lib === "PHOBIUS" || lib.startsWith("SIGNALP") || lib === "MOBIDBLITE") return 2;
  return 1;
}

function libraryRank(library: string): number {
  const l = library.toUpperCase();
  if (l === "PFAM" || l === "PFAMA") return 1;
  if (l === "SMART") return 2;
  if (l === "PROSITE_PROFILES" || l === "PROSITEPROFILES") return 3;
  if (l === "NCBIFAM") return 4;
  if (l === "CDD") return 5;
  if (l === "COILS") return 6;
  if (l === "TMHMM" || l === "PHOBIUS") return 7;
  if (l === "SIGNALP" || l === "SIGNALP_EUK") return 8;
  if (l === "SUPERFAMILY") return 9;
  if (l === "GENE3D") return 10;
  return 15;
}

export function autoCurateInterProDomains(analysis: InterProSequenceAnalysis): Set<string> {
  const hits = analysis.hits;
  if (hits.length === 0) return new Set();
  const seqLen = Math.max(1, analysis.submittedLength);
  const hasSpecific = hits.some((h) => domainTier(h) <= 2);
  const candidates = hits.filter((hit) => {
    const t = domainTier(hit);
    const spanFrac = Math.max(1, hit.end - hit.start + 1) / seqLen;
    if (hasSpecific && t >= 4 && spanFrac > 0.72) return false;
    return true;
  });

  const ranked = candidates.slice().sort((a, b) => {
    const at = domainTier(a);
    const bt = domainTier(b);
    if (at !== bt) return at - bt;
    const ar = libraryRank(a.library);
    const br = libraryRank(b.library);
    if (ar !== br) return ar - br;
    const aev = a.evalue ?? 1.0;
    const bev = b.evalue ?? 1.0;
    if (aev !== bev) return aev - bev;
    return (b.end - b.start) - (a.end - a.start);
  });

  const selected: InterProDomainHit[] = [];
  for (const hit of ranked) {
    const overlaps = selected.some((existing) => {
      const ov = Math.min(hit.end, existing.end) - Math.max(hit.start, existing.start) + 1;
      if (ov <= 0) return false;
      const minLen = Math.max(1, Math.min(hit.end - hit.start + 1, existing.end - existing.start + 1));
      return ov / minLen >= 0.35;
    });
    if (!overlaps) selected.push(hit);
  }
  if (selected.length === 0) {
    const best = ranked[0] ?? hits[0];
    return new Set([best.id]);
  }
  return new Set(selected.map((h) => h.id));
}

export function suggestedDomainShortLabel(hit: InterProDomainHit): string {
  let name = interProDisplayName(hit).trim();
  for (const suffix of [" domain-like", " superfamily", " domain", " family", " repeat"]) {
    if (name.length > 16 && name.toLowerCase().endsWith(suffix)) {
      name = name.slice(0, name.length - suffix.length);
    }
  }
  return name;
}

function truncate(s: string, limit: number): string {
  if (s.length <= limit || limit <= 3) return s;
  return s.slice(0, limit - 1) + "…";
}

function esc(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function niceTickStep(maxLength: number): number {
  const raw = Math.max(1, Math.floor(maxLength / 6));
  const mag = Math.pow(10, Math.floor(Math.log10(raw)));
  const norm = raw / mag;
  let step: number;
  if (norm <= 1.5) step = 1;
  else if (norm <= 3.0) step = 2;
  else if (norm <= 7.0) step = 5;
  else step = 10;
  return Math.max(10, Math.round(step * mag));
}

export function renderInterProDomainSVG(analyses: InterProSequenceAnalysis[], width = 980): string {
  const leftMargin = 190.0;
  const rightMargin = 40.0;
  const plotWidth = Math.max(320.0, width - leftMargin - rightMargin);
  const maxLen = Math.max(1, ...analyses.map((a) => a.submittedLength));
  const laneHeight = 24.0;
  const trackGap = 24.0;
  const topMargin = 58.0;

  const packed = analyses.map((a) => ({ analysis: a, lanes: packDomainLanes(a.hits) }));
  let totalHeight = topMargin + 30.0;
  for (const p of packed) {
    const blockH = Math.max(1, p.lanes.length) * laneHeight + 28;
    totalHeight += blockH + trackGap;
  }
  totalHeight = Math.max(220.0, totalHeight + 36.0);

  const fmt = (v: number) => v.toFixed(1);
  const svg: string[] = [];
  svg.push('<?xml version="1.0" encoding="UTF-8"?>');
  svg.push(`<svg xmlns="http://www.w3.org/2000/svg" width="${Math.round(width)}" height="${Math.round(totalHeight)}" viewBox="0 0 ${Math.round(width)} ${Math.round(totalHeight)}">`);
  svg.push('<rect width="100%" height="100%" fill="#FFFFFF"/>');
  svg.push("<style>text { font-family: Arial, sans-serif; }</style>");
  svg.push('<text x="20" y="26" font-size="15" font-weight="bold" fill="#111827">InterProScan Domain Architecture</text>');

  const axisY = 46.0;
  svg.push(`<line x1="${fmt(leftMargin)}" y1="${fmt(axisY)}" x2="${fmt(leftMargin + plotWidth)}" y2="${fmt(axisY)}" stroke="#9CA3AF" stroke-width="1"/>`);
  const tickStep = niceTickStep(maxLen);
  for (let pos = 0; pos <= maxLen; pos += tickStep) {
    const displayPos = pos === 0 ? 1 : pos;
    const x = leftMargin + (displayPos / maxLen) * plotWidth;
    svg.push(`<line x1="${fmt(x)}" y1="${fmt(axisY - 4)}" x2="${fmt(x)}" y2="${fmt(axisY + 4)}" stroke="#9CA3AF" stroke-width="1"/>`);
    svg.push(`<text x="${fmt(x)}" y="${fmt(axisY - 8)}" font-size="10" text-anchor="middle" fill="#4B5563">${displayPos}</text>`);
  }

  let curY = topMargin + 16.0;
  for (const item of packed) {
    const a = item.analysis;
    const seqW = (a.submittedLength / maxLen) * plotWidth;
    const unit = a.submittedType === "n" ? "bp" : "aa";
    svg.push(`<text x="16" y="${fmt(curY + 4)}" font-size="12" font-weight="bold" fill="#111827">${esc(truncate(a.sequenceName, 22))}</text>`);
    svg.push(`<text x="16" y="${fmt(curY + 18)}" font-size="10" fill="#6B7280">${a.submittedLength} ${unit} · ${a.hits.length} hits</text>`);
    svg.push(`<rect x="${fmt(leftMargin)}" y="${fmt(curY - 3)}" width="${fmt(Math.max(2, seqW))}" height="6" rx="3" fill="#E5E7EB"/>`);

    let laneY = curY + 12.0;
    for (const lane of item.lanes) {
      for (const hit of lane) {
        const x1 = leftMargin + (Math.max(0, hit.start - 1) / maxLen) * plotWidth;
        const x2 = leftMargin + (Math.min(maxLen, hit.end) / maxLen) * plotWidth;
        const barW = Math.max(6.0, x2 - x1);
        const hex = domainColorHex(hit.interProAccession ?? hit.library);
        svg.push(`<rect x="${fmt(x1)}" y="${fmt(laneY)}" width="${fmt(barW)}" height="18" rx="5" fill="${hex}" fill-opacity="0.88" stroke="#1F2937" stroke-opacity="0.25" stroke-width="0.8"/>`);
        if (barW >= 46) {
          const maxChars = Math.max(4, Math.floor(barW / 6.5));
          svg.push(`<text x="${fmt(x1 + barW / 2)}" y="${fmt(laneY + 12.5)}" font-size="10" font-weight="600" text-anchor="middle" fill="#FFFFFF">${esc(truncate(interProDisplayName(hit), maxChars))}</text>`);
        }
      }
      laneY += laneHeight;
    }
    if (item.lanes.length === 0) {
      svg.push(`<text x="${fmt(leftMargin + 8)}" y="${fmt(laneY + 12)}" font-size="10" fill="#9CA3AF">No domain hits detected</text>`);
      laneY += laneHeight;
    }
    curY = laneY + trackGap;
  }
  svg.push("</svg>");
  return svg.join("\n") + "\n";
}

export function renderPublicationDomainFigure(
  analyses: InterProSequenceAnalysis[],
  includedHitIDs: Set<string>,
  customLabels: Record<string, string> = {},
  config: PublicationDomainFigureConfig = defaultPublicationDomainFigureConfig(),
  width = 960
): string {
  const leftMargin = 165.0;
  const rightMargin = 80.0;
  const plotW = Math.max(320.0, width - leftMargin - rightMargin);
  const maxLen = Math.max(1, ...analyses.map((a) => a.submittedLength));
  const barH = config.barHeight;
  const cornerR = config.shape === "rounded_box" ? 6.0 : config.shape === "capsule" ? barH / 2.0 : 1.5;
  const trackHeight = 96.0;
  const topPad = 36.0;
  const scaleH = config.showScaleBar ? 38.0 : 12.0;

  const legendItems: Array<{ label: string; color: string }> = [];
  const seenLegend = new Set<string>();
  for (const a of analyses) {
    for (const h of a.hits) {
      if (!includedHitIDs.has(h.id)) continue;
      const custom = customLabels[h.id]?.trim();
      const name = custom && custom.length > 0 ? custom : suggestedDomainShortLabel(h);
      if (!seenLegend.has(name)) {
        seenLegend.add(name);
        legendItems.push({ label: name, color: domainColorHex(h.interProAccession ?? interProDisplayName(h), config.palette) });
      }
    }
  }
  const legendRows = config.showLegend && legendItems.length > 0 ? Math.ceil(legendItems.length / 4.0) : 0;
  const legendH = legendRows > 0 ? legendRows * 22.0 + 20.0 : 0.0;
  const totalH = Math.max(180.0, topPad + Math.max(1, analyses.length) * trackHeight + scaleH + legendH + 18.0);
  const fmt = (v: number) => v.toFixed(1);

  const svg: string[] = [];
  svg.push('<?xml version="1.0" encoding="UTF-8"?>');
  svg.push(`<svg xmlns="http://www.w3.org/2000/svg" width="${Math.round(width)}" height="${Math.round(totalH)}" viewBox="0 0 ${Math.round(width)} ${Math.round(totalH)}">`);
  svg.push('<rect width="100%" height="100%" fill="#FFFFFF"/>');
  svg.push("<style>text { font-family: Arial, sans-serif; }</style>");

  analyses.forEach((a, seqIdx) => {
    const centerY = topPad + seqIdx * trackHeight + 48.0;
    const seqW = Math.max(12.0, (a.submittedLength / maxLen) * plotW);
    const unit = a.submittedType === "n" ? "bp" : "aa";
    svg.push(`<text x="18" y="${fmt(centerY + 4)}" font-size="12.5" font-weight="bold" fill="#111827">${esc(truncate(a.sequenceName, 20))}</text>`);
    if (config.showTermini) {
      svg.push(`<text x="${fmt(leftMargin - 10)}" y="${fmt(centerY + 4)}" font-size="10.5" font-weight="bold" text-anchor="end" fill="#6B7280">N</text>`);
      svg.push(`<text x="${fmt(leftMargin + seqW + 10)}" y="${fmt(centerY + 4)}" font-size="10.5" font-weight="bold" fill="#6B7280">C (${a.submittedLength} ${unit})</text>`);
    }
    svg.push(`<rect x="${fmt(leftMargin)}" y="${fmt(centerY - 4)}" width="${fmt(seqW)}" height="8" rx="4" fill="#E5E7EB" stroke="#9CA3AF" stroke-width="1"/>`);

    const chosen = a.hits.filter((h) => includedHitIDs.has(h.id)).sort((x, y) => x.start - y.start || x.end - y.end);
    let calloutCount = 0;
    for (const hit of chosen) {
      const x1 = leftMargin + (Math.max(0, hit.start - 1) / maxLen) * plotW;
      const x2 = leftMargin + (Math.min(maxLen, hit.end) / maxLen) * plotW;
      const bw = Math.max(8.0, x2 - x1);
      const hex = domainColorHex(hit.interProAccession ?? interProDisplayName(hit), config.palette);
      const custom = customLabels[hit.id]?.trim();
      const name = custom && custom.length > 0 ? custom : suggestedDomainShortLabel(hit);
      svg.push(`<rect x="${fmt(x1)}" y="${fmt(centerY - barH / 2.0)}" width="${fmt(bw)}" height="${fmt(barH)}" rx="${fmt(cornerR)}" fill="${hex}" stroke="#1F2937" stroke-opacity="0.28" stroke-width="1"/>`);
      const textW = name.length * 6.8 + 10.0;
      if (bw >= textW) {
        svg.push(`<text x="${fmt(x1 + bw / 2.0)}" y="${fmt(centerY + 4)}" font-size="11" font-weight="bold" text-anchor="middle" fill="#FFFFFF">${esc(name)}</text>`);
      } else {
        const midX = x1 + bw / 2.0;
        const liftY = centerY - barH / 2.0 - 14.0 - (calloutCount % 2) * 12.0;
        calloutCount += 1;
        svg.push(`<line x1="${fmt(midX)}" y1="${fmt(centerY - barH / 2.0)}" x2="${fmt(midX)}" y2="${fmt(liftY + 3)}" stroke="#4B5563" stroke-width="0.9"/>`);
        svg.push(`<text x="${fmt(midX)}" y="${fmt(liftY)}" font-size="10" font-weight="bold" text-anchor="middle" fill="#111827">${esc(name)}</text>`);
      }
      if (config.showCoordinates) {
        svg.push(`<text x="${fmt(x1 + bw / 2.0)}" y="${fmt(centerY + barH / 2.0 + 13)}" font-size="9" text-anchor="middle" fill="#4B5563">${hit.start}-${hit.end}</text>`);
      }
    }
  });

  let curY = topPad + Math.max(1, analyses.length) * trackHeight + 8.0;
  if (config.showScaleBar) {
    const step = niceTickStep(maxLen);
    svg.push(`<line x1="${fmt(leftMargin)}" y1="${fmt(curY)}" x2="${fmt(leftMargin + plotW)}" y2="${fmt(curY)}" stroke="#374151" stroke-width="1.1"/>`);
    for (let p = 0; p <= maxLen; p += step) {
      const x = leftMargin + (p / maxLen) * plotW;
      svg.push(`<line x1="${fmt(x)}" y1="${fmt(curY)}" x2="${fmt(x)}" y2="${fmt(curY + 5)}" stroke="#374151" stroke-width="1.1"/>`);
      svg.push(`<text x="${fmt(x)}" y="${fmt(curY + 17)}" font-size="10" text-anchor="middle" fill="#374151">${p}</text>`);
    }
    svg.push(`<text x="${fmt(leftMargin + plotW + 10)}" y="${fmt(curY + 17)}" font-size="10" font-weight="bold" fill="#374151">${analyses[0]?.submittedType === "n" ? "bp" : "aa"}</text>`);
    curY += 34.0;
  }

  if (config.showLegend && legendItems.length > 0) {
    const colW = plotW / 4.0;
    legendItems.forEach((item, idx) => {
      const r = Math.floor(idx / 4);
      const c = idx % 4;
      const lx = leftMargin + c * colW;
      const ly = curY + r * 20.0;
      svg.push(`<rect x="${fmt(lx)}" y="${fmt(ly)}" width="12" height="12" rx="3" fill="${item.color}"/>`);
      svg.push(`<text x="${fmt(lx + 17)}" y="${fmt(ly + 10)}" font-size="10.5" fill="#1F2937">${esc(truncate(item.label, 22))}</text>`);
    });
  }
  svg.push("</svg>");
  return svg.join("\n") + "\n";
}

export function interProAnalysisToFeatures(analysis: InterProSequenceAnalysis, sourceType: "dna" | "rna" | "protein"): SequenceFeature[] {
  const isNuc = sourceType !== "protein";
  const mapRange = (hit: InterProDomainHit): { start: number; end: number; strand: 1 | -1 } => {
    if (!isNuc) return { start: Math.max(1, hit.start), end: Math.max(1, hit.end), strand: 1 };
    if (analysis.translatedFrame != null && analysis.translatedNucleicStart != null && analysis.translatedNucleicEnd != null) {
      const nucStart = analysis.translatedNucleicStart;
      const nucEnd = analysis.translatedNucleicEnd;
      if (analysis.translatedFrame > 0) {
        const s = nucStart + (hit.start - 1) * 3;
        const e = Math.min(nucEnd, nucStart + hit.end * 3 - 1);
        return { start: Math.max(1, Math.min(s, e)), end: Math.max(1, Math.max(s, e)), strand: 1 };
      }
      const s = nucEnd - hit.end * 3 + 1;
      const e = nucEnd - (hit.start - 1) * 3;
      return { start: Math.max(1, Math.min(s, e)), end: Math.max(1, Math.max(s, e)), strand: -1 };
    }
    return { start: Math.max(1, hit.start * 3 - 2), end: Math.max(1, hit.end * 3), strand: 1 };
  };
  return analysis.hits
    .slice()
    .sort((a, b) => a.start - b.start)
    .map((hit) => {
      const r = mapRange(hit);
      return {
        id: uid("feat"),
        type: "domain",
        label: hit.interProName ?? hit.signatureName ?? hit.signatureAccession,
        start: r.start,
        end: r.end,
        strand: r.strand
      };
    });
}

export function interProAnalysisToTSV(analyses: InterProSequenceAnalysis[]): string {
  const header = "Sequence\tLibrary\tSignature_Accession\tSignature_Name\tInterPro_Accession\tInterPro_Name\tStart\tEnd\tE_Value\tScore";
  const rows: string[] = [header];
  for (const a of analyses) {
    for (const h of a.hits) {
      rows.push([
        a.sequenceName.replace(/\t/g, " "),
        h.library,
        h.signatureAccession,
        h.signatureName ?? "",
        h.interProAccession ?? "",
        h.interProName ?? "",
        h.start.toFixed(0),
        h.end.toFixed(0),
        h.evalue != null ? h.evalue.toExponential(2) : "-",
        h.score != null ? h.score.toFixed(1) : "-"
      ].join("\t"));
    }
  }
  return rows.join("\n") + "\n";
}
