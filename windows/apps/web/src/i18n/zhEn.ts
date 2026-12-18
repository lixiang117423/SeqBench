import {
  AlignmentColorScheme,
  AlignmentEngine,
  ConsensusDisplayStyle,
  DistanceModel,
  FastTreeModel,
  TreeMethod
} from "@seqbench/bio-core";

export type AppLanguage = "zh-Hans" | "en";

export function t(lang: AppLanguage, zh: string, en: string): string {
  return lang === "zh-Hans" ? zh : en;
}

export function engineLabel(engine: AlignmentEngine, lang: AppLanguage): string {
  const map: Record<AlignmentEngine, [string, string]> = {
    mafftAuto: ["MAFFT（自动模式）", "MAFFT (Auto)"],
    mafftLinsi: ["MAFFT（L-INS-i 局部高精度）", "MAFFT (L-INS-i Local)"],
    mafftGinsi: ["MAFFT（G-INS-i 全局高精度）", "MAFFT (G-INS-i Global)"],
    mafftEinsi: ["MAFFT（E-INS-i 多域/大缺口）", "MAFFT (E-INS-i Multi-Domain)"],
    mafftFftns2: ["MAFFT（FFT-NS-2 快速渐进）", "MAFFT (FFT-NS-2 Fast)"],
    muscle5: ["MUSCLE 5（PPP 标准）", "MUSCLE 5 (PPP)"],
    muscle5Super5: ["MUSCLE 5（Super5 大规模）", "MUSCLE 5 (Super5)"],
    clustalOmega: ["Clustal Omega（HMM 渐进）", "Clustal Omega"],
    builtInProgressive: ["内置渐进比对（零依赖）", "Built-in Progressive (Offline)"],
    kalign: ["Kalign 4（超快 SIMD）", "Kalign 4 (SIMD)"],
    unaligned: ["未比对（原始序列）", "Unaligned (Raw)"]
  };
  return t(lang, map[engine][0], map[engine][1]);
}

export function treeMethodLabel(method: TreeMethod, lang: AppLanguage): string {
  const map: Record<TreeMethod, [string, string]> = {
    nj: ["邻接法 NJ（内置）", "Neighbor-Joining (Built-in)"],
    bionj: ["方差加权 BioNJ（内置）", "BioNJ (Built-in)"],
    upgma: ["UPGMA 超度量树（内置）", "UPGMA Ultrametric (Built-in)"],
    wpgma: ["WPGMA 加权组平均（内置）", "WPGMA McQuitty (Built-in)"],
    maximumParsimony: ["最大简约法 MP（内置 Fitch+NNI）", "Maximum Parsimony (Built-in)"],
    fastTree: ["FastTree（近似最大似然）", "FastTree (Approx. ML)"],
    iqtree: ["IQ-TREE 2/3（最大似然 + ModelFinder）", "IQ-TREE 2/3 (ML)"],
    raxmlNG: ["RAxML-NG（最大似然）", "RAxML-NG (ML)"]
  };
  return t(lang, map[method][0], map[method][1]);
}

export function distanceModelLabel(model: DistanceModel, lang: AppLanguage): string {
  const map: Record<DistanceModel, [string, string]> = {
    pDistance: ["p-distance（未校正比例）", "p-distance"],
    jukesCantor: ["Jukes-Cantor（JC69，DNA）", "Jukes-Cantor (JC69)"],
    kimura2P: ["Kimura 2-Parameter（K2P，DNA）", "Kimura 2-Parameter (K2P)"],
    tamuraNei: ["Tamura-Nei（TN93，DNA）", "Tamura-Nei (TN93)"],
    poisson: ["Poisson 校正（蛋白）", "Poisson (Protein)"],
    kimuraProtein: ["Kimura 经验校正（蛋白）", "Kimura Empirical (Protein)"]
  };
  return t(lang, map[model][0], map[model][1]);
}

export function fastTreeModelLabel(model: FastTreeModel, lang: AppLanguage): string {
  const map: Record<FastTreeModel, [string, string]> = {
    auto: ["自动（核酸 GTR+CAT / 蛋白 JTT+CAT）", "Auto (GTR+CAT / JTT+CAT)"],
    gtrCat: ["GTR+CAT (DNA/RNA)", "GTR+CAT (DNA/RNA)"],
    jcCat: ["JC+CAT (DNA/RNA)", "JC+CAT (DNA/RNA)"],
    jttCat: ["JTT+CAT (Protein)", "JTT+CAT (Protein)"],
    lgCat: ["LG+CAT (Protein)", "LG+CAT (Protein)"],
    wagCat: ["WAG+CAT (Protein)", "WAG+CAT (Protein)"]
  };
  return t(lang, map[model][0], map[model][1]);
}

export function consensusStyleLabel(style: ConsensusDisplayStyle, lang: AppLanguage): string {
  const map: Record<ConsensusDisplayStyle, [string, string]> = {
    classicIUPAC: ["经典方格 (IUPAC)", "Classic Boxes (IUPAC)"],
    seqLogoBits: ["SeqLogo（信息量 Bits）", "SeqLogo (Information Bits)"],
    seqLogoFrequency: ["SeqLogo（相对频率 %）", "SeqLogo (Frequency %)"],
    seqLogoAndClassic: ["SeqLogo + 经典方格（双轨）", "SeqLogo + Classic (Dual)"],
    hidden: ["隐藏共识轨道", "Hidden"]
  };
  return t(lang, map[style][0], map[style][1]);
}

export function colorSchemeLabel(scheme: AlignmentColorScheme, lang: AppLanguage): string {
  const map: Record<AlignmentColorScheme, [string, string]> = {
    macVectorClassic: ["MacVector 经典方格", "MacVector Classic"],
    diffConsensus: ["与一致序列差异高亮", "Diff vs Consensus"],
    diffReference: ["与参考序列差异高亮", "Diff vs Reference"],
    bioChemistry: ["柔和色盲友好 / ClustalX", "Soft Pastel / ClustalX"],
    monochrome: ["黑白高对比", "Monochrome"]
  };
  return t(lang, map[scheme][0], map[scheme][1]);
}

const WAVE2_LABELS: Record<string, [string, string]> = {
  blast: ["BLAST", "BLAST"],
  domains: ["结构域", "Domains"],
  geneFamily: ["基因家族", "Gene Family"],
  properties: ["理化性质", "Properties"],
  cloning: ["克隆工具", "Cloning"],
  methods: ["方法与溯源", "Methods & Provenance"],
  saveWorkspace: ["保存工作区", "Save Workspace"],
  openWorkspace: ["打开工作区", "Open Workspace"],
  interPro: ["EBI InterProScan", "EBI InterProScan"],
  ncbiBlast: ["NCBI 在线 BLAST", "Online NCBI BLAST"]
};

export function wave2Label(lang: AppLanguage, key: string): string {
  const entry = WAVE2_LABELS[key];
  return entry ? t(lang, entry[0], entry[1]) : key;
}
