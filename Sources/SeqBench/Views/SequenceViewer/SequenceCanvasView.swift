import AppKit
import SwiftUI
import SeqBenchCore

/// 序列查看器翻译叠轨模式
public enum TranslationOverlayMode: String, CaseIterable, Identifiable {
    case none = "Off"
    case frame1 = "+1 Frame"
    case threeFrames = "+1, +2, +3 Frames"
    case sixFrames = "All 6 Frames"

    public var id: String { rawValue }

    var frames: [Int] {
        switch self {
        case .none: return []
        case .frame1: return [1]
        case .threeFrames: return [1, 2, 3]
        case .sixFrames: return [1, 2, 3, -1, -2, -3]
        }
    }
}

/// 序列查看器渲染参数
struct SequenceViewConfig: Equatable {
    var lineLength: Int = 80
    var groupByTen: Bool = true
    var fontSize: CGFloat = 13.0
    var showComplement: Bool = true
    var colorBases: Bool = true
    var translationMode: TranslationOverlayMode = .frame1
    var geneticCode: GeneticCodeTable = .standard
}

/// 高性能 CoreGraphics 单序列查看画布（支持标尺、特征轨、互补链、1/3/6 框实时翻译、鼠标框选、搜索高亮）
struct SequenceCanvasView: NSViewRepresentable {
    let record: SequenceRecord
    let config: SequenceViewConfig
    let searchHits: [SearchHit]
    let activeHitIndex: Int
    @Binding var selectionRange: ClosedRange<Int>?
    let scrollToPosition: Int?

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor

        let docView = SequenceDocumentNSView(frame: .zero)
        docView.onSelectionChange = { range in
            DispatchQueue.main.async {
                self.selectionRange = range
            }
        }
        scrollView.documentView = docView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let docView = scrollView.documentView as? SequenceDocumentNSView else { return }
        let needsScroll = docView.lastScrolledPosition != scrollToPosition
        docView.configure(
            record: record,
            config: config,
            searchHits: searchHits,
            activeHitIndex: activeHitIndex,
            selectionRange: selectionRange
        )
        if needsScroll, let pos = scrollToPosition {
            docView.lastScrolledPosition = pos
            docView.scrollToBasePosition(pos, in: scrollView)
        }
    }
}

