import { SequenceRecord } from "./models";

export interface AminoAcidCount {
  code: string;
  threeLetter: string;
  name: string;
  count: number;
  percent: number;
}

export interface HydropathyPoint {
  position: number;
  score: number;
}

export interface AtomicFormula {
  c: number;
  h: number;
  n: number;
  o: number;
  s: number;
}

export interface ProteinProperties {
  sequenceName: string;
  length: number;
  standardResidueCount: number;
  ambiguousResidueCount: number;
  molecularWeightDa: number;
  molecularWeightKDa: number;
  theoreticalPI: number;
  netChargeAtPH7: number;
  netChargeAtPH74: number;
  negativelyChargedCount: number;
  positivelyChargedCount: number;
  histidineCount: number;
  instabilityIndex: number;
  isStable: boolean;
  aliphaticIndex: number;
  gravy: number;
  extinctionCoeffReduced: number;
  extinctionCoeffCystine: number;
  abs01PercentReduced: number;
  abs01PercentCystine: number;
  formula: AtomicFormula;
  composition: AminoAcidCount[];
}

interface AAMeta {
  code: string;
  threeLetter: string;
  name: string;
  mass: number;
  kd: number;
  c: number;
  h: number;
  n: number;
  o: number;
  s: number;
}

const AA_ORDER = "ACDEFGHIKLMNPQRSTVWY";

const AA_META: AAMeta[] = [
  { code: "A", threeLetter: "Ala", name: "Alanine", mass: 71.0788, kd: 1.8, c: 3, h: 5, n: 1, o: 1, s: 0 },
  { code: "C", threeLetter: "Cys", name: "Cysteine", mass: 103.1388, kd: 2.5, c: 3, h: 5, n: 1, o: 1, s: 1 },
  { code: "D", threeLetter: "Asp", name: "Aspartic acid", mass: 115.0886, kd: -3.5, c: 4, h: 5, n: 1, o: 3, s: 0 },
  { code: "E", threeLetter: "Glu", name: "Glutamic acid", mass: 129.1155, kd: -3.5, c: 5, h: 7, n: 1, o: 3, s: 0 },
  { code: "F", threeLetter: "Phe", name: "Phenylalanine", mass: 147.1766, kd: 2.8, c: 9, h: 9, n: 1, o: 1, s: 0 },
  { code: "G", threeLetter: "Gly", name: "Glycine", mass: 57.0519, kd: -0.4, c: 2, h: 3, n: 1, o: 1, s: 0 },
  { code: "H", threeLetter: "His", name: "Histidine", mass: 137.1411, kd: -3.2, c: 6, h: 7, n: 3, o: 1, s: 0 },
  { code: "I", threeLetter: "Ile", name: "Isoleucine", mass: 113.1594, kd: 4.5, c: 6, h: 11, n: 1, o: 1, s: 0 },
  { code: "K", threeLetter: "Lys", name: "Lysine", mass: 128.1741, kd: -3.9, c: 6, h: 12, n: 2, o: 1, s: 0 },
  { code: "L", threeLetter: "Leu", name: "Leucine", mass: 113.1594, kd: 3.8, c: 6, h: 11, n: 1, o: 1, s: 0 },
  { code: "M", threeLetter: "Met", name: "Methionine", mass: 131.1926, kd: 1.9, c: 5, h: 9, n: 1, o: 1, s: 1 },
  { code: "N", threeLetter: "Asn", name: "Asparagine", mass: 114.1038, kd: -3.5, c: 4, h: 6, n: 2, o: 2, s: 0 },
  { code: "P", threeLetter: "Pro", name: "Proline", mass: 97.1167, kd: -1.6, c: 5, h: 7, n: 1, o: 1, s: 0 },
  { code: "Q", threeLetter: "Gln", name: "Glutamine", mass: 128.1307, kd: -3.5, c: 5, h: 8, n: 2, o: 2, s: 0 },
  { code: "R", threeLetter: "Arg", name: "Arginine", mass: 156.1875, kd: -4.5, c: 6, h: 12, n: 4, o: 1, s: 0 },
  { code: "S", threeLetter: "Ser", name: "Serine", mass: 87.0782, kd: -0.8, c: 3, h: 5, n: 1, o: 2, s: 0 },
  { code: "T", threeLetter: "Thr", name: "Threonine", mass: 101.1051, kd: -0.7, c: 4, h: 7, n: 1, o: 2, s: 0 },
  { code: "V", threeLetter: "Val", name: "Valine", mass: 99.1326, kd: 4.2, c: 5, h: 9, n: 1, o: 1, s: 0 },
  { code: "W", threeLetter: "Trp", name: "Tryptophan", mass: 186.2132, kd: -0.9, c: 11, h: 10, n: 2, o: 1, s: 0 },
  { code: "Y", threeLetter: "Tyr", name: "Tyrosine", mass: 163.176, kd: -1.3, c: 9, h: 9, n: 1, o: 2, s: 0 }
];

