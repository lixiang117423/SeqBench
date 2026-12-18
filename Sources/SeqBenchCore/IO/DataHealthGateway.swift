import Foundation

/// 前置数据体检问题严重等级
public enum DataHealthSeverity: String, Codable, Sendable {
    case info
    case warning
    case error
}

/// 单条数据体检诊断项
public struct DataHealthIssue: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let code: String
    public let severity: DataHealthSeverity
    public let titleEn: String
    public let titleZh: String
    public let detailEn: String
    public let detailZh: String
    public let autoFixable: Bool
    public let count: Int

    public init(
        code: String,
        severity: DataHealthSeverity,
        titleEn: String,
        titleZh: String,
        detailEn: String,
        detailZh: String,
        autoFixable: Bool,
        count: Int
    ) {
        self.id = "\(code)_\(count)"
        self.code = code
        self.severity = severity
        self.titleEn = titleEn
        self.titleZh = titleZh
        self.detailEn = detailEn
        self.detailZh = detailZh
        self.autoFixable = autoFixable
        self.count = count
    }
}

/// FASTA 体检与自愈报告
public struct FastaHealthReport: Sendable {
    public let issues: [DataHealthIssue]
    public let originalCount: Int
    public let cleanedCount: Int
    public let cleanedFasta: String
    public let cleanedSequences: [SequenceRecord]
    public let hasAutoFixes: Bool
}

/// GFF3/GTF 体检与自愈报告
public struct Gff3HealthReport: Sendable {
    public let issues: [DataHealthIssue]
    public let totalFeatures: Int
    public let matchedIds: Int
    public let strippedSuffixMatches: Int
    public let missingParentsSynthesized: Int
    public let invalidCoordCount: Int
    public let cleanedGff3: String
    public let idMapping: [String: String]
    public let hasAutoFixes: Bool
}

/// Layer 2：前置零代码脏数据体检与一键自愈网关
public enum DataHealthGateway {
    private static func inferSequenceType(_ raw: String) -> SequenceType {
        let letters = raw.uppercased().unicodeScalars.filter { $0.value >= 65 && $0.value <= 90 }
        guard !letters.isEmpty else { return .dna }
        let nucSet = Set("ACGTUNRYSWKMBDHV".unicodeScalars)
        var nuc = 0
        var hasU = false
        for sc in letters {
            if nucSet.contains(sc) { nuc += 1 }
            if sc == "U" { hasU = true }
        }
        if Double(nuc) / Double(letters.count) >= 0.85 {
            return hasU ? .rna : .dna
        }
        return .protein
    }

