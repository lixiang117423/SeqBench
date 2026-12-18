import Foundation

/// 核酸滑窗指标点（1-based 中心坐标）
public struct NucleicWindowPoint: Identifiable, Equatable, Sendable {
    public var id: Int { position }
    public let position: Int
    public let gcPercent: Double
    public let atPercent: Double
    public let gcSkew: Double
    public let atSkew: Double

    public init(position: Int, gcPercent: Double, atPercent: Double, gcSkew: Double, atSkew: Double) {
        self.position = position
        self.gcPercent = gcPercent
        self.atPercent = atPercent
        self.gcSkew = gcSkew
        self.atSkew = atSkew
    }
}

/// CpG 岛检测结果（1-based 闭区间，Gardiner-Garden & Frommer 1987 标准）
public struct CpGIsland: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let start: Int
    public let end: Int
    public let length: Int
    public let gcPercent: Double
    public let cpgCount: Int
    public let obsExpRatio: Double

    public init(
        id: UUID = UUID(),
        start: Int,
        end: Int,
        length: Int,
        gcPercent: Double,
        cpgCount: Int,
        obsExpRatio: Double
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.length = length
        self.gcPercent = gcPercent
        self.cpgCount = cpgCount
        self.obsExpRatio = obsExpRatio
    }

    public func toSequenceFeature(index: Int) -> SequenceFeature {
        SequenceFeature(
            type: "CpG_island",
            label: "CpG_Island_\(index)",
            start: start,
            end: end,
            strand: 1,
            qualifiers: [
                "gc_percent": String(format: "%.1f%%", gcPercent),
                "obs_exp": String(format: "%.2f", obsExpRatio),
                "cpg_count": "\(cpgCount)"
            ]
        )
    }
}

/// 核酸基础理化统计
public struct NucleicProperties: Equatable, Sendable {
    public let sequenceName: String
    public let isRNA: Bool
    public let length: Int
    public let countA: Int
    public let countT: Int
    public let countU: Int
    public let countG: Int
    public let countC: Int
    public let countOther: Int
    public let gcPercent: Double
    public let atPercent: Double
    public let purinePercent: Double
    public let pyrimidinePercent: Double
    public let ssMWKDa: Double
    public let dsMWKDa: Double
    public let detectedCircular: Bool
}

/// 纯 Swift 核酸组成、GC/Skew 滑窗与 CpG 岛检测引擎
public enum NucleicPropertiesEngine {

