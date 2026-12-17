import SwiftUI
import SeqBenchCore

/// 两两序列相似度（上三角 % Identity）与差异数（下三角 Diffs）热力矩阵视图（Liquid Glass 浮空栏）
struct PairwiseMatrixView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult

    @State private var selectedPair: (Int, Int)?

    var body: some View {
        let matrix = PairwiseMatrixCalculator.compute(for: alignment)
        let n = matrix.sequenceNames.count

        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 1) {
                    Text(viewModel.t("序列名称", "Sequence"))
                        .font(.caption.bold())
                        .frame(width: 170, height: 28, alignment: .leading)
                        .padding(.horizontal, 6)
                        .background(Color.secondary.opacity(0.12))

                    ForEach(0..<n, id: \.self) { j in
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

                ForEach(0..<n, id: \.self) { i in
                    HStack(spacing: 1) {
                        Text(matrix.sequenceNames[i])
                            .font(.caption.bold())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: 170, height: 28, alignment: .leading)
                            .padding(.horizontal, 6)
                            .background(Color.secondary.opacity(0.08))
                            .help(matrix.sequenceNames[i])

                        ForEach(0..<n, id: \.self) { j in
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
                    viewModel.copyToPasteboard(matrix.toTSV())
                } label: {
                    Label(viewModel.t("复制 TSV", "Copy TSV"), systemImage: "doc.on.doc")
                }
                .controlSize(.regular)

                Button {
                    viewModel.saveText(
                        matrix.toCSV(),
                        defaultName: "\(alignment.name)_matrix.csv",
                        allowedExtensions: ["csv"]
                    )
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
