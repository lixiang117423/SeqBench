import SwiftUI
import SeqBenchCore

private enum PrimerToolMode: Int, CaseIterable, Identifiable {
    case design = 0
    case check = 1

    var id: Int { rawValue }
}

/// 纯 Swift 热力学 PCR / RT-qPCR 引物设计与实时校验工作区
struct PrimerDesignView: View {
    @ObservedObject var viewModel: AppViewModel
    let record: SequenceRecord
    var onJumpToRange: ((ClosedRange<Int>) -> Void)?

    @State private var mode: PrimerToolMode = .design
    @State private var preset: PrimerPreset = .standardPCR
    @State private var params: PrimerDesignParameters = PrimerDesignParameters()
    @State private var targetStartText: String = ""
    @State private var targetEndText: String = ""
    @State private var showSaltSettings: Bool = false

    @State private var designedPairs: [PrimerPairCandidate] = []
    @State private var selectedPairID: UUID?
    @State private var hasRunDesign: Bool = false

    // 校验模式输入
    @State private var checkFwdSeq: String = ""
    @State private var checkRevSeq: String = ""

    private var selectedPair: PrimerPairCandidate? {
        designedPairs.first(where: { $0.id == selectedPairID }) ?? designedPairs.first
    }

    var body: some View {
        VStack(spacing: 12) {
            // 顶部模式切换栏
            HStack(spacing: 12) {
                Picker("", selection: $mode) {
                    Text(viewModel.t("自动设计引物对", "Design Primer Pairs")).tag(PrimerToolMode.design)
                    Text(viewModel.t("校验已有引物", "Check Existing Primers")).tag(PrimerToolMode.check)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer()

                Button {
                    showSaltSettings.toggle()
                } label: {
                    Label(
                        String(format: "Na⁺ %.0f mM · Mg²⁺ %.1f mM · %.0f nM",
                               params.conditions.monovalentMM, params.conditions.magnesiumMM, params.conditions.primerConcNM),
                        systemImage: "slider.horizontal.3"
                    )
                }
                .controlSize(.regular)
                .popover(isPresented: $showSaltSettings) {
                    saltConditionsPopover
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .seqContentCard(cornerRadius: 12)

            if mode == .design {
                designModeBody
            } else {
                checkModeBody
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            applyPreset(.standardPCR)
            consumePendingTargetIfNeeded()
        }
        .onChange(of: record.id) { _, _ in
            designedPairs = []
            selectedPairID = nil
            hasRunDesign = false
            applyPreset(preset)
        }
        .onChange(of: viewModel.pendingPrimerTargetRange) { _, _ in
            consumePendingTargetIfNeeded()
        }
    }

    private func consumePendingTargetIfNeeded() {
        if let pending = viewModel.pendingPrimerTargetRange {
            mode = .design
            targetStartText = "\(pending.lowerBound)"
            targetEndText = "\(pending.upperBound)"
            let span = pending.upperBound - pending.lowerBound + 1
            if span > params.productSizeMax {
                params.productSizeMax = min(record.ungappedLength, span + 200)
                params.productSizeMin = max(80, span)
            }
            viewModel.pendingPrimerTargetRange = nil
            runDesign()
        }
    }

    private func applyPreset(_ newPreset: PrimerPreset) {
        preset = newPreset
        let oldCond = params.conditions
        var next = PrimerDesignParameters.preset(newPreset, sequenceLength: max(100, record.ungappedLength))
        next.conditions = oldCond
        params = next
    }

    private func runDesign() {
        var runParams = params
        if let s = Int(targetStartText.trimmingCharacters(in: .whitespaces)),
           let e = Int(targetEndText.trimmingCharacters(in: .whitespaces)),
           s >= 1, e >= 1 {
            runParams.targetStart = min(s, e)
            runParams.targetEnd = max(s, e)
        } else {
            runParams.targetStart = nil
            runParams.targetEnd = nil
        }

        let results = PrimerDesignEngine.designPairs(template: record.rawSequence, params: runParams)
        designedPairs = results
        selectedPairID = results.first?.id
        hasRunDesign = true
    }

    // MARK: - 盐浓度弹窗

    private var saltConditionsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(viewModel.t("热力学反应条件（SantaLucia 1998 + Owczarzy）", "Thermodynamic Conditions (SantaLucia + Owczarzy)"))
                .font(.system(size: 13, weight: .semibold))
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("[Na⁺ + K⁺] (mM)")
                    TextField("50", value: $params.conditions.monovalentMM, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 72)
                }
                GridRow {
                    Text("[Mg²⁺] (mM)")
                    TextField("1.5", value: $params.conditions.magnesiumMM, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 72)
                }
                GridRow {
                    Text("[dNTP] (mM)")
                    TextField("0.2", value: $params.conditions.dntpMM, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 72)
                }
                GridRow {
                    Text(viewModel.t("引物浓度 (nM)", "Primer (nM)"))
                    TextField("250", value: $params.conditions.primerConcNM, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 72)
                }
            }
            .font(.caption)
            Button(viewModel.t("恢复标准 PCR 默认值", "Reset Standard PCR Defaults")) {
                params.conditions = PrimerReactionConditions()
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 310)
    }

    // MARK: - 模式 1：自动设计引物对

    private var designModeBody: some View {
        VStack(spacing: 12) {
            // 参数配置卡片
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker(viewModel.t("预设", "Preset"), selection: Binding(
                        get: { preset },
                        set: { applyPreset($0) }
                    )) {
                        ForEach(PrimerPreset.allCases) { p in
                            Text(p.localizedName(viewModel.language)).tag(p)
                        }
                    }
                    .frame(width: 240)

                    Divider().frame(height: 16)

                    Text(viewModel.t("目标区间：", "Target:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(viewModel.t("起点", "Start"), text: $targetStartText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)
                    Text("–")
                    TextField(viewModel.t("终点", "End"), text: $targetEndText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)

                    if let sel = viewModel.sequenceSelectionRange {
                        Button(viewModel.t("填入当前选区 (\(sel.lowerBound)–\(sel.upperBound))", "Use Selection")) {
                            targetStartText = "\(sel.lowerBound)"
                            targetEndText = "\(sel.upperBound)"
                        }
                        .controlSize(.small)
                    }
                    if !targetStartText.isEmpty || !targetEndText.isEmpty {
                        Button(viewModel.t("清空", "Clear")) {
                            targetStartText = ""
                            targetEndText = ""
                        }
                        .controlSize(.small)
                    }

                    Spacer()

                    Button {
                        runDesign()
                    } label: {
                        Label(viewModel.t("开始设计引物", "Design Primers"), systemImage: "wand.and.stars")
                    }
                    .seqProminentGlassButton()
                    .controlSize(.regular)
                }

                HStack(spacing: 14) {
                    HStack(spacing: 4) {
                        Text(viewModel.t("产物 (bp):", "Product:"))
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("Min", value: $params.productSizeMin, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 56)
                        Text("–")
                        TextField("Max", value: $params.productSizeMax, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 56)
                    }

                    HStack(spacing: 4) {
                        Text(viewModel.t("引物长 (nt):", "Len:"))
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("18", value: $params.primerLenMin, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 44)
                        Text("–")
                        TextField("25", value: $params.primerLenMax, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 44)
                    }

                    HStack(spacing: 4) {
                        Text("Tm (°C):")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("57", value: $params.tmMin, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 46)
                        Text("–")
                        TextField("63", value: $params.tmMax, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 46)
                        Text("Δ≤")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("2", value: $params.maxTmDiff, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 40)
                    }

                    Toggle(viewModel.t("强制 3' GC 夹", "3' GC Clamp"), isOn: $params.require3PrimeGCClamp)
                        .controlSize(.small)

                    Spacer()
                }
            }
            .padding(12)
            .seqContentCard(cornerRadius: 14)

            // 结果区
            if designedPairs.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: hasRunDesign ? "exclamationmark.triangle" : "eyedropper.halffull")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                    Text(hasRunDesign
                         ? viewModel.t("当前参数下未找到满足条件的引物对，建议放宽 Tm / 产物长度范围后重试。", "No primer pairs matched current constraints. Try widening Tm or product size range.")
                         : viewModel.t("点击「开始设计引物」，纯本地即时计算最优 PCR / RT-qPCR 引物对。", "Click 'Design Primers' for instant local thermodynamic primer design."))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .seqContentCard(cornerRadius: 14)
            } else {
                HSplitView {
                    // 左：候选引物对排行
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(viewModel.t("候选引物对 (\(designedPairs.count))", "Candidate Pairs (\(designedPairs.count))"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button {
                                if let pair = designedPairs.first(where: { $0.id == selectedPairID }) ?? designedPairs.first {
                                    let proto = BenchProtocolGenerator.generatePCRProtocol(
                                        sequenceName: record.name,
                                        pair: pair,
                                        totalVolumeUl: 20,
                                        language: viewModel.language
                                    )
                                    viewModel.saveText(proto.markdown, defaultName: "\(record.name)_pcr_protocol_20uL.md", allowedExtensions: ["md"])
                                }
                            } label: {
                                Label(viewModel.t("加样方案 (.md)", "Bench Protocol"), systemImage: "testtube.2")
                            }
                            .controlSize(.small)
                            .disabled(designedPairs.isEmpty)

                            Button {
                                let tsv = PrimerDesignEngine.pairsToTSV(designedPairs, sequenceName: record.name)
                                viewModel.saveText(tsv, defaultName: "\(record.name)_primers.tsv", allowedExtensions: ["tsv"])
                            } label: {
                                Label(viewModel.t("导出全部 TSV", "Export TSV"), systemImage: "tablecells")
                            }
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 10)

                        Divider()

                        List(designedPairs, selection: $selectedPairID) { pair in
                            HStack(spacing: 8) {
                                Text("#\(pair.rank)")
                                    .font(.caption.monospacedDigit().bold())
                                    .frame(width: 24)
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("\(pair.productLength) bp")
                                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        Text("(\(pair.forwardStart)–\(pair.reverseEnd))")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(String(format: "ΔTm %.1f°C", pair.tmDifference))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(pair.tmDifference <= 1.0 ? .green : .secondary)
                                    }
                                    HStack(spacing: 8) {
                                        Text(String(format: "F: %.1f°C · R: %.1f°C", pair.forward.tmCelsius, pair.reverse.tmCelsius))
                                        if pair.offTargetRiskCount > 0 {
                                            Text(viewModel.t("非特异风险:\(pair.offTargetRiskCount)", "Off-target:\(pair.offTargetRiskCount)"))
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                            .tag(pair.id)
                        }
                        .listStyle(.plain)
                    }
                    .frame(minWidth: 270, idealWidth: 320)
                    .seqContentCard(cornerRadius: 14)

                    // 右：选中引物对详情与二级结构图
                    if let pair = selectedPair {
                        ScrollView {
                            pairDetailCard(pair)
                                .padding(.leading, 8)
                        }
                        .frame(minWidth: 420)
                    }
                }
            }
        }
    }

    private func pairDetailCard(_ pair: PrimerPairCandidate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(viewModel.t(
                    "引物对 #\(pair.rank) · 扩增产物 \(pair.productLength) bp (GC \(String(format: "%.1f%%", pair.productGCPercent)))",
                    "Pair #\(pair.rank) · Amplicon \(pair.productLength) bp (GC \(String(format: "%.1f%%", pair.productGCPercent)))"
                ))
                .font(.system(size: 14, weight: .semibold))
                Spacer()

                Button {
                    onJumpToRange?(pair.forwardStart...pair.reverseEnd)
                } label: {
                    Label(viewModel.t("定位产物", "Jump"), systemImage: "scope")
                }
                .controlSize(.small)

                Button {
                    let feats = PrimerDesignEngine.pairToFeatures(pair, labelPrefix: record.name)
                    viewModel.importFeatures(feats, into: record.id, categoryLabel: viewModel.t("引物", "primer"))
                } label: {
                    Label(viewModel.t("写入注释", "Add Features"), systemImage: "plus.circle")
                }
                .controlSize(.small)

                Button {
                    viewModel.copyToPasteboard(PrimerDesignEngine.pairOrderText(pair, baseName: record.name))
                    viewModel.showToast(viewModel.t("已复制合成订单格式", "Copied primer order text"))
                } label: {
                    Label(viewModel.t("复制引物对", "Copy Pair"), systemImage: "doc.on.doc")
                }
                .controlSize(.small)
            }

            singlePrimerCard(
                title: viewModel.t("正向引物 Forward (+)", "Forward Primer (+)"),
                coordText: "\(pair.forwardStart)–\(pair.forwardEnd)",
                metrics: pair.forward
            )

            singlePrimerCard(
                title: viewModel.t("反向引物 Reverse (−)", "Reverse Primer (−)"),
                coordText: "\(pair.reverseStart)–\(pair.reverseEnd)",
                metrics: pair.reverse
            )

            // 异源二聚体诊断
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(viewModel.t("引物间异源二聚体 (Hetero-Dimer)", "Primer Hetero-Dimer"))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if let hd = pair.heteroDimer {
                        Text(String(format: "ΔG = %.2f kcal/mol", hd.deltaG))
                            .font(.caption.monospacedDigit().bold())
                            .foregroundStyle(hd.deltaG < -6.0 ? .orange : .green)
                    } else {
                        Text(viewModel.t("无显著二聚体 (良好)", "No significant dimer (Good)"))
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                if let hd = pair.heteroDimer {
                    Text(hd.asciiDiagram)
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .seqContentCard(cornerRadius: 12)
        }
        .padding(14)
        .seqContentCard(cornerRadius: 14)
    }

    // MARK: - 模式 2：校验已有引物

    private var checkModeBody: some View {
        let fwdMetrics = PrimerThermodynamics.analyzePrimer(checkFwdSeq, conditions: params.conditions)
        let revMetrics = PrimerThermodynamics.analyzePrimer(checkRevSeq, conditions: params.conditions)
        let hetero = (!fwdMetrics.sequence.isEmpty && !revMetrics.sequence.isEmpty)
            ? PrimerThermodynamics.predictDimer(seqA: fwdMetrics.sequence, seqB: revMetrics.sequence)
            : nil
        let fwdHits = fwdMetrics.length >= 8 ? PrimerThermodynamics.findBindingSites(primer: fwdMetrics.sequence, in: record.rawSequence, maxMismatches: 2) : []
        let revHits = revMetrics.length >= 8 ? PrimerThermodynamics.findBindingSites(primer: revMetrics.sequence, in: record.rawSequence, maxMismatches: 2) : []

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text(viewModel.t("正向引物 (5'→3')：", "Forward (5'→3'):"))
                            .font(.caption.weight(.semibold))
                            .frame(width: 115, alignment: .leading)
                        TextField("e.g. ATGGCTAGCAAAGGAGAAGA", text: $checkFwdSeq)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                    }
                    HStack(spacing: 10) {
                        Text(viewModel.t("反向引物 (5'→3')：", "Reverse (5'→3'):"))
                            .font(.caption.weight(.semibold))
                            .frame(width: 115, alignment: .leading)
                        TextField(viewModel.t("可选：输入反向引物以校验配对与产物长度", "Optional reverse primer for dimer & amplicon check"), text: $checkRevSeq)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13, design: .monospaced))
                    }
                }
                .padding(14)
                .seqContentCard(cornerRadius: 14)

                if fwdMetrics.length > 0 {
                    singlePrimerCard(
                        title: viewModel.t("正向引物评估", "Forward Primer Evaluation"),
                        coordText: fwdHits.first.map { "\($0.start)–\($0.end) (\($0.strand > 0 ? "+" : "-"), \($0.mismatches) mm)" } ?? viewModel.t("当前模板未匹配", "No template match"),
                        metrics: fwdMetrics
                    )
                }

                if revMetrics.length > 0 {
                    singlePrimerCard(
                        title: viewModel.t("反向引物评估", "Reverse Primer Evaluation"),
                        coordText: revHits.first.map { "\($0.start)–\($0.end) (\($0.strand > 0 ? "+" : "-"), \($0.mismatches) mm)" } ?? viewModel.t("当前模板未匹配", "No template match"),
                        metrics: revMetrics
                    )
                }

                if fwdMetrics.length > 0 && revMetrics.length > 0 {
                    let tmDiff = abs(fwdMetrics.tmCelsius - revMetrics.tmCelsius)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(viewModel.t("配对综合评估与模板扩增预测", "Pair Compatibility & Template Amplicon"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            Text(String(format: "ΔTm = %.2f °C", tmDiff))
                                .font(.caption.monospacedDigit().bold())
                                .foregroundStyle(tmDiff <= 2.0 ? .green : .orange)
                        }

                        if let fHit = fwdHits.first(where: { $0.strand == 1 }),
                           let rHit = revHits.first(where: { $0.strand == -1 && rHitValid(fHit, $0) }) {
                            let ampLen = rHit.end - fHit.start + 1
                            HStack {
                                Text(viewModel.t(
                                    "预测扩增产物：\(ampLen) bp（\(fHit.start)–\(rHit.end)）",
                                    "Predicted Amplicon: \(ampLen) bp (\(fHit.start)–\(rHit.end))"
                                ))
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.green)
                                Spacer()
                                Button(viewModel.t("在序列中定位", "Jump to Amplicon")) {
                                    onJumpToRange?(fHit.start...rHit.end)
                                }
                                .controlSize(.small)
                            }
                        } else {
                            Text(viewModel.t(
                                "在当前序列上未检测到相向结合的 F(+)/R(−) 位点组合。",
                                "No convergent F(+)/R(−) binding pair found on the current sequence."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        if let hd = hetero {
                            Text(String(format: "Hetero-Dimer ΔG = %.2f kcal/mol", hd.deltaG))
                                .font(.caption.monospacedDigit().bold())
                                .foregroundStyle(hd.deltaG < -6.0 ? .orange : .secondary)
                            Text(hd.asciiDiagram)
                                .font(.system(size: 11.5, design: .monospaced))
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                .textSelection(.enabled)
                        }
                    }
                    .padding(14)
                    .seqContentCard(cornerRadius: 14)
                }
            }
        }
    }

    private func rHitValid(_ f: PrimerBindingHit, _ r: PrimerBindingHit) -> Bool {
        r.start > f.end
    }

    // MARK: - 单条引物详情卡片

    private func singlePrimerCard(title: String, coordText: String, metrics: PrimerMetrics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(coordText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    viewModel.copyToPasteboard(metrics.sequence)
                    viewModel.showToast(viewModel.t("已复制引物序列", "Copied primer sequence"))
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
            }

            Text("5'- \(metrics.sequence) -3'")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .textSelection(.enabled)

            HStack(spacing: 14) {
                statChip("Len", "\(metrics.length) nt")
                statChip("Tm", String(format: "%.1f °C", metrics.tmCelsius))
                statChip("GC", String(format: "%.1f%%", metrics.gcPercent))
                statChip("3' Clamp", "\(metrics.gcClamp3PrimeCount)/5")
                statChip("3' ΔG", String(format: "%.1f", metrics.endStability3PrimeDG))
                statChip("Poly-X", "\(metrics.maxHomopolymer)")
            }

            if !metrics.warnings.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text(metrics.warnings.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if let hp = metrics.hairpin {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "Hairpin ΔG = %.2f kcal/mol", hp.deltaG))
                        .font(.caption2.monospacedDigit().bold())
                        .foregroundStyle(hp.deltaG < -3.0 ? .orange : .secondary)
                    Text(hp.asciiDiagram)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
            }

            if let sd = metrics.selfDimer {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "Self-Dimer ΔG = %.2f kcal/mol", sd.deltaG))
                        .font(.caption2.monospacedDigit().bold())
                        .foregroundStyle(sd.deltaG < -6.0 ? .orange : .secondary)
                    Text(sd.asciiDiagram)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(12)
        .seqContentCard(cornerRadius: 12)
    }

    private func statChip(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.monospacedDigit().weight(.semibold))
        }
    }
}
