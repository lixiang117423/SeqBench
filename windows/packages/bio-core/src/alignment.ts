import {
  AlignmentEngine,
  AlignmentResult,
  AlignmentStatistics,
  ColumnLogoProfile,
  LogoLetter,
  SequenceRecord,
  SequenceType,
  isNucleic,
  uid,
  ungapped
} from "./models";

const STANDARD_NUCLEIC = new Set(["A", "C", "G", "T", "U"]);
const STANDARD_PROTEIN = new Set("ACDEFGHIKLMNPQRSTVWY".split(""));

const STRONG_GROUPS = ["STA", "NEQK", "NHQK", "NDEQ", "QHRK", "MILV", "MILF", "HY", "FYW"].map((g) => new Set(g.split("")));
const WEAK_GROUPS = ["CSA", "ATV", "SAG", "STNK", "STPA", "SGND", "SNDEQK", "NDEQHK", "NEQHRK", "FVLIM", "HFY"].map(
  (g) => new Set(g.split(""))
);

export function iupacCodeForBases(bases: Set<string>): string {
  const expanded = new Set<string>();
  for (const ch of bases) {
    switch (ch) {
      case "A": expanded.add("A"); break;
      case "C": expanded.add("C"); break;
      case "G": expanded.add("G"); break;
      case "T": case "U": expanded.add("T"); break;
      case "R": expanded.add("A"); expanded.add("G"); break;
      case "Y": expanded.add("C"); expanded.add("T"); break;
      case "S": expanded.add("G"); expanded.add("C"); break;
      case "W": expanded.add("A"); expanded.add("T"); break;
      case "K": expanded.add("G"); expanded.add("T"); break;
      case "M": expanded.add("A"); expanded.add("C"); break;
      case "B": ["C", "G", "T"].forEach((b) => expanded.add(b)); break;
      case "D": ["A", "G", "T"].forEach((b) => expanded.add(b)); break;
      case "H": ["A", "C", "T"].forEach((b) => expanded.add(b)); break;
      case "V": ["A", "C", "G"].forEach((b) => expanded.add(b)); break;
      default: ["A", "C", "G", "T"].forEach((b) => expanded.add(b)); break;
    }
  }
  const key = Array.from(expanded).sort().join("");
  const map: Record<string, string> = {
    A: "A", C: "C", G: "G", T: "T",
    AG: "R", CT: "Y", CG: "S", AT: "W", GT: "K", AC: "M",
    CGT: "B", AGT: "D", ACT: "H", ACG: "V", ACGT: "N"
  };
  return map[key] ?? (expanded.size === 0 ? "-" : "N");
}

