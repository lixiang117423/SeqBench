import Foundation

/// 比对结果文本格式导出器（FASTA 与 Clustal W 格式）
public enum AlignmentExporter {
    /// 导出比对后的 FASTA 文本
    public static func toFASTA(_ alignment: AlignmentResult, lineWidth: Int = 80) -> String {
        FastaParser.format(alignment.sequences, lineWidth: lineWidth)
    }

    /// 导出标准 Clustal W (.aln) 格式文本
    public static func toClustal(_ alignment: AlignmentResult, lineWidth: Int = 60) -> String {
        let width = max(20, lineWidth)
        let totalLen = alignment.alignmentLength
        guard !alignment.sequences.isEmpty, totalLen > 0 else {
            return "CLUSTAL W (SeqBench) multiple sequence alignment\n\n"
        }

        let maxNameLen = min(30, max(16, alignment.sequences.map { $0.name.count }.max() ?? 16))
        let padWidth = maxNameLen + 4
        let matrices = alignment.sequences.map { Array($0.rawSequence) }
        let symbols = alignment.clustalSymbols

        var lines: [String] = [
            "CLUSTAL W (SeqBench) multiple sequence alignment",
            ""
        ]

        var col = 0
        while col < totalLen {
            let end = min(col + width, totalLen)
            for (rowIdx, seq) in alignment.sequences.enumerated() {
                let displayName = String(seq.name.replacingOccurrences(of: " ", with: "_").prefix(maxNameLen))
                let paddedName = displayName.padding(toLength: padWidth, withPad: " ", startingAt: 0)
                let slice: String
                if col < matrices[rowIdx].count {
                    let safeEnd = min(end, matrices[rowIdx].count)
                    slice = String(matrices[rowIdx][col..<safeEnd])
                } else {
                    slice = String(repeating: "-", count: end - col)
                }
                let endPos = alignment.ungappedEndPosition(row: rowIdx, upToColumn: end - 1)
                lines.append("\(paddedName)\(slice) \(endPos)")
            }

            let symSlice = String(symbols[col..<min(end, symbols.count)])
            let prefixPad = String(repeating: " ", count: padWidth)
            lines.append("\(prefixPad)\(symSlice)")
            lines.append("")
            col = end
        }

        return lines.joined(separator: "\n") + "\n"
    }
}
