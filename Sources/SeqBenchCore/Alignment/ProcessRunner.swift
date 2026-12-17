import Foundation

public enum ProcessRunnerError: LocalizedError {
    case executableNotFound(String)
    case nonZeroExit(code: Int32, stderr: String, command: String)
    case cancelled
    case scratchDirectoryFailed(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Executable not found or not runnable: \(path)"
        case .nonZeroExit(let code, let stderr, let command):
            let tail = stderr.split(separator: "\n").suffix(8).joined(separator: "\n")
            return "Command exited with status \(code): \(command)\n\(tail)"
        case .cancelled:
            return "The operation was cancelled by the user."
        case .scratchDirectoryFailed(let msg):
            return "Failed to prepare scratch directory: \(msg)"
        }
    }
}

public struct ProcessOutput: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let commandLine: String
    public let workDir: URL
}

/// 安全的异步外部命令执行器（工作目录位于 ~/tmp/seqbench，绝不写入 /tmp）
public final class ProcessRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private var isCancelled = false

    public init() {}

    /// 创建位于用户 ~/tmp/seqbench/ 下的独立运行目录
    public static func makeRunDirectory(prefix: String = "run") throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let base = home.appendingPathComponent("tmp/seqbench", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let folderName = "\(prefix)_\(formatter.string(from: Date()))_\(UUID().uuidString.prefix(6))"
        let runDir = base.appendingPathComponent(folderName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)
            return runDir
        } catch {
            throw ProcessRunnerError.scratchDirectoryFailed(error.localizedDescription)
        }
    }

    public func cancel() {
        lock.lock()
        isCancelled = true
        let proc = activeProcess
        lock.unlock()
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
    }

    public func run(
        executablePath: String,
        arguments: [String],
        workDir: URL,
        extraEnvironment: [String: String] = [:],
        onStderrLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessOutput {
        guard !executablePath.isEmpty, FileManager.default.isExecutableFile(atPath: executablePath) else {
            throw ProcessRunnerError.executableNotFound(executablePath)
        }

        let cmdString = ([executablePath] + arguments).map { arg in
            arg.contains(" ") ? "\"\(arg)\"" : arg
        }.joined(separator: " ")

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments
                process.currentDirectoryURL = workDir

                // 显式将 TMPDIR 指向 ~/tmp/seqbench，避免子进程（如 MAFFT）写入系统 /tmp
                var env = ProcessInfo.processInfo.environment
                env["TMPDIR"] = workDir.path
                env["TMP"] = workDir.path
                env["TEMP"] = workDir.path
                let exeURL = URL(fileURLWithPath: executablePath)
                let exeDir = exeURL.deletingLastPathComponent().path
                let bundledMafftLibexec = exeURL
                    .deletingLastPathComponent()
                    .deletingLastPathComponent()
                    .appendingPathComponent("libexec/mafft").path
                if FileManager.default.fileExists(atPath: bundledMafftLibexec) {
                    env["MAFFT_BINARIES"] = bundledMafftLibexec
                }
                let basePath = "\(exeDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
                env["PATH"] = basePath + ":" + (env["PATH"] ?? "")
                for (k, v) in extraEnvironment {
                    env[k] = v
                }
                process.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                self.lock.lock()
                if self.isCancelled {
                    self.lock.unlock()
                    continuation.resume(throwing: ProcessRunnerError.cancelled)
                    return
                }
                self.activeProcess = process
                self.lock.unlock()

                let stdoutAccumulator = DataAccumulator()
                let stderrAccumulator = DataAccumulator()
                let readGroup = DispatchGroup()

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let handle = outPipe.fileHandleForReading
                    while true {
                        let chunk = handle.availableData
                        if chunk.isEmpty { break }
                        stdoutAccumulator.append(chunk)
                    }
                    readGroup.leave()
                }

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let handle = errPipe.fileHandleForReading
                    var lineBuffer = ""
                    while true {
                        let chunk = handle.availableData
                        if chunk.isEmpty { break }
                        stderrAccumulator.append(chunk)
                        if let text = String(data: chunk, encoding: .utf8), let callback = onStderrLine {
                            lineBuffer.append(text)
                            while let nl = lineBuffer.firstIndex(of: "\n") {
                                let line = String(lineBuffer[..<nl])
                                lineBuffer = String(lineBuffer[lineBuffer.index(after: nl)...])
                                callback(line)
                            }
                        }
                    }
                    if !lineBuffer.isEmpty, let callback = onStderrLine {
                        callback(lineBuffer)
                    }
                    readGroup.leave()
                }

                do {
                    try process.run()
                    process.waitUntilExit()
                    readGroup.wait()
                } catch {
                    self.lock.lock()
                    self.activeProcess = nil
                    self.lock.unlock()
                    continuation.resume(throwing: error)
                    return
                }

                self.lock.lock()
                let cancelled = self.isCancelled
                self.activeProcess = nil
                self.lock.unlock()

                if cancelled {
                    continuation.resume(throwing: ProcessRunnerError.cancelled)
                    return
                }

                let stdoutStr = String(data: stdoutAccumulator.snapshot(), encoding: .utf8) ?? ""
                let stderrStr = String(data: stderrAccumulator.snapshot(), encoding: .utf8) ?? ""

                if process.terminationStatus != 0 {
                    continuation.resume(throwing: ProcessRunnerError.nonZeroExit(
                        code: process.terminationStatus,
                        stderr: stderrStr,
                        command: cmdString
                    ))
                    return
                }

                continuation.resume(returning: ProcessOutput(
                    exitCode: process.terminationStatus,
                    stdout: stdoutStr,
                    stderr: stderrStr,
                    commandLine: cmdString,
                    workDir: workDir
                ))
            }
        }
    }
}

private final class DataAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
