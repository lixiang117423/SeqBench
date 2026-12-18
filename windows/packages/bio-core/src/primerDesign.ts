import { SequenceFeature, uid } from "./models";
import { reverseComplement } from "./translation";

export interface PrimerReactionConditions {
  monovalentMM: number;
  magnesiumMM: number;
  dntpMM: number;
  primerConcNM: number;
}

export type PrimerPreset = "Standard PCR" | "RT-qPCR" | "Cloning / Full-Length" | "Custom";

export interface PrimerDesignParameters {
  targetStart?: number;
  targetEnd?: number;
  productSizeMin: number;
  productSizeMax: number;
  primerLenMin: number;
  primerLenMax: number;
  primerLenOpt: number;
  tmMin: number;
  tmMax: number;
  tmOpt: number;
  maxTmDiff: number;
  gcMin: number;
  gcMax: number;
  maxPolyX: number;
  require3PrimeGCClamp: boolean;
  maxResults: number;
  conditions: PrimerReactionConditions;
}

export interface StructureAlignment {
  deltaG: number;
  matchedBases: number;
  topLine: string;
  bondLine: string;
  bottomLine: string;
}

export interface PrimerMetrics {
  sequence: string;
  length: number;
  gcPercent: number;
  tmCelsius: number;
  gcClamp3PrimeCount: number;
  maxHomopolymer: number;
  endStability3PrimeDG: number;
  hairpin: StructureAlignment | null;
  selfDimer: StructureAlignment | null;
  warnings: string[];
}

export interface PrimerBindingHit {
  id: string;
  start: number;
  end: number;
  strand: number;
  mismatches: number;
}

export interface PrimerPairCandidate {
  id: string;
  rank: number;
  forward: PrimerMetrics;
  reverse: PrimerMetrics;
  forwardStart: number;
  forwardEnd: number;
  reverseStart: number;
  reverseEnd: number;
  productLength: number;
  productGCPercent: number;
  tmDifference: number;
  heteroDimer: StructureAlignment | null;
  penaltyScore: number;
  offTargetRiskCount: number;
}

const NN_DH: number[][] = [
  [-7.9, -8.4, -7.8, -7.2],
  [-8.5, -8.0, -10.6, -7.8],
  [-8.2, -9.8, -8.0, -8.4],
  [-7.2, -8.2, -8.5, -7.9]
];

const NN_DS: number[][] = [
  [-22.2, -22.4, -21.0, -20.4],
  [-22.7, -19.9, -27.2, -21.0],
  [-22.2, -24.4, -19.9, -22.4],
  [-21.3, -22.2, -22.7, -22.2]
];

const NN_DG37: number[][] = NN_DH.map((row, i) => row.map((dh, j) => dh - 310.15 * (NN_DS[i][j] / 1000.0)));

function baseIndex(ch: string): number {
  const b = ch.charCodeAt(0);
  if (b === 65 || b === 97) return 0;
  if (b === 67 || b === 99) return 1;
  if (b === 71 || b === 103) return 2;
  if (b === 84 || b === 116 || b === 85 || b === 117) return 3;
  return -1;
}

function isWatsonCrick(a: string, b: string): boolean {
  return (a === "A" && b === "T") || (a === "T" && b === "A") || (a === "C" && b === "G") || (a === "G" && b === "C");
}

export function cleanDNA(input: string): string {
  let out = "";
  for (const ch of input) {
    const b = ch.charCodeAt(0);
    if (b === 65 || b === 97) out += "A";
    else if (b === 67 || b === 99) out += "C";
    else if (b === 71 || b === 103) out += "G";
    else if (b === 84 || b === 116 || b === 85 || b === 117) out += "T";
  }
  return out;
}

