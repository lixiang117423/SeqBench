import Foundation

/// EBI InterProScan 5 在线分析错误类型
public enum InterProError: LocalizedError, Equatable, Sendable {
    case featureDisabled
    case invalidEmail
    case emptySequence
    case sequenceTooShort(minLength: Int, unit: String)
    case batchLimitExceeded(maxCount: Int)
    case httpError(statusCode: Int, body: String)
    case jobFailed(jobID: String, status: String)
    case timeout(jobID: String)
    case cancelled
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .featureDisabled:
            return "Online InterProScan domain analysis is disabled by default. Enable it in Settings or the InterPro dialog before running."
        case .invalidEmail:
            return "A valid contact email address is required by EMBL-EBI InterProScan REST API."
        case .emptySequence:
            return "The selected sequence is empty after removing gaps."
        case .sequenceTooShort(let minLen, let unit):
            return "Sequence is too short for InterProScan (minimum \(minLen) \(unit))."
        case .batchLimitExceeded(let maxCount):
            return "Batch size exceeds the EBI online fair-use limit of \(maxCount) sequences per run."
        case .httpError(let code, let body):
            let brief = body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(220)
            return "EMBL-EBI InterProScan HTTP \(code): \(brief)"
        case .jobFailed(let jobID, let status):
            return "InterProScan job \(jobID) ended with status: \(status)."
        case .timeout(let jobID):
            return "InterProScan job \(jobID) timed out while waiting for EMBL-EBI results."
        case .cancelled:
            return "InterProScan job was cancelled."
        case .decodingFailed(let msg):
            return "Failed to decode InterProScan JSON response: \(msg)"
        }
    }
}

/// 预处理后的 InterProScan 提交载荷
public struct PreparedInterProInput: Equatable, Sendable {
    public let sequence: String
    /// "p" 或 "n"
    public let stype: String
    public let length: Int
    public let nucleicStrategy: InterProNucleicStrategy?
    public let translatedFrame: Int?
    public let translatedNucleicStart: Int?
    public let translatedNucleicEnd: Int?

    public init(
        sequence: String,
        stype: String,
        length: Int,
        nucleicStrategy: InterProNucleicStrategy?,
        translatedFrame: Int?,
        translatedNucleicStart: Int?,
        translatedNucleicEnd: Int?
    ) {
        self.sequence = sequence
        self.stype = stype
        self.length = length
        self.nucleicStrategy = nucleicStrategy
        self.translatedFrame = translatedFrame
        self.translatedNucleicStart = translatedNucleicStart
        self.translatedNucleicEnd = translatedNucleicEnd
    }
}

/// EMBL-EBI InterProScan 5 官方 REST 客户端（纯 URLSession，无第三方依赖）
public struct InterProClient: Sendable {
    public static let baseURL = URL(string: "https://www.ebi.ac.uk/Tools/services/rest/iprscan5")!
    public static let maxBatchSize = 20
    public static let maxConcurrentJobs = 2
    public static let pollIntervalSeconds: TimeInterval = 4.0
    public static let maxWaitSeconds: TimeInterval = 600.0

    private let session: URLSession
    private let pollInterval: TimeInterval
    private let maxWait: TimeInterval

    public init(
        session: URLSession = .shared,
        pollInterval: TimeInterval = InterProClient.pollIntervalSeconds,
        maxWait: TimeInterval = InterProClient.maxWaitSeconds
    ) {
        self.session = session
        self.pollInterval = pollInterval
        self.maxWait = maxWait
    }

