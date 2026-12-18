import SwiftUI
import SeqBenchCore

/// Layer 2：前置零代码脏数据体检与一键自愈弹窗
struct DataHealthSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Int = 0 // 0 = FASTA, 1 = GFF3/GTF
    @State private var rawInput: String = ""

    private var effectiveFasta: String {
        if !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return rawInput
        }
        return viewModel.sequences.map { rec in
            let header = rec.description.isEmpty ? ">\(rec.name)" : ">\(rec.name) \(rec.description)"
            return "\(header)\n\(rec.rawSequence)"
        }.joined(separator: "\n")
    }

    private var fastaReport: FastaHealthReport? {
        guard mode == 0, !effectiveFasta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return DataHealthGateway.auditAndRepairFasta(effectiveFasta)
    }

    private var gff3Report: Gff3HealthReport? {
        guard mode == 1, !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return DataHealthGateway.auditAndRepairGff3(rawInput, referenceSeqNames: viewModel.sequences.map(\.name))
    }

    private var issues: [DataHealthIssue] {
        mode == 0 ? (fastaReport?.issues ?? []) : (gff3Report?.issues ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.t("前置数据体检与自愈网关", "Pre-Import Data Health & Self-Healing Gateway"))
                        .font(.headline)
                    Text(viewModel.t(
                        "自动检测 BOM/CRLF、重复 ID、非法字符、GFF3 缺失父节点、.1 后缀失配与 1-based 坐标异常",
                        "Detects BOM/CRLF, duplicate IDs, illegal chars, GFF3 orphan parents, .1 suffix mismatches & 1-based coordinates"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(viewModel.t("关闭", "Close")) { dismiss() }
            }

            Picker("", selection: $mode) {
                Text("FASTA").tag(0)
                Text("GFF3 / GTF").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(width: 240)

            TextEditor(text: $rawInput)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(height: 120)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )

            HStack {
                Text(viewModel.t("体检诊断结果（\(issues.count) 项）", "Diagnostics (\(issues.count))"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if mode == 0, let r = fastaReport {
                    Text("\(r.originalCount) → \(r.cleanedCount) seqs")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if mode == 1, let r = gff3Report {
                    Text("\(r.totalFeatures) features · \(r.matchedIds) matched")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView {
                if issues.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(viewModel.t("未发现格式或坐标异常，数据可直接进入下游分析。", "No format or coordinate anomalies detected; ready for downstream analysis."))
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(issues) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(viewModel.language == .zhHans ? item.titleZh : item.titleEn)
                                    .font(.caption.weight(.semibold))
                                Text(viewModel.language == .zhHans ? item.detailZh : item.detailEn)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(colorFor(item.severity).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .frame(maxHeight: 180)

            HStack {
                Spacer()
                if mode == 0, let r = fastaReport, r.cleanedCount > 0 {
                    Button(viewModel.t("导出清洗后 FASTA...", "Export Cleaned FASTA...")) {
                        viewModel.saveText(r.cleanedFasta, defaultName: "cleaned_sequences.fasta", allowedExtensions: ["fasta", "fa"])
                    }
                    Button(viewModel.t("一键修复并导入工作区", "One-Click Repair & Import")) {
                        viewModel.importPastedText(r.cleanedFasta)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                } else if mode == 1, let r = gff3Report, r.totalFeatures > 0 {
                    Button(viewModel.t("导出修复后 GFF3...", "Export Repaired GFF3...")) {
                        viewModel.saveText(r.cleanedGff3, defaultName: "cleaned_annotations.gff3", allowedExtensions: ["gff3"])
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(20)
        .frame(width: 660, height: 500)
    }

    private func colorFor(_ sev: DataHealthSeverity) -> Color {
        switch sev {
        case .error: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
