import Foundation

public enum AlignmentRunnerError: LocalizedError {
    case insufficientSequences
    case toolNotConfigured(String)
    case invalidOutput(String)

    public var errorDescription: String? {
        switch self {
        case .insufficientSequences:
            return "At least 2 sequences are required for multiple sequence alignment."
        case .toolNotConfigured(let name):
            return "\(name) executable path is not configured or not found. Check Settings."
        case .invalidOutput(let detail):
            return "Alignment output validation failed: \(detail)"
        }
    }
}

/// 多序列比对任务执行器（自动处理安全短 ID 映射，避免空格/括号/特殊字符破坏外部工具）
public final class AlignmentRunner {
    private let processRunner = ProcessRunner()

    public init() {}

    public func cancel() {
        processRunner.cancel()
    }

    public func run(
        sequences: [SequenceRecord],
        name: String,
        engine: AlignmentEngine,
        toolPaths: ToolPaths,
        threads: Int = 0,
        onLogLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> AlignmentResult {
        guard sequences.count >= 2 else {
            throw AlignmentRunnerError.insufficientSequences
        }

        if engine == .unaligned {
            return AlignmentResult.unalignedWorkspace(name: name, sequences: sequences)
        }

        if engine == .builtInProgressive {
            let seqType = sequences.first?.type ?? .dna
            let aligned = try await Task.detached(priority: .userInitiated) {
                try ProgressiveAligner.align(sequences: sequences, type: seqType, onProgress: onLogLine)
            }.value
            return AlignmentResult(
                name: name,
                engine: .builtInProgressive,
                sequenceType: seqType,
                sequences: aligned,
                commandLine: "Built-in Progressive Aligner (k-mer UPGMA + Affine-Gap Profile NW)",
                stderrLog: "Completed successfully."
            )
        }

        let workDir = try ProcessRunner.makeRunDirectory(prefix: "align")
        let inputURL = workDir.appendingPathComponent("input.fasta")
        let outputURL = workDir.appendingPathComponent("aligned.fasta")

        // 使用安全短 ID，防止序列名含空格、括号或非 ASCII 字符导致外部工具截断
        var idToOriginal: [String: SequenceRecord] = [:]
        var orderedSafeIDs: [String] = []
        var sanitizedRecords: [SequenceRecord] = []

        for (idx, rec) in sequences.enumerated() {
            let safeID = String(format: "SEQ_%04d", idx + 1)
            idToOriginal[safeID] = rec
            orderedSafeIDs.append(safeID)
            sanitizedRecords.append(SequenceRecord(
                name: safeID,
                description: "",
                rawSequence: rec.ungappedSequence,
                type: rec.type
            ))
        }

        let fastaInput = FastaParser.format(sanitizedRecords, lineWidth: 80)
        try fastaInput.write(to: inputURL, atomically: true, encoding: .utf8)

        let alignedFastaText: String
        let commandLine: String
        let stderrLog: String

        let effectiveThreads = ToolPaths.resolvedThreadCount(threads)
        let mafftThreadArg = "\(effectiveThreads)"

        switch engine {
        case .mafftAuto:
            let exe = toolPaths.mafftPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MAFFT") }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: ["--auto", "--thread", mafftThreadArg, inputURL.path],
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = out.stdout
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .mafftLinsi:
            let exe = toolPaths.mafftPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MAFFT") }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: ["--maxiterate", "1000", "--localpair", "--thread", mafftThreadArg, inputURL.path],
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = out.stdout
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .mafftGinsi:
            let exe = toolPaths.mafftPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MAFFT") }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: ["--maxiterate", "1000", "--globalpair", "--thread", mafftThreadArg, inputURL.path],
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = out.stdout
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .mafftEinsi:
            let exe = toolPaths.mafftPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MAFFT") }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: ["--maxiterate", "1000", "--genafpair", "--thread", mafftThreadArg, inputURL.path],
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = out.stdout
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .mafftFftns2:
            let exe = toolPaths.mafftPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MAFFT") }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: ["--retree", "2", "--thread", mafftThreadArg, inputURL.path],
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = out.stdout
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .muscle5, .muscle5Super5:
            let exe = toolPaths.musclePath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("MUSCLE") }
            let status = ToolDetector.probeTool(name: "MUSCLE", path: exe, args: ["-version"])
            var args: [String]
            var extraEnv: [String: String] = [:]
            if status.isMuscleV5 {
                let modeFlag = (engine == .muscle5Super5) ? "-super5" : "-align"
                args = [modeFlag, inputURL.path, "-output", outputURL.path, "-threads", "\(effectiveThreads)"]
                extraEnv["OMP_NUM_THREADS"] = "\(effectiveThreads)"
            } else {
                args = ["-in", inputURL.path, "-out", outputURL.path]
            }
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: args,
                workDir: workDir,
                extraEnvironment: extraEnv,
                onStderrLine: onLogLine
            )
            alignedFastaText = try String(contentsOf: outputURL, encoding: .utf8)
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .clustalOmega:
            let exe = toolPaths.clustaloPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("Clustal Omega") }
            let seqType = sequences.first?.type ?? .dna
            let seqTypeArg: String
            switch seqType {
            case .dna: seqTypeArg = "DNA"
            case .rna: seqTypeArg = "RNA"
            case .protein: seqTypeArg = "Protein"
            }
            let baseArgs = ["-i", inputURL.path, "-o", outputURL.path, "--force", "--auto", "--output-order=input-order", "-t", seqTypeArg]
            let out: ProcessOutput
            if effectiveThreads > 1 {
                do {
                    out = try await processRunner.run(
                        executablePath: exe,
                        arguments: baseArgs + ["--threads=\(effectiveThreads)"],
                        workDir: workDir,
                        onStderrLine: onLogLine
                    )
                } catch ProcessRunnerError.nonZeroExit(_, let stderr, _) where stderr.lowercased().contains("openmp") {
                    // Homebrew 版 Clustal Omega 编译时未开启 OpenMP，自动降级为单线程以免报错中断
                    onLogLine?("Clustal Omega was built without OpenMP; falling back to single-threaded execution.")
                    out = try await processRunner.run(
                        executablePath: exe,
                        arguments: baseArgs,
                        workDir: workDir,
                        onStderrLine: onLogLine
                    )
                }
            } else {
                out = try await processRunner.run(
                    executablePath: exe,
                    arguments: baseArgs,
                    workDir: workDir,
                    onStderrLine: onLogLine
                )
            }
            alignedFastaText = try String(contentsOf: outputURL, encoding: .utf8)
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .kalign:
            let exe = toolPaths.kalignPath
            guard !exe.isEmpty else { throw AlignmentRunnerError.toolNotConfigured("Kalign") }
            let args = ["-i", inputURL.path, "-o", outputURL.path, "-n", "\(effectiveThreads)"]
            let out = try await processRunner.run(
                executablePath: exe,
                arguments: args,
                workDir: workDir,
                onStderrLine: onLogLine
            )
            alignedFastaText = try String(contentsOf: outputURL, encoding: .utf8)
            commandLine = out.commandLine
            stderrLog = out.stderr

