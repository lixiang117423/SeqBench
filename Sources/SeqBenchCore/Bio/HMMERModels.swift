import Foundation

/// 本地 HMMER 3 运行模式
public enum HMMERMode: String, CaseIterable, Identifiable, Codable, Sendable {
    /// 单/多 HMM 模型搜索蛋白序列集合（基因家族鉴定首选）
    case hmmsearch = "hmmsearch"
    /// 蛋白序列扫描已建索引的大型 HMM 库（如 Pfam-A.hmm）
    case hmmscan = "hmmscan"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .hmmsearch: return lang.t("hmmsearch（模型搜序列）", "hmmsearch (Profile vs Sequences)")
        case .hmmscan: return lang.t("hmmscan（序列扫 HMM 库）", "hmmscan (Sequences vs HMM DB)")
        }
    }
}

/// HMMER 显著性阈值策略
public enum HMMERThresholdMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case evalue = "evalue"
    case gatheringCutoff = "cut_ga"
    case trustedCutoff = "cut_tc"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .evalue: return lang.t("自定义 E-value 阈值", "Custom E-value Cutoff")
        case .gatheringCutoff: return lang.t("Pfam GA 收集阈值 (--cut_ga)", "Pfam Gathering Cutoff (--cut_ga)")
        case .trustedCutoff: return lang.t("Pfam TC 信任阈值 (--cut_tc)", "Pfam Trusted Cutoff (--cut_tc)")
        }
    }
}

/// 本地 HMMER 运行参数
public struct HMMERRequest: Codable, Equatable, Sendable {
    public var mode: HMMERMode
    public var hmmProfilePaths: [String]
    public var thresholdMode: HMMERThresholdMode
    /// 仅在 thresholdMode == .evalue 时生效（同时用于 -E 与 --domE）
    public var domainIEvalueCutoff: Double
    /// 核酸序列自动翻译策略（复用 InterProNucleicStrategy）
    public var nucleicStrategy: InterProNucleicStrategy
    public var geneticCode: GeneticCodeTable
    public var threads: Int
    public var hmmerBinDir: String

    public init(
        mode: HMMERMode = .hmmsearch,
        hmmProfilePaths: [String] = [],
        thresholdMode: HMMERThresholdMode = .evalue,
        domainIEvalueCutoff: Double = 1e-5,
        nucleicStrategy: InterProNucleicStrategy = .translateLongestORF,
        geneticCode: GeneticCodeTable = .standard,
        threads: Int = 0,
        hmmerBinDir: String = ""
    ) {
        self.mode = mode
        self.hmmProfilePaths = hmmProfilePaths
        self.thresholdMode = thresholdMode
        self.domainIEvalueCutoff = domainIEvalueCutoff
        self.nucleicStrategy = nucleicStrategy
        self.geneticCode = geneticCode
        self.threads = max(0, threads)
        self.hmmerBinDir = hmmerBinDir
    }
}

/// 单条 HMMER 结构域命中记录（1-based 蛋白残基闭区间）
public struct HMMERDomainHit: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let sequenceID: UUID
    public let sequenceName: String
    public let sequenceLength: Int
    public let hmmName: String
    public let hmmAccession: String
    public let hmmLength: Int
    public let fullSeqEValue: Double
    public let fullSeqScore: Double
    public let domainIndex: Int
    public let domainTotal: Int
    public let cEValue: Double
    public let iEValue: Double
    public let domainScore: Double
    public let hmmFrom: Int
    public let hmmTo: Int
    /// 1-based 比对起止坐标（闭区间）
    public let aliFrom: Int
    public let aliTo: Int
    /// 1-based 包络起止坐标（闭区间）
    public let envFrom: Int
    public let envTo: Int
    public let accuracy: Double
    public let description: String

    public init(
        id: UUID = UUID(),
        sequenceID: UUID,
        sequenceName: String,
        sequenceLength: Int,
        hmmName: String,
        hmmAccession: String,
        hmmLength: Int,
        fullSeqEValue: Double,
        fullSeqScore: Double,
        domainIndex: Int,
        domainTotal: Int,
        cEValue: Double,
        iEValue: Double,
        domainScore: Double,
        hmmFrom: Int,
        hmmTo: Int,
        aliFrom: Int,
        aliTo: Int,
        envFrom: Int,
        envTo: Int,
        accuracy: Double,
        description: String = ""
    ) {
        self.id = id
        self.sequenceID = sequenceID
        self.sequenceName = sequenceName
        self.sequenceLength = sequenceLength
        self.hmmName = hmmName
        self.hmmAccession = hmmAccession
        self.hmmLength = hmmLength
        self.fullSeqEValue = fullSeqEValue
        self.fullSeqScore = fullSeqScore
        self.domainIndex = domainIndex
        self.domainTotal = domainTotal
        self.cEValue = cEValue
        self.iEValue = iEValue
        self.domainScore = domainScore
        self.hmmFrom = min(hmmFrom, hmmTo)
        self.hmmTo = max(hmmFrom, hmmTo)
        self.aliFrom = min(aliFrom, aliTo)
        self.aliTo = max(aliFrom, aliTo)
        self.envFrom = min(envFrom, envTo)
        self.envTo = max(envFrom, envTo)
        self.accuracy = accuracy
        self.description = description
    }

    public var displayAccession: String {
        hmmAccession == "-" || hmmAccession.isEmpty ? hmmName : hmmAccession
    }

    public var formattedIEValue: String {
        if iEValue == 0 { return "0" }
        if iEValue < 1e-3 || iEValue >= 1e4 {
            return String(format: "%.2e", iEValue)
        }
        return String(format: "%.4f", iEValue)
    }
}

