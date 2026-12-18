import Foundation
import CryptoKit

public enum HMMERError: LocalizedError {
    case noSequences
    case noProfiles
    case profileNotFound(String)
    case executableMissing(String)
    case executionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noSequences:
            return "No sequences available for HMMER domain search."
        case .noProfiles:
            return "Please select at least one .hmm profile file."
        case .profileNotFound(let path):
            return "HMM profile file not found: \(path)"
        case .executableMissing(let bin):
            return "HMMER executable '\(bin)' not found. Check Settings or bundled engines."
        case .executionFailed(let msg):
            return "HMMER execution failed: \(msg)"
        }
    }
}

/// 本地 HMMER 3（hmmsearch / hmmscan / hmmpress）异步执行器与 --domtblout 解析器
public enum HMMERRunner {
    /// 执行本地 HMMER 域搜索（所有中间文件与 hmmpress 索引均隔离写入 ~/tmp/seqbench/）
    public static func run(
        sequences: [SequenceRecord],
        request: HMMERRequest,
        runner: ProcessRunner = ProcessRunner(),
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> HMMERReport {
        guard !sequences.isEmpty else { throw HMMERError.noSequences }
        let validPaths = request.hmmProfilePaths
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !validPaths.isEmpty else { throw HMMERError.noProfiles }

        let fm = FileManager.default
        for p in validPaths {
            guard fm.fileExists(atPath: p) else {
                throw HMMERError.profileNotFound(p)
            }
        }

        let toolPaths = ToolPaths(hmmerBinDir: request.hmmerBinDir)
        let exeName = request.mode.rawValue
        let exePath = toolPaths.hmmerExecutablePath(for: exeName)
        guard !exePath.isEmpty, fm.isExecutableFile(atPath: exePath) else {
            throw HMMERError.executableMissing(exeName)
        }

        let versionStatus = ToolDetector.probeTool(name: "HMMER", path: exePath, args: ["-h"])
        let hmmerVersion = versionStatus.versionText

        let workDir = try ProcessRunner.makeRunDirectory(prefix: "hmmer")
        let fastaURL = workDir.appendingPathComponent("input_proteins.faa")
        let domtblURL = workDir.appendingPathComponent("domtblout.txt")

        // 1. 准备安全短 ID 蛋白 FASTA（避免空格或特殊字符破坏 domtblout 空白分隔列）
        var idToRecord: [String: SequenceRecord] = [:]
        var seqLengths: [String: Int] = [:]
        var fastaLines: [String] = []
        fastaLines.reserveCapacity(sequences.count * 2)

        for (idx, seq) in sequences.enumerated() {
            let shortID = "seq_\(idx)"
            idToRecord[shortID] = seq
            let proteinSeq = prepareProteinSequence(
                seq,
                strategy: request.nucleicStrategy,
                geneticCode: request.geneticCode
            )
            guard !proteinSeq.isEmpty else { continue }
            seqLengths[seq.id.uuidString] = proteinSeq.count
            fastaLines.append(">\(shortID)")
            fastaLines.append(proteinSeq)
        }
        guard !fastaLines.isEmpty else { throw HMMERError.noSequences }
        try (fastaLines.joined(separator: "\n") + "\n").write(to: fastaURL, atomically: true, encoding: .utf8)

        // 2. 准备 HMM 模型文件（hmmsearch 支持合并多个 .hmm；hmmscan 自动在 ~/tmp/seqbench/hmmer_pressed/ 建索引）
        let targetHMMPath: String
        let profileNames = validPaths.map { URL(fileURLWithPath: $0).lastPathComponent }

        if request.mode == .hmmsearch {
            if validPaths.count == 1 {
                targetHMMPath = validPaths[0]
            } else {
                let mergedURL = workDir.appendingPathComponent("merged_profiles.hmm")
                var mergedData = Data()
                for path in validPaths {
                    let data = try Data(contentsOf: URL(fileURLWithPath: path))
                    mergedData.append(data)
                    if mergedData.last != 0x0A {
                        mergedData.append(0x0A)
                    }
                }
                try mergedData.write(to: mergedURL, options: .atomic)
                targetHMMPath = mergedURL.path
            }
        } else {
            // hmmscan 要求 .h3m/.h3i/.h3f/.h3p 索引，绝不写入用户原始模型目录
            let sourcePath = validPaths[0]
            if hasPressedIndexes(at: sourcePath) {
                targetHMMPath = sourcePath
            } else {
                let hmmpressPath = toolPaths.hmmerExecutablePath(for: "hmmpress")
                guard !hmmpressPath.isEmpty, fm.isExecutableFile(atPath: hmmpressPath) else {
                    throw HMMERError.executableMissing("hmmpress")
                }
                targetHMMPath = try await ensurePressedDatabase(
                    sourceHMMPath: sourcePath,
                    hmmpressPath: hmmpressPath,
                    runner: runner,
                    onLog: onLog
                )
            }
        }

        // 3. 组装命令行参数
        let threads = ToolPaths.resolvedThreadCount(request.threads)
        var args: [String] = [
            "--noali",
            "--cpu", "\(threads)",
            "--domtblout", domtblURL.path
        ]
        let thresholdSummary: String
        switch request.thresholdMode {
        case .evalue:
            let ev = String(format: "%.2e", max(1e-300, request.domainIEvalueCutoff))
            args.append(contentsOf: ["-E", ev, "--domE", ev])
            thresholdSummary = "E-value ≤ \(ev)"
        case .gatheringCutoff:
            args.append("--cut_ga")
            thresholdSummary = "--cut_ga (Pfam Gathering Cutoff)"
        case .trustedCutoff:
            args.append("--cut_tc")
            thresholdSummary = "--cut_tc (Pfam Trusted Cutoff)"
        }
        args.append(targetHMMPath)
        args.append(fastaURL.path)

        onLog?("Running \(exeName) (--cpu \(threads), \(thresholdSummary))...")
        let output = try await runner.run(
            executablePath: exePath,
            arguments: args,
            workDir: workDir,
            onStderrLine: onLog
        )
        guard output.exitCode == 0 else {
            throw HMMERError.executionFailed(output.stderr.isEmpty ? "Exit code \(output.exitCode)" : output.stderr)
        }

        let domtblText = (try? String(contentsOf: domtblURL, encoding: .utf8)) ?? ""
        let parsedHits = parseDomtblout(
            domtblText,
            mode: request.mode,
            idToRecord: idToRecord,
            domainIEvalueCutoff: request.thresholdMode == .evalue ? request.domainIEvalueCutoff : nil
        )

        onLog?("HMMER completed: \(parsedHits.count) domain hits across \(Set(parsedHits.map(\.sequenceID)).count) sequences.")

        return HMMERReport(
            createdAt: Date(),
            mode: request.mode,
            hmmerVersion: hmmerVersion,
            hmmProfileNames: profileNames,
            thresholdSummary: thresholdSummary,
            hits: parsedHits,
            sequenceLengths: seqLengths,
            commandLineSummary: output.commandLine
        )
    }

    /// 解析 HMMER `--domtblout` 输出（同时正确处理 hmmsearch 与 hmmscan 的目标/查询列互换）
    public static func parseDomtblout(
        _ content: String,
        mode: HMMERMode,
        idToRecord: [String: SequenceRecord],
        domainIEvalueCutoff: Double? = nil
    ) -> [HMMERDomainHit] {
        var hits: [HMMERDomainHit] = []
        let lines = content.components(separatedBy: .newlines)

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }

            // 前 22 列由空白分隔，第 23 列起为自由文本 description
            let fields = splitDomtblLine(line)
            guard fields.count >= 22 else { continue }

            let targetName = fields[0]
            let targetAcc = fields[1]
            let tlen = Int(fields[2]) ?? 0
            let queryName = fields[3]
            let queryAcc = fields[4]
            let qlen = Int(fields[5]) ?? 0

            let fullEVal = Double(fields[6]) ?? 1.0
            let fullScore = Double(fields[7]) ?? 0.0
            let domIdx = Int(fields[9]) ?? 1
            let domTotal = Int(fields[10]) ?? 1
            let cEVal = Double(fields[11]) ?? 1.0
            let iEVal = Double(fields[12]) ?? 1.0
            let domScore = Double(fields[13]) ?? 0.0
            let hmmFrom = Int(fields[15]) ?? 1
            let hmmTo = Int(fields[16]) ?? 1
            let aliFrom = Int(fields[17]) ?? 1
            let aliTo = Int(fields[18]) ?? 1
            let envFrom = Int(fields[19]) ?? aliFrom
            let envTo = Int(fields[20]) ?? aliTo
            let acc = Double(fields[21]) ?? 0.0
            let desc = fields.count > 22 ? fields[22] : ""

            if let cutoff = domainIEvalueCutoff, iEVal > cutoff {
                continue
            }

            let seqShortID: String
            let seqLen: Int
            let hmmName: String
            let hmmAcc: String
            let hmmLen: Int

            switch mode {
            case .hmmsearch:
                // hmmsearch: target = sequence, query = HMM profile
                seqShortID = targetName
                seqLen = tlen
                hmmName = queryName
                hmmAcc = queryAcc
                hmmLen = qlen
            case .hmmscan:
                // hmmscan: target = HMM profile, query = sequence
                seqShortID = queryName
                seqLen = qlen
                hmmName = targetName
                hmmAcc = targetAcc
                hmmLen = tlen
            }

            let record = idToRecord[seqShortID]
            let resolvedID = record?.id ?? UUID()
            let resolvedName = record?.name ?? seqShortID

            hits.append(
                HMMERDomainHit(
                    sequenceID: resolvedID,
                    sequenceName: resolvedName,
                    sequenceLength: max(1, seqLen),
                    hmmName: hmmName,
                    hmmAccession: hmmAcc,
                    hmmLength: max(1, hmmLen),
                    fullSeqEValue: fullEVal,
                    fullSeqScore: fullScore,
                    domainIndex: domIdx,
                    domainTotal: domTotal,
                    cEValue: cEVal,
                    iEValue: iEVal,
                    domainScore: domScore,
                    hmmFrom: hmmFrom,
                    hmmTo: hmmTo,
                    aliFrom: aliFrom,
                    aliTo: aliTo,
                    envFrom: envFrom,
                    envTo: envTo,
                    accuracy: acc,
                    description: desc
                )
            )
        }

