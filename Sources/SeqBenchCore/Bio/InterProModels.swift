import Foundation

/// EMBL-EBI InterProScan 5 成员数据库选项（与 `/Tools/services/rest/iprscan5/parameterdetails/appl` 对齐）
public struct InterProDatabaseOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let category: String
    public let isCorePreset: Bool

    public init(id: String, label: String, category: String, isCorePreset: Bool = false) {
        self.id = id
        self.label = label
        self.category = category
        self.isCorePreset = isCorePreset
    }

    /// 全部 24 个官方成员数据库
    public static let allOptions: [InterProDatabaseOption] = [
        InterProDatabaseOption(id: "PfamA", label: "Pfam", category: "Domain/Family", isCorePreset: true),
        InterProDatabaseOption(id: "SMART", label: "SMART", category: "Domain/Family", isCorePreset: true),
        InterProDatabaseOption(id: "CDD", label: "CDD", category: "Domain/Family", isCorePreset: true),
        InterProDatabaseOption(id: "Panther", label: "PANTHER", category: "Domain/Family", isCorePreset: true),
        InterProDatabaseOption(id: "SuperFamily", label: "SUPERFAMILY", category: "Structure", isCorePreset: true),
        InterProDatabaseOption(id: "Coils", label: "Coils", category: "Region/Motif", isCorePreset: true),
        InterProDatabaseOption(id: "TMHMM", label: "TMHMM", category: "Topology", isCorePreset: true),
        InterProDatabaseOption(id: "SignalP_EUK", label: "SignalP (Euk)", category: "Topology", isCorePreset: true),
        InterProDatabaseOption(id: "Gene3d", label: "Gene3D", category: "Structure"),
        InterProDatabaseOption(id: "NCBIfam", label: "NCBIfam", category: "Domain/Family"),
        InterProDatabaseOption(id: "PrositeProfiles", label: "PROSITE Profiles", category: "Domain/Family"),
        InterProDatabaseOption(id: "PrositePatterns", label: "PROSITE Patterns", category: "Region/Motif"),
        InterProDatabaseOption(id: "MobiDBLite", label: "MobiDBLite", category: "Region/Motif"),
        InterProDatabaseOption(id: "Phobius", label: "Phobius", category: "Topology"),
        InterProDatabaseOption(id: "SignalP", label: "SignalP", category: "Topology"),
        InterProDatabaseOption(id: "SignalP_GRAM_POSITIVE", label: "SignalP (Gram+)", category: "Topology"),
        InterProDatabaseOption(id: "SignalP_GRAM_NEGATIVE", label: "SignalP (Gram-)", category: "Topology"),
        InterProDatabaseOption(id: "PRINTS", label: "PRINTS", category: "Domain/Family"),
        InterProDatabaseOption(id: "HAMAP", label: "Hamap", category: "Domain/Family"),
        InterProDatabaseOption(id: "PIRSF", label: "PIRSF", category: "Domain/Family"),
        InterProDatabaseOption(id: "PIRSR", label: "PIRSR", category: "Region/Motif"),
        InterProDatabaseOption(id: "SFLD", label: "SFLD", category: "Domain/Family"),
        InterProDatabaseOption(id: "FunFam", label: "FunFam", category: "Domain/Family"),
        InterProDatabaseOption(id: "AntiFam", label: "AntiFam", category: "QC")
    ]

    public static let corePresetIDs: [String] = allOptions.filter(\.isCorePreset).map(\.id)
    public static let allIDs: [String] = allOptions.map(\.id)
}

/// 在线 EBI InterProScan 5 设置（默认关闭，需用户主动开启后方可发起网络请求）
public struct InterProSettings: Codable, Equatable, Sendable {
    public static let userDefaultsKey = "seqbench.interpro.settings.v1"
    /// EBI Job Dispatcher 协议层要求非空有效邮箱；用户留空时自动使用应用标识邮箱
    public static let fallbackContactEmail = "seqbench-client@users.noreply.github.com"

    /// 默认严格关闭，保护未发表序列隐私
    public var isEnabled: Bool
    /// EMBL-EBI Job Dispatcher 联系邮箱（UI 可选，留空时自动回退至应用标识邮箱）
    public var email: String
    /// 默认勾选的成员数据库列表
    public var selectedApplications: [String]
    /// 是否返回 GO 注释
    public var includeGOTerms: Bool
    /// 是否返回代谢/信号通路注释
    public var includePathways: Bool

    public init(
        isEnabled: Bool = false,
        email: String = "",
        selectedApplications: [String] = InterProDatabaseOption.corePresetIDs,
        includeGOTerms: Bool = true,
        includePathways: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.email = email
        self.selectedApplications = selectedApplications.isEmpty
            ? InterProDatabaseOption.corePresetIDs
            : selectedApplications
        self.includeGOTerms = includeGOTerms
        self.includePathways = includePathways
    }

    /// 校验邮箱基础格式（非空、无空白、包含 @ 与域名点号）
    public var isEmailValid: Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else {
            return false
        }
        return true
    }

    /// 留空或填写有效邮箱均视为合法（仅在用户输入格式错误邮箱时拦截）
    public var isEmailEmptyOrValid: Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || isEmailValid
    }

    /// 实际提交给 EMBL-EBI 的联系邮箱（留空自动回退至 SeqBench 默认标识邮箱）
    public var effectiveEmail: String {
        isEmailValid ? email.trimmingCharacters(in: .whitespacesAndNewlines) : Self.fallbackContactEmail
    }

    public static func loadSaved(defaults: UserDefaults = .standard) -> InterProSettings {
        guard let data = defaults.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode(InterProSettings.self, from: data) else {
            return InterProSettings()
        }
        return decoded
    }

    public func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.userDefaultsKey)
        }
    }
}

