import { SequenceType, uid } from "./models";

export type BlastProgram = "blastn" | "blastp" | "blastx" | "tblastn" | "tblastx";
export type BlastNTask = "blastn" | "megablast" | "dc-megablast" | "blastn-short";
export type BlastExecutionMode = "local_sequences" | "local_database" | "ncbi_online";

export interface NCBIDatabaseOption {
  id: string;
  label: string;
  isNucleic: boolean;
}

export interface LocalBlastDatabase {
  id: string;
  name: string;
  path: string;
  isFastaSource: boolean;
  isNucleic: boolean;
  addedAt: string;
}

export interface BlastSettings {
  isOnlineEnabled: boolean;
  email: string;
  savedLocalDatabases: LocalBlastDatabase[];
}

export type BlastScoreTier = "under40" | "s40to50" | "s50to80" | "s80to200" | "over200";

export interface BlastHSP {
  id: string;
  num: number;
  bitScore: number;
  rawScore: number;
  evalue: number;
  identity: number;
  positive?: number;
  gaps: number;
  alignLen: number;
  queryFrom: number;
  queryTo: number;
  queryStrand?: string;
  queryFrame?: number;
  hitFrom: number;
  hitTo: number;
  hitStrand?: string;
  hitFrame?: number;
  qseq: string;
  hseq: string;
  midline: string;
}

export interface BlastHit {
  id: string;
  num: number;
  accession: string;
  sequenceID: string;
  title: string;
  length: number;
  taxID?: number;
  scientificName?: string;
  hsps: BlastHSP[];
}

export interface BlastQueryResult {
  id: string;
  sourceSequenceID?: string;
  queryID: string;
  queryTitle: string;
  queryLength: number;
  program: BlastProgram;
  programVersion: string;
  databaseLabel: string;
  isOnline: boolean;
  rid?: string;
  webResultURL?: string;
  hits: BlastHit[];
  searchMessage?: string;
  dbNumSequences?: number;
  dbTotalLength?: number;
  completedAt: string;
}

export interface BlastReport {
  id: string;
  workspaceID?: string;
  title: string;
  program: BlastProgram;
  mode: BlastExecutionMode;
  databaseLabel: string;
  createdAt: string;
  queries: BlastQueryResult[];
  localSubjectFASTA: Record<string, string>;
}

export const NCBI_NUCLEOTIDE_DATABASES: NCBIDatabaseOption[] = [
  { id: "core_nt", label: "Core nucleotide (core_nt)", isNucleic: true },
  { id: "nt", label: "Standard nr/nt (nt)", isNucleic: true },
  { id: "refseq_rna", label: "RefSeq RNA (refseq_rna)", isNucleic: true },
  { id: "refseq_select_rna", label: "RefSeq Select RNA", isNucleic: true },
  { id: "refseq_representative_genomes", label: "RefSeq Representative Genomes", isNucleic: true },
  { id: "est", label: "EST (est)", isNucleic: true }
];

export const NCBI_PROTEIN_DATABASES: NCBIDatabaseOption[] = [
  { id: "nr", label: "Non-redundant protein (nr)", isNucleic: false },
  { id: "refseq_protein", label: "RefSeq Protein (refseq_protein)", isNucleic: false },
  { id: "refseq_select_prot", label: "RefSeq Select Protein", isNucleic: false },
  { id: "swissprot", label: "UniProtKB/Swiss-Prot (swissprot)", isNucleic: false },
  { id: "pdb", label: "PDB Protein (pdb)", isNucleic: false }
];

export function blastDatabaseOptions(program: BlastProgram): NCBIDatabaseOption[] {
  const dbIsNucleic = program === "blastn" || program === "tblastn" || program === "tblastx";
  return dbIsNucleic ? NCBI_NUCLEOTIDE_DATABASES : NCBI_PROTEIN_DATABASES;
}

export function defaultBlastProgram(type: SequenceType): BlastProgram {
  return type === "dna" || type === "rna" ? "blastn" : "blastp";
}