        return hits.sorted { lhs, rhs in
            if lhs.sequenceName != rhs.sequenceName {
                return lhs.sequenceName.localizedStandardCompare(rhs.sequenceName) == .orderedAscending
            }
            if lhs.envFrom != rhs.envFrom { return lhs.envFrom < rhs.envFrom }
            return lhs.iEValue < rhs.iEValue
        }
    }

    private static func splitDomtblLine(_ line: String) -> [String] {
        var result: [String] = []
        result.reserveCapacity(23)
        var idx = line.startIndex
        let end = line.endIndex

        while idx < end && result.count < 22 {
            while idx < end && (line[idx] == " " || line[idx] == "\t") {
                idx = line.index(after: idx)
            }
            guard idx < end else { break }
            let tokenStart = idx
            while idx < end && line[idx] != " " && line[idx] != "\t" {
                idx = line.index(after: idx)
            }
            result.append(String(line[tokenStart..<idx]))
        }

        while idx < end && (line[idx] == " " || line[idx] == "\t") {
            idx = line.index(after: idx)
        }
        if idx < end {
            result.append(String(line[idx..<end]))
        }
        return result
    }

    private static func prepareProteinSequence(
        _ seq: SequenceRecord,
        strategy: InterProNucleicStrategy,
        geneticCode: GeneticCodeTable
    ) -> String {
        let ungapped = seq.rawSequence.replacingOccurrences(of: "-", with: "")
        if seq.type == .protein {
            return ungapped.replacingOccurrences(of: "*", with: "")
        }
        switch strategy {
        case .translateLongestORF, .ebiSixFrame:
            let orfs = TranslationEngine.findORFs(
                ungapped,
                minAminoAcids: 20,
                bothStrands: true,
                table: geneticCode
            )
            if let best = orfs.max(by: { $0.proteinSequence.count < $1.proteinSequence.count }),
               !best.proteinSequence.isEmpty {
                return best.proteinSequence.replacingOccurrences(of: "*", with: "")
            }
            return String(TranslationEngine.translate(ungapped, frame: 1, table: geneticCode).map(\.aminoAcid))
                .replacingOccurrences(of: "*", with: "")
        case .translateFrame1:
            return String(TranslationEngine.translate(ungapped, frame: 1, table: geneticCode).map(\.aminoAcid))
                .replacingOccurrences(of: "*", with: "")
        }
    }

    private static func hasPressedIndexes(at hmmPath: String) -> Bool {
        let fm = FileManager.default
        return [".h3m", ".h3i", ".h3f", ".h3p"].allSatisfy { ext in
            fm.fileExists(atPath: hmmPath + ext)
        }
    }

    private static func ensurePressedDatabase(
        sourceHMMPath: String,
        hmmpressPath: String,
        runner: ProcessRunner,
        onLog: (@Sendable (String) -> Void)?
    ) async throws -> String {
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: sourceHMMPath)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let keyInput = "\(sourceHMMPath)|\(size)|\(Int64(mtime))"
        let digest = SHA256.hash(data: Data(keyInput.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()

        let home = fm.homeDirectoryForCurrentUser
        let cacheDir = home
            .appendingPathComponent("tmp/seqbench/hmmer_pressed", isDirectory: true)
            .appendingPathComponent(digest, isDirectory: true)
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let baseName = URL(fileURLWithPath: sourceHMMPath).lastPathComponent
        let stagedHMM = cacheDir.appendingPathComponent(baseName)
        if !fm.fileExists(atPath: stagedHMM.path) {
            try fm.copyItem(atPath: sourceHMMPath, toPath: stagedHMM.path)
        }

        if hasPressedIndexes(at: stagedHMM.path) {
            return stagedHMM.path
        }

        onLog?("Indexing HMM database with hmmpress in ~/tmp/seqbench/hmmer_pressed/\(digest)/...")
        let res = try await runner.run(
            executablePath: hmmpressPath,
            arguments: ["-f", stagedHMM.path],
            workDir: cacheDir,
            onStderrLine: onLog
        )
        guard res.exitCode == 0 else {
            throw HMMERError.executionFailed("hmmpress failed: \(res.stderr)")
        }
        return stagedHMM.path
    }
}
