import Foundation

/// BLAST 程序类型
public enum BlastProgram: String, Codable, CaseIterable, Identifiable, Sendable {
    case blastn
    case blastp
    case blastx
    case tblastn
    case tblastx

    public var id: String { rawValue }

    public var queryIsNucleic: Bool {
        switch self {
        case .blastn, .blastx, .tblastx: return true
        case .blastp, .tblastn: return false
        }
    }

    public var databaseIsNucleic: Bool {
        switch self {
        case .blastn, .tblastn, .tblastx: return true
        case .blastp, .blastx: return false
        }
    }

    public static func defaultProgram(for type: SequenceType) -> BlastProgram {
        type.isNucleic ? .blastn : .blastp
    }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .blastn: return lang.t("blastn（核酸 → 核酸库）", "blastn (Nucleotide → Nucleotide)")
        case .blastp: return lang.t("blastp（蛋白 → 蛋白库）", "blastp (Protein → Protein)")
        case .blastx: return lang.t("blastx（核酸翻译 → 蛋白库）", "blastx (Translated DNA → Protein)")
        case .tblastn: return lang.t("tblastn（蛋白 → 翻译核酸库）", "tblastn (Protein → Translated DNA)")
        case .tblastx: return lang.t("tblastx（翻译核酸 → 翻译核酸库）", "tblastx (Translated DNA → Translated DNA)")
        }
    }
}

/// blastn 算法任务模式
public enum BlastNTask: String, Codable, CaseIterable, Identifiable, Sendable {
    case blastn = "blastn"
    case megablast = "megablast"
    case dcMegablast = "dc-megablast"
    case blastnShort = "blastn-short"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .blastn: return lang.t("blastn（高灵敏度，推荐本地库）", "blastn (Somewhat similar, best local)")
        case .megablast: return lang.t("megablast（高度相似，NCBI 默认）", "megablast (Highly similar, NCBI default)")
        case .dcMegablast: return lang.t("dc-megablast（跨物种同源）", "dc-megablast (More dissimilar)")
        case .blastnShort: return lang.t("blastn-short（短序列/引物 <50 bp）", "blastn-short (Short queries <50 bp)")
        }
    }
}

/// BLAST 执行模式
public enum BlastExecutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case localSequences = "local_sequences"
    case localDatabase = "local_database"
    case ncbiOnline = "ncbi_online"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .localSequences: return lang.t("本地选序列做库", "Local Sequences")
        case .localDatabase: return lang.t("本地库 / FASTA", "Local DB / FASTA")
        case .ncbiOnline: return lang.t("NCBI 在线 BLAST", "NCBI Online")
        }
    }
}

/// NCBI 官方常用在线数据库目录
public struct NCBIDatabaseOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let isNucleic: Bool

    public static let nucleotideDatabases: [NCBIDatabaseOption] = [
        NCBIDatabaseOption(id: "core_nt", label: "Core nucleotide (core_nt)", isNucleic: true),
        NCBIDatabaseOption(id: "nt", label: "Standard nr/nt (nt)", isNucleic: true),
        NCBIDatabaseOption(id: "refseq_rna", label: "RefSeq RNA (refseq_rna)", isNucleic: true),
        NCBIDatabaseOption(id: "refseq_select_rna", label: "RefSeq Select RNA", isNucleic: true),
        NCBIDatabaseOption(id: "refseq_representative_genomes", label: "RefSeq Representative Genomes", isNucleic: true),
        NCBIDatabaseOption(id: "est", label: "EST (est)", isNucleic: true)
    ]

    public static let proteinDatabases: [NCBIDatabaseOption] = [
        NCBIDatabaseOption(id: "nr", label: "Non-redundant protein (nr)", isNucleic: false),
        NCBIDatabaseOption(id: "refseq_protein", label: "RefSeq Protein (refseq_protein)", isNucleic: false),
        NCBIDatabaseOption(id: "refseq_select_prot", label: "RefSeq Select Protein", isNucleic: false),
        NCBIDatabaseOption(id: "swissprot", label: "UniProtKB/Swiss-Prot (swissprot)", isNucleic: false),
        NCBIDatabaseOption(id: "pdb", label: "PDB Protein (pdb)", isNucleic: false)
    ]

    public static func options(for program: BlastProgram) -> [NCBIDatabaseOption] {
        program.databaseIsNucleic ? nucleotideDatabases : proteinDatabases
    }
}

/// 用户收藏的本地 BLAST 数据库或 FASTA 文件条目
public struct LocalBlastDatabase: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    /// BLAST DB 前缀路径（如 /path/to/genome_db）或源 FASTA 文件绝对路径
    public var path: String
    public var isFastaSource: Bool
    public var isNucleic: Bool
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        path: String,
        isFastaSource: Bool,
        isNucleic: Bool,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.isFastaSource = isFastaSource
        self.isNucleic = isNucleic
        self.addedAt = addedAt
    }
}