export function calculatePrimerTm(sequence: string, conditions: PrimerReactionConditions = defaultConditions()): number {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 2) return 0.0;

  let gcCount = 0;
  for (const ch of cleaned) if (ch === "C" || ch === "G") gcCount += 1;
  const fGC = gcCount / n;

  let dH = 0.0;
  let dS = 0.0;
  const firstIsGC = cleaned[0] === "C" || cleaned[0] === "G";
  const lastIsGC = cleaned[n - 1] === "C" || cleaned[n - 1] === "G";
  dH += firstIsGC ? 0.1 : 2.3;
  dS += firstIsGC ? -2.8 : 4.1;
  dH += lastIsGC ? 0.1 : 2.3;
  dS += lastIsGC ? -2.8 : 4.1;

  for (let i = 0; i < n - 1; i++) {
    const b1 = baseIndex(cleaned[i]);
    const b2 = baseIndex(cleaned[i + 1]);
    if (b1 >= 0 && b2 >= 0) {
      dH += NN_DH[b1][b2];
      dS += NN_DS[b1][b2];
    }
  }

  const isSelfComp = cleaned === reverseComplement(cleaned);
  if (isSelfComp) dS += -1.4;

  const R = 1.987;
  const ctMolar = Math.max(1e-12, conditions.primerConcNM * 1e-9);
  const effConc = isSelfComp ? ctMolar : ctMolar / 4.0;
  const denom = dS + R * Math.log(effConc);
  if (denom === 0) return 0.0;

  const tm1MK = (dH * 1000.0) / denom;
  if (tm1MK <= 0) return 0.0;

  const monM = Math.max(1e-6, conditions.monovalentMM * 1e-3);
  const freeMgM = Math.max(0.0, (conditions.magnesiumMM - conditions.dntpMM) * 1e-3);

  let invTmK: number;
  if (freeMgM <= 0) {
    const lnNa = Math.log(monM);
    invTmK = 1.0 / tm1MK + (4.29 * fGC - 3.95) * 1e-5 * lnNa + 9.4 * 1e-6 * lnNa * lnNa;
  } else {
    const ratio = Math.sqrt(freeMgM) / monM;
    const lnMg = Math.log(freeMgM);
    const nPairs = n - 1;
    if (ratio < 0.22) {
      const lnNa = Math.log(monM);
      invTmK = 1.0 / tm1MK + (4.29 * fGC - 3.95) * 1e-5 * lnNa + 9.4 * 1e-6 * lnNa * lnNa;
    } else {
      let a = 3.92e-5;
      const b = -9.11e-6;
      const c = 6.26e-5;
      let d = 1.42e-5;
      const e = -4.82e-4;
      const f = 5.25e-4;
      let g = 8.31e-5;
      if (ratio < 6.0) {
        const mon = monM;
        a = 3.92e-5 * (0.843 - 0.352 * Math.sqrt(mon) * Math.log(mon));
        d = 1.42e-5 * (1.279 - 4.03e-3 * Math.log(mon) - 8.03e-3 * Math.pow(Math.log(mon), 2));
        g = 8.31e-5 * (0.486 - 0.258 * Math.log(mon) + 5.25e-3 * Math.pow(Math.log(mon), 3));
      }
      invTmK = 1.0 / tm1MK + a + b * lnMg + fGC * (c + d * lnMg) + (1.0 / (2.0 * nPairs)) * (e + f * lnMg + g * lnMg * lnMg);
    }
  }

  return 1.0 / invTmK - 273.15;
}

export function defaultConditions(): PrimerReactionConditions {
  return { monovalentMM: 50.0, magnesiumMM: 1.5, dntpMM: 0.2, primerConcNM: 250.0 };
}

export function endStability3PrimeDG(sequence: string): number {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 2) return 0.0;
  const start = Math.max(0, n - 5);
  let dg = cleaned[n - 1] === "C" || cleaned[n - 1] === "G" ? 0.98 : 1.03;
  for (let i = start; i < n - 1; i++) {
    const b1 = baseIndex(cleaned[i]);
    const b2 = baseIndex(cleaned[i + 1]);
    if (b1 >= 0 && b2 >= 0) dg += NN_DG37[b1][b2];
  }
  return dg;
}

