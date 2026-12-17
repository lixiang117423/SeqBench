import AppKit
import SwiftUI
import SeqBenchCore

/// 比对视图排版模式
public enum AlignmentLayoutMode: String, CaseIterable, Identifiable {
    case wrapped = "Wrapped"
    case continuous = "Continuous"

    public var id: String { rawValue }
}

/// 比对查看器配置项（默认 MacVector Classic 网格风格）
public struct AlignmentViewConfig: Equatable {
    public var layoutMode: AlignmentLayoutMode = .wrapped
    public var lineLength: Int = 80
    /// 开启后在 Wrapped 模式下按窗口宽度自动计算每行列数
    public var autoFitWidth: Bool = true
    /// 分组间隔：0=紧贴网格（MacVector 经典），3=密码子分组，10=每 10 位分组
    public var blockingSize: Int = 0
    public var colorScheme: AlignmentColorScheme = .macVectorClassic
    public var referenceRowIndex: Int = 0
    public var useDotsForMatches: Bool = false
    public var showCellBorders: Bool = true
    public var showRuler: Bool = true
    public var showEndCoordinates: Bool = false
    /// 底部共识轨道样式（经典 IUPAC 方格 / SeqLogo 信息量 / SeqLogo 频率 / 双轨 / 隐藏）
    public var consensusStyle: ConsensusDisplayStyle = .classicIUPAC
    /// SeqLogo 轨道像素高度
    public var seqLogoHeight: CGFloat = 54.0
    public var showIUPACConsensus: Bool = true
    public var showConservationBar: Bool = false
    public var fontSize: CGFloat = 12.5
    public var nameColumnWidth: CGFloat = 185.0

    public var showConsensus: Bool {
        get { consensusStyle != .hidden }
        set {
            if newValue {
                if consensusStyle == .hidden { consensusStyle = .classicIUPAC }
            } else {
                consensusStyle = .hidden
            }
        }
    }

    public init() {}
}

/// 高性能 CoreGraphics 多序列比对网格画布（MacVector Classic 彩色方格 + 红色斜体标尺 + 中间省略名 + IUPAC 共识行）
struct AlignmentCanvasView: NSViewRepresentable {
    let alignment: AlignmentResult
    let config: AlignmentViewConfig

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        let docView = AlignmentDocumentNSView(frame: .zero)
        scrollView.documentView = docView
        context.coordinator.observe(scrollView: scrollView, documentView: docView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let docView = scrollView.documentView as? AlignmentDocumentNSView else { return }
        docView.configure(alignment: alignment, config: config)
    }

    final class Coordinator: NSObject {
        private var boundsObserver: NSObjectProtocol?
        private var frameObserver: NSObjectProtocol?

        func observe(scrollView: NSScrollView, documentView: AlignmentDocumentNSView) {
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { _ in
                if documentView.isContinuousMode {
                    documentView.needsDisplay = true
                }
            }
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { _ in
                documentView.handleViewportResize()
            }
        }

        deinit {
            if let obs = boundsObserver { NotificationCenter.default.removeObserver(obs) }
            if let obs = frameObserver { NotificationCenter.default.removeObserver(obs) }
        }
    }
}

/// Flipped NSView：按块/可见列裁剪绘制，支持 MacVector 经典带框方格与自动适宽换行
final class AlignmentDocumentNSView: NSView {
    override var isFlipped: Bool { true }

    var isContinuousMode: Bool { config.layoutMode == .continuous }

    private var alignment: AlignmentResult?
    private var config = AlignmentViewConfig()

    // 预拆分缓存矩阵
    private var seqMatrices: [[Character]] = []
    private var consensusChars: [Character] = []
    private var iupacConsensusChars: [Character] = []
    private var conservedFlags: [Bool] = []
    private var conservationScores: [Double] = []
    private var logoColumns: [ColumnLogoProfile] = []
    private var prefixUngapped: [[Int]] = []

    // 几何缓存
    private var cellWidth: CGFloat = 14.0
    private var rowHeight: CGFloat = 20.0
    private var effectiveLineLength: Int = 80
    private var blockHeight: CGFloat = 140.0
    private let topPadding: CGFloat = 14.0
    private let leftPadding: CGFloat = 10.0
    private let blockSpacing: CGFloat = 24.0
    private let conservationBarHeight: CGFloat = 16.0
    private let blockGapWidth: CGFloat = 6.0

