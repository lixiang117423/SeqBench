import AppKit
import SwiftUI
import SeqBenchCore

/// 交互式 InterProScan 结构域架构图 + GO / Pathway 明细视图
struct InterProDomainView: View {
    @ObservedObject var viewModel: AppViewModel
    let analyses: [InterProSequenceAnalysis]
    let title: String
    let onRunAgain: () -> Void
    let onJumpToRange: ((UUID, ClosedRange<Int>) -> Void)?

    @State private var selectedSequenceID: UUID? = nil
    @State private var compareAllMode: Bool = false
    @State private var selectedLibraryFilter: String = "ALL"
    @State private var filterText: String = ""
    @State private var selectedHit: InterProDomainHit? = nil
    @State private var selectedHitSequenceID: UUID? = nil
    @State private var detailTab: Int = 0
    // 出版级结构域图工作室状态（默认由智能去冗余自动精选非重叠经典结构域）
    @State private var publicationHitIDs: Set<UUID> = []
    @State private var publicationConfig = PublicationDomainFigureConfig()
    @State private var hasInitializedCuration: Bool = false

    private var activeAnalysis: InterProSequenceAnalysis? {
        if let id = selectedSequenceID, let found = analyses.first(where: { $0.sourceSequenceID == id }) {
            return found
        }
        return analyses.first
    }

    private var displayedAnalyses: [InterProSequenceAnalysis] {
        if compareAllMode && analyses.count > 1 {
            return analyses
        }
        if let active = activeAnalysis {
            return [active]
        }
        return []
    }

    private var allLibraries: [String] {
        Array(Set(analyses.flatMap(\.librariesPresent))).sorted()
    }

