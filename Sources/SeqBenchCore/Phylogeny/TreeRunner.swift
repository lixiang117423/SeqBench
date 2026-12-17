import Foundation

public enum TreeRunnerError: LocalizedError {
    case toolNotConfigured(String)
    case outputTreeMissing(String)

    public var errorDescription: String? {
        switch self {
        case .toolNotConfigured(let name):
            return "\(name) executable path is not configured or not found. Check Settings."
        case .outputTreeMissing(let path):
            return "Expected output tree file was not generated at \(path)."
        }
    }
}

/// 系统发育建树调度器（内置 NJ / BioNJ / UPGMA / WPGMA / MP + 本机 FastTree / IQ-TREE / RAxML-NG）
public final class TreeRunner {
    private let processRunner = ProcessRunner()

    public init() {}

    public func cancel() {
        processRunner.cancel()
    }

    public func run(
        alignment: AlignmentResult,
        name: String,
        method: TreeMethod,
        distanceModel: DistanceModel = .pDistance,
        fastTreeModel: FastTreeModel = .auto,
        bootstrapReplicates: Int = 100,
        toolPaths: ToolPaths,
        threads: Int = 0,
        onLogLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> TreeResult {
        switch method {
        case .nj, .bionj, .upgma, .wpgma:
            onLogLine?("Building \(method.rawValue) tree (\(distanceModel.rawValue), bootstrap: \(bootstrapReplicates))...")
            let root = try await Task.detached(priority: .userInitiated) {
                try NeighborJoining.buildDistanceTree(
                    alignment: alignment,
                    method: method,
                    model: distanceModel,
                    bootstrapReplicates: bootstrapReplicates
                ) { progress in
                    onLogLine?(String(format: "Bootstrap progress: %.0f%%", progress * 100))
                }
            }.value
            let newick = NewickSerializer.serialize(root)
            return TreeResult(
                name: name,
                method: method,
                sourceAlignmentID: alignment.id,
                root: root,
                originalRoot: root,
                newick: newick,
                commandLine: "Built-in \(method.shortSuffix) (\(distanceModel.rawValue), bootstrap=\(bootstrapReplicates))",
                stderrLog: "Completed successfully."
            )

        case .maximumParsimony:
            onLogLine?("Building Maximum Parsimony tree (Fitch + NNI, bootstrap: \(bootstrapReplicates))...")
            let root = try await Task.detached(priority: .userInitiated) {
                try MaximumParsimony.buildTree(
                    alignment: alignment,
                    bootstrapReplicates: bootstrapReplicates
                ) { progress in
                    onLogLine?(String(format: "Bootstrap progress: %.0f%%", progress * 100))
                }
            }.value
            let newick = NewickSerializer.serialize(root)
            return TreeResult(
                name: name,
                method: .maximumParsimony,
                sourceAlignmentID: alignment.id,
                root: root,
                originalRoot: root,
                newick: newick,
                commandLine: "Built-in Maximum Parsimony (Fitch + Stepwise Addition + NNI, bootstrap=\(bootstrapReplicates))",
                stderrLog: "Completed successfully."
            )

        case .fastTree:
            let exe = toolPaths.fastTreePath
            guard !exe.isEmpty else { throw TreeRunnerError.toolNotConfigured("FastTree") }
            let effectiveThreads = ToolPaths.resolvedThreadCount(threads)
            let extraEnv: [String: String] = ["OMP_NUM_THREADS": "\(effectiveThreads)"]
            return try await runExternalTreeTool(
                alignment: alignment,
                name: name,
                method: .fastTree,
                executable: exe,
                extraEnvironment: extraEnv,
                buildArgs: { inputURL, workDir in
                    let outURL = workDir.appendingPathComponent("tree.nwk")
                    var args: [String] = []
                    if alignment.sequenceType.isNucleic {
                        switch fastTreeModel {
                        case .jcCat:
                            args.append("-nt")
                        default:
                            args.append(contentsOf: ["-nt", "-gtr"])
                        }
                    } else {
                        switch fastTreeModel {
                        case .lgCat:
                            args.append("-lg")
                        case .wagCat:
                            args.append("-wag")
                        default:
                            break // FastTree 默认 JTT+CAT
                        }
                    }
                    args.append(contentsOf: ["-out", outURL.path, inputURL.path])
                    return (args, [outURL])
                },
                onLogLine: onLogLine
            )

        case .iqtree:
            let exe = toolPaths.iqtreePath
            guard !exe.isEmpty else { throw TreeRunnerError.toolNotConfigured("IQ-TREE") }
            let status = ToolDetector.probeTool(name: "IQ-TREE", path: exe, args: ["--version"])
            let isSingleCore = status.versionText.lowercased().contains("single-core")
            return try await runExternalTreeTool(
                alignment: alignment,
                name: name,
                method: .iqtree,
                executable: exe,
                buildArgs: { inputURL, workDir in
                    let prefix = workDir.appendingPathComponent("iqrun").path
                    let outURL = workDir.appendingPathComponent("iqrun.treefile")
                    var args = ["-s", inputURL.path, "-m", "MFP", "--prefix", prefix]
                    if alignment.sequences.count >= 4 {
                        args.append(contentsOf: ["-B", "1000"])
                    }
                    if !isSingleCore {
                        let effectiveThreads = ToolPaths.resolvedThreadCount(threads)
                        args.append(contentsOf: ["-T", "\(effectiveThreads)"])
                    }
                    return (args, [outURL])
                },
                onLogLine: onLogLine
            )

        case .raxmlNG:
            let exe = toolPaths.raxmlNGPath
            guard !exe.isEmpty else { throw TreeRunnerError.toolNotConfigured("RAxML-NG") }
            let threadArg = "\(ToolPaths.resolvedThreadCount(threads))"
            return try await runExternalTreeTool(
                alignment: alignment,
                name: name,
                method: .raxmlNG,
                executable: exe,
                buildArgs: { inputURL, workDir in
                    let prefix = workDir.appendingPathComponent("raxmlrun").path
                    let model = alignment.sequenceType.isNucleic ? "GTR+G" : "LG+G"
                    let supportURL = workDir.appendingPathComponent("raxmlrun.raxml.support")
                    let bestTreeURL = workDir.appendingPathComponent("raxmlrun.raxml.bestTree")
                    var args: [String] = []
                    if bootstrapReplicates > 0 && alignment.sequences.count >= 4 {
                        args.append(contentsOf: [
                            "--all",
                            "--msa", inputURL.path,
                            "--model", model,
                            "--prefix", prefix,
                            "--bs-trees", "\(max(50, bootstrapReplicates))",
                            "--threads", threadArg,
                            "--redo"
                        ])
                        return (args, [supportURL, bestTreeURL])
                    } else {
                        args.append(contentsOf: [
                            "--msa", inputURL.path,
                            "--model", model,
                            "--prefix", prefix,
                            "--threads", threadArg,
                            "--redo"
                        ])
                        return (args, [bestTreeURL])
                    }
                },
                onLogLine: onLogLine
            )
        }
    }

    private func runExternalTreeTool(
        alignment: AlignmentResult,
        name: String,
        method: TreeMethod,
        executable: String,
        extraEnvironment: [String: String] = [:],
        buildArgs: (URL, URL) -> ([String], [URL]),
        onLogLine: (@Sendable (String) -> Void)?
    ) async throws -> TreeResult {
        guard alignment.sequences.count >= 3 else {
            throw PhylogenyError.insufficientTaxa
        }

        let workDir = try ProcessRunner.makeRunDirectory(prefix: "tree")
        let inputURL = workDir.appendingPathComponent("aligned.fasta")

        // 安全短 ID 映射，防止特殊字符破坏 Newick
        var safeToOriginal: [String: String] = [:]
        var sanitized: [SequenceRecord] = []
        for (idx, seq) in alignment.sequences.enumerated() {
            let safeID = String(format: "TAX_%04d", idx + 1)
            safeToOriginal[safeID] = seq.name
            sanitized.append(SequenceRecord(name: safeID, rawSequence: seq.rawSequence, type: seq.type))
        }

        let fasta = FastaParser.format(sanitized, lineWidth: 80)
        try fasta.write(to: inputURL, atomically: true, encoding: .utf8)

        let (args, candidateTreeURLs) = buildArgs(inputURL, workDir)
        let output = try await processRunner.run(
            executablePath: executable,
            arguments: args,
            workDir: workDir,
            extraEnvironment: extraEnvironment,
            onStderrLine: onLogLine
        )

        guard let treeFileURL = candidateTreeURLs.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            let expected = candidateTreeURLs.first?.path ?? workDir.path
            throw TreeRunnerError.outputTreeMissing(expected)
        }

        let rawNewick = try String(contentsOf: treeFileURL, encoding: .utf8)
        let parsed = try NewickParser.parse(rawNewick)
        let restored = parsed.renamingLeaves(using: safeToOriginal)
        let rooted = TreeOperations.ladderize(TreeOperations.midpointRoot(restored), ascending: false)
        let finalNewick = NewickSerializer.serialize(rooted)

        return TreeResult(
            name: name,
            method: method,
            sourceAlignmentID: alignment.id,
            root: rooted,
            originalRoot: restored,
            newick: finalNewick,
            commandLine: output.commandLine,
            stderrLog: output.stderr
        )
    }
}
