import Foundation

/// 溯源事件类别
public enum ProvenanceCategory: String, Codable, CaseIterable, Sendable {
    case `import` = "import"
    case alignment = "alignment"
    case phylogeny = "phylogeny"
    case hmmer = "hmmer"
    case interpro = "interpro"
    case blast = "blast"
    case protparam = "protparam"
    case cloning = "cloning"
    case gff3 = "gff3"
    case export = "export"
}

/// 单条分析溯源事件（随工作区 .seqbench 自动持久化）
public struct ProvenanceEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let category: ProvenanceCategory
    public let toolName: String
    public let toolVersion: String
    public let isBundled: Bool
    public let parameters: [String: String]
    public let inputSummary: String
    public let outputSummary: String
    public let citationKeys: [String]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: ProvenanceCategory,
        toolName: String,
        toolVersion: String,
        isBundled: Bool = true,
        parameters: [String: String] = [:],
        inputSummary: String,
        outputSummary: String,
        citationKeys: [String] = []
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.toolName = toolName
        self.toolVersion = toolVersion
        self.isBundled = isBundled
        self.parameters = parameters
        self.inputSummary = inputSummary
        self.outputSummary = outputSummary
        self.citationKeys = citationKeys
    }
}

/// 一键导出的 Methods 与可复现溯源文本包
public struct MethodsProvenanceBundle: Equatable, Sendable {
    public let methodsParagraphEN: String
    public let methodsParagraphZH: String
    public let provenanceMarkdownTable: String
    public let bibtex: String
    public let manifestJSON: String
    public let eventCount: Int
    public let citationKeys: [String]
}

/// 经核验的经典生信算法 BibTeX 引用目录
public enum ProvenanceCitationCatalog {
    public struct Entry: Sendable {
        public let key: String
        public let inlineText: String
        public let bibtex: String
    }

