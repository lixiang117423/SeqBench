import Foundation

/// 限制性酶切末端类型
public enum OverhangType: String, CaseIterable, Codable, Hashable, Sendable {
    case fivePrime = "5' Overhang"
    case threePrime = "3' Overhang"
    case blunt = "Blunt"

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .fivePrime: return lang.t("5' 粘性末端", "5' Overhang")
        case .threePrime: return lang.t("3' 粘性末端", "3' Overhang")
        case .blunt: return lang.t("平末端", "Blunt")
        }
    }
}

/// DNA 分子拓扑（线性或环状质粒）
public enum DNATopology: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case linear = "Linear"
    case circular = "Circular"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .linear: return lang.t("线性 DNA", "Linear")
        case .circular: return lang.t("环状质粒", "Circular")
        }
    }
}

/// NEB 限制性内切酶定义
public struct RestrictionEnzyme: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    /// 大写 IUPAC 识别序列（5'->3'）
    public let recognitionSite: String
    /// 正链切割偏移（相对于识别位点 0-based 起点；如 EcoRI GAATTC 在 G 后切 -> 1；BsaI GGTCTC(1/5) -> 7）
    public let topCutOffset: Int
    /// 互补链切割偏移（相对于识别位点 0-based 起点；如 EcoRI -> 5；BsaI -> 11）
    public let bottomCutOffset: Int
    public let isPalindromic: Bool
    public let isTypeIIS: Bool
    public let overhangType: OverhangType

    public init(name: String, site: String, topCut: Int, bottomCut: Int) {
        let upper = site.uppercased()
        self.name = name
        self.recognitionSite = upper
        self.topCutOffset = topCut
        self.bottomCutOffset = bottomCut
        self.isPalindromic = (upper == RestrictionEngine.iupacReverseComplement(upper))
        self.isTypeIIS = (topCut > upper.count || bottomCut > upper.count || topCut < 0 || bottomCut < 0)
        if topCut == bottomCut {
            self.overhangType = .blunt
        } else if topCut < bottomCut {
            self.overhangType = .fivePrime
        } else {
            self.overhangType = .threePrime
        }
    }

    /// 识别位点展示格式（如 G^AATTC 或 GGTCTC(1/5)）
    public var formattedSite: String {
        let len = recognitionSite.count
        if topCutOffset >= 0 && topCutOffset <= len && !isTypeIIS {
            let idx = recognitionSite.index(recognitionSite.startIndex, offsetBy: topCutOffset)
            return "\(recognitionSite[..<idx])^\(recognitionSite[idx...])"
        }
        if topCutOffset >= len {
            return "\(recognitionSite)(\(topCutOffset - len)/\(bottomCutOffset - len))"
        }
        return "\(recognitionSite)(\(topCutOffset)/\(bottomCutOffset))"
    }
}

/// 单个酶切命中位点（1-based 坐标）
public struct RestrictionHit: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let enzymeName: String
    public let recognitionSite: String
    /// 识别位点 1-based 起始
    public let start: Int
    /// 识别位点 1-based 终止
    public let end: Int
    /// 正链切口位置（1-based，表示该碱基之后切开，范围 1...L）
    public let cutPosition: Int
    /// 互补链切口位置（1-based）
    public let bottomCutPosition: Int
    /// 命中链向：+1 或 -1
    public let strand: Int
    public let overhangType: OverhangType

    public init(
        id: UUID = UUID(),
        enzymeName: String,
        recognitionSite: String,
        start: Int,
        end: Int,
        cutPosition: Int,
        bottomCutPosition: Int,
        strand: Int,
        overhangType: OverhangType
    ) {
        self.id = id
        self.enzymeName = enzymeName
        self.recognitionSite = recognitionSite
        self.start = start
        self.end = end
        self.cutPosition = cutPosition
        self.bottomCutPosition = bottomCutPosition
        self.strand = strand
        self.overhangType = overhangType
    }

    public func toSequenceFeature() -> SequenceFeature {
        SequenceFeature(
            type: "restriction_site",
            label: enzymeName,
            start: start,
            end: end,
            strand: strand,
            qualifiers: [
                "site": recognitionSite,
                "cut_pos": "\(cutPosition)",
                "overhang": overhangType.rawValue
            ]
        )
    }
}

/// 单个酶在当前序列中的切点汇总
public struct EnzymeCutSummary: Identifiable, Hashable, Sendable {
    public var id: String { enzyme.name }
    public let enzyme: RestrictionEnzyme
    public let hits: [RestrictionHit]
    public var cutCount: Int { hits.count }

    public init(enzyme: RestrictionEnzyme, hits: [RestrictionHit]) {
        self.enzyme = enzyme
        self.hits = hits
    }
}