/// BLAST 设置（NCBI 在线模式默认关闭，本地模式默认即开即用）
public struct BlastSettings: Codable, Equatable, Sendable {
    public static let userDefaultsKey = "seqbench.blast.settings.v1"

    /// NCBI 在线 BLAST 开关（默认关闭，保护未发表序列隐私）
    public var isOnlineEnabled: Bool
    /// 可选联系邮箱（NCBI QBlast 推荐字段）
    public var email: String
    /// 收藏的本地 BLAST 数据库 / FASTA 库列表
    public var savedLocalDatabases: [LocalBlastDatabase]

    public init(
        isOnlineEnabled: Bool = false,
        email: String = "",
        savedLocalDatabases: [LocalBlastDatabase] = []
    ) {
        self.isOnlineEnabled = isOnlineEnabled
        self.email = email
        self.savedLocalDatabases = savedLocalDatabases
    }

    public static func loadSaved(defaults: UserDefaults = .standard) -> BlastSettings {
        guard let data = defaults.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode(BlastSettings.self, from: data) else {
            return BlastSettings()
        }
        return decoded
    }

    public func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.userDefaultsKey)
        }
    }
}

/// NCBI 网页经典 5 档 Bit Score 配色分级
public enum BlastScoreTier: Int, CaseIterable, Identifiable, Sendable {
    case under40 = 0
    case s40to50 = 1
    case s50to80 = 2
    case s80to200 = 3
    case over200 = 4

    public var id: Int { rawValue }

    public static func from(bitScore: Double) -> BlastScoreTier {
        if bitScore >= 200 { return .over200 }
        if bitScore >= 80 { return .s80to200 }
        if bitScore >= 50 { return .s50to80 }
        if bitScore >= 40 { return .s40to50 }
        return .under40
    }

    public var hexColor: String {
        switch self {
        case .under40: return "#1F2937"  // 黑
        case .s40to50: return "#2563EB"  // 蓝
        case .s50to80: return "#16A34A"  // 绿
        case .s80to200: return "#C026D3" // 紫红
        case .over200: return "#DC2626"  // 红
        }
    }

    public var legendLabel: String {
        switch self {
        case .under40: return "< 40"
        case .s40to50: return "40–50"
        case .s50to80: return "50–80"
        case .s80to200: return "80–200"
        case .over200: return "≥ 200"
        }
    }
}

/// 单条 BLAST HSP（High-Scoring Segment Pair）成对比对片段
public struct BlastHSP: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let num: Int
    public let bitScore: Double
    public let rawScore: Int
    public let evalue: Double
    public let identity: Int
    public let positive: Int?
    public let gaps: Int
    public let alignLen: Int
    public let queryFrom: Int
    public let queryTo: Int
    public let queryStrand: String?
    public let queryFrame: Int?
    public let hitFrom: Int
    public let hitTo: Int
    public let hitStrand: String?
    public let hitFrame: Int?
    public let qseq: String
    public let hseq: String
    public let midline: String

    public init(
        id: UUID = UUID(),
        num: Int,
        bitScore: Double,
        rawScore: Int,
        evalue: Double,
        identity: Int,
        positive: Int? = nil,
        gaps: Int,
        alignLen: Int,
        queryFrom: Int,
        queryTo: Int,
        queryStrand: String? = nil,
        queryFrame: Int? = nil,
        hitFrom: Int,
        hitTo: Int,
        hitStrand: String? = nil,
        hitFrame: Int? = nil,
        qseq: String,
        hseq: String,
        midline: String
    ) {
        self.id = id
        self.num = num
        self.bitScore = bitScore
        self.rawScore = rawScore
        self.evalue = evalue
        self.identity = identity
        self.positive = positive
        self.gaps = gaps
        self.alignLen = max(1, alignLen)
        self.queryFrom = queryFrom
        self.queryTo = queryTo
        self.queryStrand = queryStrand
        self.queryFrame = queryFrame
        self.hitFrom = hitFrom
        self.hitTo = hitTo
        self.hitStrand = hitStrand
        self.hitFrame = hitFrame
        self.qseq = qseq
        self.hseq = hseq
        self.midline = midline
    }

    public var percentIdentity: Double {
        (Double(identity) / Double(max(1, alignLen))) * 100.0
    }

    public var percentPositive: Double? {
        guard let pos = positive else { return nil }
        return (Double(pos) / Double(max(1, alignLen))) * 100.0
    }

    public var percentGaps: Double {
        (Double(gaps) / Double(max(1, alignLen))) * 100.0
    }

    public var scoreTier: BlastScoreTier {
        BlastScoreTier.from(bitScore: bitScore)
    }

    public var formattedEValue: String {
        if evalue == 0 { return "0.0" }
        if evalue < 1e-3 || evalue >= 1e4 {
            return String(format: "%.2e", evalue)
        }
        return String(format: "%.4f", evalue)
    }

    /// 经典 NCBI 60 列换行成对比对文本块（Query / Midline / Sbjct）
    public func formattedPairwiseText(lineWidth: Int = 60) -> String {
        let qChars = Array(qseq)
        let mChars = Array(midline)
        let hChars = Array(hseq)
        let total = max(qChars.count, hChars.count)
        guard total > 0 else { return "" }

        let qStep = (queryTo >= queryFrom) ? 1 : -1
        let hStep = (hitTo >= hitFrom) ? 1 : -1
        // blastx / tblastn 等翻译比对中，核酸侧每残基跨 3 bp
        let qResidueWeight: Int = (queryFrame != nil && queryFrame != 0 && abs(queryTo - queryFrom) > total) ? 3 : 1
        let hResidueWeight: Int = (hitFrame != nil && hitFrame != 0 && abs(hitTo - hitFrom) > total) ? 3 : 1

        var qCur = queryFrom
        var hCur = hitFrom
        var lines: [String] = []
        let w = max(20, lineWidth)

        var idx = 0
        while idx < total {
            let endIdx = min(total, idx + w)
            let qSlice = (idx < qChars.count) ? Array(qChars[idx..<min(endIdx, qChars.count)]) : []
            let mSlice = (idx < mChars.count) ? Array(mChars[idx..<min(endIdx, mChars.count)]) : []
            let hSlice = (idx < hChars.count) ? Array(hChars[idx..<min(endIdx, hChars.count)]) : []

            let qNonGap = qSlice.filter { $0 != "-" }.count
            let hNonGap = hSlice.filter { $0 != "-" }.count

            let qStart = qCur
            let qEnd = qNonGap > 0 ? (qStart + qStep * (qNonGap * qResidueWeight - 1)) : qStart
            qCur = qNonGap > 0 ? (qEnd + qStep) : qCur

            let hStart = hCur
            let hEnd = hNonGap > 0 ? (hStart + hStep * (hNonGap * hResidueWeight - 1)) : hStart
            hCur = hNonGap > 0 ? (hEnd + hStep) : hCur

            let qStartStr = String(format: "%-7d", qStart)
            let hStartStr = String(format: "%-7d", hStart)
            let midPad = String(repeating: " ", count: 14)

            lines.append("Query  \(qStartStr)\(String(qSlice))  \(qEnd)")
            lines.append("\(midPad)\(String(mSlice))")
            lines.append("Sbjct  \(hStartStr)\(String(hSlice))  \(hEnd)")
            lines.append("")
            idx = endIdx
        }
        return lines.joined(separator: "\n")
    }
}

