import AppKit
import CoreGraphics
import SwiftUI
import SeqBenchCore

/// 原生 CoreGraphics 出版级结构域架构图绘图引擎（实时预览 / 矢量 PDF / 600 DPI PNG 共用同一套坐标与排版逻辑）
public enum PublicationDomainRenderer {
    public static func computeCanvasSize(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig,
        width: CGFloat = 960
    ) -> CGSize {
        let topPad: CGFloat = 28
        let trackHeight: CGFloat = 94
        let scaleH: CGFloat = config.showScaleBar ? 38 : 10
        let legendItems = collectLegendItems(analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config)
        let legendRows = (config.showLegend && !legendItems.isEmpty) ? Int(ceil(Double(legendItems.count) / 4.0)) : 0
        let legendH: CGFloat = legendRows > 0 ? (CGFloat(legendRows) * 20.0 + 18.0) : 0
        let totalH = max(175.0, topPad + CGFloat(max(1, analyses.count)) * trackHeight + scaleH + legendH + 16.0)
        return CGSize(width: max(620, width), height: totalH)
    }

    public static func draw(
        in ctx: CGContext,
        size: CGSize,
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig
    ) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }

        // 纯白出版画板底色
        NSColor.white.setFill()
        ctx.fill(CGRect(origin: .zero, size: size))

        let leftMargin: CGFloat = 158
        let rightMargin: CGFloat = 86
        let plotW = max(280, size.width - leftMargin - rightMargin)
        let maxLen = max(1, analyses.map(\.submittedLength).max() ?? 1)
        let barH = CGFloat(config.barHeight)
        let topPad: CGFloat = 28
        let trackHeight: CGFloat = 94

        let cornerR: CGFloat = {
            switch config.shape {
            case .roundedBox: return 6.0
            case .capsule: return barH / 2.0
            case .sharpJournal: return 1.5
            }
        }()

        let nameFont = NSFont(name: "Arial-BoldMT", size: 12.0) ?? NSFont.systemFont(ofSize: 12.0, weight: .bold)
        let termFont = NSFont(name: "Arial-BoldMT", size: 10.0) ?? NSFont.systemFont(ofSize: 10.0, weight: .semibold)
        let domainFont = NSFont(name: "Arial-BoldMT", size: 10.5) ?? NSFont.systemFont(ofSize: 10.5, weight: .bold)
        let calloutFont = NSFont(name: "Arial-BoldMT", size: 9.5) ?? NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        let coordFont = NSFont(name: "ArialMT", size: 8.8) ?? NSFont.monospacedDigitSystemFont(ofSize: 8.8, weight: .regular)
        let axisFont = NSFont(name: "ArialMT", size: 9.5) ?? NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
        let legendFont = NSFont(name: "ArialMT", size: 10.0) ?? NSFont.systemFont(ofSize: 10.0, weight: .regular)

        let inkDark = NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.15, alpha: 1)
        let inkMuted = NSColor(calibratedRed: 0.36, green: 0.40, blue: 0.46, alpha: 1)
        let backboneFill = NSColor(calibratedRed: 0.90, green: 0.91, blue: 0.93, alpha: 1)
        let backboneStroke = NSColor(calibratedRed: 0.61, green: 0.64, blue: 0.69, alpha: 1)

        for (seqIdx, analysis) in analyses.enumerated() {
            let centerY = topPad + CGFloat(seqIdx) * trackHeight + 44.0
            let seqW = max(14, (CGFloat(analysis.submittedLength) / CGFloat(maxLen)) * plotW)
            let unit = (analysis.submittedType == "n") ? "bp" : "aa"

            // 左侧序列名
            let titleStr = truncate(analysis.sequenceName, limit: 20) as NSString
            let titleSize = titleStr.size(withAttributes: [.font: nameFont])
            titleStr.draw(
                at: NSPoint(x: 16, y: centerY - titleSize.height / 2.0),
                withAttributes: [.font: nameFont, .foregroundColor: inkDark]
            )

            // N / C 端标识
            if config.showTermini {
                let nStr = "N" as NSString
                let nSize = nStr.size(withAttributes: [.font: termFont])
                nStr.draw(
                    at: NSPoint(x: leftMargin - nSize.width - 8, y: centerY - nSize.height / 2.0),
                    withAttributes: [.font: termFont, .foregroundColor: inkMuted]
                )
                let cStr = "C (\(analysis.submittedLength) \(unit))" as NSString
                let cSize = cStr.size(withAttributes: [.font: termFont])
                cStr.draw(
                    at: NSPoint(x: leftMargin + seqW + 8, y: centerY - cSize.height / 2.0),
                    withAttributes: [.font: termFont, .foregroundColor: inkMuted]
                )
            }

            // 蛋白骨架条
            let backboneRect = CGRect(x: leftMargin, y: centerY - 4.0, width: seqW, height: 8.0)
            let backbonePath = CGPath(roundedRect: backboneRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(backbonePath)
            ctx.setFillColor(backboneFill.cgColor)
            ctx.fillPath()
            ctx.addPath(backbonePath)
            ctx.setStrokeColor(backboneStroke.cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokePath()

            // 绘制选中的结构域
            let chosenHits = analysis.hits
                .filter { includedHitIDs.contains($0.id) }
                .sorted { ($0.start, $0.end) < ($1.start, $1.end) }

            var calloutLevel = 0
            var lastCalloutRightX: CGFloat = -999
            var lastCoordRightX: CGFloat = -999

            for hit in chosenHits {
                let x1 = leftMargin + (CGFloat(max(0, hit.start - 1)) / CGFloat(maxLen)) * plotW
                let x2 = leftMargin + (CGFloat(min(maxLen, hit.end)) / CGFloat(maxLen)) * plotW
                let bw = max(8.0, x2 - x1)
                let rect = CGRect(x: x1, y: centerY - barH / 2.0, width: bw, height: barH)

                let colorKey = hit.interProAccession ?? hit.displayName
                let fillNSColor = nsColor(hex: config.palette.colorHex(for: colorKey))
                let path = CGPath(roundedRect: rect, cornerWidth: min(cornerR, bw / 2.0), cornerHeight: min(cornerR, barH / 2.0), transform: nil)

                ctx.addPath(path)
                ctx.setFillColor(fillNSColor.cgColor)
                ctx.fillPath()
                ctx.addPath(path)
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.24).cgColor)
                ctx.setLineWidth(1.0)
                ctx.strokePath()

                let rawCustom = customLabels[hit.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = (rawCustom?.isEmpty == false) ? rawCustom! : InterProDomainCurator.suggestedShortLabel(for: hit)
                let labelNS = label as NSString
                let labelSize = labelNS.size(withAttributes: [.font: domainFont])

                if bw >= labelSize.width + 10.0 {
                    let textColor: NSColor = isLightColor(fillNSColor) ? inkDark : .white
                    labelNS.draw(
                        at: NSPoint(x: x1 + (bw - labelSize.width) / 2.0, y: centerY - labelSize.height / 2.0),
                        withAttributes: [.font: domainFont, .foregroundColor: textColor]
                    )
                } else {
                    // 窄结构域上方引出线 + 防重叠错层标注
                    let midX = x1 + bw / 2.0
                    let calloutSize = labelNS.size(withAttributes: [.font: calloutFont])
                    let labelLeft = midX - calloutSize.width / 2.0
                    if labelLeft < lastCalloutRightX + 6 {
                        calloutLevel = (calloutLevel + 1) % 2
                    } else {
                        calloutLevel = 0
                    }
                    let textY = centerY - barH / 2.0 - 15.0 - CGFloat(calloutLevel) * 12.0 - calloutSize.height / 2.0
                    ctx.setStrokeColor(inkMuted.cgColor)
                    ctx.setLineWidth(0.9)
                    ctx.move(to: CGPoint(x: midX, y: centerY - barH / 2.0))
                    ctx.addLine(to: CGPoint(x: midX, y: textY + calloutSize.height + 1))
                    ctx.strokePath()

                    labelNS.draw(
                        at: NSPoint(x: max(leftMargin, labelLeft), y: textY),
                        withAttributes: [.font: calloutFont, .foregroundColor: inkDark]
                    )
                    lastCalloutRightX = max(leftMargin, labelLeft) + calloutSize.width
                }

                if config.showCoordinates {
                    let coordStr = "\(hit.start)–\(hit.end)" as NSString
                    let coordSize = coordStr.size(withAttributes: [.font: coordFont])
                    let cx = x1 + (bw - coordSize.width) / 2.0
                    let coordY = (cx < lastCoordRightX + 4)
                        ? (centerY + barH / 2.0 + 14.0)
                        : (centerY + barH / 2.0 + 4.0)
                    coordStr.draw(
                        at: NSPoint(x: max(leftMargin - 6, cx), y: coordY),
                        withAttributes: [.font: coordFont, .foregroundColor: inkMuted]
                    )
                    lastCoordRightX = max(leftMargin - 6, cx) + coordSize.width
                }
            }
        }

        // 底部出版级标尺
        var curY = topPad + CGFloat(max(1, analyses.count)) * trackHeight + 6.0
        if config.showScaleBar {
            let step = niceTickStep(maxLength: maxLen)
            ctx.setStrokeColor(inkDark.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: leftMargin, y: curY))
            ctx.addLine(to: CGPoint(x: leftMargin + plotW, y: curY))
            ctx.strokePath()

            var p = 0
            while p <= maxLen {
                let x = leftMargin + (CGFloat(p) / CGFloat(maxLen)) * plotW
                ctx.move(to: CGPoint(x: x, y: curY))
                ctx.addLine(to: CGPoint(x: x, y: curY + 5.0))
                ctx.strokePath()

                let tickStr = "\(p)" as NSString
                let tickSize = tickStr.size(withAttributes: [.font: axisFont])
                tickStr.draw(
                    at: NSPoint(x: x - tickSize.width / 2.0, y: curY + 7.0),
                    withAttributes: [.font: axisFont, .foregroundColor: inkDark]
                )
                p += step
            }
            let unitStr = (analyses.first?.submittedType == "n" ? "bp" : "aa") as NSString
            unitStr.draw(
                at: NSPoint(x: leftMargin + plotW + 10, y: curY + 7.0),
                withAttributes: [.font: termFont, .foregroundColor: inkDark]
            )
            curY += 32.0
        }

        // 底部图例
        let legendItems = collectLegendItems(analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config)
        if config.showLegend && !legendItems.isEmpty {
            let colW = plotW / 4.0
            for (idx, item) in legendItems.enumerated() {
                let r = idx / 4
                let c = idx % 4
                let lx = leftMargin + CGFloat(c) * colW
                let ly = curY + CGFloat(r) * 20.0
                let swatch = CGRect(x: lx, y: ly + 2, width: 12, height: 12)
                let sp = CGPath(roundedRect: swatch, cornerWidth: 3, cornerHeight: 3, transform: nil)
                ctx.addPath(sp)
                ctx.setFillColor(nsColor(hex: item.color).cgColor)
                ctx.fillPath()

                let lbl = truncate(item.label, limit: 22) as NSString
                lbl.draw(
                    at: NSPoint(x: lx + 17, y: ly + 1),
                    withAttributes: [.font: legendFont, .foregroundColor: inkDark]
                )
            }
        }
    }

    public static func toPDFData(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String] = [:],
        config: PublicationDomainFigureConfig = PublicationDomainFigureConfig(),
        width: CGFloat = 960
    ) -> Data {
        let size = computeCanvasSize(analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config, width: width)
        var mediaBox = CGRect(origin: .zero, size: size)
        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1.0, y: -1.0)
        draw(in: ctx, size: size, analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config)
        ctx.endPDFPage()
        ctx.closePDF()
        return mutableData as Data
    }

    public static func toPNGData(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String] = [:],
        config: PublicationDomainFigureConfig = PublicationDomainFigureConfig(),
        width: CGFloat = 960,
        scale: CGFloat = 4.0
    ) -> Data {
        let size = computeCanvasSize(analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config, width: width)
        let pxW = max(1, Int(ceil(size.width * scale)))
        let pxH = max(1, Int(ceil(size.height * scale)))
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
            return Data()
        }
        rep.size = size
        guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else { return Data() }
        let cgCtx = gctx.cgContext
        cgCtx.saveGState()
        cgCtx.translateBy(x: 0, y: CGFloat(pxH))
        cgCtx.scaleBy(x: scale, y: -scale)
        draw(in: cgCtx, size: size, analyses: analyses, includedHitIDs: includedHitIDs, customLabels: customLabels, config: config)
        cgCtx.restoreGState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    private static func collectLegendItems(
        analyses: [InterProSequenceAnalysis],
        includedHitIDs: Set<UUID>,
        customLabels: [UUID: String],
        config: PublicationDomainFigureConfig
    ) -> [(label: String, color: String)] {
        var list: [(String, String)] = []
        var seen: Set<String> = []
        for a in analyses {
            for h in a.hits where includedHitIDs.contains(h.id) {
                let raw = customLabels[h.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = (raw?.isEmpty == false) ? raw! : InterProDomainCurator.suggestedShortLabel(for: h)
                let key = h.interProAccession ?? h.displayName
                if seen.insert(name).inserted {
                    list.append((name, config.palette.colorHex(for: key)))
                }
            }
        }
        return list
    }

    private static func niceTickStep(maxLength: Int) -> Int {
        let raw = max(1, maxLength / 5)
        let mag = pow(10.0, floor(log10(Double(raw))))
        let norm = Double(raw) / mag
        let mult: Double = (norm <= 1.5) ? 1 : (norm <= 3.0 ? 2 : (norm <= 7.0 ? 5 : 10))
        return max(10, Int(mult * mag))
    }

    private static func truncate(_ s: String, limit: Int) -> String {
        guard s.count > limit, limit > 3 else { return s }
        return String(s.prefix(limit - 1)) + "…"
    }

    private static func nsColor(hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
    }

    private static func isLightColor(_ color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.deviceRGB) else { return false }
        let lum = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return lum > 0.68
    }
}