/// 模拟酶切片段
public struct DigestFragment: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let index: Int
    public let start: Int
    public let end: Int
    public let length: Int
    public let wrapsOrigin: Bool
    public let leftEnzyme: String
    public let rightEnzyme: String
    public let gcPercent: Double

    public init(
        id: UUID = UUID(),
        index: Int,
        start: Int,
        end: Int,
        length: Int,
        wrapsOrigin: Bool,
        leftEnzyme: String,
        rightEnzyme: String,
        gcPercent: Double
    ) {
        self.id = id
        self.index = index
        self.start = start
        self.end = end
        self.length = length
        self.wrapsOrigin = wrapsOrigin
        self.leftEnzyme = leftEnzyme
        self.rightEnzyme = rightEnzyme
        self.gcPercent = gcPercent
    }
}

/// 虚拟电泳常用 DNA Marker
public enum DNAStandardLadder: String, CaseIterable, Identifiable, Sendable {
    case kb1Plus = "1 kb Plus"
    case bp100 = "100 bp"
    case lambdaHindIII = "λ-HindIII"

    public var id: String { rawValue }

    public var bands: [(bp: Int, isBright: Bool)] {
        switch self {
        case .kb1Plus:
            return [
                (10000, false), (8000, false), (6000, false), (5000, false),
                (4000, false), (3000, true), (2000, false), (1500, false),
                (1200, false), (1000, true), (900, false), (800, false),
                (700, false), (600, false), (500, true), (400, false),
                (300, false), (200, false), (100, false)
            ]
        case .bp100:
            return [
                (1500, false), (1200, false), (1000, true), (900, false),
                (800, false), (700, false), (600, false), (500, true),
                (400, false), (300, false), (200, false), (100, false)
            ]
        case .lambdaHindIII:
            return [
                (23130, true), (9416, false), (6557, false), (4361, false),
                (2322, false), (2027, false), (564, false), (125, false)
            ]
        }
    }
}

/// 纯 Swift NEB 限制性内切酶库、线性/环状切点扫描与虚拟琼脂糖电泳引擎
public enum RestrictionEngine {

    /// IUPAC 碱基位掩码：A=1, C=2, G=4, T=8
    private static let iupacMaskTable: [UInt8] = {
        var t = Array(repeating: UInt8(0), count: 128)
        let pairs: [(Character, UInt8)] = [
            ("A", 1), ("C", 2), ("G", 4), ("T", 8), ("U", 8),
            ("R", 1 | 4), ("Y", 2 | 8), ("S", 2 | 4), ("W", 1 | 8),
            ("K", 4 | 8), ("M", 1 | 2),
            ("B", 2 | 4 | 8), ("D", 1 | 4 | 8), ("H", 1 | 2 | 8), ("V", 1 | 2 | 4),
            ("N", 1 | 2 | 4 | 8)
        ]
        for (ch, mask) in pairs {
            if let ascii = ch.asciiValue {
                t[Int(ascii)] = mask
                t[Int(ascii) + 32] = mask
            }
        }
        return t
    }()