function loopPenalty(loopLen: number): number {
  switch (loopLen) {
    case 3: return 5.4;
    case 4: return 4.6;
    case 5: return 4.7;
    case 6: return 5.0;
    case 7: return 5.3;
    case 8: return 5.5;
    default: return 5.6 + 1.75 * 0.001987 * 310.15 * Math.log(loopLen / 8.0);
  }
}

export function predictHairpin(sequence: string): StructureAlignment | null {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 9) return null;

  let bestDG = 0.0;
  let best: { s1: number; s2: number; stemLen: number } | null = null;

  for (let loopLen = 3; loopLen <= Math.min(10, n - 6); loopLen++) {
    for (let s1 = 0; s1 < n - loopLen - 3; s1++) {
      const rightStart = s1 + loopLen;
      const maxPossibleStem = Math.min(s1 + 1, n - rightStart);
      let k = 0;
      while (k < maxPossibleStem && isWatsonCrick(cleaned[s1 - k], cleaned[rightStart + k])) k += 1;
      if (k < 3) continue;
      const leftOuter = s1 - k + 1;
      let stemDG = loopPenalty(loopLen);
      for (let step = 0; step < k - 1; step++) {
        const b1 = baseIndex(cleaned[leftOuter + step]);
        const b2 = baseIndex(cleaned[leftOuter + step + 1]);
        if (b1 >= 0 && b2 >= 0) stemDG += NN_DG37[b1][b2];
      }
      if (cleaned[leftOuter] === "A" || cleaned[leftOuter] === "T") stemDG += 0.5;
      if (cleaned[s1] === "A" || cleaned[s1] === "T") stemDG += 0.5;
      if (stemDG < bestDG) {
        bestDG = stemDG;
        best = { s1: leftOuter, s2: rightStart, stemLen: k };
      }
    }
  }

  if (!best || bestDG >= -0.5) return null;
  const leftStem = cleaned.slice(best.s1, best.s1 + best.stemLen);
  const loopSeq = cleaned.slice(best.s1 + best.stemLen, best.s2);
  const rightStemRev = cleaned.slice(best.s2, best.s2 + best.stemLen).split("").reverse().join("");
  const bonds = "|".repeat(best.stemLen);
  return {
    deltaG: bestDG,
    matchedBases: best.stemLen,
    topLine: `5'-${leftStem}\\`,
    bondLine: `   ${bonds}  (${loopSeq})`,
    bottomLine: `3'-${rightStemRev}/`
  };
}

export function predictPrimerDimer(seqA: string, seqB: string): StructureAlignment | null {
  const a = cleanDNA(seqA);
  const bFwd = cleanDNA(seqB);
  if (a.length < 4 || bFwd.length < 4) return null;
  const bRev = bFwd.split("").reverse().join("");
  const nA = a.length;
  const nB = bRev.length;

  let bestDG = 0.0;
  let bestShift = 0;
  let bestMatches = 0;

  for (let shift = -(nB - 3); shift <= nA - 3; shift++) {
    const ovStart = Math.max(0, shift);
    const ovEnd = Math.min(nA, shift + nB);
    const ovLen = ovEnd - ovStart;
    if (ovLen < 3) continue;

    let runStart = -1;
    let bestLocalDG = 0.0;
    let totalMatched = 0;

    for (let i = ovStart; i < ovEnd; i++) {
      const j = i - shift;
      const match = isWatsonCrick(a[i], bRev[j]);
      if (match) {
        totalMatched += 1;
        if (runStart === -1) runStart = i;
      }
      if (!match || i === ovEnd - 1) {
        if (runStart !== -1) {
          const runEnd = match ? i : i - 1;
          const runLen = runEnd - runStart + 1;
          if (runLen >= 3) {
            let dg = 1.96;
            for (let p = runStart; p < runEnd; p++) {
              const b1 = baseIndex(a[p]);
              const b2 = baseIndex(a[p + 1]);
              if (b1 >= 0 && b2 >= 0) dg += NN_DG37[b1][b2];
            }
            if (a[runStart] === "A" || a[runStart] === "T") dg += 0.5;
            if (a[runEnd] === "A" || a[runEnd] === "T") dg += 0.5;
            const touches3PrimeA = runEnd === nA - 1;
            const touches3PrimeB = runStart - shift === 0;
            if (touches3PrimeA && touches3PrimeB) dg -= 0.8;
            if (dg < bestLocalDG) bestLocalDG = dg;
          }
          runStart = -1;
        }
      }
    }

    if (bestLocalDG < bestDG) {
      bestDG = bestLocalDG;
      bestShift = shift;
      bestMatches = totalMatched;
    }
  }

  if (bestDG >= -1.0) return null;

  const leftPadA = bestShift < 0 ? -bestShift : 0;
  const leftPadB = bestShift > 0 ? bestShift : 0;
  const totalWidth = Math.max(leftPadA + nA, leftPadB + nB);
  const bondChars = new Array<string>(totalWidth).fill(" ");
  const ovStart = Math.max(0, bestShift);
  const ovEnd = Math.min(nA, bestShift + nB);
  for (let i = ovStart; i < ovEnd; i++) {
    const j = i - bestShift;
    if (isWatsonCrick(a[i], bRev[j])) bondChars[leftPadA + i] = "|";
  }
  return {
    deltaG: bestDG,
    matchedBases: bestMatches,
    topLine: " ".repeat(leftPadA) + `5'-${a}-3'`,
    bondLine: "   " + bondChars.join(""),
    bottomLine: " ".repeat(leftPadB) + `3'-${bRev}-5'`
  };
}

