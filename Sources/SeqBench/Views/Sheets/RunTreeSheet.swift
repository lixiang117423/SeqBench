import SwiftUI
import SeqBenchCore

/// 发起系统发育建树配置弹窗（支持 NJ/BioNJ/UPGMA/WPGMA/MP + FastTree/IQ-TREE/RAxML-NG 与未安装提示）
struct RunTreeSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedAlignmentID: UUID?
    @State private var treeName: String = ""
    @State private var method: TreeMethod = .bionj
    @State private var distanceModel: DistanceModel = .kimura2P
    @State private var fastTreeModel: FastTreeModel = .auto
    @State private var bootstrapReplicates: Int = 100
    @State private var threadCount: Int = 0
    @State private var copiedInstallHint: Bool = false

    private let bootstrapChoices = [0, 50, 100, 200, 500]

    private var selectedAlignment: AlignmentResult? {
        guard let id = selectedAlignmentID else { return nil }
        return viewModel.alignment(for: id)
    }

    private var isSelectedMethodReady: Bool {
        guard let tool = method.requiredToolName else { return true }
        return viewModel.isToolAvailable(tool)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(viewModel.t("构建系统发育树", "Build Phylogenetic Tree"))
                .font(.title3.bold())

            Form {
                Picker(viewModel.t("来源比对", "Source Alignment"), selection: $selectedAlignmentID) {
                    ForEach(viewModel.alignments) { aln in
                        Text(viewModel.t(
                            "\(aln.name)（\(aln.sequences.count) 条 × \(aln.alignmentLength) 列）",
                            "\(aln.name) (\(aln.sequences.count) taxa × \(aln.alignmentLength) cols)"
                        ))
                        .tag(Optional(aln.id))
                    }
                }

                TextField(viewModel.t("树名称", "Tree Name"), text: $treeName)

                Picker(viewModel.t("建树方法", "Method"), selection: $method) {
                    ForEach(TreeMethod.allCases) { m in
                        Text(methodLabel(m)).tag(m)
                    }
                }

                if method.usesDistanceModel {
                    Picker(viewModel.t("进化距离模型", "Distance Model"), selection: $distanceModel) {
                        ForEach(DistanceModel.allCases) { dm in
                            Text(dm.localizedName(viewModel.language)).tag(dm)
                        }
                    }
                }

                if method == .fastTree && isSelectedMethodReady {
                    let isNucleic = selectedAlignment?.sequenceType.isNucleic ?? true
                    Picker(viewModel.t("替代模型", "Substitution Model"), selection: $fastTreeModel) {
                        ForEach(FastTreeModel.applicableCases(isNucleic: isNucleic)) { fm in
                            Text(fm.localizedName(viewModel.language)).tag(fm)
                        }
                    }
                }

                if method.supportsBootstrapPicker && isSelectedMethodReady {
                    Picker(viewModel.t("自展检验次数 (Bootstrap)", "Bootstrap Replicates"), selection: $bootstrapReplicates) {
                        ForEach(bootstrapChoices, id: \.self) { rep in
                            Text(rep == 0 ? viewModel.t("不计算 (0)", "None (0)") : "\(rep)").tag(rep)
                        }
                    }
                }

                if !method.isBuiltIn && isSelectedMethodReady {
                    let maxCores = ProcessInfo.processInfo.activeProcessorCount
                    let halfCores = ToolPaths.defaultHalfThreadCount
                    Picker(viewModel.t("计算线程数", "Threads"), selection: $threadCount) {
                        ForEach(ToolPaths.availableThreadChoices, id: \.self) { count in
                            Text(count == 0
                                ? viewModel.t("自动（默认半数：\(halfCores) / \(maxCores) 核）", "Auto (Half: \(halfCores) / \(maxCores) Cores)")
                                : viewModel.t("\(count) 线程", "\(count) Threads")
                            ).tag(count)
                        }
                    }
                }

                if isSelectedMethodReady {
                    Text(methodDescription(method))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let tool = method.requiredToolName {
                    missingToolNotice(toolName: tool, brewCmd: installCommand(for: tool))
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(viewModel.t("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(viewModel.t("开始建树", "Build Tree")) {
                    guard let alnID = selectedAlignmentID else { return }
                    viewModel.runTree(
                        alignmentID: alnID,
                        name: treeName.trimmingCharacters(in: .whitespacesAndNewlines),
                        method: method,
                        distanceModel: distanceModel,
                        fastTreeModel: fastTreeModel,
                        bootstrapReplicates: bootstrapReplicates,
                        threads: threadCount
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .seqProminentGlassButton()
                .disabled(selectedAlignmentID == nil || !isSelectedMethodReady)
            }
        }
        .padding(20)
        .frame(width: 540, height: 470)
        .onAppear {
            viewModel.refreshToolStatuses()
            selectedAlignmentID = viewModel.treeSheetSourceAlignmentID ?? viewModel.alignments.last?.id
            treeName = "Tree_\(viewModel.trees.count + 1)"
            if let aln = selectedAlignment {
                distanceModel = aln.sequenceType.isNucleic ? .kimura2P : .poisson
            }
            fastTreeModel = .auto
            threadCount = viewModel.toolPaths.threadCount
            copiedInstallHint = false
        }
        .onChange(of: method) { _, _ in
            copiedInstallHint = false
        }
    }

    private func methodLabel(_ m: TreeMethod) -> String {
        let base = m.localizedName(viewModel.language)
        guard let tool = m.requiredToolName else { return base }
        return viewModel.isToolAvailable(tool) ? base : "\(base) \(viewModel.t("[未安装]", "[Not Installed]"))"
    }

    private func methodDescription(_ m: TreeMethod) -> String {
        switch m {
        case .nj:
            return viewModel.t("经典 Saitou-Nei 邻接法：不假设分子钟，速度快，适合任意规模序列快速建树。", "Classic Saitou-Nei Neighbor-Joining: no molecular clock assumption, fast and reliable.")
        case .bionj:
            return viewModel.t("Gascuel (1997) 方差加权邻接法：在进化速率异质或分支较长时拓扑精度优于标准 NJ。", "Gascuel (1997) variance-weighted NJ: improved topology accuracy under rate heterogeneity.")
        case .upgma:
            return viewModel.t("非加权组平均法（超度量树）：假设分子钟等速进化，所有叶到根等距，输出自带定根。", "UPGMA ultrametric clustering: assumes molecular clock with equal root-to-tip distances.")
        case .wpgma:
            return viewModel.t("McQuitty 加权组平均法（超度量树）：合并簇时取等权均值，减小大簇对距离的主导影响。", "WPGMA (McQuitty) ultrametric clustering: equal-weight cluster averaging.")
        case .maximumParsimony:
            return viewModel.t("纯 Swift 最大简约法：Fitch 位掩码评分 + 站点压缩 + 逐步加枝 + NNI 局部拓扑搜索。", "Pure Swift Maximum Parsimony: Fitch bitmask scoring + stepwise addition + NNI local search.")
        case .fastTree:
            return viewModel.t("调用本机 FastTree（近似最大似然），输出 SH-like 局部支持率，极速且准确。", "Uses local FastTree (Approximate ML) with SH-like local support values.")
        case .iqtree:
            return viewModel.t("调用本机 IQ-TREE 2/3（-m MFP 自动选最优替代模型 + 1000 次 UFBoot 超快自展，≥4 条序列启用自展）。", "Uses local IQ-TREE 2/3 (-m MFP ModelFinder + 1000 UFBoot replicates when taxa ≥ 4).")
        case .raxmlNG:
            return viewModel.t("调用本机 RAxML-NG（核酸 GTR+G / 蛋白 LG+G 最大似然树 + 可选 Felsenstein 自展）。", "Uses local RAxML-NG (GTR+G for DNA/RNA, LG+G for Protein, optional Felsenstein bootstrap).")
        }
    }

    private func installCommand(for tool: String) -> String {
        switch tool {
        case "FastTree": return "brew install fasttree"
        case "IQ-TREE": return "brew install iqtree2"
        case "RAxML-NG": return "conda install -c bioconda raxml-ng"
        default: return "brew install \(tool.lowercased())"
        }
    }

    private func missingToolNotice(toolName: String, brewCmd: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(viewModel.t(
                    "本机尚未检测到 \(toolName)，可改用内置 NJ / BioNJ / UPGMA / MP 或 FastTree / IQ-TREE，也可先安装：",
                    "\(toolName) is not installed on this Mac. Use another available method, or install it:"
                ))
                .font(.caption)
            }
            HStack(spacing: 8) {
                Text(brewCmd)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                Button(copiedInstallHint ? viewModel.t("已复制", "Copied") : viewModel.t("复制安装命令", "Copy Command")) {
                    viewModel.copyToPasteboard(brewCmd)
                    copiedInstallHint = true
                }
                .controlSize(.small)
                Spacer()
            }
            Text(viewModel.t("若已在其他目录安装，可在「设置 (⌘,)」中指定路径并重新检测。", "If installed elsewhere, configure its path in Settings (⌘,)."))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
