import AppKit
import CoreGraphics
import Foundation
import SeqBenchCore

/// 虚拟琼脂糖凝胶单泳道数据
public struct VirtualGelLane: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let fragments: [Int]
    public let brightBands: Set<Int>
    public let isLadder: Bool

    public init(id: String, title: String, fragments: [Int], brightBands: Set<Int> = [], isLadder: Bool = false) {
        self.id = id
        self.title = title
        self.fragments = fragments
        self.brightBands = brightBands
        self.isLadder = isLadder
    }
}

/// 高精度 CoreGraphics + SVG 矢量科研绘图渲染器（Kyte-Doolittle 亲疏水图 / GC 滑窗图 / 虚拟琼脂糖电泳胶）
public enum MolecularPlotRenderer {

    // MARK: - 通用 PDF / PNG 导出包装

    private static func makePDFData(size: CGSize, draw: (CGContext, CGSize) -> Void) -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }
        ctx.beginPDFPage(nil)
        // 翻转坐标系以与 Flipped UI / SVG 坐标一致
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx, size)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    private static func makePNGData(size: CGSize, scale: CGFloat = 4.0, draw: (CGContext, CGSize) -> Void) -> Data? {
        let pxW = max(1, Int(size.width * scale))
        let pxH = max(1, Int(size.height * scale))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = gctx
        let ctx = gctx.cgContext
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx, size)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func drawText(
        _ text: String,
        at point: CGPoint,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left,
        maxWidth: CGFloat? = nil
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let nsStr = text as NSString
        if let mw = maxWidth {
            let rect = CGRect(x: point.x, y: point.y, width: mw, height: font.pointSize * 1.6)
            nsStr.draw(in: rect, withAttributes: attrs)
        } else {
            nsStr.draw(at: point, withAttributes: attrs)
        }
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: - 1. Kyte-Doolittle 亲疏水滑窗曲线

    public static func drawHydropathy(
        in ctx: CGContext,
        size: CGSize,
        points: [HydropathyPoint],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showTMThreshold: Bool = true
    ) {
        let marginL: CGFloat = 58
        let marginR: CGFloat = 24
        let marginT: CGFloat = 36
        let marginB: CGFloat = 40
        let plotRect = CGRect(
            x: marginL,
            y: marginT,
            width: max(40, size.width - marginL - marginR),
            height: max(40, size.height - marginT - marginB)
        )

        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        // 标题
        let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let labelFont = NSFont.systemFont(ofSize: 10, weight: .regular)
        let monoFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        drawText(
            "\(sequenceName) — Kyte-Doolittle Hydropathy (Window = \(windowSize) aa)",
            at: CGPoint(x: marginL, y: 11),
            font: titleFont,
            color: NSColor(white: 0.12, alpha: 1.0)
        )

        let yMin: Double = -4.5
        let yMax: Double = 4.5
        func xFor(_ pos: Int) -> CGFloat {
            let denom = max(1.0, Double(max(1, sequenceLength - 1)))
            return plotRect.minX + CGFloat(Double(pos - 1) / denom) * plotRect.width
        }
        func yFor(_ val: Double) -> CGFloat {
            let clamped = max(yMin, min(yMax, val))
            let t = (yMax - clamped) / (yMax - yMin)
            return plotRect.minY + CGFloat(t) * plotRect.height
        }

        // 水平网格线
        let yTicks: [Double] = [-4, -2, 0, 2, 4]
        for tick in yTicks {
            let y = yFor(tick)
            ctx.setStrokeColor(tick == 0 ? NSColor(white: 0.45, alpha: 1).cgColor : NSColor(white: 0.90, alpha: 1).cgColor)
            ctx.setLineWidth(tick == 0 ? 1.0 : 0.6)
            ctx.move(to: CGPoint(x: plotRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
            ctx.strokePath()
            drawText(
                String(format: "%.0f", tick),
                at: CGPoint(x: 6, y: y - 6),
                font: monoFont,
                color: NSColor(white: 0.35, alpha: 1),
                alignment: .right,
                maxWidth: marginL - 12
            )
        }

        // 跨膜螺旋参考阈值线 (+1.6)
        if showTMThreshold {
            let yTM = yFor(1.6)
            ctx.saveGState()
            ctx.setStrokeColor(NSColor(red: 0.78, green: 0.20, blue: 0.16, alpha: 0.75).cgColor)
            ctx.setLineWidth(0.9)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.move(to: CGPoint(x: plotRect.minX, y: yTM))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: yTM))
            ctx.strokePath()
            ctx.restoreGState()
            drawText(
                "TM ≥ 1.6",
                at: CGPoint(x: plotRect.maxX - 54, y: yTM - 13),
                font: NSFont.systemFont(ofSize: 8.5, weight: .medium),
                color: NSColor(red: 0.78, green: 0.20, blue: 0.16, alpha: 0.9)
            )
        }

        // 曲线填充与折线
        if points.count >= 2 {
            let zeroY = yFor(0.0)

            // 疏水区 (>0) 暖色半透明填充
            ctx.saveGState()
            ctx.clip(to: CGRect(x: plotRect.minX, y: plotRect.minY, width: plotRect.width, height: zeroY - plotRect.minY))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: xFor(points[0].position), y: zeroY))
            for pt in points {
                ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yFor(pt.score)))
            }
            ctx.addLine(to: CGPoint(x: xFor(points.last!.position), y: zeroY))
            ctx.closePath()
            ctx.setFillColor(NSColor(red: 0.85, green: 0.37, blue: 0.0, alpha: 0.18).cgColor) // Okabe-Ito vermillion tint
            ctx.fillPath()
            ctx.restoreGState()

            // 亲水区 (<0) 冷色半透明填充
            ctx.saveGState()
            ctx.clip(to: CGRect(x: plotRect.minX, y: zeroY, width: plotRect.width, height: plotRect.maxY - zeroY))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: xFor(points[0].position), y: zeroY))
            for pt in points {
                ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yFor(pt.score)))
            }
            ctx.addLine(to: CGPoint(x: xFor(points.last!.position), y: zeroY))
            ctx.closePath()
            ctx.setFillColor(NSColor(red: 0.0, green: 0.45, blue: 0.70, alpha: 0.15).cgColor) // Okabe-Ito blue tint
            ctx.fillPath()
            ctx.restoreGState()

            // 主折线
            ctx.beginPath()
            ctx.move(to: CGPoint(x: xFor(points[0].position), y: yFor(points[0].score)))
            for pt in points.dropFirst() {
                ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yFor(pt.score)))
            }
            ctx.setStrokeColor(NSColor(red: 0.0, green: 0.42, blue: 0.68, alpha: 1.0).cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokePath()
        }

        // 外框与 X 轴刻度
        ctx.setStrokeColor(NSColor(white: 0.25, alpha: 1).cgColor)
        ctx.setLineWidth(0.9)
        ctx.stroke(plotRect)

        let xTickCount = 5
        for i in 0...xTickCount {
            let pos = max(1, Int(round(Double(sequenceLength) * Double(i) / Double(xTickCount))))
            let x = plotRect.minX + CGFloat(i) / CGFloat(xTickCount) * plotRect.width
            ctx.move(to: CGPoint(x: x, y: plotRect.maxY))
            ctx.addLine(to: CGPoint(x: x, y: plotRect.maxY + 4))
            ctx.strokePath()
            drawText(
                "\(pos)",
                at: CGPoint(x: x - 24, y: plotRect.maxY + 6),
                font: monoFont,
                color: NSColor(white: 0.3, alpha: 1),
                alignment: .center,
                maxWidth: 48
            )
        }

        drawText(
            "Residue Position (aa)",
            at: CGPoint(x: plotRect.midX - 65, y: size.height - 16),
            font: labelFont,
            color: NSColor(white: 0.2, alpha: 1),
            alignment: .center,
            maxWidth: 130
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    public static func hydropathyPDF(
        points: [HydropathyPoint],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showTMThreshold: Bool = true,
        size: CGSize = CGSize(width: 720, height: 280)
    ) -> Data {
        makePDFData(size: size) { ctx, sz in
            drawHydropathy(
                in: ctx, size: sz, points: points, sequenceName: sequenceName,
                sequenceLength: sequenceLength, windowSize: windowSize, showTMThreshold: showTMThreshold
            )
        }
    }

    public static func hydropathyPNG(
        points: [HydropathyPoint],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showTMThreshold: Bool = true,
        size: CGSize = CGSize(width: 720, height: 280)
    ) -> Data? {
        makePNGData(size: size, scale: 4.0) { ctx, sz in
            drawHydropathy(
                in: ctx, size: sz, points: points, sequenceName: sequenceName,
                sequenceLength: sequenceLength, windowSize: windowSize, showTMThreshold: showTMThreshold
            )
        }
    }

    public static func hydropathySVG(
        points: [HydropathyPoint],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showTMThreshold: Bool = true,
        size: CGSize = CGSize(width: 720, height: 280)
    ) -> String {
        let marginL = 58.0, marginR = 24.0, marginT = 36.0, marginB = 40.0
        let pw = Double(size.width) - marginL - marginR
        let ph = Double(size.height) - marginT - marginB
        let yMin = -4.5, yMax = 4.5
        func xFor(_ pos: Int) -> Double {
            marginL + (Double(pos - 1) / max(1.0, Double(max(1, sequenceLength - 1)))) * pw
        }
        func yFor(_ v: Double) -> Double {
            let clamped = max(yMin, min(yMax, v))
            return marginT + ((yMax - clamped) / (yMax - yMin)) * ph
        }

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(Int(size.width))" height="\(Int(size.height))" viewBox="0 0 \(Int(size.width)) \(Int(size.height))">
          <rect width="100%" height="100%" fill="#FFFFFF"/>
          <text x="\(marginL)" y="22" font-family="Arial, Helvetica, sans-serif" font-size="12" font-weight="600" fill="#1E1E1E">\(xmlEscape(sequenceName)) — Kyte-Doolittle Hydropathy (Window = \(windowSize) aa)</text>
        """
        for tick in [-4.0, -2.0, 0.0, 2.0, 4.0] {
            let y = yFor(tick)
            let stroke = tick == 0 ? "#737373" : "#E5E5E5"
            svg += "\n  <line x1=\"\(marginL)\" y1=\"\(String(format: "%.2f", y))\" x2=\"\(marginL + pw)\" y2=\"\(String(format: "%.2f", y))\" stroke=\"\(stroke)\" stroke-width=\"\(tick == 0 ? 1.0 : 0.6)\"/>"
            svg += "\n  <text x=\"\(marginL - 8)\" y=\"\(String(format: "%.2f", y + 3.5))\" text-anchor=\"end\" font-family=\"Arial, sans-serif\" font-size=\"9.5\" fill=\"#555555\">\(Int(tick))</text>"
        }
        if showTMThreshold {
            let yTM = yFor(1.6)
            svg += "\n  <line x1=\"\(marginL)\" y1=\"\(String(format: "%.2f", yTM))\" x2=\"\(marginL + pw)\" y2=\"\(String(format: "%.2f", yTM))\" stroke=\"#C73328\" stroke-width=\"0.9\" stroke-dasharray=\"4,3\"/>"
            svg += "\n  <text x=\"\(marginL + pw - 4)\" y=\"\(String(format: "%.2f", yTM - 4))\" text-anchor=\"end\" font-family=\"Arial, sans-serif\" font-size=\"8.5\" fill=\"#C73328\">TM ≥ 1.6</text>"
        }
        if points.count >= 2 {
            let poly = points.map { "\(String(format: "%.2f", xFor($0.position))),\(String(format: "%.2f", yFor($0.score)))" }.joined(separator: " ")
            svg += "\n  <polyline fill=\"none\" stroke=\"#006BAD\" stroke-width=\"1.4\" points=\"\(poly)\"/>"
        }
        svg += "\n  <rect x=\"\(marginL)\" y=\"\(marginT)\" width=\"\(pw)\" height=\"\(ph)\" fill=\"none\" stroke=\"#404040\" stroke-width=\"0.9\"/>"
        svg += "\n  <text x=\"\(marginL + pw / 2)\" y=\"\(Double(size.height) - 8)\" text-anchor=\"middle\" font-family=\"Arial, sans-serif\" font-size=\"10\" fill=\"#333333\">Residue Position (aa)</text>"
        svg += "\n</svg>\n"
        return svg
    }

    // MARK: - 2. 核酸 GC% 滑窗与 CpG 岛图

    public static func drawNucleicGC(
        in ctx: CGContext,
        size: CGSize,
        points: [NucleicWindowPoint],
        islands: [CpGIsland],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showGCSkew: Bool = false
    ) {
        let marginL: CGFloat = 56
        let marginR: CGFloat = 24
        let marginT: CGFloat = 36
        let marginB: CGFloat = 40
        let plotRect = CGRect(
            x: marginL,
            y: marginT,
            width: max(40, size.width - marginL - marginR),
            height: max(40, size.height - marginT - marginB)
        )

        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let labelFont = NSFont.systemFont(ofSize: 10, weight: .regular)
        let monoFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        drawText(
            "\(sequenceName) — GC Content Profile (Window = \(windowSize) bp)",
            at: CGPoint(x: marginL, y: 11),
            font: titleFont,
            color: NSColor(white: 0.12, alpha: 1.0)
        )

        func xFor(_ pos: Int) -> CGFloat {
            let denom = max(1.0, Double(max(1, sequenceLength - 1)))
            return plotRect.minX + CGFloat(Double(pos - 1) / denom) * plotRect.width
        }
        func yForGC(_ pct: Double) -> CGFloat {
            let clamped = max(0.0, min(100.0, pct))
            return plotRect.minY + CGFloat((100.0 - clamped) / 100.0) * plotRect.height
        }

        // CpG 岛背景高亮带
        for isl in islands {
            let x1 = xFor(isl.start)
            let x2 = max(x1 + 2.0, xFor(isl.end))
            ctx.setFillColor(NSColor(red: 0.90, green: 0.62, blue: 0.0, alpha: 0.22).cgColor)
            ctx.fill(CGRect(x: x1, y: plotRect.minY, width: x2 - x1, height: plotRect.height))
        }

        // Y 轴网格
        for tick in [0.0, 25.0, 50.0, 75.0, 100.0] {
            let y = yForGC(tick)
            ctx.setStrokeColor(tick == 50.0 ? NSColor(white: 0.55, alpha: 1).cgColor : NSColor(white: 0.90, alpha: 1).cgColor)
            ctx.setLineWidth(tick == 50.0 ? 0.9 : 0.6)
            if tick == 50.0 {
                ctx.saveGState()
                ctx.setLineDash(phase: 0, lengths: [4, 3])
                ctx.move(to: CGPoint(x: plotRect.minX, y: y))
                ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                ctx.strokePath()
                ctx.restoreGState()
            } else {
                ctx.move(to: CGPoint(x: plotRect.minX, y: y))
                ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                ctx.strokePath()
            }
            drawText(
                "\(Int(tick))%",
                at: CGPoint(x: 4, y: y - 6),
                font: monoFont,
                color: NSColor(white: 0.35, alpha: 1),
                alignment: .right,
                maxWidth: marginL - 10
            )
        }

        // GC% 曲线
        if points.count >= 2 {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: xFor(points[0].position), y: plotRect.maxY))
            for pt in points {
                ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yForGC(pt.gcPercent)))
            }
            ctx.addLine(to: CGPoint(x: xFor(points.last!.position), y: plotRect.maxY))
            ctx.closePath()
            ctx.setFillColor(NSColor(red: 0.0, green: 0.45, blue: 0.70, alpha: 0.14).cgColor)
            ctx.fillPath()

            ctx.beginPath()
            ctx.move(to: CGPoint(x: xFor(points[0].position), y: yForGC(points[0].gcPercent)))
            for pt in points.dropFirst() {
                ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yForGC(pt.gcPercent)))
            }
            ctx.setStrokeColor(NSColor(red: 0.0, green: 0.45, blue: 0.70, alpha: 1.0).cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokePath()

            if showGCSkew {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: xFor(points[0].position), y: yForGC(50.0 + points[0].gcSkew * 50.0)))
                for pt in points.dropFirst() {
                    ctx.addLine(to: CGPoint(x: xFor(pt.position), y: yForGC(50.0 + pt.gcSkew * 50.0)))
                }
                ctx.setStrokeColor(NSColor(red: 0.0, green: 0.62, blue: 0.45, alpha: 0.85).cgColor)
                ctx.setLineWidth(1.0)
                ctx.strokePath()
            }
        }

        ctx.setStrokeColor(NSColor(white: 0.25, alpha: 1).cgColor)
        ctx.setLineWidth(0.9)
        ctx.stroke(plotRect)

        let xTickCount = 5
        for i in 0...xTickCount {
            let pos = max(1, Int(round(Double(sequenceLength) * Double(i) / Double(xTickCount))))
            let x = plotRect.minX + CGFloat(i) / CGFloat(xTickCount) * plotRect.width
            ctx.move(to: CGPoint(x: x, y: plotRect.maxY))
            ctx.addLine(to: CGPoint(x: x, y: plotRect.maxY + 4))
            ctx.strokePath()
            drawText(
                "\(pos)",
                at: CGPoint(x: x - 26, y: plotRect.maxY + 6),
                font: monoFont,
                color: NSColor(white: 0.3, alpha: 1),
                alignment: .center,
                maxWidth: 52
            )
        }

        drawText(
            "Position (bp)",
            at: CGPoint(x: plotRect.midX - 50, y: size.height - 16),
            font: labelFont,
            color: NSColor(white: 0.2, alpha: 1),
            alignment: .center,
            maxWidth: 100
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    public static func nucleicGCPDF(
        points: [NucleicWindowPoint],
        islands: [CpGIsland],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showGCSkew: Bool = false,
        size: CGSize = CGSize(width: 720, height: 260)
    ) -> Data {
        makePDFData(size: size) { ctx, sz in
            drawNucleicGC(
                in: ctx, size: sz, points: points, islands: islands,
                sequenceName: sequenceName, sequenceLength: sequenceLength,
                windowSize: windowSize, showGCSkew: showGCSkew
            )
        }
    }

    public static func nucleicGCPNG(
        points: [NucleicWindowPoint],
        islands: [CpGIsland],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showGCSkew: Bool = false,
        size: CGSize = CGSize(width: 720, height: 260)
    ) -> Data? {
        makePNGData(size: size, scale: 4.0) { ctx, sz in
            drawNucleicGC(
                in: ctx, size: sz, points: points, islands: islands,
                sequenceName: sequenceName, sequenceLength: sequenceLength,
                windowSize: windowSize, showGCSkew: showGCSkew
            )
        }
    }

    public static func nucleicGCSVG(
        points: [NucleicWindowPoint],
        islands: [CpGIsland],
        sequenceName: String,
        sequenceLength: Int,
        windowSize: Int,
        showGCSkew: Bool = false,
        size: CGSize = CGSize(width: 720, height: 260)
    ) -> String {
        let marginL = 56.0, marginR = 24.0, marginT = 36.0, marginB = 40.0
        let pw = Double(size.width) - marginL - marginR
        let ph = Double(size.height) - marginT - marginB
        func xFor(_ pos: Int) -> Double {
            marginL + (Double(pos - 1) / max(1.0, Double(max(1, sequenceLength - 1)))) * pw
        }
        func yFor(_ pct: Double) -> Double {
            marginT + ((100.0 - max(0.0, min(100.0, pct))) / 100.0) * ph
        }
        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(Int(size.width))" height="\(Int(size.height))" viewBox="0 0 \(Int(size.width)) \(Int(size.height))">
          <rect width="100%" height="100%" fill="#FFFFFF"/>
          <text x="\(marginL)" y="22" font-family="Arial, Helvetica, sans-serif" font-size="12" font-weight="600" fill="#1E1E1E">\(xmlEscape(sequenceName)) — GC Content Profile (Window = \(windowSize) bp)</text>
        """
        for isl in islands {
            let x1 = xFor(isl.start)
            let w = max(2.0, xFor(isl.end) - x1)
            svg += "\n  <rect x=\"\(String(format: "%.2f", x1))\" y=\"\(marginT)\" width=\"\(String(format: "%.2f", w))\" height=\"\(ph)\" fill=\"#E69F00\" fill-opacity=\"0.22\"/>"
        }
        for tick in [0.0, 25.0, 50.0, 75.0, 100.0] {
            let y = yFor(tick)
            let dash = tick == 50.0 ? " stroke-dasharray=\"4,3\"" : ""
            svg += "\n  <line x1=\"\(marginL)\" y1=\"\(String(format: "%.2f", y))\" x2=\"\(marginL + pw)\" y2=\"\(String(format: "%.2f", y))\" stroke=\"\(tick == 50 ? "#888888" : "#E6E6E6")\" stroke-width=\"0.8\"\(dash)/>"
            svg += "\n  <text x=\"\(marginL - 8)\" y=\"\(String(format: "%.2f", y + 3.5))\" text-anchor=\"end\" font-family=\"Arial, sans-serif\" font-size=\"9.5\" fill=\"#555555\">\(Int(tick))%</text>"
        }
        if points.count >= 2 {
            let poly = points.map { "\(String(format: "%.2f", xFor($0.position))),\(String(format: "%.2f", yFor($0.gcPercent)))" }.joined(separator: " ")
            svg += "\n  <polyline fill=\"none\" stroke=\"#0072B2\" stroke-width=\"1.4\" points=\"\(poly)\"/>"
            if showGCSkew {
                let skewPoly = points.map { "\(String(format: "%.2f", xFor($0.position))),\(String(format: "%.2f", yFor(50.0 + $0.gcSkew * 50.0)))" }.joined(separator: " ")
                svg += "\n  <polyline fill=\"none\" stroke=\"#009E73\" stroke-width=\"1.0\" points=\"\(skewPoly)\"/>"
            }
        }
        svg += "\n  <rect x=\"\(marginL)\" y=\"\(marginT)\" width=\"\(pw)\" height=\"\(ph)\" fill=\"none\" stroke=\"#404040\" stroke-width=\"0.9\"/>"
        svg += "\n  <text x=\"\(marginL + pw / 2)\" y=\"\(Double(size.height) - 8)\" text-anchor=\"middle\" font-family=\"Arial, sans-serif\" font-size=\"10\" fill=\"#333333\">Position (bp)</text>"
        svg += "\n</svg>\n"
        return svg
    }

    // MARK: - 3. 虚拟琼脂糖凝胶电泳图

    public static func drawVirtualGel(
        in ctx: CGContext,
        size: CGSize,
        lanes: [VirtualGelLane],
        agarosePercent: Double,
        ladder: DNAStandardLadder,
        darkLabStyle: Bool
    ) {
        let bgColor: NSColor = darkLabStyle ? NSColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1) : .white
        let gelColor: NSColor = darkLabStyle ? NSColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        let borderColor: NSColor = darkLabStyle ? NSColor(white: 0.30, alpha: 0.8) : NSColor(white: 0.35, alpha: 1)
        let textColor: NSColor = darkLabStyle ? NSColor(white: 0.88, alpha: 1) : NSColor(white: 0.12, alpha: 1)
        let subTextColor: NSColor = darkLabStyle ? NSColor(white: 0.65, alpha: 1) : NSColor(white: 0.40, alpha: 1)

        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))

        let marginL: CGFloat = 68
        let marginR: CGFloat = 20
        let marginT: CGFloat = 52
        let marginB: CGFloat = 22
        let gelRect = CGRect(
            x: marginL,
            y: marginT,
            width: max(60, size.width - marginL - marginR),
            height: max(80, size.height - marginT - marginB)
        )

        ctx.setFillColor(gelColor.cgColor)
        ctx.fill(gelRect)
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(gelRect)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        drawText(
            String(format: "Virtual Agarose Gel (%.1f%% Agarose · %@)", agarosePercent, ladder.rawValue),
            at: CGPoint(x: marginL, y: 10),
            font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            color: textColor
        )

        guard !lanes.isEmpty else {
            NSGraphicsContext.restoreGraphicsState()
            return
        }

        let laneCount = lanes.count
        let laneStep = gelRect.width / CGFloat(laneCount)
        let bandWidth = min(54.0, max(18.0, laneStep * 0.58))
        let wellY = gelRect.minY + 8

        // 左侧 Marker 标尺刻度
        var lastLabelY: CGFloat = -100
        for (bp, isBright) in ladder.bands {
            let frac = RestrictionEngine.normalizedGelMigration(bp: bp, agarosePercent: agarosePercent)
            let y = gelRect.minY + 18 + CGFloat(frac) * (gelRect.height - 28)
            if abs(y - lastLabelY) >= 11 {
                let label = bp >= 1000 ? String(format: "%.1f kb", Double(bp) / 1000.0).replacingOccurrences(of: ".0 kb", with: " kb") : "\(bp) bp"
                drawText(
                    label,
                    at: CGPoint(x: 4, y: y - 5.5),
                    font: NSFont.monospacedDigitSystemFont(ofSize: isBright ? 9.0 : 8.5, weight: isBright ? .semibold : .regular),
                    color: isBright ? textColor : subTextColor,
                    alignment: .right,
                    maxWidth: marginL - 10
                )
                lastLabelY = y
            }
        }

        for (idx, lane) in lanes.enumerated() {
            let centerX = gelRect.minX + (CGFloat(idx) + 0.5) * laneStep

            // 泳道标题
            drawText(
                lane.title,
                at: CGPoint(x: centerX - laneStep * 0.48, y: marginT - 22),
                font: NSFont.systemFont(ofSize: 9.5, weight: lane.isLadder ? .semibold : .medium),
                color: textColor,
                alignment: .center,
                maxWidth: laneStep * 0.96
            )

            // 点样孔
            let wellRect = CGRect(x: centerX - bandWidth * 0.45, y: wellY, width: bandWidth * 0.90, height: 4.5)
            ctx.setFillColor((darkLabStyle ? NSColor(white: 0.25, alpha: 0.9) : NSColor(white: 0.78, alpha: 1)).cgColor)
            ctx.fill(wellRect)

            // 绘制条带
            for bp in lane.fragments {
                let frac = RestrictionEngine.normalizedGelMigration(bp: bp, agarosePercent: agarosePercent)
                let y = gelRect.minY + 18 + CGFloat(frac) * (gelRect.height - 28)
                let isBright = lane.brightBands.contains(bp)

                // 条带亮度按片段质量 (log10(bp)) 与标准参照亮带调节
                let massFactor = max(0.38, min(1.0, (log10(Double(max(50, bp))) - 1.5) / 2.4))
                let alpha = isBright ? 1.0 : massFactor
                let thickness: CGFloat = isBright ? 3.4 : (2.0 + CGFloat(massFactor) * 1.1)

                let bandRect = CGRect(x: centerX - bandWidth * 0.5, y: y - thickness * 0.5, width: bandWidth, height: thickness)
                if darkLabStyle {
                    // 荧光条带柔和外光晕
                    ctx.saveGState()
                    ctx.setShadow(
                        offset: .zero,
                        blur: isBright ? 6.0 : 3.5,
                        color: NSColor(red: 0.35, green: 0.92, blue: 0.80, alpha: alpha * 0.85).cgColor
                    )
                    ctx.setFillColor(NSColor(red: 0.58, green: 0.98, blue: 0.88, alpha: alpha).cgColor)
                    ctx.fill(bandRect)
                    ctx.restoreGState()
                } else {
                    ctx.setFillColor(NSColor(white: 0.10, alpha: alpha).cgColor)
                    ctx.fill(bandRect)
                }
            }
        }

        NSGraphicsContext.restoreGraphicsState()
    }

    public static func virtualGelPDF(
        lanes: [VirtualGelLane],
        agarosePercent: Double,
        ladder: DNAStandardLadder,
        darkLabStyle: Bool,
        size: CGSize = CGSize(width: 560, height: 380)
    ) -> Data {
        makePDFData(size: size) { ctx, sz in
            drawVirtualGel(in: ctx, size: sz, lanes: lanes, agarosePercent: agarosePercent, ladder: ladder, darkLabStyle: darkLabStyle)
        }
    }

    public static func virtualGelPNG(
        lanes: [VirtualGelLane],
        agarosePercent: Double,
        ladder: DNAStandardLadder,
        darkLabStyle: Bool,
        size: CGSize = CGSize(width: 560, height: 380)
    ) -> Data? {
        makePNGData(size: size, scale: 4.0) { ctx, sz in
            drawVirtualGel(in: ctx, size: sz, lanes: lanes, agarosePercent: agarosePercent, ladder: ladder, darkLabStyle: darkLabStyle)
        }
    }

    public static func virtualGelSVG(
        lanes: [VirtualGelLane],
        agarosePercent: Double,
        ladder: DNAStandardLadder,
        darkLabStyle: Bool,
        size: CGSize = CGSize(width: 560, height: 380)
    ) -> String {
        let bg = darkLabStyle ? "#0F121A" : "#FFFFFF"
        let gelBg = darkLabStyle ? "#171C26" : "#F7F7F7"
        let textFill = darkLabStyle ? "#E0E0E0" : "#1E1E1E"
        let bandFill = darkLabStyle ? "#94FAE0" : "#1A1A1A"
        let marginL = 68.0, marginR = 20.0, marginT = 52.0, marginB = 22.0
        let gw = Double(size.width) - marginL - marginR
        let gh = Double(size.height) - marginT - marginB

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(Int(size.width))" height="\(Int(size.height))" viewBox="0 0 \(Int(size.width)) \(Int(size.height))">
          <rect width="100%" height="100%" fill="\(bg)"/>
          <text x="\(marginL)" y="22" font-family="Arial, Helvetica, sans-serif" font-size="11.5" font-weight="600" fill="\(textFill)">Virtual Agarose Gel (\(String(format: "%.1f", agarosePercent))% Agarose · \(xmlEscape(ladder.rawValue)))</text>
          <rect x="\(marginL)" y="\(marginT)" width="\(gw)" height="\(gh)" fill="\(gelBg)" stroke="#555555" stroke-width="1"/>
        """

        var lastY = -100.0
        for (bp, isBright) in ladder.bands {
            let frac = RestrictionEngine.normalizedGelMigration(bp: bp, agarosePercent: agarosePercent)
            let y = marginT + 18.0 + frac * (gh - 28.0)
            if abs(y - lastY) >= 11.0 {
                let lbl = bp >= 1000 ? String(format: "%.1f kb", Double(bp) / 1000.0).replacingOccurrences(of: ".0 kb", with: " kb") : "\(bp) bp"
                svg += "\n  <text x=\"\(marginL - 8)\" y=\"\(String(format: "%.1f", y + 3))\" text-anchor=\"end\" font-family=\"Arial, sans-serif\" font-size=\"8.5\" font-weight=\"\(isBright ? "600" : "400")\" fill=\"\(textFill)\">\(lbl)</text>"
                lastY = y
            }
        }

        let laneStep = gw / max(1.0, Double(lanes.count))
        let bw = min(54.0, max(18.0, laneStep * 0.58))
        for (idx, lane) in lanes.enumerated() {
            let cx = marginL + (Double(idx) + 0.5) * laneStep
            svg += "\n  <text x=\"\(String(format: "%.1f", cx))\" y=\"\(marginT - 8)\" text-anchor=\"middle\" font-family=\"Arial, sans-serif\" font-size=\"9.5\" fill=\"\(textFill)\">\(xmlEscape(lane.title))</text>"
            svg += "\n  <rect x=\"\(String(format: "%.1f", cx - bw * 0.45))\" y=\"\(marginT + 8)\" width=\"\(String(format: "%.1f", bw * 0.9))\" height=\"4.5\" fill=\"#666666\" fill-opacity=\"0.6\"/>"
            for bp in lane.fragments {
                let frac = RestrictionEngine.normalizedGelMigration(bp: bp, agarosePercent: agarosePercent)
                let y = marginT + 18.0 + frac * (gh - 28.0)
                let isBright = lane.brightBands.contains(bp)
                let massFactor = max(0.38, min(1.0, (log10(Double(max(50, bp))) - 1.5) / 2.4))
                let alpha = isBright ? 1.0 : massFactor
                let h = isBright ? 3.4 : (2.0 + massFactor * 1.1)
                svg += "\n  <rect x=\"\(String(format: "%.1f", cx - bw * 0.5))\" y=\"\(String(format: "%.1f", y - h * 0.5))\" width=\"\(String(format: "%.1f", bw))\" height=\"\(String(format: "%.1f", h))\" fill=\"\(bandFill)\" fill-opacity=\"\(String(format: "%.2f", alpha))\"/>"
            }
        }
        svg += "\n</svg>\n"
        return svg
    }
}
