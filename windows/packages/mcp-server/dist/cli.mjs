#!/usr/bin/env node

// src/cli.ts
import readline from "node:readline";

// ../bio-core/src/models.ts
function uid(prefix = "id") {
  return `${prefix}_${Math.random().toString(36).slice(2, 10)}${Date.now().toString(36).slice(-4)}`;
}
function isNucleic(t) {
  return t === "dna" || t === "rna";
}
function ungapped(seq) {
  return seq.replace(/-/g, "");
}
function inferSequenceType(raw) {
  const clean = raw.toUpperCase().replace(/[^A-Z]/g, "");
  if (!clean.length) return "dna";
  let nuc = 0;
  let uCount = 0;
  for (let i = 0; i < clean.length; i++) {
    const ch = clean[i];
    if ("ACGTUNRYSWKMBDHV".includes(ch)) nuc++;
    if (ch === "U") uCount++;
  }
  if (nuc / clean.length >= 0.85) {
    return uCount > 0 ? "rna" : "dna";
  }
  return "protein";
}

// ../bio-core/src/parsers.ts
function stripBOM(text) {
  return text.charCodeAt(0) === 65279 ? text.slice(1) : text;
}
function parseFasta(text) {
  const clean = stripBOM(text).replace(/\r\n?/g, "\n");
  const lines = clean.split("\n");
  const records = [];
  let currentName = "";
  let currentDesc = "";
  let buf = [];
  const flush = () => {
    if (!currentName) return;
    const raw = buf.join("").toUpperCase().replace(/[^A-Z*\-]/g, "");
    if (raw.length > 0) {
      records.push({
        id: uid("seq"),
        name: currentName,
        description: currentDesc,
        rawSequence: raw,
        type: inferSequenceType(raw),
        features: []
      });
    }
  };
  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith(">")) {
      flush();
      const header = trimmed.slice(1).trim();
      const spaceIdx = header.search(/\s/);
      if (spaceIdx >= 0) {
        currentName = header.slice(0, spaceIdx);
        currentDesc = header.slice(spaceIdx + 1).trim();
      } else {
        currentName = header || `Sequence_${records.length + 1}`;
        currentDesc = "";
      }
      buf = [];
    } else if (currentName) {
      buf.push(trimmed);
    }
  }
  flush();
  return records;
}
function formatFasta(records, lineWidth = 80) {
  return records.map((r) => {
    const header = r.description ? `>${r.name} ${r.description}` : `>${r.name}`;
    const chunks = [];
    for (let i = 0; i < r.rawSequence.length; i += lineWidth) {
      chunks.push(r.rawSequence.slice(i, i + lineWidth));
    }
    return `${header}
${chunks.join("\n")}`;
  }).join("\n") + "\n";
}
function serializeNewick(root) {
  const escapeLabel = (name) => {
    if (!name) return "";
    if (/[\s(),:;'"[\]]/.test(name)) {
      return `'${name.replace(/'/g, "''")}'`;
    }
    return name;
  };
  const fmt = (node) => {
    let out = "";
    if (node.children.length > 0) {
      out += `(${node.children.map(fmt).join(",")})`;
      if (node.support !== void 0) {
        out += Number.isInteger(node.support) ? `${node.support}` : node.support.toFixed(2);
      } else if (node.name) {
        out += escapeLabel(node.name);
      }
    } else {
      out += escapeLabel(node.name);
    }
    if (node.branchLength !== void 0) {
      out += `:${node.branchLength.toFixed(6)}`;
    }
    return out;
  };
  return `${fmt(root)};`;
}

// ../bio-core/src/alignment.ts
var VIRTUAL_PADDING_CELL_THRESHOLD = 2e6;
var VALID_NUC_ASCII = new Uint8Array(128);
for (const ch of "ACGTU") VALID_NUC_ASCII[ch.charCodeAt(0)] = 1;
var VALID_AA_ASCII = new Uint8Array(128);
for (const ch of "ACDEFGHIKLMNPQRSTVWY") VALID_AA_ASCII[ch.charCodeAt(0)] = 1;
var DNA_BITMASK = new Uint8Array(128);
DNA_BITMASK[65] = 1;
DNA_BITMASK[67] = 2;
DNA_BITMASK[71] = 4;
DNA_BITMASK[84] = 8;
DNA_BITMASK[85] = 8;
DNA_BITMASK[82] = 5;
DNA_BITMASK[89] = 10;
DNA_BITMASK[83] = 6;
DNA_BITMASK[87] = 9;
DNA_BITMASK[75] = 12;
DNA_BITMASK[77] = 3;
DNA_BITMASK[66] = 14;
DNA_BITMASK[68] = 13;
DNA_BITMASK[72] = 11;
DNA_BITMASK[86] = 7;
var BITMASK_TO_IUPAC = ["-", "A", "C", "M", "G", "R", "S", "V", "T", "W", "Y", "H", "K", "D", "B", "N"];
function aaGroupMask(group) {
  let mask = 0;
  for (let i = 0; i < group.length; i++) {
    mask |= 1 << group.charCodeAt(i) - 65;
  }
  return mask;
}
var STRONG_GROUP_MASKS = ["STA", "NEQK", "NHQK", "NDEQ", "QHRK", "MILV", "MILF", "HY", "FYW"].map(aaGroupMask);
var WEAK_GROUP_MASKS = [
  "CSA",
  "ATV",
  "SAG",
  "STNK",
  "STPA",
  "SGND",
  "SNDEQK",
  "NDEQHK",
  "NEQHRK",
  "FVLIM",
  "HFY"
].map(aaGroupMask);
var DASH_CODE = 45;
function maxSequenceLength(sequences) {
  let maxLen = 0;
  for (let i = 0; i < sequences.length; i++) {
    const len = sequences[i].rawSequence.length;
    if (len > maxLen) maxLen = len;
  }
  return maxLen;
}
function buildColumnLogoFromCounts(counts, seenCodes, seenLen, validMask, nSeq, maxBits) {
  let validLogoCount = 0;
  for (let i = 0; i < seenLen; i++) {
    const code = seenCodes[i];
    if (validMask[code]) validLogoCount += counts[code];
  }
  if (validLogoCount === 0) {
    return { totalBits: 0, maxBits, occupancy: 0, letters: [] };
  }
  const occupancy = validLogoCount / nSeq;
  let entropy = 0;
  for (let i = 0; i < seenLen; i++) {
    const code = seenCodes[i];
    if (!validMask[code]) continue;
    const p = counts[code] / validLogoCount;
    if (p > 0) entropy -= p * Math.log2(p);
  }
  const totalBits = Math.max(0, occupancy * Math.max(0, maxBits - entropy));
  const letters = [];
  for (let i = 0; i < seenLen; i++) {
    const code = seenCodes[i];
    if (!validMask[code]) continue;
    const cnt = counts[code];
    const pValid = cnt / validLogoCount;
    letters.push({
      symbol: String.fromCharCode(code),
      frequency: cnt / nSeq,
      bits: pValid * totalBits
    });
  }
  letters.sort((a, b) => {
    if (Math.abs(a.bits - b.bits) > 1e-12) return a.bits - b.bits;
    if (Math.abs(a.frequency - b.frequency) > 1e-12) return a.frequency - b.frequency;
    return a.symbol < b.symbol ? -1 : a.symbol > b.symbol ? 1 : 0;
  });
  return { totalBits, maxBits, occupancy, letters };
}
function computeColumnLogoProfile(sequences, col, type) {
  const nuc = isNucleic(type);
  const maxBits = nuc ? Math.log2(4) : Math.log2(20);
  const nSeq = sequences.length;
  if (nSeq === 0 || col < 0) {
    return { totalBits: 0, maxBits, occupancy: 0, letters: [] };
  }
  const validMask = nuc ? VALID_NUC_ASCII : VALID_AA_ASCII;
  const counts = new Uint32Array(128);
  const seenCodes = new Uint8Array(128);
  let seenLen = 0;
  for (let row = 0; row < nSeq; row++) {
    const raw = sequences[row].rawSequence;
    if (col >= raw.length) continue;
    const code = raw.charCodeAt(col);
    if (code === DASH_CODE || code >= 128) continue;
    if (counts[code] === 0) seenCodes[seenLen++] = code;
    counts[code]++;
  }
  return buildColumnLogoFromCounts(counts, seenCodes, seenLen, validMask, nSeq, maxBits);
}
function getColumnLogoProfile(alignment, col) {
  const existing = alignment.statistics.logoColumns[col];
  if (existing) return existing;
  return computeColumnLogoProfile(alignment.sequences, col, alignment.sequenceType);
}
function computeAlignmentStatistics(sequences, type) {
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
  const maxLen = maxSequenceLength(sequences);
  const nuc = isNucleic(type);
  const maxBits = nuc ? Math.log2(4) : Math.log2(20);
  const validMask = nuc ? VALID_NUC_ASCII : VALID_AA_ASCII;
  const eagerLogo = nSeq * maxLen <= VIRTUAL_PADDING_CELL_THRESHOLD;
  const rawSeqs = new Array(nSeq);
  const seqLens = new Int32Array(nSeq);
  for (let r = 0; r < nSeq; r++) {
    const raw = sequences[r].rawSequence;
    rawSeqs[r] = raw;
    seqLens[r] = raw.length;
  }
  const consensusArr = new Array(maxLen);
  const iupacArr = new Array(maxLen);
  const clustalArr = new Array(maxLen);
  const isColumnConserved = new Array(maxLen);
  const conservationScores = new Array(maxLen);
  const logoColumns = eagerLogo ? new Array(maxLen) : [];
  const counts = new Uint32Array(128);
  const seenCodes = new Uint8Array(128);
  let identicalColumns = 0;
  for (let col = 0; col < maxLen; col++) {
    let seenLen = 0;
    let nonGapCount = 0;
    for (let row = 0; row < nSeq; row++) {
      if (col >= seqLens[row]) continue;
      const code = rawSeqs[row].charCodeAt(col);
      if (code === DASH_CODE || code >= 128) continue;
      if (counts[code] === 0) seenCodes[seenLen++] = code;
      counts[code]++;
      nonGapCount++;
    }
    if (nonGapCount === 0) {
      consensusArr[col] = "-";
      iupacArr[col] = "-";
      isColumnConserved[col] = false;
      conservationScores[col] = 0;
      clustalArr[col] = " ";
      if (eagerLogo) {
        logoColumns[col] = { totalBits: 0, maxBits, occupancy: 0, letters: [] };
      }
      continue;
    }
    if (eagerLogo) {
      logoColumns[col] = buildColumnLogoFromCounts(counts, seenCodes, seenLen, validMask, nSeq, maxBits);
    }
    let topCode = DASH_CODE;
    let topCount = -1;
    let dnaBits = 0;
    let aaBits = 0;
    let aaAllUpperAlpha = true;
    for (let i = 0; i < seenLen; i++) {
      const code = seenCodes[i];
      const cnt = counts[code];
      if (cnt > topCount || cnt === topCount && code < topCode) {
        topCode = code;
        topCount = cnt;
      }
      if (nuc) {
        dnaBits |= DNA_BITMASK[code] || 15;
      } else if (code >= 65 && code <= 90) {
        aaBits |= 1 << code - 65;
      } else {
        aaAllUpperAlpha = false;
      }
      counts[code] = 0;
    }
    const topChar = String.fromCharCode(topCode);
    const score = topCount / nSeq;
    const isConserved = nonGapCount === nSeq && seenLen === 1;
    consensusArr[col] = topChar;
    iupacArr[col] = nuc ? BITMASK_TO_IUPAC[dnaBits] : topChar;
    isColumnConserved[col] = isConserved;
    conservationScores[col] = score;
    if (isConserved) {
      identicalColumns++;
      clustalArr[col] = "*";
    } else if (!nuc && nonGapCount === nSeq && aaAllUpperAlpha) {
      let sym = " ";
      for (let g = 0; g < STRONG_GROUP_MASKS.length; g++) {
        if ((aaBits & ~STRONG_GROUP_MASKS[g]) === 0) {
          sym = ":";
          break;
        }
      }
      if (sym === " ") {
        for (let g = 0; g < WEAK_GROUP_MASKS.length; g++) {
          if ((aaBits & ~WEAK_GROUP_MASKS[g]) === 0) {
            sym = ".";
            break;
          }
        }
      }
      clustalArr[col] = sym;
    } else if (score >= 0.8) {
      clustalArr[col] = ":";
    } else if (score >= 0.5) {
      clustalArr[col] = ".";
    } else {
      clustalArr[col] = " ";
    }
  }
  return {
    alignmentLength: maxLen,
    consensus: consensusArr.join(""),
    iupacConsensus: iupacArr.join(""),
    isColumnConserved,
    conservationScores,
    clustalSymbols: clustalArr.join(""),
    identicalColumns,
    variableColumns: Math.max(0, maxLen - identicalColumns),
    identityPercentage: maxLen > 0 ? identicalColumns / maxLen * 100 : 0,
    logoColumns
  };
}
function createAlignmentResult(params) {
  const seqType = params.sequenceType ?? params.sequences[0]?.type ?? "dna";
  return {
    id: params.id ?? uid("aln"),
    name: params.name,
    engine: params.engine,
    createdAt: (/* @__PURE__ */ new Date()).toISOString(),
    sequenceType: seqType,
    sequences: params.sequences,
    commandLine: params.commandLine ?? "",
    stderrLog: params.stderrLog ?? "",
    statistics: computeAlignmentStatistics(params.sequences, seqType)
  };
}
function computePairwiseMatrix(alignment) {
  const n = alignment.sequences.length;
  const len = alignment.statistics.alignmentLength;
  const names = alignment.sequences.map((s) => s.name);
  const cells = Array.from(
    { length: n },
    () => Array.from({ length: n }, () => ({ comparedSites: 0, identicalSites: 0, diffCount: 0, identityPercent: 100 }))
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
      const pct = compared > 0 ? identical / compared * 100 : 0;
      const cell = { comparedSites: compared, identicalSites: identical, diffCount: diff, identityPercent: pct };
      cells[i][j] = cell;
      cells[j][i] = cell;
    }
  }
  return { sequenceNames: names, cells };
}
var AA_ORDER = "ARNDCQEGHILKMFPSTWYV";
var AA_INDEX = new Map(AA_ORDER.split("").map((c, i) => [c, i]));

// ../bio-core/src/translation.ts
var STANDARD_CODON_MAP = {
  TTT: "F",
  TTC: "F",
  TTA: "L",
  TTG: "L",
  TCT: "S",
  TCC: "S",
  TCA: "S",
  TCG: "S",
  TAT: "Y",
  TAC: "Y",
  TAA: "*",
  TAG: "*",
  TGT: "C",
  TGC: "C",
  TGA: "*",
  TGG: "W",
  CTT: "L",
  CTC: "L",
  CTA: "L",
  CTG: "L",
  CCT: "P",
  CCC: "P",
  CCA: "P",
  CCG: "P",
  CAT: "H",
  CAC: "H",
  CAA: "Q",
  CAG: "Q",
  CGT: "R",
  CGC: "R",
  CGA: "R",
  CGG: "R",
  ATT: "I",
  ATC: "I",
  ATA: "I",
  ATG: "M",
  ACT: "T",
  ACC: "T",
  ACA: "T",
  ACG: "T",
  AAT: "N",
  AAC: "N",
  AAA: "K",
  AAG: "K",
  AGT: "S",
  AGC: "S",
  AGA: "R",
  AGG: "R",
  GTT: "V",
  GTC: "V",
  GTA: "V",
  GTG: "V",
  GCT: "A",
  GCC: "A",
  GCA: "A",
  GCG: "A",
  GAT: "D",
  GAC: "D",
  GAA: "E",
  GAG: "E",
  GGT: "G",
  GGC: "G",
  GGA: "G",
  GGG: "G"
};
function translateCodon(codon, table = 1) {
  const c = codon.toUpperCase().replace(/U/g, "T");
  if (c.length < 3) return "X";
  if (table === 2) {
    if (c === "AGA" || c === "AGG") return "*";
    if (c === "ATA") return "M";
    if (c === "TGA") return "W";
  } else if (table === 5) {
    if (c === "AGA" || c === "AGG") return "S";
    if (c === "ATA") return "M";
    if (c === "TGA") return "W";
  }
  return STANDARD_CODON_MAP[c] ?? "X";
}
var COMPLEMENT_MAP = {
  A: "T",
  T: "A",
  U: "A",
  C: "G",
  G: "C",
  R: "Y",
  Y: "R",
  S: "S",
  W: "W",
  K: "M",
  M: "K",
  B: "V",
  V: "B",
  D: "H",
  H: "D",
  N: "N",
  "-": "-"
};
function reverseComplement(seq) {
  const upper = seq.toUpperCase();
  let out = "";
  for (let i = upper.length - 1; i >= 0; i--) {
    out += COMPLEMENT_MAP[upper[i]] ?? "N";
  }
  return out;
}
function findORFs(seq, minAALength = 20, table = 1) {
  const clean = seq.toUpperCase().replace(/-/g, "");
  const len = clean.length;
  const hits = [];
  const scan = (src, strand) => {
    for (const frame of [1, 2, 3]) {
      const offset = frame - 1;
      let startIdx = null;
      let buf = "";
      for (let i = offset; i + 2 < src.length; i += 3) {
        const aa = translateCodon(src.slice(i, i + 3), table);
        if (startIdx === null) {
          if (aa === "M") {
            startIdx = i;
            buf = "M";
          }
        } else {
          if (aa === "*") {
            if (buf.length >= minAALength) {
              const s1 = startIdx + 1;
              const e1 = i + 3;
              hits.push({
                id: uid("orf"),
                strand,
                frame,
                start: strand === 1 ? s1 : len - e1 + 1,
                end: strand === 1 ? e1 : len - s1 + 1,
                aaLength: buf.length,
                protein: buf
              });
            }
            startIdx = null;
            buf = "";
          } else {
            buf += aa;
          }
        }
      }
    }
  };
  scan(clean, 1);
  scan(reverseComplement(clean), -1);
  return hits.sort((a, b) => b.aaLength - a.aaLength);
}

