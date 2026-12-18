import Foundation

/// 支持的多序列比对引擎（含未比对原始多序列工作集状态）
public enum AlignmentEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case mafftAuto = "MAFFT (Auto)"
    case mafftLinsi = "MAFFT (L-INS-i)"
    case mafftGinsi = "MAFFT (G-INS-i)"
    case mafftEinsi = "MAFFT (E-INS-i)"
    case mafftFftns2 = "MAFFT (FFT-NS-2)"
    case muscle5 = "MUSCLE 5 (PPP)"
    case muscle5Super5 = "MUSCLE 5 (Super5)"
    case clustalOmega = "Clustal Omega"
    case builtInProgressive = "Built-in Progressive"
    case kalign = "Kalign 3"
    case unaligned = "Unaligned (Raw)"

    public var id: String { rawValue }

    public var isAlignedEngine: Bool {
        self != .unaligned
    }

    public var isBuiltIn: Bool {
        self == .builtInProgressive || self == .unaligned
    }

    /// 对应的外部命令行工具名（与 ToolDetector.probeAll 保持一致；内置引擎为 nil）
    public var requiredToolName: String? {
        switch self {
        case .mafftAuto, .mafftLinsi, .mafftGinsi, .mafftEinsi, .mafftFftns2:
            return "MAFFT"
        case .muscle5, .muscle5Super5:
            return "MUSCLE"
        case .clustalOmega:
            return "Clustal Omega"
        case .kalign:
            return "Kalign"
        case .builtInProgressive, .unaligned:
            return nil
        }
    }

    /// 可供用户触发比对的可执行引擎列表
    public static var runnableEngines: [AlignmentEngine] {
        [
            .mafftAuto,
            .mafftLinsi,
            .mafftGinsi,
            .mafftEinsi,
            .mafftFftns2,
            .muscle5,
            .muscle5Super5,
            .clustalOmega,
            .builtInProgressive,
            .kalign
        ]
    }
}

/// Sequence Logo 单列中单个残基的堆叠条目
public struct LogoLetter: Codable, Hashable, Sendable {
    public let symbol: String
    /// 相对全列序列数 N 的占比（含缺口权重，范围 0...1）
    public let frequency: Double
    /// 按 Schneider-Stephens 信息量计算的高度（单位：bits）
    public let bits: Double

    public var character: Character {
        symbol.first ?? "-"
    }

    public init(symbol: String, frequency: Double, bits: Double) {
        self.symbol = symbol
        self.frequency = frequency
        self.bits = bits
    }
}

/// Sequence Logo 单列信息量与残基堆叠分布（letters 按高度升序排列，最高字母位于栈顶）
public struct ColumnLogoProfile: Codable, Hashable, Sendable {
    public let totalBits: Double
    public let maxBits: Double
    /// 非缺口有效残基覆盖率（nValid / nSeq）
    public let occupancy: Double
    public let letters: [LogoLetter]

    public init(totalBits: Double, maxBits: Double, occupancy: Double, letters: [LogoLetter]) {
        self.totalBits = totalBits
        self.maxBits = maxBits
        self.occupancy = occupancy
        self.letters = letters
    }
}

/// 比对/多序列工作区高速检索命中结果
public struct AlignmentSearchHit: Hashable, Sendable {
    public let row: Int
    /// Motif 检索时返回 0-based 列区间，按名称检索时为 nil
    public let colRange: Range<Int>?

    public init(row: Int, colRange: Range<Int>? = nil) {
        self.row = row
        self.colRange = colRange
    }
}

/// 比对结果统计（众数一致序列、IUPAC 简并一致序列、逐列保守标记、分值与可选 SeqLogo 轮廓）
public struct AlignmentStatistics: Codable, Hashable, Sendable {
    public let alignmentLength: Int
    public let consensus: String
    /// 核酸列使用标准 IUPAC 简并碱基（R/Y/S/W/K/M/B/D/H/V/N），蛋白列与 consensus 一致
    public let iupacConsensus: String
    /// 每列是否 100% 全部序列完全一致且无缺口（用于区分保守彩色格与变异白底框）
    public let isColumnConserved: [Bool]
    /// 每列非缺口主残基占比（0.0...1.0）
    public let conservationScores: [Double]
    /// Clustal 风格每列保守度符号（'*' / ':' / '.' / ' '）
    public let clustalSymbols: String
    public let identicalColumns: Int
    public let variableColumns: Int
    /// 逐列 Sequence Logo 信息量与频率堆叠数据（默认按需延迟计算，避免大文件开盘分配）
    public let logoColumns: [ColumnLogoProfile]

    public var identityPercentage: Double {
        guard alignmentLength > 0 else { return 0 }
        return Double(identicalColumns) / Double(alignmentLength) * 100.0
    }
}

