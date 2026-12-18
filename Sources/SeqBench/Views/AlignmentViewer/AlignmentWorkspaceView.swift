import AppKit
import SwiftUI
import SeqBenchCore

/// 多序列文档同窗标签页
public enum AlignmentWorkspaceTab: String, CaseIterable, Identifiable {
    case editor = "Editor"
    case matrix = "Matrix"
    case tree = "Tree"
    case geneFamily = "GeneFamily"
    case properties = "Properties"
    case cloning = "Cloning"
    case domains = "Domains"
    case blast = "BLAST"
    case text = "Text"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .editor: return lang.t("编辑器", "Editor")
        case .matrix: return lang.t("相似度矩阵", "Matrix")
        case .tree: return lang.t("进化树", "Tree")
        case .geneFamily: return lang.t("三联图", "Gene Family")
        case .properties: return lang.t("理化性质", "Properties")
        case .cloning: return lang.t("酶切与引物", "Digest & Primers")
        case .domains: return lang.t("结构域", "Domains")
        case .blast: return "BLAST"
        case .text: return lang.t("纯文本", "Text")
        }
    }
}

/// 比对视图序列显示模式（原地 DNA ↔ 翻译蛋白切换）
public enum AlignmentDisplayMode: Hashable, Identifiable {
    case original
    case proteinFrame(Int)

    public var id: String {
        switch self {
        case .original: return "orig"
        case .proteinFrame(let f): return "aa_\(f)"
        }
    }

    public func shortBadge(_ lang: AppLanguage) -> String {
        switch self {
        case .original: return "DNA"
        case .proteinFrame(let f): return lang.t("蛋白 +\(f)", "AA +\(f)")
        }
    }
}

