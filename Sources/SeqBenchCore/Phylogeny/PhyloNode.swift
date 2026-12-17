import Foundation

/// 系统发育建树方法
public enum TreeMethod: String, CaseIterable, Identifiable, Codable, Sendable {
    case nj = "Neighbor-Joining (Built-in)"
    case bionj = "BioNJ (Built-in)"
    case upgma = "UPGMA (Built-in)"
    case wpgma = "WPGMA (Built-in)"
    case maximumParsimony = "Maximum Parsimony (Built-in)"
    case fastTree = "FastTree (Approx. ML)"
    case iqtree = "IQ-TREE (ML)"
    case raxmlNG = "RAxML-NG (ML)"

    public var id: String { rawValue }

    public var isBuiltIn: Bool {
        switch self {
        case .nj, .bionj, .upgma, .wpgma, .maximumParsimony:
            return true
        case .fastTree, .iqtree, .raxmlNG:
            return false
        }
    }

    public var usesDistanceModel: Bool {
        switch self {
        case .nj, .bionj, .upgma, .wpgma:
            return true
        case .maximumParsimony, .fastTree, .iqtree, .raxmlNG:
            return false
        }
    }

    public var supportsBootstrapPicker: Bool {
        switch self {
        case .nj, .bionj, .upgma, .wpgma, .maximumParsimony, .raxmlNG:
            return true
        case .fastTree, .iqtree:
            return false
        }
    }

    public var requiredToolName: String? {
        switch self {
        case .nj, .bionj, .upgma, .wpgma, .maximumParsimony:
            return nil
        case .fastTree:
            return "FastTree"
        case .iqtree:
            return "IQ-TREE"
        case .raxmlNG:
            return "RAxML-NG"
        }
    }

    public var shortSuffix: String {
        switch self {
        case .nj: return "NJ"
        case .bionj: return "BioNJ"
        case .upgma: return "UPGMA"
        case .wpgma: return "WPGMA"
        case .maximumParsimony: return "MP"
        case .fastTree: return "FastTree"
        case .iqtree: return "IQTREE"
        case .raxmlNG: return "RAxML"
        }
    }
}

/// FastTree 替代模型选项
public enum FastTreeModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "Auto (GTR / JTT)"
    case gtrCat = "GTR+CAT (DNA/RNA)"
    case jcCat = "JC+CAT (DNA/RNA)"
    case jttCat = "JTT+CAT (Protein)"
    case lgCat = "LG+CAT (Protein)"
    case wagCat = "WAG+CAT (Protein)"

    public var id: String { rawValue }

    public static func applicableCases(isNucleic: Bool) -> [FastTreeModel] {
        if isNucleic {
            return [.auto, .gtrCat, .jcCat]
        } else {
            return [.auto, .jttCat, .lgCat, .wagCat]
        }
    }
}

/// 系统发育树节点（值类型，便于 SwiftUI 状态更新与不可变树变换）
public struct PhyloNode: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var branchLength: Double?
    /// 内部节点支持率（0...1 或 0...100，取决于建树工具）
    public var support: Double?
    public var children: [PhyloNode]

    public init(
        id: UUID = UUID(),
        name: String = "",
        branchLength: Double? = nil,
        support: Double? = nil,
        children: [PhyloNode] = []
    ) {
        self.id = id
        self.name = name
        self.branchLength = branchLength
        self.support = support
        self.children = children
    }

    public var isLeaf: Bool {
        children.isEmpty
    }

    public var leafCount: Int {
        if isLeaf { return 1 }
        return children.reduce(0) { $0 + $1.leafCount }
    }

    public var leafNames: [String] {
        if isLeaf { return [name] }
        return children.flatMap(\.leafNames)
    }

    public var totalBranchLength: Double {
        let own = branchLength ?? 0.0
        return own + children.reduce(0.0) { $0 + $1.totalBranchLength }
    }

    public func contains(nodeID: UUID) -> Bool {
        if id == nodeID { return true }
        return children.contains { $0.contains(nodeID: nodeID) }
    }

    /// 递归替换叶节点名称（用于安全短 ID 还原）
    public func renamingLeaves(using map: [String: String]) -> PhyloNode {
        var copy = self
        if copy.isLeaf {
            if let mapped = map[copy.name] {
                copy.name = mapped
            }
        } else {
            copy.children = copy.children.map { $0.renamingLeaves(using: map) }
        }
        return copy
    }
}

/// 系统发育树分析结果
public struct TreeResult: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public let method: TreeMethod
    public let createdAt: Date
    public let sourceAlignmentID: UUID?
    public var root: PhyloNode
    public let originalRoot: PhyloNode
    public var newick: String
    public let commandLine: String
    public let stderrLog: String

    public init(
        id: UUID = UUID(),
        name: String,
        method: TreeMethod,
        createdAt: Date = Date(),
        sourceAlignmentID: UUID? = nil,
        root: PhyloNode,
        originalRoot: PhyloNode? = nil,
        newick: String? = nil,
        commandLine: String = "",
        stderrLog: String = ""
    ) {
        self.id = id
        self.name = name
        self.method = method
        self.createdAt = createdAt
        self.sourceAlignmentID = sourceAlignmentID
        self.root = root
        self.originalRoot = originalRoot ?? root
        self.newick = newick ?? NewickSerializer.serialize(root)
        self.commandLine = commandLine
        self.stderrLog = stderrLog
    }
}