/// 多序列比对 / 多序列编辑工作集结果
public struct AlignmentResult: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    /// 内部修订版本号（不参与 JSON 序列化），用于视图层 O(1) 变更检测
    public let revision: UUID
    public var name: String
    public let engine: AlignmentEngine
    public let createdAt: Date
    public let sequenceType: SequenceType
    public var sequences: [SequenceRecord]
    public let commandLine: String
    public let stderrLog: String
    public let statistics: AlignmentStatistics

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case engine
        case createdAt
        case sequenceType
        case sequences
        case commandLine
        case stderrLog
        case statistics
    }

    public init(
        id: UUID = UUID(),
        name: String,
        engine: AlignmentEngine,
        createdAt: Date = Date(),
        sequenceType: SequenceType,
        sequences: [SequenceRecord],
        commandLine: String = "",
        stderrLog: String = ""
    ) {
        self.id = id
        self.revision = UUID()
        self.name = name
        self.engine = engine
        self.createdAt = createdAt
        self.sequenceType = sequenceType
        self.sequences = sequences
        self.commandLine = commandLine
        self.stderrLog = stderrLog
        self.statistics = AlignmentStatsCalculator.compute(sequences: sequences, type: sequenceType, includeLogo: false)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.revision = UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.engine = try container.decode(AlignmentEngine.self, forKey: .engine)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.sequenceType = try container.decode(SequenceType.self, forKey: .sequenceType)
        self.sequences = try container.decode([SequenceRecord].self, forKey: .sequences)
        self.commandLine = try container.decode(String.self, forKey: .commandLine)
        self.stderrLog = try container.decode(String.self, forKey: .stderrLog)
        self.statistics = try container.decode(AlignmentStatistics.self, forKey: .statistics)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(engine, forKey: .engine)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(sequenceType, forKey: .sequenceType)
        try container.encode(sequences, forKey: .sequences)
        try container.encode(commandLine, forKey: .commandLine)
        try container.encode(stderrLog, forKey: .stderrLog)
        try container.encode(statistics, forKey: .statistics)
    }

    public var alignmentLength: Int { statistics.alignmentLength }
    public var consensus: String { statistics.consensus }
    public var iupacConsensus: String { statistics.iupacConsensus }
    public var isColumnConserved: [Bool] { statistics.isColumnConserved }
    public var conservationScores: [Double] { statistics.conservationScores }
    public var clustalSymbols: [Character] { Array(statistics.clustalSymbols) }
    public var isUnaligned: Bool { engine == .unaligned }

    /// 全量 SeqLogo 轮廓（若初始化时未预计算则按需计算，保持 API 与单测 100% 兼容）
    public var logoColumns: [ColumnLogoProfile] {
        if !statistics.logoColumns.isEmpty || alignmentLength == 0 {
            return statistics.logoColumns
        }
        return AlignmentStatsCalculator.computeLogoColumns(sequences: sequences, type: sequenceType)
    }

    /// 按需计算单列 Sequence Logo 轮廓（供画布视口渲染零预分配使用）
    public func logoProfile(at column: Int) -> ColumnLogoProfile {
        if column >= 0 && column < statistics.logoColumns.count {
            return statistics.logoColumns[column]
        }
        return AlignmentStatsCalculator.computeLogoProfile(sequences: sequences, column: column, type: sequenceType)
    }

    /// 按序列名称高速检索（支持 `#行号` 1-based 直跳；ASCII 零 Foundation 忽略大小写子串匹配）
    public func searchByName(_ query: String) -> [AlignmentSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sequences.isEmpty else { return [] }

        // 支持 "#9520" 直接跳转到第 9520 行（1-based）
        if trimmed.hasPrefix("#"), let lineNum = Int(trimmed.dropFirst()), lineNum >= 1 {
            let idx = min(sequences.count - 1, lineNum - 1)
            return [AlignmentSearchHit(row: idx, colRange: nil)]
        }

        let needleBytes = Array(trimmed.utf8)
        let isPureASCII = needleBytes.allSatisfy { $0 < 128 }
        if !isPureASCII {
            var hits: [AlignmentSearchHit] = []
            for (idx, seq) in sequences.enumerated() {
                if seq.name.localizedCaseInsensitiveContains(trimmed) ||
                    (!seq.description.isEmpty && seq.description.localizedCaseInsensitiveContains(trimmed)) {
                    hits.append(AlignmentSearchHit(row: idx, colRange: nil))
                }
            }
            return hits
        }

        let lowerNeedle: [UInt8] = needleBytes.map { ($0 >= 65 && $0 <= 90) ? ($0 &+ 32) : $0 }
        var hits: [AlignmentSearchHit] = []
        lowerNeedle.withUnsafeBufferPointer { nBuf in
            guard let nPtr = nBuf.baseAddress else { return }
            let nLen = nBuf.count
            for idx in 0..<sequences.count {
                let seq = sequences[idx]
                if Self.asciiCaseInsensitiveContains(seq.name, needle: nPtr, needleCount: nLen) ||
                    (!seq.description.isEmpty && Self.asciiCaseInsensitiveContains(seq.description, needle: nPtr, needleCount: nLen)) {
                    hits.append(AlignmentSearchHit(row: idx, colRange: nil))
                }
            }
        }
        return hits
    }

    /// 按序列基序（Motif）高速检索（忽略大小写，上限 maxHits 条防大文件内存爆炸）
    public func searchByMotif(_ query: String, maxHits: Int = 5_000) -> [AlignmentSearchHit] {
        let cleaned = SequenceRecord.cleanSequence(query)
        let needleBytes = Array(cleaned.utf8)
        let nLen = needleBytes.count
        guard nLen > 0, !sequences.isEmpty, maxHits > 0 else { return [] }

        var hits: [AlignmentSearchHit] = []
        hits.reserveCapacity(min(256, maxHits))
        let firstByte = needleBytes[0]

        needleBytes.withUnsafeBufferPointer { nBuf in
            guard let nPtr = nBuf.baseAddress else { return }
            outer: for row in 0..<sequences.count {
                let utf8 = sequences[row].rawSequence.utf8
                guard utf8.count >= nLen else { continue }

                let scan: (UnsafeBufferPointer<UInt8>) -> Bool = { hBuf in
                    guard let hPtr = hBuf.baseAddress else { return false }
                    let limit = hBuf.count - nLen
                    var i = 0
                    while i <= limit {
                        if hPtr[i] == firstByte {
                            var matched = true
                            var j = 1
                            while j < nLen {
                                if hPtr[i &+ j] != nPtr[j] {
                                    matched = false
                                    break
                                }
                                j &+= 1
                            }
                            if matched {
                                hits.append(AlignmentSearchHit(row: row, colRange: i..<(i + nLen)))
                                if hits.count >= maxHits { return true }
                            }
                        }
                        i &+= 1
                    }
                    return false
                }

                var hitLimit = false
                if let res = utf8.withContiguousStorageIfAvailable({ scan($0) }) {
                    hitLimit = res
                } else {
                    let arr = Array(utf8)
                    hitLimit = arr.withUnsafeBufferPointer { scan($0) }
                }
                if hitLimit { break outer }
            }
        }
        return hits
    }

    @inline(__always)
    private static func asciiCaseInsensitiveContains(
        _ haystack: String,
        needle nPtr: UnsafePointer<UInt8>,
        needleCount nLen: Int
    ) -> Bool {
        let utf8 = haystack.utf8
        guard utf8.count >= nLen else { return false }
        let first = nPtr[0]

        @inline(__always)
        func toLower(_ b: UInt8) -> UInt8 {
            (b >= 65 && b <= 90) ? (b &+ 32) : b
        }

        let scan: (UnsafeBufferPointer<UInt8>) -> Bool = { hBuf in
            guard let hPtr = hBuf.baseAddress else { return false }
            let limit = hBuf.count - nLen
            var i = 0
            while i <= limit {
                if toLower(hPtr[i]) == first {
                    var ok = true
                    var j = 1
                    while j < nLen {
                        if toLower(hPtr[i &+ j]) != nPtr[j] {
                            ok = false
                            break
                        }
                        j &+= 1
                    }
                    if ok { return true }
                }
                i &+= 1
            }
            return false
        }

        if let res = utf8.withContiguousStorageIfAvailable({ scan($0) }) {
            return res
        }
        let arr = Array(utf8)
        return arr.withUnsafeBufferPointer { scan($0) }
    }

    /// 计算第 row 条序列截至 0-based 列 upToColumn（含）的非缺口累计残基数
    public func ungappedEndPosition(row: Int, upToColumn: Int) -> Int {
        guard row >= 0, row < sequences.count, upToColumn >= 0 else { return 0 }
        let utf8 = sequences[row].rawSequence.utf8
        let rowLen = utf8.count
        guard rowLen > 0 else { return 0 }
        let limit = min(upToColumn, rowLen - 1)
        if let res = utf8.withContiguousStorageIfAvailable({ buf -> Int in
            var count = 0
            for i in 0...limit {
                if buf[i] != 45 { // '-'
                    count += 1
                }
            }
            return count
        }) {
            return res
        }
        var count = 0
        var idx = 0
        for b in utf8 {
            if idx > limit { break }
            if b != 45 { count += 1 }
            idx += 1
        }
        return count
    }

    /// 将多条原始序列（长度可不等）组装为可直接进入 Editor 视图的工作集
    /// 小中型集（<= 2M 格）实体右补 '-'，超大集采用虚拟右补以零内存开销秒开
    public static func unalignedWorkspace(
        id: UUID = UUID(),
        name: String,
        sequences: [SequenceRecord]
    ) -> AlignmentResult {
        var maxLen = 0
        var allEqual = true
        var hasAnyGap = false
        for (i, seq) in sequences.enumerated() {
            let len = seq.length
            if i == 0 {
                maxLen = len
            } else {
                if len != maxLen { allEqual = false }
                if len > maxLen { maxLen = len }
            }
            if seq.hasGaps { hasAnyGap = true }
        }

        let inferredEngine: AlignmentEngine = (allEqual && hasAnyGap && sequences.count >= 2) ? .mafftAuto : .unaligned
        let totalCells = Int64(sequences.count) * Int64(maxLen)

        let prepared: [SequenceRecord]
        if allEqual || totalCells > 2_000_000 {
            // 已等长或超大工作集：跳过尾部 '-' 实体化（渲染/统计/矩阵/导出均支持虚拟右补齐）
            prepared = sequences
        } else {
            prepared = sequences.map { rec -> SequenceRecord in
                let padCount = max(0, maxLen - rec.length)
                if padCount == 0 { return rec }
                return SequenceRecord(
                    id: rec.id,
                    name: rec.name,
                    description: rec.description,
                    precleanedSequence: rec.rawSequence + String(repeating: "-", count: padCount),
                    ungappedLength: rec.ungappedLength,
                    hasGaps: true,
                    type: rec.type,
                    features: rec.features
                )
            }
        }
        let seqType = sequences.first?.type ?? .dna
        return AlignmentResult(
            id: id,
            name: name,
            engine: inferredEngine,
            sequenceType: seqType,
            sequences: prepared
        )
    }

    /// 将核酸比对按 3 列密码子步长原地翻译为等长蛋白比对视图（供 Mode DNA ↔ AA 切换）
    public func translatedToProtein(
        frame: Int = 1,
        table: GeneticCodeTable = .standard
    ) -> AlignmentResult {
        guard sequenceType.isNucleic else { return self }
        let offset = max(0, min(2, frame - 1))
        let totalCols = alignmentLength
        guard totalCols >= offset + 3 else {
            return AlignmentResult(
                id: id,
                name: name,
                engine: engine,
                createdAt: createdAt,
                sequenceType: .protein,
                sequences: sequences.map {
                    SequenceRecord(
                        id: $0.id,
                        name: $0.name,
                        description: $0.description,
                        precleanedSequence: "",
                        ungappedLength: 0,
                        hasGaps: false,
                        type: .protein
                    )
                },
                commandLine: commandLine,
                stderrLog: stderrLog
            )
        }

        let codonCount = (totalCols - offset) / 3
        let dash: UInt8 = 45
        let xByte: UInt8 = 88

        let translatedSeqs: [SequenceRecord] = sequences.map { rec in
            var aaBytes: [UInt8] = []
            aaBytes.reserveCapacity(codonCount)
            var gapCount = 0

            let translateFromBuffer: (UnsafeBufferPointer<UInt8>) -> Void = { buf in
                let len = buf.count
                for c in 0..<codonCount {
                    let i = offset + c * 3
                    let b0: UInt8 = i < len ? buf[i] : dash
                    let b1: UInt8 = (i + 1) < len ? buf[i + 1] : dash
                    let b2: UInt8 = (i + 2) < len ? buf[i + 2] : dash
                    if b0 == dash && b1 == dash && b2 == dash {
                        aaBytes.append(dash)
                        gapCount += 1
                    } else if b0 == dash || b1 == dash || b2 == dash {
                        aaBytes.append(xByte)
                    } else {
                        let codon = String(decoding: [b0, b1, b2], as: UTF8.self)
                        let aa = table.translateCodon(codon)
                        let aaByte = aa.utf8.first ?? xByte
                        aaBytes.append(aaByte)
                        if aaByte == dash { gapCount += 1 }
                    }
                }
            }

            if rec.rawSequence.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
                translateFromBuffer(buf)
                return true
            }) == nil {
                let arr = Array(rec.rawSequence.utf8)
                arr.withUnsafeBufferPointer { translateFromBuffer($0) }
            }

            return SequenceRecord(
                id: rec.id,
                name: rec.name,
                description: rec.description,
                precleanedSequence: String(decoding: aaBytes, as: UTF8.self),
                ungappedLength: aaBytes.count - gapCount,
                hasGaps: gapCount > 0,
                type: .protein,
                features: rec.features
            )
        }

        return AlignmentResult(
            id: id,
            name: name,
            engine: engine,
            createdAt: createdAt,
            sequenceType: .protein,
            sequences: translatedSeqs,
            commandLine: commandLine,
            stderrLog: stderrLog
        )
    }
}