const TIER_COLORS: Record<BlastScoreTier, string> = {
  under40: "#1F2937",
  s40to50: "#2563EB",
  s50to80: "#16A34A",
  s80to200: "#C026D3",
  over200: "#DC2626"
};

const TIER_LABELS: Record<BlastScoreTier, string> = {
  under40: "< 40",
  s40to50: "40-50",
  s50to80: "50-80",
  s80to200: "80-200",
  over200: ">= 200"
};

export function blastScoreTier(bitScore: number): BlastScoreTier {
  if (bitScore >= 200) return "over200";
  if (bitScore >= 80) return "s80to200";
  if (bitScore >= 50) return "s50to80";
  if (bitScore >= 40) return "s40to50";
  return "under40";
}

export function blastScoreTierColor(tier: BlastScoreTier): string {
  return TIER_COLORS[tier];
}

export function blastScoreTierLabel(tier: BlastScoreTier): string {
  return TIER_LABELS[tier];
}

export function formattedEValue(evalue: number): string {
  if (evalue === 0) return "0.0";
  if (evalue < 1e-3 || evalue >= 1e4) return evalue.toExponential(2);
  return evalue.toFixed(4);
}

export function hspPercentIdentity(hsp: BlastHSP): number {
  return (hsp.identity / Math.max(1, hsp.alignLen)) * 100.0;
}

export function hitMaxScore(hit: BlastHit): number {
  return hit.hsps.reduce((m, h) => Math.max(m, h.bitScore), 0);
}

export function hitBestEValue(hit: BlastHit): number {
  return hit.hsps.reduce((m, h) => Math.min(m, h.evalue), 10.0);
}

export function hitQueryCoverPercent(hit: BlastHit, queryLength: number): number {
  if (queryLength <= 0 || hit.hsps.length === 0) return 0;
  const intervals = hit.hsps
    .map((h) => [Math.min(h.queryFrom, h.queryTo), Math.max(h.queryFrom, h.queryTo)] as [number, number])
    .sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const merged: Array<[number, number]> = [];
  for (const iv of intervals) {
    const last = merged[merged.length - 1];
    if (last && iv[0] <= last[1] + 1) last[1] = Math.max(last[1], iv[1]);
    else merged.push([iv[0], iv[1]]);
  }
  const covered = merged.reduce((acc, iv) => acc + Math.max(0, iv[1] - iv[0] + 1), 0);
  return Math.min(100.0, (covered / queryLength) * 100.0);
}

function makeHSP(num: number, fields: {
  bitScore?: number; rawScore?: number; evalue?: number; identity?: number; positive?: number;
  gaps?: number; alignLen?: number; queryFrom?: number; queryTo?: number; queryStrand?: string;
  queryFrame?: number; hitFrom?: number; hitTo?: number; hitStrand?: string; hitFrame?: number;
  qseq?: string; hseq?: string; midline?: string;
}): BlastHSP {
  const alignLen = Math.max(1, fields.alignLen ?? (fields.qseq ?? "").length);
  return {
    id: uid("hsp"),
    num,
    bitScore: fields.bitScore ?? 0,
    rawScore: fields.rawScore ?? 0,
    evalue: fields.evalue ?? 10.0,
    identity: fields.identity ?? 0,
    positive: fields.positive,
    gaps: fields.gaps ?? 0,
    alignLen,
    queryFrom: fields.queryFrom ?? 1,
    queryTo: fields.queryTo ?? 1,
    queryStrand: fields.queryStrand,
    queryFrame: fields.queryFrame,
    hitFrom: fields.hitFrom ?? 1,
    hitTo: fields.hitTo ?? 1,
    hitStrand: fields.hitStrand,
    hitFrame: fields.hitFrame,
    qseq: fields.qseq ?? "",
    hseq: fields.hseq ?? "",
    midline: fields.midline ?? ""
  };
}

