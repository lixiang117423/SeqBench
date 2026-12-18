import { SequenceFeature, SequenceRecord } from "./models";
import { uid } from "./models";

export interface NucleicWindowPoint {
  position: number;
  gcPercent: number;
  atPercent: number;
  gcSkew: number;
  atSkew: number;
}

export interface CpGIsland {
  id: string;
  start: number;
  end: number;
  length: number;
  gcPercent: number;
  cpgCount: number;
  obsExpRatio: number;
}

export interface NucleicProperties {
  sequenceName: string;
  isRNA: boolean;
  length: number;
  countA: number;
  countT: number;
  countU: number;
  countG: number;
  countC: number;
  countOther: number;
  gcPercent: number;
  atPercent: number;
  purinePercent: number;
  pyrimidinePercent: number;
  ssMWKDa: number;
  dsMWKDa: number;
  detectedCircular: boolean;
}

function extractBases(sequence: string): string {
  return sequence.toUpperCase().replace(/[^A-Z]/g, "");
}

export function analyzeNucleic(record: SequenceRecord): NucleicProperties {
  const bases = extractBases(record.rawSequence);
  const isRNA = record.type === "rna";
  let a = 0, t = 0, u = 0, g = 0, c = 0, other = 0;
  for (const ch of bases) {
    if (ch === "A") a += 1;
    else if (ch === "T") t += 1;
    else if (ch === "U") u += 1;
    else if (ch === "G") g += 1;
    else if (ch === "C") c += 1;
    else other += 1;
  }

  const canonical = a + t + u + g + c;
  const gcPct = canonical > 0 ? ((g + c) * 100.0) / canonical : 0.0;
  const atPct = canonical > 0 ? ((a + t + u) * 100.0) / canonical : 0.0;
  const purinePct = canonical > 0 ? ((a + g) * 100.0) / canonical : 0.0;
  const pyrimidinePct = canonical > 0 ? ((c + t + u) * 100.0) / canonical : 0.0;

  let ssMWDa: number;
  let dsMWDa: number;
  if (bases.length === 0) {
    ssMWDa = 0;
    dsMWDa = 0;
  } else if (isRNA) {
    ssMWDa = a * 329.21 + (u + t) * 306.17 + c * 305.18 + g * 345.21 + other * 321.44 + 18.02;
    dsMWDa = ssMWDa * 2.0;
  } else {
    ssMWDa = a * 313.21 + (t + u) * 304.2 + c * 289.18 + g * 329.21 + other * 308.95 + 18.02;
    const compDa = (t + u) * 313.21 + a * 304.2 + g * 289.18 + c * 329.21 + other * 308.95 + 18.02;
    dsMWDa = ssMWDa + compDa;
  }

  const isCircular = record.description.toLowerCase().includes("circular");

  return {
    sequenceName: record.name,
    isRNA,
    length: bases.length,
    countA: a,
    countT: t,
    countU: u,
    countG: g,
    countC: c,
    countOther: other,
    gcPercent: gcPct,
    atPercent: atPct,
    purinePercent: purinePct,
    pyrimidinePercent: pyrimidinePct,
    ssMWKDa: ssMWDa / 1000.0,
    dsMWKDa: dsMWDa / 1000.0,
    detectedCircular: isCircular
  };
}

export function slidingWindowProfile(sequence: string, windowSize = 50, step?: number): NucleicWindowPoint[] {
  const bases = extractBases(sequence);
  const n = bases.length;
  if (n === 0) return [];
  const w = Math.max(5, Math.min(windowSize, n));
  const strideStep = Math.max(1, step ?? Math.max(1, Math.floor(w / 5)));

  const prefA = new Array<number>(n + 1).fill(0);
  const prefT = new Array<number>(n + 1).fill(0);
  const prefG = new Array<number>(n + 1).fill(0);
  const prefC = new Array<number>(n + 1).fill(0);
  for (let i = 0; i < n; i++) {
    const b = bases[i];
    prefA[i + 1] = prefA[i] + (b === "A" ? 1 : 0);
    prefT[i + 1] = prefT[i] + (b === "T" || b === "U" ? 1 : 0);
    prefG[i + 1] = prefG[i] + (b === "G" ? 1 : 0);
    prefC[i + 1] = prefC[i] + (b === "C" ? 1 : 0);
  }

  const points: NucleicWindowPoint[] = [];
  const maxStart = n - w;
  let start = 0;
  while (start <= maxStart) {
    const end = start + w;
    const a = prefA[end] - prefA[start];
    const t = prefT[end] - prefT[start];
    const g = prefG[end] - prefG[start];
    const c = prefC[end] - prefC[start];
    const canonical = a + t + g + c;
    points.push({
      position: start + Math.floor(w / 2) + 1,
      gcPercent: canonical > 0 ? ((g + c) * 100.0) / canonical : 0.0,
      atPercent: canonical > 0 ? ((a + t) * 100.0) / canonical : 0.0,
      gcSkew: g + c > 0 ? (g - c) / (g + c) : 0.0,
      atSkew: a + t > 0 ? (a - t) / (a + t) : 0.0
    });
    start += strideStep;
  }
  return points;
}