    /// 提取无缺口大写碱基字节数组
    private static func extractBases(from sequence: String) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(sequence.utf8.count)
        for b in sequence.utf8 {
            if b >= 65 && b <= 90 {
                out.append(b)
            } else if b >= 97 && b <= 122 {
                out.append(b &- 32)
            }
        }
        return out
    }

    /// 分析核酸基础统计与分子量
    public static func analyze(_ record: SequenceRecord) -> NucleicProperties {
        let bases = extractBases(from: record.rawSequence)
        let isRNA = record.type == .rna
        var a = 0, t = 0, u = 0, g = 0, c = 0, other = 0
        for b in bases {
            switch b {
            case 65: a += 1 // A
            case 84: t += 1 // T
            case 85: u += 1 // U
            case 71: g += 1 // G
            case 67: c += 1 // C
            default: other += 1
            }
        }

        let canonical = a + t + u + g + c
        let gcPct = canonical > 0 ? Double(g + c) * 100.0 / Double(canonical) : 0.0
        let atPct = canonical > 0 ? Double(a + t + u) * 100.0 / Double(canonical) : 0.0
        let purinePct = canonical > 0 ? Double(a + g) * 100.0 / Double(canonical) : 0.0
        let pyrimidinePct = canonical > 0 ? Double(c + t + u) * 100.0 / Double(canonical) : 0.0

        // 标准单链/双链分子量近似（无水磷酸二酯残基平均分子量，Da）
        let ssMWDa: Double
        let dsMWDa: Double
        if bases.isEmpty {
            ssMWDa = 0
            dsMWDa = 0
        } else if isRNA {
            // ssRNA: A=329.2, U=306.2, C=305.2, G=345.2, +159.0 (5'-triphosphate/OH avg -> +18.0 for OH)
            ssMWDa = Double(a) * 329.21 + Double(u + t) * 306.17 + Double(c) * 305.18 + Double(g) * 345.21 + Double(other) * 321.44 + 18.02
            dsMWDa = ssMWDa * 2.0
        } else {
            // ssDNA: A=313.21, T=304.2, C=289.18, G=329.21, +18.02
            ssMWDa = Double(a) * 313.21 + Double(t + u) * 304.20 + Double(c) * 289.18 + Double(g) * 329.21 + Double(other) * 308.95 + 18.02
            // dsDNA: 互补链 A<->T, G<->C
            let compDa = Double(t + u) * 313.21 + Double(a) * 304.20 + Double(g) * 289.18 + Double(c) * 329.21 + Double(other) * 308.95 + 18.02
            dsMWDa = ssMWDa + compDa
        }

        let isCircular = record.description.localizedCaseInsensitiveContains("circular")

        return NucleicProperties(
            sequenceName: record.name,
            isRNA: isRNA,
            length: bases.count,
            countA: a,
            countT: t,
            countU: u,
            countG: g,
            countC: c,
            countOther: other,
            gcPercent: gcPct,
            atPercent: atPct,
            purinePercent: purinePct,
            pyrimidinePercent: pyrimidinePct,
            ssMWKDa: ssMWDa / 1000.0,
            dsMWKDa: dsMWDa / 1000.0,
            detectedCircular: isCircular
        )
    }

    /// 计算 GC% / AT% / GC-Skew / AT-Skew 滑窗曲线（前缀和 O(L)）
    public static func slidingWindowProfile(
        sequence: String,
        windowSize: Int = 50,
        step: Int? = nil
    ) -> [NucleicWindowPoint] {
        let bases = extractBases(from: sequence)
        let n = bases.count
        guard n > 0 else { return [] }

        let w = max(5, min(windowSize, n))
        let strideStep = max(1, step ?? max(1, w / 5))

        var prefA = Array(repeating: 0, count: n + 1)
        var prefT = Array(repeating: 0, count: n + 1)
        var prefG = Array(repeating: 0, count: n + 1)
        var prefC = Array(repeating: 0, count: n + 1)

        for i in 0..<n {
            prefA[i + 1] = prefA[i] + (bases[i] == 65 ? 1 : 0)
            prefT[i + 1] = prefT[i] + ((bases[i] == 84 || bases[i] == 85) ? 1 : 0)
            prefG[i + 1] = prefG[i] + (bases[i] == 71 ? 1 : 0)
            prefC[i + 1] = prefC[i] + (bases[i] == 67 ? 1 : 0)
        }

        var points: [NucleicWindowPoint] = []
        let maxStart = n - w
        var start = 0
        while start <= maxStart {
            let end = start + w
            let a = prefA[end] - prefA[start]
            let t = prefT[end] - prefT[start]
            let g = prefG[end] - prefG[start]
            let c = prefC[end] - prefC[start]
            let canonical = a + t + g + c

            let gcPct = canonical > 0 ? Double(g + c) * 100.0 / Double(canonical) : 0.0
            let atPct = canonical > 0 ? Double(a + t) * 100.0 / Double(canonical) : 0.0
            let gcSkew = (g + c) > 0 ? Double(g - c) / Double(g + c) : 0.0
            let atSkew = (a + t) > 0 ? Double(a - t) / Double(a + t) : 0.0
            let center1Based = start + (w / 2) + 1

            points.append(NucleicWindowPoint(
                position: center1Based,
                gcPercent: gcPct,
                atPercent: atPct,
                gcSkew: gcSkew,
                atSkew: atSkew
            ))
            start += strideStep
        }
        return points
    }

    /// Gardiner-Garden & Frommer (1987) 标准 CpG 岛检测
    /// 默认参数：minLength = 200 bp, minGC = 0.50 (50%), minObsExp = 0.60
    public static func findCpGIslands(
        sequence: String,
        minLength: Int = 200,
        minGC: Double = 0.50,
        minObsExp: Double = 0.60
    ) -> [CpGIsland] {
        let bases = extractBases(from: sequence)
        let n = bases.count
        let w = max(20, minLength)
        guard n >= w else { return [] }

        var prefC = Array(repeating: 0, count: n + 1)
        var prefG = Array(repeating: 0, count: n + 1)
        var prefCG = Array(repeating: 0, count: n + 1)

        for i in 0..<n {
            prefC[i + 1] = prefC[i] + (bases[i] == 67 ? 1 : 0)
            prefG[i + 1] = prefG[i] + (bases[i] == 71 ? 1 : 0)
            let isCG = (i + 1 < n && bases[i] == 67 && bases[i + 1] == 71) ? 1 : 0
            prefCG[i + 1] = prefCG[i] + isCG
        }

        func windowStats(start: Int, endExclusive: Int) -> (gc: Double, obsExp: Double, cpg: Int) {
            let len = endExclusive - start
            guard len > 1 else { return (0, 0, 0) }
            let nC = prefC[endExclusive] - prefC[start]
            let nG = prefG[endExclusive] - prefG[start]
            // 区间内的 CG 二核苷酸起始位置在 [start, endExclusive - 2]
            let nCG = prefCG[endExclusive - 1] - prefCG[start]
            let gc = Double(nC + nG) / Double(len)
            let denom = Double(nC * nG)
            let obsExp = denom > 0 ? (Double(nCG) * Double(len)) / denom : 0.0
            return (gc, obsExp, nCG)
        }

        // 1. 滑动扫描满足阈值的窗口并合并重叠/相邻区间
        var mergedRanges: [(Int, Int)] = []
        for s in 0...(n - w) {
            let e = s + w
            let st = windowStats(start: s, endExclusive: e)
            if st.gc >= minGC && st.obsExp >= minObsExp {
                if let last = mergedRanges.last, s <= last.1 {
                    mergedRanges[mergedRanges.count - 1].1 = max(last.1, e)
                } else {
                    mergedRanges.append((s, e))
                }
            }
        }

        // 2. 复核合并后全区间并输出结果（1-based 闭区间）
        var islands: [CpGIsland] = []
        for (s, e) in mergedRanges {
            let len = e - s
            guard len >= w else { continue }
            let st = windowStats(start: s, endExclusive: e)
            if st.gc >= minGC && st.obsExp >= minObsExp {
                islands.append(CpGIsland(
                    start: s + 1,
                    end: e,
                    length: len,
                    gcPercent: st.gc * 100.0,
                    cpgCount: st.cpg,
                    obsExpRatio: st.obsExp
                ))
            }
        }
        return islands
    }

    public static func cpgIslandsToTSV(_ islands: [CpGIsland], sequenceName: String) -> String {
        var lines = ["Sequence\tIsland_ID\tStart_1based\tEnd_1based\tLength_bp\tGC_Percent\tCpG_Count\tObs_Exp_Ratio"]
        for (idx, isl) in islands.enumerated() {
            lines.append([
                sequenceName.replacingOccurrences(of: "\t", with: " "),
                "CpG_Island_\(idx + 1)",
                "\(isl.start)",
                "\(isl.end)",
                "\(isl.length)",
                String(format: "%.2f", isl.gcPercent),
                "\(isl.cpgCount)",
                String(format: "%.3f", isl.obsExpRatio)
            ].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
