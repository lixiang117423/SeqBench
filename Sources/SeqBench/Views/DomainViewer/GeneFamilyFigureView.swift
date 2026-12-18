import AppKit
import SwiftUI
import SeqBenchCore

/// 基因家族出版级三联矢量图工作室（进化树 + 本地 HMMER / InterPro 结构域 + GFF3 外显子-内含子）
struct GeneFamilyFigureView: View {
    @ObservedObject var viewModel: AppViewModel
    let alignment: AlignmentResult

    @State private var config = GeneFamilyFigureConfig()
    @State private var zoom: CGFloat = 1.0

    private var linkedTree: TreeResult? {
        viewModel.latestTree(for: alignment.id) ?? viewModel.trees.first
    }

    private var linkedHMMER: HMMERReport? {
        viewModel.hmmerReportsByAlignment[alignment.id]
    }

    private var linkedInterPro: InterProWorkspaceReport? {
        viewModel.interProReportsByAlignment[alignment.id]
    }

    private var linkedGFF3: GFF3ParseResult? {
        viewModel.geneStructuresByAlignment[alignment.id]
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部控制栏
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        viewModel.openHMMERDialog(for: alignment)
                    } label: {
                        Label(
                            viewModel.t("本地 HMMER", "Local HMMER"),
                            systemImage: "waveform.path.ecg"
                        )
                    }
                    .controlSize(.small)
                    .seqProminentGlassButton()

                    Button {
                        viewModel.openGFF3Panel(for: alignment.id)
                    } label: {
                        Label(
                            linkedGFF3 == nil
                                ? viewModel.t("载入 GFF3", "Load GFF3")
                                : viewModel.t("更换 GFF3", "Replace GFF3"),
                            systemImage: "doc.text.magnifyingglass"
                        )
                    }
                    .controlSize(.small)

                    if linkedTree == nil {
                        Button {
                            viewModel.openTreeDialog(sourceAlignmentID: alignment.id)
                        } label: {
                            Label(viewModel.t("构建进化树", "Build Tree"), systemImage: "point.3.connected.trianglepath.dotted")
                        }
                        .controlSize(.small)
                    }

                    Divider().frame(height: 16)

                    Toggle(viewModel.t("树", "Tree"), isOn: $config.showTreePanel)
                        .toggleStyle(.checkbox)
                    Toggle(viewModel.t("结构域", "Domains"), isOn: $config.showDomainPanel)
                        .toggleStyle(.checkbox)
                    Toggle(viewModel.t("基因结构", "Gene Struct"), isOn: $config.showGeneStructurePanel)
                        .toggleStyle(.checkbox)

                    Divider().frame(height: 16)