function sortHits(hits: BlastHit[]): BlastHit[] {
  return hits.sort((a, b) => hitMaxScore(b) - hitMaxScore(a) || hitBestEValue(a) - hitBestEValue(b));
}

export function parseBlastJSON2(
  jsonText: string,
  defaultProgram: BlastProgram,
  databaseLabel: string,
  isOnline: boolean,
  rid?: string,
  webResultURL?: string
): BlastQueryResult[] {
  const root = JSON.parse(jsonText) as {
    BlastOutput2?: Array<{ report?: {
      program?: string; version?: string;
      search_target?: { db?: string };
      results?: {
        search?: SearchBlock;
        bl2seq?: SearchBlock[];
      };
    } }>;
  };

  interface SearchBlock {
    query_id?: string; query_title?: string; query_len?: number;
    hits?: Array<{
      num?: number;
      description?: Array<{ id?: string; accession?: string; title?: string; taxid?: number; sciname?: string }>;
      len?: number;
      hsps?: Array<Record<string, unknown>>;
    }>;
    stat?: { db_num?: number; db_len?: number };
    message?: string;
  }

  const queries: BlastQueryResult[] = [];
  for (const entry of root.BlastOutput2 ?? []) {
    const report = entry.report;
    if (!report || !report.results) continue;
    const program: BlastProgram = (report.program ?? defaultProgram).toLowerCase() as BlastProgram;
    const version = report.version ?? program.toUpperCase();
    const resolvedDB = databaseLabel || report.search_target?.db || "Local";

    const blocks: SearchBlock[] = [];
    if (report.results.search) blocks.push(report.results.search);
    if (report.results.bl2seq) blocks.push(...report.results.bl2seq);

    for (const block of blocks) {
      const hits: BlastHit[] = (block.hits ?? []).map((h, idx) => {
        const desc = h.description?.[0];
        const rawSeqID = desc?.id ?? `Hit_${idx + 1}`;
        const rawTitle = desc?.title ?? rawSeqID;
        const rawAcc = desc?.accession ?? "";
        let cleanAcc: string;
        if (rawSeqID.startsWith("gnl|BL_ORD_ID|") || rawAcc === "" || !Number.isNaN(Number(rawAcc))) {
          cleanAcc = rawTitle.split(/\s+/)[0] ?? rawSeqID;
        } else {
          cleanAcc = rawAcc;
        }
        const hsps: BlastHSP[] = (h.hsps ?? []).map((sp, hIdx) => makeHSP(
          (sp.num as number) ?? hIdx + 1,
          {
            bitScore: sp.bit_score as number,
            rawScore: sp.score as number,
            evalue: sp.evalue as number,
            identity: sp.identity as number,
            positive: sp.positive as number | undefined,
            gaps: sp.gaps as number,
            alignLen: sp.align_len as number,
            queryFrom: sp.query_from as number,
            queryTo: sp.query_to as number,
            queryStrand: sp.query_strand as string | undefined,
            queryFrame: sp.query_frame as number | undefined,
            hitFrom: sp.hit_from as number,
            hitTo: sp.hit_to as number,
            hitStrand: sp.hit_strand as string | undefined,
            hitFrame: sp.hit_frame as number | undefined,
            qseq: sp.qseq as string,
            hseq: sp.hseq as string,
            midline: sp.midline as string
          }
        ));
        return {
          id: uid("hit"),
          num: h.num ?? idx + 1,
          accession: cleanAcc,
          sequenceID: rawSeqID,
          title: rawTitle,
          length: h.len ?? 0,
          taxID: desc?.taxid,
          scientificName: desc?.sciname,
          hsps
        };
      });

      queries.push({
        id: uid("bq"),
        queryID: block.query_id ?? `Query_${queries.length + 1}`,
        queryTitle: block.query_title ?? block.query_id ?? "Query",
        queryLength: Math.max(1, block.query_len ?? 1),
        program,
        programVersion: version,
        databaseLabel: resolvedDB,
        isOnline,
        rid,
        webResultURL,
        hits: sortHits(hits),
        searchMessage: block.message,
        dbNumSequences: block.stat?.db_num,
        dbTotalLength: block.stat?.db_len,
        completedAt: new Date().toISOString()
      });
    }
  }
  return queries;
}

