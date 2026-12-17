import SwiftUI

/// 直接粘贴 FASTA / 原始序列 / Newick 的弹窗
struct PasteFastaSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                viewModel.appendTargetAlignmentID != nil
                    ? viewModel.t("向当前编辑器追加序列", "Add Sequences to Active Editor")
                    : viewModel.t("粘贴序列或 Newick 进化树", "Paste Sequences or Newick Tree")
            )
            .font(.title3.bold())

            Text(viewModel.t(
                "支持 FASTA（>序列名）、纯 DNA/RNA/蛋白文本、GenBank 格式或 Newick 树字符串。",
                "Supports FASTA (>Header), plain DNA/RNA/protein text, GenBank text, or a Newick tree string."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .border(Color.secondary.opacity(0.25), width: 1)
                .frame(minHeight: 260)

            HStack {
                Button(viewModel.t("从剪贴板粘贴", "Paste from Clipboard")) {
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        text = clip
                    }
                }
                Spacer()
                Button(viewModel.t("取消", "Cancel")) {
                    viewModel.appendTargetAlignmentID = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(
                    viewModel.appendTargetAlignmentID != nil
                        ? viewModel.t("追加序列", "Add Sequences")
                        : viewModel.t("导入", "Import")
                ) {
                    viewModel.importPastedText(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560, height: 400)
    }
}
