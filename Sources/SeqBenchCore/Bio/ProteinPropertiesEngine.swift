import Foundation

/// 单个氨基酸统计
public struct AminoAcidCount: Identifiable, Codable, Equatable, Sendable {
    public var id: String { code }
    public let code: String
    public let threeLetter: String
    public let name: String
    public let count: Int
    public let percent: Double

    public init(code: String, threeLetter: String, name: String, count: Int, percent: Double) {
        self.code = code
        self.threeLetter = threeLetter
        self.name = name
        self.count = count
        self.percent = percent
    }
}

/// Kyte-Doolittle 亲疏水滑窗点（1-based 中心坐标）
public struct HydropathyPoint: Identifiable, Equatable, Sendable {
    public var id: Int { position }
    public let position: Int
    public let score: Double

    public init(position: Int, score: Double) {
        self.position = position
        self.score = score
    }
}

/// 蛋白质分子式原子组成
public struct AtomicFormula: Codable, Equatable, Sendable {
    public let c: Int
    public let h: Int
    public let n: Int
    public let o: Int
    public let s: Int

    public init(c: Int, h: Int, n: Int, o: Int, s: Int) {
        self.c = c
        self.h = h
        self.n = n
        self.o = o
        self.s = s
    }

    public var totalAtoms: Int { c + h + n + o + s }

    public var formatted: String {
        guard totalAtoms > 0 else { return "-" }
        if s > 0 {
            return "C\(c)H\(h)N\(n)O\(o)S\(s)"
        }
        return "C\(c)H\(h)N\(n)O\(o)"
    }
}

/// ExPASy ProtParam 标准蛋白质理化性质结果
public struct ProteinProperties: Identifiable, Equatable, Sendable {
    public var id: String { sequenceID?.uuidString ?? sequenceName }
    public let sequenceID: UUID?
    public let sequenceName: String
    public let length: Int
    public let standardResidueCount: Int
    public let ambiguousResidueCount: Int
    public let molecularWeightDa: Double
    public let molecularWeightKDa: Double
    public let theoreticalPI: Double
    public let netChargeAtPH7: Double
    public let netChargeAtPH74: Double
    public let negativelyChargedCount: Int
    public let positivelyChargedCount: Int
    public let histidineCount: Int
    public let instabilityIndex: Double
    public let isStable: Bool
    public let aliphaticIndex: Double
    public let gravy: Double
    public let extinctionCoeffReduced: Int
    public let extinctionCoeffCystine: Int
    public let abs01PercentReduced: Double
    public let abs01PercentCystine: Double
    public let formula: AtomicFormula
    public let composition: [AminoAcidCount]

    public var totalAtoms: Int { formula.totalAtoms }
}

/// 纯 Swift ExPASy ProtParam + Kyte-Doolittle 亲疏水计算引擎
public enum ProteinPropertiesEngine {

    /// 20 种标准氨基酸按字母顺序索引：A C D E F G H I K L M N P Q R S T V W Y
    private static let aaOrder: [UInt8] = Array("ACDEFGHIKLMNPQRSTVWY".utf8)

    private struct AAMeta {
        let code: String
        let threeLetter: String
        let name: String
        let mass: Double       // 残基平均分子量（去水，ExPASy ProtParam）
        let kd: Double         // Kyte-Doolittle 疏水值
        let c: Int
        let h: Int
        let n: Int
        let o: Int
        let s: Int
    }

