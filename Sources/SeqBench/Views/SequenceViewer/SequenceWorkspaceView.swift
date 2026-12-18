import SwiftUI
import SeqBenchCore

private extension TranslationOverlayMode {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .none: return lang.t("关闭翻译", "Off")
        case .frame1: return lang.t("+1 阅读框", "+1 Frame")
        case .threeFrames: return lang.t("正链 3 框 (+1/+2/+3)", "+1, +2, +3 Frames")
        case .sixFrames: return lang.t("正负 6 框全部显示", "All 6 Frames")
        }
    }
}

private enum SequenceWorkspaceTab: Hashable, Identifiable {
    case sequence
    case properties
    case digest
    case primers
    case domains
    case blast

    var id: Self { self }

    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .sequence: return lang.t("序列", "Sequence")
        case .properties: return lang.t("理化性质", "Properties")
        case .digest: return lang.t("酶切/胶图", "Digest")
        case .primers: return lang.t("引物", "Primers")
        case .domains: return lang.t("结构域", "Domains")
        case .blast: return "BLAST"
        }
    }
}

/// 单序列查看、理化性质、限制性酶切与引物设计工作区（Liquid Glass 浮空控制栏）
struct SequenceWorkspaceView: View {
    @ObservedObject var viewModel: AppViewModel
    let record: SequenceRecord

    @State private var searchQuery: String = ""
    @State private var supportIUPAC: Bool = true
    @State private var searchRevComp: Bool = true
    @State private var searchHits: [SearchHit] = []
    @State private var activeHitIndex: Int = 0
    @State private var activeTab: SequenceWorkspaceTab = .sequence

    private var domainAnalysis: InterProSequenceAnalysis? {
        viewModel.interProAnalysesBySequence[record.id]
    }

    private var blastReport: BlastReport? {
        viewModel.blastReportsBySequence[record.id]
    }

    private var visibleTabs: [SequenceWorkspaceTab] {
        var tabs: [SequenceWorkspaceTab] = [.sequence, .properties]
        if record.type.isNucleic {
            tabs.append(.digest)
            tabs.append(.primers)
        }
        if viewModel.interProSettings.isEnabled || domainAnalysis != nil {
            tabs.append(.domains)
        }
        if blastReport != nil {
            tabs.append(.blast)
        }
        return tabs
    }

    private func jumpToRange(_ range: ClosedRange<Int>) {
        activeTab = .sequence
        let lo = min(record.length, max(1, range.lowerBound))
        let hi = min(record.length, max(lo, range.upperBound))
        viewModel.sequenceSelectionRange = lo...hi
        viewModel.sequenceScrollToPosition = lo
    }

