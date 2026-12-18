import AppKit
import CoreGraphics
import CoreText
import Darwin
import Foundation
import SeqBenchCore

// MARK: - Peak RSS Helper (macOS ru_maxrss is in bytes)

func currentPeakRSSMB() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_maxrss) / (1024.0 * 1024.0)
}

func nowSeconds() -> Double {
    CFAbsoluteTimeGetCurrent()
}

// MARK: - Retina 2x Viewport Render Benchmark (CoreText batched)

func benchmarkViewportFrameMS(alignment: AlignmentResult, wrapped: Bool) -> Double {
    let width = 1440
    let height = 900
    let scale = 2
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: width * scale,
        height: height * scale,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return 0 }

    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let font = CTFontCreateWithName("Menlo-Regular" as CFString, 11.0, nil)
    let visibleRows = min(alignment.sequences.count, wrapped ? 28 : 42)
    let visibleCols = min(alignment.alignmentLength, wrapped ? 80 : 120)

    let cellW: CGFloat = 10.5
    let cellH: CGFloat = 18.0
    let nameW: CGFloat = 150.0

    // 预构建 ASCII 字体字形表
    var glyphTable = [CGGlyph](repeating: 0, count: 128)
    for code in 32..<127 {
        var ch = UniChar(code)
        var g: CGGlyph = 0
        CTFontGetGlyphsForCharacters(font, &ch, &g, 1)
        glyphTable[code] = g
    }

    let palette: [CGColor] = [
        CGColor(red: 0.99, green: 0.91, blue: 0.45, alpha: 1),
        CGColor(red: 0.96, green: 0.56, blue: 0.56, alpha: 1),
        CGColor(red: 0.57, green: 0.87, blue: 0.62, alpha: 1),
        CGColor(red: 0.58, green: 0.77, blue: 0.98, alpha: 1),
        CGColor(red: 0.94, green: 0.95, blue: 0.96, alpha: 1)
    ]

    let iterations = 5
    var times: [Double] = []
    for _ in 0..<iterations {
        let t0 = nowSeconds()
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        var glyphs: [CGGlyph] = []
        var positions: [CGPoint] = []
        glyphs.reserveCapacity(visibleRows * visibleCols)
        positions.reserveCapacity(visibleRows * visibleCols)

        for r in 0..<visibleRows {
            let y = CGFloat(height) - 36.0 - CGFloat(r) * cellH
            let bytes = Array(alignment.sequences[r].rawSequence.utf8)
            for c in 0..<visibleCols {
                let b: UInt8 = c < bytes.count ? bytes[c] : 45
                let x = nameW + CGFloat(c) * cellW
                let colorIdx: Int
                switch b {
                case 65: colorIdx = 0
                case 84, 85: colorIdx = 1
                case 71: colorIdx = 2
                case 67: colorIdx = 3
                default: colorIdx = 4
                }
                ctx.setFillColor(palette[colorIdx])
                ctx.fill(CGRect(x: x, y: y, width: cellW, height: cellH))
                if b < 128 {
                    glyphs.append(glyphTable[Int(b)])
                    positions.append(CGPoint(x: x + 2.0, y: y + 4.0))
                }
            }
        }
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        if !glyphs.isEmpty {
            CTFontDrawGlyphs(font, glyphs, positions, glyphs.count, ctx)
        }
        times.append((nowSeconds() - t0) * 1000.0)
    }
    times.sort()
    return times[times.count / 2]
}

// MARK: - Mode 1: Headless Benchmark

