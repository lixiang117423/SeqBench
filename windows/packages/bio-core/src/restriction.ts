import { SequenceFeature, uid } from "./models";

export type OverhangType = "5' Overhang" | "3' Overhang" | "Blunt";
export type DNATopology = "Linear" | "Circular";

export interface RestrictionEnzyme {
  name: string;
  recognitionSite: string;
  topCutOffset: number;
  bottomCutOffset: number;
  isPalindromic: boolean;
  isTypeIIS: boolean;
  overhangType: OverhangType;
}

export interface RestrictionHit {
  id: string;
  enzymeName: string;
  recognitionSite: string;
  start: number;
  end: number;
  cutPosition: number;
  bottomCutPosition: number;
  strand: number;
  overhangType: OverhangType;
}

export interface EnzymeCutSummary {
  enzyme: RestrictionEnzyme;
  hits: RestrictionHit[];
  cutCount: number;
}

export interface DigestFragment {
  id: string;
  index: number;
  start: number;
  end: number;
  length: number;
  wrapsOrigin: boolean;
  leftEnzyme: string;
  rightEnzyme: string;
  gcPercent: number;
}

export interface DNAStandardLadder {
  name: string;
  bands: Array<{ bp: number; isBright: boolean }>;
}

export const DNA_STANDARD_LADDERS: DNAStandardLadder[] = [
  {
    name: "1 kb Plus",
    bands: [
      { bp: 10000, isBright: false }, { bp: 8000, isBright: false }, { bp: 6000, isBright: false },
      { bp: 5000, isBright: false }, { bp: 4000, isBright: false }, { bp: 3000, isBright: true },
      { bp: 2000, isBright: false }, { bp: 1500, isBright: false }, { bp: 1200, isBright: false },
      { bp: 1000, isBright: true }, { bp: 900, isBright: false }, { bp: 800, isBright: false },
      { bp: 700, isBright: false }, { bp: 600, isBright: false }, { bp: 500, isBright: true },
      { bp: 400, isBright: false }, { bp: 300, isBright: false }, { bp: 200, isBright: false },
      { bp: 100, isBright: false }
    ]
  },
  {
    name: "100 bp",
    bands: [
      { bp: 1500, isBright: false }, { bp: 1200, isBright: false }, { bp: 1000, isBright: true },
      { bp: 900, isBright: false }, { bp: 800, isBright: false }, { bp: 700, isBright: false },
      { bp: 600, isBright: false }, { bp: 500, isBright: true }, { bp: 400, isBright: false },
      { bp: 300, isBright: false }, { bp: 200, isBright: false }, { bp: 100, isBright: false }
    ]
  },
  {
    name: "λ-HindIII",
    bands: [
      { bp: 23130, isBright: true }, { bp: 9416, isBright: false }, { bp: 6557, isBright: false },
      { bp: 4361, isBright: false }, { bp: 2322, isBright: false }, { bp: 2027, isBright: false },
      { bp: 564, isBright: false }, { bp: 125, isBright: false }
    ]
  }
];

const IUPAC_MASK: Record<string, number> = {
  A: 1, C: 2, G: 4, T: 8, U: 8,
  R: 1 | 4, Y: 2 | 8, S: 2 | 4, W: 1 | 8,
  K: 4 | 8, M: 1 | 2,
  B: 2 | 4 | 8, D: 1 | 4 | 8, H: 1 | 2 | 8, V: 1 | 2 | 4,
  N: 1 | 2 | 4 | 8
};

const IUPAC_RC: Record<string, string> = {
  A: "T", T: "A", U: "A", C: "G", G: "C",
  R: "Y", Y: "R", S: "S", W: "W", K: "M", M: "K",
  B: "V", V: "B", D: "H", H: "D", N: "N"
};

export function iupacReverseComplement(seq: string): string {
  const upper = seq.toUpperCase();
  let out = "";
  for (let i = upper.length - 1; i >= 0; i--) {
    out += IUPAC_RC[upper[i]] ?? upper[i];
  }
  return out;
}

function makeEnzyme(name: string, site: string, topCut: number, bottomCut: number): RestrictionEnzyme {
  const upper = site.toUpperCase();
  const isPalindromic = upper === iupacReverseComplement(upper);
  const isTypeIIS = topCut > upper.length || bottomCut > upper.length || topCut < 0 || bottomCut < 0;
  let overhangType: OverhangType;
  if (topCut === bottomCut) overhangType = "Blunt";
  else if (topCut < bottomCut) overhangType = "5' Overhang";
  else overhangType = "3' Overhang";
  return { name, recognitionSite: upper, topCutOffset: topCut, bottomCutOffset: bottomCut, isPalindromic, isTypeIIS, overhangType };
}

