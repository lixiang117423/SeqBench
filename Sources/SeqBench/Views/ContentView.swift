import SwiftUI
import UniformTypeIdentifiers
import SeqBenchCore

/// 应用主窗口三栏容器（原生 Liquid Glass 侧栏 + 悬浮玻璃工作区 + 精致欢迎页）
struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var isDropTargeted = false
    @State private var showDemoPopover = false
    @Environment(\.colorScheme) private var colorScheme

    private var leftInspectorVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { viewModel.showInspector ? .all : .detailOnly },
            set: { newValue in
                let visible = (newValue != .detailOnly)
                if viewModel.showInspector != visible {
                    viewModel.showInspector = visible
                }
            }
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: leftInspectorVisibility) {
            InspectorSidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(min: 245, ideal: 275, max: 350)
        } detail: {
            ZStack {
                detailContent

                if viewModel.isLoadingFiles && !viewModel.isRunningJob {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text(viewModel.loadingStatusText.isEmpty ? viewModel.t("正在加载...", "Loading...") : viewModel.loadingStatusText)
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .seqGlassCapsule()
                    .transition(.opacity)
                }

                if viewModel.isRunningJob {
                    jobOverlay
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }

                if let toast = viewModel.toastMessage {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                            Text(toast)
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .seqGlassCapsule()
                        .padding(.bottom, 20)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.16), value: viewModel.isLoadingFiles)
            .animation(.easeOut(duration: 0.18), value: viewModel.isRunningJob)
            .animation(.easeOut(duration: 0.18), value: viewModel.toastMessage)
            .inspector(isPresented: $viewModel.showFileSidebar) {
                SidebarView(viewModel: viewModel)
                    .inspectorColumnWidth(min: 225, ideal: 260, max: 360)
            }
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button {
                        viewModel.openFilesPanel()
                    } label: {
                        Label(viewModel.t("打开", "Open"), systemImage: "folder")
                    }
                    .help(viewModel.t("打开 FASTA、GenBank、SnapGene、Newick 或 .seqbench 工作区 (⌘O)", "Open FASTA, GenBank, SnapGene, Newick, or .seqbench Workspace (⌘O)"))

                    Button {
                        viewModel.saveWorkspace()
                    } label: {
                        Label(
                            viewModel.t("保存", "Save"),
                            systemImage: viewModel.hasUnsavedChanges ? "tray.and.arrow.down.fill" : "square.and.arrow.down"
                        )
                    }
                    .disabled(!viewModel.hasWorkspaceContent)
                    .help(viewModel.currentWorkspaceURL != nil
                          ? viewModel.t("保存工作区「\(viewModel.currentWorkspaceName)」(⌘S)", "Save Workspace '\(viewModel.currentWorkspaceName)' (⌘S)")
                          : viewModel.t("将当前工作区保存为 .seqbench 项目文件 (⌘S)（应用同时自动保存上次会话）", "Save workspace as .seqbench project (⌘S) (last session is also auto-saved)"))

                    Button {
                        viewModel.showPasteSheet = true
                    } label: {
                        Label(viewModel.t("粘贴", "Paste"), systemImage: "doc.on.clipboard")
                    }
                    .help(viewModel.t("粘贴 FASTA 或原始序列 (⌘⇧V)", "Paste FASTA or raw sequences (⌘⇧V)"))

                    Button {
                        viewModel.openAlignmentDialog()
                    } label: {
                        Label(viewModel.t("比对", "Align"), systemImage: "text.alignleft")
                    }
                    .disabled(viewModel.sequences.count < 2 || viewModel.isRunningJob)
                    .help(viewModel.t("运行多序列比对 (⌘⇧A)", "Run Multiple Sequence Alignment (⌘⇧A)"))

                    Button {
                        viewModel.openTreeDialog()
                    } label: {
                        Label(viewModel.t("建树", "Tree"), systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    .disabled(viewModel.alignments.isEmpty || viewModel.isRunningJob)
                    .help(viewModel.t("构建系统发育树 (⌘⇧T)", "Build Phylogenetic Tree (⌘⇧T)"))

                    Button {
                        viewModel.openBlastDialog()
                    } label: {
                        Label("BLAST", systemImage: "bolt.horizontal.circle")
                    }
                    .disabled(viewModel.sequences.isEmpty || viewModel.isRunningJob)
                    .help(viewModel.t("运行本地或 NCBI 在线 BLAST 搜索", "Run Local or Online NCBI BLAST Search"))

                    Button {
                        viewModel.showMethodsSheet = true
                    } label: {
                        Label(viewModel.t("方法", "Methods"), systemImage: "doc.plaintext")
                    }
                    .disabled(!viewModel.hasWorkspaceContent)
                    .help(viewModel.t("一键导出可投稿 Methods 段落、溯源表与 BibTeX", "Export Methods Paragraph, Provenance Table & BibTeX"))

                    Button {
                        viewModel.showDataHealthSheet = true
                    } label: {
                        Label(viewModel.t("体检", "Health"), systemImage: "checkmark.shield")
                    }
                    .help(viewModel.t("前置数据体检与 FASTA/GFF3 一键自愈网关", "Pre-Import Data Health & FASTA/GFF3 Self-Healing Gateway"))

                    Menu {
                        ForEach(AppLanguage.allCases) { lang in
                            Button {
                                viewModel.language = lang
                            } label: {
                                if viewModel.language == lang {
                                    Text("✓ \(lang.displayName)")
                                } else {
                                    Text(lang.displayName)
                                }
                            }
                        }
                    } label: {
                        Label(viewModel.language.shortCode, systemImage: "globe")
                    }
                    .help(viewModel.t("切换界面语言 (简体中文 / English)", "Switch Interface Language (简体中文 / English)"))
                }

                #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.flexible)
                } else {
                    ToolbarItem(placement: .automatic) { Spacer() }
                }
                #else
                ToolbarItem(placement: .automatic) { Spacer() }
                #endif

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            viewModel.showFileSidebar.toggle()
                        }
                    } label: {
                        Label(viewModel.t("文件栏", "Files"), systemImage: "sidebar.right")
                    }
                    .help(viewModel.t("显示 / 隐藏右侧文件栏 (⌘⌥S)", "Toggle Right File Sidebar (⌘⌥S)"))
                }
            }
        }
        .seqTransparentWindowToolbar()
        .sheet(isPresented: $viewModel.showPasteSheet) {
            PasteFastaSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAlignSheet) {
            RunAlignmentSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showTreeSheet) {
            RunTreeSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showInterProSheet) {
            RunInterProSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showBlastSheet) {
            RunBlastSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showHMMERSheet) {
            RunHMMERSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showMethodsSheet) {
            MethodsProvenanceSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showDataHealthSheet) {
            DataHealthSheet(viewModel: viewModel)
        }
        .alert("SeqBench", isPresented: $viewModel.showAlert) {
            Button(viewModel.t("确定", "OK"), role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "")
        }
        .alert(viewModel.t("新建空白工作区？", "Start New Empty Workspace?"), isPresented: $viewModel.showClearWorkspaceConfirm) {
            Button(viewModel.t("先保存再新建", "Save First")) {
                viewModel.saveWorkspace()
            }
            Button(viewModel.t("清空工作区", "Clear Workspace"), role: .destructive) {
                viewModel.confirmNewEmptyWorkspace()
            }
            Button(viewModel.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(viewModel.t(
                "这将清空当前窗口中的序列、比对与进化树并重置自动恢复会话。您磁盘上的原始序列文件不会被删除。",
                "This clears sequences, alignments, and trees from the current session. Original files on disk are never deleted."
            ))
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedFiles(providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch viewModel.selection {
        case .welcome:
            welcomeView
        case .sequence(let id):
            if let rec = viewModel.sequence(for: id) {
                SequenceWorkspaceView(viewModel: viewModel, record: rec)
            } else {
                welcomeView
            }
        case .alignment(let id):
            if let aln = viewModel.alignment(for: id) {
                AlignmentWorkspaceView(viewModel: viewModel, alignment: aln)
            } else {
                welcomeView
            }
        case .tree(let id):
            if let tree = viewModel.tree(for: id) {
                TreeWorkspaceView(viewModel: viewModel, tree: tree)
            } else {
                welcomeView
            }
        }
    }

    private var welcomeView: some View {
        ZStack {
            // 柔和氛围渐变底色，使侧栏和悬浮 Liquid Glass 胶囊自然折射层次感
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.07, green: 0.09, blue: 0.13), Color(red: 0.09, green: 0.13, blue: 0.16)]
                    : [Color(red: 0.95, green: 0.97, blue: 0.99), Color(red: 0.94, green: 0.98, blue: 0.97)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 14) {
                    SeqBenchLogoView(size: 86)

                    Text("SeqBench")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(viewModel.t(
                        "原生 macOS 序列查看、多序列比对、翻译与系统发育建树工作台",
                        "Native macOS Sequence Viewer, Alignment & Phylogeny Workbench"
                    ))
                    .font(.system(size: 15.5))
                    .foregroundStyle(.secondary)
                }

                // 3 张等宽等高 Apple 风格不透明内容层快捷入口卡片
                HStack(spacing: 16) {
                    WelcomeActionCard(
                        icon: "folder.badge.plus",
                        tint: Color.accentColor,
                        title: viewModel.t("打开序列文件", "Open Files"),
                        subtitle: viewModel.t("FASTA · GenBank · SnapGene · Newick", "FASTA · GenBank · SnapGene · Newick")
                    ) {
                        viewModel.openFilesPanel()
                    }

                    WelcomeActionCard(
                        icon: "doc.on.clipboard",
                        tint: Color.teal,
                        title: viewModel.t("粘贴序列文本", "Paste Sequences"),
                        subtitle: viewModel.t("直接粘贴多条 FASTA 立即查看", "Paste FASTA directly into Editor")
                    ) {
                        viewModel.showPasteSheet = true
                    }

                    WelcomeActionCard(
                        icon: "sparkles",
                        tint: Color.purple,
                        title: viewModel.t("载入示例数据", "Demo Dataset"),
                        subtitle: viewModel.t("一键体验比对、翻译与建树", "Try alignment, translation & tree")
                    ) {
                        showDemoPopover = true
                    }
                    .popover(isPresented: $showDemoPopover, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(viewModel.t("选择内置合成示例", "Choose Synthetic Demo"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Button {
                                showDemoPopover = false
                                viewModel.loadDemoDataset(protein: false)
                            } label: {
                                Label(viewModel.t("合成 DNA 示例（8 条序列）", "Synthetic DNA Demo (8 seqs)"), systemImage: "waveform.path")
                                    .font(.system(size: 13.5))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                            Button {
                                showDemoPopover = false
                                viewModel.loadDemoDataset(protein: true)
                            } label: {
                                Label(viewModel.t("合成蛋白示例（6 条序列）", "Synthetic Protein Demo (6 seqs)"), systemImage: "atom")
                                    .font(.system(size: 13.5))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(14)
                        .frame(width: 260)
                    }
                }
                .frame(maxWidth: 720)

                if !viewModel.recentWorkspaces.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(viewModel.t("最近保存的工作区", "Recent Workspaces"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(viewModel.recentWorkspaces.prefix(4)) { entry in
                                Button {
                                    viewModel.loadWorkspace(from: URL(fileURLWithPath: entry.path))
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 5) {
                                            Image(systemName: "doc.zipper")
                                                .foregroundStyle(Color.accentColor)
                                            Text(entry.name)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Text(viewModel.t(
                                            "\(entry.alignmentCount) 比对 · \(entry.sequenceCount) 序列 · \(entry.treeCount) 树",
                                            "\(entry.alignmentCount) aln · \(entry.sequenceCount) seqs · \(entry.treeCount) trees"
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .frame(minWidth: 150, alignment: .leading)
                                    .seqContentCard(cornerRadius: 10)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                }

                Text(viewModel.t(
                    "也可将 .fasta、.fa、.fna、.gb、.gbk、.dna、.nwk 或 .seqbench 工作区直接拖入窗口打开",
                    "Or drop .fasta, .fa, .fna, .gb, .gbk, .dna, .nwk, or .seqbench workspace anywhere in this window"
                ))
                .font(.system(size: 13.5))
                .foregroundStyle(.secondary)

                Spacer()

                // 底部悬浮 Liquid Glass 引擎就绪状态胶囊
                SeqGlassContainer(spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.toolStatuses) { st in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(st.isAvailable ? Color.green : Color.secondary.opacity(0.45))
                                    .frame(width: 8, height: 8)
                                Text(st.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(st.isAvailable ? .primary : .secondary)
                            }
                            .help(st.isBundled
                                ? "\(viewModel.t("[内置引擎]", "[Bundled]")) \(st.versionText)"
                                : st.versionText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .seqGlassCapsule()
                }
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 36)
        }
    }

    private var jobOverlay: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(viewModel.jobTitle)
                    .font(.headline)
                Spacer()
                Button(viewModel.t("取消", "Cancel")) {
                    viewModel.cancelCurrentJob()
                }
                .controlSize(.small)
                .seqSubtleGlassButton()
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(viewModel.jobLogLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 110)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(18)
        .frame(width: 490)
        .seqGlassBar(cornerRadius: 18)
    }

    private func handleDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        var found = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                found = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else {
                        url = item as? URL
                    }
                    if let url = url {
                        Task { @MainActor in
                            viewModel.importFiles([url])
                        }
                    }
                }
            }
        }
        return found
    }
}

private struct WelcomeActionCard: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            WelcomeActionCardLabel(icon: icon, tint: tint, title: title, subtitle: subtitle)
                .scaleEffect(isHovered ? 1.02 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct WelcomeActionCardLabel: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .padding(16)
        .seqContentCard(cornerRadius: 16)
    }
}