func runBench(fastaPath: String) throws {
    let url = URL(fileURLWithPath: fastaPath)
    let tTotal0 = nowSeconds()
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let records = try FastaParser.parse(data: data)
    let tParseEnd = nowSeconds()

    let alignment = AlignmentResult.unalignedWorkspace(name: url.lastPathComponent, sequences: records)
    let tWorkspaceEnd = nowSeconds()

    let frameWrapped = benchmarkViewportFrameMS(alignment: alignment, wrapped: true)
    let frameCont = benchmarkViewportFrameMS(alignment: alignment, wrapped: false)
    let peakMB = currentPeakRSSMB()

    let payload: [String: Any] = [
        "tool": "SeqBench",
        "version": "0.6.1",
        "file": url.lastPathComponent,
        "file_size_bytes": data.count,
        "sequence_count": records.count,
        "alignment_length": alignment.alignmentLength,
        "parse_ms": round((tParseEnd - tTotal0) * 1000.0 * 100.0) / 100.0,
        "workspace_and_stats_ms": round((tWorkspaceEnd - tParseEnd) * 1000.0 * 100.0) / 100.0,
        "total_load_ms": round((tWorkspaceEnd - tTotal0) * 1000.0 * 100.0) / 100.0,
        "frame_wrapped_ms": round(frameWrapped * 100.0) / 100.0,
        "frame_continuous_ms": round(frameCont * 100.0) / 100.0,
        "peak_rss_mb": round(peakMB * 100.0) / 100.0
    ]
    let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    print(String(data: jsonData, encoding: .utf8) ?? "{}")
}

// MARK: - Standalone Vector PDF/PNG Renderer for GeneFamilyFigureLayout (Headless CLI)

