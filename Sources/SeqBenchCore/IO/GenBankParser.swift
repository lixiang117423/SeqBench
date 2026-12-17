import Foundation

/// GenBank (.gb / .gbk) 解析器，支持多条记录及 FEATURES 注释提取
public enum GenBankParser {
    public static func parse(_ text: String) throws -> [SequenceRecord] {
        let normalized = FastaParser.stripBOM(text)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawEntries = splitEntries(normalized)
        var records: [SequenceRecord] = []

        for entry in rawEntries {
            if let rec = parseSingleEntry(entry, index: records.count + 1) {
                records.append(rec)
            }
        }

        guard !records.isEmpty else {
            throw SequenceParseError.invalidFormat("No valid GenBank records found.")
        }
        return records
    }

    private static func splitEntries(_ text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        var entries: [String] = []
        var buffer: [String] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces) == "//" {
                if !buffer.isEmpty {
                    entries.append(buffer.joined(separator: "\n"))
                    buffer.removeAll()
                }
            } else {
                buffer.append(line)
            }
        }
        if !buffer.isEmpty {
            let joined = buffer.joined(separator: "\n")
            if joined.contains("ORIGIN") {
                entries.append(joined)
            }
        }
        return entries
    }

    private static func parseSingleEntry(_ entry: String, index: Int) -> SequenceRecord? {
        let lines = entry.components(separatedBy: "\n")
        var locusName = "GenBank_\(index)"
        var accession = ""
        var definitionLines: [String] = []
        var inDefinition = false
        var inFeatures = false
        var inOrigin = false
        var seqBuffer = String()
        var featureLines: [String] = []

        for line in lines {
            if inOrigin {
                seqBuffer.append(line)
                continue
            }

            if line.hasPrefix("LOCUS") {
                inDefinition = false
                inFeatures = false
                let tokens = line.split(whereSeparator: { $0.isWhitespace })
                if tokens.count >= 2 {
                    locusName = String(tokens[1])
                }
            } else if line.hasPrefix("DEFINITION") {
                inDefinition = true
                inFeatures = false
                let content = String(line.dropFirst("DEFINITION".count)).trimmingCharacters(in: .whitespaces)
                if !content.isEmpty { definitionLines.append(content) }
            } else if line.hasPrefix("ACCESSION") {
                inDefinition = false
                inFeatures = false
                let tokens = line.split(whereSeparator: { $0.isWhitespace })
                if tokens.count >= 2 {
                    accession = String(tokens[1])
                }
            } else if line.hasPrefix("FEATURES") {
                inDefinition = false
                inFeatures = true
            } else if line.hasPrefix("ORIGIN") {
                inDefinition = false
                inFeatures = false
                inOrigin = true
            } else if line.first?.isWhitespace == true {
                if inDefinition {
                    definitionLines.append(line.trimmingCharacters(in: .whitespaces))
                } else if inFeatures {
                    featureLines.append(line)
                }
            } else {
                inDefinition = false
                inFeatures = false
            }
        }

        let cleanedSeq = SequenceRecord.cleanSequence(seqBuffer)
        guard !cleanedSeq.isEmpty else { return nil }

        let finalName = accession.isEmpty ? locusName : accession
        let desc = definitionLines.joined(separator: " ")
        let features = parseFeatures(featureLines)

        return SequenceRecord(
            name: finalName,
            description: desc,
            rawSequence: cleanedSeq,
            features: features
        )
    }

    private static func parseFeatures(_ lines: [String]) -> [SequenceFeature] {
        var features: [SequenceFeature] = []
        var currentType: String?
        var currentLocation = ""
        var currentQualifiers: [String: String] = [:]
        var activeQualKey: String?

        func flushFeature() {
            guard let fType = currentType, !currentLocation.isEmpty else { return }
            if let (start, end, strand) = parseLocation(currentLocation) {
                let label = currentQualifiers["gene"]
                    ?? currentQualifiers["label"]
                    ?? currentQualifiers["locus_tag"]
                    ?? currentQualifiers["product"]
                    ?? fType
                features.append(SequenceFeature(
                    type: fType,
                    label: label,
                    start: start,
                    end: end,
                    strand: strand,
                    qualifiers: currentQualifiers
                ))
            }
            currentType = nil
            currentLocation = ""
            currentQualifiers = [:]
            activeQualKey = nil
        }

        for line in lines {
            // GenBank 特征键通常位于第 6 列（5 个空格缩进），限定符位于第 22 列（21 个空格缩进）
            let leadingSpaces = line.prefix(while: { $0 == " " }).count
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if leadingSpaces <= 10 {
                flushFeature()
                let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
                if parts.count == 2 {
                    currentType = String(parts[0])
                    currentLocation = String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            } else if trimmed.hasPrefix("/") {
                let body = String(trimmed.dropFirst())
                if let eq = body.firstIndex(of: "=") {
                    let key = String(body[..<eq])
                    var val = String(body[body.index(after: eq)...])
                    val = val.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    currentQualifiers[key] = val
                    activeQualKey = key
                } else {
                    currentQualifiers[body] = "true"
                    activeQualKey = nil
                }
            } else if let key = activeQualKey {
                let appended = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                let prev = currentQualifiers[key] ?? ""
                currentQualifiers[key] = prev.isEmpty ? appended : "\(prev) \(appended)"
            } else if currentType != nil && currentQualifiers.isEmpty {
                currentLocation.append(trimmed)
            }
        }
        flushFeature()
        return features
    }

    /// 解析位置描述（支持 start..end, complement(...), join(...), <start..>end）
    private static func parseLocation(_ loc: String) -> (start: Int, end: Int, strand: Int)? {
        let strand = loc.contains("complement(") ? -1 : 1
        // 提取所有整数坐标，取外包最小/最大值
        let regex = try? NSRegularExpression(pattern: "\\d+")
        let range = NSRange(loc.startIndex..., in: loc)
        let matches = regex?.matches(in: loc, range: range) ?? []
        let numbers = matches.compactMap { m -> Int? in
            guard let r = Range(m.range, in: loc) else { return nil }
            return Int(loc[r])
        }
        guard let minCoord = numbers.min(), let maxCoord = numbers.max(), minCoord >= 1 else {
            return nil
        }
        return (minCoord, maxCoord, strand)
    }
}

/// 统一文件加载入口（自动按扩展名或内容分发 FASTA / GenBank）
public enum SequenceFileLoader {
    public static func load(from url: URL) throws -> [SequenceRecord] {
        guard let text = (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
            throw SequenceParseError.unreadableFile(url.path)
        }
        return try load(text: text, fileExtension: url.pathExtension.lowercased())
    }

    public static func load(text: String, fileExtension: String = "") throws -> [SequenceRecord] {
        let ext = fileExtension.lowercased()
        if ext == "gb" || ext == "gbk" || ext == "genbank" {
            return try GenBankParser.parse(text)
        }
        let trimmed = FastaParser.stripBOM(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("LOCUS ") && trimmed.contains("ORIGIN") {
            return try GenBankParser.parse(text)
        }
        return try FastaParser.parse(text)
    }
}
