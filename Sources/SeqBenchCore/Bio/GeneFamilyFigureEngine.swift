import Foundation
import CoreGraphics

/// 三联图结构域数据来源
public enum DomainFigureSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case autoMerged = "auto_merged"
    case hmmerOnly = "hmmer_only"
    case interProOnly = "interpro_only"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .autoMerged: return lang.t("自动合并（HMMER + InterPro）", "Auto Merged (HMMER + InterPro)")
        case .hmmerOnly: return lang.t("仅本地 HMMER", "Local HMMER Only")
        case .interProOnly: return lang.t("仅 EBI InterPro", "EBI InterPro Only")
        }
    }
}

/// 基因家族三联矢量图（进化树 + 保守结构域 + 外显子-内含子）配置
public struct GeneFamilyFigureConfig: Codable, Equatable, Sendable {
    public var showTreePanel: Bool = true
    public var showDomainPanel: Bool = true
    public var showGeneStructurePanel: Bool = true
    public var treeBranchStyle: BranchStyle = .phylogram
    public var showBootstrap: Bool = true
    public var minSupportPercent: Double = 50.0
    /// Phylogram 模式下从叶节点末端绘制浅灰虚线引导至对齐标签列
    public var alignTipLabels: Bool = true
    public var domainSource: DomainFigureSource = .autoMerged
    public var palette: PublicationDomainPalette = .okabeIto
    public var domainShape: PublicationDomainShape = .roundedBox
    public var rowHeight: Double = 22.0
    public var treeWidth: Double = 260.0
    public var domainWidth: Double = 270.0
    public var structureWidth: Double = 270.0
    public var fontSize: Double = 10.0
    public var cdsColorHex: String = "#0072B2"
    public var utrColorHex: String = "#999999"
    public var intronColorHex: String = "#444444"
    public var showPanelLetters: Bool = true
    public var title: String = ""

    public init() {}
}

/// 单个精选结构域绘制盒（1-based 蛋白坐标）
public struct GeneFamilyDomainBox: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let label: String
    public let accession: String
    public let start: Int
    public let end: Int
    public let colorHex: String
    public let source: String

    public init(
        id: UUID = UUID(),
        label: String,
        accession: String,
        start: Int,
        end: Int,
        colorHex: String,
        source: String
    ) {
        self.id = id
        self.label = label
        self.accession = accession
        self.start = min(start, end)
        self.end = max(start, end)
        self.colorHex = colorHex
        self.source = source
    }
}

/// 三联图按树叶顺序对齐的单行数据
public struct GeneFamilyFigureRow: Identifiable, Sendable {
    public var id: String { "\(rowIndex)_\(leafName)" }
    public let rowIndex: Int
    public let leafName: String
    public let yCenter: CGFloat
    public let tipX: CGFloat
    public let proteinLength: Int
    public let domains: [GeneFamilyDomainBox]
    public let geneStructure: GeneStructureRecord?

    public var hasDomains: Bool { !domains.isEmpty }
    public var hasGeneStructure: Bool { geneStructure != nil }
}

/// 三联图统一布局结果（CoreGraphics 屏幕/PDF/PNG 与纯 Swift SVG 共用 100% 相同几何）
public struct GeneFamilyFigureLayout: Sendable {
    public let config: GeneFamilyFigureConfig
    public let canvasSize: CGSize
    public let titleY: CGFloat
    public let panelHeaderY: CGFloat
    public let topMargin: CGFloat
    public let bottomDataY: CGFloat
    public let rulerY: CGFloat
    public let legendY: CGFloat

    public let treeX: CGFloat
    public let treePlotWidth: CGFloat
    public let labelX: CGFloat
    public let labelColumnWidth: CGFloat
    public let domainX: CGFloat
    public let domainPlotWidth: CGFloat
    public let structureX: CGFloat
    public let structurePlotWidth: CGFloat

    public let showTree: Bool
    public let showDomain: Bool
    public let showStructure: Bool

    public let treeNodes: [PositionedTreeNode]
    public let treeEdges: [RectTreeEdge]
    public let treeScaleBarValue: Double
    public let treeScaleBarLength: CGFloat

    public let rows: [GeneFamilyFigureRow]
    public let maxProteinLength: Int
    public let maxGeneLength: Int
    public let domainLegendItems: [(label: String, colorHex: String)]
    public let matchedDomainRows: Int
    public let matchedStructureRows: Int
}

