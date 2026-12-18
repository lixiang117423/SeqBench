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
        let totalCols = alignment.alignmentLength

        let identityCell = PairwiseCell(identityPercent: 100.0, diffCount: 0, comparedSites: totalCols, pDistance: 0.0)
        var grid = Array(repeating: Array(repeating: identityCell, count: n), count: n)

        let rowBytes: [[UInt8]] = alignment.sequences.map { Array($0.rawSequence.utf8) }
        let dash: UInt8 = 45 // '-'

        for i in 0..<n {
            let a = rowBytes[i]
            let aCount = a.count
            for j in (i + 1)..<n {
                let b = rowBytes[j]
                let bCount = b.count
                let maxRow = min(totalCols, max(aCount, bCount))
                let common = min(totalCols, min(aCount, bCount))

                var compared = 0
                var matches = 0
                var diffs = 0

                a.withUnsafeBufferPointer { aPtr in
                    b.withUnsafeBufferPointer { bPtr in
                        guard let aBase = aPtr.baseAddress, let bBase = bPtr.baseAddress else { return }
                        for col in 0..<common {
                            let ca = aBase[col]
                            let cb = bBase[col]
                            if ca == dash && cb == dash { continue }
                            compared += 1
                            if ca == cb {
                                matches += 1
                            } else {
                                diffs += 1
                            }
                        }
                        // 虚拟右补齐尾部：超出较短序列长度的部分视为 '-'
                        if aCount > common {
                            for col in common..<maxRow {
                                if aBase[col] != dash {
                                    compared += 1
                                    diffs += 1
                                }
                            }
                        } else if bCount > common {
                            for col in common..<maxRow {
                                if bBase[col] != dash {
                                    compared += 1
                                    diffs += 1
                                }
                            }
                        }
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
