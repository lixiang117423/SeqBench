import Foundation

/// 外部生信命令行工具路径配置
public struct ToolPaths: Codable, Equatable, Sendable {
    public var mafftPath: String
    public var musclePath: String
    public var clustaloPath: String
    public var kalignPath: String
    public var fastTreePath: String
    public var iqtreePath: String
    public var raxmlNGPath: String
    /// 本地 NCBI BLAST+ bin 目录（自动定位 blastn / blastp / blastx / tblastn / tblastx / makeblastdb）
    public var blastBinDir: String
    /// 本地 HMMER 3 bin 目录（自动定位 hmmsearch / hmmscan / hmmpress）
    public var hmmerBinDir: String
    /// 默认计算线程数（0 表示自动调用全部可用核心；>=1 表示固定线程数）
    public var threadCount: Int

    public init(
        mafftPath: String = "",
        musclePath: String = "",
        clustaloPath: String = "",
        kalignPath: String = "",
        fastTreePath: String = "",
        iqtreePath: String = "",
        raxmlNGPath: String = "",
        blastBinDir: String = "",
        hmmerBinDir: String = "",
        threadCount: Int = 0
    ) {
        self.mafftPath = mafftPath
        self.musclePath = musclePath
        self.clustaloPath = clustaloPath
        self.kalignPath = kalignPath
        self.fastTreePath = fastTreePath
        self.iqtreePath = iqtreePath
        self.raxmlNGPath = raxmlNGPath
        self.blastBinDir = blastBinDir
        self.hmmerBinDir = hmmerBinDir
        self.threadCount = max(0, threadCount)
    }

    private enum CodingKeys: String, CodingKey {
        case mafftPath, musclePath, clustaloPath, kalignPath, fastTreePath, iqtreePath, raxmlNGPath, blastBinDir, hmmerBinDir, threadCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mafftPath = try c.decodeIfPresent(String.self, forKey: .mafftPath) ?? ""
        self.musclePath = try c.decodeIfPresent(String.self, forKey: .musclePath) ?? ""
        self.clustaloPath = try c.decodeIfPresent(String.self, forKey: .clustaloPath) ?? ""
        self.kalignPath = try c.decodeIfPresent(String.self, forKey: .kalignPath) ?? ""
        self.fastTreePath = try c.decodeIfPresent(String.self, forKey: .fastTreePath) ?? ""
        self.iqtreePath = try c.decodeIfPresent(String.self, forKey: .iqtreePath) ?? ""
        self.raxmlNGPath = try c.decodeIfPresent(String.self, forKey: .raxmlNGPath) ?? ""
        self.blastBinDir = try c.decodeIfPresent(String.self, forKey: .blastBinDir) ?? ""
        self.hmmerBinDir = try c.decodeIfPresent(String.self, forKey: .hmmerBinDir) ?? ""
        self.threadCount = max(0, try c.decodeIfPresent(Int.self, forKey: .threadCount) ?? 0)
    }

    /// 解析指定 HMMER 子程序（如 hmmsearch / hmmscan / hmmpress）的完整可执行路径
    public func hmmerExecutablePath(for programName: String) -> String {
        let trimmed = hmmerBinDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        if !trimmed.isEmpty {
            let candidate = (trimmed as NSString).appendingPathComponent(programName)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
            if fm.isExecutableFile(atPath: trimmed) {
                let parent = (trimmed as NSString).deletingLastPathComponent
                let sibling = (parent as NSString).appendingPathComponent(programName)
                if fm.isExecutableFile(atPath: sibling) {
                    return sibling
                }
            }
        }
        return ToolDetector.findExecutable(candidates: [programName])
    }