export function computeAlignmentStatistics(sequences: SequenceRecord[], type: SequenceType): AlignmentStatistics {
  if (sequences.length === 0) {
    return {
      alignmentLength: 0,
      consensus: "",
      iupacConsensus: "",
      isColumnConserved: [],
      conservationScores: [],
      clustalSymbols: "",
      identicalColumns: 0,
      variableColumns: 0,
      identityPercentage: 0,
      logoColumns: []
    };
  }

  const nSeq = sequences.length;
  const maxLen = Math.max(...sequences.map((s) => s.rawSequence.length));
  const nuc = isNucleic(type);
  const maxBits = nuc ? Math.log2(4) : Math.log2(20);
  const validAlphabet = nuc ? STANDARD_NUCLEIC : STANDARD_PROTEIN;

  let consensus = "";
  let iupacConsensus = "";
  let clustalSymbols = "";
  const isColumnConserved: boolean[] = [];
  const conservationScores: number[] = [];
  const logoColumns: ColumnLogoProfile[] = [];
  let identicalColumns = 0;

  for (let col = 0; col < maxLen; col++) {
    const counts = new Map<string, number>();
    const logoCounts = new Map<string, number>();
    const uniqueNonGap = new Set<string>();
    let nonGapCount = 0;
    let validLogoCount = 0;

    for (let row = 0; row < nSeq; row++) {
      const ch = sequences[row].rawSequence[col] ?? "-";
      if (ch !== "-") {
        counts.set(ch, (counts.get(ch) ?? 0) + 1);
        nonGapCount++;
        uniqueNonGap.add(ch);
        if (validAlphabet.has(ch)) {
          logoCounts.set(ch, (logoCounts.get(ch) ?? 0) + 1);
          validLogoCount++;
        }
      }
    }

    if (nonGapCount === 0) {
      consensus += "-";
      iupacConsensus += "-";
      isColumnConserved.push(false);
      conservationScores.push(0);
      clustalSymbols += " ";
      logoColumns.push({ totalBits: 0, maxBits, occupancy: 0, letters: [] });
      continue;
    }

    if (validLogoCount === 0) {
      logoColumns.push({ totalBits: 0, maxBits, occupancy: 0, letters: [] });
    } else {
      const occupancy = validLogoCount / nSeq;
      let entropy = 0;
      for (const cnt of logoCounts.values()) {
        const p = cnt / validLogoCount;
        if (p > 0) entropy -= p * Math.log2(p);
      }
      const totalBits = Math.max(0, occupancy * Math.max(0, maxBits - entropy));
      const letters: LogoLetter[] = [];
      for (const [symbol, cnt] of logoCounts.entries()) {
        const pValid = cnt / validLogoCount;
        letters.push({
          symbol,
          frequency: cnt / nSeq,
          bits: pValid * totalBits
        });
      }
      letters.sort((a, b) => {
        if (Math.abs(a.bits - b.bits) > 1e-12) return a.bits - b.bits;
        if (Math.abs(a.frequency - b.frequency) > 1e-12) return a.frequency - b.frequency;
        return a.symbol.localeCompare(b.symbol);
      });
      logoColumns.push({ totalBits, maxBits, occupancy, letters });
    }

    let topChar = "-";
    let topCount = -1;
    for (const [ch, cnt] of counts.entries()) {
      if (cnt > topCount || (cnt === topCount && ch < topChar)) {
        topChar = ch;
        topCount = cnt;
      }
    }
    const score = topCount / nSeq;
    const isConserved = nonGapCount === nSeq && uniqueNonGap.size === 1;
    consensus += topChar;
    iupacConsensus += nuc ? iupacCodeForBases(uniqueNonGap) : topChar;
    isColumnConserved.push(isConserved);
    conservationScores.push(score);

    if (isConserved) {
      identicalColumns++;
      clustalSymbols += "*";
    } else if (!nuc && nonGapCount === nSeq) {
      const subsetOf = (g: Set<string>) => Array.from(uniqueNonGap).every((c) => g.has(c));
      if (STRONG_GROUPS.some(subsetOf)) clustalSymbols += ":";
      else if (WEAK_GROUPS.some(subsetOf)) clustalSymbols += ".";
      else clustalSymbols += " ";
    } else if (score >= 0.8) {
      clustalSymbols += ":";
    } else if (score >= 0.5) {
      clustalSymbols += ".";
    } else {
      clustalSymbols += " ";
    }
  }

  return {
    alignmentLength: maxLen,
    consensus,
    iupacConsensus,
    isColumnConserved,
    conservationScores,
    clustalSymbols,
    identicalColumns,
    variableColumns: Math.max(0, maxLen - identicalColumns),
    identityPercentage: maxLen > 0 ? (identicalColumns / maxLen) * 100 : 0,
    logoColumns
  };
}

export function createAlignmentResult(params: {
  id?: string;
  name: string;
  engine: AlignmentEngine;
  sequenceType?: SequenceType;
  sequences: SequenceRecord[];
  commandLine?: string;
  stderrLog?: string;
}): AlignmentResult {
  const seqType = params.sequenceType ?? params.sequences[0]?.type ?? "dna";
  return {
    id: params.id ?? uid("aln"),
    name: params.name,
    engine: params.engine,
    createdAt: new Date().toISOString(),
    sequenceType: seqType,
    sequences: params.sequences,
    commandLine: params.commandLine ?? "",
    stderrLog: params.stderrLog ?? "",
    statistics: computeAlignmentStatistics(params.sequences, seqType)
  };
}