/// MacVector 风格多序列工作区（原生 Apple Liquid Glass 悬浮控制条，内容画布延伸至玻璃下方）
struct AlignmentWorkspaceView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult

    @State private var textFormat: Int = 0
    @State private var customLineLengthText: String = "80"
    @State private var previewText: String = ""
    @State private var previewIsTruncated: Bool = false
    @State private var isGeneratingPreview: Bool = false

    // ⌘F / Ctrl+F 序列检索状态
    @State private var isSearchPresented: Bool = false
    @State private var searchMode: AlignmentSearchMode = .name
    @State private var searchQuery: String = ""
    @State private var searchHits: [AlignmentSearchHit] = []
    @State private var activeHitIndex: Int = 0
    @State private var scrollRequestID: Int = 0
    @State private var isSearching: Bool = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var isSearchFieldFocused: Bool

    @State private var treeOptions = TreeRenderOptions()
    @State private var treeZoom: CGFloat = 1.0
    @State private var selectedTreeNodeID: UUID?
    @State private var molecularRowIndex: Int = 0

    private enum AlignmentSearchMode: Int, CaseIterable, Identifiable {
        case name = 0
        case motif = 1

        var id: Int { rawValue }
    }

    private var activeAlignment: AlignmentResult {
        viewModel.cachedDisplayAlignment(for: alignment)
    }

    private var currentCanvasHighlight: AlignmentCanvasHighlight {
        guard isSearchPresented, !searchHits.isEmpty else {
            return AlignmentCanvasHighlight(scrollRequestID: scrollRequestID)
        }
        let safeIdx = min(max(0, activeHitIndex), searchHits.count - 1)
        let activeHit = searchHits[safeIdx]
        // 限制 matchedRows 集合构建规模，保证极端全命中时仍 O(1)
        let matchedRows = Set(searchHits.prefix(2_000).map(\.row))
        return AlignmentCanvasHighlight(
            activeRow: activeHit.row,
            activeColRange: activeHit.colRange,
            matchedRows: matchedRows,
            scrollRequestID: scrollRequestID
        )
    }

    private var linkedTree: TreeResult? {
        viewModel.latestTree(for: alignment.id)
    }

    private var linkedInterProReport: InterProWorkspaceReport? {
        viewModel.interProReportsByAlignment[alignment.id]
    }

    private var linkedBlastReport: BlastReport? {
        viewModel.blastReportsByAlignment[alignment.id]
    }

    /// 默认显示核心工作区标签页（含理化性质与核酸酶切/引物）；开启结构域或产生 BLAST 结果后自动显示对应标签页
    private var visibleTabs: [AlignmentWorkspaceTab] {
        var tabs: [AlignmentWorkspaceTab] = [.editor, .matrix, .tree, .geneFamily, .properties]
        if alignment.sequenceType.isNucleic {
            tabs.append(.cloning)
        }
        if viewModel.interProSettings.isEnabled || linkedInterProReport != nil {
            tabs.append(.domains)
        }
        if linkedBlastReport != nil {
            tabs.append(.blast)
        }
        tabs.append(.text)
        return tabs
    }

    var body: some View {
        tabBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                floatingHeader
            }
            .onAppear {
                customLineLengthText = "\(viewModel.alignmentConfig.lineLength)"
            }
            .onChange(of: alignment.id) { _, _ in
                viewModel.alignmentDisplayMode = .original
                viewModel.selectedAlignmentRows = []
                viewModel.selectedAlignmentColRange = nil
                viewModel.activeSearchRow = nil
                selectedTreeNodeID = nil
                molecularRowIndex = 0
                if !alignment.sequenceType.isNucleic && viewModel.activeAlignmentTab == .cloning {
                    viewModel.activeAlignmentTab = .properties
                }
                resetSearchState(closeBar: false)
                if !searchQuery.isEmpty {
                    runSearch(autoScroll: true)
                }
            }
            .onChange(of: viewModel.alignmentConfig.lineLength) { _, newValue in
                customLineLengthText = "\(newValue)"
            }
            .onChange(of: viewModel.findTriggerCount) { _, _ in
                openAndFocusSearch()
            }
            .onChange(of: searchQuery) { _, _ in
                runSearch(autoScroll: true)
            }
            .onChange(of: searchMode) { _, _ in
                runSearch(autoScroll: true)
            }
            .onChange(of: viewModel.interProSettings.isEnabled) { _, enabled in
                if !enabled && viewModel.activeAlignmentTab == .domains && linkedInterProReport == nil {
                    viewModel.activeAlignmentTab = .editor
                }
            }
    }

    // MARK: - 悬浮 Liquid Glass 头部（零实色灰条，零侧栏台阶缝隙）

    private var floatingHeader: some View {
        VStack(spacing: 8) {
            // 第一行：左侧 4 标签页液态玻璃胶囊 + 右侧统计胶囊
            SeqGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach(visibleTabs) { tab in
                            let isActive = (viewModel.activeAlignmentTab == tab)
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    viewModel.activeAlignmentTab = tab
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: iconName(for: tab))
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(tab.localizedName(viewModel.language))
                                        .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                                        .lineLimit(1)
                                    if (tab == .tree && linkedTree != nil)
                                        || (tab == .geneFamily && (viewModel.hmmerReportsByAlignment[alignment.id] != nil || viewModel.geneStructuresByAlignment[alignment.id] != nil))
                                        || (tab == .domains && linkedInterProReport != nil)
                                        || (tab == .blast && linkedBlastReport != nil) {
                                        Circle()
                                            .fill(Color.green)
                                            .frame(width: 7, height: 7)
                                    }
                                }
                                .padding(.horizontal, visibleTabs.count >= 6 ? 11 : 14)
                                .padding(.vertical, 6)
                                .fixedSize(horizontal: true, vertical: false)
                                .background(
                                    isActive ? Color.accentColor.opacity(0.18) : Color.clear,
                                    in: Capsule()
                                )
                                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .seqInteractiveGlassCapsule()

                    Spacer(minLength: 8)

                    HStack(spacing: 10) {
                        Text(viewModel.t(
                            "\(activeAlignment.sequences.count) 条 × \(activeAlignment.alignmentLength) 列",
                            "\(activeAlignment.sequences.count) seqs × \(activeAlignment.alignmentLength) cols"
                        ))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(viewModel.t(
                            String(format: "保守 %.1f%% · 变异 %d", activeAlignment.statistics.identityPercentage, activeAlignment.statistics.variableColumns),
                            String(format: "Conserved %.1f%% · Var %d", activeAlignment.statistics.identityPercentage, activeAlignment.statistics.variableColumns)
                        ))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .seqGlassCapsule()
                }
            }

            // 第二行：MacVector 快捷操作液态玻璃条（仅在编辑器标签显示，保持界面克制）
            if viewModel.activeAlignmentTab == .editor {
                macVectorGlassBar
            }

            // ⌘F / Ctrl+F 悬浮检索条（按序列名 / #行号 / 序列基序高速检索并精准定位）
            if isSearchPresented && viewModel.activeAlignmentTab == .editor {
                searchGlassBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // 未比对提示胶囊（仅多条未比对序列时显示）
            if alignment.isUnaligned && alignment.sequences.count >= 2 && viewModel.activeAlignmentTab == .editor {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(Color.orange)
                    Text(viewModel.t(
                        "当前序列尚未比对（已右补 '-' 预览），点击右侧按钮原地运行 MAFFT 或 MUSCLE。",
                        "Sequences are unaligned (right-padded for preview). Click to align in place."
                    ))
                    .font(.system(size: 13))
                    Spacer()
                    Button(viewModel.t("MAFFT 原地比对", "Align with MAFFT")) {
                        viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftAuto)
                    }
                    .controlSize(.regular)
                    .seqProminentGlassButton()

                    Button("MUSCLE 5") {
                        viewModel.alignInPlace(alignmentID: alignment.id, engine: .muscle5)
                    }
                    .controlSize(.regular)
                    .seqSubtleGlassButton()

                    if viewModel.isToolAvailable("Clustal Omega") {
                        Button("Clustal Omega") {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .clustalOmega)
                        }
                        .controlSize(.regular)
                        .seqSubtleGlassButton()
                    } else {
                        Button(viewModel.t("内置比对", "Built-in")) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .builtInProgressive)
                        }
                        .controlSize(.regular)
                        .seqSubtleGlassButton()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .seqGlassBar(cornerRadius: 12)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var macVectorGlassBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if alignment.sequenceType.isNucleic {
                    Menu {
                        Button(viewModel.t("DNA / RNA（原始核酸）", "DNA / RNA (Original)")) { viewModel.alignmentDisplayMode = .original }
                        Divider()
                        Button(viewModel.t("翻译视图 +1 框（氨基酸）", "Translate Frame +1 (Amino Acids)")) { viewModel.alignmentDisplayMode = .proteinFrame(1) }
                        Button(viewModel.t("翻译视图 +2 框（氨基酸）", "Translate Frame +2 (Amino Acids)")) { viewModel.alignmentDisplayMode = .proteinFrame(2) }
                        Button(viewModel.t("翻译视图 +3 框（氨基酸）", "Translate Frame +3 (Amino Acids)")) { viewModel.alignmentDisplayMode = .proteinFrame(3) }
                    } label: {
                        Label(viewModel.alignmentDisplayMode.shortBadge(viewModel.language), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .controlSize(.regular)
                } else {
                    Label(viewModel.t("蛋白", "Protein"), systemImage: "atom")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.16), in: Capsule())
                }

                Menu {
                    Button(viewModel.t("从文件添加序列...", "Add from Files...")) {
                        viewModel.openAppendFilesPanel(for: alignment.id)
                    }
                    Button(viewModel.t("粘贴追加序列...", "Paste Additional Sequences...")) {
                        viewModel.openAppendPasteSheet(for: alignment.id)
                    }
                } label: {
                    Label(viewModel.t("添加序列", "Add Seqs"), systemImage: "plus.square.on.square")
                }
                .controlSize(.regular)

                Menu {
                    Section(viewModel.t("MAFFT 系列", "MAFFT Family")) {
                        Button(AlignmentEngine.mafftAuto.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftAuto)
                        }
                        Button(AlignmentEngine.mafftLinsi.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftLinsi)
                        }
                        Button(AlignmentEngine.mafftGinsi.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftGinsi)
                        }
                        Button(AlignmentEngine.mafftEinsi.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftEinsi)
                        }
                        Button(AlignmentEngine.mafftFftns2.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .mafftFftns2)
                        }
                    }
                    Section("MUSCLE 5 / Clustal Omega") {
                        Button(AlignmentEngine.muscle5.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .muscle5)
                        }
                        Button(AlignmentEngine.muscle5Super5.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .muscle5Super5)
                        }
                        if viewModel.isToolAvailable("Clustal Omega") {
                            Button(AlignmentEngine.clustalOmega.localizedName(viewModel.language)) {
                                viewModel.alignInPlace(alignmentID: alignment.id, engine: .clustalOmega)
                            }
                        }
                        if viewModel.isToolAvailable("Kalign") {
                            Button(AlignmentEngine.kalign.localizedName(viewModel.language)) {
                                viewModel.alignInPlace(alignmentID: alignment.id, engine: .kalign)
                            }
                        }
                    }
                    Section(viewModel.t("内置零依赖引擎", "Built-in (No External Tool)")) {
                        Button(AlignmentEngine.builtInProgressive.localizedName(viewModel.language)) {
                            viewModel.alignInPlace(alignmentID: alignment.id, engine: .builtInProgressive)
                        }
                    }
                } label: {
                    Label(viewModel.t("比对", "Align"), systemImage: "text.alignleft")
                }
                .controlSize(.regular)
                .disabled(alignment.sequences.count < 2 || viewModel.isRunningJob)

                Menu {
                    Section(viewModel.t("内置距离法与简约法", "Built-in Distance & Parsimony")) {
                        Button(viewModel.t("邻接法 NJ（K2P / Poisson，100 次自展）", "Neighbor-Joining (K2P / Poisson, 100 BS)")) {
                            let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                            viewModel.runQuickTree(for: alignment.id, method: .nj, model: model, bootstrap: 100)
                        }
                        Button(viewModel.t("BioNJ 方差加权邻接法（100 次自展）", "BioNJ Variance-Weighted (100 BS)")) {
                            let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                            viewModel.runQuickTree(for: alignment.id, method: .bionj, model: model, bootstrap: 100)
                        }
                        Button(viewModel.t("UPGMA 超度量树（100 次自展）", "UPGMA Ultrametric (100 BS)")) {
                            let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                            viewModel.runQuickTree(for: alignment.id, method: .upgma, model: model, bootstrap: 100)
                        }
                        Button(viewModel.t("WPGMA 加权组平均（100 次自展）", "WPGMA McQuitty (100 BS)")) {
                            let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                            viewModel.runQuickTree(for: alignment.id, method: .wpgma, model: model, bootstrap: 100)
                        }
                        Button(viewModel.t("最大简约法 MP（Fitch + NNI，100 次自展）", "Maximum Parsimony (Fitch + NNI, 100 BS)")) {
                            viewModel.runQuickTree(for: alignment.id, method: .maximumParsimony, model: .pDistance, bootstrap: 100)
                        }
                    }
                    Section(viewModel.t("最大似然 ML 引擎", "Maximum Likelihood Engines")) {
                        if viewModel.isToolAvailable("FastTree") {
                            Button(viewModel.t("FastTree（近似最大似然）", "FastTree (Approx. ML)")) {
                                viewModel.runQuickTree(for: alignment.id, method: .fastTree, model: .pDistance, bootstrap: 0)
                            }
                        }
                        if viewModel.isToolAvailable("IQ-TREE") {
                            Button(viewModel.t("IQ-TREE 2/3（ModelFinder + UFBoot）", "IQ-TREE 2/3 (ModelFinder + UFBoot)")) {
                                viewModel.runQuickTree(for: alignment.id, method: .iqtree, model: .pDistance, bootstrap: 1000)
                            }
                        }
                        if viewModel.isToolAvailable("RAxML-NG") {
                            Button(viewModel.t("RAxML-NG（最大似然 + 100 次自展）", "RAxML-NG (ML + 100 BS)")) {
                                viewModel.runQuickTree(for: alignment.id, method: .raxmlNG, model: .pDistance, bootstrap: 100)
                            }
                        }
                    }
                    Divider()
                    Button(viewModel.t("更多建树参数...", "Custom Tree Options...")) {
                        viewModel.openTreeDialog(sourceAlignmentID: alignment.id)
                    }
                } label: {
                    Label(viewModel.t("建树", "Phylogeny"), systemImage: "point.3.connected.trianglepath.dotted")
                }
                .controlSize(.regular)
                .disabled(alignment.sequences.count < 3 || viewModel.isRunningJob)

                Button {
                    viewModel.openInterProDialog(forAlignment: alignment.id)
                } label: {
                    Label(viewModel.t("结构域", "Domains"), systemImage: "puzzlepiece.extension")
                }
                .controlSize(.regular)
                .disabled(alignment.sequences.isEmpty || viewModel.isRunningJob)
                .help(viewModel.interProSettings.isEnabled
                      ? viewModel.t("运行 EBI InterProScan 在线 Domain 分析", "Run EBI InterProScan Online Domain Analysis")
                      : viewModel.t("EBI InterProScan 在线 Domain 分析（默认关闭，点击可手动开启）", "EBI InterProScan Online Domain Analysis (Disabled by default; click to opt in)"))

                Button {
                    viewModel.openBlastDialog(forAlignment: alignment.id)
                } label: {
                    Label("BLAST", systemImage: "bolt.horizontal.circle")
                }
                .controlSize(.regular)
                .disabled(alignment.sequences.isEmpty || viewModel.isRunningJob)
                .help(viewModel.t("运行本地（选序列/本地库）或 NCBI 在线 BLAST", "Run Local or Online NCBI BLAST"))

                Divider().frame(height: 16)

                Toggle(isOn: $viewModel.alignmentConfig.useDotsForMatches) {
                    Label(viewModel.t("点号", "Dots"), systemImage: "ellipsis.rectangle")
                }
                .toggleStyle(.button)
                .controlSize(.regular)

                Toggle(isOn: Binding(
                    get: { viewModel.alignmentConfig.layoutMode == .wrapped },
                    set: { viewModel.alignmentConfig.layoutMode = $0 ? .wrapped : .continuous }
                )) {
                    Label(viewModel.t("换行", "Wrap"), systemImage: "arrow.uturn.left.square")
                }
                .toggleStyle(.button)
                .controlSize(.regular)

                Menu {
                    Button(viewModel.t("无空隙（连续网格）", "No Gaps (Contiguous Grid)")) { viewModel.alignmentConfig.blockingSize = 0 }
                    Button(viewModel.t("每 3 位分组（密码子）", "Block by 3 (Codons)")) { viewModel.alignmentConfig.blockingSize = 3 }
                    Button(viewModel.t("每 10 位分组", "Block by 10")) { viewModel.alignmentConfig.blockingSize = 10 }
                } label: {
                    Label(
                        viewModel.alignmentConfig.blockingSize == 0
                            ? viewModel.t("分组：关", "Block: Off")
                            : viewModel.t("分组：\(viewModel.alignmentConfig.blockingSize)", "Block: \(viewModel.alignmentConfig.blockingSize)"),
                        systemImage: "rectangle.split.3x1"
                    )
                }
                .controlSize(.regular)

                if viewModel.alignmentConfig.layoutMode == .wrapped {
                    Toggle(viewModel.t("适宽", "Auto"), isOn: $viewModel.alignmentConfig.autoFitWidth)
                        .toggleStyle(.button)
                        .controlSize(.regular)

                    if !viewModel.alignmentConfig.autoFitWidth {
                        HStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { Double(viewModel.alignmentConfig.lineLength) },
                                    set: { viewModel.alignmentConfig.lineLength = Int($0) }
                                ),
                                in: 20...200,
                                step: 5
                            )
                            .frame(width: 80)
                            TextField("80", text: $customLineLengthText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13, design: .monospaced))
                                .frame(width: 48)
                                .onSubmit { applyCustomLineLength() }
                        }
                    }
                }

                Divider().frame(height: 16)

                Menu {
                    ForEach(ConsensusDisplayStyle.allCases) { style in
                        Button {
                            viewModel.alignmentConfig.consensusStyle = style
                        } label: {
                            if viewModel.alignmentConfig.consensusStyle == style {
                                Label(style.localizedName(viewModel.language), systemImage: "checkmark")
                            } else {
                                Text(style.localizedName(viewModel.language))
                            }
                        }
                    }
                } label: {
                    Label(viewModel.alignmentConfig.consensusStyle.shortBadge(viewModel.language), systemImage: "chart.bar.xaxis")
                }
                .controlSize(.regular)

                Picker(viewModel.t("配色", "Color"), selection: $viewModel.alignmentConfig.colorScheme) {
                    ForEach(AlignmentColorScheme.allCases) { scheme in
                        Text(scheme.localizedName(viewModel.language)).tag(scheme)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.regular)

                Button {
                    if isSearchPresented {
                        isSearchFieldFocused = true
                    } else {
                        openAndFocusSearch()
                    }
                } label: {
                    Label(viewModel.t("查找", "Find"), systemImage: "magnifyingglass")
                }
                .controlSize(.regular)
                .help(viewModel.t("按名称或序列检索 (⌘F / Ctrl+F)", "Find by sequence name or motif (⌘F / Ctrl+F)"))

                Menu {
                    Button(viewModel.t("导出比对 FASTA (.fasta)...", "Export FASTA (.fasta)...")) {
                        let text = AlignmentExporter.toFASTA(activeAlignment, lineWidth: viewModel.alignmentConfig.lineLength)
                        viewModel.saveText(text, defaultName: "\(alignment.name).fasta", allowedExtensions: ["fasta", "fa"])
                    }
                    Button(viewModel.t("导出 Clustal W (.aln)...", "Export Clustal W (.aln)...")) {
                        let text = AlignmentExporter.toClustal(activeAlignment, lineWidth: viewModel.alignmentConfig.lineLength)
                        viewModel.saveText(text, defaultName: "\(alignment.name).aln", allowedExtensions: ["aln"])
                    }
                    Divider()
                    Button(viewModel.t("导出矢量 PDF（换行分块）...", "Export Vector PDF (Wrapped)...")) {
                        let pdf = AlignmentPDFExporter.toPDFData(alignment: activeAlignment, config: viewModel.alignmentConfig)
                        viewModel.saveData(pdf, defaultName: "\(alignment.name).pdf", allowedExtensions: ["pdf"])
                    }
                    Button(viewModel.t("导出高清 PNG...", "Export High-DPI PNG...")) {
                        if let png = AlignmentPDFExporter.toPNGData(alignment: activeAlignment, config: viewModel.alignmentConfig) {
                            viewModel.saveData(png, defaultName: "\(alignment.name).png", allowedExtensions: ["png"])
                        }
                    }
                    if activeAlignment.sequenceType == .protein {
                        Divider()
                        Button(viewModel.t("导出蛋白理化性质表 (ProtParam .tsv)...", "Export Protein Properties Table (ProtParam .tsv)...")) {
                            viewModel.exportBatchProtParamTSV(records: activeAlignment.sequences, baseName: alignment.name)
                        }
                    }
                    Divider()
                    Button(viewModel.t("导出 Methods 与分析溯源...", "Export Methods & Provenance...")) {
                        viewModel.showMethodsSheet = true
                    }
                } label: {
                    Label(viewModel.t("导出", "Export"), systemImage: "square.and.arrow.up")
                }
                .controlSize(.regular)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .seqGlassBar(cornerRadius: 13)
    }

    // MARK: - 4 个标签页主体

    @ViewBuilder
    private var tabBody: some View {
        switch viewModel.activeAlignmentTab {
        case .editor:
            AlignmentCanvasView(
                alignment: activeAlignment,
                config: viewModel.alignmentConfig,
                highlight: currentCanvasHighlight,
                interaction: AlignmentCanvasInteraction(
                    language: viewModel.language,
                    selectedRows: viewModel.selectedAlignmentRows,
                    selectedColRange: viewModel.selectedAlignmentColRange,
                    onSelectionChange: { rows, colRange in
                        viewModel.selectedAlignmentRows = rows
                        viewModel.selectedAlignmentColRange = colRange
                    },
                    onCopyFASTA: { ungapped in
                        viewModel.copyAlignmentSelection(asFASTA: true, ungapped: ungapped)
                    },
                    onCopyPlain: { ungapped in
                        viewModel.copyAlignmentSelection(asFASTA: false, ungapped: ungapped)
                    },
                    onCopyName: { row in
                        viewModel.copyAlignmentSequenceName(row: row)
                    },
                    onPasteAppend: {
                        viewModel.pasteFromClipboard()
                    },
                    onOpenPasteSheet: {
                        viewModel.openAppendPasteSheet(for: alignment.id)
                    },
                    onOpenSingleSequence: { row in
                        viewModel.openAlignmentRowInSequenceViewer(row: row)
                    },
                    onSetReferenceRow: { row in
                        viewModel.alignmentConfig.referenceRowIndex = row
                        if row < activeAlignment.sequences.count {
                            let name = activeAlignment.sequences[row].name
                            viewModel.showToast(viewModel.t("已设为参考序列：\(name)", "Reference row set: \(name)"))
                        }
                    },
                    onRunInterPro: viewModel.interProSettings.isEnabled ? {
                        viewModel.openInterProDialog(forAlignment: alignment.id)
                    } : nil,
                    onRunBlast: {
                        viewModel.openBlastDialog(forAlignment: alignment.id)
                    }
                )
            )
        case .matrix:
            PairwiseMatrixView(viewModel: viewModel, alignment: activeAlignment)
        case .tree:
            embeddedTreeTab
        case .geneFamily:
            GeneFamilyFigureView(viewModel: viewModel, alignment: alignment)
        case .properties:
            AlignmentPropertiesTabView(
                viewModel: viewModel,
                alignment: alignment,
                activeAlignment: activeAlignment,
                selectedRowIndex: $molecularRowIndex,
                onJumpToRowRange: { row, range in
                    let colLo = max(0, range.lowerBound - 1)
                    let colHi = max(colLo, min(activeAlignment.alignmentLength - 1, range.upperBound - 1))
                    viewModel.selectedAlignmentRows = [row]
                    viewModel.selectedAlignmentColRange = colLo...colHi
                    viewModel.activeSearchRow = row
                    viewModel.activeAlignmentTab = .editor
                },
                onOpenSingleSequence: { row in
                    viewModel.openAlignmentRowInSequenceViewer(row: row)
                }
            )
        case .cloning:
            AlignmentCloningTabView(
                viewModel: viewModel,
                alignment: alignment,
                selectedRowIndex: $molecularRowIndex,
                onJumpToRowRange: { row, range in
                    let colLo = max(0, range.lowerBound - 1)
                    let colHi = max(colLo, min(alignment.alignmentLength - 1, range.upperBound - 1))
                    viewModel.selectedAlignmentRows = [row]
                    viewModel.selectedAlignmentColRange = colLo...colHi
                    viewModel.activeSearchRow = row
                    viewModel.activeAlignmentTab = .editor
                },
                onOpenSingleSequence: { row in
                    viewModel.openAlignmentRowInSequenceViewer(row: row)
                }
            )
        case .domains:
            InterProDomainView(
                viewModel: viewModel,
                analyses: linkedInterProReport?.analyses ?? [],
                title: alignment.name,
                onRunAgain: {
                    viewModel.openInterProDialog(forAlignment: alignment.id)
                },
                onJumpToRange: { seqID, range in
                    if let row = alignment.sequences.firstIndex(where: { $0.id == seqID }) {
                        let colLo = max(0, range.lowerBound - 1)
                        let colHi = max(colLo, min(activeAlignment.alignmentLength - 1, range.upperBound - 1))
                        viewModel.selectedAlignmentRows = [row]
                        viewModel.selectedAlignmentColRange = colLo...colHi
                        viewModel.activeSearchRow = row
                        viewModel.activeAlignmentTab = .editor
                    }
                }
            )
        case .blast:
            BlastResultsView(
                viewModel: viewModel,
                report: linkedBlastReport,
                onRunAgain: {
                    viewModel.openBlastDialog(forAlignment: alignment.id)
                },
                onJumpToQueryRange: { seqID, range in
                    if let row = alignment.sequences.firstIndex(where: { $0.id == seqID }) {
                        let colLo = max(0, range.lowerBound - 1)
                        let colHi = max(colLo, min(activeAlignment.alignmentLength - 1, range.upperBound - 1))
                        viewModel.selectedAlignmentRows = [row]
                        viewModel.selectedAlignmentColRange = colLo...colHi
                        viewModel.activeSearchRow = row
                        viewModel.activeAlignmentTab = .editor
                    }
                }
            )
        case .text:
            textExportTab
        }
    }

    @ViewBuilder
    private var embeddedTreeTab: some View {
        if let tree = linkedTree {
            TreeCanvasView(
                root: tree.root,
                options: treeOptions,
                zoomScale: treeZoom,
                selectedNodeID: $selectedTreeNodeID
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SeqGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Picker(viewModel.t("布局", "Layout"), selection: $treeOptions.layoutMode) {
                            ForEach(TreeLayoutMode.allCases) { m in Text(m.localizedName(viewModel.language)).tag(m) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 145)

                        Picker(viewModel.t("分支", "Branch"), selection: $treeOptions.branchStyle) {
                            ForEach(BranchStyle.allCases) { s in Text(s.localizedName(viewModel.language)).tag(s) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 155)

                        Button(viewModel.t("中点定根", "Midpoint")) {
                            viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.midpointRoot($0) }
                        }
                        .controlSize(.regular)

                        Button(viewModel.t("阶梯排序", "Ladderize")) {
                            viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.ladderize($0, ascending: false) }
                        }
                        .controlSize(.regular)

                        if let selID = selectedTreeNodeID, selID != tree.root.id {
                            Button(viewModel.t("设为外群", "Set Outgroup")) {
                                viewModel.updateTreeRoot(treeID: tree.id) {
                                    TreeOperations.ladderize(TreeOperations.reroot(root: $0, outgroupNodeID: selID), ascending: false)
                                }
                                selectedTreeNodeID = nil
                            }
                            .controlSize(.regular)
                            .seqProminentGlassButton()
                        }

                        Divider().frame(height: 16)

                        Button { treeZoom = max(0.4, treeZoom - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                            .buttonStyle(.borderless)
                        Text("\(Int(treeZoom * 100))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 38)
                        Button { treeZoom = min(3.5, treeZoom + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
                            .buttonStyle(.borderless)

                        Menu {
                            Button(viewModel.t("导出 Newick (.nwk)...", "Export Newick (.nwk)...")) {
                                viewModel.saveText(tree.newick, defaultName: "\(tree.name).nwk", allowedExtensions: ["nwk"])
                            }
                            Button(viewModel.t("导出矢量 SVG...", "Export Vector SVG...")) {
                                let svg = TreeExporter.toSVG(root: tree.root, options: treeOptions)
                                viewModel.saveText(svg, defaultName: "\(tree.name).svg", allowedExtensions: ["svg"])
                            }
                            Button(viewModel.t("导出矢量 PDF...", "Export Vector PDF...")) {
                                let pdf = TreeExporter.toPDFData(root: tree.root, options: treeOptions)
                                viewModel.saveData(pdf, defaultName: "\(tree.name).pdf", allowedExtensions: ["pdf"])
                            }
                        } label: {
                            Label(viewModel.t("导出树图", "Export"), systemImage: "square.and.arrow.up")
                        }
                        .controlSize(.regular)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .seqGlassBar(cornerRadius: 14)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        } else {
            VStack(spacing: 14) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text(viewModel.t("尚未构建系统发育树", "No Phylogenetic Tree Built Yet"))
                    .font(.headline)
                Text(viewModel.t("无需切换窗口，可直接基于当前比对一键构建进化树。", "Build a tree directly from this alignment without leaving the editor window."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button(viewModel.t("BioNJ 树（100 次自展）", "BioNJ Tree (100 BS)")) {
                        let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                        viewModel.runQuickTree(for: alignment.id, method: .bionj, model: model, bootstrap: 100)
                    }
                    .seqProminentGlassButton()
                    .disabled(alignment.sequences.count < 3)

                    Button(viewModel.t("UPGMA 超度量树", "UPGMA Ultrametric")) {
                        let model: DistanceModel = alignment.sequenceType.isNucleic ? .kimura2P : .poisson
                        viewModel.runQuickTree(for: alignment.id, method: .upgma, model: model, bootstrap: 100)
                    }
                    .seqSubtleGlassButton()
                    .disabled(alignment.sequences.count < 3)

                    if viewModel.isToolAvailable("FastTree") {
                        Button("FastTree") {
                            viewModel.runQuickTree(for: alignment.id, method: .fastTree, model: .pDistance, bootstrap: 0)
                        }
                        .seqSubtleGlassButton()
                        .disabled(alignment.sequences.count < 3)
                    }

                    if viewModel.isToolAvailable("IQ-TREE") {
                        Button("IQ-TREE") {
                            viewModel.runQuickTree(for: alignment.id, method: .iqtree, model: .pDistance, bootstrap: 1000)
                        }
                        .seqSubtleGlassButton()
                        .disabled(alignment.sequences.count < 3)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private var textExportTab: some View {
        let taskKey = "\(activeAlignment.id)-\(activeAlignment.revision)-\(textFormat)-\(viewModel.alignmentConfig.lineLength)"
        return ZStack {
            MonospaceTextPreviewView(text: previewText)
                .background(Color(nsColor: .textBackgroundColor))

            if isGeneratingPreview {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(viewModel.t("正在生成文本预览...", "Formatting text preview..."))
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .seqGlassCapsule()
            }
        }
        .task(id: taskKey) {
            let currentAln = activeAlignment
            let fmt = textFormat
            let width = viewModel.alignmentConfig.lineLength
            isGeneratingPreview = true
            let (snippet, truncated) = await Task.detached(priority: .userInitiated) { () -> (String, Bool) in
                let maxPreviewBytes = 220_000
                let estCells = Int64(currentAln.sequences.count) * Int64(currentAln.alignmentLength)
                let full: String
                if estCells > 400_000 {
                    // 超大比对：仅对前若干条序列或前缀生成快速预览，避免构造数十 MB 字符串阻塞预览
                    let cappedSeqs = Array(currentAln.sequences.prefix(min(currentAln.sequences.count, 80)))
                    let previewAln = AlignmentResult(
                        id: currentAln.id,
                        name: currentAln.name,
                        engine: currentAln.engine,
                        sequenceType: currentAln.sequenceType,
                        sequences: cappedSeqs
                    )
                    full = (fmt == 0)
                        ? AlignmentExporter.toClustal(previewAln, lineWidth: width)
                        : AlignmentExporter.toFASTA(previewAln, lineWidth: width)
                } else {
                    full = (fmt == 0)
                        ? AlignmentExporter.toClustal(currentAln, lineWidth: width)
                        : AlignmentExporter.toFASTA(currentAln, lineWidth: width)
                }
                if full.utf8.count > maxPreviewBytes || estCells > 400_000 {
                    let prefixStr = String(full.prefix(maxPreviewBytes))
                    return (prefixStr + "\n\n... [Preview truncated for responsiveness. Use Copy All or Export for complete text.]\n", true)
                }
                return (full, false)
            }.value
            if !Task.isCancelled {
                previewText = snippet
                previewIsTruncated = truncated
                isGeneratingPreview = false
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Picker(viewModel.t("格式", "Format"), selection: $textFormat) {
                    Text("Clustal W (.aln)").tag(0)
                    Text(viewModel.t("比对 FASTA", "Aligned FASTA")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 230)

                if previewIsTruncated {
                    Text(viewModel.t("大文件已截断预览，复制/导出为完整内容", "Preview truncated; Copy/Export outputs full alignment"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    let currentAln = activeAlignment
                    let fmt = textFormat
                    let width = viewModel.alignmentConfig.lineLength
                    Task.detached(priority: .userInitiated) {
                        let full = (fmt == 0)
                            ? AlignmentExporter.toClustal(currentAln, lineWidth: width)
                            : AlignmentExporter.toFASTA(currentAln, lineWidth: width)
                        await MainActor.run {
                            viewModel.copyToPasteboard(full)
                        }
                    }
                } label: {
                    Label(viewModel.t("复制全部", "Copy All"), systemImage: "doc.on.doc")
                }
                .controlSize(.regular)
                .seqSubtleGlassButton()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .seqGlassBar(cornerRadius: 14)
            .padding(.bottom, 12)
        }
    }

    private func iconName(for tab: AlignmentWorkspaceTab) -> String {
        switch tab {
        case .editor: return "square.grid.3x3"
        case .matrix: return "tablecells"
        case .tree: return "point.3.connected.trianglepath.dotted"
        case .geneFamily: return "chart.bar.doc.horizontal"
        case .properties: return "chart.xyaxis.line"
        case .cloning: return "scissors"
        case .domains: return "puzzlepiece.extension"
        case .blast: return "bolt.horizontal.circle"
        case .text: return "doc.plaintext"
        }
    }

    private func applyCustomLineLength() {
        if let val = Int(customLineLengthText.trimmingCharacters(in: .whitespaces)) {
            viewModel.alignmentConfig.lineLength = min(300, max(20, val))
        }
        customLineLengthText = "\(viewModel.alignmentConfig.lineLength)"
    }

    // MARK: - ⌘F / Ctrl+F 悬浮检索条与逻辑

    private var searchGlassBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $searchMode) {
                Text(viewModel.t("名称", "Name")).tag(AlignmentSearchMode.name)
                Text(viewModel.t("序列", "Motif")).tag(AlignmentSearchMode.motif)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 118)
            .controlSize(.small)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                TextField(
                    searchMode == .name
                        ? viewModel.t("输入序列名称或 #行号（回车跳转）...", "Search sequence name or #row (Return to jump)...")
                        : viewModel.t("输入 DNA/蛋白基序（如 ATG）...", "Search sequence motif (e.g. ATG)..."),
                    text: $searchQuery
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFieldFocused)
                .onSubmit {
                    if NSEvent.modifierFlags.contains(.shift) {
                        stepMatch(delta: -1)
                    } else {
                        stepMatch(delta: 1)
                    }
                }
                .onExitCommand {
                    resetSearchState(closeBar: true)
                }

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        searchHits = []
                        activeHitIndex = 0
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 0.75)
            )
            .frame(minWidth: 240, maxWidth: 380)

            if isSearching {
                ProgressView()
                    .controlSize(.small)
            } else if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if searchHits.isEmpty {
                    Text(viewModel.t("无匹配", "No matches"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.orange)
                } else {
                    let safeIdx = min(activeHitIndex, searchHits.count - 1)
                    let activeHit = searchHits[safeIdx]
                    HStack(spacing: 6) {
                        Text("\(safeIdx + 1) / \(searchHits.count)")
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                        if activeHit.row < activeAlignment.sequences.count {
                            let rowName = activeAlignment.sequences[activeHit.row].name
                            if let colRange = activeHit.colRange {
                                Text("\(rowName) @ \(colRange.lowerBound + 1)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 200, alignment: .leading)
                            } else {
                                Text("#\(activeHit.row + 1) \(rowName)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 200, alignment: .leading)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Button {
                    stepMatch(delta: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .controlSize(.small)
                .disabled(searchHits.isEmpty)
                .help(viewModel.t("上一个匹配 (⇧↩)", "Previous Match (⇧↩)"))

                Button {
                    stepMatch(delta: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .controlSize(.small)
                .disabled(searchHits.isEmpty)
                .help(viewModel.t("下一个匹配 (↩)", "Next Match (↩)"))
            }

            Button {
                resetSearchState(closeBar: true)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .help(viewModel.t("关闭检索 (Esc)", "Close Search (Esc)"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .seqGlassBar(cornerRadius: 12)
    }

    private func openAndFocusSearch() {
        withAnimation(.easeOut(duration: 0.14)) {
            isSearchPresented = true
        }
        DispatchQueue.main.async {
            isSearchFieldFocused = true
        }
        if !searchQuery.isEmpty && searchHits.isEmpty {
            runSearch(autoScroll: true)
        }
    }

    private func resetSearchState(closeBar: Bool) {
        searchTask?.cancel()
        searchHits = []
        activeHitIndex = 0
        isSearching = false
        viewModel.activeSearchRow = nil
        if closeBar {
            withAnimation(.easeOut(duration: 0.14)) {
                isSearchPresented = false
            }
            isSearchFieldFocused = false
        }
    }

    private func runSearch(autoScroll: Bool) {
        searchTask?.cancel()
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchHits = []
            activeHitIndex = 0
            isSearching = false
            viewModel.activeSearchRow = nil
            return
        }

        let targetAln = activeAlignment
        let mode = searchMode
        isSearching = true
        searchTask = Task.detached(priority: .userInitiated) {
            let hits: [AlignmentSearchHit]
            switch mode {
            case .name:
                hits = targetAln.searchByName(q)
            case .motif:
                hits = targetAln.searchByMotif(q, maxHits: 5_000)
            }
            if Task.isCancelled { return }
            await MainActor.run {
                self.isSearching = false
                self.searchHits = hits
                self.activeHitIndex = 0
                self.viewModel.activeSearchRow = hits.first?.row
                if autoScroll && !hits.isEmpty {
                    self.scrollRequestID &+= 1
                }
            }
        }
    }

    private func stepMatch(delta: Int) {
        guard !searchHits.isEmpty else { return }
        let n = searchHits.count
        activeHitIndex = ((activeHitIndex + delta) % n + n) % n
        viewModel.activeSearchRow = searchHits[activeHitIndex].row
        scrollRequestID &+= 1
    }
}

/// 高性能只读等宽文本预览器（基于原生 NSTextView，替代大字符串 SwiftUI Text 防止布局卡死）
private struct MonospaceTextPreviewView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor

        let textView = NSTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.usesFontPanel = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = NSColor.labelColor
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
    }
}
