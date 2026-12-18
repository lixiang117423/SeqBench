import { uid } from "./models";

export type ProvenanceCategory =
  | "import" | "alignment" | "phylogeny" | "hmmer" | "interpro"
  | "blast" | "protparam" | "cloning" | "gff3" | "export";

export interface ProvenanceEvent {
  id: string;
  timestamp: string;
  category: ProvenanceCategory;
  toolName: string;
  toolVersion: string;
  isBundled: boolean;
  parameters: Record<string, string>;
  inputSummary: string;
  outputSummary: string;
  citationKeys: string[];
}

export interface MethodsProvenanceBundle {
  methodsParagraphEN: string;
  methodsParagraphZH: string;
  provenanceMarkdownTable: string;
  bibtex: string;
  manifestJSON: string;
  eventCount: number;
  citationKeys: string[];
}

interface CitationEntry {
  key: string;
  inlineText: string;
  bibtex: string;
}

export const PROVENANCE_CITATIONS: Record<string, CitationEntry> = {
  mafft: {
    key: "mafft",
    inlineText: "Katoh & Standley, 2013",
    bibtex: `@article{Katoh2013MAFFT,\n  author = {Katoh, Kazutaka and Standley, Daron M.},\n  title = {MAFFT Multiple Sequence Alignment Software Version 7: Improvements in Performance and Usability},\n  journal = {Molecular Biology and Evolution},\n  year = {2013},\n  volume = {30},\n  number = {4},\n  pages = {772--780},\n  doi = {10.1093/molbev/mst010}\n}`
  },
  muscle5: {
    key: "muscle5",
    inlineText: "Edgar, 2022",
    bibtex: `@article{Edgar2022Muscle5,\n  author = {Edgar, Robert C.},\n  title = {Muscle5: High-accuracy alignment ensembles enable unbiased assessments of sequence homology and phylogeny},\n  journal = {Nature Communications},\n  year = {2022},\n  volume = {13},\n  pages = {6968},\n  doi = {10.1038/s41467-022-34630-w}\n}`
  },
  clustalo: {
    key: "clustalo",
    inlineText: "Sievers et al., 2011",
    bibtex: `@article{Sievers2011ClustalOmega,\n  author = {Sievers, Fabian and Wilm, Andreas and Dineen, David and Gibson, Toby J. and Karplus, Kevin and Li, Weizhong and Lopez, Rodrigo and McWilliam, Hamish and Remmert, Michael and S{\\"o}ding, Johannes and Thompson, Julie D. and Higgins, Desmond G.},\n  title = {Fast, scalable generation of high-quality protein multiple sequence alignments using Clustal Omega},\n  journal = {Molecular Systems Biology},\n  year = {2011},\n  volume = {7},\n  pages = {539},\n  doi = {10.1038/msb.2011.75}\n}`
  },
  kalign: {
    key: "kalign",
    inlineText: "Lassmann, 2020",
    bibtex: `@article{Lassmann2020Kalign,\n  author = {Lassmann, Timo},\n  title = {Kalign 3: multiple sequence alignment of large datasets},\n  journal = {Bioinformatics},\n  year = {2020},\n  volume = {36},\n  number = {6},\n  pages = {1928--1929},\n  doi = {10.1093/bioinformatics/btz795}\n}`
  },
  fasttree: {
    key: "fasttree",
    inlineText: "Price et al., 2010",
    bibtex: `@article{Price2010FastTree,\n  author = {Price, Morgan N. and Dehal, Paramvir S. and Arkin, Adam P.},\n  title = {FastTree 2 -- Approximately Maximum-Likelihood Trees for Large Alignments},\n  journal = {PLoS ONE},\n  year = {2010},\n  volume = {5},\n  number = {3},\n  pages = {e9490},\n  doi = {10.1371/journal.pone.0009490}\n}`
  },
  iqtree: {
    key: "iqtree",
    inlineText: "Minh et al., 2020",
    bibtex: `@article{Minh2020IQTREE2,\n  author = {Minh, Bui Quang and Schmidt, Heiko A. and Chernomor, Olga and Schrempf, Dominik and Woodhams, Michael D. and von Haeseler, Arndt and Lanfear, Robert},\n  title = {IQ-TREE 2: New Models and Efficient Methods for Phylogenetic Inference in the Genomic Era},\n  journal = {Molecular Biology and Evolution},\n  year = {2020},\n  volume = {37},\n  number = {5},\n  pages = {1530--1534},\n  doi = {10.1093/molbev/msaa015}\n}`
  },
  raxmlng: {
    key: "raxmlng",
    inlineText: "Kozlov et al., 2019",
    bibtex: `@article{Kozlov2019RAxMLNG,\n  author = {Kozlov, Alexey M. and Darriba, Diego and Flouri, Tom{\\'a}{\\v{s}} and Morel, Benoit and Stamatakis, Alexandros},\n  title = {RAxML-NG: a fast, scalable and user-friendly tool for maximum likelihood phylogenetic inference},\n  journal = {Bioinformatics},\n  year = {2019},\n  volume = {35},\n  number = {21},\n  pages = {4453--4455},\n  doi = {10.1093/bioinformatics/btz305}\n}`
  },
  hmmer: {
    key: "hmmer",
    inlineText: "Eddy, 2011",
    bibtex: `@article{Eddy2011HMMER,\n  author = {Eddy, Sean R.},\n  title = {Accelerated Profile HMM Searches},\n  journal = {PLoS Computational Biology},\n  year = {2011},\n  volume = {7},\n  number = {10},\n  pages = {e1002195},\n  doi = {10.1371/journal.pcbi.1002195}\n}`
  },
  interproscan: {
    key: "interproscan",
    inlineText: "Jones et al., 2014",
    bibtex: `@article{Jones2014InterProScan5,\n  author = {Jones, Philip and Binns, David and Chang, Hsin-Yu and Fraser, Matthew and Li, Weizhong and McAnulla, Craig and McWilliam, Hamish and Maslen, John and Mitchell, Alex and Nuka, Gift and Pesseat, Sebastien and Quinn, Antony F. and Sangrador-Vegas, Amaia and Scheremetjew, Maxim and Yong, Siew-Yit and Lopez, Rodrigo and Hunter, Sarah},\n  title = {InterProScan 5: genome-scale protein function classification},\n  journal = {Bioinformatics},\n  year = {2014},\n  volume = {30},\n  number = {9},\n  pages = {1236--1240},\n  doi = {10.1093/bioinformatics/btu031}\n}`
  },
  blastplus: {
    key: "blastplus",
    inlineText: "Camacho et al., 2009",
    bibtex: `@article{Camacho2009BLASTPlus,\n  author = {Camacho, Christiam and Coulouris, George and Avagyan, Vahram and Ma, Ning and Papadopoulos, Jason and Bealer, Kevin and Madden, Thomas L.},\n  title = {BLAST+: architecture and applications},\n  journal = {BMC Bioinformatics},\n  year = {2009},\n  volume = {10},\n  pages = {421},\n  doi = {10.1186/1471-2105-10-421}\n}`
  },
  protparam_guruprasad: {
    key: "protparam_guruprasad",
    inlineText: "Guruprasad et al., 1990",
    bibtex: `@article{Guruprasad1990Instability,\n  author = {Guruprasad, Kunchur and Reddy, B. V. Bhasker and Pandit, Madhusudan W.},\n  title = {Correlation between stability of a protein and its dipeptide composition: a novel approach for predicting in vivo stability of a protein from its primary sequence},\n  journal = {Protein Engineering},\n  year = {1990},\n  volume = {4},\n  number = {2},\n  pages = {155--161},\n  doi = {10.1093/protein/4.2.155}\n}`
  },
  santalucia1998: {
    key: "santalucia1998",
    inlineText: "SantaLucia, 1998",
    bibtex: `@article{SantaLucia1998NN,\n  author = {SantaLucia, John},\n  title = {A unified view of polymer, dumbbell, and oligonucleotide DNA nearest-neighbor thermodynamics},\n  journal = {Proceedings of the National Academy of Sciences},\n  year = {1998},\n  volume = {95},\n  number = {4},\n  pages = {1460--1465},\n  doi = {10.1073/pnas.95.4.1460}\n}`
  },
  owczarzy2008: {
    key: "owczarzy2008",
    inlineText: "Owczarzy et al., 2008",
    bibtex: `@article{Owczarzy2008SaltTm,\n  author = {Owczarzy, Richard and Moreira, Bernardo G. and You, Yong and Behlke, Mark A. and Walder, Joseph A.},\n  title = {Predicting stability of DNA duplexes in solutions containing magnesium and monovalent cations},\n  journal = {Biochemistry},\n  year = {2008},\n  volume = {47},\n  number = {19},\n  pages = {5336--5353},\n  doi = {10.1021/bi702363u}\n}`
  },
  cpg_gardiner1987: {
    key: "cpg_gardiner1987",
    inlineText: "Gardiner-Garden & Frommer, 1987",
    bibtex: `@article{GardinerGarden1987CpG,\n  author = {Gardiner-Garden, Margaret and Frommer, Marianne},\n  title = {CpG islands in vertebrate genomes},\n  journal = {Journal of Molecular Biology},\n  year = {1987},\n  volume = {196},\n  number = {2},\n  pages = {261--282},\n  doi = {10.1016/0022-2836(87)90689-9}\n}`
  }
};