    private static func stripIsoformSuffix(_ id: String) -> String {
        var s = id
        for prefix in ["gene:", "transcript:", "mRNA:", "CDS:", "exon:"] {
            if s.lowercased().hasPrefix(prefix.lowercased()) {
                s = String(s.dropFirst(prefix.count))
                break
            }
        }
        if let range = s.range(of: #"(\.\d+|[-_]T\d+|[-_]P\d+)$"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s
    }

    private static func formatCleanedFasta(_ records: [SequenceRecord], lineWidth: Int = 60) -> String {
        var lines: [String] = []
        lines.reserveCapacity(records.count * 4)
        for rec in records {
            let header = rec.description.isEmpty ? ">\(rec.name)" : ">\(rec.name) \(rec.description)"
            lines.append(header)
            let raw = rec.rawSequence
            var idx = raw.startIndex
            while idx < raw.endIndex {
                let end = raw.index(idx, offsetBy: lineWidth, limitedBy: raw.endIndex) ?? raw.endIndex
                lines.append(String(raw[idx..<end]))
                idx = end
            }
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }

    /// 审计并一键自愈 FASTA 文本（UTF-8 BOM、CRLF、空序列、非法字符、重复 ID、冗长标题、路径空格/中文）
    public static func auditAndRepairFasta(_ rawText: String, filePath: String? = nil) -> FastaHealthReport {
        var issues: [DataHealthIssue] = []
        var text = rawText

        if let path = filePath, !path.isEmpty {
            let hasNonAsciiOrSpace = path.unicodeScalars.contains { scalar in
                scalar.value < 0x20 || scalar.value > 0x7E || scalar == " "
            }
            if hasNonAsciiOrSpace {
                issues.append(DataHealthIssue(
                    code: "PATH_NON_ASCII_OR_SPACE",
                    severity: .warning,
                    titleEn: "Non-ASCII or whitespace in file path",
                    titleZh: "文件路径包含中文/非 ASCII 字符或空格",
                    detailEn: "Path contains spaces or non-ASCII characters; SeqBench runs external engines safely inside an ASCII scratch directory.",
                    detailZh: "路径含空格或非 ASCII 字符，外部 CLI 工具在部分平台易报错；SeqBench 会在纯 ASCII 临时目录隔离运行。",
                    autoFixable: false,
                    count: 1
                ))
            }
        }

        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
            issues.append(DataHealthIssue(
                code: "UTF8_BOM",
                severity: .warning,
                titleEn: "UTF-8 BOM header removed",
                titleZh: "检测到 UTF-8 BOM 文件头（已自动清除）",
                detailEn: "Removed leading UTF-8 Byte Order Mark so the first '>' record parses cleanly.",
                detailZh: "已移除文件开头的 UTF-8 BOM 标记，避免首条 FASTA 记录被外部工具忽略。",
                autoFixable: true,
                count: 1
            ))
        }

        let crlfCount = text.components(separatedBy: "\r\n").count - 1
        if crlfCount > 0 {
            text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            issues.append(DataHealthIssue(
                code: "CRLF_LINE_ENDINGS",
                severity: .info,
                titleEn: "Windows CRLF line endings normalized to LF",
                titleZh: "已将 Windows CRLF 换行符统一转换为 LF",
                detailEn: "Normalized \(crlfCount) CRLF line endings to Unix LF.",
                detailZh: "已自动标准化 \(crlfCount) 处 CRLF 换行符，消除跨平台解析差异。",
                autoFixable: true,
                count: crlfCount
            ))
        }

        var rawRecs: [(header: String, seqLines: [String])] = []
        var curHeader: String?
        var curSeqLines: [String] = []
        var orphanLines = 0

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix(">") {
                if let h = curHeader {
                    rawRecs.append((h, curSeqLines))
                }
                curHeader = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                curSeqLines = []
            } else if curHeader != nil {
                curSeqLines.append(trimmed)
            } else {
                orphanLines += 1
                curHeader = "Unnamed_Sequence_1"
                curSeqLines = [trimmed]
            }
        }
        if let h = curHeader {
            rawRecs.append((h, curSeqLines))
        }

        if orphanLines > 0 {
            issues.append(DataHealthIssue(
                code: "MISSING_FASTA_HEADER",
                severity: .warning,
                titleEn: "Raw sequence without '>' header wrapped automatically",
                titleZh: "检测到缺少 '>' 标题行的裸序列（已自动补齐标题）",
                detailEn: "Wrapped leading sequence lines under 'Unnamed_Sequence_1'.",
                detailZh: "已自动为开头的裸序列封装标题行 Unnamed_Sequence_1。",
                autoFixable: true,
                count: orphanLines
            ))
        }

        var emptyCount = 0
        var illegalCharCount = 0
        var duplicateIdCount = 0
        var verboseHeaderCount = 0
        var seenIds: [String: Int] = [:]
        var cleaned: [SequenceRecord] = []
        var nucCount = 0
        var protCount = 0

        for (idx, rec) in rawRecs.enumerated() {
            let joined = rec.seqLines.joined()
            var strippedScalars: [UnicodeScalar] = []
            strippedScalars.reserveCapacity(joined.unicodeScalars.count)
            for sc in joined.uppercased().unicodeScalars {
                if (sc.value >= 65 && sc.value <= 90) || sc == "-" || sc == "*" {
                    strippedScalars.append(sc)
                } else {
                    illegalCharCount += 1
                }
            }
            let stripped = String(String.UnicodeScalarView(strippedScalars))
            if stripped.isEmpty {
                emptyCount += 1
                continue
            }

            let parts = rec.header.split(whereSeparator: { $0.isWhitespace })
            var baseId = parts.first.map(String.init) ?? "Seq_\(idx + 1)"
            var desc = parts.dropFirst().map(String.init).joined(separator: " ")

            if rec.header.count > 40 || (baseId.contains("|") && baseId.count > 32) {
                verboseHeaderCount += 1
                if baseId.contains("|") {
                    let tokens = baseId.split(separator: "|").map(String.init).filter { !$0.isEmpty }
                    let preferred = tokens.first { $0.count >= 4 && $0.count <= 24 } ?? tokens.first ?? baseId
                    desc = desc.isEmpty ? baseId : "\(baseId) \(desc)"
                    baseId = preferred
                }
                baseId = String(baseId.map { ch -> Character in
                    (ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == "-") ? ch : "_"
                }.prefix(40))
            }

            let prev = seenIds[baseId, default: 0]
            let finalId = prev > 0 ? "\(baseId)_\(prev + 1)" : baseId
            if prev > 0 { duplicateIdCount += 1 }
            seenIds[baseId] = prev + 1

            let seqType = inferSequenceType(stripped)
            if seqType == .protein { protCount += 1 } else { nucCount += 1 }
            cleaned.append(SequenceRecord(name: finalId, description: desc, rawSequence: stripped, type: seqType))
        }

        if emptyCount > 0 {
            issues.append(DataHealthIssue(
                code: "EMPTY_RECORDS",
                severity: .error,
                titleEn: "Removed \(emptyCount) empty FASTA record(s)",
                titleZh: "移除 \(emptyCount) 条空序列记录",
                detailEn: "Removed \(emptyCount) header-only record(s) to prevent downstream aligner errors.",
                detailZh: "发现 \(emptyCount) 条仅有标题无残基的空序列，已自动移除以防比对工具崩溃。",
                autoFixable: true,
                count: emptyCount
            ))
        }
        if illegalCharCount > 0 {
            issues.append(DataHealthIssue(
                code: "ILLEGAL_CHARACTERS",
                severity: .warning,
                titleEn: "Stripped \(illegalCharCount) non-IUPAC character(s)",
                titleZh: "清除 \(illegalCharCount) 个非法非 IUPAC 字符",
                detailEn: "Removed \(illegalCharCount) digits, spaces, or invalid symbols while preserving IUPAC letters, '-', and '*'.",
                detailZh: "已剔除混入的 \(illegalCharCount) 个数字、空格或非法字符，保留标准 IUPAC 字母与缺口。",
                autoFixable: true,
                count: illegalCharCount
            ))
        }
        if duplicateIdCount > 0 {
            issues.append(DataHealthIssue(
                code: "DUPLICATE_IDS",
                severity: .error,
                titleEn: "Disambiguated \(duplicateIdCount) duplicate sequence ID(s)",
                titleZh: "自动去重 \(duplicateIdCount) 个重复序列 ID",
                detailEn: "Appended _2/_3 suffixes to prevent silent overwrites in FastTree/IQ-TREE/Newick.",
                detailZh: "已为重复 ID 追加 _2/_3 后缀消歧，防止建树软件报错或静默覆盖。",
                autoFixable: true,
                count: duplicateIdCount
            ))
        }
        if verboseHeaderCount > 0 {
            issues.append(DataHealthIssue(
                code: "VERBOSE_HEADERS",
                severity: .info,
                titleEn: "Normalized \(verboseHeaderCount) verbose FASTA header(s)",
                titleZh: "标准化 \(verboseHeaderCount) 条冗长 FASTA 标题",
                detailEn: "Extracted concise canonical IDs while preserving full annotation in descriptions.",
                detailZh: "已提取简洁规范 ID 并保留原始注释至描述字段。",
                autoFixable: true,
                count: verboseHeaderCount
            ))
        }
        if nucCount > 0 && protCount > 0 {
            issues.append(DataHealthIssue(
                code: "MIXED_MOLECULE_TYPES",
                severity: .warning,
                titleEn: "Mixed nucleic (\(nucCount)) and protein (\(protCount)) sequences detected",
                titleZh: "检测到核酸（\(nucCount) 条）与蛋白（\(protCount) 条）混杂",
                detailEn: "Separate DNA and protein sequences before running alignment or phylogeny.",
                detailZh: "核酸与蛋白混放会导致比对和建树失真，请先拆分后再分析。",
                autoFixable: false,
                count: min(nucCount, protCount)
            ))
        }

        return FastaHealthReport(
            issues: issues,
            originalCount: rawRecs.count,
            cleanedCount: cleaned.count,
            cleanedFasta: formatCleanedFasta(cleaned),
            cleanedSequences: cleaned,
            hasAutoFixes: issues.contains(where: \.autoFixable)
        )
    }

