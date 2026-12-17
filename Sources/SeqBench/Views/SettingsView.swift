import SwiftUI
import SeqBenchCore

/// 应用设置窗口（界面语言 + 外部生信工具路径与状态，Cmd + ,）
struct SettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        Form {
            Section(viewModel.t("界面语言", "Interface Language")) {
                Picker(viewModel.t("显示语言", "Language"), selection: $viewModel.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                Text(viewModel.t("切换后立即生效，无需重启应用。默认语言为简体中文。", "Takes effect immediately without restarting. Default is Simplified Chinese."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(viewModel.t("计算线程", "Compute Threads")) {
                let maxCores = ProcessInfo.processInfo.activeProcessorCount
                let halfCores = ToolPaths.defaultHalfThreadCount
                Picker(viewModel.t("默认线程数", "Default Threads"), selection: $viewModel.toolPaths.threadCount) {
                    ForEach(ToolPaths.availableThreadChoices, id: \.self) { count in
                        Text(count == 0
                            ? viewModel.t("自动（默认半数：\(halfCores) / \(maxCores) 核）", "Auto (Half: \(halfCores) / \(maxCores) Cores)")
                            : viewModel.t("\(count) 线程", "\(count) Threads")
                        ).tag(count)
                    }
                }
                .onChange(of: viewModel.toolPaths.threadCount) { _, _ in
                    viewModel.toolPaths.save()
                }
                Text(viewModel.t(
                    "作用于 MAFFT、MUSCLE 5、Clustal Omega、Kalign、FastTree、多线程 IQ-TREE 与 RAxML-NG（本机逻辑核心：\(maxCores)）；在比对/建树弹窗中也可单次覆盖。",
                    "Applies to MAFFT, MUSCLE 5, Clustal Omega, Kalign, FastTree, multi-core IQ-TREE, and RAxML-NG (\(maxCores) logical cores detected). Can be overridden per run."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(viewModel.t("外部生信命令行工具", "External Bioinformatics Binaries")) {
                toolRow(
                    title: "MAFFT",
                    path: $viewModel.toolPaths.mafftPath,
                    status: viewModel.toolStatuses.first { $0.name == "MAFFT" }
                )
                toolRow(
                    title: "MUSCLE",
                    path: $viewModel.toolPaths.musclePath,
                    status: viewModel.toolStatuses.first { $0.name == "MUSCLE" }
                )
                toolRow(
                    title: "Clustal Omega",
                    path: $viewModel.toolPaths.clustaloPath,
                    status: viewModel.toolStatuses.first { $0.name == "Clustal Omega" }
                )
                toolRow(
                    title: "Kalign",
                    path: $viewModel.toolPaths.kalignPath,
                    status: viewModel.toolStatuses.first { $0.name == "Kalign" }
                )
                toolRow(
                    title: "FastTree",
                    path: $viewModel.toolPaths.fastTreePath,
                    status: viewModel.toolStatuses.first { $0.name == "FastTree" }
                )
                toolRow(
                    title: "IQ-TREE (2 / 3)",
                    path: $viewModel.toolPaths.iqtreePath,
                    status: viewModel.toolStatuses.first { $0.name == "IQ-TREE" }
                )
                toolRow(
                    title: "RAxML-NG",
                    path: $viewModel.toolPaths.raxmlNGPath,
                    status: viewModel.toolStatuses.first { $0.name == "RAxML-NG" }
                )
            }

            Section {
                HStack {
                    Button(viewModel.t("自动检测路径", "Auto-Detect Paths")) {
                        viewModel.autoDetectTools()
                    }
                    Button(viewModel.t("保存并重新检测版本", "Save & Re-Check Versions")) {
                        viewModel.saveToolPaths()
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                Text(viewModel.t(
                    "全部 7 个外部引擎（MAFFT、MUSCLE 5、Clustal Omega、Kalign 4、FastTree、IQ-TREE 3、RAxML-NG 2）均已随 SeqBench.app 内嵌打包（Apple Silicon 零依赖）；运行临时目录固定位于 ~/tmp/seqbench/。",
                    "All 7 engines (MAFFT, MUSCLE 5, Clustal Omega, Kalign 4, FastTree, IQ-TREE 3, RAxML-NG 2) are bundled inside SeqBench.app for zero-setup Apple Silicon portability. Scratch files live under ~/tmp/seqbench/."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 600, height: 640)
        .onAppear {
            viewModel.refreshToolStatuses()
        }
    }

    @ViewBuilder
    private func toolRow(title: String, path: Binding<String>, status: ToolStatus?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                if let status = status {
                    let badgeText: String = {
                        if !status.isAvailable {
                            return viewModel.t("未检测到", "Not Found")
                        }
                        return status.isBundled
                            ? viewModel.t("内置已就绪", "Bundled & Ready")
                            : viewModel.t("本机已就绪", "System Ready")
                    }()
                    Label(
                        badgeText,
                        systemImage: status.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(status.isAvailable ? .green : .orange)
                }
            }
            TextField("", text: path, prompt: Text("/opt/homebrew/bin/..."))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            if let status = status {
                Text(status.versionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