export function predictSelfDimer(sequence: string): StructureAlignment | null {
  return predictPrimerDimer(sequence, sequence);
}

export function analyzePrimer(sequence: string, conditions: PrimerReactionConditions = defaultConditions()): PrimerMetrics {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n === 0) {
    return {
      sequence: "", length: 0, gcPercent: 0, tmCelsius: 0, gcClamp3PrimeCount: 0,
      maxHomopolymer: 0, endStability3PrimeDG: 0, hairpin: null, selfDimer: null, warnings: []
    };
  }

  let gc = 0;
  let maxRun = 1;
  let curRun = 1;
  for (let i = 0; i < n; i++) {
    if (cleaned[i] === "C" || cleaned[i] === "G") gc += 1;
    if (i > 0) {
      if (cleaned[i] === cleaned[i - 1]) {
        curRun += 1;
        if (curRun > maxRun) maxRun = curRun;
      } else {
        curRun = 1;
      }
    }
  }
  const gcPct = (gc * 100.0) / n;
  const clampStart = Math.max(0, n - 5);
  let clampCount = 0;
  for (let i = clampStart; i < n; i++) if (cleaned[i] === "C" || cleaned[i] === "G") clampCount += 1;

  const tm = calculatePrimerTm(cleaned, conditions);
  const endDG = endStability3PrimeDG(cleaned);
  const hairpin = predictHairpin(cleaned);
  const selfDimer = predictSelfDimer(cleaned);

  const warnings: string[] = [];
  if (n < 18 || n > 30) warnings.push(`Length ${n} nt outside 18-30 nt`);
  if (gcPct < 35.0 || gcPct > 65.0) warnings.push(`GC ${gcPct.toFixed(1)}% outside 35-65%`);
  if (maxRun >= 5) warnings.push(`Homopolymer run of ${maxRun} nt`);
  if (clampCount === 0) warnings.push("No 3' GC clamp");
  if (clampCount >= 4) warnings.push(`Strong 3' GC clamp (${clampCount}/5)`);
  if (endDG < -9.0) warnings.push(`Sticky 3' end (ΔG ${endDG.toFixed(1)} kcal/mol)`);
  if (hairpin && hairpin.deltaG < -3.0) warnings.push(`Hairpin risk (ΔG ${hairpin.deltaG.toFixed(1)})`);
  if (selfDimer && selfDimer.deltaG < -6.0) warnings.push(`Self-dimer risk (ΔG ${selfDimer.deltaG.toFixed(1)})`);

  return {
    sequence: cleaned, length: n, gcPercent: gcPct, tmCelsius: tm, gcClamp3PrimeCount: clampCount,
    maxHomopolymer: maxRun, endStability3PrimeDG: endDG, hairpin, selfDimer, warnings
  };
}