export function parseBlastOutfmt6(
  text: string,
  program: BlastProgram,
  databaseLabel: string,
  queryLength = 1
): BlastQueryResult[] {
  const lines = text.replace(/\r\n?/g, "\n").split("\n").filter((l) => l.trim().length > 0 && !l.startsWith("#"));
  const hitsById = new Map<string, BlastHit>();
  const hitOrder: string[] = [];
  const queryId = "Query_1";

  for (const line of lines) {
    const f = line.split("\t");
    if (f.length < 12) continue;
    const [qseqid, sseqid, pident, length, mismatch, gapopen, qstart, qend, sstart, send, evalue, bitscore] = f;
    const hsp = makeHSP(1, {
      bitScore: Number(bitscore),
      rawScore: Math.round(Number(bitscore)),
      evalue: Number(evalue),
      identity: Math.round((Number(pident) / 100) * Number(length)),
      gaps: Number(gapopen),
      alignLen: Number(length),
      queryFrom: Number(qstart),
      queryTo: Number(qend),
      hitFrom: Number(sstart),
      hitTo: Number(send)
    });
    if (!hitsById.has(sseqid)) {
      hitsById.set(sseqid, {
        id: uid("hit"),
        num: hitOrder.length + 1,
        accession: sseqid,
        sequenceID: sseqid,
        title: sseqid,
        length: Math.max(1, Math.max(Number(sstart), Number(send))),
        hsps: []
      });
      hitOrder.push(sseqid);
    }
    hitsById.get(sseqid)!.hsps.push(hsp);
  }

  const hits = sortHits(hitOrder.map((id) => hitsById.get(id)!));
  return [{
    id: uid("bq"),
    queryID: queryId,
    queryTitle: queryId,
    queryLength: Math.max(1, queryLength),
    program,
    programVersion: program.toUpperCase(),
    databaseLabel,
    isOnline: false,
    hits,
    completedAt: new Date().toISOString()
  }];
}

