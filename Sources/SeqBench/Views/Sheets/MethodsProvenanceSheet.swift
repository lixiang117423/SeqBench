import AppKit
import SwiftUI
import SeqBenchCore

/// 工作区一键导出 Methods 段落、可复现溯源表、BibTeX 与 JSON 清单弹窗
struct MethodsProvenanceSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var activeTab: Int = 0

    private var bundle: MethodsProvenanceBundle {
        let snap = viewModel.makeWorkspaceSnapshot()
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.6.0"
        return MethodsProvenanceGenerator.generate(snapshot: snap, appVersion: ver)
    }

    var body: some View {
        let b = bundle
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(
                    viewModel.t("一键导出 Methods 与分析溯源", "Export Methods & Reproducibility Provenance"),
                    systemImage: "doc.plaintext"
                )
                .font(.title3.weight(.semibold))
                Spacer()
                Text(viewModel.t("\(b.eventCount) 条分析记录 · \(b.citationKeys.count) 条参考文献", "\(b.eventCount) events · \(b.citationKeys.count) citations"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Picker("", selection: $activeTab) {
                Text("Methods (EN)").tag(0)
                Text(viewModel.t("方法段落 (中文)", "Methods (ZH)")).tag(1)
                Text(viewModel.t("溯源表 (Markdown)", "Provenance Table")).tag(2)
                Text("BibTeX (.bib)").tag(3)
                Text("JSON Manifest").tag(4)
            }
            .pickerStyle(.segmented)

            let currentText = textForTab(activeTab, bundle: b)

            ScrollView {
                Text(currentText)
                    .font(.system(size: 12.5, design: activeTab >= 2 ? .monospaced : .default))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))

            HStack {
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(currentText, forType: .string)
                    viewModel.showToast(viewModel.t("已复制当前标签页内容", "Copied current tab to clipboard"))
                } label: {
                    Label(viewModel.t("复制当前内容", "Copy Current"), systemImage: "doc.on.doc")
                }

                Menu {
                    Button(viewModel.t("保存完整 Markdown 报告 (.md)...", "Save Full Markdown (.md)...")) {
                        let md = """
                        # Methods & Reproducibility Provenance

                        ## Methods (English)

                        \(b.methodsParagraphEN)

                        ## 方法描述（中文）

                        \(b.methodsParagraphZH)

                        ## Analysis Provenance Table

                        \(b.provenanceMarkdownTable)
                        """
                        viewModel.saveText(md, defaultName: "SeqBench_Methods_Provenance.md", allowedExtensions: ["md"])
                    }
                    Button(viewModel.t("保存 BibTeX 参考文献 (.bib)...", "Save BibTeX (.bib)...")) {
                        viewModel.saveText(b.bibtex, defaultName: "SeqBench_References.bib", allowedExtensions: ["bib"])
                    }
                    Button(viewModel.t("保存 JSON 清单 (.json)...", "Save JSON Manifest (.json)...")) {
                        viewModel.saveText(b.manifestJSON, defaultName: "SeqBench_Provenance.json", allowedExtensions: ["json"])
                    }
                } label: {
                    Label(viewModel.t("保存文件", "Save File"), systemImage: "square.and.arrow.down")
                }

                Spacer()
                Button(viewModel.t("关闭", "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 720, height: 520)
    }

    private func textForTab(_ tab: Int, bundle: MethodsProvenanceBundle) -> String {
        switch tab {
        case 0: return bundle.methodsParagraphEN
        case 1: return bundle.methodsParagraphZH
        case 2: return bundle.provenanceMarkdownTable
        case 3: return bundle.bibtex.isEmpty ? "% No external tool citations recorded yet." : bundle.bibtex
        default: return bundle.manifestJSON
        }
    }
}