    /// 解析指定 BLAST+ 子程序（如 blastn / blastp / makeblastdb）的完整可执行路径
    public func blastExecutablePath(for programName: String) -> String {
        let trimmed = blastBinDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        if !trimmed.isEmpty {
            let candidate = (trimmed as NSString).appendingPathComponent(programName)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
            // 允许用户直接填写了某个 blastn 可执行文件路径，自动取父目录
            if fm.isExecutableFile(atPath: trimmed) {
                let parent = (trimmed as NSString).deletingLastPathComponent
                let sibling = (parent as NSString).appendingPathComponent(programName)
                if fm.isExecutableFile(atPath: sibling) {
                    return sibling
                }
            }
        }
        return ToolDetector.findExecutable(candidates: [programName])
    }

    /// 默认推荐线程数：当前机器可用逻辑核心数的一半（至少 1）
    public static var defaultHalfThreadCount: Int {
        max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
    }

    /// 将配置值解析为实际运行线程数（0 自动映射为半数核心）
    public static func resolvedThreadCount(_ configured: Int) -> Int {
        configured > 0 ? configured : defaultHalfThreadCount
    }

    /// 本机可选线程数档位（0 = 自动半数核心，其余上限不超过当前 Mac 逻辑核心数）
    public static var availableThreadChoices: [Int] {
        let maxCores = max(1, ProcessInfo.processInfo.activeProcessorCount)
        let presets = [1, 2, 4, 6, 8, 12, 16, defaultHalfThreadCount, maxCores]
        var seen: Set<Int> = [0]
        var out: [Int] = [0]
        for v in presets.sorted() where v >= 1 && v <= maxCores {
            if seen.insert(v).inserted {
                out.append(v)
            }
        }
        return out
    }

    private static let defaultsKey = "SeqBench.ToolPaths.v1"

    public static func loadSavedOrDetect() -> ToolPaths {
        let detected = ToolDetector.autoDetectPaths()
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           var decoded = try? JSONDecoder().decode(ToolPaths.self, from: data) {
            // 优先使用随 App 打包的内嵌引擎；若旧路径缺失或指向旧 bundle/Homebrew 则自动切换至当前内嵌版本
            decoded.mafftPath = resolvePreferredPath(saved: decoded.mafftPath, detected: detected.mafftPath)
            decoded.musclePath = resolvePreferredPath(saved: decoded.musclePath, detected: detected.musclePath)
            decoded.clustaloPath = resolvePreferredPath(saved: decoded.clustaloPath, detected: detected.clustaloPath)
            decoded.kalignPath = resolvePreferredPath(saved: decoded.kalignPath, detected: detected.kalignPath)
            decoded.fastTreePath = resolvePreferredPath(saved: decoded.fastTreePath, detected: detected.fastTreePath)
            decoded.iqtreePath = resolvePreferredPath(saved: decoded.iqtreePath, detected: detected.iqtreePath)
            decoded.raxmlNGPath = resolvePreferredPath(saved: decoded.raxmlNGPath, detected: detected.raxmlNGPath)
            if decoded.blastBinDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !FileManager.default.isExecutableFile(atPath: decoded.blastExecutablePath(for: "blastn")) {
                decoded.blastBinDir = detected.blastBinDir
            }
            let detectedHMM = detected.hmmerExecutablePath(for: "hmmsearch")
            let savedHMM = decoded.hmmerExecutablePath(for: "hmmsearch")
            let preferredHMM = resolvePreferredPath(saved: savedHMM, detected: detectedHMM)
            if !preferredHMM.isEmpty {
                decoded.hmmerBinDir = (preferredHMM as NSString).deletingLastPathComponent
            }
            return decoded
        }
        return detected
    }