// Guruprasad et al. (1990) 20x20 dipeptide instability weight matrix
const DIWV: number[][] = [
  [1.0, 44.94, -7.49, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
  [1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 33.6, 1.0, 1.0, 20.26, 33.6, 1.0, 20.26, -6.54, 1.0, 1.0, 33.6, -6.54, 24.68, 1.0],
  [1.0, 1.0, 1.0, 1.0, -6.54, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, -6.54, 20.26, -14.03, 1.0, 1.0, 1.0],
  [1.0, 44.94, 20.26, 33.6, 1.0, 1.0, -6.54, 20.26, 1.0, 1.0, 1.0, 1.0, 20.26, 20.26, 1.0, 20.26, 1.0, 1.0, -14.03, 1.0],
  [1.0, 1.0, 13.34, 1.0, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 33.601],
  [-7.49, 1.0, 1.0, -6.54, 1.0, 13.34, 1.0, -7.49, -7.49, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 13.34, -7.49],
  [1.0, 1.0, 1.0, 1.0, -9.37, -9.37, 1.0, 44.94, 24.68, 1.0, 1.0, 24.68, -1.88, 1.0, 1.0, 1.0, -6.54, 1.0, -1.88, 44.94],
  [1.0, 1.0, 1.0, 44.94, 1.0, 1.0, 13.34, 1.0, -7.49, 20.26, 1.0, 1.0, -1.88, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0],
  [1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, -7.49, 1.0, -7.49, 33.6, 1.0, -6.54, 24.64, 33.6, 1.0, 1.0, -7.49, 1.0, 1.0],
  [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 20.26, 33.6, 20.26, 1.0, 1.0, 1.0, 24.68, 1.0],
  [13.34, 1.0, 1.0, 1.0, 1.0, 1.0, 58.28, 1.0, 1.0, 1.0, -1.88, 1.0, 44.94, -6.54, -6.54, 44.94, -1.88, 1.0, 1.0, 24.68],
  [1.0, -1.88, 1.0, 1.0, -14.03, -14.03, 1.0, 44.94, 24.68, 1.0, 1.0, 1.0, -1.88, -6.54, 1.0, 1.0, -7.49, 1.0, -9.37, 1.0],
  [20.26, -6.54, -6.54, 18.38, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, -6.54, 1.0, 20.26, 20.26, -6.54, 20.26, 1.0, 20.26, -1.88, 1.0],
  [1.0, -6.54, 20.26, 20.26, -6.54, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 20.26, 20.26, 1.0, 44.94, 1.0, -6.54, 1.0, -6.54],
  [1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 20.26, 1.0, 1.0, 1.0, 1.0, 13.34, 20.26, 20.26, 58.28, 44.94, 1.0, 1.0, 58.28, -6.54],
  [1.0, 33.6, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 44.94, 20.26, 20.26, 20.26, 1.0, 1.0, 1.0, 1.0],
  [1.0, 1.0, 1.0, 20.26, 13.34, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0, -6.54, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0],
  [1.0, 1.0, -14.03, 1.0, 1.0, -7.49, 1.0, 1.0, -1.88, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, -6.54],
  [-14.03, 1.0, 1.0, 1.0, 1.0, -9.37, 24.68, 1.0, 1.0, 13.34, 24.68, 13.34, 1.0, 1.0, 1.0, 1.0, -14.03, -7.49, 1.0, 1.0],
  [24.68, 1.0, 24.68, -6.54, 1.0, -7.49, 13.34, 1.0, 1.0, 1.0, 44.94, 1.0, 13.34, 1.0, -15.91, 1.0, -7.49, 1.0, -9.37, 13.34]
];

const ASCII_TO_INDEX: Int8Array = (() => {
  const t = new Int8Array(128).fill(-1);
  for (let i = 0; i < AA_ORDER.length; i++) {
    const b = AA_ORDER.charCodeAt(i);
    t[b] = i;
    t[b + 32] = i;
  }
  return t;
})();

function extractIndices(sequence: string): { indices: number[]; totalResidues: number; ambiguous: number } {
  const indices: number[] = [];
  let total = 0;
  let ambiguous = 0;
  for (let i = 0; i < sequence.length; i++) {
    const b = sequence.charCodeAt(i);
    if (b === 45 || b === 42 || b === 32 || b === 9 || b === 10 || b === 13 || b === 46) continue;
    if ((b >= 65 && b <= 90) || (b >= 97 && b <= 122)) {
      total += 1;
      const idx = b < 128 ? ASCII_TO_INDEX[b] : -1;
      if (idx >= 0) indices.push(idx);
      else ambiguous += 1;
    }
  }
  return { indices, totalResidues: total, ambiguous };
}

function nTerminusPK(idx: number): number {
  switch (idx) {
    case 0: return 7.59;
    case 2: return 7.5;
    case 3: return 7.7;
    case 5: return 7.5;
    case 10: return 7.0;
    case 12: return 8.36;
    case 15: return 6.93;
    case 16: return 6.82;
    case 17: return 7.44;
    default: return 7.5;
  }
}

function cTerminusPK(idx: number): number {
  switch (idx) {
    case 2: return 4.55;
    case 3: return 4.75;
    default: return 3.55;
  }
}

export function analyzeProtein(sequence: string, name = "Protein"): ProteinProperties {
  const { indices, totalResidues, ambiguous } = extractIndices(sequence);
  const stdCount = indices.length;
  const counts = new Array<number>(20).fill(0);
  for (const idx of indices) counts[idx] += 1;

  let mw = stdCount > 0 ? 18.01528 : 0.0;
  let cSum = 0;
  let hSum = stdCount > 0 ? 2 : 0;
  let nSum = 0;
  let oSum = stdCount > 0 ? 1 : 0;
  let sSum = 0;
  let kdSum = 0.0;
  for (let i = 0; i < 20; i++) {
    const cnt = counts[i];
    if (cnt > 0) {
      const meta = AA_META[i];
      mw += cnt * meta.mass;
      kdSum += cnt * meta.kd;
      cSum += cnt * meta.c;
      hSum += cnt * meta.h;
      nSum += cnt * meta.n;
      oSum += cnt * meta.o;
      sSum += cnt * meta.s;
    }
  }

  const composition: AminoAcidCount[] = AA_META.map((meta, i) => ({
    code: meta.code,
    threeLetter: meta.threeLetter,
    name: meta.name,
    count: counts[i],
    percent: stdCount > 0 ? (counts[i] / stdCount) * 100.0 : 0.0
  }));

  const nD = counts[2];
  const nE = counts[3];
  const nC = counts[1];
  const nY = counts[19];
  const nH = counts[6];
  const nK = counts[8];
  const nR = counts[14];
  const nW = counts[18];

  const nTermPK = indices.length > 0 ? nTerminusPK(indices[0]) : 7.5;
  const cTermPK = indices.length > 0 ? cTerminusPK(indices[indices.length - 1]) : 3.55;

  const netChargeAt = (ph: number): number => {
    if (stdCount <= 0) return 0.0;
    const pos =
      1.0 / (1.0 + Math.pow(10.0, ph - nTermPK)) +
      nK / (1.0 + Math.pow(10.0, ph - 10.0)) +
      nR / (1.0 + Math.pow(10.0, ph - 12.0)) +
      nH / (1.0 + Math.pow(10.0, ph - 5.98));
    const neg =
      1.0 / (1.0 + Math.pow(10.0, cTermPK - ph)) +
      nD / (1.0 + Math.pow(10.0, 4.05 - ph)) +
      nE / (1.0 + Math.pow(10.0, 4.45 - ph)) +
      nC / (1.0 + Math.pow(10.0, 9.0 - ph)) +
      nY / (1.0 + Math.pow(10.0, 10.0 - ph));
    return pos - neg;
  };

  let pi = 0.0;
  if (stdCount > 0) {
    let lo = 0.0;
    let hi = 14.0;
    for (let iter = 0; iter < 60; iter++) {
      const mid = 0.5 * (lo + hi);
      if (netChargeAt(mid) > 0) lo = mid;
      else hi = mid;
    }
    pi = 0.5 * (lo + hi);
  }

  let instability = 0.0;
  if (stdCount >= 2) {
    let sumW = 0.0;
    for (let i = 0; i < stdCount - 1; i++) {
      sumW += DIWV[indices[i]][indices[i + 1]];
    }
    instability = (10.0 / stdCount) * sumW;
  }

  let aliphatic = 0.0;
  if (stdCount > 0) {
    const xA = (counts[0] * 100.0) / stdCount;
    const xV = (counts[17] * 100.0) / stdCount;
    const xI = (counts[7] * 100.0) / stdCount;
    const xL = (counts[9] * 100.0) / stdCount;
    aliphatic = xA + 2.9 * xV + 3.9 * (xI + xL);
  }

  const gravy = stdCount > 0 ? kdSum / stdCount : 0.0;
  const extReduced = nW * 5500 + nY * 1490;
  const extCystine = extReduced + Math.floor(nC / 2) * 125;
  const absReduced = mw > 0 ? extReduced / mw : 0.0;
  const absCystine = mw > 0 ? extCystine / mw : 0.0;

  return {
    sequenceName: name,
    length: totalResidues,
    standardResidueCount: stdCount,
    ambiguousResidueCount: ambiguous,
    molecularWeightDa: mw,
    molecularWeightKDa: mw / 1000.0,
    theoreticalPI: pi,
    netChargeAtPH7: netChargeAt(7.0),
    netChargeAtPH74: netChargeAt(7.4),
    negativelyChargedCount: nD + nE,
    positivelyChargedCount: nR + nK,
    histidineCount: nH,
    instabilityIndex: instability,
    isStable: instability < 40.0,
    aliphaticIndex: aliphatic,
    gravy,
    extinctionCoeffReduced: extReduced,
    extinctionCoeffCystine: extCystine,
    abs01PercentReduced: absReduced,
    abs01PercentCystine: absCystine,
    formula: { c: cSum, h: hSum, n: nSum, o: oSum, s: sSum },
    composition
  };
}

export function analyzeProteinRecord(record: SequenceRecord): ProteinProperties {
  return analyzeProtein(record.rawSequence, record.name);
}

export function analyzeProteinBatch(records: SequenceRecord[]): ProteinProperties[] {
  return records.map(analyzeProteinRecord);
}

export function hydropathyProfile(sequence: string, windowSize = 9): HydropathyPoint[] {
  const { indices } = extractIndices(sequence);
  const n = indices.length;
  if (n === 0) return [];
  let w = Math.max(3, Math.min(windowSize, n));
  if (w % 2 === 0 && w > 1) w -= 1;
  if (w < 1 || w > n) return [];

  const prefix = new Array<number>(n + 1).fill(0);
  for (let i = 0; i < n; i++) {
    prefix[i + 1] = prefix[i] + AA_META[indices[i]].kd;
  }

  const half = Math.floor(w / 2);
  const points: HydropathyPoint[] = [];
  for (let start = 0; start <= n - w; start++) {
    const sum = prefix[start + w] - prefix[start];
    points.push({ position: start + half + 1, score: sum / w });
  }
  return points;
}

export function proteinPropertiesToTSV(list: ProteinProperties[]): string {
  const header = [
    "Sequence_ID", "Length_aa", "MW_Da", "MW_kDa", "Theoretical_pI",
    "Instability_Index", "Stability", "Aliphatic_Index", "GRAVY",
    "Neg_Charged_DE", "Pos_Charged_RK", "Net_Charge_pH7.4",
    "Ext_Coeff_Reduced_M-1cm-1", "Ext_Coeff_Cystine_M-1cm-1",
    "Abs_0.1pct_Reduced", "Abs_0.1pct_Cystine", "Formula", "Total_Atoms"
  ].join("\t");
  const rows = list.map((p) => {
    const formula = p.formula.s > 0
      ? `C${p.formula.c}H${p.formula.h}N${p.formula.n}O${p.formula.o}S${p.formula.s}`
      : `C${p.formula.c}H${p.formula.h}N${p.formula.n}O${p.formula.o}`;
    const totalAtoms = p.formula.c + p.formula.h + p.formula.n + p.formula.o + p.formula.s;
    return [
      p.sequenceName.replace(/\t/g, " "),
      p.length.toFixed(0),
      p.molecularWeightDa.toFixed(2),
      p.molecularWeightKDa.toFixed(2),
      p.theoreticalPI.toFixed(2),
      p.instabilityIndex.toFixed(2),
      p.isStable ? "Stable" : "Unstable",
      p.aliphaticIndex.toFixed(2),
      p.gravy.toFixed(3),
      p.negativelyChargedCount.toFixed(0),
      p.positivelyChargedCount.toFixed(0),
      p.netChargeAtPH74.toFixed(2),
      p.extinctionCoeffReduced.toFixed(0),
      p.extinctionCoeffCystine.toFixed(0),
      p.abs01PercentReduced.toFixed(3),
      p.abs01PercentCystine.toFixed(3),
      formula,
      totalAtoms.toFixed(0)
    ].join("\t");
  });
  return [header, ...rows].join("\n") + "\n";
}

export function proteinPropertiesSummaryText(p: ProteinProperties): string {
  return [
    `Sequence: ${p.sequenceName}`,
    `Length: ${p.length} aa (Standard: ${p.standardResidueCount}, Ambiguous: ${p.ambiguousResidueCount})`,
    `Molecular Weight: ${p.molecularWeightDa.toFixed(2)} Da (${p.molecularWeightKDa.toFixed(2)} kDa)`,
    `Theoretical pI: ${p.theoreticalPI.toFixed(2)}`,
    `Net Charge (pH 7.0 / 7.4): ${p.netChargeAtPH7.toFixed(2)} / ${p.netChargeAtPH74.toFixed(2)}`,
    `Negatively Charged (Asp + Glu): ${p.negativelyChargedCount}`,
    `Positively Charged (Arg + Lys): ${p.positivelyChargedCount}`,
    `Instability Index: ${p.instabilityIndex.toFixed(2)} (${p.isStable ? "Stable" : "Unstable"})`,
    `Aliphatic Index: ${p.aliphaticIndex.toFixed(2)}`,
    `GRAVY: ${p.gravy.toFixed(3)}`,
    `Extinction Coefficient (280 nm, reduced): ${p.extinctionCoeffReduced} M^-1 cm^-1 (Abs 0.1% = ${p.abs01PercentReduced.toFixed(3)})`,
    `Extinction Coefficient (280 nm, cystines): ${p.extinctionCoeffCystine} M^-1 cm^-1 (Abs 0.1% = ${p.abs01PercentCystine.toFixed(3)})`
  ].join("\n");
}