export function createUnalignedWorkspace(name: string, sequences: SequenceRecord[]): AlignmentResult {
  const maxLen = Math.max(0, ...sequences.map((s) => s.rawSequence.length));
  const allEqual = sequences.every((s) => s.rawSequence.length === maxLen);
  const hasGap = sequences.some((s) => s.rawSequence.includes("-"));
  const engine: AlignmentEngine = allEqual && hasGap && sequences.length >= 2 ? "mafftAuto" : "unaligned";
  const padded = sequences.map((s) =>
    s.rawSequence.length === maxLen
      ? s
      : { ...s, rawSequence: s.rawSequence + "-".repeat(maxLen - s.rawSequence.length) }
  );
  return createAlignmentResult({ name, engine, sequences: padded });
}

// MARK: - 成对相似度矩阵

export interface PairwiseCell {
  comparedSites: number;
  identicalSites: number;
  diffCount: number;
  identityPercent: number;
}

export interface PairwiseMatrix {
  sequenceNames: string[];
  cells: PairwiseCell[][];
}

export function computePairwiseMatrix(alignment: AlignmentResult): PairwiseMatrix {
  const n = alignment.sequences.length;
  const len = alignment.statistics.alignmentLength;
  const names = alignment.sequences.map((s) => s.name);
  const cells: PairwiseCell[][] = Array.from({ length: n }, () =>
    Array.from({ length: n }, () => ({ comparedSites: 0, identicalSites: 0, diffCount: 0, identityPercent: 100 }))
  );

  for (let i = 0; i < n; i++) {
    const si = alignment.sequences[i].rawSequence;
    const lenI = ungapped(si).length;
    cells[i][i] = { comparedSites: lenI, identicalSites: lenI, diffCount: 0, identityPercent: 100 };
    for (let j = i + 1; j < n; j++) {
      const sj = alignment.sequences[j].rawSequence;
      let compared = 0;
      let identical = 0;
      for (let c = 0; c < len; c++) {
        const a = si[c] ?? "-";
        const b = sj[c] ?? "-";
        if (a === "-" && b === "-") continue;
        compared++;
        if (a === b) identical++;
      }
      const diff = compared - identical;
      const pct = compared > 0 ? (identical / compared) * 100 : 0;
      const cell: PairwiseCell = { comparedSites: compared, identicalSites: identical, diffCount: diff, identityPercent: pct };
      cells[i][j] = cell;
      cells[j][i] = cell;
    }
  }
  return { sequenceNames: names, cells };
}

export function pairwiseMatrixToDelimited(matrix: PairwiseMatrix, sep: "\t" | ","): string {
  const header = ["Sequence", ...matrix.sequenceNames].join(sep);
  const rows = matrix.sequenceNames.map((name, i) =>
    [name, ...matrix.cells[i].map((c) => c.identityPercent.toFixed(2))].join(sep)
  );
  return [header, ...rows].join("\n") + "\n";
}

// MARK: - 内置纯 TypeScript 渐进多序列比对器（k-mer UPGMA + Gotoh 仿射罚分 + BLOSUM62）