export function findPrimerBindingSites(primer: string, template: string, maxMismatches = 2): PrimerBindingHit[] {
  const pClean = cleanDNA(primer);
  const tClean = cleanDNA(template);
  const pLen = pClean.length;
  const tLen = tClean.length;
  if (pLen < 8 || tLen < pLen) return [];
  const pRev = reverseComplement(pClean);

  const hits: PrimerBindingHit[] = [];
  for (let s = 0; s <= tLen - pLen; s++) {
    let mmFwd = 0;
    for (let k = 0; k < pLen; k++) {
      if (tClean[s + k] !== pClean[k]) {
        mmFwd += 1;
        if (mmFwd > maxMismatches) break;
      }
    }
    if (mmFwd <= maxMismatches) hits.push({ id: uid("bind"), start: s + 1, end: s + pLen, strand: 1, mismatches: mmFwd });

    let mmRev = 0;
    for (let k = 0; k < pLen; k++) {
      if (tClean[s + k] !== pRev[k]) {
        mmRev += 1;
        if (mmRev > maxMismatches) break;
      }
    }
    if (mmRev <= maxMismatches) hits.push({ id: uid("bind"), start: s + 1, end: s + pLen, strand: -1, mismatches: mmRev });
  }
  return hits.sort((a, b) => a.mismatches - b.mismatches || a.start - b.start);
}

export function primerPresetParameters(preset: PrimerPreset, sequenceLength = 1000): PrimerDesignParameters {
  const base = {
    productSizeMin: 300, productSizeMax: 1000, primerLenMin: 18, primerLenMax: 25, primerLenOpt: 20,
    tmMin: 57.0, tmMax: 63.0, tmOpt: 60.0, maxTmDiff: 2.0, gcMin: 40.0, gcMax: 60.0,
    maxPolyX: 4, require3PrimeGCClamp: false, maxResults: 10, conditions: defaultConditions()
  };
  switch (preset) {
    case "Standard PCR": {
      const pMax = Math.max(150, Math.min(1000, sequenceLength));
      const pMin = Math.min(300, Math.max(80, Math.floor(pMax / 2)));
      return { ...base, productSizeMin: pMin, productSizeMax: pMax };
    }
    case "RT-qPCR": {
      const pMax = Math.max(80, Math.min(200, sequenceLength));
      const pMin = Math.min(80, pMax);
      return { ...base, productSizeMin: pMin, productSizeMax: pMax, primerLenMax: 24, tmMin: 58.0, tmMax: 62.0, maxTmDiff: 1.0, gcMin: 45.0 };
    }
    case "Cloning / Full-Length": {
      const pMax = Math.max(100, sequenceLength);
      const pMin = Math.max(60, Math.floor(sequenceLength * 0.75));
      return { ...base, productSizeMin: pMin, productSizeMax: pMax, primerLenMax: 28, primerLenOpt: 22, tmMin: 55.0, tmMax: 66.0, maxTmDiff: 3.0, gcMin: 35.0, gcMax: 65.0 };
    }
    case "Custom":
      return base;
  }
}

interface SingleCandidate {
  start0: number;
  end0: number;
  metrics: PrimerMetrics;
  offTargetCount: number;
  singlePenalty: number;
}