// ../bio-core/src/phylogeny.ts
function createRNG(seed = 42) {
  let a = seed >>> 0;
  return () => {
    a = a + 1831565813 >>> 0;
    let t = Math.imul(a ^ a >>> 15, 1 | a);
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
    return ((t ^ t >>> 14) >>> 0) / 4294967296;
  };
}
function leafCount(node) {
  if (node.children.length === 0) return 1;
  return node.children.reduce((acc, c) => acc + leafCount(c), 0);
}
function leafNames(node) {
  if (node.children.length === 0) return [node.name];
  return node.children.flatMap(leafNames);
}
function pairwiseDistance(a, b, columns, model) {
  let valid = 0, diffs = 0, transitions = 0, purineTs = 0, pyrimidineTs = 0, transversions = 0;
  let cA = 0, cC = 0, cG = 0, cT = 0;
  for (const col of columns) {
    const ca = a[col] ?? "-";
    const cb = b[col] ?? "-";
    if (ca === "-" || cb === "-" || ca === "N" || cb === "N" || ca === "X" || cb === "X") continue;
    valid++;
    if (model === "tamuraNei") {
      const na = ca === "U" ? "T" : ca;
      const nb = cb === "U" ? "T" : cb;
      if (na === "A") cA++;
      else if (na === "C") cC++;
      else if (na === "G") cG++;
      else if (na === "T") cT++;
      if (nb === "A") cA++;
      else if (nb === "C") cC++;
      else if (nb === "G") cG++;
      else if (nb === "T") cT++;
    }
    if (ca !== cb) {
      diffs++;
      if (model === "kimura2P" || model === "tamuraNei") {
        const na = ca === "U" ? "T" : ca;
        const nb = cb === "U" ? "T" : cb;
        if (na === "A" && nb === "G" || na === "G" && nb === "A") {
          transitions++;
          purineTs++;
        } else if (na === "C" && nb === "T" || na === "T" && nb === "C") {
          transitions++;
          pyrimidineTs++;
        } else {
          transversions++;
        }
      }
    }
  }
  if (valid === 0) return 0;
  const p = diffs / valid;
  switch (model) {
    case "pDistance":
      return p;
    case "jukesCantor": {
      const term = 1 - 4 / 3 * p;
      return term > 1e-9 ? Math.max(0, -0.75 * Math.log(term)) : p;
    }
    case "kimura2P": {
      const P = transitions / valid;
      const Q = transversions / valid;
      const t1 = 1 - 2 * P - Q;
      const t2 = 1 - 2 * Q;
      return t1 > 1e-9 && t2 > 1e-9 ? Math.max(0, -0.5 * Math.log(t1) - 0.25 * Math.log(t2)) : p;
    }
    case "tamuraNei": {
      const tot = cA + cC + cG + cT;
      if (tot > 0) {
        const gA = cA / tot, gC = cC / tot, gG = cG / tot, gT = cT / tot;
        const gR = gA + gG, gY = gC + gT;
        const P1 = purineTs / valid, P2 = pyrimidineTs / valid, Q2 = transversions / valid;
        if (gA > 1e-9 && gC > 1e-9 && gG > 1e-9 && gT > 1e-9) {
          const k1 = 2 * gA * gG / gR;
          const k2 = 2 * gC * gT / gY;
          const k3 = 2 * (gR * gY - gA * gG * gY / gR - gC * gT * gR / gY);
          const w1 = 1 - gR * P1 / (2 * gA * gG) - Q2 / (2 * gR);
          const w2 = 1 - gY * P2 / (2 * gC * gT) - Q2 / (2 * gY);
          const w3 = 1 - Q2 / (2 * gR * gY);
          if (w1 > 1e-9 && w2 > 1e-9 && w3 > 1e-9) {
            return Math.max(0, -k1 * Math.log(w1) - k2 * Math.log(w2) - k3 * Math.log(w3));
          }
        }
      }
      const P = transitions / valid, Q = transversions / valid;
      const t1 = 1 - 2 * P - Q, t2 = 1 - 2 * Q;
      return t1 > 1e-9 && t2 > 1e-9 ? Math.max(0, -0.5 * Math.log(t1) - 0.25 * Math.log(t2)) : p;
    }
    case "poisson":
      return Math.max(0, -Math.log(1 - Math.min(p, 0.99)));
    case "kimuraProtein": {
      const inner = 1 - p - 0.2 * p * p;
      return inner > 1e-9 ? Math.max(0, -Math.log(inner)) : Math.max(0, -Math.log(1 - Math.min(p, 0.99)));
    }
  }
}
function computeDistanceMatrix(seqs, columns, model) {
  const n = seqs.length;
  const dist = Array.from({ length: n }, () => new Array(n).fill(0));
  for (let i = 0; i < n; i++) {
    for (let j = i + 1; j < n; j++) {
      const d = pairwiseDistance(seqs[i], seqs[j], columns, model);
      dist[i][j] = d;
      dist[j][i] = d;
    }
  }
  return dist;
}
function buildNJTree(names, distanceMatrix, bioNJ = false) {
  let active = names.map((name) => ({ id: uid("leaf"), name, children: [] }));
  let d = distanceMatrix.map((row) => [...row]);
  let v = distanceMatrix.map((row) => [...row]);
  while (active.length > 3) {
    const m = active.length;
    const r = new Array(m).fill(0);
    for (let i = 0; i < m; i++) {
      let s = 0;
      for (let j = 0; j < m; j++) if (i !== j) s += d[i][j];
      r[i] = s;
    }
    let bi = 0, bj = 1, bestQ = Infinity;
    for (let i = 0; i < m; i++) {
      for (let j = i + 1; j < m; j++) {
        const q = (m - 2) * d[i][j] - r[i] - r[j];
        if (q < bestQ) {
          bestQ = q;
          bi = i;
          bj = j;
        }
      }
    }
    const dij = d[bi][bj];
    const vij = v[bi][bj];
    const limbI = Math.max(0, 0.5 * dij + (r[bi] - r[bj]) / (2 * (m - 2)));
    const limbJ = Math.max(0, dij - limbI);
    const joined = {
      id: uid("int"),
      name: "",
      children: [
        { ...active[bi], branchLength: limbI },
        { ...active[bj], branchLength: limbJ }
      ]
    };
    const rem = [];
    for (let k = 0; k < m; k++) if (k !== bi && k !== bj) rem.push(k);
    let lambda = 0.5;
    if (bioNJ && vij > 1e-12) {
      let diffV = 0;
      for (const k of rem) diffV += v[bj][k] - v[bi][k];
      lambda = Math.min(1, Math.max(0, 0.5 + diffV / (2 * (m - 2) * vij)));
    }
    const nc = rem.length + 1;
    const nd = Array.from({ length: nc }, () => new Array(nc).fill(0));
    const nv = Array.from({ length: nc }, () => new Array(nc).fill(0));
    rem.forEach((oi, ni) => {
      rem.forEach((oj, nj) => {
        nd[ni][nj] = d[oi][oj];
        nv[ni][nj] = v[oi][oj];
      });
      const distNew = bioNJ ? Math.max(0, lambda * (d[bi][oi] - limbI) + (1 - lambda) * (d[bj][oi] - limbJ)) : Math.max(0, 0.5 * (d[bi][oi] + d[bj][oi] - dij));
      const varNew = bioNJ ? Math.max(0, lambda * v[bi][oi] + (1 - lambda) * v[bj][oi] - lambda * (1 - lambda) * vij) : distNew;
      nd[ni][nc - 1] = distNew;
      nd[nc - 1][ni] = distNew;
      nv[ni][nc - 1] = varNew;
      nv[nc - 1][ni] = varNew;
    });
    active = [...rem.map((k) => active[k]), joined];
    d = nd;
    v = nv;
  }
  if (active.length === 3) {
    const d01 = d[0][1], d02 = d[0][2], d12 = d[1][2];
    return {
      id: uid("root"),
      name: "",
      children: [
        { ...active[0], branchLength: Math.max(0, 0.5 * (d01 + d02 - d12)) },
        { ...active[1], branchLength: Math.max(0, 0.5 * (d01 + d12 - d02)) },
        { ...active[2], branchLength: Math.max(0, 0.5 * (d02 + d12 - d01)) }
      ]
    };
  }
  return active[0] ?? { id: uid("root"), name: "", children: [] };
}
function buildUltrametricTree(names, distanceMatrix, weightedBySize) {
  let active = names.map((name) => ({ id: uid("leaf"), name, children: [] }));
  let heights = new Array(names.length).fill(0);
  let sizes = new Array(names.length).fill(1);
  let d = distanceMatrix.map((row) => [...row]);
  while (active.length > 1) {
    const m = active.length;
    let bi = 0, bj = 1, best = Infinity;
    for (let i = 0; i < m; i++) {
      for (let j = i + 1; j < m; j++) {
        if (d[i][j] < best) {
          best = d[i][j];
          bi = i;
          bj = j;
        }
      }
    }
    const newH = Math.max(best / 2, heights[bi], heights[bj]);
    const joined = {
      id: uid("int"),
      name: "",
      children: [
        { ...active[bi], branchLength: Math.max(0, newH - heights[bi]) },
        { ...active[bj], branchLength: Math.max(0, newH - heights[bj]) }
      ]
    };
    const newSize = sizes[bi] + sizes[bj];
    const rem = [];
    for (let k = 0; k < m; k++) if (k !== bi && k !== bj) rem.push(k);
    const nc = rem.length + 1;
    const nd = Array.from({ length: nc }, () => new Array(nc).fill(0));
    rem.forEach((oi, ni) => {
      rem.forEach((oj, nj) => {
        nd[ni][nj] = d[oi][oj];
      });
      const distNew = weightedBySize ? (sizes[bi] * d[bi][oi] + sizes[bj] * d[bj][oi]) / newSize : 0.5 * (d[bi][oi] + d[bj][oi]);
      nd[ni][nc - 1] = distNew;
      nd[nc - 1][ni] = distNew;
    });
    active = [...rem.map((k) => active[k]), joined];
    heights = [...rem.map((k) => heights[k]), newH];
    sizes = [...rem.map((k) => sizes[k]), newSize];
    d = nd;
  }
  return active[0];
}
function ladderize(node, ascending = false) {
  if (node.children.length === 0) return node;
  const kids = node.children.map((c) => ladderize(c, ascending));
  kids.sort((a, b) => {
    const ca = leafCount(a), cb = leafCount(b);
    if (ca !== cb) return ascending ? ca - cb : cb - ca;
    return leafNames(a)[0].localeCompare(leafNames(b)[0]);
  });
  return { ...node, children: kids };
}
function buildUndirectedGraph(root) {
  const adj = /* @__PURE__ */ new Map();
  const names = /* @__PURE__ */ new Map();
  const leaves = [];
  const addNode = (id, name) => {
    if (!adj.has(id)) adj.set(id, []);
    names.set(id, name);
  };
  const walk = (n) => {
    addNode(n.id, n.name);
    if (n.children.length === 0) leaves.push(n.id);
    for (const c of n.children) {
      addNode(c.id, c.name);
      const len = Math.max(0, c.branchLength ?? 1e-3);
      adj.get(n.id).push({ to: c.id, length: len, support: c.support });
      adj.get(c.id).push({ to: n.id, length: len, support: c.support });
      walk(c);
    }
  };
  walk(root);
  const rootEdges = adj.get(root.id);
  if (rootEdges && rootEdges.length === 2) {
    const [e1, e2] = rootEdges;
    const mergedLen = e1.length + e2.length;
    const mergedSup = e1.support ?? e2.support;
    adj.set(e1.to, adj.get(e1.to).filter((e) => e.to !== root.id));
    adj.set(e2.to, adj.get(e2.to).filter((e) => e.to !== root.id));
    adj.get(e1.to).push({ to: e2.to, length: mergedLen, support: mergedSup });
    adj.get(e2.to).push({ to: e1.to, length: mergedLen, support: mergedSup });
    adj.delete(root.id);
  }
  return { adj, names, leaves };
}
function buildRootedFromSplitEdge(adj, names, u, v, lenU, lenV, sup) {
  const buildSub = (curr, parent, bl, s) => {
    const edges = (adj.get(curr) ?? []).filter((e) => e.to !== parent);
    const children = edges.map((e) => buildSub(e.to, curr, e.length, e.support));
    return {
      id: curr,
      name: children.length === 0 ? names.get(curr) ?? "" : "",
      branchLength: bl,
      support: children.length > 0 ? s : void 0,
      children
    };
  };
  return {
    id: uid("root"),
    name: "",
    children: [
      buildSub(u, v, Math.max(0, lenU), sup),
      buildSub(v, u, Math.max(0, lenV), sup)
    ]
  };
}
function midpointRoot(root) {
  if (leafCount(root) < 3) return root;
  const { adj, names, leaves } = buildUndirectedGraph(root);
  const farthestFrom = (start) => {
    const dist = /* @__PURE__ */ new Map([[start, 0]]);
    const parent = /* @__PURE__ */ new Map();
    const edgeLen = /* @__PURE__ */ new Map();
    const stack = [start];
    let farNode = start;
    let maxD = -1;
    while (stack.length > 0) {
      const u = stack.pop();
      const du = dist.get(u);
      if (du > maxD) {
        maxD = du;
        farNode = u;
      }
      for (const e of adj.get(u) ?? []) {
        if (!dist.has(e.to)) {
          dist.set(e.to, du + e.length);
          parent.set(e.to, u);
          edgeLen.set(e.to, e.length);
          stack.push(e.to);
        }
      }
    }
    return { farNode, maxD, parent, edgeLen };
  };
  const p1 = farthestFrom(leaves[0]);
  const p2 = farthestFrom(p1.farNode);
  const path = [];
  let cur = p2.farNode;
  while (cur !== void 0) {
    path.push(cur);
    cur = p2.parent.get(cur);
  }
  const half = p2.maxD / 2;
  let acc = 0;
  for (let i = 0; i < path.length - 1; i++) {
    const u = path[i];
    const v = path[i + 1];
    const e = (adj.get(u) ?? []).find((x) => x.to === v);
    const len = e?.length ?? 0;
    if (acc + len >= half || i === path.length - 2) {
      const dToU = Math.max(0, half - acc);
      const dToV = Math.max(0, len - dToU);
      return buildRootedFromSplitEdge(adj, names, u, v, dToU, dToV, e?.support);
    }
    acc += len;
  }
  return root;
}
function extractCanonicalSplits(root, allTaxa, anchor) {
  const splits = /* @__PURE__ */ new Set();
  const allSet = new Set(allTaxa);
  const collect = (node) => {
    if (node.children.length === 0) return [node.name];
    const sub = node.children.flatMap(collect);
    const compSize = allSet.size - sub.length;
    if (sub.length >= 2 && compSize >= 2) {
      const hasAnchor = sub.includes(anchor);
      const canon = hasAnchor ? allTaxa.filter((t) => !sub.includes(t)) : [...sub];
      canon.sort();
      splits.add(canon.join(""));
    }
    return sub;
  };
  collect(root);
  return splits;
}
function attachSupports(node, allTaxa, anchor, counts, replicates, isRoot) {
  if (node.children.length === 0) return node;
  const children = node.children.map((c) => attachSupports(c, allTaxa, anchor, counts, replicates, false));
  let support = node.support;
  if (!isRoot) {
    const sub = leafNames(node);
    const compSize = allTaxa.length - sub.length;
    if (sub.length >= 2 && compSize >= 2) {
      const hasAnchor = sub.includes(anchor);
      const canon = hasAnchor ? allTaxa.filter((t) => !sub.includes(t)) : [...sub];
      canon.sort();
      const hit = counts.get(canon.join("")) ?? 0;
      support = hit / replicates * 100;
    }
  }
  return { ...node, support, children };
}
function buildDistanceTree(alignment, method, model, bootstrapReplicates = 100, seed = 42) {
  const seqs = alignment.sequences;
  if (seqs.length < 3) throw new Error("At least 3 sequences are required to build a tree.");
  const nCols = alignment.statistics.alignmentLength;
  if (nCols === 0) throw new Error("Alignment length is zero.");
  const rawSeqs = seqs.map((s) => s.rawSequence);
  const names = seqs.map((s) => s.name);
  const allCols = Array.from({ length: nCols }, (_, i) => i);
  const cluster = (dist) => {
    if (method === "bionj") return buildNJTree(names, dist, true);
    if (method === "upgma") return buildUltrametricTree(names, dist, true);
    if (method === "wpgma") return buildUltrametricTree(names, dist, false);
    return buildNJTree(names, dist, false);
  };
  let baseTree = cluster(computeDistanceMatrix(rawSeqs, allCols, model));
  if (bootstrapReplicates > 0) {
    const anchor = [...names].sort()[0];
    const splitCounts = /* @__PURE__ */ new Map();
    const rng = createRNG(seed);
    for (let rep = 0; rep < bootstrapReplicates; rep++) {
      const sampled = Array.from({ length: nCols }, () => Math.floor(rng() * nCols));
      const repTree = cluster(computeDistanceMatrix(rawSeqs, sampled, model));
      for (const s of extractCanonicalSplits(repTree, names, anchor)) {
        splitCounts.set(s, (splitCounts.get(s) ?? 0) + 1);
      }
    }
    baseTree = attachSupports(baseTree, names, anchor, splitCounts, bootstrapReplicates, true);
  }
  if (method === "upgma" || method === "wpgma") {
    return ladderize(baseTree, false);
  }
  return ladderize(midpointRoot(baseTree), false);
}
var AA_BITS = new Map("ARNDCQEGHILKMFPSTWYV".split("").map((c, i) => [c, 1 << i]));
function encodeMask(ch, nuc) {
  if (nuc) {
    switch (ch) {
      case "A":
        return 1;
      case "C":
        return 2;
      case "G":
        return 4;
      case "T":
      case "U":
        return 8;
      case "R":
        return 5;
      case "Y":
        return 10;
      case "S":
        return 6;
      case "W":
        return 9;
      case "K":
        return 12;
      case "M":
        return 3;
      case "B":
        return 14;
      case "D":
        return 13;
      case "H":
        return 11;
      case "V":
        return 7;
      default:
        return 15;
    }
  }
  return AA_BITS.get(ch) ?? (1 << 20) - 1;
}
function cloneMP(t) {
  return { nTaxa: t.nTaxa, adj: t.adj.map((a) => [...a]) };
}
function fitchScore(tree, patterns, activeLimit) {
  if (patterns.length === 0) return 0;
  const root = tree.nTaxa;
  const nNodes = tree.adj.length;
  const parent = new Int32Array(nNodes).fill(-1);
  const order = [];
  const stack = [root];
  parent[root] = root;
  while (stack.length > 0) {
    const u = stack.pop();
    order.push(u);
    for (const v of tree.adj[u]) {
      if (v === parent[u] || v < tree.nTaxa && v >= activeLimit) continue;
      parent[v] = u;
      stack.push(v);
    }
  }
  const kids = Array.from({ length: nNodes }, () => []);
  for (const u of order) if (u !== root) kids[parent[u]].push(u);
  const states = new Int32Array(nNodes);
  let total = 0;
  for (const pat of patterns) {
    let steps = 0;
    for (let idx = order.length - 1; idx >= 0; idx--) {
      const u = order[idx];
      if (u < tree.nTaxa) {
        states[u] = pat.states[u];
      } else {
        const ch = kids[u];
        if (ch.length === 2) {
          const inter = states[ch[0]] & states[ch[1]];
          if (inter !== 0) states[u] = inter;
          else {
            states[u] = states[ch[0]] | states[ch[1]];
            steps++;
          }
        } else if (ch.length === 3) {
          const i01 = states[ch[0]] & states[ch[1]];
          const m01 = i01 !== 0 ? i01 : (steps++, states[ch[0]] | states[ch[1]]);
          const i012 = m01 & states[ch[2]];
          states[u] = i012 !== 0 ? i012 : (steps++, m01 | states[ch[2]]);
        } else if (ch.length === 1) {
          states[u] = states[ch[0]];
        }
      }
    }
    total += steps * pat.weight;
  }
  return total;
}
function compressPatterns(encoded, columns, informativeOnly) {
  const nTaxa = encoded.length;
  const map = /* @__PURE__ */ new Map();
  for (const col of columns) {
    const st = new Array(nTaxa);
    for (let t = 0; t < nTaxa; t++) st[t] = encoded[t][col];
    if (informativeOnly) {
      const freq = /* @__PURE__ */ new Map();
      for (const s of st) if (s > 0 && (s & s - 1) === 0) freq.set(s, (freq.get(s) ?? 0) + 1);
      let multi = 0;
      for (const c of freq.values()) if (c >= 2) multi++;
      if (multi < 2) continue;
    }
    const key = st.join(",");
    const hit = map.get(key);
    if (hit) hit.weight++;
    else map.set(key, { states: st, weight: 1 });
  }
  return Array.from(map.values());
}
function inferMPUnrooted(encoded, columns) {
  const nTaxa = encoded.length;
  let patterns = compressPatterns(encoded, columns, true);
  if (patterns.length === 0) patterns = compressPatterns(encoded, columns, false);
  const addEdge = (t, u, v) => {
    t.adj[u].push(v);
    t.adj[v].push(u);
  };
  const remEdge = (t, u, v) => {
    t.adj[u] = t.adj[u].filter((x) => x !== v);
    t.adj[v] = t.adj[v].filter((x) => x !== u);
  };
  let tree = { nTaxa, adj: Array.from({ length: nTaxa + 1 }, () => []) };
  addEdge(tree, nTaxa, 0);
  addEdge(tree, nTaxa, 1);
  addEdge(tree, nTaxa, 2);
  for (let taxon = 3; taxon < nTaxa; taxon++) {
    const edges = [];
    for (let u = 0; u < tree.adj.length; u++) {
      for (const v of tree.adj[u]) if (u < v) edges.push([u, v]);
    }
    let bestEdge = edges[0];
    let bestScore = Infinity;
    for (const [u, v] of edges) {
      const trial = cloneMP(tree);
      const ni2 = trial.adj.length;
      trial.adj.push([]);
      remEdge(trial, u, v);
      addEdge(trial, u, ni2);
      addEdge(trial, v, ni2);
      addEdge(trial, taxon, ni2);
      const sc = fitchScore(trial, patterns, taxon + 1);
      if (sc < bestScore) {
        bestScore = sc;
        bestEdge = [u, v];
      }
    }
    const ni = tree.adj.length;
    tree.adj.push([]);
    remEdge(tree, bestEdge[0], bestEdge[1]);
    addEdge(tree, bestEdge[0], ni);
    addEdge(tree, bestEdge[1], ni);
    addEdge(tree, taxon, ni);
  }
  let curScore = fitchScore(tree, patterns, nTaxa);
  for (let pass = 0; pass < 40; pass++) {
    let improved = false;
    for (let u = nTaxa; u < tree.adj.length && !improved; u++) {
      for (const v of tree.adj[u]) {
        if (v < nTaxa || u >= v) continue;
        const uO = tree.adj[u].filter((x) => x !== v);
        const vO = tree.adj[v].filter((x) => x !== u);
        if (uO.length !== 2 || vO.length !== 2) continue;
        const b = uO[1];
        for (const target of [vO[0], vO[1]]) {
          const trial = cloneMP(tree);
          remEdge(trial, u, b);
          remEdge(trial, v, target);
          addEdge(trial, u, target);
          addEdge(trial, v, b);
          const sc = fitchScore(trial, patterns, nTaxa);
          if (sc < curScore) {
            tree = trial;
            curScore = sc;
            improved = true;
            break;
          }
        }
        if (improved) break;
      }
    }
    if (!improved) break;
  }
  return tree;
}
function buildMaximumParsimonyTree(alignment, bootstrapReplicates = 100, seed = 42) {
  const seqs = alignment.sequences;
  if (seqs.length < 3) throw new Error("At least 3 sequences are required.");
  const nCols = alignment.statistics.alignmentLength;
  if (nCols === 0) throw new Error("Alignment length is zero.");
  const nuc = isNucleic(alignment.sequenceType);
  const encoded = seqs.map((s) => s.rawSequence.toUpperCase().split("").map((c) => encodeMask(c, nuc)));
  const names = seqs.map((s) => s.name);
  const allCols = Array.from({ length: nCols }, (_, i) => i);
  const toPhylo = (t, withLengths) => {
    const root = t.nTaxa;
    const nNodes = t.adj.length;
    const parent = new Int32Array(nNodes).fill(-1);
    const order = [];
    const stack = [root];
    parent[root] = root;
    while (stack.length > 0) {
      const u = stack.pop();
      order.push(u);
      for (const v of t.adj[u]) if (v !== parent[u]) {
        parent[v] = u;
        stack.push(v);
      }
    }
    const kids = Array.from({ length: nNodes }, () => []);
    for (const u of order) if (u !== root) kids[parent[u]].push(u);
    const changes = new Float64Array(nNodes);
    if (withLengths) {
      const pats = compressPatterns(encoded, allCols, false);
      const up = new Int32Array(nNodes);
      const fin = new Int32Array(nNodes);
      for (const pat of pats) {
        for (let idx = order.length - 1; idx >= 0; idx--) {
          const u = order[idx];
          if (u < t.nTaxa) up[u] = pat.states[u];
          else {
            const ch = kids[u];
            if (ch.length === 2) {
              const inter = up[ch[0]] & up[ch[1]];
              up[u] = inter !== 0 ? inter : up[ch[0]] | up[ch[1]];
            } else if (ch.length === 3) {
              const i01 = up[ch[0]] & up[ch[1]];
              const m01 = i01 !== 0 ? i01 : up[ch[0]] | up[ch[1]];
              const i012 = m01 & up[ch[2]];
              up[u] = i012 !== 0 ? i012 : m01 | up[ch[2]];
            } else if (ch.length === 1) up[u] = up[ch[0]];
          }
        }
        fin[root] = up[root] !== 0 ? up[root] & -up[root] : 1;
        for (const u of order) {
          if (u === root) continue;
          const ps = fin[parent[u]];
          if ((up[u] & ps) !== 0) fin[u] = ps;
          else {
            fin[u] = up[u] !== 0 ? up[u] & -up[u] : ps;
            changes[u] += pat.weight;
          }
        }
      }
    }
    const denom = Math.max(1, nCols);
    const build = (u) => {
      if (u < t.nTaxa) return { id: uid("leaf"), name: names[u], branchLength: withLengths ? changes[u] / denom : 0.01, children: [] };
      return {
        id: uid("int"),
        name: "",
        branchLength: u === root ? void 0 : withLengths ? changes[u] / denom : 0.01,
        children: kids[u].map(build)
      };
    };
    return build(root);
  };
  let baseTree = toPhylo(inferMPUnrooted(encoded, allCols), true);
  if (bootstrapReplicates > 0) {
    const anchor = [...names].sort()[0];
    const splitCounts = /* @__PURE__ */ new Map();
    const rng = createRNG(seed);
    for (let rep = 0; rep < bootstrapReplicates; rep++) {
      const sampled = Array.from({ length: nCols }, () => Math.floor(rng() * nCols));
      const repTree = toPhylo(inferMPUnrooted(encoded, sampled), false);
      for (const s of extractCanonicalSplits(repTree, names, anchor)) {
        splitCounts.set(s, (splitCounts.get(s) ?? 0) + 1);
      }
    }
    baseTree = attachSupports(baseTree, names, anchor, splitCounts, bootstrapReplicates, true);
  }
  return ladderize(midpointRoot(baseTree), false);
}

