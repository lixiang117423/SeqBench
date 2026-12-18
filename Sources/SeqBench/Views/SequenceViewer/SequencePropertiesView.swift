import AppKit
import SwiftUI
import SeqBenchCore

/// 单序列理化性质与滑窗曲线工作区（蛋白：ProtParam + Kyte-Doolittle 亲疏水；核酸：GC 滑窗 + CpG 岛）
struct SequencePropertiesView: View {
    @ObservedObject var viewModel: AppViewModel
    let record: SequenceRecord
    var isEmbeddedInParentScroll: Bool = false
    var onJumpToRange: ((ClosedRange<Int>) -> Void)?

    // 蛋白亲疏水图设置
    @State private var hydropathyWindow: Int = 9
    @State private var showTMThreshold: Bool = true

    // 核酸 GC 滑窗与 CpG 岛设置
    @State private var gcWindow: Int = 50
    @State private var showGCSkew: Bool = false
    @State private var cpgMinLength: Int = 200
    @State private var cpgMinGC: Double = 0.50
    @State private var cpgMinObsExp: Double = 0.60

    @ViewBuilder
    private var innerContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if record.type.isNucleic {
                nucleicContent
            } else {
                proteinContent
            }
        }
    }

    var body: some View {
        if isEmbeddedInParentScroll {
            innerContent
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    innerContent
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                }
            }
            .clipped()
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    // MARK: - 蛋白质 ProtParam + Kyte-Doolittle 视图

    private var proteinContent: some View {
        let props = ProteinPropertiesEngine.analyze(record)
        let profile = ProteinPropertiesEngine.hydropathyProfile(sequence: record.rawSequence, windowSize: hydropathyWindow)
        let allProteins = viewModel.sequences.filter { !$0.type.isNucleic }

        return VStack(alignment: .leading, spacing: 16) {
            // 顶部操作条
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.t("蛋白质理化性质 (ExPASy ProtParam)", "Protein Physicochemical Properties (ProtParam)"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(viewModel.t(
                        "\(record.name) · \(props.length) aa（标准残基 \(props.standardResidueCount)）",
                        "\(record.name) · \(props.length) aa (\(props.standardResidueCount) standard)"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    viewModel.copyToPasteboard(ProteinPropertiesEngine.toSummaryText(props))
                    viewModel.showToast(viewModel.t("已复制 ProtParam 摘要", "Copied ProtParam summary"))
                } label: {
                    Label(viewModel.t("复制摘要", "Copy"), systemImage: "doc.on.doc")
                }
                .controlSize(.regular)

                Button {
                    let tsv = ProteinPropertiesEngine.toTSV([props])
                    viewModel.saveText(tsv, defaultName: "\(record.name)_protparam.tsv", allowedExtensions: ["tsv"])
                } label: {
                    Label(viewModel.t("导出 TSV", "Export TSV"), systemImage: "tablecells")
                }
                .controlSize(.regular)

                if allProteins.count >= 2 {
                    Button {
                        viewModel.exportBatchProtParamTSV(records: allProteins, baseName: "workspace_proteins")
                    } label: {
                        Label(
                            viewModel.t("批量导出全部蛋白 (\(allProteins.count))", "Batch Export Proteins (\(allProteins.count))"),
                            systemImage: "square.and.arrow.up.on.square"
                        )
                    }
                    .controlSize(.regular)
                }
            }

            // 核心理化指标 Bento 网格
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
                metricCard(
                    title: viewModel.t("分子量 (MW)", "Molecular Weight"),
                    value: String(format: "%.2f kDa", props.molecularWeightKDa),
                    detail: String(format: "%.2f Da", props.molecularWeightDa)
                )
                metricCard(
                    title: viewModel.t("理论等电点 (pI)", "Theoretical pI"),
                    value: String(format: "%.2f", props.theoreticalPI),
                    detail: String(format: "pH 7.4: %+.2f", props.netChargeAtPH74)
                )
                metricCard(
                    title: viewModel.t("不稳定指数 (II)", "Instability Index"),
                    value: String(format: "%.2f", props.instabilityIndex),
                    detail: props.isStable
                        ? viewModel.t("稳定 (< 40)", "Stable (< 40)")
                        : viewModel.t("不稳定 (≥ 40)", "Unstable (≥ 40)"),
                    badgeColor: props.isStable ? .green : .orange
                )
                metricCard(
                    title: viewModel.t("亲疏水性 (GRAVY)", "GRAVY"),
                    value: String(format: "%.3f", props.gravy),
                    detail: props.gravy >= 0
                        ? viewModel.t("偏疏水", "Hydrophobic")
                        : viewModel.t("偏亲水", "Hydrophilic")
                )
                metricCard(
                    title: viewModel.t("脂肪族指数 (AI)", "Aliphatic Index"),
                    value: String(format: "%.2f", props.aliphaticIndex),
                    detail: viewModel.t("热稳定性相关", "Thermostability proxy")
                )
                metricCard(
                    title: viewModel.t("带电残基", "Charged Residues"),
                    value: "−\(props.negativelyChargedCount) / +\(props.positivelyChargedCount)",
                    detail: "Asp+Glu / Arg+Lys (His: \(props.histidineCount))"
                )
                metricCard(
                    title: viewModel.t("消光系数 (280 nm)", "Ext. Coeff (280 nm)"),
                    value: "\(props.extinctionCoeffReduced)",
                    detail: String(format: "Abs 0.1%%: %.3f · Cys-S-S: %d", props.abs01PercentReduced, props.extinctionCoeffCystine)
                )
                metricCard(
                    title: viewModel.t("分子式", "Formula"),
                    value: props.formula.formatted,
                    detail: viewModel.t("总原子数：\(props.totalAtoms)", "Total atoms: \(props.totalAtoms)")
                )
            }

            // Kyte-Doolittle 亲疏水滑窗曲线卡片
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(viewModel.t("Kyte-Doolittle 亲疏水滑窗曲线", "Kyte-Doolittle Hydropathy Profile"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Picker(viewModel.t("窗口", "Window"), selection: $hydropathyWindow) {
                        ForEach([5, 7, 9, 11, 15, 19], id: \.self) { w in
                            Text("\(w) aa").tag(w)
                        }
                    }
                    .frame(width: 115)
                    .controlSize(.small)

                    Toggle(viewModel.t("跨膜线 (1.6)", "TM Line (1.6)"), isOn: $showTMThreshold)
                        .controlSize(.small)

                    Menu {
                        Button(viewModel.t("导出矢量 PDF...", "Export Vector PDF...")) {
                            let data = MolecularPlotRenderer.hydropathyPDF(
                                points: profile, sequenceName: record.name,
                                sequenceLength: props.standardResidueCount, windowSize: hydropathyWindow,
                                showTMThreshold: showTMThreshold
                            )
                            viewModel.saveData(data, defaultName: "\(record.name)_hydropathy.pdf", allowedExtensions: ["pdf"])
                        }
                        Button(viewModel.t("导出矢量 SVG...", "Export Vector SVG...")) {
                            let svg = MolecularPlotRenderer.hydropathySVG(
                                points: profile, sequenceName: record.name,
                                sequenceLength: props.standardResidueCount, windowSize: hydropathyWindow,
                                showTMThreshold: showTMThreshold
                            )
                            viewModel.saveText(svg, defaultName: "\(record.name)_hydropathy.svg", allowedExtensions: ["svg"])
                        }
                        Button(viewModel.t("导出高清 PNG (4x)...", "Export High-DPI PNG (4x)...")) {
                            if let png = MolecularPlotRenderer.hydropathyPNG(
                                points: profile, sequenceName: record.name,
                                sequenceLength: props.standardResidueCount, windowSize: hydropathyWindow,
                                showTMThreshold: showTMThreshold
                            ) {
                                viewModel.saveData(png, defaultName: "\(record.name)_hydropathy.png", allowedExtensions: ["png"])
                            }
                        }
                    } label: {
                        Label(viewModel.t("导出图", "Export Plot"), systemImage: "square.and.arrow.up")
                    }
                    .controlSize(.small)
                }

                if profile.count >= 2 {
                    PlotCanvasHost { ctx, size in
                        MolecularPlotRenderer.drawHydropathy(
                            in: ctx, size: size, points: profile,
                            sequenceName: record.name,
                            sequenceLength: max(1, props.standardResidueCount),
                            windowSize: hydropathyWindow,
                            showTMThreshold: showTMThreshold
                        )
                    }
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Text(viewModel.t("序列过短，无法绘制滑窗亲疏水曲线。", "Sequence is too short for a hydropathy profile."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
            }
            .padding(14)
            .seqContentCard(cornerRadius: 14)

            // 氨基酸组成卡片
            VStack(alignment: .leading, spacing: 10) {
                Text(viewModel.t("氨基酸组成（20 种标准残基）", "Amino Acid Composition (20 Standard Residues)"))
                    .font(.system(size: 13.5, weight: .semibold))
                let maxPct = max(1.0, props.composition.map(\.percent).max() ?? 1.0)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(props.composition) { item in
                        HStack(spacing: 8) {
                            Text("\(item.code) (\(item.threeLetter))")
                                .font(.system(size: 12, design: .monospaced).weight(.semibold))
                                .frame(width: 62, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.primary.opacity(0.06))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.accentColor.opacity(0.75))
                                        .frame(width: geo.size.width * CGFloat(item.percent / maxPct))
                                }
                            }
                            .frame(height: 10)
                            Text(String(format: "%3d (%.1f%%)", item.count, item.percent))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 82, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(14)
            .seqContentCard(cornerRadius: 14)
        }
    }

    // MARK: - 核酸 GC 滑窗与 CpG 岛视图

    private var nucleicContent: some View {
        let props = NucleicPropertiesEngine.analyze(record)
        let profile = NucleicPropertiesEngine.slidingWindowProfile(sequence: record.rawSequence, windowSize: gcWindow)
        let islands = NucleicPropertiesEngine.findCpGIslands(
            sequence: record.rawSequence,
            minLength: cpgMinLength,
            minGC: cpgMinGC,
            minObsExp: cpgMinObsExp
        )

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.t("核酸理化特性、GC 滑窗与 CpG 岛", "Nucleic Acid Properties, GC Profile & CpG Islands"))
                        .font(.system(size: 15, weight: .semibold))
                    Text("\(record.name) · \(props.length) bp · \(props.detectedCircular ? viewModel.t("检测到环状拓扑", "Circular topology detected") : viewModel.t("线性拓扑", "Linear"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if !islands.isEmpty {
                    Button {
                        let feats = islands.enumerated().map { idx, isl in isl.toSequenceFeature(index: idx + 1) }
                        viewModel.importFeatures(feats, into: record.id, categoryLabel: viewModel.t("CpG 岛", "CpG island"))
                    } label: {
                        Label(viewModel.t("写入 CpG 岛注释 (\(islands.count))", "Import CpG Features (\(islands.count))"), systemImage: "plus.circle")
                    }
                    .controlSize(.regular)

                    Button {
                        let tsv = NucleicPropertiesEngine.cpgIslandsToTSV(islands, sequenceName: record.name)
                        viewModel.saveText(tsv, defaultName: "\(record.name)_cpg_islands.tsv", allowedExtensions: ["tsv"])
                    } label: {
                        Label(viewModel.t("导出 CpG 表", "Export CpG TSV"), systemImage: "tablecells")
                    }
                    .controlSize(.regular)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                metricCard(
                    title: viewModel.t("GC / AT 含量", "GC / AT Content"),
                    value: String(format: "%.2f%%", props.gcPercent),
                    detail: String(format: "AT: %.2f%%", props.atPercent)
                )
                metricCard(
                    title: props.isRNA ? viewModel.t("ssRNA 分子量", "ssRNA MW") : viewModel.t("dsDNA 分子量", "dsDNA MW"),
                    value: String(format: "%.2f kDa", props.isRNA ? props.ssMWKDa : props.dsMWKDa),
                    detail: String(format: "ss: %.2f kDa", props.ssMWKDa)
                )
                metricCard(
                    title: viewModel.t("嘌呤 / 嘧啶", "Purine / Pyrimidine"),
                    value: String(format: "%.1f%% / %.1f%%", props.purinePercent, props.pyrimidinePercent),
                    detail: "A+G / C+\(props.isRNA ? "U" : "T")"
                )
                metricCard(
                    title: viewModel.t("碱基计数", "Base Counts"),
                    value: "A:\(props.countA)  \(props.isRNA ? "U:\(props.countU)" : "T:\(props.countT)")",
                    detail: "G:\(props.countG)  C:\(props.countC)  Other:\(props.countOther)"
                )
            }

            // GC 滑窗曲线卡片
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(viewModel.t("GC% 滑窗曲线（浅橙底色标示 CpG 岛）", "GC% Sliding Window (CpG Islands Shaded)"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Picker(viewModel.t("窗口", "Window"), selection: $gcWindow) {
                        ForEach([20, 50, 100, 200], id: \.self) { w in
                            Text("\(w) bp").tag(w)
                        }
                    }
                    .frame(width: 115)
                    .controlSize(.small)

                    Toggle(viewModel.t("叠加 GC-Skew", "GC-Skew"), isOn: $showGCSkew)
                        .controlSize(.small)

                    Menu {
                        Button(viewModel.t("导出矢量 PDF...", "Export Vector PDF...")) {
                            let data = MolecularPlotRenderer.nucleicGCPDF(
                                points: profile, islands: islands, sequenceName: record.name,
                                sequenceLength: max(1, props.length), windowSize: gcWindow, showGCSkew: showGCSkew
                            )
                            viewModel.saveData(data, defaultName: "\(record.name)_gc_profile.pdf", allowedExtensions: ["pdf"])
                        }
                        Button(viewModel.t("导出矢量 SVG...", "Export Vector SVG...")) {
                            let svg = MolecularPlotRenderer.nucleicGCSVG(
                                points: profile, islands: islands, sequenceName: record.name,
                                sequenceLength: max(1, props.length), windowSize: gcWindow, showGCSkew: showGCSkew
                            )
                            viewModel.saveText(svg, defaultName: "\(record.name)_gc_profile.svg", allowedExtensions: ["svg"])
                        }
                        Button(viewModel.t("导出高清 PNG (4x)...", "Export High-DPI PNG (4x)...")) {
                            if let png = MolecularPlotRenderer.nucleicGCPNG(
                                points: profile, islands: islands, sequenceName: record.name,
                                sequenceLength: max(1, props.length), windowSize: gcWindow, showGCSkew: showGCSkew
                            ) {
                                viewModel.saveData(png, defaultName: "\(record.name)_gc_profile.png", allowedExtensions: ["png"])
                            }
                        }
                    } label: {
                        Label(viewModel.t("导出图", "Export Plot"), systemImage: "square.and.arrow.up")
                    }
                    .controlSize(.small)
                }

                if profile.count >= 2 {
                    PlotCanvasHost { ctx, size in
                        MolecularPlotRenderer.drawNucleicGC(
                            in: ctx, size: size, points: profile, islands: islands,
                            sequenceName: record.name, sequenceLength: max(1, props.length),
                            windowSize: gcWindow, showGCSkew: showGCSkew
                        )
                    }
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Text(viewModel.t("序列过短，无法绘制 GC 滑窗曲线。", "Sequence is too short for a GC sliding window plot."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
            }
            .padding(14)
            .seqContentCard(cornerRadius: 14)

            // CpG 岛检测结果卡片
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(viewModel.t("CpG 岛检测（Gardiner-Garden & Frommer 1987）", "CpG Islands (Gardiner-Garden & Frommer 1987)"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Stepper(viewModel.t("最小长度：\(cpgMinLength) bp", "Min Len: \(cpgMinLength) bp"), value: $cpgMinLength, in: 100...500, step: 50)
                        .controlSize(.small)
                    Stepper(String(format: "GC ≥ %.0f%%", cpgMinGC * 100), value: $cpgMinGC, in: 0.40...0.70, step: 0.05)
                        .controlSize(.small)
                    Stepper(String(format: "Obs/Exp ≥ %.2f", cpgMinObsExp), value: $cpgMinObsExp, in: 0.50...0.80, step: 0.05)
                        .controlSize(.small)
                }

                if islands.isEmpty {
                    Text(viewModel.t(
                        "在当前阈值下未检测到 CpG 岛（序列需 ≥ \(cpgMinLength) bp 且满足 GC% 与 Obs/Exp 阈值）。",
                        "No CpG islands detected under current thresholds."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                } else {
                    VStack(spacing: 4) {
                        HStack {
                            Text("#").frame(width: 30, alignment: .leading)
                            Text(viewModel.t("坐标区间 (1-based)", "Region (1-based)")).frame(width: 140, alignment: .leading)
                            Text(viewModel.t("长度", "Length")).frame(width: 75, alignment: .trailing)
                            Text("GC%").frame(width: 70, alignment: .trailing)
                            Text("CpG").frame(width: 65, alignment: .trailing)
                            Text("Obs/Exp").frame(width: 75, alignment: .trailing)
                            Spacer()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)

                        Divider()

                        ForEach(Array(islands.enumerated()), id: \.element.id) { idx, isl in
                            Button {
                                onJumpToRange?(isl.start...isl.end)
                            } label: {
                                HStack {
                                    Text("\(idx + 1)").frame(width: 30, alignment: .leading)
                                    Text("\(isl.start)–\(isl.end)").frame(width: 140, alignment: .leading)
                                    Text("\(isl.length) bp").frame(width: 75, alignment: .trailing)
                                    Text(String(format: "%.1f%%", isl.gcPercent)).frame(width: 70, alignment: .trailing)
                                    Text("\(isl.cpgCount)").frame(width: 65, alignment: .trailing)
                                    Text(String(format: "%.2f", isl.obsExpRatio)).frame(width: 75, alignment: .trailing)
                                    Spacer()
                                    Image(systemName: "arrow.right.circle")
                                        .foregroundStyle(Color.accentColor)
                                }
                                .font(.system(size: 12).monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .seqContentCard(cornerRadius: 14)
        }
    }

    private func metricCard(title: String, value: String, detail: String, badgeColor: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .textSelection(.enabled)
            HStack(spacing: 5) {
                if let c = badgeColor {
                    Circle().fill(c).frame(width: 7, height: 7)
                }
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .seqContentCard(cornerRadius: 12)
    }
}

/// 轻量级 CoreGraphics 实时渲染宿主视图（确保预览与 PDF/PNG 导出像素级一致）
struct PlotCanvasHost: NSViewRepresentable {
    let drawBlock: (CGContext, CGSize) -> Void

    func makeNSView(context: Context) -> PlotCanvasNSView {
        let view = PlotCanvasNSView()
        view.drawBlock = drawBlock
        return view
    }

    func updateNSView(_ nsView: PlotCanvasNSView, context: Context) {
        nsView.drawBlock = drawBlock
        nsView.needsDisplay = true
    }

    final class PlotCanvasNSView: NSView {
        override var isFlipped: Bool { true }
        var drawBlock: ((CGContext, CGSize) -> Void)?

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            drawBlock?(ctx, bounds.size)
        }
    }
}
