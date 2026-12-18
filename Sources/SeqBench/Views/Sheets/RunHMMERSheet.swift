import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SeqBenchCore

/// 本地 HMMER 3.4 保守结构域扫描配置弹窗（支持内置 Pfam 示例模型与任意自定义 .hmm / Pfam-A.hmm）
struct RunHMMERSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: HMMERMode = .hmmsearch
    @State private var selectedProfilePaths: Set<String> = []
    @State private var customProfilePaths: [String] = []
    @State private var thresholdMode: HMMERThresholdMode = .evalue
    @State private var evalueText: String = "1e-5"
    @State private var nucleicStrategy: InterProNucleicStrategy = .translateLongestORF
    @State private var threads: Int = 0

    private var bundledProfiles: [URL] {
        ToolDetector.bundledHMMProfileURLs()
    }

    private var hasNucleicSequences: Bool {
        viewModel.hmmerSheetCandidates.contains { $0.type.isNucleic }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    viewModel.t("本地 HMMER 3 保守结构域扫描", "Local HMMER 3 Domain Search"),
                    systemImage: "waveform.path.ecg"
                )
                .font(.title3.weight(.semibold))
                Spacer()
                if let status = viewModel.toolStatus(named: "HMMER"), status.isAvailable {
                    Text(status.isBundled
                         ? viewModel.t("内置已就绪", "Bundled & Ready")
                         : status.versionText)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.14), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            Text(viewModel.t(
                "100% 离线在本地运行，不上传任何序列。支持选择内置公共 Pfam 示例模型（WRKY / NB-ARC）或导入本地自定义 .hmm / Pfam-A.hmm 数据库。",
                "Runs 100% offline locally without uploading sequences. Choose bundled public Pfam example profiles (WRKY / NB-ARC) or browse local .hmm / Pfam-A.hmm libraries."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            Form {
                Picker(viewModel.t("运行模式", "Engine Mode"), selection: $mode) {
                    ForEach(HMMERMode.allCases) { m in
                        Text(m.localizedName(viewModel.language)).tag(m)
                    }
                }

                Section(viewModel.t("HMM 模型文件 (.hmm)", "HMM Profile Files (.hmm)")) {
                    if !bundledProfiles.isEmpty {
                        ForEach(bundledProfiles, id: \.path) { url in
                            Toggle(
                                "\(url.lastPathComponent)  (\(viewModel.t("内置公开 Pfam 示例", "Bundled Public Pfam Example")))",
                                isOn: Binding(
                                    get: { selectedProfilePaths.contains(url.path) },
                                    set: { checked in
                                        if checked { selectedProfilePaths.insert(url.path) }
                                        else { selectedProfilePaths.remove(url.path) }
                                    }
                                )
                            )
                        }
                    }

                    ForEach(customProfilePaths, id: \.self) { path in
                        HStack {
                            Toggle(
                                URL(fileURLWithPath: path).lastPathComponent,
                                isOn: Binding(
                                    get: { selectedProfilePaths.contains(path) },
                                    set: { checked in
                                        if checked { selectedProfilePaths.insert(path) }
                                        else { selectedProfilePaths.remove(path) }
                                    }
                                )
                            )
                            Spacer()
                            Text(path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Button {
                        pickHMMFiles()
                    } label: {
                        Label(viewModel.t("添加本地 .hmm / Pfam-A.hmm 文件...", "Add Local .hmm / Pfam-A.hmm..."), systemImage: "plus.circle")
                    }
                }

                Section(viewModel.t("阈值与计算参数", "Thresholds & Compute")) {
                    Picker(viewModel.t("显著性阈值", "Significance Cutoff"), selection: $thresholdMode) {
                        ForEach(HMMERThresholdMode.allCases) { tm in
                            Text(tm.localizedName(viewModel.language)).tag(tm)
                        }
                    }

                    if thresholdMode == .evalue {
                        HStack {
                            Text(viewModel.t("结构域 i-Evalue 上限：", "Domain i-Evalue Cutoff:"))
                            TextField("1e-5", text: $evalueText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                        }
                    }

                    if hasNucleicSequences {
                        Picker(viewModel.t("核酸自动翻译策略", "Nucleic Translation"), selection: $nucleicStrategy) {
                            Text(InterProNucleicStrategy.translateLongestORF.localizedName(viewModel.language))
                                .tag(InterProNucleicStrategy.translateLongestORF)
                            Text(InterProNucleicStrategy.translateFrame1.localizedName(viewModel.language))
                                .tag(InterProNucleicStrategy.translateFrame1)
                        }
                    }

                    Picker(viewModel.t("计算线程", "Threads"), selection: $threads) {
                        ForEach(ToolPaths.availableThreadChoices, id: \.self) { c in
                            Text(c == 0
                                ? viewModel.t("自动（半数：\(ToolPaths.defaultHalfThreadCount) 核）", "Auto (\(ToolPaths.defaultHalfThreadCount) cores)")
                                : "\(c)"
                            ).tag(c)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Text(viewModel.t(
                    "目标序列：\(viewModel.hmmerSheetCandidates.count) 条 · 已选模型：\(selectedProfilePaths.count) 个",
                    "Targets: \(viewModel.hmmerSheetCandidates.count) seqs · Selected HMMs: \(selectedProfilePaths.count)"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button(viewModel.t("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(viewModel.t("开始本地扫描", "Run Local HMMER")) {
                    let cutoff = Double(evalueText.trimmingCharacters(in: .whitespaces)) ?? 1e-5
                    let req = HMMERRequest(
                        mode: mode,
                        hmmProfilePaths: Array(selectedProfilePaths).sorted(),
                        thresholdMode: thresholdMode,
                        domainIEvalueCutoff: cutoff,
                        nucleicStrategy: nucleicStrategy,
                        geneticCode: viewModel.alignmentGeneticCode,
                        threads: threads,
                        hmmerBinDir: viewModel.toolPaths.hmmerBinDir
                    )
                    dismiss()
                    viewModel.runHMMER(
                        sequences: viewModel.hmmerSheetCandidates,
                        request: req,
                        ownerAlignmentID: viewModel.hmmerSheetOwnerAlignmentID
                    )
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedProfilePaths.isEmpty || viewModel.hmmerSheetCandidates.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 580, height: 500)
        .onAppear {
            threads = viewModel.toolPaths.threadCount
            if selectedProfilePaths.isEmpty, let first = bundledProfiles.first {
                selectedProfilePaths.insert(first.path)
            }
        }
    }

    private func pickHMMFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "hmm") ?? .data, .data]
        if panel.runModal() == .OK {
            for url in panel.urls {
                if !customProfilePaths.contains(url.path) {
                    customProfilePaths.append(url.path)
                }
                selectedProfilePaths.insert(url.path)
            }
        }
    }
}
