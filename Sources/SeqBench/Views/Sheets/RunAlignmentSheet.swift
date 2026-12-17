import SwiftUI
import SeqBenchCore

/// 发起多序列比对配置弹窗（支持 MAFFT 全模式 / MUSCLE 5 / Clustal Omega / 内置渐进 / Kalign 3 与未安装提示）
struct RunAlignmentSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIDs: Set<UUID> = []
    @State private var alignmentName: String = ""
    @State private var engine: AlignmentEngine = .mafftAuto
    @State private var threadCount: Int = 0
    @State private var copiedInstallHint: Bool = false

    private var isSelectedEngineReady: Bool {
        guard let tool = engine.requiredToolName else { return true }
        return viewModel.isToolAvailable(tool)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(viewModel.t("多序列比对设置", "Multiple Sequence Alignment"))
                .font(.title3.bold())

            HStack {
                Text(viewModel.t("结果名称：", "Result Name:"))
                TextField("Alignment_1", text: $alignmentName)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Text(viewModel.t("比对算法：", "Algorithm:"))
                Picker("", selection: $engine) {
                    ForEach(AlignmentEngine.runnableEngines) { eng in
                        Text(engineLabel(eng)).tag(eng)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 300)

                Text(viewModel.t("线程数：", "Threads:"))
                let halfCores = ToolPaths.defaultHalfThreadCount
                Picker("", selection: $threadCount) {
                    ForEach(ToolPaths.availableThreadChoices, id: \.self) { count in
                        Text(count == 0
                            ? viewModel.t("自动 (\(halfCores)核)", "Auto (\(halfCores))")
                            : "\(count)"
                        ).tag(count)
                    }
                }
                .labelsHidden()
                .frame(width: 98)
                .disabled(engine == .builtInProgressive)
                Spacer()
            }

            if isSelectedEngineReady {
                Text(engineDescription(engine))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let tool = engine.requiredToolName {
                missingToolNotice(toolName: tool, installCmd: installCommand(for: tool))
            }

            HStack {
                Text(viewModel.t("选择参与比对的序列 (\(selectedIDs.count) / \(viewModel.sequences.count))", "Select Sequences (\(selectedIDs.count) / \(viewModel.sequences.count))"))
                    .font(.headline)
                Spacer()
                Button(viewModel.t("全选", "All")) {
                    selectedIDs = Set(viewModel.sequences.map(\.id))
                }
                .controlSize(.small)
                Button(viewModel.t("核酸", "DNA/RNA")) {
                    selectedIDs = Set(viewModel.sequences.filter { $0.type.isNucleic }.map(\.id))
                }
                .controlSize(.small)
                Button(viewModel.t("蛋白", "Protein")) {
                    selectedIDs = Set(viewModel.sequences.filter { $0.type == .protein }.map(\.id))
                }
                .controlSize(.small)
                Button(viewModel.t("清空", "None")) {
                    selectedIDs.removeAll()
                }
                .controlSize(.small)
            }

            List {
                ForEach(viewModel.sequences) { seq in
                    Toggle(isOn: Binding(
                        get: { selectedIDs.contains(seq.id) },
                        set: { checked in
                            if checked { selectedIDs.insert(seq.id) }
                            else { selectedIDs.remove(seq.id) }
                        }
                    )) {
                        HStack {
                            Text(seq.name)
                                .font(.system(size: 13))
                            Spacer()
                            Text("\(seq.type.localizedName(viewModel.language)) · \(seq.ungappedLength) \(seq.type.unitLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .border(Color.secondary.opacity(0.25), width: 1)
            .frame(minHeight: 200)

            HStack {
                if selectedIDs.count < 2 {
                    Text(viewModel.t("请至少选择 2 条序列。", "Select at least 2 sequences."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button(viewModel.t("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(viewModel.t("开始比对", "Run Alignment")) {
                    let ordered = viewModel.sequences.map(\.id).filter { selectedIDs.contains($0) }
                    viewModel.runAlignment(
                        selectedIDs: ordered,
                        name: alignmentName.trimmingCharacters(in: .whitespacesAndNewlines),
                        engine: engine,
                        threads: threadCount
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(selectedIDs.count < 2 || !isSelectedEngineReady)
            }
        }
        .padding(20)
        .frame(width: 560, height: 510)
        .onAppear {
            viewModel.refreshToolStatuses()
            selectedIDs = viewModel.alignSheetPreselectedIDs
            alignmentName = "Alignment_\(viewModel.alignments.count + 1)"
            threadCount = viewModel.toolPaths.threadCount
            copiedInstallHint = false
        }
        .onChange(of: engine) { _, _ in
            copiedInstallHint = false
        }
    }

    private func engineLabel(_ eng: AlignmentEngine) -> String {
        let base = eng.localizedName(viewModel.language)
        guard let tool = eng.requiredToolName else { return base }
        return viewModel.isToolAvailable(tool) ? base : "\(base) \(viewModel.t("[未安装]", "[Not Installed]"))"
    }

    private func engineDescription(_ eng: AlignmentEngine) -> String {
        switch eng {
        case .mafftAuto:
            return viewModel.t("MAFFT 自动按序列数与长度选择最优策略（兼顾速度与精度，默认推荐）。", "MAFFT automatically selects the optimal strategy based on sequence count and length.")
        case .mafftLinsi:
            return viewModel.t("MAFFT L-INS-i：局部成对迭代优化（--localpair --maxiterate 1000），适合含保守结构域的序列。", "MAFFT L-INS-i: local pairwise iterative refinement, ideal for sequences with conserved domains.")
        case .mafftGinsi:
            return viewModel.t("MAFFT G-INS-i：全局成对迭代优化（--globalpair --maxiterate 1000），适合全长同源序列。", "MAFFT G-INS-i: global pairwise iterative refinement, ideal for globally homologous sequences.")
        case .mafftEinsi:
            return viewModel.t("MAFFT E-INS-i：仿射缺口全局迭代（--genafpair --maxiterate 1000），适合含大段插缺或多结构域序列。", "MAFFT E-INS-i: generalized affine gap iterative refinement, ideal for multi-domain sequences with large gaps.")
        case .mafftFftns2:
            return viewModel.t("MAFFT FFT-NS-2：超快两次渐进引导树比对（--retree 2），适合大规模序列快速预览。", "MAFFT FFT-NS-2: very fast progressive alignment (--retree 2) for large datasets.")
        case .muscle5:
            return viewModel.t("MUSCLE 5 PPP（-align）：高精度隐马尔可夫概率一致性比对，适合中小规模序列集。", "MUSCLE 5 PPP (-align): high-accuracy probabilistic consistency alignment.")
        case .muscle5Super5:
            return viewModel.t("MUSCLE 5 Super5（-super5）：面向数百至数千条序列的分治加速比对算法。", "MUSCLE 5 Super5 (-super5): divide-and-conquer scaling for hundreds to thousands of sequences.")
        case .clustalOmega:
            return viewModel.t("Clustal Omega：基于 mBed 引导树与 HMM Profile-Profile 的经典快速多序列比对。", "Clustal Omega: classic scalable HMM profile-profile progressive alignment.")
        case .builtInProgressive:
            return viewModel.t("内置纯 Swift 渐进比对（k-mer UPGMA + Gotoh 仿射罚分 + BLOSUM62），零外部依赖（上限 4000 残基）。", "Built-in pure Swift progressive aligner (k-mer UPGMA + Gotoh affine gap + BLOSUM62, no external binary, up to 4,000 residues).")
        case .kalign:
            return viewModel.t("Kalign 3：SIMD 向量化加速的超快 Wu-Manber 渐进比对引擎。", "Kalign 3: SIMD-accelerated ultra-fast Wu-Manber progressive aligner.")
        case .unaligned:
            return ""
        }
    }

    private func installCommand(for tool: String) -> String {
        switch tool {
        case "MAFFT": return "brew install mafft"
        case "MUSCLE": return "brew install muscle"
        case "Clustal Omega": return "brew install clustal-omega"
        case "Kalign": return "brew install kalign"
        default: return "brew install \(tool.lowercased())"
        }
    }

    private func missingToolNotice(toolName: String, installCmd: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(viewModel.t(
                    "本机尚未检测到 \(toolName)，可改用 MAFFT / MUSCLE 5 / Clustal Omega / 内置渐进比对，或安装：",
                    "\(toolName) is not installed on this Mac. Use another available engine, or install:"
                ))
                .font(.caption)
            }
            HStack(spacing: 8) {
                Text(installCmd)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                Button(copiedInstallHint ? viewModel.t("已复制", "Copied") : viewModel.t("复制安装命令", "Copy Command")) {
                    viewModel.copyToPasteboard(installCmd)
                    copiedInstallHint = true
                }
                .controlSize(.small)
                Spacer()
            }
        }
        .padding(8)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