    /// 审计并一键自愈 GFF3/GTF 注释（BOM/CRLF、GTF 属性转换、缺失父节点补齐、1-based 坐标校验、.1 转录本后缀对齐）
    public static func auditAndRepairGff3(_ rawText: String, referenceSeqNames: [String]? = nil) -> Gff3HealthReport {
        var issues: [DataHealthIssue] = []
        var text = rawText

        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
            issues.append(DataHealthIssue(
                code: "GFF_UTF8_BOM",
                severity: .warning,
                titleEn: "UTF-8 BOM header removed from GFF3",
                titleZh: "已清除 GFF3 开头的 UTF-8 BOM 标记",
                detailEn: "Stripped leading BOM so header directives and chromosome names parse cleanly.",
                detailZh: "已移除 BOM 标记，保证首行指令与染色体名称正常解析。",
                autoFixable: true,
                count: 1
            ))
        }

        let crlfCount = text.components(separatedBy: "\r\n").count - 1
        if crlfCount > 0 {
            text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            issues.append(DataHealthIssue(
                code: "GFF_CRLF",
                severity: .info,
                titleEn: "Normalized CRLF line endings in GFF3",
                titleZh: "已标准化 GFF3 中的 CRLF 换行符",
                detailEn: "Converted \(crlfCount) CRLF line breaks to LF.",
                detailZh: "已转换 \(crlfCount) 处 Windows CRLF 换行符为 LF。",
                autoFixable: true,
                count: crlfCount
            ))
        }