    public static let entries: [String: Entry] = [
        "mafft": Entry(
            key: "mafft",
            inlineText: "Katoh & Standley, 2013",
            bibtex: """
            @article{Katoh2013MAFFT,
              author = {Katoh, Kazutaka and Standley, Daron M.},
              title = {MAFFT Multiple Sequence Alignment Software Version 7: Improvements in Performance and Usability},
              journal = {Molecular Biology and Evolution},
              year = {2013},
              volume = {30},
              number = {4},
              pages = {772--780},
              doi = {10.1093/molbev/mst010}
            }
            """
        ),
        "muscle5": Entry(
            key: "muscle5",
            inlineText: "Edgar, 2022",
            bibtex: """
            @article{Edgar2022Muscle5,
              author = {Edgar, Robert C.},
              title = {Muscle5: High-accuracy alignment ensembles enable unbiased assessments of sequence homology and phylogeny},
              journal = {Nature Communications},
              year = {2022},
              volume = {13},
              pages = {6968},
              doi = {10.1038/s41467-022-34630-w}
            }
            """
        ),
        "clustalo": Entry(
            key: "clustalo",
            inlineText: "Sievers et al., 2011",
            bibtex: """
            @article{Sievers2011ClustalOmega,
              author = {Sievers, Fabian and Wilm, Andreas and Dineen, David and Gibson, Toby J. and Karplus, Kevin and Li, Weizhong and Lopez, Rodrigo and McWilliam, Hamish and Remmert, Michael and S{\\"o}ding, Johannes and Thompson, Julie D. and Higgins, Desmond G.},
              title = {Fast, scalable generation of high-quality protein multiple sequence alignments using Clustal Omega},
              journal = {Molecular Systems Biology},
              year = {2011},
              volume = {7},
              pages = {539},
              doi = {10.1038/msb.2011.75}
            }
            """
        ),
        "kalign": Entry(
            key: "kalign",
            inlineText: "Lassmann, 2020",
            bibtex: """
            @article{Lassmann2020Kalign,
              author = {Lassmann, Timo},
              title = {Kalign 3: multiple sequence alignment of large datasets},
              journal = {Bioinformatics},
              year = {2020},
              volume = {36},
              number = {6},
              pages = {1928--1929},
              doi = {10.1093/bioinformatics/btz795}
            }
            """
        ),
        "fasttree": Entry(
            key: "fasttree",
            inlineText: "Price et al., 2010",
            bibtex: """
            @article{Price2010FastTree,
              author = {Price, Morgan N. and Dehal, Paramvir S. and Arkin, Adam P.},
              title = {FastTree 2 -- Approximately Maximum-Likelihood Trees for Large Alignments},
              journal = {PLoS ONE},
              year = {2010},
              volume = {5},
              number = {3},
              pages = {e9490},
              doi = {10.1371/journal.pone.0009490}
            }
            """
        ),
        "iqtree": Entry(
            key: "iqtree",
            inlineText: "Minh et al., 2020",
            bibtex: """
            @article{Minh2020IQTREE2,
              author = {Minh, Bui Quang and Schmidt, Heiko A. and Chernomor, Olga and Schrempf, Dominik and Woodhams, Michael D. and von Haeseler, Arndt and Lanfear, Robert},
              title = {IQ-TREE 2: New Models and Efficient Methods for Phylogenetic Inference in the Genomic Era},
              journal = {Molecular Biology and Evolution},
              year = {2020},
              volume = {37},
              number = {5},
              pages = {1530--1534},
              doi = {10.1093/molbev/msaa015}
            }
            """
        ),
        "raxmlng": Entry(
            key: "raxmlng",
            inlineText: "Kozlov et al., 2019",
            bibtex: """
            @article{Kozlov2019RAxMLNG,
              author = {Kozlov, Alexey M. and Darriba, Diego and Flouri, Tom{\\'a}{\\v{s}} and Morel, Benoit and Stamatakis, Alexandros},
              title = {RAxML-NG: a fast, scalable and user-friendly tool for maximum likelihood phylogenetic inference},
              journal = {Bioinformatics},
              year = {2019},
              volume = {35},
              number = {21},
              pages = {4453--4455},
              doi = {10.1093/bioinformatics/btz305}
            }
            """
        ),
        "hmmer": Entry(
            key: "hmmer",
            inlineText: "Eddy, 2011",
            bibtex: """
            @article{Eddy2011HMMER,
              author = {Eddy, Sean R.},
              title = {Accelerated Profile HMM Searches},
              journal = {PLoS Computational Biology},
              year = {2011},
              volume = {7},
              number = {10},
              pages = {e1002195},
              doi = {10.1371/journal.pcbi.1002195}
            }
            """
        ),
        "interproscan": Entry(
            key: "interproscan",
            inlineText: "Jones et al., 2014",
            bibtex: """
            @article{Jones2014InterProScan5,
              author = {Jones, Philip and Binns, David and Chang, Hsin-Yu and Fraser, Matthew and Li, Weizhong and McAnulla, Craig and McWilliam, Hamish and Maslen, John and Mitchell, Alex and Nuka, Gift and Pesseat, Sebastien and Quinn, Antony F. and Sangrador-Vegas, Amaia and Scheremetjew, Maxim and Yong, Siew-Yit and Lopez, Rodrigo and Hunter, Sarah},
              title = {InterProScan 5: genome-scale protein function classification},
              journal = {Bioinformatics},
              year = {2014},
              volume = {30},
              number = {9},
              pages = {1236--1240},
              doi = {10.1093/bioinformatics/btu031}
            }
            """
        ),
        "blastplus": Entry(
            key: "blastplus",
            inlineText: "Camacho et al., 2009",
            bibtex: """
            @article{Camacho2009BLASTPlus,
              author = {Camacho, Christiam and Coulouris, George and Avagyan, Vahram and Ma, Ning and Papadopoulos, Jason and Bealer, Kevin and Madden, Thomas L.},
              title = {BLAST+: architecture and applications},
              journal = {BMC Bioinformatics},
              year = {2009},
              volume = {10},
              pages = {421},
              doi = {10.1186/1471-2105-10-421}
            }
            """
        ),
        "protparam_guruprasad": Entry(
            key: "protparam_guruprasad",
            inlineText: "Guruprasad et al., 1990",
            bibtex: """
            @article{Guruprasad1990Instability,
              author = {Guruprasad, Kunchur and Reddy, B. V. Bhasker and Pandit, Madhusudan W.},
              title = {Correlation between stability of a protein and its dipeptide composition: a novel approach for predicting in vivo stability of a protein from its primary sequence},
              journal = {Protein Engineering},
              year = {1990},
              volume = {4},
              number = {2},
              pages = {155--161},
              doi = {10.1093/protein/4.2.155}
            }
            """
        ),
        "santalucia1998": Entry(
            key: "santalucia1998",
            inlineText: "SantaLucia, 1998",
            bibtex: """
            @article{SantaLucia1998NN,
              author = {SantaLucia, John},
              title = {A unified view of polymer, dumbbell, and oligonucleotide DNA nearest-neighbor thermodynamics},
              journal = {Proceedings of the National Academy of Sciences},
              year = {1998},
              volume = {95},
              number = {4},
              pages = {1460--1465},
              doi = {10.1073/pnas.95.4.1460}
            }
            """
        ),
        "owczarzy2008": Entry(
            key: "owczarzy2008",
            inlineText: "Owczarzy et al., 2008",
            bibtex: """
            @article{Owczarzy2008SaltTm,
              author = {Owczarzy, Richard and Moreira, Bernardo G. and You, Yong and Behlke, Mark A. and Walder, Joseph A.},
              title = {Predicting stability of DNA duplexes in solutions containing magnesium and monovalent cations},
              journal = {Biochemistry},
              year = {2008},
              volume = {47},
              number = {19},
              pages = {5336--5353},
              doi = {10.1021/bi702363u}
            }
            """
        ),
        "cpg_gardiner1987": Entry(
            key: "cpg_gardiner1987",
            inlineText: "Gardiner-Garden & Frommer, 1987",
            bibtex: """
            @article{GardinerGarden1987CpG,
              author = {Gardiner-Garden, Margaret and Frommer, Marianne},
              title = {CpG islands in vertebrate genomes},
              journal = {Journal of Molecular Biology},
              year = {1987},
              volume = {196},
              number = {2},
              pages = {261--282},
              doi = {10.1016/0022-2836(87)90689-9}
            }
            """
        )
    ]

