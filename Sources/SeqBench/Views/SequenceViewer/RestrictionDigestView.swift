import SwiftUI
import SeqBenchCore

private enum EnzymeFilterMode: String, CaseIterable, Identifiable {
    case allCutters
    case unique1x
    case double2x
    case nonCutters
    case blunt
    case fivePrime
    case threePrime
    case sixPlusBP
    case typeIIS

    var id: String { rawValue }

    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .allCutters: return lang.t("全部切点酶 (≥1)", "All Cutters (≥1)")
        case .unique1x: return lang.t("单切点酶 (1×)", "Unique Cutters (1×)")
        case .double2x: return lang.t("双切点酶 (2×)", "2× Cutters")
        case .nonCutters: return lang.t("无切点酶 (0×)", "Non-Cutters (0×)")
        case .blunt: return lang.t("平末端酶", "Blunt End")
        case .fivePrime: return lang.t("5' 粘性末端", "5' Overhang")
        case .threePrime: return lang.t("3' 粘性末端", "3' Overhang")
        case .sixPlusBP: return lang.t("6+ bp 识别位点", "6+ bp Recognition")
        case .typeIIS: return lang.t("Type IIS (Golden Gate)", "Type IIS (Golden Gate)")
        }
    }
}

/// NEB 限制性内切酶切点分析 + 多酶联合模拟酶切 + 虚拟琼脂糖电泳胶工作区
struct RestrictionDigestView: View {
    @ObservedObject var viewModel: AppViewModel
    let record: SequenceRecord
    var onJumpToRange: ((ClosedRange<Int>) -> Void)?

    @State private var topology: DNATopology = .linear
    @State private var filterMode: EnzymeFilterMode = .unique1x
    @State private var searchText: String = ""
    @State private var selectedEnzymeNames: Set<String> = []
    @State private var ladder: DNAStandardLadder = .kb1Plus
    @State private var agarosePercent: Double = 1.0
    @State private var darkLabStyle: Bool = true
    @State private var summaries: [EnzymeCutSummary] = []

