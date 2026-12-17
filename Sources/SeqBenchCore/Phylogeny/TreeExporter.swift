import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// 系统发育树矢量与栅格导出器（SVG / PDF / PNG，复用 TreeLayoutEngine）
public enum TreeExporter {
    /// 导出独立可编辑矢量 SVG 字符串
    public static func toSVG(root: PhyloNode, options: TreeRenderOptions) -> String {
        let layout = TreeLayoutEngine.compute(root: root, options: options)
        let w = Int(ceil(layout.canvasSize.width))
        let h = Int(ceil(layout.canvasSize.height))

        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\">",
            "  <rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>",
            "  <g stroke=\"#1F2937\" stroke-width=\"\(String(format: "%.2f", options.strokeWidth))\" fill=\"none\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
        ]

        if options.layoutMode == .rectangular {
            for edge in layout.rectEdges {
                lines.append(String(
                    format: "    <line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\"/>",
                    edge.from.x, edge.from.y, edge.to.x, edge.to.y
                ))
            }
        } else {
            for edge in layout.circularEdges {
                let cx = edge.center.x
                let cy = edge.center.y
                // 弧线：从 parentAngle 到 childAngle，半径 parentRadius
                if edge.parentRadius > 0.5 && abs(edge.childAngle - edge.parentAngle) > 1e-4 {
                    let sx = cx + edge.parentRadius * cos(edge.parentAngle)
                    let sy = cy + edge.parentRadius * sin(edge.parentAngle)
                    let ex = cx + edge.parentRadius * cos(edge.childAngle)
                    let ey = cy + edge.parentRadius * sin(edge.childAngle)
                    let sweepFlag = edge.childAngle >= edge.parentAngle ? 1 : 0
                    let largeArc = abs(edge.childAngle - edge.parentAngle) > .pi ? 1 : 0
                    lines.append(String(
                        format: "    <path d=\"M %.2f %.2f A %.2f %.2f 0 %d %d %.2f %.2f\"/>",
                        sx, sy, edge.parentRadius, edge.parentRadius, largeArc, sweepFlag, ex, ey
                    ))
                }
                // 径向线
                let rx1 = cx + edge.parentRadius * cos(edge.childAngle)
                let ry1 = cy + edge.parentRadius * sin(edge.childAngle)
                let rx2 = cx + edge.childRadius * cos(edge.childAngle)
                let ry2 = cy + edge.childRadius * sin(edge.childAngle)
                lines.append(String(
                    format: "    <line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\"/>",
                    rx1, ry1, rx2, ry2
                ))
            }
        }
        lines.append("  </g>")

        // 标签与支持率文本
        let fontFamily = "Arial, Helvetica, sans-serif"
        lines.append("  <g font-family=\"\(fontFamily)\" fill=\"#111827\">")
        for node in layout.nodes {
            if node.isLeaf {
                let escaped = escapeXML(node.name)
                if options.layoutMode == .rectangular {
                    lines.append(String(
                        format: "    <text x=\"%.2f\" y=\"%.2f\" font-size=\"%.1f\" dominant-baseline=\"middle\">%@</text>",
                        node.point.x + 8.0, node.point.y, options.fontSize, escaped
                    ))
                } else {
                    let deg = node.angle * 180.0 / .pi
                    let flip = (node.angle > .pi / 2.0 && node.angle < 1.5 * .pi)
                    let textAngle = flip ? (deg + 180.0) : deg
                    let anchor = flip ? "end" : "start"
                    let offsetR = node.radius + 8.0
                    let tx = layout.circularCenter.x + offsetR * cos(node.angle)
                    let ty = layout.circularCenter.y + offsetR * sin(node.angle)
                    lines.append(String(
                        format: "    <text x=\"%.2f\" y=\"%.2f\" font-size=\"%.1f\" text-anchor=\"%@\" dominant-baseline=\"middle\" transform=\"rotate(%.2f %.2f %.2f)\">%@</text>",
                        tx, ty, options.fontSize, anchor, textAngle, tx, ty, escaped
                    ))
                }
            } else if let supText = options.formattedSupport(node.support) {
                lines.append(String(
                    format: "    <text x=\"%.2f\" y=\"%.2f\" font-size=\"%.1f\" fill=\"#0066CC\" text-anchor=\"end\">%@</text>",
                    node.point.x - 4.0, node.point.y - 4.0, max(8.5, options.fontSize - 2.5), escapeXML(supText)
                ))
            }
        }
        lines.append("  </g>")

