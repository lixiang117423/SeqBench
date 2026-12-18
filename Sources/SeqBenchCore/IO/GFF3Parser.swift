import Foundation

/// GFF3 基因结构特征类型
public enum GeneStructureFeatureKind: String, Codable, Hashable, Sendable {
    case cds = "CDS"
    case fivePrimeUTR = "five_prime_UTR"
    case threePrimeUTR = "three_prime_UTR"
    case exon = "exon"
}

/// 基因结构单个区段（同时保留 GFF3 原始 1-based 闭区间与 5'->3' 基因内 0-based 半开坐标）
public struct GeneStructureSegment: Codable, Hashable, Sendable {
    public let kind: GeneStructureFeatureKind
    /// 5' -> 3' 相对起始位置（0-based，含）
    public let relativeStart: Int
    /// 5' -> 3' 相对终止位置（0-based，不含）
    public let relativeEnd: Int
    /// 原始基因组 1-based 闭区间起点
    public let genomicStart: Int
    /// 原始基因组 1-based 闭区间终点
    public let genomicEnd: Int
    public let phase: Int?

    public init(
        kind: GeneStructureFeatureKind,
        relativeStart: Int,
        relativeEnd: Int,
        genomicStart: Int,
        genomicEnd: Int,
        phase: Int? = nil
    ) {
        self.kind = kind
        self.relativeStart = min(relativeStart, relativeEnd)
        self.relativeEnd = max(relativeStart, relativeEnd)
        self.genomicStart = min(genomicStart, genomicEnd)
        self.genomicEnd = max(genomicStart, genomicEnd)
        self.phase = phase
    }

    public var length: Int {
        max(0, relativeEnd - relativeStart)
    }
}

/// 推导的内含子区段（5' -> 3' 0-based 半开坐标）
public struct GeneStructureIntron: Codable, Hashable, Sendable {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    public var length: Int {
        max(0, end - start)
    }
}

/// 单个转录本/基因的外显子-内含子结构模型
public struct GeneStructureRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: String { transcriptID }
    public let geneID: String
    public let transcriptID: String
    public let seqid: String
    /// "+" 或 "-"
    public let strand: String
    /// 1-based 闭区间基因组起点
    public let genomicStart: Int
    /// 1-based 闭区间基因组终点
    public let genomicEnd: Int
    /// 基因跨度总长度（bp）
    public let geneLength: Int
    public let segments: [GeneStructureSegment]
    public let introns: [GeneStructureIntron]
    public let exonCount: Int
    public let cdsLength: Int

    public init(
        geneID: String,
        transcriptID: String,
        seqid: String,
        strand: String,
        genomicStart: Int,
        genomicEnd: Int,
        geneLength: Int,
        segments: [GeneStructureSegment],
        introns: [GeneStructureIntron],
        exonCount: Int,
        cdsLength: Int
    ) {
        self.geneID = geneID
        self.transcriptID = transcriptID
        self.seqid = seqid
        self.strand = strand
        self.genomicStart = genomicStart
        self.genomicEnd = genomicEnd
        self.geneLength = max(1, geneLength)
        self.segments = segments
        self.introns = introns
        self.exonCount = exonCount
        self.cdsLength = cdsLength
    }
}

/// GFF3 基因结构解析结果（支持按基因 ID 与转录本 ID 快速检索）
public struct GFF3ParseResult: Codable, Equatable, Sendable {
    public let sourceFileName: String
    public let totalGenesParsed: Int
    public let records: [GeneStructureRecord]
    /// 归一化键（小写、去除常见前缀）到 GeneStructureRecord 的映射
    public let recordsByNormalizedKey: [String: GeneStructureRecord]

    public init(
        sourceFileName: String,
        totalGenesParsed: Int,
        records: [GeneStructureRecord],
        recordsByNormalizedKey: [String: GeneStructureRecord]
    ) {
        self.sourceFileName = sourceFileName
        self.totalGenesParsed = totalGenesParsed
        self.records = records
        self.recordsByNormalizedKey = recordsByNormalizedKey
    }
}

public enum GFF3ParserError: LocalizedError {
    case unreadableFile(String)
    case noGeneModelsFound

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let path):
            return "Failed to read GFF3 file: \(path)"
        case .noGeneModelsFound:
            return "No valid exon/CDS gene models were found in the GFF3 file."
        }
    }
}

/// 标准 GFF3 解析器（显式遵循 GFF3 1-based 闭区间坐标 -> 5'->3' 0-based 半开基因内坐标转换）
public enum GFF3Parser {
    private struct RawFeature {
        let seqid: String
        let type: String
        let start: Int // 1-based inclusive
        let end: Int   // 1-based inclusive
        let strand: String
        let phase: Int?
        let id: String
        let parents: [String]
        let name: String
    }