    private static let aaMeta: [AAMeta] = [
        AAMeta(code: "A", threeLetter: "Ala", name: "Alanine",       mass: 71.0788,  kd:  1.8, c: 3,  h: 5,  n: 1, o: 1, s: 0),
        AAMeta(code: "C", threeLetter: "Cys", name: "Cysteine",      mass: 103.1388, kd:  2.5, c: 3,  h: 5,  n: 1, o: 1, s: 1),
        AAMeta(code: "D", threeLetter: "Asp", name: "Aspartic acid", mass: 115.0886, kd: -3.5, c: 4,  h: 5,  n: 1, o: 3, s: 0),
        AAMeta(code: "E", threeLetter: "Glu", name: "Glutamic acid", mass: 129.1155, kd: -3.5, c: 5,  h: 7,  n: 1, o: 3, s: 0),
        AAMeta(code: "F", threeLetter: "Phe", name: "Phenylalanine", mass: 147.1766, kd:  2.8, c: 9,  h: 9,  n: 1, o: 1, s: 0),
        AAMeta(code: "G", threeLetter: "Gly", name: "Glycine",       mass: 57.0519,  kd: -0.4, c: 2,  h: 3,  n: 1, o: 1, s: 0),
        AAMeta(code: "H", threeLetter: "His", name: "Histidine",     mass: 137.1411, kd: -3.2, c: 6,  h: 7,  n: 3, o: 1, s: 0),
        AAMeta(code: "I", threeLetter: "Ile", name: "Isoleucine",    mass: 113.1594, kd:  4.5, c: 6,  h: 11, n: 1, o: 1, s: 0),
        AAMeta(code: "K", threeLetter: "Lys", name: "Lysine",        mass: 128.1741, kd: -3.9, c: 6,  h: 12, n: 2, o: 1, s: 0),
        AAMeta(code: "L", threeLetter: "Leu", name: "Leucine",       mass: 113.1594, kd:  3.8, c: 6,  h: 11, n: 1, o: 1, s: 0),
        AAMeta(code: "M", threeLetter: "Met", name: "Methionine",    mass: 131.1926, kd:  1.9, c: 5,  h: 9,  n: 1, o: 1, s: 1),
        AAMeta(code: "N", threeLetter: "Asn", name: "Asparagine",    mass: 114.1038, kd: -3.5, c: 4,  h: 6,  n: 2, o: 2, s: 0),
        AAMeta(code: "P", threeLetter: "Pro", name: "Proline",       mass: 97.1167,  kd: -1.6, c: 5,  h: 7,  n: 1, o: 1, s: 0),
        AAMeta(code: "Q", threeLetter: "Gln", name: "Glutamine",     mass: 128.1307, kd: -3.5, c: 5,  h: 8,  n: 2, o: 2, s: 0),
        AAMeta(code: "R", threeLetter: "Arg", name: "Arginine",      mass: 156.1875, kd: -4.5, c: 6,  h: 12, n: 4, o: 1, s: 0),
        AAMeta(code: "S", threeLetter: "Ser", name: "Serine",        mass: 87.0782,  kd: -0.8, c: 3,  h: 5,  n: 1, o: 2, s: 0),
        AAMeta(code: "T", threeLetter: "Thr", name: "Threonine",     mass: 101.1051, kd: -0.7, c: 4,  h: 7,  n: 1, o: 2, s: 0),
        AAMeta(code: "V", threeLetter: "Val", name: "Valine",        mass: 99.1326,  kd:  4.2, c: 5,  h: 9,  n: 1, o: 1, s: 0),
        AAMeta(code: "W", threeLetter: "Trp", name: "Tryptophan",    mass: 186.2132, kd: -0.9, c: 11, h: 10, n: 2, o: 1, s: 0),
        AAMeta(code: "Y", threeLetter: "Tyr", name: "Tyrosine",      mass: 163.1760, kd: -1.3, c: 9,  h: 9,  n: 1, o: 2, s: 0)
    ]

    /// ASCII 大写字母到 0...19 索引的快速查找表（-1 表示非标准氨基酸）
    private static let asciiToIndex: [Int] = {
        var table = Array(repeating: -1, count: 128)
        for (idx, b) in aaOrder.enumerated() {
            table[Int(b)] = idx
            table[Int(b) + 32] = idx // 兼容小写
        }
        return table
    }()

