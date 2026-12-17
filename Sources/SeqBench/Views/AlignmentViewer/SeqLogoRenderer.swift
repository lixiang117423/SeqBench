import AppKit
import CoreGraphics
import CoreText
import Foundation
import SeqBenchCore

/// 底部 Consensus 轨道显示样式（支持传统 IUPAC 方格、SeqLogo 信息量/频率堆叠及双轨同显）
public enum ConsensusDisplayStyle: String, CaseIterable, Identifiable {
    case classicIUPAC = "Classic (IUPAC)"
    case seqLogoBits = "SeqLogo (Bits)"
    case seqLogoFrequency = "SeqLogo (Frequency %)"
    case seqLogoAndClassic = "SeqLogo + Classic"
    case hidden = "Hidden"

    public var id: String { rawValue }

    public var showsClassicRow: Bool {
        self == .classicIUPAC || self == .seqLogoAndClassic
    }

    public var showsSeqLogo: Bool {
        self == .seqLogoBits || self == .seqLogoFrequency || self == .seqLogoAndClassic
    }

    public var usesBitsScale: Bool {
        self != .seqLogoFrequency
    }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .classicIUPAC:
            return lang.t("经典方格 (IUPAC)", "Classic Boxes (IUPAC)")
        case .seqLogoBits:
            return lang.t("SeqLogo（信息量 Bits）", "SeqLogo (Information Bits)")
        case .seqLogoFrequency:
            return lang.t("SeqLogo（相对频率 %）", "SeqLogo (Frequency %)")
        case .seqLogoAndClassic:
            return lang.t("SeqLogo + 经典方格（双轨）", "SeqLogo + Classic (Dual Track)")
        case .hidden:
            return lang.t("隐藏共识轨道", "Hidden")
        }
    }

    public func shortBadge(_ lang: AppLanguage) -> String {
        switch self {
        case .classicIUPAC:
            return lang.t("共识：经典", "Cons: Classic")
        case .seqLogoBits:
            return lang.t("共识：SeqLogo", "Cons: SeqLogo")
        case .seqLogoFrequency:
            return lang.t("共识：Logo%", "Cons: Logo %")
        case .seqLogoAndClassic:
            return lang.t("共识：双轨", "Cons: Dual")
        case .hidden:
            return lang.t("共识：关", "Cons: Off")
        }
    }
}

/// CoreText 矢量 Sequence Logo 渲染器（零边距紧贴字形外框，支持 Retina 画布与矢量 PDF 导出）
public enum SeqLogoRenderer {
    private struct GlyphCacheEntry {
        let path: CGPath
        let bounds: CGRect
    }

    private static let lock = NSLock()
    private static var cache: [Character: GlyphCacheEntry] = [:]
    private static let baseFont: CTFont = {
        let preferred = CTFontCreateWithName("HelveticaNeue-CondensedBold" as CFString, 100.0, nil)
        let psName = CTFontCopyPostScriptName(preferred) as String
        if psName.lowercased().contains("condensed") || psName.lowercased().contains("bold") {
            return preferred
        }
        return CTFontCreateWithName("Helvetica-Bold" as CFString, 100.0, nil)
    }()

    private static func glyphEntry(for ch: Character) -> GlyphCacheEntry? {
        lock.lock()
        if let hit = cache[ch] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let utf16 = Array(String(ch).utf16)
        guard let codeUnit = utf16.first else { return nil }
        var chars: [UniChar] = [codeUnit]
        var glyphs: [CGGlyph] = [0]
        guard CTFontGetGlyphsForCharacters(baseFont, &chars, &glyphs, 1), glyphs[0] != 0 else {
            return nil
        }
        guard let path = CTFontCreatePathForGlyph(baseFont, glyphs[0], nil) else {
            return nil
        }
        let bbox = path.boundingBoxOfPath
        guard bbox.width > 0.01 && bbox.height > 0.01 else { return nil }

        let entry = GlyphCacheEntry(path: path, bounds: bbox)
        lock.lock()
        cache[ch] = entry
        lock.unlock()
        return entry
    }