    /// 从本地 .gff / .gff3 / .gff3.gz 文件加载并解析基因结构
    /// - Parameter filterIDs: 可选目标序列名集合；传入后仅保留匹配基因以加速全基因组大型 GFF3 载入
    public static func parse(url: URL, filterIDs: Set<String>? = nil) throws -> GFF3ParseResult {
        let text: String
        if url.pathExtension.lowercased() == "gz" {
            text = try decompressGzipToString(url: url)
        } else {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else {
                throw GFF3ParserError.unreadableFile(url.path)
            }
            text = content
        }
        return try parse(text: text, sourceFileName: url.lastPathComponent, filterIDs: filterIDs)
    }

    /// 从 GFF3 文本解析基因结构
    public static func parse(
        text: String,
        sourceFileName: String = "annotations.gff3",
        filterIDs: Set<String>? = nil
    ) throws -> GFF3ParseResult {
        let normalizedFilter: Set<String>? = filterIDs.map { ids in
            var expanded: Set<String> = []
            for raw in ids {
                for key in candidateLookupKeys(for: raw) {
                    expanded.insert(key)
                }
            }
            return expanded
        }

        // transcriptID -> (geneID, seqid, strand, start, end)
        var transcriptMeta: [String: (geneID: String, seqid: String, strand: String, start: Int, end: Int, name: String)] = [:]
        var geneMeta: [String: (seqid: String, strand: String, start: Int, end: Int, name: String)] = [:]
        var childrenByParent: [String: [RawFeature]] = [:]

        text.enumerateLines { rawLine, stop in
            if rawLine.hasPrefix("##FASTA") {
                stop = true
                return
            }
            if rawLine.isEmpty || rawLine.hasPrefix("#") { return }

            let cols = rawLine.split(separator: "\t", maxSplits: 8, omittingEmptySubsequences: false)
            guard cols.count >= 9 else { return }

            let featureType = String(cols[2])
            let lowerType = featureType.lowercased()
            let isGene = (lowerType == "gene" || lowerType == "pseudogene" || lowerType == "ncrna_gene")
            let isTranscript = (lowerType == "mrna" || lowerType == "transcript" || lowerType == "primary_transcript")
            let isSubFeature = (lowerType == "cds" || lowerType == "exon"
                || lowerType == "five_prime_utr" || lowerType == "three_prime_utr"
                || lowerType == "5_prime_utr" || lowerType == "3_prime_utr"
                || lowerType == "utr5" || lowerType == "utr3")

            guard isGene || isTranscript || isSubFeature else { return }
            guard let start = Int(cols[3]), let end = Int(cols[4]) else { return }

            let seqid = String(cols[0])
            let strand = cols[6] == "-" ? "-" : "+"
            let phase = Int(cols[7])
            let attrs = parseAttributes(String(cols[8]))
            let featID = attrs["ID"] ?? ""
            let featName = attrs["Name"] ?? attrs["gene_id"] ?? attrs["transcript_id"] ?? ""
            let parents = (attrs["Parent"] ?? "")
                .split(separator: ",")
                .map { stripPrefix(String($0).trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.isEmpty }

            let cleanID = stripPrefix(featID)

            if isGene, !cleanID.isEmpty {
                geneMeta[cleanID] = (seqid, strand, min(start, end), max(start, end), stripPrefix(featName))
            } else if isTranscript, !cleanID.isEmpty {
                let gID = parents.first ?? cleanID
                transcriptMeta[cleanID] = (gID, seqid, strand, min(start, end), max(start, end), stripPrefix(featName))
            } else if isSubFeature {
                let raw = RawFeature(
                    seqid: seqid,
                    type: lowerType,
                    start: min(start, end),
                    end: max(start, end),
                    strand: strand,
                    phase: phase,
                    id: cleanID,
                    parents: parents,
                    name: stripPrefix(featName)
                )
                for p in parents {
                    childrenByParent[p, default: []].append(raw)
                }
            }
        }

        // 若某些精简 GFF3 只有 CDS/exon 而没有 mRNA 行，自动按 Parent 补齐 transcriptMeta
        for (parentID, feats) in childrenByParent where transcriptMeta[parentID] == nil {
            guard let first = feats.first else { continue }
            let minS = feats.map(\.start).min() ?? first.start
            let maxE = feats.map(\.end).max() ?? first.end
            let gID = geneMeta[parentID] != nil ? parentID : baseGeneID(from: parentID)
            transcriptMeta[parentID] = (gID, first.seqid, first.strand, minS, maxE, parentID)
        }

        var records: [GeneStructureRecord] = []
        var byKey: [String: GeneStructureRecord] = [:]
        var canonicalByGene: [String: GeneStructureRecord] = [:]

        for (tID, meta) in transcriptMeta {
            let feats = childrenByParent[tID] ?? []
            guard !feats.isEmpty else { continue }

            if let filter = normalizedFilter {
                let keys = Set(
                    candidateLookupKeys(for: tID)
                    + candidateLookupKeys(for: meta.geneID)
                    + (meta.name.isEmpty ? [] : candidateLookupKeys(for: meta.name))
                )
                if filter.isDisjoint(with: keys) {
                    continue
                }
            }

            let allStarts = feats.map(\.start)
            let allEnds = feats.map(\.end)
            let gStart = min(meta.start, allStarts.min() ?? meta.start)
            let gEnd = max(meta.end, allEnds.max() ?? meta.end)
            let spanLen = max(1, gEnd - gStart + 1)
            let isMinus = (meta.strand == "-")

            func toRelative(_ s: Int, _ e: Int) -> (Int, Int) {
                // GFF3 为 1-based 闭区间 [s, e]；转换为 5'->3' 0-based 半开 [relS, relE)
                if isMinus {
                    return (max(0, gEnd - e), max(0, gEnd - s + 1))
                } else {
                    return (max(0, s - gStart), max(0, e - gStart + 1))
                }
            }

            var cdsSegs: [GeneStructureSegment] = []
            var utrSegs: [GeneStructureSegment] = []
            var exonSegs: [GeneStructureSegment] = []

            for f in feats {
                let (rs, re) = toRelative(f.start, f.end)
                switch f.type {
                case "cds":
                    cdsSegs.append(GeneStructureSegment(kind: .cds, relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end, phase: f.phase))
                case "five_prime_utr", "5_prime_utr", "utr5":
                    utrSegs.append(GeneStructureSegment(kind: .fivePrimeUTR, relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end))
                case "three_prime_utr", "3_prime_utr", "utr3":
                    utrSegs.append(GeneStructureSegment(kind: .threePrimeUTR, relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end))
                case "exon":
                    exonSegs.append(GeneStructureSegment(kind: .exon, relativeStart: rs, relativeEnd: re, genomicStart: f.start, genomicEnd: f.end))
                default:
                    break
                }
            }

            cdsSegs.sort { $0.relativeStart < $1.relativeStart }
            utrSegs.sort { $0.relativeStart < $1.relativeStart }
            exonSegs.sort { $0.relativeStart < $1.relativeStart }

            // 若 GFF3 提供了 exon 与 CDS 但未显式提供 UTR 行，自动从 exon - CDS 差集推导 5'/3' UTR
            if utrSegs.isEmpty && !cdsSegs.isEmpty && !exonSegs.isEmpty {
                let cdsMin = cdsSegs.map(\.relativeStart).min() ?? 0
                let cdsMax = cdsSegs.map(\.relativeEnd).max() ?? 0
                for ex in exonSegs {
                    if ex.relativeStart < cdsMin {
                        let uEnd = min(ex.relativeEnd, cdsMin)
                        if uEnd > ex.relativeStart {
                            utrSegs.append(GeneStructureSegment(kind: .fivePrimeUTR, relativeStart: ex.relativeStart, relativeEnd: uEnd, genomicStart: ex.genomicStart, genomicEnd: ex.genomicEnd))
                        }
                    }
                    if ex.relativeEnd > cdsMax {
                        let uStart = max(ex.relativeStart, cdsMax)
                        if ex.relativeEnd > uStart {
                            utrSegs.append(GeneStructureSegment(kind: .threePrimeUTR, relativeStart: uStart, relativeEnd: ex.relativeEnd, genomicStart: ex.genomicStart, genomicEnd: ex.genomicEnd))
                        }
                    }
                }
            }

            // 绘图区段优先展示 CDS + UTR；若无 CDS（如非编码基因）则展示 exon
            let displaySegments: [GeneStructureSegment] = cdsSegs.isEmpty ? exonSegs : (utrSegs + cdsSegs).sorted { $0.relativeStart < $1.relativeStart }

            // 推导内含子：优先基于排序合并后的 exon，若无 exon 则基于 CDS
            let blocksForIntrons = mergeIntervals((exonSegs.isEmpty ? cdsSegs : exonSegs).map { ($0.relativeStart, $0.relativeEnd) })
            var introns: [GeneStructureIntron] = []
            if blocksForIntrons.count > 1 {
                for i in 0..<(blocksForIntrons.count - 1) {
                    let s = blocksForIntrons[i].1
                    let e = blocksForIntrons[i + 1].0
                    if e > s {
                        introns.append(GeneStructureIntron(start: s, end: e))
                    }
                }
            }

            let cdsLen = cdsSegs.reduce(0) { $0 + $1.length }
            let exonCount = max(blocksForIntrons.count, cdsSegs.count)

            let record = GeneStructureRecord(
                geneID: meta.geneID,
                transcriptID: tID,
                seqid: meta.seqid,
                strand: meta.strand,
                genomicStart: gStart,
                genomicEnd: gEnd,
                geneLength: spanLen,
                segments: displaySegments,
                introns: introns,
                exonCount: exonCount,
                cdsLength: cdsLen
            )
            records.append(record)

            // 索引转录本键
            for key in candidateLookupKeys(for: tID) {
                if byKey[key] == nil || record.cdsLength > (byKey[key]?.cdsLength ?? -1) {
                    byKey[key] = record
                }
            }
            if !meta.name.isEmpty {
                for key in candidateLookupKeys(for: meta.name) {
                    if byKey[key] == nil || record.cdsLength > (byKey[key]?.cdsLength ?? -1) {
                        byKey[key] = record
                    }
                }
            }

            // 按基因选取最长 CDS 作为规范代表转录本
            let gKey = meta.geneID.lowercased()
            if let existing = canonicalByGene[gKey] {
                if record.cdsLength > existing.cdsLength {
                    canonicalByGene[gKey] = record
                }
            } else {
                canonicalByGene[gKey] = record
            }
        }

        for (_, canonical) in canonicalByGene {
            for key in candidateLookupKeys(for: canonical.geneID) {
                byKey[key] = canonical
            }
            if let gm = geneMeta[canonical.geneID], !gm.name.isEmpty {
                for key in candidateLookupKeys(for: gm.name) {
                    if byKey[key] == nil {
                        byKey[key] = canonical
                    }
                }
            }
        }

        guard !records.isEmpty else {
            throw GFF3ParserError.noGeneModelsFound
        }

        records.sort { $0.transcriptID.localizedStandardCompare($1.transcriptID) == .orderedAscending }
        return GFF3ParseResult(
            sourceFileName: sourceFileName,
            totalGenesParsed: canonicalByGene.count,
            records: records,
            recordsByNormalizedKey: byKey
        )
    }

    /// 智能匹配序列名到 GFF3 基因结构（依次尝试精确名、首 token、去前后缀/异构体号）
    public static func match(sequenceName: String, in result: GFF3ParseResult) -> GeneStructureRecord? {
        for key in candidateLookupKeys(for: sequenceName) {
            if let hit = result.recordsByNormalizedKey[key] {
                return hit
            }
        }
        return nil
    }

    public static func candidateLookupKeys(for rawName: String) -> [String] {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let firstToken = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "|" }).first.map(String.init) ?? trimmed
        var candidates: [String] = []
        var seen: Set<String> = []

