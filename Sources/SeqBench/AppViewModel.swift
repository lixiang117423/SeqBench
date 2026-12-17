import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import SeqBenchCore

/// 侧边栏当前选中的工作区对象
public enum SidebarSelection: Hashable {
    case welcome
    case sequence(UUID)
    case alignment(UUID)
    case tree(UUID)
}

/// 全局应用状态与业务调度控制器
@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var language: AppLanguage = AppLanguage.loadSaved() {
        didSet { language.save() }
    }
    @Published public var sequences: [SequenceRecord] = []
    @Published public var alignments: [AlignmentResult] = []
    @Published public var trees: [TreeResult] = []
    @Published public var selection: SidebarSelection = .welcome
    @Published public var activeAlignmentTab: AlignmentWorkspaceTab = .editor

    @Published public var showInspector: Bool = true
    @Published public var showFileSidebar: Bool = true
    @Published public var showPasteSheet: Bool = false
    @Published public var showAlignSheet: Bool = false
    @Published public var showTreeSheet: Bool = false
    @Published public var alignSheetPreselectedIDs: Set<UUID> = []
    @Published public var treeSheetSourceAlignmentID: UUID?
    @Published public var appendTargetAlignmentID: UUID?

    // 共享左侧检查器状态（支持原生 NavigationSplitView 左侧折叠栏与各工作区联动）
    @Published var alignmentConfig = AlignmentViewConfig()
    @Published var alignmentDisplayMode: AlignmentDisplayMode = .original
    @Published var alignmentGeneticCode: GeneticCodeTable = .standard
    @Published var sequenceConfig = SequenceViewConfig()
    @Published var sequenceMinORFLength: Int = 30
    @Published var sequenceSelectionRange: ClosedRange<Int>? = nil
    @Published var sequenceScrollToPosition: Int? = nil
    @Published var sequenceORFs: [ORFRange] = []
    @Published var treeRenderOptions = TreeRenderOptions()

    @Published public var toolPaths: ToolPaths
    @Published public var toolStatuses: [ToolStatus] = []

    // 后台异步任务状态
    @Published public var isRunningJob: Bool = false
    @Published public var jobTitle: String = ""
    @Published public var jobLogLines: [String] = []

    @Published public var alertMessage: String?
    @Published public var showAlert: Bool = false

    private var activeAlignmentRunner: AlignmentRunner?
    private var activeTreeRunner: TreeRunner?
    private var activeTask: Task<Void, Never>?
    /// 已打开文件的规范路径 → 对应侧边栏对象（防止同一文件被重复导入展示多次）
    private var openedFileSelections: [String: SidebarSelection] = [:]

    public init() {
        let paths = ToolPaths.loadSavedOrDetect()
        self.toolPaths = paths
        refreshToolStatuses()
    }

    public func t(_ zh: String, _ en: String) -> String {
        language.t(zh, en)
    }

    public func recomputeSequenceORFs(for record: SequenceRecord) {
        guard record.type.isNucleic else {
            sequenceORFs = []
            return
        }
        sequenceORFs = TranslationEngine.findORFs(
            record.rawSequence,
            minAminoAcids: sequenceMinORFLength,
            bothStrands: true,
            table: sequenceConfig.geneticCode
        )
    }

    public func toggleLanguage() {
        language = (language == .zhHans) ? .en : .zhHans
    }

    // MARK: - 外部工具探测

    public func toolStatus(named name: String) -> ToolStatus? {
        toolStatuses.first { $0.name == name }
    }

    public func isToolAvailable(_ name: String) -> Bool {
        toolStatus(named: name)?.isAvailable == true
    }

    public func refreshToolStatuses() {
        let current = toolPaths
        Task.detached(priority: .utility) {
            let statuses = ToolDetector.probeAll(paths: current)
            await MainActor.run {
                self.toolStatuses = statuses
            }
        }
    }

    public func autoDetectTools() {
        toolPaths = ToolDetector.autoDetectPaths()
        toolPaths.save()
        refreshToolStatuses()
    }

    public func saveToolPaths() {
        toolPaths.save()
        refreshToolStatuses()
    }

    // MARK: - 导入与示例数据（多序列文件直接打开进入 MacVector Editor 网格）

    public func openFilesPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.title = t("打开序列或进化树文件", "Open Sequence or Tree Files")
        panel.message = t("支持 FASTA (.fa, .fasta, .fna, .faa)、GenBank (.gb, .gbk) 或 Newick (.nwk) 文件。", "Select FASTA (.fa, .fasta, .fna, .faa), GenBank (.gb, .gbk), or Newick (.nwk) files.")
        if panel.runModal() == .OK {
            importFiles(panel.urls)
        }
    }

    public func openAppendFilesPanel(for alignmentID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.title = t("向当前工作区追加序列", "Add Sequences to Workspace")
        if panel.runModal() == .OK {
            var added: [SequenceRecord] = []
            for url in panel.urls {
                do {
                    let recs = try SequenceFileLoader.load(from: url)
                    added.append(contentsOf: recs)
                } catch {
                    presentError("Failed to import \(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            if !added.isEmpty {
                appendSequences(to: alignmentID, records: added)
            }
        }
    }

    public func openAppendPasteSheet(for alignmentID: UUID) {
        appendTargetAlignmentID = alignmentID
        showPasteSheet = true
    }

    private func canonicalFileKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func selectionExists(_ sel: SidebarSelection) -> Bool {
        switch sel {
        case .welcome:
            return false
        case .sequence(let id):
            return sequence(for: id) != nil
        case .alignment(let id):
            return alignment(for: id) != nil
        case .tree(let id):
            return tree(for: id) != nil
        }
    }

    public func importFiles(_ urls: [URL]) {
        // 先按规范路径去重，并分离“已打开”与“新打开”文件
        var seenKeys: Set<String> = []
        var alreadyOpenSelections: [SidebarSelection] = []
        var newURLs: [(key: String, url: URL)] = []

        for url in urls {
            let key = canonicalFileKey(url)
            guard seenKeys.insert(key).inserted else { continue }
            if let existing = openedFileSelections[key], selectionExists(existing) {
                alreadyOpenSelections.append(existing)
            } else {
                openedFileSelections.removeValue(forKey: key)
                newURLs.append((key: key, url: url))
            }
        }

        if newURLs.isEmpty {
            if let existing = alreadyOpenSelections.last {
                if case .alignment = existing {
                    activeAlignmentTab = .editor
                }
                selection = existing
            }
            return
        }

        var importedSeqs: [SequenceRecord] = []
        var importedSeqFileKeys: [String] = []
        var importedTrees: [(key: String, tree: TreeResult)] = []
        var workspaceName = "MultiSeq_\(alignments.count + 1)"

        for item in newURLs {
            let url = item.url
            let ext = url.pathExtension.lowercased()
            if ext == "nwk" || ext == "newick" || ext == "tree" || ext == "treefile" {
                do {
                    let text = try String(contentsOf: url, encoding: .utf8)
                    let root = try NewickParser.parse(text)
                    let tree = TreeResult(
                        name: url.deletingPathExtension().lastPathComponent,
                        method: .fastTree,
                        root: root,
                        originalRoot: root,
                        newick: text
                    )
                    importedTrees.append((key: item.key, tree: tree))
                } catch {
                    presentError("Failed to parse Newick file \(url.lastPathComponent): \(error.localizedDescription)")
                }
            } else {
                do {
                    let recs = try SequenceFileLoader.load(from: url)
                    if !recs.isEmpty {
                        if importedSeqs.isEmpty {
                            workspaceName = url.deletingPathExtension().lastPathComponent
                        }
                        importedSeqs.append(contentsOf: recs)
                        importedSeqFileKeys.append(item.key)
                    }
                } catch {
                    presentError("Failed to import \(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        if !importedSeqs.isEmpty {
            sequences.append(contentsOf: importedSeqs)
            if importedSeqs.count >= 2 {
                let ws = AlignmentResult.unalignedWorkspace(name: workspaceName, sequences: importedSeqs)
                alignments.append(ws)
                activeAlignmentTab = .editor
                let targetSel = SidebarSelection.alignment(ws.id)
                selection = targetSel
                for key in importedSeqFileKeys {
                    openedFileSelections[key] = targetSel
                }
            } else if let first = importedSeqs.first {
                let targetSel = SidebarSelection.sequence(first.id)
                selection = targetSel
                for key in importedSeqFileKeys {
                    openedFileSelections[key] = targetSel
                }
            }
        }
        if !importedTrees.isEmpty {
            for entry in importedTrees {
                trees.append(entry.tree)
                openedFileSelections[entry.key] = .tree(entry.tree.id)
            }
            if importedSeqs.isEmpty, let firstTree = importedTrees.first?.tree {
                selection = .tree(firstTree.id)
            }
        }
    }

    public func importPastedText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let targetID = appendTargetAlignmentID {
            appendTargetAlignmentID = nil
            do {
                let recs = try SequenceFileLoader.load(text: trimmed)
                appendSequences(to: targetID, records: recs)
            } catch {
                presentError(error.localizedDescription)
            }
            return
        }

        if trimmed.hasPrefix("(") && trimmed.hasSuffix(";") {
            do {
                let root = try NewickParser.parse(trimmed)
                let tree = TreeResult(name: "Pasted_Tree_\(trees.count + 1)", method: .nj, root: root, originalRoot: root, newick: trimmed)
                trees.append(tree)
                selection = .tree(tree.id)
                return
            } catch {
                // 回退至序列解析
            }
        }

        do {
            let recs = try SequenceFileLoader.load(text: trimmed)
            sequences.append(contentsOf: recs)
            if recs.count >= 2 {
                let ws = AlignmentResult.unalignedWorkspace(name: "Pasted_Seqs_\(alignments.count + 1)", sequences: recs)
                alignments.append(ws)
                activeAlignmentTab = .editor
                selection = .alignment(ws.id)
            } else if let first = recs.first {
                selection = .sequence(first.id)
            }
        } catch {
            presentError(error.localizedDescription)
        }
    }

    public func loadDemoDataset(protein: Bool = false) {
        let demo = protein ? SampleData.demoProteinSequences() : SampleData.demoDNASequences()
        sequences.append(contentsOf: demo)
        let name = protein ? "Demo_Protein_6seqs" : "Demo_DNA_8seqs"
        let ws = AlignmentResult.unalignedWorkspace(name: name, sequences: demo)
        alignments.append(ws)
        activeAlignmentTab = .editor
        selection = .alignment(ws.id)
    }

    public func appendSequences(to alignmentID: UUID, records: [SequenceRecord]) {
        guard let idx = alignments.firstIndex(where: { $0.id == alignmentID }), !records.isEmpty else { return }
        sequences.append(contentsOf: records)
        let combined = alignments[idx].sequences + records
        let updated = AlignmentResult.unalignedWorkspace(
            id: alignments[idx].id,
            name: alignments[idx].name,
            sequences: combined
        )
        alignments[idx] = updated
    }

    // MARK: - 序列常用操作

    public func sequence(for id: UUID) -> SequenceRecord? {
        sequences.first { $0.id == id }
    }

    public func alignment(for id: UUID) -> AlignmentResult? {
        alignments.first { $0.id == id }
    }

    public func tree(for id: UUID) -> TreeResult? {
        trees.first { $0.id == id }
    }

    public func latestTree(for alignmentID: UUID) -> TreeResult? {
        trees.last { $0.sourceAlignmentID == alignmentID }
    }

    public func createReverseComplement(of id: UUID) {
        guard let rec = sequence(for: id), rec.type.isNucleic else { return }
        let rcSeq = TranslationEngine.reverseComplement(rec.rawSequence)
        let newRec = SequenceRecord(
            name: "\(rec.name)_RC",
            description: "Reverse complement of \(rec.name)",
            rawSequence: rcSeq,
            type: rec.type
        )
        sequences.append(newRec)
        selection = .sequence(newRec.id)
    }

    public func createTranslatedProtein(of id: UUID, frame: Int = 1, table: GeneticCodeTable = .standard) {
        guard let rec = sequence(for: id), rec.type.isNucleic else { return }
        let aa = TranslationEngine.translateString(rec.rawSequence, frame: frame, table: table)
        guard !aa.isEmpty else { return }
        let frameTag = frame > 0 ? "F+\(frame)" : "F\(frame)"
        let newRec = SequenceRecord(
            name: "\(rec.name)_\(frameTag)_aa",
            description: "Translated from \(rec.name) (Frame \(frameTag), \(table.displayName))",
            rawSequence: aa,
            type: .protein
        )
        sequences.append(newRec)
        selection = .sequence(newRec.id)
    }

    public func removeSequence(id: UUID) {
        sequences.removeAll { $0.id == id }
        openedFileSelections = openedFileSelections.filter { $0.value != .sequence(id) }
        if selection == .sequence(id) {
            selection = alignments.first.map { .alignment($0.id) } ?? sequences.first.map { .sequence($0.id) } ?? .welcome
        }
    }

    public func removeAlignment(id: UUID) {
        alignments.removeAll { $0.id == id }
        openedFileSelections = openedFileSelections.filter { $0.value != .alignment(id) }
        if selection == .alignment(id) {
            selection = alignments.first.map { .alignment($0.id) } ?? sequences.first.map { .sequence($0.id) } ?? .welcome
        }
    }

    public func removeTree(id: UUID) {
        trees.removeAll { $0.id == id }
        openedFileSelections = openedFileSelections.filter { $0.value != .tree(id) }
        if selection == .tree(id) {
            selection = trees.first.map { .tree($0.id) } ?? alignments.first.map { .alignment($0.id) } ?? .welcome
        }
    }

    // MARK: - 发起比对与建树（支持原地更新与同窗联动）

    public func openAlignmentDialog(preselected: Set<UUID>? = nil) {
        if let pre = preselected, !pre.isEmpty {
            alignSheetPreselectedIDs = pre
        } else {
            alignSheetPreselectedIDs = Set(sequences.map(\.id))
        }
        showAlignSheet = true
    }

    public func openTreeDialog(sourceAlignmentID: UUID? = nil) {
        treeSheetSourceAlignmentID = sourceAlignmentID ?? alignments.last?.id
        showTreeSheet = true
    }

    /// 在当前多序列工作集内原地执行比对并直接刷新 Editor 网格
    public func alignInPlace(alignmentID: UUID, engine: AlignmentEngine, threads: Int? = nil) {
        guard let idx = alignments.firstIndex(where: { $0.id == alignmentID }) else { return }
        let target = alignments[idx]
        guard target.sequences.count >= 2 else {
            presentError("At least 2 sequences are required for alignment.")
            return
        }

        let runner = AlignmentRunner()
        activeAlignmentRunner = runner
        isRunningJob = true
        let resolvedThreads = threads ?? toolPaths.threadCount
        jobTitle = t("正在使用 \(engine.localizedName(language)) 比对 \(target.sequences.count) 条序列...", "Aligning \(target.sequences.count) sequences with \(engine.rawValue)...")
        jobLogLines = [t("正在对 \(target.name) 原地运行 \(engine.localizedName(language))...", "Running \(engine.rawValue) in place on \(target.name)...")]

        let paths = toolPaths
        activeTask = Task {
            do {
                let fresh = try await runner.run(
                    sequences: target.sequences,
                    name: target.name,
                    engine: engine,
                    toolPaths: paths,
                    threads: resolvedThreads
                ) { line in
                    Task { @MainActor in
                        self.appendJobLog(line)
                    }
                }
                let replaced = AlignmentResult(
                    id: target.id,
                    name: target.name,
                    engine: fresh.engine,
                    createdAt: Date(),
                    sequenceType: fresh.sequenceType,
                    sequences: fresh.sequences,
                    commandLine: fresh.commandLine,
                    stderrLog: fresh.stderrLog
                )
                if let liveIdx = self.alignments.firstIndex(where: { $0.id == alignmentID }) {
                    self.alignments[liveIdx] = replaced
                }
                self.activeAlignmentTab = .editor
                self.selection = .alignment(target.id)
                self.finishJob()
            } catch {
                self.finishJob()
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    public func runAlignment(selectedIDs: [UUID], name: String, engine: AlignmentEngine, threads: Int? = nil) {
        let selectedSeqs = sequences.filter { selectedIDs.contains($0.id) }
        guard selectedSeqs.count >= 2 else {
            presentError("Please select at least 2 sequences to align.")
            return
        }

        let runner = AlignmentRunner()
        activeAlignmentRunner = runner
        isRunningJob = true
        let resolvedThreads = threads ?? toolPaths.threadCount
        jobTitle = t("正在使用 \(engine.localizedName(language)) 比对 \(selectedSeqs.count) 条序列...", "Aligning \(selectedSeqs.count) sequences with \(engine.rawValue)...")
        jobLogLines = [t("启动 \(engine.localizedName(language))...", "Starting \(engine.rawValue)...")]

        let paths = toolPaths
        activeTask = Task {
            do {
                let result = try await runner.run(
                    sequences: selectedSeqs,
                    name: name.isEmpty ? "Alignment_\(alignments.count + 1)" : name,
                    engine: engine,
                    toolPaths: paths,
                    threads: resolvedThreads
                ) { line in
                    Task { @MainActor in
                        self.appendJobLog(line)
                    }
                }
                self.alignments.append(result)
                self.activeAlignmentTab = .editor
                self.selection = .alignment(result.id)
                self.finishJob()
            } catch {
                self.finishJob()
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    /// 在当前比对工作区内一键建树并自动切到同窗 Tree 标签页
    public func runQuickTree(
        for alignmentID: UUID,
        method: TreeMethod,
        model: DistanceModel,
        fastTreeModel: FastTreeModel = .auto,
        bootstrap: Int,
        threads: Int? = nil
    ) {
        guard let aln = alignment(for: alignmentID) else { return }
        let treeName = "\(aln.name)_\(method.shortSuffix)"
        runTree(
            alignmentID: alignmentID,
            name: treeName,
            method: method,
            distanceModel: model,
            fastTreeModel: fastTreeModel,
            bootstrapReplicates: bootstrap,
            threads: threads,
            stayInAlignmentTab: true
        )
    }

    public func runTree(
        alignmentID: UUID,
        name: String,
        method: TreeMethod,
        distanceModel: DistanceModel,
        fastTreeModel: FastTreeModel = .auto,
        bootstrapReplicates: Int,
        threads: Int? = nil,
        stayInAlignmentTab: Bool = false
    ) {
        guard let aln = alignment(for: alignmentID) else {
            presentError("Please select a valid alignment first.")
            return
        }

        let runner = TreeRunner()
        activeTreeRunner = runner
        isRunningJob = true
        let resolvedThreads = threads ?? toolPaths.threadCount
        jobTitle = t("正在使用 \(method.localizedName(language)) 构建系统发育树...", "Building tree with \(method.rawValue)...")
        jobLogLines = [t("开始基于 \(aln.sequences.count) 条序列构建进化树...", "Starting \(method.rawValue) on \(aln.sequences.count) taxa...")]

        let paths = toolPaths
        activeTask = Task {
            do {
                let result = try await runner.run(
                    alignment: aln,
                    name: name.isEmpty ? "Tree_\(trees.count + 1)" : name,
                    method: method,
                    distanceModel: distanceModel,
                    fastTreeModel: fastTreeModel,
                    bootstrapReplicates: bootstrapReplicates,
                    toolPaths: paths,
                    threads: resolvedThreads
                ) { line in
                    Task { @MainActor in
                        self.appendJobLog(line)
                    }
                }
                self.trees.append(result)
                if stayInAlignmentTab {
                    self.selection = .alignment(alignmentID)
                    self.activeAlignmentTab = .tree
                } else {
                    self.selection = .tree(result.id)
                }
                self.finishJob()
            } catch {
                self.finishJob()
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    public func cancelCurrentJob() {
        activeAlignmentRunner?.cancel()
        activeTreeRunner?.cancel()
        activeTask?.cancel()
        finishJob()
    }

    private func appendJobLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        jobLogLines.append(trimmed)
        if jobLogLines.count > 80 {
            jobLogLines.removeFirst(jobLogLines.count - 80)
        }
    }

    private func finishJob() {
        isRunningJob = false
        activeAlignmentRunner = nil
        activeTreeRunner = nil
        activeTask = nil
    }

    // MARK: - 树拓扑交互更新

    public func updateTreeRoot(treeID: UUID, transform: (PhyloNode) -> PhyloNode) {
        guard let idx = trees.firstIndex(where: { $0.id == treeID }) else { return }
        let updatedRoot = transform(trees[idx].root)
        trees[idx].root = updatedRoot
        trees[idx].newick = NewickSerializer.serialize(updatedRoot)
    }

    public func resetTreeRoot(treeID: UUID) {
        guard let idx = trees.firstIndex(where: { $0.id == treeID }) else { return }
        trees[idx].root = trees[idx].originalRoot
        trees[idx].newick = NewickSerializer.serialize(trees[idx].originalRoot)
    }

    // MARK: - 文件保存与剪贴板

    public func saveText(_ text: String, defaultName: String, allowedExtensions: [String]) {
        guard let data = text.data(using: .utf8) else { return }
        saveData(data, defaultName: defaultName, allowedExtensions: allowedExtensions)
    }

    public func saveData(_ data: Data, defaultName: String, allowedExtensions: [String]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = allowedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                presentError("Failed to save file: \(error.localizedDescription)")
            }
        }
    }

    public func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    public func presentLocalizedError(_ error: Error) {
        if let treeErr = error as? TreeRunnerError {
            switch treeErr {
            case .toolNotConfigured(let name):
                presentError(t(
                    "未检测到 \(name) 可执行程序。请在「设置 (⌘,)」中配置路径，或先通过 Homebrew/Conda 安装。",
                    "\(name) executable was not found. Configure its path in Settings (⌘,) or install it via Homebrew/Conda."
                ))
                return
            case .outputTreeMissing(let path):
                presentError(t("未生成预期的进化树文件：\(path)", "Expected tree output file was not generated: \(path)"))
                return
            }
        }
        if let alnErr = error as? AlignmentRunnerError {
            switch alnErr {
            case .toolNotConfigured(let name):
                presentError(t(
                    "未检测到 \(name) 可执行程序。请在「设置 (⌘,)」中检查路径。",
                    "\(name) executable was not found. Please check its path in Settings (⌘,)."
                ))
                return
            default:
                break
            }
        }
        presentError(error.localizedDescription)
    }

    public func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