const AA_ORDER = "ARNDCQEGHILKMFPSTWYV";
const AA_INDEX = new Map<string, number>(AA_ORDER.split("").map((c, i) => [c, i]));
const BLOSUM62: number[][] = [
  [ 4,-1,-2,-2, 0,-1,-1, 0,-2,-1,-1,-1,-1,-2,-1, 1, 0,-3,-2, 0],
  [-1, 5, 0,-2,-3, 1, 0,-2, 0,-3,-2, 2,-1,-3,-2,-1,-1,-3,-2,-3],
  [-2, 0, 6, 1,-3, 0, 0, 0, 1,-3,-3, 0,-2,-3,-2, 1, 0,-4,-2,-3],
  [-2,-2, 1, 6,-3, 0, 2,-1,-1,-3,-4,-1,-3,-3,-1, 0,-1,-4,-3,-3],
  [ 0,-3,-3,-3, 9,-3,-4,-3,-3,-1,-1,-3,-1,-2,-3,-1,-1,-2,-2,-1],
  [-1, 1, 0, 0,-3, 5, 2,-2, 0,-3,-2, 1, 0,-3,-1, 0,-1,-2,-1,-2],
  [-1, 0, 0, 2,-4, 2, 5,-2, 0,-3,-3, 1,-2,-3,-1, 0,-1,-3,-2,-2],
  [ 0,-2, 0,-1,-3,-2,-2, 6,-2,-4,-4,-2,-3,-3,-2, 0,-2,-2,-3,-3],
  [-2, 0, 1,-1,-3, 0, 0,-2, 8,-3,-3,-1,-2,-1,-2,-1,-2,-2, 2,-3],
  [-1,-3,-3,-3,-1,-3,-3,-4,-3, 4, 2,-3, 1, 0,-3,-2,-1,-3,-1, 3],
  [-1,-2,-3,-4,-1,-2,-3,-4,-3, 2, 4,-2, 2, 0,-3,-2,-1,-2,-1, 1],
  [-1, 2, 0,-1,-3, 1, 1,-2,-1,-3,-2, 5,-1,-3,-1, 0,-1,-3,-2,-2],
  [-1,-1,-2,-3,-1, 0,-2,-3,-2, 1, 2,-1, 5, 0,-2,-1,-1,-1,-1, 1],
  [-2,-3,-3,-3,-2,-3,-3,-3,-1, 0, 0,-3, 0, 6,-4,-2,-2, 1, 3,-1],
  [-1,-2,-2,-1,-3,-1,-1,-2,-2,-3,-3,-1,-2,-4, 7,-1,-1,-4,-3,-2],
  [ 1,-1, 1, 0,-1, 0, 0, 0,-1,-2,-2, 0,-1,-2,-1, 4, 1,-3,-2,-2],
  [ 0,-1, 0,-1,-1,-1,-1,-2,-2,-1,-1,-1,-1,-2,-1, 1, 5,-2,-2, 0],
  [-3,-3,-4,-4,-2,-2,-3,-2,-2,-3,-2,-3,-1, 1,-4,-3,-2,11, 2,-3],
  [-2,-2,-2,-3,-2,-1,-2,-3, 2,-1,-1,-2,-1, 3,-3,-2,-2, 2, 7,-1],
  [ 0,-3,-3,-3,-1,-2,-2,-3,-3, 3, 1,-2, 1,-1,-2,-2, 0,-3,-1, 4]
];

function pairScore(a: string, b: string, nuc: boolean): number {
  if (nuc) {
    const na = a === "U" ? "T" : a;
    const nb = b === "U" ? "T" : b;
    if (na === nb) return 2.0;
    if ((na === "A" && nb === "G") || (na === "G" && nb === "A") || (na === "C" && nb === "T") || (na === "T" && nb === "C")) {
      return -0.5;
    }
    return -1.5;
  }
  const ia = AA_INDEX.get(a);
  const ib = AA_INDEX.get(b);
  if (ia !== undefined && ib !== undefined) return BLOSUM62[ia][ib];
  return a === b ? 2.0 : -1.0;
}

type GuideNode = { leaf: number } | { left: GuideNode; right: GuideNode };
interface Profile {
  rows: { origIndex: number; chars: string[] }[];
}