    public static func citationKey(forAlignmentEngine engine: AlignmentEngine) -> [String] {
        switch engine {
        case .mafftAuto, .mafftLinsi, .mafftGinsi, .mafftEinsi, .mafftFftns2: return ["mafft"]
        case .muscle5, .muscle5Super5: return ["muscle5"]
        case .clustalOmega: return ["clustalo"]
        case .kalign: return ["kalign"]
        case .builtInProgressive, .unaligned: return []
        }
    }

    public static func citationKey(forTreeMethod method: TreeMethod) -> [String] {
        switch method {
        case .fastTree: return ["fasttree"]
        case .iqtree: return ["iqtree"]
        case .raxmlNG: return ["raxmlng"]
        case .nj, .bionj, .upgma, .wpgma, .maximumParsimony: return []
        }
    }
}

/// 从工作区快照与溯源事件自动生成可投稿 Methods 段落、溯源表、BibTeX 与 JSON 清单
public enum MethodsProvenanceGenerator {
    public static func generate(
        snapshot: WorkspaceSnapshot,
        appVersion: String = "0.7.0"
    ) -> MethodsProvenanceBundle {
        let events = synthesizedEvents(from: snapshot)
        var usedCitationKeys: [String] = []
        var seenCitations: Set<String> = []
        for ev in events {
            for key in ev.citationKeys where ProvenanceCitationCatalog.entries[key] != nil {
                if seenCitations.insert(key).inserted {
                    usedCitationKeys.append(key)
                }
            }
        }

        let methodsEN = buildMethodsEN(snapshot: snapshot, events: events, appVersion: appVersion)
        let methodsZH = buildMethodsZH(snapshot: snapshot, events: events, appVersion: appVersion)
        let tableMD = buildMarkdownTable(events: events)
        let bibtex = usedCitationKeys
            .compactMap { ProvenanceCitationCatalog.entries[$0]?.bibtex }
            .joined(separator: "\n\n")
        let manifest = buildManifestJSON(snapshot: snapshot, events: events, appVersion: appVersion, citationKeys: usedCitationKeys)

        return MethodsProvenanceBundle(
            methodsParagraphEN: methodsEN,
            methodsParagraphZH: methodsZH,
            provenanceMarkdownTable: tableMD,
            bibtex: bibtex,
            manifestJSON: manifest,
            eventCount: events.count,
            citationKeys: usedCitationKeys
        )
    }