/// 基因家族三联矢量图布局计算器与 SVG 导出器
public enum GeneFamilyFigureEngine {
    public static func computeLayout(
        tree: TreeResult,
        hmmerReport: HMMERReport?,
        interProReport: InterProWorkspaceReport?,
        gff3Result: GFF3ParseResult?,
        sequences: [SequenceRecord],
        config: GeneFamilyFigureConfig = GeneFamilyFigureConfig()
    ) -> GeneFamilyFigureLayout {
        let leafCount = max(1, tree.root.leafCount)
        let rowH = CGFloat(max(14.0, config.rowHeight))
        let fontSz = CGFloat(max(7.5, config.fontSize))

        let hasTitle = !config.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let titleY: CGFloat = hasTitle ? 26 : 0
        let panelHeaderY: CGFloat = hasTitle ? 50 : 28
        let topMargin: CGFloat = panelHeaderY + 22

        // 1. 构建蛋白长度索引与结构域索引（支持 HMMER / InterPro / 自动合并）
        var seqLenByKey: [String: Int] = [:]
        for s in sequences {
            let len = max(1, s.ungappedLength)
            for k in lookupKeys(for: s.name) {
                seqLenByKey[k] = max(seqLenByKey[k] ?? 0, len)
            }
        }
        if let hmmer = hmmerReport {
            for hit in hmmer.hits {
                for k in lookupKeys(for: hit.sequenceName) {
                    seqLenByKey[k] = max(seqLenByKey[k] ?? 0, hit.sequenceLength)
                }
            }
        }

        let hmmerByKey = buildHMMERDomainLookup(report: hmmerReport, palette: config.palette)
        let interProByKey = buildInterProDomainLookup(report: interProReport, palette: config.palette)

        // 2. 计算矩形树几何（强制叶节点 Y 坐标与三联图行严格对齐）
        let treeGeom = computeAlignedTreeGeometry(
            root: tree.root,
            branchStyle: config.treeBranchStyle,
            treeX: 28,
            treeWidth: CGFloat(max(140.0, config.treeWidth)),
            topMargin: topMargin,
            rowSpacing: rowH
        )

        let leafNodes = treeGeom.nodes.filter(\.isLeaf).sorted { $0.point.y < $1.point.y }
        let maxLabelChars = leafNodes.map(\.name.count).max() ?? 10
        let labelColW = max(110.0, min(260.0, CGFloat(maxLabelChars) * fontSz * 0.62 + 18.0))

        // 决定各面板是否实际显示（若用户勾选且至少需要展示框架）
        let showTree = config.showTreePanel
        let showDomain = config.showDomainPanel
        let showStructure = config.showGeneStructurePanel

        let marginLeft: CGFloat = 28
        let panelGap: CGFloat = 24
        var cursorX = marginLeft

        let treeX = cursorX
        let treePlotW = showTree ? CGFloat(max(140.0, config.treeWidth)) : 0
        if showTree {
            cursorX += treePlotW + 10
        }

        let labelX = cursorX
        cursorX += labelColW + panelGap

        let domainX = cursorX
        let domainPlotW = showDomain ? CGFloat(max(160.0, config.domainWidth)) : 0
        if showDomain {
            cursorX += domainPlotW + panelGap
        }

        let structureX = cursorX
        let structurePlotW = showStructure ? CGFloat(max(160.0, config.structureWidth)) : 0
        if showStructure {
            cursorX += structurePlotW + 28
        } else {
            cursorX += 20
        }

        // 3. 逐行匹配结构域与 GFF3 基因结构
        var rows: [GeneFamilyFigureRow] = []
        rows.reserveCapacity(leafNodes.count)
        var maxProtLen = 100
        var maxGeneLen = 1000
        var matchedDomains = 0
        var matchedStructures = 0
        var legendOrder: [String] = []
        var legendColors: [String: String] = [:]

        for (idx, leaf) in leafNodes.enumerated() {
            let keys = lookupKeys(for: leaf.name)
            var domains: [GeneFamilyDomainBox] = []
            switch config.domainSource {
            case .hmmerOnly:
                domains = firstMatch(keys: keys, in: hmmerByKey) ?? []
            case .interProOnly:
                domains = firstMatch(keys: keys, in: interProByKey) ?? []
            case .autoMerged:
                let h = firstMatch(keys: keys, in: hmmerByKey) ?? []
                let ip = firstMatch(keys: keys, in: interProByKey) ?? []
                domains = mergeDomainBoxes(primary: h, secondary: ip)
            }

            for d in domains {
                if legendColors[d.label] == nil {
                    legendOrder.append(d.label)
                    legendColors[d.label] = d.colorHex
                }
            }

            let gffRec = gff3Result.flatMap { GFF3Parser.match(sequenceName: leaf.name, in: $0) }
            let domMaxEnd = domains.map(\.end).max() ?? 0
            let protLen = max(firstMatch(keys: keys, in: seqLenByKey) ?? 0, domMaxEnd, 1)

            if !domains.isEmpty { matchedDomains += 1 }
            if let g = gffRec {
                matchedStructures += 1
                maxGeneLen = max(maxGeneLen, g.geneLength)
            }
            if protLen > 1 {
                maxProtLen = max(maxProtLen, protLen)
            }

            rows.append(
                GeneFamilyFigureRow(
                    rowIndex: idx,
                    leafName: leaf.name,
                    yCenter: leaf.point.y,
                    tipX: leaf.point.x,
                    proteinLength: protLen,
                    domains: domains,
                    geneStructure: gffRec
                )
            )
        }

        let bottomDataY = topMargin + CGFloat(max(0, leafCount - 1)) * rowH + rowH * 0.65
        let rulerY = bottomDataY + 14
        let legendY = rulerY + 34

        let legendItems = legendOrder.map { ($0, legendColors[$0] ?? "#0072B2") }
        let legendRows = max(1, Int(ceil(Double(max(1, legendItems.count + (showStructure ? 3 : 0))) / 5.0)))
        let totalHeight = legendY + CGFloat(legendRows) * 20 + 26
        let totalWidth = max(480.0, cursorX)

        return GeneFamilyFigureLayout(
            config: config,
            canvasSize: CGSize(width: totalWidth, height: totalHeight),
            titleY: titleY,
            panelHeaderY: panelHeaderY,
            topMargin: topMargin,
            bottomDataY: bottomDataY,
            rulerY: rulerY,
            legendY: legendY,
            treeX: treeX,
            treePlotWidth: treePlotW,
            labelX: labelX,
            labelColumnWidth: labelColW,
            domainX: domainX,
            domainPlotWidth: domainPlotW,
            structureX: structureX,
            structurePlotWidth: structurePlotW,
            showTree: showTree,
            showDomain: showDomain,
            showStructure: showStructure,
            treeNodes: treeGeom.nodes,
            treeEdges: treeGeom.edges,
            treeScaleBarValue: treeGeom.scaleBarValue,
            treeScaleBarLength: treeGeom.scaleBarLength,
            rows: rows,
            maxProteinLength: maxProtLen,
            maxGeneLength: maxGeneLen,
            domainLegendItems: legendItems,
            matchedDomainRows: matchedDomains,
            matchedStructureRows: matchedStructures
        )
    }