/// 核酸序列提交至 InterProScan 的处理策略
public enum InterProNucleicStrategy: String, CaseIterable, Identifiable, Codable, Sendable {
    case translateLongestORF = "longest_orf"
    case translateFrame1 = "frame_1"
    case ebiSixFrame = "ebi_six_frame"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .translateLongestORF:
            return lang.t("本地提取最长 ORF 翻译为蛋白（推荐）", "Translate Longest ORF Locally (Recommended)")
        case .translateFrame1:
            return lang.t("本地按 +1 阅读框翻译为蛋白", "Translate +1 Frame Locally")
        case .ebiSixFrame:
            return lang.t("直接提交核酸（EBI 端六框扫描）", "Submit Nucleotide Directly (EBI 6-Frame)")
        }
    }

    public func localizedDetail(_ lang: AppLanguage) -> String {
        switch self {
        case .translateLongestORF:
            return lang.t("自动寻找正负 6 框最长 ORF 翻译后提交，速度更快且可精确映射回 DNA 坐标。", "Finds the longest ORF across 6 frames and submits protein for faster scanning and clean DNA back-mapping.")
        case .translateFrame1:
            return lang.t("适合完整 CDS 序列，直接按 +1 框翻译并去除终止符后提交。", "Ideal for complete CDS sequences; translates +1 frame and strips terminal stop codons.")
        case .ebiSixFrame:
            return lang.t("向 EBI 提交原始核酸（stype=n），由服务端扫描全部 6 个阅读框，耗时略长。", "Submits raw nucleotide (stype=n) for server-side 6-frame ORF scanning; takes slightly longer.")
        }
    }
}

/// InterPro GO 注释条目
public struct InterProGOTerm: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: String

    public init(id: String, name: String, category: String) {
        self.id = id
        self.name = name
        self.category = category
    }
}

/// InterPro 通路注释条目
public struct InterProPathway: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let database: String

    public init(id: String, name: String, database: String) {
        self.id = id
        self.name = name
        self.database = database
    }
}

/// 非连续结构域片段（1-based 闭区间）
public struct InterProLocationFragment: Codable, Hashable, Sendable {
    public let start: Int
    public let end: Int
    public let dcStatus: String?

    public init(start: Int, end: Int, dcStatus: String? = nil) {
        self.start = min(start, end)
        self.end = max(start, end)
        self.dcStatus = dcStatus
    }
}

/// 单条 InterProScan 结构域/特征命中记录
public struct InterProDomainHit: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let library: String
    public let libraryVersion: String?
    public let signatureAccession: String
    public let signatureName: String?
    public let signatureDescription: String?
    public let interProAccession: String?
    public let interProName: String?
    public let interProType: String?
    /// 1-based 蛋白残基起始坐标（闭区间）
    public let start: Int
    /// 1-based 蛋白残基终止坐标（闭区间）
    public let end: Int
    public let evalue: Double?
    public let score: Double?
    public let fragments: [InterProLocationFragment]
    public let goTerms: [InterProGOTerm]
    public let pathways: [InterProPathway]
    /// 仅 stype=n 时填充的 EBI ORF 元数据
    public let orfIndex: Int?
    public let orfStrand: Int?
    public let orfNucleicStart: Int?
    public let orfNucleicEnd: Int?

    public init(
        id: UUID = UUID(),
        library: String,
        libraryVersion: String? = nil,
        signatureAccession: String,
        signatureName: String? = nil,
        signatureDescription: String? = nil,
        interProAccession: String? = nil,
        interProName: String? = nil,
        interProType: String? = nil,
        start: Int,
        end: Int,
        evalue: Double? = nil,
        score: Double? = nil,
        fragments: [InterProLocationFragment] = [],
        goTerms: [InterProGOTerm] = [],
        pathways: [InterProPathway] = [],
        orfIndex: Int? = nil,
        orfStrand: Int? = nil,
        orfNucleicStart: Int? = nil,
        orfNucleicEnd: Int? = nil
    ) {
        self.id = id
        self.library = library
        self.libraryVersion = libraryVersion
        self.signatureAccession = signatureAccession
        self.signatureName = signatureName
        self.signatureDescription = signatureDescription
        self.interProAccession = interProAccession
        self.interProName = interProName
        self.interProType = interProType
        self.start = min(start, end)
        self.end = max(start, end)
        self.evalue = evalue
        self.score = score
        self.fragments = fragments
        self.goTerms = goTerms
        self.pathways = pathways
        self.orfIndex = orfIndex
        self.orfStrand = orfStrand
        self.orfNucleicStart = orfNucleicStart
        self.orfNucleicEnd = orfNucleicEnd
    }

    public var displayName: String {
        if let ipr = interProName, !ipr.isEmpty { return ipr }
        if let sig = signatureName, !sig.isEmpty { return sig }
        if let desc = signatureDescription, !desc.isEmpty { return desc }
        return signatureAccession
    }

    public var displayAccession: String {
        interProAccession ?? signatureAccession
    }

    public var formattedEValue: String {
        guard let ev = evalue else { return "-" }
        if ev == 0 { return "0" }
        if ev < 1e-3 || ev >= 1e4 {
            return String(format: "%.2e", ev)
        }
        return String(format: "%.4f", ev)
    }
}