    /// 合并显式记录的 provenanceEvents，并在旧工作区缺少显式事件时从已有结果对象自动回推
    private static func synthesizedEvents(from snapshot: WorkspaceSnapshot) -> [ProvenanceEvent] {
        if !snapshot.provenanceEvents.isEmpty {
            return snapshot.provenanceEvents.sorted { $0.timestamp < $1.timestamp }
        }
        var inferred: [ProvenanceEvent] = []
        for aln in snapshot.alignments where aln.engine.isAlignedEngine {
            inferred.append(
                ProvenanceEvent(
                    timestamp: aln.createdAt,
                    category: .alignment,
                    toolName: aln.engine.rawValue,
                    toolVersion: aln.commandLine.isEmpty ? aln.engine.rawValue : aln.engine.rawValue,
                    parameters: ["sequences": "\(aln.sequences.count)", "columns": "\(aln.alignmentLength)"],
                    inputSummary: "\(aln.sequences.count) sequences (\(aln.sequenceType.rawValue))",
                    outputSummary: "\(aln.alignmentLength) aligned columns",
                    citationKeys: ProvenanceCitationCatalog.citationKey(forAlignmentEngine: aln.engine)
                )
            )
        }
        for tree in snapshot.trees {
            inferred.append(
                ProvenanceEvent(
                    timestamp: tree.createdAt,
                    category: .phylogeny,
                    toolName: tree.method.rawValue,
                    toolVersion: tree.method.rawValue,
                    parameters: ["taxa": "\(tree.root.leafCount)", "command": tree.commandLine],
                    inputSummary: "\(tree.root.leafCount) aligned taxa",
                    outputSummary: "Phylogenetic tree (\(tree.root.leafCount) leaves)",
                    citationKeys: ProvenanceCitationCatalog.citationKey(forTreeMethod: tree.method)
                )
            )
        }
        for (_, hmmer) in snapshot.hmmerReportsByAlignment {
            inferred.append(
                ProvenanceEvent(
                    timestamp: hmmer.createdAt,
                    category: .hmmer,
                    toolName: "HMMER (\(hmmer.mode.rawValue))",
                    toolVersion: hmmer.hmmerVersion,
                    parameters: ["profiles": hmmer.hmmProfileNames.joined(separator: ", "), "threshold": hmmer.thresholdSummary],
                    inputSummary: "\(hmmer.sequenceLengths.count) sequences",
                    outputSummary: "\(hmmer.hits.count) domain hits across \(hmmer.matchedSequenceCount) sequences",
                    citationKeys: ["hmmer"]
                )
            )
        }
        for (_, ipr) in snapshot.interProReportsByAlignment {
            inferred.append(
                ProvenanceEvent(
                    timestamp: ipr.createdAt,
                    category: .interpro,
                    toolName: "EBI InterProScan 5",
                    toolVersion: ipr.analyses.first?.interProScanVersion ?? "REST API v5",
                    isBundled: false,
                    parameters: ["sequences": "\(ipr.analyses.count)"],
                    inputSummary: "\(ipr.analyses.count) sequences",
                    outputSummary: "\(ipr.analyses.reduce(0) { $0 + $1.hits.count }) signature matches",
                    citationKeys: ["interproscan"]
                )
            )
        }
        for (_, gff) in snapshot.geneStructuresByAlignment {
            inferred.append(
                ProvenanceEvent(
                    timestamp: snapshot.savedAt,
                    category: .gff3,
                    toolName: "SeqBench GFF3 Parser",
                    toolVersion: "SeqBench",
                    parameters: ["source": gff.sourceFileName],
                    inputSummary: gff.sourceFileName,
                    outputSummary: "\(gff.totalGenesParsed) gene models (\(gff.records.count) transcripts)"
                )
            )
        }
        return inferred.sorted { $0.timestamp < $1.timestamp }
    }