    /// 预处理单条序列：去缺口、处理终止密码子 * 并按策略执行核酸本地翻译或直接提交
    public static func prepareSequencePayload(
        record: SequenceRecord,
        strategy: InterProNucleicStrategy = .translateLongestORF,
        geneticCode: GeneticCodeTable = .standard
    ) throws -> PreparedInterProInput {
        let ungapped = record.rawSequence
            .filter { $0 != "-" && !$0.isWhitespace }
            .uppercased()

        guard !ungapped.isEmpty else {
            throw InterProError.emptySequence
        }

        if record.type == .protein {
            // EBI InterProScan 不接受蛋白序列中的终止符号 '*'
            var cleanProt = ungapped
            while cleanProt.hasSuffix("*") {
                cleanProt.removeLast()
            }
            if cleanProt.contains("*") {
                cleanProt = cleanProt.replacingOccurrences(of: "*", with: "")
            }
            guard cleanProt.count >= 10 else {
                throw InterProError.sequenceTooShort(minLength: 10, unit: "aa")
            }
            return PreparedInterProInput(
                sequence: cleanProt,
                stype: "p",
                length: cleanProt.count,
                nucleicStrategy: nil,
                translatedFrame: nil,
                translatedNucleicStart: nil,
                translatedNucleicEnd: nil
            )
        }

        // 核酸序列处理
        switch strategy {
        case .ebiSixFrame:
            guard ungapped.count >= 30 else {
                throw InterProError.sequenceTooShort(minLength: 30, unit: "bp")
            }
            return PreparedInterProInput(
                sequence: ungapped,
                stype: "n",
                length: ungapped.count,
                nucleicStrategy: .ebiSixFrame,
                translatedFrame: nil,
                translatedNucleicStart: nil,
                translatedNucleicEnd: nil
            )

        case .translateLongestORF:
            let orfs = TranslationEngine.findORFs(
                ungapped,
                minAminoAcids: 10,
                bothStrands: true,
                table: geneticCode
            )
            if let best = orfs.first {
                let prot = best.proteinSequence.replacingOccurrences(of: "*", with: "")
                if prot.count >= 10 {
                    return PreparedInterProInput(
                        sequence: prot,
                        stype: "p",
                        length: prot.count,
                        nucleicStrategy: .translateLongestORF,
                        translatedFrame: best.frame,
                        translatedNucleicStart: best.start,
                        translatedNucleicEnd: best.end
                    )
                }
            }
            // 未找到带起始/终止密码子的完整 ORF 时，回退至 +1 框翻译
            return try translateFrame1Payload(ungapped: ungapped, geneticCode: geneticCode, strategy: .translateLongestORF)

        case .translateFrame1:
            return try translateFrame1Payload(ungapped: ungapped, geneticCode: geneticCode, strategy: .translateFrame1)
        }
    }

    private static func translateFrame1Payload(
        ungapped: String,
        geneticCode: GeneticCodeTable,
        strategy: InterProNucleicStrategy
    ) throws -> PreparedInterProInput {
        let translated = TranslationEngine.translateString(ungapped, frame: 1, table: geneticCode)
        // 若存在内部终止符，优先截取首段 >= 10 aa 的编码区，否则取最长的无 '*' 片段
        let segments = translated.split(separator: "*", omittingEmptySubsequences: true)
        let chosen: String
        if let first = segments.first, first.count >= 10 {
            chosen = String(first)
        } else if let longest = segments.max(by: { $0.count < $1.count }) {
            chosen = String(longest)
        } else {
            chosen = ""
        }
        guard chosen.count >= 10 else {
            throw InterProError.sequenceTooShort(minLength: 10, unit: "aa")
        }
        let nucEnd = min(ungapped.count, chosen.count * 3)
        return PreparedInterProInput(
            sequence: chosen,
            stype: "p",
            length: chosen.count,
            nucleicStrategy: strategy,
            translatedFrame: 1,
            translatedNucleicStart: 1,
            translatedNucleicEnd: nucEnd
        )
    }

