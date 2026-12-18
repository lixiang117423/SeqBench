import Foundation

/// 侧边栏选中状态的持久化快照
public enum WorkspaceSelectionSnapshot: Codable, Hashable, Sendable {
    case welcome
    case sequence(UUID)
    case alignment(UUID)
    case tree(UUID)
}

/// 最近打开的命名工作区记录
public struct RecentWorkspaceEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let savedAt: Date
    public let sequenceCount: Int
    public let alignmentCount: Int
    public let treeCount: Int

    public init(
        path: String,
        name: String,
        savedAt: Date,
        sequenceCount: Int,
        alignmentCount: Int,
        treeCount: Int
    ) {
        self.path = path
        self.name = name
        self.savedAt = savedAt
        self.sequenceCount = sequenceCount
        self.alignmentCount = alignmentCount
        self.treeCount = treeCount
    }
}

/// SeqBench 完整工作区快照（支持自动会话恢复与便携式 `.seqbench` 项目文件）
public struct WorkspaceSnapshot: Codable, Sendable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let savedAt: Date
    public let workspaceName: String
    public let sequences: [SequenceRecord]
    public let alignments: [AlignmentResult]
    public let trees: [TreeResult]
    public let interProReportsByAlignment: [String: InterProWorkspaceReport]
    public let interProAnalysesBySequence: [String: InterProSequenceAnalysis]
    public let blastReportsByAlignment: [String: BlastReport]
    public let blastReportsBySequence: [String: BlastReport]
    public let hmmerReportsByAlignment: [String: HMMERReport]
    public let geneStructuresByAlignment: [String: GFF3ParseResult]
    public let provenanceEvents: [ProvenanceEvent]
    public let selection: WorkspaceSelectionSnapshot
    public let activeAlignmentTabRaw: String
    /// nil 表示原始核酸/蛋白视图；1/2/3 表示 DNA 原地翻译蛋白阅读框
    public let alignmentDisplayFrame: Int?
    public let alignmentGeneticCode: GeneticCodeTable
    public let openedFileMap: [String: WorkspaceSelectionSnapshot]

    public init(
        schemaVersion: Int = WorkspaceSnapshot.currentSchemaVersion,
        savedAt: Date = Date(),
        workspaceName: String = "",
        sequences: [SequenceRecord] = [],
        alignments: [AlignmentResult] = [],
        trees: [TreeResult] = [],
        interProReportsByAlignment: [String: InterProWorkspaceReport] = [:],
        interProAnalysesBySequence: [String: InterProSequenceAnalysis] = [:],
        blastReportsByAlignment: [String: BlastReport] = [:],
        blastReportsBySequence: [String: BlastReport] = [:],
        hmmerReportsByAlignment: [String: HMMERReport] = [:],
        geneStructuresByAlignment: [String: GFF3ParseResult] = [:],
        provenanceEvents: [ProvenanceEvent] = [],
        selection: WorkspaceSelectionSnapshot = .welcome,
        activeAlignmentTabRaw: String = "Editor",
        alignmentDisplayFrame: Int? = nil,
        alignmentGeneticCode: GeneticCodeTable = .standard,
        openedFileMap: [String: WorkspaceSelectionSnapshot] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.workspaceName = workspaceName
        self.sequences = sequences
        self.alignments = alignments
        self.trees = trees
        self.interProReportsByAlignment = interProReportsByAlignment
        self.interProAnalysesBySequence = interProAnalysesBySequence
        self.blastReportsByAlignment = blastReportsByAlignment
        self.blastReportsBySequence = blastReportsBySequence
        self.hmmerReportsByAlignment = hmmerReportsByAlignment
        self.geneStructuresByAlignment = geneStructuresByAlignment
        self.provenanceEvents = provenanceEvents
        self.selection = selection
        self.activeAlignmentTabRaw = activeAlignmentTabRaw
        self.alignmentDisplayFrame = alignmentDisplayFrame
        self.alignmentGeneticCode = alignmentGeneticCode
        self.openedFileMap = openedFileMap
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, savedAt, workspaceName, sequences, alignments, trees
        case interProReportsByAlignment, interProAnalysesBySequence
        case blastReportsByAlignment, blastReportsBySequence
        case hmmerReportsByAlignment, geneStructuresByAlignment, provenanceEvents
        case selection, activeAlignmentTabRaw, alignmentDisplayFrame, alignmentGeneticCode, openedFileMap
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
        self.workspaceName = try c.decodeIfPresent(String.self, forKey: .workspaceName) ?? ""
        self.sequences = try c.decodeIfPresent([SequenceRecord].self, forKey: .sequences) ?? []
        self.alignments = try c.decodeIfPresent([AlignmentResult].self, forKey: .alignments) ?? []
        self.trees = try c.decodeIfPresent([TreeResult].self, forKey: .trees) ?? []
        self.interProReportsByAlignment = try c.decodeIfPresent([String: InterProWorkspaceReport].self, forKey: .interProReportsByAlignment) ?? [:]
        self.interProAnalysesBySequence = try c.decodeIfPresent([String: InterProSequenceAnalysis].self, forKey: .interProAnalysesBySequence) ?? [:]
        self.blastReportsByAlignment = try c.decodeIfPresent([String: BlastReport].self, forKey: .blastReportsByAlignment) ?? [:]
        self.blastReportsBySequence = try c.decodeIfPresent([String: BlastReport].self, forKey: .blastReportsBySequence) ?? [:]
        self.hmmerReportsByAlignment = try c.decodeIfPresent([String: HMMERReport].self, forKey: .hmmerReportsByAlignment) ?? [:]
        self.geneStructuresByAlignment = try c.decodeIfPresent([String: GFF3ParseResult].self, forKey: .geneStructuresByAlignment) ?? [:]
        self.provenanceEvents = try c.decodeIfPresent([ProvenanceEvent].self, forKey: .provenanceEvents) ?? []
        self.selection = try c.decodeIfPresent(WorkspaceSelectionSnapshot.self, forKey: .selection) ?? .welcome
        self.activeAlignmentTabRaw = try c.decodeIfPresent(String.self, forKey: .activeAlignmentTabRaw) ?? "Editor"
        self.alignmentDisplayFrame = try c.decodeIfPresent(Int.self, forKey: .alignmentDisplayFrame)
        self.alignmentGeneticCode = try c.decodeIfPresent(GeneticCodeTable.self, forKey: .alignmentGeneticCode) ?? .standard
        self.openedFileMap = try c.decodeIfPresent([String: WorkspaceSelectionSnapshot].self, forKey: .openedFileMap) ?? [:]
    }

    public var isEmpty: Bool {
        sequences.isEmpty && alignments.isEmpty && trees.isEmpty
    }
}

