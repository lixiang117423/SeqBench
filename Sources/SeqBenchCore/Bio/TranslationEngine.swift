import Foundation

/// 翻译后的单个氨基酸残基及其对应的 1-based 核酸区间
public struct TranslatedResidue: Hashable, Sendable {
    public let aminoAcid: Character
    public let codon: String
    /// 对应原始正链 1-based 闭区间起始坐标
    public let dnaStart: Int
    /// 对应原始正链 1-based 闭区间终止坐标
    public let dnaEnd: Int
    public let isStart: Bool
    public let isStop: Bool

    public init(
        aminoAcid: Character,
        codon: String,
        dnaStart: Int,
        dnaEnd: Int,
        isStart: Bool,
        isStop: Bool
    ) {
        self.aminoAcid = aminoAcid
        self.codon = codon
        self.dnaStart = dnaStart
        self.dnaEnd = dnaEnd
        self.isStart = isStart
        self.isStop = isStop
    }
}

/// 开放阅读框（ORF）结果
public struct ORFRange: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// 阅读框：+1, +2, +3, -1, -2, -3
    public let frame: Int
    /// 正链 1-based 闭区间起始坐标
    public let start: Int
    /// 正链 1-based 闭区间终止坐标
    public let end: Int
    public let aaLength: Int
    public let proteinSequence: String

    public init(
        id: UUID = UUID(),
        frame: Int,
        start: Int,
        end: Int,
        aaLength: Int,
        proteinSequence: String
    ) {
        self.id = id
        self.frame = frame
        self.start = min(start, end)
        self.end = max(start, end)
        self.aaLength = aaLength
        self.proteinSequence = proteinSequence
    }

    public var frameLabel: String {
        frame > 0 ? "+\(frame)" : "\(frame)"
    }
}

/// 序列搜索命中结果（1-based 闭区间）
public struct SearchHit: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let start: Int
    public let end: Int
    /// +1 正链，-1 反向互补链
    public let strand: Int
    public let matchedText: String

    public init(id: UUID = UUID(), start: Int, end: Int, strand: Int, matchedText: String) {
        self.id = id
        self.start = start
        self.end = end
        self.strand = strand
        self.matchedText = matchedText
    }
}

/// 核酸反向互补、1/3/6 框翻译、ORF 查找与 IUPAC 模体搜索
public enum TranslationEngine {
    /// IUPAC 碱基互补映射（含 RNA U）
    private static let complementMap: [Character: Character] = [
        "A": "T", "T": "A", "U": "A", "C": "G", "G": "C",
        "R": "Y", "Y": "R", "S": "S", "W": "W", "K": "M", "M": "K",
        "B": "V", "V": "B", "D": "H", "H": "D", "N": "N", "-": "-"
    ]

    /// 返回互补链（不反转）
    public static func complement(_ seq: String) -> String {
        let upper = seq.uppercased()
        var out = String()
        out.reserveCapacity(upper.count)
        for ch in upper {
            out.append(complementMap[ch] ?? ch)
        }
        return out
    }

    /// 返回反向互补链（保留 '-' 缺口）
    public static func reverseComplement(_ seq: String) -> String {
        String(complement(seq).reversed())
    }

    /// 按指定阅读框翻译（frame ∈ {+1, +2, +3, -1, -2, -3}），自动忽略 '-' 缺口
    public static func translate(
        _ seq: String,
        frame: Int,
        table: GeneticCodeTable = .standard
    ) -> [TranslatedResidue] {
        let ungapped = seq.uppercased().filter { $0.isLetter }
        let n = ungapped.count
        guard n >= 3 else { return [] }
        let absFrame = abs(frame)
        guard (1...3).contains(absFrame) else { return [] }
        let offset = absFrame - 1

        let workingChars: [Character]
        let isForward = frame > 0
        if isForward {
            workingChars = Array(ungapped)
        } else {
            workingChars = Array(reverseComplement(ungapped))
        }

        var residues: [TranslatedResidue] = []
        residues.reserveCapacity(max(0, (n - offset) / 3))

        var idx = offset
        while idx + 2 < n {
            let codon = String(workingChars[idx...(idx + 2)])
            let aa = table.translateCodon(codon)
            let normCodon = codon.replacingOccurrences(of: "U", with: "T")
            let isStart = table.startCodons.contains(normCodon)
            let isStop = (aa == "*")

            let dnaStart: Int
            let dnaEnd: Int
            if isForward {
                dnaStart = idx + 1
                dnaEnd = idx + 3
            } else {
                // 反向链位置 idx..(idx+2) 对应正链 1-based 区间 [n - (idx + 2), n - idx]
                dnaStart = n - (idx + 2)
                dnaEnd = n - idx
            }

            residues.append(TranslatedResidue(
                aminoAcid: aa,
                codon: codon,
                dnaStart: dnaStart,
                dnaEnd: dnaEnd,
                isStart: isStart,
                isStop: isStop
            ))
            idx += 3
        }
        return residues
    }