/// 高性能 L1 分块 UTF-8 比对统计与按需 SeqLogo 计算器
public enum AlignmentStatsCalculator {
    private static func letterMask(_ letters: String) -> UInt32 {
        var m: UInt32 = 0
        for b in letters.utf8 where b >= 65 && b <= 90 {
            m |= (1 << UInt32(b - 65))
        }
        return m
    }

    private static let strongProteinGroupMasks: [UInt32] = [
        "STA", "NEQK", "NHQK", "NDEQ", "QHRK", "MILV", "MILF", "HY", "FYW"
    ].map(letterMask)

    private static let weakProteinGroupMasks: [UInt32] = [
        "CSA", "ATV", "SAG", "STNK", "STPA", "SGND", "SNDEQK",
        "NDEQHK", "NEQHRK", "FVLIM", "HFY"
    ].map(letterMask)

    private static let standardNucleicMask: UInt32 = letterMask("ACGTU")
    private static let standardProteinMask: UInt32 = letterMask("ACDEFGHIKLMNPQRSTVWY")

    /// 4-bit (A=1, C=2, G=4, T=8) -> IUPAC ASCII 查表
    private static let iupacTable: [UInt8] = Array("-ACMGRSVTWYHKDBN".utf8)

    /// 26 字母槽 (0...25) 对应的 4-bit 核酸掩码
    private static let letterToNucleic4Bit: [UInt8] = {
        var tbl = [UInt8](repeating: 15, count: 28)
        tbl[0]  = 1       // A
        tbl[2]  = 2       // C
        tbl[6]  = 4       // G
        tbl[19] = 8       // T
        tbl[20] = 8       // U
        tbl[17] = 1 | 4   // R
        tbl[24] = 2 | 8   // Y
        tbl[18] = 4 | 2   // S
        tbl[22] = 1 | 8   // W
        tbl[10] = 4 | 8   // K
        tbl[12] = 1 | 2   // M
        tbl[1]  = 2 | 4 | 8 // B
        tbl[3]  = 1 | 4 | 8 // D
        tbl[7]  = 1 | 2 | 8 // H
        tbl[21] = 1 | 2 | 4 // V
        return tbl
    }()