    /// Guruprasad et al. (1990) 20×20 二肽不稳定权重矩阵（按 A C D E F G H I K L M N P Q R S T V W Y 排列）
    private static let diwvMatrix: [[Double]] = [
        // A
        [1.0, 44.94, -7.49, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
        // C
        [1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 33.6, 1.0, 1.0, 20.26, 33.6, 1.0, 20.26, -6.54, 1.0, 1.0, 33.6, -6.54, 24.68, 1.0],
        // D
        [1.0, 1.0, 1.0, 1.0, -6.54, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, -6.54, 20.26, -14.03, 1.0, 1.0, 1.0],
        // E
        [1.0, 44.94, 20.26, 33.6, 1.0, 1.0, -6.54, 20.26, 1.0, 1.0, 1.0, 1.0, 20.26, 20.26, 1.0, 20.26, 1.0, 1.0, -14.03, 1.0],
        // F
        [1.0, 1.0, 13.34, 1.0, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 33.601],
        // G
        [-7.49, 1.0, 1.0, -6.54, 1.0, 13.34, 1.0, -7.49, -7.49, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 13.34, -7.49],
        // H
        [1.0, 1.0, 1.0, 1.0, -9.37, -9.37, 1.0, 44.94, 24.68, 1.0, 1.0, 24.68, -1.88, 1.0, 1.0, 1.0, -6.54, 1.0, -1.88, 44.94],
        // I
        [1.0, 1.0, 1.0, 44.94, 1.0, 1.0, 13.34, 1.0, -7.49, 20.26, 1.0, 1.0, -1.88, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0],
        // K
        [1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, -7.49, 1.0, -7.49, 33.6, 1.0, -6.54, 24.64, 33.6, 1.0, 1.0, -7.49, 1.0, 1.0],
        // L
        [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, 1.0, 20.26, 33.6, 20.26, 1.0, 1.0, 1.0, 24.68, 1.0],
        // M
        [13.34, 1.0, 1.0, 1.0, 1.0, 1.0, 58.28, 1.0, 1.0, 1.0, -1.88, 1.0, 44.94, -6.54, -6.54, 44.94, -1.88, 1.0, 1.0, 24.68],
        // N
        [1.0, -1.88, 1.0, 1.0, -14.03, -14.03, 1.0, 44.94, 24.68, 1.0, 1.0, 1.0, -1.88, -6.54, 1.0, 1.0, -7.49, 1.0, -9.37, 1.0],
        // P
        [20.26, -6.54, -6.54, 18.38, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, -6.54, 1.0, 20.26, 20.26, -6.54, 20.26, 1.0, 20.26, -1.88, 1.0],
        // Q
        [1.0, -6.54, 20.26, 20.26, -6.54, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 20.26, 20.26, 1.0, 44.94, 1.0, -6.54, 1.0, -6.54],
        // R
        [1.0, 1.0, 1.0, 1.0, 1.0, -7.49, 20.26, 1.0, 1.0, 1.0, 1.0, 13.34, 20.26, 20.26, 58.28, 44.94, 1.0, 1.0, 58.28, -6.54],
        // S
        [1.0, 33.6, 1.0, 20.26, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 44.94, 20.26, 20.26, 20.26, 1.0, 1.0, 1.0, 1.0],
        // T
        [1.0, 1.0, 1.0, 20.26, 13.34, -7.49, 1.0, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0, -6.54, 1.0, 1.0, 1.0, 1.0, -14.03, 1.0],
        // V
        [1.0, 1.0, -14.03, 1.0, 1.0, -7.49, 1.0, 1.0, -1.88, 1.0, 1.0, 1.0, 20.26, 1.0, 1.0, 1.0, -7.49, 1.0, 1.0, -6.54],
        // W
        [-14.03, 1.0, 1.0, 1.0, 1.0, -9.37, 24.68, 1.0, 1.0, 13.34, 24.68, 13.34, 1.0, 1.0, 1.0, 1.0, -14.03, -7.49, 1.0, 1.0],
        // Y
        [24.68, 1.0, 24.68, -6.54, 1.0, -7.49, 13.34, 1.0, 1.0, 1.0, 44.94, 1.0, 13.34, 1.0, -15.91, 1.0, -7.49, 1.0, -9.37, 13.34]
    ]

    /// 清洗蛋白序列为标准残基索引数组（剥离缺口 '-'、终止符 '*' 与空白）
    private static func extractIndices(from sequence: String) -> (indices: [Int], totalResidues: Int, ambiguous: Int) {
        var indices: [Int] = []
        indices.reserveCapacity(sequence.utf8.count)
        var total = 0
        var ambiguous = 0

        for b in sequence.utf8 {
            if b == 45 || b == 42 || b == 32 || b == 9 || b == 10 || b == 13 || b == 46 {
                continue
            }
            if (b >= 65 && b <= 90) || (b >= 97 && b <= 122) {
                total += 1
                let idx = b < 128 ? asciiToIndex[Int(b)] : -1
                if idx >= 0 {
                    indices.append(idx)
                } else {
                    ambiguous += 1
                }
            }
        }
        return (indices, total, ambiguous)
    }

    /// 分析单条 SequenceRecord
    public static func analyze(_ record: SequenceRecord) -> ProteinProperties {
        analyze(sequence: record.rawSequence, name: record.name, id: record.id)
    }

    /// 批量分析多条蛋白序列
    public static func analyzeBatch(_ records: [SequenceRecord]) -> [ProteinProperties] {
        records.map { analyze($0) }
    }

    /// 核心 ProtParam 计算
    public static func analyze(sequence: String, name: String = "Protein", id: UUID? = nil) -> ProteinProperties {
        let extracted = extractIndices(from: sequence)
        let indices = extracted.indices
        let stdCount = indices.count
        var counts = Array(repeating: 0, count: 20)
        for idx in indices {
            counts[idx] += 1
        }

        // 分子量与分子式
        var mw = stdCount > 0 ? 18.01528 : 0.0
        var cSum = 0, hSum = stdCount > 0 ? 2 : 0, nSum = 0, oSum = stdCount > 0 ? 1 : 0, sSum = 0
        var kdSum = 0.0
        for i in 0..<20 {
            let cnt = counts[i]
            if cnt > 0 {
                let meta = aaMeta[i]
                mw += Double(cnt) * meta.mass
                kdSum += Double(cnt) * meta.kd
                cSum += cnt * meta.c
                hSum += cnt * meta.h
                nSum += cnt * meta.n
                oSum += cnt * meta.o
                sSum += cnt * meta.s
            }
        }

        // 氨基酸组成
        let composition: [AminoAcidCount] = (0..<20).map { i in
            let meta = aaMeta[i]
            let cnt = counts[i]
            let pct = stdCount > 0 ? (Double(cnt) / Double(stdCount)) * 100.0 : 0.0
            return AminoAcidCount(code: meta.code, threeLetter: meta.threeLetter, name: meta.name, count: cnt, percent: pct)
        }

        // 荷电残基（索引：C=1, D=2, E=3, H=6, K=8, R=14, Y=19）
        let nD = counts[2]
        let nE = counts[3]
        let nC = counts[1]
        let nY = counts[19]
        let nH = counts[6]
        let nK = counts[8]
        let nR = counts[14]
        let nW = counts[18]

        let negCount = nD + nE
        let posCount = nR + nK

        // 理论等电点 pI 与特定 pH 净电荷（Bjellqvist / ExPASy 精确端基 pK）
        let nTermPK: Double
        let cTermPK: Double
        if let firstIdx = indices.first, let lastIdx = indices.last {
            nTermPK = nTerminusPK(forIndex: firstIdx)
            cTermPK = cTerminusPK(forIndex: lastIdx)
        } else {
            nTermPK = 7.50
            cTermPK = 3.55
        }

        func netCharge(at ph: Double) -> Double {
            guard stdCount > 0 else { return 0.0 }
            let pos =
                1.0 / (1.0 + pow(10.0, ph - nTermPK)) +
                Double(nK) / (1.0 + pow(10.0, ph - 10.00)) +
                Double(nR) / (1.0 + pow(10.0, ph - 12.00)) +
                Double(nH) / (1.0 + pow(10.0, ph - 5.98))
            let neg =
                1.0 / (1.0 + pow(10.0, cTermPK - ph)) +
                Double(nD) / (1.0 + pow(10.0, 4.05 - ph)) +
                Double(nE) / (1.0 + pow(10.0, 4.45 - ph)) +
                Double(nC) / (1.0 + pow(10.0, 9.00 - ph)) +
                Double(nY) / (1.0 + pow(10.0, 10.00 - ph))
            return pos - neg
        }

        var pi = 0.0
        if stdCount > 0 {
            var lo = 0.0
            var hi = 14.0
            for _ in 0..<60 {
                let mid = 0.5 * (lo + hi)
                if netCharge(at: mid) > 0 {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            pi = 0.5 * (lo + hi)
        }

        // 不稳定指数（Guruprasad 1990）
        var instability = 0.0
        if stdCount >= 2 {
            var sumW = 0.0
            for i in 0..<(stdCount - 1) {
                sumW += diwvMatrix[indices[i]][indices[i + 1]]
            }
            instability = (10.0 / Double(stdCount)) * sumW
        }

        // 脂肪族指数（Ikai 1980）：A=0, V=17, I=7, L=9
        let aliphatic: Double
        if stdCount > 0 {
            let xA = Double(counts[0]) * 100.0 / Double(stdCount)
            let xV = Double(counts[17]) * 100.0 / Double(stdCount)
            let xI = Double(counts[7]) * 100.0 / Double(stdCount)
            let xL = Double(counts[9]) * 100.0 / Double(stdCount)
            aliphatic = xA + 2.9 * xV + 3.9 * (xI + xL)
        } else {
            aliphatic = 0.0
        }

        // GRAVY
        let gravy = stdCount > 0 ? kdSum / Double(stdCount) : 0.0

        // 280 nm 消光系数（Pace 1995）
        let extReduced = nW * 5500 + nY * 1490
        let extCystine = extReduced + (nC / 2) * 125
        let absReduced = mw > 0 ? Double(extReduced) / mw : 0.0
        let absCystine = mw > 0 ? Double(extCystine) / mw : 0.0

        return ProteinProperties(
            sequenceID: id,
            sequenceName: name,
            length: extracted.totalResidues,
            standardResidueCount: stdCount,
            ambiguousResidueCount: extracted.ambiguous,
            molecularWeightDa: mw,
            molecularWeightKDa: mw / 1000.0,
            theoreticalPI: pi,
            netChargeAtPH7: netCharge(at: 7.0),
            netChargeAtPH74: netCharge(at: 7.4),
            negativelyChargedCount: negCount,
            positivelyChargedCount: posCount,
            histidineCount: nH,
            instabilityIndex: instability,
            isStable: instability < 40.0,
            aliphaticIndex: aliphatic,
            gravy: gravy,
            extinctionCoeffReduced: extReduced,
            extinctionCoeffCystine: extCystine,
            abs01PercentReduced: absReduced,
            abs01PercentCystine: absCystine,
            formula: AtomicFormula(c: cSum, h: hSum, n: nSum, o: oSum, s: sSum),
            composition: composition
        )
    }

    private static func nTerminusPK(forIndex idx: Int) -> Double {
        switch idx {
        case 0:  return 7.59 // A
        case 2:  return 7.50 // D
        case 3:  return 7.70 // E
        case 5:  return 7.50 // G
        case 10: return 7.00 // M
        case 12: return 8.36 // P
        case 15: return 6.93 // S
        case 16: return 6.82 // T
        case 17: return 7.44 // V
        default: return 7.50
        }
    }

    private static func cTerminusPK(forIndex idx: Int) -> Double {
        switch idx {
        case 2:  return 4.55 // D
        case 3:  return 4.75 // E
        default: return 3.55
        }
    }

    /// 计算 Kyte-Doolittle 滑窗亲疏水曲线（使用前缀和，O(L)）
    public static func hydropathyProfile(sequence: String, windowSize: Int = 9) -> [HydropathyPoint] {
        let indices = extractIndices(from: sequence).indices
        let n = indices.count
        guard n > 0 else { return [] }

        var w = max(3, min(windowSize, n))
        if w % 2 == 0 && w > 1 {
            w -= 1
        }
        guard w >= 1, w <= n else { return [] }

        var prefix = Array(repeating: 0.0, count: n + 1)
        for i in 0..<n {
            prefix[i + 1] = prefix[i] + aaMeta[indices[i]].kd
        }

        let half = w / 2
        var points: [HydropathyPoint] = []
        points.reserveCapacity(n - w + 1)
        for start in 0...(n - w) {
            let sum = prefix[start + w] - prefix[start]
            let center1Based = start + half + 1
            points.append(HydropathyPoint(position: center1Based, score: sum / Double(w)))
        }
        return points
    }

    /// 导出基因家族论文 Table 1 风格 TSV
    public static func toTSV(_ list: [ProteinProperties]) -> String {
        var lines: [String] = []
        lines.reserveCapacity(list.count + 1)
        lines.append([
            "Sequence_ID", "Length_aa", "MW_Da", "MW_kDa", "Theoretical_pI",
            "Instability_Index", "Stability", "Aliphatic_Index", "GRAVY",
            "Neg_Charged_DE", "Pos_Charged_RK", "Net_Charge_pH7.4",
            "Ext_Coeff_Reduced_M-1cm-1", "Ext_Coeff_Cystine_M-1cm-1",
            "Abs_0.1pct_Reduced", "Abs_0.1pct_Cystine", "Formula", "Total_Atoms"
        ].joined(separator: "\t"))

        for p in list {
            let row: [String] = [
                p.sequenceName.replacingOccurrences(of: "\t", with: " "),
                "\(p.length)",
                String(format: "%.2f", p.molecularWeightDa),
                String(format: "%.2f", p.molecularWeightKDa),
                String(format: "%.2f", p.theoreticalPI),
                String(format: "%.2f", p.instabilityIndex),
                p.isStable ? "Stable" : "Unstable",
                String(format: "%.2f", p.aliphaticIndex),
                String(format: "%.3f", p.gravy),
                "\(p.negativelyChargedCount)",
                "\(p.positivelyChargedCount)",
                String(format: "%.2f", p.netChargeAtPH74),
                "\(p.extinctionCoeffReduced)",
                "\(p.extinctionCoeffCystine)",
                String(format: "%.3f", p.abs01PercentReduced),
                String(format: "%.3f", p.abs01PercentCystine),
                p.formula.formatted,
                "\(p.totalAtoms)"
            ]
            lines.append(row.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 导出易读的单蛋白理化摘要文本
    public static func toSummaryText(_ p: ProteinProperties) -> String {
        """
        Sequence: \(p.sequenceName)
        Length: \(p.length) aa (Standard: \(p.standardResidueCount), Ambiguous: \(p.ambiguousResidueCount))
        Molecular Weight: \(String(format: "%.2f Da (%.2f kDa)", p.molecularWeightDa, p.molecularWeightKDa))
        Theoretical pI: \(String(format: "%.2f", p.theoreticalPI))
        Net Charge (pH 7.0 / 7.4): \(String(format: "%+.2f / %+.2f", p.netChargeAtPH7, p.netChargeAtPH74))
        Negatively Charged (Asp + Glu): \(p.negativelyChargedCount)
        Positively Charged (Arg + Lys): \(p.positivelyChargedCount)
        Instability Index: \(String(format: "%.2f", p.instabilityIndex)) (\(p.isStable ? "Stable" : "Unstable"))
        Aliphatic Index: \(String(format: "%.2f", p.aliphaticIndex))
        GRAVY: \(String(format: "%.3f", p.gravy))
        Extinction Coefficient (280 nm, reduced): \(p.extinctionCoeffReduced) M^-1 cm^-1 (Abs 0.1% = \(String(format: "%.3f", p.abs01PercentReduced)))
        Extinction Coefficient (280 nm, cystines): \(p.extinctionCoeffCystine) M^-1 cm^-1 (Abs 0.1% = \(String(format: "%.3f", p.abs01PercentCystine)))
        Formula: \(p.formula.formatted) (\(p.totalAtoms) atoms)
        """
    }
}