/// 单条序列的 InterProScan 完整分析结果
public struct InterProSequenceAnalysis: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let sourceSequenceID: UUID
    public let sequenceName: String
    /// 实际提交至 EBI 的序列类型（"p" 或 "n"）
    public let submittedType: String
    /// 蛋白残基长度（或核酸 bp 长度）
    public let submittedLength: Int
    public let submittedSequence: String
    public let nucleicStrategy: InterProNucleicStrategy?
    public let translatedFrame: Int?
    public let translatedNucleicStart: Int?
    public let translatedNucleicEnd: Int?
    public let jobID: String
    public let interProScanVersion: String?
    public let completedAt: Date
    public let hits: [InterProDomainHit]
    public let webResultURL: URL?

    public init(
        id: UUID = UUID(),
        sourceSequenceID: UUID,
        sequenceName: String,
        submittedType: String,
        submittedLength: Int,
        submittedSequence: String,
        nucleicStrategy: InterProNucleicStrategy? = nil,
        translatedFrame: Int? = nil,
        translatedNucleicStart: Int? = nil,
        translatedNucleicEnd: Int? = nil,
        jobID: String,
        interProScanVersion: String? = nil,
        completedAt: Date = Date(),
        hits: [InterProDomainHit],
        webResultURL: URL? = nil
    ) {
        self.id = id
        self.sourceSequenceID = sourceSequenceID
        self.sequenceName = sequenceName
        self.submittedType = submittedType
        self.submittedLength = submittedLength
        self.submittedSequence = submittedSequence
        self.nucleicStrategy = nucleicStrategy
        self.translatedFrame = translatedFrame
        self.translatedNucleicStart = translatedNucleicStart
        self.translatedNucleicEnd = translatedNucleicEnd
        self.jobID = jobID
        self.interProScanVersion = interProScanVersion
        self.completedAt = completedAt
        self.hits = hits
        self.webResultURL = webResultURL
    }

    public var uniqueInterProEntries: [(accession: String, name: String, type: String)] {
        var seen: Set<String> = []
        var list: [(String, String, String)] = []
        for hit in hits {
            guard let acc = hit.interProAccession, !acc.isEmpty, seen.insert(acc).inserted else { continue }
            list.append((acc, hit.interProName ?? hit.displayName, hit.interProType ?? "DOMAIN"))
        }
        return list
    }

    public var uniqueGOTerms: [InterProGOTerm] {
        var seen: Set<String> = []
        var list: [InterProGOTerm] = []
        for hit in hits {
            for go in hit.goTerms where seen.insert(go.id).inserted {
                list.append(go)
            }
        }
        return list.sorted { ($0.category, $0.id) < ($1.category, $1.id) }
    }

    public var uniquePathways: [InterProPathway] {
        var seen: Set<String> = []
        var list: [InterProPathway] = []
        for hit in hits {
            for pw in hit.pathways where seen.insert("\(pw.database):\(pw.id)").inserted {
                list.append(pw)
            }
        }
        return list.sorted { ($0.database, $0.id) < ($1.database, $1.id) }
    }

    public var librariesPresent: [String] {
        Array(Set(hits.map(\.library))).sorted()
    }

    /// 将命中的蛋白残基坐标映射回源序列坐标（用于点击跳转或写入 Feature）
    public func sourceCoordinateRange(for hit: InterProDomainHit, sourceType: SequenceType) -> (range: ClosedRange<Int>, strand: Int) {
        guard sourceType.isNucleic else {
            return (max(1, hit.start)...max(1, hit.end), 1)
        }
        // 情况 1：本地翻译（已知正负链 ORF 起始/终止核酸坐标）
        if let frame = translatedFrame, let nucStart = translatedNucleicStart, let nucEnd = translatedNucleicEnd {
            if frame > 0 {
                let s = nucStart + (hit.start - 1) * 3
                let e = min(nucEnd, nucStart + hit.end * 3 - 1)
                return (max(1, min(s, e))...max(1, max(s, e)), 1)
            } else {
                let e = nucEnd - (hit.start - 1) * 3
                let s = max(nucStart, nucEnd - hit.end * 3 + 1)
                return (max(1, min(s, e))...max(1, max(s, e)), -1)
            }
        }
        // 情况 2：EBI stype=n 返回了 ORF 核酸区间
        if let orfStart = hit.orfNucleicStart, let orfEnd = hit.orfNucleicEnd {
            let strand = hit.orfStrand ?? 1
            if strand >= 0 {
                let s = orfStart + (hit.start - 1) * 3
                let e = min(orfEnd, orfStart + hit.end * 3 - 1)
                return (max(1, min(s, e))...max(1, max(s, e)), 1)
            } else {
                let e = orfEnd - (hit.start - 1) * 3
                let s = max(orfStart, orfEnd - hit.end * 3 + 1)
                return (max(1, min(s, e))...max(1, max(s, e)), -1)
            }
        }
        return (max(1, hit.start)...max(1, hit.end), 1)
    }

    /// 转换为 SeqBench 标准 `SequenceFeature` 列表（1-based 闭区间）
    public func toSequenceFeatures(sourceType: SequenceType) -> [SequenceFeature] {
        hits.map { hit in
            let mapped = sourceCoordinateRange(for: hit, sourceType: sourceType)
            var qualifiers: [String: String] = [
                "source": "InterProScan",
                "library": hit.library,
                "signature": hit.signatureAccession,
                "aa_range": "\(hit.start)-\(hit.end)"
            ]
            if let ipr = hit.interProAccession {
                qualifiers["interpro"] = ipr
            }
            if let ev = hit.evalue {
                qualifiers["evalue"] = String(format: "%.2e", ev)
            }
            if let desc = hit.signatureDescription, !desc.isEmpty {
                qualifiers["note"] = desc
            }
            let typeName = (hit.interProType?.lowercased() ?? "domain")
            let label = hit.interProAccession != nil
                ? "\(hit.displayName) [\(hit.interProAccession!)]"
                : "\(hit.displayName) [\(hit.signatureAccession)]"
            return SequenceFeature(
                type: typeName,
                label: label,
                start: mapped.range.lowerBound,
                end: mapped.range.upperBound,
                strand: mapped.strand,
                qualifiers: qualifiers
            )
        }
    }

    /// 导出单条分析结果的 TSV 文本
    public func toTSV() -> String {
        Self.toTSV(analyses: [self])
    }

    /// 导出多条分析结果的统一 TSV 表格
    public static func toTSV(analyses: [InterProSequenceAnalysis]) -> String {
        let header = [
            "Sequence",
            "Submitted_Length",
            "Library",
            "Signature_Accession",
            "Signature_Name",
            "Start",
            "End",
            "EValue",
            "Score",
            "InterPro_Accession",
            "InterPro_Name",
            "InterPro_Type",
            "GO_Terms",
            "Pathways",
            "Job_ID"
        ].joined(separator: "\t")

        var lines: [String] = [header]
        for analysis in analyses {
            for hit in analysis.hits {
                let goText = hit.goTerms.map { "\($0.id)(\($0.name))" }.joined(separator: "|")
                let pwText = hit.pathways.map { "\($0.database):\($0.id)" }.joined(separator: "|")
                let scoreText = hit.score.map { String(format: "%.2f", $0) } ?? "-"
                let row = [
                    sanitizeTSVField(analysis.sequenceName),
                    "\(analysis.submittedLength)",
                    sanitizeTSVField(hit.library),
                    sanitizeTSVField(hit.signatureAccession),
                    sanitizeTSVField(hit.signatureName ?? hit.signatureDescription ?? "-"),
                    "\(hit.start)",
                    "\(hit.end)",
                    hit.formattedEValue,
                    scoreText,
                    sanitizeTSVField(hit.interProAccession ?? "-"),
                    sanitizeTSVField(hit.interProName ?? "-"),
                    sanitizeTSVField(hit.interProType ?? "-"),
                    sanitizeTSVField(goText.isEmpty ? "-" : goText),
                    sanitizeTSVField(pwText.isEmpty ? "-" : pwText),
                    sanitizeTSVField(analysis.jobID)
                ].joined(separator: "\t")
                lines.append(row)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func sanitizeTSVField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

/// 绑定到某个多序列工作区的 InterProScan 批量报告
public struct InterProWorkspaceReport: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let workspaceID: UUID
    public let createdAt: Date
    public var analyses: [InterProSequenceAnalysis]

    public init(
        id: UUID = UUID(),
        workspaceID: UUID,
        createdAt: Date = Date(),
        analyses: [InterProSequenceAnalysis]
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.createdAt = createdAt
        self.analyses = analyses
    }
}

// MARK: - EBI InterProScan 5 JSON 解析器（同时兼容蛋白 stype=p 与核酸 stype=n）

public enum InterProJSONParser {
    private struct RootPayload: Decodable {
        let interproscanVersion: String?
        let results: [ResultEntry]?

        enum CodingKeys: String, CodingKey {
            case interproscanVersion = "interproscan-version"
            case results
        }
    }

    private struct ResultEntry: Decodable {
        let sequence: String?
        let matches: [MatchEntry]?
        let openReadingFrames: [ORFEntry]?
    }

    private struct ORFEntry: Decodable {
        let start: Int?
        let end: Int?
        let strand: String?
        let protein: ORFProteinEntry?
    }

    private struct ORFProteinEntry: Decodable {
        let sequence: String?
        let matches: [MatchEntry]?
    }

    private struct MatchEntry: Decodable {
        let signature: SignatureEntry?
        let evalue: Double?
        let score: Double?
        let locations: [LocationEntry]?
    }

    private struct SignatureEntry: Decodable {
        let accession: String?
        let name: String?
        let description: String?
        let signatureLibraryRelease: LibraryReleaseEntry?
        let entry: InterProEntry?
    }

    private struct LibraryReleaseEntry: Decodable {
        let library: String?
        let version: String?
    }

    private struct InterProEntry: Decodable {
        let accession: String?
        let name: String?
        let description: String?
        let type: String?
        let goXRefs: [GOXRefEntry]?
        let pathwayXRefs: [PathwayXRefEntry]?
    }

    private struct GOXRefEntry: Decodable {
        let identifier: String?
        let id: String?
        let name: String?
        let category: String?
    }

    private struct PathwayXRefEntry: Decodable {
        let identifier: String?
        let id: String?
        let name: String?
        let databaseName: String?
    }

    private struct LocationEntry: Decodable {
        let start: Int?
        let end: Int?
        let evalue: Double?
        let score: Double?
        let locationFragments: [FragmentEntry]?

        enum CodingKeys: String, CodingKey {
            case start
            case end
            case evalue
            case score
            case locationFragments = "location-fragments"
        }
    }

    private struct FragmentEntry: Decodable {
        let start: Int?
        let end: Int?
        let dcStatus: String?

        enum CodingKeys: String, CodingKey {
            case start
            case end
            case dcStatus = "dc-status"
        }
    }

    public static func parse(
        data: Data,
        sourceSequenceID: UUID,
        sequenceName: String,
        submittedType: String,
        submittedLength: Int,
        submittedSequence: String,
        nucleicStrategy: InterProNucleicStrategy? = nil,
        translatedFrame: Int? = nil,
        translatedNucleicStart: Int? = nil,
        translatedNucleicEnd: Int? = nil,
        jobID: String
    ) throws -> InterProSequenceAnalysis {
        let payload: RootPayload
        do {
            payload = try JSONDecoder().decode(RootPayload.self, from: data)
        } catch {
            throw InterProError.decodingFailed(error.localizedDescription)
        }

        var hits: [InterProDomainHit] = []
        var maxResolvedLength = submittedLength

        if let results = payload.results {
            for res in results {
                if let seqStr = res.sequence, !seqStr.isEmpty, submittedType == "p" {
                    maxResolvedLength = max(maxResolvedLength, seqStr.count)
                }
                if let directMatches = res.matches {
                    for match in directMatches {
                        hits.append(contentsOf: convertMatch(match, orfIndex: nil, orfStrand: nil, orfStart: nil, orfEnd: nil))
                    }
                }
                if let orfs = res.openReadingFrames {
                    for (idx, orf) in orfs.enumerated() {
                        let strandVal: Int = {
                            let s = (orf.strand ?? "").uppercased()
                            return (s == "REVERSE" || s == "-") ? -1 : 1
                        }()
                        if let protSeq = orf.protein?.sequence, !protSeq.isEmpty, submittedType == "n" {
                            maxResolvedLength = max(maxResolvedLength, protSeq.count)
                        }
                        if let orfMatches = orf.protein?.matches {
                            for match in orfMatches {
                                hits.append(contentsOf: convertMatch(
                                    match,
                                    orfIndex: idx + 1,
                                    orfStrand: strandVal,
                                    orfStart: orf.start,
                                    orfEnd: orf.end
                                ))
                            }
                        }
                    }
                }
            }
        }

        // 确定性排序：已归入 InterPro 的命中优先，其次按起止坐标与 E-value 升序
        hits.sort { lhs, rhs in
            let lHasIPR = (lhs.interProAccession != nil)
            let rHasIPR = (rhs.interProAccession != nil)
            if lHasIPR != rHasIPR { return lHasIPR }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end > rhs.end }
            let lEv = lhs.evalue ?? Double.greatestFiniteMagnitude
            let rEv = rhs.evalue ?? Double.greatestFiniteMagnitude
            if lEv != rEv { return lEv < rEv }
            return (lhs.library, lhs.signatureAccession) < (rhs.library, rhs.signatureAccession)
        }

        let webURL = URL(string: "https://www.ebi.ac.uk/interpro/result/InterProScan/\(jobID)/")
        return InterProSequenceAnalysis(
            sourceSequenceID: sourceSequenceID,
            sequenceName: sequenceName,
            submittedType: submittedType,
            submittedLength: max(1, maxResolvedLength),
            submittedSequence: submittedSequence,
            nucleicStrategy: nucleicStrategy,
            translatedFrame: translatedFrame,
            translatedNucleicStart: translatedNucleicStart,
            translatedNucleicEnd: translatedNucleicEnd,
            jobID: jobID,
            interProScanVersion: payload.interproscanVersion,
            completedAt: Date(),
            hits: hits,
            webResultURL: webURL
        )
    }

    private static func convertMatch(
        _ match: MatchEntry,
        orfIndex: Int?,
        orfStrand: Int?,
        orfStart: Int?,
        orfEnd: Int?
    ) -> [InterProDomainHit] {
        guard let sig = match.signature, let acc = sig.accession, !acc.isEmpty else {
            return []
        }
        let lib = sig.signatureLibraryRelease?.library ?? "Unknown"
        let libVer = sig.signatureLibraryRelease?.version
        let entry = sig.entry
        let goTerms: [InterProGOTerm] = (entry?.goXRefs ?? []).compactMap { g in
            guard let gid = g.identifier ?? g.id, !gid.isEmpty else { return nil }
            return InterProGOTerm(
                id: gid,
                name: g.name ?? gid,
                category: g.category ?? "UNKNOWN"
            )
        }
        let pathways: [InterProPathway] = (entry?.pathwayXRefs ?? []).compactMap { p in
            guard let pid = p.identifier ?? p.id, !pid.isEmpty else { return nil }
            return InterProPathway(
                id: pid,
                name: p.name ?? pid,
                database: p.databaseName ?? "Pathway"
            )
        }

        let locs = match.locations ?? []
        guard !locs.isEmpty else { return [] }

        return locs.compactMap { loc in
            guard let s = loc.start, let e = loc.end else { return nil }
            let frags: [InterProLocationFragment] = (loc.locationFragments ?? []).compactMap { f in
                guard let fs = f.start, let fe = f.end else { return nil }
                return InterProLocationFragment(start: fs, end: fe, dcStatus: f.dcStatus)
            }
            return InterProDomainHit(
                library: lib,
                libraryVersion: libVer,
                signatureAccession: acc,
                signatureName: sig.name,
                signatureDescription: sig.description,
                interProAccession: entry?.accession,
                interProName: entry?.name ?? entry?.description,
                interProType: entry?.type,
                start: s,
                end: e,
                evalue: loc.evalue ?? match.evalue,
                score: loc.score ?? match.score,
                fragments: frags,
                goTerms: goTerms,
                pathways: pathways,
                orfIndex: orfIndex,
                orfStrand: orfStrand,
                orfNucleicStart: orfStart,
                orfNucleicEnd: orfEnd
            )
        }
    }
}

// MARK: - 出版级白底矢量 SVG 导出器（色盲友好 Okabe-Ito 扩展色板）

public enum InterProSVGExporter {
    /// Okabe-Ito 色盲友好主色板（稳定映射不同 InterPro Entry / 数据库）
    public static let paletteHex: [String] = [
        "#0072B2", // 蓝
        "#E69F00", // 琥珀橙
        "#009E73", // 蓝绿
        "#CC79A7", // 紫红
        "#56B4E9", // 天蓝
        "#D55E00", // 朱红
        "#7A3F9D", // 紫
        "#667351"  // 橄榄绿
    ]

    public static func colorHex(for key: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return paletteHex[Int(hash % UInt64(paletteHex.count))]
    }

    /// 贪心轨道排布，避免同一序列内重叠结构域互相遮挡
    public static func packLanes(_ hits: [InterProDomainHit]) -> [[InterProDomainHit]] {
        var lanes: [[InterProDomainHit]] = []
        let sorted = hits.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        for hit in sorted {
            var placed = false
            for i in lanes.indices {
                if let last = lanes[i].last, hit.start > last.end + 1 {
                    lanes[i].append(hit)
                    placed = true
                    break
                }
            }
            if !placed {
                lanes.append([hit])
            }
        }
        return lanes
    }

    public static func render(analyses: [InterProSequenceAnalysis], width: Double = 980) -> String {
        let leftMargin = 190.0
        let rightMargin = 40.0
        let plotWidth = max(320.0, width - leftMargin - rightMargin)
        let maxLen = max(1, analyses.map(\.submittedLength).max() ?? 1)
        let laneHeight = 24.0
        let trackGap = 24.0
        let topMargin = 58.0

        var packedPerSeq: [(analysis: InterProSequenceAnalysis, lanes: [[InterProDomainHit]])] = []
        var totalHeight = topMargin + 30.0
        for a in analyses {
            let lanes = packLanes(a.hits)
            packedPerSeq.append((a, lanes))
            let blockH = max(1, lanes.count) * Int(laneHeight) + 28
            totalHeight += Double(blockH) + trackGap
        }
        totalHeight = max(220.0, totalHeight + 36.0)

        var svg: [String] = []
        svg.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        svg.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(width))\" height=\"\(Int(totalHeight))\" viewBox=\"0 0 \(Int(width)) \(Int(totalHeight))\">")
        svg.append("<rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>")
        svg.append("<style>text { font-family: Arial, -apple-system, BlinkMacSystemFont, sans-serif; }</style>")

        // 标题与标尺
        svg.append("<text x=\"20\" y=\"26\" font-size=\"15\" font-weight=\"bold\" fill=\"#111827\">InterProScan Domain Architecture</text>")
        let axisY = 46.0
        svg.append("<line x1=\"\(leftMargin)\" y1=\"\(axisY)\" x2=\"\(leftMargin + plotWidth)\" y2=\"\(axisY)\" stroke=\"#9CA3AF\" stroke-width=\"1\"/>")
        let tickStep = niceTickStep(maxLength: maxLen)
        var pos = 0
        while pos <= maxLen {
            let displayPos = (pos == 0) ? 1 : pos
            let x = leftMargin + (Double(displayPos) / Double(maxLen)) * plotWidth
            svg.append("<line x1=\"\(fmt(x))\" y1=\"\(fmt(axisY - 4))\" x2=\"\(fmt(x))\" y2=\"\(fmt(axisY + 4))\" stroke=\"#9CA3AF\" stroke-width=\"1\"/>")
            svg.append("<text x=\"\(fmt(x))\" y=\"\(fmt(axisY - 8))\" font-size=\"10\" text-anchor=\"middle\" fill=\"#4B5563\">\(displayPos)</text>")
            pos += tickStep
        }

        // 逐条序列绘制骨架与结构域圆角胶囊
        var curY = topMargin + 16.0
        for item in packedPerSeq {
            let a = item.analysis
            let lanes = item.lanes
            let seqW = (Double(a.submittedLength) / Double(maxLen)) * plotWidth
            let unit = (a.submittedType == "n") ? "bp" : "aa"

            svg.append("<text x=\"16\" y=\"\(fmt(curY + 4))\" font-size=\"12\" font-weight=\"bold\" fill=\"#111827\">\(escapeXML(truncate(a.sequenceName, limit: 22)))</text>")
            svg.append("<text x=\"16\" y=\"\(fmt(curY + 18))\" font-size=\"10\" fill=\"#6B7280\">\(a.submittedLength) \(unit) · \(a.hits.count) hits</text>")
            svg.append("<rect x=\"\(fmt(leftMargin))\" y=\"\(fmt(curY - 3))\" width=\"\(fmt(max(2, seqW)))\" height=\"6\" rx=\"3\" fill=\"#E5E7EB\"/>")

            var laneY = curY + 12.0
            for lane in lanes {
                for hit in lane {
                    let x1 = leftMargin + (Double(max(0, hit.start - 1)) / Double(maxLen)) * plotWidth
                    let x2 = leftMargin + (Double(min(maxLen, hit.end)) / Double(maxLen)) * plotWidth
                    let barW = max(6.0, x2 - x1)
                    let hex = colorHex(for: hit.interProAccession ?? hit.library)
                    svg.append("<rect x=\"\(fmt(x1))\" y=\"\(fmt(laneY))\" width=\"\(fmt(barW))\" height=\"18\" rx=\"5\" fill=\"\(hex)\" fill-opacity=\"0.88\" stroke=\"#1F2937\" stroke-opacity=\"0.25\" stroke-width=\"0.8\"/>")
                    if barW >= 46 {
                        let maxChars = max(4, Int(barW / 6.5))
                        let label = escapeXML(truncate(hit.displayName, limit: maxChars))
                        svg.append("<text x=\"\(fmt(x1 + barW / 2))\" y=\"\(fmt(laneY + 12.5))\" font-size=\"10\" font-weight=\"600\" text-anchor=\"middle\" fill=\"#FFFFFF\">\(label)</text>")
                    }
                }
                laneY += laneHeight
            }
            if lanes.isEmpty {
                svg.append("<text x=\"\(fmt(leftMargin + 8))\" y=\"\(fmt(laneY + 12))\" font-size=\"10\" fill=\"#9CA3AF\">No domain hits detected</text>")
                laneY += laneHeight
            }
            curY = laneY + trackGap
        }

        svg.append("</svg>")
        return svg.joined(separator: "\n") + "\n"
    }

    private static func niceTickStep(maxLength: Int) -> Int {
        let raw = max(1, maxLength / 6)
        let mag = pow(10.0, floor(log10(Double(raw))))
        let norm = Double(raw) / mag
        let step: Double
        if norm <= 1.5 { step = 1 }
        else if norm <= 3.0 { step = 2 }
        else if norm <= 7.0 { step = 5 }
        else { step = 10 }
        return max(10, Int(step * mag))
    }

    private static func fmt(_ v: Double) -> String {
        String(format: "%.1f", v)
    }

    private static func truncate(_ s: String, limit: Int) -> String {
        guard s.count > limit, limit > 3 else { return s }
        return String(s.prefix(limit - 1)) + "…"
    }

    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 导出出版级白底矢量结构域图 SVG（单骨架主轴 + 居中结构域 + 窄域引出线 + 标尺 + 图例）
    public static func renderPublicationFigure(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String] = [:],
        config: PublicationDomainFigureConfig = PublicationDomainFigureConfig(),
        width: Double = 960
    ) -> String {
        let leftMargin = 165.0
        let rightMargin = 80.0
        let plotW = max(320.0, width - leftMargin - rightMargin)
        let maxLen = max(1, analyses.map(\.submittedLength).max() ?? 1)
        let barH = config.barHeight
        let cornerR: Double = {
            switch config.shape {
            case .roundedBox: return 6.0
            case .capsule: return barH / 2.0
            case .sharpJournal: return 1.5
            }
        }()

        let trackHeight = 96.0
        let topPad = 36.0
        let scaleH = config.showScaleBar ? 38.0 : 12.0

        // 收集所有图例项（按名称去重）
        var legendItems: [(label: String, color: String)] = []
        var seenLegend: Set<String> = []
        for a in analyses {
            for h in a.hits where includedHitIDs.contains(h.id) {
                let lbl = customLabels[h.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = (lbl?.isEmpty == false) ? lbl! : InterProDomainCurator.suggestedShortLabel(for: h)
                let colorKey = h.interProAccession ?? h.displayName
                if seenLegend.insert(name).inserted {
                    legendItems.append((name, config.palette.colorHex(for: colorKey)))
                }
            }
        }
        let legendRows = config.showLegend && !legendItems.isEmpty ? Int(ceil(Double(legendItems.count) / 4.0)) : 0
        let legendH = legendRows > 0 ? (Double(legendRows) * 22.0 + 20.0) : 0.0
        let totalH = max(180.0, topPad + Double(max(1, analyses.count)) * trackHeight + scaleH + legendH + 18.0)

        var svg: [String] = []
        svg.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        svg.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(width))\" height=\"\(Int(totalH))\" viewBox=\"0 0 \(Int(width)) \(Int(totalH))\">")
        svg.append("<rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>")
        svg.append("<style>text { font-family: Arial, -apple-system, BlinkMacSystemFont, sans-serif; }</style>")

        for (seqIdx, a) in analyses.enumerated() {
            let centerY = topPad + Double(seqIdx) * trackHeight + 48.0
            let seqW = max(12.0, (Double(a.submittedLength) / Double(maxLen)) * plotW)
            let unit = (a.submittedType == "n") ? "bp" : "aa"

            // 序列名
            svg.append("<text x=\"18\" y=\"\(fmt(centerY + 4))\" font-size=\"12.5\" font-weight=\"bold\" fill=\"#111827\">\(escapeXML(truncate(a.sequenceName, limit: 20)))</text>")

            // N / C 端标识与蛋白骨架
            if config.showTermini {
                svg.append("<text x=\"\(fmt(leftMargin - 10))\" y=\"\(fmt(centerY + 4))\" font-size=\"10.5\" font-weight=\"bold\" text-anchor=\"end\" fill=\"#6B7280\">N</text>")
                svg.append("<text x=\"\(fmt(leftMargin + seqW + 10))\" y=\"\(fmt(centerY + 4))\" font-size=\"10.5\" font-weight=\"bold\" fill=\"#6B7280\">C (\(a.submittedLength) \(unit))</text>")
            }
            svg.append("<rect x=\"\(fmt(leftMargin))\" y=\"\(fmt(centerY - 4))\" width=\"\(fmt(seqW))\" height=\"8\" rx=\"4\" fill=\"#E5E7EB\" stroke=\"#9CA3AF\" stroke-width=\"1\"/>")

            let chosenHits = a.hits
                .filter { includedHitIDs.contains($0.id) }
                .sorted { ($0.start, $0.end) < ($1.start, $1.end) }

            var calloutCount = 0
            for hit in chosenHits {
                let x1 = leftMargin + (Double(max(0, hit.start - 1)) / Double(maxLen)) * plotW
                let x2 = leftMargin + (Double(min(maxLen, hit.end)) / Double(maxLen)) * plotW
                let bw = max(8.0, x2 - x1)
                let colorKey = hit.interProAccession ?? hit.displayName
                let hex = config.palette.colorHex(for: colorKey)
                let lbl = customLabels[hit.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = (lbl?.isEmpty == false) ? lbl! : InterProDomainCurator.suggestedShortLabel(for: hit)

                svg.append("<rect x=\"\(fmt(x1))\" y=\"\(fmt(centerY - barH / 2.0))\" width=\"\(fmt(bw))\" height=\"\(fmt(barH))\" rx=\"\(fmt(cornerR))\" fill=\"\(hex)\" stroke=\"#1F2937\" stroke-opacity=\"0.28\" stroke-width=\"1\"/>")

                let textW = Double(name.count) * 6.8 + 10.0
                if bw >= textW {
                    svg.append("<text x=\"\(fmt(x1 + bw / 2.0))\" y=\"\(fmt(centerY + 4))\" font-size=\"11\" font-weight=\"bold\" text-anchor=\"middle\" fill=\"#FFFFFF\">\(escapeXML(name))</text>")
                } else {
                    // 窄结构域上方引出线标注
                    let midX = x1 + bw / 2.0
                    let liftY = centerY - barH / 2.0 - 14.0 - Double(calloutCount % 2) * 12.0
                    calloutCount += 1
                    svg.append("<line x1=\"\(fmt(midX))\" y1=\"\(fmt(centerY - barH / 2.0))\" x2=\"\(fmt(midX))\" y2=\"\(fmt(liftY + 3))\" stroke=\"#4B5563\" stroke-width=\"0.9\"/>")
                    svg.append("<text x=\"\(fmt(midX))\" y=\"\(fmt(liftY))\" font-size=\"10\" font-weight=\"bold\" text-anchor=\"middle\" fill=\"#111827\">\(escapeXML(name))</text>")
                }

                if config.showCoordinates {
                    svg.append("<text x=\"\(fmt(x1 + bw / 2.0))\" y=\"\(fmt(centerY + barH / 2.0 + 13))\" font-size=\"9\" text-anchor=\"middle\" fill=\"#4B5563\">\(hit.start)–\(hit.end)</text>")
                }
            }
        }

        // 底部出版级标尺
        var curY = topPad + Double(max(1, analyses.count)) * trackHeight + 8.0
        if config.showScaleBar {
            let step = niceTickStep(maxLength: maxLen)
            svg.append("<line x1=\"\(fmt(leftMargin))\" y1=\"\(fmt(curY))\" x2=\"\(fmt(leftMargin + plotW))\" y2=\"\(fmt(curY))\" stroke=\"#374151\" stroke-width=\"1.1\"/>")
            var p = 0
            while p <= maxLen {
                let x = leftMargin + (Double(p) / Double(maxLen)) * plotW
                svg.append("<line x1=\"\(fmt(x))\" y1=\"\(fmt(curY))\" x2=\"\(fmt(x))\" y2=\"\(fmt(curY + 5))\" stroke=\"#374151\" stroke-width=\"1.1\"/>")
                svg.append("<text x=\"\(fmt(x))\" y=\"\(fmt(curY + 17))\" font-size=\"10\" text-anchor=\"middle\" fill=\"#374151\">\(p)</text>")
                p += step
            }
            svg.append("<text x=\"\(fmt(leftMargin + plotW + 10))\" y=\"\(fmt(curY + 17))\" font-size=\"10\" font-weight=\"bold\" fill=\"#374151\">\(analyses.first?.submittedType == "n" ? "bp" : "aa")</text>")
            curY += 34.0
        }

        // 底部色块图例
        if config.showLegend && !legendItems.isEmpty {
            let colW = plotW / 4.0
            for (idx, item) in legendItems.enumerated() {
                let r = idx / 4
                let c = idx % 4
                let lx = leftMargin + Double(c) * colW
                let ly = curY + Double(r) * 20.0
                svg.append("<rect x=\"\(fmt(lx))\" y=\"\(fmt(ly))\" width=\"12\" height=\"12\" rx=\"3\" fill=\"\(item.color)\"/>")
                svg.append("<text x=\"\(fmt(lx + 17))\" y=\"\(fmt(ly + 10))\" font-size=\"10.5\" fill=\"#1F2937\">\(escapeXML(truncate(item.label, limit: 22)))</text>")
            }
        }

        svg.append("</svg>")
        return svg.joined(separator: "\n") + "\n"
    }
}

