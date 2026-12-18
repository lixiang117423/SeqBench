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
    var language: AppLanguage = .zhHans
    var onCopyText: ((String, String) -> Void)?
    var onPasteClipboard: (() -> Void)?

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
        docView.language = language
        docView.onCopyText = onCopyText
        docView.onPasteClipboard = onPasteClipboard
        scrollView.documentView = docView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let docView = scrollView.documentView as? SequenceDocumentNSView else { return }
        docView.language = language
        docView.onCopyText = onCopyText
        docView.onPasteClipboard = onPasteClipboard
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
    var language: AppLanguage = .zhHans
    var onCopyText: ((String, String) -> Void)?
    var onPasteClipboard: (() -> Void)?
    var lastScrolledPosition: Int?

    private var record: SequenceRecord?
    private var seqBytes: [UInt8] = []
    private var compBytes: [UInt8] = []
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
        let seqChanged = (self.record?.id != record.id || self.record?.length != record.length || self.record?.rawSequence != record.rawSequence)
        let featuresChanged = (self.record?.features != record.features)
        let configChanged = (self.config != config)
        let hitsChanged = (self.searchHits.count != searchHits.count || self.activeHitIndex != activeHitIndex)
        let selChanged = (self.selectionRange != selectionRange)
        guard seqChanged || featuresChanged || configChanged || hitsChanged || selChanged else { return }

        let transChanged = seqChanged
            || self.config.translationMode != config.translationMode
            || self.config.geneticCode != config.geneticCode

        self.record = record
        self.config = config
        self.searchHits = searchHits
        self.activeHitIndex = activeHitIndex
        self.selectionRange = selectionRange

        if seqChanged {
            self.seqBytes = Array(record.rawSequence.utf8)
            self.compBytes = record.type.isNucleic ? Array(TranslationEngine.complement(record.rawSequence).utf8) : []
        }
        if transChanged {
            rebuildTranslations()
        }

        if seqChanged || featuresChanged || configChanged {
            recalculateLayout()
        }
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
        let totalBlocks = max(1, Int(ceil(Double(max(1, seqBytes.count)) / Double(lineLen))))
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
        guard !seqBytes.isEmpty else { return nil }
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
        return min(seqBytes.count, max(1, pos))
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

    @objc func copy(_ sender: Any?) {
        guard let record = record else { return }
        if let range = selectionRange {
            let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
            onCopyText?(sub, language.t("已复制选中序列：\(range.lowerBound)–\(range.upperBound)（\(sub.count) \(record.type.unitLabel)）", "Copied selection: \(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))"))
        } else {
            onCopyText?(FastaParser.format([record]), language.t("已复制 FASTA：\(record.name)（\(record.ungappedLength) \(record.type.unitLabel)）", "Copied FASTA: \(record.name) (\(record.ungappedLength) \(record.type.unitLabel))"))
        }
    }

    @objc func paste(_ sender: Any?) {
        onPasteClipboard?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let record = record else { return nil }
        window?.makeFirstResponder(self)
        let menu = NSMenu(title: "SingleSequenceActions")

        if let range = selectionRange {
            let copySel = NSMenuItem(
                title: language.t("复制选中序列 (\(range.lowerBound)–\(range.upperBound))", "Copy Selected Sequence (\(range.lowerBound)–\(range.upperBound))"),
                action: #selector(handleCopySelectionPlain(_:)),
                keyEquivalent: ""
            )
            copySel.target = self
            menu.addItem(copySel)

            let copySelFasta = NSMenuItem(
                title: language.t("复制选中区段为 FASTA", "Copy Selection as FASTA"),
                action: #selector(handleCopySelectionFASTA(_:)),
                keyEquivalent: ""
            )
            copySelFasta.target = self
            menu.addItem(copySelFasta)

            if record.type.isNucleic {
                let copySelRC = NSMenuItem(
                    title: language.t("复制选中区段反向互补", "Copy Selected Reverse Complement"),
                    action: #selector(handleCopySelectionRC(_:)),
                    keyEquivalent: ""
                )
                copySelRC.target = self
                menu.addItem(copySelRC)
            }
            menu.addItem(.separator())
        }

        let copyFullFasta = NSMenuItem(
            title: language.t("复制完整 FASTA", "Copy Full FASTA"),
            action: #selector(handleCopyFullFASTA(_:)),
            keyEquivalent: ""
        )
        copyFullFasta.target = self
        menu.addItem(copyFullFasta)

        let copyFullPlain = NSMenuItem(
            title: language.t("仅复制完整纯序列", "Copy Full Plain Sequence"),
            action: #selector(handleCopyFullPlain(_:)),
            keyEquivalent: ""
        )
        copyFullPlain.target = self
        menu.addItem(copyFullPlain)

        if record.type.isNucleic {
            let copyFullRC = NSMenuItem(
                title: language.t("复制完整反向互补序列", "Copy Full Reverse Complement"),
                action: #selector(handleCopyFullRC(_:)),
                keyEquivalent: ""
            )
            copyFullRC.target = self
            menu.addItem(copyFullRC)
        }

        menu.addItem(.separator())
        let pasteNew = NSMenuItem(
            title: language.t("从剪贴板粘贴序列 (⌘V / Ctrl+V)", "Paste Sequences from Clipboard (⌘V / Ctrl+V)"),
            action: #selector(handlePaste(_:)),
            keyEquivalent: ""
        )
        pasteNew.target = self
        menu.addItem(pasteNew)

        return menu
    }

    @objc private func handleCopySelectionPlain(_ sender: Any?) {
        guard let record = record, let range = selectionRange else { return }
        let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
        onCopyText?(sub, language.t("已复制选中序列：\(range.lowerBound)–\(range.upperBound)（\(sub.count) \(record.type.unitLabel)）", "Copied selection: \(range.lowerBound)–\(range.upperBound) (\(sub.count) \(record.type.unitLabel))"))
    }

    @objc private func handleCopySelectionFASTA(_ sender: Any?) {
        guard let record = record, let range = selectionRange else { return }
        let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
        let subRec = SequenceRecord(name: "\(record.name)_\(range.lowerBound)-\(range.upperBound)", rawSequence: sub, type: record.type)
        onCopyText?(FastaParser.format([subRec]), language.t("已复制选中区段 FASTA（\(sub.count) \(record.type.unitLabel)）", "Copied selection FASTA (\(sub.count) \(record.type.unitLabel))"))
    }

    @objc private func handleCopySelectionRC(_ sender: Any?) {
        guard let record = record, let range = selectionRange else { return }
        let sub = record.subsequence(start: range.lowerBound, end: range.upperBound)
        let rc = TranslationEngine.reverseComplement(sub)
        onCopyText?(rc, language.t("已复制选中区段反向互补（\(rc.count) bp）", "Copied selected RevComp (\(rc.count) bp)"))
    }

    @objc private func handleCopyFullFASTA(_ sender: Any?) {
        guard let record = record else { return }
        onCopyText?(FastaParser.format([record]), language.t("已复制 FASTA：\(record.name)（\(record.ungappedLength) \(record.type.unitLabel)）", "Copied FASTA: \(record.name) (\(record.ungappedLength) \(record.type.unitLabel))"))
    }

    @objc private func handleCopyFullPlain(_ sender: Any?) {
        guard let record = record else { return }
        let seq = record.ungappedSequence
        onCopyText?(seq, language.t("已复制纯序列：\(record.name)（\(seq.count) \(record.type.unitLabel)）", "Copied sequence: \(record.name) (\(seq.count) \(record.type.unitLabel))"))
    }

    @objc private func handleCopyFullRC(_ sender: Any?) {
        guard let record = record else { return }
        let rc = TranslationEngine.reverseComplement(record.ungappedSequence)
        onCopyText?(rc, language.t("已复制反向互补序列（\(rc.count) bp）", "Copied reverse complement (\(rc.count) bp)"))
    }

    @objc private func handlePaste(_ sender: Any?) {
        onPasteClipboard?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let record = record else { return }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor.textBackgroundColor.setFill()
        ctx.fill(dirtyRect)

        guard !seqBytes.isEmpty else { return }

        let lineLen = max(20, config.lineLength)
        let totalBlocks = Int(ceil(Double(seqBytes.count) / Double(lineLen)))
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
            let blockEndPos = min(seqBytes.count, (b + 1) * lineLen)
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
                let ch = Character(UnicodeScalar(seqBytes[pos - 1]))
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
            if showComp && compBytes.count == seqBytes.count {
                ("3'" as NSString).draw(
                    at: NSPoint(x: 10, y: y + 1),
                    withAttributes: [.font: smallFont, .foregroundColor: NSColor.tertiaryLabelColor]
                )
                for col in 0..<countInBlock {
                    let pos = blockStartPos + col
                    let ch = Character(UnicodeScalar(compBytes[pos - 1]))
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
