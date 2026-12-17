import Foundation

/// 应用界面语言设置（默认简体中文，运行时即时生效并持久化）
public enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public static let defaultLanguage: AppLanguage = .zhHans
    private static let defaultsKey = "SeqBench.AppLanguage.v1"

    public var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    public var shortCode: String {
        switch self {
        case .zhHans: return "中"
        case .en: return "EN"
        }
    }

    public static func loadSaved() -> AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let lang = AppLanguage(rawValue: raw) {
            return lang
        }
        return defaultLanguage
    }

    public func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }

    /// 按当前语言返回中文或英文文案
    public func t(_ zh: String, _ en: String) -> String {
        switch self {
        case .zhHans: return zh
        case .en: return en
        }
    }
}

// MARK: - 核心领域枚举多语言扩展

public extension SequenceType {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .dna: return "DNA"
        case .rna: return "RNA"
        case .protein: return lang.t("蛋白质", "Protein")
        }
    }
}

public extension AlignmentEngine {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .mafftAuto: return lang.t("MAFFT（自动模式）", "MAFFT (Auto)")
        case .mafftLinsi: return lang.t("MAFFT（L-INS-i 局部高精度）", "MAFFT (L-INS-i Local High Accuracy)")
        case .mafftGinsi: return lang.t("MAFFT（G-INS-i 全局高精度）", "MAFFT (G-INS-i Global High Accuracy)")
        case .mafftEinsi: return lang.t("MAFFT（E-INS-i 多域/大缺口）", "MAFFT (E-INS-i Multi-Domain / Large Gaps)")
        case .mafftFftns2: return lang.t("MAFFT（FFT-NS-2 快速渐进）", "MAFFT (FFT-NS-2 Fast Progressive)")
        case .muscle5: return lang.t("MUSCLE 5（PPP 标准）", "MUSCLE 5 (PPP Standard)")
        case .muscle5Super5: return lang.t("MUSCLE 5（Super5 大规模）", "MUSCLE 5 (Super5 Large-Scale)")
        case .clustalOmega: return lang.t("Clustal Omega（HMM 渐进）", "Clustal Omega (HMM Progressive)")
        case .builtInProgressive: return lang.t("内置渐进比对（零依赖）", "Built-in Progressive (No External Tool)")
        case .kalign: return lang.t("Kalign 3（超快 SIMD）", "Kalign 3 (Ultra-Fast SIMD)")
        case .unaligned: return lang.t("未比对（原始序列）", "Unaligned (Raw)")
        }
    }
}

public extension TreeMethod {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .nj: return lang.t("邻接法 NJ（内置）", "Neighbor-Joining (Built-in)")
        case .bionj: return lang.t("方差加权邻接法 BioNJ（内置）", "BioNJ (Built-in)")
        case .upgma: return lang.t("UPGMA 超度量树（内置）", "UPGMA Ultrametric (Built-in)")
        case .wpgma: return lang.t("WPGMA 加权组平均（内置）", "WPGMA McQuitty (Built-in)")
        case .maximumParsimony: return lang.t("最大简约法 MP（内置 Fitch+NNI）", "Maximum Parsimony (Built-in Fitch+NNI)")
        case .fastTree: return lang.t("FastTree（近似最大似然）", "FastTree (Approx. ML)")
        case .iqtree: return lang.t("IQ-TREE 2/3（最大似然 + ModelFinder）", "IQ-TREE 2/3 (ML + ModelFinder)")
        case .raxmlNG: return lang.t("RAxML-NG（最大似然）", "RAxML-NG (ML)")
        }
    }
}

public extension DistanceModel {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .pDistance: return lang.t("p-distance（未校正比例）", "p-distance (Uncorrected)")
        case .jukesCantor: return lang.t("Jukes-Cantor（JC69，DNA）", "Jukes-Cantor (JC69, DNA)")
        case .kimura2P: return lang.t("Kimura 2-Parameter（K2P，DNA）", "Kimura 2-Parameter (K2P, DNA)")
        case .tamuraNei: return lang.t("Tamura-Nei（TN93，DNA）", "Tamura-Nei (TN93, DNA)")
        case .poisson: return lang.t("Poisson 校正（蛋白）", "Poisson (Protein)")
        case .kimuraProtein: return lang.t("Kimura 经验校正（蛋白）", "Kimura Empirical (Protein)")
        }
    }
}

public extension FastTreeModel {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .auto: return lang.t("自动（核酸 GTR+CAT / 蛋白 JTT+CAT）", "Auto (GTR+CAT / JTT+CAT)")
        case .gtrCat: return "GTR+CAT (DNA/RNA)"
        case .jcCat: return "Jukes-Cantor + CAT (DNA/RNA)"
        case .jttCat: return "JTT+CAT (Protein)"
        case .lgCat: return "LG+CAT (Protein)"
        case .wagCat: return "WAG+CAT (Protein)"
        }
    }
}

public extension GeneticCodeTable {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .standard:
            return lang.t("标准密码子表 (NCBI 表 1)", "Standard (NCBI Table 1)")
        case .vertebrateMitochondrial:
            return lang.t("脊椎动物线粒体 (表 2)", "Vertebrate Mitochondrial (Table 2)")
        case .invertebrateMitochondrial:
            return lang.t("无脊椎动物线粒体 (表 5)", "Invertebrate Mitochondrial (Table 5)")
        case .bacterialArchaealPlantPlastid:
            return lang.t("细菌 / 植物质体 (表 11)", "Bacterial / Plant Plastid (Table 11)")
        }
    }
}

public extension TreeLayoutMode {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .rectangular: return lang.t("矩形树", "Rectangular")
        case .circular: return lang.t("环形树", "Circular")
        }
    }
}

public extension BranchStyle {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .phylogram: return lang.t("进化距离", "Phylogram")
        case .cladogram: return lang.t("等长拓扑", "Cladogram")
        }
    }
}

public extension SupportFormat {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .percent: return lang.t("百分比 (0–100)", "Percent (0–100)")
        case .decimal: return lang.t("小数 (0–1)", "Decimal (0–1)")
        }
    }
}
