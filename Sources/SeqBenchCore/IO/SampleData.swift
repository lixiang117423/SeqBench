import Foundation

/// 内置合成示例数据（仅供界面体验、演示与自动化测试，不代表真实基因登录号）
public enum SampleData {
    /// 生成 8 条合成 DNA 示例序列（约 360 bp，含完整 ORF、3 个进化分支及典型 SNP / 3-bp Indel）
    public static func demoDNASequences() -> [SequenceRecord] {
        // 基础 120 个密码子（360 bp），ATG 起始，TAA 终止，无内部终止密码子
        let baseCodons: [String] = [
            "ATG", "GCT", "GAA", "CTG", "AAA", "GTC", "ACC", "GAC", "TTC", "ATC",
            "GGT", "CAG", "TAC", "AAC", "CTG", "CCT", "GAG", "CGT", "AAG", "GTG",
            "GCA", "TGG", "CTG", "ATC", "GAC", "CCG", "TTC", "GAA", "ACC", "GGC",
            "AAG", "CTC", "GTC", "CGT", "CAG", "ATG", "TAC", "GAA", "GAC", "CTG",
            "GCC", "ATC", "AAG", "TTC", "GGC", "ACC", "CGT", "GTG", "CAG", "GAG",
            "CTG", "AAC", "CCG", "TAC", "ATC", "GCT", "GAC", "AAG", "TGG", "TTC",
            "GGT", "GAG", "CGT", "CTG", "GTC", "ACC", "AAG", "CAG", "ATC", "GAC",
            "TAC", "TTC", "GCC", "GAA", "CCG", "CTG", "AAG", "GTG", "CGT", "GGC",
            "AAC", "ATC", "GAC", "TGG", "CAG", "TTC", "GCT", "GAG", "CTG", "ACC",
            "AAG", "TAC", "GTC", "CCG", "CGT", "ATC", "GGC", "GAC", "TTC", "GAA",
            "CTG", "AAG", "CAG", "GCA", "GTG", "ACC", "TAC", "AAC", "CGT", "ATC",
            "GAA", "CTG", "GGC", "AAG", "TTC", "GTC", "GAC", "CCG", "GCT", "TAA"
        ]

        func mutate(
            _ codons: [String],
            substitutions: [Int: String],
            deleteIndices: Set<Int> = []
        ) -> String {
            var out: [String] = []
            for (idx, codon) in codons.enumerated() {
                if deleteIndices.contains(idx) { continue }
                out.append(substitutions[idx] ?? codon)
            }
            return out.joined()
        }

        // Clade A（3 条相近序列）
        let cladeA1 = mutate(baseCodons, substitutions: [
            5: "GTT", 14: "TTA", 28: "ACT", 45: "ACG", 72: "GCG"
        ])
        let cladeA2 = mutate(baseCodons, substitutions: [
            5: "GTT", 14: "TTA", 28: "ACT", 45: "ACG", 72: "GCG", 91: "TAT"
        ])
        let cladeA3 = mutate(baseCodons, substitutions: [
            5: "GTT", 14: "TTA", 28: "ACT", 45: "ACG", 61: "GAA", 104: "GTT"
        ])

        // Clade B（3 条，带 1 个 3-bp 同框缺失及分支特异 SNP）
        let cladeB1 = mutate(baseCodons, substitutions: [
            8: "TTT", 19: "GTA", 33: "CGC", 48: "CAA", 66: "AAA", 83: "TGG", 96: "GGA"
        ], deleteIndices: [52])
        let cladeB2 = mutate(baseCodons, substitutions: [
            8: "TTT", 19: "GTA", 33: "CGC", 48: "CAA", 66: "AAA", 83: "TGG", 96: "GGA", 110: "GAG"
        ], deleteIndices: [52])
        let cladeB3 = mutate(baseCodons, substitutions: [
            8: "TTT", 19: "GTA", 33: "CGC", 48: "CAA", 66: "AAA", 75: "CTC", 96: "GGA"
        ], deleteIndices: [52])

        // Clade C（2 条较远外群，含更多分歧位点与 6-bp 缺失）
        let cladeC1 = mutate(baseCodons, substitutions: [
            2: "GAG", 6: "ACA", 11: "CAA", 18: "AAA", 24: "GAT", 31: "CTT",
            41: "ATT", 55: "GCA", 63: "CTT", 70: "TAT", 81: "ATT", 93: "CCA",
            101: "AAA", 108: "CGC", 115: "GTT"
        ], deleteIndices: [25, 26])
        let cladeC2 = mutate(baseCodons, substitutions: [
            2: "GAG", 6: "ACA", 11: "CAA", 18: "AAA", 24: "GAT", 31: "CTT",
            41: "ATT", 55: "GCA", 63: "CTT", 70: "TAT", 81: "ATT", 93: "CCA",
            101: "AAA", 108: "CGC", 115: "GTT", 38: "GAT", 88: "CTT"
        ], deleteIndices: [25, 26])

        let cdsFeatureA = SequenceFeature(type: "CDS", label: "synthetic_orf", start: 1, end: 360, strand: 1)

        return [
            SequenceRecord(name: "Synthetic_CladeA_01", description: "Synthetic demo DNA sequence (Clade A)", rawSequence: cladeA1, type: .dna, features: [cdsFeatureA]),
            SequenceRecord(name: "Synthetic_CladeA_02", description: "Synthetic demo DNA sequence (Clade A)", rawSequence: cladeA2, type: .dna),
            SequenceRecord(name: "Synthetic_CladeA_03", description: "Synthetic demo DNA sequence (Clade A)", rawSequence: cladeA3, type: .dna),
            SequenceRecord(name: "Synthetic_CladeB_01", description: "Synthetic demo DNA sequence (Clade B, 3bp del)", rawSequence: cladeB1, type: .dna),
            SequenceRecord(name: "Synthetic_CladeB_02", description: "Synthetic demo DNA sequence (Clade B, 3bp del)", rawSequence: cladeB2, type: .dna),
            SequenceRecord(name: "Synthetic_CladeB_03", description: "Synthetic demo DNA sequence (Clade B, 3bp del)", rawSequence: cladeB3, type: .dna),
            SequenceRecord(name: "Synthetic_Outgroup_01", description: "Synthetic demo DNA sequence (Outgroup)", rawSequence: cladeC1, type: .dna),
            SequenceRecord(name: "Synthetic_Outgroup_02", description: "Synthetic demo DNA sequence (Outgroup)", rawSequence: cladeC2, type: .dna)
        ]
    }