// MARK: - 出版级结构域图配置与智能去冗余精选引擎

public enum PublicationDomainPalette: String, CaseIterable, Identifiable, Codable, Sendable {
    case okabeIto = "okabe_ito"
    case natureNPG = "nature_npg"
    case cellClassic = "cell_classic"
    case pastelAcademic = "pastel_academic"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .okabeIto: return lang.t("Okabe-Ito（色盲友好）", "Okabe-Ito (Colorblind-Safe)")
        case .natureNPG: return "Nature (NPG)"
        case .cellClassic: return lang.t("Cell / 经典期刊", "Cell / Classic")
        case .pastelAcademic: return lang.t("柔和学术", "Soft Academic")
        }
    }

    public var hexColors: [String] {
        switch self {
        case .okabeIto:
            return ["#0072B2", "#E69F00", "#009E73", "#CC79A7", "#56B4E9", "#D55E00", "#7A3F9D", "#667351"]
        case .natureNPG:
            return ["#E64B35", "#4DBBD5", "#00A087", "#3C5488", "#F39B7F", "#8491B4", "#91D1C2", "#B09C85"]
        case .cellClassic:
            return ["#AA0033", "#14664B", "#2B5C8F", "#A9713D", "#7A3F9D", "#D97706", "#0F766E", "#64748B"]
        case .pastelAcademic:
            return ["#6BAED6", "#FDAE6B", "#74C476", "#BC80BD", "#FB8072", "#80B1D3", "#B3DE69", "#FDB462"]
        }
    }

    public func colorHex(for key: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        let colors = hexColors
        return colors[Int(hash % UInt64(colors.count))]
    }
}

