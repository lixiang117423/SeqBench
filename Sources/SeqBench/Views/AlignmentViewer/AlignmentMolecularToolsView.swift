import SwiftUI
import SeqBenchCore

/// 多序列比对工作区内嵌「理化性质」标签页（支持批量汇总表 + 单序列详细曲线，且自动跟随 DNA ↔ 蛋白原地翻译切换）
struct AlignmentPropertiesTabView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult
    let activeAlignment: AlignmentResult
    @Binding var selectedRowIndex: Int
    var onJumpToRowRange: ((Int, ClosedRange<Int>) -> Void)?
    var onOpenSingleSequence: ((Int) -> Void)?

    private var safeRowIndex: Int {
        guard !activeAlignment.sequences.isEmpty else { return 0 }
        return min(max(0, selectedRowIndex), activeAlignment.sequences.count - 1)
    }

    private var isTranslatedPreview: Bool {
        if case .proteinFrame = viewModel.alignmentDisplayMode, alignment.sequenceType.isNucleic {
            return true
        }
        return false
    }

    @ViewBuilder
    var body: some View {
        let records = activeAlignment.sequences
        if records.isEmpty {
            ContentUnavailableView(
                viewModel.t("当前工作区无序列", "No Sequences"),
                systemImage: "tray"
            )
        } else {
            let currentRecord = records[safeRowIndex]
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 顶部多序列理化批量汇总卡片
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(activeAlignment.sequenceType.isNucleic
                                             ? viewModel.t("多序列核酸理化汇总 (\(records.count) 条)", "Multi-Sequence Nucleic Summary (\(records.count))")
                                             : viewModel.t("多序列蛋白理化汇总 · ProtParam (\(records.count) 条)", "Multi-Sequence ProtParam Summary (\(records.count))"))
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .lineLimit(1)

                                        if isTranslatedPreview {
                                            Text(viewModel.alignmentDisplayMode.shortBadge(viewModel.language))
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Color.orange.opacity(0.16), in: Capsule())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    Text(viewModel.t(
                                        "点击任意行即可在下方查看该序列的完整理化卡片与滑窗曲线（切换编辑器「DNA / 蛋白 +1/+2/+3」可实时联动）。",
                                        "Click any row to inspect its detailed cards & sliding-window plot below."
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 8)

                                if !activeAlignment.sequenceType.isNucleic {
                                    Button {
                                        viewModel.exportBatchProtParamTSV(records: records, baseName: alignment.name)
                                    } label: {
                                        Label(viewModel.t("导出全表 ProtParam TSV", "Export All ProtParam TSV"), systemImage: "tablecells")
                                    }
                                    .seqProminentGlassButton()
                                    .controlSize(.regular)
                                    .fixedSize(horizontal: true, vertical: false)
                                } else {
                                    Button {
                                        exportNucleicBatchTSV(records: records)
                                    } label: {
                                        Label(viewModel.t("导出全表核酸 TSV", "Export All Nucleic TSV"), systemImage: "tablecells")
                                    }
                                    .controlSize(.regular)
                                    .fixedSize(horizontal: true, vertical: false)
                                }

                                Button {
                                    onOpenSingleSequence?(safeRowIndex)
                                } label: {
                                    Label(viewModel.t("在单序列视图打开", "Open Single View"), systemImage: "arrow.up.right.square")
                                }
                                .controlSize(.regular)
                                .fixedSize(horizontal: true, vertical: false)
                            }

                            if !activeAlignment.sequenceType.isNucleic {
                                proteinBatchTable(records: records)
                            } else {
                                nucleicBatchTable(records: records)
                            }
                        }
                        .padding(14)
                        .seqContentCard(cornerRadius: 14)

                        // 下方：当前选中序列的完整理化详情 + 亲疏水 / GC+CpG 滑窗图（不再嵌套 ScrollView）
                        SequencePropertiesView(
                            viewModel: viewModel,
                            record: currentRecord,
                            isEmbeddedInParentScroll: true,
                            onJumpToRange: { range in
                                onJumpToRowRange?(safeRowIndex, range)
                            }
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .clipped()
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func proteinBatchTable(records: [SequenceRecord]) -> some View {
        let previewRecords = Array(records.prefix(200))
        let rows = ProteinPropertiesEngine.analyzeBatch(previewRecords)
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text("#").frame(width: 28, alignment: .leading)
                Text(viewModel.t("序列名称", "Sequence")).frame(maxWidth: .infinity, alignment: .leading)
                Text("aa").frame(width: 48, alignment: .trailing)
                Text("MW (kDa)").frame(width: 68, alignment: .trailing)
                Text("pI").frame(width: 48, alignment: .trailing)
                Text("II").frame(width: 52, alignment: .trailing)
                Text(viewModel.t("稳定性", "Stability")).frame(width: 64, alignment: .center)
                Text("AI").frame(width: 52, alignment: .trailing)
                Text("GRAVY").frame(width: 58, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, p in
                        let isSelected = (idx == safeRowIndex)
                        Button {
                            selectedRowIndex = idx
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(idx + 1)").frame(width: 28, alignment: .leading)
                                Text(p.sequenceName)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(p.length)").frame(width: 48, alignment: .trailing)
                                Text(String(format: "%.2f", p.molecularWeightKDa)).frame(width: 68, alignment: .trailing)
                                Text(String(format: "%.2f", p.theoreticalPI)).frame(width: 48, alignment: .trailing)
                                Text(String(format: "%.1f", p.instabilityIndex)).frame(width: 52, alignment: .trailing)
                                Text(p.isStable ? viewModel.t("稳定", "Stable") : viewModel.t("不稳定", "Unstable"))
                                    .foregroundStyle(p.isStable ? .green : .orange)
                                    .frame(width: 64, alignment: .center)
                                Text(String(format: "%.1f", p.aliphaticIndex)).frame(width: 52, alignment: .trailing)
                                Text(String(format: "%.3f", p.gravy)).frame(width: 58, alignment: .trailing)
                            }
                            .font(.system(size: 12).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: min(210, CGFloat(max(1, rows.count)) * 28 + 8))

            if records.count > 200 {
                Text(viewModel.t(
                    "界面预览前 200 条；点击「导出全表 ProtParam TSV」可导出全部 \(records.count) 条。",
                    "Showing first 200 rows; Export TSV includes all \(records.count) sequences."
                ))
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func nucleicBatchTable(records: [SequenceRecord]) -> some View {
        let previewRecords = Array(records.prefix(200))
        let rows = previewRecords.map { NucleicPropertiesEngine.analyze($0) }
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text("#").frame(width: 28, alignment: .leading)
                Text(viewModel.t("序列名称", "Sequence")).frame(maxWidth: .infinity, alignment: .leading)
                Text("bp").frame(width: 64, alignment: .trailing)
                Text("GC%").frame(width: 58, alignment: .trailing)
                Text("AT%").frame(width: 58, alignment: .trailing)
                Text("dsDNA (kDa)").frame(width: 84, alignment: .trailing)
                Text(viewModel.t("拓扑", "Topology")).frame(width: 68, alignment: .center)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, n in
                        let isSelected = (idx == safeRowIndex)
                        Button {
                            selectedRowIndex = idx
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(idx + 1)").frame(width: 28, alignment: .leading)
                                Text(n.sequenceName)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(n.length)").frame(width: 64, alignment: .trailing)
                                Text(String(format: "%.2f%%", n.gcPercent)).frame(width: 58, alignment: .trailing)
                                Text(String(format: "%.2f%%", n.atPercent)).frame(width: 58, alignment: .trailing)
                                Text(String(format: "%.1f", n.dsMWKDa)).frame(width: 84, alignment: .trailing)
                                Text(n.detectedCircular ? viewModel.t("环状", "Circular") : viewModel.t("线性", "Linear"))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 68, alignment: .center)
                            }
                            .font(.system(size: 12).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: min(210, CGFloat(max(1, rows.count)) * 28 + 8))
        }
    }

    private func exportNucleicBatchTSV(records: [SequenceRecord]) {
        var lines = ["Sequence_ID\tLength_bp\tGC_Percent\tAT_Percent\tA\tT_or_U\tG\tC\tOther\tssMW_kDa\tdsMW_kDa"]
        for rec in records {
            let n = NucleicPropertiesEngine.analyze(rec)
            lines.append([
                n.sequenceName.replacingOccurrences(of: "\t", with: " "),
                "\(n.length)",
                String(format: "%.2f", n.gcPercent),
                String(format: "%.2f", n.atPercent),
                "\(n.countA)",
                "\(n.isRNA ? n.countU : n.countT)",
                "\(n.countG)",
                "\(n.countC)",
                "\(n.countOther)",
                String(format: "%.2f", n.ssMWKDa),
                String(format: "%.2f", n.dsMWKDa)
            ].joined(separator: "\t"))
        }
        viewModel.saveText(lines.joined(separator: "\n") + "\n", defaultName: "\(alignment.name)_nucleic_properties.tsv", allowedExtensions: ["tsv"])
    }
}

/// 多序列核酸工作区内嵌「酶切与引物」标签页（支持切换任意序列进行 NEB 限制性酶切/虚拟胶图与 PCR/qPCR 引物设计）
struct AlignmentCloningTabView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult
    @Binding var selectedRowIndex: Int
    var onJumpToRowRange: ((Int, ClosedRange<Int>) -> Void)?
    var onOpenSingleSequence: ((Int) -> Void)?

    @State private var subTool: Int = 0 // 0 = Digest, 1 = Primers

    private var safeRowIndex: Int {
        guard !alignment.sequences.isEmpty else { return 0 }
        return min(max(0, selectedRowIndex), alignment.sequences.count - 1)
    }

    @ViewBuilder
    var body: some View {
        let records = alignment.sequences
        if records.isEmpty {
            ContentUnavailableView(
                viewModel.t("当前工作区无核酸序列", "No Nucleic Sequences"),
                systemImage: "tray"
            )
        } else {
            let targetRecord = records[safeRowIndex]
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Picker("", selection: $subTool) {
                        Text(viewModel.t("限制性酶切与虚拟电泳胶", "Restriction Digest & Virtual Gel")).tag(0)
                        Text(viewModel.t("PCR / RT-qPCR 引物设计", "PCR / RT-qPCR Primer Design")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    Divider().frame(height: 16)

                    HStack(spacing: 6) {
                        Text(viewModel.t("目标序列：", "Sequence:"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { safeRowIndex },
                            set: { selectedRowIndex = $0 }
                        )) {
                            ForEach(records.indices.prefix(200), id: \.self) { idx in
                                Text("\(idx + 1). \(records[idx].name) (\(records[idx].ungappedLength) bp)").tag(idx)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320)
                    }

                    Spacer(minLength: 8)

                    Button {
                        onOpenSingleSequence?(safeRowIndex)
                    } label: {
                        Label(viewModel.t("在单序列视图打开", "Open Single View"), systemImage: "arrow.up.right.square")
                    }
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .seqContentCard(cornerRadius: 12)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if subTool == 0 {
                    RestrictionDigestView(
                        viewModel: viewModel,
                        record: targetRecord,
                        onJumpToRange: { range in
                            onJumpToRowRange?(safeRowIndex, range)
                        }
                    )
                } else {
                    PrimerDesignView(
                        viewModel: viewModel,
                        record: targetRecord,
                        onJumpToRange: { range in
                            onJumpToRowRange?(safeRowIndex, range)
                        }
                    )
                }
            }
            .clipped()
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}
