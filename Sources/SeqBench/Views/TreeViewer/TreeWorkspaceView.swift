import SwiftUI
import SeqBenchCore

/// 独立系统发育树交互查看与矢量导出工作区（Liquid Glass 浮空控制栏）
struct TreeWorkspaceView: View {
    @ObservedObject var viewModel: AppViewModel
    let tree: TreeResult

    @State private var options = TreeRenderOptions()
    @State private var zoomScale: CGFloat = 1.0
    @State private var selectedNodeID: UUID?

    var body: some View {
        TreeCanvasView(
            root: tree.root,
            options: options,
            zoomScale: zoomScale,
            selectedNodeID: $selectedNodeID
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                Picker(viewModel.t("布局", "Layout"), selection: $options.layoutMode) {
                    ForEach(TreeLayoutMode.allCases) { mode in
                        Text(mode.localizedName(viewModel.language)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 155)

                Picker(viewModel.t("分支", "Branches"), selection: $options.branchStyle) {
                    ForEach(BranchStyle.allCases) { style in
                        Text(style.localizedName(viewModel.language)).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 165)

                Divider().frame(height: 16)

                Button(viewModel.t("中点定根", "Midpoint Root")) {
                    viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.midpointRoot($0) }
                }
                .controlSize(.regular)

                Button(viewModel.t("阶梯排序", "Ladderize")) {
                    viewModel.updateTreeRoot(treeID: tree.id) { TreeOperations.ladderize($0, ascending: false) }
                }
                .controlSize(.regular)

                if let selID = selectedNodeID, selID != tree.root.id {
                    Button(viewModel.t("设为外群", "Set as Outgroup")) {
                        viewModel.updateTreeRoot(treeID: tree.id) {
                            TreeOperations.ladderize(TreeOperations.reroot(root: $0, outgroupNodeID: selID), ascending: false)
                        }
                        selectedNodeID = nil
                    }
                    .controlSize(.regular)
                    .seqProminentGlassButton()
                }

                Spacer()

                HStack(spacing: 4) {
                    Button { zoomScale = max(0.4, zoomScale - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                        .buttonStyle(.borderless)
                    Text("\(Int(zoomScale * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 40)
                    Button { zoomScale = min(3.5, zoomScale + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
                        .buttonStyle(.borderless)
                    Button("100%") { zoomScale = 1.0 }
                        .controlSize(.mini)
                }

                Menu {
                    Button(viewModel.t("导出 Newick (.nwk)...", "Export Newick (.nwk)...")) {
                        viewModel.saveText(tree.newick, defaultName: "\(tree.name).nwk", allowedExtensions: ["nwk", "newick"])
                    }
                    Divider()
                    Button(viewModel.t("导出矢量 SVG (.svg)...", "Export Vector SVG (.svg)...")) {
                        let svg = TreeExporter.toSVG(root: tree.root, options: options)
                        viewModel.saveText(svg, defaultName: "\(tree.name).svg", allowedExtensions: ["svg"])
                    }
                    Button(viewModel.t("导出矢量 PDF (.pdf)...", "Export Vector PDF (.pdf)...")) {
                        let pdf = TreeExporter.toPDFData(root: tree.root, options: options)
                        viewModel.saveData(pdf, defaultName: "\(tree.name).pdf", allowedExtensions: ["pdf"])
                    }
                    Button(viewModel.t("导出高清 PNG (.png)...", "Export High-DPI PNG (.png)...")) {
                        if let png = TreeExporter.toPNGData(root: tree.root, options: options, scale: 2.0) {
                            viewModel.saveData(png, defaultName: "\(tree.name).png", allowedExtensions: ["png"])
                        }
                    }
                } label: {
                    Label(viewModel.t("导出", "Export"), systemImage: "square.and.arrow.up")
                }
                .controlSize(.regular)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .seqGlassBar(cornerRadius: 13)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                Text(tree.name)
                    .font(.system(size: 13, weight: .semibold))
                Text(viewModel.t("\(tree.root.leafCount) 个分类单元", "\(tree.root.leafCount) taxa"))
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(viewModel.t("方法：\(tree.method.localizedName(viewModel.language))", "Method: \(tree.method.localizedName(viewModel.language))"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(viewModel.t("点击叶节点或分支节点可高亮支系并设为外群", "Click any node to highlight clade or set outgroup"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .seqGlassCapsule()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .inspector(isPresented: $viewModel.showInspector) {
            inspectorContent
                .inspectorColumnWidth(min: 240, ideal: 270, max: 340)
        }
        .onChange(of: tree.id) { _, _ in
            selectedNodeID = nil
        }
    }

    private var inspectorContent: some View {
        Form {
            Section(viewModel.t("拓扑与定根", "Tree Topology")) {
                Picker(viewModel.t("树形布局", "Layout"), selection: $options.layoutMode) {
                    ForEach(TreeLayoutMode.allCases) { m in Text(m.localizedName(viewModel.language)).tag(m) }
                }
                Picker(viewModel.t("分支样式", "Branch Style"), selection: $options.branchStyle) {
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
                Toggle(viewModel.t("显示节点支持率", "Show Node Support"), isOn: $options.showSupport)
                if options.showSupport {
                    Picker(viewModel.t("显示格式", "Format"), selection: $options.supportFormat) {
                        ForEach(SupportFormat.allCases) { fmt in Text(fmt.localizedName(viewModel.language)).tag(fmt) }
                    }
                    Slider(value: $options.minSupportPercent, in: 0...100, step: 5) {
                        Text(viewModel.t("最低阈值：\(Int(options.minSupportPercent))%", "Min Support: \(Int(options.minSupportPercent))%"))
                    }
                }
                Toggle(viewModel.t("显示分支长度", "Show Branch Lengths"), isOn: $options.showBranchLengths)
                Toggle(viewModel.t("显示比例尺", "Show Scale Bar"), isOn: $options.showScaleBar)
            }

            Section(viewModel.t("外观样式", "Appearance")) {
                Slider(value: $options.fontSize, in: 9...20, step: 0.5) {
                    Text(viewModel.t(String(format: "字号 (%.1f pt)", options.fontSize), String(format: "Font Size (%.1f pt)", options.fontSize)))
                }
                Slider(value: $options.strokeWidth, in: 0.8...3.5, step: 0.2) {
                    Text(viewModel.t(String(format: "线条粗细 (%.1f pt)", options.strokeWidth), String(format: "Line Width (%.1f pt)", options.strokeWidth)))
                }
                if options.layoutMode == .rectangular {
                    Slider(value: $options.rowSpacing, in: 16...42, step: 2) {
                        Text(viewModel.t("行间距 (\(Int(options.rowSpacing)) pt)", "Row Spacing (\(Int(options.rowSpacing)) pt)"))
                    }
                    Slider(value: $options.treeWidth, in: 280...950, step: 20) {
                        Text(viewModel.t("树体宽度 (\(Int(options.treeWidth)) pt)", "Tree Width (\(Int(options.treeWidth)) pt)"))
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