    func configure(alignment: AlignmentResult, config: AlignmentViewConfig) {
        let dataChanged = (
            self.alignment?.id != alignment.id ||
            self.alignment?.sequences.count != alignment.sequences.count ||
            self.alignment?.alignmentLength != alignment.alignmentLength ||
            self.alignment?.sequenceType != alignment.sequenceType ||
            self.alignment?.consensus != alignment.consensus
        )
        self.alignment = alignment
        self.config = config

        if dataChanged {
            seqMatrices = alignment.sequences.map { Array($0.rawSequence) }
            consensusChars = Array(alignment.consensus)
            iupacConsensusChars = Array(alignment.iupacConsensus)
            conservedFlags = alignment.isColumnConserved
            conservationScores = alignment.conservationScores
            logoColumns = alignment.logoColumns
            prefixUngapped = seqMatrices.map { row in
                var acc = 0
                return row.map { ch in
                    if ch != "-" { acc += 1 }
                    return acc
                }
            }
        }

        recalculateLayout()
        needsDisplay = true
    }

    func handleViewportResize() {
        guard config.layoutMode == .wrapped && config.autoFitWidth else { return }
        let newLen = computeEffectiveLineLength()
        if newLen != effectiveLineLength {
            recalculateLayout()
            needsDisplay = true
        }
    }

    private func computeEffectiveLineLength() -> Int {
        guard config.layoutMode == .wrapped else {
            return max(1, alignment?.alignmentLength ?? 80)
        }
        if !config.autoFitWidth {
            return max(20, min(300, config.lineLength))
        }
        let availW = (enclosingScrollView?.contentSize.width ?? 900)
        let endCoordSpace: CGFloat = config.showEndCoordinates ? 62.0 : 18.0
        let gridAvail = max(200.0, availW - leftPadding - config.nameColumnWidth - 14.0 - endCoordSpace)
        let avgCell = cellWidth + (config.blockingSize > 0 ? blockGapWidth / CGFloat(config.blockingSize) : 0.0)
        let rawCols = Int(floor(gridAvail / max(6.0, avgCell)))
        // 向下取整到 5 的倍数（或 10 的倍数更整齐），确保视觉对称
        let snapped = max(20, min(240, (rawCols / 5) * 5))
        return snapped
    }

    private func recalculateLayout() {
        let font = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .semibold)
        let glyphW = ceil(("W" as NSString).size(withAttributes: [.font: font]).width)
        cellWidth = config.showCellBorders ? (glyphW + 5.0) : (glyphW + 2.0)
        rowHeight = ceil(config.fontSize * 1.56)

        guard let alignment = alignment, alignment.alignmentLength > 0 else {
            setFrameSizeIfNeeded(CGSize(width: 600, height: 400))
            return
        }

        let nSeq = alignment.sequences.count
        let totalCols = alignment.alignmentLength
        let minW = enclosingScrollView?.contentSize.width ?? 760
        let minH = enclosingScrollView?.contentSize.height ?? 450