export function parseBlastXML(
  xmlText: string,
  defaultProgram: BlastProgram,
  databaseLabel: string,
  isOnline: boolean,
  rid?: string,
  webResultURL?: string
): BlastQueryResult[] {
  const clean = xmlText.replace(/\r\n?/g, "\n");
  const programMatch = clean.match(/<BlastOutput_program>([^<]+)<\/BlastOutput_program>/);
  const versionMatch = clean.match(/<BlastOutput_version>([^<]+)<\/BlastOutput_version>/);
  const dbMatch = clean.match(/<BlastOutput_db>([^<]+)<\/BlastOutput_db>/);
  const program: BlastProgram = (programMatch?.[1] ?? defaultProgram).toLowerCase() as BlastProgram;

  const iterationRe = /<Iteration>([\s\S]*?)<\/Iteration>/g;
  const queries: BlastQueryResult[] = [];
  let match: RegExpExecArray | null;
  while ((match = iterationRe.exec(clean)) !== null) {
    const body = match[1];
    const grab = (tag: string) => body.match(new RegExp(`<${tag}>([\\s\\S]*?)<\\/${tag}>`))?.[1].trim();
    const queryID = grab("Iteration_query-ID") ?? `Query_${queries.length + 1}`;
    const queryTitle = grab("Iteration_query-def") ?? queryID;
    const queryLen = Number(grab("Iteration_query-len") ?? 1);

    const hits: BlastHit[] = [];
    const hitRe = /<Hit>([\s\S]*?)<\/Hit>/g;
    let hm: RegExpExecArray | null;
    while ((hm = hitRe.exec(body)) !== null) {
      const hb = hm[1];
      const hgrab = (tag: string) => hb.match(new RegExp(`<${tag}>([\\s\\S]*?)<\\/${tag}>`))?.[1].trim();
      const hitID = hgrab("Hit_id") ?? "";
      const hitDef = hgrab("Hit_def") ?? hitID;
      const hitAcc = hgrab("Hit_accession") ?? (hitDef.split(/\s+/)[0] ?? hitID);
      const hitLen = Number(hgrab("Hit_len") ?? 0);
      const hsps: BlastHSP[] = [];
      const hspRe = /<Hsp>([\s\S]*?)<\/Hsp>/g;
      let sp: RegExpExecArray | null;
      let spNum = 0;
      while ((sp = hspRe.exec(hb)) !== null) {
        spNum += 1;
        const sb = sp[1];
        const sgrab = (tag: string) => sb.match(new RegExp(`<${tag}>([\\s\\S]*?)<\\/${tag}>`))?.[1];
        const qFrom = Number(sgrab("Hsp_query-from") ?? 1);
        const qTo = Number(sgrab("Hsp_query-to") ?? 1);
        const hFrom = Number(sgrab("Hsp_hit-from") ?? 1);
        const hTo = Number(sgrab("Hsp_hit-to") ?? 1);
        hsps.push(makeHSP(spNum, {
          bitScore: Number(sgrab("Hsp_bit-score") ?? 0),
          rawScore: Number(sgrab("Hsp_score") ?? 0),
          evalue: Number(sgrab("Hsp_evalue") ?? 10),
          identity: Number(sgrab("Hsp_identity") ?? 0),
          positive: sgrab("Hsp_positive") != null ? Number(sgrab("Hsp_positive")) : undefined,
          gaps: Number(sgrab("Hsp_gaps") ?? 0),
          alignLen: Number(sgrab("Hsp_align-len") ?? 1),
          queryFrom: qFrom,
          queryTo: qTo,
          queryStrand: qTo >= qFrom ? "Plus" : "Minus",
          queryFrame: sgrab("Hsp_query-frame") != null ? Number(sgrab("Hsp_query-frame")) : undefined,
          hitFrom: hFrom,
          hitTo: hTo,
          hitStrand: hTo >= hFrom ? "Plus" : "Minus",
          hitFrame: sgrab("Hsp_hit-frame") != null ? Number(sgrab("Hsp_hit-frame")) : undefined,
          qseq: sgrab("Hsp_qseq") ?? "",
          hseq: sgrab("Hsp_hseq") ?? "",
          midline: sgrab("Hsp_midline") ?? ""
        }));
      }
      hits.push({
        id: uid("hit"),
        num: Number(hgrab("Hit_num") ?? hits.length + 1),
        accession: hitAcc,
        sequenceID: hitID,
        title: hitDef || hitID,
        length: hitLen,
        hsps
      });
    }

    queries.push({
      id: uid("bq"),
      queryID,
      queryTitle,
      queryLength: Math.max(1, queryLen),
      program,
      programVersion: versionMatch?.[1] ?? program.toUpperCase(),
      databaseLabel: databaseLabel || dbMatch?.[1] || "Local",
      isOnline,
      rid,
      webResultURL,
      hits: sortHits(hits),
      searchMessage: grab("Iteration_message"),
      completedAt: new Date().toISOString()
    });
  }
  return queries;
}

function cleanTSV(s: string): string {
  return s.replace(/\t/g, " ").replace(/\r/g, " ").replace(/\n/g, " ");
}