function alignProfiles(pA: Profile, pB: Profile, nuc: boolean): Profile {
  const m = pA.rows[0].chars.length;
  const n = pB.rows[0].chars.length;
  const stride = n + 1;
  const total = (m + 1) * stride;
  const gapOpen = -6.0;
  const gapExtend = -1.0;

  const colFreqs = (p: Profile) => {
    const len = p.rows[0].chars.length;
    const inv = 1 / p.rows.length;
    const res: [string, number][][] = [];
    for (let c = 0; c < len; c++) {
      const counts = new Map<string, number>();
      for (const r of p.rows) {
        const ch = r.chars[c];
        if (ch !== "-") counts.set(ch, (counts.get(ch) ?? 0) + 1);
      }
      res.push(Array.from(counts.entries()).map(([k, v]) => [k, v * inv]));
    }
    return res;
  };

  const freqA = colFreqs(pA);
  const freqB = colFreqs(pB);
  const M = new Float64Array(total).fill(-1e15);
  const Ix = new Float64Array(total).fill(-1e15);
  const Iy = new Float64Array(total).fill(-1e15);
  const traceM = new Uint8Array(total);
  const traceIx = new Uint8Array(total);
  const traceIy = new Uint8Array(total);

  M[0] = 0;
  for (let i = 1; i <= m; i++) {
    const idx = i * stride;
    Ix[idx] = gapOpen + (i - 1) * gapExtend;
    traceIx[idx] = i === 1 ? 0 : 1;
  }
  for (let j = 1; j <= n; j++) {
    Iy[j] = gapOpen + (j - 1) * gapExtend;
    traceIy[j] = j === 1 ? 0 : 2;
  }

  for (let i = 1; i <= m; i++) {
    const fa = freqA[i - 1];
    const rowOff = i * stride;
    const prevOff = (i - 1) * stride;
    for (let j = 1; j <= n; j++) {
      const fb = freqB[j - 1];
      let ms = 0;
      for (const [ca, wa] of fa) {
        for (const [cb, wb] of fb) {
          ms += wa * wb * pairScore(ca, cb, nuc);
        }
      }
      const idx = rowOff + j;
      const diag = prevOff + j - 1;
      const up = prevOff + j;
      const left = rowOff + j - 1;

      let bestM = M[diag];
      let srcM = 0;
      if (Ix[diag] > bestM) { bestM = Ix[diag]; srcM = 1; }
      if (Iy[diag] > bestM) { bestM = Iy[diag]; srcM = 2; }
      M[idx] = bestM + ms;
      traceM[idx] = srcM;

      const fmU = M[up] + gapOpen;
      const fiU = Ix[up] + gapExtend;
      const fyU = Iy[up] + gapOpen;
      if (fiU >= fmU && fiU >= fyU) { Ix[idx] = fiU; traceIx[idx] = 1; }
      else if (fmU >= fyU) { Ix[idx] = fmU; traceIx[idx] = 0; }
      else { Ix[idx] = fyU; traceIx[idx] = 2; }

      const fmL = M[left] + gapOpen;
      const fyL = Iy[left] + gapExtend;
      const fiL = Ix[left] + gapOpen;
      if (fyL >= fmL && fyL >= fiL) { Iy[idx] = fyL; traceIy[idx] = 2; }
      else if (fmL >= fiL) { Iy[idx] = fmL; traceIy[idx] = 0; }
      else { Iy[idx] = fiL; traceIy[idx] = 1; }
    }
  }

  const endIdx = m * stride + n;
  let state = 0;
  let bestEnd = M[endIdx];
  if (Ix[endIdx] > bestEnd) { bestEnd = Ix[endIdx]; state = 1; }
  if (Iy[endIdx] > bestEnd) { state = 2; }

  const ops: number[] = [];
  let i = m;
  let j = n;
  while (i > 0 || j > 0) {
    const idx = i * stride + j;
    if (i === 0) { ops.push(2); j--; }
    else if (j === 0) { ops.push(1); i--; }
    else if (state === 0) { const p = traceM[idx]; ops.push(0); i--; j--; state = p; }
    else if (state === 1) { const p = traceIx[idx]; ops.push(1); i--; state = p; }
    else { const p = traceIy[idx]; ops.push(2); j--; state = p; }
  }
  ops.reverse();

  const rows: { origIndex: number; chars: string[] }[] = [];
  for (const r of pA.rows) {
    const out: string[] = [];
    let ci = 0;
    for (const op of ops) out.push(op === 0 || op === 1 ? r.chars[ci++] : "-");
    rows.push({ origIndex: r.origIndex, chars: out });
  }
  for (const r of pB.rows) {
    const out: string[] = [];
    let cj = 0;
    for (const op of ops) out.push(op === 0 || op === 2 ? r.chars[cj++] : "-");
    rows.push({ origIndex: r.origIndex, chars: out });
  }
  return { rows };
}

