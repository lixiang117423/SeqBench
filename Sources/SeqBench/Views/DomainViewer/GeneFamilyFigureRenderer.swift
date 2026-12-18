import AppKit
import CoreGraphics
import SwiftUI
import SeqBenchCore

/// 基因家族三联矢量图 CoreGraphics 渲染器（屏幕预览、真矢量 PDF、600 DPI PNG 共用同一布局）
enum GeneFamilyFigureRenderer {
    static func draw(layout: GeneFamilyFigureLayout, in ctx: CGContext) {
        let cfg = layout.config
        let size = layout.canvasSize
        let fontSz = CGFloat(cfg.fontSize)

        ctx.saveGState()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        // 标题
        let titleText = cfg.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !titleText.isEmpty {
            drawText(
                titleText,
                at: CGPoint(x: 28, y: layout.titleY - 13),
                font: .boldSystemFont(ofSize: 13),
                color: nsColor("#111827")
            )
        }

        // 面板标题（A / B / C）
        var letterIdx = 0
        let letters = ["A", "B", "C"]
        func nextPrefix() -> String {
            let l = letterIdx < letters.count ? letters[letterIdx] : ""
            letterIdx += 1
            return cfg.showPanelLetters ? "\(l)  " : ""
        }

        if layout.showTree {
            drawText(
                nextPrefix() + "Phylogenetic Tree",
                at: CGPoint(x: layout.treeX, y: layout.panelHeaderY - 12),
                font: .boldSystemFont(ofSize: 11),
                color: nsColor("#111827")
            )
        }
        if layout.showDomain {
            drawText(
                nextPrefix() + "Conserved Domains (aa)",
                at: CGPoint(x: layout.domainX, y: layout.panelHeaderY - 12),
                font: .boldSystemFont(ofSize: 11),
                color: nsColor("#111827")
            )
        }
        if layout.showStructure {
            drawText(
                nextPrefix() + "Gene Structure (5' → 3')",
                at: CGPoint(x: layout.structureX, y: layout.panelHeaderY - 12),
                font: .boldSystemFont(ofSize: 11),
                color: nsColor("#111827")
            )
        }

        // Panel A: 进化树边 + Bootstrap + 虚线引导
        if layout.showTree {
            ctx.setStrokeColor(nsColor("#1F2937").cgColor)
            ctx.setLineWidth(1.25)
            ctx.setLineCap(.round)
            for e in layout.treeEdges {
                ctx.move(to: e.from)
                ctx.addLine(to: e.to)
            }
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
                    guard let rawSup = n.support else { continue }
                    let pct = (rawSup <= 1.0 && rawSup >= 0.0) ? rawSup * 100.0 : rawSup
                    guard pct >= cfg.minSupportPercent else { continue }
                    let text = String(format: "%.0f", round(pct)) as NSString
                    let sz = text.size(withAttributes: fillAttrs)
                    let nearLeft = (n.point.x - layout.treeX) < 18.0
                    let drawX = nearLeft ? (n.point.x + 3.0) : (n.point.x - 3.0 - sz.width)
                    let drawY = n.point.y - 11.5
                    let pt = CGPoint(x: drawX, y: drawY)
                    text.draw(at: pt, withAttributes: haloAttrs)
                    text.draw(at: pt, withAttributes: fillAttrs)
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

        // 分类单元名称列
        let taxonFont = NSFont.systemFont(ofSize: fontSz)
        for row in layout.rows {
            drawText(
                row.leafName,
                at: CGPoint(x: layout.labelX, y: row.yCenter - fontSz * 0.62),
                font: taxonFont,
                color: nsColor("#1F2937")
            )
        }

        // Panel B: 保守结构域轨道
        if layout.showDomain {
            let maxAA = CGFloat(max(1, layout.maxProteinLength))
            let boxH = min(13.0, CGFloat(cfg.rowHeight) * 0.58)
            let cornerR: CGFloat = cfg.domainShape == .sharpJournal ? 0.5 : (cfg.domainShape == .capsule ? boxH / 2.0 : 3.0)
            let domFont = NSFont.systemFont(ofSize: 8.0, weight: .semibold)

            for row in layout.rows {
                let backboneW = max(2.0, CGFloat(row.proteinLength) / maxAA * layout.domainPlotWidth)
                ctx.setStrokeColor(nsColor("#9CA3AF").cgColor)
                ctx.setLineWidth(1.8)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: layout.domainX, y: row.yCenter))
                ctx.addLine(to: CGPoint(x: layout.domainX + backboneW, y: row.yCenter))
                ctx.strokePath()

                for dom in row.domains {
                    let x1 = layout.domainX + CGFloat(max(0, dom.start - 1)) / maxAA * layout.domainPlotWidth
                    let x2 = layout.domainX + CGFloat(dom.end) / maxAA * layout.domainPlotWidth
                    let bw = max(3.0, x2 - x1)
                    let rect = CGRect(x: x1, y: row.yCenter - boxH / 2.0, width: bw, height: boxH)
                    let path = CGPath(roundedRect: rect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
                    ctx.setFillColor(nsColor(dom.colorHex).cgColor)
                    ctx.addPath(path)
                    ctx.fillPath()
                    ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.28).cgColor)
                    ctx.setLineWidth(0.6)
                    ctx.addPath(path)
                    ctx.strokePath()

                    if bw >= 34 {
                        let shortLbl = dom.label.count > 10 ? String(dom.label.prefix(9)) + "…" : dom.label
                        let lblColor = isLightColor(dom.colorHex) ? nsColor("#111827") : NSColor.white
                        drawText(
                            shortLbl,
                            at: CGPoint(x: rect.midX, y: rect.midY - 5.2),
                            font: domFont,
                            color: lblColor,
                            centered: true
                        )
                    }
                }
            }
        }

        // Panel C: 外显子-内含子基因结构
        if layout.showStructure {
            let maxBP = CGFloat(max(1, layout.maxGeneLength))
            let cdsH = min(11.5, CGFloat(cfg.rowHeight) * 0.52)
            let utrH = cdsH * 0.62
            let cdsColor = nsColor(cfg.cdsColorHex).cgColor
            let utrColor = nsColor(cfg.utrColorHex).cgColor
            let intronColor = nsColor(cfg.intronColorHex).cgColor

            for row in layout.rows {
                guard let gs = row.geneStructure else {
                    ctx.saveGState()
                    ctx.setStrokeColor(nsColor("#E5E7EB").cgColor)
                    ctx.setLineWidth(1.0)
                    ctx.setLineDash(phase: 0, lengths: [2, 2])
                    ctx.move(to: CGPoint(x: layout.structureX, y: row.yCenter))
                    ctx.addLine(to: CGPoint(x: layout.structureX + 24, y: row.yCenter))
                    ctx.strokePath()
                    ctx.restoreGState()
                    continue
                }

                let spanW = max(2.0, CGFloat(gs.geneLength) / maxBP * layout.structurePlotWidth)
                ctx.setStrokeColor(intronColor)
                ctx.setLineWidth(1.1)
                ctx.move(to: CGPoint(x: layout.structureX, y: row.yCenter))
                ctx.addLine(to: CGPoint(x: layout.structureX + spanW, y: row.yCenter))
                ctx.strokePath()

                for seg in gs.segments {
                    let x1 = layout.structureX + CGFloat(seg.relativeStart) / maxBP * layout.structurePlotWidth
                    let x2 = layout.structureX + CGFloat(seg.relativeEnd) / maxBP * layout.structurePlotWidth
                    let sw = max(1.8, x2 - x1)
                    let isUTR = (seg.kind == .fivePrimeUTR || seg.kind == .threePrimeUTR)
                    let sh = isUTR ? utrH : cdsH
                    let rect = CGRect(x: x1, y: row.yCenter - sh / 2.0, width: sw, height: sh)
                    let path = CGPath(roundedRect: rect, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
                    ctx.setFillColor(isUTR ? utrColor : cdsColor)
                    ctx.addPath(path)
                    ctx.fillPath()
                }
            }
        }

        // 底部标尺
        let ry = layout.rulerY
        let axisFont = NSFont.systemFont(ofSize: 8.5)
        if layout.showTree && cfg.treeBranchStyle == .phylogram {
            let bx1 = layout.treeX
            let bx2 = layout.treeX + max(24.0, min(layout.treePlotWidth * 0.65, layout.treeScaleBarLength))
            ctx.setStrokeColor(nsColor("#1F2937").cgColor)
            ctx.setLineWidth(1.3)
            ctx.move(to: CGPoint(x: bx1, y: ry))
            ctx.addLine(to: CGPoint(x: bx2, y: ry))
            ctx.move(to: CGPoint(x: bx1, y: ry - 3))
            ctx.addLine(to: CGPoint(x: bx1, y: ry + 3))
            ctx.move(to: CGPoint(x: bx2, y: ry - 3))
            ctx.addLine(to: CGPoint(x: bx2, y: ry + 3))
            ctx.strokePath()
            drawText(
                String(format: "%.3g", layout.treeScaleBarValue),
                at: CGPoint(x: (bx1 + bx2) / 2.0, y: ry + 4),
                font: axisFont,
                color: nsColor("#4B5563"),
                centered: true
            )
        }

        if layout.showDomain {
            drawAxis(ctx: ctx, x: layout.domainX, y: ry, width: layout.domainPlotWidth, maxValue: layout.maxProteinLength, unit: "aa", font: axisFont)
        }
        if layout.showStructure {
            drawAxis(ctx: ctx, x: layout.structureX, y: ry, width: layout.structurePlotWidth, maxValue: layout.maxGeneLength, unit: "bp", font: axisFont)
        }

        // 底部图例
        let legendFont = NSFont.systemFont(ofSize: 9.0)
        var lx = layout.treeX
        var ly = layout.legendY
        let maxLegendX = size.width - 120

        for item in layout.domainLegendItems {
            if lx > maxLegendX {
                lx = layout.treeX
                ly += 18
            }
            let r = CGRect(x: lx, y: ly - 8, width: 12, height: 9)
            let p = CGPath(roundedRect: r, cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.setFillColor(nsColor(item.colorHex).cgColor)
            ctx.addPath(p)
            ctx.fillPath()
            drawText(item.label, at: CGPoint(x: lx + 16, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
            lx += max(72.0, CGFloat(item.label.count) * 6.0 + 30.0)
        }

        if layout.showStructure {
            for (lbl, hex, bh) in [("CDS", cfg.cdsColorHex, CGFloat(9.0)), ("UTR", cfg.utrColorHex, CGFloat(5.5))] {
                if lx > maxLegendX {
                    lx = layout.treeX
                    ly += 18
                }
                let r = CGRect(x: lx, y: ly - 3.5 - bh / 2.0, width: 12, height: bh)
                ctx.setFillColor(nsColor(hex).cgColor)
                ctx.fill(r)
                drawText(lbl, at: CGPoint(x: lx + 16, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
                lx += 58
            }
            if lx > maxLegendX {
                lx = layout.treeX
                ly += 18
            }
            ctx.setStrokeColor(nsColor(cfg.intronColorHex).cgColor)
            ctx.setLineWidth(1.3)
            ctx.move(to: CGPoint(x: lx, y: ly - 3.5))
            ctx.addLine(to: CGPoint(x: lx + 14, y: ly - 3.5))
            ctx.strokePath()
            drawText("Intron", at: CGPoint(x: lx + 18, y: ly - 9.5), font: legendFont, color: nsColor("#1F2937"))
        }

        ctx.restoreGState()
    }

    static func toPDFData(layout: GeneFamilyFigureLayout) -> Data {
        let size = layout.canvasSize
        let mutableData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(layout: layout, in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
        return mutableData as Data
    }

    static func toPNGData(layout: GeneFamilyFigureLayout, scale: CGFloat = 4.0) -> Data? {
        let size = layout.canvasSize
        let pixelW = max(1, Int(ceil(size.width * scale)))
        let pixelH = max(1, Int(ceil(size.height * scale)))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        rep.size = size
        guard let baseCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let ctx = baseCtx.cgContext
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(layout: layout, in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func drawAxis(ctx: CGContext, x: CGFloat, y: CGFloat, width: CGFloat, maxValue: Int, unit: String, font: NSFont) {
        ctx.setStrokeColor(nsColor("#6B7280").cgColor)
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: x + width, y: y))
        let step = max(1, Int(GeneFamilyFigureEngine.niceStep(Double(maxValue) / 4.0)))
        var v = 0
        while v <= maxValue {
            let tx = x + CGFloat(v) / CGFloat(max(1, maxValue)) * width
            ctx.move(to: CGPoint(x: tx, y: y))
            ctx.addLine(to: CGPoint(x: tx, y: y + 4))
            let lbl: String
            if unit == "bp" && maxValue >= 4000 {
                lbl = v == 0 ? "0" : String(format: "%.1f kb", Double(v) / 1000.0)
            } else {
                lbl = v == 0 ? "0" : "\(v)"
            }
            drawText(lbl, at: CGPoint(x: tx, y: y + 5), font: font, color: nsColor("#4B5563"), centered: true)
            v += step
        }
        ctx.strokePath()
        drawText(unit, at: CGPoint(x: x + width + 4, y: y - 4), font: font, color: nsColor("#4B5563"))
    }

    private static func drawText(
        _ text: String,
        at point: CGPoint,
        font: NSFont,
        color: NSColor,
        centered: Bool = false,
        alignRight: Bool = false
    ) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let nsStr = text as NSString
        let sz = nsStr.size(withAttributes: attrs)
        var drawPt = point
        if centered {
            drawPt.x -= sz.width / 2.0
        } else if alignRight {
            drawPt.x -= sz.width
        }
        nsStr.draw(at: drawPt, withAttributes: attrs)
    }

    private static func nsColor(_ hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return .systemBlue }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    private static func isLightColor(_ hex: String) -> Bool {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return false }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.62
    }
}

/// 三联图原生 AppKit 交互画布视图
struct GeneFamilyFigureCanvasView: NSViewRepresentable {
    let layout: GeneFamilyFigureLayout
    let zoom: CGFloat

    func makeNSView(context: Context) -> GeneFamilyFigureNSView {
        GeneFamilyFigureNSView()
    }

    func updateNSView(_ nsView: GeneFamilyFigureNSView, context: Context) {
        nsView.layout = layout
        nsView.zoom = zoom
        nsView.invalidateIntrinsicContentSize()
        nsView.needsDisplay = true
    }
}

final class GeneFamilyFigureNSView: NSView {
    var layout: GeneFamilyFigureLayout?
    var zoom: CGFloat = 1.0

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        guard let l = layout else { return NSSize(width: 600, height: 320) }
        return NSSize(width: l.canvasSize.width * zoom, height: l.canvasSize.height * zoom)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.scaleBy(x: zoom, y: zoom)
        GeneFamilyFigureRenderer.draw(layout: layout, in: ctx)
        ctx.restoreGState()
    }
}
