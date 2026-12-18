import SwiftUI
import SeqBenchCore

/// 左侧可折叠检查器侧栏（随当前选中的比对/单序列/进化树/欢迎页自动切换配置面板）
struct InspectorSidebarView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        switch viewModel.selection {
        case .alignment(let id):
            if let aln = viewModel.alignment(for: id) {
                alignmentInspector(for: aln)
            } else {
                welcomeInspector
            }
        case .sequence(let id):
            if let rec = viewModel.sequence(for: id) {
                sequenceInspector(for: rec)
            } else {
                welcomeInspector
            }
        case .tree(let id):
            if let tree = viewModel.tree(for: id) {
                treeInspector(for: tree)
            } else {
                welcomeInspector
            }
        case .welcome:
            welcomeInspector
        }
    }

    // MARK: - 欢迎页概览检查器

    private var welcomeInspector: some View {
        Form {
            Section(viewModel.t("工作区概览", "Workspace Overview")) {
                LabeledContent(viewModel.t("多序列比对", "Alignments"), value: "\(viewModel.alignments.count)")
                LabeledContent(viewModel.t("单条序列", "Sequences"), value: "\(viewModel.sequences.count)")
                LabeledContent(viewModel.t("系统发育树", "Trees"), value: "\(viewModel.trees.count)")
            }

            Section(viewModel.t("内置计算引擎", "Bundled Engines")) {
                ForEach(viewModel.toolStatuses) { st in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(st.isAvailable ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 8, height: 8)
                        Text(st.name)
                            .font(.system(size: 13))
                        Spacer()
                        Text(st.isAvailable
                             ? (st.isBundled ? viewModel.t("内置", "Bundled") : viewModel.t("本机", "Local"))
                             : viewModel.t("未安装", "Missing"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section(viewModel.t("快捷键提示", "Shortcuts")) {
                LabeledContent(viewModel.t("折叠左侧检查器", "Toggle Left Inspector"), value: "⌘⌥I")
                LabeledContent(viewModel.t("折叠右侧文件栏", "Toggle Right Files"), value: "⌘⌥S")
                LabeledContent(viewModel.t("打开序列文件", "Open Files"), value: "⌘O")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 比对工作区检查器

    private func activeAlignment(for alignment: AlignmentResult) -> AlignmentResult {
        viewModel.cachedDisplayAlignment(for: alignment)
    }

    private func alignmentInspector(for alignment: AlignmentResult) -> some View {
        let active = activeAlignment(for: alignment)
        return Form {
            Section(viewModel.t("排版与换行", "Layout & Wrapping")) {
                Picker(viewModel.t("显示模式", "View Mode"), selection: $viewModel.alignmentConfig.layoutMode) {
                    Text(viewModel.t("换行分块", "Wrapped")).tag(AlignmentLayoutMode.wrapped)
                    Text(viewModel.t("横向连续", "Continuous")).tag(AlignmentLayoutMode.continuous)
                }
                if viewModel.alignmentConfig.layoutMode == .wrapped {
                    Toggle(viewModel.t("自动适配窗口宽度", "Auto-Fit Window Width"), isOn: $viewModel.alignmentConfig.autoFitWidth)
                    if !viewModel.alignmentConfig.autoFitWidth {
                        Stepper(
                            viewModel.t("每行长度：\(viewModel.alignmentConfig.lineLength)", "Line Length: \(viewModel.alignmentConfig.lineLength)"),
                            value: $viewModel.alignmentConfig.lineLength,
                            in: 20...300,
                            step: 10
                        )
                    }
                }
                Picker(viewModel.t("分组留白", "Blocking"), selection: $viewModel.alignmentConfig.blockingSize) {
                    Text(viewModel.t("无（紧贴网格）", "None (Contiguous)")).tag(0)
                    Text(viewModel.t("每 3 位（密码子）", "3 (Codons)")).tag(3)
                    Text(viewModel.t("每 10 位", "10 Residues")).tag(10)
                }
                Toggle(viewModel.t("显示网格细边框", "Show Cell Borders"), isOn: $viewModel.alignmentConfig.showCellBorders)
                Toggle(viewModel.t("显示红色斜体刻度尺", "Show Red Italic Ruler"), isOn: $viewModel.alignmentConfig.showRuler)
                Toggle(viewModel.t("显示行尾无缺口坐标", "Show End Coordinates"), isOn: $viewModel.alignmentConfig.showEndCoordinates)
            }

            Section(viewModel.t("配色与一致序列", "Coloring & Consensus")) {
                Picker(viewModel.t("配色方案", "Color Scheme"), selection: $viewModel.alignmentConfig.colorScheme) {
                    ForEach(AlignmentColorScheme.allCases) { scheme in
                        Text(scheme.localizedName(viewModel.language)).tag(scheme)
                    }
                }
                if active.sequences.count <= 100 {
                    Picker(viewModel.t("参考序列", "Reference Row"), selection: $viewModel.alignmentConfig.referenceRowIndex) {
                        ForEach(active.sequences.indices, id: \.self) { idx in
                            Text(active.sequences[idx].name).tag(idx)
                        }
                    }
                } else {
                    let maxIdx = max(0, active.sequences.count - 1)
                    let safeIdx = min(max(0, viewModel.alignmentConfig.referenceRowIndex), maxIdx)
                    VStack(alignment: .leading, spacing: 4) {
                        Stepper(
                            viewModel.t("参考行：#\(safeIdx + 1) / \(active.sequences.count)", "Ref Row: #\(safeIdx + 1) / \(active.sequences.count)"),
                            value: Binding(
                                get: { safeIdx },
                                set: { viewModel.alignmentConfig.referenceRowIndex = $0 }
                            ),
                            in: 0...maxIdx
                        )
                        if safeIdx < active.sequences.count {
                            Text(active.sequences[safeIdx].name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                Toggle(viewModel.t("相同位点显示点号 (.)", "Dots (.) for Matches"), isOn: $viewModel.alignmentConfig.useDotsForMatches)
                Picker(viewModel.t("底部共识样式", "Consensus Track"), selection: $viewModel.alignmentConfig.consensusStyle) {
                    ForEach(ConsensusDisplayStyle.allCases) { style in
                        Text(style.localizedName(viewModel.language)).tag(style)
                    }
                }
                if viewModel.alignmentConfig.consensusStyle.showsClassicRow && active.sequenceType.isNucleic {
                    Toggle(viewModel.t("使用 IUPAC 简并码", "IUPAC Ambiguity Codes"), isOn: $viewModel.alignmentConfig.showIUPACConsensus)
                }
                if viewModel.alignmentConfig.consensusStyle.showsSeqLogo {
                    Slider(value: $viewModel.alignmentConfig.seqLogoHeight, in: 36...96, step: 4) {
                        Text(viewModel.t("SeqLogo 高度 (\(Int(viewModel.alignmentConfig.seqLogoHeight)) pt)", "SeqLogo Height (\(Int(viewModel.alignmentConfig.seqLogoHeight)) pt)"))
                    }
                }
                Toggle(viewModel.t("显示保守度柱状图", "Show Conservation Bar"), isOn: $viewModel.alignmentConfig.showConservationBar)
            }

            if alignment.sequenceType.isNucleic {
                Section(viewModel.t("原地翻译设置", "In-Place Translation")) {
                    Picker(viewModel.t("遗传密码子表", "Genetic Code"), selection: $viewModel.alignmentGeneticCode) {
                        ForEach(GeneticCodeTable.allCases) { table in
                            Text(table.localizedName(viewModel.language)).tag(table)
                        }
                    }
                }
            }

            Section(viewModel.t("字体与列宽", "Typography")) {
                Slider(value: $viewModel.alignmentConfig.fontSize, in: 9...18, step: 0.5) {
                    Text(viewModel.t(String(format: "字号 (%.1f pt)", viewModel.alignmentConfig.fontSize), String(format: "Font Size (%.1f pt)", viewModel.alignmentConfig.fontSize)))
                }
                Slider(value: $viewModel.alignmentConfig.nameColumnWidth, in: 110...280, step: 10) {
                    Text(viewModel.t("序列名列宽 (\(Int(viewModel.alignmentConfig.nameColumnWidth)) pt)", "Name Width (\(Int(viewModel.alignmentConfig.nameColumnWidth)) pt)"))
                }
            }

            Section(viewModel.t("统计摘要", "Summary")) {
                LabeledContent(viewModel.t("状态", "Status"), value: alignment.engine.localizedName(viewModel.language))
                LabeledContent(viewModel.t("序列数", "Sequences"), value: "\(active.sequences.count)")
                LabeledContent(viewModel.t("比对列数", "Columns"), value: "\(active.alignmentLength)")
                LabeledContent(viewModel.t("完全保守列", "Conserved"), value: String(format: "%d (%.1f%%)", active.statistics.identicalColumns, active.statistics.identityPercentage))
                LabeledContent(viewModel.t("变异列数", "Variable"), value: "\(active.statistics.variableColumns)")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 单序列工作区检查器

    private func sequenceInspector(for record: SequenceRecord) -> some View {
        Form {
            Section(viewModel.t("序列信息", "Sequence Info")) {
                LabeledContent(viewModel.t("名称", "Name"), value: record.name)
                LabeledContent(viewModel.t("类型", "Type"), value: record.type.localizedName(viewModel.language))
                LabeledContent(viewModel.t("长度", "Length"), value: "\(record.ungappedLength) \(record.type.unitLabel)")
                if record.type.isNucleic {
                    let nuc = NucleicPropertiesEngine.analyze(record)
                    if let gc = record.gcContent {
                        LabeledContent(viewModel.t("GC 含量", "GC Content"), value: String(format: "%.2f%%", gc * 100))
                    }
                    LabeledContent(
                        viewModel.t("拓扑结构", "Topology"),
                        value: nuc.detectedCircular ? viewModel.t("环状质粒", "Circular") : viewModel.t("线性", "Linear")
                    )
                    LabeledContent(
                        nuc.isRNA ? viewModel.t("ssRNA 分子量", "ssRNA MW") : viewModel.t("dsDNA 分子量", "dsDNA MW"),
                        value: String(format: "%.2f kDa", nuc.isRNA ? nuc.ssMWKDa : nuc.dsMWKDa)
                    )
                } else {
                    let prot = ProteinPropertiesEngine.analyze(record)
                    LabeledContent(viewModel.t("分子量", "MW"), value: String(format: "%.2f kDa", prot.molecularWeightKDa))
                    LabeledContent(viewModel.t("等电点 (pI)", "Theoretical pI"), value: String(format: "%.2f", prot.theoreticalPI))
                    LabeledContent(
                        viewModel.t("不稳定指数", "Instability"),
                        value: String(format: "%.1f (%@)", prot.instabilityIndex, prot.isStable ? viewModel.t("稳定", "Stable") : viewModel.t("不稳定", "Unstable"))
                    )
                    LabeledContent("GRAVY", value: String(format: "%.3f", prot.gravy))
                }
                if !record.description.isEmpty {
                    Text(record.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(viewModel.t("显示设置", "Display")) {
                Stepper(
                    viewModel.t("每行字符：\(viewModel.sequenceConfig.lineLength)", "Chars / Line: \(viewModel.sequenceConfig.lineLength)"),
                    value: $viewModel.sequenceConfig.lineLength,
                    in: 30...240,
                    step: 10
                )
                Slider(value: $viewModel.sequenceConfig.fontSize, in: 9...20, step: 1) {
                    Text(viewModel.t("字号 (\(Int(viewModel.sequenceConfig.fontSize)) pt)", "Font Size (\(Int(viewModel.sequenceConfig.fontSize)) pt)"))
                }
                Toggle(viewModel.t("每 10 位分组留白", "Group by 10"), isOn: $viewModel.sequenceConfig.groupByTen)
                Toggle(viewModel.t("碱基 / 残基着色", "Color Residues"), isOn: $viewModel.sequenceConfig.colorBases)
                if record.type.isNucleic {
                    Toggle(viewModel.t("显示互补链", "Show Complement Strand"), isOn: $viewModel.sequenceConfig.showComplement)
                }
            }

            if record.type.isNucleic {
                Section(viewModel.t("翻译与 ORF", "Translation & ORFs")) {
                    Picker(viewModel.t("遗传密码子表", "Genetic Code"), selection: $viewModel.sequenceConfig.geneticCode) {
                        ForEach(GeneticCodeTable.allCases) { table in
                            Text(table.localizedName(viewModel.language)).tag(table)
                        }
                    }
                    Stepper(
                        viewModel.t("最小 ORF：\(viewModel.sequenceMinORFLength) aa", "Min ORF: \(viewModel.sequenceMinORFLength) aa"),
                        value: $viewModel.sequenceMinORFLength,
                        in: 10...300,
                        step: 10
                    )

                    if viewModel.sequenceORFs.isEmpty {
                        Text(viewModel.t("未找到长度 ≥ \(viewModel.sequenceMinORFLength) aa 的 ORF。", "No ORFs ≥ \(viewModel.sequenceMinORFLength) aa found."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.sequenceORFs.prefix(15)) { orf in
                            Button {
                                viewModel.sequenceSelectionRange = orf.start...orf.end
                                viewModel.sequenceScrollToPosition = orf.start
                            } label: {
                                HStack {
                                    Text(viewModel.t("框 \(orf.frameLabel)", "Frame \(orf.frameLabel)"))
                                        .font(.caption.monospaced().bold())
                                        .foregroundStyle(Color.accentColor)
                                    Text("\(orf.start)–\(orf.end)")
                                        .font(.caption.monospacedDigit())
                                    Spacer()
                                    Text("\(orf.aaLength) aa")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !record.features.isEmpty {
                Section(viewModel.t("特征注释 (\(record.features.count))", "Features (\(record.features.count))")) {
                    ForEach(record.features) { feat in
                        Button {
                            viewModel.sequenceSelectionRange = feat.start...feat.end
                            viewModel.sequenceScrollToPosition = feat.start
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(feat.label)
                                        .font(.caption.bold())
                                    Spacer()
                                    Text(feat.type)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(feat.start)–\(feat.end) (\(feat.strand > 0 ? "+" : "-"))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 系统发育树检查器

    private func treeInspector(for tree: TreeResult) -> some View {
        Form {
            Section(viewModel.t("拓扑与定根", "Tree Topology")) {
                Picker(viewModel.t("树形布局", "Layout"), selection: $viewModel.treeRenderOptions.layoutMode) {
                    ForEach(TreeLayoutMode.allCases) { m in Text(m.localizedName(viewModel.language)).tag(m) }
                }
                Picker(viewModel.t("分支样式", "Branch Style"), selection: $viewModel.treeRenderOptions.branchStyle) {
                    ForEach(BranchStyle.allCases) { s in Text(s.localizedName(viewModel.language)).tag(s) }
                }
                HStack {
                    Button(viewModel.t("中点定根", "Midpoint")) {
                        viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.midpointRoot($0) }
                    }
                    Button(viewModel.t("降序", "Ladder ↓")) {
                        viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.ladderize($0, ascending: false) }
                    }
                    Button(viewModel.t("升序", "Ladder ↑")) {
                        viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.ladderize($0, ascending: true) }
                    }
                }
                .controlSize(.regular)
                Button(viewModel.t("恢复原始树根", "Reset to Original Root")) {
                    viewModel.resetTreeRoot(treeID: tree.id)
                }
                .controlSize(.regular)
            }

            Section(viewModel.t("支持率与标签", "Support & Labels")) {
                Toggle(viewModel.t("显示节点支持率", "Show Node Support"), isOn: $viewModel.treeRenderOptions.showSupport)
                if viewModel.treeRenderOptions.showSupport {
                    Picker(viewModel.t("显示格式", "Format"), selection: $viewModel.treeRenderOptions.supportFormat) {
                        ForEach(SupportFormat.allCases) { fmt in Text(fmt.localizedName(viewModel.language)).tag(fmt) }
                    }
                    Slider(value: $viewModel.treeRenderOptions.minSupportPercent, in: 0...100, step: 5) {
                        Text(viewModel.t("最低阈值：\(Int(viewModel.treeRenderOptions.minSupportPercent))%", "Min Support: \(Int(viewModel.treeRenderOptions.minSupportPercent))%"))
                    }
                }
                Toggle(viewModel.t("显示分支长度", "Show Branch Lengths"), isOn: $viewModel.treeRenderOptions.showBranchLengths)
                Toggle(viewModel.t("显示比例尺", "Show Scale Bar"), isOn: $viewModel.treeRenderOptions.showScaleBar)
            }

            Section(viewModel.t("外观样式", "Appearance")) {
                Slider(value: $viewModel.treeRenderOptions.fontSize, in: 9...20, step: 0.5) {
                    Text(viewModel.t(String(format: "字号 (%.1f pt)", viewModel.treeRenderOptions.fontSize), String(format: "Font Size (%.1f pt)", viewModel.treeRenderOptions.fontSize)))
                }
                Slider(value: $viewModel.treeRenderOptions.strokeWidth, in: 0.8...3.5, step: 0.2) {
                    Text(viewModel.t(String(format: "线条粗细 (%.1f pt)", viewModel.treeRenderOptions.strokeWidth), String(format: "Line Width (%.1f pt)", viewModel.treeRenderOptions.strokeWidth)))
                }
                if viewModel.treeRenderOptions.layoutMode == .rectangular {
                    Slider(value: $viewModel.treeRenderOptions.rowSpacing, in: 16...42, step: 2) {
                        Text(viewModel.t("行间距 (\(Int(viewModel.treeRenderOptions.rowSpacing)) pt)", "Row Spacing (\(Int(viewModel.treeRenderOptions.rowSpacing)) pt)"))
                    }
                    Slider(value: $viewModel.treeRenderOptions.treeWidth, in: 280...950, step: 20) {
                        Text(viewModel.t("树体宽度 (\(Int(viewModel.treeRenderOptions.treeWidth)) pt)", "Tree Width (\(Int(viewModel.treeRenderOptions.treeWidth)) pt)"))
                    }
                }
            }

            Section(viewModel.t("来源信息", "Provenance")) {
                LabeledContent(viewModel.t("分类单元数", "Taxa"), value: "\(tree.root.leafCount)")
                LabeledContent(viewModel.t("建树方法", "Method"), value: tree.method.localizedName(viewModel.language))
                if !tree.commandLine.isEmpty {
                    Text(tree.commandLine)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
    }
}
