import Foundation

/// PCR / RT-qPCR 反应盐离子与引物浓度条件（SantaLucia 1998 + Owczarzy 2004/2008）
public struct PrimerReactionConditions: Codable, Equatable, Sendable {
    /// 一价阳离子 [Na+] + [K+] (mM)
    public var monovalentMM: Double
    /// 二价镁离子 [Mg2+] (mM)
    public var magnesiumMM: Double
    /// dNTP 总浓度 (mM)，用于扣除螯合后的游离 Mg2+
    public var dntpMM: Double
    /// 引物总浓度 (nM)
    public var primerConcNM: Double

    public init(
        monovalentMM: Double = 50.0,
        magnesiumMM: Double = 1.5,
        dntpMM: Double = 0.2,
        primerConcNM: Double = 250.0
    ) {
        self.monovalentMM = monovalentMM
        self.magnesiumMM = magnesiumMM
        self.dntpMM = dntpMM
        self.primerConcNM = primerConcNM
    }
}

/// 常用引物设计预设
public enum PrimerPreset: String, CaseIterable, Identifiable, Sendable {
    case standardPCR = "Standard PCR"
    case rtQPCR = "RT-qPCR"
    case cloningFlank = "Cloning / Full-Length"
    case custom = "Custom"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .standardPCR: return lang.t("常规 PCR (300–1000 bp)", "Standard PCR (300–1000 bp)")
        case .rtQPCR: return lang.t("荧光定量 RT-qPCR (80–200 bp)", "RT-qPCR (80–200 bp)")
        case .cloningFlank: return lang.t("全长 / 选区两端扩增", "Full-Length / Flanking")
        case .custom: return lang.t("自定义参数", "Custom")
        }
    }
}

/// 引物设计参数
public struct PrimerDesignParameters: Equatable, Sendable {
    public var targetStart: Int?
    public var targetEnd: Int?
    public var productSizeMin: Int
    public var productSizeMax: Int
    public var primerLenMin: Int
    public var primerLenMax: Int
    public var primerLenOpt: Int
    public var tmMin: Double
    public var tmMax: Double
    public var tmOpt: Double
    public var maxTmDiff: Double
    public var gcMin: Double
    public var gcMax: Double
    public var maxPolyX: Int
    public var require3PrimeGCClamp: Bool
    public var maxResults: Int
    public var conditions: PrimerReactionConditions

    public init(
        targetStart: Int? = nil,
        targetEnd: Int? = nil,
        productSizeMin: Int = 300,
        productSizeMax: Int = 1000,
        primerLenMin: Int = 18,
        primerLenMax: Int = 25,
        primerLenOpt: Int = 20,
        tmMin: Double = 57.0,
        tmMax: Double = 63.0,
        tmOpt: Double = 60.0,
        maxTmDiff: Double = 2.0,
        gcMin: Double = 40.0,
        gcMax: Double = 60.0,
        maxPolyX: Int = 4,
        require3PrimeGCClamp: Bool = false,
        maxResults: Int = 10,
        conditions: PrimerReactionConditions = PrimerReactionConditions()
    ) {
        self.targetStart = targetStart
        self.targetEnd = targetEnd
        self.productSizeMin = productSizeMin
        self.productSizeMax = productSizeMax
        self.primerLenMin = primerLenMin
        self.primerLenMax = primerLenMax
        self.primerLenOpt = primerLenOpt
        self.tmMin = tmMin
        self.tmMax = tmMax
        self.tmOpt = tmOpt
        self.maxTmDiff = maxTmDiff
        self.gcMin = gcMin
        self.gcMax = gcMax
        self.maxPolyX = maxPolyX
        self.require3PrimeGCClamp = require3PrimeGCClamp
        self.maxResults = maxResults
        self.conditions = conditions
    }

    public static func preset(_ preset: PrimerPreset, sequenceLength: Int = 1000) -> PrimerDesignParameters {
        switch preset {
        case .standardPCR:
            let pMax = max(150, min(1000, sequenceLength))
            let pMin = min(300, max(80, pMax / 2))
            return PrimerDesignParameters(
                productSizeMin: pMin,
                productSizeMax: pMax,
                primerLenMin: 18,
                primerLenMax: 25,
                primerLenOpt: 20,
                tmMin: 57.0,
                tmMax: 63.0,
                tmOpt: 60.0,
                maxTmDiff: 2.0,
                gcMin: 40.0,
                gcMax: 60.0
            )
        case .rtQPCR:
            let pMax = max(80, min(200, sequenceLength))
            let pMin = min(80, pMax)
            return PrimerDesignParameters(
                productSizeMin: pMin,
                productSizeMax: pMax,
                primerLenMin: 18,
                primerLenMax: 24,
                primerLenOpt: 20,
                tmMin: 58.0,
                tmMax: 62.0,
                tmOpt: 60.0,
                maxTmDiff: 1.0,
                gcMin: 45.0,
                gcMax: 60.0
            )
        case .cloningFlank:
            let pMax = max(100, sequenceLength)
            let pMin = max(60, Int(Double(sequenceLength) * 0.75))
            return PrimerDesignParameters(
                productSizeMin: pMin,
                productSizeMax: pMax,
                primerLenMin: 18,
                primerLenMax: 28,
                primerLenOpt: 22,
                tmMin: 55.0,
                tmMax: 66.0,
                tmOpt: 60.0,
                maxTmDiff: 3.0,
                gcMin: 35.0,
                gcMax: 65.0
            )
        case .custom:
            return PrimerDesignParameters()
        }
    }
}

