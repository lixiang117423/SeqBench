import Foundation

/// 比对结果文本格式导出器（FASTA 与 Clustal W 格式）
public enum AlignmentExporter {
    /// 导出比对后的 FASTA 文本
    public static func toFASTA(_ alignment: AlignmentResult, lineWidth: Int = 80) -> String {
        FastaParser.format(alignment.sequences, lineWidth: lineWidth)
    }

    /// 导出标准 Clustal W (.aln) 格式文本（O(N × L) 增量计数 + UTF-8 切片，兼容虚拟右补齐）
    public static func toClustal(_ alignment: AlignmentResult, lineWidth: Int = 60) -> String {
        let width = max(20, lineWidth)
        let totalLen = alignment.alignmentLength
        guard !alignment.sequences.isEmpty, totalLen > 0 else {
            return "CLUSTAL W (SeqBench) multiple sequence alignment\n\n"
        }

        let nSeq = alignment.sequences.count
        let maxNameLen = min(30, max(16, alignment.sequences.map { $0.name.count }.max() ?? 16))
        let padWidth = maxNameLen + 4
        let paddedNames: [String] = alignment.sequences.map { seq in
            let displayName = String(seq.name.replacingOccurrences(of: " ", with: "_").prefix(maxNameLen))
            return displayName.padding(toLength: padWidth, withPad: " ", startingAt: 0)
        }
        let rowBytes: [[UInt8]] = alignment.sequences.map { Array($0.rawSequence.utf8) }
        let symbolBytes = Array(alignment.statistics.clustalSymbols.utf8)
        let prefixPad = String(repeating: " ", count: padWidth)
        var ungappedCounts = [Int](repeating: 0, count: nSeq)
        let dash: UInt8 = 45 // '-'

        var lines: [String] = [
            "CLUSTAL W (SeqBench) multiple sequence alignment",
            ""
        ]
        let blocks = (totalLen + width - 1) / width
        lines.reserveCapacity(2 + blocks * (nSeq + 2))

        var col = 0
        while col < totalLen {
            let end = min(col + width, totalLen)
            let blockLen = end - col

            for rowIdx in 0..<nSeq {
                let bytes = rowBytes[rowIdx]
                let rowLen = bytes.count
                let slice: String
                if col < rowLen {
                    let safeEnd = min(end, rowLen)
                    var nonGap = 0
                    for idx in col..<safeEnd {
                        if bytes[idx] != dash {
                            nonGap += 1
                        }
                    }
                    ungappedCounts[rowIdx] += nonGap
                    if safeEnd == end {
                        slice = String(decoding: bytes[col..<safeEnd], as: UTF8.self)
                    } else {
                        var padded = [UInt8](repeating: dash, count: blockLen)
                        for idx in col..<safeEnd {
                            padded[idx - col] = bytes[idx]
                        }
                        slice = String(decoding: padded, as: UTF8.self)
                    }
                } else {
                    slice = String(repeating: "-", count: blockLen)
                }
                lines.append("\(paddedNames[rowIdx])\(slice) \(ungappedCounts[rowIdx])")
            }

            let symEnd = min(end, symbolBytes.count)
            let symSlice = col < symEnd
                ? String(decoding: symbolBytes[col..<symEnd], as: UTF8.self)
                : ""
            lines.append("\(prefixPad)\(symSlice)")
            lines.append("")
            col = end
        }

        return lines.joined(separator: "\n") + "\n"
    }
}
