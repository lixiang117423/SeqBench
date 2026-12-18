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
    public var rawSequence: String {
        didSet {
            let stats = Self.scanGapStats(rawSequence.utf8)
            self._ungappedLength = stats.ungapped
            self._hasGaps = stats.hasGaps
        }
    }
    public var type: SequenceType
    public var features: [SequenceFeature]

    private var _ungappedLength: Int
    private var _hasGaps: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case rawSequence
        case type
        case features
    }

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
        let stats = Self.scanGapStats(cleaned.utf8)
        self.rawSequence = cleaned
        self._ungappedLength = stats.ungapped
        self._hasGaps = stats.hasGaps
        self.type = type ?? SequenceTypeDetector.detect(cleaned)
        self.features = features
    }

    /// 供解析器与内部流程使用的零二次清洗快速构造器
    public init(
        id: UUID = UUID(),
        name: String,
        description: String = "",
        precleanedSequence: String,
        ungappedLength: Int,
        hasGaps: Bool,
        type: SequenceType? = nil,
        features: [SequenceFeature] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.rawSequence = precleanedSequence
        self._ungappedLength = ungappedLength
        self._hasGaps = hasGaps
        self.type = type ?? SequenceTypeDetector.detect(precleanedSequence)
        self.features = features
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.description = try container.decode(String.self, forKey: .description)
        let seq = try container.decode(String.self, forKey: .rawSequence)
        let stats = Self.scanGapStats(seq.utf8)
        self.rawSequence = seq
        self._ungappedLength = stats.ungapped
        self._hasGaps = stats.hasGaps
        self.type = try container.decode(SequenceType.self, forKey: .type)
        self.features = try container.decode([SequenceFeature].self, forKey: .features)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(description, forKey: .description)
        try container.encode(rawSequence, forKey: .rawSequence)
        try container.encode(type, forKey: .type)
        try container.encode(features, forKey: .features)
    }

    /// 单趟 UTF-8 扫描非缺口长度与缺口标记
    static func scanGapStats(_ utf8: String.UTF8View) -> (ungapped: Int, hasGaps: Bool) {
        if let result = utf8.withContiguousStorageIfAvailable({ buf -> (Int, Bool) in
            var gaps = 0
            for b in buf {
                if b == 45 { // '-'
                    gaps += 1
                }
            }
            return (buf.count - gaps, gaps > 0)
        }) {
            return result
        }
        var gaps = 0
        var total = 0
        for b in utf8 {
            total += 1
            if b == 45 {
                gaps += 1
            }
        }
        return (total - gaps, gaps > 0)
    }

    /// 去除空白与数字并统一转为大写（优先 ASCII UTF-8 单趟快速路径）
    public static func cleanSequence(_ input: String) -> String {
        let utf8 = input.utf8
        var out: [UInt8] = []
        out.reserveCapacity(utf8.count)
        var sawNonASCII = false

        for b in utf8 {
            if b >= 65 && b <= 90 { // A-Z
                out.append(b)
            } else if b >= 97 && b <= 122 { // a-z
                out.append(b &- 32)
            } else if b == 45 || b == 42 { // '-' or '*'
                out.append(b)
            } else if b == 46 { // '.'
                out.append(45)
            } else if b >= 128 {
                sawNonASCII = true
                break
            }
        }

        if !sawNonASCII {
            return String(decoding: out, as: UTF8.self)
        }

        // 罕见非 ASCII 字符回退至原 Character 路径
        var fallback = String()
        fallback.reserveCapacity(input.count)
        for ch in input.uppercased() {
            if ch.isLetter || ch == "-" || ch == "*" || ch == "." {
                fallback.append(ch == "." ? "-" : ch)
            }
        }
        return fallback
    }

    public var length: Int {
        rawSequence.utf8.count
    }

    public var ungappedSequence: String {
        if !_hasGaps { return rawSequence }
        var out: [UInt8] = []
        out.reserveCapacity(_ungappedLength)
        for b in rawSequence.utf8 where b != 45 {
            out.append(b)
        }
        return String(decoding: out, as: UTF8.self)
    }

    public var ungappedLength: Int {
        _ungappedLength
    }

    public var hasGaps: Bool {
        _hasGaps
    }

    /// 计算核酸 GC 含量（0.0...1.0），忽略 N、缺口及其他简并字符
    public var gcContent: Double? {
        guard type.isNucleic else { return nil }
        var gc = 0
        var atgc = 0
        for b in rawSequence.utf8 {
            switch b {
            case 71, 67: // G, C
                gc += 1
                atgc += 1
            case 65, 84, 85: // A, T, U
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
        let total = rawSequence.utf8.count
        guard total > 0 else { return "" }
        let s = max(1, min(start, end)) - 1
        let e = min(total, max(start, end)) - 1
        guard s <= e, s < total else { return "" }
        if let sub = rawSequence.utf8.withContiguousStorageIfAvailable({ buf -> String in
            let slice = buf[s...e]
            return String(decoding: slice, as: UTF8.self)
        }) {
            return sub
        }
        let chars = Array(rawSequence)
        let safeS = min(s, chars.count - 1)
        let safeE = min(e, chars.count - 1)
        guard safeS <= safeE else { return "" }
        return String(chars[safeS...safeE])
    }
}

/// 根据字符组成自动推断序列类型（26-bit ASCII 掩码快速采样）
public enum SequenceTypeDetector {
    // A,C,G,T,N,R,Y,W,S,K,M,B,D,H,V
    private static let dnaMask: UInt32 = {
        var m: UInt32 = 0
        for ch in "ACGTNRYWSKMBDHV".utf8 {
            m |= (1 << UInt32(ch - 65))
        }
        return m
    }()

    // A,C,G,U,N,R,Y,W,S,K,M,B,D,H,V
    private static let rnaMask: UInt32 = {
        var m: UInt32 = 0
        for ch in "ACGUNRYWSKMBDHV".utf8 {
            m |= (1 << UInt32(ch - 65))
        }
        return m
    }()

    public static func detect(utf8Bytes: UnsafeBufferPointer<UInt8>) -> SequenceType {
        let sampleLimit = 16_384
        var letterCount = 0
        var dnaCount = 0
        var rnaCount = 0
        var hasU = false
        var hasT = false

        for b in utf8Bytes {
            let upper: UInt8
            if b >= 65 && b <= 90 {
                upper = b
            } else if b >= 97 && b <= 122 {
                upper = b &- 32
            } else {
                continue
            }

            let bit: UInt32 = 1 &<< UInt32(upper &- 65)
            letterCount += 1
            if upper == 85 { hasU = true } // 'U'
            if upper == 84 { hasT = true } // 'T'
            if (dnaMask & bit) != 0 { dnaCount += 1 }
            if (rnaMask & bit) != 0 { rnaCount += 1 }

            if letterCount >= sampleLimit {
                break
            }
        }

        guard letterCount > 0 else { return .dna }

        if hasU && !hasT {
            if Double(rnaCount) / Double(letterCount) >= 0.90 {
                return .rna
            }
        }

        if Double(dnaCount) / Double(letterCount) >= 0.90 {
            return .dna
        }
        return .protein
    }

    public static func detect(_ raw: String) -> SequenceType {
        if let detected = raw.utf8.withContiguousStorageIfAvailable({ buf in
            detect(utf8Bytes: buf)
        }) {
            return detected
        }
        let bytes = Array(raw.utf8)
        return bytes.withUnsafeBufferPointer { detect(utf8Bytes: $0) }
    }
}