    /// 返回翻译后的纯字符串
    public static func translateString(
        _ seq: String,
        frame: Int = 1,
        table: GeneticCodeTable = .standard
    ) -> String {
        String(translate(seq, frame: frame, table: table).map(\.aminoAcid))
    }

    /// 查找所有长度不少于 minAminoAcids 的开放阅读框（按长度降序）
    public static func findORFs(
        _ seq: String,
        minAminoAcids: Int = 30,
        bothStrands: Bool = true,
        table: GeneticCodeTable = .standard
    ) -> [ORFRange] {
        let frames = bothStrands ? [1, 2, 3, -1, -2, -3] : [1, 2, 3]
        var results: [ORFRange] = []

        for frame in frames {
            let residues = translate(seq, frame: frame, table: table)
            var startIdx: Int?
            for i in residues.indices {
                let res = residues[i]
                if startIdx == nil {
                    if res.isStart {
                        startIdx = i
                    }
                } else if res.isStop {
                    if let s = startIdx {
                        let count = i - s
                        if count >= minAminoAcids {
                            let protein = String(residues[s..<i].map(\.aminoAcid))
                            let coordStart = min(residues[s].dnaStart, residues[i].dnaStart)
                            let coordEnd = max(residues[s].dnaEnd, residues[i].dnaEnd)
                            results.append(ORFRange(
                                frame: frame,
                                start: coordStart,
                                end: coordEnd,
                                aaLength: count,
                                proteinSequence: protein
                            ))
                        }
                        startIdx = nil
                    }
                }
            }
            // 处理延伸至序列末端但无终止密码子的开放阅读框
            if let s = startIdx {
                let count = residues.count - s
                if count >= minAminoAcids {
                    let protein = String(residues[s..<residues.count].map(\.aminoAcid))
                    let last = residues.count - 1
                    let coordStart = min(residues[s].dnaStart, residues[last].dnaStart)
                    let coordEnd = max(residues[s].dnaEnd, residues[last].dnaEnd)
                    results.append(ORFRange(
                        frame: frame,
                        start: coordStart,
                        end: coordEnd,
                        aaLength: count,
                        proteinSequence: protein
                    ))
                }
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.aaLength != rhs.aaLength { return lhs.aaLength > rhs.aaLength }
            return lhs.start < rhs.start
        }
    }

    /// 模体/子序列搜索（支持 IUPAC 核酸简并碱基及反向互补链）
    public static func search(
        in seq: String,
        query: String,
        isNucleic: Bool,
        supportIUPAC: Bool = true,
        searchReverseComplement: Bool = true
    ) -> [SearchHit] {
        let cleanQuery = query.uppercased().filter { $0.isLetter }
        let target = seq.uppercased()
        guard !cleanQuery.isEmpty, cleanQuery.count <= target.count else { return [] }

        let targetChars = Array(target)
        let qLen = cleanQuery.count
        var hits: [SearchHit] = []

        func matchesPattern(_ qChars: [Character], strand: Int) {
            for startIdx in 0...(targetChars.count - qLen) {
                var matched = true
                for j in 0..<qLen {
                    let tCh = targetChars[startIdx + j]
                    let qCh = qChars[j]
                    if isNucleic && supportIUPAC {
                        if !iupacMatches(target: tCh, query: qCh) {
                            matched = false
                            break
                        }
                    } else if tCh != qCh {
                        matched = false
                        break
                    }
                }
                if matched {
                    let matchedStr = String(targetChars[startIdx..<(startIdx + qLen)])
                    hits.append(SearchHit(
                        start: startIdx + 1,
                        end: startIdx + qLen,
                        strand: strand,
                        matchedText: matchedStr
                    ))
                }
            }
        }

        matchesPattern(Array(cleanQuery), strand: 1)

        if isNucleic && searchReverseComplement {
            let rcQuery = reverseComplement(cleanQuery)
            if rcQuery != cleanQuery {
                matchesPattern(Array(rcQuery), strand: -1)
            }
        }

        return hits.sorted { $0.start < $1.start }
    }

    private static let iupacMap: [Character: Set<Character>] = [
        "A": ["A"], "C": ["C"], "G": ["G"], "T": ["T", "U"], "U": ["T", "U"],
        "R": ["A", "G"], "Y": ["C", "T", "U"], "S": ["G", "C"], "W": ["A", "T", "U"],
        "K": ["G", "T", "U"], "M": ["A", "C"],
        "B": ["C", "G", "T", "U"], "D": ["A", "G", "T", "U"],
        "H": ["A", "C", "T", "U"], "V": ["A", "C", "G"],
        "N": ["A", "C", "G", "T", "U", "N"]
    ]

    private static func iupacMatches(target: Character, query: Character) -> Bool {
        if target == query { return true }
        guard let allowed = iupacMap[query] else { return false }
        return allowed.contains(target)
    }
}