        struct Row {
            let seqid: String
            let source: String
            let ftype: String
            let start: Int
            let end: Int
            let score: String
            let strand: String
            let phase: String
            let attrs: String
            let id: String?
            let parent: String?
        }

        var headerLines: [String] = []
        var hasHeader = false
        var rows: [Row] = []
        var definedIds = Set<String>()
        var gtfConverted = 0
        var invalidCoordCount = 0

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("##gff-version") {
                hasHeader = true
                headerLines.append(trimmed)
                continue
            }
            if trimmed.hasPrefix("#") {
                headerLines.append(trimmed)
                continue
            }
            let cols = trimmed.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if cols.count < 9 {
                invalidCoordCount += 1
                continue
            }
            guard var start = Int(cols[3]), var end = Int(cols[4]) else {
                invalidCoordCount += 1
                continue
            }
            if start < 1 || end < 1 || start > end {
                invalidCoordCount += 1
                if start == 0 && end >= 1 { start = 1 }
                if start > end { swap(&start, &end) }
            }

            var attrs = cols[8]
            if !attrs.contains("=") && attrs.contains("gene_id \"") {
                gtfConverted += 1
                let geneId = extractQuotedValue(attrs, key: "gene_id")
                let txId = extractQuotedValue(attrs, key: "transcript_id")
                let ft = cols[2].lowercased()
                if ft == "gene", let g = geneId {
                    attrs = "ID=\(g);Name=\(g)"
                } else if (ft == "mrna" || ft == "transcript"), let t = txId {
                    attrs = "ID=\(t)" + (geneId.map { ";Parent=\($0)" } ?? "")
                } else if let t = txId {
                    attrs = "Parent=\(t)"
                }
            }

            let featId = extractGffAttr(attrs, key: "ID")
            let featParent = extractGffAttr(attrs, key: "Parent")?.split(separator: ",").first.map(String.init)
            if let fid = featId { definedIds.insert(fid) }

