import Foundation

/// BLAST 运行错误类型
public enum BlastError: LocalizedError, Equatable, Sendable {
    case onlineDisabled
    case blastNotInstalled(program: String)
    case emptyQuery
    case emptyTarget
    case invalidDatabasePath(String)
    case httpError(statusCode: Int, body: String)
    case qblastFailed(rid: String, status: String)
    case qblastTimeout(rid: String)
    case cancelled
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .onlineDisabled:
            return "Online NCBI BLAST is disabled by default. Enable it in Settings or the BLAST dialog before submitting."
        case .blastNotInstalled(let prog):
            return "Local BLAST+ executable '\(prog)' was not found. Install BLAST+ (e.g. brew install blast or conda install blast) or configure its directory in Settings (⌘,)."
        case .emptyQuery:
            return "No non-empty query sequence selected for BLAST."
        case .emptyTarget:
            return "No target sequences or database selected for local BLAST."
        case .invalidDatabasePath(let path):
            return "Invalid or unreadable local BLAST database path: \(path)"
        case .httpError(let code, let body):
            let brief = body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(220)
            return "NCBI QBlast HTTP \(code): \(brief)"
        case .qblastFailed(let rid, let status):
            return "NCBI BLAST job \(rid) failed with status: \(status)."
        case .qblastTimeout(let rid):
            return "NCBI BLAST job \(rid) timed out while waiting for results."
        case .cancelled:
            return "BLAST search was cancelled."
        case .decodingFailed(let msg):
            return "Failed to parse BLAST output: \(msg)"
        }
    }
}

/// BLAST 检索通用参数
public struct BlastSearchParameters: Equatable, Sendable {
    public var program: BlastProgram
    public var blastnTask: BlastNTask
    public var evalue: Double
    public var maxTargetSeqs: Int
    public var wordSize: Int?
    public var entrezQuery: String
    public var threads: Int

    public init(
        program: BlastProgram = .blastn,
        blastnTask: BlastNTask = .blastn,
        evalue: Double = 1e-5,
        maxTargetSeqs: Int = 50,
        wordSize: Int? = nil,
        entrezQuery: String = "",
        threads: Int = 0
    ) {
        self.program = program
        self.blastnTask = blastnTask
        self.evalue = max(1e-200, evalue)
        self.maxTargetSeqs = max(1, min(500, maxTargetSeqs))
        self.wordSize = wordSize
        self.entrezQuery = entrezQuery
        self.threads = max(0, threads)
    }
}

// MARK: - 本地 BLAST+ 执行器（支持直接选序列自动建库 + 已有本地 BLAST DB / FASTA 文件）

public final class LocalBlastRunner: @unchecked Sendable {
    private let processRunner = ProcessRunner()

    public init() {}

    public func cancel() {
        processRunner.cancel()
    }

    private static let nuclDBExtensions: Set<String> = ["nhr", "nin", "nsq", "ndb", "not", "ntf", "nto", "nal", "njs"]
    private static let protDBExtensions: Set<String> = ["phr", "pin", "psq", "pdb", "pot", "ptf", "pto", "pal", "pjs"]
    private static let fastaExtensions: Set<String> = ["fa", "fasta", "fna", "faa", "fas", "fsa"]

    /// 从用户选择的文件 URL 解析本地 BLAST 数据库前缀或 FASTA 源路径
    public static func resolveDatabasePrefix(from url: URL) -> (prefix: String, isFasta: Bool, isNucleic: Bool?) {
        let ext = url.pathExtension.lowercased()
        if nuclDBExtensions.contains(ext) {
            return (url.deletingPathExtension().path, false, true)
        }
        if protDBExtensions.contains(ext) {
            return (url.deletingPathExtension().path, false, false)
        }
        if fastaExtensions.contains(ext) {
            let isNucl: Bool? = (ext == "faa") ? false : ((ext == "fna") ? true : nil)
            return (url.path, true, isNucl)
        }
        return (url.path, false, nil)
    }

