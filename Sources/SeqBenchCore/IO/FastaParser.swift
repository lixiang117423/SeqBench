import Foundation

public enum SequenceParseError: LocalizedError {
    case emptyInput
    case invalidFormat(String)
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "The input contains no valid sequence data."
        case .invalidFormat(let detail):
            return "Invalid sequence format: \(detail)"
        case .unreadableFile(let path):
            return "Unable to read sequence file at \(path)."
        }
    }
}

/// FASTA 格式解析与序列化器
public enum FastaParser {
    /// 解析 FASTA 文本（兼容 BOM、CRLF 及无 '>' 头的纯序列输入）
    public static func parse(_ text: String) throws -> [SequenceRecord] {
        let normalized = stripBOM(text)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let trimmed = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SequenceParseError.emptyInput
        }

        let lines = normalized.components(separatedBy: "\n")
        let hasHeader = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix(">") }

        // 无 '>' 头时作为单条纯序列处理
        if !hasHeader {
            let cleaned = SequenceRecord.cleanSequence(trimmed)
            guard !cleaned.isEmpty else {
                throw SequenceParseError.emptyInput
            }
            return [SequenceRecord(name: "Untitled_1", description: "", rawSequence: cleaned)]
        }

        var records: [SequenceRecord] = []
        var currentName: String?
        var currentDesc = ""
        var seqBuffer = String()

        func flushCurrent() {
            guard let name = currentName else { return }
            let cleaned = SequenceRecord.cleanSequence(seqBuffer)
            if !cleaned.isEmpty {
                records.append(SequenceRecord(
                    name: name,
                    description: currentDesc,
                    rawSequence: cleaned
                ))
            }
            currentName = nil
            currentDesc = ""
            seqBuffer = ""
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix(">") {
                flushCurrent()
                let headerBody = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if headerBody.isEmpty {
                    currentName = "Sequence_\(records.count + 1)"
                    currentDesc = ""
                } else if let splitIdx = headerBody.firstIndex(where: { $0 == " " || $0 == "\t" }) {
                    currentName = String(headerBody[..<splitIdx])
                    currentDesc = String(headerBody[splitIdx...]).trimmingCharacters(in: .whitespaces)
                } else {
                    currentName = headerBody
                    currentDesc = ""
                }
            } else if currentName != nil {
                seqBuffer.append(line)
            }
        }
        flushCurrent()

        guard !records.isEmpty else {
            throw SequenceParseError.emptyInput
        }
        return records
    }

    /// 导出标准 FASTA 文本
    public static func format(_ records: [SequenceRecord], lineWidth: Int = 80) -> String {
        let width = max(20, lineWidth)
        var blocks: [String] = []
        for rec in records {
            let header = rec.description.isEmpty ? ">\(rec.name)" : ">\(rec.name) \(rec.description)"
            var lines = [header]
            let chars = Array(rec.rawSequence)
            var idx = 0
            while idx < chars.count {
                let end = min(idx + width, chars.count)
                lines.append(String(chars[idx..<end]))
                idx = end
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n") + (blocks.isEmpty ? "" : "\n")
    }

    static func stripBOM(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }
}
