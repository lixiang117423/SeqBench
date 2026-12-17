import { AlignmentResult, SequenceRecord, isNucleic, uid } from "./models";
import { computeAlignmentStatistics } from "./alignment";

export type GeneticCodeId = 1 | 2 | 5 | 11;

export interface GeneticCodeInfo {
  id: GeneticCodeId;
  nameZh: string;
  nameEn: string;
}

export const GENETIC_CODES: GeneticCodeInfo[] = [
  { id: 1, nameZh: "标准密码子表 (NCBI 表 1)", nameEn: "Standard (NCBI Table 1)" },
  { id: 2, nameZh: "脊椎动物线粒体 (表 2)", nameEn: "Vertebrate Mitochondrial (Table 2)" },
  { id: 5, nameZh: "无脊椎动物线粒体 (表 5)", nameEn: "Invertebrate Mitochondrial (Table 5)" },
  { id: 11, nameZh: "细菌 / 植物质体 (表 11)", nameEn: "Bacterial / Plant Plastid (Table 11)" }
];

const STANDARD_CODON_MAP: Record<string, string> = {
  TTT: "F", TTC: "F", TTA: "L", TTG: "L",
  TCT: "S", TCC: "S", TCA: "S", TCG: "S",
  TAT: "Y", TAC: "Y", TAA: "*", TAG: "*",
  TGT: "C", TGC: "C", TGA: "*", TGG: "W",
  CTT: "L", CTC: "L", CTA: "L", CTG: "L",
  CCT: "P", CCC: "P", CCA: "P", CCG: "P",
  CAT: "H", CAC: "H", CAA: "Q", CAG: "Q",
  CGT: "R", CGC: "R", CGA: "R", CGG: "R",
  ATT: "I", ATC: "I", ATA: "I", ATG: "M",
  ACT: "T", ACC: "T", ACA: "T", ACG: "T",
  AAT: "N", AAC: "N", AAA: "K", AAG: "K",
  AGT: "S", AGC: "S", AGA: "R", AGG: "R",
  GTT: "V", GTC: "V", GTA: "V", GTG: "V",
  GCT: "A", GCC: "A", GCA: "A", GCG: "A",
  GAT: "D", GAC: "D", GAA: "E", GAG: "E",
  GGT: "G", GGC: "G", GGA: "G", GGG: "G"
};

export function translateCodon(codon: string, table: GeneticCodeId = 1): string {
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

const COMPLEMENT_MAP: Record<string, string> = {
  A: "T", T: "A", U: "A", C: "G", G: "C",
  R: "Y", Y: "R", S: "S", W: "W", K: "M", M: "K",
  B: "V", V: "B", D: "H", H: "D", N: "N", "-": "-"
};

export function reverseComplement(seq: string): string {
  const upper = seq.toUpperCase();
  let out = "";
  for (let i = upper.length - 1; i >= 0; i--) {
    out += COMPLEMENT_MAP[upper[i]] ?? "N";
  }
  return out;
}

export function translateSequence(seq: string, frame: 1 | 2 | 3 = 1, table: GeneticCodeId = 1): string {
  const clean = seq.toUpperCase().replace(/-/g, "");
  const offset = frame - 1;
  let aa = "";
  for (let i = offset; i + 2 < clean.length; i += 3) {
    aa += translateCodon(clean.slice(i, i + 3), table);
  }
  return aa;
}

export interface ORFHit {
  id: string;
  strand: 1 | -1;
  frame: 1 | 2 | 3;
  start: number; // 1-based on forward strand
  end: number;   // 1-based on forward strand
  aaLength: number;
  protein: string;
}

export function findORFs(seq: string, minAALength = 20, table: GeneticCodeId = 1): ORFHit[] {
  const clean = seq.toUpperCase().replace(/-/g, "");
  const len = clean.length;
  const hits: ORFHit[] = [];

  const scan = (src: string, strand: 1 | -1) => {
    for (const frame of [1, 2, 3] as const) {
      const offset = frame - 1;
      let startIdx: number | null = null;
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

const IUPAC_REGEX_MAP: Record<string, string> = {
  A: "A", C: "C", G: "G", T: "[TU]", U: "[TU]",
  R: "[AG]", Y: "[CTU]", S: "[GC]", W: "[ATU]",
  K: "[GTU]", M: "[AC]", B: "[CGTU]", D: "[AGTU]",
  H: "[ACTU]", V: "[ACG]", N: "[ACGTU]"
};

export interface MotifHit {
  start: number; // 1-based
  end: number;   // 1-based
  strand: 1 | -1;
  matched: string;
}

export function searchIUPACMotif(seq: string, motif: string, bothStrands = true): MotifHit[] {
  const cleanSeq = seq.toUpperCase().replace(/-/g, "");
  const cleanMotif = motif.toUpperCase().replace(/[^A-Z]/g, "");
  if (!cleanMotif) return [];

  const toRegex = (pat: string) =>
    new RegExp(
      Array.from(pat)
        .map((c) => IUPAC_REGEX_MAP[c] ?? c)
        .join(""),
      "g"
    );

  const hits: MotifHit[] = [];
  const scanOne = (pat: string, strand: 1 | -1) => {
    const re = toRegex(pat);
    let m: RegExpExecArray | null;
    while ((m = re.exec(cleanSeq)) !== null) {
      hits.push({
        start: m.index + 1,
        end: m.index + m[0].length,
        strand,
        matched: m[0]
      });
      re.lastIndex = m.index + 1;
    }
  };

  scanOne(cleanMotif, 1);
  if (bothStrands) {
    const rc = reverseComplement(cleanMotif);
    if (rc !== cleanMotif) scanOne(rc, -1);
  }
  return hits.sort((a, b) => a.start - b.start);
}

export function translateAlignmentInPlace(
  alignment: AlignmentResult,
  frame: 1 | 2 | 3 = 1,
  table: GeneticCodeId = 1
): AlignmentResult {
  if (!isNucleic(alignment.sequenceType)) return alignment;
  const offset = frame - 1;
  const totalCols = alignment.statistics.alignmentLength;
  const codonCount = Math.max(0, Math.floor((totalCols - offset) / 3));

  const translated: SequenceRecord[] = alignment.sequences.map((rec) => {
    let out = "";
    for (let c = 0; c < codonCount; c++) {
      const i = offset + c * 3;
      const c0 = rec.rawSequence[i] ?? "-";
      const c1 = rec.rawSequence[i + 1] ?? "-";
      const c2 = rec.rawSequence[i + 2] ?? "-";
      if (c0 === "-" && c1 === "-" && c2 === "-") {
        out += "-";
      } else if (c0 === "-" || c1 === "-" || c2 === "-") {
        out += "X";
      } else {
        out += translateCodon(c0 + c1 + c2, table);
      }
    }
    return {
      ...rec,
      rawSequence: out,
      type: "protein"
    };
  });

  return {
    ...alignment,
    sequenceType: "protein",
    sequences: translated,
    statistics: computeAlignmentStatistics(translated, "protein")
  };
}