            rows.append(Row(
                seqid: cols[0], source: cols[1], ftype: cols[2],
                start: start, end: end, score: cols[5], strand: cols[6], phase: cols[7],
                attrs: attrs, id: featId, parent: featParent
            ))
        }

        var orphanBounds: [String: (seqid: String, source: String, strand: String, minStart: Int, maxEnd: Int)] = [:]
        for r in rows {
            if let p = r.parent, !definedIds.contains(p) {
                if let prev = orphanBounds[p] {
                    orphanBounds[p] = (prev.seqid, prev.source, prev.strand, min(prev.minStart, r.start), max(prev.maxEnd, r.end))
                } else {
                    orphanBounds[p] = (r.seqid, r.source, r.strand, r.start, r.end)
                }
            }
        }

        var finalLines = hasHeader ? headerLines : (["##gff-version 3"] + headerLines)
        var missingParentsSynthesized = 0
        for (parentId, b) in orphanBounds.sorted(by: { $0.key < $1.key }) {
            let geneId = stripIsoformSuffix(parentId)
            let resolvedGene = geneId.isEmpty ? parentId : geneId
            if resolvedGene != parentId && !definedIds.contains(resolvedGene) {
                finalLines.append("\(b.seqid)\t\(b.source)\tgene\t\(b.minStart)\t\(b.maxEnd)\t.\t\(b.strand)\t.\tID=\(resolvedGene);Name=\(resolvedGene)")
                definedIds.insert(resolvedGene)
                missingParentsSynthesized += 1
            }
            finalLines.append("\(b.seqid)\t\(b.source)\tmRNA\t\(b.minStart)\t\(b.maxEnd)\t.\t\(b.strand)\t.\tID=\(parentId);Parent=\(resolvedGene)")
            definedIds.insert(parentId)
            missingParentsSynthesized += 1
        }
        for r in rows {
            finalLines.append("\(r.seqid)\t\(r.source)\t\(r.ftype)\t\(r.start)\t\(r.end)\t\(r.score)\t\(r.strand)\t\(r.phase)\t\(r.attrs)")
        }

        var idMapping: [String: String] = [:]
        var matchedIds = 0
        var strippedSuffixMatches = 0
        if let refs = referenceSeqNames, !refs.isEmpty {
            let explicitIds = Set(rows.compactMap(\.id))
            var strippedToGff: [String: String] = [:]
            for gid in definedIds {
                let key = stripIsoformSuffix(gid).lowercased()
                if strippedToGff[key] == nil { strippedToGff[key] = gid }
            }
            for ref in refs {
                if explicitIds.contains(ref) {
                    idMapping[ref] = ref
                    matchedIds += 1
                } else if let hit = strippedToGff[stripIsoformSuffix(ref).lowercased()] {
                    idMapping[ref] = hit
                    matchedIds += 1
                    strippedSuffixMatches += 1
                }
            }
        }

        if gtfConverted > 0 {
            issues.append(DataHealthIssue(
                code: "GTF_SYNTAX_CONVERTED",
                severity: .warning,
                titleEn: "Converted \(gtfConverted) GTF attribute row(s) to GFF3",
                titleZh: "自动将 \(gtfConverted) 行 GTF 属性转换为标准 GFF3 格式",
                detailEn: "Converted GTF 'gene_id/transcript_id' attributes to standard GFF3 'ID/Parent' pairs.",
                detailZh: "检测到 GTF 风格属性，已自动转为标准 GFF3 键值对。",
                autoFixable: true,
                count: gtfConverted
            ))
        }
        if invalidCoordCount > 0 {
            issues.append(DataHealthIssue(
                code: "GFF_COORDINATE_ANOMALY",
                severity: .error,
                titleEn: "Detected \(invalidCoordCount) invalid 1-based coordinate row(s) (check BED 0-based shift)",
                titleZh: "发现 \(invalidCoordCount) 行异常坐标（请警惕 BED 0-based 与 GFF3 1-based 偏移）",
                detailEn: "GFF3 uses 1-based closed intervals [start, end]; repaired start=0 or inverted coordinates.",
                detailZh: "GFF3 遵循 1-based 闭区间 [start, end]；已纠正 start=0 或起止颠倒行。",
                autoFixable: true,
                count: invalidCoordCount
            ))
        }
        if missingParentsSynthesized > 0 {
            issues.append(DataHealthIssue(
                code: "GFF_ORPHAN_PARENTS_SYNTHESIZED",
                severity: .warning,
                titleEn: "Synthesized \(missingParentsSynthesized) missing parent gene/mRNA row(s)",
                titleZh: "为孤立 CDS/exon 自动补齐 \(missingParentsSynthesized) 条缺失父级 gene/mRNA 行",
                detailEn: "Synthesized missing parent records so gene-structure tracks render completely.",
                detailZh: "已为孤立 CDS/exon 推算边界并补齐父级记录，避免基因结构图空白。",
                autoFixable: true,
                count: missingParentsSynthesized
            ))
        }
        if strippedSuffixMatches > 0 {
            issues.append(DataHealthIssue(
                code: "GFF_ISOFORM_SUFFIX_ALIGNED",
                severity: .info,
                titleEn: "Aligned \(strippedSuffixMatches) ID(s) across transcript suffixes (.1 / -T1)",
                titleZh: "自动消除 \(strippedSuffixMatches) 个转录本后缀（.1 / -T1）失配",
                detailEn: "Matched \(matchedIds)/\(referenceSeqNames?.count ?? 0) sequences to GFF3 records.",
                detailZh: "共成功对齐 \(matchedIds)/\(referenceSeqNames?.count ?? 0) 条序列。",
                autoFixable: true,
                count: strippedSuffixMatches
            ))
        }

        return Gff3HealthReport(
            issues: issues,
            totalFeatures: rows.count,
            matchedIds: matchedIds,
            strippedSuffixMatches: strippedSuffixMatches,
            missingParentsSynthesized: missingParentsSynthesized,
            invalidCoordCount: invalidCoordCount,
            cleanedGff3: finalLines.joined(separator: "\n") + "\n",
            idMapping: idMapping,
            hasAutoFixes: issues.contains(where: \.autoFixable)
        )
    }

    private static func extractGffAttr(_ attrs: String, key: String) -> String? {
        for part in attrs.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("\(key)=") {
                return String(trimmed.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func extractQuotedValue(_ attrs: String, key: String) -> String? {
        guard let r = attrs.range(of: "\(key) \"") else { return nil }
        let rest = attrs[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
