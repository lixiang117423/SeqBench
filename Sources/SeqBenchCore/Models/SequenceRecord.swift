import Foundation

/// 序列分子类型
public enum SequenceType: String, Codable, CaseIterable, Sendable {
    case dna = "DNA"
    case rna = "RNA"
    case protein = "Protein"

    public var isNucleic: Bool {
        self == .dna || self == .rna
    }

    public var unitLabel: String {
        switch self {
        case .dna, .rna: return "bp"
        case .protein: return "aa"
        }
    }
}

/// 序列特征注释（1-based 闭区间）
public struct SequenceFeature: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var type: String
    public var label: String
    /// 1-based 起始坐标（闭区间）
    public var start: Int
    /// 1-based 终止坐标（闭区间）
    public var end: Int
    /// 链向：+1 表示正链，-1 表示负链
    public var strand: Int
    public var qualifiers: [String: String]

    public init(
        id: UUID = UUID(),
        type: String,
        label: String,
        start: Int,
        end: Int,
        strand: Int = 1,
        qualifiers: [String: String] = [:]
    ) {
        self.id = id
        self.type = type
        self.label = label
        self.start = min(start, end)
        self.end = max(start, end)
        self.strand = strand >= 0 ? 1 : -1
        self.qualifiers = qualifiers
    }

    public var length: Int {
        max(0, end - start + 1)
    }
}

/// 单条生物序列记录
public struct SequenceRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var description: String
    /// 清洗后的大写序列字符串（可包含 '-' 缺口或 '*' 终止符）
    public var rawSequence: String
    public var type: SequenceType
    public var features: [SequenceFeature]

    public init(
        id: UUID = UUID(),
        name: String,
        description: String = "",
        rawSequence: String,
        type: SequenceType? = nil,
        features: [SequenceFeature] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        let cleaned = SequenceRecord.cleanSequence(rawSequence)
        self.rawSequence = cleaned
        self.type = type ?? SequenceTypeDetector.detect(cleaned)
        self.features = features
    }

    /// 去除空白与数字并统一转为大写
    public static func cleanSequence(_ input: String) -> String {
        var out = String()
        out.reserveCapacity(input.count)
        for ch in input.uppercased() {
            if ch.isLetter || ch == "-" || ch == "*" || ch == "." {
                out.append(ch == "." ? "-" : ch)
            }
        }
        return out
    }

    public var length: Int {
        rawSequence.count
    }

    public var ungappedSequence: String {
        rawSequence.filter { $0 != "-" }
    }

    public var ungappedLength: Int {
        ungappedSequence.count
    }

    public var hasGaps: Bool {
        rawSequence.contains("-")
    }

    /// 计算核酸 GC 含量（0.0...1.0），忽略 N、缺口及其他简并字符
    public var gcContent: Double? {
        guard type.isNucleic else { return nil }
        var gc = 0
        var atgc = 0
        for ch in rawSequence {
            switch ch {
            case "G", "C":
                gc += 1
                atgc += 1
            case "A", "T", "U":
                atgc += 1
            default:
                break
            }
        }
        guard atgc > 0 else { return nil }
        return Double(gc) / Double(atgc)
    }

    /// 提取 1-based 闭区间子序列
    public func subsequence(start: Int, end: Int) -> String {
        let chars = Array(rawSequence)
        guard !chars.isEmpty else { return "" }
        let s = max(1, min(start, end)) - 1
        let e = min(chars.count, max(start, end)) - 1
        guard s <= e, s < chars.count else { return "" }
        return String(chars[s...e])
    }
}

/// 根据字符组成自动推断序列类型
public enum SequenceTypeDetector {
    private static let dnaCharset: Set<Character> = Set("ACGTNRYWSKMBDHV")
    private static let rnaCharset: Set<Character> = Set("ACGUNRYWSKMBDHV")

    public static func detect(_ raw: String) -> SequenceType {
        let letters = raw.uppercased().filter { $0.isLetter }
        guard !letters.isEmpty else { return .dna }

        let hasU = letters.contains("U")
        let hasT = letters.contains("T")

        if hasU && !hasT {
            let rnaCount = letters.filter { rnaCharset.contains($0) }.count
            if Double(rnaCount) / Double(letters.count) >= 0.90 {
                return .rna
            }
        }

        let dnaCount = letters.filter { dnaCharset.contains($0) }.count
        if Double(dnaCount) / Double(letters.count) >= 0.90 {
            return .dna
        }
        return .protein
    }
}
