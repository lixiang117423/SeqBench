import AppKit
import SwiftUI
import SeqBenchCore

/// 仿 NCBI 网页标准布局的 BLAST 结果展示视图（Graphic Summary 彩色得分条 + Descriptions 命中表 + Alignments 逐残基成对比对）
struct BlastResultsView: View {
    @ObservedObject var viewModel: AppViewModel
    let report: BlastReport?
    let onRunAgain: () -> Void
    let onJumpToQueryRange: ((UUID, ClosedRange<Int>) -> Void)?

    @State private var selectedQueryIndex: Int = 0
    @State private var activeTab: Int = 0 // 0: Graphic Summary, 1: Descriptions, 2: Alignments
    @State private var filterText: String = ""
    @State private var sortMode: Int = 0 // 0: Max Score, 1: E-value, 2: Per. Ident, 3: Query Cover
    @State private var selectedHitID: UUID? = nil
    @State private var checkedHitIDs: Set<UUID> = []
    @State private var highlightMismatches: Bool = true

    private var activeQuery: BlastQueryResult? {
        guard let report = report, !report.queries.isEmpty else { return nil }
        let idx = min(max(0, selectedQueryIndex), report.queries.count - 1)
        return report.queries[idx]
    }

    private func filteredAndSortedHits(for query: BlastQueryResult) -> [BlastHit] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = query.hits.filter { hit in
            guard !q.isEmpty else { return true }
            return hit.title.lowercased().contains(q)
                || hit.accession.lowercased().contains(q)
                || (hit.scientificName ?? "").lowercased().contains(q)
        }
        switch sortMode {
        case 1:
            return filtered.sorted { ($0.bestEValue, -$0.maxScore) < ($1.bestEValue, -$1.maxScore) }
        case 2:
            return filtered.sorted { ($0.bestPercentIdentity, $0.maxScore) > ($1.bestPercentIdentity, $1.maxScore) }
        case 3:
            return filtered.sorted {
                ($0.queryCoverPercent(queryLength: query.queryLength), $0.maxScore)
                    > ($1.queryCoverPercent(queryLength: query.queryLength), $1.maxScore)
            }
        default:
            return filtered.sorted { ($0.maxScore, -$0.bestEValue) > ($1.maxScore, -$1.bestEValue) }
        }
    }

    var body: some View {
        if let report = report, let query = activeQuery {
            let hits = filteredAndSortedHits(for: query)
            VStack(spacing: 10) {
                topSummaryBar(report: report, query: query)

                if query.hits.isEmpty {
                    noHitsBanner(query: query)
                } else {
                    switch activeTab {
                    case 0:
                        graphicSummarySection(query: query, hits: hits)
                    case 1:
                        descriptionsSection(report: report, query: query, hits: hits)
                    default:
                        alignmentsSection(report: report, query: query, hits: hits)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: report.id) { _, _ in
                selectedQueryIndex = 0
                selectedHitID = nil
                checkedHitIDs.removeAll()
            }
        } else {
            emptyStateView
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(viewModel.t("尚未运行 BLAST 检索", "No BLAST Results Yet"))
                .font(.title3.weight(.semibold))
            Text(viewModel.t(
                "支持直接选择本地序列做库、使用本地 BLAST 数据库/FASTA 文件，或开启 NCBI 在线 BLAST，结果按 NCBI 网页三视图完整展示。",
                "Run local BLAST (selected sequences or local DB/FASTA) or online NCBI BLAST with Graphic Summary, Descriptions, and Pairwise Alignments."
            ))
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)

            Button {
                onRunAgain()
            } label: {
                Label(viewModel.t("运行 BLAST 搜索...", "Run BLAST Search..."), systemImage: "bolt.horizontal.circle")
            }
            .controlSize(.large)
            .seqProminentGlassButton()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 顶部 NCBI 风格汇总与三标签切换条（双行防溢出布局）

    private func topSummaryBar(report: BlastReport, query: BlastQueryResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if report.queries.count > 1 {
                    Picker("", selection: $selectedQueryIndex) {
                        ForEach(Array(report.queries.enumerated()), id: \.offset) { idx, q in
                            Text("\(q.queryTitle) (\(q.hits.count))").tag(idx)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 165)
                }

                // NCBI 经典三视图切换（使用 fixedSize 避免 NSSegmentedControl 超出固定宽导致左右裁切）
                Picker("", selection: $activeTab) {
                    Text(viewModel.t("图形分布", "Graphic")).tag(0)
                    Text(viewModel.t("命中列表", "Descriptions")).tag(1)
                    Text(viewModel.t("成对比对", "Alignments")).tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer(minLength: 6)

                if let webURL = query.webResultURL {
                    Button {
                        NSWorkspace.shared.open(webURL)
                    } label: {
                        Label("NCBI Web", systemImage: "safari")
                    }
                    .controlSize(.small)
                    .seqSubtleGlassButton()
                }

                Menu {
                    Button(viewModel.t("导出图形分布 SVG (.svg)...", "Export Graphic Summary SVG (.svg)...")) {
                        viewModel.exportBlastSVG(query: query)
                    }
                    Button(viewModel.t("导出命中列表 TSV (.tsv)...", "Export Descriptions TSV (.tsv)...")) {
                        viewModel.exportBlastTSV(report: report)
                    }
                    Button(viewModel.t("导出成对比对文本 (.txt)...", "Export Pairwise Alignments (.txt)...")) {
                        viewModel.exportBlastPairwiseText(report: report)
                    }
                } label: {
                    Label(viewModel.t("导出", "Export"), systemImage: "square.and.arrow.up")
                }
                .controlSize(.small)

                Button {
                    onRunAgain()
                } label: {
                    Label(viewModel.t("重新 BLAST", "Re-run"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .seqProminentGlassButton()
            }

            HStack(spacing: 6) {
                Text("\(query.programVersion) · \(query.databaseLabel) · \(query.queryLength) \(query.program.queryIsNucleic ? "bp" : "aa") · \(query.hits.count) hits")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if let rid = query.rid, !rid.isEmpty {
                    Text("RID: \(rid)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .seqGlassBar(cornerRadius: 12)
    }

    private func noHitsBanner(query: BlastQueryResult) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text(viewModel.t("未检出显著相似序列", "No Significant Similarity Found"))
                .font(.headline)
            Text(query.searchMessage ?? viewModel.t("可尝试放宽 E-value 或将 blastn 模式切换为高灵敏度 blastn / blastn-short。", "Try relaxing the E-value threshold or switching task to blastn / blastn-short."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 视图 1：NCBI Graphic Summary 彩色得分条状图

    private func graphicSummarySection(query: BlastQueryResult, hits: [BlastHit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // NCBI 经典 5 档 Bit Score 图例条
            HStack(spacing: 8) {
                Text(viewModel.t("得分色标：", "Score Key:"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                HStack(spacing: 3) {
                    ForEach(BlastScoreTier.allCases) { tier in
                        Text(tier.legendLabel)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(Color(blastHex: tier.hexColor), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .frame(maxWidth: 340)
                Spacer(minLength: 6)
                Text(viewModel.t("点击彩色条查看比对", "Click bar for alignment"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            ScrollView([.vertical]) {
                VStack(alignment: .leading, spacing: 6) {
                    // 红色 Query 主条与坐标标尺
                    HStack(spacing: 10) {
                        Text("Query (\(query.queryTitle))")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(Color(blastHex: "#DC2626"))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: 148, alignment: .leading)
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(blastHex: "#DC2626"))
                                .frame(height: 12)
                            BlastRulerTicksView(queryLength: query.queryLength)
                        }
                    }
                    .padding(.bottom, 6)

                    // 逐条 Hit 的彩色 HSP 条
                    ForEach(hits) { hit in
                        let isSelected = (selectedHitID == hit.id)
                        HStack(spacing: 10) {
                            Button {
                                selectedHitID = hit.id
                                activeTab = 2
                            } label: {
                                Text(hit.accession)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(width: 148, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            GeometryReader { geo in
                                let w = max(1, geo.size.width)
                                let qLen = CGFloat(max(1, query.queryLength))
                                ZStack(alignment: .leading) {
                                    // 多 HSP 之间灰色连线（复刻 NCBI 网页）
                                    if hit.hsps.count > 1,
                                       let minQ = hit.hsps.map({ min($0.queryFrom, $0.queryTo) }).min(),
                                       let maxQ = hit.hsps.map({ max($0.queryFrom, $0.queryTo) }).max() {
                                        let lx1 = (CGFloat(max(0, minQ - 1)) / qLen) * w
                                        let lx2 = (CGFloat(min(query.queryLength, maxQ)) / qLen) * w
                                        Rectangle()
                                            .fill(Color.secondary.opacity(0.45))
                                            .frame(width: max(2, lx2 - lx1), height: 1.5)
                                            .offset(x: lx1)
                                    }

                                    ForEach(hit.hsps) { hsp in
                                        let qLo = min(hsp.queryFrom, hsp.queryTo)
                                        let qHi = max(hsp.queryFrom, hsp.queryTo)
                                        let x1 = (CGFloat(max(0, qLo - 1)) / qLen) * w
                                        let x2 = (CGFloat(min(query.queryLength, qHi)) / qLen) * w
                                        let barW = max(5, x2 - x1)
                                        RoundedRectangle(cornerRadius: 2.5)
                                            .fill(Color(blastHex: hsp.scoreTier.hexColor))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 2.5)
                                                    .stroke(isSelected ? Color.primary : Color.clear, lineWidth: 1.5)
                                            )
                                            .frame(width: barW, height: 11)
                                            .offset(x: x1)
                                            .onTapGesture {
                                                selectedHitID = hit.id
                                                activeTab = 2
                                            }
                                            .help("\(hit.title)\nScore: \(String(format: "%.1f", hsp.bitScore)) bits | E: \(hsp.formattedEValue) | Ident: \(String(format: "%.1f%%", hsp.percentIdentity))\nQuery: \(hsp.queryFrom)–\(hsp.queryTo) → Subject: \(hsp.hitFrom)–\(hsp.hitTo)")
                                    }
                                }
                                .frame(maxHeight: .infinity, alignment: .center)
                            }
                            .frame(height: 16)
                        }
                        .padding(.vertical, 1)
                        .padding(.horizontal, 6)
                        .background(isSelected ? Color.accentColor.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(12)
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    // MARK: - 视图 2：NCBI Descriptions 命中汇总表

    private func descriptionsSection(report: BlastReport, query: BlastQueryResult, hits: [BlastHit]) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField(viewModel.t("筛选标题 / 登录号 / 物种...", "Filter description / accession..."), text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 220)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

                Picker(viewModel.t("排序", "Sort"), selection: $sortMode) {
                    Text("Max Score").tag(0)
                    Text("E value").tag(1)
                    Text("Per. Ident").tag(2)
                    Text("Query Cover").tag(3)
                }
                .frame(width: 170)

                Spacer()

                Button(viewModel.t("全选前 10", "Select Top 10")) {
                    checkedHitIDs = Set(hits.prefix(10).map(\.id))
                }
                .controlSize(.small)

                Button {
                    let chosen = hits.filter { checkedHitIDs.contains($0.id) }
                    viewModel.importBlastHitsAsWorkspace(hits: chosen, query: query, report: report)
                } label: {
                    Label(viewModel.t("导入选中命中至新工作区 (\(checkedHitIDs.count))", "Import Selected Hits (\(checkedHitIDs.count))"), systemImage: "square.and.arrow.down.on.square")
                }
                .controlSize(.small)
                .seqProminentGlassButton()
                .disabled(checkedHitIDs.isEmpty)
            }

            // 表头
            HStack(spacing: 8) {
                Spacer().frame(width: 22)
                Text("Description").frame(maxWidth: .infinity, alignment: .leading)
                Text("Max Score").frame(width: 68, alignment: .trailing)
                Text("Total Score").frame(width: 72, alignment: .trailing)
                Text("Query Cover").frame(width: 76, alignment: .trailing)
                Text("E value").frame(width: 72, alignment: .trailing)
                Text("Per. Ident").frame(width: 68, alignment: .trailing)
                Text("Acc. Len").frame(width: 60, alignment: .trailing)
                Text("Accession").frame(width: 118, alignment: .leading)
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

            List(hits) { hit in
                let cov = hit.queryCoverPercent(queryLength: query.queryLength)
                HStack(spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { checkedHitIDs.contains(hit.id) },
                        set: { on in
                            if on { checkedHitIDs.insert(hit.id) }
                            else { checkedHitIDs.remove(hit.id) }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .frame(width: 22)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(blastHex: hit.bestScoreTier.hexColor))
                            .frame(width: 8, height: 8)
                        Text(hit.title)
                            .font(.system(size: 12.5))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(String(format: "%.1f", hit.maxScore))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 68, alignment: .trailing)
                    Text(String(format: "%.1f", hit.totalScore))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 72, alignment: .trailing)
                    Text(String(format: "%.0f%%", cov))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 76, alignment: .trailing)
                    Text(hit.formattedBestEValue)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 72, alignment: .trailing)
                    Text(String(format: "%.2f%%", hit.bestPercentIdentity))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 68, alignment: .trailing)
                    Text("\(hit.length)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)

                    if let ncbiURL = hit.ncbiRecordURL(isNucleicDB: query.program.databaseIsNucleic) {
                        Button(hit.accession) {
                            NSWorkspace.shared.open(ncbiURL)
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineLimit(1)
                        .frame(width: 118, alignment: .leading)
                    } else {
                        Text(hit.accession)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: 118, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedHitID = hit.id
                    activeTab = 2
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - 视图 3：NCBI Pairwise Alignments 逐碱基/残基成对比对

    private func alignmentsSection(report: BlastReport, query: BlastQueryResult, hits: [BlastHit]) -> some View {
        let currentHit: BlastHit? = {
            if let id = selectedHitID, let found = hits.first(where: { $0.id == id }) { return found }
            return hits.first
        }()

        return HStack(spacing: 10) {
            // 左侧命中快速切换目录
            List(hits) { hit in
                let isSel = (currentHit?.id == hit.id)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(blastHex: hit.bestScoreTier.hexColor))
                            .frame(width: 8, height: 8)
                        Text(hit.accession)
                            .font(.system(size: 12, weight: isSel ? .bold : .semibold, design: .monospaced))
                            .lineLimit(1)
                    }
                    Text(hit.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("Score \(String(format: "%.1f", hit.maxScore)) · \(String(format: "%.1f%%", hit.bestPercentIdentity)) · E=\(hit.formattedBestEValue)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .listRowBackground(isSel ? Color.accentColor.opacity(0.14) : Color.clear)
                .onTapGesture {
                    selectedHitID = hit.id
                }
            }
            .frame(width: 245)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // 右侧经典 NCBI 成对比对卡片
            if let hit = currentHit {
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Hit 头部信息卡
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(hit.title)
                                    .font(.system(size: 14, weight: .bold))
                                    .textSelection(.enabled)
                                Spacer()
                                Toggle(viewModel.t("错配高亮", "Highlight Diffs"), isOn: $highlightMismatches)
                                    .toggleStyle(.checkbox)
                                    .font(.caption)
                            }
                            HStack(spacing: 14) {
                                Text("Sequence ID: \(hit.accession)")
                                    .font(.caption.monospaced())
                                Text("Length: \(hit.length)")
                                    .font(.caption.monospacedDigit())
                                Text("Matches: \(hit.hsps.count)")
                                    .font(.caption.monospacedDigit())
                                Text("Query Cover: \(String(format: "%.0f%%", hit.queryCoverPercent(queryLength: query.queryLength)))")
                                    .font(.caption.monospacedDigit())
                                Spacer()
                                Button(viewModel.t("复制命中 FASTA", "Copy Hit FASTA")) {
                                    let seq = report.localSubjectFASTA[hit.accession]
                                        ?? report.localSubjectFASTA[hit.title]
                                        ?? (hit.hsps.first?.hseq.filter { $0 != "-" } ?? "")
                                    viewModel.copyToPasteboard(">\(hit.accession) \(hit.title)\n\(seq)\n")
                                    viewModel.showToast(viewModel.t("已复制命中序列 FASTA", "Copied Hit FASTA"))
                                }
                                .controlSize(.small)
                            }
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

                        // 逐条 HSP 渲染
                        ForEach(hit.hsps) { hsp in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 12) {
                                    Text("Range \(hsp.num): \(hsp.hitFrom) to \(hsp.hitTo)")
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(Color(blastHex: hsp.scoreTier.hexColor))
                                    Text("Score: \(String(format: "%.1f", hsp.bitScore)) bits (\(hsp.rawScore))")
                                        .font(.caption.monospacedDigit())
                                    Text("Expect: \(hsp.formattedEValue)")
                                        .font(.caption.monospacedDigit())
                                    Text("Identities: \(hsp.identity)/\(hsp.alignLen) (\(String(format: "%.0f%%", hsp.percentIdentity)))")
                                        .font(.caption.monospacedDigit())
                                    if let pos = hsp.positive, let pct = hsp.percentPositive {
                                        Text("Positives: \(pos)/\(hsp.alignLen) (\(String(format: "%.0f%%", pct)))")
                                            .font(.caption.monospacedDigit())
                                    }
                                    Text("Gaps: \(hsp.gaps)/\(hsp.alignLen) (\(String(format: "%.0f%%", hsp.percentGaps)))")
                                        .font(.caption.monospacedDigit())
                                    if let qs = hsp.queryStrand, let hs = hsp.hitStrand {
                                        Text("Strand: \(qs)/\(hs)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let onJump = onJumpToQueryRange, let qID = query.sourceSequenceID {
                                        Button(viewModel.t("定位 Query", "Jump Query")) {
                                            let lo = min(hsp.queryFrom, hsp.queryTo)
                                            let hi = max(hsp.queryFrom, hsp.queryTo)
                                            onJump(qID, lo...hi)
                                        }
                                        .controlSize(.mini)
                                    }
                                    Button(viewModel.t("复制比对", "Copy")) {
                                        viewModel.copyToPasteboard(hsp.formattedPairwiseText())
                                        viewModel.showToast(viewModel.t("已复制成对比对文本", "Copied pairwise alignment"))
                                    }
                                    .controlSize(.mini)
                                }

                                BlastPairwiseBlockView(hsp: hsp, highlightMismatches: highlightMismatches)
                            }
                            .padding(12)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                        }
                    }
                    .padding(12)
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

// MARK: - 辅助子视图：标尺刻度与彩色/经典成对比对块

private struct BlastRulerTicksView: View {
    let queryLength: Int

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let count = 5
            ZStack(alignment: .topLeading) {
                ForEach(0...count, id: \.self) { i in
                    let pos = (i == 0) ? 1 : Int(round(Double(queryLength) * Double(i) / Double(count)))
                    let x = (CGFloat(pos) / CGFloat(max(1, queryLength))) * w
                    Text("\(pos)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .position(x: min(w - 14, max(12, x)), y: 6)
                }
            }
        }
        .frame(height: 14)
    }
}

private struct BlastPairwiseBlockView: View {
    let hsp: BlastHSP
    let highlightMismatches: Bool

    var body: some View {
        if !highlightMismatches {
            Text(hsp.formattedPairwiseText())
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
        } else {
            Text(buildAttributedAlignment())
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
        }
    }

    private func buildAttributedAlignment() -> AttributedString {
        let raw = hsp.formattedPairwiseText()
        let lines = raw.components(separatedBy: "\n")
        var result = AttributedString()
        var idx = 0
        while idx < lines.count {
            let line = lines[idx]
            if line.hasPrefix("Query  "), idx + 2 < lines.count {
                let midLine = lines[idx + 1]
                let sbjLine = lines[idx + 2]
                result.append(colorizedSeqLine(line, midline: midLine, prefixLen: 14))
                result.append(AttributedString("\n"))
                var midAttr = AttributedString(midLine)
                midAttr.foregroundColor = .secondary
                result.append(midAttr)
                result.append(AttributedString("\n"))
                result.append(colorizedSeqLine(sbjLine, midline: midLine, prefixLen: 14))
                result.append(AttributedString("\n"))
                idx += 3
            } else {
                result.append(AttributedString(line + "\n"))
                idx += 1
            }
        }
        return result
    }

    private func colorizedSeqLine(_ line: String, midline: String, prefixLen: Int) -> AttributedString {
        let chars = Array(line)
        let mids = Array(midline)
        guard chars.count > prefixLen else { return AttributedString(line) }

        var out = AttributedString(String(chars[0..<prefixLen]))
        // 识别行尾坐标（两个空格之后）
        var seqEnd = chars.count
        for i in stride(from: chars.count - 1, through: prefixLen, by: -1) {
            if i > prefixLen && chars[i] == " " && chars[i - 1] == " " {
                seqEnd = i - 1
                break
            }
        }

        for i in prefixLen..<seqEnd {
            let ch = chars[i]
            let m: Character = (i < mids.count) ? mids[i] : " "
            var piece = AttributedString(String(ch))
            if ch == "-" {
                piece.foregroundColor = .orange
            } else if m == " " {
                piece.foregroundColor = .red
                piece.backgroundColor = Color.red.opacity(0.10)
            }
            out.append(piece)
        }
        if seqEnd < chars.count {
            out.append(AttributedString(String(chars[seqEnd..<chars.count])))
        }
        return out
    }
}

private extension Color {
    init(blastHex: String) {
        let cleaned = blastHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