    /// 生成 6 条合成蛋白示例序列（约 120 aa）
    public static func demoProteinSequences() -> [SequenceRecord] {
        let base = "MAELKVTDFVGQYNLPERKVAWLIDPFETGKLVRMQEDLAIKFGTRVQELNPYIADKWFGERLVTKQIDYFAEPLKVRGNIDWQFAELTKYVPRIGDFELKQAVTYNRIELGKFVDPAA"
        func sub(_ s: String, _ replacements: [Int: Character]) -> String {
            var chars = Array(s)
            for (i, ch) in replacements where i >= 0 && i < chars.count {
                chars[i] = ch
            }
            return String(chars)
        }
        return [
            SequenceRecord(name: "SynthProt_G1_A", description: "Synthetic demo protein (Group 1)", rawSequence: sub(base, [5: "I", 24: "E", 71: "W"]), type: .protein),
            SequenceRecord(name: "SynthProt_G1_B", description: "Synthetic demo protein (Group 1)", rawSequence: sub(base, [5: "I", 24: "E", 71: "W", 95: "K"]), type: .protein),
            SequenceRecord(name: "SynthProt_G2_A", description: "Synthetic demo protein (Group 2)", rawSequence: sub(base, [10: "A", 33: "K", 58: "Y", 82: "E"]), type: .protein),
            SequenceRecord(name: "SynthProt_G2_B", description: "Synthetic demo protein (Group 2)", rawSequence: sub(base, [10: "A", 33: "K", 58: "Y", 82: "E", 110: "V"]), type: .protein),
            SequenceRecord(name: "SynthProt_Out_A", description: "Synthetic demo protein (Outgroup)", rawSequence: sub(base, [3: "D", 14: "I", 29: "S", 44: "R", 63: "I", 77: "H", 99: "A", 114: "L"]), type: .protein),
            SequenceRecord(name: "SynthProt_Out_B", description: "Synthetic demo protein (Outgroup)", rawSequence: sub(base, [3: "D", 14: "I", 29: "S", 44: "R", 63: "I", 77: "H", 99: "A", 114: "L", 50: "D"]), type: .protein)
        ]
    }
}