    private static func buildMethodsEN(
        snapshot: WorkspaceSnapshot,
        events: [ProvenanceEvent],
        appVersion: String
    ) -> String {
        var sentences: [String] = []
        let totalSeqs = max(snapshot.sequences.count, snapshot.alignments.map(\.sequences.count).max() ?? 0)
        sentences.append(
            "Sequence curation, domain identification, phylogenetic reconstruction, and publication figure generation were performed locally using SeqBench v\(appVersion) (\(totalSeqs) sequences in workspace \"\(snapshot.workspaceName.isEmpty ? "Untitled" : snapshot.workspaceName)\")."
        )

        if let aln = events.last(where: { $0.category == .alignment }) {
            let cite = inlineCitations(aln.citationKeys)
            let ver = cleanVersionString(aln.toolVersion, toolName: aln.toolName)
            sentences.append(
                "Multiple sequence alignment was performed with \(aln.toolName) (\(ver))\(cite) on \(aln.inputSummary), yielding \(aln.outputSummary)."
            )
        }

        if let tree = events.last(where: { $0.category == .phylogeny }) {
            let cite = inlineCitations(tree.citationKeys)
            let ver = cleanVersionString(tree.toolVersion, toolName: tree.toolName)
            let modelInfo = tree.parameters["model"].map { " under the \($0) model" } ?? ""
            let bootInfo = tree.parameters["bootstrap"].flatMap { Int($0) }.flatMap { $0 > 0 ? " with \($0) bootstrap replicates" : nil } ?? ""
            sentences.append(
                "Phylogenetic inference was conducted using \(tree.toolName) (\(ver))\(cite)\(modelInfo)\(bootInfo) (\(tree.outputSummary))."
            )
        }

        if let hmmer = events.last(where: { $0.category == .hmmer }) {
            let cite = inlineCitations(hmmer.citationKeys)
            let ver = cleanVersionString(hmmer.toolVersion, toolName: hmmer.toolName)
            let profiles = hmmer.parameters["profiles"] ?? "specified HMM profiles"
            let cutoff = hmmer.parameters["threshold"] ?? "default cutoff"
            sentences.append(
                "Conserved protein domains were identified locally using \(hmmer.toolName) (\(ver))\(cite) against \(profiles) (\(cutoff)), detecting \(hmmer.outputSummary)."
            )
        }

        if let ipr = events.last(where: { $0.category == .interpro }) {
            let cite = inlineCitations(ipr.citationKeys)
            let ver = cleanVersionString(ipr.toolVersion, toolName: ipr.toolName)
            sentences.append(
                "Complementary domain and signature annotation was performed via opt-in EMBL-EBI InterProScan 5 (\(ver))\(cite), identifying \(ipr.outputSummary)."
            )
        }

        if let gff = events.last(where: { $0.category == .gff3 }) {
            sentences.append(
                "Exon–intron gene structures were parsed from \(gff.inputSummary) (\(gff.outputSummary), 1-based inclusive GFF3 coordinates normalized to 5'→3' strand orientation) and aligned to the phylogenetic tree leaves alongside conserved domain architectures to generate integrated vector figures."
            )
        }

        if let blast = events.last(where: { $0.category == .blast }) {
            let cite = inlineCitations(blast.citationKeys)
            let ver = cleanVersionString(blast.toolVersion, toolName: blast.toolName)
            sentences.append(
                "Homology searches were performed with \(blast.toolName) (\(ver))\(cite) (\(blast.outputSummary))."
            )
        }

        return sentences.joined(separator: " ")
    }