/// Flipped NSView：按块裁剪绘制，支持大序列零卡顿交互
final class SequenceDocumentNSView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var onSelectionChange: ((ClosedRange<Int>?) -> Void)?
    var lastScrolledPosition: Int?

    private var record: SequenceRecord?
    private var seqChars: [Character] = []
    private var compChars: [Character] = []
    private var config = SequenceViewConfig()
    private var searchHits: [SearchHit] = []
    private var activeHitIndex: Int = 0
    private var selectionRange: ClosedRange<Int>?
    private var dragAnchorBase: Int?

    // 预计算的翻译查找表：frame -> [1-based codon middle index : TranslatedResidue]
    private var translationLookup: [Int: [Int: TranslatedResidue]] = [:]

    // 几何缓存
    private var charWidth: CGFloat = 8.0
    private var rowHeight: CGFloat = 18.0
    private var leftGutter: CGFloat = 68.0
    private var blockHeight: CGFloat = 80.0
    private let topPadding: CGFloat = 16.0
    private let blockSpacing: CGFloat = 20.0
    private var hasFeatureTrack: Bool = false

    func configure(
        record: SequenceRecord,
        config: SequenceViewConfig,
        searchHits: [SearchHit],
        activeHitIndex: Int,
        selectionRange: ClosedRange<Int>?
    ) {
        let seqChanged = (self.record?.id != record.id || self.record?.rawSequence != record.rawSequence)
        let transChanged = seqChanged
            || self.config.translationMode != config.translationMode
            || self.config.geneticCode != config.geneticCode

        self.record = record
        self.config = config
        self.searchHits = searchHits
        self.activeHitIndex = activeHitIndex
        self.selectionRange = selectionRange

        if seqChanged {
            self.seqChars = Array(record.rawSequence)
            self.compChars = record.type.isNucleic ? Array(TranslationEngine.complement(record.rawSequence)) : []
        }
        if transChanged {
            rebuildTranslations()
        }

        recalculateLayout()
        needsDisplay = true
    }

    private func rebuildTranslations() {
        translationLookup.removeAll()
        guard let record = record, record.type.isNucleic else { return }
        for frame in config.translationMode.frames {
            let residues = TranslationEngine.translate(record.rawSequence, frame: frame, table: config.geneticCode)
            var map: [Int: TranslatedResidue] = [:]
            map.reserveCapacity(residues.count)
            for res in residues {
                // 将氨基酸对齐至密码子中间碱基（dnaStart + 1）
                let mid = (res.dnaStart + res.dnaEnd) / 2
                map[mid] = res
            }
            translationLookup[frame] = map
        }
    }

    private func recalculateLayout() {
        let font = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .regular)
        let sampleSize = ("A" as NSString).size(withAttributes: [.font: font])
        charWidth = ceil(sampleSize.width)
        rowHeight = ceil(config.fontSize * 1.42)
        hasFeatureTrack = !(record?.features.isEmpty ?? true)

        let forwardFrames = (record?.type.isNucleic == true) ? config.translationMode.frames.filter { $0 > 0 } : []
        let reverseFrames = (record?.type.isNucleic == true) ? config.translationMode.frames.filter { $0 < 0 } : []
        let showComp = (record?.type.isNucleic == true) && config.showComplement

        var rowsPerBlock = 1 // 标尺
        if hasFeatureTrack { rowsPerBlock += 1 }
        rowsPerBlock += forwardFrames.count
        rowsPerBlock += 1 // 正链序列
        if showComp { rowsPerBlock += 1 }
        rowsPerBlock += reverseFrames.count

        blockHeight = CGFloat(rowsPerBlock) * rowHeight + blockSpacing

        let lineLen = max(20, config.lineLength)
        let totalBlocks = max(1, Int(ceil(Double(max(1, seqChars.count)) / Double(lineLen))))
        let groupGaps = config.groupByTen ? max(0, (lineLen - 1) / 10) : 0
        let contentWidth = leftGutter + CGFloat(lineLen) * charWidth + CGFloat(groupGaps) * (charWidth * 0.7) + 90.0
        let contentHeight = topPadding + CGFloat(totalBlocks) * blockHeight + 30.0

        let minWidth = enclosingScrollView?.contentSize.width ?? 600
        let minHeight = enclosingScrollView?.contentSize.height ?? 400
        let targetSize = CGSize(width: max(minWidth, contentWidth), height: max(minHeight, contentHeight))
        if frame.size != targetSize {
            setFrameSize(targetSize)
        }
    }

    func scrollToBasePosition(_ pos: Int, in scrollView: NSScrollView) {
        let lineLen = max(20, config.lineLength)
        let blockIdx = max(0, (pos - 1) / lineLen)
        let targetY = max(0, topPadding + CGFloat(blockIdx) * blockHeight - 40)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func xOffset(forColumnInBlock col: Int) -> CGFloat {
        let groupShift: CGFloat = config.groupByTen ? CGFloat(col / 10) * (charWidth * 0.7) : 0.0
        return leftGutter + CGFloat(col) * charWidth + groupShift
    }

    private func basePosition(at point: NSPoint) -> Int? {
        guard !seqChars.isEmpty else { return nil }
        let lineLen = max(20, config.lineLength)
        let blockIdx = Int(floor((point.y - topPadding) / blockHeight))
        guard blockIdx >= 0 else { return 1 }

        let relX = max(0, point.x - leftGutter)
        let stridePer10 = 10.0 * charWidth + (config.groupByTen ? charWidth * 0.7 : 0.0)
        let groupIdx = config.groupByTen ? Int(floor(relX / stridePer10)) : 0
        let withinGroupX = config.groupByTen ? (relX - CGFloat(groupIdx) * stridePer10) : relX
        let colInGroup = min(9, max(0, Int(floor(withinGroupX / charWidth))))
        let col = config.groupByTen ? (groupIdx * 10 + colInGroup) : Int(floor(relX / charWidth))
        let clampedCol = min(lineLen - 1, max(0, col))
        let pos = blockIdx * lineLen + clampedCol + 1
        return min(seqChars.count, max(1, pos))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        if let pos = basePosition(at: pt) {
            dragAnchorBase = pos
            selectionRange = pos...pos
            onSelectionChange?(selectionRange)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor = dragAnchorBase else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if let pos = basePosition(at: pt) {
            selectionRange = min(anchor, pos)...max(anchor, pos)
            onSelectionChange?(selectionRange)
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let record = record else { return }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor.textBackgroundColor.setFill()
        ctx.fill(dirtyRect)

        guard !seqChars.isEmpty else { return }

        let lineLen = max(20, config.lineLength)
        let totalBlocks = Int(ceil(Double(seqChars.count) / Double(lineLen)))
        let firstBlock = max(0, Int(floor((dirtyRect.minY - topPadding) / blockHeight)) - 1)
        let lastBlock = min(totalBlocks - 1, Int(ceil((dirtyRect.maxY - topPadding) / blockHeight)) + 1)
        guard firstBlock <= lastBlock else { return }

        let seqFont = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .medium)
        let smallFont = NSFont.monospacedSystemFont(ofSize: max(9.5, config.fontSize - 2.5), weight: .regular)
        let transFont = NSFont.monospacedSystemFont(ofSize: max(10.0, config.fontSize - 1.0), weight: .semibold)
        let forwardFrames = record.type.isNucleic ? config.translationMode.frames.filter { $0 > 0 } : []
        let reverseFrames = record.type.isNucleic ? config.translationMode.frames.filter { $0 < 0 } : []
        let showComp = record.type.isNucleic && config.showComplement

        for b in firstBlock...lastBlock {
            let blockStartPos = b * lineLen + 1 // 1-based
            let blockEndPos = min(seqChars.count, (b + 1) * lineLen)
            let countInBlock = blockEndPos - blockStartPos + 1
            var y = topPadding + CGFloat(b) * blockHeight

            // 1. 标尺行
            let rulerAttrs: [NSAttributedString.Key: Any] = [
                .font: smallFont,
                .foregroundColor: NSColor.secondaryLabelColor
            ]
            for col in 0..<countInBlock {
                let pos = blockStartPos + col
                if pos == 1 || pos % 10 == 0 || col == 0 {
                    let x = xOffset(forColumnInBlock: col)
                    ("\(pos)" as NSString).draw(at: NSPoint(x: x, y: y + 1), withAttributes: rulerAttrs)
                }
            }
            y += rowHeight

            // 2. GenBank 特征轨道
            if hasFeatureTrack {
                let overlapping = record.features.filter { $0.end >= blockStartPos && $0.start <= blockEndPos }
                for feat in overlapping {
                    let sCol = max(0, feat.start - blockStartPos)
                    let eCol = min(countInBlock - 1, feat.end - blockStartPos)
                    let x1 = xOffset(forColumnInBlock: sCol)
                    let x2 = xOffset(forColumnInBlock: eCol) + charWidth
                    let barRect = NSRect(x: x1, y: y + 2, width: max(charWidth, x2 - x1), height: rowHeight - 5)
                    let barColor = feat.strand >= 0
                        ? NSColor.systemTeal.withAlphaComponent(isDark ? 0.45 : 0.28)
                        : NSColor.systemPurple.withAlphaComponent(isDark ? 0.45 : 0.28)
                    barColor.setFill()
                    NSBezierPath(roundedRect: barRect, xRadius: 3, yRadius: 3).fill()

                    let arrowLabel = feat.strand >= 0 ? "\(feat.label) ›" : "‹ \(feat.label)"
                    (arrowLabel as NSString).draw(
                        in: barRect.insetBy(dx: 4, dy: 0),
                        withAttributes: [.font: smallFont, .foregroundColor: NSColor.labelColor]
                    )
                }
                y += rowHeight
            }

            // 3. 正链翻译轨（+1, +2, +3）
            for frame in forwardFrames {
                drawTranslationRow(
                    frame: frame,
                    blockStartPos: blockStartPos,
                    countInBlock: countInBlock,
                    y: y,
                    font: transFont,
                    labelFont: smallFont,
                    isDark: isDark
                )
                y += rowHeight
            }

            // 4. 正链主序列行（带选区高亮、搜索命中高亮及碱基着色）
            let posLabel = "\(blockStartPos)"
            (posLabel as NSString).draw(
                at: NSPoint(x: 10, y: y + 1),
                withAttributes: [.font: smallFont, .foregroundColor: NSColor.secondaryLabelColor]
            )

            for col in 0..<countInBlock {
                let pos = blockStartPos + col
                let ch = seqChars[pos - 1]
                let x = xOffset(forColumnInBlock: col)
                let cellRect = NSRect(x: x, y: y, width: charWidth, height: rowHeight)

                let isSelected = selectionRange?.contains(pos) ?? false
                let hitIndex = searchHits.firstIndex { pos >= $0.start && pos <= $0.end }

                if isSelected {
                    NSColor.selectedTextBackgroundColor.setFill()
                    ctx.fill(cellRect)
                } else if let hIdx = hitIndex {
                    let hitColor = (hIdx == activeHitIndex)
                        ? NSColor.systemOrange.withAlphaComponent(0.75)
                        : NSColor.systemYellow.withAlphaComponent(0.45)
                    hitColor.setFill()
                    ctx.fill(cellRect)
                } else if config.colorBases {
                    let pair = record.type.isNucleic
                        ? BioColorPalette.nucleotideColors(for: ch, isDark: isDark)
                        : BioColorPalette.proteinColors(for: ch, isDark: isDark)
                    if pair.bg != .clear {
                        pair.bg.withAlphaComponent(0.65).setFill()
                        ctx.fill(cellRect)
                    }
                }

                let fg: NSColor
                if isSelected {
                    fg = NSColor.selectedTextColor
                } else if config.colorBases {
                    fg = record.type.isNucleic
                        ? BioColorPalette.nucleotideColors(for: ch, isDark: isDark).fg
                        : BioColorPalette.proteinColors(for: ch, isDark: isDark).fg
                } else {
                    fg = NSColor.labelColor
                }

                (String(ch) as NSString).draw(
                    at: NSPoint(x: x, y: y + 1),
                    withAttributes: [.font: seqFont, .foregroundColor: fg]
                )
            }

            // 行尾坐标
            let endX = xOffset(forColumnInBlock: countInBlock - 1) + charWidth + 10
            ("\(blockEndPos)" as NSString).draw(
                at: NSPoint(x: endX, y: y + 1),
                withAttributes: [.font: smallFont, .foregroundColor: NSColor.tertiaryLabelColor]
            )
            y += rowHeight

            // 5. 互补链
            if showComp && compChars.count == seqChars.count {
                ("3'" as NSString).draw(
                    at: NSPoint(x: 10, y: y + 1),
                    withAttributes: [.font: smallFont, .foregroundColor: NSColor.tertiaryLabelColor]
                )
                for col in 0..<countInBlock {
                    let pos = blockStartPos + col
                    let ch = compChars[pos - 1]
                    let x = xOffset(forColumnInBlock: col)
                    (String(ch) as NSString).draw(
                        at: NSPoint(x: x, y: y + 1),
                        withAttributes: [.font: seqFont, .foregroundColor: NSColor.secondaryLabelColor]
                    )
                }
                y += rowHeight
            }

            // 6. 负链翻译轨（-1, -2, -3）
            for frame in reverseFrames {
                drawTranslationRow(
                    frame: frame,
                    blockStartPos: blockStartPos,
                    countInBlock: countInBlock,
                    y: y,
                    font: transFont,
                    labelFont: smallFont,
                    isDark: isDark
                )
                y += rowHeight
            }
        }
    }

    private func drawTranslationRow(
        frame: Int,
        blockStartPos: Int,
        countInBlock: Int,
        y: CGFloat,
        font: NSFont,
        labelFont: NSFont,
        isDark: Bool
    ) {
        let tag = frame > 0 ? "F+\(frame)" : "F\(frame)"
        (tag as NSString).draw(
            at: NSPoint(x: 10, y: y + 1),
            withAttributes: [.font: labelFont, .foregroundColor: NSColor.tertiaryLabelColor]
        )
        guard let map = translationLookup[frame] else { return }
        for col in 0..<countInBlock {
            let pos = blockStartPos + col
            guard let res = map[pos] else { continue }
            let x = xOffset(forColumnInBlock: col)
            let colors = BioColorPalette.translationColors(isStart: res.isStart, isStop: res.isStop, isDark: isDark)
            if colors.bg != .clear {
                let pill = NSRect(x: x - 1, y: y + 1, width: charWidth + 2, height: rowHeight - 2)
                colors.bg.setFill()
                NSBezierPath(roundedRect: pill, xRadius: 3, yRadius: 3).fill()
            }
            (String(res.aminoAcid) as NSString).draw(
                at: NSPoint(x: x, y: y + 1),
                withAttributes: [.font: font, .foregroundColor: colors.fg]
            )
        }
    }
}