/// `.seqbench` 工作区归档编解码器（zlib 压缩 + 魔数头 + 兼容纯 JSON 回退）
public enum WorkspaceArchiveCodec {
    private static let magicHeader = Data("SQBW01\n".utf8)

    public static func encode(_ snapshot: WorkspaceSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(snapshot)
        let compressed = try (jsonData as NSData).compressed(using: .zlib) as Data
        var out = Data(capacity: magicHeader.count + compressed.count)
        out.append(magicHeader)
        out.append(compressed)
        return out
    }

    public static func decode(_ data: Data) throws -> WorkspaceSnapshot {
        let jsonData: Data
        if data.starts(with: magicHeader) {
            let payload = data.dropFirst(magicHeader.count)
            jsonData = try (Data(payload) as NSData).decompressed(using: .zlib) as Data
        } else {
            jsonData = data
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WorkspaceSnapshot.self, from: jsonData)
    }

    /// 原子写入工作区归档文件（自动创建父目录，崩溃不损坏已有文件）
    public static func save(_ snapshot: WorkspaceSnapshot, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    /// 读取并解码工作区归档文件
    public static func load(from url: URL) throws -> WorkspaceSnapshot {
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    /// 默认自动保存会话路径：`~/Library/Application Support/SeqBench/last_session.seqbench`
    public static func defaultAutoSaveURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("SeqBench", isDirectory: true)
            .appendingPathComponent("last_session.seqbench")
    }
}