    private func filteredHits(for analysis: InterProSequenceAnalysis) -> [InterProDomainHit] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return analysis.hits.filter { hit in
            if selectedLibraryFilter != "ALL" && hit.library != selectedLibraryFilter {
                return false
            }
            guard !q.isEmpty else { return true }
            if hit.displayName.lowercased().contains(q) { return true }
            if hit.signatureAccession.lowercased().contains(q) { return true }
            if (hit.interProAccession ?? "").lowercased().contains(q) { return true }
            if hit.library.lowercased().contains(q) { return true }
            if hit.goTerms.contains(where: { $0.id.lowercased().contains(q) || $0.name.lowercased().contains(q) }) { return true }
            return false
        }
    }

    var body: some View {
        if analyses.isEmpty {
            emptyStateView
        } else {
            VStack(spacing: 10) {
                controlBar
                architectureCanvasCard
                if let hit = selectedHit {
                    selectedHitInspector(hit: hit)
                }
                bottomDetailSection
                publicationStudioCard
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                if selectedSequenceID == nil {
                    selectedSequenceID = analyses.first?.sourceSequenceID
                }
                compareAllMode = analyses.count > 1
                if !hasInitializedCuration {
                    applyAutoCurate()
                    hasInitializedCuration = true
                }
            }
            .onChange(of: analyses.map(\.id)) { _, _ in
                if selectedSequenceID == nil || !analyses.contains(where: { $0.sourceSequenceID == selectedSequenceID }) {
                    selectedSequenceID = analyses.first?.sourceSequenceID
                }
                selectedHit = nil
                applyAutoCurate()
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(viewModel.t("尚无 InterProScan Domain 分析结果", "No InterProScan Domain Results Yet"))
                .font(.title3.weight(.semibold))
            Text(viewModel.t(
                "点击下方按钮配置参数并手动提交至 EMBL-EBI InterProScan 5（支持 Pfam、SMART、CDD、PANTHER、TMHMM、SignalP 等 24 个数据库）。",
                "Click below to configure and manually submit sequences to EMBL-EBI InterProScan 5 (24 member databases including Pfam, SMART, CDD, PANTHER, TMHMM, SignalP)."
            ))
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)

            Button {
                onRunAgain()
            } label: {
                Label(viewModel.t("运行 EBI InterProScan Domain 分析...", "Run EBI InterProScan Domain Analysis..."), systemImage: "puzzlepiece.extension")
            }
            .controlSize(.large)
            .seqProminentGlassButton()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controlBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if analyses.count > 1 {
                    Picker("", selection: $compareAllMode) {
                        Text(viewModel.t("多序列对比 (\(analyses.count))", "Compare All (\(analyses.count))")).tag(true)
                        Text(viewModel.t("单条详情", "Single")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                if !compareAllMode && analyses.count > 1 {
                    Picker("", selection: Binding(
                        get: { selectedSequenceID ?? analyses.first?.sourceSequenceID ?? UUID() },
                        set: { selectedSequenceID = $0; selectedHit = nil }
                    )) {
                        ForEach(analyses) { item in
                            Text("\(item.sequenceName) (\(item.hits.count))").tag(item.sourceSequenceID)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }

                Picker("", selection: $selectedLibraryFilter) {
                    Text(viewModel.t("全部数据库", "All DBs")).tag("ALL")
                    ForEach(allLibraries, id: \.self) { lib in
                        Text(lib).tag(lib)
                    }
                }
                .labelsHidden()
                .frame(width: 120)

                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(viewModel.t("筛选 IPR / 结构域 / GO...", "Filter IPR / domain / GO..."), text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 155)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

                Divider().frame(height: 16)

                if let current = activeAnalysis {
                    Button {
                        viewModel.importInterProHitsAsFeatures(analysis: current)
                    } label: {
                        Label(viewModel.t("写入 Feature", "Import Features"), systemImage: "square.and.arrow.down")
                    }
                    .controlSize(.small)
                    .seqSubtleGlassButton()

                    if let webURL = current.webResultURL {
                        Button {
                            NSWorkspace.shared.open(webURL)
                        } label: {
                            Label(viewModel.t("EBI 网页", "EBI Web"), systemImage: "safari")
                        }
                        .controlSize(.small)
                        .seqSubtleGlassButton()
                    }
                }

                Button {
                    viewModel.exportInterProSVG(analyses: displayedAnalyses, baseName: title)
                } label: {
                    Label("SVG", systemImage: "photo")
                }
                .controlSize(.small)
                .seqSubtleGlassButton()

                Button {
                    viewModel.exportInterProTSV(analyses: displayedAnalyses, baseName: title)
                } label: {
                    Label("TSV", systemImage: "tablecells")
                }
                .controlSize(.small)
                .seqSubtleGlassButton()

                Button {
                    onRunAgain()
                } label: {
                    Label(viewModel.t("重新分析", "Re-run"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .seqProminentGlassButton()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .seqGlassBar(cornerRadius: 12)
    }

    private var architectureCanvasCard: some View {
        let maxLen = max(1, displayedAnalyses.map(\.submittedLength).max() ?? 1)
        return ScrollView([.vertical]) {
            VStack(alignment: .leading, spacing: 14) {
                // 顶部标尺
                DomainScaleRulerView(maxLength: maxLen, unit: displayedAnalyses.first?.submittedType == "n" ? "bp" : "aa")
                    .padding(.leading, 168)
                    .padding(.trailing, 16)

                ForEach(displayedAnalyses) { analysis in
                    let hits = filteredHits(for: analysis)
                    let lanes = InterProSVGExporter.packLanes(hits)
                    DomainSequenceTrackRow(
                        analysis: analysis,
                        lanes: lanes,
                        maxLength: maxLen,
                        selectedHitID: selectedHit?.id,
                        onSelectHit: { hit in
                            selectedHit = hit
                            selectedHitSequenceID = analysis.sourceSequenceID
                        }
                    )
                }
            }
            .padding(14)
        }
        .frame(minHeight: 130, maxHeight: 190)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func selectedHitInspector(hit: InterProDomainHit) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(domainColor(for: hit.interProAccession ?? hit.library))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(hit.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    Text(hit.displayAccession)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color.accentColor)
                    Text("[\(hit.library)\(hit.libraryVersion.map { " \($0)" } ?? "")]")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Text(viewModel.t("区间：\(hit.start)–\(hit.end) aa", "Range: \(hit.start)–\(hit.end) aa"))
                        .font(.caption.monospacedDigit())
                    Text("E-value: \(hit.formattedEValue)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let type = hit.interProType {
                        Text(type)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                    if !hit.goTerms.isEmpty {
                        Text("GO: \(hit.goTerms.prefix(2).map(\.id).joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if let onJump = onJumpToRange,
               let seqID = selectedHitSequenceID ?? activeAnalysis?.sourceSequenceID,
               let analysis = analyses.first(where: { $0.sourceSequenceID == seqID }) {
                Button {
                    let sourceType = viewModel.sequence(for: seqID)?.type ?? (analysis.submittedType == "n" ? .dna : .protein)
                    let mapped = analysis.sourceCoordinateRange(for: hit, sourceType: sourceType)
                    onJump(seqID, mapped.range)
                } label: {
                    Label(viewModel.t("定位到序列", "Jump to Seq"), systemImage: "scope")
                }
                .controlSize(.small)
                .seqProminentGlassButton()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .seqGlassBar(cornerRadius: 10)
    }

    private var bottomDetailSection: some View {
        let combinedHits: [(analysis: InterProSequenceAnalysis, hit: InterProDomainHit)] = displayedAnalyses.flatMap { a in
            filteredHits(for: a).map { (a, $0) }
        }
        let allGO = Array(Set(displayedAnalyses.flatMap(\.uniqueGOTerms))).sorted { ($0.category, $0.id) < ($1.category, $1.id) }
        let allPathways = Array(Set(displayedAnalyses.flatMap(\.uniquePathways))).sorted { ($0.database, $0.id) < ($1.database, $1.id) }

        return VStack(spacing: 8) {
            HStack {
                Picker("", selection: $detailTab) {
                    Text(viewModel.t("结构域明细 (\(combinedHits.count))", "Domains (\(combinedHits.count))")).tag(0)
                    Text(viewModel.t("GO 注释 (\(allGO.count))", "GO Terms (\(allGO.count))")).tag(1)
                    Text(viewModel.t("通路 (\(allPathways.count))", "Pathways (\(allPathways.count))")).tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                if detailTab == 0 {
                    Button(viewModel.t("自动精选", "Auto-Curate")) {
                        applyAutoCurate()
                    }
                    .controlSize(.small)
                    Button(viewModel.t("全选", "All")) {
                        publicationHitIDs = Set(combinedHits.map(\.hit.id))
                    }
                    .controlSize(.small)
                    Button(viewModel.t("清空", "Clear")) {
                        publicationHitIDs.removeAll()
                    }
                    .controlSize(.small)
                }

                Spacer()
                if let ver = activeAnalysis?.interProScanVersion {
                    Text("InterProScan \(ver)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if detailTab == 0 {
                List {
                    ForEach(combinedHits, id: \.hit.id) { item in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { publicationHitIDs.contains(item.hit.id) },
                                set: { on in
                                    if on { publicationHitIDs.insert(item.hit.id) }
                                    else { publicationHitIDs.remove(item.hit.id) }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .help(viewModel.t("勾选以绘制在下方出版级结构域图中", "Check to include in the publication figure below"))

                            RoundedRectangle(cornerRadius: 3)
                                .fill(domainColor(for: item.hit.interProAccession ?? item.hit.library))
                                .frame(width: 8, height: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    if displayedAnalyses.count > 1 {
                                        Text(item.analysis.sequenceName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(item.hit.displayName)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                }
                                HStack(spacing: 8) {
                                    Text(item.hit.library)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(item.hit.signatureAccession)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    if let ipr = item.hit.interProAccession {
                                        Text(ipr)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            Spacer()
                            Text("\(item.hit.start)–\(item.hit.end)")
                                .font(.system(size: 12.5, design: .monospaced))
                            Text("E: \(item.hit.formattedEValue)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 86, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedHit = item.hit
                            selectedHitSequenceID = item.analysis.sourceSequenceID
                        }
                    }
                }
                .frame(minHeight: 135, maxHeight: 205)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if detailTab == 1 {
                List(allGO) { go in
                    HStack {
                        Text(go.id)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 96, alignment: .leading)
                        Text(go.name)
                            .font(.system(size: 13))
                        Spacer()
                        Text(go.category.replacingOccurrences(of: "_", with: " "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 135, maxHeight: 205)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                List(allPathways.prefix(300)) { pw in
                    HStack {
                        Text(pw.database)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                        Text(pw.id)
                            .font(.system(size: 12.5, design: .monospaced))
                        Text(pw.name)
                            .font(.system(size: 13))
                        Spacer()
                    }
                }
                .frame(minHeight: 135, maxHeight: 205)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - 底部出版级结构域图工作室（原生 CoreGraphics 矢量渲染 + 一键 PDF/SVG/PNG/复制）

    private var publicationStudioCard: some View {
        let selectedCount = displayedAnalyses.reduce(0) { acc, a in
            acc + a.hits.filter { publicationHitIDs.contains($0.id) }.count
        }
        return VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Label(viewModel.t("出版级结构域图 (\(selectedCount))", "Publication Figure (\(selectedCount))"), systemImage: "paintbrush.pointed.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    Divider().frame(height: 14)

                    Picker("", selection: $publicationConfig.palette) {
                        ForEach(PublicationDomainPalette.allCases) { p in
                            Text(p.localizedName(viewModel.language)).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 155)
                    .controlSize(.small)

                    Picker("", selection: $publicationConfig.shape) {
                        ForEach(PublicationDomainShape.allCases) { s in
                            Text(s.localizedName(viewModel.language)).tag(s)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 92)
                    .controlSize(.small)

                    Toggle(viewModel.t("坐标", "Coords"), isOn: $publicationConfig.showCoordinates)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Toggle(viewModel.t("标尺", "Scale"), isOn: $publicationConfig.showScaleBar)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Toggle(viewModel.t("图例", "Legend"), isOn: $publicationConfig.showLegend)
                        .toggleStyle(.checkbox)
                        .font(.caption)

                    Spacer(minLength: 8)

                    Button {
                        viewModel.exportPublicationDomainPDF(
                            analyses: displayedAnalyses,
                            includedHitIDs: publicationHitIDs,
                            customLabels: [:],
                            config: publicationConfig,
                            baseName: title
                        )
                    } label: {
                        Label("PDF", systemImage: "doc.richtext")
                    }
                    .controlSize(.small)
                    .seqProminentGlassButton()

                    Button {
                        viewModel.exportPublicationDomainSVG(
                            analyses: displayedAnalyses,
                            includedHitIDs: publicationHitIDs,
                            customLabels: [:],
                            config: publicationConfig,
                            baseName: title
                        )
                    } label: {
                        Label("SVG", systemImage: "scribble.variable")
                    }
                    .controlSize(.small)
                    .seqSubtleGlassButton()

                    Button {
                        viewModel.exportPublicationDomainPNG(
                            analyses: displayedAnalyses,
                            includedHitIDs: publicationHitIDs,
                            customLabels: [:],
                            config: publicationConfig,
                            baseName: title
                        )
                    } label: {
                        Label("600 DPI PNG", systemImage: "photo")
                    }
                    .controlSize(.small)
                    .seqSubtleGlassButton()

                    Button {
                        viewModel.copyPublicationDomainImage(
                            analyses: displayedAnalyses,
                            includedHitIDs: publicationHitIDs,
                            customLabels: [:],
                            config: publicationConfig
                        )
                    } label: {
                        Label(viewModel.t("复制图", "Copy"), systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                    .seqSubtleGlassButton()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .seqGlassBar(cornerRadius: 10)

            GeometryReader { geo in
                ScrollView([.vertical, .horizontal]) {
                    PublicationDomainCanvasView(
                        analyses: displayedAnalyses,
                        includedHitIDs: publicationHitIDs,
                        customLabels: [:],
                        config: publicationConfig,
                        canvasWidth: max(760, geo.size.width - 4)
                    )
                }
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                )
            }
            .frame(minHeight: 200, maxHeight: .infinity)
        }
    }

    private func applyAutoCurate() {
        var curated: Set<UUID> = []
        for a in analyses {
            curated.formUnion(InterProDomainCurator.autoCurate(analysis: a))
        }
        publicationHitIDs = curated
    }

    private func domainColor(for key: String) -> Color {
        let hex = InterProSVGExporter.colorHex(for: key)
        return Color(hexString: hex)
    }
}

// MARK: - 标尺与单条序列结构域轨道子视图

private struct DomainScaleRulerView: View {
    let maxLength: Int
    let unit: String

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let ticks = computeTicks(maxLen: maxLength)
            ZStack(alignment: .bottomLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 18))
                    p.addLine(to: CGPoint(x: w, y: 18))
                }
                .stroke(Color.secondary.opacity(0.4), lineWidth: 1)

                ForEach(ticks, id: \.self) { pos in
                    let frac = CGFloat(pos) / CGFloat(max(1, maxLength))
                    let x = min(w - 2, max(2, frac * w))
                    VStack(spacing: 1) {
                        Text(pos == ticks.last ? "\(pos) \(unit)" : "\(pos)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Rectangle()
                            .fill(Color.secondary.opacity(0.5))
                            .frame(width: 1, height: 5)
                    }
                    .position(x: x, y: 10)
                }
            }
        }
        .frame(height: 20)
    }

    private func computeTicks(maxLen: Int) -> [Int] {
        guard maxLen > 10 else { return [1, max(1, maxLen)] }
        let step = max(10, ((maxLen / 5) / 10) * 10)
        var arr: [Int] = [1]
        var cur = step
        while cur < maxLen - step / 3 {
            arr.append(cur)
            cur += step
        }
        arr.append(maxLen)
        return arr
    }
}

private struct DomainSequenceTrackRow: View {
    let analysis: InterProSequenceAnalysis
    let lanes: [[InterProDomainHit]]
    let maxLength: Int
    let selectedHitID: UUID?
    let onSelectHit: (InterProDomainHit) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(analysis.sequenceName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text("\(analysis.submittedLength) \(analysis.submittedType == "n" ? "bp" : "aa") · \(analysis.hits.count) hits")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 156, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                // 蛋白骨架条
                GeometryReader { geo in
                    let seqFrac = CGFloat(analysis.submittedLength) / CGFloat(max(1, maxLength))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.28))
                        .frame(width: max(4, geo.size.width * seqFrac), height: 6)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(height: 10)

                if lanes.isEmpty {
                    Text("No matching domains")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(Array(lanes.enumerated()), id: \.offset) { _, lane in
                        GeometryReader { geo in
                            let w = max(1, geo.size.width)
                            ZStack(alignment: .leading) {
                                ForEach(lane) { hit in
                                    let x1 = (CGFloat(max(0, hit.start - 1)) / CGFloat(max(1, maxLength))) * w
                                    let x2 = (CGFloat(min(maxLength, hit.end)) / CGFloat(max(1, maxLength))) * w
                                    let barW = max(8, x2 - x1)
                                    let isSelected = (selectedHitID == hit.id)
                                    let fill = Color(hexString: InterProSVGExporter.colorHex(for: hit.interProAccession ?? hit.library))

                                    Button {
                                        onSelectHit(hit)
                                    } label: {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(fill.opacity(isSelected ? 1.0 : 0.85))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                        .stroke(isSelected ? Color.primary : Color.black.opacity(0.18), lineWidth: isSelected ? 1.8 : 0.7)
                                                )
                                            if barW >= 44 {
                                                Text(hit.displayName)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 4)
                                            }
                                        }
                                        .frame(width: barW, height: 20)
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: x1)
                                    .help("\(hit.displayName) (\(hit.displayAccession), \(hit.library)) \(hit.start)–\(hit.end), E=\(hit.formattedEValue)")
                                }
                            }
                        }
                        .frame(height: 22)
                    }
                }
            }
            .padding(.trailing, 16)
        }
    }
}

private extension Color {
    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
