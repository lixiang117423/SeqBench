import SwiftUI
import SeqBenchCore

/// 右侧项目导航栏（多序列比对/编辑器、单条序列、系统发育树）
struct SidebarView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(viewModel.t("文件与工作区", "Files & Workspaces"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        viewModel.showFileSidebar = false
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help(viewModel.t("折叠右侧文件栏 (⌘⌥S)", "Collapse Right File Sidebar (⌘⌥S)"))
            }
            .padding(.horizontal, 14)
            .frame(height: 48)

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
                            Text(viewModel.t(
                                "\(aln.sequences.count) 条 · \(aln.alignmentLength) 列 · \(aln.isUnaligned ? "未比对" : "已比对")",
                                "\(aln.sequences.count) seqs · \(aln.alignmentLength) cols · \(aln.isUnaligned ? "Unaligned" : "Aligned")"
                            ))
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
                ForEach(viewModel.sequences) { seq in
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