        // 比例尺
        if options.showScaleBar && layout.scaleBarLengthPoints > 0 {
            let sx: CGFloat = 40
            let sy = layout.canvasSize.height - 24
            lines.append("  <g stroke=\"#111827\" stroke-width=\"1.5\">")
            lines.append(String(format: "    <line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\"/>", sx, sy, sx + layout.scaleBarLengthPoints, sy))
            lines.append(String(format: "    <line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\"/>", sx, sy - 4, sx, sy + 4))
            lines.append(String(format: "    <line x1=\"%.2f\" y1=\"%.2f\" x2=\"%.2f\" y2=\"%.2f\"/>", sx + layout.scaleBarLengthPoints, sy - 4, sx + layout.scaleBarLengthPoints, sy + 4))
            lines.append("  </g>")
            let label = String(format: "%g", layout.scaleBarValue)
            lines.append(String(
                format: "  <text x=\"%.2f\" y=\"%.2f\" font-family=\"%@\" font-size=\"10.5\" fill=\"#374151\" text-anchor=\"middle\">%@</text>",
                sx + layout.scaleBarLengthPoints / 2.0, sy + 14.0, fontFamily, label
            ))
        }

        lines.append("</svg>\n")
        return lines.joined(separator: "\n")
    }

    /// 导出高清矢量 PDF 字节数据
    public static func toPDFData(root: PhyloNode, options: TreeRenderOptions) -> Data {
        let layout = TreeLayoutEngine.compute(root: root, options: options)
        var mediaBox = CGRect(origin: .zero, size: layout.canvasSize)
        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        ctx.beginPDFPage(nil)
        // PDF 默认原点在左下角，翻转坐标系以匹配顶部向下布局
        ctx.translateBy(x: 0, y: layout.canvasSize.height)
        ctx.scaleBy(x: 1.0, y: -1.0)
        drawTree(in: ctx, layout: layout, options: options)
        ctx.endPDFPage()
        ctx.closePDF()

        return mutableData as Data
    }

    /// 导出高分辨率 PNG 字节数据
    public static func toPNGData(root: PhyloNode, options: TreeRenderOptions, scale: CGFloat = 2.0) -> Data? {
        let layout = TreeLayoutEngine.compute(root: root, options: options)
        let width = max(1, Int(ceil(layout.canvasSize.width * scale)))
        let height = max(1, Int(ceil(layout.canvasSize.height * scale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        drawTree(in: ctx, layout: layout, options: options)

        guard let cgImage = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// 供 PDF / PNG 共用的 CoreGraphics 绘制核心
    private static func drawTree(in ctx: CGContext, layout: TreeLayoutResult, options: TreeRenderOptions) {
        // 白底
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: layout.canvasSize))

        // 分支线条
        ctx.setStrokeColor(CGColor(red: 0.12, green: 0.16, blue: 0.22, alpha: 1))
        ctx.setLineWidth(options.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if options.layoutMode == .rectangular {
            for edge in layout.rectEdges {
                ctx.move(to: edge.from)
                ctx.addLine(to: edge.to)
            }
            ctx.strokePath()
        } else {
            for edge in layout.circularEdges {
                if edge.parentRadius > 0.5 && abs(edge.childAngle - edge.parentAngle) > 1e-4 {
                    ctx.addArc(
                        center: edge.center,
                        radius: edge.parentRadius,
                        startAngle: edge.parentAngle,
                        endAngle: edge.childAngle,
                        clockwise: edge.childAngle < edge.parentAngle
                    )
                    ctx.strokePath()
                }
                let p1 = CGPoint(
                    x: edge.center.x + edge.parentRadius * cos(edge.childAngle),
                    y: edge.center.y + edge.parentRadius * sin(edge.childAngle)
                )
                let p2 = CGPoint(
                    x: edge.center.x + edge.childRadius * cos(edge.childAngle),
                    y: edge.center.y + edge.childRadius * sin(edge.childAngle)
                )
                ctx.move(to: p1)
                ctx.addLine(to: p2)
                ctx.strokePath()
            }
        }

        // 标签与支持率文本（CoreText 绘制时局部再翻回正向 y 轴）
        let labelFont = CTFontCreateWithName("Helvetica" as CFString, options.fontSize, nil)
        let supFont = CTFontCreateWithName("Helvetica" as CFString, max(8.5, options.fontSize - 2.5), nil)
        let darkColor = CGColor(red: 0.07, green: 0.09, blue: 0.15, alpha: 1)
        let blueColor = CGColor(red: 0.0, green: 0.40, blue: 0.80, alpha: 1)

        for node in layout.nodes {
            if node.isLeaf {
                if options.layoutMode == .rectangular {
                    drawCTText(
                        node.name,
                        at: CGPoint(x: node.point.x + 8, y: node.point.y + options.fontSize * 0.35),
                        font: labelFont,
                        color: darkColor,
                        alignRight: false,
                        in: ctx
                    )
                } else {
                    let flip = (node.angle > .pi / 2.0 && node.angle < 1.5 * .pi)
                    let offsetR = node.radius + 8.0
                    let tx = layout.circularCenter.x + offsetR * cos(node.angle)
                    let ty = layout.circularCenter.y + offsetR * sin(node.angle)
                    ctx.saveGState()
                    ctx.translateBy(x: tx, y: ty)
                    ctx.rotate(by: flip ? (node.angle + .pi) : node.angle)
                    drawCTText(
                        node.name,
                        at: CGPoint(x: 0, y: options.fontSize * 0.35),
                        font: labelFont,
                        color: darkColor,
                        alignRight: flip,
                        in: ctx
                    )
                    ctx.restoreGState()
                }
            } else if let supText = options.formattedSupport(node.support) {
                drawCTText(
                    supText,
                    at: CGPoint(x: node.point.x - 4, y: node.point.y - 3),
                    font: supFont,
                    color: blueColor,
                    alignRight: true,
                    in: ctx
                )
            }
        }

        // 比例尺
        if options.showScaleBar && layout.scaleBarLengthPoints > 0 {
            let sx: CGFloat = 40
            let sy = layout.canvasSize.height - 24
            ctx.setStrokeColor(darkColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: sx, y: sy))
            ctx.addLine(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy))
            ctx.move(to: CGPoint(x: sx, y: sy - 4))
            ctx.addLine(to: CGPoint(x: sx, y: sy + 4))
            ctx.move(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy - 4))
            ctx.addLine(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy + 4))
            ctx.strokePath()

            let label = String(format: "%g", layout.scaleBarValue)
            let scaleFont = CTFontCreateWithName("Helvetica" as CFString, 10.5, nil)
            drawCTText(
                label,
                at: CGPoint(x: sx + layout.scaleBarLengthPoints / 2.0 - 12, y: sy + 14),
                font: scaleFont,
                color: darkColor,
                alignRight: false,
                in: ctx
            )
        }
    }

    private static func drawCTText(
        _ text: String,
        at point: CGPoint,
        font: CTFont,
        color: CGColor,
        alignRight: Bool,
        in ctx: CGContext
    ) {
        let attrs: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key: color
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let x = alignRight ? (point.x - width) : point.x

        ctx.saveGState()
        ctx.translateBy(x: x, y: point.y)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