// ../bio-core/src/proteinProperties.ts
var AA_ORDER2 = "ACDEFGHIKLMNPQRSTVWY";
var AA_META = [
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
var DIWV = [
  [1, 44.94, -7.49, 1, 1, 1, -7.49, 1, 1, 1, 1, 1, 20.26, 1, 1, 1, 1, 1, 1, 1],
  [1, 1, 20.26, 1, 1, 1, 33.6, 1, 1, 20.26, 33.6, 1, 20.26, -6.54, 1, 1, 33.6, -6.54, 24.68, 1],
  [1, 1, 1, 1, -6.54, 1, 1, 1, -7.49, 1, 1, 1, 1, 1, -6.54, 20.26, -14.03, 1, 1, 1],
  [1, 44.94, 20.26, 33.6, 1, 1, -6.54, 20.26, 1, 1, 1, 1, 20.26, 20.26, 1, 20.26, 1, 1, -14.03, 1],
  [1, 1, 13.34, 1, 1, 1, 1, 1, -14.03, 1, 1, 1, 20.26, 1, 1, 1, 1, 1, 1, 33.601],
  [-7.49, 1, 1, -6.54, 1, 13.34, 1, -7.49, -7.49, 1, 1, -7.49, 1, 1, 1, 1, -7.49, 1, 13.34, -7.49],
  [1, 1, 1, 1, -9.37, -9.37, 1, 44.94, 24.68, 1, 1, 24.68, -1.88, 1, 1, 1, -6.54, 1, -1.88, 44.94],
  [1, 1, 1, 44.94, 1, 1, 13.34, 1, -7.49, 20.26, 1, 1, -1.88, 1, 1, 1, 1, -7.49, 1, 1],
  [1, 1, 1, 1, 1, -7.49, 1, -7.49, 1, -7.49, 33.6, 1, -6.54, 24.64, 33.6, 1, 1, -7.49, 1, 1],
  [1, 1, 1, 1, 1, 1, 1, 1, -7.49, 1, 1, 1, 20.26, 33.6, 20.26, 1, 1, 1, 24.68, 1],
  [13.34, 1, 1, 1, 1, 1, 58.28, 1, 1, 1, -1.88, 1, 44.94, -6.54, -6.54, 44.94, -1.88, 1, 1, 24.68],
  [1, -1.88, 1, 1, -14.03, -14.03, 1, 44.94, 24.68, 1, 1, 1, -1.88, -6.54, 1, 1, -7.49, 1, -9.37, 1],
  [20.26, -6.54, -6.54, 18.38, 20.26, 1, 1, 1, 1, 1, -6.54, 1, 20.26, 20.26, -6.54, 20.26, 1, 20.26, -1.88, 1],
  [1, -6.54, 20.26, 20.26, -6.54, 1, 1, 1, 1, 1, 1, 1, 20.26, 20.26, 1, 44.94, 1, -6.54, 1, -6.54],
  [1, 1, 1, 1, 1, -7.49, 20.26, 1, 1, 1, 1, 13.34, 20.26, 20.26, 58.28, 44.94, 1, 1, 58.28, -6.54],
  [1, 33.6, 1, 20.26, 1, 1, 1, 1, 1, 1, 1, 1, 44.94, 20.26, 20.26, 20.26, 1, 1, 1, 1],
  [1, 1, 1, 20.26, 13.34, -7.49, 1, 1, 1, 1, 1, -14.03, 1, -6.54, 1, 1, 1, 1, -14.03, 1],
  [1, 1, -14.03, 1, 1, -7.49, 1, 1, -1.88, 1, 1, 1, 20.26, 1, 1, 1, -7.49, 1, 1, -6.54],
  [-14.03, 1, 1, 1, 1, -9.37, 24.68, 1, 1, 13.34, 24.68, 13.34, 1, 1, 1, 1, -14.03, -7.49, 1, 1],
  [24.68, 1, 24.68, -6.54, 1, -7.49, 13.34, 1, 1, 1, 44.94, 1, 13.34, 1, -15.91, 1, -7.49, 1, -9.37, 13.34]
];
var ASCII_TO_INDEX = (() => {
  const t = new Int8Array(128).fill(-1);
  for (let i = 0; i < AA_ORDER2.length; i++) {
    const b = AA_ORDER2.charCodeAt(i);
    t[b] = i;
    t[b + 32] = i;
  }
  return t;
})();
function extractIndices(sequence) {
  const indices = [];
  let total = 0;
  let ambiguous = 0;
  for (let i = 0; i < sequence.length; i++) {
    const b = sequence.charCodeAt(i);
    if (b === 45 || b === 42 || b === 32 || b === 9 || b === 10 || b === 13 || b === 46) continue;
    if (b >= 65 && b <= 90 || b >= 97 && b <= 122) {
      total += 1;
      const idx = b < 128 ? ASCII_TO_INDEX[b] : -1;
      if (idx >= 0) indices.push(idx);
      else ambiguous += 1;
    }
  }
  return { indices, totalResidues: total, ambiguous };
}
function nTerminusPK(idx) {
  switch (idx) {
    case 0:
      return 7.59;
    case 2:
      return 7.5;
    case 3:
      return 7.7;
    case 5:
      return 7.5;
    case 10:
      return 7;
    case 12:
      return 8.36;
    case 15:
      return 6.93;
    case 16:
      return 6.82;
    case 17:
      return 7.44;
    default:
      return 7.5;
  }
}
function cTerminusPK(idx) {
  switch (idx) {
    case 2:
      return 4.55;
    case 3:
      return 4.75;
    default:
      return 3.55;
  }
}
function analyzeProtein(sequence, name = "Protein") {
  const { indices, totalResidues, ambiguous } = extractIndices(sequence);
  const stdCount = indices.length;
  const counts = new Array(20).fill(0);
  for (const idx of indices) counts[idx] += 1;
  let mw = stdCount > 0 ? 18.01528 : 0;
  let cSum = 0;
  let hSum = stdCount > 0 ? 2 : 0;
  let nSum = 0;
  let oSum = stdCount > 0 ? 1 : 0;
  let sSum = 0;
  let kdSum = 0;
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
  const composition = AA_META.map((meta, i) => ({
    code: meta.code,
    threeLetter: meta.threeLetter,
    name: meta.name,
    count: counts[i],
    percent: stdCount > 0 ? counts[i] / stdCount * 100 : 0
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
  const netChargeAt = (ph) => {
    if (stdCount <= 0) return 0;
    const pos = 1 / (1 + Math.pow(10, ph - nTermPK)) + nK / (1 + Math.pow(10, ph - 10)) + nR / (1 + Math.pow(10, ph - 12)) + nH / (1 + Math.pow(10, ph - 5.98));
    const neg = 1 / (1 + Math.pow(10, cTermPK - ph)) + nD / (1 + Math.pow(10, 4.05 - ph)) + nE / (1 + Math.pow(10, 4.45 - ph)) + nC / (1 + Math.pow(10, 9 - ph)) + nY / (1 + Math.pow(10, 10 - ph));
    return pos - neg;
  };
  let pi = 0;
  if (stdCount > 0) {
    let lo = 0;
    let hi = 14;
    for (let iter = 0; iter < 60; iter++) {
      const mid = 0.5 * (lo + hi);
      if (netChargeAt(mid) > 0) lo = mid;
      else hi = mid;
    }
    pi = 0.5 * (lo + hi);
  }
  let instability = 0;
  if (stdCount >= 2) {
    let sumW = 0;
    for (let i = 0; i < stdCount - 1; i++) {
      sumW += DIWV[indices[i]][indices[i + 1]];
    }
    instability = 10 / stdCount * sumW;
  }
  let aliphatic = 0;
  if (stdCount > 0) {
    const xA = counts[0] * 100 / stdCount;
    const xV = counts[17] * 100 / stdCount;
    const xI = counts[7] * 100 / stdCount;
    const xL = counts[9] * 100 / stdCount;
    aliphatic = xA + 2.9 * xV + 3.9 * (xI + xL);
  }
  const gravy = stdCount > 0 ? kdSum / stdCount : 0;
  const extReduced = nW * 5500 + nY * 1490;
  const extCystine = extReduced + Math.floor(nC / 2) * 125;
  const absReduced = mw > 0 ? extReduced / mw : 0;
  const absCystine = mw > 0 ? extCystine / mw : 0;
  return {
    sequenceName: name,
    length: totalResidues,
    standardResidueCount: stdCount,
    ambiguousResidueCount: ambiguous,
    molecularWeightDa: mw,
    molecularWeightKDa: mw / 1e3,
    theoreticalPI: pi,
    netChargeAtPH7: netChargeAt(7),
    netChargeAtPH74: netChargeAt(7.4),
    negativelyChargedCount: nD + nE,
    positivelyChargedCount: nR + nK,
    histidineCount: nH,
    instabilityIndex: instability,
    isStable: instability < 40,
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

// ../bio-core/src/nucleicProperties.ts
function extractBases(sequence) {
  return sequence.toUpperCase().replace(/[^A-Z]/g, "");
}
function analyzeNucleic(record) {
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
  const gcPct = canonical > 0 ? (g + c) * 100 / canonical : 0;
  const atPct = canonical > 0 ? (a + t + u) * 100 / canonical : 0;
  const purinePct = canonical > 0 ? (a + g) * 100 / canonical : 0;
  const pyrimidinePct = canonical > 0 ? (c + t + u) * 100 / canonical : 0;
  let ssMWDa;
  let dsMWDa;
  if (bases.length === 0) {
    ssMWDa = 0;
    dsMWDa = 0;
  } else if (isRNA) {
    ssMWDa = a * 329.21 + (u + t) * 306.17 + c * 305.18 + g * 345.21 + other * 321.44 + 18.02;
    dsMWDa = ssMWDa * 2;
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
    ssMWKDa: ssMWDa / 1e3,
    dsMWKDa: dsMWDa / 1e3,
    detectedCircular: isCircular
  };
}
function findCpGIslands(sequence, minLength = 200, minGC = 0.5, minObsExp = 0.6) {
  const bases = extractBases(sequence);
  const n = bases.length;
  const w = Math.max(20, minLength);
  if (n < w) return [];
  const prefC = new Array(n + 1).fill(0);
  const prefG = new Array(n + 1).fill(0);
  const prefCG = new Array(n + 1).fill(0);
  for (let i = 0; i < n; i++) {
    prefC[i + 1] = prefC[i] + (bases[i] === "C" ? 1 : 0);
    prefG[i + 1] = prefG[i] + (bases[i] === "G" ? 1 : 0);
    const isCG = i + 1 < n && bases[i] === "C" && bases[i + 1] === "G" ? 1 : 0;
    prefCG[i + 1] = prefCG[i] + isCG;
  }
  const windowStats = (start, endExclusive) => {
    const len = endExclusive - start;
    if (len <= 1) return { gc: 0, obsExp: 0, cpg: 0 };
    const nC = prefC[endExclusive] - prefC[start];
    const nG = prefG[endExclusive] - prefG[start];
    const nCG = prefCG[endExclusive - 1] - prefCG[start];
    const gc = (nC + nG) / len;
    const denom = nC * nG;
    const obsExp = denom > 0 ? nCG * len / denom : 0;
    return { gc, obsExp, cpg: nCG };
  };
  const mergedRanges = [];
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
  const islands = [];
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
        gcPercent: st.gc * 100,
        cpgCount: st.cpg,
        obsExpRatio: st.obsExp
      });
    }
  }
  return islands;
}

// ../bio-core/src/restriction.ts
var IUPAC_MASK = {
  A: 1,
  C: 2,
  G: 4,
  T: 8,
  U: 8,
  R: 1 | 4,
  Y: 2 | 8,
  S: 2 | 4,
  W: 1 | 8,
  K: 4 | 8,
  M: 1 | 2,
  B: 2 | 4 | 8,
  D: 1 | 4 | 8,
  H: 1 | 2 | 8,
  V: 1 | 2 | 4,
  N: 1 | 2 | 4 | 8
};
var IUPAC_RC = {
  A: "T",
  T: "A",
  U: "A",
  C: "G",
  G: "C",
  R: "Y",
  Y: "R",
  S: "S",
  W: "W",
  K: "M",
  M: "K",
  B: "V",
  V: "B",
  D: "H",
  H: "D",
  N: "N"
};
function iupacReverseComplement(seq) {
  const upper = seq.toUpperCase();
  let out = "";
  for (let i = upper.length - 1; i >= 0; i--) {
    out += IUPAC_RC[upper[i]] ?? upper[i];
  }
  return out;
}
function makeEnzyme(name, site, topCut, bottomCut) {
  const upper = site.toUpperCase();
  const isPalindromic = upper === iupacReverseComplement(upper);
  const isTypeIIS = topCut > upper.length || bottomCut > upper.length || topCut < 0 || bottomCut < 0;
  let overhangType;
  if (topCut === bottomCut) overhangType = "Blunt";
  else if (topCut < bottomCut) overhangType = "5' Overhang";
  else overhangType = "3' Overhang";
  return { name, recognitionSite: upper, topCutOffset: topCut, bottomCutOffset: bottomCut, isPalindromic, isTypeIIS, overhangType };
}
function formattedSite(enzyme) {
  const len = enzyme.recognitionSite.length;
  if (!enzyme.isTypeIIS && enzyme.topCutOffset >= 0 && enzyme.topCutOffset <= len) {
    return enzyme.recognitionSite.slice(0, enzyme.topCutOffset) + "^" + enzyme.recognitionSite.slice(enzyme.topCutOffset);
  }
  if (enzyme.topCutOffset >= len) {
    return `${enzyme.recognitionSite}(${enzyme.topCutOffset - len}/${enzyme.bottomCutOffset - len})`;
  }
  return `${enzyme.recognitionSite}(${enzyme.topCutOffset}/${enzyme.bottomCutOffset})`;
}
var ENZYME_SPECS = [
  ["AatII", "GACGTC", 5, 1],
  ["Acc65I", "GGTACC", 1, 5],
  ["AccI", "GTMKAC", 2, 4],
  ["AclI", "AACGTT", 2, 4],
  ["AfeI", "AGCGCT", 3, 3],
  ["AflII", "CTTAAG", 1, 5],
  ["AflIII", "ACRYGT", 1, 5],
  ["AgeI", "ACCGGT", 1, 5],
  ["AhdI", "GACNNNNNGTC", 6, 5],
  ["AleI", "CACNNNNGTG", 5, 5],
  ["AlwNI", "CAGNNNCTG", 6, 3],
  ["ApaI", "GGGCCC", 5, 1],
  ["ApaLI", "GTGCAC", 1, 5],
  ["ApoI", "RAATTY", 1, 5],
  ["AseI", "ATTAAT", 2, 4],
  ["AvaI", "CYCGRG", 1, 5],
  ["AvaII", "GGWCC", 1, 4],
  ["AvrII", "CCTAGG", 1, 5],
  ["BaeGI", "GKGCMC", 5, 1],
  ["BamHI", "GGATCC", 1, 5],
  ["BanI", "GGYRCC", 1, 5],
  ["BanII", "GRGCYC", 5, 1],
  ["BclI", "TGATCA", 1, 5],
  ["BglI", "GCCNNNNNGGC", 7, 4],
  ["BglII", "AGATCT", 1, 5],
  ["BlpI", "GCTNAGC", 2, 5],
  ["BmtI", "GCTAGC", 5, 1],
  ["BsaAI", "YACGTR", 3, 3],
  ["BsaBI", "GATNNNNATC", 5, 5],
  ["BsaHI", "GRCGYC", 2, 4],
  ["BsaWI", "WCCGGW", 1, 5],
  ["BseYI", "CCCAGC", 1, 5],
  ["BsiEI", "CGRYCG", 4, 2],
  ["BsiHKAI", "GWGCWC", 5, 1],
  ["BsiWI", "CGTACG", 1, 5],
  ["BsmI", "GAATGC", 7, 5],
  ["BsoBI", "CYCGRG", 1, 5],
  ["Bsp1286I", "GDGCHC", 5, 1],
  ["BspDI", "ATCGAT", 2, 4],
  ["BspEI", "TCCGGA", 1, 5],
  ["BspHI", "TCATGA", 1, 5],
  ["BsrBI", "CCGCTC", 3, 3],
  ["BsrFI", "RCCGGY", 1, 5],
  ["BsrGI", "TGTACA", 1, 5],
  ["BssHII", "GCGCGC", 1, 5],
  ["BssSI", "CACGAG", 1, 5],
  ["BstAPI", "GCANNNNNTGC", 7, 4],
  ["BstBI", "TTCGAA", 2, 4],
  ["BstEII", "GGTNACC", 1, 6],
  ["BstNI", "CCWGG", 2, 3],
  ["BstXI", "CCANNNNNNTGG", 8, 4],
  ["BstYI", "RGATCY", 1, 5],
  ["BstZ17I", "GTATAC", 3, 3],
  ["Bsu36I", "CCTNAGG", 2, 5],
  ["BtgI", "CCRYGG", 1, 5],
  ["ClaI", "ATCGAT", 2, 4],
  ["DraI", "TTTAAA", 3, 3],
  ["DraIII", "CACNNNGTG", 6, 3],
  ["DrdI", "GACNNNNNNGTC", 7, 5],
  ["EaeI", "YGGCCR", 1, 5],
  ["EagI", "CGGCCG", 1, 5],
  ["Eco53kI", "GAGCTC", 3, 3],
  ["EcoNI", "CCTNNNNNAGG", 5, 6],
  ["EcoO109I", "RGGNCCY", 2, 5],
  ["EcoRI", "GAATTC", 1, 5],
  ["EcoRV", "GATATC", 3, 3],
  ["FspI", "TGCGCA", 3, 3],
  ["HaeII", "RGCGCY", 5, 1],
  ["HincII", "GTYRAC", 3, 3],
  ["HindIII", "AAGCTT", 1, 5],
  ["HpaI", "GTTAAC", 3, 3],
  ["KasI", "GGCGCC", 1, 5],
  ["KpnI", "GGTACC", 5, 1],
  ["MfeI", "CAATTG", 1, 5],
  ["MluI", "ACGCGT", 1, 5],
  ["MscI", "TGGCCA", 3, 3],
  ["MslI", "CAYNNNNRTG", 5, 5],
  ["NaeI", "GCCGGC", 3, 3],
  ["NarI", "GGCGCC", 2, 4],
  ["NcoI", "CCATGG", 1, 5],
  ["NdeI", "CATATG", 2, 4],
  ["NgoMIV", "GCCGGC", 1, 5],
  ["NheI", "GCTAGC", 1, 5],
  ["NruI", "TCGCGA", 3, 3],
  ["NsiI", "ATGCAT", 5, 1],
  ["NspI", "RCATGY", 5, 1],
  ["PaeR7I", "CTCGAG", 1, 5],
  ["PciI", "ACATGT", 1, 5],
  ["PflFI", "GACNNNGTC", 4, 5],
  ["PflMI", "CCANNNNNTGG", 7, 4],
  ["PluTI", "GGCGCC", 5, 1],
  ["PmlI", "CACGTG", 3, 3],
  ["PpuMI", "RGGWCCY", 2, 5],
  ["PshAI", "GACNNNNGTC", 5, 5],
  ["PsiI", "TTATAA", 3, 3],
  ["PspOMI", "GGGCCC", 1, 5],
  ["PspXI", "VCTCGAGB", 2, 6],
  ["PstI", "CTGCAG", 5, 1],
  ["PvuI", "CGATCG", 4, 2],
  ["PvuII", "CAGCTG", 3, 3],
  ["RsrII", "CGGWCCG", 2, 5],
  ["SacI", "GAGCTC", 5, 1],
  ["SacII", "CCGCGG", 4, 2],
  ["SalI", "GTCGAC", 1, 5],
  ["ScaI", "AGTACT", 3, 3],
  ["SexAI", "ACCWGGT", 1, 6],
  ["SfcI", "CTRYAG", 1, 5],
  ["SfiI", "GGCCNNNNNGGCC", 8, 5],
  ["SfoI", "GGCGCC", 3, 3],
  ["SgrAI", "CRCCGGYG", 2, 6],
  ["SmaI", "CCCGGG", 3, 3],
  ["SmlI", "CTYRAG", 1, 5],
  ["SnaBI", "TACGTA", 3, 3],
  ["SpeI", "ACTAGT", 1, 5],
  ["SphI", "GCATGC", 5, 1],
  ["SspI", "AATATT", 3, 3],
  ["StuI", "AGGCCT", 3, 3],
  ["StyI", "CCWWGG", 1, 5],
  ["TliI", "CTCGAG", 1, 5],
  ["XbaI", "TCTAGA", 1, 5],
  ["XcmI", "CCANNNNNNNNNTGG", 8, 7],
  ["XhoI", "CTCGAG", 1, 5],
  ["XmaI", "CCCGGG", 1, 5],
  ["XmnI", "GAANNNNTTC", 5, 5],
  ["ZraI", "GACGTC", 3, 3],
  ["AscI", "GGCGCGCC", 2, 6],
  ["AsiSI", "GCGATCGC", 5, 3],
  ["FseI", "GGCCGGCC", 6, 2],
  ["MauBI", "CGCGCGCG", 2, 6],
  ["NotI", "GCGGCCGC", 2, 6],
  ["PacI", "TTAATTAA", 5, 3],
  ["PmeI", "GTTTAAAC", 4, 4],
  ["SbfI", "CCTGCAGG", 6, 2],
  ["SrfI", "GCCCGGGC", 4, 4],
  ["SwaI", "ATTTAAAT", 4, 4],
  ["BbsI", "GAAGAC", 8, 12],
  ["BsaI", "GGTCTC", 7, 11],
  ["BseRI", "GAGGAG", 16, 14],
  ["BsgI", "GTGCAG", 22, 20],
  ["BsmBI", "CGTCTC", 7, 11],
  ["BspMI", "ACCTGC", 10, 14],
  ["BtgZI", "GCGATG", 16, 20],
  ["EarI", "CTCTTC", 7, 10],
  ["Esp3I", "CGTCTC", 7, 11],
  ["FokI", "GGATG", 14, 18],
  ["HgaI", "GACGC", 10, 15],
  ["MlyI", "GAGTC", 10, 10],
  ["PaqCI", "CACCTGC", 11, 15],
  ["PleI", "GAGTC", 9, 10],
  ["SapI", "GCTCTTC", 8, 11],
  ["AciI", "CCGC", 1, 3],
  ["AluI", "AGCT", 2, 2],
  ["BfaI", "CTAG", 1, 3],
  ["BslI", "CCNNNNNNNGG", 7, 4],
  ["BsrI", "ACTGG", 6, 4],
  ["BstUI", "CGCG", 2, 2],
  ["CviAII", "CATG", 1, 3],
  ["CviQI", "GTAC", 1, 3],
  ["DdeI", "CTNAG", 1, 4],
  ["DpnI", "GATC", 2, 2],
  ["DpnII", "GATC", 0, 4],
  ["FatI", "CATG", 0, 4],
  ["Fnu4HI", "GCNGC", 2, 3],
  ["HaeIII", "GGCC", 2, 2],
  ["HhaI", "GCGC", 3, 1],
  ["HinP1I", "GCGC", 1, 3],
  ["HinfI", "GANTC", 1, 4],
  ["HpaII", "CCGG", 1, 3],
  ["Hpy188I", "TCNGA", 3, 2],
  ["HpyCH4IV", "ACGT", 1, 3],
  ["HpyCH4V", "TGCA", 2, 2],
  ["MboI", "GATC", 0, 4],
  ["MboII", "GAAGA", 13, 12],
  ["MluCI", "AATT", 0, 4],
  ["MnlI", "CCTC", 11, 10],
  ["MseI", "TTAA", 1, 3],
  ["MspI", "CCGG", 1, 3],
  ["NciI", "CCSGG", 2, 3],
  ["NlaIII", "CATG", 4, 0],
  ["RsaI", "GTAC", 2, 2],
  ["Sau3AI", "GATC", 0, 4],
  ["Sau96I", "GGNCC", 1, 4],
  ["ScrFI", "CCNGG", 2, 3],
  ["SfaNI", "GCATC", 10, 14],
  ["TaqI", "TCGA", 1, 3],
  ["Tsp45I", "GTSAC", 0, 5]
];
var standardEnzymes = ENZYME_SPECS.map(([name, site, top, bottom]) => makeEnzyme(name, site, top, bottom)).sort((a, b) => a.name.localeCompare(b.name, "en"));
function extractBaseMasks(sequence) {
  const upper = sequence.toUpperCase();
  const masks = [];
  let bases = "";
  for (const ch of upper) {
    const code = ch.charCodeAt(0);
    if (code >= 65 && code <= 90) {
      const norm = ch === "U" ? "T" : ch;
      masks.push(IUPAC_MASK[norm] ?? 0);
      bases += norm;
    } else if (code >= 97 && code <= 122) {
      const up = ch.toUpperCase();
      const norm = up === "U" ? "T" : up;
      masks.push(IUPAC_MASK[norm] ?? 0);
      bases += norm;
    }
  }
  return { masks, bases };
}
function patternMasks(site) {
  const masks = [];
  for (const ch of site.toUpperCase()) masks.push(IUPAC_MASK[ch] ?? 0);
  return masks;
}
function wrapCoordinate(pos1Based, length) {
  if (length <= 0) return 1;
  const mod = ((pos1Based - 1) % length + length) % length;
  return mod + 1;
}
function findAllCuts(sequence, topology, enzymes = standardEnzymes) {
  const { masks: seqMasks } = extractBaseMasks(sequence);
  const seqLen = seqMasks.length;
  if (seqLen === 0) {
    return enzymes.map((enzyme) => ({ enzyme, hits: [], cutCount: 0 }));
  }
  const maxSiteLen = enzymes.reduce((m, e) => Math.max(m, e.recognitionSite.length), 1);
  let searchMasks = seqMasks;
  if (topology === "Circular" && seqLen > 1) {
    const extra = Math.min(maxSiteLen - 1, seqLen - 1);
    searchMasks = seqMasks.concat(seqMasks.slice(0, extra));
  }
  const summaries = [];
  for (const enzyme of enzymes) {
    const hits = [];
    const siteLen = enzyme.recognitionSite.length;
    if (siteLen <= 0 || siteLen > seqLen) {
      summaries.push({ enzyme, hits, cutCount: 0 });
      continue;
    }
    const fwdPattern = patternMasks(enzyme.recognitionSite);
    const maxStart = topology === "Circular" ? seqLen - 1 : seqLen - siteLen;
    const scan = (pattern, strand, topRaw, botRaw) => {
      if (maxStart < 0) return;
      for (let s = 0; s <= maxStart; s++) {
        if (s + siteLen > searchMasks.length) break;
        let matched = true;
        for (let k = 0; k < siteLen; k++) {
          const baseMask = searchMasks[s + k];
          if (baseMask === 0 || (baseMask & pattern[k]) !== baseMask) {
            matched = false;
            break;
          }
        }
        if (!matched) continue;
        const rawTopCut = topRaw(s);
        const rawBotCut = botRaw(s);
        if (topology === "Linear") {
          if (rawTopCut < 1 || rawTopCut >= seqLen) continue;
          hits.push({
            id: uid("enz"),
            enzymeName: enzyme.name,
            recognitionSite: formattedSite(enzyme),
            start: s + 1,
            end: s + siteLen,
            cutPosition: rawTopCut,
            bottomCutPosition: Math.max(1, Math.min(seqLen, rawBotCut)),
            strand,
            overhangType: enzyme.overhangType
          });
        } else {
          hits.push({
            id: uid("enz"),
            enzymeName: enzyme.name,
            recognitionSite: formattedSite(enzyme),
            start: s + 1,
            end: wrapCoordinate(s + siteLen, seqLen),
            cutPosition: wrapCoordinate(rawTopCut, seqLen),
            bottomCutPosition: wrapCoordinate(rawBotCut, seqLen),
            strand,
            overhangType: enzyme.overhangType
          });
        }
      }
    };
    scan(fwdPattern, 1, (s) => s + enzyme.topCutOffset, (s) => s + enzyme.bottomCutOffset);
    if (!enzyme.isPalindromic) {
      const revPattern = patternMasks(iupacReverseComplement(enzyme.recognitionSite));
      scan(revPattern, -1, (s) => s + siteLen - enzyme.bottomCutOffset, (s) => s + siteLen - enzyme.topCutOffset);
    }
    hits.sort((a, b) => a.cutPosition - b.cutPosition || a.start - b.start || a.strand - b.strand);
    summaries.push({ enzyme, hits, cutCount: hits.length });
  }
  return summaries;
}
function gcPercentForRange(bases, start1, end1, wraps) {
  const seqLen = bases.length;
  let gc = 0;
  let total = 0;
  const count = (i) => {
    const b = bases[i];
    if (b === "G" || b === "C") {
      gc += 1;
      total += 1;
    } else if (b === "A" || b === "T") {
      total += 1;
    }
  };
  if (!wraps) {
    const lo = Math.max(0, start1 - 1);
    const hi = Math.min(seqLen - 1, end1 - 1);
    if (lo <= hi) for (let i = lo; i <= hi; i++) count(i);
  } else {
    const lo = Math.max(0, start1 - 1);
    if (lo < seqLen) for (let i = lo; i < seqLen; i++) count(i);
    const hi = Math.min(seqLen - 1, end1 - 1);
    if (hi >= 0) for (let i = 0; i <= hi; i++) count(i);
  }
  return total > 0 ? gc * 100 / total : 0;
}
function simulateDigest(sequence, selectedEnzymes, topology) {
  const { bases } = extractBaseMasks(sequence);
  const seqLen = bases.length;
  if (seqLen === 0) return [];
  const wholeFragment = (index) => ({
    id: uid("frag"),
    index,
    start: 1,
    end: seqLen,
    length: seqLen,
    wrapsOrigin: false,
    leftEnzyme: topology === "Circular" ? "Circular (Uncut)" : "5' End",
    rightEnzyme: topology === "Circular" ? "Circular (Uncut)" : "3' End",
    gcPercent: gcPercentForRange(bases, 1, seqLen, false)
  });
  if (selectedEnzymes.length === 0) return [wholeFragment(1)];
  const summaries = findAllCuts(sequence, topology, selectedEnzymes);
  const cutMap = /* @__PURE__ */ new Map();
  for (const summary of summaries) {
    for (const hit of summary.hits) {
      if (topology === "Linear" && (hit.cutPosition < 1 || hit.cutPosition >= seqLen)) continue;
      const list = cutMap.get(hit.cutPosition) ?? [];
      if (!list.includes(hit.enzymeName)) list.push(hit.enzymeName);
      cutMap.set(hit.cutPosition, list);
    }
  }
  const sortedCuts = Array.from(cutMap.keys()).sort((a, b) => a - b);
  if (sortedCuts.length === 0) return [wholeFragment(1)];
  const fragments = [];
  const label = (c) => (cutMap.get(c) ?? []).join("/");
  if (topology === "Linear") {
    let prevCut = 0;
    let prevLabel = "5' End";
    for (const cut of sortedCuts) {
      const fragStart = prevCut + 1;
      const fragEnd = cut;
      const fragLen = fragEnd - fragStart + 1;
      if (fragLen > 0) {
        fragments.push({
          id: uid("frag"),
          index: fragments.length + 1,
          start: fragStart,
          end: fragEnd,
          length: fragLen,
          wrapsOrigin: false,
          leftEnzyme: prevLabel,
          rightEnzyme: label(cut),
          gcPercent: gcPercentForRange(bases, fragStart, fragEnd, false)
        });
      }
      prevCut = cut;
      prevLabel = label(cut);
    }
    if (prevCut < seqLen) {
      const fragStart = prevCut + 1;
      const fragEnd = seqLen;
      fragments.push({
        id: uid("frag"),
        index: fragments.length + 1,
        start: fragStart,
        end: fragEnd,
        length: fragEnd - fragStart + 1,
        wrapsOrigin: false,
        leftEnzyme: prevLabel,
        rightEnzyme: "3' End",
        gcPercent: gcPercentForRange(bases, fragStart, fragEnd, false)
      });
    }
  } else {
    if (sortedCuts.length === 1) {
      const c = sortedCuts[0];
      const start1 = c % seqLen + 1;
      const end1 = c;
      fragments.push({
        id: uid("frag"),
        index: 1,
        start: start1,
        end: end1,
        length: seqLen,
        wrapsOrigin: c < seqLen,
        leftEnzyme: label(c),
        rightEnzyme: label(c),
        gcPercent: gcPercentForRange(bases, start1, end1, c < seqLen)
      });
    } else {
      for (let i = 0; i < sortedCuts.length - 1; i++) {
        const c1 = sortedCuts[i];
        const c2 = sortedCuts[i + 1];
        const fragStart2 = c1 + 1;
        const fragEnd2 = c2;
        fragments.push({
          id: uid("frag"),
          index: fragments.length + 1,
          start: fragStart2,
          end: fragEnd2,
          length: fragEnd2 - fragStart2 + 1,
          wrapsOrigin: false,
          leftEnzyme: label(c1),
          rightEnzyme: label(c2),
          gcPercent: gcPercentForRange(bases, fragStart2, fragEnd2, false)
        });
      }
      const lastCut = sortedCuts[sortedCuts.length - 1];
      const firstCut = sortedCuts[0];
      const fragStart = lastCut % seqLen + 1;
      const fragEnd = firstCut;
      const fragLen = seqLen - lastCut + firstCut;
      const wraps = lastCut < seqLen;
      fragments.push({
        id: uid("frag"),
        index: fragments.length + 1,
        start: fragStart,
        end: fragEnd,
        length: fragLen,
        wrapsOrigin: wraps,
        leftEnzyme: label(lastCut),
        rightEnzyme: label(firstCut),
        gcPercent: gcPercentForRange(bases, fragStart, fragEnd, wraps)
      });
    }
  }
  const sortedFrags = fragments.slice().sort((a, b) => b.length - a.length);
  return sortedFrags.map((f, idx) => ({ ...f, index: idx + 1 }));
}

// ../bio-core/src/primerDesign.ts
var NN_DH = [
  [-7.9, -8.4, -7.8, -7.2],
  [-8.5, -8, -10.6, -7.8],
  [-8.2, -9.8, -8, -8.4],
  [-7.2, -8.2, -8.5, -7.9]
];
var NN_DS = [
  [-22.2, -22.4, -21, -20.4],
  [-22.7, -19.9, -27.2, -21],
  [-22.2, -24.4, -19.9, -22.4],
  [-21.3, -22.2, -22.7, -22.2]
];
var NN_DG37 = NN_DH.map((row, i) => row.map((dh, j) => dh - 310.15 * (NN_DS[i][j] / 1e3)));
function baseIndex(ch) {
  const b = ch.charCodeAt(0);
  if (b === 65 || b === 97) return 0;
  if (b === 67 || b === 99) return 1;
  if (b === 71 || b === 103) return 2;
  if (b === 84 || b === 116 || b === 85 || b === 117) return 3;
  return -1;
}
function isWatsonCrick(a, b) {
  return a === "A" && b === "T" || a === "T" && b === "A" || a === "C" && b === "G" || a === "G" && b === "C";
}
function cleanDNA(input) {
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
function calculatePrimerTm(sequence, conditions = defaultConditions()) {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 2) return 0;
  let gcCount = 0;
  for (const ch of cleaned) if (ch === "C" || ch === "G") gcCount += 1;
  const fGC = gcCount / n;
  let dH = 0;
  let dS = 0;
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
  const effConc = isSelfComp ? ctMolar : ctMolar / 4;
  const denom = dS + R * Math.log(effConc);
  if (denom === 0) return 0;
  const tm1MK = dH * 1e3 / denom;
  if (tm1MK <= 0) return 0;
  const monM = Math.max(1e-6, conditions.monovalentMM * 1e-3);
  const freeMgM = Math.max(0, (conditions.magnesiumMM - conditions.dntpMM) * 1e-3);
  let invTmK;
  if (freeMgM <= 0) {
    const lnNa = Math.log(monM);
    invTmK = 1 / tm1MK + (4.29 * fGC - 3.95) * 1e-5 * lnNa + 9.4 * 1e-6 * lnNa * lnNa;
  } else {
    const ratio = Math.sqrt(freeMgM) / monM;
    const lnMg = Math.log(freeMgM);
    const nPairs = n - 1;
    if (ratio < 0.22) {
      const lnNa = Math.log(monM);
      invTmK = 1 / tm1MK + (4.29 * fGC - 3.95) * 1e-5 * lnNa + 9.4 * 1e-6 * lnNa * lnNa;
    } else {
      let a = 392e-7;
      const b = -911e-8;
      const c = 626e-7;
      let d = 142e-7;
      const e = -482e-6;
      const f = 525e-6;
      let g = 831e-7;
      if (ratio < 6) {
        const mon = monM;
        a = 392e-7 * (0.843 - 0.352 * Math.sqrt(mon) * Math.log(mon));
        d = 142e-7 * (1.279 - 403e-5 * Math.log(mon) - 803e-5 * Math.pow(Math.log(mon), 2));
        g = 831e-7 * (0.486 - 0.258 * Math.log(mon) + 525e-5 * Math.pow(Math.log(mon), 3));
      }
      invTmK = 1 / tm1MK + a + b * lnMg + fGC * (c + d * lnMg) + 1 / (2 * nPairs) * (e + f * lnMg + g * lnMg * lnMg);
    }
  }
  return 1 / invTmK - 273.15;
}
function defaultConditions() {
  return { monovalentMM: 50, magnesiumMM: 1.5, dntpMM: 0.2, primerConcNM: 250 };
}
function endStability3PrimeDG(sequence) {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 2) return 0;
  const start = Math.max(0, n - 5);
  let dg = cleaned[n - 1] === "C" || cleaned[n - 1] === "G" ? 0.98 : 1.03;
  for (let i = start; i < n - 1; i++) {
    const b1 = baseIndex(cleaned[i]);
    const b2 = baseIndex(cleaned[i + 1]);
    if (b1 >= 0 && b2 >= 0) dg += NN_DG37[b1][b2];
  }
  return dg;
}
function loopPenalty(loopLen) {
  switch (loopLen) {
    case 3:
      return 5.4;
    case 4:
      return 4.6;
    case 5:
      return 4.7;
    case 6:
      return 5;
    case 7:
      return 5.3;
    case 8:
      return 5.5;
    default:
      return 5.6 + 1.75 * 1987e-6 * 310.15 * Math.log(loopLen / 8);
  }
}
function predictHairpin(sequence) {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n < 9) return null;
  let bestDG = 0;
  let best = null;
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
function predictPrimerDimer(seqA, seqB) {
  const a = cleanDNA(seqA);
  const bFwd = cleanDNA(seqB);
  if (a.length < 4 || bFwd.length < 4) return null;
  const bRev = bFwd.split("").reverse().join("");
  const nA = a.length;
  const nB = bRev.length;
  let bestDG = 0;
  let bestShift = 0;
  let bestMatches = 0;
  for (let shift = -(nB - 3); shift <= nA - 3; shift++) {
    const ovStart2 = Math.max(0, shift);
    const ovEnd2 = Math.min(nA, shift + nB);
    const ovLen = ovEnd2 - ovStart2;
    if (ovLen < 3) continue;
    let runStart = -1;
    let bestLocalDG = 0;
    let totalMatched = 0;
    for (let i = ovStart2; i < ovEnd2; i++) {
      const j = i - shift;
      const match = isWatsonCrick(a[i], bRev[j]);
      if (match) {
        totalMatched += 1;
        if (runStart === -1) runStart = i;
      }
      if (!match || i === ovEnd2 - 1) {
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
  if (bestDG >= -1) return null;
  const leftPadA = bestShift < 0 ? -bestShift : 0;
  const leftPadB = bestShift > 0 ? bestShift : 0;
  const totalWidth = Math.max(leftPadA + nA, leftPadB + nB);
  const bondChars = new Array(totalWidth).fill(" ");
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
function predictSelfDimer(sequence) {
  return predictPrimerDimer(sequence, sequence);
}
function analyzePrimer(sequence, conditions = defaultConditions()) {
  const cleaned = cleanDNA(sequence);
  const n = cleaned.length;
  if (n === 0) {
    return {
      sequence: "",
      length: 0,
      gcPercent: 0,
      tmCelsius: 0,
      gcClamp3PrimeCount: 0,
      maxHomopolymer: 0,
      endStability3PrimeDG: 0,
      hairpin: null,
      selfDimer: null,
      warnings: []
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
  const gcPct = gc * 100 / n;
  const clampStart = Math.max(0, n - 5);
  let clampCount = 0;
  for (let i = clampStart; i < n; i++) if (cleaned[i] === "C" || cleaned[i] === "G") clampCount += 1;
  const tm = calculatePrimerTm(cleaned, conditions);
  const endDG = endStability3PrimeDG(cleaned);
  const hairpin = predictHairpin(cleaned);
  const selfDimer = predictSelfDimer(cleaned);
  const warnings = [];
  if (n < 18 || n > 30) warnings.push(`Length ${n} nt outside 18-30 nt`);
  if (gcPct < 35 || gcPct > 65) warnings.push(`GC ${gcPct.toFixed(1)}% outside 35-65%`);
  if (maxRun >= 5) warnings.push(`Homopolymer run of ${maxRun} nt`);
  if (clampCount === 0) warnings.push("No 3' GC clamp");
  if (clampCount >= 4) warnings.push(`Strong 3' GC clamp (${clampCount}/5)`);
  if (endDG < -9) warnings.push(`Sticky 3' end (\u0394G ${endDG.toFixed(1)} kcal/mol)`);
  if (hairpin && hairpin.deltaG < -3) warnings.push(`Hairpin risk (\u0394G ${hairpin.deltaG.toFixed(1)})`);
  if (selfDimer && selfDimer.deltaG < -6) warnings.push(`Self-dimer risk (\u0394G ${selfDimer.deltaG.toFixed(1)})`);
  return {
    sequence: cleaned,
    length: n,
    gcPercent: gcPct,
    tmCelsius: tm,
    gcClamp3PrimeCount: clampCount,
    maxHomopolymer: maxRun,
    endStability3PrimeDG: endDG,
    hairpin,
    selfDimer,
    warnings
  };
}
function primerPresetParameters(preset, sequenceLength = 1e3) {
  const base = {
    productSizeMin: 300,
    productSizeMax: 1e3,
    primerLenMin: 18,
    primerLenMax: 25,
    primerLenOpt: 20,
    tmMin: 57,
    tmMax: 63,
    tmOpt: 60,
    maxTmDiff: 2,
    gcMin: 40,
    gcMax: 60,
    maxPolyX: 4,
    require3PrimeGCClamp: false,
    maxResults: 10,
    conditions: defaultConditions()
  };
  switch (preset) {
    case "Standard PCR": {
      const pMax = Math.max(150, Math.min(1e3, sequenceLength));
      const pMin = Math.min(300, Math.max(80, Math.floor(pMax / 2)));
      return { ...base, productSizeMin: pMin, productSizeMax: pMax };
    }
    case "RT-qPCR": {
      const pMax = Math.max(80, Math.min(200, sequenceLength));
      const pMin = Math.min(80, pMax);
      return { ...base, productSizeMin: pMin, productSizeMax: pMax, primerLenMax: 24, tmMin: 58, tmMax: 62, maxTmDiff: 1, gcMin: 45 };
    }
    case "Cloning / Full-Length": {
      const pMax = Math.max(100, sequenceLength);
      const pMin = Math.max(60, Math.floor(sequenceLength * 0.75));
      return { ...base, productSizeMin: pMin, productSizeMax: pMax, primerLenMax: 28, primerLenOpt: 22, tmMin: 55, tmMax: 66, maxTmDiff: 3, gcMin: 35, gcMax: 65 };
    }
    case "Custom":
      return base;
  }
}
function designPrimerPairs(template, params) {
  const cleanTpl = cleanDNA(template);
  const n = cleanTpl.length;
  const minLen = Math.max(14, params.primerLenMin);
  const maxLen = Math.max(minLen, Math.min(35, params.primerLenMax));
  if (n < minLen * 2) return [];
  const kmerLen = 12;
  const kmerFreq = /* @__PURE__ */ new Map();
  const encode2Bit = (b) => b === "A" ? 0 : b === "C" ? 1 : b === "G" ? 2 : 3;
  if (n >= kmerLen) {
    const mask = (1 << 2 * kmerLen) - 1;
    let fwdCode = 0;
    for (let i = 0; i < n; i++) {
      fwdCode = (fwdCode << 2 | encode2Bit(cleanTpl[i])) & mask;
      if (i >= kmerLen - 1) kmerFreq.set(fwdCode, (kmerFreq.get(fwdCode) ?? 0) + 1);
    }
    const rc = reverseComplement(cleanTpl);
    let revCode = 0;
    for (let i = 0; i < n; i++) {
      revCode = (revCode << 2 | encode2Bit(rc[i])) & mask;
      if (i >= kmerLen - 1) kmerFreq.set(revCode, (kmerFreq.get(revCode) ?? 0) + 1);
    }
  }
  const offTargetCountFor3Prime = (primerSeq) => {
    if (primerSeq.length < kmerLen) return 0;
    let code = 0;
    for (let i = primerSeq.length - kmerLen; i < primerSeq.length; i++) {
      code = code << 2 | encode2Bit(primerSeq[i]);
    }
    const freq = kmerFreq.get(code) ?? 1;
    return Math.max(0, freq - 1);
  };
  const pMin = Math.max(minLen * 2, params.productSizeMin);
  const pMax = Math.max(pMin, Math.min(n, params.productSizeMax));
  let fwdSearchStart;
  let fwdSearchEnd;
  let revSearchStart;
  let revSearchEnd;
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
  const evaluateCandidate = (start0, len, isReverse) => {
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
    const gcPct = gc * 100 / primerSeq.length;
    if (gcPct < params.gcMin || gcPct > params.gcMax) return null;
    if (maxRun > params.maxPolyX) return null;
    const tm = calculatePrimerTm(primerSeq, params.conditions);
    if (tm < params.tmMin || tm > params.tmMax) return null;
    const metrics = analyzePrimer(primerSeq, params.conditions);
    if (params.require3PrimeGCClamp && (metrics.gcClamp3PrimeCount < 1 || metrics.gcClamp3PrimeCount > 3)) return null;
    const offTarget = offTargetCountFor3Prime(primerSeq);
    let penalty = Math.abs(metrics.tmCelsius - params.tmOpt) * 1.5 + Math.abs(metrics.length - params.primerLenOpt) * 0.4 + Math.abs(metrics.gcPercent - 50) * 0.08 + offTarget * 4;
    if (metrics.hairpin && metrics.hairpin.deltaG < -2) penalty += Math.abs(metrics.hairpin.deltaG + 2) * 1.8;
    if (metrics.selfDimer && metrics.selfDimer.deltaG < -5) penalty += Math.abs(metrics.selfDimer.deltaG + 5) * 1.5;
    if (metrics.endStability3PrimeDG < -9) penalty += Math.abs(metrics.endStability3PrimeDG + 9) * 1.2;
    if (metrics.gcClamp3PrimeCount === 0 || metrics.gcClamp3PrimeCount >= 4) penalty += 1.5;
    return { start0, end0, metrics, offTargetCount: offTarget, singlePenalty: penalty };
  };
  const collectPool = (rangeStart, rangeEnd, strideStep, isReverse) => {
    if (rangeStart > rangeEnd) return [];
    const bestAtPos = [];
    for (let pos = rangeStart; pos <= rangeEnd; pos += strideStep) {
      let bestHere = null;
      for (let len = minLen; len <= maxLen; len++) {
        const cand = evaluateCandidate(pos, len, isReverse);
        if (cand && (!bestHere || cand.singlePenalty < bestHere.singlePenalty)) bestHere = cand;
      }
      if (bestHere) bestAtPos.push(bestHere);
    }
    const sorted = bestAtPos.sort((a, b) => a.singlePenalty - b.singlePenalty);
    const selected = [];
    for (const cand of sorted) {
      if (selected.length >= 90) break;
      if (!selected.some((s) => Math.abs(s.start0 - cand.start0) < 4)) selected.push(cand);
    }
    return selected;
  };
  const fwdPool = collectPool(fwdSearchStart, fwdSearchEnd, fwdStride, false);
  const revPool = collectPool(revSearchStart, revSearchEnd, revStride, true);
  if (fwdPool.length === 0 || revPool.length === 0) return [];
  const pairs = [];
  for (const f of fwdPool) {
    for (const r of revPool) {
      if (r.start0 <= f.end0) continue;
      const prodLen = r.end0 - f.start0 + 1;
      if (prodLen < pMin || prodLen > pMax) continue;
      const tmDiff = Math.abs(f.metrics.tmCelsius - r.metrics.tmCelsius);
      if (tmDiff > params.maxTmDiff) continue;
      const hetero = predictPrimerDimer(f.metrics.sequence, r.metrics.sequence);
      let totalPenalty = f.singlePenalty + r.singlePenalty + tmDiff * 2;
      if (hetero && hetero.deltaG < -5) totalPenalty += Math.abs(hetero.deltaG + 5) * 2;
      let pGC = 0;
      for (let idx = f.start0; idx <= r.end0; idx++) if (cleanTpl[idx] === "C" || cleanTpl[idx] === "G") pGC += 1;
      const prodGCPct = pGC * 100 / prodLen;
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
  const finalPairs = [];
  for (const p of sortedPairs) {
    if (finalPairs.length >= params.maxResults) break;
    const tooClose = finalPairs.some((e) => Math.abs(e.forwardStart - p.forwardStart) < 10 && Math.abs(e.reverseEnd - p.reverseEnd) < 10);
    if (!tooClose) {
      finalPairs.push({ ...p, rank: finalPairs.length + 1 });
    }
  }
  return finalPairs;
}

// ../bio-core/src/interpro.ts
var INTERPRO_DATABASE_OPTIONS = [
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
var INTERPRO_CORE_PRESET_IDS = INTERPRO_DATABASE_OPTIONS.filter((o) => o.isCorePreset).map((o) => o.id);
var INTERPRO_ALL_IDS = INTERPRO_DATABASE_OPTIONS.map((o) => o.id);

// ../bio-core/src/hmmer.ts
function splitDomtblLine(line) {
  const result = [];
  let idx = 0;
  while (idx < line.length && result.length < 22) {
    while (idx < line.length && (line[idx] === " " || line[idx] === "	")) idx += 1;
    if (idx >= line.length) break;
    const start = idx;
    while (idx < line.length && line[idx] !== " " && line[idx] !== "	") idx += 1;
    result.push(line.slice(start, idx));
  }
  while (idx < line.length && (line[idx] === " " || line[idx] === "	")) idx += 1;
  if (idx < line.length) result.push(line.slice(idx));
  return result;
}
function parseHMMERDomtblout(content, mode, idToRecord, domainIEvalueCutoff) {
  const hits = [];
  for (const rawLine of content.split("\n")) {
    const line = rawLine.trim();
    if (line.length === 0 || line.startsWith("#")) continue;
    const fields = splitDomtblLine(line);
    if (fields.length < 22) continue;
    const targetName = fields[0];
    const targetAcc = fields[1];
    const tlen = Number(fields[2]) || 0;
    const queryName = fields[3];
    const queryAcc = fields[4];
    const qlen = Number(fields[5]) || 0;
    const fullEVal = Number(fields[6]) || 1;
    const fullScore = Number(fields[7]) || 0;
    const domIdx = Number(fields[9]) || 1;
    const domTotal = Number(fields[10]) || 1;
    const cEVal = Number(fields[11]) || 1;
    const iEVal = Number(fields[12]) || 1;
    const domScore = Number(fields[13]) || 0;
    const hmmFrom = Number(fields[15]) || 1;
    const hmmTo = Number(fields[16]) || 1;
    const aliFrom = Number(fields[17]) || 1;
    const aliTo = Number(fields[18]) || 1;
    const envFrom = Number(fields[19]) || aliFrom;
    const envTo = Number(fields[20]) || aliTo;
    const acc = Number(fields[21]) || 0;
    const desc = fields.length > 22 ? fields[22] : "";
    if (domainIEvalueCutoff != null && iEVal > domainIEvalueCutoff) continue;
    let seqShortID;
    let seqLen;
    let hmmName;
    let hmmAcc;
    let hmmLen;
    if (mode === "hmmsearch") {
      seqShortID = targetName;
      seqLen = tlen;
      hmmName = queryName;
      hmmAcc = queryAcc;
      hmmLen = qlen;
    } else {
      seqShortID = queryName;
      seqLen = qlen;
      hmmName = targetName;
      hmmAcc = targetAcc;
      hmmLen = tlen;
    }
    const record = idToRecord[seqShortID];
    hits.push({
      id: uid("hmh"),
      sequenceID: record?.id ?? seqShortID,
      sequenceName: record?.name ?? seqShortID,
      sequenceLength: Math.max(1, seqLen),
      hmmName,
      hmmAccession: hmmAcc,
      hmmLength: Math.max(1, hmmLen),
      fullSeqEValue: fullEVal,
      fullSeqScore: fullScore,
      domainIndex: domIdx,
      domainTotal: domTotal,
      cEValue: cEVal,
      iEValue: iEVal,
      domainScore: domScore,
      hmmFrom: Math.min(hmmFrom, hmmTo),
      hmmTo: Math.max(hmmFrom, hmmTo),
      aliFrom: Math.min(aliFrom, aliTo),
      aliTo: Math.max(aliFrom, aliTo),
      envFrom: Math.min(envFrom, envTo),
      envTo: Math.max(envFrom, envTo),
      accuracy: acc,
      description: desc
    });
  }
  return hits.sort((a, b) => {
    if (a.sequenceName !== b.sequenceName) return a.sequenceName.localeCompare(b.sequenceName);
    if (a.envFrom !== b.envFrom) return a.envFrom - b.envFrom;
    return a.iEValue - b.iEValue;
  });
}

// ../bio-core/src/gff3.ts
var GFF3ParseError = class extends Error {
  constructor(message) {
    super(message);
    this.name = "GFF3ParseError";
  }
};
function stripPrefix(raw) {
  let s = raw;
  for (const prefix of ["gene:", "transcript:", "mRNA:", "mrna:", "CDS:", "cds:", "protein:"]) {
    if (s.startsWith(prefix)) s = s.slice(prefix.length);
  }
  return s;
}
function baseGeneID(id) {
  const dot = id.match(/\.(?:p|t)?\d+$/);
  if (dot) return id.slice(0, dot.index);
  const dash = id.match(/-[PpTt]\d+$/);
  if (dash) return id.slice(0, dash.index);
  return id;
}
function candidateLookupKeys(rawName) {
  const trimmed = rawName.trim();
  if (trimmed.length === 0) return [];
  const firstToken = trimmed.split(/[\s\t|]/)[0] ?? trimmed;
  const candidates = [];
  const seen = /* @__PURE__ */ new Set();
  const push = (s) => {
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
function parseAttributes(raw) {
  const dict = {};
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
    }
    dict[key] = val;
  }
  return dict;
}
function mergeIntervals(intervals) {
  const sorted = intervals.slice().sort((a, b) => a[0] - b[0]);
  const merged = [];
  for (const iv of sorted) {
    const last = merged[merged.length - 1];
    if (last && iv[0] <= last[1]) last[1] = Math.max(last[1], iv[1]);
    else merged.push([iv[0], iv[1]]);
  }
  return merged;
}
function parseGFF3(text, sourceFileName = "annotations.gff3", filterIDs) {
  const normalizedFilter = filterIDs ? new Set(Array.from(filterIDs).flatMap((id) => candidateLookupKeys(id))) : void 0;
  const transcriptMeta = /* @__PURE__ */ new Map();
  const geneMeta = /* @__PURE__ */ new Map();
  const childrenByParent = /* @__PURE__ */ new Map();
  for (const rawLine of text.replace(/\r\n?/g, "\n").split("\n")) {
    if (rawLine.startsWith("##FASTA")) break;
    if (rawLine.length === 0 || rawLine.startsWith("#")) continue;
    const cols = rawLine.split("	");
    if (cols.length < 9) continue;
    const featureType = cols[2];
    const lowerType = featureType.toLowerCase();
    const isGene = lowerType === "gene" || lowerType === "pseudogene" || lowerType === "ncrna_gene";
    const isTranscript = lowerType === "mrna" || lowerType === "transcript" || lowerType === "primary_transcript";
    const isSubFeature = lowerType === "cds" || lowerType === "exon" || lowerType === "five_prime_utr" || lowerType === "three_prime_utr" || lowerType === "5_prime_utr" || lowerType === "3_prime_utr" || lowerType === "utr5" || lowerType === "utr3";
    if (!isGene && !isTranscript && !isSubFeature) continue;
    const start = Number(cols[3]);
    const end = Number(cols[4]);
    if (!Number.isFinite(start) || !Number.isFinite(end)) continue;
    const seqid = cols[0];
    const strand = cols[6] === "-" ? "-" : "+";
    const phase = Number.isFinite(Number(cols[7])) ? Number(cols[7]) : void 0;
    const attrs = parseAttributes(cols[8]);
    const featID = attrs["ID"] ?? "";
    const featName = attrs["Name"] ?? attrs["gene_id"] ?? attrs["transcript_id"] ?? "";
    const parents = (attrs["Parent"] ?? "").split(",").map((p) => stripPrefix(p.trim())).filter((p) => p.length > 0);
    const cleanID = stripPrefix(featID);
    if (isGene && cleanID.length > 0) {
      geneMeta.set(cleanID, { seqid, strand, start: Math.min(start, end), end: Math.max(start, end), name: stripPrefix(featName) });
    } else if (isTranscript && cleanID.length > 0) {
      const gID = parents[0] ?? cleanID;
      transcriptMeta.set(cleanID, { geneID: gID, seqid, strand, start: Math.min(start, end), end: Math.max(start, end), name: stripPrefix(featName) });
    } else if (isSubFeature) {
      const raw = {
        seqid,
        type: lowerType,
        start: Math.min(start, end),
        end: Math.max(start, end),
        strand,
        phase,
        id: cleanID,
        parents,
        name: stripPrefix(featName)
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
  const records = [];
  const byKey = {};
  const canonicalByGene = /* @__PURE__ */ new Map();
  for (const [tID, meta] of transcriptMeta) {
    const feats = childrenByParent.get(tID) ?? [];
    if (feats.length === 0) continue;
    if (normalizedFilter) {
      const keys = /* @__PURE__ */ new Set([
        ...candidateLookupKeys(tID),
        ...candidateLookupKeys(meta.geneID),
        ...meta.name.length > 0 ? candidateLookupKeys(meta.name) : []
      ]);
      if (Array.from(keys).every((k) => !normalizedFilter.has(k))) continue;
    }
    const allStarts = feats.map((f) => f.start);
    const allEnds = feats.map((f) => f.end);
    const gStart = Math.min(meta.start, ...allStarts);
    const gEnd = Math.max(meta.end, ...allEnds);
    const spanLen = Math.max(1, gEnd - gStart + 1);
    const isMinus = meta.strand === "-";
    const toRelative = (s, e) => {
      if (isMinus) return [Math.max(0, gEnd - e), Math.max(0, gEnd - s + 1)];
      return [Math.max(0, s - gStart), Math.max(0, e - gStart + 1)];
    };
    const cdsSegs = [];
    const utrSegs = [];
    const exonSegs = [];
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
    const sortSeg = (a, b) => a.relativeStart - b.relativeStart;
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
    const displaySegments = cdsSegs.length === 0 ? exonSegs : [...utrSegs, ...cdsSegs].sort(sortSeg);
    const intronSource = exonSegs.length === 0 ? cdsSegs : exonSegs;
    const blocks = mergeIntervals(intronSource.map((s) => [s.relativeStart, s.relativeEnd]));
    const introns = [];
    if (blocks.length > 1) {
      for (let i = 0; i < blocks.length - 1; i++) {
        const s = blocks[i][1];
        const e = blocks[i + 1][0];
        if (e > s) introns.push({ start: s, end: e });
      }
    }
    const cdsLen = cdsSegs.reduce((acc, s) => acc + (s.relativeEnd - s.relativeStart), 0);
    const exonCount = Math.max(blocks.length, cdsSegs.length);
    const record = {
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
    const index = (key) => {
      const existing2 = byKey[key];
      if (!existing2 || record.cdsLength > existing2.cdsLength) byKey[key] = record;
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

// ../bio-core/src/workspace.ts
var encoder = new TextEncoder();
var decoder = new TextDecoder();

// ../bio-core/src/provenance.ts
var PROVENANCE_CITATIONS = {
  mafft: {
    key: "mafft",
    inlineText: "Katoh & Standley, 2013",
    bibtex: `@article{Katoh2013MAFFT,
  author = {Katoh, Kazutaka and Standley, Daron M.},
  title = {MAFFT Multiple Sequence Alignment Software Version 7: Improvements in Performance and Usability},
  journal = {Molecular Biology and Evolution},
  year = {2013},
  volume = {30},
  number = {4},
  pages = {772--780},
  doi = {10.1093/molbev/mst010}
}`
  },
  muscle5: {
    key: "muscle5",
    inlineText: "Edgar, 2022",
    bibtex: `@article{Edgar2022Muscle5,
  author = {Edgar, Robert C.},
  title = {Muscle5: High-accuracy alignment ensembles enable unbiased assessments of sequence homology and phylogeny},
  journal = {Nature Communications},
  year = {2022},
  volume = {13},
  pages = {6968},
  doi = {10.1038/s41467-022-34630-w}
}`
  },
  clustalo: {
    key: "clustalo",
    inlineText: "Sievers et al., 2011",
    bibtex: `@article{Sievers2011ClustalOmega,
  author = {Sievers, Fabian and Wilm, Andreas and Dineen, David and Gibson, Toby J. and Karplus, Kevin and Li, Weizhong and Lopez, Rodrigo and McWilliam, Hamish and Remmert, Michael and S{\\"o}ding, Johannes and Thompson, Julie D. and Higgins, Desmond G.},
  title = {Fast, scalable generation of high-quality protein multiple sequence alignments using Clustal Omega},
  journal = {Molecular Systems Biology},
  year = {2011},
  volume = {7},
  pages = {539},
  doi = {10.1038/msb.2011.75}
}`
  },
  kalign: {
    key: "kalign",
    inlineText: "Lassmann, 2020",
    bibtex: `@article{Lassmann2020Kalign,
  author = {Lassmann, Timo},
  title = {Kalign 3: multiple sequence alignment of large datasets},
  journal = {Bioinformatics},
  year = {2020},
  volume = {36},
  number = {6},
  pages = {1928--1929},
  doi = {10.1093/bioinformatics/btz795}
}`
  },
  fasttree: {
    key: "fasttree",
    inlineText: "Price et al., 2010",
    bibtex: `@article{Price2010FastTree,
  author = {Price, Morgan N. and Dehal, Paramvir S. and Arkin, Adam P.},
  title = {FastTree 2 -- Approximately Maximum-Likelihood Trees for Large Alignments},
  journal = {PLoS ONE},
  year = {2010},
  volume = {5},
  number = {3},
  pages = {e9490},
  doi = {10.1371/journal.pone.0009490}
}`
  },
  iqtree: {
    key: "iqtree",
    inlineText: "Minh et al., 2020",
    bibtex: `@article{Minh2020IQTREE2,
  author = {Minh, Bui Quang and Schmidt, Heiko A. and Chernomor, Olga and Schrempf, Dominik and Woodhams, Michael D. and von Haeseler, Arndt and Lanfear, Robert},
  title = {IQ-TREE 2: New Models and Efficient Methods for Phylogenetic Inference in the Genomic Era},
  journal = {Molecular Biology and Evolution},
  year = {2020},
  volume = {37},
  number = {5},
  pages = {1530--1534},
  doi = {10.1093/molbev/msaa015}
}`
  },
  raxmlng: {
    key: "raxmlng",
    inlineText: "Kozlov et al., 2019",
    bibtex: `@article{Kozlov2019RAxMLNG,
  author = {Kozlov, Alexey M. and Darriba, Diego and Flouri, Tom{\\'a}{\\v{s}} and Morel, Benoit and Stamatakis, Alexandros},
  title = {RAxML-NG: a fast, scalable and user-friendly tool for maximum likelihood phylogenetic inference},
  journal = {Bioinformatics},
  year = {2019},
  volume = {35},
  number = {21},
  pages = {4453--4455},
  doi = {10.1093/bioinformatics/btz305}
}`
  },
  hmmer: {
    key: "hmmer",
    inlineText: "Eddy, 2011",
    bibtex: `@article{Eddy2011HMMER,
  author = {Eddy, Sean R.},
  title = {Accelerated Profile HMM Searches},
  journal = {PLoS Computational Biology},
  year = {2011},
  volume = {7},
  number = {10},
  pages = {e1002195},
  doi = {10.1371/journal.pcbi.1002195}
}`
  },
  interproscan: {
    key: "interproscan",
    inlineText: "Jones et al., 2014",
    bibtex: `@article{Jones2014InterProScan5,
  author = {Jones, Philip and Binns, David and Chang, Hsin-Yu and Fraser, Matthew and Li, Weizhong and McAnulla, Craig and McWilliam, Hamish and Maslen, John and Mitchell, Alex and Nuka, Gift and Pesseat, Sebastien and Quinn, Antony F. and Sangrador-Vegas, Amaia and Scheremetjew, Maxim and Yong, Siew-Yit and Lopez, Rodrigo and Hunter, Sarah},
  title = {InterProScan 5: genome-scale protein function classification},
  journal = {Bioinformatics},
  year = {2014},
  volume = {30},
  number = {9},
  pages = {1236--1240},
  doi = {10.1093/bioinformatics/btu031}
}`
  },
  blastplus: {
    key: "blastplus",
    inlineText: "Camacho et al., 2009",
    bibtex: `@article{Camacho2009BLASTPlus,
  author = {Camacho, Christiam and Coulouris, George and Avagyan, Vahram and Ma, Ning and Papadopoulos, Jason and Bealer, Kevin and Madden, Thomas L.},
  title = {BLAST+: architecture and applications},
  journal = {BMC Bioinformatics},
  year = {2009},
  volume = {10},
  pages = {421},
  doi = {10.1186/1471-2105-10-421}
}`
  },
  protparam_guruprasad: {
    key: "protparam_guruprasad",
    inlineText: "Guruprasad et al., 1990",
    bibtex: `@article{Guruprasad1990Instability,
  author = {Guruprasad, Kunchur and Reddy, B. V. Bhasker and Pandit, Madhusudan W.},
  title = {Correlation between stability of a protein and its dipeptide composition: a novel approach for predicting in vivo stability of a protein from its primary sequence},
  journal = {Protein Engineering},
  year = {1990},
  volume = {4},
  number = {2},
  pages = {155--161},
  doi = {10.1093/protein/4.2.155}
}`
  },
  santalucia1998: {
    key: "santalucia1998",
    inlineText: "SantaLucia, 1998",
    bibtex: `@article{SantaLucia1998NN,
  author = {SantaLucia, John},
  title = {A unified view of polymer, dumbbell, and oligonucleotide DNA nearest-neighbor thermodynamics},
  journal = {Proceedings of the National Academy of Sciences},
  year = {1998},
  volume = {95},
  number = {4},
  pages = {1460--1465},
  doi = {10.1073/pnas.95.4.1460}
}`
  },
  owczarzy2008: {
    key: "owczarzy2008",
    inlineText: "Owczarzy et al., 2008",
    bibtex: `@article{Owczarzy2008SaltTm,
  author = {Owczarzy, Richard and Moreira, Bernardo G. and You, Yong and Behlke, Mark A. and Walder, Joseph A.},
  title = {Predicting stability of DNA duplexes in solutions containing magnesium and monovalent cations},
  journal = {Biochemistry},
  year = {2008},
  volume = {47},
  number = {19},
  pages = {5336--5353},
  doi = {10.1021/bi702363u}
}`
  },
  cpg_gardiner1987: {
    key: "cpg_gardiner1987",
    inlineText: "Gardiner-Garden & Frommer, 1987",
    bibtex: `@article{GardinerGarden1987CpG,
  author = {Gardiner-Garden, Margaret and Frommer, Marianne},
  title = {CpG islands in vertebrate genomes},
  journal = {Journal of Molecular Biology},
  year = {1987},
  volume = {196},
  number = {2},
  pages = {261--282},
  doi = {10.1016/0022-2836(87)90689-9}
}`
  }
};
function cleanVersionString(raw, toolName = "") {
  let s = raw.trim();
  s = s.replace(/;\s*https?:\/\/.*$/i, "");
  s = s.replace(/,?\s*OpenMP\s*\([^)]*\)/gi, "");
  for (const prefix of ["FastTree ", "HMMER "]) {
    if (toolName.toLowerCase().includes(prefix.trim().toLowerCase()) && s.startsWith(prefix)) {
      s = s.slice(prefix.length);
    }
  }
  s = s.replace(/^[\s:;,\t\r\n]+|[\s:;,\t\r\n]+$/g, "");
  return s || raw.trim();
}
function localizeSummaryZH(text) {
  const replacements = [
    ["canonical protein sequences", "\u6761\u89C4\u8303\u86CB\u767D\u5E8F\u5217"],
    ["protein sequences", "\u6761\u86CB\u767D\u5E8F\u5217"],
    ["aligned columns", "\u4E2A\u6BD4\u5BF9\u4F4D\u70B9"],
    ["aligned taxa", "\u4E2A\u6BD4\u5BF9\u5206\u7C7B\u5355\u5143"],
    ["ML phylogenetic tree", "\u6700\u5927\u4F3C\u7136\u7CFB\u7EDF\u53D1\u80B2\u6811"],
    ["Phylogenetic tree", "\u7CFB\u7EDF\u53D1\u80B2\u6811"],
    ["ML tree", "\u6700\u5927\u4F3C\u7136\u6811"],
    ["leaves", "\u4E2A\u53F6\u8282\u70B9"],
    ["domain hits across", "\u4E2A\u7ED3\u6784\u57DF\u547D\u4E2D\uFF0C\u8986\u76D6"],
    ["WRKY domain hits across", "\u4E2A WRKY \u7ED3\u6784\u57DF\u547D\u4E2D\uFF0C\u8986\u76D6"],
    ["proteins", "\u6761\u86CB\u767D"],
    ["sequences", "\u6761\u5E8F\u5217"],
    ["gene models", "\u4E2A\u57FA\u56E0\u6A21\u578B"],
    ["transcripts", "\u6761\u8F6C\u5F55\u672C"],
    ["signature matches", "\u4E2A\u7279\u5F81\u5339\u914D"],
    ["rows", "\u884C"]
  ];
  let s = text;
  for (const [en, zh] of replacements) {
    s = s.split(en).join(zh);
  }
  return s;
}
function generateMethodsProvenance(input, appVersion = "0.7.0") {
  const events = (input.events ?? []).slice().sort((a, b) => a.timestamp.localeCompare(b.timestamp));
  const usedKeys = [];
  const seen = /* @__PURE__ */ new Set();
  for (const ev of events) {
    for (const key of ev.citationKeys) {
      if (PROVENANCE_CITATIONS[key] && !seen.has(key)) {
        seen.add(key);
        usedKeys.push(key);
      }
    }
  }
  const seqCount = Math.max(input.sequenceCount ?? 0, 1);
  const workspaceName = input.workspaceName || "Untitled";
  const inline = (keys) => {
    const texts = keys.map((k) => PROVENANCE_CITATIONS[k]?.inlineText).filter(Boolean);
    return texts.length > 0 ? ` (${texts.join("; ")})` : "";
  };
  const methodsEN = [];
  methodsEN.push(`Sequence curation, domain identification, phylogenetic reconstruction, and publication figure generation were performed locally using SeqBench v${appVersion} (${seqCount} sequences in workspace "${workspaceName}").`);
  for (const ev of events) {
    const ver = cleanVersionString(ev.toolVersion, ev.toolName);
    if (ev.category === "alignment") {
      methodsEN.push(`Multiple sequence alignment was performed with ${ev.toolName} (${ver})${inline(ev.citationKeys)} on ${ev.inputSummary}, yielding ${ev.outputSummary}.`);
    } else if (ev.category === "phylogeny") {
      methodsEN.push(`Phylogenetic inference was conducted using ${ev.toolName} (${ver})${inline(ev.citationKeys)} (${ev.outputSummary}).`);
    } else if (ev.category === "hmmer") {
      methodsEN.push(`Conserved protein domains were identified locally using ${ev.toolName} (${ver})${inline(ev.citationKeys)}, detecting ${ev.outputSummary}.`);
    } else if (ev.category === "interpro") {
      methodsEN.push(`Complementary domain and signature annotation was performed via opt-in EMBL-EBI InterProScan 5 (${ver})${inline(ev.citationKeys)}, identifying ${ev.outputSummary}.`);
    } else if (ev.category === "blast") {
      methodsEN.push(`Homology searches were performed with ${ev.toolName} (${ver})${inline(ev.citationKeys)} (${ev.outputSummary}).`);
    } else if (ev.category === "gff3") {
      methodsEN.push(`Exon-intron gene structures were parsed from ${ev.inputSummary} (${ev.outputSummary}, 1-based inclusive GFF3 coordinates normalized to 5' to 3' strand orientation).`);
    }
  }
  const methodsZH = [];
  methodsZH.push(`\u5E8F\u5217\u6574\u7406\u3001\u4FDD\u5B88\u7ED3\u6784\u57DF\u9274\u5B9A\u3001\u7CFB\u7EDF\u53D1\u80B2\u91CD\u5EFA\u53CA\u51FA\u7248\u7EA7\u77E2\u91CF\u56FE\u7ED8\u5236\u5747\u5728\u672C\u5730\u5DE5\u4F5C\u53F0 SeqBench v${appVersion} \u4E2D\u5B8C\u6210\uFF08\u5DE5\u4F5C\u533A\u201C${workspaceName}\u201D\uFF0C\u5171 ${seqCount} \u6761\u5E8F\u5217\uFF09\u3002`);
  for (const ev of events) {
    const ver = cleanVersionString(ev.toolVersion, ev.toolName);
    const inp = localizeSummaryZH(ev.inputSummary);
    const out = localizeSummaryZH(ev.outputSummary);
    if (ev.category === "alignment") {
      methodsZH.push(`\u591A\u5E8F\u5217\u6BD4\u5BF9\u91C7\u7528 ${ev.toolName}\uFF08${ver}\uFF09${inline(ev.citationKeys)} \u5BF9 ${inp} \u6267\u884C\u6BD4\u5BF9\uFF0C\u83B7\u5F97 ${out}\u3002`);
    } else if (ev.category === "phylogeny") {
      methodsZH.push(`\u7CFB\u7EDF\u53D1\u80B2\u6811\u6784\u5EFA\u91C7\u7528 ${ev.toolName}\uFF08${ver}\uFF09${inline(ev.citationKeys)}\uFF08${out}\uFF09\u3002`);
    } else if (ev.category === "hmmer") {
      methodsZH.push(`\u4FDD\u5B88\u86CB\u767D\u7ED3\u6784\u57DF\u9274\u5B9A\u91C7\u7528\u672C\u5730 ${ev.toolName}\uFF08${ver}\uFF09${inline(ev.citationKeys)}\uFF0C\u5171\u68C0\u51FA ${out}\u3002`);
    } else if (ev.category === "gff3") {
      methodsZH.push(`\u5916\u663E\u5B50-\u5185\u542B\u5B50\u57FA\u56E0\u7ED3\u6784\u89E3\u6790\u81EA ${ev.inputSummary}\uFF08${out}\uFF0C\u57FA\u4E8E GFF3 1-based \u95ED\u533A\u95F4\u5750\u6807\u7EDF\u4E00\u6807\u51C6\u5316\u81F3 5'\u21923' \u65B9\u5411\uFF09\u3002`);
    }
  }
  const tableLines = [
    "| Timestamp (UTC) | Step | Tool | Version | Source | Parameters | Output |",
    "| :--- | :--- | :--- | :--- | :--- | :--- | :--- |"
  ];
  for (const ev of events) {
    const params = Object.keys(ev.parameters).sort().map((k) => `${k}=${ev.parameters[k]}`).join("; ");
    const src = ev.isBundled ? "Local/Bundled" : "External/API";
    const ver = cleanVersionString(ev.toolVersion, ev.toolName);
    tableLines.push(`| ${ev.timestamp} | ${ev.category} | ${ev.toolName} | ${ver} | ${src} | ${params} | ${ev.outputSummary} |`);
  }
  const bibtex = usedKeys.map((k) => PROVENANCE_CITATIONS[k].bibtex).join("\n\n");
  const manifest = JSON.stringify({
    app: "SeqBench",
    appVersion,
    generatedAt: (/* @__PURE__ */ new Date()).toISOString(),
    workspaceName,
    sequenceCount: seqCount,
    citationKeys: usedKeys,
    events
  }, null, 2);
  return {
    methodsParagraphEN: methodsEN.join(" "),
    methodsParagraphZH: methodsZH.join(""),
    provenanceMarkdownTable: tableLines.join("\n"),
    bibtex,
    manifestJSON: manifest,
    eventCount: events.length,
    citationKeys: usedKeys
  };
}

// ../bio-core/src/dataHealth.ts
function stripIsoformSuffix(id) {
  return id.replace(/^(gene:|transcript:|mRNA:|CDS:|exon:)/i, "").replace(/(\.\d+|[-_]T\d+|[-_]P\d+)$/i, "");
}
function makeIssue(code, severity, titleEn, titleZh, detailEn, detailZh, autoFixable, count) {
  return {
    id: `${code}_${count}`,
    code,
    severity,
    titleEn,
    titleZh,
    detailEn,
    detailZh,
    autoFixable,
    count
  };
}
function auditAndRepairFasta(rawText, filePath) {
  const issues = [];
  let text = rawText;
  if (filePath && (/[^\x20-\x7E]/.test(filePath) || /\s/.test(filePath))) {
    issues.push(
      makeIssue(
        "PATH_NON_ASCII_OR_SPACE",
        "warning",
        "Non-ASCII or whitespace in file path",
        "\u6587\u4EF6\u8DEF\u5F84\u5305\u542B\u4E2D\u6587/\u975E ASCII \u5B57\u7B26\u6216\u7A7A\u683C",
        `Path "${filePath}" contains spaces or non-ASCII characters that can break external CLI engines on Windows; SeqBench isolates tool runs in an ASCII scratch directory.`,
        `\u8DEF\u5F84\u201C${filePath}\u201D\u542B\u7A7A\u683C\u6216\u4E2D\u6587\u5B57\u7B26\uFF0C\u5916\u90E8 CLI \u5F15\u64CE\u5728 Windows \u4E0B\u53EF\u80FD\u62A5\u9519\uFF1BSeqBench \u4F1A\u5728\u7EAF ASCII \u4E34\u65F6\u76EE\u5F55\u4E2D\u5B89\u5168\u9694\u79BB\u8FD0\u884C\u3002`,
        false,
        1
      )
    );
  }
  if (text.startsWith("\uFEFF")) {
    text = text.slice(1);
    issues.push(
      makeIssue(
        "UTF8_BOM",
        "warning",
        "UTF-8 BOM header removed",
        "\u68C0\u6D4B\u5230 UTF-8 BOM \u6587\u4EF6\u5934\uFF08\u5DF2\u81EA\u52A8\u6E05\u9664\uFF09",
        "Leading UTF-8 Byte Order Mark (\\uFEFF) can corrupt the first FASTA '>' header in CLI parsers.",
        "\u6587\u4EF6\u5F00\u5934\u7684 UTF-8 BOM \u6807\u8BB0\u53EF\u80FD\u5BFC\u81F4\u90E8\u5206\u547D\u4EE4\u884C\u5DE5\u5177\u65E0\u6CD5\u8BC6\u522B\u9996\u6761 FASTA \u8BB0\u5F55\u3002",
        true,
        1
      )
    );
  }
  const crlfMatches = text.match(/\r\n/g);
  if (crlfMatches && crlfMatches.length > 0) {
    text = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    issues.push(
      makeIssue(
        "CRLF_LINE_ENDINGS",
        "info",
        "Windows CRLF line endings normalized to LF",
        "\u5DF2\u5C06 Windows CRLF \u6362\u884C\u7B26\u7EDF\u4E00\u8F6C\u6362\u4E3A LF",
        `Normalized ${crlfMatches.length} CRLF line endings to Unix LF for cross-platform compatibility.`,
        `\u5DF2\u81EA\u52A8\u6807\u51C6\u5316 ${crlfMatches.length} \u5904 CRLF \u6362\u884C\u7B26\uFF0C\u907F\u514D\u8DE8\u5E73\u53F0\u89E3\u6790\u5DEE\u5F02\u3002`,
        true,
        crlfMatches.length
      )
    );
  }
  const lines = text.split("\n");
  const rawRecs = [];
  let current = null;
  let orphanSeqLines = 0;
  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith(">")) {
      if (current) rawRecs.push(current);
      current = { rawHeader: trimmed.slice(1).trim(), seqLines: [] };
    } else if (current) {
      current.seqLines.push(trimmed);
    } else {
      orphanSeqLines++;
      current = { rawHeader: "Unnamed_Sequence_1", seqLines: [trimmed] };
    }
  }
  if (current) rawRecs.push(current);
  if (orphanSeqLines > 0) {
    issues.push(
      makeIssue(
        "MISSING_FASTA_HEADER",
        "warning",
        "Raw sequence without '>' header wrapped automatically",
        "\u68C0\u6D4B\u5230\u7F3A\u5C11 '>' \u6807\u9898\u884C\u7684\u88F8\u5E8F\u5217\uFF08\u5DF2\u81EA\u52A8\u8865\u9F50\u6807\u9898\uFF09",
        "Input began with sequence characters before any '>' header; wrapped as 'Unnamed_Sequence_1'.",
        "\u8F93\u5165\u5185\u5BB9\u5F00\u5934\u7F3A\u5C11 FASTA \u6807\u9898\u884C\uFF0C\u5DF2\u81EA\u52A8\u5C01\u88C5\u4E3A Unnamed_Sequence_1\u3002",
        true,
        orphanSeqLines
      )
    );
  }
  let emptyCount = 0;
  let illegalCharCount = 0;
  let duplicateIdCount = 0;
  let verboseHeaderCount = 0;
  const seenIds = /* @__PURE__ */ new Map();
  const cleanedSequences = [];
  let nucleicCount = 0;
  let proteinCount = 0;
  for (let i = 0; i < rawRecs.length; i++) {
    const rec = rawRecs[i];
    const joined = rec.seqLines.join("");
    const stripped = joined.toUpperCase().replace(/[^A-Z*\-]/g, "");
    const removed = joined.length - stripped.length;
    if (removed > 0) illegalCharCount += removed;
    if (!stripped) {
      emptyCount++;
      continue;
    }
    const parts = rec.rawHeader.split(/\s+/);
    let baseId = parts[0] || `Seq_${i + 1}`;
    let desc = parts.slice(1).join(" ");
    if (rec.rawHeader.length > 40 || baseId.includes("|") && baseId.length > 32) {
      verboseHeaderCount++;
      if (baseId.includes("|")) {
        const tokens = baseId.split("|").filter(Boolean);
        const preferred = tokens.find((tok) => /^[A-Z]{1,3}\d+/i.test(tok) || /^[A-Z0-9_.-]{4,24}$/i.test(tok)) ?? tokens[0];
        desc = desc ? `${baseId} ${desc}` : baseId;
        baseId = preferred;
      }
      baseId = baseId.replace(/[^A-Za-z0-9_.-]/g, "_").slice(0, 40);
    }
    const prevCount = seenIds.get(baseId) ?? 0;
    let finalId = baseId;
    if (prevCount > 0) {
      duplicateIdCount++;
      finalId = `${baseId}_${prevCount + 1}`;
    }
    seenIds.set(baseId, prevCount + 1);
    const seqType = inferSequenceType(stripped);
    if (seqType === "protein") proteinCount++;
    else nucleicCount++;
    cleanedSequences.push({
      id: uid("seq"),
      name: finalId,
      description: desc,
      rawSequence: stripped,
      type: seqType,
      features: []
    });
  }
  if (emptyCount > 0) {
    issues.push(
      makeIssue(
        "EMPTY_RECORDS",
        "error",
        `Removed ${emptyCount} empty FASTA record(s)`,
        `\u79FB\u9664 ${emptyCount} \u6761\u7A7A\u5E8F\u5217\u8BB0\u5F55`,
        `Found ${emptyCount} FASTA header(s) with no valid sequence residues; removed to prevent downstream aligner crashes.`,
        `\u53D1\u73B0 ${emptyCount} \u6761\u4EC5\u6709\u6807\u9898\u884C\u800C\u65E0\u6709\u6548\u6B8B\u57FA\u7684\u7A7A\u5E8F\u5217\uFF0C\u5DF2\u81EA\u52A8\u79FB\u9664\u4EE5\u9632\u6BD4\u5BF9\u5DE5\u5177\u5D29\u6E83\u3002`,
        true,
        emptyCount
      )
    );
  }
  if (illegalCharCount > 0) {
    issues.push(
      makeIssue(
        "ILLEGAL_CHARACTERS",
        "warning",
        `Stripped ${illegalCharCount} non-IUPAC character(s)`,
        `\u6E05\u9664 ${illegalCharCount} \u4E2A\u975E\u6CD5\u975E IUPAC \u5B57\u7B26\uFF08\u5982\u6570\u5B57/\u7A7A\u683C/\u6807\u70B9\uFF09`,
        `Removed ${illegalCharCount} digits, spaces, or non-standard symbols while preserving IUPAC letters, '-', and '*'.`,
        `\u5DF2\u5254\u9664\u5E8F\u5217\u4E2D\u6DF7\u5165\u7684 ${illegalCharCount} \u4E2A\u6570\u5B57\u3001\u7A7A\u683C\u6216\u975E\u6CD5\u7B26\u53F7\uFF0C\u4FDD\u7559\u6807\u51C6 IUPAC \u5B57\u6BCD\u4E0E\u7F3A\u53E3/\u7EC8\u6B62\u7B26\u3002`,
        true,
        illegalCharCount
      )
    );
  }
  if (duplicateIdCount > 0) {
    issues.push(
      makeIssue(
        "DUPLICATE_IDS",
        "error",
        `Disambiguated ${duplicateIdCount} duplicate sequence ID(s)`,
        `\u81EA\u52A8\u53BB\u91CD ${duplicateIdCount} \u4E2A\u91CD\u590D\u5E8F\u5217 ID`,
        `Duplicate FASTA IDs cause silent overwrites in FastTree/IQ-TREE/Newick parsers; appended _2/_3 suffixes automatically.`,
        `\u91CD\u590D\u5E8F\u5217 ID \u4F1A\u5BFC\u81F4\u5EFA\u6811\u5DE5\u5177\uFF08FastTree/IQ-TREE\uFF09\u62A5\u9519\u6216\u9759\u9ED8\u8986\u76D6\uFF0C\u5DF2\u81EA\u52A8\u8FFD\u52A0 _2/_3 \u540E\u7F00\u6D88\u6B67\u3002`,
        true,
        duplicateIdCount
      )
    );
  }
  if (verboseHeaderCount > 0) {
    issues.push(
      makeIssue(
        "VERBOSE_HEADERS",
        "info",
        `Normalized ${verboseHeaderCount} verbose FASTA header(s)`,
        `\u6807\u51C6\u5316 ${verboseHeaderCount} \u6761\u5197\u957F\u6216\u542B\u7AD6\u7EBF\u7684 FASTA \u6807\u9898`,
        `Shortened overly long/pipe-delimited headers into clean canonical IDs while preserving full annotation in descriptions.`,
        `\u5DF2\u63D0\u53D6\u89C4\u8303\u77ED ID\uFF08\u539F\u59CB\u5B8C\u6574\u6CE8\u91CA\u4FDD\u7559\u5728\u63CF\u8FF0\u5B57\u6BB5\u4E2D\uFF09\uFF0C\u907F\u514D\u8FDB\u5316\u6811\u6807\u7B7E\u4E0E\u56FE\u6CE8\u6EA2\u51FA\u3002`,
        true,
        verboseHeaderCount
      )
    );
  }
  if (nucleicCount > 0 && proteinCount > 0) {
    issues.push(
      makeIssue(
        "MIXED_MOLECULE_TYPES",
        "warning",
        `Mixed nucleic (${nucleicCount}) and protein (${proteinCount}) sequences detected`,
        `\u68C0\u6D4B\u5230\u6838\u9178\uFF08${nucleicCount} \u6761\uFF09\u4E0E\u86CB\u767D\uFF08${proteinCount} \u6761\uFF09\u6DF7\u6742`,
        "Aligning DNA and protein sequences together produces invalid results; verify sequence types before running MSA.",
        "\u6838\u9178\u4E0E\u86CB\u767D\u5E8F\u5217\u6DF7\u653E\u4F1A\u5BFC\u81F4\u6BD4\u5BF9\u548C\u5EFA\u6811\u6A21\u578B\u5931\u771F\uFF0C\u8BF7\u5148\u6309\u5206\u5B50\u7C7B\u578B\u62C6\u5206\u540E\u518D\u5206\u6790\u3002",
        false,
        Math.min(nucleicCount, proteinCount)
      )
    );
  }
  return {
    issues,
    originalCount: rawRecs.length,
    cleanedCount: cleanedSequences.length,
    cleanedFasta: cleanedSequences.length > 0 ? formatFasta(cleanedSequences, 60) : "",
    cleanedSequences,
    hasAutoFixes: issues.some((it) => it.autoFixable)
  };
}
function auditAndRepairGff3(rawText, referenceSeqNames) {
  const issues = [];
  let text = rawText;
  if (text.startsWith("\uFEFF")) {
    text = text.slice(1);
    issues.push(
      makeIssue(
        "GFF_UTF8_BOM",
        "warning",
        "UTF-8 BOM header removed from GFF3",
        "\u5DF2\u6E05\u9664 GFF3 \u5F00\u5934\u7684 UTF-8 BOM \u6807\u8BB0",
        "Stripped leading BOM so the '##gff-version 3' directive and first chromosome column parse cleanly.",
        "\u5DF2\u79FB\u9664 BOM \u6807\u8BB0\uFF0C\u786E\u4FDD\u9996\u884C\u6307\u4EE4\u4E0E\u67D3\u8272\u4F53\u540D\u79F0\u89E3\u6790\u6B63\u5E38\u3002",
        true,
        1
      )
    );
  }
  const crlfMatches = text.match(/\r\n/g);
  if (crlfMatches && crlfMatches.length > 0) {
    text = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    issues.push(
      makeIssue(
        "GFF_CRLF",
        "info",
        "Normalized CRLF line endings in GFF3",
        "\u5DF2\u6807\u51C6\u5316 GFF3 \u4E2D\u7684 CRLF \u6362\u884C\u7B26",
        `Converted ${crlfMatches.length} CRLF line breaks to LF.`,
        `\u5DF2\u8F6C\u6362 ${crlfMatches.length} \u5904 Windows CRLF \u6362\u884C\u7B26\u4E3A LF\u3002`,
        true,
        crlfMatches.length
      )
    );
  }
  const lines = text.split("\n");
  const outLines = [];
  let hasHeader = false;
  let totalFeatures = 0;
  let gtfConverted = 0;
  let invalidCoordCount = 0;
  const definedIds = /* @__PURE__ */ new Set();
  const featureRows = [];
  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    if (trimmed.startsWith("##gff-version")) {
      hasHeader = true;
      outLines.push(trimmed);
      continue;
    }
    if (trimmed.startsWith("#")) {
      outLines.push(trimmed);
      continue;
    }
    const cols = trimmed.split("	");
    if (cols.length < 9) {
      invalidCoordCount++;
      continue;
    }
    let start = Number.parseInt(cols[3], 10);
    let end = Number.parseInt(cols[4], 10);
    if (!Number.isFinite(start) || !Number.isFinite(end) || start < 1 || end < 1 || start > end) {
      invalidCoordCount++;
      if (Number.isFinite(start) && Number.isFinite(end)) {
        if (start === 0 && end >= 1) start = 1;
        if (start > end) {
          const tmp = start;
          start = end;
          end = tmp;
        }
      } else {
        continue;
      }
    }
    let attrs = cols[8];
    if (!attrs.includes("=") && /gene_id\s+"[^"]+"/.test(attrs)) {
      gtfConverted++;
      const geneM = attrs.match(/gene_id\s+"([^"]+)"/);
      const txM = attrs.match(/transcript_id\s+"([^"]+)"/);
      const ftypeLower = cols[2].toLowerCase();
      if (ftypeLower === "gene" && geneM) {
        attrs = `ID=${geneM[1]};Name=${geneM[1]}`;
      } else if ((ftypeLower === "mrna" || ftypeLower === "transcript") && txM) {
        attrs = `ID=${txM[1]}${geneM ? `;Parent=${geneM[1]}` : ""}`;
      } else if (txM) {
        attrs = `Parent=${txM[1]}`;
      }
    }
    const idM = attrs.match(/(?:^|;)ID=([^;]+)/);
    const parentM = attrs.match(/(?:^|;)Parent=([^;]+)/);
    const featId = idM ? idM[1].trim() : void 0;
    const featParent = parentM ? parentM[1].split(",")[0].trim() : void 0;
    if (featId) definedIds.add(featId);
    totalFeatures++;
    featureRows.push({
      seqid: cols[0],
      source: cols[1],
      ftype: cols[2],
      start,
      end,
      score: cols[5],
      strand: cols[6],
      phase: cols[7],
      attrs,
      id: featId,
      parent: featParent
    });
  }
  const orphanBounds = /* @__PURE__ */ new Map();
  for (const r of featureRows) {
    if (r.parent && !definedIds.has(r.parent)) {
      const prev = orphanBounds.get(r.parent);
      if (!prev) {
        orphanBounds.set(r.parent, {
          seqid: r.seqid,
          source: r.source,
          strand: r.strand,
          minStart: r.start,
          maxEnd: r.end
        });
      } else {
        if (r.start < prev.minStart) prev.minStart = r.start;
        if (r.end > prev.maxEnd) prev.maxEnd = r.end;
      }
    }
  }
  const finalLines = hasHeader ? [...outLines] : ["##gff-version 3", ...outLines];
  let missingParentsSynthesized = 0;
  for (const [parentId, b] of orphanBounds.entries()) {
    const geneId = stripIsoformSuffix(parentId) || parentId;
    if (geneId !== parentId && !definedIds.has(geneId)) {
      finalLines.push(`${b.seqid}	${b.source}	gene	${b.minStart}	${b.maxEnd}	.	${b.strand}	.	ID=${geneId};Name=${geneId}`);
      definedIds.add(geneId);
      missingParentsSynthesized++;
    }
    finalLines.push(
      `${b.seqid}	${b.source}	mRNA	${b.minStart}	${b.maxEnd}	.	${b.strand}	.	ID=${parentId};Parent=${geneId}`
    );
    definedIds.add(parentId);
    missingParentsSynthesized++;
  }
  for (const r of featureRows) {
    finalLines.push(`${r.seqid}	${r.source}	${r.ftype}	${r.start}	${r.end}	${r.score}	${r.strand}	${r.phase}	${r.attrs}`);
  }
  const idMapping = {};
  let matchedIds = 0;
  let strippedSuffixMatches = 0;
  if (referenceSeqNames && referenceSeqNames.length > 0) {
    const explicitSet = new Set(featureRows.map((r) => r.id).filter((x) => Boolean(x)));
    const strippedToGff = /* @__PURE__ */ new Map();
    for (const gid of definedIds) {
      const stripped = stripIsoformSuffix(gid).toLowerCase();
      if (!strippedToGff.has(stripped)) strippedToGff.set(stripped, gid);
    }
    for (const refName of referenceSeqNames) {
      if (explicitSet.has(refName)) {
        idMapping[refName] = refName;
        matchedIds++;
      } else {
        const key = stripIsoformSuffix(refName).toLowerCase();
        const hit = strippedToGff.get(key);
        if (hit) {
          idMapping[refName] = hit;
          matchedIds++;
          strippedSuffixMatches++;
        }
      }
    }
  }
  if (gtfConverted > 0) {
    issues.push(
      makeIssue(
        "GTF_SYNTAX_CONVERTED",
        "warning",
        `Converted ${gtfConverted} GTF attribute row(s) to GFF3`,
        `\u81EA\u52A8\u5C06 ${gtfConverted} \u884C GTF \u5C5E\u6027\u8F6C\u6362\u4E3A\u6807\u51C6 GFF3 \u683C\u5F0F`,
        `Detected GTF-style 'gene_id "..."' attributes and converted them to GFF3 'ID=...;Parent=...' syntax.`,
        `\u68C0\u6D4B\u5230 GTF \u98CE\u683C\u5C5E\u6027\uFF08gene_id/transcript_id\uFF09\uFF0C\u5DF2\u81EA\u52A8\u8F6C\u4E3A GFF3 \u6807\u51C6\u952E\u503C\u5BF9\u3002`,
        true,
        gtfConverted
      )
    );
  }
  if (invalidCoordCount > 0) {
    issues.push(
      makeIssue(
        "GFF_COORDINATE_ANOMALY",
        "error",
        `Detected ${invalidCoordCount} invalid 1-based coordinate row(s) (check BED 0-based shift)`,
        `\u53D1\u73B0 ${invalidCoordCount} \u884C\u5F02\u5E38\u5750\u6807\uFF08\u8BF7\u8B66\u60D5 BED 0-based \u4E0E GFF3 1-based \u504F\u79FB\uFF09`,
        "GFF3 uses 1-based closed intervals [start, end]; rows with start < 1 or start > end were repaired or skipped.",
        "GFF3 \u9075\u5FAA 1-based \u95ED\u533A\u95F4 [start, end]\uFF1B\u5DF2\u5BF9 start < 1 \u6216 start > end \u7684\u5F02\u5E38\u884C\u8FDB\u884C\u7EA0\u6B63\u6216\u8DF3\u8FC7\u3002",
        true,
        invalidCoordCount
      )
    );
  }
  if (missingParentsSynthesized > 0) {
    issues.push(
      makeIssue(
        "GFF_ORPHAN_PARENTS_SYNTHESIZED",
        "warning",
        `Synthesized ${missingParentsSynthesized} missing parent gene/mRNA row(s)`,
        `\u4E3A\u5B64\u7ACB CDS/exon \u81EA\u52A8\u8865\u9F50 ${missingParentsSynthesized} \u6761\u7F3A\u5931\u7684\u7236\u7EA7 gene/mRNA \u884C`,
        "Orphan CDS/exon features without parent gene/mRNA definitions would render blank in gene-structure tracks; synthesized minimal parents automatically.",
        "\u7F3A\u5931\u7236\u7EA7 gene/mRNA \u5B9A\u4E49\u7684\u5B64\u7ACB CDS/exon \u4F1A\u5BFC\u81F4\u57FA\u56E0\u7ED3\u6784\u56FE\u7A7A\u767D\uFF0C\u5DF2\u81EA\u52A8\u63A8\u7B97\u8FB9\u754C\u5E76\u8865\u9F50\u7236\u884C\u3002",
        true,
        missingParentsSynthesized
      )
    );
  }
  if (strippedSuffixMatches > 0) {
    issues.push(
      makeIssue(
        "GFF_ISOFORM_SUFFIX_ALIGNED",
        "info",
        `Aligned ${strippedSuffixMatches} ID(s) across transcript suffixes (.1 / -T1 / prefix)`,
        `\u81EA\u52A8\u6D88\u9664 ${strippedSuffixMatches} \u4E2A\u8F6C\u5F55\u672C\u540E\u7F00\uFF08.1 / -T1 / \u524D\u7F00\uFF09\u5931\u914D`,
        `Matched ${matchedIds}/${referenceSeqNames?.length ?? 0} workspace sequences to GFF3 records (${strippedSuffixMatches} via isoform suffix stripping).`,
        `\u5171\u6210\u529F\u5BF9\u9F50 ${matchedIds}/${referenceSeqNames?.length ?? 0} \u6761\u5E8F\u5217\uFF08\u5176\u4E2D ${strippedSuffixMatches} \u6761\u901A\u8FC7\u53BB\u9664 .1/-T1 \u540E\u7F00\u81EA\u52A8\u5339\u914D\uFF09\u3002`,
        true,
        strippedSuffixMatches
      )
    );
  }
  return {
    issues,
    totalFeatures,
    matchedIds,
    strippedSuffixMatches,
    missingParentsSynthesized,
    invalidCoordCount,
    cleanedGff3: finalLines.join("\n") + "\n",
    idMapping,
    hasAutoFixes: issues.some((it) => it.autoFixable)
  };
}

// ../bio-core/src/benchProtocol.ts
function round1(v) {
  return Math.round(v * 10) / 10;
}
function generatePcrBenchProtocol(params) {
  const totalVol = params.totalVolumeUl ?? 20;
  const poly = params.polymerasePreset ?? "High-Fidelity (Q5/Phusion)";
  const templateConc = Math.max(1, params.templateConcNgPerUl ?? 25);
  const zh = params.language === "zh-Hans";
  const masterMixVol = round1(totalVol * 0.5);
  const primerVol = round1(totalVol * 0.05);
  const rawTemplateVol = 50 / templateConc;
  const templateVol = round1(Math.max(1, Math.min(4, rawTemplateVol)));
  const waterVol = round1(Math.max(0, totalVol - masterMixVol - primerVol * 2 - templateVol));
  const lines = [
    {
      component: zh ? `2\xD7 ${poly} \u9884\u6DF7\u6DB2` : `2\xD7 ${poly} Master Mix`,
      stockConc: "2\xD7",
      finalConc: "1\xD7",
      volumeUl: masterMixVol
    },
    {
      component: zh ? "\u6B63\u5411\u5F15\u7269 (Forward)" : "Forward Primer",
      stockConc: "10 \xB5M",
      finalConc: "0.5 \xB5M",
      volumeUl: primerVol,
      note: `5'-${params.pair.forward.sequence}-3' (Tm ${params.pair.forward.tmCelsius.toFixed(1)} \xB0C)`
    },
    {
      component: zh ? "\u53CD\u5411\u5F15\u7269 (Reverse)" : "Reverse Primer",
      stockConc: "10 \xB5M",
      finalConc: "0.5 \xB5M",
      volumeUl: primerVol,
      note: `5'-${params.pair.reverse.sequence}-3' (Tm ${params.pair.reverse.tmCelsius.toFixed(1)} \xB0C)`
    },
    {
      component: zh ? `\u6A21\u677F DNA (${params.sequenceName})` : `Template DNA (${params.sequenceName})`,
      stockConc: `${templateConc} ng/\xB5L`,
      finalConc: `${round1(templateVol * templateConc)} ng`,
      volumeUl: templateVol
    },
    {
      component: zh ? "\u65E0\u6838\u9178\u9176\u6C34 (ddH\u2082O)" : "Nuclease-Free Water",
      stockConc: "\u2014",
      finalConc: `to ${totalVol} \xB5L`,
      volumeUl: waterVol
    }
  ];
  const minTm = Math.min(params.pair.forward.tmCelsius, params.pair.reverse.tmCelsius);
  const isHiFi = poly.startsWith("High-Fidelity");
  const ta = round1(Math.max(50, Math.min(72, isHiFi ? minTm + 1 : minTm - 3)));
  const extSec = Math.max(15, Math.ceil(params.pair.productLength / 1e3 * (isHiFi ? 30 : 60)));
  const warnings = [];
  if (params.pair.tmDifference > 3) {
    warnings.push(
      zh ? `\u6B63\u53CD\u5411\u5F15\u7269 Tm \u5DEE\u503C\u4E3A ${params.pair.tmDifference.toFixed(1)} \xB0C\uFF08>3 \xB0C\uFF09\uFF0C\u5EFA\u8BAE\u4F7F\u7528\u68AF\u5EA6 PCR \u4F18\u5316\u9000\u706B\u6E29\u5EA6\u3002` : `Forward/Reverse \u0394Tm is ${params.pair.tmDifference.toFixed(1)} \xB0C (>3 \xB0C); consider gradient PCR around ${ta} \xB0C.`
    );
  }
  if (params.pair.productGCPercent > 65) {
    warnings.push(
      zh ? `\u6269\u589E\u4EA7\u7269 GC \u542B\u91CF\u8F83\u9AD8\uFF08${params.pair.productGCPercent.toFixed(1)}%\uFF09\uFF0C\u5EFA\u8BAE\u52A0\u5165 3% DMSO \u6216 GC Enhancer\u3002` : `High amplicon GC (${params.pair.productGCPercent.toFixed(1)}%); consider adding 3% DMSO or GC enhancer.`
    );
  }
  const title = zh ? `PCR \u6E7F\u5B9E\u9A8C\u52A0\u6837\u4E0E\u6269\u589E\u65B9\u6848\uFF1A${params.sequenceName} (${totalVol} \xB5L)` : `PCR Bench Protocol: ${params.sequenceName} (${totalVol} \xB5L)`;
  const md = [
    `# ${title}`,
    "",
    zh ? `- **\u9884\u671F\u4EA7\u7269\u957F\u5EA6**\uFF1A${params.pair.productLength} bp\uFF08GC ${params.pair.productGCPercent.toFixed(1)}%\uFF09` : `- **Expected Amplicon**: ${params.pair.productLength} bp (GC ${params.pair.productGCPercent.toFixed(1)}%)`,
    zh ? `- **\u805A\u5408\u9176\u9884\u8BBE**\uFF1A${poly} \xB7 **\u63A8\u8350\u9000\u706B\u6E29\u5EA6 (Ta)**\uFF1A${ta} \xB0C` : `- **Polymerase Preset**: ${poly} \xB7 **Recommended Annealing (Ta)**: ${ta} \xB0C`,
    "",
    zh ? "## 1. \u53CD\u5E94\u4F53\u7CFB\u52A0\u6837\u8868" : "## 1. Reaction Mix Pipetting Table",
    "",
    zh ? "| \u7EC4\u5206 | \u6BCD\u6DB2\u6D53\u5EA6 | \u7EC8\u6D53\u5EA6/\u603B\u91CF | \u52A0\u6837\u4F53\u79EF (\xB5L) | \u5907\u6CE8 |" : "| Component | Stock | Final | Volume (\xB5L) | Notes |",
    "| :--- | :--- | :--- | ---: | :--- |"
  ];
  for (const l of lines) {
    md.push(`| ${l.component} | ${l.stockConc} | ${l.finalConc} | ${l.volumeUl.toFixed(1)} | ${l.note ?? ""} |`);
  }
  md.push(`| **Total** | | | **${totalVol.toFixed(1)}** | |`);
  md.push("");
  md.push(zh ? "## 2. \u70ED\u5FAA\u73AF\u7A0B\u5E8F" : "## 2. Thermal Cycling Program");
  md.push("");
  md.push(zh ? "| \u6B65\u9AA4 | \u6E29\u5EA6 | \u65F6\u95F4 | \u5FAA\u73AF\u6570 |" : "| Step | Temperature | Duration | Cycles |");
  md.push("| :--- | ---: | ---: | ---: |");
  md.push(`| ${zh ? "\u9884\u53D8\u6027" : "Initial Denaturation"} | ${isHiFi ? "98 \xB0C" : "95 \xB0C"} | ${isHiFi ? "30 s" : "3 min"} | 1 |`);
  md.push(`| ${zh ? "\u53D8\u6027" : "Denaturation"} | ${isHiFi ? "98 \xB0C" : "95 \xB0C"} | ${isHiFi ? "10 s" : "30 s"} | 30\u201335 |`);
  md.push(`| ${zh ? "\u9000\u706B" : "Annealing"} | ${ta} \xB0C | 20\u201330 s | 30\u201335 |`);
  md.push(`| ${zh ? "\u5EF6\u4F38" : "Extension"} | 72 \xB0C | ${extSec} s | 30\u201335 |`);
  md.push(`| ${zh ? "\u7EC8\u5EF6\u4F38" : "Final Extension"} | 72 \xB0C | 2\u20135 min | 1 |`);
  md.push(`| ${zh ? "\u4FDD\u5B58" : "Hold"} | 4 \xB0C | \u221E | \u2014 |`);
  if (warnings.length > 0) {
    md.push("", zh ? "## \u6CE8\u610F\u4E8B\u9879" : "## Bench Safeguards");
    for (const w of warnings) md.push(`- ${w}`);
  }
  const tsvLines = [
    ["Component", "Stock", "Final", "Volume_uL", "Note"].join("	"),
    ...lines.map((l) => [l.component, l.stockConc, l.finalConc, l.volumeUl.toFixed(1), l.note ?? ""].join("	")),
    ["Total", "", "", totalVol.toFixed(1), ""].join("	")
  ];
  return {
    title,
    totalVolumeUl: totalVol,
    lines,
    warnings,
    markdown: md.join("\n") + "\n",
    tsv: tsvLines.join("\n") + "\n"
  };
}
function generateDigestBenchProtocol(params) {
  const totalVol = params.totalVolumeUl ?? 20;
  const dnaAmountUg = Math.max(0.1, params.dnaAmountUg ?? 1);
  const dnaConc = Math.max(10, params.dnaConcNgPerUl ?? 200);
  const zh = params.language === "zh-Hans";
  const bufferVol = round1(totalVol * 0.1);
  const enzymeVolEach = 1;
  const totalEnzymeVol = round1(params.enzymes.length * enzymeVolEach);
  const rawDnaVol = dnaAmountUg * 1e3 / dnaConc;
  const maxDnaVol = Math.max(1, totalVol - bufferVol - totalEnzymeVol);
  const dnaVol = round1(Math.min(maxDnaVol, Math.max(0.5, rawDnaVol)));
  const waterVol = round1(Math.max(0, totalVol - bufferVol - totalEnzymeVol - dnaVol));
  const lines = [
    {
      component: zh ? `DNA \u5E95\u7269 (${params.sequenceName}, ${params.topology})` : `DNA Substrate (${params.sequenceName}, ${params.topology})`,
      stockConc: `${dnaConc} ng/\xB5L`,
      finalConc: `${round1(dnaVol * dnaConc / 1e3)} \xB5g`,
      volumeUl: dnaVol
    },
    {
      component: zh ? "10\xD7 rCutSmart \u7F13\u51B2\u6DB2" : "10\xD7 rCutSmart Buffer",
      stockConc: "10\xD7",
      finalConc: "1\xD7",
      volumeUl: bufferVol
    },
    ...params.enzymes.map((e) => ({
      component: e.name,
      stockConc: "10\u201320 U/\xB5L",
      finalConc: "10\u201320 U",
      volumeUl: enzymeVolEach,
      note: `${e.recognitionSite} (${e.overhangType})`
    })),
    {
      component: zh ? "\u65E0\u6838\u9178\u9176\u6C34 (ddH\u2082O)" : "Nuclease-Free Water",
      stockConc: "\u2014",
      finalConc: `to ${totalVol} \xB5L`,
      volumeUl: waterVol
    }
  ];
  const warnings = [];
  if (totalEnzymeVol > totalVol * 0.1) {
    warnings.push(
      zh ? `\u9650\u5236\u9176\u603B\u52A0\u5165\u91CF (${totalEnzymeVol.toFixed(1)} \xB5L) \u8D85\u8FC7\u53CD\u5E94\u603B\u4F53\u79EF\u7684 10%\uFF08\u7518\u6CB9\u6D53\u5EA6 >5% \u6613\u5F15\u53D1\u661F\u53F7\u6D3B\u6027\uFF09\uFF0C\u5EFA\u8BAE\u5C06\u603B\u4F53\u7CFB\u653E\u5927\u81F3 50 \xB5L\u3002` : `Total enzyme volume (${totalEnzymeVol.toFixed(1)} \xB5L) exceeds 10% of reaction volume (>5% glycerol star-activity risk); scale reaction up to 50 \xB5L.`
    );
  }
  if (params.enzymes.length === 0) {
    warnings.push(
      zh ? "\u672A\u9009\u62E9\u4EFB\u4F55\u9650\u5236\u6027\u5185\u5207\u9176\uFF0C\u5F53\u524D\u65B9\u6848\u4EC5\u4F5C\u7A7A\u767D\u5BF9\u7167\u6A21\u677F\u3002" : "No restriction enzymes selected; protocol represents an undigested control."
    );
  }
  const bandSizes = params.fragments.map((f) => `${f.length} bp`).join(", ");
  const title = zh ? `\u9650\u5236\u6027\u9176\u5207\u6E7F\u5B9E\u9A8C\u52A0\u6837\u65B9\u6848\uFF1A${params.sequenceName} (${totalVol} \xB5L)` : `Restriction Digest Bench Protocol: ${params.sequenceName} (${totalVol} \xB5L)`;
  const md = [
    `# ${title}`,
    "",
    zh ? `- **\u9176\u5207\u7EC4\u5408**\uFF1A${params.enzymes.map((e) => e.name).join(" + ") || "None"} \xB7 **DNA \u62D3\u6251**\uFF1A${params.topology}` : `- **Enzymes**: ${params.enzymes.map((e) => e.name).join(" + ") || "None"} \xB7 **Topology**: ${params.topology}`,
    zh ? `- **\u9884\u671F\u7535\u6CF3\u6761\u5E26 (${params.fragments.length} \u6761)**\uFF1A${bandSizes || "\u65E0\u5207\u70B9"}` : `- **Expected Gel Bands (${params.fragments.length})**: ${bandSizes || "Uncut"}`,
    zh ? "- **\u6E29\u80B2\u6761\u4EF6**\uFF1A37 \xB0C \u6E29\u80B2 15\u201360 min\uFF08\u9AD8\u4FDD\u771F HF \u9176\u901A\u5E38 15 min \u5373\u53EF\u5B8C\u5168\u9176\u5207\uFF09\u3002" : "- **Incubation**: 37 \xB0C for 15\u201360 min (15 min for NEB High-Fidelity HF enzymes).",
    "",
    zh ? "## \u53CD\u5E94\u4F53\u7CFB\u52A0\u6837\u8868" : "## Reaction Mix Pipetting Table",
    "",
    zh ? "| \u7EC4\u5206 | \u6BCD\u6DB2\u6D53\u5EA6 | \u7EC8\u6D53\u5EA6/\u603B\u91CF | \u52A0\u6837\u4F53\u79EF (\xB5L) | \u5907\u6CE8 |" : "| Component | Stock | Final | Volume (\xB5L) | Notes |",
    "| :--- | :--- | :--- | ---: | :--- |"
  ];
  for (const l of lines) {
    md.push(`| ${l.component} | ${l.stockConc} | ${l.finalConc} | ${l.volumeUl.toFixed(1)} | ${l.note ?? ""} |`);
  }
  md.push(`| **Total** | | | **${totalVol.toFixed(1)}** | |`);
  if (warnings.length > 0) {
    md.push("", zh ? "## \u6E7F\u5B9E\u9A8C\u5B89\u5168\u63D0\u793A" : "## Bench Safeguards");
    for (const w of warnings) md.push(`- ${w}`);
  }
  const tsvLines = [
    ["Component", "Stock", "Final", "Volume_uL", "Note"].join("	"),
    ...lines.map((l) => [l.component, l.stockConc, l.finalConc, l.volumeUl.toFixed(1), l.note ?? ""].join("	")),
    ["Total", "", "", totalVol.toFixed(1), ""].join("	")
  ];
  return {
    title,
    totalVolumeUl: totalVol,
    lines,
    warnings,
    markdown: md.join("\n") + "\n",
    tsv: tsvLines.join("\n") + "\n"
  };
}

// src/server.ts
var MCP_SERVER_INFO = {
  name: "seqbench-mcp",
  version: "0.7.0"
};
var MCP_PROTOCOL_VERSION = "2024-11-05";
var MCP_TOOLS = [
  {
    name: "seq_audit_and_repair_data",
    description: "Pre-import dirty-data self-healing gateway: audits and auto-repairs FASTA (UTF-8 BOM, CRLF, duplicate IDs, verbose headers, illegal non-IUPAC characters, path hygiene) or GFF3/GTF (GTF-to-GFF3 attributes, missing parent gene/mRNA rows, 1-based coordinate anomalies, isoform suffix mismatches).",
    inputSchema: {
      type: "object",
      properties: {
        format: { type: "string", enum: ["fasta", "gff3"] },
        content: { type: "string", description: "Raw FASTA or GFF3/GTF text content" },
        filePath: { type: "string", description: "Optional original file path for non-ASCII/space CLI safety audit" },
        referenceSeqNames: {
          type: "array",
          items: { type: "string" },
          description: "Optional workspace sequence names to align against GFF3 gene/transcript IDs"
        }
      },
      required: ["format", "content"]
    }
  },
  {
    name: "seq_protparam",
    description: "Deterministic offline ExPASy ProtParam calculation (length, molecular weight, Bjellqvist pI, Guruprasad instability index, Ikai aliphatic index, Kyte-Doolittle GRAVY, extinction coefficients).",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "Amino acid sequence (single-letter IUPAC)" },
        name: { type: "string", description: "Optional protein identifier" }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_nucleic_properties",
    description: "Deterministic nucleic acid properties: length, GC/AT content, base counts, molecular weight, CpG islands (Gardiner-Garden & Frommer), and ORF finder.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "DNA or RNA sequence" },
        name: { type: "string" },
        minOrfAa: { type: "number", description: "Minimum ORF length in amino acids (default 30)" }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_restriction_digest",
    description: "Deterministic NEB restriction enzyme cut-site scan and linear/circular digest fragment simulation across 186 curated Type II/IIS enzymes, with optional 20/50 uL wet-lab bench protocol and glycerol star-activity safeguard.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "DNA sequence" },
        enzymes: { type: "array", items: { type: "string" }, description: "NEB enzyme names (e.g. ['EcoRI', 'BamHI'])" },
        name: { type: "string" },
        topology: { type: "string", enum: ["Linear", "Circular"] },
        includeBenchProtocol: { type: "boolean" },
        totalVolumeUl: { type: "number", enum: [20, 50] }
      },
      required: ["sequence", "enzymes"]
    }
  },
  {
    name: "seq_design_primers",
    description: "Deterministic SantaLucia (1998) / Owczarzy (2008) salt-corrected PCR and RT-qPCR primer pair design (or single-primer QC), with optional 20/50 uL wet-lab PCR bench protocol.",
    inputSchema: {
      type: "object",
      properties: {
        sequence: { type: "string", description: "Template DNA sequence (or single primer when checkPrimerOnly=true)" },
        name: { type: "string" },
        preset: { type: "string", enum: ["Standard PCR", "RT-qPCR", "Cloning / Full-Length", "Custom"] },
        targetStart: { type: "number" },
        targetEnd: { type: "number" },
        checkPrimerOnly: { type: "boolean" },
        includeBenchProtocol: { type: "boolean" },
        totalVolumeUl: { type: "number", enum: [20, 50] }
      },
      required: ["sequence"]
    }
  },
  {
    name: "seq_alignment_stats",
    description: "Deterministic multiple sequence alignment statistics: consensus, IUPAC consensus, identical/variable columns, optional pairwise identity matrix, and on-demand Shannon-bits SeqLogo profiles.",
    inputSchema: {
      type: "object",
      properties: {
        fasta: { type: "string", description: "Aligned FASTA text" },
        includePairwiseMatrix: { type: "boolean" },
        logoColumnsRange: {
          type: "array",
          items: { type: "number" },
          description: "Optional [startCol, endCol] 0-based inclusive range for SeqLogo profiles"
        }
      },
      required: ["fasta"]
    }
  },
  {
    name: "seq_parse_hmmer_and_gff3",
    description: "Deterministic parser for HMMER 3 domtblout outputs (hmmsearch/hmmscan) and 9-column GFF3 gene structures (1-based inclusive normalized to 5'->3' strand orientation).",
    inputSchema: {
      type: "object",
      properties: {
        hmmerDomtblout: { type: "string", description: "Raw HMMER --domtblout text" },
        gff3Content: { type: "string", description: "Raw GFF3 text" },
        maxEValue: { type: "number", description: "Maximum i-E value threshold (default 1e-5)" }
      }
    }
  },
  {
    name: "seq_build_tree",
    description: "Deterministic pure-code phylogenetic tree inference (NJ, BioNJ, UPGMA, WPGMA, or Fitch Maximum Parsimony with bootstrap) returning standard Newick format.",
    inputSchema: {
      type: "object",
      properties: {
        fasta: { type: "string", description: "Aligned FASTA text (>=3 sequences)" },
        method: { type: "string", enum: ["nj", "bionj", "upgma", "wpgma", "maximumParsimony"] },
        distanceModel: { type: "string", enum: ["pDistance", "jukesCantor", "kimura2P", "tamuraNei", "poisson", "kimuraProtein"] },
        bootstrapReplicates: { type: "number", description: "Bootstrap replicates (0-500, default 100)" },
        seed: { type: "number", description: "Deterministic PRNG seed (default 42)" }
      },
      required: ["fasta"]
    }
  },
  {
    name: "seq_export_provenance",
    description: "Generate publication-ready bilingual (English/Chinese) Methods paragraphs, Markdown provenance table, JSON manifest, and verified BibTeX citations from structured analysis events.",
    inputSchema: {
      type: "object",
      properties: {
        workspaceName: { type: "string" },
        sequenceCount: { type: "number" },
        events: { type: "array", items: { type: "object" } }
      },
      required: ["workspaceName", "sequenceCount", "events"]
    }
  }
];
function toolSuccess(payload) {
  return {
    content: [{ type: "text", text: JSON.stringify(payload, null, 2) }],
    structuredContent: payload
  };
}
function executeTool(name, args) {
  switch (name) {
    case "seq_audit_and_repair_data": {
      const format = String(args.format ?? "fasta");
      const content = String(args.content ?? "");
      if (format === "gff3") {
        const refs = Array.isArray(args.referenceSeqNames) ? args.referenceSeqNames.map(String) : void 0;
        return auditAndRepairGff3(content, refs);
      }
      return auditAndRepairFasta(content, typeof args.filePath === "string" ? args.filePath : void 0);
    }
    case "seq_protparam": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "Protein";
      return analyzeProtein(seq, recName);
    }
    case "seq_nucleic_properties": {
      const raw = String(args.sequence ?? "").toUpperCase().replace(/[^A-Z\-]/g, "");
      const recName = typeof args.name === "string" ? args.name : "Sequence";
      const rec = {
        id: uid("seq"),
        name: recName,
        description: "",
        rawSequence: raw,
        type: inferSequenceType(raw),
        features: []
      };
      const props = analyzeNucleic(rec);
      const cpg = findCpGIslands(raw);
      const minOrfAa = typeof args.minOrfAa === "number" ? args.minOrfAa : 30;
      const orfs = findORFs(raw, minOrfAa, 1);
      return { properties: props, cpgIslands: cpg, orfs: orfs.slice(0, 50), totalOrfCount: orfs.length };
    }
    case "seq_restriction_digest": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "DNA";
      const topology = args.topology === "Circular" ? "Circular" : "Linear";
      const reqNames = Array.isArray(args.enzymes) ? args.enzymes.map((e) => String(e).toLowerCase()) : [];
      const enzymes = standardEnzymes.filter((e) => reqNames.includes(e.name.toLowerCase()));
      const cuts = findAllCuts(seq, topology, enzymes);
      const fragments = simulateDigest(seq, enzymes, topology);
      const totalVolumeUl = args.totalVolumeUl === 50 ? 50 : 20;
      const protocol = args.includeBenchProtocol ? generateDigestBenchProtocol({
        sequenceName: recName,
        enzymes,
        fragments,
        topology,
        totalVolumeUl
      }) : void 0;
      return {
        matchedEnzymes: enzymes.map((e) => e.name),
        cutSummaries: cuts.map((c) => ({ enzyme: c.enzyme.name, cutCount: c.cutCount, positions: c.hits.map((h) => h.cutPosition) })),
        fragments,
        benchProtocol: protocol
      };
    }
    case "seq_design_primers": {
      const seq = String(args.sequence ?? "");
      const recName = typeof args.name === "string" ? args.name : "Template";
      if (args.checkPrimerOnly) {
        return { primerMetrics: analyzePrimer(seq) };
      }
      const preset = typeof args.preset === "string" ? args.preset : "Standard PCR";
      const params = primerPresetParameters(preset, seq.length);
      if (typeof args.targetStart === "number" && typeof args.targetEnd === "number") {
        params.targetStart = args.targetStart;
        params.targetEnd = args.targetEnd;
      }
      const pairs = designPrimerPairs(seq, params);
      const totalVolumeUl = args.totalVolumeUl === 50 ? 50 : 20;
      const protocol = args.includeBenchProtocol && pairs.length > 0 ? generatePcrBenchProtocol({ sequenceName: recName, pair: pairs[0], totalVolumeUl }) : void 0;
      return { pairCount: pairs.length, topPairs: pairs.slice(0, 10), benchProtocol: protocol };
    }
    case "seq_alignment_stats": {
      const fasta = String(args.fasta ?? "");
      const seqs = parseFasta(fasta);
      if (seqs.length === 0) throw new Error("No valid FASTA records found.");
      const aln = createAlignmentResult({ name: "MCP_Alignment", engine: "mafftAuto", sequences: seqs });
      const stats = computeAlignmentStatistics(seqs, aln.sequenceType);
      const matrix = args.includePairwiseMatrix ? computePairwiseMatrix(aln) : void 0;
      let logoSample;
      if (Array.isArray(args.logoColumnsRange) && args.logoColumnsRange.length === 2) {
        const s = Math.max(0, Math.floor(Number(args.logoColumnsRange[0])));
        const e = Math.min(stats.alignmentLength - 1, Math.floor(Number(args.logoColumnsRange[1])));
        logoSample = [];
        for (let c = s; c <= e && logoSample.length < 120; c++) {
          const prof = getColumnLogoProfile(aln, c);
          logoSample.push({ col: c, totalBits: prof.totalBits, occupancy: prof.occupancy, letters: prof.letters });
        }
      }
      return {
        sequenceCount: seqs.length,
        sequenceType: aln.sequenceType,
        alignmentLength: stats.alignmentLength,
        identicalColumns: stats.identicalColumns,
        variableColumns: stats.variableColumns,
        identityPercentage: stats.identityPercentage,
        consensus: stats.consensus.slice(0, 2e3),
        iupacConsensus: stats.iupacConsensus.slice(0, 2e3),
        pairwiseMatrix: matrix,
        logoSample
      };
    }
    case "seq_parse_hmmer_and_gff3": {
      const maxE = typeof args.maxEValue === "number" ? args.maxEValue : 1e-5;
      const hmmerHits = typeof args.hmmerDomtblout === "string" && args.hmmerDomtblout.trim() ? parseHMMERDomtblout(args.hmmerDomtblout, "hmmsearch", {}, maxE) : void 0;
      const gff3 = typeof args.gff3Content === "string" && args.gff3Content.trim() ? parseGFF3(args.gff3Content, "mcp_input.gff3") : void 0;
      return {
        hmmer: hmmerHits ? {
          totalHits: hmmerHits.length,
          hits: hmmerHits.slice(0, 200)
        } : void 0,
        gff3: gff3 ? {
          totalGenesParsed: gff3.totalGenesParsed,
          sampleGenes: gff3.records.slice(0, 50)
        } : void 0
      };
    }
    case "seq_build_tree": {
      const fasta = String(args.fasta ?? "");
      const seqs = parseFasta(fasta);
      if (seqs.length < 3) throw new Error("At least 3 aligned sequences are required for tree inference.");
      const aln = createAlignmentResult({ name: "MCP_Tree_Input", engine: "mafftAuto", sequences: seqs });
      const method = typeof args.method === "string" ? args.method : "bionj";
      const model = typeof args.distanceModel === "string" ? args.distanceModel : aln.sequenceType === "protein" ? "poisson" : "kimura2P";
      const bs = Math.max(0, Math.min(500, typeof args.bootstrapReplicates === "number" ? args.bootstrapReplicates : 100));
      const seed = typeof args.seed === "number" ? args.seed : 42;
      const root = method === "maximumParsimony" ? buildMaximumParsimonyTree(aln, bs, seed) : buildDistanceTree(aln, method, model, bs, seed);
      return {
        method,
        distanceModel: method === "maximumParsimony" ? "parsimony" : model,
        bootstrapReplicates: bs,
        taxaCount: leafCount(root),
        newick: serializeNewick(root)
      };
    }
    case "seq_export_provenance": {
      const workspaceName = String(args.workspaceName ?? "Workspace");
      const sequenceCount = typeof args.sequenceCount === "number" ? args.sequenceCount : 0;
      const events = Array.isArray(args.events) ? args.events : [];
      return generateMethodsProvenance({ workspaceName, sequenceCount, events }, MCP_SERVER_INFO.version);
    }
    default:
      throw new Error(`Unknown MCP tool: ${name}`);
  }
}
function handleMcpRequest(req) {
  const id = req.id ?? null;
  if (req.method === "notifications/initialized") {
    return null;
  }
  if (req.method === "ping") {
    return { jsonrpc: "2.0", id, result: {} };
  }
  if (req.method === "initialize") {
    return {
      jsonrpc: "2.0",
      id,
      result: {
        protocolVersion: MCP_PROTOCOL_VERSION,
        capabilities: { tools: {} },
        serverInfo: MCP_SERVER_INFO
      }
    };
  }
  if (req.method === "tools/list") {
    return {
      jsonrpc: "2.0",
      id,
      result: { tools: MCP_TOOLS }
    };
  }
  if (req.method === "tools/call") {
    const params = req.params ?? {};
    const toolName = String(params.name ?? "");
    const toolArgs = params.arguments && typeof params.arguments === "object" ? params.arguments : {};
    try {
      const data = executeTool(toolName, toolArgs);
      return { jsonrpc: "2.0", id, result: toolSuccess(data) };
    } catch (err) {
      return {
        jsonrpc: "2.0",
        id,
        result: {
          isError: true,
          content: [{ type: "text", text: `Error executing ${toolName}: ${err.message}` }]
        }
      };
    }
  }
  return {
    jsonrpc: "2.0",
    id,
    error: { code: -32601, message: `Method not found: ${req.method}` }
  };
}

// src/cli.ts
var rl = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity
});
rl.on("line", (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  try {
    const req = JSON.parse(trimmed);
    const resp = handleMcpRequest(req);
    if (resp) {
      process.stdout.write(`${JSON.stringify(resp)}
`);
    }
  } catch (err) {
    process.stdout.write(
      `${JSON.stringify({
        jsonrpc: "2.0",
        id: null,
        error: { code: -32700, message: `Parse error: ${err.message}` }
      })}
`
    );
  }
});