public enum PublicationDomainShape: String, CaseIterable, Identifiable, Codable, Sendable {
    case roundedBox = "rounded_box"
    case capsule = "capsule"
    case sharpJournal = "sharp_journal"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .roundedBox: return lang.t("圆角矩形", "Rounded")
        case .capsule: return lang.t("胶囊", "Capsule")
        case .sharpJournal: return lang.t("平直矩形", "Flat Box")
        }
    }
}

public struct PublicationDomainFigureConfig: Equatable, Codable, Sendable {
    public var palette: PublicationDomainPalette = .okabeIto
    public var shape: PublicationDomainShape = .roundedBox
    public var showCoordinates: Bool = true
    public var showLegend: Bool = true
    public var showScaleBar: Bool = true
    public var showTermini: Bool = true
    public var barHeight: Double = 26.0

    public init() {}
}

/// 智能去冗余精选器：自动剔除覆盖全长的超家族/家族大框，保留非重叠的经典功能结构域（如 CC / NB-ARC / WHD / LRR）
public enum InterProDomainCurator {
    public static func autoCurate(analysis: InterProSequenceAnalysis) -> Set<UUID> {
        let hits = analysis.hits
        guard !hits.isEmpty else { return [] }
        let seqLen = max(1, analysis.submittedLength)

        let hasSpecific = hits.contains { tier(for: $0) <= 2 }
        let candidates = hits.filter { hit in
            let t = tier(for: hit)
            let spanFrac = Double(max(1, hit.end - hit.start + 1)) / Double(seqLen)
            if hasSpecific && t >= 4 && spanFrac > 0.72 {
                return false
            }
            return true
        }

        let ranked = candidates.sorted { lhs, rhs in
            let lt = tier(for: lhs)
            let rt = tier(for: rhs)
            if lt != rt { return lt < rt }
            let lp = libraryRank(lhs.library)
            let rp = libraryRank(rhs.library)
            if lp != rp { return lp < rp }
            let lev = lhs.evalue ?? 1.0
            let rev = rhs.evalue ?? 1.0
            if lev != rev { return lev < rev }
            return (lhs.end - lhs.start) > (rhs.end - rhs.start)
        }

        var selected: [InterProDomainHit] = []
        for hit in ranked {
            let overlaps = selected.contains { existing in
                let ov = min(hit.end, existing.end) - max(hit.start, existing.start) + 1
                guard ov > 0 else { return false }
                let minLen = max(1, min(hit.end - hit.start + 1, existing.end - existing.start + 1))
                return (Double(ov) / Double(minLen)) >= 0.35
            }
            if !overlaps {
                selected.append(hit)
            }
        }

        if selected.isEmpty, let best = ranked.first ?? hits.first {
            return [best.id]
        }
        return Set(selected.map(\.id))
    }