    /// 构造标准 application/x-www-form-urlencoded 请求体
    public static func buildRunFormBody(
        email: String,
        sequence: String,
        stype: String,
        applications: [String],
        goTerms: Bool,
        pathways: Bool,
        title: String? = nil
    ) -> Data {
        var pairs: [(String, String)] = [
            ("email", email.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("stype", stype),
            ("goterms", goTerms ? "true" : "false"),
            ("pathways", pathways ? "true" : "false"),
            ("sequence", sequence)
        ]
        if let title = title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pairs.append(("title", title))
        }
        // 仅当用户选择子集数据库时显式传 appl（遵循 EBI 官方重复键格式 appl=...&appl=...）
        let allSet = Set(InterProDatabaseOption.allIDs)
        let chosen = applications.filter { allSet.contains($0) }
        if !chosen.isEmpty && chosen.count < InterProDatabaseOption.allIDs.count {
            for app in chosen {
                pairs.append(("appl", app))
            }
        }
        let encoded = pairs
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
        return Data(encoded.utf8)
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// 提交单条序列并轮询至完成（强制门控：settings.isEnabled 必须为 true）
    public func runSingle(
        record: SequenceRecord,
        settings: InterProSettings,
        strategy: InterProNucleicStrategy = .translateLongestORF,
        geneticCode: GeneticCodeTable = .standard,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> InterProSequenceAnalysis {
        // 硬门控：默认关闭时绝不发出任何网络请求
        guard settings.isEnabled else {
            throw InterProError.featureDisabled
        }
        guard settings.isEmailEmptyOrValid else {
            throw InterProError.invalidEmail
        }

        let prepared = try Self.prepareSequencePayload(
            record: record,
            strategy: strategy,
            geneticCode: geneticCode
        )
        let fastaPayload = ">\(record.name)\n\(prepared.sequence)\n"
        let body = Self.buildRunFormBody(
            email: settings.effectiveEmail,
            sequence: fastaPayload,
            stype: prepared.stype,
            applications: settings.selectedApplications,
            goTerms: settings.includeGOTerms,
            pathways: settings.includePathways,
            title: "SeqBench_\(record.name)"
        )

        onProgress?("[\(record.name)] Submitting \(prepared.length) \(prepared.stype == "n" ? "bp" : "aa") to EMBL-EBI InterProScan...")
        let jobID = try await submitJob(formBody: body)
        onProgress?("[\(record.name)] Job queued: \(jobID)")

        let deadline = Date().addingTimeInterval(maxWait)
        var pollCount = 0
        while true {
            try Task.checkCancellation()
            let status = try await fetchStatus(jobID: jobID)
            pollCount += 1
            if status == "FINISHED" {
                onProgress?("[\(record.name)] Job \(jobID) finished, downloading JSON...")
                break
            } else if status == "ERROR" || status == "FAILURE" || status == "NOT_FOUND" {
                throw InterProError.jobFailed(jobID: jobID, status: status)
            }
            if Date() >= deadline {
                throw InterProError.timeout(jobID: jobID)
            }
            if pollCount == 1 || pollCount % 3 == 0 {
                onProgress?("[\(record.name)] Status: \(status) (\(jobID))...")
            }
            let ns = UInt64(max(0.5, pollInterval) * 1_000_000_000)
            do {
                try await Task.sleep(nanoseconds: ns)
            } catch {
                throw InterProError.cancelled
            }
        }

        let jsonData = try await fetchJSONResult(jobID: jobID)
        let parsed = try InterProJSONParser.parse(
            data: jsonData,
            sourceSequenceID: record.id,
            sequenceName: record.name,
            submittedType: prepared.stype,
            submittedLength: prepared.length,
            submittedSequence: prepared.sequence,
            nucleicStrategy: prepared.nucleicStrategy,
            translatedFrame: prepared.translatedFrame,
            translatedNucleicStart: prepared.translatedNucleicStart,
            translatedNucleicEnd: prepared.translatedNucleicEnd,
            jobID: jobID
        )
        onProgress?("[\(record.name)] Parsed \(parsed.hits.count) domain hits (\(parsed.uniqueInterProEntries.count) InterPro entries).")
        return parsed
    }

    /// 批量提交多条序列（上限 20 条，最大并发 2，保持输入顺序）
    public func runBatch(
        records: [SequenceRecord],
        settings: InterProSettings,
        strategy: InterProNucleicStrategy = .translateLongestORF,
        geneticCode: GeneticCodeTable = .standard,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> [InterProSequenceAnalysis] {
        guard settings.isEnabled else {
            throw InterProError.featureDisabled
        }
        guard settings.isEmailEmptyOrValid else {
            throw InterProError.invalidEmail
        }
        guard !records.isEmpty else {
            throw InterProError.emptySequence
        }
        guard records.count <= Self.maxBatchSize else {
            throw InterProError.batchLimitExceeded(maxCount: Self.maxBatchSize)
        }

        var ordered: [Int: InterProSequenceAnalysis] = [:]
        try await withThrowingTaskGroup(of: (Int, InterProSequenceAnalysis).self) { group in
            var nextIndex = 0
            let initialCount = min(Self.maxConcurrentJobs, records.count)
            for _ in 0..<initialCount {
                let idx = nextIndex
                let rec = records[idx]
                nextIndex += 1
                group.addTask {
                    let result = try await self.runSingle(
                        record: rec,
                        settings: settings,
                        strategy: strategy,
                        geneticCode: geneticCode,
                        onProgress: onProgress
                    )
                    return (idx, result)
                }
            }

            while let (idx, analysis) = try await group.next() {
                ordered[idx] = analysis
                if nextIndex < records.count {
                    let launchIdx = nextIndex
                    let rec = records[launchIdx]
                    nextIndex += 1
                    group.addTask {
                        let result = try await self.runSingle(
                            record: rec,
                            settings: settings,
                            strategy: strategy,
                            geneticCode: geneticCode,
                            onProgress: onProgress
                        )
                        return (launchIdx, result)
                    }
                }
            }
        }

        return records.indices.compactMap { ordered[$0] }
    }

    // MARK: - HTTP Helpers

    private func submitJob(formBody: Data) async throws -> String {
        var req = URLRequest(url: Self.baseURL.appendingPathComponent("run"))
        req.httpMethod = "POST"
        req.httpBody = formBody
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("text/plain", forHTTPHeaderField: "Accept")
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        let jobID = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !jobID.isEmpty else {
            throw InterProError.httpError(statusCode: 500, body: "Empty jobId returned by EMBL-EBI.")
        }
        return jobID
    }

    private func fetchStatus(jobID: String) async throws -> String {
        let url = Self.baseURL.appendingPathComponent("status").appendingPathComponent(jobID)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("text/plain", forHTTPHeaderField: "Accept")
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        return String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    private func fetchJSONResult(jobID: String) async throws -> Data {
        let url = Self.baseURL
            .appendingPathComponent("result")
            .appendingPathComponent(jobID)
            .appendingPathComponent("json")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        return data
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let body = String(decoding: data, as: UTF8.self)
            throw InterProError.httpError(statusCode: http.statusCode, body: body)
        }
    }
}