    private var filteredSummaries: [EnzymeCutSummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return summaries.filter { item in
            let matchesFilter: Bool
            switch filterMode {
            case .allCutters: matchesFilter = item.cutCount >= 1
            case .unique1x: matchesFilter = item.cutCount == 1
            case .double2x: matchesFilter = item.cutCount == 2
            case .nonCutters: matchesFilter = item.cutCount == 0
            case .blunt: matchesFilter = item.cutCount >= 1 && item.enzyme.overhangType == .blunt
            case .fivePrime: matchesFilter = item.cutCount >= 1 && item.enzyme.overhangType == .fivePrime
            case .threePrime: matchesFilter = item.cutCount >= 1 && item.enzyme.overhangType == .threePrime
            case .sixPlusBP: matchesFilter = item.cutCount >= 1 && item.enzyme.recognitionSite.count >= 6
            case .typeIIS: matchesFilter = item.enzyme.isTypeIIS
            }
            guard matchesFilter else { return false }
            if q.isEmpty { return true }
            return item.enzyme.name.localizedCaseInsensitiveContains(q)
                || item.enzyme.recognitionSite.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedEnzymes: [RestrictionEnzyme] {
        summaries.map(\.enzyme).filter { selectedEnzymeNames.contains($0.name) }
    }

    private var combinedFragments: [DigestFragment] {
        RestrictionEngine.simulateDigest(
            sequence: record.rawSequence,
            selectedEnzymes: selectedEnzymes,
            topology: topology
        )
    }

    private var gelLanes: [VirtualGelLane] {
        var lanes: [VirtualGelLane] = [
            VirtualGelLane(
                id: "ladder",
                title: ladder.rawValue,
                fragments: ladder.bands.map(\.bp),
                brightBands: Set(ladder.bands.filter(\.isBright).map(\.bp)),
                isLadder: true
            ),
            VirtualGelLane(
                id: "uncut",
                title: viewModel.t("未切", "Uncut"),
                fragments: [max(1, record.ungappedLength)]
            )
        ]

        let chosen = selectedEnzymes
        if chosen.count >= 2 && chosen.count <= 4 {
            for enz in chosen {
                let singleFrags = RestrictionEngine.simulateDigest(
                    sequence: record.rawSequence,
                    selectedEnzymes: [enz],
                    topology: topology
                )
                lanes.append(VirtualGelLane(
                    id: "single_\(enz.name)",
                    title: enz.name,
                    fragments: singleFrags.map(\.length)
                ))
            }
        }
        if !chosen.isEmpty {
            let title = chosen.count == 1
                ? chosen[0].name
                : (chosen.count <= 2 ? chosen.map(\.name).joined(separator: "+") : viewModel.t("联合(\(chosen.count)酶)", "Digest(\(chosen.count))"))
            lanes.append(VirtualGelLane(
                id: "combined",
                title: title,
                fragments: combinedFragments.map(\.length)
            ))
        }
        return lanes
    }

    var body: some View {
        VStack(spacing: 12) {
            topControlsCard

            HSplitView {
                enzymeListPane
                    .frame(minWidth: 340, idealWidth: 420)
                gelAndFragmentsPane
                    .frame(minWidth: 420, idealWidth: 540)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            topology = record.description.localizedCaseInsensitiveContains("circular") ? .circular : .linear
            recomputeCuts()
        }
        .onChange(of: record.id) { _, _ in
            selectedEnzymeNames = []
            topology = record.description.localizedCaseInsensitiveContains("circular") ? .circular : .linear
            recomputeCuts()
        }
        .onChange(of: topology) { _, _ in
            recomputeCuts()
        }
    }

    private func recomputeCuts() {
        summaries = RestrictionEngine.findAllCuts(in: record.rawSequence, topology: topology)
    }

    // MARK: - 顶部控制卡片

    private var topControlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("", selection: $topology) {
                    ForEach(DNATopology.allCases) { topo in
                        Text(topo.localizedName(viewModel.language)).tag(topo)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Picker(viewModel.t("筛选", "Filter"), selection: $filterMode) {
                    ForEach(EnzymeFilterMode.allCases) { mode in
                        Text(mode.localizedName(viewModel.language)).tag(mode)
                    }
                }
                .frame(width: 190)

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(viewModel.t("搜索酶名或位点（如 EcoRI / GAATTC）", "Search enzyme or site (e.g. EcoRI)"), text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
                .frame(maxWidth: 260)

                Spacer()

                if !selectedEnzymeNames.isEmpty {
                    Button {
                        let hits = summaries
                            .filter { selectedEnzymeNames.contains($0.enzyme.name) }
                            .flatMap(\.hits)
                        let feats = hits.map { $0.toSequenceFeature() }
                        viewModel.importFeatures(feats, into: record.id, categoryLabel: viewModel.t("酶切位点", "restriction site"))
                    } label: {
                        Label(viewModel.t("写入切点注释", "Import Sites"), systemImage: "plus.circle")
                    }
                    .controlSize(.regular)
                }

                Menu {
                    Button(viewModel.t("导出全部切点表 (.tsv)...", "Export All Cut Sites (.tsv)...")) {
                        let tsv = RestrictionEngine.sitesToTSV(summaries, sequenceName: record.name)
                        viewModel.saveText(tsv, defaultName: "\(record.name)_restriction_sites.tsv", allowedExtensions: ["tsv"])
                    }
                    Button(viewModel.t("导出当前酶切片段表 (.tsv)...", "Export Digest Fragments (.tsv)...")) {
                        let tsv = RestrictionEngine.fragmentsToTSV(combinedFragments, sequenceName: record.name)
                        viewModel.saveText(tsv, defaultName: "\(record.name)_digest_fragments.tsv", allowedExtensions: ["tsv"])
                    }
                    Divider()
                    Button(viewModel.t("导出湿实验加样方案 20 µL (.md)...", "Export Bench Protocol 20 µL (.md)...")) {
                        let chosen = RestrictionEngine.standardEnzymes.filter { selectedEnzymeNames.contains($0.name) }
                        let proto = BenchProtocolGenerator.generateDigestProtocol(
                            sequenceName: record.name,
                            enzymes: chosen,
                            fragments: combinedFragments,
                            topology: topology,
                            totalVolumeUl: 20,
                            language: viewModel.language
                        )
                        viewModel.saveText(proto.markdown, defaultName: "\(record.name)_digest_protocol_20uL.md", allowedExtensions: ["md"])
                    }
                    Button(viewModel.t("导出湿实验加样方案 50 µL (.md)...", "Export Bench Protocol 50 µL (.md)...")) {
                        let chosen = RestrictionEngine.standardEnzymes.filter { selectedEnzymeNames.contains($0.name) }
                        let proto = BenchProtocolGenerator.generateDigestProtocol(
                            sequenceName: record.name,
                            enzymes: chosen,
                            fragments: combinedFragments,
                            topology: topology,
                            totalVolumeUl: 50,
                            language: viewModel.language
                        )
                        viewModel.saveText(proto.markdown, defaultName: "\(record.name)_digest_protocol_50uL.md", allowedExtensions: ["md"])
                    }
                } label: {
                    Label(viewModel.t("导出表", "Export TSV"), systemImage: "tablecells")
                }
                .controlSize(.regular)
            }

            // 已选联合酶切芯片条
            HStack(spacing: 6) {
                Text(viewModel.t("当前联合酶切：", "Active Digest:"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                if selectedEnzymes.isEmpty {
                    Text(viewModel.t("勾选左侧任意 1 种或多种内切酶，即可实时模拟单/双/多酶切与虚拟电泳", "Check 1 or more enzymes on the left to simulate single/double digest & virtual gel"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(selectedEnzymes) { enz in
                                HStack(spacing: 4) {
                                    Text(enz.name)
                                        .font(.caption.weight(.semibold))
                                    Button {
                                        selectedEnzymeNames.remove(enz.name)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption2)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    Button(viewModel.t("清空", "Clear")) {
                        selectedEnzymeNames.removeAll()
                    }
                    .controlSize(.mini)
                }
                Spacer(minLength: 4)
                Text(viewModel.t(
                    "内置 \(summaries.count) 种 NEB 酶 · 命中 \(filteredSummaries.count) 种",
                    "\(summaries.count) NEB enzymes · \(filteredSummaries.count) shown"
                ))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .seqContentCard(cornerRadius: 14)
    }

    // MARK: - 左侧内切酶与切点列表

    private var enzymeListPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(viewModel.t("内切酶列表（勾选加入模拟酶切）", "Enzymes (Check to Digest)"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if record.type == .rna {
                    Text(viewModel.t("RNA 按 cDNA (U→T) 扫描", "RNA scanned as cDNA (U→T)"))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            Divider()

            List(filteredSummaries) { item in
                let isSelected = selectedEnzymeNames.contains(item.enzyme.name)
                HStack(alignment: .top, spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { isSelected },
                        set: { checked in
                            if checked {
                                selectedEnzymeNames.insert(item.enzyme.name)
                            } else {
                                selectedEnzymeNames.remove(item.enzyme.name)
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.enzyme.name)
                                .font(.system(size: 13, weight: .semibold))
                            Text(item.enzyme.formattedSite)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if item.enzyme.isTypeIIS {
                                Text("IIS")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.purple.opacity(0.15), in: Capsule())
                                    .foregroundStyle(Color.purple)
                            }
                            Spacer()
                            Text("\(item.cutCount)×")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    (item.cutCount == 1 ? Color.green : (item.cutCount == 0 ? Color.secondary : Color.accentColor)).opacity(0.14),
                                    in: Capsule()
                                )
                                .foregroundStyle(item.cutCount == 1 ? .green : (item.cutCount == 0 ? .secondary : .accentColor))
                        }

                        if !item.hits.isEmpty {
                            HStack(spacing: 4) {
                                Text(item.enzyme.overhangType.localizedName(viewModel.language))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("·")
                                    .foregroundStyle(.secondary)
                                ForEach(item.hits.prefix(6)) { hit in
                                    Button("\(hit.cutPosition)") {
                                        onJumpToRange?(hit.start...max(hit.start, hit.end))
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption2.monospacedDigit())
                                }
                                if item.hits.count > 6 {
                                    Text("+\(item.hits.count - 6)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .listStyle(.plain)
        }
        .seqContentCard(cornerRadius: 14)
    }

    // MARK: - 右侧虚拟琼脂糖电泳胶 + 酶切片段表

    private var gelAndFragmentsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 虚拟电泳胶卡片
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(viewModel.t("虚拟琼脂糖凝胶电泳", "Virtual Agarose Gel"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()

                        Picker("", selection: $ladder) {
                            ForEach(DNAStandardLadder.allCases) { l in
                                Text(l.rawValue).tag(l)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 96)
                        .controlSize(.small)

                        Picker("", selection: $agarosePercent) {
                            Text("0.8%").tag(0.8)
                            Text("1.0%").tag(1.0)
                            Text("1.5%").tag(1.5)
                            Text("2.0%").tag(2.0)
                        }
                        .labelsHidden()
                        .frame(width: 72)
                        .controlSize(.small)

                        Toggle(viewModel.t("荧光暗胶", "Dark Gel"), isOn: $darkLabStyle)
                            .controlSize(.small)

                        Menu {
                            Button(viewModel.t("导出矢量 PDF...", "Export Vector PDF...")) {
                                let data = MolecularPlotRenderer.virtualGelPDF(
                                    lanes: gelLanes, agarosePercent: agarosePercent,
                                    ladder: ladder, darkLabStyle: darkLabStyle
                                )
                                viewModel.saveData(data, defaultName: "\(record.name)_virtual_gel.pdf", allowedExtensions: ["pdf"])
                            }
                            Button(viewModel.t("导出矢量 SVG...", "Export Vector SVG...")) {
                                let svg = MolecularPlotRenderer.virtualGelSVG(
                                    lanes: gelLanes, agarosePercent: agarosePercent,
                                    ladder: ladder, darkLabStyle: darkLabStyle
                                )
                                viewModel.saveText(svg, defaultName: "\(record.name)_virtual_gel.svg", allowedExtensions: ["svg"])
                            }
                            Button(viewModel.t("导出高清 PNG (4x)...", "Export High-DPI PNG (4x)...")) {
                                if let png = MolecularPlotRenderer.virtualGelPNG(
                                    lanes: gelLanes, agarosePercent: agarosePercent,
                                    ladder: ladder, darkLabStyle: darkLabStyle
                                ) {
                                    viewModel.saveData(png, defaultName: "\(record.name)_virtual_gel.png", allowedExtensions: ["png"])
                                }
                            }
                        } label: {
                            Label(viewModel.t("导出胶图", "Export Gel"), systemImage: "square.and.arrow.up")
                        }
                        .controlSize(.small)
                    }

                    PlotCanvasHost { ctx, size in
                        MolecularPlotRenderer.drawVirtualGel(
                            in: ctx, size: size, lanes: gelLanes,
                            agarosePercent: agarosePercent, ladder: ladder, darkLabStyle: darkLabStyle
                        )
                    }
                    .frame(height: 310)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(14)
                .seqContentCard(cornerRadius: 14)

                // 酶切片段长度明细表
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(viewModel.t(
                            "模拟酶切片段明细（共 \(combinedFragments.count) 条，按长度降序）",
                            "Digest Fragments (\(combinedFragments.count) total, sorted by size)"
                        ))
                        .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Text(viewModel.t(
                            "总长：\(combinedFragments.reduce(0) { $0 + $1.length }) bp",
                            "Total: \(combinedFragments.reduce(0) { $0 + $1.length }) bp"
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("#").frame(width: 28, alignment: .leading)
                        Text(viewModel.t("片段长度", "Length")).frame(width: 82, alignment: .trailing)
                        Text(viewModel.t("坐标区间", "Range")).frame(width: 120, alignment: .leading)
                        Text(viewModel.t("左端 → 右端", "Left → Right")).frame(maxWidth: .infinity, alignment: .leading)
                        Text("GC%").frame(width: 56, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)

                    Divider()

                    ForEach(combinedFragments) { frag in
                        Button {
                            if !frag.wrapsOrigin {
                                onJumpToRange?(frag.start...frag.end)
                            } else {
                                onJumpToRange?(frag.start...record.ungappedLength)
                            }
                        } label: {
                            HStack {
                                Text("\(frag.index)").frame(width: 28, alignment: .leading)
                                Text("\(frag.length) bp")
                                    .fontWeight(.semibold)
                                    .frame(width: 82, alignment: .trailing)
                                Text(frag.wrapsOrigin ? "\(frag.start)→\(frag.end) ↻" : "\(frag.start)–\(frag.end)")
                                    .frame(width: 120, alignment: .leading)
                                Text("\(frag.leftEnzyme) → \(frag.rightEnzyme)")
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(String(format: "%.1f%%", frag.gcPercent))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 56, alignment: .trailing)
                            }
                            .font(.system(size: 12).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .seqContentCard(cornerRadius: 14)
            }
            .padding(.leading, 8)
        }
    }
}