        func push(_ s: String) {
            let k = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !k.isEmpty && seen.insert(k).inserted {
                candidates.append(k)
            }
        }

        for base in [trimmed, firstToken, stripPrefix(trimmed), stripPrefix(firstToken)] {
            push(base)
            // 若名称包含前缀（如 AtWRKY1_AT2G04880.1），同时提取下划线后半段
            if base.contains("_") {
                for part in base.split(separator: "_").map(String.init) where part.count >= 5 {
                    push(part)
                    push(baseGeneID(from: part))
                }
            }
            push(baseGeneID(from: base))
        }
        return candidates
    }

    private static func stripPrefix(_ raw: String) -> String {
        var s = raw
        for prefix in ["gene:", "transcript:", "mRNA:", "mrna:", "CDS:", "cds:", "protein:"] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
            }
        }
        return s
    }

    private static func baseGeneID(from id: String) -> String {
        // 去除常见植物/Ensembl 蛋白或转录本版本号后缀（.1 / .p1 / .t1 / -P1）
        if let dotRange = id.range(of: #"\.(p|t)?\d+$"#, options: .regularExpression) {
            return String(id[..<dotRange.lowerBound])
        }
        if let dashRange = id.range(of: #"-[PpTt]\d+$"#, options: .regularExpression) {
            return String(id[..<dashRange.lowerBound])
        }
        return id
    }

    private static func parseAttributes(_ raw: String) -> [String: String] {
        var dict: [String: String] = [:]
        for item in raw.split(separator: ";") {
            let trimmed = item.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq])
            let val = String(trimmed[trimmed.index(after: eq)...])
                .removingPercentEncoding ?? String(trimmed[trimmed.index(after: eq)...])
            dict[key] = val
        }
        return dict
    }

    private static func mergeIntervals(_ intervals: [(Int, Int)]) -> [(Int, Int)] {
        let sorted = intervals.sorted { $0.0 < $1.0 }
        var merged: [(Int, Int)] = []
        for iv in sorted {
            if let last = merged.last, iv.0 <= last.1 {
                merged[merged.count - 1] = (last.0, max(last.1, iv.1))
            } else {
                merged.append(iv)
            }
        }
        return merged
    }

    private static func decompressGzipToString(url: URL) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        proc.arguments = ["-dc", url.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw GFF3ParserError.unreadableFile(url.path)
        }
        return text
    }
}