/// 单条 BLAST 命中记录（对应 NCBI Descriptions 表格中的一行）
public struct BlastHit: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let num: Int
    public let accession: String
    public let sequenceID: String
    public let title: String
    public let length: Int
    public let taxID: Int?
    public let scientificName: String?
    public let hsps: [BlastHSP]

    public init(
        id: UUID = UUID(),
        num: Int,
        accession: String,
        sequenceID: String,
        title: String,
        length: Int,
        taxID: Int? = nil,
        scientificName: String? = nil,
        hsps: [BlastHSP]
    ) {
        self.id = id
        self.num = num
        self.accession = accession
        self.sequenceID = sequenceID
        self.title = title
        self.length = length
        self.taxID = taxID
        self.scientificName = scientificName
        self.hsps = hsps
    }

    public var maxScore: Double {
        hsps.map(\.bitScore).max() ?? 0
    }

    public var totalScore: Double {
        hsps.reduce(0) { $0 + $1.bitScore }
    }

    public var bestEValue: Double {
        hsps.map(\.evalue).min() ?? 10.0
    }

    public var bestPercentIdentity: Double {
        hsps.max(by: { $0.bitScore < $1.bitScore })?.percentIdentity ?? 0
    }

    public var bestScoreTier: BlastScoreTier {
        BlastScoreTier.from(bitScore: maxScore)
    }

    public var formattedBestEValue: String {
        guard let best = hsps.min(by: { $0.evalue < $1.evalue }) else { return "-" }
        return best.formattedEValue
    }

    /// 精确区间并集计算 Query Cover %（避免重叠 HSP 累加超过 100%）
    public func queryCoverPercent(queryLength: Int) -> Double {
        guard queryLength > 0, !hsps.isEmpty else { return 0 }
        let intervals = hsps
            .map { (min($0.queryFrom, $0.queryTo), max($0.queryFrom, $0.queryTo)) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }

        var merged: [(Int, Int)] = []
        for iv in intervals {
            if let last = merged.last, iv.0 <= last.1 + 1 {
                merged[merged.count - 1].1 = max(last.1, iv.1)
            } else {
                merged.append(iv)
            }
        }
        let covered = merged.reduce(0) { $0 + max(0, $1.1 - $1.0 + 1) }
        return min(100.0, (Double(covered) / Double(queryLength)) * 100.0)
    }

    /// 针对真实 NCBI 登录号生成官方跳转链接（本地自定义 ID 返回 nil）
    public func ncbiRecordURL(isNucleicDB: Bool) -> URL? {
        guard !accession.isEmpty,
              !sequenceID.hasPrefix("gnl|BL_ORD_ID|"),
              accession.range(of: #"^[A-Za-z]{1,4}_?[0-9]{4,}(\.[0-9]+)?$"#, options: .regularExpression) != nil else {
            return nil
        }
        let dbPath = isNucleicDB ? "nuccore" : "protein"
        return URL(string: "https://www.ncbi.nlm.nih.gov/\(dbPath)/\(accession)")
    }
}