/// 一次本地 HMMER 扫描完整报告
public struct HMMERReport: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let mode: HMMERMode
    public let hmmerVersion: String
    public let hmmProfileNames: [String]
    public let thresholdSummary: String
    public let hits: [HMMERDomainHit]
    /// 参与搜索的各序列蛋白长度（key 为 SequenceRecord.id.uuidString）
    public let sequenceLengths: [String: Int]
    public let commandLineSummary: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        mode: HMMERMode,
        hmmerVersion: String,
        hmmProfileNames: [String],
        thresholdSummary: String,
        hits: [HMMERDomainHit],
        sequenceLengths: [String: Int],
        commandLineSummary: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.mode = mode
        self.hmmerVersion = hmmerVersion
        self.hmmProfileNames = hmmProfileNames
        self.thresholdSummary = thresholdSummary
        self.hits = hits
        self.sequenceLengths = sequenceLengths
        self.commandLineSummary = commandLineSummary
    }

    /// 命中的唯一序列数
    public var matchedSequenceCount: Int {
        Set(hits.map(\.sequenceID)).count
    }

    /// 命中的唯一结构域名称数
    public var uniqueDomainNames: [String] {
        Array(Set(hits.map(\.hmmName))).sorted()
    }

    /// 导出标准制表符分隔表（TSV）
    public func toTSV() -> String {
        var lines: [String] = [
            [
                "Sequence", "SeqLength", "DomainName", "Accession", "HMMLength",
                "DomainIdx", "DomainTotal", "FullSeqEValue", "FullSeqScore",
                "cEValue", "iEValue", "DomainScore",
                "HMMFrom", "HMMTo", "AliFrom", "AliTo", "EnvFrom", "EnvTo",
                "Accuracy", "Description"
            ].joined(separator: "\t")
        ]
        for h in hits {
            let desc = h.description
                .replacingOccurrences(of: "\t", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            lines.append([
                h.sequenceName,
                "\(h.sequenceLength)",
                h.hmmName,
                h.hmmAccession,
                "\(h.hmmLength)",
                "\(h.domainIndex)",
                "\(h.domainTotal)",
                String(format: "%.3e", h.fullSeqEValue),
                String(format: "%.1f", h.fullSeqScore),
                String(format: "%.3e", h.cEValue),
                String(format: "%.3e", h.iEValue),
                String(format: "%.1f", h.domainScore),
                "\(h.hmmFrom)",
                "\(h.hmmTo)",
                "\(h.aliFrom)",
                "\(h.aliTo)",
                "\(h.envFrom)",
                "\(h.envTo)",
                String(format: "%.2f", h.accuracy),
                desc
            ].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 将 HMMER 命中无损转换为统一的 InterProSequenceAnalysis，以便直接复用出版级结构域图与三联图渲染器
    public func toInterProSequenceAnalyses(sequences: [SequenceRecord]) -> [InterProSequenceAnalysis] {
        let groupedByID = Dictionary(grouping: hits, by: \.sequenceID)
        let groupedByName = Dictionary(grouping: hits, by: \.sequenceName)
        var results: [InterProSequenceAnalysis] = []

        for seq in sequences {
            let seqHits = groupedByID[seq.id] ?? groupedByName[seq.name] ?? []
            let protLen = sequenceLengths[seq.id.uuidString]
                ?? seqHits.first?.sequenceLength
                ?? max(1, seq.ungappedLength)
            let converted = seqHits.map { hit in
                InterProDomainHit(
                    library: "HMMER-Pfam",
                    libraryVersion: hmmerVersion,
                    signatureAccession: hit.displayAccession,
                    signatureName: hit.hmmName,
                    signatureDescription: hit.description.isEmpty ? hit.hmmName : hit.description,
                    interProAccession: hit.hmmAccession == "-" ? nil : hit.hmmAccession,
                    interProName: hit.hmmName,
                    interProType: "Domain",
                    start: hit.envFrom,
                    end: hit.envTo,
                    evalue: hit.iEValue,
                    score: hit.domainScore
                )
            }
            results.append(
                InterProSequenceAnalysis(
                    sourceSequenceID: seq.id,
                    sequenceName: seq.name,
                    submittedType: "p",
                    submittedLength: protLen,
                    submittedSequence: "",
                    jobID: "hmmer-\(id.uuidString.prefix(8))",
                    interProScanVersion: hmmerVersion,
                    completedAt: createdAt,
                    hits: converted,
                    webResultURL: nil
                )
            )
        }
        return results
    }

    /// 提取指定序列的 SequenceFeature 列表（供一键导入至序列注释轨道）
    public func toSequenceFeatures(for sequenceID: UUID) -> [SequenceFeature] {
        hits
            .filter { $0.sequenceID == sequenceID }
            .sorted { $0.envFrom < $1.envFrom }
            .map { hit in
                SequenceFeature(
                    type: "domain",
                    label: hit.hmmName,
                    start: hit.envFrom,
                    end: hit.envTo,
                    strand: 1,
                    qualifiers: [
                        "source": "HMMER (\(mode.rawValue))",
                        "accession": hit.displayAccession,
                        "i_evalue": hit.formattedIEValue,
                        "score": String(format: "%.1f", hit.domainScore),
                        "note": hit.description
                    ]
                )
            }
    }
}