    /// 绘制单列 Sequence Logo 堆叠字母（适配 flipped CGContext：Y 轴向下）
    public static func drawColumnLogo(
        in ctx: CGContext,
        profile: ColumnLogoProfile,
        rect: NSRect,
        useBits: Bool,
        seqType: SequenceType,
        colorScheme: AlignmentColorScheme,
        isDark: Bool
    ) {
        // 底部浅色基线
        let baselineColor = isDark ? NSColor(white: 0.35, alpha: 0.65) : NSColor(white: 0.78, alpha: 0.85)
        ctx.saveGState()
        ctx.setStrokeColor(baselineColor.cgColor)
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: rect.minX, y: rect.maxY - 0.3))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 0.3))
        ctx.strokePath()
        ctx.restoreGState()

        guard !profile.letters.isEmpty else { return }

        let insetX = min(1.0, rect.width * 0.06)
        let drawW = max(2.0, rect.width - insetX * 2.0)
        let usableH = max(2.0, rect.height - 2.0)
        var cursorBottomY = rect.maxY - 1.0
        let maxBits = max(1e-6, profile.maxBits)

        for item in profile.letters {
            let fraction = useBits ? (item.bits / maxBits) : item.frequency
            let letterH = CGFloat(max(0.0, min(1.0, fraction))) * usableH
            guard letterH >= 1.1 else {
                cursorBottomY -= letterH
                continue
            }

            let slotTopY = max(rect.minY, cursorBottomY - letterH)
            let actualH = cursorBottomY - slotTopY
            if actualH >= 1.1, let entry = glyphEntry(for: item.character) {
                let color = BioColorPalette.seqLogoColor(
                    for: item.character,
                    seqType: seqType,
                    colorScheme: colorScheme,
                    isDark: isDark
                )
                ctx.saveGState()
                // CoreText 字形路径 Y 轴向上；在 flipped 上下文中用负 scaleY 抵消翻转，确保字母正向无倒置
                ctx.translateBy(x: rect.minX + insetX, y: cursorBottomY)
                ctx.scaleBy(x: drawW / entry.bounds.width, y: -actualH / entry.bounds.height)
                ctx.translateBy(x: -entry.bounds.minX, y: -entry.bounds.minY)
                ctx.addPath(entry.path)
                ctx.setFillColor(color.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
            cursorBottomY = slotTopY
        }
    }

    /// 绘制 SeqLogo 左侧纵轴标尺（对齐序列名列右缘，标注 2.0/4.3 bits 或 100% 与 0）
    public static func drawLogoAxis(
        in ctx: CGContext,
        labelRect: NSRect,
        maxBits: Double,
        useBits: Bool,
        isDark: Bool
    ) {
        let axisX = labelRect.maxX - 3.5
        let topY = labelRect.minY + 1.0
        let bottomY = labelRect.maxY - 1.0
        let axisColor = isDark ? NSColor(white: 0.55, alpha: 0.9) : NSColor(white: 0.35, alpha: 0.85)

        ctx.saveGState()
        ctx.setStrokeColor(axisColor.cgColor)
        ctx.setLineWidth(0.9)
        // 纵轴线与顶/底刻度线
        ctx.move(to: CGPoint(x: axisX, y: topY))
        ctx.addLine(to: CGPoint(x: axisX, y: bottomY))
        ctx.move(to: CGPoint(x: axisX - 3.5, y: topY))
        ctx.addLine(to: CGPoint(x: axisX, y: topY))
        ctx.move(to: CGPoint(x: axisX - 3.5, y: bottomY))
        ctx.addLine(to: CGPoint(x: axisX, y: bottomY))
        ctx.strokePath()
        ctx.restoreGState()

        let tickFont = NSFont.monospacedDigitSystemFont(ofSize: min(9.5, max(7.5, labelRect.height * 0.19)), weight: .medium)
        let titleFont = NSFontManager.shared.convert(
            NSFont.systemFont(ofSize: min(11.0, max(8.5, labelRect.height * 0.22)), weight: .bold),
            toHaveTrait: .italicFontMask
        )
        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right

        let topLabel = useBits ? String(format: "%.1f", maxBits) : "100%"
        let tickAttrs: [NSAttributedString.Key: Any] = [
            .font: tickFont,
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: rightStyle
        ]
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: rightStyle
        ]

        let textRight = axisX - 6.0
        let textW = max(20.0, textRight - labelRect.minX)

        (topLabel as NSString).draw(
            in: NSRect(x: labelRect.minX, y: topY - 2.0, width: textW, height: 13.0),
            withAttributes: tickAttrs
        )
        ("0" as NSString).draw(
            in: NSRect(x: labelRect.minX, y: bottomY - 11.0, width: textW, height: 13.0),
            withAttributes: tickAttrs
        )

        if labelRect.height >= 32.0 {
            let caption = useBits ? "SeqLogo (bits)" : "SeqLogo (%)"
            let midY = labelRect.midY - (titleFont.pointSize * 0.65)
            (caption as NSString).draw(
                in: NSRect(x: labelRect.minX, y: midY, width: max(20.0, textW - 22.0), height: 16.0),
                withAttributes: titleAttrs
            )
        }
    }
}