/// 单条 Query 的完整 BLAST 检索结果
public struct BlastQueryResult: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var sourceSequenceID: UUID?
    public let queryID: String
    public let queryTitle: String
    public let queryLength: Int
    public let program: BlastProgram
    public let programVersion: String
    public let databaseLabel: String
    public let isOnline: Bool
    public let rid: String?
    public let webResultURL: URL?
    public let hits: [BlastHit]
    public let searchMessage: String?
    public let dbNumSequences: Int?
    public let dbTotalLength: Int?
    public let completedAt: Date

    public init(
        id: UUID = UUID(),
        sourceSequenceID: UUID? = nil,
        queryID: String,
        queryTitle: String,
        queryLength: Int,
        program: BlastProgram,
        programVersion: String,
        databaseLabel: String,
        isOnline: Bool,
        rid: String? = nil,
        webResultURL: URL? = nil,
        hits: [BlastHit],
        searchMessage: String? = nil,
        dbNumSequences: Int? = nil,
        dbTotalLength: Int? = nil,
        completedAt: Date = Date()
    ) {
        self.id = id
        self.sourceSequenceID = sourceSequenceID
        self.queryID = queryID
        self.queryTitle = queryTitle
        self.queryLength = max(1, queryLength)
        self.program = program
        self.programVersion = programVersion
        self.databaseLabel = databaseLabel
        self.isOnline = isOnline
        self.rid = rid
        self.webResultURL = webResultURL
        self.hits = hits
        self.searchMessage = searchMessage
        self.dbNumSequences = dbNumSequences
        self.dbTotalLength = dbTotalLength
        self.completedAt = completedAt
    }
}

/// 一次 BLAST 作业的完整报告（支持单条/多条 Query）
public struct BlastReport: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let workspaceID: UUID?
    public let title: String
    public let program: BlastProgram
    public let mode: BlastExecutionMode
    public let databaseLabel: String
    public let createdAt: Date
    public var queries: [BlastQueryResult]
    /// 本地选序列 BLAST 时保存的 Subject 完整序列字典（名称 → 原始序列），支持一键导入命中全长
    public var localSubjectFASTA: [String: String]

    public init(
        id: UUID = UUID(),
        workspaceID: UUID? = nil,
        title: String,
        program: BlastProgram,
        mode: BlastExecutionMode,
        databaseLabel: String,
        createdAt: Date = Date(),
        queries: [BlastQueryResult],
        localSubjectFASTA: [String: String] = [:]
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.title = title
        self.program = program
        self.mode = mode
        self.databaseLabel = databaseLabel
        self.createdAt = createdAt
        self.queries = queries
        self.localSubjectFASTA = localSubjectFASTA
    }

    public var totalHitCount: Int {
        queries.reduce(0) { $0 + $1.hits.count }
    }
}

// MARK: - 统一 BLAST JSON2 解析器（兼容本地 -outfmt 15 search/bl2seq 与在线 NCBI JSON2_S）

public enum BlastJSON2Parser {
    private struct Root: Decodable {
        let BlastOutput2: [OutputEntry]?
    }

    private struct OutputEntry: Decodable {
        let report: Report?
    }

    private struct Report: Decodable {
        let program: String?
        let version: String?
        let search_target: SearchTarget?
        let results: ResultsContainer?
    }

    private struct SearchTarget: Decodable {
        let db: String?
        let subjects: [String]?
    }

    private struct ResultsContainer: Decodable {
        let search: SearchBlock?
        let bl2seq: [SearchBlock]?
    }

    private struct SearchBlock: Decodable {
        let query_id: String?
        let query_title: String?
        let query_len: Int?
        let hits: [HitEntry]?
        let stat: StatEntry?
        let message: String?
    }

    private struct StatEntry: Decodable {
        let db_num: Int?
        let db_len: Int?
    }

    private struct HitEntry: Decodable {
        let num: Int?
        let description: [DescEntry]?
        let len: Int?
        let hsps: [HSPEntry]?
    }

    private struct DescEntry: Decodable {
        let id: String?
        let accession: String?
        let title: String?
        let taxid: Int?
        let sciname: String?
    }

    private struct HSPEntry: Decodable {
        let num: Int?
        let bit_score: Double?
        let score: Int?
        let evalue: Double?
        let identity: Int?
        let positive: Int?
        let gaps: Int?
        let align_len: Int?
        let query_from: Int?
        let query_to: Int?
        let query_strand: String?
        let query_frame: Int?
        let hit_from: Int?
        let hit_to: Int?
        let hit_strand: String?
        let hit_frame: Int?
        let qseq: String?
        let hseq: String?
        let midline: String?
    }

