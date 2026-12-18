import AppKit
import Combine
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
    @Published public var showInterProSheet: Bool = false
    @Published public var showBlastSheet: Bool = false
    @Published public var showHMMERSheet: Bool = false
    @Published public var showMethodsSheet: Bool = false
    @Published public var showDataHealthSheet: Bool = false
    @Published public var alignSheetPreselectedIDs: Set<UUID> = []
    @Published public var treeSheetSourceAlignmentID: UUID?
    @Published public var appendTargetAlignmentID: UUID?
    @Published public var interProSheetCandidates: [SequenceRecord] = []
    @Published public var interProSheetPreselectedIDs: Set<UUID> = []
    @Published public var interProSheetOwnerAlignmentID: UUID? = nil
    @Published public var blastSheetQueryCandidates: [SequenceRecord] = []
    @Published public var blastSheetPreselectedQueryIDs: Set<UUID> = []
    @Published public var blastSheetSubjectCandidates: [SequenceRecord] = []
    @Published public var blastSheetOwnerAlignmentID: UUID? = nil
    @Published public var hmmerSheetCandidates: [SequenceRecord] = []
    @Published public var hmmerSheetOwnerAlignmentID: UUID? = nil

    // 本地 HMMER 结构域、GFF3 基因结构与分析溯源事件缓存
    @Published public var hmmerReportsByAlignment: [UUID: HMMERReport] = [:]
    @Published public var geneStructuresByAlignment: [UUID: GFF3ParseResult] = [:]
    @Published public var provenanceEvents: [ProvenanceEvent] = []

    // 在线 EBI InterProScan 设置与结果缓存（默认关闭，用户显式开启后才可运行）
    @Published public var interProSettings: InterProSettings = InterProSettings.loadSaved() {
        didSet { interProSettings.save() }
    }
    @Published public var interProReportsByAlignment: [UUID: InterProWorkspaceReport] = [:]
    @Published public var interProAnalysesBySequence: [UUID: InterProSequenceAnalysis] = [:]

    // BLAST 设置与结果缓存（本地模式免开启，NCBI 在线模式默认关闭）
    @Published public var blastSettings: BlastSettings = BlastSettings.loadSaved() {
        didSet { blastSettings.save() }
    }
    @Published public var blastReportsByAlignment: [UUID: BlastReport] = [:]
    @Published public var blastReportsBySequence: [UUID: BlastReport] = [:]

    // 共享左侧检查器状态（支持原生 NavigationSplitView 左侧折叠栏与各工作区联动）
    @Published var alignmentConfig = AlignmentViewConfig()
    @Published var alignmentDisplayMode: AlignmentDisplayMode = .original
    @Published var alignmentGeneticCode: GeneticCodeTable = .standard
    @Published var sequenceConfig = SequenceViewConfig()
    @Published var sequenceMinORFLength: Int = 30
    @Published var sequenceSelectionRange: ClosedRange<Int>? = nil
    @Published var sequenceScrollToPosition: Int? = nil
    @Published var sequenceORFs: [ORFRange] = []
    @Published public var pendingPrimerTargetRange: ClosedRange<Int>? = nil
    @Published var treeRenderOptions = TreeRenderOptions()

    @Published public var toolPaths: ToolPaths
    @Published public var toolStatuses: [ToolStatus] = []

    // 后台异步任务状态
    @Published public var isRunningJob: Bool = false
    @Published public var jobTitle: String = ""
    @Published public var jobLogLines: [String] = []
    @Published public var isLoadingFiles: Bool = false
    @Published public var loadingStatusText: String = ""
    @Published public var findTriggerCount: Int = 0
    @Published public var selectedAlignmentRows: Set<Int> = []
    @Published public var selectedAlignmentColRange: ClosedRange<Int>? = nil
    @Published public var activeSearchRow: Int? = nil
    @Published public var toastMessage: String? = nil

    // 工作区自动持久化与命名 `.seqbench` 项目文件状态
    @Published public var currentWorkspaceURL: URL? = nil
    @Published public var currentWorkspaceName: String = ""
    @Published public var hasUnsavedChanges: Bool = false
    @Published public var lastSavedAt: Date? = nil
    @Published public var recentWorkspaces: [RecentWorkspaceEntry] = []
    @Published public var showClearWorkspaceConfirm: Bool = false

    public var hasWorkspaceContent: Bool {
        !sequences.isEmpty || !alignments.isEmpty || !trees.isEmpty
    }

    @Published public var alertMessage: String?
    @Published public var showAlert: Bool = false

    private var activeAlignmentRunner: AlignmentRunner?
    private var activeTreeRunner: TreeRunner?
    private var activeBlastRunner: LocalBlastRunner?
    private var activeTask: Task<Void, Never>?
    private var orfTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var isRestoringWorkspace: Bool = false
    private var autoSaveTask: Task<Void, Never>?
    private var startupRestoreTask: Task<Void, Never>?
    private static let recentWorkspacesDefaultsKey = "SeqBench.RecentWorkspaces.v1"
    /// 已打开文件的规范路径 → 对应侧边栏对象（防止同一文件被重复导入展示多次）
    private var openedFileSelections: [String: SidebarSelection] = [:]
    /// 正在后台加载中的文件路径（防止快速双击重复加载）
    private var inFlightFileKeys: Set<String> = []
    /// O(1) 单条序列索引表
    private var sequenceByID: [UUID: SequenceRecord] = [:]

    private struct DisplayAlignmentCacheKey: Hashable {
        let id: UUID
        let revision: UUID
        let mode: AlignmentDisplayMode
        let code: GeneticCodeTable
    }
    private var displayAlignmentCache: [DisplayAlignmentCacheKey: AlignmentResult] = [:]

    public init() {
        let paths = ToolPaths.loadSavedOrDetect()
        self.toolPaths = paths
        self.recentWorkspaces = Self.loadRecentWorkspaces()
        refreshToolStatuses()
        setupWorkspaceAutoSaveObservers()
        self.startupRestoreTask = Task { [weak self] in
            await self?.restoreLastSessionOnStartup()
        }
    }

    public func t(_ zh: String, _ en: String) -> String {
        language.t(zh, en)
    }

    public func recomputeSequenceORFs(for record: SequenceRecord) {
        orfTask?.cancel()
        guard record.type.isNucleic else {
            sequenceORFs = []
            return
        }
        let seq = record.rawSequence
        let minAA = sequenceMinORFLength
        let code = sequenceConfig.geneticCode
        let targetID = record.id
        orfTask = Task.detached(priority: .userInitiated) {
            let found = TranslationEngine.findORFs(
                seq,
                minAminoAcids: minAA,
                bothStrands: true,
                table: code
            )
            if Task.isCancelled { return }
            await MainActor.run {
                if case .sequence(let currentID) = self.selection, currentID == targetID {
                    self.sequenceORFs = found
                }
            }
        }
    }

    /// 带缓存的显示用比对视图（避免在 SwiftUI body 中反复翻译与重算统计）
    public func cachedDisplayAlignment(for alignment: AlignmentResult) -> AlignmentResult {
        guard alignment.sequenceType.isNucleic else { return alignment }
        switch alignmentDisplayMode {
        case .original:
            return alignment
        case .proteinFrame(let frame):
            let key = DisplayAlignmentCacheKey(
                id: alignment.id,
                revision: alignment.revision,
                mode: alignmentDisplayMode,
                code: alignmentGeneticCode
            )
            if let hit = displayAlignmentCache[key] {
                return hit
            }
            if displayAlignmentCache.count >= 8 {
                displayAlignmentCache.removeAll(keepingCapacity: true)
            }
            let translated = alignment.translatedToProtein(frame: frame, table: alignmentGeneticCode)
            displayAlignmentCache[key] = translated
            return translated
        }
    }

    private func registerSequences(_ recs: [SequenceRecord]) {
        sequences.append(contentsOf: recs)
        for rec in recs {
            sequenceByID[rec.id] = rec
        }
    }

    public func toggleLanguage() {
        language = (language == .zhHans) ? .en : .zhHans
    }

    /// 触发当前工作区的检索条呼出并聚焦（支持 ⌘F 与 Ctrl+F）
    public func triggerFindInWorkspace() {
        if case .alignment = selection {
            activeAlignmentTab = .editor
        }
        findTriggerCount &+= 1
    }

    /// 轻量化底部悬浮提示（2 秒自动消隐）
    public func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.toastMessage = nil
            }
        }
    }

    /// 获取当前正在查看的多序列工作区（含翻译模式缓存）
    private func currentDisplayedAlignment() -> AlignmentResult? {
        guard case .alignment(let alnID) = selection,
              let aln = alignment(for: alnID) else { return nil }
        return cachedDisplayAlignment(for: aln)
    }

    /// 复制多序列工作区中选中的行或碱基区段（支持 FASTA / 纯序列 / 去缺口）
    @discardableResult
    public func copyAlignmentSelection(asFASTA: Bool, ungapped: Bool) -> Bool {
        guard let aln = currentDisplayedAlignment() else { return false }
        let targetRows: [Int]
        if !selectedAlignmentRows.isEmpty {
            targetRows = selectedAlignmentRows.sorted().filter { $0 >= 0 && $0 < aln.sequences.count }
        } else if let searchRow = activeSearchRow, searchRow >= 0, searchRow < aln.sequences.count {
            targetRows = [searchRow]
        } else {
            return false
        }
        guard !targetRows.isEmpty else { return false }

        if let colRange = selectedAlignmentColRange {
            let s1 = colRange.lowerBound + 1
            let e1 = colRange.upperBound + 1
            if asFASTA {
                var subRecords: [SequenceRecord] = []
                subRecords.reserveCapacity(targetRows.count)
                for row in targetRows {
                    let rec = aln.sequences[row]
                    var sub = rec.subsequence(start: s1, end: e1)
                    if ungapped {
                        sub = sub.filter { $0 != "-" }
                    }
                    subRecords.append(SequenceRecord(
                        name: "\(rec.name)_\(s1)-\(e1)",
                        rawSequence: sub,
                        type: rec.type
                    ))
                }
                copyToPasteboard(FastaParser.format(subRecords))
                let unit = aln.sequenceType.unitLabel
                if targetRows.count == 1 {
                    let name = aln.sequences[targetRows[0]].name
                    showToast(t("已复制区段 FASTA：\(name) (\(s1)–\(e1) \(unit))", "Copied region FASTA: \(name) (\(s1)–\(e1) \(unit))"))
                } else {
                    showToast(t("已复制 \(targetRows.count) 条序列的 \(s1)–\(e1) 区段（FASTA）", "Copied \(s1)–\(e1) region from \(targetRows.count) seqs (FASTA)"))
                }
            } else {
                var lines: [String] = []
                lines.reserveCapacity(targetRows.count)
                for row in targetRows {
                    let rec = aln.sequences[row]
                    var sub = rec.subsequence(start: s1, end: e1)
                    if ungapped {
                        sub = sub.filter { $0 != "-" }
                    }
                    lines.append(sub)
                }
                let text = lines.joined(separator: "\n")
                copyToPasteboard(text)
                let unit = aln.sequenceType.unitLabel
                if targetRows.count == 1 {
                    showToast(t("已复制选中序列：\(s1)–\(e1)（\(lines[0].count) \(unit)）", "Copied selection: \(s1)–\(e1) (\(lines[0].count) \(unit))"))
                } else {
                    showToast(t("已复制 \(targetRows.count) 条序列的 \(s1)–\(e1) 纯序列", "Copied \(s1)–\(e1) plain seqs (\(targetRows.count) rows)"))
                }
            }
            return true
        }

        // 整行复制
        let stripGaps = ungapped || aln.isUnaligned
        if asFASTA {
            let exportRecs: [SequenceRecord] = targetRows.map { row in
                let rec = aln.sequences[row]
                if stripGaps && rec.hasGaps {
                    let clean = rec.ungappedSequence
                    return SequenceRecord(
                        id: rec.id,
                        name: rec.name,
                        description: rec.description,
                        precleanedSequence: clean,
                        ungappedLength: clean.utf8.count,
                        hasGaps: false,
                        type: rec.type
                    )
                }
                return rec
            }
            copyToPasteboard(FastaParser.format(exportRecs))
            if targetRows.count == 1 {
                let rec = exportRecs[0]
                showToast(t("已复制 FASTA：\(rec.name)（\(rec.ungappedLength) \(rec.type.unitLabel)）", "Copied FASTA: \(rec.name) (\(rec.ungappedLength) \(rec.type.unitLabel))"))
            } else {
                showToast(t("已复制 \(targetRows.count) 条序列（FASTA）", "Copied \(targetRows.count) sequences (FASTA)"))
            }
        } else {
            let lines: [String] = targetRows.map { row in
                let rec = aln.sequences[row]
                return stripGaps ? rec.ungappedSequence : rec.rawSequence
            }
            copyToPasteboard(lines.joined(separator: "\n"))
            if targetRows.count == 1 {
                let rec = aln.sequences[targetRows[0]]
                showToast(t("已复制纯序列：\(rec.name)（\(lines[0].count) \(rec.type.unitLabel)）", "Copied sequence: \(rec.name) (\(lines[0].count) \(rec.type.unitLabel))"))
            } else {
                showToast(t("已复制 \(targetRows.count) 条纯序列", "Copied \(targetRows.count) plain sequences"))
            }
        }
        return true
    }

    public func copyAlignmentSequenceName(row: Int) {
        guard let aln = currentDisplayedAlignment(), row >= 0, row < aln.sequences.count else { return }
        let name = aln.sequences[row].name
        copyToPasteboard(name)
        showToast(t("已复制名称：\(name)", "Copied name: \(name)"))
    }

    public func openAlignmentRowInSequenceViewer(row: Int) {
        guard let aln = currentDisplayedAlignment(), row >= 0, row < aln.sequences.count else { return }
        let rec = aln.sequences[row]
        if sequence(for: rec.id) == nil {
            registerSequences([rec])
        }
        selection = .sequence(rec.id)
    }

    /// 全局 ⌘C / Ctrl+C 统一分发
    @discardableResult
    public func copyCurrentContext() -> Bool {
        switch selection {
        case .alignment:
            guard activeAlignmentTab == .editor else { return false }
            let hasColSelection = (selectedAlignmentColRange != nil)
            return copyAlignmentSelection(asFASTA: !hasColSelection, ungapped: false)

        case .sequence(let id):
            guard let rec = sequence(for: id) else { return false }
            if let range = sequenceSelectionRange {
                let sub = rec.subsequence(start: range.lowerBound, end: range.upperBound)
                copyToPasteboard(sub)
                showToast(t("已复制选中序列：\(range.lowerBound)–\(range.upperBound)（\(sub.count) \(rec.type.unitLabel)）", "Copied selection: \(range.lowerBound)–\(range.upperBound) (\(sub.count) \(rec.type.unitLabel))"))
            } else {
                copyToPasteboard(FastaParser.format([rec]))
                showToast(t("已复制 FASTA：\(rec.name)（\(rec.ungappedLength) \(rec.type.unitLabel)）", "Copied FASTA: \(rec.name) (\(rec.ungappedLength) \(rec.type.unitLabel))"))
            }
            return true

        default:
            return false
        }
    }

    /// 全局 ⌘V / Ctrl+V 与右键粘贴统一分发
    @discardableResult
    public func pasteFromClipboard() -> Bool {
        let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else {
            showToast(t("剪贴板为空", "Clipboard is empty"))
            return false
        }
        if case .alignment(let alnID) = selection, activeAlignmentTab == .editor {
            appendTargetAlignmentID = alnID
        } else {
            appendTargetAlignmentID = nil
        }
        importPastedText(raw)
        return true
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
        panel.message = t("支持 FASTA (.fa, .fasta, .fna, .faa)、GenBank (.gb, .gbk)、SnapGene (.dna) 或 Newick (.nwk) 文件。", "Select FASTA (.fa, .fasta, .fna, .faa), GenBank (.gb, .gbk), SnapGene (.dna), or Newick (.nwk) files.")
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
            let urls = panel.urls
            guard !urls.isEmpty else { return }
            isLoadingFiles = true
            loadingStatusText = t("正在读取追加序列...", "Loading sequences...")
            Task.detached(priority: .userInitiated) {
                var added: [SequenceRecord] = []
                var errors: [String] = []
                for url in urls {
                    do {
                        let recs = try SequenceFileLoader.load(from: url)
                        added.append(contentsOf: recs)
                    } catch {
                        errors.append("Failed to import \(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                let finalAdded = added
                let finalFirstErr = errors.first
                await MainActor.run {
                    self.isLoadingFiles = false
                    self.loadingStatusText = ""
                    if !finalAdded.isEmpty {
                        self.appendSequences(to: alignmentID, records: finalAdded)
                    }
                    if let firstErr = finalFirstErr {
                        self.presentError(firstErr)
                    }
                }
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
        // 若包含 .seqbench 工作区文件，优先按完整工作区加载
        if let wsURL = urls.first(where: { $0.pathExtension.lowercased() == "seqbench" }) {
            let remaining = urls.filter { $0.pathExtension.lowercased() != "seqbench" }
            loadWorkspace(from: wsURL) { [weak self] in
                if !remaining.isEmpty {
                    self?.importFiles(remaining)
                }
            }
            return
        }

        // 若启动自动恢复仍在进行，等待其完成后再导入新文件避免竞态
        if let pendingRestore = startupRestoreTask {
            Task { @MainActor in
                await pendingRestore.value
                self.startupRestoreTask = nil
                self.importFilesInternal(urls)
            }
            return
        }
        importFilesInternal(urls)
    }

    private func importFilesInternal(_ urls: [URL]) {
        // 先按规范路径去重，并分离“已打开”、“加载中”与“新打开”文件
        var seenKeys: Set<String> = []
        var alreadyOpenSelections: [SidebarSelection] = []
        var newURLs: [(key: String, url: URL)] = []

        for url in urls {
            let key = canonicalFileKey(url)
            guard seenKeys.insert(key).inserted else { continue }
            if inFlightFileKeys.contains(key) { continue }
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

        for item in newURLs {
            inFlightFileKeys.insert(item.key)
        }
        let defaultWorkspaceName = "MultiSeq_\(alignments.count + 1)"
        let fileLabel = newURLs.count == 1 ? newURLs[0].url.lastPathComponent : "\(newURLs.count) files"
        isLoadingFiles = true
        loadingStatusText = t("正在解析 \(fileLabel)...", "Loading \(fileLabel)...")

        Task.detached(priority: .userInitiated) {
            var importedSeqs: [SequenceRecord] = []
            var importedSeqFileKeys: [String] = []
            var importedTrees: [(key: String, tree: TreeResult)] = []
            var importedFromSnapGene = false
            var errors: [String] = []
            var workspaceName = defaultWorkspaceName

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
                        errors.append("Failed to parse Newick file \(url.lastPathComponent): \(error.localizedDescription)")
                    }
                } else {
                    do {
                        if ext == "dna" || ext == "prot" || ext == "rna" {
                            importedFromSnapGene = true
                        }
                        let recs = try SequenceFileLoader.load(from: url)
                        if !recs.isEmpty {
                            if importedSeqs.isEmpty {
                                workspaceName = url.deletingPathExtension().lastPathComponent
                            }
                            importedSeqs.append(contentsOf: recs)
                            importedSeqFileKeys.append(item.key)
                        }
                    } catch {
                        errors.append("Failed to import \(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            }

            let builtWorkspace: AlignmentResult? = (importedSeqs.count >= 2 || (importedFromSnapGene && !importedSeqs.isEmpty))
                ? AlignmentResult.unalignedWorkspace(name: workspaceName, sequences: importedSeqs)
                : nil
            let finalSeqs = importedSeqs
            let finalSeqKeys = importedSeqFileKeys
            let finalTrees = importedTrees
            let finalFirstErr = errors.first

            await MainActor.run {
                for item in newURLs {
                    self.inFlightFileKeys.remove(item.key)
                }
                self.isLoadingFiles = false
                self.loadingStatusText = ""

                if !finalSeqs.isEmpty {
                    self.registerSequences(finalSeqs)
                    if let ws = builtWorkspace {
                        self.alignments.append(ws)
                        self.alignmentConfig.layoutMode = (ws.sequences.count > 100) ? .continuous : .wrapped
                        self.activeAlignmentTab = .editor
                        let targetSel = SidebarSelection.alignment(ws.id)
                        self.selection = targetSel
                        for key in finalSeqKeys {
                            self.openedFileSelections[key] = targetSel
                        }
                    } else if let first = finalSeqs.first {
                        let targetSel = SidebarSelection.sequence(first.id)
                        self.selection = targetSel
                        for key in finalSeqKeys {
                            self.openedFileSelections[key] = targetSel
                        }
                    }
                }
                if !finalTrees.isEmpty {
                    for entry in finalTrees {
                        self.trees.append(entry.tree)
                        self.openedFileSelections[entry.key] = .tree(entry.tree.id)
                    }
                    if finalSeqs.isEmpty, let firstTree = finalTrees.first?.tree {
                        self.selection = .tree(firstTree.id)
                    }
                }
                if let firstErr = finalFirstErr {
                    self.presentError(firstErr)
                }
            }
        }
    }

    public func importPastedText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetAppendID = appendTargetAlignmentID
        appendTargetAlignmentID = nil
        let nextTreeIdx = trees.count + 1
        let nextAlnIdx = alignments.count + 1

        isLoadingFiles = true
        loadingStatusText = t("正在解析粘贴序列...", "Parsing pasted sequences...")

        Task.detached(priority: .userInitiated) {
            if targetAppendID == nil && trimmed.hasPrefix("(") && trimmed.hasSuffix(";") {
                if let root = try? NewickParser.parse(trimmed) {
                    let tree = TreeResult(name: "Pasted_Tree_\(nextTreeIdx)", method: .nj, root: root, originalRoot: root, newick: trimmed)
                    await MainActor.run {
                        self.isLoadingFiles = false
                        self.loadingStatusText = ""
                        self.trees.append(tree)
                        self.selection = .tree(tree.id)
                    }
                    return
                }
            }

            do {
                let recs = try SequenceFileLoader.load(text: trimmed)
                let builtWS: AlignmentResult? = (targetAppendID == nil && recs.count >= 2)
                    ? AlignmentResult.unalignedWorkspace(name: "Pasted_Seqs_\(nextAlnIdx)", sequences: recs)
                    : nil
                await MainActor.run {
                    self.isLoadingFiles = false
                    self.loadingStatusText = ""
                    if let targetID = targetAppendID {
                        self.appendSequences(to: targetID, records: recs)
                        self.showToast(self.t("已粘贴并追加 \(recs.count) 条序列", "Pasted & appended \(recs.count) sequence(s)"))
                    } else {
                        self.registerSequences(recs)
                        if let ws = builtWS {
                            self.alignments.append(ws)
                            self.alignmentConfig.layoutMode = (ws.sequences.count > 100) ? .continuous : .wrapped
                            self.activeAlignmentTab = .editor
                            self.selection = .alignment(ws.id)
                            self.showToast(self.t("已粘贴导入 \(recs.count) 条序列", "Imported \(recs.count) pasted sequence(s)"))
                        } else if let first = recs.first {
                            self.selection = .sequence(first.id)
                            self.showToast(self.t("已粘贴导入序列：\(first.name)", "Imported pasted sequence: \(first.name)"))
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    self.isLoadingFiles = false
                    self.loadingStatusText = ""
                    self.presentError(error.localizedDescription)
                }
            }
        }
    }

    public func loadDemoDataset(protein: Bool = false) {
        let demo = protein ? SampleData.demoProteinSequences() : SampleData.demoDNASequences()
        registerSequences(demo)
        let name = protein ? "Demo_Protein_6seqs" : "Demo_DNA_8seqs"
        let ws = AlignmentResult.unalignedWorkspace(name: name, sequences: demo)
        alignments.append(ws)
        activeAlignmentTab = .editor
        selection = .alignment(ws.id)
    }

    public func appendSequences(to alignmentID: UUID, records: [SequenceRecord]) {
        guard let idx = alignments.firstIndex(where: { $0.id == alignmentID }), !records.isEmpty else { return }
        registerSequences(records)
        let combined = alignments[idx].sequences + records
        let alnID = alignments[idx].id
        let alnName = alignments[idx].name
        Task.detached(priority: .userInitiated) {
            let updated = AlignmentResult.unalignedWorkspace(
                id: alnID,
                name: alnName,
                sequences: combined
            )
            await MainActor.run {
                if let liveIdx = self.alignments.firstIndex(where: { $0.id == alignmentID }) {
                    self.alignments[liveIdx] = updated
                }
            }
        }
    }

    // MARK: - 序列常用操作

    public func sequence(for id: UUID) -> SequenceRecord? {
        if let hit = sequenceByID[id] { return hit }
        return sequences.first { $0.id == id }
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
        registerSequences([newRec])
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
        registerSequences([newRec])
        selection = .sequence(newRec.id)
    }

    public func removeSequence(id: UUID) {
        sequences.removeAll { $0.id == id }
        sequenceByID.removeValue(forKey: id)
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
        activeBlastRunner?.cancel()
        activeTask?.cancel()
        finishJob()
    }

    // MARK: - 在线 EBI InterProScan 5 Domain 分析（默认关闭，需用户开启后显式触发）

    public func openInterProDialog(forAlignment alignmentID: UUID) {
        guard let aln = alignment(for: alignmentID) else { return }
        interProSheetCandidates = aln.sequences
        interProSheetOwnerAlignmentID = alignmentID

        var preselected: Set<UUID> = []
        if !selectedAlignmentRows.isEmpty {
            for row in selectedAlignmentRows.sorted().prefix(InterProClient.maxBatchSize) {
                if row >= 0 && row < aln.sequences.count {
                    preselected.insert(aln.sequences[row].id)
                }
            }
        } else if let searchRow = activeSearchRow, searchRow >= 0, searchRow < aln.sequences.count {
            preselected.insert(aln.sequences[searchRow].id)
        } else if let first = aln.sequences.first {
            preselected.insert(first.id)
        }
        interProSheetPreselectedIDs = preselected
        showInterProSheet = true
    }

    public func openInterProDialog(forSequence sequenceID: UUID) {
        guard let rec = sequence(for: sequenceID) else { return }
        interProSheetCandidates = [rec]
        interProSheetPreselectedIDs = [rec.id]
        interProSheetOwnerAlignmentID = nil
        showInterProSheet = true
    }

    public func runInterProScan(
        records: [SequenceRecord],
        strategy: InterProNucleicStrategy,
        applications: [String],
        includeGOTerms: Bool,
        includePathways: Bool,
        ownerAlignmentID: UUID?
    ) {
        guard interProSettings.isEnabled else {
            presentLocalizedError(InterProError.featureDisabled)
            return
        }
        guard interProSettings.isEmailEmptyOrValid else {
            presentLocalizedError(InterProError.invalidEmail)
            return
        }
        guard !records.isEmpty else {
            presentLocalizedError(InterProError.emptySequence)
            return
        }

        // 同步保存本次选用的数据库与注释选项
        interProSettings.selectedApplications = applications
        interProSettings.includeGOTerms = includeGOTerms
        interProSettings.includePathways = includePathways

        let snapshotSettings = interProSettings
        let code = (ownerAlignmentID != nil) ? alignmentGeneticCode : sequenceConfig.geneticCode

        isRunningJob = true
        jobTitle = t(
            "正在运行 EBI InterProScan Domain 分析（\(records.count) 条序列）...",
            "Running EBI InterProScan Domain Analysis (\(records.count) seqs)..."
        )
        jobLogLines = [
            t("目标服务：EMBL-EBI InterProScan 5 REST API（HTTPS）", "Endpoint: EMBL-EBI InterProScan 5 REST API (HTTPS)")
        ]

        let client = InterProClient()
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let results = try await client.runBatch(
                    records: records,
                    settings: snapshotSettings,
                    strategy: strategy,
                    geneticCode: code,
                    onProgress: { [weak self] line in
                        Task { @MainActor in
                            self?.appendJobLog(line)
                        }
                    }
                )
                try Task.checkCancellation()

                var totalHits = 0
                for item in results {
                    self.interProAnalysesBySequence[item.sourceSequenceID] = item
                    totalHits += item.hits.count
                }

                if let alnID = ownerAlignmentID {
                    var merged = self.interProReportsByAlignment[alnID]?.analyses ?? []
                    for item in results {
                        if let existingIdx = merged.firstIndex(where: { $0.sourceSequenceID == item.sourceSequenceID }) {
                            merged[existingIdx] = item
                        } else {
                            merged.append(item)
                        }
                    }
                    self.interProReportsByAlignment[alnID] = InterProWorkspaceReport(
                        workspaceID: alnID,
                        createdAt: Date(),
                        analyses: merged
                    )
                    self.selection = .alignment(alnID)
                    self.activeAlignmentTab = .domains
                }

                self.finishJob()
                self.showToast(self.t(
                    "InterProScan 完成：共检出 \(totalHits) 个结构域命中",
                    "InterProScan complete: \(totalHits) domain hits found"
                ))
            } catch {
                self.finishJob()
                if let iprErr = error as? InterProError, iprErr == .cancelled {
                    return
                }
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    @discardableResult
    public func importInterProHitsAsFeatures(analysis: InterProSequenceAnalysis) -> Int {
        let sourceType = sequence(for: analysis.sourceSequenceID)?.type
            ?? (analysis.submittedType == "n" ? .dna : .protein)
        let incoming = analysis.toSequenceFeatures(sourceType: sourceType)
        guard !incoming.isEmpty else {
            showToast(t("当前结果无结构域可写入", "No domain hits to import"))
            return 0
        }

        var addedCount = 0
        if let idx = sequences.firstIndex(where: { $0.id == analysis.sourceSequenceID }) {
            let existingKeys = Set(sequences[idx].features.map { "\($0.label)|\($0.start)|\($0.end)|\($0.strand)" })
            let uniqueNew = incoming.filter { !existingKeys.contains("\($0.label)|\($0.start)|\($0.end)|\($0.strand)") }
            if !uniqueNew.isEmpty {
                sequences[idx].features.append(contentsOf: uniqueNew)
                sequenceByID[sequences[idx].id] = sequences[idx]
                addedCount = uniqueNew.count
            }
        }

        // 同步更新包含该序列的比对工作区副本
        for aIdx in alignments.indices {
            if let sIdx = alignments[aIdx].sequences.firstIndex(where: { $0.id == analysis.sourceSequenceID }) {
                let existingKeys = Set(alignments[aIdx].sequences[sIdx].features.map { "\($0.label)|\($0.start)|\($0.end)|\($0.strand)" })
                let uniqueNew = incoming.filter { !existingKeys.contains("\($0.label)|\($0.start)|\($0.end)|\($0.strand)") }
                if !uniqueNew.isEmpty {
                    alignments[aIdx].sequences[sIdx].features.append(contentsOf: uniqueNew)
                    if addedCount == 0 {
                        addedCount = uniqueNew.count
                    }
                }
            }
        }

        if addedCount > 0 {
            showToast(t("已写入 \(addedCount) 条结构域 Feature", "Imported \(addedCount) domain features"))
        } else {
            showToast(t("所有结构域 Feature 已存在，未重复写入", "All domain features already exist"))
        }
        return addedCount
    }

    public func exportInterProSVG(analyses: [InterProSequenceAnalysis], baseName: String) {
        let svg = InterProSVGExporter.render(analyses: analyses)
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveText(svg, defaultName: "\(safeName)_domains.svg", allowedExtensions: ["svg"])
    }

    public func exportInterProTSV(analyses: [InterProSequenceAnalysis], baseName: String) {
        let tsv = InterProSequenceAnalysis.toTSV(analyses: analyses)
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveText(tsv, defaultName: "\(safeName)_domains.tsv", allowedExtensions: ["tsv"])
    }

    public func exportPublicationDomainPDF(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig,
        baseName: String
    ) {
        let data = PublicationDomainRenderer.toPDFData(
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config
        )
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveData(data, defaultName: "\(safeName)_publication_domains.pdf", allowedExtensions: ["pdf"])
    }

    public func exportPublicationDomainSVG(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig,
        baseName: String
    ) {
        let svg = InterProSVGExporter.renderPublicationFigure(
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config
        )
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveText(svg, defaultName: "\(safeName)_publication_domains.svg", allowedExtensions: ["svg"])
    }

    public func exportPublicationDomainPNG(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig,
        baseName: String
    ) {
        let data = PublicationDomainRenderer.toPNGData(
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config,
            scale: 4.0
        )
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveData(data, defaultName: "\(safeName)_publication_domains_600dpi.png", allowedExtensions: ["png"])
    }

    public func copyPublicationDomainImage(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig
    ) {
        let png = PublicationDomainRenderer.toPNGData(
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config,
            scale: 4.0
        )
        guard !png.isEmpty, let image = NSImage(data: png) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        pb.setData(png, forType: .png)
        showToast(t("已复制出版级高清结构域图到剪贴板", "Copied publication domain figure to clipboard"))
    }

    // MARK: - BLAST（本地选序列做库 / 本地数据库 / NCBI 在线 QBlast）

    public func openBlastDialog() {
        switch selection {
        case .alignment(let alnID):
            openBlastDialog(forAlignment: alnID)
        case .sequence(let seqID):
            openBlastDialog(forSequence: seqID)
        default:
            guard !sequences.isEmpty else { return }
            blastSheetQueryCandidates = sequences
            blastSheetSubjectCandidates = sequences
            blastSheetPreselectedQueryIDs = sequences.first.map { [$0.id] } ?? []
            blastSheetOwnerAlignmentID = nil
            showBlastSheet = true
        }
    }

    public func openBlastDialog(forAlignment alignmentID: UUID) {
        guard let aln = alignment(for: alignmentID) else { return }
        blastSheetQueryCandidates = aln.sequences
        // Subject 候选合并当前工作区序列与全局已加载序列（去重），方便跨文件直接选序列做本地库
        var seen: Set<UUID> = []
        var subjects: [SequenceRecord] = []
        for s in aln.sequences where seen.insert(s.id).inserted {
            subjects.append(s)
        }
        for s in sequences where seen.insert(s.id).inserted {
            subjects.append(s)
        }
        blastSheetSubjectCandidates = subjects
        blastSheetOwnerAlignmentID = alignmentID

        var preselected: Set<UUID> = []
        if !selectedAlignmentRows.isEmpty {
            for row in selectedAlignmentRows.sorted().prefix(10) where row >= 0 && row < aln.sequences.count {
                preselected.insert(aln.sequences[row].id)
            }
        } else if let searchRow = activeSearchRow, searchRow >= 0, searchRow < aln.sequences.count {
            preselected.insert(aln.sequences[searchRow].id)
        } else if let first = aln.sequences.first {
            preselected.insert(first.id)
        }
        blastSheetPreselectedQueryIDs = preselected
        showBlastSheet = true
    }

    public func openBlastDialog(forSequence sequenceID: UUID) {
        guard let rec = sequence(for: sequenceID) else { return }
        blastSheetQueryCandidates = [rec]
        var subjects: [SequenceRecord] = [rec]
        for s in sequences where s.id != rec.id {
            subjects.append(s)
        }
        blastSheetSubjectCandidates = subjects
        blastSheetPreselectedQueryIDs = [rec.id]
        blastSheetOwnerAlignmentID = nil
        showBlastSheet = true
    }

    @discardableResult
    public func addSavedLocalBlastDatabase(from url: URL, fallbackIsNucleic: Bool) -> LocalBlastDatabase {
        let resolved = LocalBlastRunner.resolveDatabasePrefix(from: url)
        let dbName = url.deletingPathExtension().lastPathComponent
        let isNucl = resolved.isNucleic ?? fallbackIsNucleic
        if let existing = blastSettings.savedLocalDatabases.first(where: { $0.path == resolved.prefix }) {
            return existing
        }
        let item = LocalBlastDatabase(
            name: dbName,
            path: resolved.prefix,
            isFastaSource: resolved.isFasta,
            isNucleic: isNucl
        )
        blastSettings.savedLocalDatabases.insert(item, at: 0)
        return item
    }

    public func removeSavedLocalBlastDatabase(id: UUID) {
        blastSettings.savedLocalDatabases.removeAll { $0.id == id }
    }

    public func runLocalBlastAgainstSequences(
        queries: [SequenceRecord],
        subjects: [SequenceRecord],
        params: BlastSearchParameters,
        ownerAlignmentID: UUID?
    ) {
        let runner = LocalBlastRunner()
        activeBlastRunner = runner
        isRunningJob = true
        jobTitle = t(
            "正在运行本地 \(params.program.rawValue.uppercased())（\(queries.count) 条 Query vs \(subjects.count) 条序列）...",
            "Running Local \(params.program.rawValue.uppercased()) (\(queries.count) query vs \(subjects.count) subjects)..."
        )
        jobLogLines = [t("本地模式：自动在 ~/tmp/seqbench/ 建库并比对", "Local mode: auto-indexing temporary DB in ~/tmp/seqbench/")]

        let paths = toolPaths
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let report = try await runner.runAgainstSequences(
                    queries: queries,
                    subjects: subjects,
                    params: params,
                    toolPaths: paths,
                    workspaceID: ownerAlignmentID,
                    onLog: { [weak self] line in
                        Task { @MainActor in self?.appendJobLog(line) }
                    }
                )
                try Task.checkCancellation()
                self.deliverBlastReport(report, queries: queries, ownerAlignmentID: ownerAlignmentID)
            } catch {
                self.finishJob()
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    public func runLocalBlastAgainstDatabase(
        queries: [SequenceRecord],
        database: LocalBlastDatabase,
        params: BlastSearchParameters,
        ownerAlignmentID: UUID?
    ) {
        let runner = LocalBlastRunner()
        activeBlastRunner = runner
        isRunningJob = true
        jobTitle = t(
            "正在运行本地 \(params.program.rawValue.uppercased()) vs \(database.name)...",
            "Running Local \(params.program.rawValue.uppercased()) vs \(database.name)..."
        )
        jobLogLines = [t("本地数据库：\(database.path)", "Local DB: \(database.path)")]

        let paths = toolPaths
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let report = try await runner.runAgainstLocalDatabase(
                    queries: queries,
                    database: database,
                    params: params,
                    toolPaths: paths,
                    workspaceID: ownerAlignmentID,
                    onLog: { [weak self] line in
                        Task { @MainActor in self?.appendJobLog(line) }
                    }
                )
                try Task.checkCancellation()
                self.deliverBlastReport(report, queries: queries, ownerAlignmentID: ownerAlignmentID)
            } catch {
                self.finishJob()
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    public func runNCBIOnlineBlast(
        queries: [SequenceRecord],
        database: String,
        params: BlastSearchParameters,
        ownerAlignmentID: UUID?
    ) {
        guard blastSettings.isOnlineEnabled else {
            presentLocalizedError(BlastError.onlineDisabled)
            return
        }
        let client = NCBIBlastClient()
        let snapshotSettings = blastSettings
        isRunningJob = true
        jobTitle = t(
            "正在运行 NCBI 在线 \(params.program.rawValue.uppercased()) vs \(database)...",
            "Running NCBI Online \(params.program.rawValue.uppercased()) vs \(database)..."
        )
        jobLogLines = [t("目标服务：https://blast.ncbi.nlm.nih.gov/Blast.cgi", "Endpoint: https://blast.ncbi.nlm.nih.gov/Blast.cgi")]

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let report = try await client.runOnline(
                    queries: queries,
                    database: database,
                    params: params,
                    settings: snapshotSettings,
                    workspaceID: ownerAlignmentID,
                    onLog: { [weak self] line in
                        Task { @MainActor in self?.appendJobLog(line) }
                    }
                )
                try Task.checkCancellation()
                self.deliverBlastReport(report, queries: queries, ownerAlignmentID: ownerAlignmentID)
            } catch {
                self.finishJob()
                if let bErr = error as? BlastError, bErr == .cancelled { return }
                if !(error is CancellationError) {
                    self.presentLocalizedError(error)
                }
            }
        }
    }

    private func deliverBlastReport(_ report: BlastReport, queries: [SequenceRecord], ownerAlignmentID: UUID?) {
        for q in report.queries {
            if let sid = q.sourceSequenceID {
                var single = report
                single.queries = [q]
                blastReportsBySequence[sid] = single
            }
        }
        if let alnID = ownerAlignmentID {
            blastReportsByAlignment[alnID] = report
            selection = .alignment(alnID)
            activeAlignmentTab = .blast
        } else if let firstSeq = queries.first {
            blastReportsBySequence[firstSeq.id] = report
            selection = .sequence(firstSeq.id)
        }
        finishJob()
        showToast(t(
            "BLAST 完成：共检出 \(report.totalHitCount) 条命中",
            "BLAST complete: \(report.totalHitCount) hits found"
        ))
    }

    /// 将选中的 BLAST 命中（优先本地全长序列，在线则取最佳 HSP 对齐序列）导入为新多序列工作区
    public func importBlastHitsAsWorkspace(hits: [BlastHit], query: BlastQueryResult, report: BlastReport) {
        guard !hits.isEmpty else { return }
        let seqType: SequenceType = report.program.databaseIsNucleic ? .dna : .protein
        var imported: [SequenceRecord] = []

        // 若源 Query 存在且类型一致，自动带入首行方便直接比对
        if let qID = query.sourceSequenceID,
           let qRec = sequence(for: qID),
           qRec.type.isNucleic == seqType.isNucleic {
            imported.append(qRec)
        }

        for hit in hits {
            if let fullLocal = report.localSubjectFASTA[hit.accession] ?? report.localSubjectFASTA[hit.title] {
                imported.append(SequenceRecord(name: hit.accession, description: hit.title, rawSequence: fullLocal, type: seqType))
            } else if let bestHSP = hit.hsps.max(by: { $0.bitScore < $1.bitScore }) {
                let ungapped = bestHSP.hseq.filter { $0 != "-" && !$0.isWhitespace }
                if !ungapped.isEmpty {
                    imported.append(SequenceRecord(name: hit.accession, description: hit.title, rawSequence: ungapped, type: seqType))
                }
            }
        }
        guard !imported.isEmpty else { return }
        registerSequences(imported)
        let wsName = "BLAST_\(query.queryTitle.prefix(20))_\(imported.count)seqs"
        let ws = AlignmentResult.unalignedWorkspace(name: wsName, sequences: imported)
        alignments.append(ws)
        selection = .alignment(ws.id)
        activeAlignmentTab = .editor
        showToast(t("已导入 \(imported.count) 条 BLAST 命中序列至新工作区", "Imported \(imported.count) BLAST hits into new workspace"))
    }

    public func exportBlastSVG(query: BlastQueryResult) {
        let svg = BlastSVGExporter.renderGraphicSummary(query: query)
        let safe = query.queryTitle.replacingOccurrences(of: "/", with: "_")
        saveText(svg, defaultName: "\(safe)_blast_graphic.svg", allowedExtensions: ["svg"])
    }

    public func exportBlastTSV(report: BlastReport) {
        let tsv = BlastExporter.toTSV(queries: report.queries)
        let safe = report.title.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        saveText(tsv, defaultName: "\(safe).tsv", allowedExtensions: ["tsv"])
    }

    public func exportBlastPairwiseText(report: BlastReport) {
        let txt = BlastExporter.toPairwiseText(queries: report.queries)
        let safe = report.title.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        saveText(txt, defaultName: "\(safe)_alignments.txt", allowedExtensions: ["txt"])
    }

    // MARK: - 本地 HMMER 3 结构域扫描、GFF3 基因结构载入与溯源记录

    public func recordProvenance(_ event: ProvenanceEvent) {
        provenanceEvents.append(event)
        hasUnsavedChanges = true
        scheduleAutoSave()
    }

    public func openHMMERDialog(for alignment: AlignmentResult) {
        hmmerSheetCandidates = alignment.sequences
        hmmerSheetOwnerAlignmentID = alignment.id
        showHMMERSheet = true
    }

    public func runHMMER(
        sequences targetSequences: [SequenceRecord],
        request: HMMERRequest,
        ownerAlignmentID: UUID?
    ) {
        guard !isRunningJob else { return }
        isRunningJob = true
        jobTitle = t("本地 HMMER 结构域扫描 (\(request.mode.rawValue))", "Local HMMER Domain Search (\(request.mode.rawValue))")
        jobLogLines = []

        activeTask = Task {
            do {
                let report = try await HMMERRunner.run(
                    sequences: targetSequences,
                    request: request
                ) { line in
                    Task { @MainActor in
                        self.appendJobLog(line)
                    }
                }
                if let alignID = ownerAlignmentID {
                    self.hmmerReportsByAlignment[alignID] = report
                    self.activeAlignmentTab = .geneFamily
                }
                self.recordProvenance(
                    ProvenanceEvent(
                        category: .hmmer,
                        toolName: "HMMER (\(report.mode.rawValue))",
                        toolVersion: report.hmmerVersion,
                        isBundled: self.toolStatus(named: "HMMER")?.isBundled ?? true,
                        parameters: [
                            "profiles": report.hmmProfileNames.joined(separator: ", "),
                            "threshold": report.thresholdSummary,
                            "threads": "\(ToolPaths.resolvedThreadCount(request.threads))"
                        ],
                        inputSummary: "\(targetSequences.count) sequences",
                        outputSummary: "\(report.hits.count) domain hits across \(report.matchedSequenceCount) sequences",
                        citationKeys: ["hmmer"]
                    )
                )
                self.finishJob()
                self.showToast(self.t(
                    "HMMER 完成：检出 \(report.hits.count) 个结构域（覆盖 \(report.matchedSequenceCount) 条序列）",
                    "HMMER completed: \(report.hits.count) domains across \(report.matchedSequenceCount) sequences"
                ))
            } catch {
                self.finishJob()
                self.presentLocalizedError(error)
            }
        }
    }

    public func openGFF3Panel(for alignmentID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "gff3") ?? .plainText,
            UTType(filenameExtension: "gff") ?? .plainText,
            UTType(filenameExtension: "gz") ?? .gzip,
            .data
        ]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let targetSeqNames: Set<String>? = alignment(for: alignmentID).map { Set($0.sequences.map(\.name)) }
        isLoadingFiles = true
        loadingStatusText = t("正在解析 GFF3 基因结构...", "Parsing GFF3 gene structures...")

        Task {
            do {
                let parsed = try await Task.detached(priority: .userInitiated) {
                    try GFF3Parser.parse(url: url, filterIDs: targetSeqNames)
                }.value
                self.geneStructuresByAlignment[alignmentID] = parsed
                self.recordProvenance(
                    ProvenanceEvent(
                        category: .gff3,
                        toolName: "SeqBench GFF3 Parser",
                        toolVersion: "SeqBench",
                        isBundled: true,
                        parameters: ["source": parsed.sourceFileName],
                        inputSummary: parsed.sourceFileName,
                        outputSummary: "\(parsed.totalGenesParsed) genes (\(parsed.records.count) transcripts)"
                    )
                )
                self.isLoadingFiles = false
                self.loadingStatusText = ""
                self.activeAlignmentTab = .geneFamily
                self.showToast(self.t(
                    "已载入 GFF3：匹配 \(parsed.totalGenesParsed) 个基因结构",
                    "Loaded GFF3: \(parsed.totalGenesParsed) gene models"
                ))
            } catch {
                self.isLoadingFiles = false
                self.loadingStatusText = ""
                self.presentLocalizedError(error)
            }
        }
    }

    public func importHMMERHitsAsFeatures(report: HMMERReport) {
        var addedCount = 0
        for idx in sequences.indices {
            let feats = report.toSequenceFeatures(for: sequences[idx].id)
            if !feats.isEmpty {
                sequences[idx].features.append(contentsOf: feats)
                sequenceByID[sequences[idx].id] = sequences[idx]
                addedCount += feats.count
            }
        }
        hasUnsavedChanges = true
        scheduleAutoSave()
        showToast(t("已导入 \(addedCount) 条 HMMER 结构域特征", "Imported \(addedCount) HMMER domain features"))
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
        activeBlastRunner = nil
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

    // MARK: - 工作区自动保存、启动恢复与 `.seqbench` 项目文件管理

    private func setupWorkspaceAutoSaveObservers() {
        let contentPublishers: [AnyPublisher<Void, Never>] = [
            $sequences.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $alignments.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $trees.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $interProReportsByAlignment.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $interProAnalysesBySequence.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $blastReportsByAlignment.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $blastReportsBySequence.dropFirst().map { _ in () }.eraseToAnyPublisher()
        ]

        Publishers.MergeMany(contentPublishers)
            .sink { [weak self] _ in
                guard let self = self, !self.isRestoringWorkspace else { return }
                if self.hasWorkspaceContent {
                    self.hasUnsavedChanges = true
                }
                self.scheduleAutoSave()
            }
            .store(in: &cancellables)

        let viewStatePublishers: [AnyPublisher<Void, Never>] = [
            $selection.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $activeAlignmentTab.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $alignmentDisplayMode.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $alignmentGeneticCode.dropFirst().map { _ in () }.eraseToAnyPublisher()
        ]

        Publishers.MergeMany(viewStatePublishers)
            .sink { [weak self] _ in
                guard let self = self, !self.isRestoringWorkspace else { return }
                self.scheduleAutoSave()
            }
            .store(in: &cancellables)
    }

    private func toSelectionSnapshot(_ sel: SidebarSelection) -> WorkspaceSelectionSnapshot {
        switch sel {
        case .welcome: return .welcome
        case .sequence(let id): return .sequence(id)
        case .alignment(let id): return .alignment(id)
        case .tree(let id): return .tree(id)
        }
    }

    private func fromSelectionSnapshot(_ snap: WorkspaceSelectionSnapshot) -> SidebarSelection {
        switch snap {
        case .welcome: return .welcome
        case .sequence(let id): return .sequence(id)
        case .alignment(let id): return .alignment(id)
        case .tree(let id): return .tree(id)
        }
    }

    public func makeWorkspaceSnapshot(name: String? = nil) -> WorkspaceSnapshot {
        let displayFrame: Int?
        switch alignmentDisplayMode {
        case .original: displayFrame = nil
        case .proteinFrame(let f): displayFrame = f
        }

        let iprAlign = Dictionary(uniqueKeysWithValues: interProReportsByAlignment.map { ($0.key.uuidString, $0.value) })
        let iprSeq = Dictionary(uniqueKeysWithValues: interProAnalysesBySequence.map { ($0.key.uuidString, $0.value) })
        let blastAlign = Dictionary(uniqueKeysWithValues: blastReportsByAlignment.map { ($0.key.uuidString, $0.value) })
        let blastSeq = Dictionary(uniqueKeysWithValues: blastReportsBySequence.map { ($0.key.uuidString, $0.value) })
        let hmmerAlign = Dictionary(uniqueKeysWithValues: hmmerReportsByAlignment.map { ($0.key.uuidString, $0.value) })
        let gffAlign = Dictionary(uniqueKeysWithValues: geneStructuresByAlignment.map { ($0.key.uuidString, $0.value) })
        let fileMap = openedFileSelections.mapValues { toSelectionSnapshot($0) }

        return WorkspaceSnapshot(
            savedAt: Date(),
            workspaceName: name ?? currentWorkspaceName,
            sequences: sequences,
            alignments: alignments,
            trees: trees,
            interProReportsByAlignment: iprAlign,
            interProAnalysesBySequence: iprSeq,
            blastReportsByAlignment: blastAlign,
            blastReportsBySequence: blastSeq,
            hmmerReportsByAlignment: hmmerAlign,
            geneStructuresByAlignment: gffAlign,
            provenanceEvents: provenanceEvents,
            selection: toSelectionSnapshot(selection),
            activeAlignmentTabRaw: activeAlignmentTab.rawValue,
            alignmentDisplayFrame: displayFrame,
            alignmentGeneticCode: alignmentGeneticCode,
            openedFileMap: fileMap
        )
    }

    private func applyWorkspaceSnapshot(_ snapshot: WorkspaceSnapshot, linkedURL: URL?) {
        isRestoringWorkspace = true
        defer { isRestoringWorkspace = false }

        displayAlignmentCache.removeAll(keepingCapacity: true)
        sequenceSelectionRange = nil
        sequenceScrollToPosition = nil
        pendingPrimerTargetRange = nil
        selectedAlignmentRows = []
        selectedAlignmentColRange = nil
        activeSearchRow = nil

        sequences = snapshot.sequences
        sequenceByID = Dictionary(uniqueKeysWithValues: snapshot.sequences.map { ($0.id, $0) })
        alignments = snapshot.alignments
        trees = snapshot.trees

        interProReportsByAlignment = Dictionary(uniqueKeysWithValues: snapshot.interProReportsByAlignment.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        interProAnalysesBySequence = Dictionary(uniqueKeysWithValues: snapshot.interProAnalysesBySequence.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        blastReportsByAlignment = Dictionary(uniqueKeysWithValues: snapshot.blastReportsByAlignment.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        blastReportsBySequence = Dictionary(uniqueKeysWithValues: snapshot.blastReportsBySequence.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        hmmerReportsByAlignment = Dictionary(uniqueKeysWithValues: snapshot.hmmerReportsByAlignment.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        geneStructuresByAlignment = Dictionary(uniqueKeysWithValues: snapshot.geneStructuresByAlignment.compactMap { k, v in
            UUID(uuidString: k).map { ($0, v) }
        })
        provenanceEvents = snapshot.provenanceEvents

        openedFileSelections = snapshot.openedFileMap.mapValues { fromSelectionSnapshot($0) }
        alignmentGeneticCode = snapshot.alignmentGeneticCode
        if let frame = snapshot.alignmentDisplayFrame {
            alignmentDisplayMode = .proteinFrame(frame)
        } else {
            alignmentDisplayMode = .original
        }
        activeAlignmentTab = AlignmentWorkspaceTab(rawValue: snapshot.activeAlignmentTabRaw) ?? .editor

        let restoredSel = fromSelectionSnapshot(snapshot.selection)
        if selectionExists(restoredSel) {
            selection = restoredSel
        } else if let firstAln = alignments.first {
            selection = .alignment(firstAln.id)
        } else if let firstSeq = sequences.first {
            selection = .sequence(firstSeq.id)
        } else if let firstTree = trees.first {
            selection = .tree(firstTree.id)
        } else {
            selection = .welcome
        }

        currentWorkspaceURL = linkedURL
        currentWorkspaceName = linkedURL?.deletingPathExtension().lastPathComponent ?? snapshot.workspaceName
        lastSavedAt = snapshot.savedAt
        hasUnsavedChanges = false
    }

    private func scheduleAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self = self else { return }
            let snapshot = self.makeWorkspaceSnapshot()
            let autoURL = WorkspaceArchiveCodec.defaultAutoSaveURL()
            let savedOk = await Task.detached(priority: .utility) { () -> Bool in
                do {
                    try WorkspaceArchiveCodec.save(snapshot, to: autoURL)
                    return true
                } catch {
                    return false
                }
            }.value
            if savedOk {
                self.lastSavedAt = snapshot.savedAt
            }
        }
    }

    /// 应用退出前同步落盘，确保最后一次操作不丢失
    public func flushAutoSaveSync() {
        autoSaveTask?.cancel()
        let snapshot = makeWorkspaceSnapshot()
        let autoURL = WorkspaceArchiveCodec.defaultAutoSaveURL()
        try? WorkspaceArchiveCodec.save(snapshot, to: autoURL)
    }

    private func restoreLastSessionOnStartup() async {
        let autoURL = WorkspaceArchiveCodec.defaultAutoSaveURL()
        guard FileManager.default.fileExists(atPath: autoURL.path) else { return }

        let loaded: WorkspaceSnapshot? = await Task.detached(priority: .userInitiated) {
            try? WorkspaceArchiveCodec.load(from: autoURL)
        }.value

        guard let snapshot = loaded, !snapshot.isEmpty else { return }
        applyWorkspaceSnapshot(snapshot, linkedURL: nil)
        showToast(t(
            "已自动恢复上次工作区（\(snapshot.alignments.count) 个比对，\(snapshot.sequences.count) 条序列）",
            "Restored last session (\(snapshot.alignments.count) workspaces, \(snapshot.sequences.count) seqs)"
        ))
    }

    public func saveWorkspace() {
        guard hasWorkspaceContent else {
            showToast(t("当前工作区为空，无需保存", "Workspace is empty"))
            return
        }
        if let url = currentWorkspaceURL {
            let snapshot = makeWorkspaceSnapshot(name: url.deletingPathExtension().lastPathComponent)
            do {
                try WorkspaceArchiveCodec.save(snapshot, to: url)
                try? WorkspaceArchiveCodec.save(snapshot, to: WorkspaceArchiveCodec.defaultAutoSaveURL())
                lastSavedAt = snapshot.savedAt
                hasUnsavedChanges = false
                recordRecentWorkspace(url: url, snapshot: snapshot)
                showToast(t("已保存工作区：\(url.lastPathComponent)", "Saved workspace: \(url.lastPathComponent)"))
            } catch {
                presentError(t("保存工作区失败：\(error.localizedDescription)", "Failed to save workspace: \(error.localizedDescription)"))
            }
        } else {
            saveWorkspaceAs()
        }
    }

    public func saveWorkspaceAs() {
        guard hasWorkspaceContent else {
            showToast(t("当前工作区为空，无需保存", "Workspace is empty"))
            return
        }
        let suggested = currentWorkspaceName.isEmpty
            ? (alignments.first?.name ?? sequences.first?.name ?? "SeqBench_Workspace")
            : currentWorkspaceName
        let safeSuggested = suggested.replacingOccurrences(of: "/", with: "_")

        let panel = NSSavePanel()
        panel.title = t("保存工作区 (.seqbench)", "Save Workspace (.seqbench)")
        panel.nameFieldStringValue = safeSuggested.hasSuffix(".seqbench") ? safeSuggested : "\(safeSuggested).seqbench"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, var url = panel.url {
            if url.pathExtension.lowercased() != "seqbench" {
                url.appendPathExtension("seqbench")
            }
            let wsName = url.deletingPathExtension().lastPathComponent
            let snapshot = makeWorkspaceSnapshot(name: wsName)
            do {
                try WorkspaceArchiveCodec.save(snapshot, to: url)
                try? WorkspaceArchiveCodec.save(snapshot, to: WorkspaceArchiveCodec.defaultAutoSaveURL())
                currentWorkspaceURL = url
                currentWorkspaceName = wsName
                lastSavedAt = snapshot.savedAt
                hasUnsavedChanges = false
                recordRecentWorkspace(url: url, snapshot: snapshot)
                showToast(t("已保存工作区：\(url.lastPathComponent)", "Saved workspace: \(url.lastPathComponent)"))
            } catch {
                presentError(t("保存工作区失败：\(error.localizedDescription)", "Failed to save workspace: \(error.localizedDescription)"))
            }
        }
    }

    public func openWorkspacePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.title = t("打开 SeqBench 工作区 (.seqbench)", "Open SeqBench Workspace (.seqbench)")
        if panel.runModal() == .OK, let url = panel.url {
            loadWorkspace(from: url)
        }
    }

    public func loadWorkspace(from url: URL, completion: (() -> Void)? = nil) {
        isLoadingFiles = true
        loadingStatusText = t("正在载入工作区 \(url.lastPathComponent)...", "Loading workspace \(url.lastPathComponent)...")
        Task.detached(priority: .userInitiated) {
            do {
                let snapshot = try WorkspaceArchiveCodec.load(from: url)
                try? WorkspaceArchiveCodec.save(snapshot, to: WorkspaceArchiveCodec.defaultAutoSaveURL())
                await MainActor.run {
                    self.isLoadingFiles = false
                    self.loadingStatusText = ""
                    self.applyWorkspaceSnapshot(snapshot, linkedURL: url)
                    self.recordRecentWorkspace(url: url, snapshot: snapshot)
                    self.showToast(self.t(
                        "已打开工作区：\(url.deletingPathExtension().lastPathComponent)",
                        "Opened workspace: \(url.deletingPathExtension().lastPathComponent)"
                    ))
                    completion?()
                }
            } catch {
                await MainActor.run {
                    self.isLoadingFiles = false
                    self.loadingStatusText = ""
                    self.presentError(self.t(
                        "无法打开工作区 \(url.lastPathComponent)：\(error.localizedDescription)",
                        "Failed to open workspace \(url.lastPathComponent): \(error.localizedDescription)"
                    ))
                }
            }
        }
    }

    public func requestNewEmptyWorkspace() {
        if hasWorkspaceContent {
            showClearWorkspaceConfirm = true
        } else {
            confirmNewEmptyWorkspace()
        }
    }

    public func confirmNewEmptyWorkspace() {
        cancelCurrentJob()
        isRestoringWorkspace = true
        sequences = []
        sequenceByID = [:]
        alignments = []
        trees = []
        interProReportsByAlignment = [:]
        interProAnalysesBySequence = [:]
        blastReportsByAlignment = [:]
        blastReportsBySequence = [:]
        openedFileSelections = [:]
        displayAlignmentCache.removeAll(keepingCapacity: true)
        sequenceSelectionRange = nil
        sequenceScrollToPosition = nil
        pendingPrimerTargetRange = nil
        selectedAlignmentRows = []
        selectedAlignmentColRange = nil
        activeSearchRow = nil
        selection = .welcome
        activeAlignmentTab = .editor
        alignmentDisplayMode = .original
        currentWorkspaceURL = nil
        currentWorkspaceName = ""
        hasUnsavedChanges = false
        lastSavedAt = nil
        isRestoringWorkspace = false

        let emptySnap = makeWorkspaceSnapshot(name: "")
        let autoURL = WorkspaceArchiveCodec.defaultAutoSaveURL()
        Task.detached(priority: .utility) {
            try? WorkspaceArchiveCodec.save(emptySnap, to: autoURL)
        }
        showToast(t("已新建空白工作区", "Created new empty workspace"))
    }

    private func recordRecentWorkspace(url: URL, snapshot: WorkspaceSnapshot) {
        let canonical = canonicalFileKey(url)
        let entry = RecentWorkspaceEntry(
            path: canonical,
            name: url.deletingPathExtension().lastPathComponent,
            savedAt: snapshot.savedAt,
            sequenceCount: snapshot.sequences.count,
            alignmentCount: snapshot.alignments.count,
            treeCount: snapshot.trees.count
        )
        var list = recentWorkspaces.filter { $0.path != canonical }
        list.insert(entry, at: 0)
        if list.count > 10 {
            list = Array(list.prefix(10))
        }
        recentWorkspaces = list
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Self.recentWorkspacesDefaultsKey)
        }
    }

    private static func loadRecentWorkspaces() -> [RecentWorkspaceEntry] {
        guard let data = UserDefaults.standard.data(forKey: recentWorkspacesDefaultsKey),
              let list = try? JSONDecoder().decode([RecentWorkspaceEntry].self, from: data) else {
            return []
        }
        return list.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: - 通用特征写入与批量理化导出

    @discardableResult
    public func importFeatures(_ incoming: [SequenceFeature], into sequenceID: UUID, categoryLabel: String) -> Int {
        guard !incoming.isEmpty else {
            showToast(t("无\(categoryLabel)特征可写入", "No \(categoryLabel) features to import"))
            return 0
        }

        var addedCount = 0
        if let idx = sequences.firstIndex(where: { $0.id == sequenceID }) {
            let existingKeys = Set(sequences[idx].features.map { "\($0.type)|\($0.label)|\($0.start)|\($0.end)|\($0.strand)" })
            let uniqueNew = incoming.filter { !existingKeys.contains("\($0.type)|\($0.label)|\($0.start)|\($0.end)|\($0.strand)") }
            if !uniqueNew.isEmpty {
                sequences[idx].features.append(contentsOf: uniqueNew)
                sequenceByID[sequences[idx].id] = sequences[idx]
                addedCount = uniqueNew.count
            }
        }

        for aIdx in alignments.indices {
            if let sIdx = alignments[aIdx].sequences.firstIndex(where: { $0.id == sequenceID }) {
                let existingKeys = Set(alignments[aIdx].sequences[sIdx].features.map { "\($0.type)|\($0.label)|\($0.start)|\($0.end)|\($0.strand)" })
                let uniqueNew = incoming.filter { !existingKeys.contains("\($0.type)|\($0.label)|\($0.start)|\($0.end)|\($0.strand)") }
                if !uniqueNew.isEmpty {
                    alignments[aIdx].sequences[sIdx].features.append(contentsOf: uniqueNew)
                    if addedCount == 0 {
                        addedCount = uniqueNew.count
                    }
                }
            }
        }

        if addedCount > 0 {
            showToast(t("已写入 \(addedCount) 条\(categoryLabel)注释", "Imported \(addedCount) \(categoryLabel) features"))
        } else {
            showToast(t("所有\(categoryLabel)注释已存在，未重复写入", "All \(categoryLabel) features already exist"))
        }
        return addedCount
    }

    public func exportBatchProtParamTSV(records: [SequenceRecord], baseName: String) {
        let proteins = records.filter { !$0.type.isNucleic }
        guard !proteins.isEmpty else {
            showToast(t("没有可导出的蛋白质序列", "No protein sequences available to export"))
            return
        }
        let props = ProteinPropertiesEngine.analyzeBatch(proteins)
        let tsv = ProteinPropertiesEngine.toTSV(props)
        let safeName = baseName.replacingOccurrences(of: "/", with: "_")
        saveText(tsv, defaultName: "\(safeName)_protparam.tsv", allowedExtensions: ["tsv"])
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
        if let iprErr = error as? InterProError {
            switch iprErr {
            case .featureDisabled:
                presentError(t(
                    "在线 Domain 分析（EBI InterProScan）默认关闭。请先在「设置 (⌘,)」或 Domain 弹窗中手动开启后再执行。",
                    "Online EBI InterProScan analysis is disabled by default. Enable it in Settings (⌘,) or the Domain dialog first."
                ))
                return
            case .invalidEmail:
                presentError(t(
                    "EMBL-EBI InterProScan 接口要求填写有效的联系邮箱。请在设置或弹窗中输入您的邮箱地址。",
                    "EMBL-EBI InterProScan requires a valid contact email address. Enter it in Settings or the dialog."
                ))
                return
            case .batchLimitExceeded(let maxCount):
                presentError(t(
                    "单次在线提交上限为 \(maxCount) 条序列（遵循 EBI 公平使用限制）。更大批量请在超算端运行本地 InterProScan。",
                    "Maximum \(maxCount) sequences per online run (EMBL-EBI fair-use policy). Use local/HPC InterProScan for larger batches."
                ))
                return
            default:
                presentError(iprErr.localizedDescription)
                return
            }
        }
        if let blastErr = error as? BlastError {
            switch blastErr {
            case .onlineDisabled:
                presentError(t(
                    "NCBI 在线 BLAST 默认关闭。请先在「设置 (⌘,)」或 BLAST 弹窗中手动开启后再提交。",
                    "Online NCBI BLAST is disabled by default. Enable it in Settings (⌘,) or the BLAST dialog first."
                ))
                return
            case .blastNotInstalled(let prog):
                presentError(t(
                    "未检测到本地 BLAST+ 程序（\(prog)）。请在「设置 (⌘,)」中配置 BLAST+ bin 目录，或安装 NCBI BLAST+（如 brew install blast / conda install -c bioconda blast）。",
                    "Local BLAST+ executable '\(prog)' not found. Configure BLAST+ bin directory in Settings (⌘,) or install BLAST+."
                ))
                return
            default:
                presentError(blastErr.localizedDescription)
                return
            }
        }
        presentError(error.localizedDescription)
    }

    public func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}