        if config.layoutMode == .wrapped {
            effectiveLineLength = computeEffectiveLineLength()
            let totalBlocks = max(1, Int(ceil(Double(totalCols) / Double(effectiveLineLength))))

            var h: CGFloat = 0
            if config.showRuler { h += rowHeight }
            h += CGFloat(nSeq) * rowHeight
            if config.consensusStyle.showsSeqLogo { h += config.seqLogoHeight + 8 }
            if config.consensusStyle.showsClassicRow { h += rowHeight + 6 }
            if config.showConservationBar { h += conservationBarHeight + 6 }
            h += blockSpacing
            blockHeight = h

            let groupGaps = config.blockingSize > 0 ? max(0, (effectiveLineLength - 1) / config.blockingSize) : 0
            let seqAreaWidth = CGFloat(effectiveLineLength) * cellWidth + CGFloat(groupGaps) * blockGapWidth
            let endCoordWidth: CGFloat = config.showEndCoordinates ? 62.0 : 18.0
            let contentW = leftPadding + config.nameColumnWidth + 14.0 + seqAreaWidth + endCoordWidth
            let contentH = topPadding + CGFloat(totalBlocks) * blockHeight + 24.0
            setFrameSizeIfNeeded(CGSize(width: max(minW, contentW), height: max(minH, contentH)))
        } else {
            effectiveLineLength = totalCols
            let groupGaps = config.blockingSize > 0 ? max(0, (totalCols - 1) / config.blockingSize) : 0
            let seqAreaWidth = CGFloat(totalCols) * cellWidth + CGFloat(groupGaps) * blockGapWidth
            let contentW = leftPadding + config.nameColumnWidth + 14.0 + seqAreaWidth + 40.0

            var contentH = topPadding
            if config.showRuler { contentH += rowHeight + 4 }
            contentH += CGFloat(nSeq) * rowHeight
            if config.consensusStyle.showsSeqLogo { contentH += config.seqLogoHeight + 10 }
            if config.consensusStyle.showsClassicRow { contentH += rowHeight + 8 }
            if config.showConservationBar { contentH += conservationBarHeight + 10 }
            contentH += 30.0
            setFrameSizeIfNeeded(CGSize(width: max(minW, contentW), height: max(minH, contentH)))
        }
    }

    private func setFrameSizeIfNeeded(_ target: CGSize) {
        if abs(frame.size.width - target.width) > 0.5 || abs(frame.size.height - target.height) > 0.5 {
            setFrameSize(target)
        }
    }

    private func seqOriginX() -> CGFloat {
        leftPadding + config.nameColumnWidth + 12.0
    }

    private func columnX(colInBlock: Int, originX: CGFloat) -> CGFloat {
        let gapCount = config.blockingSize > 0 ? (colInBlock / config.blockingSize) : 0
        return originX + CGFloat(colInBlock) * cellWidth + CGFloat(gapCount) * blockGapWidth
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let alignment = alignment,
              alignment.alignmentLength > 0 else { return }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor.textBackgroundColor.setFill()
        ctx.fill(dirtyRect)

        if config.layoutMode == .wrapped {
            drawWrapped(in: ctx, dirtyRect: dirtyRect, alignment: alignment, isDark: isDark)
        } else {
            drawContinuous(in: ctx, dirtyRect: dirtyRect, alignment: alignment, isDark: isDark)
        }
    }

    // MARK: - 换行分块模式（MacVector 经典视图）

    private func drawWrapped(in ctx: CGContext, dirtyRect: NSRect, alignment: AlignmentResult, isDark: Bool) {
        let lineLen = max(20, effectiveLineLength)
        let totalCols = alignment.alignmentLength
        let totalBlocks = Int(ceil(Double(totalCols) / Double(lineLen)))
        let firstBlock = max(0, Int(floor((dirtyRect.minY - topPadding) / blockHeight)) - 1)
        let lastBlock = min(totalBlocks - 1, Int(ceil((dirtyRect.maxY - topPadding) / blockHeight)) + 1)
        guard firstBlock <= lastBlock else { return }

        let originX = seqOriginX()
        let monoFont = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .bold)
        let labelFont = NSFont.systemFont(ofSize: min(12.5, max(10.0, config.fontSize - 0.5)), weight: .semibold)
        let rulerFont = italicFont(size: max(9.5, config.fontSize - 2.0))
        let smallFont = NSFont.monospacedSystemFont(ofSize: max(9.0, config.fontSize - 2.5), weight: .regular)
        let refRow = min(max(0, config.referenceRowIndex), max(0, seqMatrices.count - 1))

        for b in firstBlock...lastBlock {
            let startCol = b * lineLen
            let endCol = min(totalCols, startCol + lineLen)
            let countInBlock = endCol - startCol
            var y = topPadding + CGFloat(b) * blockHeight

            // 1. 顶部红色斜体 10 bp 刻度尺
            if config.showRuler {
                drawRuler(startCol: startCol, count: countInBlock, originX: originX, y: y, font: rulerFont, isDark: isDark)
                y += rowHeight
            }

            // 2. 各条序列行
            for row in 0..<alignment.sequences.count {
                let seq = alignment.sequences[row]
                let isRefHighlight = ((config.colorScheme == .diffReference || config.useDotsForMatches) && row == refRow)
                drawSequenceNameCell(
                    ctx: ctx,
                    name: seq.name,
                    x: leftPadding,
                    y: y,
                    width: config.nameColumnWidth,
                    font: labelFont,
                    isHighlighted: isRefHighlight,
                    isDark: isDark
                )

                for localCol in 0..<countInBlock {
                    let globalCol = startCol + localCol
                    let x = columnX(colInBlock: localCol, originX: originX)
                    drawResidueCell(
                        ctx: ctx,
                        row: row,
                        col: globalCol,
                        refRow: refRow,
                        seqType: alignment.sequenceType,
                        x: x,
                        y: y,
                        font: monoFont,
                        isDark: isDark
                    )
                }

                if config.showEndCoordinates {
                    let endPos = (row < prefixUngapped.count && (endCol - 1) < prefixUngapped[row].count)
                        ? prefixUngapped[row][endCol - 1] : 0
                    let endX = columnX(colInBlock: countInBlock - 1, originX: originX) + cellWidth + 8
                    ("\(endPos)" as NSString).draw(
                        at: NSPoint(x: endX, y: y + 2),
                        withAttributes: [.font: smallFont, .foregroundColor: NSColor.tertiaryLabelColor]
                    )
                }

                y += rowHeight
            }

            // 3. Sequence Logo 堆叠共识轨道（可选 Bits / 频率 %）
            if config.consensusStyle.showsSeqLogo {
                y += 6
                let maxBits = alignment.sequenceType.isNucleic ? log2(4.0) : log2(20.0)
                let axisRect = NSRect(x: leftPadding, y: y, width: config.nameColumnWidth, height: config.seqLogoHeight)
                SeqLogoRenderer.drawLogoAxis(
                    in: ctx,
                    labelRect: axisRect,
                    maxBits: maxBits,
                    useBits: config.consensusStyle.usesBitsScale,
                    isDark: isDark
                )
                for localCol in 0..<countInBlock {
                    let globalCol = startCol + localCol
                    guard globalCol < logoColumns.count else { continue }
                    let x = columnX(colInBlock: localCol, originX: originX)
                    let logoRect = NSRect(x: x, y: y, width: cellWidth, height: config.seqLogoHeight)
                    SeqLogoRenderer.drawColumnLogo(
                        in: ctx,
                        profile: logoColumns[globalCol],
                        rect: logoRect,
                        useBits: config.consensusStyle.usesBitsScale,
                        seqType: alignment.sequenceType,
                        colorScheme: config.colorScheme,
                        isDark: isDark
                    )
                }
                y += config.seqLogoHeight + 2
            }

            // 4. MacVector 风格 IUPAC Consensus 行（保守列彩色底，变异列白底黑框）
            if config.consensusStyle.showsClassicRow {
                y += 5
                drawConsensusLabel(x: leftPadding, y: y, width: config.nameColumnWidth, font: boldItalicFont(size: min(12.0, config.fontSize - 0.5)))
                for localCol in 0..<countInBlock {
                    let globalCol = startCol + localCol
                    let x = columnX(colInBlock: localCol, originX: originX)
                    drawConsensusCell(
                        ctx: ctx,
                        col: globalCol,
                        seqType: alignment.sequenceType,
                        x: x,
                        y: y,
                        font: monoFont,
                        isDark: isDark
                    )
                }
                y += rowHeight
            }

            // 4. 可选保守度柱状图
            if config.showConservationBar {
                y += 4
                for localCol in 0..<countInBlock {
                    let globalCol = startCol + localCol
                    let score = globalCol < conservationScores.count ? conservationScores[globalCol] : 0.0
                    let barH = max(1.0, CGFloat(score) * (conservationBarHeight - 2.0))
                    let x = columnX(colInBlock: localCol, originX: originX)
                    let rect = NSRect(x: x + 0.5, y: y + (conservationBarHeight - barH), width: max(1.0, cellWidth - 1.0), height: barH)
                    let color = score >= 0.999 ? NSColor.systemTeal : NSColor.systemBlue.withAlphaComponent(0.65)
                    color.setFill()
                    ctx.fill(rect)
                }
            }
        }
    }

    // MARK: - 横向连续滚动模式（冻结左侧序列名与顶部刻度）

    private func drawContinuous(in ctx: CGContext, dirtyRect: NSRect, alignment: AlignmentResult, isDark: Bool) {
        let totalCols = alignment.alignmentLength
        let originX = seqOriginX()
        let visibleOrigin = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let pinnedLabelX = max(leftPadding, visibleOrigin.x + leftPadding)
        let gutterRightEdge = max(originX - 4, visibleOrigin.x + originX - 4)

        let monoFont = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .bold)
        let labelFont = NSFont.systemFont(ofSize: min(12.5, max(10.0, config.fontSize - 0.5)), weight: .semibold)
        let rulerFont = italicFont(size: max(9.5, config.fontSize - 2.0))
        let refRow = min(max(0, config.referenceRowIndex), max(0, seqMatrices.count - 1))

        let avgStride = cellWidth + (config.blockingSize > 0 ? blockGapWidth / CGFloat(config.blockingSize) : 0.0)
        let firstCol = max(0, Int(floor((dirtyRect.minX - originX) / max(4.0, avgStride))) - 3)
        let lastCol = min(totalCols - 1, Int(ceil((dirtyRect.maxX - originX) / max(4.0, avgStride))) + 3)
        guard firstCol <= lastCol else { return }

        let seqStartY = topPadding + (config.showRuler ? rowHeight + 4 : 0)

        for row in 0..<alignment.sequences.count {
            let y = seqStartY + CGFloat(row) * rowHeight
            if y + rowHeight < dirtyRect.minY || y > dirtyRect.maxY { continue }
            for col in firstCol...lastCol {
                let x = columnX(colInBlock: col, originX: originX)
                drawResidueCell(
                    ctx: ctx,
                    row: row,
                    col: col,
                    refRow: refRow,
                    seqType: alignment.sequenceType,
                    x: x,
                    y: y,
                    font: monoFont,
                    isDark: isDark
                )
            }
        }

        var footerY = seqStartY + CGFloat(alignment.sequences.count) * rowHeight
        var logoTrackY: CGFloat?
        var classicConsensusY: CGFloat?

        if config.consensusStyle.showsSeqLogo {
            footerY += 6
            logoTrackY = footerY
            for col in firstCol...lastCol {
                guard col < logoColumns.count else { continue }
                let x = columnX(colInBlock: col, originX: originX)
                let logoRect = NSRect(x: x, y: footerY, width: cellWidth, height: config.seqLogoHeight)
                SeqLogoRenderer.drawColumnLogo(
                    in: ctx,
                    profile: logoColumns[col],
                    rect: logoRect,
                    useBits: config.consensusStyle.usesBitsScale,
                    seqType: alignment.sequenceType,
                    colorScheme: config.colorScheme,
                    isDark: isDark
                )
            }
            footerY += config.seqLogoHeight + 4
        }

        if config.consensusStyle.showsClassicRow {
            footerY += 6
            classicConsensusY = footerY
            for col in firstCol...lastCol {
                let x = columnX(colInBlock: col, originX: originX)
                drawConsensusCell(
                    ctx: ctx,
                    col: col,
                    seqType: alignment.sequenceType,
                    x: x,
                    y: footerY,
                    font: monoFont,
                    isDark: isDark
                )
            }
            footerY += rowHeight
        }

        if config.showRuler {
            let rulerY = max(topPadding, visibleOrigin.y)
            NSColor.textBackgroundColor.setFill()
            ctx.fill(NSRect(x: dirtyRect.minX, y: rulerY - 2, width: dirtyRect.width, height: rowHeight + 4))
            drawRuler(startCol: firstCol, count: lastCol - firstCol + 1, originX: originX, y: rulerY, font: rulerFont, isDark: isDark, useGlobalColX: true)
        }

        // 冻结左侧名称列
        let gutterRect = NSRect(x: max(0, visibleOrigin.x), y: dirtyRect.minY, width: gutterRightEdge - max(0, visibleOrigin.x), height: dirtyRect.height)
        NSColor.textBackgroundColor.setFill()
        ctx.fill(gutterRect)

        for row in 0..<alignment.sequences.count {
            let y = seqStartY + CGFloat(row) * rowHeight
            if y + rowHeight < dirtyRect.minY || y > dirtyRect.maxY { continue }
            let isRefHighlight = ((config.colorScheme == .diffReference || config.useDotsForMatches) && row == refRow)
            drawSequenceNameCell(
                ctx: ctx,
                name: alignment.sequences[row].name,
                x: pinnedLabelX,
                y: y,
                width: config.nameColumnWidth,
                font: labelFont,
                isHighlighted: isRefHighlight,
                isDark: isDark
            )
        }

        if let lY = logoTrackY {
            let maxBits = alignment.sequenceType.isNucleic ? log2(4.0) : log2(20.0)
            let axisRect = NSRect(x: pinnedLabelX, y: lY, width: config.nameColumnWidth, height: config.seqLogoHeight)
            SeqLogoRenderer.drawLogoAxis(
                in: ctx,
                labelRect: axisRect,
                maxBits: maxBits,
                useBits: config.consensusStyle.usesBitsScale,
                isDark: isDark
            )
        }

        if let cY = classicConsensusY {
            drawConsensusLabel(x: pinnedLabelX, y: cY, width: config.nameColumnWidth, font: boldItalicFont(size: min(12.0, config.fontSize - 0.5)))
        }
    }

    // MARK: - 单格与辅助绘制

    private func drawRuler(
        startCol: Int,
        count: Int,
        originX: CGFloat,
        y: CGFloat,
        font: NSFont,
        isDark: Bool,
        useGlobalColX: Bool = false
    ) {
        let rulerColor = isDark
            ? NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.45, alpha: 1)
            : NSColor(calibratedRed: 0.80, green: 0.10, blue: 0.12, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: rulerColor]
        for offset in 0..<count {
            let globalCol = startCol + offset
            let pos = globalCol + 1
            if pos % 10 == 0 {
                let x = columnX(colInBlock: useGlobalColX ? globalCol : offset, originX: originX)
                let label = "\(pos)" as NSString
                let size = label.size(withAttributes: attrs)
                label.draw(at: NSPoint(x: x + (cellWidth - size.width) / 2.0, y: y + 2), withAttributes: attrs)
            }
        }
    }

    private func drawSequenceNameCell(
        ctx: CGContext,
        name: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        font: NSFont,
        isHighlighted: Bool,
        isDark: Bool
    ) {
        let rect = NSRect(x: x, y: y, width: width, height: rowHeight)
        let bg = isDark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        bg.setFill()
        ctx.fill(rect)

        let border = isDark ? NSColor(white: 0.28, alpha: 1) : NSColor(white: 0.82, alpha: 1)
        ctx.setStrokeColor(border.cgColor)
        ctx.setLineWidth(0.5)
        ctx.stroke(rect.insetBy(dx: 0.25, dy: 0.25))

        // 关键细节：采用中间省略（Middle Truncation），完整保留基因名前缀与后缀 ID
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: isHighlighted ? NSColor.controlAccentColor : NSColor.labelColor,
            .paragraphStyle: style
        ]
        let textRect = NSRect(x: x + 6, y: y + (rowHeight - font.pointSize) * 0.35, width: width - 10, height: rowHeight)
        (name as NSString).draw(in: textRect, withAttributes: attrs)
    }

    private func drawConsensusLabel(x: CGFloat, y: CGFloat, width: CGFloat, font: NSFont) {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style
        ]
        let rect = NSRect(x: x, y: y + (rowHeight - font.pointSize) * 0.32, width: width - 6, height: rowHeight)
        ("consensus" as NSString).draw(in: rect, withAttributes: attrs)
    }

    private func drawResidueCell(
        ctx: CGContext,
        row: Int,
        col: Int,
        refRow: Int,
        seqType: SequenceType,
        x: CGFloat,
        y: CGFloat,
        font: NSFont,
        isDark: Bool
    ) {
        guard row < seqMatrices.count, col < seqMatrices[row].count else { return }
        let ch = seqMatrices[row][col]
        var displayChar = ch
        var bg: NSColor = .clear
        var fg: NSColor = NSColor.labelColor

        let neutralDotBg = isDark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)

        switch config.colorScheme {
        case .macVectorClassic:
            let refChar: Character = (refRow < seqMatrices.count && col < seqMatrices[refRow].count)
                ? seqMatrices[refRow][col]
                : (col < consensusChars.count ? consensusChars[col] : "-")
            if config.useDotsForMatches && row != refRow && ch == refChar && ch != "-" {
                displayChar = "."
                bg = neutralDotBg
                fg = NSColor.secondaryLabelColor
            } else {
                let pair = seqType.isNucleic
                    ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: isDark)
                    : BioColorPalette.macVectorProteinColors(for: ch, isDark: isDark)
                bg = pair.bg
                fg = pair.fg
            }

        case .monochrome:
            fg = (ch == "-") ? NSColor.tertiaryLabelColor : NSColor.labelColor

        case .bioChemistry:
            let pair = seqType.isNucleic
                ? BioColorPalette.nucleotideColors(for: ch, isDark: isDark)
                : BioColorPalette.proteinColors(for: ch, isDark: isDark)
            bg = pair.bg
            fg = pair.fg

        case .diffConsensus:
            let cons = col < consensusChars.count ? consensusChars[col] : "-"
            if ch == cons && ch != "-" {
                if config.useDotsForMatches { displayChar = "." }
                bg = config.showCellBorders ? neutralDotBg : .clear
                fg = NSColor.secondaryLabelColor
            } else {
                let pair = BioColorPalette.mismatchColors(for: ch, type: seqType, isDark: isDark)
                bg = pair.bg
                fg = pair.fg
            }

        case .diffReference:
            let refChar = (refRow < seqMatrices.count && col < seqMatrices[refRow].count) ? seqMatrices[refRow][col] : "-"
            if row == refRow {
                let pair = seqType.isNucleic
                    ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: isDark)
                    : BioColorPalette.macVectorProteinColors(for: ch, isDark: isDark)
                bg = pair.bg
                fg = pair.fg
            } else if ch == refChar && ch != "-" {
                if config.useDotsForMatches { displayChar = "." }
                bg = config.showCellBorders ? neutralDotBg : .clear
                fg = NSColor.secondaryLabelColor
            } else {
                let pair = BioColorPalette.mismatchColors(for: ch, type: seqType, isDark: isDark)
                bg = pair.bg
                fg = pair.fg
            }
        }

        let cellRect = NSRect(x: x, y: y, width: cellWidth, height: rowHeight)
        if bg != .clear {
            bg.setFill()
            ctx.fill(cellRect)
        }
        if config.showCellBorders {
            let borderCol = isDark ? NSColor(white: 0.08, alpha: 0.7) : NSColor(white: 0.22, alpha: 0.45)
            ctx.setStrokeColor(borderCol.cgColor)
            ctx.setLineWidth(0.6)
            ctx.stroke(cellRect.insetBy(dx: 0.3, dy: 0.3))
        }

        drawCenteredGlyph(String(displayChar), in: cellRect, font: font, color: fg)
    }

    private func drawConsensusCell(
        ctx: CGContext,
        col: Int,
        seqType: SequenceType,
        x: CGFloat,
        y: CGFloat,
        font: NSFont,
        isDark: Bool
    ) {
        let ch: Character
        if config.showIUPACConsensus && col < iupacConsensusChars.count {
            ch = iupacConsensusChars[col]
        } else if col < consensusChars.count {
            ch = consensusChars[col]
        } else {
            ch = "-"
        }
        let isConserved = col < conservedFlags.count ? conservedFlags[col] : false
        let cellRect = NSRect(x: x, y: y, width: cellWidth, height: rowHeight)

        let bg: NSColor
        let fg: NSColor
        if isConserved && config.colorScheme != .monochrome {
            let pair = seqType.isNucleic
                ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: isDark)
                : BioColorPalette.macVectorProteinColors(for: ch, isDark: isDark)
            bg = pair.bg
            fg = pair.fg
        } else {
            // 变异/多态位点：白底黑框 + IUPAC 简并字母，一眼锁定变异列
            bg = isDark ? NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.18, alpha: 1) : .white
            fg = NSColor.labelColor
        }

        bg.setFill()
        ctx.fill(cellRect)

        let borderColor = isDark ? NSColor(white: 0.40, alpha: 0.8) : NSColor(white: 0.25, alpha: 0.65)
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(0.65)
        ctx.stroke(cellRect.insetBy(dx: 0.3, dy: 0.3))

        drawCenteredGlyph(String(ch), in: cellRect, font: font, color: fg)
    }

    private func drawCenteredGlyph(_ glyph: String, in rect: NSRect, font: NSFont, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let nsStr = glyph as NSString
        let size = nsStr.size(withAttributes: attrs)
        let gx = rect.minX + (rect.width - size.width) / 2.0
        let gy = rect.minY + (rect.height - size.height) / 2.0
        nsStr.draw(at: NSPoint(x: gx, y: gy), withAttributes: attrs)
    }

    private func italicFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .regular)
        return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
    }

    private func boldItalicFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
    }
}