    public static func parse(
        data: Data,
        defaultProgram: BlastProgram,
        databaseLabel: String,
        isOnline: Bool,
        rid: String? = nil,
        webResultURL: URL? = nil
    ) throws -> [BlastQueryResult] {
        let root: Root
        do {
            root = try JSONDecoder().decode(Root.self, from: data)
        } catch {
            throw BlastError.decodingFailed(error.localizedDescription)
        }

        var queries: [BlastQueryResult] = []
        for entry in root.BlastOutput2 ?? [] {
            guard let report = entry.report, let res = report.results else { continue }
            let program = BlastProgram(rawValue: (report.program ?? "").lowercased()) ?? defaultProgram
            let version = report.version ?? program.rawValue.uppercased()
            let resolvedDB = databaseLabel.isEmpty ? (report.search_target?.db ?? "Local") : databaseLabel

            var blocks: [SearchBlock] = []
            if let s = res.search { blocks.append(s) }
            if let b = res.bl2seq { blocks.append(contentsOf: b) }

            for block in blocks {
                let hits: [BlastHit] = (block.hits ?? []).enumerated().map { idx, h in
                    let desc = h.description?.first
                    let rawSeqID = desc?.id ?? "Hit_\(idx + 1)"
                    let rawTitle = desc?.title ?? rawSeqID
                    let rawAcc = desc?.accession ?? ""
                    // 清理本地 makeblastdb 未加 -parse_seqids 时的合成编号 gnl|BL_ORD_ID|0 / 纯数字
                    let cleanAcc: String = {
                        if rawSeqID.hasPrefix("gnl|BL_ORD_ID|") || rawAcc.isEmpty || Int(rawAcc) != nil {
                            return rawTitle.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? rawSeqID
                        }
                        return rawAcc
                    }()
                    let hsps: [BlastHSP] = (h.hsps ?? []).enumerated().map { hIdx, sp in
                        BlastHSP(
                            num: sp.num ?? (hIdx + 1),
                            bitScore: sp.bit_score ?? 0,
                            rawScore: sp.score ?? 0,
                            evalue: sp.evalue ?? 10.0,
                            identity: sp.identity ?? 0,
                            positive: sp.positive,
                            gaps: sp.gaps ?? 0,
                            alignLen: sp.align_len ?? max(1, (sp.qseq ?? "").count),
                            queryFrom: sp.query_from ?? 1,
                            queryTo: sp.query_to ?? 1,
                            queryStrand: sp.query_strand,
                            queryFrame: sp.query_frame,
                            hitFrom: sp.hit_from ?? 1,
                            hitTo: sp.hit_to ?? 1,
                            hitStrand: sp.hit_strand,
                            hitFrame: sp.hit_frame,
                            qseq: sp.qseq ?? "",
                            hseq: sp.hseq ?? "",
                            midline: sp.midline ?? ""
                        )
                    }
                    return BlastHit(
                        num: h.num ?? (idx + 1),
                        accession: cleanAcc,
                        sequenceID: rawSeqID,
                        title: rawTitle,
                        length: h.len ?? 0,
                        taxID: desc?.taxid,
                        scientificName: desc?.sciname,
                        hsps: hsps
                    )
                }
                .sorted { lhs, rhs in
                    if lhs.maxScore != rhs.maxScore { return lhs.maxScore > rhs.maxScore }
                    return lhs.bestEValue < rhs.bestEValue
                }

                queries.append(BlastQueryResult(
                    queryID: block.query_id ?? "Query_\(queries.count + 1)",
                    queryTitle: block.query_title ?? (block.query_id ?? "Query"),
                    queryLength: block.query_len ?? 1,
                    program: program,
                    programVersion: version,
                    databaseLabel: resolvedDB,
                    isOnline: isOnline,
                    rid: rid,
                    webResultURL: webResultURL,
                    hits: hits,
                    searchMessage: block.message,
                    dbNumSequences: block.stat?.db_num,
                    dbTotalLength: block.stat?.db_len
                ))
            }
        }
        return queries
    }
}

// MARK: - NCBI BLAST XML 兼容回退解析器（FORMAT_TYPE=XML / -outfmt 5）

public enum BlastXMLParser {
    private final class Delegate: NSObject, XMLParserDelegate {
        var program = ""
        var version = ""
        var db = ""

        var queries: [BlastQueryResult] = []
        var defaultProgram: BlastProgram
        var databaseLabel: String
        var isOnline: Bool
        var rid: String?
        var webResultURL: URL?

        var curElement = ""
        var curText = ""

        var iterQueryID = ""
        var iterQueryDef = ""
        var iterQueryLen = 1
        var iterMessage: String?
        var iterHits: [BlastHit] = []

        var inHit = false
        var hitNum = 1
        var hitID = ""
        var hitDef = ""
        var hitAcc = ""
        var hitLen = 0
        var hitHSPs: [BlastHSP] = []