    private static func resolvePreferredPath(saved: String, detected: String) -> String {
        let fm = FileManager.default
        let isDetectedBundled = detected.contains("/Contents/Resources/Engines/")
        let isSavedRunnable = !saved.isEmpty && fm.isExecutableFile(atPath: saved)
        if isDetectedBundled {
            if !isSavedRunnable
                || saved.hasPrefix("/opt/homebrew/")
                || saved.hasPrefix("/usr/local/")
                || saved.contains("/Contents/Resources/Engines/") {
                return detected
            }
        }
        return isSavedRunnable ? saved : detected
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// 单个外部/内嵌工具探测状态
public struct ToolStatus: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let path: String
    public let isAvailable: Bool
    public let versionText: String
    public let isMuscleV5: Bool
    /// 是否来自 SeqBench.app 内嵌引擎目录（新机零依赖）
    public let isBundled: Bool

    public init(
        name: String,
        path: String,
        isAvailable: Bool,
        versionText: String,
        isMuscleV5: Bool = false,
        isBundled: Bool = false
    ) {
        self.name = name
        self.path = path
        self.isAvailable = isAvailable
        self.versionText = versionText
        self.isMuscleV5 = isMuscleV5
        self.isBundled = isBundled
    }
}

/// 自动探测 App 内嵌及本机生信 CLI 工具与版本
public enum ToolDetector {
    /// 返回 SeqBench.app 内嵌引擎 bin 目录（存在时排在搜索首位）
    public static func bundledEnginesBinDirectory() -> String? {
        let fm = FileManager.default
        if let resDir = Bundle.main.resourceURL?.appendingPathComponent("Engines/bin").path,
           fm.fileExists(atPath: resDir) {
            return resDir
        }
        let fallback = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Engines/bin").path
        if fm.fileExists(atPath: fallback) {
            return fallback
        }
        return nil
    }

    /// 返回内置示例 Pfam HMM 模型目录（.app/Contents/Resources/HMMProfiles 或开发态 Resources/HMMProfiles）
    public static func bundledHMMProfilesDirectory() -> String? {
        let fm = FileManager.default
        if let resDir = Bundle.main.resourceURL?.appendingPathComponent("HMMProfiles").path,
           fm.fileExists(atPath: resDir) {
            return resDir
        }
        let bundleFallback = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/HMMProfiles").path
        if fm.fileExists(atPath: bundleFallback) {
            return bundleFallback
        }
        let cwdFallback = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/HMMProfiles").path
        if fm.fileExists(atPath: cwdFallback) {
            return cwdFallback
        }
        return nil
    }

    /// 列出所有内置公共示例 .hmm 模型文件
    public static func bundledHMMProfileURLs() -> [URL] {
        guard let dir = bundledHMMProfilesDirectory() else { return [] }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        return entries
            .filter { $0.lowercased().hasSuffix(".hmm") }
            .sorted()
            .map { URL(fileURLWithPath: dir).appendingPathComponent($0) }
    }