export function designPrimerPairs(template: string, params: PrimerDesignParameters): PrimerPairCandidate[] {
  const cleanTpl = cleanDNA(template);
  const n = cleanTpl.length;
  const minLen = Math.max(14, params.primerLenMin);
  const maxLen = Math.max(minLen, Math.min(35, params.primerLenMax));
  if (n < minLen * 2) return [];

  const kmerLen = 12;
  const kmerFreq = new Map<number, number>();
  const encode2Bit = (b: string): number => (b === "A" ? 0 : b === "C" ? 1 : b === "G" ? 2 : 3);
  if (n >= kmerLen) {
    const mask = (1 << (2 * kmerLen)) - 1;
    let fwdCode = 0;
    for (let i = 0; i < n; i++) {
      fwdCode = ((fwdCode << 2) | encode2Bit(cleanTpl[i])) & mask;
      if (i >= kmerLen - 1) kmerFreq.set(fwdCode, (kmerFreq.get(fwdCode) ?? 0) + 1);
    }
    const rc = reverseComplement(cleanTpl);
    let revCode = 0;
    for (let i = 0; i < n; i++) {
      revCode = ((revCode << 2) | encode2Bit(rc[i])) & mask;
      if (i >= kmerLen - 1) kmerFreq.set(revCode, (kmerFreq.get(revCode) ?? 0) + 1);
    }
  }

  const offTargetCountFor3Prime = (primerSeq: string): number => {
    if (primerSeq.length < kmerLen) return 0;
    let code = 0;
    for (let i = primerSeq.length - kmerLen; i < primerSeq.length; i++) {
      code = (code << 2) | encode2Bit(primerSeq[i]);
    }
    const freq = kmerFreq.get(code) ?? 1;
    return Math.max(0, freq - 1);
  };

  const pMin = Math.max(minLen * 2, params.productSizeMin);
  const pMax = Math.max(pMin, Math.min(n, params.productSizeMax));

  let fwdSearchStart: number;
  let fwdSearchEnd: number;
  let revSearchStart: number;
  let revSearchEnd: number;

  if (params.targetStart != null && params.targetEnd != null) {
    const ts = Math.max(0, Math.min(n - 1, Math.min(params.targetStart, params.targetEnd) - 1));
    const te = Math.max(ts, Math.min(n - 1, Math.max(params.targetStart, params.targetEnd) - 1));
    const targetSpan = te - ts + 1;
    if (targetSpan + minLen * 2 <= pMax && ts >= minLen && n - 1 - te >= minLen) {
      fwdSearchStart = Math.max(0, te - pMax + 1);
      fwdSearchEnd = Math.max(fwdSearchStart, ts - minLen);
      revSearchStart = Math.min(n - minLen, te + 1);
      revSearchEnd = Math.min(n - minLen, ts + pMax - minLen);
    } else {
      fwdSearchStart = ts;
      fwdSearchEnd = Math.max(ts, Math.min(te - minLen + 1, n - minLen));
      revSearchStart = Math.min(n - minLen, ts + pMin - maxLen);
      revSearchEnd = Math.min(n - minLen, te - minLen + 1);
    }
  } else {
    fwdSearchStart = 0;
    fwdSearchEnd = Math.max(0, n - pMin);
    revSearchStart = Math.max(0, pMin - maxLen);
    revSearchEnd = Math.max(0, n - minLen);
  }

  const fwdStride = Math.max(1, Math.floor((fwdSearchEnd - fwdSearchStart) / 600));
  const revStride = Math.max(1, Math.floor((revSearchEnd - revSearchStart) / 600));

  const evaluateCandidate = (start0: number, len: number, isReverse: boolean): SingleCandidate | null => {
    const end0 = start0 + len - 1;
    if (start0 < 0 || end0 >= n) return null;
    const rawSlice = cleanTpl.slice(start0, end0 + 1);
    const primerSeq = isReverse ? reverseComplement(rawSlice) : rawSlice;

    let gc = 0;
    let maxRun = 1;
    let curRun = 1;
    for (let i = 0; i < primerSeq.length; i++) {
      if (primerSeq[i] === "C" || primerSeq[i] === "G") gc += 1;
      if (i > 0) {
        if (primerSeq[i] === primerSeq[i - 1]) {
          curRun += 1;
          if (curRun > maxRun) maxRun = curRun;
        } else {
          curRun = 1;
        }
      }
    }
    const gcPct = (gc * 100.0) / primerSeq.length;
    if (gcPct < params.gcMin || gcPct > params.gcMax) return null;
    if (maxRun > params.maxPolyX) return null;

    const tm = calculatePrimerTm(primerSeq, params.conditions);
    if (tm < params.tmMin || tm > params.tmMax) return null;

    const metrics = analyzePrimer(primerSeq, params.conditions);
    if (params.require3PrimeGCClamp && (metrics.gcClamp3PrimeCount < 1 || metrics.gcClamp3PrimeCount > 3)) return null;

    const offTarget = offTargetCountFor3Prime(primerSeq);
    let penalty = Math.abs(metrics.tmCelsius - params.tmOpt) * 1.5
      + Math.abs(metrics.length - params.primerLenOpt) * 0.4
      + Math.abs(metrics.gcPercent - 50.0) * 0.08
      + offTarget * 4.0;
    if (metrics.hairpin && metrics.hairpin.deltaG < -2.0) penalty += Math.abs(metrics.hairpin.deltaG + 2.0) * 1.8;
    if (metrics.selfDimer && metrics.selfDimer.deltaG < -5.0) penalty += Math.abs(metrics.selfDimer.deltaG + 5.0) * 1.5;
    if (metrics.endStability3PrimeDG < -9.0) penalty += Math.abs(metrics.endStability3PrimeDG + 9.0) * 1.2;
    if (metrics.gcClamp3PrimeCount === 0 || metrics.gcClamp3PrimeCount >= 4) penalty += 1.5;

    return { start0, end0, metrics, offTargetCount: offTarget, singlePenalty: penalty };
  };

  const collectPool = (rangeStart: number, rangeEnd: number, strideStep: number, isReverse: boolean): SingleCandidate[] => {
    if (rangeStart > rangeEnd) return [];
    const bestAtPos: SingleCandidate[] = [];
    for (let pos = rangeStart; pos <= rangeEnd; pos += strideStep) {
      let bestHere: SingleCandidate | null = null;
      for (let len = minLen; len <= maxLen; len++) {
        const cand = evaluateCandidate(pos, len, isReverse);
        if (cand && (!bestHere || cand.singlePenalty < bestHere.singlePenalty)) bestHere = cand;
      }
      if (bestHere) bestAtPos.push(bestHere);
    }
    const sorted = bestAtPos.sort((a, b) => a.singlePenalty - b.singlePenalty);
    const selected: SingleCandidate[] = [];
    for (const cand of sorted) {
      if (selected.length >= 90) break;
      if (!selected.some((s) => Math.abs(s.start0 - cand.start0) < 4)) selected.push(cand);
    }
    return selected;
  };

  const fwdPool = collectPool(fwdSearchStart, fwdSearchEnd, fwdStride, false);
  const revPool = collectPool(revSearchStart, revSearchEnd, revStride, true);
  if (fwdPool.length === 0 || revPool.length === 0) return [];

  const pairs: PrimerPairCandidate[] = [];
  for (const f of fwdPool) {
    for (const r of revPool) {
      if (r.start0 <= f.end0) continue;
      const prodLen = r.end0 - f.start0 + 1;
      if (prodLen < pMin || prodLen > pMax) continue;
      const tmDiff = Math.abs(f.metrics.tmCelsius - r.metrics.tmCelsius);
      if (tmDiff > params.maxTmDiff) continue;

      const hetero = predictPrimerDimer(f.metrics.sequence, r.metrics.sequence);
      let totalPenalty = f.singlePenalty + r.singlePenalty + tmDiff * 2.0;
      if (hetero && hetero.deltaG < -5.0) totalPenalty += Math.abs(hetero.deltaG + 5.0) * 2.0;

      let pGC = 0;
      for (let idx = f.start0; idx <= r.end0; idx++) if (cleanTpl[idx] === "C" || cleanTpl[idx] === "G") pGC += 1;
      const prodGCPct = (pGC * 100.0) / prodLen;

      pairs.push({
        id: uid("pair"),
        rank: 0,
        forward: f.metrics,
        reverse: r.metrics,
        forwardStart: f.start0 + 1,
        forwardEnd: f.end0 + 1,
        reverseStart: r.start0 + 1,
        reverseEnd: r.end0 + 1,
        productLength: prodLen,
        productGCPercent: prodGCPct,
        tmDifference: tmDiff,
        heteroDimer: hetero,
        penaltyScore: totalPenalty,
        offTargetRiskCount: f.offTargetCount + r.offTargetCount
      });
    }
  }

  const sortedPairs = pairs.sort((a, b) => a.penaltyScore - b.penaltyScore);
  const finalPairs: PrimerPairCandidate[] = [];
  for (const p of sortedPairs) {
    if (finalPairs.length >= params.maxResults) break;
    const tooClose = finalPairs.some((e) => Math.abs(e.forwardStart - p.forwardStart) < 10 && Math.abs(e.reverseEnd - p.reverseEnd) < 10);
    if (!tooClose) {
      finalPairs.push({ ...p, rank: finalPairs.length + 1 });
    }
  }
  return finalPairs;
}