        var inHSP = false
        var hspNum = 1
        var hspBitScore = 0.0
        var hspScore = 0
        var hspEvalue = 10.0
        var hspQFrom = 1
        var hspQTo = 1
        var hspHFrom = 1
        var hspHTo = 1
        var hspQFrame: Int?
        var hspHFrame: Int?
        var hspIdentity = 0
        var hspPositive: Int?
        var hspGaps = 0
        var hspAlignLen = 1
        var hspQSeq = ""
        var hspHSeq = ""
        var hspMidline = ""

        init(defaultProgram: BlastProgram, databaseLabel: String, isOnline: Bool, rid: String?, webResultURL: URL?) {
            self.defaultProgram = defaultProgram
            self.databaseLabel = databaseLabel
            self.isOnline = isOnline
            self.rid = rid
            self.webResultURL = webResultURL
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            curElement = elementName
            curText = ""
            switch elementName {
            case "Iteration":
                iterQueryID = ""
                iterQueryDef = ""
                iterQueryLen = 1
                iterMessage = nil
                iterHits = []
            case "Hit":
                inHit = true
                hitNum = iterHits.count + 1
                hitID = ""
                hitDef = ""
                hitAcc = ""
                hitLen = 0
                hitHSPs = []
            case "Hsp":
                inHSP = true
                hspNum = hitHSPs.count + 1
                hspBitScore = 0
                hspScore = 0
                hspEvalue = 10
                hspQFrom = 1
                hspQTo = 1
                hspHFrom = 1
                hspHTo = 1
                hspQFrame = nil
                hspHFrame = nil
                hspIdentity = 0
                hspPositive = nil
                hspGaps = 0
                hspAlignLen = 1
                hspQSeq = ""
                hspHSeq = ""
                hspMidline = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            curText += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let val = curText.trimmingCharacters(in: .whitespacesAndNewlines)
            if inHSP {
                switch elementName {
                case "Hsp_num": hspNum = Int(val) ?? hspNum
                case "Hsp_bit-score": hspBitScore = Double(val) ?? 0
                case "Hsp_score": hspScore = Int(val) ?? 0
                case "Hsp_evalue": hspEvalue = Double(val) ?? 10
                case "Hsp_query-from": hspQFrom = Int(val) ?? 1
                case "Hsp_query-to": hspQTo = Int(val) ?? 1
                case "Hsp_hit-from": hspHFrom = Int(val) ?? 1
                case "Hsp_hit-to": hspHTo = Int(val) ?? 1
                case "Hsp_query-frame": hspQFrame = Int(val)
                case "Hsp_hit-frame": hspHFrame = Int(val)
                case "Hsp_identity": hspIdentity = Int(val) ?? 0
                case "Hsp_positive": hspPositive = Int(val)
                case "Hsp_gaps": hspGaps = Int(val) ?? 0
                case "Hsp_align-len": hspAlignLen = Int(val) ?? 1
                case "Hsp_qseq": hspQSeq = val
                case "Hsp_hseq": hspHSeq = val
                case "Hsp_midline": hspMidline = curText
                case "Hsp":
                    inHSP = false
                    hitHSPs.append(BlastHSP(
                        num: hspNum,
                        bitScore: hspBitScore,
                        rawScore: hspScore,
                        evalue: hspEvalue,
                        identity: hspIdentity,
                        positive: hspPositive,
                        gaps: hspGaps,
                        alignLen: hspAlignLen,
                        queryFrom: hspQFrom,
                        queryTo: hspQTo,
                        queryStrand: hspQTo >= hspQFrom ? "Plus" : "Minus",
                        queryFrame: hspQFrame,
                        hitFrom: hspHFrom,
                        hitTo: hspHTo,
                        hitStrand: hspHTo >= hspHFrom ? "Plus" : "Minus",
                        hitFrame: hspHFrame,
                        qseq: hspQSeq,
                        hseq: hspHSeq,
                        midline: hspMidline
                    ))
                default: break
                }
            } else if inHit {
                switch elementName {
                case "Hit_num": hitNum = Int(val) ?? hitNum
                case "Hit_id": hitID = val
                case "Hit_def": hitDef = val
                case "Hit_accession": hitAcc = val
                case "Hit_len": hitLen = Int(val) ?? 0
                case "Hit":
                    inHit = false
                    let cleanAcc = hitAcc.isEmpty ? (hitDef.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? hitID) : hitAcc
                    iterHits.append(BlastHit(
                        num: hitNum,
                        accession: cleanAcc,
                        sequenceID: hitID,
                        title: hitDef.isEmpty ? hitID : hitDef,
                        length: hitLen,
                        hsps: hitHSPs
                    ))
                default: break
                }
            } else {
                switch elementName {
                case "BlastOutput_program": program = val
                case "BlastOutput_version": version = val
                case "BlastOutput_db": db = val
                case "Iteration_query-ID": iterQueryID = val
                case "Iteration_query-def": iterQueryDef = val
                case "Iteration_query-len": iterQueryLen = Int(val) ?? 1
                case "Iteration_message": iterMessage = val
                case "Iteration":
                    let resolvedProg = BlastProgram(rawValue: program.lowercased()) ?? defaultProgram
                    let sortedHits = iterHits.sorted { ($0.maxScore, -$0.bestEValue) > ($1.maxScore, -$1.bestEValue) }
                    queries.append(BlastQueryResult(
                        queryID: iterQueryID.isEmpty ? "Query_\(queries.count + 1)" : iterQueryID,
                        queryTitle: iterQueryDef.isEmpty ? iterQueryID : iterQueryDef,
                        queryLength: iterQueryLen,
                        program: resolvedProg,
                        programVersion: version.isEmpty ? resolvedProg.rawValue.uppercased() : version,
                        databaseLabel: databaseLabel.isEmpty ? db : databaseLabel,
                        isOnline: isOnline,
                        rid: rid,
                        webResultURL: webResultURL,
                        hits: sortedHits,
                        searchMessage: iterMessage
                    ))
                default: break
                }
            }
            curText = ""
        }
    }

