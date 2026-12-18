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
    @Published public var isLoadingFiles: Bool = false
    @Published public var loadingStatusText: String = ""
    @Published public var findTriggerCount: Int = 0
    @Published public var selectedAlignmentRows: Set<Int> = []
    @Published public var selectedAlignmentColRange: ClosedRange<Int>? = nil
    @Published public var activeSearchRow: Int? = nil
    @Published public var toastMessage: String? = nil

    @Published public var alertMessage: String?
    @Published public var showAlert: Bool = false

    private var activeAlignmentRunner: AlignmentRunner?
    private var activeTreeRunner: TreeRunner?
    private var activeTask: Task<Void, Never>?
    private var orfTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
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
        refreshToolStatuses()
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
