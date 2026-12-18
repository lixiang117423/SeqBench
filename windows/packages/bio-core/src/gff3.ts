import { uid } from "./models";

export type GeneStructureFeatureKind = "CDS" | "five_prime_UTR" | "three_prime_UTR" | "exon";

export interface GeneStructureSegment {
  kind: GeneStructureFeatureKind;
  relativeStart: number;
  relativeEnd: number;
  genomicStart: number;
  genomicEnd: number;
  phase?: number;
}

export interface GeneStructureIntron {
  start: number;
  end: number;
}

export interface GeneStructureRecord {
  geneID: string;
  transcriptID: string;
  seqid: string;
  strand: string;
  genomicStart: number;
  genomicEnd: number;
  geneLength: number;
  segments: GeneStructureSegment[];
  introns: GeneStructureIntron[];
  exonCount: number;
  cdsLength: number;
}

export interface GFF3ParseResult {
  sourceFileName: string;
  totalGenesParsed: number;
  records: GeneStructureRecord[];
  recordsByNormalizedKey: Record<string, GeneStructureRecord>;
}

interface RawFeature {
  seqid: string;
  type: string;
  start: number;
  end: number;
  strand: string;
  phase?: number;
  id: string;
  parents: string[];
  name: string;
}

export class GFF3ParseError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "GFF3ParseError";
  }
}

function stripPrefix(raw: string): string {
  let s = raw;
  for (const prefix of ["gene:", "transcript:", "mRNA:", "mrna:", "CDS:", "cds:", "protein:"]) {
    if (s.startsWith(prefix)) s = s.slice(prefix.length);
  }
  return s;
}

function baseGeneID(id: string): string {
  const dot = id.match(/\.(?:p|t)?\d+$/);
  if (dot) return id.slice(0, dot.index);
  const dash = id.match(/-[PpTt]\d+$/);
  if (dash) return id.slice(0, dash.index);
  return id;
}

export function candidateLookupKeys(rawName: string): string[] {
  const trimmed = rawName.trim();
  if (trimmed.length === 0) return [];
  const firstToken = trimmed.split(/[\s\t|]/)[0] ?? trimmed;
  const candidates: string[] = [];
  const seen = new Set<string>();
  const push = (s: string) => {
    const k = s.trim().toLowerCase();
    if (k.length > 0 && !seen.has(k)) {
      seen.add(k);
      candidates.push(k);
    }
  };

  for (const base of [trimmed, firstToken, stripPrefix(trimmed), stripPrefix(firstToken)]) {
    push(base);
    if (base.includes("_")) {
      for (const part of base.split("_")) {
        if (part.length >= 5) {
          push(part);
          push(baseGeneID(part));
        }
      }
    }
    push(baseGeneID(base));
  }
  return candidates;
}

function parseAttributes(raw: string): Record<string, string> {
  const dict: Record<string, string> = {};
  for (const item of raw.split(";")) {
    const trimmed = item.trim();
    if (trimmed.length === 0) continue;
    const eq = trimmed.indexOf("=");
    if (eq < 0) continue;
    const key = trimmed.slice(0, eq);
    let val = trimmed.slice(eq + 1);
    try {
      val = decodeURIComponent(val);
    } catch {
      // keep raw value if percent-decoding fails
    }
    dict[key] = val;
  }
  return dict;
}

function mergeIntervals(intervals: Array<[number, number]>): Array<[number, number]> {
  const sorted = intervals.slice().sort((a, b) => a[0] - b[0]);
  const merged: Array<[number, number]> = [];
  for (const iv of sorted) {
    const last = merged[merged.length - 1];
    if (last && iv[0] <= last[1]) last[1] = Math.max(last[1], iv[1]);
    else merged.push([iv[0], iv[1]]);
  }
  return merged;
}