    // MARK: - 树几何（行距与三联图 1:1 对齐）

    private struct AlignedTreeGeometry {
        let nodes: [PositionedTreeNode]
        let edges: [RectTreeEdge]
        let scaleBarValue: Double
        let scaleBarLength: CGFloat
    }

    private static func computeAlignedTreeGeometry(
        root: PhyloNode,
        branchStyle: BranchStyle,
        treeX: CGFloat,
        treeWidth: CGFloat,
        topMargin: CGFloat,
        rowSpacing: CGFloat
    ) -> AlignedTreeGeometry {
        var depths: [UUID: Double] = [:]
        var maxDepth = 0.0

        func heightToLeaf(_ node: PhyloNode) -> Int {
            if node.isLeaf { return 0 }
            return 1 + (node.children.map(heightToLeaf).max() ?? 0)
        }
        let maxTopo = max(1, heightToLeaf(root))

        func walkDepth(_ node: PhyloNode, d: Double) {
            if branchStyle == .cladogram && node.isLeaf {
                depths[node.id] = Double(maxTopo)
                maxDepth = max(maxDepth, Double(maxTopo))
                return
            }
            depths[node.id] = d
            maxDepth = max(maxDepth, d)
            for c in node.children {
                let step = (branchStyle == .phylogram) ? max(0.0, c.branchLength ?? 0.01) : 1.0
                walkDepth(c, d: d + step)
            }
        }
        walkDepth(root, d: 0.0)
        maxDepth = max(maxDepth, 1e-6)

        var yCoords: [UUID: CGFloat] = [:]
        var leafIdx = 0
        func assignY(_ node: PhyloNode) -> CGFloat {
            if node.isLeaf {
                let y = topMargin + CGFloat(leafIdx) * rowSpacing
                leafIdx += 1
                yCoords[node.id] = y
                return y
            }
            let ys = node.children.map(assignY)
            let mid = ((ys.first ?? topMargin) + (ys.last ?? topMargin)) / 2.0
            yCoords[node.id] = mid
            return mid
        }
        _ = assignY(root)

        var nodes: [PositionedTreeNode] = []
        var edges: [RectTreeEdge] = []

        func build(_ node: PhyloNode, parentID: UUID?) {
            let x = treeX + CGFloat((depths[node.id] ?? 0.0) / maxDepth) * treeWidth
            let y = yCoords[node.id] ?? topMargin
            nodes.append(
                PositionedTreeNode(
                    id: node.id,
                    name: node.name,
                    isLeaf: node.isLeaf,
                    branchLength: node.branchLength,
                    support: node.support,
                    point: CGPoint(x: x, y: y),
                    angle: 0,
                    radius: 0,
                    parentID: parentID
                )
            )
            for c in node.children {
                let cx = treeX + CGFloat((depths[c.id] ?? 0.0) / maxDepth) * treeWidth
                let cy = yCoords[c.id] ?? y
                edges.append(RectTreeEdge(from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: cy), childID: c.id))
                edges.append(RectTreeEdge(from: CGPoint(x: x, y: cy), to: CGPoint(x: cx, y: cy), childID: c.id))
                build(c, parentID: node.id)
            }
        }
        build(root, parentID: nil)

