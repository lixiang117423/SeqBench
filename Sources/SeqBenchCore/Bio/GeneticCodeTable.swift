import Foundation

/// NCBI 常用遗传密码子表
public enum GeneticCodeTable: Int, CaseIterable, Identifiable, Codable, Sendable {
    case standard = 1
    case vertebrateMitochondrial = 2
    case invertebrateMitochondrial = 5
    case bacterialArchaealPlantPlastid = 11

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .standard:
            return "Standard (NCBI Table 1)"
        case .vertebrateMitochondrial:
            return "Vertebrate Mitochondrial (Table 2)"
        case .invertebrateMitochondrial:
            return "Invertebrate Mitochondrial (Table 5)"
        case .bacterialArchaealPlantPlastid:
            return "Bacterial / Plant Plastid (Table 11)"
        }
    }

    /// 起始密码子集合
    public var startCodons: Set<String> {
        switch self {
        case .standard:
            return ["ATG"]
        case .vertebrateMitochondrial:
            return ["ATG", "ATT", "ATC", "ATA", "GTG"]
        case .invertebrateMitochondrial:
            return ["ATG", "ATT", "ATC", "ATA", "GTG", "TTG"]
        case .bacterialArchaealPlantPlastid:
            return ["ATG", "GTG", "TTG"]
        }
    }

    /// 将 3 碱基 DNA 密码子（U 自动视为 T）翻译为单字母氨基酸；未知或含简并碱基返回 'X'
    public func translateCodon(_ rawCodon: String) -> Character {
        let codon = rawCodon.uppercased().replacingOccurrences(of: "U", with: "T")
        guard codon.count == 3 else { return "X" }

        switch self {
        case .standard:
            return Self.standardMap[codon] ?? "X"
        case .vertebrateMitochondrial:
            if let override = Self.table2Overrides[codon] { return override }
            return Self.standardMap[codon] ?? "X"
        case .invertebrateMitochondrial:
            if let override = Self.table5Overrides[codon] { return override }
            return Self.standardMap[codon] ?? "X"
        case .bacterialArchaealPlantPlastid:
            return Self.standardMap[codon] ?? "X"
        }
    }

    /// 标准 64 密码子映射（NCBI Table 1）
    private static let standardMap: [String: Character] = [
        "TTT": "F", "TTC": "F", "TTA": "L", "TTG": "L",
        "TCT": "S", "TCC": "S", "TCA": "S", "TCG": "S",
        "TAT": "Y", "TAC": "Y", "TAA": "*", "TAG": "*",
        "TGT": "C", "TGC": "C", "TGA": "*", "TGG": "W",
        "CTT": "L", "CTC": "L", "CTA": "L", "CTG": "L",
        "CCT": "P", "CCC": "P", "CCA": "P", "CCG": "P",
        "CAT": "H", "CAC": "H", "CAA": "Q", "CAG": "Q",
        "CGT": "R", "CGC": "R", "CGA": "R", "CGG": "R",
        "ATT": "I", "ATC": "I", "ATA": "I", "ATG": "M",
        "ACT": "T", "ACC": "T", "ACA": "T", "ACG": "T",
        "AAT": "N", "AAC": "N", "AAA": "K", "AAG": "K",
        "AGT": "S", "AGC": "S", "AGA": "R", "AGG": "R",
        "GTT": "V", "GTC": "V", "GTA": "V", "GTG": "V",
        "GCT": "A", "GCC": "A", "GCA": "A", "GCG": "A",
        "GAT": "D", "GAC": "D", "GAA": "E", "GAG": "E",
        "GGT": "G", "GGC": "G", "GGA": "G", "GGG": "G"
    ]

    private static let table2Overrides: [String: Character] = [
        "AGA": "*", "AGG": "*", "ATA": "M", "TGA": "W"
    ]

    private static let table5Overrides: [String: Character] = [
        "AGA": "S", "AGG": "S", "ATA": "M", "TGA": "W"
    ]
}