export function makeProvenanceEvent(
  category: ProvenanceCategory,
  toolName: string,
  toolVersion: string,
  inputSummary: string,
  outputSummary: string,
  citationKeys: string[] = [],
  parameters: Record<string, string> = {}
): ProvenanceEvent {
  return {
    id: uid("prov"),
    timestamp: new Date().toISOString(),
    category,
    toolName,
    toolVersion,
    isBundled: true,
    parameters,
    inputSummary,
    outputSummary,
    citationKeys
  };
}

export interface ProvenanceInput {
  workspaceName?: string;
  sequenceCount?: number;
  events?: ProvenanceEvent[];
}

export function cleanVersionString(raw: string, toolName = ""): string {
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

function localizeSummaryZH(text: string): string {
  const replacements: [string, string][] = [
    ["canonical protein sequences", "条规范蛋白序列"],
    ["protein sequences", "条蛋白序列"],
    ["aligned columns", "个比对位点"],
    ["aligned taxa", "个比对分类单元"],
    ["ML phylogenetic tree", "最大似然系统发育树"],
    ["Phylogenetic tree", "系统发育树"],
    ["ML tree", "最大似然树"],
    ["leaves", "个叶节点"],
    ["domain hits across", "个结构域命中，覆盖"],
    ["WRKY domain hits across", "个 WRKY 结构域命中，覆盖"],
    ["proteins", "条蛋白"],
    ["sequences", "条序列"],
    ["gene models", "个基因模型"],
    ["transcripts", "条转录本"],
    ["signature matches", "个特征匹配"],
    ["rows", "行"]
  ];
  let s = text;
  for (const [en, zh] of replacements) {
    s = s.split(en).join(zh);
  }
  return s;
}

export function generateMethodsProvenance(input: ProvenanceInput, appVersion = "0.6.1"): MethodsProvenanceBundle {
  const events = (input.events ?? []).slice().sort((a, b) => a.timestamp.localeCompare(b.timestamp));
  const usedKeys: string[] = [];
  const seen = new Set<string>();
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
  const inline = (keys: string[]): string => {
    const texts = keys.map((k) => PROVENANCE_CITATIONS[k]?.inlineText).filter(Boolean);
    return texts.length > 0 ? ` (${texts.join("; ")})` : "";
  };

  const methodsEN: string[] = [];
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

  const methodsZH: string[] = [];
  methodsZH.push(`序列整理、保守结构域鉴定、系统发育重建及出版级矢量图绘制均在本地工作台 SeqBench v${appVersion} 中完成（工作区“${workspaceName}”，共 ${seqCount} 条序列）。`);
  for (const ev of events) {
    const ver = cleanVersionString(ev.toolVersion, ev.toolName);
    const inp = localizeSummaryZH(ev.inputSummary);
    const out = localizeSummaryZH(ev.outputSummary);
    if (ev.category === "alignment") {
      methodsZH.push(`多序列比对采用 ${ev.toolName}（${ver}）${inline(ev.citationKeys)} 对 ${inp} 执行比对，获得 ${out}。`);
    } else if (ev.category === "phylogeny") {
      methodsZH.push(`系统发育树构建采用 ${ev.toolName}（${ver}）${inline(ev.citationKeys)}（${out}）。`);
    } else if (ev.category === "hmmer") {
      methodsZH.push(`保守蛋白结构域鉴定采用本地 ${ev.toolName}（${ver}）${inline(ev.citationKeys)}，共检出 ${out}。`);
    } else if (ev.category === "gff3") {
      methodsZH.push(`外显子-内含子基因结构解析自 ${ev.inputSummary}（${out}，基于 GFF3 1-based 闭区间坐标统一标准化至 5'→3' 方向）。`);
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
    generatedAt: new Date().toISOString(),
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