    public static func parse(
        data: Data,
        defaultProgram: BlastProgram,
        databaseLabel: String,
        isOnline: Bool,
        rid: String? = nil,
        webResultURL: URL? = nil
    ) throws -> [BlastQueryResult] {
        let delegate = Delegate(
            defaultProgram: defaultProgram,
            databaseLabel: databaseLabel,
            isOnline: isOnline,
            rid: rid,
            webResultURL: webResultURL
        )
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw BlastError.decodingFailed(parser.parserError?.localizedDescription ?? "Invalid BLAST XML")
        }
        return delegate.queries
    }
}

// MARK: - TSV / Pairwise 文本 / NCBI 风格 Graphic Summary 矢量 SVG 导出

public enum BlastExporter {
    public static func toTSV(queries: [BlastQueryResult]) -> String {
        let header = [
            "Query", "Subject_Accession", "Subject_Title", "Per_Ident", "Align_Len",
            "Gaps", "Query_Start", "Query_End", "Subject_Start", "Subject_End",
            "E_Value", "Bit_Score", "Query_Cover_Pct"
        ].joined(separator: "\t")

        var rows: [String] = [header]
        for q in queries {
            for hit in q.hits {
                let cov = String(format: "%.1f", hit.queryCoverPercent(queryLength: q.queryLength))
                for hsp in hit.hsps {
                    let row = [
                        cleanTSV(q.queryTitle),
                        cleanTSV(hit.accession),
                        cleanTSV(hit.title),
                        String(format: "%.2f", hsp.percentIdentity),
                        "\(hsp.alignLen)",
                        "\(hsp.gaps)",
                        "\(hsp.queryFrom)",
                        "\(hsp.queryTo)",
                        "\(hsp.hitFrom)",
                        "\(hsp.hitTo)",
                        hsp.formattedEValue,
                        String(format: "%.1f", hsp.bitScore),
                        cov
                    ].joined(separator: "\t")
                    rows.append(row)
                }
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }

    public static func toPairwiseText(queries: [BlastQueryResult]) -> String {
        var out: [String] = []
        for q in queries {
            out.append("========================================================================")
            out.append("\(q.programVersion)  |  Database: \(q.databaseLabel)")
            out.append("Query: \(q.queryTitle)  (Length = \(q.queryLength))")
            if let rid = q.rid { out.append("RID: \(rid)") }
            out.append("Hits: \(q.hits.count)")
            out.append("========================================================================\n")
            if q.hits.isEmpty {
                out.append(q.searchMessage ?? "No significant similarity found.\n")
                continue
            }
            for hit in q.hits {
                out.append(">\(hit.accession) \(hit.title)")
                out.append("Length=\(hit.length)  Max Score=\(String(format: "%.1f", hit.maxScore))  Query Cover=\(String(format: "%.0f%%", hit.queryCoverPercent(queryLength: q.queryLength)))  E-value=\(hit.formattedBestEValue)\n")
                for hsp in hit.hsps {
                    var stats = " Score = \(String(format: "%.1f", hsp.bitScore)) bits (\(hsp.rawScore)),  Expect = \(hsp.formattedEValue)\n"
                    stats += " Identities = \(hsp.identity)/\(hsp.alignLen) (\(String(format: "%.0f%%", hsp.percentIdentity)))"
                    if let pos = hsp.positive, let pct = hsp.percentPositive {
                        stats += ", Positives = \(pos)/\(hsp.alignLen) (\(String(format: "%.0f%%", pct)))"
                    }
                    stats += ", Gaps = \(hsp.gaps)/\(hsp.alignLen) (\(String(format: "%.0f%%", hsp.percentGaps)))"
                    if let qs = hsp.queryStrand, let hs = hsp.hitStrand {
                        stats += "\n Strand = \(qs)/\(hs)"
                    }
                    out.append(stats)
                    out.append("")
                    out.append(hsp.formattedPairwiseText())
                }
            }
        }
        return out.joined(separator: "\n")
    }

    private static func cleanTSV(_ s: String) -> String {
        s.replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

public enum BlastSVGExporter {
    public static func renderGraphicSummary(query: BlastQueryResult, width: Double = 980) -> String {
        let leftMargin = 200.0
        let rightMargin = 40.0
        let plotW = max(320.0, width - leftMargin - rightMargin)
        let qLen = max(1, query.queryLength)
        let displayHits = Array(query.hits.prefix(60))
        let rowH = 18.0
        let topY = 98.0
        let totalH = max(200.0, topY + Double(max(1, displayHits.count)) * rowH + 36.0)

        var svg: [String] = []
        svg.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        svg.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(width))\" height=\"\(Int(totalH))\" viewBox=\"0 0 \(Int(width)) \(Int(totalH))\">")
        svg.append("<rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>")
        svg.append("<style>text { font-family: Arial, -apple-system, BlinkMacSystemFont, sans-serif; }</style>")

        // 标题与 NCBI 5 档 Bit Score 图例
        svg.append("<text x=\"20\" y=\"24\" font-size=\"14\" font-weight=\"bold\" fill=\"#111827\">BLAST Graphic Summary: \(escapeXML(query.queryTitle)) (\(qLen) \(query.program.queryIsNucleic ? "bp" : "aa"))</text>")
        let legendW = plotW / 5.0
        for (idx, tier) in BlastScoreTier.allCases.enumerated() {
            let lx = leftMargin + Double(idx) * legendW
            svg.append("<rect x=\"\(fmt(lx))\" y=\"34\" width=\"\(fmt(legendW - 4))\" height=\"14\" rx=\"3\" fill=\"\(tier.hexColor)\"/>")
            svg.append("<text x=\"\(fmt(lx + (legendW - 4) / 2))\" y=\"44.5\" font-size=\"10\" font-weight=\"bold\" text-anchor=\"middle\" fill=\"#FFFFFF\">\(escapeXML(tier.legendLabel))</text>")
        }

        // Query 主红条与刻度
        svg.append("<text x=\"20\" y=\"76\" font-size=\"11\" font-weight=\"bold\" fill=\"#991B1B\">Query</text>")
        svg.append("<rect x=\"\(fmt(leftMargin))\" y=\"64\" width=\"\(fmt(plotW))\" height=\"12\" rx=\"3\" fill=\"#DC2626\"/>")
        let tickCount = 5
        for i in 0...tickCount {
            let pos = (i == 0) ? 1 : Int(round(Double(qLen) * Double(i) / Double(tickCount)))
            let tx = leftMargin + (Double(pos) / Double(qLen)) * plotW
            svg.append("<line x1=\"\(fmt(tx))\" y1=\"76\" x2=\"\(fmt(tx))\" y2=\"82\" stroke=\"#6B7280\" stroke-width=\"1\"/>")
            svg.append("<text x=\"\(fmt(tx))\" y=\"91\" font-size=\"9.5\" text-anchor=\"middle\" fill=\"#4B5563\">\(pos)</text>")
        }

        // 各 Hit 彩色得分条
        for (idx, hit) in displayHits.enumerated() {
            let y = topY + Double(idx) * rowH
            let label = escapeXML(String(hit.accession.prefix(24)))
            svg.append("<text x=\"20\" y=\"\(fmt(y + 10))\" font-size=\"10.5\" fill=\"#1F2937\">\(label)</text>")

            let intervals = hit.hsps.map { (min($0.queryFrom, $0.queryTo), max($0.queryFrom, $0.queryTo), $0.scoreTier.hexColor) }
            if let minQ = intervals.map(\.0).min(), let maxQ = intervals.map(\.1).max(), intervals.count > 1 {
                let cx1 = leftMargin + (Double(minQ - 1) / Double(qLen)) * plotW
                let cx2 = leftMargin + (Double(maxQ) / Double(qLen)) * plotW
                svg.append("<line x1=\"\(fmt(cx1))\" y1=\"\(fmt(y + 6))\" x2=\"\(fmt(cx2))\" y2=\"\(fmt(y + 6))\" stroke=\"#9CA3AF\" stroke-width=\"1.2\"/>")
            }
            for iv in intervals {
                let x1 = leftMargin + (Double(max(0, iv.0 - 1)) / Double(qLen)) * plotW
                let x2 = leftMargin + (Double(min(qLen, iv.1)) / Double(qLen)) * plotW
                let w = max(4.0, x2 - x1)
                svg.append("<rect x=\"\(fmt(x1))\" y=\"\(fmt(y + 1))\" width=\"\(fmt(w))\" height=\"10\" rx=\"2.5\" fill=\"\(iv.2)\"/>")
            }
        }

        svg.append("</svg>")
        return svg.joined(separator: "\n") + "\n"
    }

    private static func fmt(_ v: Double) -> String { String(format: "%.1f", v) }
    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