function formattedSite(enzyme: RestrictionEnzyme): string {
  const len = enzyme.recognitionSite.length;
  if (!enzyme.isTypeIIS && enzyme.topCutOffset >= 0 && enzyme.topCutOffset <= len) {
    return enzyme.recognitionSite.slice(0, enzyme.topCutOffset) + "^" + enzyme.recognitionSite.slice(enzyme.topCutOffset);
  }
  if (enzyme.topCutOffset >= len) {
    return `${enzyme.recognitionSite}(${enzyme.topCutOffset - len}/${enzyme.bottomCutOffset - len})`;
  }
  return `${enzyme.recognitionSite}(${enzyme.topCutOffset}/${enzyme.bottomCutOffset})`;
}

const ENZYME_SPECS: Array<[string, string, number, number]> = [
  ["AatII", "GACGTC", 5, 1], ["Acc65I", "GGTACC", 1, 5], ["AccI", "GTMKAC", 2, 4],
  ["AclI", "AACGTT", 2, 4], ["AfeI", "AGCGCT", 3, 3], ["AflII", "CTTAAG", 1, 5],
  ["AflIII", "ACRYGT", 1, 5], ["AgeI", "ACCGGT", 1, 5], ["AhdI", "GACNNNNNGTC", 6, 5],
  ["AleI", "CACNNNNGTG", 5, 5], ["AlwNI", "CAGNNNCTG", 6, 3], ["ApaI", "GGGCCC", 5, 1],
  ["ApaLI", "GTGCAC", 1, 5], ["ApoI", "RAATTY", 1, 5], ["AseI", "ATTAAT", 2, 4],
  ["AvaI", "CYCGRG", 1, 5], ["AvaII", "GGWCC", 1, 4], ["AvrII", "CCTAGG", 1, 5],
  ["BaeGI", "GKGCMC", 5, 1], ["BamHI", "GGATCC", 1, 5], ["BanI", "GGYRCC", 1, 5],
  ["BanII", "GRGCYC", 5, 1], ["BclI", "TGATCA", 1, 5], ["BglI", "GCCNNNNNGGC", 7, 4],
  ["BglII", "AGATCT", 1, 5], ["BlpI", "GCTNAGC", 2, 5], ["BmtI", "GCTAGC", 5, 1],
  ["BsaAI", "YACGTR", 3, 3], ["BsaBI", "GATNNNNATC", 5, 5], ["BsaHI", "GRCGYC", 2, 4],
  ["BsaWI", "WCCGGW", 1, 5], ["BseYI", "CCCAGC", 1, 5], ["BsiEI", "CGRYCG", 4, 2],
  ["BsiHKAI", "GWGCWC", 5, 1], ["BsiWI", "CGTACG", 1, 5], ["BsmI", "GAATGC", 7, 5],
  ["BsoBI", "CYCGRG", 1, 5], ["Bsp1286I", "GDGCHC", 5, 1], ["BspDI", "ATCGAT", 2, 4],
  ["BspEI", "TCCGGA", 1, 5], ["BspHI", "TCATGA", 1, 5], ["BsrBI", "CCGCTC", 3, 3],
  ["BsrFI", "RCCGGY", 1, 5], ["BsrGI", "TGTACA", 1, 5], ["BssHII", "GCGCGC", 1, 5],
  ["BssSI", "CACGAG", 1, 5], ["BstAPI", "GCANNNNNTGC", 7, 4], ["BstBI", "TTCGAA", 2, 4],
  ["BstEII", "GGTNACC", 1, 6], ["BstNI", "CCWGG", 2, 3], ["BstXI", "CCANNNNNNTGG", 8, 4],
  ["BstYI", "RGATCY", 1, 5], ["BstZ17I", "GTATAC", 3, 3], ["Bsu36I", "CCTNAGG", 2, 5],
  ["BtgI", "CCRYGG", 1, 5], ["ClaI", "ATCGAT", 2, 4], ["DraI", "TTTAAA", 3, 3],
  ["DraIII", "CACNNNGTG", 6, 3], ["DrdI", "GACNNNNNNGTC", 7, 5], ["EaeI", "YGGCCR", 1, 5],
  ["EagI", "CGGCCG", 1, 5], ["Eco53kI", "GAGCTC", 3, 3], ["EcoNI", "CCTNNNNNAGG", 5, 6],
  ["EcoO109I", "RGGNCCY", 2, 5], ["EcoRI", "GAATTC", 1, 5], ["EcoRV", "GATATC", 3, 3],
  ["FspI", "TGCGCA", 3, 3], ["HaeII", "RGCGCY", 5, 1], ["HincII", "GTYRAC", 3, 3],
  ["HindIII", "AAGCTT", 1, 5], ["HpaI", "GTTAAC", 3, 3], ["KasI", "GGCGCC", 1, 5],
  ["KpnI", "GGTACC", 5, 1], ["MfeI", "CAATTG", 1, 5], ["MluI", "ACGCGT", 1, 5],
  ["MscI", "TGGCCA", 3, 3], ["MslI", "CAYNNNNRTG", 5, 5], ["NaeI", "GCCGGC", 3, 3],
  ["NarI", "GGCGCC", 2, 4], ["NcoI", "CCATGG", 1, 5], ["NdeI", "CATATG", 2, 4],
  ["NgoMIV", "GCCGGC", 1, 5], ["NheI", "GCTAGC", 1, 5], ["NruI", "TCGCGA", 3, 3],
  ["NsiI", "ATGCAT", 5, 1], ["NspI", "RCATGY", 5, 1], ["PaeR7I", "CTCGAG", 1, 5],
  ["PciI", "ACATGT", 1, 5], ["PflFI", "GACNNNGTC", 4, 5], ["PflMI", "CCANNNNNTGG", 7, 4],
  ["PluTI", "GGCGCC", 5, 1], ["PmlI", "CACGTG", 3, 3], ["PpuMI", "RGGWCCY", 2, 5],
  ["PshAI", "GACNNNNGTC", 5, 5], ["PsiI", "TTATAA", 3, 3], ["PspOMI", "GGGCCC", 1, 5],
  ["PspXI", "VCTCGAGB", 2, 6], ["PstI", "CTGCAG", 5, 1], ["PvuI", "CGATCG", 4, 2],
  ["PvuII", "CAGCTG", 3, 3], ["RsrII", "CGGWCCG", 2, 5], ["SacI", "GAGCTC", 5, 1],
  ["SacII", "CCGCGG", 4, 2], ["SalI", "GTCGAC", 1, 5], ["ScaI", "AGTACT", 3, 3],
  ["SexAI", "ACCWGGT", 1, 6], ["SfcI", "CTRYAG", 1, 5], ["SfiI", "GGCCNNNNNGGCC", 8, 5],
  ["SfoI", "GGCGCC", 3, 3], ["SgrAI", "CRCCGGYG", 2, 6], ["SmaI", "CCCGGG", 3, 3],
  ["SmlI", "CTYRAG", 1, 5], ["SnaBI", "TACGTA", 3, 3], ["SpeI", "ACTAGT", 1, 5],
  ["SphI", "GCATGC", 5, 1], ["SspI", "AATATT", 3, 3], ["StuI", "AGGCCT", 3, 3],
  ["StyI", "CCWWGG", 1, 5], ["TliI", "CTCGAG", 1, 5], ["XbaI", "TCTAGA", 1, 5],
  ["XcmI", "CCANNNNNNNNNTGG", 8, 7], ["XhoI", "CTCGAG", 1, 5], ["XmaI", "CCCGGG", 1, 5],
  ["XmnI", "GAANNNNTTC", 5, 5], ["ZraI", "GACGTC", 3, 3],
  ["AscI", "GGCGCGCC", 2, 6], ["AsiSI", "GCGATCGC", 5, 3], ["FseI", "GGCCGGCC", 6, 2],
  ["MauBI", "CGCGCGCG", 2, 6], ["NotI", "GCGGCCGC", 2, 6], ["PacI", "TTAATTAA", 5, 3],
  ["PmeI", "GTTTAAAC", 4, 4], ["SbfI", "CCTGCAGG", 6, 2], ["SrfI", "GCCCGGGC", 4, 4],
  ["SwaI", "ATTTAAAT", 4, 4],
  ["BbsI", "GAAGAC", 8, 12], ["BsaI", "GGTCTC", 7, 11], ["BseRI", "GAGGAG", 16, 14],
  ["BsgI", "GTGCAG", 22, 20], ["BsmBI", "CGTCTC", 7, 11], ["BspMI", "ACCTGC", 10, 14],
  ["BtgZI", "GCGATG", 16, 20], ["EarI", "CTCTTC", 7, 10], ["Esp3I", "CGTCTC", 7, 11],
  ["FokI", "GGATG", 14, 18], ["HgaI", "GACGC", 10, 15], ["MlyI", "GAGTC", 10, 10],
  ["PaqCI", "CACCTGC", 11, 15], ["PleI", "GAGTC", 9, 10], ["SapI", "GCTCTTC", 8, 11],
  ["AciI", "CCGC", 1, 3], ["AluI", "AGCT", 2, 2], ["BfaI", "CTAG", 1, 3],
  ["BslI", "CCNNNNNNNGG", 7, 4], ["BsrI", "ACTGG", 6, 4], ["BstUI", "CGCG", 2, 2],
  ["CviAII", "CATG", 1, 3], ["CviQI", "GTAC", 1, 3], ["DdeI", "CTNAG", 1, 4],
  ["DpnI", "GATC", 2, 2], ["DpnII", "GATC", 0, 4], ["FatI", "CATG", 0, 4],
  ["Fnu4HI", "GCNGC", 2, 3], ["HaeIII", "GGCC", 2, 2], ["HhaI", "GCGC", 3, 1],
  ["HinP1I", "GCGC", 1, 3], ["HinfI", "GANTC", 1, 4], ["HpaII", "CCGG", 1, 3],
  ["Hpy188I", "TCNGA", 3, 2], ["HpyCH4IV", "ACGT", 1, 3], ["HpyCH4V", "TGCA", 2, 2],
  ["MboI", "GATC", 0, 4], ["MboII", "GAAGA", 13, 12], ["MluCI", "AATT", 0, 4],
  ["MnlI", "CCTC", 11, 10], ["MseI", "TTAA", 1, 3], ["MspI", "CCGG", 1, 3],
  ["NciI", "CCSGG", 2, 3], ["NlaIII", "CATG", 4, 0], ["RsaI", "GTAC", 2, 2],
  ["Sau3AI", "GATC", 0, 4], ["Sau96I", "GGNCC", 1, 4], ["ScrFI", "CCNGG", 2, 3],
  ["SfaNI", "GCATC", 10, 14], ["TaqI", "TCGA", 1, 3], ["Tsp45I", "GTSAC", 0, 5]
];