/// 发夹或二聚体二级结构比对示意
public struct StructureAlignment: Equatable, Hashable, Sendable {
    /// 37 °C 下的自由能 ΔG (kcal/mol，越负越稳定/风险越高)
    public let deltaG: Double
    public let matchedBases: Int
    public let topLine: String
    public let bondLine: String
    public let bottomLine: String

    public init(deltaG: Double, matchedBases: Int, topLine: String, bondLine: String, bottomLine: String) {
        self.deltaG = deltaG
        self.matchedBases = matchedBases
        self.topLine = topLine
        self.bondLine = bondLine
        self.bottomLine = bottomLine
    }

    public var asciiDiagram: String {
        "\(topLine)\n\(bondLine)\n\(bottomLine)"
    }
}

/// 单条引物热力学与质量评估指标
public struct PrimerMetrics: Equatable, Hashable, Sendable {
    public let sequence: String
    public let length: Int
    public let gcPercent: Double
    public let tmCelsius: Double
    /// 3' 端最后 5 个碱基中的 G/C 个数（推荐 1–3）
    public let gcClamp3PrimeCount: Int
    public let maxHomopolymer: Int
    /// 3' 端五聚体 ΔG37°C (kcal/mol)
    public let endStability3PrimeDG: Double
    public let hairpin: StructureAlignment?
    public let selfDimer: StructureAlignment?
    public let warnings: [String]
}

/// 引物在模板序列上的结合位点
public struct PrimerBindingHit: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let start: Int
    public let end: Int
    public let strand: Int
    public let mismatches: Int

    public init(id: UUID = UUID(), start: Int, end: Int, strand: Int, mismatches: Int) {
        self.id = id
        self.start = start
        self.end = end
        self.strand = strand
        self.mismatches = mismatches
    }
}

/// 候选引物对结果
public struct PrimerPairCandidate: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let rank: Int
    public let forward: PrimerMetrics
    public let reverse: PrimerMetrics
    /// 正向引物在模板正链上的 1-based 起止坐标
    public let forwardStart: Int
    public let forwardEnd: Int
    /// 反向引物在模板正链上的 1-based 起止坐标
    public let reverseStart: Int
    public let reverseEnd: Int
    public let productLength: Int
    public let productGCPercent: Double
    public let tmDifference: Double
    public let heteroDimer: StructureAlignment?
    public let penaltyScore: Double
    public let offTargetRiskCount: Int

    public init(
        id: UUID = UUID(),
        rank: Int,
        forward: PrimerMetrics,
        reverse: PrimerMetrics,
        forwardStart: Int,
        forwardEnd: Int,
        reverseStart: Int,
        reverseEnd: Int,
        productLength: Int,
        productGCPercent: Double,
        tmDifference: Double,
        heteroDimer: StructureAlignment?,
        penaltyScore: Double,
        offTargetRiskCount: Int
    ) {
        self.id = id
        self.rank = rank
        self.forward = forward
        self.reverse = reverse
        self.forwardStart = forwardStart
        self.forwardEnd = forwardEnd
        self.reverseStart = reverseStart
        self.reverseEnd = reverseEnd
        self.productLength = productLength
        self.productGCPercent = productGCPercent
        self.tmDifference = tmDifference
        self.heteroDimer = heteroDimer
        self.penaltyScore = penaltyScore
        self.offTargetRiskCount = offTargetRiskCount
    }
}

/// 纯 Swift 引物热力学计算器（SantaLucia 1998 + Owczarzy 2004/2008）
public enum PrimerThermodynamics {

    /// SantaLucia (1998) PNAS 95:1460-1465 统一 DNA 最近邻参数（ΔH kcal/mol, ΔS cal/(mol·K)）
    /// 碱基编码：A=0, C=1, G=2, T=3
    private static let nnDH: [[Double]] = [
        //  A      C      G      T
        [-7.9,  -8.4,  -7.8,  -7.2], // A
        [-8.5,  -8.0, -10.6,  -7.8], // C
        [-8.2,  -9.8,  -8.0,  -8.4], // G
        [-7.2,  -8.2,  -8.5,  -7.9]  // T
    ]

    private static let nnDS: [[Double]] = [
        //   A      C      G      T
        [-22.2, -22.4, -21.0, -20.4], // A
        [-22.7, -19.9, -27.2, -21.0], // C
        [-22.2, -24.4, -19.9, -22.4], // G
        [-21.3, -22.2, -22.7, -22.2]  // T
    ]

    /// 37 °C (310.15 K) 下的最近邻 ΔG = ΔH - T*ΔS/1000 (kcal/mol)
    private static let nnDG37: [[Double]] = {
        var m = Array(repeating: Array(repeating: 0.0, count: 4), count: 4)
        for i in 0..<4 {
            for j in 0..<4 {
                m[i][j] = nnDH[i][j] - 310.15 * (nnDS[i][j] / 1000.0)
            }
        }
        return m
    }()

    private static func baseIndex(_ b: UInt8) -> Int {
        switch b {
        case 65, 97: return 0  // A
        case 67, 99: return 1  // C
        case 71, 103: return 2 // G
        case 84, 116, 85, 117: return 3 // T/U
        default: return -1
        }
    }