        case .builtInProgressive, .unaligned:
            return AlignmentResult.unalignedWorkspace(name: name, sequences: sequences)
        }

        let parsed = try FastaParser.parse(alignedFastaText)
        guard parsed.count == sequences.count else {
            throw AlignmentRunnerError.invalidOutput("Expected \(sequences.count) aligned sequences, got \(parsed.count).")
        }

        // 按输入顺序还原原始序列名称、描述与注释
        var alignedBySafeID: [String: String] = [:]
        for item in parsed {
            alignedBySafeID[item.name] = item.rawSequence
        }

        var restored: [SequenceRecord] = []
        restored.reserveCapacity(sequences.count)
        let expectedLen = parsed.first?.length ?? 0
        guard expectedLen > 0 else {
            throw AlignmentRunnerError.invalidOutput("Aligned sequence length is zero.")
        }

        for safeID in orderedSafeIDs {
            guard let original = idToOriginal[safeID],
                  let alignedSeq = alignedBySafeID[safeID] else {
                throw AlignmentRunnerError.invalidOutput("Missing aligned sequence for \(safeID).")
            }
            guard alignedSeq.count == expectedLen else {
                throw AlignmentRunnerError.invalidOutput("Inconsistent aligned length for \(original.name).")
            }
            restored.append(SequenceRecord(
                id: original.id,
                name: original.name,
                description: original.description,
                rawSequence: alignedSeq,
                type: original.type,
                features: original.features
            ))
        }

        let seqType = sequences.first?.type ?? .dna
        return AlignmentResult(
            name: name,
            engine: engine,
            sequenceType: seqType,
            sequences: restored,
            commandLine: commandLine,
            stderrLog: stderrLog
        )
    }
}