    var body: some View {
        Group {
            switch activeTab {
            case .properties:
                SequencePropertiesView(
                    viewModel: viewModel,
                    record: record,
                    onJumpToRange: jumpToRange
                )
            case .digest where record.type.isNucleic:
                RestrictionDigestView(
                    viewModel: viewModel,
                    record: record,
                    onJumpToRange: jumpToRange
                )
            case .primers where record.type.isNucleic:
                PrimerDesignView(
                    viewModel: viewModel,
                    record: record,
                    onJumpToRange: jumpToRange
                )
            case .domains where (viewModel.interProSettings.isEnabled || domainAnalysis != nil):
                InterProDomainView(
                    viewModel: viewModel,
                    analyses: domainAnalysis.map { [$0] } ?? [],
                    title: record.name,
                    onRunAgain: {
                        viewModel.openInterProDialog(forSequence: record.id)
                    },
                    onJumpToRange: { _, range in
                        jumpToRange(range)
                    }
                )
            case .blast where blastReport != nil:
                BlastResultsView(
                    viewModel: viewModel,
                    report: blastReport,
                    onRunAgain: {
                        viewModel.openBlastDialog(forSequence: record.id)
                    },
                    onJumpToQueryRange: { _, range in
                        jumpToRange(range)
                    }
                )
            default:
                SequenceCanvasView(
                    record: record,
                    config: viewModel.sequenceConfig,
                    searchHits: searchHits,
                    activeHitIndex: activeHitIndex,
                    selectionRange: $viewModel.sequenceSelectionRange,
                    scrollToPosition: viewModel.sequenceScrollToPosition,
                    language: viewModel.language,
                    onCopyText: { text, toast in
                        viewModel.copyToPasteboard(text)
                        viewModel.showToast(toast)
                    },
                    onPasteClipboard: {
                        viewModel.pasteFromClipboard()
                    }
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 7) {
                // 第一行：左侧功能标签页 + 右侧全局序列分析入口
                HStack(spacing: 10) {
                    Picker("", selection: $activeTab) {
                        ForEach(visibleTabs) { tab in
                            Text(tab.localizedName(viewModel.language)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    Spacer(minLength: 8)

                    Button {
                        viewModel.openBlastDialog(forSequence: record.id)
                    } label: {
                        Label("BLAST", systemImage: "bolt.horizontal.circle")
                    }
                    .controlSize(.regular)
                    .disabled(viewModel.isRunningJob)
                    .help(viewModel.t("运行本地或 NCBI 在线 BLAST 搜索", "Run Local or Online NCBI BLAST Search"))

                    Button {
                        viewModel.openInterProDialog(forSequence: record.id)
                    } label: {
                        Label(viewModel.t("结构域", "Domains"), systemImage: "puzzlepiece.extension")
                    }
                    .controlSize(.regular)
                    .disabled(viewModel.isRunningJob)
                    .help(viewModel.interProSettings.isEnabled
                          ? viewModel.t("运行 EBI InterProScan 在线 Domain 分析", "Run EBI InterProScan Online Domain Analysis")
                          : viewModel.t("EBI InterProScan 在线 Domain 分析（默认关闭，点击可手动开启）", "EBI InterProScan Online Domain Analysis (Disabled by default; click to opt in)"))

                    Button {
                        viewModel.openAlignmentDialog()
                    } label: {
                        Label(viewModel.t("多序列比对...", "Align..."), systemImage: "text.alignleft")
                    }
                    .controlSize(.regular)
                    .disabled(viewModel.sequences.count < 2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .seqGlassBar(cornerRadius: 13)

                // 第二行：仅在「序列」画布页显示的排版/翻译/检索控制条
                if activeTab == .sequence {
                    HStack(spacing: 10) {
                        HStack(spacing: 4) {
                            Text(viewModel.t("行长：", "Line:"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $viewModel.sequenceConfig.lineLength) {
                                Text("60").tag(60)
                                Text("80").tag(80)
                                Text("100").tag(100)
                                Text("120").tag(120)
                            }
                            .labelsHidden()
                            .frame(width: 66)
                        }

                        if record.type.isNucleic {
                            Picker(viewModel.t("翻译轨", "Translation"), selection: $viewModel.sequenceConfig.translationMode) {
                                ForEach(TranslationOverlayMode.allCases) { mode in
                                    Text(mode.localizedName(viewModel.language)).tag(mode)
                                }
                            }
                            .frame(width: 195)
                        }

                        Divider().frame(height: 16)

                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField(viewModel.t("搜索序列或坐标（如 ATG 或 120）", "Motif or pos (e.g. ATG or 120)"), text: $searchQuery)
                                .textFieldStyle(.plain)
                                .frame(width: 210)
                                .onSubmit { runSearchOrJump() }
                            if !searchQuery.isEmpty {
                                Button {
                                    searchQuery = ""
                                    searchHits = []
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                        if !searchHits.isEmpty {
                            Text("\(activeHitIndex + 1)/\(searchHits.count)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Button { stepHit(-1) } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless)
                            Button { stepHit(1) } label: { Image(systemName: "chevron.down") }
                                .buttonStyle(.borderless)
                        }

                        Spacer()

                        if record.type.isNucleic {
                            Menu(viewModel.t("翻译导出", "Translate")) {
                                ForEach([1, 2, 3, -1, -2, -3], id: \.self) { frame in
                                    let tag = frame > 0 ? "+\(frame)" : "\(frame)"
                                    Button(viewModel.t("阅读框 \(tag) → 生成新蛋白序列", "Frame \(tag) → New Protein")) {
                                        viewModel.createTranslatedProtein(of: record.id, frame: frame, table: viewModel.sequenceConfig.geneticCode)
                                    }
                                }
                            }
                            .controlSize(.regular)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .seqGlassBar(cornerRadius: 12)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if activeTab == .sequence {
                HStack(spacing: 12) {
                    Text("\(record.name) (\(record.type.localizedName(viewModel.language)), \(record.ungappedLength) \(record.type.unitLabel))")
                        .font(.system(size: 13, weight: .semibold))
                    if let gc = record.gcContent {
                        Text(String(format: "GC: %.1f%%", gc * 100))
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let range = viewModel.sequenceSelectionRange {
                        let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
                        let subRec = SequenceRecord(name: "sel", rawSequence: sub, type: record.type)
                        Divider().frame(height: 12)
                        Text(viewModel.t(
                            "已选：\(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))",
                            "Selected: \(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))"
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                        if let subGC = subRec.gcContent {
                            Text(String(format: "GC: %.1f%%", subGC * 100))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Button(viewModel.t("复制序列", "Copy Seq")) {
                            viewModel.copyToPasteboard(sub)
                            viewModel.showToast(viewModel.t("已复制选中序列（\(sub.count) \(record.type.unitLabel)）", "Copied selection (\(sub.count) \(record.type.unitLabel))"))
                        }
                        .controlSize(.mini)
                        if record.type.isNucleic {
                            Button(viewModel.t("复制反向互补", "Copy RevComp")) {
                                let rc = TranslationEngine.reverseComplement(sub)
                                viewModel.copyToPasteboard(rc)
                                viewModel.showToast(viewModel.t("已复制反向互补（\(rc.count) bp）", "Copied RevComp (\(rc.count) bp)"))
                            }
                            .controlSize(.mini)
                            Button(viewModel.t("复制翻译 (+1)", "Copy AA (+1)")) {
                                let aa = TranslationEngine.translateString(sub, frame: 1, table: viewModel.sequenceConfig.geneticCode)
                                viewModel.copyToPasteboard(aa)
                                viewModel.showToast(viewModel.t("已复制翻译蛋白（\(aa.count) aa）", "Copied translation (\(aa.count) aa)"))
                            }
                            .controlSize(.mini)
                            Button(viewModel.t("设计引物", "Design Primers")) {
                                viewModel.pendingPrimerTargetRange = range
                                activeTab = .primers
                            }
                            .controlSize(.mini)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .seqGlassCapsule()
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
        .onAppear { viewModel.recomputeSequenceORFs(for: record) }
        .onChange(of: record.id) { _, _ in
            viewModel.sequenceSelectionRange = nil
            viewModel.pendingPrimerTargetRange = nil
            searchHits = []
            activeTab = .sequence
            viewModel.recomputeSequenceORFs(for: record)
        }
        .onChange(of: domainAnalysis?.id) { _, newID in
            if newID != nil {
                activeTab = .domains
            }
        }
        .onChange(of: blastReport?.id) { _, newID in
            if newID != nil {
                activeTab = .blast
            }
        }
        .onChange(of: viewModel.sequenceConfig.geneticCode) { _, _ in
            viewModel.recomputeSequenceORFs(for: record)
        }
        .onChange(of: viewModel.sequenceMinORFLength) { _, _ in
            viewModel.recomputeSequenceORFs(for: record)
        }
    }

    private func runSearchOrJump() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchHits = []
            return
        }
        if let pos = Int(trimmed) {
            let clamped = min(record.length, max(1, pos))
            viewModel.sequenceSelectionRange = clamped...clamped
            viewModel.sequenceScrollToPosition = clamped
            searchHits = []
            return
        }
        if trimmed.contains("..") {
            let parts = trimmed.components(separatedBy: "..")
            if parts.count == 2, let s = Int(parts[0]), let e = Int(parts[1]) {
                let lo = min(record.length, max(1, min(s, e)))
                let hi = min(record.length, max(1, max(s, e)))
                viewModel.sequenceSelectionRange = lo...hi
                viewModel.sequenceScrollToPosition = lo
                searchHits = []
                return
            }
        }

        let hits = TranslationEngine.search(
            in: record.rawSequence,
            query: trimmed,
            isNucleic: record.type.isNucleic,
            supportIUPAC: supportIUPAC,
            searchReverseComplement: searchRevComp
        )
        searchHits = hits
        activeHitIndex = 0
        if let first = hits.first {
            viewModel.sequenceSelectionRange = first.start...first.end
            viewModel.sequenceScrollToPosition = first.start
        }
    }

    private func stepHit(_ delta: Int) {
        guard !searchHits.isEmpty else { return }
        activeHitIndex = (activeHitIndex + delta + searchHits.count) % searchHits.count
        let hit = searchHits[activeHitIndex]
        viewModel.sequenceSelectionRange = hit.start...hit.end
        viewModel.sequenceScrollToPosition = hit.start
    }
}