    private static func isWatsonCrick(_ a: UInt8, _ b: UInt8) -> Bool {
        (a == 65 && b == 84) || (a == 84 && b == 65) ||
        (a == 67 && b == 71) || (a == 71 && b == 67)
    }

    /// 清洗为纯大写 ACGT 序列（U 转为 T）
    public static func cleanDNA(_ input: String) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(input.utf8.count)
        for b in input.utf8 {
            switch b {
            case 65, 97: out.append(65)
            case 67, 99: out.append(67)
            case 71, 103: out.append(71)
            case 84, 116, 85, 117: out.append(84)
            default: break
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 计算 SantaLucia 1998 + Owczarzy 2004/2008 盐校正 Tm (°C)
    public static func calculateTm(sequence: String, conditions: PrimerReactionConditions = PrimerReactionConditions()) -> Double {
        let cleaned = cleanDNA(sequence)
        let bytes = Array(cleaned.utf8)
        let n = bytes.count
        guard n >= 2 else { return 0.0 }

        var dH = 0.0
        var dS = 0.0
        var gcCount = 0

        for i in 0..<n {
            if bytes[i] == 67 || bytes[i] == 71 { gcCount += 1 }
        }
        let fGC = Double(gcCount) / Double(n)

        // 端基起始参数（SantaLucia 1998）
        let firstIsGC = (bytes[0] == 67 || bytes[0] == 71)
        let lastIsGC = (bytes[n - 1] == 67 || bytes[n - 1] == 71)
        dH += firstIsGC ? 0.1 : 2.3
        dS += firstIsGC ? -2.8 : 4.1
        dH += lastIsGC ? 0.1 : 2.3
        dS += lastIsGC ? -2.8 : 4.1

        // 累加最近邻二核苷酸步进
        for i in 0..<(n - 1) {
            let b1 = baseIndex(bytes[i])
            let b2 = baseIndex(bytes[i + 1])
            if b1 >= 0 && b2 >= 0 {
                dH += nnDH[b1][b2]
                dS += nnDS[b1][b2]
            }
        }

        // 自互补对称校正
        let isSelfComp = (cleaned == TranslationEngine.reverseComplement(cleaned))
        if isSelfComp {
            dS += -1.4
        }

        let R = 1.987 // cal/(mol·K)
        let ctMolar = max(1e-12, conditions.primerConcNM * 1e-9)
        let effConc = isSelfComp ? ctMolar : (ctMolar / 4.0)
        let denom = dS + R * log(effConc)
        guard denom != 0 else { return 0.0 }

        // 1 M Na+ 下的 Tm (Kelvin)
        let tm1MK = (dH * 1000.0) / denom
        guard tm1MK > 0 else { return 0.0 }

        let monM = max(1e-6, conditions.monovalentMM * 1e-3)
        let freeMgM = max(0.0, (conditions.magnesiumMM - conditions.dntpMM) * 1e-3)

        let invTmK: Double
        if freeMgM <= 0 {
            // Owczarzy (2004) 一价阳离子校正
            let lnNa = log(monM)
            invTmK = (1.0 / tm1MK)
                + (4.29 * fGC - 3.95) * 1e-5 * lnNa
                + 9.40 * 1e-6 * lnNa * lnNa
        } else {
            // Owczarzy (2008) Biochemistry 47:5336-5353 Mg2+/Na+ 混合离子三区段校正
            let ratio = sqrt(freeMgM) / monM
            let lnMg = log(freeMgM)
            let nPairs = Double(n - 1)

            if ratio < 0.22 {
                // 一价主导
                let lnNa = log(monM)
                invTmK = (1.0 / tm1MK)
                    + (4.29 * fGC - 3.95) * 1e-5 * lnNa
                    + 9.40 * 1e-6 * lnNa * lnNa
            } else {
                var a = 3.92e-5
                let b = -9.11e-6
                let c = 6.26e-5
                var d = 1.42e-5
                let e = -4.82e-4
                let f = 5.25e-4
                var g = 8.31e-5

                if ratio < 6.0 {
                    // 混合区段：a, d, g 随一价离子浓度调制
                    let mon = monM
                    a = 3.92e-5 * (0.843 - 0.352 * sqrt(mon) * log(mon))
                    d = 1.42e-5 * (1.279 - 4.03e-3 * log(mon) - 8.03e-3 * pow(log(mon), 2))
                    g = 8.31e-5 * (0.486 - 0.258 * log(mon) + 5.25e-3 * pow(log(mon), 3))
                }
                invTmK = (1.0 / tm1MK)
                    + a
                    + b * lnMg
                    + fGC * (c + d * lnMg)
                    + (1.0 / (2.0 * nPairs)) * (e + f * lnMg + g * lnMg * lnMg)
            }
        }

        return (1.0 / invTmK) - 273.15
    }

    /// 计算 3' 端五聚体 ΔG37°C (kcal/mol)
    public static func endStability3PrimeDG(sequence: String) -> Double {
        let cleaned = cleanDNA(sequence)
        let bytes = Array(cleaned.utf8)
        let n = bytes.count
        guard n >= 2 else { return 0.0 }
        let start = max(0, n - 5)
        var dg = (bytes[n - 1] == 67 || bytes[n - 1] == 71) ? 0.98 : 1.03 // 端基起始 ΔG37
        for i in start..<(n - 1) {
            let b1 = baseIndex(bytes[i])
            let b2 = baseIndex(bytes[i + 1])
            if b1 >= 0 && b2 >= 0 {
                dg += nnDG37[b1][b2]
            }
        }
        return dg
    }

    /// 发夹结构（Stem-Loop）热力学预测（37 °C）
    public static func predictHairpin(sequence: String) -> StructureAlignment? {
        let cleaned = cleanDNA(sequence)
        let bytes = Array(cleaned.utf8)
        let n = bytes.count
        guard n >= 9 else { return nil }

        // SantaLucia (2004) 最小环起始能惩罚 (kcal/mol)
        func loopPenalty(_ loopLen: Int) -> Double {
            switch loopLen {
            case 3: return 5.4
            case 4: return 4.6
            case 5: return 4.7
            case 6: return 5.0
            case 7: return 5.3
            case 8: return 5.5
            default: return 5.6 + 1.75 * 0.001987 * 310.15 * log(Double(loopLen) / 8.0)
            }
        }

        var bestDG = 0.0
        var bestTuple: (s1: Int, s2: Int, stemLen: Int, loopLen: Int)? = nil

        for loopLen in 3...min(10, n - 6) {
            for s1 in 0..<(n - loopLen - 3) {
                // 尝试从 s1 向左/向右找最长互补茎：茎左段 [s1, s1+k-1] 对 茎右段 [rEnd-k+1, rEnd]
                let rightStart = s1 + loopLen
                let maxPossibleStem = min(s1 + 1, n - rightStart)
                // 检查以 s1 为茎内侧左端、rightStart 为茎内侧右端向外延伸的茎
                var k = 0
                while k < maxPossibleStem && isWatsonCrick(bytes[s1 - k], bytes[rightStart + k]) {
                    k += 1
                }
                guard k >= 3 else { continue }
                let leftOuter = s1 - k + 1
                var stemDG = loopPenalty(loopLen)
                for step in 0..<(k - 1) {
                    let b1 = baseIndex(bytes[leftOuter + step])
                    let b2 = baseIndex(bytes[leftOuter + step + 1])
                    if b1 >= 0 && b2 >= 0 {
                        stemDG += nnDG37[b1][b2]
                    }
                }
                // 端基 A-T 惩罚
                if bytes[leftOuter] == 65 || bytes[leftOuter] == 84 { stemDG += 0.5 }
                if bytes[s1] == 65 || bytes[s1] == 84 { stemDG += 0.5 }

                if stemDG < bestDG {
                    bestDG = stemDG
                    bestTuple = (leftOuter, rightStart, k, loopLen)
                }
            }
        }

        guard let best = bestTuple, bestDG < -0.5 else { return nil }
        let leftStem = String(decoding: bytes[best.s1..<(best.s1 + best.stemLen)], as: UTF8.self)
        let loopSeq = String(decoding: bytes[(best.s1 + best.stemLen)..<best.s2], as: UTF8.self)
        let rightStemRev = String(decoding: bytes[best.s2..<(best.s2 + best.stemLen)].reversed(), as: UTF8.self)
        let bonds = String(repeating: "|", count: best.stemLen)

        return StructureAlignment(
            deltaG: bestDG,
            matchedBases: best.stemLen,
            topLine: "5'-\(leftStem)\\",
            bondLine: "   \(bonds)  (\(loopSeq))",
            bottomLine: "3'-\(rightStemRev)/"
        )
    }

    /// 预测自二聚体或异源二聚体（无缺口滑动比对，37 °C）
    public static func predictDimer(seqA: String, seqB: String) -> StructureAlignment? {
        let a = Array(cleanDNA(seqA).utf8)
        let bFwd = Array(cleanDNA(seqB).utf8)
        guard a.count >= 4 && bFwd.count >= 4 else { return nil }
        let bRev = Array(bFwd.reversed()) // 3' -> 5' 方向与 a (5' -> 3') 配对

        let nA = a.count
        let nB = bRev.count
        var bestDG = 0.0
        var bestShift = 0
        var bestMatches = 0

        // shift = bRev[0] 相对 a[0] 的偏移，范围 [-(nB-3), nA-3]
        for shift in -(nB - 3)...(nA - 3) {
            let ovStart = max(0, shift)
            let ovEnd = min(nA, shift + nB)
            let ovLen = ovEnd - ovStart
            guard ovLen >= 3 else { continue }

            // 找出该偏移下最优的连续互补螺旋段（允许段间独立评估，取最负 ΔG）
            var runStart = -1
            var bestLocalDG = 0.0
            var totalMatched = 0

            for i in ovStart..<ovEnd {
                let j = i - shift
                let match = isWatsonCrick(a[i], bRev[j])
                if match {
                    totalMatched += 1
                    if runStart == -1 { runStart = i }
                }
                if !match || i == ovEnd - 1 {
                    if runStart != -1 {
                        let runEnd = match ? i : (i - 1)
                        let runLen = runEnd - runStart + 1
                        if runLen >= 3 {
                            var dg = 1.96 // 双链起始 ΔG37
                            for p in runStart..<runEnd {
                                let b1 = baseIndex(a[p])
                                let b2 = baseIndex(a[p + 1])
                                if b1 >= 0 && b2 >= 0 {
                                    dg += nnDG37[b1][b2]
                                }
                            }
                            if a[runStart] == 65 || a[runStart] == 84 { dg += 0.5 }
                            if a[runEnd] == 65 || a[runEnd] == 84 { dg += 0.5 }
                            // 若涉及任意一条引物的 3' 末端，轻微加权凸显延伸风险
                            let touches3PrimeA = (runEnd == nA - 1)
                            let touches3PrimeB = ((runStart - shift) == 0)
                            if touches3PrimeA && touches3PrimeB {
                                dg -= 0.8
                            }
                            if dg < bestLocalDG {
                                bestLocalDG = dg
                            }
                        }
                        runStart = -1
                    }
                }
            }

            if bestLocalDG < bestDG {
                bestDG = bestLocalDG
                bestShift = shift
                bestMatches = totalMatched
            }
        }

        guard bestDG < -1.0 else { return nil }

        // 构建三行 ASCII 配对图
        let leftPadA = bestShift < 0 ? -bestShift : 0
        let leftPadB = bestShift > 0 ? bestShift : 0
        let totalWidth = max(leftPadA + nA, leftPadB + nB)

        var bondChars: [Character] = Array(repeating: " ", count: totalWidth)
        let ovStart = max(0, bestShift)
        let ovEnd = min(nA, bestShift + nB)
        for i in ovStart..<ovEnd {
            let j = i - bestShift
            if isWatsonCrick(a[i], bRev[j]) {
                bondChars[leftPadA + i] = "|"
            }
        }

        let topLine = String(repeating: " ", count: leftPadA) + "5'-" + String(decoding: a, as: UTF8.self) + "-3'"
        let bondLine = "   " + String(bondChars)
        let bottomLine = String(repeating: " ", count: leftPadB) + "3'-" + String(decoding: bRev, as: UTF8.self) + "-5'"

        return StructureAlignment(
            deltaG: bestDG,
            matchedBases: bestMatches,
            topLine: topLine,
            bondLine: bondLine,
            bottomLine: bottomLine
        )
    }

    public static func predictSelfDimer(sequence: String) -> StructureAlignment? {
        predictDimer(seqA: sequence, seqB: sequence)
    }

    /// 全面分析单条引物
    public static func analyzePrimer(
        _ sequence: String,
        conditions: PrimerReactionConditions = PrimerReactionConditions()
    ) -> PrimerMetrics {
        let cleaned = cleanDNA(sequence)
        let bytes = Array(cleaned.utf8)
        let n = bytes.count
        guard n > 0 else {
            return PrimerMetrics(
                sequence: "", length: 0, gcPercent: 0, tmCelsius: 0,
                gcClamp3PrimeCount: 0, maxHomopolymer: 0, endStability3PrimeDG: 0,
                hairpin: nil, selfDimer: nil, warnings: []
            )
        }

        var gc = 0
        var maxRun = 1
        var curRun = 1
        for i in 0..<n {
            if bytes[i] == 67 || bytes[i] == 71 { gc += 1 }
            if i > 0 {
                if bytes[i] == bytes[i - 1] {
                    curRun += 1
                    if curRun > maxRun { maxRun = curRun }
                } else {
                    curRun = 1
                }
            }
        }
        let gcPct = Double(gc) * 100.0 / Double(n)
        let clampStart = max(0, n - 5)
        var clampCount = 0
        for i in clampStart..<n {
            if bytes[i] == 67 || bytes[i] == 71 { clampCount += 1 }
        }

        let tm = calculateTm(sequence: cleaned, conditions: conditions)
        let endDG = endStability3PrimeDG(sequence: cleaned)
        let hairpin = predictHairpin(sequence: cleaned)
        let selfDimer = predictSelfDimer(sequence: cleaned)

        var warnings: [String] = []
        if n < 18 || n > 30 { warnings.append("Length \(n) nt outside 18–30 nt") }
        if gcPct < 35.0 || gcPct > 65.0 { warnings.append(String(format: "GC %.1f%% outside 35–65%%", gcPct)) }
        if maxRun >= 5 { warnings.append("Homopolymer run of \(maxRun) nt") }
        if clampCount == 0 { warnings.append("No 3' GC clamp") }
        if clampCount >= 4 { warnings.append("Strong 3' GC clamp (\(clampCount)/5)") }
        if endDG < -9.0 { warnings.append(String(format: "Sticky 3' end (ΔG %.1f kcal/mol)", endDG)) }
        if let hp = hairpin, hp.deltaG < -3.0 { warnings.append(String(format: "Hairpin risk (ΔG %.1f)", hp.deltaG)) }
        if let sd = selfDimer, sd.deltaG < -6.0 { warnings.append(String(format: "Self-dimer risk (ΔG %.1f)", sd.deltaG)) }

        return PrimerMetrics(
            sequence: cleaned,
            length: n,
            gcPercent: gcPct,
            tmCelsius: tm,
            gcClamp3PrimeCount: clampCount,
            maxHomopolymer: maxRun,
            endStability3PrimeDG: endDG,
            hairpin: hairpin,
            selfDimer: selfDimer,
            warnings: warnings
        )
    }

    /// 在模板序列上查找引物结合位点（精确匹配与最多 maxMismatches 错配，扫描正负双链）
    public static func findBindingSites(
        primer: String,
        in template: String,
        maxMismatches: Int = 2
    ) -> [PrimerBindingHit] {
        let pClean = cleanDNA(primer)
        let tClean = cleanDNA(template)
        let pBytes = Array(pClean.utf8)
        let tBytes = Array(tClean.utf8)
        let pLen = pBytes.count
        let tLen = tBytes.count
        guard pLen >= 8, tLen >= pLen else { return [] }

        let pRevBytes = Array(TranslationEngine.reverseComplement(pClean).utf8)
        var hits: [PrimerBindingHit] = []

        for s in 0...(tLen - pLen) {
            var mmFwd = 0
            for k in 0..<pLen {
                if tBytes[s + k] != pBytes[k] {
                    mmFwd += 1
                    if mmFwd > maxMismatches { break }
                }
            }
            if mmFwd <= maxMismatches {
                hits.append(PrimerBindingHit(start: s + 1, end: s + pLen, strand: 1, mismatches: mmFwd))
            }

            var mmRev = 0
            for k in 0..<pLen {
                if tBytes[s + k] != pRevBytes[k] {
                    mmRev += 1
                    if mmRev > maxMismatches { break }
                }
            }
            if mmRev <= maxMismatches {
                hits.append(PrimerBindingHit(start: s + 1, end: s + pLen, strand: -1, mismatches: mmRev))
            }
        }

        return hits.sorted { ($0.mismatches, $0.start) < ($1.mismatches, $1.start) }
    }
}

/// 纯 Swift PCR / RT-qPCR 引物自动设计引擎
public enum PrimerDesignEngine {

    private struct SingleCandidate {
        let start0: Int // 0-based on template + strand
        let end0: Int   // 0-based inclusive on template + strand
        let metrics: PrimerMetrics
        let offTargetCount: Int
        let singlePenalty: Double
    }

    /// 为模板 DNA 自动设计并排序候选引物对
    public static func designPairs(
        template: String,
        params: PrimerDesignParameters
    ) -> [PrimerPairCandidate] {
        let cleanTpl = PrimerThermodynamics.cleanDNA(template)
        let bytes = Array(cleanTpl.utf8)
        let n = bytes.count
        let minLen = max(14, params.primerLenMin)
        let maxLen = max(minLen, min(35, params.primerLenMax))
        guard n >= minLen * 2 else { return [] }

        // 1. O(L) 构建模板正负链 12-mer 频次索引，用于评估引物 3' 端特异性
        let kmerLen = 12
        var kmerFreq: [UInt32: Int] = [:]
        if n >= kmerLen {
            kmerFreq.reserveCapacity(min(n * 2, 200_000))
            func encode2Bit(_ b: UInt8) -> UInt32 {
                switch b {
                case 65: return 0
                case 67: return 1
                case 71: return 2
                default: return 3
                }
            }
            let mask: UInt32 = (1 << (2 * kmerLen)) - 1
            var fwdCode: UInt32 = 0
            for i in 0..<n {
                fwdCode = ((fwdCode << 2) | encode2Bit(bytes[i])) & mask
                if i >= kmerLen - 1 {
                    kmerFreq[fwdCode, default: 0] += 1
                }
            }
            let rcBytes = Array(TranslationEngine.reverseComplement(cleanTpl).utf8)
            var revCode: UInt32 = 0
            for i in 0..<n {
                revCode = ((revCode << 2) | encode2Bit(rcBytes[i])) & mask
                if i >= kmerLen - 1 {
                    kmerFreq[revCode, default: 0] += 1
                }
            }
        }

        func offTargetCountFor3Prime(_ primerSeq: String) -> Int {
            let pBytes = Array(primerSeq.utf8)
            guard pBytes.count >= kmerLen else { return 0 }
            var code: UInt32 = 0
            for i in (pBytes.count - kmerLen)..<pBytes.count {
                let v: UInt32
                switch pBytes[i] {
                case 65: v = 0
                case 67: v = 1
                case 71: v = 2
                default: v = 3
                }
                code = (code << 2) | v
            }
            let freq = kmerFreq[code] ?? 1
            return max(0, freq - 1)
        }

        // 2. 确定正反向引物搜索坐标范围（0-based）
        let pMin = max(minLen * 2, params.productSizeMin)
        let pMax = max(pMin, min(n, params.productSizeMax))

        let fwdSearchStart: Int
        let fwdSearchEnd: Int
        let revSearchStart: Int
        let revSearchEnd: Int

        if let tStart1 = params.targetStart, let tEnd1 = params.targetEnd {
            let ts = max(0, min(n - 1, min(tStart1, tEnd1) - 1))
            let te = max(ts, min(n - 1, max(tStart1, tEnd1) - 1))
            let targetSpan = te - ts + 1
            if targetSpan + minLen * 2 <= pMax && ts >= minLen && (n - 1 - te) >= minLen {
                // 两端侧翼扩增选定区域
                fwdSearchStart = max(0, te - pMax + 1)
                fwdSearchEnd = max(fwdSearchStart, ts - minLen)
                revSearchStart = min(n - minLen, te + 1)
                revSearchEnd = min(n - minLen, ts + pMax - minLen)
            } else {
                // 选区本身作为扩增模板范围
                fwdSearchStart = ts
                fwdSearchEnd = max(ts, min(te - minLen + 1, n - minLen))
                revSearchStart = min(n - minLen, ts + pMin - maxLen)
                revSearchEnd = min(n - minLen, te - minLen + 1)
            }
        } else {
            fwdSearchStart = 0
            fwdSearchEnd = max(0, n - pMin)
            revSearchStart = max(0, pMin - maxLen)
            revSearchEnd = max(0, n - minLen)
        }

        let fwdStride = max(1, (fwdSearchEnd - fwdSearchStart) / 600)
        let revStride = max(1, (revSearchEnd - revSearchStart) / 600)

        func evaluateCandidate(start0: Int, len: Int, isReverse: Bool) -> SingleCandidate? {
            let end0 = start0 + len - 1
            guard start0 >= 0 && end0 < n else { return nil }
            let rawSlice = String(decoding: bytes[start0...end0], as: UTF8.self)
            let primerSeq = isReverse ? TranslationEngine.reverseComplement(rawSlice) : rawSlice

            // 快速预筛 GC% 与均聚物
            let pBytes = Array(primerSeq.utf8)
            var gc = 0
            var maxRun = 1
            var curRun = 1
            for i in 0..<pBytes.count {
                if pBytes[i] == 67 || pBytes[i] == 71 { gc += 1 }
                if i > 0 {
                    if pBytes[i] == pBytes[i - 1] {
                        curRun += 1
                        if curRun > maxRun { maxRun = curRun }
                    } else {
                        curRun = 1
                    }
                }
            }
            let gcPct = Double(gc) * 100.0 / Double(pBytes.count)
            guard gcPct >= params.gcMin && gcPct <= params.gcMax else { return nil }
            guard maxRun <= params.maxPolyX else { return nil }

            let tm = PrimerThermodynamics.calculateTm(sequence: primerSeq, conditions: params.conditions)
            guard tm >= params.tmMin && tm <= params.tmMax else { return nil }

            let metrics = PrimerThermodynamics.analyzePrimer(primerSeq, conditions: params.conditions)
            if params.require3PrimeGCClamp && (metrics.gcClamp3PrimeCount < 1 || metrics.gcClamp3PrimeCount > 3) {
                return nil
            }

            let offTarget = offTargetCountFor3Prime(primerSeq)
            var penalty = abs(metrics.tmCelsius - params.tmOpt) * 1.5
                + abs(Double(metrics.length - params.primerLenOpt)) * 0.4
                + abs(metrics.gcPercent - 50.0) * 0.08
                + Double(offTarget) * 4.0
            if let hp = metrics.hairpin, hp.deltaG < -2.0 {
                penalty += abs(hp.deltaG + 2.0) * 1.8
            }
            if let sd = metrics.selfDimer, sd.deltaG < -5.0 {
                penalty += abs(sd.deltaG + 5.0) * 1.5
            }
            if metrics.endStability3PrimeDG < -9.0 {
                penalty += abs(metrics.endStability3PrimeDG + 9.0) * 1.2
            }
            if metrics.gcClamp3PrimeCount == 0 || metrics.gcClamp3PrimeCount >= 4 {
                penalty += 1.5
            }

            return SingleCandidate(
                start0: start0,
                end0: end0,
                metrics: metrics,
                offTargetCount: offTarget,
                singlePenalty: penalty
            )
        }

        // 3. 收集正向与反向候选池（按空间分桶保留最优，避免全挤在同一个坐标）
        func collectPool(rangeStart: Int, rangeEnd: Int, strideStep: Int, isReverse: Bool) -> [SingleCandidate] {
            guard rangeStart <= rangeEnd else { return [] }
            var bestAtPos: [SingleCandidate] = []
            var pos = rangeStart
            while pos <= rangeEnd {
                var bestHere: SingleCandidate?
                for len in minLen...maxLen {
                    if let cand = evaluateCandidate(start0: pos, len: len, isReverse: isReverse) {
                        if bestHere == nil || cand.singlePenalty < bestHere!.singlePenalty {
                            bestHere = cand
                        }
                    }
                }
                if let b = bestHere {
                    bestAtPos.append(b)
                }
                pos += strideStep
            }
            // 按惩罚值排序并保留最多 90 个空间分散的优质候选
            let sorted = bestAtPos.sorted { $0.singlePenalty < $1.singlePenalty }
            var selected: [SingleCandidate] = []
            for cand in sorted {
                if selected.count >= 90 { break }
                if !selected.contains(where: { abs($0.start0 - cand.start0) < 4 }) {
                    selected.append(cand)
                }
            }
            return selected
        }

        let fwdPool = collectPool(rangeStart: fwdSearchStart, rangeEnd: fwdSearchEnd, strideStep: fwdStride, isReverse: false)
        let revPool = collectPool(rangeStart: revSearchStart, rangeEnd: revSearchEnd, strideStep: revStride, isReverse: true)
        guard !fwdPool.isEmpty && !revPool.isEmpty else { return [] }

        // 4. 配对并综合评分
        var pairs: [PrimerPairCandidate] = []
        for f in fwdPool {
            for r in revPool {
                guard r.start0 > f.end0 else { continue }
                let prodLen = r.end0 - f.start0 + 1
                guard prodLen >= pMin && prodLen <= pMax else { continue }
                let tmDiff = abs(f.metrics.tmCelsius - r.metrics.tmCelsius)
                guard tmDiff <= params.maxTmDiff else { continue }

                let hetero = PrimerThermodynamics.predictDimer(seqA: f.metrics.sequence, seqB: r.metrics.sequence)
                var totalPenalty = f.singlePenalty + r.singlePenalty + tmDiff * 2.0
                if let hd = hetero, hd.deltaG < -5.0 {
                    totalPenalty += abs(hd.deltaG + 5.0) * 2.0
                }

                // 产物 GC%
                var pGC = 0
                for idx in f.start0...r.end0 {
                    if bytes[idx] == 67 || bytes[idx] == 71 { pGC += 1 }
                }
                let prodGCPct = Double(pGC) * 100.0 / Double(prodLen)

                pairs.append(PrimerPairCandidate(
                    rank: 0,
                    forward: f.metrics,
                    reverse: r.metrics,
                    forwardStart: f.start0 + 1,
                    forwardEnd: f.end0 + 1,
                    reverseStart: r.start0 + 1,
                    reverseEnd: r.end0 + 1,
                    productLength: prodLen,
                    productGCPercent: prodGCPct,
                    tmDifference: tmDiff,
                    heteroDimer: hetero,
                    penaltyScore: totalPenalty,
                    offTargetRiskCount: f.offTargetCount + r.offTargetCount
                ))
            }
        }

        // 5. 按惩罚值排序并去重（避免几乎重合的引物对占满榜单）
        let sortedPairs = pairs.sorted { $0.penaltyScore < $1.penaltyScore }
        var finalPairs: [PrimerPairCandidate] = []
        for p in sortedPairs {
            if finalPairs.count >= params.maxResults { break }
            let tooClose = finalPairs.contains {
                abs($0.forwardStart - p.forwardStart) < 10 && abs($0.reverseEnd - p.reverseEnd) < 10
            }
            if !tooClose {
                finalPairs.append(PrimerPairCandidate(
                    id: p.id,
                    rank: finalPairs.count + 1,
                    forward: p.forward,
                    reverse: p.reverse,
                    forwardStart: p.forwardStart,
                    forwardEnd: p.forwardEnd,
                    reverseStart: p.reverseStart,
                    reverseEnd: p.reverseEnd,
                    productLength: p.productLength,
                    productGCPercent: p.productGCPercent,
                    tmDifference: p.tmDifference,
                    heteroDimer: p.heteroDimer,
                    penaltyScore: p.penaltyScore,
                    offTargetRiskCount: p.offTargetRiskCount
                ))
            }
        }
        return finalPairs
    }

    public static func pairToFeatures(_ pair: PrimerPairCandidate, labelPrefix: String) -> [SequenceFeature] {
        [
            SequenceFeature(
                type: "primer_bind",
                label: "\(labelPrefix)_F\(pair.rank)",
                start: pair.forwardStart,
                end: pair.forwardEnd,
                strand: 1,
                qualifiers: [
                    "sequence": pair.forward.sequence,
                    "tm": String(format: "%.1f°C", pair.forward.tmCelsius),
                    "gc": String(format: "%.1f%%", pair.forward.gcPercent),
                    "product_bp": "\(pair.productLength)"
                ]
            ),
            SequenceFeature(
                type: "primer_bind",
                label: "\(labelPrefix)_R\(pair.rank)",
                start: pair.reverseStart,
                end: pair.reverseEnd,
                strand: -1,
                qualifiers: [
                    "sequence": pair.reverse.sequence,
                    "tm": String(format: "%.1f°C", pair.reverse.tmCelsius),
                    "gc": String(format: "%.1f%%", pair.reverse.gcPercent),
                    "product_bp": "\(pair.productLength)"
                ]
            )
        ]
    }

    public static func pairOrderText(_ pair: PrimerPairCandidate, baseName: String) -> String {
        let safe = baseName.replacingOccurrences(of: " ", with: "_")
        return """
        \(safe)_F\(pair.rank)\t\(pair.forward.sequence)\t\(pair.forward.length)nt\tTm=\(String(format: "%.1f", pair.forward.tmCelsius))C\tGC=\(String(format: "%.1f", pair.forward.gcPercent))%
        \(safe)_R\(pair.rank)\t\(pair.reverse.sequence)\t\(pair.reverse.length)nt\tTm=\(String(format: "%.1f", pair.reverse.tmCelsius))C\tGC=\(String(format: "%.1f", pair.reverse.gcPercent))%
        # Amplicon: \(pair.productLength) bp (\(pair.forwardStart)..\(pair.reverseEnd)), ΔTm=\(String(format: "%.2f", pair.tmDifference))°C
        """
    }

    public static func pairsToTSV(_ pairs: [PrimerPairCandidate], sequenceName: String) -> String {
        var lines = [
            "Sequence\tRank\tForward_5to3\tFwd_Start\tFwd_End\tFwd_Len\tFwd_Tm_C\tFwd_GC_Pct\tReverse_5to3\tRev_Start\tRev_End\tRev_Len\tRev_Tm_C\tRev_GC_Pct\tProduct_bp\tProduct_GC_Pct\tDelta_Tm_C\tHeteroDimer_dG\tPenalty"
        ]
        for p in pairs {
            let hdStr = p.heteroDimer.map { String(format: "%.2f", $0.deltaG) } ?? "0.00"
            lines.append([
                sequenceName.replacingOccurrences(of: "\t", with: " "),
                "\(p.rank)",
                p.forward.sequence,
                "\(p.forwardStart)",
                "\(p.forwardEnd)",
                "\(p.forward.length)",
                String(format: "%.2f", p.forward.tmCelsius),
                String(format: "%.1f", p.forward.gcPercent),
                p.reverse.sequence,
                "\(p.reverseStart)",
                "\(p.reverseEnd)",
                "\(p.reverse.length)",
                String(format: "%.2f", p.reverse.tmCelsius),
                String(format: "%.1f", p.reverse.gcPercent),
                "\(p.productLength)",
                String(format: "%.1f", p.productGCPercent),
                String(format: "%.2f", p.tmDifference),
                hdStr,
                String(format: "%.2f", p.penaltyScore)
            ].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
