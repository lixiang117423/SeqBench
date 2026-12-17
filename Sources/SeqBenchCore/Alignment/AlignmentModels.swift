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

/// 比对结果统计（众数一致序列、IUPAC 简并一致序列、逐列保守标记、分值与 SeqLogo 轮廓）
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
    /// 逐列 Sequence Logo 信息量与频率堆叠数据
    public let logoColumns: [ColumnLogoProfile]

    public var identityPercentage: Double {
        guard alignmentLength > 0 else { return 0 }
        return Double(identicalColumns) / Double(alignmentLength) * 100.0
    }
}

/// 多序列比对 / 多序列编辑工作集结果
public struct AlignmentResult: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public let engine: AlignmentEngine
    public let createdAt: Date
    public let sequenceType: SequenceType
    public var sequences: [SequenceRecord]
    public let commandLine: String
    public let stderrLog: String
    public let statistics: AlignmentStatistics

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
        self.name = name
        self.engine = engine
        self.createdAt = createdAt
        self.sequenceType = sequenceType
        self.sequences = sequences
        self.commandLine = commandLine
        self.stderrLog = stderrLog
        self.statistics = AlignmentStatsCalculator.compute(sequences: sequences, type: sequenceType)
    }

    public var alignmentLength: Int { statistics.alignmentLength }
    public var consensus: String { statistics.consensus }
    public var iupacConsensus: String { statistics.iupacConsensus }
    public var isColumnConserved: [Bool] { statistics.isColumnConserved }
    public var conservationScores: [Double] { statistics.conservationScores }
    public var clustalSymbols: [Character] { Array(statistics.clustalSymbols) }
    public var logoColumns: [ColumnLogoProfile] { statistics.logoColumns }
    public var isUnaligned: Bool { engine == .unaligned }

    /// 计算第 row 条序列截至 0-based 列 upToColumn（含）的非缺口累计残基数
    public func ungappedEndPosition(row: Int, upToColumn: Int) -> Int {
        guard row >= 0, row < sequences.count else { return 0 }
        let chars = Array(sequences[row].rawSequence)
        let limit = min(upToColumn, chars.count - 1)
        guard limit >= 0 else { return 0 }
        var count = 0
        for i in 0...limit {
            if chars[i] != "-" {
                count += 1
            }
        }
        return count
    }

    /// 将多条原始序列（长度可不等）右补 '-' 组装为可直接进入 Editor 视图的工作集
    public static func unalignedWorkspace(
        id: UUID = UUID(),
        name: String,
        sequences: [SequenceRecord]
    ) -> AlignmentResult {
        let maxLen = sequences.map(\.length).max() ?? 0
        let allEqual = sequences.allSatisfy { $0.length == maxLen }
        let hasAnyGap = sequences.contains { $0.hasGaps }
        let inferredEngine: AlignmentEngine = (allEqual && hasAnyGap && sequences.count >= 2) ? .mafftAuto : .unaligned

        let padded = sequences.map { rec -> SequenceRecord in
            let padCount = max(0, maxLen - rec.length)
            if padCount == 0 { return rec }
            return SequenceRecord(
                id: rec.id,
                name: rec.name,
                description: rec.description,
                rawSequence: rec.rawSequence + String(repeating: "-", count: padCount),
                type: rec.type,
                features: rec.features
            )
        }
        let seqType = sequences.first?.type ?? .dna
        return AlignmentResult(
            id: id,
            name: name,
            engine: inferredEngine,
            sequenceType: seqType,
            sequences: padded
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
                    SequenceRecord(id: $0.id, name: $0.name, description: $0.description, rawSequence: "", type: .protein)
                },
                commandLine: commandLine,
                stderrLog: stderrLog
            )
        }

        let codonCount = (totalCols - offset) / 3
        let translatedSeqs: [SequenceRecord] = sequences.map { rec in
            let chars = Array(rec.rawSequence)
            var aaOut = String()
            aaOut.reserveCapacity(codonCount)
            for c in 0..<codonCount {
                let i = offset + c * 3
                let c0: Character = i < chars.count ? chars[i] : "-"
                let c1: Character = (i + 1) < chars.count ? chars[i + 1] : "-"
                let c2: Character = (i + 2) < chars.count ? chars[i + 2] : "-"
                if c0 == "-" && c1 == "-" && c2 == "-" {
                    aaOut.append("-")
                } else if c0 == "-" || c1 == "-" || c2 == "-" {
                    aaOut.append("X")
                } else {
                    let codon = String([c0, c1, c2])
                    aaOut.append(table.translateCodon(codon))
                }
            }
            return SequenceRecord(
                id: rec.id,
                name: rec.name,
                description: rec.description,
                rawSequence: aaOut,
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

/// 比对统计与 IUPAC 简并共识计算器
public enum AlignmentStatsCalculator {
    private static let strongProteinGroups: [Set<Character>] = [
        Set("STA"), Set("NEQK"), Set("NHQK"), Set("NDEQ"),
        Set("QHRK"), Set("MILV"), Set("MILF"), Set("HY"), Set("FYW")
    ]
    private static let weakProteinGroups: [Set<Character>] = [
        Set("CSA"), Set("ATV"), Set("SAG"), Set("STNK"), Set("STPA"),
        Set("SGND"), Set("SNDEQK"), Set("NDEQHK"), Set("NEQHRK"),
        Set("FVLIM"), Set("HFY")
    ]

    private static let standardNucleicSet: Set<Character> = Set("ACGTU")
    private static let standardProteinSet: Set<Character> = Set("ACDEFGHIKLMNPQRSTVWY")

    public static func compute(sequences: [SequenceRecord], type: SequenceType) -> AlignmentStatistics {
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

        let matrices = sequences.map { Array($0.rawSequence) }
        let maxLen = matrices.map(\.count).max() ?? 0
        let nSeq = matrices.count
        let maxBits = type.isNucleic ? log2(4.0) : log2(20.0)
        let validAlphabet = type.isNucleic ? standardNucleicSet : standardProteinSet

        var consensusChars: [Character] = []
        consensusChars.reserveCapacity(maxLen)
        var iupacChars: [Character] = []
        iupacChars.reserveCapacity(maxLen)
        var conservedFlags: [Bool] = []
        conservedFlags.reserveCapacity(maxLen)
        var scores: [Double] = []
        scores.reserveCapacity(maxLen)
        var symbols: [Character] = []
        symbols.reserveCapacity(maxLen)
        var logoCols: [ColumnLogoProfile] = []
        logoCols.reserveCapacity(maxLen)
        var identicalCols = 0

        for col in 0..<maxLen {
            var counts: [Character: Int] = [:]
            var logoCounts: [Character: Int] = [:]
            var nonGapCount = 0
            var validLogoCount = 0
            var uniqueNonGap: Set<Character> = []

            for row in 0..<nSeq {
                let ch: Character = col < matrices[row].count ? matrices[row][col] : "-"
                if ch != "-" {
                    counts[ch, default: 0] += 1
                    nonGapCount += 1
                    uniqueNonGap.insert(ch)
                    if validAlphabet.contains(ch) {
                        logoCounts[ch, default: 0] += 1
                        validLogoCount += 1
                    }
                }
            }

            if nonGapCount == 0 {
                consensusChars.append("-")
                iupacChars.append("-")
                conservedFlags.append(false)
                scores.append(0.0)
                symbols.append(" ")
                logoCols.append(ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: []))
                continue
            }

            // 计算 Sequence Logo 信息量（按非缺口覆盖率加权，防止单条插入序列虚高）
            if validLogoCount == 0 {
                logoCols.append(ColumnLogoProfile(totalBits: 0.0, maxBits: maxBits, occupancy: 0.0, letters: []))
            } else {
                let occupancy = Double(validLogoCount) / Double(nSeq)
                var entropy = 0.0
                for (_, cnt) in logoCounts {
                    let p = Double(cnt) / Double(validLogoCount)
                    if p > 0 {
                        entropy -= p * log2(p)
                    }
                }
                let infoBits = max(0.0, occupancy * max(0.0, maxBits - entropy))
                var letters: [LogoLetter] = logoCounts.map { (ch, cnt) in
                    let pValid = Double(cnt) / Double(validLogoCount)
                    let freqAll = Double(cnt) / Double(nSeq)
                    return LogoLetter(symbol: String(ch), frequency: freqAll, bits: pValid * infoBits)
                }
                // WebLogo 规范：升序排列，绘制时从底向上堆叠，主残基位于最顶端
                letters.sort { lhs, rhs in
                    if abs(lhs.bits - rhs.bits) > 1e-12 { return lhs.bits < rhs.bits }
                    if abs(lhs.frequency - rhs.frequency) > 1e-12 { return lhs.frequency < rhs.frequency }
                    return lhs.symbol < rhs.symbol
                }
                logoCols.append(ColumnLogoProfile(
                    totalBits: infoBits,
                    maxBits: maxBits,
                    occupancy: occupancy,
                    letters: letters
                ))
            }

            let top = counts.max { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                return lhs.key > rhs.key
            }!
            let score = Double(top.value) / Double(nSeq)
            let isFullyConserved = (nonGapCount == nSeq && uniqueNonGap.count == 1)

            consensusChars.append(top.key)
            conservedFlags.append(isFullyConserved)
            scores.append(score)

            if type.isNucleic {
                iupacChars.append(iupacCode(for: uniqueNonGap))
            } else {
                iupacChars.append(top.key)
            }

            if isFullyConserved {
                identicalCols += 1
                symbols.append("*")
            } else if !type.isNucleic && nonGapCount == nSeq {
                if strongProteinGroups.contains(where: { uniqueNonGap.isSubset(of: $0) }) {
                    symbols.append(":")
                } else if weakProteinGroups.contains(where: { uniqueNonGap.isSubset(of: $0) }) {
                    symbols.append(".")
                } else {
                    symbols.append(" ")
                }
            } else if score >= 0.8 {
                symbols.append(":")
            } else if score >= 0.5 {
                symbols.append(".")
            } else {
                symbols.append(" ")
            }
        }

        return AlignmentStatistics(
            alignmentLength: maxLen,
            consensus: String(consensusChars),
            iupacConsensus: String(iupacChars),
            isColumnConserved: conservedFlags,
            conservationScores: scores,
            clustalSymbols: String(symbols),
            identicalColumns: identicalCols,
            variableColumns: max(0, maxLen - identicalCols),
            logoColumns: logoCols
        )
    }

    /// 根据列内出现的非缺口核酸集合返回标准 IUPAC 简并碱基
    public static func iupacCode(for bases: Set<Character>) -> Character {
        var expanded: Set<Character> = []
        for ch in bases {
            switch ch {
            case "A": expanded.insert("A")
            case "C": expanded.insert("C")
            case "G": expanded.insert("G")
            case "T", "U": expanded.insert("T")
            case "R": expanded.formUnion(["A", "G"])
            case "Y": expanded.formUnion(["C", "T"])
            case "S": expanded.formUnion(["G", "C"])
            case "W": expanded.formUnion(["A", "T"])
            case "K": expanded.formUnion(["G", "T"])
            case "M": expanded.formUnion(["A", "C"])
            case "B": expanded.formUnion(["C", "G", "T"])
            case "D": expanded.formUnion(["A", "G", "T"])
            case "H": expanded.formUnion(["A", "C", "T"])
            case "V": expanded.formUnion(["A", "C", "G"])
            default: expanded.formUnion(["A", "C", "G", "T"])
            }
        }

        switch expanded {
        case ["A"]: return "A"
        case ["C"]: return "C"
        case ["G"]: return "G"
        case ["T"]: return "T"
        case ["A", "G"]: return "R"
        case ["C", "T"]: return "Y"
        case ["G", "C"]: return "S"
        case ["A", "T"]: return "W"
        case ["G", "T"]: return "K"
        case ["A", "C"]: return "M"
        case ["C", "G", "T"]: return "B"
        case ["A", "G", "T"]: return "D"
        case ["A", "C", "T"]: return "H"
        case ["A", "C", "G"]: return "V"
        default: return expanded.isEmpty ? "-" : "N"
        }
    }
}
