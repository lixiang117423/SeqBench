import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SeqBenchCore

/// 发起 BLAST 检索弹窗（支持本地选序列做库、本地 BLAST DB / FASTA 文件、NCBI 在线 QBlast 三种模式）
struct RunBlastSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: BlastExecutionMode = .localSequences
    @State private var program: BlastProgram = .blastn
    @State private var blastnTask: BlastNTask = .blastn
    @State private var evalueText: String = "1e-5"
    @State private var maxTargetSeqs: Int = 50
    @State private var threads: Int = 0
    @State private var entrezQuery: String = ""
    @State private var ncbiDatabase: String = "core_nt"

    @State private var selectedQueryIDs: Set<UUID> = []
    @State private var selectedSubjectIDs: Set<UUID> = []
    @State private var selectedLocalDBID: UUID? = nil

    private var queryCandidates: [SequenceRecord] {
        viewModel.blastSheetQueryCandidates
    }

    private var subjectCandidates: [SequenceRecord] {
        viewModel.blastSheetSubjectCandidates
    }

    private var selectedQueries: [SequenceRecord] {
        queryCandidates.filter { selectedQueryIDs.contains($0.id) }
    }

    private var selectedSubjects: [SequenceRecord] {
        subjectCandidates.filter { selectedSubjectIDs.contains($0.id) }
    }

    private var selectedLocalDB: LocalBlastDatabase? {
        guard let id = selectedLocalDBID else { return viewModel.blastSettings.savedLocalDatabases.first }
        return viewModel.blastSettings.savedLocalDatabases.first { $0.id == id }
    }

    private var blastPlusStatus: ToolStatus? {
        viewModel.toolStatuses.first { $0.name == "BLAST+" }
    }

    private var isLocalBlastReady: Bool {
        blastPlusStatus?.isAvailable == true
            || FileManager.default.isExecutableFile(atPath: viewModel.toolPaths.blastExecutablePath(for: program.rawValue))
    }

    private var parsedEValue: Double {
        Double(evalueText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? (mode == .ncbiOnline ? 10.0 : 1e-5)
    }

    private var canSubmit: Bool {
        guard !selectedQueries.isEmpty, !viewModel.isRunningJob else { return false }
        switch mode {
        case .localSequences:
            return isLocalBlastReady && !selectedSubjects.isEmpty
        case .localDatabase:
            return isLocalBlastReady && selectedLocalDB != nil
        case .ncbiOnline:
            return viewModel.blastSettings.isOnlineEnabled && !ncbiDatabase.isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.t("BLAST 序列同源性检索", "BLAST Sequence Similarity Search"))
                        .font(.title3.bold())
                    Text(viewModel.t(
                        "支持本地选序列建库、本地 BLAST 数据库/FASTA 检索及 NCBI 在线 BLAST，结果按 NCBI 网页标准展示",
                        "Run local BLAST (selected sequences or local DB/FASTA) or online NCBI BLAST with NCBI Web-style results"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // 三模式切换条
            Picker("", selection: $mode) {
                ForEach(BlastExecutionMode.allCases) { m in
                    Text(m.localizedName(viewModel.language)).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: mode) { _, newMode in
                if newMode == .ncbiOnline {
                    if program == .blastn { blastnTask = .megablast }
                    if evalueText == "1e-5" { evalueText = "10" }
                } else {
                    if program == .blastn { blastnTask = .blastn }
                    if evalueText == "10" { evalueText = "1e-5" }
                }
            }

            // 程序与核心参数行
            HStack(spacing: 10) {
                Picker(viewModel.t("程序", "Program"), selection: $program) {
                    ForEach(BlastProgram.allCases) { p in
                        Text(p.localizedName(viewModel.language)).tag(p)
                    }
                }
                .frame(maxWidth: 270)
                .onChange(of: program) { _, newProg in
                    let validDBs = NCBIDatabaseOption.options(for: newProg)
                    if !validDBs.contains(where: { $0.id == ncbiDatabase }) {
                        ncbiDatabase = validDBs.first?.id ?? (newProg.databaseIsNucleic ? "core_nt" : "nr")
                    }
                }

                if program == .blastn {
                    Picker(viewModel.t("模式", "Task"), selection: $blastnTask) {
                        ForEach(BlastNTask.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .frame(width: 150)
                }

                HStack(spacing: 4) {
                    Text("E-value:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("1e-5", text: $evalueText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 68)
                }

                HStack(spacing: 4) {
                    Text(viewModel.t("最大命中:", "Max:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $maxTargetSeqs) {
                        Text("20").tag(20)
                        Text("50").tag(50)
                        Text("100").tag(100)
                        Text("250").tag(250)
                    }
                    .labelsHidden()
                    .frame(width: 66)
                }

                if mode != .ncbiOnline {
                    let half = ToolPaths.defaultHalfThreadCount
                    Picker("", selection: $threads) {
                        ForEach(ToolPaths.availableThreadChoices, id: \.self) { c in
                            Text(c == 0 ? viewModel.t("自动(\(half)核)", "Auto(\(half))") : "\(c)T").tag(c)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 82)
                }
            }

            // 本地 BLAST+ 就绪状态提示
            if mode != .ncbiOnline {
                HStack(spacing: 8) {
                    Image(systemName: isLocalBlastReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isLocalBlastReady ? .green : .orange)
                    if isLocalBlastReady {
                        Text(blastPlusStatus?.versionText ?? viewModel.t("本机 BLAST+ 已就绪（完全离线运行）", "Local BLAST+ ready (100% offline)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(viewModel.t(
                            "未检测到本机 BLAST+（blastn/makeblastdb）。请在终端执行 brew install blast 或 conda install -c bioconda blast，并在设置中检测。",
                            "Local BLAST+ not detected. Install via `brew install blast` or conda and configure in Settings."
                        ))
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                    Spacer()
                }
            }

            // 模式专属区域
            switch mode {
            case .localSequences:
                localSequencesSection
            case .localDatabase:
                localDatabaseSection
            case .ncbiOnline:
                ncbiOnlineSection
            }

            Divider()

            HStack {
                if mode == .ncbiOnline && !viewModel.blastSettings.isOnlineEnabled {
                    Text(viewModel.t("请先开启上方 NCBI 在线开关后提交", "Enable the online toggle above to submit"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(viewModel.t(
                        "已选 Query：\(selectedQueries.count) 条",
                        "Selected Queries: \(selectedQueries.count)"
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(viewModel.t("取消", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(submitButtonTitle) {
                    runSelectedBlast()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 720)
        .onAppear {
            selectedQueryIDs = viewModel.blastSheetPreselectedQueryIDs
            // 默认将候选库中除 Query 外的序列勾选（若只有 1 条则勾选自身用于自比对）
            let others = subjectCandidates.filter { !selectedQueryIDs.contains($0.id) }
            if !others.isEmpty {
                selectedSubjectIDs = Set(others.map(\.id))
            } else {
                selectedSubjectIDs = Set(subjectCandidates.map(\.id))
            }
            if let firstQ = selectedQueries.first ?? queryCandidates.first {
                program = BlastProgram.defaultProgram(for: firstQ.type)
                ncbiDatabase = program.databaseIsNucleic ? "core_nt" : "nr"
            }
            if selectedLocalDBID == nil {
                selectedLocalDBID = viewModel.blastSettings.savedLocalDatabases.first?.id
            }
        }
    }

    private var submitButtonTitle: String {
        switch mode {
        case .localSequences:
            return viewModel.t("运行本地序列 BLAST", "Run Local Sequence BLAST")
        case .localDatabase:
            return viewModel.t("运行本地库 BLAST", "Run Local DB BLAST")
        case .ncbiOnline:
            return viewModel.t("提交至 NCBI 在线 BLAST", "Submit to NCBI BLAST")
        }
    }

    // MARK: - 模式 1：本地直接选序列做库

    private var localSequencesSection: some View {
        HStack(alignment: .top, spacing: 12) {
            // 左侧：Query 选择
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(viewModel.t("1. 查询序列 Query (\(selectedQueries.count))", "1. Query (\(selectedQueries.count))"))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if queryCandidates.count > 1 {
                        Button(viewModel.t("全选", "All")) {
                            selectedQueryIDs = Set(queryCandidates.prefix(50).map(\.id))
                        }
                        .controlSize(.mini)
                        Button(viewModel.t("清空", "None")) {
                            selectedQueryIDs.removeAll()
                        }
                        .controlSize(.mini)
                    }
                }
                List {
                    ForEach(queryCandidates.prefix(200)) { seq in
                        Toggle(isOn: Binding(
                            get: { selectedQueryIDs.contains(seq.id) },
                            set: { on in
                                if on { selectedQueryIDs.insert(seq.id) }
                                else { selectedQueryIDs.remove(seq.id) }
                            }
                        )) {
                            HStack {
                                Text(seq.name).font(.system(size: 12.5)).lineLimit(1)
                                Spacer()
                                Text("\(seq.ungappedLength) \(seq.type.unitLabel)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            // 右侧：目标库 Subject 序列选择
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(viewModel.t("2. 目标库序列 Subject (\(selectedSubjects.count))", "2. Target Subjects (\(selectedSubjects.count))"))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button(viewModel.t("除 Query 外", "Others")) {
                        selectedSubjectIDs = Set(subjectCandidates.filter { !selectedQueryIDs.contains($0.id) }.map(\.id))
                    }
                    .controlSize(.mini)
                    Button(viewModel.t("全选", "All")) {
                        selectedSubjectIDs = Set(subjectCandidates.map(\.id))
                    }
                    .controlSize(.mini)
                    Button(viewModel.t("清空", "None")) {
                        selectedSubjectIDs.removeAll()
                    }
                    .controlSize(.mini)
                }
                List {
                    ForEach(subjectCandidates.prefix(300)) { seq in
                        Toggle(isOn: Binding(
                            get: { selectedSubjectIDs.contains(seq.id) },
                            set: { on in
                                if on { selectedSubjectIDs.insert(seq.id) }
                                else { selectedSubjectIDs.remove(seq.id) }
                            }
                        )) {
                            HStack {
                                Text(seq.name).font(.system(size: 12.5)).lineLimit(1)
                                Spacer()
                                Text("\(seq.type.rawValue) · \(seq.ungappedLength)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // MARK: - 模式 2：已有本地 BLAST 数据库或 FASTA 文件

    private var localDatabaseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            queryCompactList(height: 92)

            HStack {
                Text(viewModel.t("目标本地数据库 / FASTA 文件", "Target Local BLAST DB / FASTA File"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    pickLocalDatabaseFile()
                } label: {
                    Label(viewModel.t("选择本地库或 FASTA...", "Add Local DB / FASTA..."), systemImage: "folder.badge.plus")
                }
                .controlSize(.small)
            }

            if viewModel.blastSettings.savedLocalDatabases.isEmpty {
                VStack(spacing: 8) {
                    Text(viewModel.t(
                        "尚未添加本地库。点击右上角按钮选择任意 .nhr/.phr/.ndb/.pdb 索引文件，或直接选择 .fa/.fasta/.fna/.faa 文件（程序会在 ~/tmp/seqbench/blast_dbs/ 自动建库并缓存，不修改原始数据目录）。",
                        "No local databases saved yet. Choose any .nhr/.phr/.ndb/.pdb index or a .fa/.fasta file (auto-indexed safely in ~/tmp/seqbench/blast_dbs/ without touching your data folder)."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            } else {
                List {
                    ForEach(viewModel.blastSettings.savedLocalDatabases) { db in
                        let isSel = (selectedLocalDB?.id == db.id)
                        HStack(spacing: 8) {
                            Image(systemName: isSel ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSel ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(db.name).font(.system(size: 13, weight: .medium))
                                    Text(db.isFastaSource ? "FASTA" : "BLAST DB")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    Text(db.isNucleic ? "nucl" : "prot")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(db.path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                viewModel.removeSavedLocalBlastDatabase(id: db.id)
                                if selectedLocalDBID == db.id {
                                    selectedLocalDBID = viewModel.blastSettings.savedLocalDatabases.first?.id
                                }
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.t("仅从收藏列表移除（不删除磁盘文件）", "Remove from list only (never deletes disk files)"))
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedLocalDBID = db.id
                        }
                    }
                }
                .frame(height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // MARK: - 模式 3：NCBI 在线 BLAST（默认关闭，用户显式开启）

    private var ncbiOnlineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $viewModel.blastSettings.isOnlineEnabled) {
                    Text(viewModel.t(
                        "启用 NCBI 在线 BLAST（允许手动提交所选序列至 blast.ncbi.nlm.nih.gov）",
                        "Enable Online NCBI BLAST (Allow Manual Upload to blast.ncbi.nlm.nih.gov)"
                    ))
                    .font(.system(size: 13, weight: .semibold))
                }
                Text(viewModel.t(
                    "隐私说明：NCBI 在线模式默认关闭且绝不自动联网；提交后结果将在 NCBI 服务器保留约 24 小时。未发表的保密序列请优先使用「本地选序列做库」或「本地库」。",
                    "Privacy Notice: Disabled by default with zero background traffic. Submitted queries are retained ~24h on NCBI servers. Use Local BLAST for confidential unpublished sequences."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(
                (viewModel.blastSettings.isOnlineEnabled ? Color.accentColor : Color.orange).opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke((viewModel.blastSettings.isOnlineEnabled ? Color.accentColor : Color.orange).opacity(0.28), lineWidth: 1)
            )

            if viewModel.blastSettings.isOnlineEnabled {
                queryCompactList(height: 82, maxCap: NCBIBlastClient.maxOnlineQueries)

                HStack(spacing: 10) {
                    Text(viewModel.t("NCBI 数据库：", "NCBI DB:"))
                        .frame(width: 90, alignment: .leading)
                    Picker("", selection: $ncbiDatabase) {
                        ForEach(NCBIDatabaseOption.options(for: program)) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }
                    .labelsHidden()
                }

                HStack(spacing: 10) {
                    Text(viewModel.t("物种过滤：", "Organism:"))
                        .frame(width: 90, alignment: .leading)
                    TextField(
                        "",
                        text: $entrezQuery,
                        prompt: Text(viewModel.t("可选，如 Glycine max[Organism] 或 Phytophthora sojae[Organism]", "Optional Entrez query, e.g. Glycine max[Organism]"))
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 10) {
                    Text(viewModel.t("联系邮箱：", "Email:"))
                        .frame(width: 90, alignment: .leading)
                    TextField("", text: $viewModel.blastSettings.email, prompt: Text("optional: researcher@institution.edu"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private func queryCompactList(height: CGFloat, maxCap: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(maxCap != nil
                     ? viewModel.t("查询序列 Query（已选 \(selectedQueries.count) / 在线上限 \(maxCap!) 条）", "Query Sequences (\(selectedQueries.count) / max \(maxCap!))")
                     : viewModel.t("查询序列 Query（已选 \(selectedQueries.count) 条）", "Query Sequences (\(selectedQueries.count))"))
                .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            List {
                ForEach(queryCandidates.prefix(100)) { seq in
                    let isChecked = selectedQueryIDs.contains(seq.id)
                    Toggle(isOn: Binding(
                        get: { isChecked },
                        set: { on in
                            if on {
                                if let cap = maxCap, selectedQueryIDs.count >= cap { return }
                                selectedQueryIDs.insert(seq.id)
                            } else {
                                selectedQueryIDs.remove(seq.id)
                            }
                        }
                    )) {
                        HStack {
                            Text(seq.name).font(.system(size: 12.5)).lineLimit(1)
                            Spacer()
                            Text("\(seq.type.rawValue) · \(seq.ungappedLength) \(seq.type.unitLabel)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!isChecked && (maxCap != nil && selectedQueryIDs.count >= maxCap!))
                }
            }
            .frame(height: queryCandidates.count == 1 ? 42 : height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func pickLocalDatabaseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = viewModel.t(
            "选择本地 BLAST 数据库索引文件（.nhr/.phr/.ndb/.pdb 等）或 FASTA 序列文件（.fa/.fasta/.fna/.faa）",
            "Choose a local BLAST DB index (.nhr/.phr/.ndb/.pdb) or a FASTA file (.fa/.fasta/.fna/.faa)"
        )
        if panel.runModal() == .OK, let url = panel.url {
            let added = viewModel.addSavedLocalBlastDatabase(from: url, fallbackIsNucleic: program.databaseIsNucleic)
            selectedLocalDBID = added.id
        }
    }

    private func runSelectedBlast() {
        let params = BlastSearchParameters(
            program: program,
            blastnTask: blastnTask,
            evalue: parsedEValue,
            maxTargetSeqs: maxTargetSeqs,
            entrezQuery: entrezQuery,
            threads: threads
        )
        let queries = selectedQueries
        let ownerID = viewModel.blastSheetOwnerAlignmentID
        dismiss()

        switch mode {
        case .localSequences:
            viewModel.runLocalBlastAgainstSequences(
                queries: queries,
                subjects: selectedSubjects,
                params: params,
                ownerAlignmentID: ownerID
            )
        case .localDatabase:
            if let db = selectedLocalDB {
                viewModel.runLocalBlastAgainstDatabase(
                    queries: queries,
                    database: db,
                    params: params,
                    ownerAlignmentID: ownerID
                )
            }
        case .ncbiOnline:
            viewModel.runNCBIOnlineBlast(
                queries: queries,
                database: ncbiDatabase,
                params: params,
                ownerAlignmentID: ownerID
            )
        }
    }
}