export function blastToTSV(queries: BlastQueryResult[]): string {
  const header = "Query\tSubject_Accession\tSubject_Title\tPer_Ident\tAlign_Len\tGaps\tQuery_Start\tQuery_End\tSubject_Start\tSubject_End\tE_Value\tBit_Score\tQuery_Cover_Pct";
  const rows: string[] = [header];
  for (const q of queries) {
    for (const hit of q.hits) {
      const cov = hitQueryCoverPercent(hit, q.queryLength).toFixed(1);
      for (const hsp of hit.hsps) {
        rows.push([
          cleanTSV(q.queryTitle),
          cleanTSV(hit.accession),
          cleanTSV(hit.title),
          hspPercentIdentity(hsp).toFixed(2),
          hsp.alignLen.toFixed(0),
          hsp.gaps.toFixed(0),
          hsp.queryFrom.toFixed(0),
          hsp.queryTo.toFixed(0),
          hsp.hitFrom.toFixed(0),
          hsp.hitTo.toFixed(0),
          formattedEValue(hsp.evalue),
          hsp.bitScore.toFixed(1),
          cov
        ].join("\t"));
      }
    }
  }
  return rows.join("\n") + "\n";
}

export function blastToPairwiseText(queries: BlastQueryResult[]): string {
  const out: string[] = [];
  for (const q of queries) {
    out.push("========================================================================");
    out.push(`${q.programVersion}  |  Database: ${q.databaseLabel}`);
    out.push(`Query: ${q.queryTitle}  (Length = ${q.queryLength})`);
    if (q.rid) out.push(`RID: ${q.rid}`);
    out.push(`Hits: ${q.hits.length}`);
    out.push("========================================================================\n");
    if (q.hits.length === 0) {
      out.push(q.searchMessage ?? "No significant similarity found.\n");
      continue;
    }
    for (const hit of q.hits) {
      out.push(`>${hit.accession} ${hit.title}`);
      out.push(`Length=${hit.length}  Max Score=${hitMaxScore(hit).toFixed(1)}  Query Cover=${hitQueryCoverPercent(hit, q.queryLength).toFixed(0)}%  E-value=${formattedEValue(hitBestEValue(hit))}\n`);
      for (const hsp of hit.hsps) {
        let stats = ` Score = ${hsp.bitScore.toFixed(1)} bits (${hsp.rawScore}),  Expect = ${formattedEValue(hsp.evalue)}\n`;
        stats += ` Identities = ${hsp.identity}/${hsp.alignLen} (${hspPercentIdentity(hsp).toFixed(0)}%)`;
        if (hsp.positive != null) stats += `, Positives = ${hsp.positive}/${hsp.alignLen} (${((hsp.positive / hsp.alignLen) * 100).toFixed(0)}%)`;
        stats += `, Gaps = ${hsp.gaps}/${hsp.alignLen} (${((hsp.gaps / hsp.alignLen) * 100).toFixed(0)}%)`;
        out.push(stats);
        out.push("");
        out.push(hspFormattedPairwiseText(hsp));
      }
    }
  }
  return out.join("\n");
}

export function hspFormattedPairwiseText(hsp: BlastHSP, lineWidth = 60): string {
  const q = hsp.qseq;
  const m = hsp.midline;
  const h = hsp.hseq;
  const total = Math.max(q.length, h.length);
  if (total === 0) return "";
  const w = Math.max(20, lineWidth);
  const lines: string[] = [];
  for (let idx = 0; idx < total; idx += w) {
    const qSlice = q.slice(idx, idx + w);
    const mSlice = m.slice(idx, idx + w);
    const hSlice = h.slice(idx, idx + w);
    lines.push(`Query  ${qSlice}`);
    lines.push(`              ${mSlice}`);
    lines.push(`Sbjct  ${hSlice}`);
    lines.push("");
  }
  return lines.join("\n");
}