                    Picker("", selection: $config.palette) {
                        ForEach(PublicationDomainPalette.allCases) { p in
                            Text(p.localizedName(viewModel.language)).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)

                    Picker("", selection: $config.treeBranchStyle) {
                        ForEach(BranchStyle.allCases) { st in
                            Text(st.localizedName(viewModel.language)).tag(st)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 115)

                    HStack(spacing: 4) {
                        Button { zoom = max(0.4, zoom - 0.15) } label: { Image(systemName: "minus.magnifyingglass") }
                            .buttonStyle(.borderless)
                        Text("\(Int(zoom * 100))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 38)
                        Button { zoom = min(2.5, zoom + 0.15) } label: { Image(systemName: "plus.magnifyingglass") }
                            .buttonStyle(.borderless)
                    }

                    if let tree = linkedTree {
                        let layout = currentLayout(for: tree)
                        Menu {
                            Button(viewModel.t("导出矢量 PDF (.pdf)...", "Export Vector PDF (.pdf)...")) {
                                let pdf = GeneFamilyFigureRenderer.toPDFData(layout: layout)
                                viewModel.saveData(pdf, defaultName: "\(alignment.name)_gene_family_figure.pdf", allowedExtensions: ["pdf"])
                            }
                            Button(viewModel.t("导出矢量 SVG (.svg)...", "Export Vector SVG (.svg)...")) {
                                let svg = GeneFamilyFigureSVGExporter.render(layout: layout)
                                viewModel.saveText(svg, defaultName: "\(alignment.name)_gene_family_figure.svg", allowedExtensions: ["svg"])
                            }
                            Button(viewModel.t("导出 600 DPI 高清 PNG (.png)...", "Export 600 DPI PNG (.png)...")) {
                                if let png = GeneFamilyFigureRenderer.toPNGData(layout: layout, scale: 4.0) {
                                    viewModel.saveData(png, defaultName: "\(alignment.name)_gene_family_figure_600dpi.png", allowedExtensions: ["png"])
                                }
                            }
                            Divider()
                            Button(viewModel.t("复制图像到剪贴板", "Copy Figure Image")) {
                                if let png = GeneFamilyFigureRenderer.toPNGData(layout: layout, scale: 3.0),
                                   let img = NSImage(data: png) {
                                    let pb = NSPasteboard.general
                                    pb.clearContents()
                                    pb.writeObjects([img])
                                    viewModel.showToast(viewModel.t("已复制三联图到剪贴板", "Copied combined figure to clipboard"))
                                }
                            }
                            if let hmmer = linkedHMMER {
                                Divider()
                                Button(viewModel.t("导出 HMMER 命中表 (.tsv)...", "Export HMMER Hits (.tsv)...")) {
                                    viewModel.saveText(hmmer.toTSV(), defaultName: "\(alignment.name)_hmmer_domains.tsv", allowedExtensions: ["tsv"])
                                }
                                Button(viewModel.t("将 HMMER 结构域导入序列特征", "Import HMMER Domains as Features")) {
                                    viewModel.importHMMERHitsAsFeatures(report: hmmer)
                                }
                            }
                        } label: {
                            Label(viewModel.t("导出图件", "Export Figure"), systemImage: "square.and.arrow.up")
                        }
                        .controlSize(.small)
                    }

                    Button {
                        viewModel.showMethodsSheet = true
                    } label: {
                        Label(viewModel.t("导出 Methods", "Methods & Provenance"), systemImage: "doc.plaintext")
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            Divider()

            // 主预览区
            if let tree = linkedTree {
                let layout = currentLayout(for: tree)
                HStack(spacing: 12) {
                    Label(
                        viewModel.t(
                            "树叶：\(layout.rows.count)  ·  结构域匹配：\(layout.matchedDomainRows)/\(layout.rows.count)  ·  GFF3 基因结构：\(layout.matchedStructureRows)/\(layout.rows.count)",
                            "Taxa: \(layout.rows.count)  ·  Domains: \(layout.matchedDomainRows)/\(layout.rows.count)  ·  GFF3 Structures: \(layout.matchedStructureRows)/\(layout.rows.count)"
                        ),
                        systemImage: "checkmark.seal"
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                    if let hmmer = linkedHMMER {
                        Text("HMMER: \(hmmer.hits.count) hits (\(hmmer.hmmProfileNames.joined(separator: ", ")))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let gff = linkedGFF3 {
                        Text("GFF3: \(gff.sourceFileName) (\(gff.totalGenesParsed) genes)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color(nsColor: .windowBackgroundColor))
                Divider()

                ScrollView([.horizontal, .vertical]) {
                    GeneFamilyFigureCanvasView(layout: layout, zoom: zoom)
                        .frame(
                            width: layout.canvasSize.width * zoom,
                            height: layout.canvasSize.height * zoom
                        )
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        .padding(20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .underPageBackgroundColor))
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(viewModel.t("基因家族三联矢量图（进化树 + 结构域 + 外显子-内含子）", "Gene Family Combined Figure (Tree + Domains + Exon–Intron)"))
                        .font(.title3.weight(.semibold))
                    Text(viewModel.t(
                        "请先为当前序列构建系统发育树，再点击「本地 HMMER」扫描保守结构域并「载入 GFF3」即可一键生成论文级三联矢量图。",
                        "Build a phylogenetic tree first, then run Local HMMER and load a GFF3 file to generate a publication-ready 3-panel vector figure."
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)

                    HStack(spacing: 12) {
                        Button(viewModel.t("1. 构建进化树", "1. Build Tree")) {
                            viewModel.openTreeDialog(sourceAlignmentID: alignment.id)
                        }
                        .seqProminentGlassButton()

                        Button(viewModel.t("2. 运行本地 HMMER", "2. Run Local HMMER")) {
                            viewModel.openHMMERDialog(for: alignment)
                        }

                        Button(viewModel.t("3. 载入 GFF3 注释", "3. Load GFF3")) {
                            viewModel.openGFF3Panel(for: alignment.id)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipped()
    }

    private func currentLayout(for tree: TreeResult) -> GeneFamilyFigureLayout {
        GeneFamilyFigureEngine.computeLayout(
            tree: tree,
            hmmerReport: linkedHMMER,
            interProReport: linkedInterPro,
            gff3Result: linkedGFF3,
            sequences: alignment.sequences,
            config: config
        )
    }
}
