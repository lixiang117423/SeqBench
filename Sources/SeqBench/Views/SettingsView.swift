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

            Section(viewModel.t("在线 Domain 分析（EBI InterProScan）", "Online Domain Analysis (EBI InterProScan)")) {
                Toggle(
                    viewModel.t("启用 EBI InterProScan 在线结构域分析", "Enable Online EBI InterProScan Domain Analysis"),
                    isOn: $viewModel.interProSettings.isEnabled
                )
                Text(viewModel.t(
                    "默认关闭以保护未发表序列隐私。开启后，仅在您手动点击「Domain 分析」并确认提交时，才会将所选序列经 HTTPS 发送至 EMBL-EBI 公共服务器（结果在 EBI 暂存约 7 天）。未发表的保密序列请谨慎使用。",
                    "Disabled by default to protect unpublished sequences. When enabled, sequences are only uploaded over HTTPS to EMBL-EBI (retained ~7 days) when you manually submit a Domain Analysis job."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                if viewModel.interProSettings.isEnabled {
                    HStack(spacing: 8) {
                        Text(viewModel.t("EBI 联系邮箱：", "EBI Email:"))
                            .frame(width: 100, alignment: .leading)
                        TextField("", text: $viewModel.interProSettings.email, prompt: Text(viewModel.t("可选（留空自动使用 SeqBench 默认标识邮箱）", "Optional (auto-uses SeqBench default client email)")))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Image(systemName: viewModel.interProSettings.isEmailEmptyOrValid ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(viewModel.interProSettings.isEmailEmptyOrValid ? .green : .orange)
                            .help(viewModel.interProSettings.isEmailEmptyOrValid
                                  ? viewModel.t("就绪（留空时自动使用 SeqBench 默认标识邮箱）", "Ready (uses default client email if blank)")
                                  : viewModel.t("邮箱格式无效，请修正或留空", "Invalid email format; fix or leave blank"))
                    }

                    HStack(spacing: 8) {
                        Text(viewModel.t("默认数据库预设：", "Default DBs:"))
                            .frame(width: 100, alignment: .leading)
                        Button(viewModel.t("常用 8 核心库（推荐）", "Core 8 DBs (Fast)")) {
                            viewModel.interProSettings.selectedApplications = InterProDatabaseOption.corePresetIDs
                        }
                        .controlSize(.small)
                        Button(viewModel.t("全部 24 库", "All 24 DBs")) {
                            viewModel.interProSettings.selectedApplications = InterProDatabaseOption.allIDs
                        }
                        .controlSize(.small)
                        Spacer()
                        Text(viewModel.t(
                            "已选 \(viewModel.interProSettings.selectedApplications.count) / 24",
                            "\(viewModel.interProSettings.selectedApplications.count) / 24 selected"
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 16) {
                        Toggle(viewModel.t("返回 GO 注释", "Include GO Terms"), isOn: $viewModel.interProSettings.includeGOTerms)
                        Toggle(viewModel.t("返回通路注释", "Include Pathways"), isOn: $viewModel.interProSettings.includePathways)
                    }
                }
            }

            Section(viewModel.t("在线 NCBI BLAST（默认关闭，本地 BLAST 免开启）", "Online NCBI BLAST (Opt-In; Local BLAST Always Ready)")) {
                Toggle(
                    viewModel.t("启用 NCBI 在线 BLAST (blast.ncbi.nlm.nih.gov)", "Enable Online NCBI BLAST (blast.ncbi.nlm.nih.gov)"),
                    isOn: $viewModel.blastSettings.isOnlineEnabled
                )
                Text(viewModel.t(
                    "本地 BLAST（选序列做库或本地数据库）完全离线、随时可用；NCBI 在线 BLAST 默认关闭，开启后仅在您手动提交时将 Query 序列经 HTTPS 发送至 NCBI 服务器。",
                    "Local BLAST (selected sequences or local DB) is 100% offline and always ready. Online NCBI BLAST is disabled by default and only uploads queries when you explicitly submit."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                if viewModel.blastSettings.isOnlineEnabled {
                    HStack(spacing: 8) {
                        Text(viewModel.t("NCBI 联系邮箱：", "NCBI Email:"))
                            .frame(width: 100, alignment: .leading)
                        TextField("", text: $viewModel.blastSettings.email, prompt: Text("optional: researcher@institution.edu"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                    }
                }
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
                toolRow(
                    title: "HMMER 3.4 (bin dir: hmmsearch / hmmscan / hmmpress)",
                    path: $viewModel.toolPaths.hmmerBinDir,
                    status: viewModel.toolStatuses.first { $0.name == "HMMER" }
                )
                toolRow(
                    title: "BLAST+ (bin dir: blastn / blastp / makeblastdb)",
                    path: $viewModel.toolPaths.blastBinDir,
                    status: viewModel.toolStatuses.first { $0.name == "BLAST+" }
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
                    "全部 10 个核心引擎（MAFFT、MUSCLE 5、Clustal Omega、Kalign 4、FastTree、IQ-TREE 3、RAxML-NG 2、HMMER 3.4 hmmsearch/hmmscan/hmmpress）均已随 SeqBench.app 内嵌打包（Apple Silicon 零依赖）；运行临时目录固定位于 ~/tmp/seqbench/。",
                    "All 10 bundled binaries (MAFFT, MUSCLE 5, Clustal Omega, Kalign 4, FastTree, IQ-TREE 3, RAxML-NG 2, and HMMER 3.4 hmmsearch/hmmscan/hmmpress) ship inside SeqBench.app for zero-setup Apple Silicon portability. Scratch files live under ~/tmp/seqbench/."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 700)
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