export function primerPairToFeatures(pair: PrimerPairCandidate, labelPrefix: string): SequenceFeature[] {
  return [
    {
      id: uid("feat"),
      type: "primer_bind",
      label: `${labelPrefix}_F${pair.rank}`,
      start: pair.forwardStart,
      end: pair.forwardEnd,
      strand: 1
    },
    {
      id: uid("feat"),
      type: "primer_bind",
      label: `${labelPrefix}_R${pair.rank}`,
      start: pair.reverseStart,
      end: pair.reverseEnd,
      strand: -1
    }
  ];
}

export function primerPairOrderText(pair: PrimerPairCandidate, baseName: string): string {
  const safe = baseName.replace(/ /g, "_");
  return [
    `${safe}_F${pair.rank}\t${pair.forward.sequence}\t${pair.forward.length}nt\tTm=${pair.forward.tmCelsius.toFixed(1)}C\tGC=${pair.forward.gcPercent.toFixed(1)}%`,
    `${safe}_R${pair.rank}\t${pair.reverse.sequence}\t${pair.reverse.length}nt\tTm=${pair.reverse.tmCelsius.toFixed(1)}C\tGC=${pair.reverse.gcPercent.toFixed(1)}%`,
    `# Amplicon: ${pair.productLength} bp (${pair.forwardStart}..${pair.reverseEnd}), ΔTm=${pair.tmDifference.toFixed(2)}°C`
  ].join("\n");
}