export const standardEnzymes: RestrictionEnzyme[] = ENZYME_SPECS
  .map(([name, site, top, bottom]) => makeEnzyme(name, site, top, bottom))
  .sort((a, b) => a.name.localeCompare(b.name, "en"));

function extractBaseMasks(sequence: string): { masks: number[]; bases: string } {
  const upper = sequence.toUpperCase();
  const masks: number[] = [];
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

function patternMasks(site: string): number[] {
  const masks: number[] = [];
  for (const ch of site.toUpperCase()) masks.push(IUPAC_MASK[ch] ?? 0);
  return masks;
}

function wrapCoordinate(pos1Based: number, length: number): number {
  if (length <= 0) return 1;
  const mod = (((pos1Based - 1) % length) + length) % length;
  return mod + 1;
}

export function findAllCuts(sequence: string, topology: DNATopology, enzymes: RestrictionEnzyme[] = standardEnzymes): EnzymeCutSummary[] {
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

  const summaries: EnzymeCutSummary[] = [];
  for (const enzyme of enzymes) {
    const hits: RestrictionHit[] = [];
    const siteLen = enzyme.recognitionSite.length;
    if (siteLen <= 0 || siteLen > seqLen) {
      summaries.push({ enzyme, hits, cutCount: 0 });
      continue;
    }

    const fwdPattern = patternMasks(enzyme.recognitionSite);
    const maxStart = topology === "Circular" ? seqLen - 1 : seqLen - siteLen;

    const scan = (pattern: number[], strand: number, topRaw: (s: number) => number, botRaw: (s: number) => number) => {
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

function gcPercentForRange(bases: string, start1: number, end1: number, wraps: boolean): number {
  const seqLen = bases.length;
  let gc = 0;
  let total = 0;
  const count = (i: number) => {
    const b = bases[i];
    if (b === "G" || b === "C") { gc += 1; total += 1; }
    else if (b === "A" || b === "T") { total += 1; }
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
  return total > 0 ? (gc * 100.0) / total : 0.0;
}

export function simulateDigest(sequence: string, selectedEnzymes: RestrictionEnzyme[], topology: DNATopology): DigestFragment[] {
  const { bases } = extractBaseMasks(sequence);
  const seqLen = bases.length;
  if (seqLen === 0) return [];

  const wholeFragment = (index: number): DigestFragment => ({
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
  const cutMap = new Map<number, string[]>();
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

  const fragments: DigestFragment[] = [];
  const label = (c: number) => (cutMap.get(c) ?? []).join("/");

  if (topology === "Linear") {
    let prevCut = 0;
    let prevLabel = "5' End";
    for (const cut of sortedCuts) {
      const fragStart = prevCut + 1;
      const fragEnd = cut;
      const fragLen = fragEnd - fragStart + 1;
      if (fragLen > 0) {
        fragments.push({
          id: uid("frag"), index: fragments.length + 1, start: fragStart, end: fragEnd, length: fragLen,
          wrapsOrigin: false, leftEnzyme: prevLabel, rightEnzyme: label(cut),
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
        id: uid("frag"), index: fragments.length + 1, start: fragStart, end: fragEnd, length: fragEnd - fragStart + 1,
        wrapsOrigin: false, leftEnzyme: prevLabel, rightEnzyme: "3' End",
        gcPercent: gcPercentForRange(bases, fragStart, fragEnd, false)
      });
    }
  } else {
    if (sortedCuts.length === 1) {
      const c = sortedCuts[0];
      const start1 = (c % seqLen) + 1;
      const end1 = c;
      fragments.push({
        id: uid("frag"), index: 1, start: start1, end: end1, length: seqLen,
        wrapsOrigin: c < seqLen, leftEnzyme: label(c), rightEnzyme: label(c),
        gcPercent: gcPercentForRange(bases, start1, end1, c < seqLen)
      });
    } else {
      for (let i = 0; i < sortedCuts.length - 1; i++) {
        const c1 = sortedCuts[i];
        const c2 = sortedCuts[i + 1];
        const fragStart = c1 + 1;
        const fragEnd = c2;
        fragments.push({
          id: uid("frag"), index: fragments.length + 1, start: fragStart, end: fragEnd, length: fragEnd - fragStart + 1,
          wrapsOrigin: false, leftEnzyme: label(c1), rightEnzyme: label(c2),
          gcPercent: gcPercentForRange(bases, fragStart, fragEnd, false)
        });
      }
      const lastCut = sortedCuts[sortedCuts.length - 1];
      const firstCut = sortedCuts[0];
      const fragStart = (lastCut % seqLen) + 1;
      const fragEnd = firstCut;
      const fragLen = seqLen - lastCut + firstCut;
      const wraps = lastCut < seqLen;
      fragments.push({
        id: uid("frag"), index: fragments.length + 1, start: fragStart, end: fragEnd, length: fragLen,
        wrapsOrigin: wraps, leftEnzyme: label(lastCut), rightEnzyme: label(firstCut),
        gcPercent: gcPercentForRange(bases, fragStart, fragEnd, wraps)
      });
    }
  }

  const sortedFrags = fragments.slice().sort((a, b) => b.length - a.length);
  return sortedFrags.map((f, idx) => ({ ...f, index: idx + 1 }));
}

export function normalizedGelMigration(bp: number, agarosePercent: number): number {
  const clampedBP = Math.max(25.0, Math.min(50000.0, bp));
  const logBP = Math.log10(clampedBP);
  let minLog: number;
  let maxLog: number;
  if (agarosePercent < 0.9) { minLog = 2.15; maxLog = 4.55; }
  else if (agarosePercent < 1.25) { minLog = 1.95; maxLog = 4.25; }
  else if (agarosePercent < 1.75) { minLog = 1.8; maxLog = 3.95; }
  else { minLog = 1.65; maxLog = 3.65; }
  const t = Math.max(0.0, Math.min(1.0, (maxLog - logBP) / (maxLog - minLog)));
  const curved = Math.pow(t, 0.92);
  return 0.06 + curved * 0.88;
}

export function restrictionSitesToTSV(summaries: EnzymeCutSummary[], sequenceName: string): string {
  const header = "Sequence\tEnzyme\tRecognition_Site\tOverhang\tCut_Count\tCut_Positions_1based";
  const rows = summaries.filter((s) => s.cutCount > 0).map((s) => [
    sequenceName.replace(/\t/g, " "),
    s.enzyme.name,
    formattedSite(s.enzyme),
    s.enzyme.overhangType,
    s.cutCount.toFixed(0),
    s.hits.map((h) => h.cutPosition.toFixed(0)).join(",")
  ].join("\t"));
  return [header, ...rows].join("\n") + "\n";
}

export function digestFragmentsToTSV(fragments: DigestFragment[], sequenceName: string): string {
  const header = "Sequence\tFragment\tLength_bp\tStart_1based\tEnd_1based\tWraps_Origin\tLeft_End\tRight_End\tGC_Percent";
  const rows = fragments.map((f) => [
    sequenceName.replace(/\t/g, " "),
    f.index.toFixed(0),
    f.length.toFixed(0),
    f.start.toFixed(0),
    f.end.toFixed(0),
    f.wrapsOrigin ? "Yes" : "No",
    f.leftEnzyme,
    f.rightEnzyme,
    f.gcPercent.toFixed(2)
  ].join("\t"));
  return [header, ...rows].join("\n") + "\n";
}

export function renderVirtualGelSVG(
  fragments: DigestFragment[],
  ladderName = "1 kb Plus",
  agarosePercent = 1.0,
  width = 560
): string {
  const ladder = DNA_STANDARD_LADDERS.find((l) => l.name === ladderName) ?? DNA_STANDARD_LADDERS[0];
  const plotTop = 40.0;
  const plotH = 300.0;
  const laneW = (width - 90) / 2;
  const laneX = { ladder: 40, sample: 70 + laneW };

  const band = (x: number, mig: number, bp: number, bright: boolean): string => {
    const y = plotTop + mig * plotH;
    const stroke = bright ? "#111827" : "#6B7280";
    const sw = bright ? 4.0 : 2.5;
    return `<line x1="${(x - 28).toFixed(1)}" y1="${y.toFixed(1)}" x2="${(x + 28).toFixed(1)}" y2="${y.toFixed(1)}" stroke="${stroke}" stroke-width="${sw}" stroke-linecap="round"/><text x="${(x + 34).toFixed(1)}" y="${(y + 3).toFixed(1)}" font-size="9" fill="#4B5563">${bp}</text>`;
  };

  const parts: string[] = [];
  for (const b of ladder.bands) parts.push(band(laneX.ladder, normalizedGelMigration(b.bp, agarosePercent), b.bp, b.isBright));
  for (const f of fragments) parts.push(band(laneX.sample, normalizedGelMigration(f.length, agarosePercent), f.length, f.length >= 1000));

  const totalH = plotTop + plotH + 44;
  const well = (x: number) => `<rect x="${(x - 26).toFixed(1)}" y="${(plotTop - 10).toFixed(1)}" width="52" height="8" rx="2" fill="#9CA3AF"/>`;

  return [
    `<?xml version="1.0" encoding="UTF-8"?>`,
    `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${totalH.toFixed(0)}" viewBox="0 0 ${width} ${totalH.toFixed(0)}">`,
    `<rect width="100%" height="100%" fill="#FFFFFF"/>`,
    `<style>text { font-family: Arial, sans-serif; }</style>`,
    `<text x="20" y="22" font-size="13" font-weight="bold" fill="#111827">Virtual Agarose Gel (${agarosePercent.toFixed(1)}%)</text>`,
    `<rect x="${laneX.ladder - 34}" y="${plotTop - 14}" width="68" height="${plotH + 22}" rx="4" fill="#E5E7EB" fill-opacity="0.45"/>`,
    `<rect x="${laneX.sample - 34}" y="${plotTop - 14}" width="68" height="${plotH + 22}" rx="4" fill="#E5E7EB" fill-opacity="0.45"/>`,
    well(laneX.ladder),
    well(laneX.sample),
    `<text x="${laneX.ladder}" y="${plotTop + plotH + 26}" font-size="11" font-weight="bold" text-anchor="middle" fill="#111827">${ladder.name}</text>`,
    `<text x="${laneX.sample}" y="${plotTop + plotH + 26}" font-size="11" font-weight="bold" text-anchor="middle" fill="#111827">Digest (${fragments.length} bands)</text>`,
    ...parts,
    `</svg>`
  ].join("\n") + "\n";
}