export function parseGFF3(text: string, sourceFileName = "annotations.gff3", filterIDs?: Set<string>): GFF3ParseResult {
  const normalizedFilter = filterIDs
    ? new Set(Array.from(filterIDs).flatMap((id) => candidateLookupKeys(id)))
    : undefined;

  const transcriptMeta = new Map<string, { geneID: string; seqid: string; strand: string; start: number; end: number; name: string }>();
  const geneMeta = new Map<string, { seqid: string; strand: string; start: number; end: number; name: string }>();
  const childrenByParent = new Map<string, RawFeature[]>();

  for (const rawLine of text.replace(/\r\n?/g, "\n").split("\n")) {
    if (rawLine.startsWith("##FASTA")) break;
    if (rawLine.length === 0 || rawLine.startsWith("#")) continue;
    const cols = rawLine.split("\t");
    if (cols.length < 9) continue;

    const featureType = cols[2];
    const lowerType = featureType.toLowerCase();
    const isGene = lowerType === "gene" || lowerType === "pseudogene" || lowerType === "ncrna_gene";
    const isTranscript = lowerType === "mrna" || lowerType === "transcript" || lowerType === "primary_transcript";
    const isSubFeature = lowerType === "cds" || lowerType === "exon"
      || lowerType === "five_prime_utr" || lowerType === "three_prime_utr"
      || lowerType === "5_prime_utr" || lowerType === "3_prime_utr"
      || lowerType === "utr5" || lowerType === "utr3";

    if (!isGene && !isTranscript && !isSubFeature) continue;
    const start = Number(cols[3]);
    const end = Number(cols[4]);
    if (!Number.isFinite(start) || !Number.isFinite(end)) continue;

    const seqid = cols[0];
    const strand = cols[6] === "-" ? "-" : "+";
    const phase = Number.isFinite(Number(cols[7])) ? Number(cols[7]) : undefined;
    const attrs = parseAttributes(cols[8]);
    const featID = attrs["ID"] ?? "";
    const featName = attrs["Name"] ?? attrs["gene_id"] ?? attrs["transcript_id"] ?? "";
    const parents = (attrs["Parent"] ?? "")
      .split(",")
      .map((p) => stripPrefix(p.trim()))
      .filter((p) => p.length > 0);

    const cleanID = stripPrefix(featID);
    if (isGene && cleanID.length > 0) {
      geneMeta.set(cleanID, { seqid, strand, start: Math.min(start, end), end: Math.max(start, end), name: stripPrefix(featName) });
    } else if (isTranscript && cleanID.length > 0) {
      const gID = parents[0] ?? cleanID;
      transcriptMeta.set(cleanID, { geneID: gID, seqid, strand, start: Math.min(start, end), end: Math.max(start, end), name: stripPrefix(featName) });
    } else if (isSubFeature) {
      const raw: RawFeature = {
        seqid, type: lowerType, start: Math.min(start, end), end: Math.max(start, end),
        strand, phase, id: cleanID, parents, name: stripPrefix(featName)
      };
      for (const p of parents) {
        const list = childrenByParent.get(p) ?? [];
        list.push(raw);
        childrenByParent.set(p, list);
      }
    }
  }

  for (const [parentID, feats] of childrenByParent) {
    if (transcriptMeta.has(parentID)) continue;
    const first = feats[0];
    if (!first) continue;
    const minS = Math.min(...feats.map((f) => f.start));
    const maxE = Math.max(...feats.map((f) => f.end));
    const gID = geneMeta.has(parentID) ? parentID : baseGeneID(parentID);
    transcriptMeta.set(parentID, { geneID: gID, seqid: first.seqid, strand: first.strand, start: minS, end: maxE, name: parentID });
  }

  const records: GeneStructureRecord[] = [];
  const byKey: Record<string, GeneStructureRecord> = {};
  const canonicalByGene = new Map<string, GeneStructureRecord>();

  for (const [tID, meta] of transcriptMeta) {
    const feats = childrenByParent.get(tID) ?? [];
    if (feats.length === 0) continue;

    if (normalizedFilter) {
      const keys = new Set([
        ...candidateLookupKeys(tID),
        ...candidateLookupKeys(meta.geneID),
        ...(meta.name.length > 0 ? candidateLookupKeys(meta.name) : [])
      ]);
      if (Array.from(keys).every((k) => !normalizedFilter.has(k))) continue;
    }

    const allStarts = feats.map((f) => f.start);
    const allEnds = feats.map((f) => f.end);
    const gStart = Math.min(meta.start, ...allStarts);
    const gEnd = Math.max(meta.end, ...allEnds);
    const spanLen = Math.max(1, gEnd - gStart + 1);
    const isMinus = meta.strand === "-";

    const toRelative = (s: number, e: number): [number, number] => {
      if (isMinus) return [Math.max(0, gEnd - e), Math.max(0, gEnd - s + 1)];
      return [Math.max(0, s - gStart), Math.max(0, e - gStart + 1)];
    };

    const cdsSegs: GeneStructureSegment[] = [];
    const utrSegs: GeneStructureSegment[] = [];
    const exonSegs: GeneStructureSegment[] = [];

    for (const f of feats) {
      const [rs, re] = toRelative(f.start, f.end);
      if (f.type === "cds") {
        cdsSegs.push({ kind: "CDS", relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end, phase: f.phase });
      } else if (f.type === "five_prime_utr" || f.type === "5_prime_utr" || f.type === "utr5") {
        utrSegs.push({ kind: "five_prime_UTR", relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end });
      } else if (f.type === "three_prime_utr" || f.type === "3_prime_utr" || f.type === "utr3") {
        utrSegs.push({ kind: "three_prime_UTR", relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end });
      } else if (f.type === "exon") {
        exonSegs.push({ kind: "exon", relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end });
      }
    }

    const sortSeg = (a: GeneStructureSegment, b: GeneStructureSegment) => a.relativeStart - b.relativeStart;
    cdsSegs.sort(sortSeg);
    utrSegs.sort(sortSeg);
    exonSegs.sort(sortSeg);

    if (utrSegs.length === 0 && cdsSegs.length > 0 && exonSegs.length > 0) {
      const cdsMin = Math.min(...cdsSegs.map((s) => s.relativeStart));
      const cdsMax = Math.max(...cdsSegs.map((s) => s.relativeEnd));
      for (const ex of exonSegs) {
        if (ex.relativeStart < cdsMin) {
          const uEnd = Math.min(ex.relativeEnd, cdsMin);
          if (uEnd > ex.relativeStart) {
            utrSegs.push({ kind: "five_prime_UTR", relativeStart: ex.relativeStart, relativeEnd: uEnd, genomicStart: ex.genomicStart, genomicEnd: ex.genomicEnd });
          }
        }
        if (ex.relativeEnd > cdsMax) {
          const uStart = Math.max(ex.relativeStart, cdsMax);
          if (ex.relativeEnd > uStart) {
            utrSegs.push({ kind: "three_prime_UTR", relativeStart: uStart, relativeEnd: ex.relativeEnd, genomicStart: ex.genomicStart, genomicEnd: ex.genomicEnd });
          }
        }
      }
    }

    const displaySegments = cdsSegs.length === 0
      ? exonSegs
      : [...utrSegs, ...cdsSegs].sort(sortSeg);

    const intronSource = exonSegs.length === 0 ? cdsSegs : exonSegs;
    const blocks = mergeIntervals(intronSource.map((s) => [s.relativeStart, s.relativeEnd] as [number, number]));
    const introns: GeneStructureIntron[] = [];
    if (blocks.length > 1) {
      for (let i = 0; i < blocks.length - 1; i++) {
        const s = blocks[i][1];
        const e = blocks[i + 1][0];
        if (e > s) introns.push({ start: s, end: e });
      }
    }

    const cdsLen = cdsSegs.reduce((acc, s) => acc + (s.relativeEnd - s.relativeStart), 0);
    const exonCount = Math.max(blocks.length, cdsSegs.length);

    const record: GeneStructureRecord = {
      geneID: meta.geneID,
      transcriptID: tID,
      seqid: meta.seqid,
      strand: meta.strand,
      genomicStart: gStart,
      genomicEnd: gEnd,
      geneLength: spanLen,
      segments: displaySegments,
      introns,
      exonCount,
      cdsLength: cdsLen
    };
    records.push(record);

    const index = (key: string) => {
      const existing = byKey[key];
      if (!existing || record.cdsLength > existing.cdsLength) byKey[key] = record;
    };
    for (const key of candidateLookupKeys(tID)) index(key);
    if (meta.name.length > 0) for (const key of candidateLookupKeys(meta.name)) index(key);

    const gKey = meta.geneID.toLowerCase();
    const existing = canonicalByGene.get(gKey);
    if (!existing || record.cdsLength > existing.cdsLength) canonicalByGene.set(gKey, record);
  }

  for (const canonical of canonicalByGene.values()) {
    for (const key of candidateLookupKeys(canonical.geneID)) byKey[key] = canonical;
    const gm = geneMeta.get(canonical.geneID);
    if (gm && gm.name.length > 0) {
      for (const key of candidateLookupKeys(gm.name)) {
        if (!byKey[key]) byKey[key] = canonical;
      }
    }
  }

  if (records.length === 0) throw new GFF3ParseError("No valid exon/CDS gene models were found in the GFF3 file.");

  records.sort((a, b) => a.transcriptID.localeCompare(b.transcriptID));
  return {
    sourceFileName,
    totalGenesParsed: canonicalByGene.size,
    records,
    recordsByNormalizedKey: byKey
  };
}

export function matchGFF3Record(sequenceName: string, result: GFF3ParseResult): GeneStructureRecord | undefined {
  for (const key of candidateLookupKeys(sequenceName)) {
    if (result.recordsByNormalizedKey[key]) return result.recordsByNormalizedKey[key];
  }
  return undefined;
}