export function primerPairsToTSV(pairs: PrimerPairCandidate[], sequenceName: string): string {
  const header = "Sequence\tRank\tForward_5to3\tFwd_Start\tFwd_End\tFwd_Len\tFwd_Tm_C\tFwd_GC_Pct\tReverse_5to3\tRev_Start\tRev_End\tRev_Len\tRev_Tm_C\tRev_GC_Pct\tProduct_bp\tProduct_GC_Pct\tDelta_Tm_C\tHeteroDimer_dG\tPenalty";
  const rows = pairs.map((p) => [
    sequenceName.replace(/\t/g, " "),
    p.rank.toFixed(0),
    p.forward.sequence,
    p.forwardStart.toFixed(0),
    p.forwardEnd.toFixed(0),
    p.forward.length.toFixed(0),
    p.forward.tmCelsius.toFixed(2),
    p.forward.gcPercent.toFixed(1),
    p.reverse.sequence,
    p.reverseStart.toFixed(0),
    p.reverseEnd.toFixed(0),
    p.reverse.length.toFixed(0),
    p.reverse.tmCelsius.toFixed(2),
    p.reverse.gcPercent.toFixed(1),
    p.productLength.toFixed(0),
    p.productGCPercent.toFixed(1),
    p.tmDifference.toFixed(2),
    p.heteroDimer ? p.heteroDimer.deltaG.toFixed(2) : "0.00",
    p.penaltyScore.toFixed(2)
  ].join("\t"));
  return [header, ...rows].join("\n") + "\n";
}
