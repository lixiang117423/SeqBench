import SwiftUI
import SeqBenchCore

/// 发起 EBI InterProScan 5 在线 Domain 分析的配置与隐私确认弹窗（默认关闭，用户显式开启后方可执行）
struct RunInterProSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIDs: Set<UUID> = []
    @State private var nucleicStrategy: InterProNucleicStrategy = .translateLongestORF
    @State private var selectedApps: Set<String> = Set(InterProDatabaseOption.corePresetIDs)
    @State private var includeGOTerms: Bool = true
    @State private var includePathways: Bool = true
    @State private var showAllDatabases: Bool = false

    private var candidates: [SequenceRecord] {
        viewModel.interProSheetCandidates
    }

    private var selectedRecords: [SequenceRecord] {
        candidates.filter { selectedIDs.contains($0.id) }
    }

    private var hasNucleicSelected: Bool {
        selectedRecords.contains { $0.type.isNucleic }
    }

    private var canSubmit: Bool {
        viewModel.interProSettings.isEnabled
            && viewModel.interProSettings.isEmailEmptyOrValid
            && !selectedRecords.isEmpty
            && selectedRecords.count <= InterProClient.maxBatchSize
            && !selectedApps.isEmpty
            && !viewModel.isRunningJob
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.t("EBI InterProScan 在线 Domain 分析", "EBI InterProScan Online Domain Analysis"))
                        .font(.title3.bold())
                    Text(viewModel.t(
                        "通过 EMBL-EBI 官方 REST API 识别 Pfam、SMART、CDD、PANTHER、TMHMM、SignalP 等结构域与 GO 注释",
                        "Identifies Pfam, SMART, CDD, PANTHER, TMHMM, SignalP domains and GO terms via EMBL-EBI REST API"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // 显式开启门控与隐私提示卡片（默认关闭）
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $viewModel.interProSettings.isEnabled) {
                    Text(viewModel.t(
                        "启用 EBI InterProScan 在线分析（允许手动提交所选序列至 EMBL-EBI）",
                        "Enable Online EBI InterProScan (Allow Manual Upload to EMBL-EBI)"
                    ))
                    .font(.system(size: 13, weight: .semibold))
                }

                Text(viewModel.t(
                    "隐私说明：该功能默认关闭且绝不自动联网。开启并点击「提交分析」后，所选序列将经 HTTPS 发送至 EMBL-EBI 公共服务器（结果在 EBI 暂存约 7 天）。未发表的保密序列请谨慎上传。",
                    "Privacy Notice: Disabled by default with zero background network calls. Submitting uploads selected sequences over HTTPS to EMBL-EBI (cached ~7 days). Use caution with unpublished confidential sequences."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(
                (viewModel.interProSettings.isEnabled ? Color.accentColor : Color.orange).opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke((viewModel.interProSettings.isEnabled ? Color.accentColor : Color.orange).opacity(0.28), lineWidth: 1)
            )

            // 联系邮箱（可选：留空时自动使用 SeqBench 默认标识邮箱，满足 EBI 协议要求）
            HStack(spacing: 8) {
                Text(viewModel.t("EBI 联系邮箱：", "EBI Email:"))
                    .frame(width: 96, alignment: .leading)
                TextField(
                    "",
                    text: $viewModel.interProSettings.email,
                    prompt: Text(viewModel.t("可选（留空自动使用默认标识邮箱）", "Optional (uses default client email if blank)"))
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .disabled(!viewModel.interProSettings.isEnabled)

                if viewModel.interProSettings.isEmailEmptyOrValid {
                    Label(
                        viewModel.interProSettings.isEmailValid ? viewModel.t("自定义", "Custom") : viewModel.t("默认邮箱", "Default"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)
                } else {
                    Label(viewModel.t("格式有误", "Invalid"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if viewModel.interProSettings.isEnabled {
                // 目标序列选择（遵循 EBI 公平使用上限：单次最多 20 条）
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(viewModel.t(
                            "目标序列（已选 \(selectedRecords.count) / 上限 \(InterProClient.maxBatchSize) 条）",
                            "Target Sequences (\(selectedRecords.count) / max \(InterProClient.maxBatchSize))"
                        ))
                        .font(.headline)
                        Spacer()
                        if candidates.count > 1 {
                            Button(viewModel.t("选前 10 条", "First 10")) {
                                selectedIDs = Set(candidates.prefix(10).map(\.id))
                            }
                            .controlSize(.small)
                            Button(viewModel.t("清空", "Clear")) {
                                selectedIDs.removeAll()
                            }
                            .controlSize(.small)
                        }
                    }

                    if candidates.count > InterProClient.maxBatchSize {
                        Text(viewModel.t(
                            "当前工作区共 \(candidates.count) 条序列。为遵守 EBI 公共服务器限流，单次在线分析最多勾选 \(InterProClient.maxBatchSize) 条；更大批量建议在超算端运行本地 InterProScan。",
                            "Workspace has \(candidates.count) sequences. Online runs are capped at \(InterProClient.maxBatchSize) sequences per EBI fair-use policy; use local/HPC InterProScan for larger batches."
                        ))
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }

                    List {
                        ForEach(candidates.prefix(200)) { seq in
                            let isChecked = selectedIDs.contains(seq.id)
                            Toggle(isOn: Binding(
                                get: { isChecked },
                                set: { checked in
                                    if checked {
                                        if selectedIDs.count < InterProClient.maxBatchSize {
                                            selectedIDs.insert(seq.id)
                                        }
                                    } else {
                                        selectedIDs.remove(seq.id)
                                    }
                                }
                            )) {
                                HStack {
                                    Text(seq.name)
                                        .font(.system(size: 13))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(seq.type.localizedName(viewModel.language)) · \(seq.ungappedLength) \(seq.type.unitLabel)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!isChecked && selectedIDs.count >= InterProClient.maxBatchSize)
                        }
                    }
                    .frame(height: candidates.count == 1 ? 46 : 130)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                // 核酸序列处理策略（仅当包含 DNA/RNA 时显示）
                if hasNucleicSelected {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(viewModel.t("核酸处理策略：", "Nucleic Strategy:"))
                                .font(.system(size: 13, weight: .medium))
                            Picker("", selection: $nucleicStrategy) {
                                ForEach(InterProNucleicStrategy.allCases) { st in
                                    Text(st.localizedName(viewModel.language)).tag(st)
                                }
                            }
                            .labelsHidden()
                        }
                        Text(nucleicStrategy.localizedDetail(viewModel.language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // 数据库选择与注释选项
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(viewModel.t(
                            "成员数据库（已选 \(selectedApps.count) / 24）",
                            "Member Databases (\(selectedApps.count) / 24)"
                        ))
                        .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button(viewModel.t("核心 8 库（快）", "Core 8 (Fast)")) {
                            selectedApps = Set(InterProDatabaseOption.corePresetIDs)
                        }
                        .controlSize(.small)
                        Button(viewModel.t("全部 24 库", "All 24")) {
                            selectedApps = Set(InterProDatabaseOption.allIDs)
                        }
                        .controlSize(.small)
                        Button(showAllDatabases ? viewModel.t("收起列表", "Hide List") : viewModel.t("自定义...", "Customize...")) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showAllDatabases.toggle()
                            }
                        }
                        .controlSize(.small)
                    }

                    if showAllDatabases {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                                ForEach(InterProDatabaseOption.allOptions) { db in
                                    Toggle(db.label, isOn: Binding(
                                        get: { selectedApps.contains(db.id) },
                                        set: { on in
                                            if on { selectedApps.insert(db.id) }
                                            else { selectedApps.remove(db.id) }
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 12))
                                }
                            }
                            .padding(8)
                        }
                        .frame(height: 118)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }

                    HStack(spacing: 16) {
                        Toggle(viewModel.t("包含 GO 注释", "Include GO Terms"), isOn: $includeGOTerms)
                        Toggle(viewModel.t("包含通路注释", "Include Pathways"), isOn: $includePathways)
                    }
                    .font(.system(size: 12.5))
                }
            }

            Divider()

            HStack {
                if !viewModel.interProSettings.isEnabled {
                    Text(viewModel.t("请先勾选上方开关以启用在线分析", "Enable the toggle above to unlock submission"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(viewModel.t("单条序列通常耗时 20–90 秒，可在进度卡片随时取消", "Typically takes 20–90s per sequence; cancellable anytime"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(viewModel.t("取消", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(viewModel.t("提交至 EBI InterProScan", "Submit to EBI InterProScan")) {
                    let orderedApps = InterProDatabaseOption.allIDs.filter { selectedApps.contains($0) }
                    let targetRecords = selectedRecords
                    let ownerID = viewModel.interProSheetOwnerAlignmentID
                    dismiss()
                    viewModel.runInterProScan(
                        records: targetRecords,
                        strategy: nucleicStrategy,
                        applications: orderedApps,
                        includeGOTerms: includeGOTerms,
                        includePathways: includePathways,
                        ownerAlignmentID: ownerID
                    )
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 610)
        .onAppear {
            selectedIDs = viewModel.interProSheetPreselectedIDs
            selectedApps = Set(viewModel.interProSettings.selectedApplications)
            includeGOTerms = viewModel.interProSettings.includeGOTerms
            includePathways = viewModel.interProSettings.includePathways
        }
    }
}