    public static func suggestedShortLabel(for hit: InterProDomainHit) -> String {
        var name = hit.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" domain-like", " superfamily", " domain", " family", " repeat"] {
            if name.count > 16, name.lowercased().hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
            }
        }
        return name
    }

    private static func tier(for hit: InterProDomainHit) -> Int {
        let lib = hit.library.uppercased()
        let entryType = (hit.interProType ?? "").uppercased()
        if entryType == "FAMILY" || lib == "PANTHER" || lib == "PIRSF" || lib == "HAMAP" || lib == "SFLD" || lib == "FUNFAM" {
            return 4
        }
        if entryType == "HOMOLOGOUS_SUPERFAMILY" || lib == "SUPERFAMILY" || lib == "GENE3D" {
            return 3
        }
        if lib == "COILS" || lib == "TMHMM" || lib == "PHOBIUS" || lib.hasPrefix("SIGNALP") || lib == "MOBIDBLITE" {
            return 2
        }
        return 1
    }

    private static func libraryRank(_ library: String) -> Int {
        switch library.uppercased() {
        case "PFAM", "PFAMA": return 1
        case "SMART": return 2
        case "PROSITE_PROFILES", "PROSITEPROFILES": return 3
        case "NCBIFAM": return 4
        case "CDD": return 5
        case "COILS": return 6
        case "TMHMM", "PHOBIUS": return 7
        case "SIGNALP", "SIGNALP_EUK": return 8
        case "SUPERFAMILY": return 9
        case "GENE3D": return 10
        default: return 15
        }
    }
}