    /// 清理外部 CLI 原始版本横幅（去除多余冒号、URL 及硬件线程后缀）
    public static func cleanVersionString(_ raw: String, toolName: String = "") -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去除分号后的 URL 或附加说明（如 `; http://hmmer.org/`）
        if let semi = s.range(of: ";\\s*https?://.*$", options: .regularExpression) {
            s.removeSubrange(semi)
        }
        // 去除 FastTree 等自带的 `, OpenMP (10 threads)` 硬件线程横幅
        s = s.replacingOccurrences(of: ",?\\s*OpenMP\\s*\\([^)]*\\)", with: "", options: .regularExpression)
        // 去除重复的工具名前缀（如 toolName 已有 FastTree / HMMER）
        for prefix in ["FastTree ", "HMMER "] {
            if toolName.localizedCaseInsensitiveContains(prefix.trimmingCharacters(in: .whitespaces)),
               s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
            }
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " :;,\t\r\n"))
        return s.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : s
    }

    /// 将常见英文摘要短语本地化为通顺中文，避免中英混杂
    private static func localizeSummaryZH(_ text: String) -> String {
        var s = text
        let replacements: [(String, String)] = [
            ("canonical protein sequences", "条规范蛋白序列"),
            ("protein sequences", "条蛋白序列"),
            ("aligned columns", "个比对位点"),
            ("aligned taxa", "个比对分类单元"),
            ("ML phylogenetic tree", "最大似然系统发育树"),
            ("Phylogenetic tree", "系统发育树"),
            ("ML tree", "最大似然树"),
            ("leaves", "个叶节点"),
            ("domain hits across", "个结构域命中，覆盖"),
            ("WRKY domain hits across", "个 WRKY 结构域命中，覆盖"),
            ("proteins", "条蛋白"),
            ("sequences", "条序列"),
            ("gene models", "个基因模型"),
            ("transcripts", "条转录本"),
            ("signature matches", "个特征匹配"),
            ("rows", "行")
        ]
        for (en, zh) in replacements {
            s = s.replacingOccurrences(of: en, with: zh)
        }
        s = s.replacingOccurrences(of: "\\s+(条|个|行)", with: " $1", options: .regularExpression)
        return s
    }

    private static func buildMethodsZH(
        snapshot: WorkspaceSnapshot,
        events: [ProvenanceEvent],
        appVersion: String
    ) -> String {
        var sentences: [String] = []
        let totalSeqs = max(snapshot.sequences.count, snapshot.alignments.map(\.sequences.count).max() ?? 0)
        sentences.append(
            "序列整理、保守结构域鉴定、系统发育重建及出版级矢量图绘制均在本地工作台 SeqBench v\(appVersion) 中完成（工作区“\(snapshot.workspaceName.isEmpty ? "未命名" : snapshot.workspaceName)”，共 \(totalSeqs) 条序列）。"
        )

        if let aln = events.last(where: { $0.category == .alignment }) {
            let cite = inlineCitations(aln.citationKeys)
            let ver = cleanVersionString(aln.toolVersion, toolName: aln.toolName)
            let inp = localizeSummaryZH(aln.inputSummary)
            let out = localizeSummaryZH(aln.outputSummary)
            sentences.append(
                "多序列比对采用 \(aln.toolName)（\(ver)）\(cite) 对 \(inp) 执行比对，获得 \(out)。"
            )
        }

        if let tree = events.last(where: { $0.category == .phylogeny }) {
            let cite = inlineCitations(tree.citationKeys)
            let ver = cleanVersionString(tree.toolVersion, toolName: tree.toolName)
            let modelInfo = tree.parameters["model"].map { "（模型：\($0)）" } ?? ""
            let bootInfo = tree.parameters["bootstrap"].flatMap { Int($0) }.flatMap { $0 > 0 ? "，自举检验 \($0) 次" : nil } ?? ""
            let out = localizeSummaryZH(tree.outputSummary)
            sentences.append(
                "系统发育树构建采用 \(tree.toolName)（\(ver)）\(cite)\(modelInfo)\(bootInfo)（\(out)）。"
            )
        }

        if let hmmer = events.last(where: { $0.category == .hmmer }) {
            let cite = inlineCitations(hmmer.citationKeys)
            let ver = cleanVersionString(hmmer.toolVersion, toolName: hmmer.toolName)
            let profiles = hmmer.parameters["profiles"] ?? "指定 HMM 模型"
            let cutoff = hmmer.parameters["threshold"] ?? "默认阈值"
            let out = localizeSummaryZH(hmmer.outputSummary)
            sentences.append(
                "保守蛋白结构域鉴定采用本地 \(hmmer.toolName)（\(ver)）\(cite) 基于 \(profiles)（阈值：\(cutoff)）进行扫描，共检出 \(out)。"
            )
        }

        if let gff = events.last(where: { $0.category == .gff3 }) {
            let out = localizeSummaryZH(gff.outputSummary)
            sentences.append(
                "外显子-内含子基因结构解析自 \(gff.inputSummary)（\(out)，基于 GFF3 1-based 闭区间坐标统一标准化至 5'→3' 方向），并与进化树叶节点及保守结构域架构按行严格对齐生成三联矢量图。"
            )
        }

        return sentences.joined(separator: "")
    }

    private static func inlineCitations(_ keys: [String]) -> String {
        let texts = keys.compactMap { ProvenanceCitationCatalog.entries[$0]?.inlineText }
        return texts.isEmpty ? "" : " (\(texts.joined(separator: "; ")))"
    }

    private static func buildMarkdownTable(events: [ProvenanceEvent]) -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = [
            "| Timestamp (UTC) | Step | Tool | Version | Source | Parameters | Output |",
            "| :--- | :--- | :--- | :--- | :--- | :--- | :--- |"
        ]
        for ev in events {
            let params = ev.parameters.keys.sorted().map { "\($0)=\(ev.parameters[$0] ?? "")" }.joined(separator: "; ")
            let src = ev.isBundled ? "Local/Bundled" : "External/API"
            let ver = cleanVersionString(ev.toolVersion, toolName: ev.toolName)
            lines.append("| \(iso.string(from: ev.timestamp)) | \(ev.category.rawValue) | \(ev.toolName) | \(ver) | \(src) | \(params) | \(ev.outputSummary) |")
        }
        return lines.joined(separator: "\n")
    }

    private struct ManifestPayload: Codable {
        let app: String
        let appVersion: String
        let generatedAt: Date
        let workspaceName: String
        let sequenceCount: Int
        let alignmentCount: Int
        let treeCount: Int
        let citationKeys: [String]
        let events: [ProvenanceEvent]
    }

    private static func buildManifestJSON(
        snapshot: WorkspaceSnapshot,
        events: [ProvenanceEvent],
        appVersion: String,
        citationKeys: [String]
    ) -> String {
        let payload = ManifestPayload(
            app: "SeqBench",
            appVersion: appVersion,
            generatedAt: Date(),
            workspaceName: snapshot.workspaceName,
            sequenceCount: snapshot.sequences.count,
            alignmentCount: snapshot.alignments.count,
            treeCount: snapshot.trees.count,
            citationKeys: citationKeys,
            events: events
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
