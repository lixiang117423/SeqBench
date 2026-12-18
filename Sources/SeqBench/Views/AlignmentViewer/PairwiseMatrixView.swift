import SwiftUI
import SeqBenchCore

/// 两两序列相似度（上三角 % Identity）与差异数（下三角 Diffs）热力矩阵视图（异步后台计算 + 大矩阵防卡顿）
struct PairwiseMatrixView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult

    @State private var matrix: PairwiseMatrix?
    @State private var isComputing: Bool = false
    @State private var selectedPair: (Int, Int)?

    private let maxInteractiveGridSize = 120
    private let largePreviewLimit = 60

    var body: some View {
        let taskKey = "\(alignment.id)-\(alignment.revision)"

        Group {
            if isComputing || matrix == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text(viewModel.t(
                        "正在后台计算 \(alignment.sequences.count) × \(alignment.sequences.count) 相似度矩阵...",
                        "Computing \(alignment.sequences.count) × \(alignment.sequences.count) pairwise matrix..."
                    ))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            } else if let matrix = matrix {
                let n = matrix.sequenceNames.count
                let displayCount = n > maxInteractiveGridSize ? min(n, largePreviewLimit) : n

                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 8) {
                        if n > maxInteractiveGridSize {
                            HStack(spacing: 8) {
                                Image(systemName: "bolt.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                Text(viewModel.t(
                                    "当前共 \(n) 条序列，为保持界面流畅仅预览前 \(displayCount) × \(displayCount) 格；底部「复制 TSV / 导出 CSV」可输出完整 \(n) × \(n) 矩阵。",
                                    "Showing top \(displayCount) × \(displayCount) of \(n) sequences for responsiveness. Use Copy TSV / Export CSV below for the full \(n) × \(n) matrix."
                                ))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }

                        LazyVStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 1) {
                                Text(viewModel.t("序列名称", "Sequence"))
                                    .font(.caption.bold())
                                    .frame(width: 170, height: 28, alignment: .leading)
                                    .padding(.horizontal, 6)
                                    .background(Color.secondary.opacity(0.12))

                                ForEach(0..<displayCount, id: \.self) { j in
                                    Text(matrix.sequenceNames[j])
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(width: 84, height: 28)
                                        .padding(.horizontal, 4)
                                        .background(Color.secondary.opacity(0.12))
                                        .help(matrix.sequenceNames[j])
                                }
                            }

                            ForEach(0..<displayCount, id: \.self) { i in
                                HStack(spacing: 1) {
                                    Text(matrix.sequenceNames[i])
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(width: 170, height: 28, alignment: .leading)
                                        .padding(.horizontal, 6)
                                        .background(Color.secondary.opacity(0.08))
                                        .help(matrix.sequenceNames[i])

                                    ForEach(0..<displayCount, id: \.self) { j in
                                        let cell = matrix.cells[i][j]
                                        let isSelected = selectedPair?.0 == i && selectedPair?.1 == j
                                        matrixCellView(i: i, j: j, cell: cell, isSelected: isSelected)
                                            .onTapGesture {
                                                selectedPair = (i, j)
                                            }
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack(spacing: 12) {
                        if let (r, c) = selectedPair, r < n, c < n {
                            let cell = matrix.cells[r][c]
                            Text("\(matrix.sequenceNames[r]) vs \(matrix.sequenceNames[c])")
                                .font(.caption.bold())
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(viewModel.t(String(format: "一致性 %.2f%%", cell.identityPercent), String(format: "Identity %.2f%%", cell.identityPercent)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                            Text(viewModel.t("差异 \(cell.diffCount)/\(cell.comparedSites)", "Diff \(cell.diffCount)/\(cell.comparedSites)"))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(viewModel.t("上三角：一致性 % · 下三角：差异位点数（点击格子看详情）", "Upper: % Identity · Lower: Diff count (click cell for details)"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        Button {
                            let m = matrix
                            Task.detached(priority: .userInitiated) {
                                let tsv = m.toTSV()
                                await MainActor.run {
                                    viewModel.copyToPasteboard(tsv)
                                }
                            }
                        } label: {
                            Label(viewModel.t("复制 TSV", "Copy TSV"), systemImage: "doc.on.doc")
                        }
                        .controlSize(.regular)

                        Button {
                            let m = matrix
                            let fileName = "\(alignment.name)_matrix.csv"
                            Task.detached(priority: .userInitiated) {
                                let csv = m.toCSV()
                                await MainActor.run {
                                    viewModel.saveText(csv, defaultName: fileName, allowedExtensions: ["csv"])
                                }
                            }
                        } label: {
                            Label(viewModel.t("导出 CSV", "Export CSV"), systemImage: "square.and.arrow.up")
                        }
                        .controlSize(.regular)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .seqGlassBar(cornerRadius: 14)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
            }
        }
        .task(id: taskKey) {
            selectedPair = nil
            isComputing = true
            let target = alignment
            let computed = await Task.detached(priority: .userInitiated) {
                PairwiseMatrixCalculator.compute(for: target)
            }.value
            if !Task.isCancelled {
                matrix = computed
                isComputing = false
            }
        }
    }

    private func matrixCellView(i: Int, j: Int, cell: PairwiseCell, isSelected: Bool) -> some View {
        let text: String
        let bg: Color
        if i == j {
            text = "100%"
            bg = Color.secondary.opacity(0.10)
        } else if j > i {
            text = String(format: "%.1f%%", cell.identityPercent)
            let intensity = max(0.08, min(0.55, (cell.identityPercent / 100.0) * 0.55))
            bg = Color.teal.opacity(intensity)
        } else {
            text = viewModel.t("\(cell.diffCount) 处", "\(cell.diffCount) diff")
            let intensity = max(0.05, min(0.50, cell.pDistance * 1.4))
            bg = Color.orange.opacity(intensity)
        }

        return Text(text)
            .font(.system(size: 11.5, weight: i == j ? .regular : .medium, design: .monospaced))
            .foregroundStyle(i == j ? .secondary : .primary)
            .frame(width: 84, height: 28)
            .padding(.horizontal, 4)
            .background(bg)
            .overlay {
                if isSelected {
                    Rectangle().stroke(Color.accentColor, lineWidth: 2)
                }
            }
    }
}