/// 实时 Retina 矢量渲染画布（嵌入 InterProDomainView 底部出版级结构域图工作室）
struct PublicationDomainCanvasView: NSViewRepresentable {
    let analyses: [InterProSequenceAnalysis]
    let includedHitIDs: Set<UUID>
    let customLabels: [UUID: String]
    let config: PublicationDomainFigureConfig
    let canvasWidth: CGFloat

    func makeNSView(context: Context) -> PublicationDomainNSView {
        PublicationDomainNSView()
    }

    func updateNSView(_ nsView: PublicationDomainNSView, context: Context) {
        nsView.analyses = analyses
        nsView.includedHitIDs = includedHitIDs
        nsView.customLabels = customLabels
        nsView.config = config
        let size = PublicationDomainRenderer.computeCanvasSize(
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config,
            width: canvasWidth
        )
        nsView.preferredSize = size
        nsView.invalidateIntrinsicContentSize()
        nsView.needsDisplay = true
    }
}

final class PublicationDomainNSView: NSView {
    var analyses: [InterProSequenceAnalysis] = []
    var includedHitIDs: Set<UUID> = []
    var customLabels: [UUID: String] = [:]
    var config = PublicationDomainFigureConfig()
    var preferredSize = CGSize(width: 900, height: 210)

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { preferredSize }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let renderSize = CGSize(
            width: max(preferredSize.width, bounds.width),
            height: max(preferredSize.height, bounds.height)
        )
        PublicationDomainRenderer.draw(
            in: ctx,
            size: renderSize,
            analyses: analyses,
            includedHitIDs: includedHitIDs,
            customLabels: customLabels,
            config: config
        )
    }
}
