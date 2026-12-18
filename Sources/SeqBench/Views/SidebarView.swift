import SwiftUI
import SeqBenchCore

/// 右侧项目导航栏（多序列比对/编辑器、单条序列、系统发育树）
struct SidebarView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var sequenceDisplayLimit: Int = 200
    @State private var sequenceFilter: String = ""

    private var filteredSequences: [SequenceRecord] {
        let q = sequenceFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return viewModel.sequences }
        return viewModel.sequences.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(viewModel.t("文件与工作区", "Files & Workspaces"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.leading, 14)
            .padding(.trailing, 48)
            .frame(height: 48)

            Divider()
                .opacity(0.45)

            HStack(spacing: 6) {
                Image(systemName: viewModel.currentWorkspaceURL != nil ? "doc.zipper" : "clock.arrow.circlepath")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(viewModel.currentWorkspaceName.isEmpty
                         ? viewModel.t("自动会话", "Auto Session")
                         : viewModel.currentWorkspaceName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let savedAt = viewModel.lastSavedAt, viewModel.hasWorkspaceContent {
                        Text(viewModel.currentWorkspaceURL != nil
                             ? viewModel.t("已保存 · \(savedAt.formatted(date: .omitted, time: .shortened))", "Saved · \(savedAt.formatted(date: .omitted, time: .shortened))")
                             : viewModel.t("已自动保存 · \(savedAt.formatted(date: .omitted, time: .shortened))", "Auto-saved · \(savedAt.formatted(date: .omitted, time: .shortened))"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 4)
                Menu {
                    Button(viewModel.t("保存工作区 (⌘S)", "Save Workspace (⌘S)")) {
                        viewModel.saveWorkspace()
                    }
                    .disabled(!viewModel.hasWorkspaceContent)
                    Button(viewModel.t("另存为 .seqbench...", "Save Workspace As...")) {
                        viewModel.saveWorkspaceAs()
                    }
                    .disabled(!viewModel.hasWorkspaceContent)
                    Button(viewModel.t("打开工作区...", "Open Workspace...")) {
                        viewModel.openWorkspacePanel()
                    }
                    Divider()
                    Button(viewModel.t("新建空白工作区 (⌘N)", "New Empty Workspace (⌘N)")) {
                        viewModel.requestNewEmptyWorkspace()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(viewModel.t("工作区保存、打开与新建", "Save, Open, or New Workspace"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()
                .opacity(0.45)

            List(selection: $viewModel.selection) {
            Section {
                ForEach(viewModel.alignments) { aln in
                    HStack(spacing: 8) {
                        Image(systemName: aln.isUnaligned ? "square.grid.3x3" : "text.alignleft")
                            .foregroundStyle(aln.isUnaligned ? Color.orange : Color.teal)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(aln.name)
                                .font(.system(size: 13.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(aln.sequences.count == 1
                                ? viewModel.t(
                                    "1 条 · \(aln.alignmentLength) \(aln.sequenceType.unitLabel)",
                                    "1 seq · \(aln.alignmentLength) \(aln.sequenceType.unitLabel)"
                                )
                                : viewModel.t(
                                    "\(aln.sequences.count) 条 · \(aln.alignmentLength) 列 · \(aln.isUnaligned ? "未比对" : "已比对")",
                                    "\(aln.sequences.count) seqs · \(aln.alignmentLength) cols · \(aln.isUnaligned ? "Unaligned" : "Aligned")"
                                )
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        }
                    }
                    .tag(SidebarSelection.alignment(aln.id))
                    .contextMenu {
                        Button(viewModel.t("原地比对（MAFFT 自动）", "Align In-Place (MAFFT Auto)")) {
                            viewModel.alignInPlace(alignmentID: aln.id, engine: .mafftAuto)
                        }
                        Button(viewModel.t("原地比对（MUSCLE 5）", "Align In-Place (MUSCLE 5)")) {
                            viewModel.alignInPlace(alignmentID: aln.id, engine: .muscle5)
                        }
                        Divider()
                        Button(viewModel.t("构建系统发育树...", "Build Phylogenetic Tree...")) {
                            viewModel.openTreeDialog(sourceAlignmentID: aln.id)
                        }
                        Button(viewModel.t("导出 FASTA...", "Export FASTA...")) {
                            let fasta = AlignmentExporter.toFASTA(aln)
                            viewModel.saveText(fasta, defaultName: "\(aln.name).fasta", allowedExtensions: ["fasta", "fa"])
                        }
                        Button(viewModel.t("导出 Clustal (.aln)...", "Export Clustal (.aln)...")) {
                            let clustal = AlignmentExporter.toClustal(aln)
                            viewModel.saveText(clustal, defaultName: "\(aln.name).aln", allowedExtensions: ["aln"])
                        }
                        if aln.sequenceType == .protein {
                            Button(viewModel.t("导出蛋白理化性质表 (ProtParam .tsv)...", "Export Protein Properties (ProtParam .tsv)...")) {
                                viewModel.exportBatchProtParamTSV(records: aln.sequences, baseName: aln.name)
                            }
                        }
                        Divider()
                        Button(viewModel.t("移出工作区", "Remove Workspace"), role: .destructive) {
                            viewModel.removeAlignment(id: aln.id)
                        }
                    }
                }
            } header: {
                Text(viewModel.t("多序列比对 / 编辑器 (\(viewModel.alignments.count))", "Alignments / Editors (\(viewModel.alignments.count))"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Section {
                if viewModel.sequences.count > 200 {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        TextField(
                            viewModel.t("筛选序列名...", "Filter sequences..."),
                            text: $sequenceFilter
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        if !sequenceFilter.isEmpty {
                            Button {
                                sequenceFilter = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 3)
                }

                let displayedSeqs = filteredSequences
                ForEach(displayedSeqs.prefix(sequenceDisplayLimit)) { seq in
                    HStack(spacing: 8) {
                        Image(systemName: seq.type.isNucleic ? "waveform.path" : "atom")
                            .foregroundStyle(seq.type.isNucleic ? Color.accentColor : Color.orange)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(seq.name)
                                .font(.system(size: 13.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("\(seq.type.localizedName(viewModel.language)) · \(seq.ungappedLength) \(seq.type.unitLabel)")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(SidebarSelection.sequence(seq.id))
                    .contextMenu {
                        Button(viewModel.t("复制 FASTA", "Copy FASTA")) {
                            viewModel.copyToPasteboard(FastaParser.format([seq]))
                        }
                        if seq.type.isNucleic {
                            Button(viewModel.t("生成反向互补序列", "Create Reverse Complement")) {
                                viewModel.createReverseComplement(of: seq.id)
                            }
                            Button(viewModel.t("按 +1 框翻译为蛋白序列", "Translate Frame +1 to Protein")) {
                                viewModel.createTranslatedProtein(of: seq.id, frame: 1)
                            }
                        }
                        Divider()
                        Button(viewModel.t("对全部序列运行比对...", "Align All Sequences...")) {
                            viewModel.openAlignmentDialog()
                        }
                        Divider()
                        Button(viewModel.t("移出工作区", "Remove from Workspace"), role: .destructive) {
                            viewModel.removeSequence(id: seq.id)
                        }
                    }
                }

                if displayedSeqs.count > sequenceDisplayLimit {
                    let remaining = displayedSeqs.count - sequenceDisplayLimit
                    HStack(spacing: 8) {
                        Button(viewModel.t("显示更多 (+200，余 \(remaining) 条)", "Show More (+200, \(remaining) left)")) {
                            sequenceDisplayLimit += 200
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(viewModel.t("单条序列 (\(viewModel.sequences.count))", "Sequences (\(viewModel.sequences.count))"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(viewModel.trees) { tree in
                    HStack(spacing: 8) {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                            .foregroundStyle(Color.purple)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tree.name)
                                .font(.system(size: 13.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(viewModel.t(
                                "\(tree.method.localizedName(viewModel.language)) · \(tree.root.leafCount) 分类单元",
                                "\(tree.method.localizedName(viewModel.language)) · \(tree.root.leafCount) taxa"
                            ))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        }
                    }
                    .tag(SidebarSelection.tree(tree.id))
                    .contextMenu {
                        Button(viewModel.t("复制 Newick 字符串", "Copy Newick")) {
                            viewModel.copyToPasteboard(tree.newick)
                        }
                        Button(viewModel.t("导出 Newick (.nwk)...", "Export Newick (.nwk)...")) {
                            viewModel.saveText(tree.newick, defaultName: "\(tree.name).nwk", allowedExtensions: ["nwk", "newick"])
                        }
                        Divider()
                        Button(viewModel.t("移出进化树", "Remove Tree"), role: .destructive) {
                            viewModel.removeTree(id: tree.id)
                        }
                    }
                }
            } header: {
                Text(viewModel.t("系统发育树 (\(viewModel.trees.count))", "Phylogenetic Trees (\(viewModel.trees.count))"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    viewModel.openFilesPanel()
                } label: {
                    Label(viewModel.t("导入文件", "Import"), systemImage: "folder.badge.plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)
                .seqSubtleGlassButton()

                Button {
                    viewModel.showPasteSheet = true
                } label: {
                    Label(viewModel.t("粘贴序列", "Paste"), systemImage: "doc.on.clipboard")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)
                .seqSubtleGlassButton()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        }
        .ignoresSafeArea(.container, edges: .top)
    }
}