export function progressiveAlign(sequences: SequenceRecord[], type: SequenceType): SequenceRecord[] {
  if (sequences.length < 2) throw new Error("At least 2 sequences are required for alignment.");
  const nuc = isNucleic(type);
  const rawArr = sequences.map((s) => ungapped(s.rawSequence).toUpperCase().split(""));
  const maxLen = Math.max(...rawArr.map((a) => a.length));
  if (maxLen === 0) throw new Error("Input sequences are empty.");
  if (maxLen > 4000) {
    throw new Error(`Built-in Progressive Aligner supports up to 4,000 residues (got ${maxLen}). Use MAFFT, MUSCLE 5, or Clustal Omega.`);
  }

  const k = nuc ? 4 : 2;
  const kmerSets = rawArr.map((chars) => {
    const set = new Set<string>();
    for (let i = 0; i <= chars.length - k; i++) set.add(chars.slice(i, i + k).join(""));
    return set;
  });

  const n = sequences.length;
  let d = Array.from({ length: n }, () => new Array<number>(n).fill(0));
  for (let i = 0; i < n; i++) {
    for (let j = i + 1; j < n; j++) {
      const minS = Math.min(kmerSets[i].size, kmerSets[j].size);
      let dist = 0;
      if (minS > 0) {
        let shared = 0;
        for (const km of kmerSets[i]) if (kmerSets[j].has(km)) shared++;
        dist = 1 - shared / minS;
      } else {
        dist = Math.abs(rawArr[i].length - rawArr[j].length) / Math.max(1, rawArr[i].length, rawArr[j].length);
      }
      d[i][j] = dist;
      d[j][i] = dist;
    }
  }

  let nodes: GuideNode[] = Array.from({ length: n }, (_, i) => ({ leaf: i }));
  let sizes = new Array<number>(n).fill(1);
  while (nodes.length > 1) {
    const m = nodes.length;
    let bi = 0, bj = 1, best = Infinity;
    for (let i = 0; i < m; i++) {
      for (let j = i + 1; j < m; j++) {
        if (d[i][j] < best) { best = d[i][j]; bi = i; bj = j; }
      }
    }
    const merged: GuideNode = { left: nodes[bi], right: nodes[bj] };
    const newSize = sizes[bi] + sizes[bj];
    const rem: number[] = [];
    for (let idx = 0; idx < m; idx++) if (idx !== bi && idx !== bj) rem.push(idx);
    const nc = rem.length + 1;
    const nd = Array.from({ length: nc }, () => new Array<number>(nc).fill(0));
    rem.forEach((oi, ni) => {
      rem.forEach((oj, nj) => { nd[ni][nj] = d[oi][oj]; });
      const avg = (sizes[bi] * d[bi][oi] + sizes[bj] * d[bj][oi]) / newSize;
      nd[ni][nc - 1] = avg;
      nd[nc - 1][ni] = avg;
    });
    nodes = [...rem.map((idx) => nodes[idx]), merged];
    sizes = [...rem.map((idx) => sizes[idx]), newSize];
    d = nd;
  }

  const walk = (node: GuideNode): Profile => {
    if ("leaf" in node) return { rows: [{ origIndex: node.leaf, chars: rawArr[node.leaf] }] };
    return alignProfiles(walk(node.left), walk(node.right), nuc);
  };

  const merged = walk(nodes[0]);
  const byIdx = new Map<number, string>(merged.rows.map((r) => [r.origIndex, r.chars.join("")]));
  return sequences.map((orig, idx) => ({
    ...orig,
    rawSequence: byIdx.get(idx) ?? orig.rawSequence
  }));
}