func renderGeneFamilyPDFAndPNG(layout: GeneFamilyFigureLayout, pdfURL: URL, pngURL: URL) throws {
    let svg = GeneFamilyFigureSVGExporter.render(layout: layout)
    let size = layout.canvasSize

    // 绘制核心 PDF（通过 CoreGraphics，保证无 AppKit 窗口依赖且 100% 矢量）
    func drawAll(in ctx: CGContext) {
        let cfg = layout.config
        let fontSz = CGFloat(cfg.fontSize)
        ctx.saveGState()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        func nsColor(_ hex: String) -> NSColor {
            let c = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard c.count == 6, let v = UInt32(c, radix: 16) else { return .systemBlue }
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255.0,
                           green: CGFloat((v >> 8) & 0xFF) / 255.0,
                           blue: CGFloat(v & 0xFF) / 255.0, alpha: 1.0)
        }
        func drawTxt(_ text: String, at pt: CGPoint, font: NSFont, color: NSColor, center: Bool = false, right: Bool = false) {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let s = text as NSString
            let sz = s.size(withAttributes: attrs)
            var p = pt
            if center { p.x -= sz.width / 2 } else if right { p.x -= sz.width }
            s.draw(at: p, withAttributes: attrs)
        }

        if !cfg.title.isEmpty {
            drawTxt(cfg.title, at: CGPoint(x: 28, y: layout.titleY - 13), font: .boldSystemFont(ofSize: 13), color: nsColor("#111827"))
        }
        if layout.showTree {
            drawTxt("A  Phylogenetic Tree", at: CGPoint(x: layout.treeX, y: layout.panelHeaderY - 12), font: .boldSystemFont(ofSize: 11), color: nsColor("#111827"))
            ctx.setStrokeColor(nsColor("#1F2937").cgColor)
            ctx.setLineWidth(1.25)
            for e in layout.treeEdges { ctx.move(to: e.from); ctx.addLine(to: e.to) }
            ctx.strokePath()

            if cfg.showBootstrap {
                let supFont = NSFont.systemFont(ofSize: max(7.0, fontSz - 2.2))
                let haloAttrs: [NSAttributedString.Key: Any] = [
                    .font: supFont,
                    .foregroundColor: nsColor("#4B5563"),
                    .strokeColor: NSColor.white,
                    .strokeWidth: -3.5
                ]
                let fillAttrs: [NSAttributedString.Key: Any] = [
                    .font: supFont,
                    .foregroundColor: nsColor("#4B5563")
                ]
                for n in layout.treeNodes where !n.isLeaf {
                    guard let raw = n.support else { continue }
                    let pct = (raw <= 1.0 && raw >= 0.0) ? raw * 100.0 : raw
                    guard pct >= cfg.minSupportPercent else { continue }
                    let s = String(format: "%.0f", round(pct)) as NSString
                    let sz = s.size(withAttributes: fillAttrs)
                    let nearLeft = (n.point.x - layout.treeX) < 18.0
                    let pt = CGPoint(x: nearLeft ? (n.point.x + 3.0) : (n.point.x - 3.0 - sz.width), y: n.point.y - 11.0)
                    s.draw(at: pt, withAttributes: haloAttrs)
                    s.draw(at: pt, withAttributes: fillAttrs)
                }
            }
            if cfg.alignTipLabels && cfg.treeBranchStyle == .phylogram {
                let guideEnd = layout.labelX - 5
                ctx.saveGState()
                ctx.setStrokeColor(nsColor("#D1D5DB").cgColor)
                ctx.setLineWidth(0.75)
                ctx.setLineDash(phase: 0, lengths: [2, 2])
                for row in layout.rows where guideEnd > row.tipX + 4 {
                    ctx.move(to: CGPoint(x: row.tipX + 2, y: row.yCenter))
                    ctx.addLine(to: CGPoint(x: guideEnd, y: row.yCenter))
                }
                ctx.strokePath()
                ctx.restoreGState()
            }
        }

        let taxonFont = NSFont.systemFont(ofSize: fontSz)
        for row in layout.rows {
            drawTxt(row.leafName, at: CGPoint(x: layout.labelX, y: row.yCenter - fontSz * 0.62), font: taxonFont, color: nsColor("#1F2937"))
        }

        if layout.showDomain {
            drawTxt("B  Conserved Domains (aa)", at: CGPoint(x: layout.domainX, y: layout.panelHeaderY - 12), font: .boldSystemFont(ofSize: 11), color: nsColor("#111827"))
            let maxAA = CGFloat(max(1, layout.maxProteinLength))
            let boxH = min(13.0, CGFloat(cfg.rowHeight) * 0.58)
            for row in layout.rows {
                let bw = max(2.0, CGFloat(row.proteinLength) / maxAA * layout.domainPlotWidth)
                ctx.setStrokeColor(nsColor("#9CA3AF").cgColor)
                ctx.setLineWidth(1.6)
                ctx.move(to: CGPoint(x: layout.domainX, y: row.yCenter))
                ctx.addLine(to: CGPoint(x: layout.domainX + bw, y: row.yCenter))
                ctx.strokePath()
                for dom in row.domains {
                    let x1 = layout.domainX + CGFloat(max(0, dom.start - 1)) / maxAA * layout.domainPlotWidth
                    let x2 = layout.domainX + CGFloat(dom.end) / maxAA * layout.domainPlotWidth
                    let rect = CGRect(x: x1, y: row.yCenter - boxH / 2, width: max(3.0, x2 - x1), height: boxH)
                    let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
                    ctx.setFillColor(nsColor(dom.colorHex).cgColor)
                    ctx.addPath(path); ctx.fillPath()
                }
            }
        }

        if layout.showStructure {
            drawTxt("C  Gene Structure (5' → 3')", at: CGPoint(x: layout.structureX, y: layout.panelHeaderY - 12), font: .boldSystemFont(ofSize: 11), color: nsColor("#111827"))
            let maxBP = CGFloat(max(1, layout.maxGeneLength))
            let cdsH = min(11.5, CGFloat(cfg.rowHeight) * 0.52)
            let utrH = cdsH * 0.62
            for row in layout.rows {
                guard let gs = row.geneStructure else { continue }
                let sw = max(2.0, CGFloat(gs.geneLength) / maxBP * layout.structurePlotWidth)
                ctx.setStrokeColor(nsColor(cfg.intronColorHex).cgColor)
                ctx.setLineWidth(1.0)
                ctx.move(to: CGPoint(x: layout.structureX, y: row.yCenter))
                ctx.addLine(to: CGPoint(x: layout.structureX + sw, y: row.yCenter))
                ctx.strokePath()
                for seg in gs.segments {
                    let x1 = layout.structureX + CGFloat(seg.relativeStart) / maxBP * layout.structurePlotWidth
                    let x2 = layout.structureX + CGFloat(seg.relativeEnd) / maxBP * layout.structurePlotWidth
                    let isUTR = (seg.kind == .fivePrimeUTR || seg.kind == .threePrimeUTR)
                    let sh = isUTR ? utrH : cdsH
                    let rect = CGRect(x: x1, y: row.yCenter - sh / 2, width: max(1.8, x2 - x1), height: sh)
                    ctx.setFillColor(nsColor(isUTR ? cfg.utrColorHex : cfg.cdsColorHex).cgColor)
                    ctx.fill(rect)
                }
            }
        }

        // 底部标尺与图例
        let ry = layout.rulerY
        let axisFont = NSFont.systemFont(ofSize: 8.5)
        if layout.showTree {
            let bx1 = layout.treeX
            let bx2 = layout.treeX + max(24.0, min(layout.treePlotWidth * 0.65, layout.treeScaleBarLength))
            ctx.setStrokeColor(nsColor("#1F2937").cgColor); ctx.setLineWidth(1.2)
            ctx.move(to: CGPoint(x: bx1, y: ry)); ctx.addLine(to: CGPoint(x: bx2, y: ry)); ctx.strokePath()
            drawTxt(String(format: "%.3g", layout.treeScaleBarValue), at: CGPoint(x: (bx1 + bx2) / 2, y: ry + 4), font: axisFont, color: nsColor("#4B5563"), center: true)
        }
        func drawAxis(x: CGFloat, w: CGFloat, maxV: Int, unit: String) {
            ctx.setStrokeColor(nsColor("#6B7280").cgColor); ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: x, y: ry)); ctx.addLine(to: CGPoint(x: x + w, y: ry))
            let step = max(1, Int(GeneFamilyFigureEngine.niceStep(Double(maxV) / 4.0)))
            var v = 0
            while v <= maxV {
                let tx = x + CGFloat(v) / CGFloat(max(1, maxV)) * w
                ctx.move(to: CGPoint(x: tx, y: ry)); ctx.addLine(to: CGPoint(x: tx, y: ry + 4))
                let lbl = (unit == "bp" && maxV >= 4000) ? (v == 0 ? "0" : String(format: "%.1f kb", Double(v) / 1000.0)) : "\(v)"
                drawTxt(lbl, at: CGPoint(x: tx, y: ry + 5), font: axisFont, color: nsColor("#4B5563"), center: true)
                v += step
            }
            ctx.strokePath()
            drawTxt(unit, at: CGPoint(x: x + w + 4, y: ry - 4), font: axisFont, color: nsColor("#4B5563"))
        }
        if layout.showDomain { drawAxis(x: layout.domainX, w: layout.domainPlotWidth, maxV: layout.maxProteinLength, unit: "aa") }
        if layout.showStructure { drawAxis(x: layout.structureX, w: layout.structurePlotWidth, maxV: layout.maxGeneLength, unit: "bp") }

        var lx = layout.treeX
        let ly = layout.legendY
        let legendFont = NSFont.systemFont(ofSize: 9.0)
        for item in layout.domainLegendItems {
            ctx.setFillColor(nsColor(item.colorHex).cgColor)
            ctx.fill(CGRect(x: lx, y: ly - 8, width: 12, height: 9))
            drawTxt(item.label, at: CGPoint(x: lx + 16, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
            lx += max(72.0, CGFloat(item.label.count) * 6.0 + 30.0)
        }
        for (lbl, hex, bh) in [("CDS", cfg.cdsColorHex, CGFloat(9.0)), ("UTR", cfg.utrColorHex, CGFloat(5.5))] {
            ctx.setFillColor(nsColor(hex).cgColor)
            ctx.fill(CGRect(x: lx, y: ly - 3.5 - bh / 2, width: 12, height: bh))
            drawTxt(lbl, at: CGPoint(x: lx + 16, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
            lx += 58
        }
        ctx.setStrokeColor(nsColor(cfg.intronColorHex).cgColor); ctx.setLineWidth(1.3)
        ctx.move(to: CGPoint(x: lx, y: ly - 3.5)); ctx.addLine(to: CGPoint(x: lx + 14, y: ly - 3.5)); ctx.strokePath()
        drawTxt("Intron", at: CGPoint(x: lx + 18, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
        ctx.restoreGState()
    }

    // PDF
    let pdfData = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    if let consumer = CGDataConsumer(data: pdfData as CFMutableData),
       let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) {
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        drawAll(in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
        try (pdfData as Data).write(to: pdfURL, options: .atomic)
    }

    // 4x PNG (~300–600 DPI equivalent)
    let scale: CGFloat = 4.0
    if let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(ceil(size.width * scale)),
        pixelsHigh: Int(ceil(size.height * scale)),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) {
        rep.size = size
        if let baseCtx = NSGraphicsContext(bitmapImageRep: rep) {
            let ctx = baseCtx.cgContext
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            drawAll(in: ctx)
            NSGraphicsContext.restoreGraphicsState()
            if let png = rep.representation(using: .png, properties: [:]) {
                try png.write(to: pngURL, options: .atomic)
            }
        }
    }
    _ = svg
}

// MARK: - Mode 2: Real Plant Gene Family Case Study Runner

func runCaseStudy(fastaPath: String, gff3Path: String, hmmPaths: [String], outDirPath: String) async throws {
    let fm = FileManager.default
    let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
    try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

    let fastaURL = URL(fileURLWithPath: fastaPath)
    let gff3URL = URL(fileURLWithPath: gff3Path)
    let sequences = try FastaParser.parse(data: try Data(contentsOf: fastaURL))
    let gff3 = try GFF3Parser.parse(url: gff3URL, filterIDs: Set(sequences.map(\.name)))

    let toolPaths = ToolDetector.autoDetectPaths()
    var events: [ProvenanceEvent] = [
        ProvenanceEvent(
            category: .import,
            toolName: "SeqBench FASTA Parser",
            toolVersion: "0.6.1",
            parameters: ["source": fastaURL.lastPathComponent],
            inputSummary: fastaURL.lastPathComponent,
            outputSummary: "\(sequences.count) canonical protein sequences"
        ),
        ProvenanceEvent(
            category: .gff3,
            toolName: "SeqBench GFF3 Parser",
            toolVersion: "0.6.1",
            parameters: ["source": gff3URL.lastPathComponent],
            inputSummary: gff3URL.lastPathComponent,
            outputSummary: "\(gff3.totalGenesParsed) gene models (\(gff3.records.count) transcripts)"
        )
    ]

    // 1. Local HMMER (supports one or multiple HMM profiles)
    let hmmerReq = HMMERRequest(
        mode: .hmmsearch,
        hmmProfilePaths: hmmPaths,
        thresholdMode: .evalue,
        domainIEvalueCutoff: 1e-5,
        threads: ToolPaths.defaultHalfThreadCount,
        hmmerBinDir: toolPaths.hmmerBinDir
    )
    let hmmerReport = try await HMMERRunner.run(sequences: sequences, request: hmmerReq)
    try hmmerReport.toTSV().write(to: outDir.appendingPathComponent("AtWRKY_HMMER_domtblout.tsv"), atomically: true, encoding: .utf8)
    events.append(
        ProvenanceEvent(
            category: .hmmer,
            toolName: "HMMER (hmmsearch)",
            toolVersion: hmmerReport.hmmerVersion,
            parameters: ["profiles": hmmerReport.hmmProfileNames.joined(separator: ", "), "threshold": hmmerReport.thresholdSummary, "threads": "\(ToolPaths.defaultHalfThreadCount)"],
            inputSummary: "\(sequences.count) protein sequences",
            outputSummary: "\(hmmerReport.hits.count) domain hits across \(hmmerReport.matchedSequenceCount) proteins",
            citationKeys: ["hmmer"]
        )
    )

    // 2. Multiple Sequence Alignment (MAFFT Auto / L-INS-i)
    let alignRunner = AlignmentRunner()
    let alignment = try await alignRunner.run(
        sequences: sequences,
        name: "AtWRKY_TAIR10_MSA",
        engine: .mafftLinsi,
        toolPaths: toolPaths,
        threads: ToolPaths.defaultHalfThreadCount
    )
    let mafftVer = ToolDetector.probeTool(name: "MAFFT", path: toolPaths.mafftPath, args: ["--version"]).versionText
    try AlignmentExporter.toFASTA(alignment).write(to: outDir.appendingPathComponent("AtWRKY_TAIR10_MAFFT_LINSi.faa"), atomically: true, encoding: .utf8)
    events.append(
        ProvenanceEvent(
            category: .alignment,
            toolName: "MAFFT (L-INS-i)",
            toolVersion: mafftVer,
            parameters: ["threads": "\(ToolPaths.defaultHalfThreadCount)", "columns": "\(alignment.alignmentLength)"],
            inputSummary: "\(sequences.count) protein sequences",
            outputSummary: "\(alignment.alignmentLength) aligned columns",
            citationKeys: ["mafft"]
        )
    )

    // 3. ML Phylogenetic Tree (FastTree JTT+CAT, midpoint rooted + ladderized)
    let treeRunner = TreeRunner()
    var tree = try await treeRunner.run(
        alignment: alignment,
        name: "AtWRKY_TAIR10_FastTree",
        method: .fastTree,
        fastTreeModel: .jttCat,
        bootstrapReplicates: 0,
        toolPaths: toolPaths,
        threads: ToolPaths.defaultHalfThreadCount
    )
    tree.root = TreeOperations.ladderize(TreeOperations.midpointRoot(tree.root), ascending: false)
    tree.newick = NewickSerializer.serialize(tree.root)
    let ftVer = ToolDetector.probeTool(name: "FastTree", path: toolPaths.fastTreePath, args: ["-help"]).versionText
    try tree.newick.write(to: outDir.appendingPathComponent("AtWRKY_TAIR10_FastTree.nwk"), atomically: true, encoding: .utf8)
    try TreeExporter.toSVG(root: tree.root, options: TreeRenderOptions()).write(
        to: outDir.appendingPathComponent("AtWRKY_TAIR10_Tree.svg"), atomically: true, encoding: .utf8
    )
    events.append(
        ProvenanceEvent(
            category: .phylogeny,
            toolName: "FastTree (Approx. ML)",
            toolVersion: ftVer,
            parameters: ["model": "JTT+CAT", "rooting": "Midpoint + Ladderized", "threads": "\(ToolPaths.defaultHalfThreadCount)"],
            inputSummary: "\(tree.root.leafCount) aligned taxa",
            outputSummary: "ML phylogenetic tree (\(tree.root.leafCount) leaves)",
            citationKeys: ["fasttree"]
        )
    )

    // 4. ExPASy ProtParam Batch Table S1
    let protTSV = ProteinPropertiesEngine.toTSV(sequences.map { ProteinPropertiesEngine.analyze(sequence: $0.rawSequence, name: $0.name) })
    try protTSV.write(to: outDir.appendingPathComponent("Table_S1_AtWRKY_ProtParam.tsv"), atomically: true, encoding: .utf8)
    events.append(
        ProvenanceEvent(
            category: .protparam,
            toolName: "SeqBench ProtParam Engine",
            toolVersion: "0.6.1",
            parameters: ["formula": "Bjellqvist pI + Guruprasad 1990 DIWV + Ikai Aliphatic + Kyte-Doolittle GRAVY"],
            inputSummary: "\(sequences.count) proteins",
            outputSummary: "Table_S1_AtWRKY_ProtParam.tsv (\(sequences.count) rows)",
            citationKeys: ["protparam_guruprasad"]
        )
    )

    // 5. Combined 3-Panel Publication Vector Figure (Figure 2)
    var figCfg = GeneFamilyFigureConfig()
    figCfg.title = "Arabidopsis thaliana (TAIR10) WRKY Gene Family: Phylogeny, HMMER Domains & Exon–Intron Structure"
    figCfg.rowHeight = 16.0
    figCfg.fontSize = 8.5
    figCfg.treeWidth = 240.0
    figCfg.domainWidth = 260.0
    figCfg.structureWidth = 260.0
    figCfg.palette = .okabeIto

    let layout = GeneFamilyFigureEngine.computeLayout(
        tree: tree,
        hmmerReport: hmmerReport,
        interProReport: nil,
        gff3Result: gff3,
        sequences: sequences,
        config: figCfg
    )
    let figSVG = GeneFamilyFigureSVGExporter.render(layout: layout)
    try figSVG.write(to: outDir.appendingPathComponent("Figure2_AtWRKY_Tree_Domain_GeneStructure.svg"), atomically: true, encoding: .utf8)
    try renderGeneFamilyPDFAndPNG(
        layout: layout,
        pdfURL: outDir.appendingPathComponent("Figure2_AtWRKY_Tree_Domain_GeneStructure.pdf"),
        pngURL: outDir.appendingPathComponent("Figure2_AtWRKY_Tree_Domain_GeneStructure.png")
    )

    // 6. Save Portable .seqbench Workspace + Methods & Provenance
    let snapshot = WorkspaceSnapshot(
        workspaceName: "AtWRKY_TAIR10_case_study",
        sequences: sequences,
        alignments: [alignment],
        trees: [tree],
        hmmerReportsByAlignment: [alignment.id.uuidString: hmmerReport],
        geneStructuresByAlignment: [alignment.id.uuidString: gff3],
        provenanceEvents: events,
        selection: .alignment(alignment.id),
        activeAlignmentTabRaw: "GeneFamily"
    )
    try WorkspaceArchiveCodec.save(snapshot, to: outDir.appendingPathComponent("AtWRKY_TAIR10_case_study.seqbench"))

    let bundle = MethodsProvenanceGenerator.generate(snapshot: snapshot, appVersion: "0.6.1")
    let fullMD = """
    # Methods & Reproducibility Provenance (Arabidopsis thaliana TAIR10 WRKY Case Study)

    ## Methods (English)

    \(bundle.methodsParagraphEN)

    ## 方法描述（中文）

    \(bundle.methodsParagraphZH)

    ## Analysis Provenance Table

    \(bundle.provenanceMarkdownTable)
    """
    try fullMD.write(to: outDir.appendingPathComponent("METHODS_AND_PROVENANCE.md"), atomically: true, encoding: .utf8)
    try bundle.bibtex.write(to: outDir.appendingPathComponent("references.bib"), atomically: true, encoding: .utf8)
    try bundle.manifestJSON.write(to: outDir.appendingPathComponent("provenance.json"), atomically: true, encoding: .utf8)

    let summary: [String: Any] = [
        "sequences": sequences.count,
        "alignment_columns": alignment.alignmentLength,
        "tree_leaves": tree.root.leafCount,
        "hmmer_hits": hmmerReport.hits.count,
        "hmmer_matched_seqs": hmmerReport.matchedSequenceCount,
        "gff3_matched_rows": layout.matchedStructureRows,
        "domain_matched_rows": layout.matchedDomainRows,
        "output_dir": outDir.path
    ]
    let sumData = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    print(String(data: sumData, encoding: .utf8) ?? "{}")
}

// MARK: - CLI Entrypoint

@main
struct SeqBenchBenchCLI {
    static func main() async {
        let args = CommandLine.arguments
        do {
            if let idx = args.firstIndex(of: "--bench"), idx + 1 < args.count {
                try runBench(fastaPath: args[idx + 1])
            } else if args.contains("--case-study"),
                      let fIdx = args.firstIndex(of: "--fasta"), fIdx + 1 < args.count,
                      let gIdx = args.firstIndex(of: "--gff3"), gIdx + 1 < args.count,
                      let oIdx = args.firstIndex(of: "--out"), oIdx + 1 < args.count {
                var hmmPaths: [String] = []
                for idx in args.indices where args[idx] == "--hmm" && idx + 1 < args.count {
                    hmmPaths.append(contentsOf: args[idx + 1].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
                }
                guard !hmmPaths.isEmpty else {
                    fputs("ERROR: --hmm requires at least one profile path\n", stderr)
                    exit(2)
                }
                try await runCaseStudy(
                    fastaPath: args[fIdx + 1],
                    gff3Path: args[gIdx + 1],
                    hmmPaths: hmmPaths,
                    outDirPath: args[oIdx + 1]
                )
            } else {
                fputs("Usage:\n  SeqBenchBench --bench <fasta>\n  SeqBenchBench --case-study --fasta <fa> --gff3 <gff3> --hmm <hmm> --out <dir>\n", stderr)
                exit(2)
            }
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
