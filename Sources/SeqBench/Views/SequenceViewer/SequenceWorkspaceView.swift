import SwiftUI
import SeqBenchCore

private extension TranslationOverlayMode {
    func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .none: return lang.t("关闭翻译", "Off")
        case .frame1: return lang.t("+1 阅读框", "+1 Frame")
        case .threeFrames: return lang.t("正链 3 框 (+1/+2/+3)", "+1, +2, +3 Frames")
        case .sixFrames: return lang.t("正负 6 框全部显示", "All 6 Frames")
        }
    }
}

/// 单序列查看与实时翻译工作区（Liquid Glass 浮空控制栏）
struct SequenceWorkspaceView: View {
    @ObservedObject var viewModel: AppViewModel
    let record: SequenceRecord

    @State private var config = SequenceViewConfig()
    @State private var selectionRange: ClosedRange<Int>?
    @State private var searchQuery: String = ""
    @State private var supportIUPAC: Bool = true
    @State private var searchRevComp: Bool = true
    @State private var searchHits: [SearchHit] = []
    @State private var activeHitIndex: Int = 0
    @State private var scrollToPosition: Int?
    @State private var minORFLength: Int = 30
    @State private var orfs: [ORFRange] = []

    var body: some View {
        SequenceCanvasView(
            record: record,
            config: config,
            searchHits: searchHits,
            activeHitIndex: activeHitIndex,
            selectionRange: $selectionRange,
            scrollToPosition: scrollToPosition
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text(viewModel.t("行长：", "Line:"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $config.lineLength) {
                        Text("60").tag(60)
                        Text("80").tag(80)
                        Text("100").tag(100)
                        Text("120").tag(120)
                    }
                    .labelsHidden()
                    .frame(width: 66)
                }

                if record.type.isNucleic {
                    Picker(viewModel.t("翻译轨", "Translation"), selection: $config.translationMode) {
                        ForEach(TranslationOverlayMode.allCases) { mode in
                            Text(mode.localizedName(viewModel.language)).tag(mode)
                        }
                    }
                    .frame(width: 195)
                }

                Divider().frame(height: 16)

                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(viewModel.t("搜索序列或坐标（如 ATG 或 120）", "Motif or pos (e.g. ATG or 120)"), text: $searchQuery)
                        .textFieldStyle(.plain)
                        .frame(width: 200)
                        .onSubmit { runSearchOrJump() }
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            searchHits = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

                if !searchHits.isEmpty {
                    Text("\(activeHitIndex + 1)/\(searchHits.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button { stepHit(-1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless)
                    Button { stepHit(1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless)
                }

                Spacer()

                if record.type.isNucleic {
                    Menu(viewModel.t("翻译导出", "Translate")) {
                        ForEach([1, 2, 3, -1, -2, -3], id: \.self) { frame in
                            let tag = frame > 0 ? "+\(frame)" : "\(frame)"
                            Button(viewModel.t("阅读框 \(tag) → 生成新蛋白序列", "Frame \(tag) → New Protein")) {
                                viewModel.createTranslatedProtein(of: record.id, frame: frame, table: config.geneticCode)
                            }
                        }
                    }
                    .controlSize(.regular)
                }

                Button {
                    viewModel.openAlignmentDialog()
                } label: {
                    Label(viewModel.t("多序列比对...", "Align..."), systemImage: "text.alignleft")
                }
                .controlSize(.regular)
                .disabled(viewModel.sequences.count < 2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .seqGlassBar(cornerRadius: 13)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                Text("\(record.name) (\(record.type.localizedName(viewModel.language)), \(record.ungappedLength) \(record.type.unitLabel))")
                    .font(.system(size: 13, weight: .semibold))
                if let gc = record.gcContent {
                    Text(String(format: "GC: %.1f%%", gc * 100))
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let range = selectionRange {
                    let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
                    let subRec = SequenceRecord(name: "sel", rawSequence: sub, type: record.type)
                    Divider().frame(height: 12)
                    Text(viewModel.t(
                        "已选：\(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))",
                        "Selected: \(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))"
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.accentColor)
                    if let subGC = subRec.gcContent {
                        Text(String(format: "GC: %.1f%%", subGC * 100))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Button(viewModel.t("复制序列", "Copy Seq")) {
                        viewModel.copyToPasteboard(sub)
                    }
                    .controlSize(.mini)
                    if record.type.isNucleic {
                        Button(viewModel.t("复制反向互补", "Copy RevComp")) {
                            viewModel.copyToPasteboard(TranslationEngine.reverseComplement(sub))
                        }
                        .controlSize(.mini)
                        Button(viewModel.t("复制翻译 (+1)", "Copy AA (+1)")) {
                            viewModel.copyToPasteboard(TranslationEngine.translateString(sub, frame: 1, table: config.geneticCode))
                        }
                        .controlSize(.mini)
                    }
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .seqGlassCapsule()
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .inspector(isPresented: $viewModel.showInspector) {
            inspectorContent
                .inspectorColumnWidth(min: 240, ideal: 270, max: 340)
        }
        .onAppear { recomputeORFs() }
        .onChange(of: record.id) { _, _ in
            selectionRange = nil
            searchHits = []
            recomputeORFs()
        }
        .onChange(of: config.geneticCode) { _, _ in recomputeORFs() }
        .onChange(of: minORFLength) { _, _ in recomputeORFs() }
    }

    private var inspectorContent: some View {
        Form {
            Section(viewModel.t("序列信息", "Sequence Info")) {
                LabeledContent(viewModel.t("名称", "Name"), value: record.name)
                LabeledContent(viewModel.t("类型", "Type"), value: record.type.localizedName(viewModel.language))
                LabeledContent(viewModel.t("长度", "Length"), value: "\(record.ungappedLength) \(record.type.unitLabel)")
                if let gc = record.gcContent {
                    LabeledContent(viewModel.t("GC 含量", "GC Content"), value: String(format: "%.2f%%", gc * 100))
                }
                if !record.description.isEmpty {
                    Text(record.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(viewModel.t("显示设置", "Display")) {
                Stepper(viewModel.t("每行字符：\(config.lineLength)", "Chars / Line: \(config.lineLength)"), value: $config.lineLength, in: 30...240, step: 10)
                Slider(value: $config.fontSize, in: 9...20, step: 1) {
                    Text(viewModel.t("字号 (\(Int(config.fontSize)) pt)", "Font Size (\(Int(config.fontSize)) pt)"))
                }
                Toggle(viewModel.t("每 10 位分组留白", "Group by 10"), isOn: $config.groupByTen)
                Toggle(viewModel.t("碱基 / 残基着色", "Color Residues"), isOn: $config.colorBases)
                if record.type.isNucleic {
                    Toggle(viewModel.t("显示互补链", "Show Complement Strand"), isOn: $config.showComplement)
                }
            }

            if record.type.isNucleic {
                Section(viewModel.t("翻译与 ORF", "Translation & ORFs")) {
                    Picker(viewModel.t("遗传密码子表", "Genetic Code"), selection: $config.geneticCode) {
                        ForEach(GeneticCodeTable.allCases) { table in
                            Text(table.localizedName(viewModel.language)).tag(table)
                        }
                    }
                    Stepper(viewModel.t("最小 ORF：\(minORFLength) aa", "Min ORF: \(minORFLength) aa"), value: $minORFLength, in: 10...300, step: 10)

                    if orfs.isEmpty {
                        Text(viewModel.t("未找到长度 ≥ \(minORFLength) aa 的 ORF。", "No ORFs ≥ \(minORFLength) aa found."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(orfs.prefix(15)) { orf in
                            Button {
                                selectionRange = orf.start...orf.end
                                scrollToPosition = orf.start
                            } label: {
                                HStack {
                                    Text(viewModel.t("框 \(orf.frameLabel)", "Frame \(orf.frameLabel)"))
                                        .font(.caption.monospaced().bold())
                                        .foregroundStyle(Color.accentColor)
                                    Text("\(orf.start)–\(orf.end)")
                                        .font(.caption.monospacedDigit())
                                    Spacer()
                                    Text("\(orf.aaLength) aa")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !record.features.isEmpty {
                Section(viewModel.t("特征注释 (\(record.features.count))", "Features (\(record.features.count))")) {
                    ForEach(record.features) { feat in
                        Button {
                            selectionRange = feat.start...feat.end
                            scrollToPosition = feat.start
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(feat.label)
                                        .font(.caption.bold())
                                    Spacer()
                                    Text(feat.type)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(feat.start)–\(feat.end) (\(feat.strand > 0 ? "+" : "-"))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func recomputeORFs() {
        guard record.type.isNucleic else {
            orfs = []
            return
        }
        orfs = TranslationEngine.findORFs(
            record.rawSequence,
            minAminoAcids: minORFLength,
            bothStrands: true,
            table: config.geneticCode
        )
    }

    private func runSearchOrJump() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchHits = []
            return
        }
        if let pos = Int(trimmed) {
            let clamped = min(record.length, max(1, pos))
            selectionRange = clamped...clamped
            scrollToPosition = clamped
            searchHits = []
            return
        }
        if trimmed.contains("..") {
            let parts = trimmed.components(separatedBy: "..")
            if parts.count == 2, let s = Int(parts[0]), let e = Int(parts[1]) {
                let lo = min(record.length, max(1, min(s, e)))
                let hi = min(record.length, max(1, max(s, e)))
                selectionRange = lo...hi
                scrollToPosition = lo
                searchHits = []
                return
            }
        }

        let hits = TranslationEngine.search(
            in: record.rawSequence,
            query: trimmed,
            isNucleic: record.type.isNucleic,
            supportIUPAC: supportIUPAC,
            searchReverseComplement: searchRevComp
        )
        searchHits = hits
        activeHitIndex = 0
        if let first = hits.first {
            selectionRange = first.start...first.end
            scrollToPosition = first.start
        }
    }

    private func stepHit(_ delta: Int) {
        guard !searchHits.isEmpty else { return }
        activeHitIndex = (activeHitIndex + delta + searchHits.count) % searchHits.count
        let hit = searchHits[activeHitIndex]
        selectionRange = hit.start...hit.end
        scrollToPosition = hit.start
    }
}