    /// IUPAC 反向互补
    public static func iupacReverseComplement(_ seq: String) -> String {
        let map: [UInt8: UInt8] = [
            65: 84, 84: 65, 85: 65, 67: 71, 71: 67, // A<->T, C<->G
            82: 89, 89: 82, // R<->Y
            83: 83, 87: 87, // S<->S, W<->W
            75: 77, 77: 75, // K<->M
            66: 86, 86: 66, // B<->V
            68: 72, 72: 68, // D<->H
            78: 78          // N<->N
        ]
        let bytes = Array(seq.uppercased().utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        for b in bytes.reversed() {
            out.append(map[b] ?? b)
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// 精选 170+ 种 NEB 常用限制性内切酶库（覆盖经典 6 碱基酶、8 碱基稀切酶、Golden Gate Type IIS 酶、常用 4/5 碱基酶）
    public static let standardEnzymes: [RestrictionEnzyme] = [
        // 经典 6 碱基克隆高频酶
        RestrictionEnzyme(name: "AatII", site: "GACGTC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "Acc65I", site: "GGTACC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AccI", site: "GTMKAC", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "AclI", site: "AACGTT", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "AfeI", site: "AGCGCT", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "AflII", site: "CTTAAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AflIII", site: "ACRYGT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AgeI", site: "ACCGGT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AhdI", site: "GACNNNNNGTC", topCut: 6, bottomCut: 5),
        RestrictionEnzyme(name: "AleI", site: "CACNNNNGTG", topCut: 5, bottomCut: 5),
        RestrictionEnzyme(name: "AlwNI", site: "CAGNNNCTG", topCut: 6, bottomCut: 3),
        RestrictionEnzyme(name: "ApaI", site: "GGGCCC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "ApaLI", site: "GTGCAC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "ApoI", site: "RAATTY", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AseI", site: "ATTAAT", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "AvaI", site: "CYCGRG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "AvaII", site: "GGWCC", topCut: 1, bottomCut: 4),
        RestrictionEnzyme(name: "AvrII", site: "CCTAGG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BaeGI", site: "GKGCMC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "BamHI", site: "GGATCC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BanI", site: "GGYRCC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BanII", site: "GRGCYC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "BclI", site: "TGATCA", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BglI", site: "GCCNNNNNGGC", topCut: 7, bottomCut: 4),
        RestrictionEnzyme(name: "BglII", site: "AGATCT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BlpI", site: "GCTNAGC", topCut: 2, bottomCut: 5),
        RestrictionEnzyme(name: "BmtI", site: "GCTAGC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "BsaAI", site: "YACGTR", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "BsaBI", site: "GATNNNNATC", topCut: 5, bottomCut: 5),
        RestrictionEnzyme(name: "BsaHI", site: "GRCGYC", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "BsaWI", site: "WCCGGW", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BseYI", site: "CCCAGC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BsiEI", site: "CGRYCG", topCut: 4, bottomCut: 2),
        RestrictionEnzyme(name: "BsiHKAI", site: "GWGCWC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "BsiWI", site: "CGTACG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BsmI", site: "GAATGC", topCut: 7, bottomCut: 5),
        RestrictionEnzyme(name: "BsoBI", site: "CYCGRG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "Bsp1286I", site: "GDGCHC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "BspDI", site: "ATCGAT", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "BspEI", site: "TCCGGA", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BspHI", site: "TCATGA", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BsrBI", site: "CCGCTC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "BsrFI", site: "RCCGGY", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BsrGI", site: "TGTACA", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BssHII", site: "GCGCGC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BssSI", site: "CACGAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BstAPI", site: "GCANNNNNTGC", topCut: 7, bottomCut: 4),
        RestrictionEnzyme(name: "BstBI", site: "TTCGAA", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "BstEII", site: "GGTNACC", topCut: 1, bottomCut: 6),
        RestrictionEnzyme(name: "BstNI", site: "CCWGG", topCut: 2, bottomCut: 3),
        RestrictionEnzyme(name: "BstXI", site: "CCANNNNNNTGG", topCut: 8, bottomCut: 4),
        RestrictionEnzyme(name: "BstYI", site: "RGATCY", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "BstZ17I", site: "GTATAC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "Bsu36I", site: "CCTNAGG", topCut: 2, bottomCut: 5),
        RestrictionEnzyme(name: "BtgI", site: "CCRYGG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "ClaI", site: "ATCGAT", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "DraI", site: "TTTAAA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "DraIII", site: "CACNNNGTG", topCut: 6, bottomCut: 3),
        RestrictionEnzyme(name: "DrdI", site: "GACNNNNNNGTC", topCut: 7, bottomCut: 5),
        RestrictionEnzyme(name: "EaeI", site: "YGGCCR", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "EagI", site: "CGGCCG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "Eco53kI", site: "GAGCTC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "EcoNI", site: "CCTNNNNNAGG", topCut: 5, bottomCut: 6),
        RestrictionEnzyme(name: "EcoO109I", site: "RGGNCCY", topCut: 2, bottomCut: 5),
        RestrictionEnzyme(name: "EcoRI", site: "GAATTC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "EcoRV", site: "GATATC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "FspI", site: "TGCGCA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "HaeII", site: "RGCGCY", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "HincII", site: "GTYRAC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "HindIII", site: "AAGCTT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "HpaI", site: "GTTAAC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "KasI", site: "GGCGCC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "KpnI", site: "GGTACC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "MfeI", site: "CAATTG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "MluI", site: "ACGCGT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "MscI", site: "TGGCCA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "MslI", site: "CAYNNNNRTG", topCut: 5, bottomCut: 5),
        RestrictionEnzyme(name: "NaeI", site: "GCCGGC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "NarI", site: "GGCGCC", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "NcoI", site: "CCATGG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "NdeI", site: "CATATG", topCut: 2, bottomCut: 4),
        RestrictionEnzyme(name: "NgoMIV", site: "GCCGGC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "NheI", site: "GCTAGC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "NruI", site: "TCGCGA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "NsiI", site: "ATGCAT", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "NspI", site: "RCATGY", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "PaeR7I", site: "CTCGAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "PciI", site: "ACATGT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "PflFI", site: "GACNNNGTC", topCut: 4, bottomCut: 5),
        RestrictionEnzyme(name: "PflMI", site: "CCANNNNNTGG", topCut: 7, bottomCut: 4),
        RestrictionEnzyme(name: "PluTI", site: "GGCGCC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "PmlI", site: "CACGTG", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "PpuMI", site: "RGGWCCY", topCut: 2, bottomCut: 5),
        RestrictionEnzyme(name: "PshAI", site: "GACNNNNGTC", topCut: 5, bottomCut: 5),
        RestrictionEnzyme(name: "PsiI", site: "TTATAA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "PspOMI", site: "GGGCCC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "PspXI", site: "VCTCGAGB", topCut: 2, bottomCut: 6),
        RestrictionEnzyme(name: "PstI", site: "CTGCAG", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "PvuI", site: "CGATCG", topCut: 4, bottomCut: 2),
        RestrictionEnzyme(name: "PvuII", site: "CAGCTG", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "RsrII", site: "CGGWCCG", topCut: 2, bottomCut: 5),
        RestrictionEnzyme(name: "SacI", site: "GAGCTC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "SacII", site: "CCGCGG", topCut: 4, bottomCut: 2),
        RestrictionEnzyme(name: "SalI", site: "GTCGAC", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "ScaI", site: "AGTACT", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "SexAI", site: "ACCWGGT", topCut: 1, bottomCut: 6),
        RestrictionEnzyme(name: "SfcI", site: "CTRYAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "SfiI", site: "GGCCNNNNNGGCC", topCut: 8, bottomCut: 5),
        RestrictionEnzyme(name: "SfoI", site: "GGCGCC", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "SgrAI", site: "CRCCGGYG", topCut: 2, bottomCut: 6),
        RestrictionEnzyme(name: "SmaI", site: "CCCGGG", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "SmlI", site: "CTYRAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "SnaBI", site: "TACGTA", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "SpeI", site: "ACTAGT", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "SphI", site: "GCATGC", topCut: 5, bottomCut: 1),
        RestrictionEnzyme(name: "SspI", site: "AATATT", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "StuI", site: "AGGCCT", topCut: 3, bottomCut: 3),
        RestrictionEnzyme(name: "StyI", site: "CCWWGG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "TliI", site: "CTCGAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "XbaI", site: "TCTAGA", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "XcmI", site: "CCANNNNNNNNNTGG", topCut: 8, bottomCut: 7),
        RestrictionEnzyme(name: "XhoI", site: "CTCGAG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "XmaI", site: "CCCGGG", topCut: 1, bottomCut: 5),
        RestrictionEnzyme(name: "XmnI", site: "GAANNNNTTC", topCut: 5, bottomCut: 5),
        RestrictionEnzyme(name: "ZraI", site: "GACGTC", topCut: 3, bottomCut: 3),

        // 8 碱基稀切酶
        RestrictionEnzyme(name: "AscI", site: "GGCGCGCC", topCut: 2, bottomCut: 6),
        RestrictionEnzyme(name: "AsiSI", site: "GCGATCGC", topCut: 5, bottomCut: 3),
        RestrictionEnzyme(name: "FseI", site: "GGCCGGCC", topCut: 6, bottomCut: 2),
        RestrictionEnzyme(name: "MauBI", site: "CGCGCGCG", topCut: 2, bottomCut: 6),
        RestrictionEnzyme(name: "NotI", site: "GCGGCCGC", topCut: 2, bottomCut: 6),
        RestrictionEnzyme(name: "PacI", site: "TTAATTAA", topCut: 5, bottomCut: 3),
        RestrictionEnzyme(name: "PmeI", site: "GTTTAAAC", topCut: 4, bottomCut: 4),
        RestrictionEnzyme(name: "SbfI", site: "CCTGCAGG", topCut: 6, bottomCut: 2),
        RestrictionEnzyme(name: "SrfI", site: "GCCCGGGC", topCut: 4, bottomCut: 4),
        RestrictionEnzyme(name: "SwaI", site: "ATTTAAAT", topCut: 4, bottomCut: 4),

        // Golden Gate / Type IIS 酶
        RestrictionEnzyme(name: "BbsI", site: "GAAGAC", topCut: 8, bottomCut: 12),
        RestrictionEnzyme(name: "BsaI", site: "GGTCTC", topCut: 7, bottomCut: 11),
        RestrictionEnzyme(name: "BseRI", site: "GAGGAG", topCut: 16, bottomCut: 14),
        RestrictionEnzyme(name: "BsgI", site: "GTGCAG", topCut: 22, bottomCut: 20),
        RestrictionEnzyme(name: "BsmBI", site: "CGTCTC", topCut: 7, bottomCut: 11),
        RestrictionEnzyme(name: "BspMI", site: "ACCTGC", topCut: 10, bottomCut: 14),
        RestrictionEnzyme(name: "BtgZI", site: "GCGATG", topCut: 16, bottomCut: 20),
        RestrictionEnzyme(name: "EarI", site: "CTCTTC", topCut: 7, bottomCut: 10),
        RestrictionEnzyme(name: "Esp3I", site: "CGTCTC", topCut: 7, bottomCut: 11),
        RestrictionEnzyme(name: "FokI", site: "GGATG", topCut: 14, bottomCut: 18),
        RestrictionEnzyme(name: "HgaI", site: "GACGC", topCut: 10, bottomCut: 15),
        RestrictionEnzyme(name: "MlyI", site: "GAGTC", topCut: 10, bottomCut: 10),
        RestrictionEnzyme(name: "PaqCI", site: "CACCTGC", topCut: 11, bottomCut: 15),
        RestrictionEnzyme(name: "PleI", site: "GAGTC", topCut: 9, bottomCut: 10),
        RestrictionEnzyme(name: "SapI", site: "GCTCTTC", topCut: 8, bottomCut: 11),

        // 高频 4 / 5 碱基酶（RFLP / CAPS / 甲基化敏感）
        RestrictionEnzyme(name: "AciI", site: "CCGC", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "AluI", site: "AGCT", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "BfaI", site: "CTAG", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "BslI", site: "CCNNNNNNNGG", topCut: 7, bottomCut: 4),
        RestrictionEnzyme(name: "BsrI", site: "ACTGG", topCut: 6, bottomCut: 4),
        RestrictionEnzyme(name: "BstUI", site: "CGCG", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "CviAII", site: "CATG", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "CviQI", site: "GTAC", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "DdeI", site: "CTNAG", topCut: 1, bottomCut: 4),
        RestrictionEnzyme(name: "DpnI", site: "GATC", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "DpnII", site: "GATC", topCut: 0, bottomCut: 4),
        RestrictionEnzyme(name: "FatI", site: "CATG", topCut: 0, bottomCut: 4),
        RestrictionEnzyme(name: "Fnu4HI", site: "GCNGC", topCut: 2, bottomCut: 3),
        RestrictionEnzyme(name: "HaeIII", site: "GGCC", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "HhaI", site: "GCGC", topCut: 3, bottomCut: 1),
        RestrictionEnzyme(name: "HinP1I", site: "GCGC", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "HinfI", site: "GANTC", topCut: 1, bottomCut: 4),
        RestrictionEnzyme(name: "HpaII", site: "CCGG", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "Hpy188I", site: "TCNGA", topCut: 3, bottomCut: 2),
        RestrictionEnzyme(name: "HpyCH4IV", site: "ACGT", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "HpyCH4V", site: "TGCA", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "MboI", site: "GATC", topCut: 0, bottomCut: 4),
        RestrictionEnzyme(name: "MboII", site: "GAAGA", topCut: 13, bottomCut: 12),
        RestrictionEnzyme(name: "MluCI", site: "AATT", topCut: 0, bottomCut: 4),
        RestrictionEnzyme(name: "MnlI", site: "CCTC", topCut: 11, bottomCut: 10),
        RestrictionEnzyme(name: "MseI", site: "TTAA", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "MspI", site: "CCGG", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "NciI", site: "CCSGG", topCut: 2, bottomCut: 3),
        RestrictionEnzyme(name: "NlaIII", site: "CATG", topCut: 4, bottomCut: 0),
        RestrictionEnzyme(name: "RsaI", site: "GTAC", topCut: 2, bottomCut: 2),
        RestrictionEnzyme(name: "Sau3AI", site: "GATC", topCut: 0, bottomCut: 4),
        RestrictionEnzyme(name: "Sau96I", site: "GGNCC", topCut: 1, bottomCut: 4),
        RestrictionEnzyme(name: "ScrFI", site: "CCNGG", topCut: 2, bottomCut: 3),
        RestrictionEnzyme(name: "SfaNI", site: "GCATC", topCut: 10, bottomCut: 14),
        RestrictionEnzyme(name: "TaqI", site: "TCGA", topCut: 1, bottomCut: 3),
        RestrictionEnzyme(name: "Tsp45I", site: "GTSAC", topCut: 0, bottomCut: 5)
    ].sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    /// 提取纯 DNA 碱基掩码（RNA 的 U 视为 T）
    private static func extractBaseMasks(from sequence: String) -> ([UInt8], [UInt8]) {
        var masks: [UInt8] = []
        var rawBases: [UInt8] = []
        masks.reserveCapacity(sequence.utf8.count)
        rawBases.reserveCapacity(sequence.utf8.count)
        for b in sequence.utf8 {
            if b >= 65 && b <= 90 {
                let norm: UInt8 = (b == 85) ? 84 : b // U -> T
                masks.append(iupacMaskTable[Int(norm)])
                rawBases.append(norm)
            } else if b >= 97 && b <= 122 {
                let up = b &- 32
                let norm: UInt8 = (up == 85) ? 84 : up
                masks.append(iupacMaskTable[Int(norm)])
                rawBases.append(norm)
            }
        }
        return (masks, rawBases)
    }

    private static func patternMasks(for site: String) -> [UInt8] {
        site.utf8.map { b in b < 128 ? iupacMaskTable[Int(b)] : 0 }
    }

    private static func wrapCoordinate(_ pos1Based: Int, length: Int) -> Int {
        guard length > 0 else { return 1 }
        let mod = ((pos1Based - 1) % length + length) % length
        return mod + 1
    }

    /// 扫描所有限制性酶切位点（支持线性与环状 DNA、IUPAC 简并码及 Type IIS 正负双链）
    public static func findAllCuts(
        in sequence: String,
        topology: DNATopology,
        enzymes: [RestrictionEnzyme] = standardEnzymes
    ) -> [EnzymeCutSummary] {
        let (seqMasks, _) = extractBaseMasks(from: sequence)
        let seqLen = seqMasks.count
        guard seqLen > 0 else {
            return enzymes.map { EnzymeCutSummary(enzyme: $0, hits: []) }
        }

        let maxSiteLen = enzymes.map { $0.recognitionSite.count }.max() ?? 1
        let searchMasks: [UInt8]
        if topology == .circular && seqLen > 1 {
            let extra = min(maxSiteLen - 1, seqLen - 1)
            searchMasks = seqMasks + seqMasks.prefix(extra)
        } else {
            searchMasks = seqMasks
        }

        var summaries: [EnzymeCutSummary] = []
        summaries.reserveCapacity(enzymes.count)

        for enzyme in enzymes {
            var hits: [RestrictionHit] = []
            let siteLen = enzyme.recognitionSite.count
            guard siteLen > 0 && siteLen <= seqLen else {
                summaries.append(EnzymeCutSummary(enzyme: enzyme, hits: []))
                continue
            }

            let fwdPattern = patternMasks(for: enzyme.recognitionSite)
            let maxStart = (topology == .circular) ? (seqLen - 1) : (seqLen - siteLen)

            // 扫描正链
            if maxStart >= 0 {
                for s in 0...maxStart {
                    guard s + siteLen <= searchMasks.count else { break }
                    var matched = true
                    for k in 0..<siteLen {
                        let baseMask = searchMasks[s + k]
                        if baseMask == 0 || (baseMask & fwdPattern[k]) != baseMask {
                            matched = false
                            break
                        }
                    }
                    if matched {
                        let rawTopCut = s + enzyme.topCutOffset
                        let rawBotCut = s + enzyme.bottomCutOffset
                        if topology == .linear {
                            if rawTopCut < 1 || rawTopCut >= seqLen {
                                continue
                            }
                            let clampedBot = max(1, min(seqLen, rawBotCut))
                            hits.append(RestrictionHit(
                                enzymeName: enzyme.name,
                                recognitionSite: enzyme.formattedSite,
                                start: s + 1,
                                end: s + siteLen,
                                cutPosition: rawTopCut,
                                bottomCutPosition: clampedBot,
                                strand: 1,
                                overhangType: enzyme.overhangType
                            ))
                        } else {
                            let wrappedTop = wrapCoordinate(rawTopCut, length: seqLen)
                            let wrappedBot = wrapCoordinate(rawBotCut, length: seqLen)
                            let wrappedEnd = wrapCoordinate(s + siteLen, length: seqLen)
                            hits.append(RestrictionHit(
                                enzymeName: enzyme.name,
                                recognitionSite: enzyme.formattedSite,
                                start: s + 1,
                                end: wrappedEnd,
                                cutPosition: wrappedTop,
                                bottomCutPosition: wrappedBot,
                                strand: 1,
                                overhangType: enzyme.overhangType
                            ))
                        }
                    }
                }
            }

            // 非回文酶（如 Type IIS BsaI/BbsI/SapI 等）额外扫描负链反向互补位点
            if !enzyme.isPalindromic && maxStart >= 0 {
                let rcSite = iupacReverseComplement(enzyme.recognitionSite)
                let revPattern = patternMasks(for: rcSite)
                for s in 0...maxStart {
                    guard s + siteLen <= searchMasks.count else { break }
                    var matched = true
                    for k in 0..<siteLen {
                        let baseMask = searchMasks[s + k]
                        if baseMask == 0 || (baseMask & revPattern[k]) != baseMask {
                            matched = false
                            break
                        }
                    }
                    if matched {
                        // 负链切割坐标镜像：在识别位点 0-based [s, s + siteLen) 上，
                        // 正链切口 = (s + siteLen) - bottomCutOffset，互补链切口 = (s + siteLen) - topCutOffset
                        let rawTopCut = (s + siteLen) - enzyme.bottomCutOffset
                        let rawBotCut = (s + siteLen) - enzyme.topCutOffset
                        if topology == .linear {
                            if rawTopCut < 1 || rawTopCut >= seqLen {
                                continue
                            }
                            let clampedBot = max(1, min(seqLen, rawBotCut))
                            hits.append(RestrictionHit(
                                enzymeName: enzyme.name,
                                recognitionSite: enzyme.formattedSite,
                                start: s + 1,
                                end: s + siteLen,
                                cutPosition: rawTopCut,
                                bottomCutPosition: clampedBot,
                                strand: -1,
                                overhangType: enzyme.overhangType
                            ))
                        } else {
                            let wrappedTop = wrapCoordinate(rawTopCut, length: seqLen)
                            let wrappedBot = wrapCoordinate(rawBotCut, length: seqLen)
                            let wrappedEnd = wrapCoordinate(s + siteLen, length: seqLen)
                            hits.append(RestrictionHit(
                                enzymeName: enzyme.name,
                                recognitionSite: enzyme.formattedSite,
                                start: s + 1,
                                end: wrappedEnd,
                                cutPosition: wrappedTop,
                                bottomCutPosition: wrappedBot,
                                strand: -1,
                                overhangType: enzyme.overhangType
                            ))
                        }
                    }
                }
            }

            hits.sort { ($0.cutPosition, $0.start, $0.strand) < ($1.cutPosition, $1.start, $1.strand) }
            summaries.append(EnzymeCutSummary(enzyme: enzyme, hits: hits))
        }

        return summaries
    }

    /// 模拟单酶或多酶联合酶切片段
    public static func simulateDigest(
        sequence: String,
        selectedEnzymes: [RestrictionEnzyme],
        topology: DNATopology
    ) -> [DigestFragment] {
        let (_, bases) = extractBaseMasks(from: sequence)
        let seqLen = bases.count
        guard seqLen > 0 else { return [] }

        func gcPercentForRange(start1: Int, end1: Int, wraps: Bool) -> Double {
            var gc = 0
            var total = 0
            if !wraps {
                let lo = max(0, start1 - 1)
                let hi = min(seqLen - 1, end1 - 1)
                if lo <= hi {
                    for i in lo...hi {
                        let b = bases[i]
                        if b == 71 || b == 67 { gc += 1; total += 1 }
                        else if b == 65 || b == 84 { total += 1 }
                    }
                }
            } else {
                let lo = max(0, start1 - 1)
                if lo < seqLen {
                    for i in lo..<seqLen {
                        let b = bases[i]
                        if b == 71 || b == 67 { gc += 1; total += 1 }
                        else if b == 65 || b == 84 { total += 1 }
                    }
                }
                let hi = min(seqLen - 1, end1 - 1)
                if hi >= 0 {
                    for i in 0...hi {
                        let b = bases[i]
                        if b == 71 || b == 67 { gc += 1; total += 1 }
                        else if b == 65 || b == 84 { total += 1 }
                    }
                }
            }
            return total > 0 ? Double(gc) * 100.0 / Double(total) : 0.0
        }

        guard !selectedEnzymes.isEmpty else {
            return [DigestFragment(
                index: 1,
                start: 1,
                end: seqLen,
                length: seqLen,
                wrapsOrigin: false,
                leftEnzyme: topology == .circular ? "Circular (Uncut)" : "5' End",
                rightEnzyme: topology == .circular ? "Circular (Uncut)" : "3' End",
                gcPercent: gcPercentForRange(start1: 1, end1: seqLen, wraps: false)
            )]
        }

        let summaries = findAllCuts(in: sequence, topology: topology, enzymes: selectedEnzymes)
        // 按切口位置聚合酶名（同一位置可能多个同裂酶切）
        var cutMap: [Int: [String]] = [:]
        for summary in summaries {
            for hit in summary.hits {
                if topology == .linear && (hit.cutPosition < 1 || hit.cutPosition >= seqLen) {
                    continue
                }
                var list = cutMap[hit.cutPosition] ?? []
                if !list.contains(hit.enzymeName) {
                    list.append(hit.enzymeName)
                }
                cutMap[hit.cutPosition] = list
            }
        }

        let sortedCuts = cutMap.keys.sorted()

        if sortedCuts.isEmpty {
            return [DigestFragment(
                index: 1,
                start: 1,
                end: seqLen,
                length: seqLen,
                wrapsOrigin: false,
                leftEnzyme: topology == .circular ? "Circular (Uncut)" : "5' End",
                rightEnzyme: topology == .circular ? "Circular (Uncut)" : "3' End",
                gcPercent: gcPercentForRange(start1: 1, end1: seqLen, wraps: false)
            )]
        }

        var fragments: [DigestFragment] = []
        if topology == .linear {
            var prevCut = 0
            var prevLabel = "5' End"
            for cut in sortedCuts {
                let label = (cutMap[cut] ?? []).joined(separator: "/")
                let fragStart = prevCut + 1
                let fragEnd = cut
                let fragLen = fragEnd - fragStart + 1
                if fragLen > 0 {
                    fragments.append(DigestFragment(
                        index: fragments.count + 1,
                        start: fragStart,
                        end: fragEnd,
                        length: fragLen,
                        wrapsOrigin: false,
                        leftEnzyme: prevLabel,
                        rightEnzyme: label,
                        gcPercent: gcPercentForRange(start1: fragStart, end1: fragEnd, wraps: false)
                    ))
                }
                prevCut = cut
                prevLabel = label
            }
            if prevCut < seqLen {
                let fragStart = prevCut + 1
                let fragEnd = seqLen
                fragments.append(DigestFragment(
                    index: fragments.count + 1,
                    start: fragStart,
                    end: fragEnd,
                    length: fragEnd - fragStart + 1,
                    wrapsOrigin: false,
                    leftEnzyme: prevLabel,
                    rightEnzyme: "3' End",
                    gcPercent: gcPercentForRange(start1: fragStart, end1: fragEnd, wraps: false)
                ))
            }
        } else {
            // 环状质粒
            if sortedCuts.count == 1 {
                let c = sortedCuts[0]
                let label = (cutMap[c] ?? []).joined(separator: "/")
                let start1 = (c % seqLen) + 1
                let end1 = c
                fragments.append(DigestFragment(
                    index: 1,
                    start: start1,
                    end: end1,
                    length: seqLen,
                    wrapsOrigin: c < seqLen,
                    leftEnzyme: label,
                    rightEnzyme: label,
                    gcPercent: gcPercentForRange(start1: start1, end1: end1, wraps: c < seqLen)
                ))
            } else {
                for i in 0..<(sortedCuts.count - 1) {
                    let c1 = sortedCuts[i]
                    let c2 = sortedCuts[i + 1]
                    let fragStart = c1 + 1
                    let fragEnd = c2
                    let fragLen = fragEnd - fragStart + 1
                    fragments.append(DigestFragment(
                        index: fragments.count + 1,
                        start: fragStart,
                        end: fragEnd,
                        length: fragLen,
                        wrapsOrigin: false,
                        leftEnzyme: (cutMap[c1] ?? []).joined(separator: "/"),
                        rightEnzyme: (cutMap[c2] ?? []).joined(separator: "/"),
                        gcPercent: gcPercentForRange(start1: fragStart, end1: fragEnd, wraps: false)
                    ))
                }
                // 跨原点片段
                let lastCut = sortedCuts[sortedCuts.count - 1]
                let firstCut = sortedCuts[0]
                let fragStart = (lastCut % seqLen) + 1
                let fragEnd = firstCut
                let fragLen = (seqLen - lastCut) + firstCut
                let wraps = lastCut < seqLen
                fragments.append(DigestFragment(
                    index: fragments.count + 1,
                    start: fragStart,
                    end: fragEnd,
                    length: fragLen,
                    wrapsOrigin: wraps,
                    leftEnzyme: (cutMap[lastCut] ?? []).joined(separator: "/"),
                    rightEnzyme: (cutMap[firstCut] ?? []).joined(separator: "/"),
                    gcPercent: gcPercentForRange(start1: fragStart, end1: fragEnd, wraps: wraps)
                ))
            }
        }

        // 按长度降序重编序号（更符合电泳胶图从上到下的阅读习惯）
        let sortedFrags = fragments.sorted { $0.length > $1.length }
        return sortedFrags.enumerated().map { idx, f in
            DigestFragment(
                id: f.id,
                index: idx + 1,
                start: f.start,
                end: f.end,
                length: f.length,
                wrapsOrigin: f.wrapsOrigin,
                leftEnzyme: f.leftEnzyme,
                rightEnzyme: f.rightEnzyme,
                gcPercent: f.gcPercent
            )
        }
    }

    /// 虚拟琼脂糖凝胶迁移率模型（返回 0.05...0.95 归一化纵坐标，0 靠近点样孔，1 靠近底端）
    public static func normalizedGelMigration(bp: Int, agarosePercent: Double) -> Double {
        let clampedBP = max(25.0, min(50000.0, Double(bp)))
        let logBP = log10(clampedBP) // ~1.40 (25bp) to ~4.70 (50kb)
        // 不同胶浓度对应的最佳分辨区间
        let minLog: Double
        let maxLog: Double
        switch agarosePercent {
        case ..<0.9:
            minLog = 2.15; maxLog = 4.55 // 0.8% 偏向大片段 (150bp - 35kb)
        case 0.9..<1.25:
            minLog = 1.95; maxLog = 4.25 // 1.0% 通用 (90bp - 18kb)
        case 1.25..<1.75:
            minLog = 1.80; maxLog = 3.95 // 1.5% 中小片段 (65bp - 9kb)
        default:
            minLog = 1.65; maxLog = 3.65 // 2.0% 小片段 (45bp - 4.5kb)
        }
        // 轻微非线性 Ferguson 弯曲使大片段在顶部更自然压缩
        let t = (maxLog - logBP) / (maxLog - minLog)
        let clamped = max(0.0, min(1.0, t))
        let curved = pow(clamped, 0.92)
        return 0.06 + curved * 0.88
    }

    public static func sitesToTSV(_ summaries: [EnzymeCutSummary], sequenceName: String) -> String {
        var lines = ["Sequence\tEnzyme\tRecognition_Site\tOverhang\tCut_Count\tCut_Positions_1based"]
        for s in summaries where s.cutCount > 0 {
            let posList = s.hits.map { "\($0.cutPosition)" }.joined(separator: ",")
            lines.append([
                sequenceName.replacingOccurrences(of: "\t", with: " "),
                s.enzyme.name,
                s.enzyme.formattedSite,
                s.enzyme.overhangType.rawValue,
                "\(s.cutCount)",
                posList
            ].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func fragmentsToTSV(_ fragments: [DigestFragment], sequenceName: String) -> String {
        var lines = ["Sequence\tFragment\tLength_bp\tStart_1based\tEnd_1based\tWraps_Origin\tLeft_End\tRight_End\tGC_Percent"]
        for f in fragments {
            lines.append([
                sequenceName.replacingOccurrences(of: "\t", with: " "),
                "\(f.index)",
                "\(f.length)",
                "\(f.start)",
                "\(f.end)",
                f.wrapsOrigin ? "Yes" : "No",
                f.leftEnzyme,
                f.rightEnzyme,
                String(format: "%.2f", f.gcPercent)
            ].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