function escapeXML(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

export function renderBlastGraphicSummarySVG(query: BlastQueryResult, width = 980): string {
  const leftMargin = 200.0;
  const rightMargin = 40.0;
  const plotW = Math.max(320.0, width - leftMargin - rightMargin);
  const qLen = Math.max(1, query.queryLength);
  const displayHits = query.hits.slice(0, 60);
  const rowH = 18.0;
  const topY = 98.0;
  const totalH = Math.max(200.0, topY + Math.max(1, displayHits.length) * rowH + 36.0);
  const fmt = (v: number) => v.toFixed(1);

  const svg: string[] = [];
  svg.push('<?xml version="1.0" encoding="UTF-8"?>');
  svg.push(`<svg xmlns="http://www.w3.org/2000/svg" width="${Math.round(width)}" height="${Math.round(totalH)}" viewBox="0 0 ${Math.round(width)} ${Math.round(totalH)}">`);
  svg.push('<rect width="100%" height="100%" fill="#FFFFFF"/>');
  svg.push("<style>text { font-family: Arial, sans-serif; }</style>");
  svg.push(`<text x="20" y="24" font-size="14" font-weight="bold" fill="#111827">BLAST Graphic Summary: ${escapeXML(query.queryTitle)} (${qLen} bp)</text>`);

  const legendW = plotW / 5.0;
  const tiers: BlastScoreTier[] = ["under40", "s40to50", "s50to80", "s80to200", "over200"];
  tiers.forEach((tier, idx) => {
    const lx = leftMargin + idx * legendW;
    svg.push(`<rect x="${fmt(lx)}" y="34" width="${fmt(legendW - 4)}" height="14" rx="3" fill="${TIER_COLORS[tier]}"/>`);
    svg.push(`<text x="${fmt(lx + (legendW - 4) / 2)}" y="44.5" font-size="10" font-weight="bold" text-anchor="middle" fill="#FFFFFF">${TIER_LABELS[tier]}</text>`);
  });

  svg.push('<text x="20" y="76" font-size="11" font-weight="bold" fill="#991B1B">Query</text>');
  svg.push(`<rect x="${fmt(leftMargin)}" y="64" width="${fmt(plotW)}" height="12" rx="3" fill="#DC2626"/>`);
  for (let i = 0; i <= 5; i++) {
    const pos = i === 0 ? 1 : Math.round((qLen * i) / 5);
    const tx = leftMargin + (pos / qLen) * plotW;
    svg.push(`<line x1="${fmt(tx)}" y1="76" x2="${fmt(tx)}" y2="82" stroke="#6B7280" stroke-width="1"/>`);
    svg.push(`<text x="${fmt(tx)}" y="91" font-size="9.5" text-anchor="middle" fill="#4B5563">${pos}</text>`);
  }

  displayHits.forEach((hit, idx) => {
    const y = topY + idx * rowH;
    svg.push(`<text x="20" y="${fmt(y + 10)}" font-size="10.5" fill="#1F2937">${escapeXML(hit.accession.slice(0, 24))}</text>`);
    const intervals = hit.hsps.map((h) => ({
      lo: Math.min(h.queryFrom, h.queryTo),
      hi: Math.max(h.queryFrom, h.queryTo),
      color: TIER_COLORS[blastScoreTier(h.bitScore)]
    }));
    if (intervals.length > 1) {
      const minQ = Math.min(...intervals.map((iv) => iv.lo));
      const maxQ = Math.max(...intervals.map((iv) => iv.hi));
      svg.push(`<line x1="${fmt(leftMargin + ((minQ - 1) / qLen) * plotW)}" y1="${fmt(y + 6)}" x2="${fmt(leftMargin + (maxQ / qLen) * plotW)}" y2="${fmt(y + 6)}" stroke="#9CA3AF" stroke-width="1.2"/>`);
    }
    for (const iv of intervals) {
      const x1 = leftMargin + (Math.max(0, iv.lo - 1) / qLen) * plotW;
      const x2 = leftMargin + (Math.min(qLen, iv.hi) / qLen) * plotW;
      const w = Math.max(4.0, x2 - x1);
      svg.push(`<rect x="${fmt(x1)}" y="${fmt(y + 1)}" width="${fmt(w)}" height="10" rx="2.5" fill="${iv.color}"/>`);
    }
  });

  svg.push("</svg>");
  return svg.join("\n") + "\n";
}
