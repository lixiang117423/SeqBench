import Foundation

/// 两两序列比对矩阵单元格统计
public struct PairwiseCell: Hashable, Sendable {
    /// 百分比一致性（0.0...100.0）
    public let identityPercent: Double
    /// 差异位点数（错配 + 单侧缺口）
    public let diffCount: Int
    /// 有效比较位点数（不含双侧缺口）
    public let comparedSites: Int
    /// p-distance（0.0...1.0）
    public let pDistance: Double

    public init(identityPercent: Double, diffCount: Int, comparedSites: Int, pDistance: Double) {
        self.identityPercent = identityPercent
        self.diffCount = diffCount
        self.comparedSites = comparedSites
        self.pDistance = pDistance
    }
}

/// N × N 两两相似度与差异矩阵
public struct PairwiseMatrix: Sendable {
    public let sequenceNames: [String]
    public let cells: [[PairwiseCell]]

    public init(sequenceNames: [String], cells: [[PairwiseCell]]) {
        self.sequenceNames = sequenceNames
        self.cells = cells
    }

    /// 导出制表符分隔的百分比一致性矩阵（TSV）
    public func toTSV() -> String {
        formatDelimited(separator: "\t")
    }

    /// 导出逗号分隔的百分比一致性矩阵（CSV）
    public func toCSV() -> String {
        formatDelimited(separator: ",")
    }

    private func formatDelimited(separator: String) -> String {
        var lines: [String] = []
        let header = (["Sequence"] + sequenceNames).map { escapeField($0, sep: separator) }.joined(separator: separator)
        lines.append(header)
        for i in sequenceNames.indices {
            var rowFields = [escapeField(sequenceNames[i], sep: separator)]
            for j in sequenceNames.indices {
                rowFields.append(String(format: "%.2f", cells[i][j].identityPercent))
            }
            lines.append(rowFields.joined(separator: separator))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func escapeField(_ value: String, sep: String) -> String {
        if sep == "," && (value.contains(",") || value.contains("\"")) {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}

/// 成对相似度与差异矩阵计算器
public enum PairwiseMatrixCalculator {
    public static func compute(for alignment: AlignmentResult) -> PairwiseMatrix {
        let names = alignment.sequences.map(\.name)
        let n = names.count
        let matrices = alignment.sequences.map { Array($0.rawSequence) }
        let totalCols = alignment.alignmentLength

        let identityCell = PairwiseCell(identityPercent: 100.0, diffCount: 0, comparedSites: totalCols, pDistance: 0.0)
        var grid = Array(repeating: Array(repeating: identityCell, count: n), count: n)

        for i in 0..<n {
            for j in (i + 1)..<n {
                var compared = 0
                var matches = 0
                var diffs = 0
                let a = matrices[i]
                let b = matrices[j]

                for col in 0..<totalCols {
                    let ca: Character = col < a.count ? a[col] : "-"
                    let cb: Character = col < b.count ? b[col] : "-"
                    if ca == "-" && cb == "-" { continue }
                    compared += 1
                    if ca == cb {
                        matches += 1
                    } else {
                        diffs += 1
                    }
                }

                let ident = compared > 0 ? (Double(matches) / Double(compared) * 100.0) : 0.0
                let pDist = compared > 0 ? (Double(diffs) / Double(compared)) : 0.0
                let cell = PairwiseCell(identityPercent: ident, diffCount: diffs, comparedSites: compared, pDistance: pDist)
                grid[i][j] = cell
                grid[j][i] = cell
            }
        }

        return PairwiseMatrix(sequenceNames: names, cells: grid)
    }
}
