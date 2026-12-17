export type SequenceType = "dna" | "rna" | "protein";

export interface SequenceFeature {
  id: string;
  type: string;
  label: string;
  start: number; // 1-based inclusive
  end: number;   // 1-based inclusive
  strand: 1 | -1;
}

export interface SequenceRecord {
  id: string;
  name: string;
  description: string;
  rawSequence: string;
  type: SequenceType;
  features: SequenceFeature[];
}

export type AlignmentEngine =
  | "mafftAuto"
  | "mafftLinsi"
  | "mafftGinsi"
  | "mafftEinsi"
  | "mafftFftns2"
  | "muscle5"
  | "muscle5Super5"
  | "clustalOmega"
  | "builtInProgressive"
  | "kalign"
  | "unaligned";

export const RUNNABLE_ALIGNMENT_ENGINES: AlignmentEngine[] = [
  "mafftAuto",
  "mafftLinsi",
  "mafftGinsi",
  "mafftEinsi",
  "mafftFftns2",
  "muscle5",
  "muscle5Super5",
  "clustalOmega",
  "builtInProgressive",
  "kalign"
];

export type TreeMethod =
  | "nj"
  | "bionj"
  | "upgma"
  | "wpgma"
  | "maximumParsimony"
  | "fastTree"
  | "iqtree"
  | "raxmlNG";

export const ALL_TREE_METHODS: TreeMethod[] = [
  "nj",
  "bionj",
  "upgma",
  "wpgma",
  "maximumParsimony",
  "fastTree",
  "iqtree",
  "raxmlNG"
];

export type DistanceModel =
  | "pDistance"
  | "jukesCantor"
  | "kimura2P"
  | "tamuraNei"
  | "poisson"
  | "kimuraProtein";

export const ALL_DISTANCE_MODELS: DistanceModel[] = [
  "pDistance",
  "jukesCantor",
  "kimura2P",
  "tamuraNei",
  "poisson",
  "kimuraProtein"
];

export type FastTreeModel = "auto" | "gtrCat" | "jcCat" | "jttCat" | "lgCat" | "wagCat";

export type ConsensusDisplayStyle =
  | "classicIUPAC"
  | "seqLogoBits"
  | "seqLogoFrequency"
  | "seqLogoAndClassic"
  | "hidden";

export type AlignmentColorScheme =
  | "macVectorClassic"
  | "diffConsensus"
  | "diffReference"
  | "bioChemistry"
  | "monochrome";

export interface LogoLetter {
  symbol: string;
  frequency: number; // 0..1 relative to N
  bits: number;
}

export interface ColumnLogoProfile {
  totalBits: number;
  maxBits: number;
  occupancy: number;
  letters: LogoLetter[]; // sorted ascending by bits (tallest on top)
}

export interface AlignmentStatistics {
  alignmentLength: number;
  consensus: string;
  iupacConsensus: string;
  isColumnConserved: boolean[];
  conservationScores: number[];
  clustalSymbols: string;
  identicalColumns: number;
  variableColumns: number;
  identityPercentage: number;
  logoColumns: ColumnLogoProfile[];
}

export interface AlignmentResult {
  id: string;
  name: string;
  engine: AlignmentEngine;
  createdAt: string;
  sequenceType: SequenceType;
  sequences: SequenceRecord[];
  commandLine: string;
  stderrLog: string;
  statistics: AlignmentStatistics;
}

export interface PhyloNode {
  id: string;
  name: string;
  branchLength?: number;
  support?: number;
  children: PhyloNode[];
}

export interface TreeResult {
  id: string;
  name: string;
  method: TreeMethod;
  createdAt: string;
  sourceAlignmentId?: string;
  root: PhyloNode;
  originalRoot: PhyloNode;
  newick: string;
  commandLine: string;
  stderrLog: string;
}

export interface ToolPaths {
  mafftPath: string;
  musclePath: string;
  clustaloPath: string;
  kalignPath: string;
  fastTreePath: string;
  iqtreePath: string;
  raxmlNGPath: string;
  /** 0 = auto half of available CPU cores; >= 1 = explicit threads */
  threadCount: number;
}

export interface ToolStatus {
  name: string;
  path: string;
  isAvailable: boolean;
  versionText: string;
  isBundled: boolean;
  isMuscleV5?: boolean;
}

export function uid(prefix = "id"): string {
  return `${prefix}_${Math.random().toString(36).slice(2, 10)}${Date.now().toString(36).slice(-4)}`;
}

export function isNucleic(t: SequenceType): boolean {
  return t === "dna" || t === "rna";
}

export function ungapped(seq: string): string {
  return seq.replace(/-/g, "");
}

export function inferSequenceType(raw: string): SequenceType {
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

export function requiredToolForAlignment(engine: AlignmentEngine): string | null {
  switch (engine) {
    case "mafftAuto":
    case "mafftLinsi":
    case "mafftGinsi":
    case "mafftEinsi":
    case "mafftFftns2":
      return "MAFFT";
    case "muscle5":
    case "muscle5Super5":
      return "MUSCLE";
    case "clustalOmega":
      return "Clustal Omega";
    case "kalign":
      return "Kalign";
    default:
      return null;
  }
}

export function requiredToolForTree(method: TreeMethod): string | null {
  switch (method) {
    case "fastTree":
      return "FastTree";
    case "iqtree":
      return "IQ-TREE";
    case "raxmlNG":
      return "RAxML-NG";
    default:
      return null;
  }
}

export function isBuiltInTreeMethod(method: TreeMethod): boolean {
  return requiredToolForTree(method) === null;
}

export function usesDistanceModel(method: TreeMethod): boolean {
  return method === "nj" || method === "bionj" || method === "upgma" || method === "wpgma";
}

export function defaultHalfThreads(cpuCount: number): number {
  return Math.max(1, Math.floor(Math.max(1, cpuCount) / 2));
}

export function availableThreadChoices(cpuCount: number): number[] {
  const maxCores = Math.max(1, cpuCount);
  const half = defaultHalfThreads(maxCores);
  const presets = [1, 2, 4, 6, 8, 12, 16, half, maxCores].filter((v) => v >= 1 && v <= maxCores);
  return [0, ...Array.from(new Set(presets)).sort((a, b) => a - b)];
}