    private static func candidateSearchDirs() -> [String] {
        var dirs: [String] = []
        if let bundled = bundledEnginesBinDirectory() {
            dirs.append(bundled)
        }
        dirs.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin"
        ])
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let condaRoots = [
            "\(home)/miniforge3",
            "\(home)/miniconda3",
            "\(home)/anaconda3"
        ]
        for root in condaRoots {
            let rootBin = "\(root)/bin"
            if fm.fileExists(atPath: rootBin) {
                dirs.append(rootBin)
            }
            let envsDir = "\(root)/envs"
            if let envNames = try? fm.contentsOfDirectory(atPath: envsDir) {
                for envName in envNames.sorted() {
                    let envBin = "\(envsDir)/\(envName)/bin"
                    if fm.fileExists(atPath: envBin) {
                        dirs.append(envBin)
                    }
                }
            }
        }
        return dirs
    }

    public static func findExecutable(candidates: [String]) -> String {
        let fm = FileManager.default
        for dir in candidateSearchDirs() {
            for bin in candidates {
                let full = (dir as NSString).appendingPathComponent(bin)
                if fm.isExecutableFile(atPath: full) {
                    return full
                }
            }
        }
        return ""
    }

    public static func autoDetectPaths() -> ToolPaths {
        let blastnFound = findExecutable(candidates: ["blastn"])
        let blastDir = blastnFound.isEmpty ? "" : (blastnFound as NSString).deletingLastPathComponent
        let hmmsearchFound = findExecutable(candidates: ["hmmsearch"])
        let hmmerDir = hmmsearchFound.isEmpty ? "" : (hmmsearchFound as NSString).deletingLastPathComponent
        return ToolPaths(
            mafftPath: findExecutable(candidates: ["mafft"]),
            musclePath: findExecutable(candidates: ["muscle"]),
            clustaloPath: findExecutable(candidates: ["clustalo"]),
            kalignPath: findExecutable(candidates: ["kalign", "kalign3"]),
            fastTreePath: findExecutable(candidates: ["FastTree", "fasttree"]),
            iqtreePath: findExecutable(candidates: ["iqtree3", "iqtree2", "iqtree"]),
            raxmlNGPath: findExecutable(candidates: ["raxml-ng"]),
            blastBinDir: blastDir,
            hmmerBinDir: hmmerDir
        )
    }

    /// 探测所有已配置工具的可用性与真实版本号
    public static func probeAll(paths: ToolPaths) -> [ToolStatus] {
        [
            probeTool(name: "MAFFT", path: paths.mafftPath, args: ["--version"]),
            probeTool(name: "MUSCLE", path: paths.musclePath, args: ["-version"]),
            probeTool(name: "Clustal Omega", path: paths.clustaloPath, args: ["--version"]),
            probeTool(name: "Kalign", path: paths.kalignPath, args: ["--version"]),
            probeTool(name: "FastTree", path: paths.fastTreePath, args: ["-help"]),
            probeTool(name: "IQ-TREE", path: paths.iqtreePath, args: ["--version"]),
            probeTool(name: "RAxML-NG", path: paths.raxmlNGPath, args: ["--version"]),
            probeTool(name: "HMMER", path: paths.hmmerExecutablePath(for: "hmmsearch"), args: ["-h"]),
            probeTool(name: "BLAST+", path: paths.blastExecutablePath(for: "blastn"), args: ["-version"])
        ]
    }

    public static func probeTool(name: String, path: String, args: [String]) -> ToolStatus {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, FileManager.default.isExecutableFile(atPath: trimmed) else {
            return ToolStatus(
                name: name,
                path: trimmed,
                isAvailable: false,
                versionText: "Not installed or path not executable",
                isMuscleV5: false
            )
        }

        let output = runQuickVersionCheck(executable: trimmed, arguments: args)
        let lines = (output.stdout + "\n" + output.stderr)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let combined: String
        if name == "HMMER", let verLine = lines.first(where: { $0.contains("HMMER") }) {
            combined = verLine.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        } else {
            combined = lines.first ?? "Available"
        }

        let lower = combined.lowercased()
        let isV5 = (name == "MUSCLE") && (lower.contains("muscle 5") || lower.contains("v5.") || lower.contains("5."))
        let bundled = trimmed.contains("/Contents/Resources/Engines/")

        return ToolStatus(
            name: name,
            path: trimmed,
            isAvailable: true,
            versionText: combined,
            isMuscleV5: isV5,
            isBundled: bundled
        )
    }

    private static func runQuickVersionCheck(executable: String, arguments: [String]) -> (stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        let exeURL = URL(fileURLWithPath: executable)
        let mafftLibexec = exeURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("libexec/mafft").path
        if FileManager.default.fileExists(atPath: mafftLibexec) {
            env["MAFFT_BINARIES"] = mafftLibexec
        }
        let tmpBase = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("tmp/seqbench", isDirectory: true).path
        try? FileManager.default.createDirectory(atPath: tmpBase, withIntermediateDirectories: true)
        env["TMPDIR"] = tmpBase
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        do {
            try process.run()
        } catch {
            return ("", error.localizedDescription)
        }

        // 最多等待 5 秒防止卡死
        let deadline = Date().addingTimeInterval(5.0)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
        }
        group.wait()

        return (
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