export function findCpGIslands(sequence: string, minLength = 200, minGC = 0.5, minObsExp = 0.6): CpGIsland[] {
  const bases = extractBases(sequence);
  const n = bases.length;
  const w = Math.max(20, minLength);
  if (n < w) return [];

  const prefC = new Array<number>(n + 1).fill(0);
  const prefG = new Array<number>(n + 1).fill(0);
  const prefCG = new Array<number>(n + 1).fill(0);
  for (let i = 0; i < n; i++) {
    prefC[i + 1] = prefC[i] + (bases[i] === "C" ? 1 : 0);
    prefG[i + 1] = prefG[i] + (bases[i] === "G" ? 1 : 0);
    const isCG = i + 1 < n && bases[i] === "C" && bases[i + 1] === "G" ? 1 : 0;
    prefCG[i + 1] = prefCG[i] + isCG;
  }

  const windowStats = (start: number, endExclusive: number) => {
    const len = endExclusive - start;
    if (len <= 1) return { gc: 0, obsExp: 0, cpg: 0 };
    const nC = prefC[endExclusive] - prefC[start];
    const nG = prefG[endExclusive] - prefG[start];
    const nCG = prefCG[endExclusive - 1] - prefCG[start];
    const gc = (nC + nG) / len;
    const denom = nC * nG;
    const obsExp = denom > 0 ? (nCG * len) / denom : 0.0;
    return { gc, obsExp, cpg: nCG };
  };

  const mergedRanges: Array<[number, number]> = [];
  for (let s = 0; s <= n - w; s++) {
    const e = s + w;
    const st = windowStats(s, e);
    if (st.gc >= minGC && st.obsExp >= minObsExp) {
      const last = mergedRanges[mergedRanges.length - 1];
      if (last && s <= last[1]) {
        last[1] = Math.max(last[1], e);
      } else {
        mergedRanges.push([s, e]);
      }
    }
  }

  const islands: CpGIsland[] = [];
  for (const [s, e] of mergedRanges) {
    const len = e - s;
    if (len < w) continue;
    const st = windowStats(s, e);
    if (st.gc >= minGC && st.obsExp >= minObsExp) {
      islands.push({
        id: uid("cpg"),
        start: s + 1,
        end: e,
        length: len,
        gcPercent: st.gc * 100.0,
        cpgCount: st.cpg,
        obsExpRatio: st.obsExp
      });
    }
  }
  return islands;
}

export function cpgIslandToFeature(island: CpGIsland, index: number): SequenceFeature {
  return {
    id: uid("cpg_feat"),
    type: "CpG_island",
    label: `CpG_Island_${index}`,
    start: island.start,
    end: island.end,
    strand: 1
  };
}

export function cpgIslandsToTSV(islands: CpGIsland[], sequenceName: string): string {
  const header = "Sequence\tIsland_ID\tStart_1based\tEnd_1based\tLength_bp\tGC_Percent\tCpG_Count\tObs_Exp_Ratio";
  const rows = islands.map((isl, idx) => [
    sequenceName.replace(/\t/g, " "),
    `CpG_Island_${idx + 1}`,
    isl.start.toFixed(0),
    isl.end.toFixed(0),
    isl.length.toFixed(0),
    isl.gcPercent.toFixed(2),
    isl.cpgCount.toFixed(0),
    isl.obsExpRatio.toFixed(3)
  ].join("\t"));
  return [header, ...rows].join("\n") + "\n";
}