    /// 本地选序列直接做 BLAST（自动在 ~/tmp/seqbench/ 中运行 makeblastdb + blast*）
    public func runAgainstSequences(
        queries: [SequenceRecord],
        subjects: [SequenceRecord],
        params: BlastSearchParameters,
        toolPaths: ToolPaths,
        workspaceID: UUID? = nil,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> BlastReport {
        guard !queries.isEmpty else { throw BlastError.emptyQuery }
        guard !subjects.isEmpty else { throw BlastError.emptyTarget }

        let makeDBExe = toolPaths.blastExecutablePath(for: "makeblastdb")
        guard !makeDBExe.isEmpty, FileManager.default.isExecutableFile(atPath: makeDBExe) else {
            throw BlastError.blastNotInstalled(program: "makeblastdb")
        }
        let blastExe = toolPaths.blastExecutablePath(for: params.program.rawValue)
        guard !blastExe.isEmpty, FileManager.default.isExecutableFile(atPath: blastExe) else {
            throw BlastError.blastNotInstalled(program: params.program.rawValue)
        }

        let workDir = try ProcessRunner.makeRunDirectory(prefix: "blast_local")
        let queryURL = workDir.appendingPathComponent("query.fa")
        let subjectURL = workDir.appendingPathComponent("subject.fa")
        let dbPrefixURL = workDir.appendingPathComponent("subject_db")

        try writeUngappedFASTA(records: queries, to: queryURL)
        try writeUngappedFASTA(records: subjects, to: subjectURL)

        let dbType = params.program.databaseIsNucleic ? "nucl" : "prot"
        onLog?("Building temporary local BLAST \(dbType) database (\(subjects.count) sequences)...")
        _ = try await processRunner.run(
            executablePath: makeDBExe,
            arguments: ["-in", subjectURL.path, "-dbtype", dbType, "-out", dbPrefixURL.path],
            workDir: workDir,
            onStderrLine: onLog
        )

        let label = "Local Selected (\(subjects.count) seqs)"
        var parsedQueries = try await executeLocalBlast(
            blastExe: blastExe,
            queryURL: queryURL,
            dbPrefix: dbPrefixURL.path,
            databaseLabel: label,
            params: params,
            workDir: workDir,
            onLog: onLog
        )

        attachSourceIDs(to: &parsedQueries, queries: queries)
        var subjectMap: [String: String] = [:]
        for s in subjects {
            let ungapped = s.rawSequence.filter { $0 != "-" && !$0.isWhitespace }
            subjectMap[s.name] = ungapped
        }

        return BlastReport(
            workspaceID: workspaceID,
            title: "\(params.program.rawValue.uppercased()) vs \(label)",
            program: params.program,
            mode: .localSequences,
            databaseLabel: label,
            queries: parsedQueries,
            localSubjectFASTA: subjectMap
        )
    }

    /// 对已有本地 BLAST 数据库前缀或本地 FASTA 文件执行 BLAST（FASTA 自动缓存建库于 ~/tmp/seqbench/blast_dbs/）
    public func runAgainstLocalDatabase(
        queries: [SequenceRecord],
        database: LocalBlastDatabase,
        params: BlastSearchParameters,
        toolPaths: ToolPaths,
        workspaceID: UUID? = nil,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> BlastReport {
        guard !queries.isEmpty else { throw BlastError.emptyQuery }

        let blastExe = toolPaths.blastExecutablePath(for: params.program.rawValue)
        guard !blastExe.isEmpty, FileManager.default.isExecutableFile(atPath: blastExe) else {
            throw BlastError.blastNotInstalled(program: params.program.rawValue)
        }

        let workDir = try ProcessRunner.makeRunDirectory(prefix: "blast_db")
        let queryURL = workDir.appendingPathComponent("query.fa")
        try writeUngappedFASTA(records: queries, to: queryURL)

        let effectiveDBPrefix: String
        if database.isFastaSource {
            guard FileManager.default.fileExists(atPath: database.path) else {
                throw BlastError.invalidDatabasePath(database.path)
            }
            let makeDBExe = toolPaths.blastExecutablePath(for: "makeblastdb")
            guard !makeDBExe.isEmpty, FileManager.default.isExecutableFile(atPath: makeDBExe) else {
                throw BlastError.blastNotInstalled(program: "makeblastdb")
            }
            let dbType = params.program.databaseIsNucleic ? "nucl" : "prot"
            let cacheDir = try makeCachedDBDirectory(fastaPath: database.path, dbType: dbType)
            let cachedPrefix = cacheDir.appendingPathComponent("db").path
            let markerExt = (dbType == "nucl") ? "nhr" : "phr"
            let markerAltExt = (dbType == "nucl") ? "ndb" : "pdb"
            if !FileManager.default.fileExists(atPath: "\(cachedPrefix).\(markerExt)")
                && !FileManager.default.fileExists(atPath: "\(cachedPrefix).\(markerAltExt)") {
                onLog?("Indexing local FASTA as BLAST \(dbType) DB in ~/tmp/seqbench/blast_dbs/...")
                _ = try await processRunner.run(
                    executablePath: makeDBExe,
                    arguments: ["-in", database.path, "-dbtype", dbType, "-out", cachedPrefix],
                    workDir: cacheDir,
                    onStderrLine: onLog
                )
            } else {
                onLog?("Reusing cached BLAST DB index for \(database.name).")
            }
            effectiveDBPrefix = cachedPrefix
        } else {
            effectiveDBPrefix = database.path
        }

        var parsedQueries = try await executeLocalBlast(
            blastExe: blastExe,
            queryURL: queryURL,
            dbPrefix: effectiveDBPrefix,
            databaseLabel: database.name,
            params: params,
            workDir: workDir,
            onLog: onLog
        )
        attachSourceIDs(to: &parsedQueries, queries: queries)

        return BlastReport(
            workspaceID: workspaceID,
            title: "\(params.program.rawValue.uppercased()) vs \(database.name)",
            program: params.program,
            mode: .localDatabase,
            databaseLabel: database.name,
            queries: parsedQueries
        )
    }

    private func executeLocalBlast(
        blastExe: String,
        queryURL: URL,
        dbPrefix: String,
        databaseLabel: String,
        params: BlastSearchParameters,
        workDir: URL,
        onLog: (@Sendable (String) -> Void)?
    ) async throws -> [BlastQueryResult] {
        let outJSON = workDir.appendingPathComponent("blast_out.json")
        let threads = ToolPaths.resolvedThreadCount(params.threads)
        var args: [String] = [
            "-query", queryURL.path,
            "-db", dbPrefix,
            "-evalue", String(params.evalue),
            "-max_target_seqs", "\(params.maxTargetSeqs)",
            "-num_threads", "\(threads)",
            "-outfmt", "15",
            "-out", outJSON.path
        ]
        if params.program == .blastn {
            args.append(contentsOf: ["-task", params.blastnTask.rawValue])
        }
        if let ws = params.wordSize, ws >= 2 {
            args.append(contentsOf: ["-word_size", "\(ws)"])
        }

        onLog?("Running \(params.program.rawValue) (\(threads) threads, E <= \(params.evalue))...")
        _ = try await processRunner.run(
            executablePath: blastExe,
            arguments: args,
            workDir: workDir,
            onStderrLine: onLog
        )

        let data = try Data(contentsOf: outJSON)
        let parsed = try BlastJSON2Parser.parse(
            data: data,
            defaultProgram: params.program,
            databaseLabel: databaseLabel,
            isOnline: false
        )
        onLog?("Local BLAST finished: \(parsed.reduce(0) { $0 + $1.hits.count }) total hits across \(parsed.count) query(s).")
        return parsed
    }

    private func writeUngappedFASTA(records: [SequenceRecord], to url: URL) throws {
        var lines: [String] = []
        lines.reserveCapacity(records.count * 2)
        for rec in records {
            let clean = rec.rawSequence.filter { $0 != "-" && !$0.isWhitespace }
            guard !clean.isEmpty else { continue }
            lines.append(">\(rec.name)")
            lines.append(clean)
        }
        guard !lines.isEmpty else { throw BlastError.emptyQuery }
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func makeCachedDBDirectory(fastaPath: String, dbType: String) throws -> URL {
        let attrs = try? FileManager.default.attributesOfItem(atPath: fastaPath)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let key = "\(fastaPath)|\(dbType)|\(size)|\(Int(mtime))"
        var hash: UInt64 = 1469598103934665603
        for b in key.utf8 {
            hash ^= UInt64(b)
            hash &*= 1099511628211
        }
        let stem = URL(fileURLWithPath: fastaPath).deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "_")
            .prefix(24)
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("tmp/seqbench/blast_dbs/\(stem)_\(dbType)_\(String(hash, radix: 16))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func attachSourceIDs(to parsed: inout [BlastQueryResult], queries: [SequenceRecord]) {
        for idx in parsed.indices where idx < queries.count {
            parsed[idx].sourceSequenceID = queries[idx].id
        }
    }
}

// MARK: - NCBI 在线 QBlast 客户端（默认关闭，需用户主动开启后方可执行）

public struct NCBIBlastClient: Sendable {
    public static let endpoint = URL(string: "https://blast.ncbi.nlm.nih.gov/Blast.cgi")!
    public static let maxOnlineQueries = 5
    public static let defaultPollIntervalSeconds: TimeInterval = 15.0
    public static let maxWaitSeconds: TimeInterval = 900.0

    private let session: URLSession
    private let pollInterval: TimeInterval
    private let maxWait: TimeInterval

    public init(
        session: URLSession = .shared,
        pollInterval: TimeInterval = NCBIBlastClient.defaultPollIntervalSeconds,
        maxWait: TimeInterval = NCBIBlastClient.maxWaitSeconds
    ) {
        self.session = session
        self.pollInterval = pollInterval
        self.maxWait = maxWait
    }

    /// 构造 NCBI QBlast CMD=Put 表单请求体
    public static func buildPutFormBody(
        queryFASTA: String,
        database: String,
        params: BlastSearchParameters,
        email: String = ""
    ) -> Data {
        var pairs: [(String, String)] = [
            ("CMD", "Put"),
            ("PROGRAM", params.program.rawValue),
            ("DATABASE", database),
            ("QUERY", queryFASTA),
            ("EXPECT", String(params.evalue)),
            ("HITLIST_SIZE", "\(params.maxTargetSeqs)"),
            ("TOOL", "SeqBench")
        ]
        if params.program == .blastn {
            if params.blastnTask == .megablast {
                pairs.append(("MEGABLAST", "on"))
            } else {
                pairs.append(("SERVICE", "plain"))
            }
        }
        if let ws = params.wordSize, ws >= 2 {
            pairs.append(("WORD_SIZE", "\(ws)"))
        }
        let entrez = params.entrezQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !entrez.isEmpty {
            pairs.append(("ENTREZ_QUERY", entrez))
        }
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedEmail.isEmpty {
            pairs.append(("EMAIL", trimmedEmail))
        }

        let body = pairs
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
        return Data(body.utf8)
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 解析 NCBI QBlast CMD=Put 返回 HTML 中的 RID 与预计耗时 RTOE
    public static func parsePutResponse(_ html: String) -> (rid: String, rtoe: Int)? {
        guard let ridRange = html.range(of: #"RID\s*=\s*([A-Z0-9\-]+)"#, options: .regularExpression) else {
            return nil
        }
        let ridLine = String(html[ridRange])
        let rid = ridLine.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rid.isEmpty else { return nil }

        var rtoe = 15
        if let rtoeRange = html.range(of: #"RTOE\s*=\s*([0-9]+)"#, options: .regularExpression) {
            let rtoeLine = String(html[rtoeRange])
            if let v = Int(rtoeLine.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") {
                rtoe = v
            }
        }
        return (rid, rtoe)
    }

    /// 解析 SearchInfo 轮询响应中的 Status 与 ThereAreHits
    public static func parseStatusResponse(_ text: String) -> (status: String, hasHits: Bool?) {
        var status = "UNKNOWN"
        if let r = text.range(of: #"Status\s*=\s*([A-Za-z]+)"#, options: .regularExpression) {
            status = String(text[r]).components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? "UNKNOWN"
        }
        var hasHits: Bool? = nil
        if let r = text.range(of: #"ThereAreHits\s*=\s*([A-Za-z]+)"#, options: .regularExpression) {
            let v = String(text[r]).components(separatedBy: "=").last?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if v == "yes" { hasHits = true }
            else if v == "no" { hasHits = false }
        }
        return (status, hasHits)
    }

    /// 执行 NCBI 在线 BLAST（严格门控：settings.isOnlineEnabled 必须为 true）
    public func runOnline(
        queries: [SequenceRecord],
        database: String,
        params: BlastSearchParameters,
        settings: BlastSettings,
        workspaceID: UUID? = nil,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> BlastReport {
        // 硬门控：默认关闭时绝不发起任何外网请求
        guard settings.isOnlineEnabled else {
            throw BlastError.onlineDisabled
        }
        let batch = Array(queries.prefix(Self.maxOnlineQueries))
        guard !batch.isEmpty else {
            throw BlastError.emptyQuery
        }

        var allResults: [BlastQueryResult] = []
        for rec in batch {
            try Task.checkCancellation()
            let clean = rec.rawSequence.filter { $0 != "-" && !$0.isWhitespace }
            guard !clean.isEmpty else { continue }
            let fasta = ">\(rec.name)\n\(clean)\n"

            onLog?("[\(rec.name)] Submitting \(params.program.rawValue) vs NCBI \(database)...")
            let putBody = Self.buildPutFormBody(queryFASTA: fasta, database: database, params: params, email: settings.email)
            let (rid, rtoe) = try await submitPut(formBody: putBody)
            let webURL = URL(string: "https://blast.ncbi.nlm.nih.gov/Blast.cgi?CMD=Get&RID=\(rid)")
            onLog?("[\(rec.name)] NCBI RID = \(rid) (estimated \(rtoe)s)...")

            // 初次等待遵循 NCBI RTOE 建议
            let initialDelay = max(8.0, min(TimeInterval(rtoe), 25.0))
            do {
                try await Task.sleep(nanoseconds: UInt64(initialDelay * 1_000_000_000))
            } catch {
                throw BlastError.cancelled
            }

            let deadline = Date().addingTimeInterval(maxWait)
            var hasHits: Bool? = nil
            while true {
                try Task.checkCancellation()
                let info = try await fetchSearchInfo(rid: rid)
                if info.status == "READY" {
                    hasHits = info.hasHits
                    onLog?("[\(rec.name)] NCBI RID \(rid) ready, fetching results...")
                    break
                } else if info.status == "FAILED" || info.status == "UNKNOWN" {
                    throw BlastError.qblastFailed(rid: rid, status: info.status)
                }
                if Date() >= deadline {
                    throw BlastError.qblastTimeout(rid: rid)
                }
                onLog?("[\(rec.name)] Waiting on NCBI queue (RID \(rid), status: \(info.status))...")
                do {
                    try await Task.sleep(nanoseconds: UInt64(max(5.0, pollInterval) * 1_000_000_000))
                } catch {
                    throw BlastError.cancelled
                }
            }

            if hasHits == false {
                allResults.append(BlastQueryResult(
                    sourceSequenceID: rec.id,
                    queryID: rec.name,
                    queryTitle: rec.name,
                    queryLength: clean.count,
                    program: params.program,
                    programVersion: "NCBI \(params.program.rawValue.uppercased())",
                    databaseLabel: database,
                    isOnline: true,
                    rid: rid,
                    webResultURL: webURL,
                    hits: [],
                    searchMessage: "No significant similarity found."
                ))
                continue
            }

            var parsed = try await fetchAndParseResult(
                rid: rid,
                program: params.program,
                database: database,
                webURL: webURL
            )
            if parsed.isEmpty {
                parsed = [BlastQueryResult(
                    sourceSequenceID: rec.id,
                    queryID: rec.name,
                    queryTitle: rec.name,
                    queryLength: clean.count,
                    program: params.program,
                    programVersion: "NCBI \(params.program.rawValue.uppercased())",
                    databaseLabel: database,
                    isOnline: true,
                    rid: rid,
                    webResultURL: webURL,
                    hits: [],
                    searchMessage: "No significant similarity found."
                )]
            } else {
                for i in parsed.indices {
                    parsed[i].sourceSequenceID = rec.id
                }
            }
            allResults.append(contentsOf: parsed)
        }

        return BlastReport(
            workspaceID: workspaceID,
            title: "NCBI \(params.program.rawValue.uppercased()) vs \(database)",
            program: params.program,
            mode: .ncbiOnline,
            databaseLabel: database,
            queries: allResults
        )
    }

    private func submitPut(formBody: Data) async throws -> (rid: String, rtoe: Int) {
        var req = URLRequest(url: Self.endpoint)
        req.httpMethod = "POST"
        req.httpBody = formBody
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        let html = String(decoding: data, as: UTF8.self)
        guard let parsed = Self.parsePutResponse(html) else {
            throw BlastError.decodingFailed("Could not extract RID from NCBI QBlast response.")
        }
        return parsed
    }

    private func fetchSearchInfo(rid: String) async throws -> (status: String, hasHits: Bool?) {
        var comps = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "CMD", value: "Get"),
            URLQueryItem(name: "FORMAT_OBJECT", value: "SearchInfo"),
            URLQueryItem(name: "RID", value: rid)
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        return Self.parseStatusResponse(String(decoding: data, as: UTF8.self))
    }

    private func fetchAndParseResult(
        rid: String,
        program: BlastProgram,
        database: String,
        webURL: URL?
    ) async throws -> [BlastQueryResult] {
        // 优先请求单文件无压缩 JSON2_S，若 NCBI 返回非 JSON 则自动回退 XML 解析
        if let jsonData = try? await fetchFormatted(rid: rid, formatType: "JSON2_S"),
           let parsed = try? BlastJSON2Parser.parse(
               data: jsonData,
               defaultProgram: program,
               databaseLabel: database,
               isOnline: true,
               rid: rid,
               webResultURL: webURL
           ),
           !parsed.isEmpty {
            return parsed
        }
        let xmlData = try await fetchFormatted(rid: rid, formatType: "XML")
        return try BlastXMLParser.parse(
            data: xmlData,
            defaultProgram: program,
            databaseLabel: database,
            isOnline: true,
            rid: rid,
            webResultURL: webURL
        )
    }

    private func fetchFormatted(rid: String, formatType: String) async throws -> Data {
        var comps = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "CMD", value: "Get"),
            URLQueryItem(name: "FORMAT_TYPE", value: formatType),
            URLQueryItem(name: "RID", value: rid)
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("SeqBench-macOS/0.5.7", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        try validateHTTP(response: response, data: data)
        return data
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            throw BlastError.httpError(statusCode: http.statusCode, body: String(decoding: data, as: UTF8.self))
        }
    }
}