        let scaleVal = niceStep(maxDepth / 4.0)
        let scaleLen = CGFloat(scaleVal / maxDepth) * treeWidth
        return AlignedTreeGeometry(nodes: nodes, edges: edges, scaleBarValue: scaleVal, scaleBarLength: scaleLen)
    }

    // MARK: - 结构域提取与去重合并

    private static func buildHMMERDomainLookup(
        report: HMMERReport?,
        palette: PublicationDomainPalette
    ) -> [String: [GeneFamilyDomainBox]] {
        guard let report else { return [:] }
        var grouped: [String: [HMMERDomainHit]] = [:]
        for hit in report.hits {
            grouped[hit.sequenceName, default: []].append(hit)
        }
        var out: [String: [GeneFamilyDomainBox]] = [:]
        for (seqName, hits) in grouped {
            let sorted = hits.sorted { $0.envFrom < $1.envFrom }
            let boxes = sorted.map { h in
                GeneFamilyDomainBox(
                    label: h.hmmName,
                    accession: h.displayAccession,
                    start: h.envFrom,
                    end: h.envTo,
                    colorHex: palette.colorHex(for: h.hmmName),
                    source: "HMMER"
                )
            }
            for k in lookupKeys(for: seqName) {
                out[k] = boxes
            }
        }
        return out
    }

    private static func buildInterProDomainLookup(
        report: InterProWorkspaceReport?,
        palette: PublicationDomainPalette
    ) -> [String: [GeneFamilyDomainBox]] {
        guard let report else { return [:] }
        var out: [String: [GeneFamilyDomainBox]] = [:]
        for analysis in report.analyses {
            let curatedIDs = InterProDomainCurator.autoCurate(analysis: analysis)
            let boxes = analysis.hits
                .filter { curatedIDs.contains($0.id) }
                .sorted { $0.start < $1.start }
                .map { h -> GeneFamilyDomainBox in
                    let short = InterProDomainCurator.suggestedShortLabel(for: h)
                    return GeneFamilyDomainBox(
                        label: short,
                        accession: h.displayAccession,
                        start: h.start,
                        end: h.end,
                        colorHex: palette.colorHex(for: short),
                        source: h.library
                    )
                }
            for k in lookupKeys(for: analysis.sequenceName) {
                out[k] = boxes
            }
        }
        return out
    }

    private static func mergeDomainBoxes(
        primary: [GeneFamilyDomainBox],
        secondary: [GeneFamilyDomainBox]
    ) -> [GeneFamilyDomainBox] {
        var result = primary
        for cand in secondary {
            let overlaps = result.contains { ex in
                let ov = min(cand.end, ex.end) - max(cand.start, ex.start) + 1
                guard ov > 0 else { return false }
                let minLen = max(1, min(cand.end - cand.start + 1, ex.end - ex.start + 1))
                return (Double(ov) / Double(minLen)) >= 0.40
            }
            if !overlaps {
                result.append(cand)
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    private static func lookupKeys(for rawName: String) -> [String] {
        GFF3Parser.candidateLookupKeys(for: rawName)
    }

    private static func firstMatch<T>(keys: [String], in dict: [String: T]) -> T? {
        for k in keys {
            if let v = dict[k] { return v }
        }
        return nil
    }

    public static func niceStep(_ raw: Double) -> Double {
        guard raw > 0 else { return 0.1 }
        let exp = floor(log10(raw))
        let base = pow(10.0, exp)
        let frac = raw / base
        if frac <= 1.0 { return 1.0 * base }
        if frac <= 2.0 { return 2.0 * base }
        if frac <= 5.0 { return 5.0 * base }
        return 10.0 * base
    }
}

/// 基因家族三联图纯矢量 SVG 导出器（白底、期刊级排版、零外部依赖）
public enum GeneFamilyFigureSVGExporter {
    public static func render(
        tree: TreeResult,
        hmmerReport: HMMERReport?,
        interProReport: InterProWorkspaceReport?,
        gff3Result: GFF3ParseResult?,
        sequences: [SequenceRecord],
        config: GeneFamilyFigureConfig = GeneFamilyFigureConfig()
    ) -> String {
        let layout = GeneFamilyFigureEngine.computeLayout(
            tree: tree,
            hmmerReport: hmmerReport,
            interProReport: interProReport,
            gff3Result: gff3Result,
            sequences: sequences,
            config: config
        )
        return render(layout: layout)
    }

    public static func render(layout: GeneFamilyFigureLayout) -> String {
        let cfg = layout.config
        let w = layout.canvasSize.width
        let h = layout.canvasSize.height
        let fontSz = cfg.fontSize

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(fmt(w))" height="\(fmt(h))" viewBox="0 0 \(fmt(w)) \(fmt(h))">
        <rect width="100%" height="100%" fill="#FFFFFF"/>
        <style>
          .title { font-family: Helvetica, Arial, sans-serif; font-size: 13px; font-weight: 700; fill: #111827; }
          .panel-title { font-family: Helvetica, Arial, sans-serif; font-size: 11px; font-weight: 700; fill: #111827; }
          .taxon { font-family: Helvetica, Arial, sans-serif; font-size: \(fmt(fontSz))px; fill: #1F2937; }
          .support { font-family: Helvetica, Arial, sans-serif; font-size: \(fmt(max(7.0, fontSz - 2.2)))px; fill: #4B5563; paint-order: stroke; stroke: #FFFFFF; stroke-width: 2.5px; stroke-linejoin: round; }
          .axis { font-family: Helvetica, Arial, sans-serif; font-size: 8.5px; fill: #4B5563; }
          .legend { font-family: Helvetica, Arial, sans-serif; font-size: 9px; fill: #1F2937; }
          .dom-label { font-family: Helvetica, Arial, sans-serif; font-size: 8px; font-weight: 600; }
        </style>
        """

        if !cfg.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            svg += "\n<text x=\"28\" y=\"\(fmt(layout.titleY))\" class=\"title\">\(esc(cfg.title))</text>"
        }

        // 面板标题（A / B / C）
        var letterIdx = 0
        let letters = ["A", "B", "C"]
        func nextLetter() -> String {
            let l = letterIdx < letters.count ? letters[letterIdx] : ""
            letterIdx += 1
            return cfg.showPanelLetters ? "\(l)  " : ""
        }

        if layout.showTree {
            svg += "\n<text x=\"\(fmt(layout.treeX))\" y=\"\(fmt(layout.panelHeaderY))\" class=\"panel-title\">\(esc(nextLetter() + "Phylogenetic Tree"))</text>"
        }
        if layout.showDomain {
            svg += "\n<text x=\"\(fmt(layout.domainX))\" y=\"\(fmt(layout.panelHeaderY))\" class=\"panel-title\">\(esc(nextLetter() + "Conserved Domains (aa)"))</text>"
        }
        if layout.showStructure {
            svg += "\n<text x=\"\(fmt(layout.structureX))\" y=\"\(fmt(layout.panelHeaderY))\" class=\"panel-title\">\(esc(nextLetter() + "Gene Structure (5' → 3')"))</text>"
        }

        // Panel A: 进化树边 + 支持率 + 虚线引导 + 叶标签
        if layout.showTree {
            for e in layout.treeEdges {
                svg += "\n<line x1=\"\(fmt(e.from.x))\" y1=\"\(fmt(e.from.y))\" x2=\"\(fmt(e.to.x))\" y2=\"\(fmt(e.to.y))\" stroke=\"#1F2937\" stroke-width=\"1.25\" stroke-linecap=\"round\"/>"
            }
            if cfg.showBootstrap {
                for n in layout.treeNodes where !n.isLeaf {
                    guard let rawSup = n.support else { continue }
                    let pct = (rawSup <= 1.0 && rawSup >= 0.0) ? rawSup * 100.0 : rawSup
                    guard pct >= cfg.minSupportPercent else { continue }
                    let supText = String(format: "%.0f", round(pct))
                    let nearLeft = (n.point.x - layout.treeX) < 18.0
                    let sx = nearLeft ? (n.point.x + 3.0) : (n.point.x - 3.0)
                    let anchor = nearLeft ? "start" : "end"
                    svg += "\n<text x=\"\(fmt(sx))\" y=\"\(fmt(n.point.y - 3))\" text-anchor=\"\(anchor)\" class=\"support\">\(supText)</text>"
                }
            }
            if cfg.alignTipLabels && cfg.treeBranchStyle == .phylogram {
                let guideEnd = layout.labelX - 5
                for row in layout.rows where guideEnd > row.tipX + 4 {
                    svg += "\n<line x1=\"\(fmt(row.tipX + 2))\" y1=\"\(fmt(row.yCenter))\" x2=\"\(fmt(guideEnd))\" y2=\"\(fmt(row.yCenter))\" stroke=\"#D1D5DB\" stroke-width=\"0.75\" stroke-dasharray=\"2,2\"/>"
                }
            }
        }

        // 叶节点名称列
        for row in layout.rows {
            svg += "\n<text x=\"\(fmt(layout.labelX))\" y=\"\(fmt(row.yCenter + fontSz * 0.35))\" class=\"taxon\">\(esc(row.leafName))</text>"
        }

        // Panel B: 保守结构域轨道
        if layout.showDomain {
            let maxAA = CGFloat(max(1, layout.maxProteinLength))
            let boxH = min(13.0, CGFloat(cfg.rowHeight) * 0.58)
            let cornerR: CGFloat = cfg.domainShape == .sharpJournal ? 0.5 : (cfg.domainShape == .capsule ? boxH / 2.0 : 3.0)

            for row in layout.rows {
                let backboneW = max(2.0, CGFloat(row.proteinLength) / maxAA * layout.domainPlotWidth)
                svg += "\n<line x1=\"\(fmt(layout.domainX))\" y1=\"\(fmt(row.yCenter))\" x2=\"\(fmt(layout.domainX + backboneW))\" y2=\"\(fmt(row.yCenter))\" stroke=\"#9CA3AF\" stroke-width=\"1.8\" stroke-linecap=\"round\"/>"

                for dom in row.domains {
                    let x1 = layout.domainX + CGFloat(max(0, dom.start - 1)) / maxAA * layout.domainPlotWidth
                    let x2 = layout.domainX + CGFloat(dom.end) / maxAA * layout.domainPlotWidth
                    let bw = max(3.0, x2 - x1)
                    let by = row.yCenter - boxH / 2.0
                    svg += "\n<rect x=\"\(fmt(x1))\" y=\"\(fmt(by))\" width=\"\(fmt(bw))\" height=\"\(fmt(boxH))\" rx=\"\(fmt(cornerR))\" ry=\"\(fmt(cornerR))\" fill=\"\(dom.colorHex)\" stroke=\"#111827\" stroke-opacity=\"0.28\" stroke-width=\"0.6\"/>"
                    if bw >= 34 {
                        let textFill = isLightHex(dom.colorHex) ? "#111827" : "#FFFFFF"
                        let shortLbl = dom.label.count > 10 ? String(dom.label.prefix(9)) + "…" : dom.label
                        svg += "\n<text x=\"\(fmt(x1 + bw / 2.0))\" y=\"\(fmt(row.yCenter + 2.8))\" text-anchor=\"middle\" fill=\"\(textFill)\" class=\"dom-label\">\(esc(shortLbl))</text>"
                    }
                }
            }
        }

        // Panel C: 外显子-内含子基因结构轨道
        if layout.showStructure {
            let maxBP = CGFloat(max(1, layout.maxGeneLength))
            let cdsH = min(11.5, CGFloat(cfg.rowHeight) * 0.52)
            let utrH = cdsH * 0.62

            for row in layout.rows {
                guard let gs = row.geneStructure else {
                    svg += "\n<line x1=\"\(fmt(layout.structureX))\" y1=\"\(fmt(row.yCenter))\" x2=\"\(fmt(layout.structureX + 24))\" y2=\"\(fmt(row.yCenter))\" stroke=\"#E5E7EB\" stroke-width=\"1\" stroke-dasharray=\"2,2\"/>"
                    continue
                }
                let spanW = max(2.0, CGFloat(gs.geneLength) / maxBP * layout.structurePlotWidth)
                // 内含子基线
                svg += "\n<line x1=\"\(fmt(layout.structureX))\" y1=\"\(fmt(row.yCenter))\" x2=\"\(fmt(layout.structureX + spanW))\" y2=\"\(fmt(row.yCenter))\" stroke=\"\(cfg.intronColorHex)\" stroke-width=\"1.1\"/>"

                for seg in gs.segments {
                    let x1 = layout.structureX + CGFloat(seg.relativeStart) / maxBP * layout.structurePlotWidth
                    let x2 = layout.structureX + CGFloat(seg.relativeEnd) / maxBP * layout.structurePlotWidth
                    let sw = max(1.8, x2 - x1)
                    let isUTR = (seg.kind == .fivePrimeUTR || seg.kind == .threePrimeUTR)
                    let sh = isUTR ? utrH : cdsH
                    let fill = isUTR ? cfg.utrColorHex : cfg.cdsColorHex
                    let sy = row.yCenter - sh / 2.0
                    svg += "\n<rect x=\"\(fmt(x1))\" y=\"\(fmt(sy))\" width=\"\(fmt(sw))\" height=\"\(fmt(sh))\" rx=\"1.2\" ry=\"1.2\" fill=\"\(fill)\" stroke=\"#111827\" stroke-opacity=\"0.22\" stroke-width=\"0.45\"/>"
                }
            }
        }

        // 底部标尺
        let ry = layout.rulerY
        if layout.showTree && cfg.treeBranchStyle == .phylogram {
            let bx1 = layout.treeX
            let bx2 = layout.treeX + max(24.0, min(layout.treePlotWidth * 0.65, layout.treeScaleBarLength))
            svg += "\n<line x1=\"\(fmt(bx1))\" y1=\"\(fmt(ry))\" x2=\"\(fmt(bx2))\" y2=\"\(fmt(ry))\" stroke=\"#1F2937\" stroke-width=\"1.3\"/>"
            svg += "\n<line x1=\"\(fmt(bx1))\" y1=\"\(fmt(ry - 3))\" x2=\"\(fmt(bx1))\" y2=\"\(fmt(ry + 3))\" stroke=\"#1F2937\" stroke-width=\"1.1\"/>"
            svg += "\n<line x1=\"\(fmt(bx2))\" y1=\"\(fmt(ry - 3))\" x2=\"\(fmt(bx2))\" y2=\"\(fmt(ry + 3))\" stroke=\"#1F2937\" stroke-width=\"1.1\"/>"
            svg += "\n<text x=\"\(fmt((bx1 + bx2) / 2.0))\" y=\"\(fmt(ry + 13))\" text-anchor=\"middle\" class=\"axis\">\(String(format: "%.3g", layout.treeScaleBarValue))</text>"
        }

        if layout.showDomain {
            svg += renderAxisSVG(
                x: layout.domainX,
                y: ry,
                width: layout.domainPlotWidth,
                maxValue: layout.maxProteinLength,
                unit: "aa"
            )
        }

        if layout.showStructure {
            svg += renderAxisSVG(
                x: layout.structureX,
                y: ry,
                width: layout.structurePlotWidth,
                maxValue: layout.maxGeneLength,
                unit: "bp"
            )
        }

        // 底部图例
        var lx = layout.treeX
        var ly = layout.legendY
        let maxLegendX = w - 120

        for item in layout.domainLegendItems {
            if lx > maxLegendX {
                lx = layout.treeX
                ly += 18
            }
            svg += "\n<rect x=\"\(fmt(lx))\" y=\"\(fmt(ly - 8))\" width=\"12\" height=\"9\" rx=\"2\" fill=\"\(item.colorHex)\" stroke=\"#111827\" stroke-opacity=\"0.25\" stroke-width=\"0.5\"/>"
            svg += "\n<text x=\"\(fmt(lx + 16))\" y=\"\(fmt(ly))\" class=\"legend\">\(esc(item.label))</text>"
            lx += max(72.0, CGFloat(item.label.count) * 6.0 + 30.0)
        }

        if layout.showStructure {
            let structEntries: [(String, String, CGFloat)] = [
                ("CDS", cfg.cdsColorHex, 9.0),
                ("UTR", cfg.utrColorHex, 5.5)
            ]
            for (lbl, hex, bh) in structEntries {
                if lx > maxLegendX {
                    lx = layout.treeX
                    ly += 18
                }
                svg += "\n<rect x=\"\(fmt(lx))\" y=\"\(fmt(ly - 3.5 - bh / 2.0))\" width=\"12\" height=\"\(fmt(bh))\" rx=\"1.2\" fill=\"\(hex)\"/>"
                svg += "\n<text x=\"\(fmt(lx + 16))\" y=\"\(fmt(ly))\" class=\"legend\">\(lbl)</text>"
                lx += 58
            }
            if lx > maxLegendX {
                lx = layout.treeX
                ly += 18
            }
            svg += "\n<line x1=\"\(fmt(lx))\" y1=\"\(fmt(ly - 3.5))\" x2=\"\(fmt(lx + 14))\" y2=\"\(fmt(ly - 3.5))\" stroke=\"\(cfg.intronColorHex)\" stroke-width=\"1.3\"/>"
            svg += "\n<text x=\"\(fmt(lx + 18))\" y=\"\(fmt(ly))\" class=\"legend\">Intron</text>"
        }

        svg += "\n</svg>\n"
        return svg
    }

    private static func renderAxisSVG(x: CGFloat, y: CGFloat, width: CGFloat, maxValue: Int, unit: String) -> String {
        var out = "\n<line x1=\"\(fmt(x))\" y1=\"\(fmt(y))\" x2=\"\(fmt(x + width))\" y2=\"\(fmt(y))\" stroke=\"#6B7280\" stroke-width=\"1\"/>"
        let step = max(1, Int(GeneFamilyFigureEngine.niceStep(Double(maxValue) / 4.0)))
        var v = 0
        while v <= maxValue {
            let tx = x + CGFloat(v) / CGFloat(max(1, maxValue)) * width
            let lbl: String
            if unit == "bp" && maxValue >= 4000 {
                lbl = v == 0 ? "0" : String(format: "%.1f kb", Double(v) / 1000.0)
            } else {
                lbl = v == 0 ? "0" : "\(v)"
            }
            out += "\n<line x1=\"\(fmt(tx))\" y1=\"\(fmt(y))\" x2=\"\(fmt(tx))\" y2=\"\(fmt(y + 4))\" stroke=\"#6B7280\" stroke-width=\"1\"/>"
            out += "\n<text x=\"\(fmt(tx))\" y=\"\(fmt(y + 14))\" text-anchor=\"middle\" class=\"axis\">\(lbl)</text>"
            v += step
        }
        out += "\n<text x=\"\(fmt(x + width + 4))\" y=\"\(fmt(y + 4))\" class=\"axis\">\(unit)</text>"
        return out
    }

    private static func fmt(_ v: CGFloat) -> String {
        String(format: "%.2f", v)
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func isLightHex(_ hex: String) -> Bool {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return false }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.62
    }
}
