import SwiftUI
import SeqBenchCore

/// 多序列文档同窗标签页
public enum AlignmentWorkspaceTab: String, CaseIterable, Identifiable {
    case editor = "Editor"
    case matrix = "Matrix"
    case tree = "Tree"
    case text = "Text"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .editor: return lang.t("编辑器", "Editor")
        case .matrix: return lang.t("相似度矩阵", "Matrix")
        case .tree: return lang.t("进化树", "Tree")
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

    @State private var config = AlignmentViewConfig()
    @State private var displayMode: AlignmentDisplayMode = .original
    @State private var geneticCode: GeneticCodeTable = .standard
    @State private var textFormat: Int = 0
    @State private var customLineLengthText: String = "80"

    @State private var treeOptions = TreeRenderOptions()
    @State private var treeZoom: CGFloat = 1.0
    @State private var selectedTreeNodeID: UUID?

    private var activeAlignment: AlignmentResult {
        guard alignment.sequenceType.isNucleic else { return alignment }
        switch displayMode {
        case .original:
            return alignment
        case .proteinFrame(let frame):
            return alignment.translatedToProtein(frame: frame, table: geneticCode)
        }
    }

    private var linkedTree: TreeResult? {
        viewModel.latestTree(for: alignment.id)
    }

    var body: some View {
        tabBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                floatingHeader
            }
            .inspector(isPresented: $viewModel.showInspector) {
                inspectorContent
                    .inspectorColumnWidth(min: 245, ideal: 275, max: 340)
            }
            .onChange(of: alignment.id) { _, _ in
                displayMode = .original
                selectedTreeNodeID = nil
            }
            .onChange(of: config.lineLength) { _, newValue in
                customLineLengthText = "\(newValue)"
            }
    }

    // MARK: - 悬浮 Liquid Glass 头部（零实色灰条，零侧栏台阶缝隙）

    private var floatingHeader: some View {
        VStack(spacing: 8) {
            // 第一行：左侧 4 标签页液态玻璃胶囊 + 右侧统计胶囊
            SeqGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach(AlignmentWorkspaceTab.allCases) { tab in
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
                                        .font(.system(size: 13.5, weight: isActive ? .semibold : .medium))
                                    if tab == .tree, linkedTree != nil {
                                        Circle()
                                            .fill(Color.green)
                                            .frame(width: 7, height: 7)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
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

            // 未比对提示胶囊（内嵌留白，不贴边撞侧栏）
            if alignment.isUnaligned && viewModel.activeAlignmentTab == .editor {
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
                        Button(viewModel.t("DNA / RNA（原始核酸）", "DNA / RNA (Original)")) { displayMode = .original }
                        Divider()
                        Button(viewModel.t("翻译视图 +1 框（氨基酸）", "Translate Frame +1 (Amino Acids)")) { displayMode = .proteinFrame(1) }
                        Button(viewModel.t("翻译视图 +2 框（氨基酸）", "Translate Frame +2 (Amino Acids)")) { displayMode = .proteinFrame(2) }
                        Button(viewModel.t("翻译视图 +3 框（氨基酸）", "Translate Frame +3 (Amino Acids)")) { displayMode = .proteinFrame(3) }
                    } label: {
                        Label(displayMode.shortBadge(viewModel.language), systemImage: "arrow.triangle.2.circlepath")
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

                Divider().frame(height: 16)

                Toggle(isOn: $config.useDotsForMatches) {
                    Label(viewModel.t("点号", "Dots"), systemImage: "ellipsis.rectangle")
                }
                .toggleStyle(.button)
                .controlSize(.regular)

                Toggle(isOn: Binding(
                    get: { config.layoutMode == .wrapped },
                    set: { config.layoutMode = $0 ? .wrapped : .continuous }
                )) {
                    Label(viewModel.t("换行", "Wrap"), systemImage: "arrow.uturn.left.square")
                }
                .toggleStyle(.button)
                .controlSize(.regular)

                Menu {
                    Button(viewModel.t("无空隙（连续网格）", "No Gaps (Contiguous Grid)")) { config.blockingSize = 0 }
                    Button(viewModel.t("每 3 位分组（密码子）", "Block by 3 (Codons)")) { config.blockingSize = 3 }
                    Button(viewModel.t("每 10 位分组", "Block by 10")) { config.blockingSize = 10 }
                } label: {
                    Label(
                        config.blockingSize == 0
                            ? viewModel.t("分组：关", "Block: Off")
                            : viewModel.t("分组：\(config.blockingSize)", "Block: \(config.blockingSize)"),
                        systemImage: "rectangle.split.3x1"
                    )
                }
                .controlSize(.regular)

                if config.layoutMode == .wrapped {
                    Toggle(viewModel.t("适宽", "Auto"), isOn: $config.autoFitWidth)
                        .toggleStyle(.button)
                        .controlSize(.regular)

                    if !config.autoFitWidth {
                        HStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { Double(config.lineLength) },
                                    set: { config.lineLength = Int($0) }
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
                            config.consensusStyle = style
                        } label: {
                            if config.consensusStyle == style {
                                Label(style.localizedName(viewModel.language), systemImage: "checkmark")
                            } else {
                                Text(style.localizedName(viewModel.language))
                            }
                        }
                    }
                } label: {
                    Label(config.consensusStyle.shortBadge(viewModel.language), systemImage: "chart.bar.xaxis")
                }
                .controlSize(.regular)

                Picker(viewModel.t("配色", "Color"), selection: $config.colorScheme) {
                    ForEach(AlignmentColorScheme.allCases) { scheme in
                        Text(scheme.localizedName(viewModel.language)).tag(scheme)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.regular)

                Menu {
                    Button(viewModel.t("导出比对 FASTA (.fasta)...", "Export FASTA (.fasta)...")) {
                        let text = AlignmentExporter.toFASTA(activeAlignment, lineWidth: config.lineLength)
                        viewModel.saveText(text, defaultName: "\(alignment.name).fasta", allowedExtensions: ["fasta", "fa"])
                    }
                    Button(viewModel.t("导出 Clustal W (.aln)...", "Export Clustal W (.aln)...")) {
                        let text = AlignmentExporter.toClustal(activeAlignment, lineWidth: config.lineLength)
                        viewModel.saveText(text, defaultName: "\(alignment.name).aln", allowedExtensions: ["aln"])
                    }
                    Divider()
                    Button(viewModel.t("导出矢量 PDF（换行分块）...", "Export Vector PDF (Wrapped)...")) {
                        let pdf = AlignmentPDFExporter.toPDFData(alignment: activeAlignment, config: config)
                        viewModel.saveData(pdf, defaultName: "\(alignment.name).pdf", allowedExtensions: ["pdf"])
                    }
                    Button(viewModel.t("导出高清 PNG...", "Export High-DPI PNG...")) {
                        if let png = AlignmentPDFExporter.toPNGData(alignment: activeAlignment, config: config) {
                            viewModel.saveData(png, defaultName: "\(alignment.name).png", allowedExtensions: ["png"])
                        }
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
            AlignmentCanvasView(alignment: activeAlignment, config: config)
        case .matrix:
            PairwiseMatrixView(viewModel: viewModel, alignment: activeAlignment)
        case .tree:
            embeddedTreeTab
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
        let outputText = (textFormat == 0)
            ? AlignmentExporter.toClustal(activeAlignment, lineWidth: config.lineLength)
            : AlignmentExporter.toFASTA(activeAlignment, lineWidth: config.lineLength)

        return ScrollView([.vertical, .horizontal]) {
            Text(outputText)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Picker(viewModel.t("格式", "Format"), selection: $textFormat) {
                    Text("Clustal W (.aln)").tag(0)
                    Text(viewModel.t("比对 FASTA", "Aligned FASTA")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 230)

                Button {
                    viewModel.copyToPasteboard(outputText)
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

    // MARK: - 右侧检查器

    private var inspectorContent: some View {
        Form {
            Section(viewModel.t("排版与换行", "Layout & Wrapping")) {
                Picker(viewModel.t("显示模式", "View Mode"), selection: $config.layoutMode) {
                    Text(viewModel.t("换行分块", "Wrapped")).tag(AlignmentLayoutMode.wrapped)
                    Text(viewModel.t("横向连续", "Continuous")).tag(AlignmentLayoutMode.continuous)
                }
                if config.layoutMode == .wrapped {
                    Toggle(viewModel.t("自动适配窗口宽度", "Auto-Fit Window Width"), isOn: $config.autoFitWidth)
                    if !config.autoFitWidth {
                        Stepper(viewModel.t("每行长度：\(config.lineLength)", "Line Length: \(config.lineLength)"), value: $config.lineLength, in: 20...300, step: 10)
                    }
                }
                Picker(viewModel.t("分组留白", "Blocking"), selection: $config.blockingSize) {
                    Text(viewModel.t("无（紧贴网格）", "None (Contiguous)")).tag(0)
                    Text(viewModel.t("每 3 位（密码子）", "3 (Codons)")).tag(3)
                    Text(viewModel.t("每 10 位", "10 Residues")).tag(10)
                }
                Toggle(viewModel.t("显示网格细边框", "Show Cell Borders"), isOn: $config.showCellBorders)
                Toggle(viewModel.t("显示红色斜体刻度尺", "Show Red Italic Ruler"), isOn: $config.showRuler)
                Toggle(viewModel.t("显示行尾无缺口坐标", "Show End Coordinates"), isOn: $config.showEndCoordinates)
            }

            Section(viewModel.t("配色与一致序列", "Coloring & Consensus")) {
                Picker(viewModel.t("配色方案", "Color Scheme"), selection: $config.colorScheme) {
                    ForEach(AlignmentColorScheme.allCases) { scheme in
                        Text(scheme.localizedName(viewModel.language)).tag(scheme)
                    }
                }
                Picker(viewModel.t("参考序列", "Reference Row"), selection: $config.referenceRowIndex) {
                    ForEach(activeAlignment.sequences.indices, id: \.self) { idx in
                        Text(activeAlignment.sequences[idx].name).tag(idx)
                    }
                }
                Toggle(viewModel.t("相同位点显示点号 (.)", "Dots (.) for Matches"), isOn: $config.useDotsForMatches)
                Picker(viewModel.t("底部共识样式", "Consensus Track"), selection: $config.consensusStyle) {
                    ForEach(ConsensusDisplayStyle.allCases) { style in
                        Text(style.localizedName(viewModel.language)).tag(style)
                    }
                }
                if config.consensusStyle.showsClassicRow && activeAlignment.sequenceType.isNucleic {
                    Toggle(viewModel.t("使用 IUPAC 简并码", "IUPAC Ambiguity Codes"), isOn: $config.showIUPACConsensus)
                }
                if config.consensusStyle.showsSeqLogo {
                    Slider(value: $config.seqLogoHeight, in: 36...96, step: 4) {
                        Text(viewModel.t("SeqLogo 高度 (\(Int(config.seqLogoHeight)) pt)", "SeqLogo Height (\(Int(config.seqLogoHeight)) pt)"))
                    }
                }
                Toggle(viewModel.t("显示保守度柱状图", "Show Conservation Bar"), isOn: $config.showConservationBar)
            }

            if alignment.sequenceType.isNucleic {
                Section(viewModel.t("原地翻译设置", "In-Place Translation")) {
                    Picker(viewModel.t("遗传密码子表", "Genetic Code"), selection: $geneticCode) {
                        ForEach(GeneticCodeTable.allCases) { t in
                            Text(t.localizedName(viewModel.language)).tag(t)
                        }
                    }
                }
            }

            Section(viewModel.t("字体与列宽", "Typography")) {
                Slider(value: $config.fontSize, in: 9...18, step: 0.5) {
                    Text(viewModel.t(String(format: "字号 (%.1f pt)", config.fontSize), String(format: "Font Size (%.1f pt)", config.fontSize)))
                }
                Slider(value: $config.nameColumnWidth, in: 110...280, step: 10) {
                    Text(viewModel.t("序列名列宽 (\(Int(config.nameColumnWidth)) pt)", "Name Width (\(Int(config.nameColumnWidth)) pt)"))
                }
            }

            Section(viewModel.t("统计摘要", "Summary")) {
                LabeledContent(viewModel.t("状态", "Status"), value: alignment.engine.localizedName(viewModel.language))
                LabeledContent(viewModel.t("序列数", "Sequences"), value: "\(activeAlignment.sequences.count)")
                LabeledContent(viewModel.t("比对列数", "Columns"), value: "\(activeAlignment.alignmentLength)")
                LabeledContent(viewModel.t("完全保守列", "Conserved"), value: String(format: "%d (%.1f%%)", activeAlignment.statistics.identicalColumns, activeAlignment.statistics.identityPercentage))
                LabeledContent(viewModel.t("变异列数", "Variable"), value: "\(activeAlignment.statistics.variableColumns)")
            }
        }
        .formStyle(.grouped)
    }

    private func iconName(for tab: AlignmentWorkspaceTab) -> String {
        switch tab {
        case .editor: return "square.grid.3x3"
        case .matrix: return "tablecells"
        case .tree: return "point.3.connected.trianglepath.dotted"
        case .text: return "doc.plaintext"
        }
    }

    private func applyCustomLineLength() {
        if let val = Int(customLineLengthText.trimmingCharacters(in: .whitespaces)) {
            config.lineLength = min(300, max(20, val))
        }
        customLineLengthText = "\(config.lineLength)"
    }
}