    /// 将槽索引 (0...26) 映射回 ASCII 字节
    @inline(__always)
    private static func slotToByte(_ slot: Int) -> UInt8 {
        if slot < 26 { return UInt8(65 + slot) }
        if slot == 26 { return 42 } // '*'
        return 63 // '?'
    }

    public static func compute(
        sequences: [SequenceRecord],
        type: SequenceType,
        includeLogo: Bool = false
    ) -> AlignmentStatistics {
        guard !sequences.isEmpty else {
            return AlignmentStatistics(
                alignmentLength: 0,
                consensus: "",
                iupacConsensus: "",
                isColumnConserved: [],
                conservationScores: [],
                clustalSymbols: "",
                identicalColumns: 0,
                variableColumns: 0,
                logoColumns: []
            )
        }

        let nSeq = sequences.count
        var rowLengths = [Int](repeating: 0, count: nSeq)
        var maxLen = 0
        for row in 0..<nSeq {
            let len = sequences[row].rawSequence.utf8.count
            rowLengths[row] = len
            if len > maxLen { maxLen = len }
        }

        guard maxLen > 0 else {
            return AlignmentStatistics(
                alignmentLength: 0,
                consensus: "",
                iupacConsensus: "",
                isColumnConserved: [],
                conservationScores: [],
                clustalSymbols: "",
                identicalColumns: 0,
                variableColumns: 0,
                logoColumns: []
            )
        }

        let isNucleic = type.isNucleic
        let maxBits = isNucleic ? log2(4.0) : log2(20.0)
        let validLogoMask = isNucleic ? standardNucleicMask : standardProteinMask
        let invNSeq = 1.0 / Double(nSeq)

        var consensusBytes = [UInt8](repeating: 45, count: maxLen)
        var iupacBytes = [UInt8](repeating: 45, count: maxLen)
        var conservedFlags = [Bool](repeating: false, count: maxLen)
        var scores = [Double](repeating: 0.0, count: maxLen)
        var symbolBytes = [UInt8](repeating: 32, count: maxLen)
        var logoCols: [ColumnLogoProfile] = []
        if includeLogo {
            logoCols.reserveCapacity(maxLen)
        }
        var identicalCols = 0

        // L1 缓存友好分块（256 列 × 32 槽 × 4B = 32 KB）
        let tileWidth = 256
        var tileCounts = [Int32](repeating: 0, count: tileWidth * 32)
        var tileNonGap = [Int32](repeating: 0, count: tileWidth)
        var tileBitmask = [UInt32](repeating: 0, count: tileWidth)
        let dash: UInt8 = 45

        // 对极少数非连续 UTF-8 字符串按需缓存（通常为空字典）
        var fallbackRowBytes: [Int: [UInt8]] = [:]
        // 维护仍未结束的活跃行索引列表（针对不等长基因组文件，长尾部可省去数千万次空行检查）
        var activeRows = Array(0..<nSeq)

        var colStart = 0
        while colStart < maxLen {
            let colEnd = min(colStart + tileWidth, maxLen)
            let tileLen = colEnd - colStart

            // 剔除已到达末尾的短序列行
            if colStart > 0 && activeRows.count > 64 {
                activeRows.removeAll { rowLengths[$0] <= colStart }
            }

            tileCounts.withUnsafeMutableBufferPointer { buf in
                buf.baseAddress?.initialize(repeating: 0, count: tileLen * 32)
            }
            tileNonGap.withUnsafeMutableBufferPointer { buf in
                buf.baseAddress?.initialize(repeating: 0, count: tileLen)
            }
            tileBitmask.withUnsafeMutableBufferPointer { buf in
                buf.baseAddress?.initialize(repeating: 0, count: tileLen)
            }

            tileCounts.withUnsafeMutableBufferPointer { countsBuf in
                tileNonGap.withUnsafeMutableBufferPointer { nonGapBuf in
                    tileBitmask.withUnsafeMutableBufferPointer { maskBuf in
                        guard let cPtr = countsBuf.baseAddress,
                              let ngPtr = nonGapBuf.baseAddress,
                              let mPtr = maskBuf.baseAddress else { return }

                        for row in activeRows {
                            let rowLen = rowLengths[row]
                            if colStart >= rowLen { continue }
                            let rowEnd = min(colEnd, rowLen)

                            let scanned = sequences[row].rawSequence.utf8.withContiguousStorageIfAvailable { rowBuf -> Bool in
                                guard let rPtr = rowBuf.baseAddress else { return true }
                                var c = colStart
                                while c < rowEnd {
                                    let b = rPtr[c]
                                    if b != dash {
                                        let local = c &- colStart
                                        let slot: Int
                                        if b >= 65 && b <= 90 {
                                            slot = Int(b &- 65)
                                        } else if b == 42 {
                                            slot = 26
                                        } else {
                                            slot = 27
                                        }
                                        cPtr[(local &<< 5) | slot] &+= 1
                                        ngPtr[local] &+= 1
                                        mPtr[local] |= (1 &<< UInt32(slot))
                                    }
                                    c &+= 1
                                }
                                return true
                            }

                            if scanned == nil {
                                let arr: [UInt8]
                                if let cached = fallbackRowBytes[row] {
                                    arr = cached
                                } else {
                                    let materialized = Array(sequences[row].rawSequence.utf8)
                                    fallbackRowBytes[row] = materialized
                                    arr = materialized
                                }
                                arr.withUnsafeBufferPointer { rowBuf in
                                    guard let rPtr = rowBuf.baseAddress else { return }
                                    var c = colStart
                                    while c < rowEnd {
                                        let b = rPtr[c]
                                        if b != dash {
                                            let local = c &- colStart
                                            let slot: Int
                                            if b >= 65 && b <= 90 {
                                                slot = Int(b &- 65)
                                            } else if b == 42 {
                                                slot = 26
                                            } else {
                                                slot = 27
                                            }
                                            cPtr[(local &<< 5) | slot] &+= 1
                                            ngPtr[local] &+= 1
                                            mPtr[local] |= (1 &<< UInt32(slot))
                                        }
                                        c &+= 1
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 汇总本块每一列统计
            for local in 0..<tileLen {
                let globalCol = colStart + local
                let nonGap = Int(tileNonGap[local])
                if nonGap == 0 {
                    if includeLogo {
                        logoCols.append(ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: []))
                    }
                    continue
                }

                let mask = tileBitmask[local]
                let baseIdx = local &<< 5

                // 寻找众数（并列时按 ASCII 升序优先：'*' (42) 先于 'A'...'Z' (65...90)）
                var bestCount: Int32 = -1
                var bestByte: UInt8 = 45
                if (mask & (1 &<< 26)) != 0 {
                    let cnt = tileCounts[baseIdx | 26]
                    if cnt > bestCount {
                        bestCount = cnt
                        bestByte = 42
                    }
                }
                var iterMask = mask & 0x03FF_FFFF // bits 0...25 (A...Z)
                while iterMask != 0 {
                    let slot = iterMask.trailingZeroBitCount
                    iterMask &= iterMask &- 1
                    let cnt = tileCounts[baseIdx | slot]
                    if cnt > bestCount {
                        bestCount = cnt
                        bestByte = UInt8(65 + slot)
                    }
                }
                if (mask & (1 &<< 27)) != 0 {
                    let cnt = tileCounts[baseIdx | 27]
                    if cnt > bestCount {
                        bestCount = cnt
                        bestByte = 63
                    }
                }

                let score = Double(bestCount) * invNSeq
                let isFullyConserved = (nonGap == nSeq && mask.nonzeroBitCount == 1)

                consensusBytes[globalCol] = bestByte
                conservedFlags[globalCol] = isFullyConserved
                scores[globalCol] = score

                if isNucleic {
                    var nuc4: UInt8 = 0
                    var nm = mask
                    while nm != 0 {
                        let slot = nm.trailingZeroBitCount
                        nm &= nm &- 1
                        nuc4 |= letterToNucleic4Bit[slot]
                    }
                    iupacBytes[globalCol] = iupacTable[Int(nuc4)]
                } else {
                    iupacBytes[globalCol] = bestByte
                }

                if isFullyConserved {
                    identicalCols += 1
                    symbolBytes[globalCol] = 42 // '*'
                } else if !isNucleic && nonGap == nSeq {
                    let hasNonLetter = (mask & ~UInt32(0x03FF_FFFF)) != 0
                    if !hasNonLetter && strongProteinGroupMasks.contains(where: { (mask & ~$0) == 0 }) {
                        symbolBytes[globalCol] = 58 // ':'
                    } else if !hasNonLetter && weakProteinGroupMasks.contains(where: { (mask & ~$0) == 0 }) {
                        symbolBytes[globalCol] = 46 // '.'
                    } else {
                        symbolBytes[globalCol] = 32 // ' '
                    }
                } else if score >= 0.8 {
                    symbolBytes[globalCol] = 58 // ':'
                } else if score >= 0.5 {
                    symbolBytes[globalCol] = 46 // '.'
                } else {
                    symbolBytes[globalCol] = 32 // ' '
                }

                if includeLogo {
                    logoCols.append(buildLogoProfile(
                        counts: tileCounts,
                        baseIdx: baseIdx,
                        logoMask: mask & validLogoMask,
                        nSeq: nSeq,
                        maxBits: maxBits
                    ))
                }
            }

            colStart = colEnd
        }

        return AlignmentStatistics(
            alignmentLength: maxLen,
            consensus: String(decoding: consensusBytes, as: UTF8.self),
            iupacConsensus: String(decoding: iupacBytes, as: UTF8.self),
            isColumnConserved: conservedFlags,
            conservationScores: scores,
            clustalSymbols: String(decoding: symbolBytes, as: UTF8.self),
            identicalColumns: identicalCols,
            variableColumns: max(0, maxLen - identicalCols),
            logoColumns: logoCols
        )
    }

    /// 单列按需 SeqLogo 轮廓计算（O(nSeq)，零中间字典）
    public static func computeLogoProfile(
        sequences: [SequenceRecord],
        column: Int,
        type: SequenceType
    ) -> ColumnLogoProfile {
        let isNucleic = type.isNucleic
        let maxBits = isNucleic ? log2(4.0) : log2(20.0)
        let nSeq = sequences.count
        guard nSeq > 0, column >= 0 else {
            return ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: [])
        }

        let validLogoMask = isNucleic ? standardNucleicMask : standardProteinMask
        var counts = [Int32](repeating: 0, count: 26)
        var presentMask: UInt32 = 0

        for row in 0..<nSeq {
            let utf8 = sequences[row].rawSequence.utf8
            guard column < utf8.count else { continue }
            let b: UInt8
            if let fast = utf8.withContiguousStorageIfAvailable({ $0[column] }) {
                b = fast
            } else {
                b = utf8[utf8.index(utf8.startIndex, offsetBy: column)]
            }
            if b >= 65 && b <= 90 {
                let slot = Int(b &- 65)
                let bit: UInt32 = 1 &<< UInt32(slot)
                if (validLogoMask & bit) != 0 {
                    counts[slot] &+= 1
                    presentMask |= bit
                }
            }
        }

        return buildLogoProfile(
            counts: counts,
            baseIdx: 0,
            logoMask: presentMask,
            nSeq: nSeq,
            maxBits: maxBits
        )
    }

    /// 批量计算指定区间（默认全列）SeqLogo 轮廓
    public static func computeLogoColumns(
        sequences: [SequenceRecord],
        type: SequenceType,
        range: Range<Int>? = nil
    ) -> [ColumnLogoProfile] {
        guard !sequences.isEmpty else { return [] }
        let maxLen = sequences.reduce(0) { max($0, $1.rawSequence.utf8.count) }
        guard maxLen > 0 else { return [] }
        let start = max(0, range?.lowerBound ?? 0)
        let end = min(maxLen, range?.upperBound ?? maxLen)
        guard start < end else { return [] }

        let nSeq = sequences.count
        let isNucleic = type.isNucleic
        let maxBits = isNucleic ? log2(4.0) : log2(20.0)
        let validLogoMask = isNucleic ? standardNucleicMask : standardProteinMask

        let count = end - start
        var result: [ColumnLogoProfile] = []
        result.reserveCapacity(count)

        let tileWidth = 256
        var tileCounts = [Int32](repeating: 0, count: tileWidth * 32)
        var tileMask = [UInt32](repeating: 0, count: tileWidth)

        var colStart = start
        while colStart < end {
            let colEnd = min(colStart + tileWidth, end)
            let tileLen = colEnd - colStart

            tileCounts.withUnsafeMutableBufferPointer { $0.baseAddress?.initialize(repeating: 0, count: tileLen * 32) }
            tileMask.withUnsafeMutableBufferPointer { $0.baseAddress?.initialize(repeating: 0, count: tileLen) }

            for row in 0..<nSeq {
                let rowLen = sequences[row].rawSequence.utf8.count
                if colStart >= rowLen { continue }
                let rowEnd = min(colEnd, rowLen)
                let handled = sequences[row].rawSequence.utf8.withContiguousStorageIfAvailable { rowBuf -> Bool in
                    guard let rPtr = rowBuf.baseAddress else { return true }
                    for c in colStart..<rowEnd {
                        let b = rPtr[c]
                        if b >= 65 && b <= 90 {
                            let slot = Int(b &- 65)
                            let bit: UInt32 = 1 &<< UInt32(slot)
                            if (validLogoMask & bit) != 0 {
                                let local = c &- colStart
                                tileCounts[(local &<< 5) | slot] &+= 1
                                tileMask[local] |= bit
                            }
                        }
                    }
                    return true
                }
                if handled == nil {
                    let arr = Array(sequences[row].rawSequence.utf8)
                    for c in colStart..<rowEnd {
                        let b = arr[c]
                        if b >= 65 && b <= 90 {
                            let slot = Int(b &- 65)
                            let bit: UInt32 = 1 &<< UInt32(slot)
                            if (validLogoMask & bit) != 0 {
                                let local = c &- colStart
                                tileCounts[(local &<< 5) | slot] &+= 1
                                tileMask[local] |= bit
                            }
                        }
                    }
                }
            }

            for local in 0..<tileLen {
                result.append(buildLogoProfile(
                    counts: tileCounts,
                    baseIdx: local &<< 5,
                    logoMask: tileMask[local],
                    nSeq: nSeq,
                    maxBits: maxBits
                ))
            }
            colStart = colEnd
        }
        return result
    }

    private static func buildLogoProfile(
        counts: [Int32],
        baseIdx: Int,
        logoMask: UInt32,
        nSeq: Int,
        maxBits: Double
    ) -> ColumnLogoProfile {
        guard logoMask != 0 else {
            return ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: [])
        }
        var validCount = 0
        var m = logoMask
        while m != 0 {
            let slot = m.trailingZeroBitCount
            m &= m &- 1
            validCount += Int(counts[baseIdx | slot])
        }
        guard validCount > 0 else {
            return ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: [])
        }

        let invValid = 1.0 / Double(validCount)
        let invN = 1.0 / Double(nSeq)
        let occupancy = Double(validCount) * invN

        var entropy = 0.0
        m = logoMask
        while m != 0 {
            let slot = m.trailingZeroBitCount
            m &= m &- 1
            let p = Double(counts[baseIdx | slot]) * invValid
            if p > 0 {
                entropy -= p * log2(p)
            }
        }

        let infoBits = max(0.0, occupancy * max(0.0, maxBits - entropy))
        var letters: [LogoLetter] = []
        letters.reserveCapacity(logoMask.nonzeroBitCount)
        m = logoMask
        while m != 0 {
            let slot = m.trailingZeroBitCount
            m &= m &- 1
            let cnt = Double(counts[baseIdx | slot])
            let sym = String(decoding: [slotToByte(slot)], as: UTF8.self)
            letters.append(LogoLetter(
                symbol: sym,
                frequency: cnt * invN,
                bits: (cnt * invValid) * infoBits
            ))
        }

        letters.sort { lhs, rhs in
            if abs(lhs.bits - rhs.bits) > 1e-12 { return lhs.bits < rhs.bits }
            if abs(lhs.frequency - rhs.frequency) > 1e-12 { return lhs.frequency < rhs.frequency }
            return lhs.symbol < rhs.symbol
        }

        return ColumnLogoProfile(
            totalBits: infoBits,
            maxBits: maxBits,
            occupancy: occupancy,
            letters: letters
        )
    }

    /// 根据列内出现的非缺口核酸集合返回标准 IUPAC 简并碱基
    public static func iupacCode(for bases: Set<Character>) -> Character {
        var nuc4: UInt8 = 0
        for ch in bases {
            if let b = ch.utf8.first, b >= 65 && b <= 90 {
                nuc4 |= letterToNucleic4Bit[Int(b - 65)]
            } else {
                nuc4 = 15
            }
        }
        return Character(UnicodeScalar(iupacTable[Int(nuc4)]))
    }
}
