import AppKit
import CoreGraphics
import CoreText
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

/// 画布内检索命中高亮与自动滚动指令
public struct AlignmentCanvasHighlight: Equatable {
    public var activeRow: Int?
    public var activeColRange: Range<Int>?
    public var matchedRows: Set<Int>
    public var scrollRequestID: Int

    public init(
        activeRow: Int? = nil,
        activeColRange: Range<Int>? = nil,
        matchedRows: Set<Int> = [],
        scrollRequestID: Int = 0
    ) {
        self.activeRow = activeRow
        self.activeColRange = activeColRange
        self.matchedRows = matchedRows
        self.scrollRequestID = scrollRequestID
    }
}

/// 画布交互状态与右键菜单/剪贴板回调
struct AlignmentCanvasInteraction {
    var language: AppLanguage = .zhHans
    var selectedRows: Set<Int> = []
    var selectedColRange: ClosedRange<Int>? = nil
    var onSelectionChange: ((Set<Int>, ClosedRange<Int>?) -> Void)?
    var onCopyFASTA: ((Bool) -> Void)?
    var onCopyPlain: ((Bool) -> Void)?
    var onCopyName: ((Int) -> Void)?
    var onPasteAppend: (() -> Void)?
    var onOpenPasteSheet: (() -> Void)?
    var onOpenSingleSequence: ((Int) -> Void)?
    var onSetReferenceRow: ((Int) -> Void)?
    /// 仅当用户在设置中开启 EBI InterProScan 时非空
    var onRunInterPro: (() -> Void)? = nil
    var onRunBlast: (() -> Void)? = nil
}

/// 高性能视口锁定 CoreText/CoreGraphics 多序列比对网格画布（恒定视口显存 + 严格 2D 裁剪 + 批量绘制，120 FPS 丝滑滚动）
struct AlignmentCanvasView: NSViewRepresentable {
    let alignment: AlignmentResult
    let config: AlignmentViewConfig
    var highlight: AlignmentCanvasHighlight = AlignmentCanvasHighlight()
    var interaction: AlignmentCanvasInteraction = AlignmentCanvasInteraction()

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AlignmentViewportContainerView {
        let container = AlignmentViewportContainerView(frame: .zero)
        context.coordinator.observe(container: container)
        return container
    }

    func updateNSView(_ container: AlignmentViewportContainerView, context: Context) {
        container.configure(alignment: alignment, config: config, highlight: highlight, interaction: interaction)
    }

    final class Coordinator: NSObject {
        private var boundsObserver: NSObjectProtocol?
        private var frameObserver: NSObjectProtocol?

        func observe(container: AlignmentViewportContainerView) {
            let clipView = container.scrollView.contentView
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak container] _ in
                container?.handleScrollDidChange()
            }
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: clipView,
                queue: .main
            ) { [weak container] _ in
                container?.handleViewportResize()
            }
        }

        deinit {
            if let obs = boundsObserver { NotificationCenter.default.removeObserver(obs) }
            if let obs = frameObserver { NotificationCenter.default.removeObserver(obs) }
        }
    }
}

/// 空绘虚拟占位视图（承载文档逻辑尺寸供原生 NSScrollView 惯性滚动，同时承接点击选区、拖动框选、右键菜单与原生 Edit 复制/粘贴）
private final class AlignmentScrollSizerView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {}

    weak var canvasView: AlignmentViewportCanvasView?

    private var dragAnchorRow: Int?
    private var dragAnchorCol: Int?
    private var dragStartedInName: Bool = false
    private var lastAnchorRow: Int?
    private var contextMenuRow: Int?

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let canvas = canvasView else { return }
        let vp = canvas.convert(event.locationInWindow, from: nil)
        guard let hit = canvas.hitTestCell(atViewportPoint: vp) else {
            canvas.updateSelection(rows: [], colRange: nil)
            dragAnchorRow = nil
            dragAnchorCol = nil
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var newRows = canvas.selectedRows
        var newColRange: ClosedRange<Int>? = nil

        if flags.contains(.shift), let anchor = lastAnchorRow {
            let lo = min(anchor, hit.row)
            let hi = max(anchor, hit.row)
            newRows = Set(lo...hi)
        } else if flags.contains(.command) {
            if newRows.contains(hit.row) {
                newRows.remove(hit.row)
            } else {
                newRows.insert(hit.row)
            }
            lastAnchorRow = hit.row
        } else {
            newRows = [hit.row]
            lastAnchorRow = hit.row
        }

        dragAnchorRow = hit.row
        dragAnchorCol = hit.col
        dragStartedInName = hit.isNameCell
        newColRange = nil
        canvas.updateSelection(rows: newRows, colRange: newColRange)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let canvas = canvasView, let anchorRow = dragAnchorRow else { return }
        let vp = canvas.convert(event.locationInWindow, from: nil)
        guard let hit = canvas.hitTestCell(atViewportPoint: vp) else { return }

        let loRow = min(anchorRow, hit.row)
        let hiRow = max(anchorRow, hit.row)
        let rows = Set(loRow...hiRow)

        if !dragStartedInName, let aCol = dragAnchorCol, let cCol = hit.col {
            let loCol = min(aCol, cCol)
            let hiCol = max(aCol, cCol)
            canvas.updateSelection(rows: rows, colRange: loCol...hiCol)
        } else {
            canvas.updateSelection(rows: rows, colRange: nil)
        }
    }

    @objc func copy(_ sender: Any?) {
        guard let canvas = canvasView else { return }
        let hasColSel = (canvas.selectedColRange != nil)
        if hasColSel {
            canvas.interaction.onCopyPlain?(false)
        } else {
            canvas.interaction.onCopyFASTA?(false)
        }
    }

    @objc func paste(_ sender: Any?) {
        canvasView?.interaction.onPasteAppend?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let canvas = canvasView else { return nil }
        window?.makeFirstResponder(self)
        let vp = canvas.convert(event.locationInWindow, from: nil)
        let hit = canvas.hitTestCell(atViewportPoint: vp)
        let lang = canvas.interaction.language

        if let hit = hit {
            contextMenuRow = hit.row
            if !canvas.selectedRows.contains(hit.row) {
                lastAnchorRow = hit.row
                canvas.updateSelection(rows: [hit.row], colRange: nil)
            }
        } else {
            contextMenuRow = canvas.selectedRows.min() ?? canvas.activeSearchRow
        }

        let menu = NSMenu(title: "SequenceActions")
        let hasRowSelection = !canvas.selectedRows.isEmpty || (contextMenuRow != nil)
        let hasColSelection = (canvas.selectedColRange != nil)
        let rowCount = max(canvas.selectedRows.count, contextMenuRow != nil ? 1 : 0)

        if hasRowSelection {
            if hasColSelection, let range = canvas.selectedColRange {
                let s1 = range.lowerBound + 1
                let e1 = range.upperBound + 1
                let copyRegionPlain = NSMenuItem(
                    title: lang.t("复制选中区段纯序列 (\(s1)–\(e1))", "Copy Selected Subsequence (\(s1)–\(e1))"),
                    action: #selector(handleCopyPlain(_:)),
                    keyEquivalent: ""
                )
                copyRegionPlain.target = self
                menu.addItem(copyRegionPlain)

                let copyRegionFasta = NSMenuItem(
                    title: lang.t("复制选中区段为 FASTA (\(s1)–\(e1))", "Copy Selected Region as FASTA (\(s1)–\(e1))"),
                    action: #selector(handleCopyFASTA(_:)),
                    keyEquivalent: ""
                )
                copyRegionFasta.target = self
                menu.addItem(copyRegionFasta)
            } else {
                let fastaTitle = rowCount > 1
                    ? lang.t("复制选中的 \(rowCount) 条序列（FASTA）", "Copy \(rowCount) Selected Sequences (FASTA)")
                    : lang.t("复制序列（FASTA，含名称）", "Copy Sequence (FASTA)")
                let copyFasta = NSMenuItem(title: fastaTitle, action: #selector(handleCopyFASTA(_:)), keyEquivalent: "")
                copyFasta.target = self
                menu.addItem(copyFasta)

                let plainTitle = rowCount > 1
                    ? lang.t("仅复制纯序列（\(rowCount) 条，无缺口）", "Copy Plain Sequences (\(rowCount), Ungapped)")
                    : lang.t("仅复制纯序列（无缺口）", "Copy Plain Sequence (Ungapped)")
                let copyPlain = NSMenuItem(title: plainTitle, action: #selector(handleCopyPlainUngapped(_:)), keyEquivalent: "")
                copyPlain.target = self
                menu.addItem(copyPlain)
            }

            if let targetRow = contextMenuRow, let seqName = canvas.sequenceName(at: targetRow) {
                let copyName = NSMenuItem(
                    title: lang.t("复制序列名称「\(seqName)」", "Copy Name \"\(seqName)\""),
                    action: #selector(handleCopyName(_:)),
                    keyEquivalent: ""
                )
                copyName.target = self
                menu.addItem(copyName)
            }
            menu.addItem(.separator())
        }

        let pasteAppend = NSMenuItem(
            title: lang.t("粘贴并追加序列到当前工作区 (⌘V / Ctrl+V)", "Paste & Append Sequences (⌘V / Ctrl+V)"),
            action: #selector(handlePasteAppend(_:)),
            keyEquivalent: ""
        )
        pasteAppend.target = self
        menu.addItem(pasteAppend)

        let openPaste = NSMenuItem(
            title: lang.t("打开粘贴序列对话框...", "Open Paste Sequences Sheet..."),
            action: #selector(handleOpenPasteSheet(_:)),
            keyEquivalent: ""
        )
        openPaste.target = self
        menu.addItem(openPaste)

        if let targetRow = contextMenuRow, let seqName = canvas.sequenceName(at: targetRow) {
            menu.addItem(.separator())
            let openSingle = NSMenuItem(
                title: lang.t("在单序列视图中打开「\(seqName)」", "Open \"\(seqName)\" in Sequence Viewer"),
                action: #selector(handleOpenSingle(_:)),
                keyEquivalent: ""
            )
            openSingle.target = self
            menu.addItem(openSingle)

            let setRef = NSMenuItem(
                title: lang.t("设为参考序列（差异高亮基准）", "Set as Reference Row"),
                action: #selector(handleSetRef(_:)),
                keyEquivalent: ""
            )
            setRef.target = self
            menu.addItem(setRef)
        }

        if canvas.interaction.onRunInterPro != nil || canvas.interaction.onRunBlast != nil {
            menu.addItem(.separator())
            if canvas.interaction.onRunBlast != nil {
                let runBlast = NSMenuItem(
                    title: lang.t("运行 BLAST 搜索（本地 / NCBI）...", "Run BLAST Search (Local / NCBI)..."),
                    action: #selector(handleRunBlast(_:)),
                    keyEquivalent: ""
                )
                runBlast.target = self
                menu.addItem(runBlast)
            }
            if canvas.interaction.onRunInterPro != nil {
                let runIpr = NSMenuItem(
                    title: lang.t("Domain 分析 (EBI InterProScan)...", "Domain Analysis (EBI InterProScan)..."),
                    action: #selector(handleRunInterPro(_:)),
                    keyEquivalent: ""
                )
                runIpr.target = self
                menu.addItem(runIpr)
            }
        }

        return menu
    }

    @objc private func handleCopyFASTA(_ sender: Any?) {
        canvasView?.interaction.onCopyFASTA?(false)
    }

    @objc private func handleCopyPlain(_ sender: Any?) {
        canvasView?.interaction.onCopyPlain?(false)
    }

    @objc private func handleCopyPlainUngapped(_ sender: Any?) {
        canvasView?.interaction.onCopyPlain?(true)
    }

    @objc private func handleCopyName(_ sender: Any?) {
        guard let row = contextMenuRow else { return }
        canvasView?.interaction.onCopyName?(row)
    }

    @objc private func handlePasteAppend(_ sender: Any?) {
        canvasView?.interaction.onPasteAppend?()
    }

    @objc private func handleOpenPasteSheet(_ sender: Any?) {
        canvasView?.interaction.onOpenPasteSheet?()
    }

    @objc private func handleOpenSingle(_ sender: Any?) {
        guard let row = contextMenuRow else { return }
        canvasView?.interaction.onOpenSingleSequence?(row)
    }

    @objc private func handleRunInterPro(_ sender: Any?) {
        canvasView?.interaction.onRunInterPro?()
    }

    @objc private func handleRunBlast(_ sender: Any?) {
        canvasView?.interaction.onRunBlast?()
    }

    @objc private func handleSetRef(_ sender: Any?) {
        guard let row = contextMenuRow else { return }
        canvasView?.interaction.onSetReferenceRow?(row)
    }
}

/// 视口锁定双层容器：底层严格视口尺寸画布 + 顶层透明原生 NSScrollView（完美保留惯性滚动、原生滚动条与 Liquid Glass safeAreaInset 折射）
final class AlignmentViewportContainerView: NSView {
    let canvasView = AlignmentViewportCanvasView(frame: .zero)
    let scrollView = NSScrollView(frame: .zero)
    private let sizerView = AlignmentScrollSizerView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupHierarchy()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupHierarchy()
    }

    private func setupHierarchy() {
        // 显式开启裁剪，杜绝 macOS 14+ 默认 clipsToBounds=false 导致任何绘制溢出到顶部工具栏区域
        clipsToBounds = true
        canvasView.clipsToBounds = true
        canvasView.autoresizingMask = [.width, .height]
        canvasView.scrollView = scrollView
        addSubview(canvasView)

        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true
        scrollView.autoresizingMask = [.width, .height]
        sizerView.canvasView = canvasView
        scrollView.documentView = sizerView
        addSubview(scrollView)
    }

    override func layout() {
        super.layout()
        canvasView.frame = bounds
        scrollView.frame = bounds
        canvasView.syncSizerSizeIfNeeded(sizerView: sizerView)
    }

    func configure(
        alignment: AlignmentResult,
        config: AlignmentViewConfig,
        highlight: AlignmentCanvasHighlight = AlignmentCanvasHighlight(),
        interaction: AlignmentCanvasInteraction = AlignmentCanvasInteraction()
    ) {
        canvasView.configure(
            alignment: alignment,
            config: config,
            highlight: highlight,
            interaction: interaction,
            sizerView: sizerView
        )
    }

    func handleScrollDidChange() {
        canvasView.needsDisplay = true
    }

    func handleViewportResize() {
        canvasView.handleViewportResize(sizerView: sizerView)
    }
}

/// 严格视口尺寸的 CoreGraphics + CoreText 批处理渲染视图
final class AlignmentViewportCanvasView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    weak var scrollView: NSScrollView?

    private var alignment: AlignmentResult?
    private var config = AlignmentViewConfig()
    private var highlight = AlignmentCanvasHighlight()
    var interaction = AlignmentCanvasInteraction()
    private var lastHandledScrollRequestID: Int = 0

    var selectedRows: Set<Int> { interaction.selectedRows }
    var selectedColRange: ClosedRange<Int>? { interaction.selectedColRange }
    var activeSearchRow: Int? { highlight.activeRow }

    func sequenceName(at row: Int) -> String? {
        guard let aln = alignment, row >= 0, row < aln.sequences.count else { return nil }
        return aln.sequences[row].name
    }

    func updateSelection(rows: Set<Int>, colRange: ClosedRange<Int>?) {
        interaction.selectedRows = rows
        interaction.selectedColRange = colRange
        interaction.onSelectionChange?(rows, colRange)
        needsDisplay = true
    }

    // 罕见非连续 UTF-8 序列按需缓存（标准 FASTA/GenBank 均为连续 UTF-8，通常为空）
    private var fallbackSeqBytes: [Int: [UInt8]] = [:]
    private var fallbackConsensusBytes: [UInt8]?
    private var fallbackIupacBytes: [UInt8]?

    // 仅在开启 showEndCoordinates 时为当前可见行懒建 512 列检查点
    private var endCoordCheckpoints: [Int: [Int]] = [:]
    private let checkpointStride = 512

    // 仅在开启 SeqLogo 时按可见列懒算并缓存（上限 2048 列）
    private var logoCache: [Int: ColumnLogoProfile] = [:]
    private let maxLogoCacheEntries = 2_048

    // 几何与虚拟滚动缩放（超大文件 > 4M pt 时自动启用线性滚动映射）
    private let maxNativeScrollExtent: CGFloat = 4_000_000.0
    private var logicalContentSize: CGSize = CGSize(width: 600, height: 400)
    private var nativeSizerSize: CGSize = CGSize(width: 600, height: 400)
    private var verticalScrollScale: CGFloat = 1.0
    private var horizontalScrollScale: CGFloat = 1.0

    private var cellWidth: CGFloat = 14.0
    private var rowHeight: CGFloat = 20.0
    private var effectiveLineLength: Int = 80
    private var blockHeight: CGFloat = 140.0
    private let topPadding: CGFloat = 14.0
    private let leftPadding: CGFloat = 10.0
    private let blockSpacing: CGFloat = 24.0
    private let conservationBarHeight: CGFloat = 16.0
    private let blockGapWidth: CGFloat = 6.0

    // MARK: - 字形与字体缓存（仅字号/格宽变化时重建）

    private struct GlyphMetricsCache {
        let fontSize: CGFloat
        let cellWidth: CGFloat
        let rowHeight: CGFloat
        let monoFont: NSFont
        let ctMonoFont: CTFont
        let glyphs: [CGGlyph]
        let xOffsets: [CGFloat]
        let baselineOffsetY: CGFloat

        let labelFont: NSFont
        let ctLabelFont: CTFont
        let labelBaselineOffsetY: CGFloat
        let rulerFont: NSFont
        let smallFont: NSFont
        let consLabelFont: NSFont
    }

    private var glyphCache: GlyphMetricsCache?

    // MARK: - 128 项 ASCII 色彩查找表（零每帧 NSColor 分配）

    private struct ColorTableKey: Equatable {
        let scheme: AlignmentColorScheme
        let seqType: SequenceType
        let isDark: Bool
        let showCellBorders: Bool
    }

    private struct ColorLookupTable {
        let key: ColorTableKey
        let bgBucketColors: [CGColor]
        let fgBucketColors: [CGColor]
        /// 常规残基 ASCII -> bg 桶索引（-1 表示透明不填色）
        let normalBgBucket: [Int]
        /// 常规残基 ASCII -> fg 桶索引
        let normalFgBucket: [Int]
        /// 错配残基 ASCII -> bg 桶索引（diffConsensus / diffReference 用）
        let mismatchBgBucket: [Int]
        /// 错配残基 ASCII -> fg 桶索引
        let mismatchFgBucket: [Int]
        /// 点号/匹配残基背景与前景桶
        let matchNeutralBgBucket: Int
        let matchSecondaryFgBucket: Int
        /// 变异/多态共识格白底与黑字桶
        let variableConsensusBgBucket: Int
        let labelFgBucket: Int

        let backgroundCGColor: CGColor
        let cellBorderCGColor: CGColor
        let consensusBorderCGColor: CGColor
        let nameBgCGColor: CGColor
        let nameBorderCGColor: CGColor
        let rulerNSColor: NSColor
        let labelNSColor: NSColor
        let accentNSColor: NSColor
        let tertiaryNSColor: NSColor
        let conservedBarCGColor: CGColor
        let variableBarCGColor: CGColor
    }

    private var colorTable: ColorLookupTable?

    // 帧间复用批处理缓冲（零每帧堆分配）
    private var bgRectBuckets: [[CGRect]] = []
    private var glyphBuckets: [[CGGlyph]] = []
    private var posBuckets: [[CGPoint]] = []

    // 序列名中间省略 CTLine 有界缓存
    private struct NameLineKey: Hashable {
        let row: Int
        let highlighted: Bool
    }
    private var nameLineCache: [NameLineKey: CTLine] = [:]
    private var nameCacheAppearanceDark: Bool?
    private var nameCacheWidth: CGFloat = 0
    private var nameCacheFontSize: CGFloat = 0
    private var ellipsisLineLight: CTLine?
    private var ellipsisLineDark: CTLine?
    private let maxNameLineCacheEntries = 512

    // MARK: - 配置与布局

    func configure(
        alignment: AlignmentResult,
        config: AlignmentViewConfig,
        highlight: AlignmentCanvasHighlight = AlignmentCanvasHighlight(),
        interaction: AlignmentCanvasInteraction = AlignmentCanvasInteraction(),
        sizerView: NSView?
    ) {
        let dataChanged = (
            self.alignment?.id != alignment.id ||
            self.alignment?.revision != alignment.revision
        )
        let configChanged = (self.config != config)
        let highlightChanged = (self.highlight != highlight)
        let selectionChanged = (
            self.interaction.selectedRows != interaction.selectedRows ||
            self.interaction.selectedColRange != interaction.selectedColRange
        )
        let shouldScroll = (highlight.scrollRequestID != lastHandledScrollRequestID && highlight.activeRow != nil)

        self.interaction = interaction
        guard dataChanged || configChanged || highlightChanged || selectionChanged || shouldScroll else { return }

        self.alignment = alignment
        self.config = config
        self.highlight = highlight

        if dataChanged {
            fallbackSeqBytes.removeAll(keepingCapacity: false)
            fallbackConsensusBytes = nil
            fallbackIupacBytes = nil
            endCoordCheckpoints.removeAll(keepingCapacity: false)
            logoCache.removeAll(keepingCapacity: false)
            nameLineCache.removeAll(keepingCapacity: false)
        }

        if dataChanged || configChanged {
            recalculateLayout(sizerView: sizerView)
        }
        if shouldScroll, let targetRow = highlight.activeRow {
            lastHandledScrollRequestID = highlight.scrollRequestID
            scrollToMatch(row: targetRow, colRange: highlight.activeColRange)
        }
        needsDisplay = true
    }

    /// 将指定命中行（及可选列区间）精准滚动到视口中央偏上位置（同时兼容 Continuous 与 Wrapped 模式及虚拟缩放）
    func scrollToMatch(row: Int, colRange: Range<Int>?) {
        guard let scrollView = scrollView,
              let alignment = alignment,
              row >= 0, row < alignment.sequences.count else { return }

        let viewportSize = scrollView.contentSize
        let topInset = scrollView.contentInsets.top
        let leftInset = scrollView.contentInsets.left
        let usableH = max(80.0, viewportSize.height - topInset)

        let targetDocY: CGFloat
        let targetDocX: CGFloat

        if config.layoutMode == .continuous {
            let seqStartDocY = topPadding + (config.showRuler ? rowHeight + 4.0 : 0.0)
            let rowDocY = seqStartDocY + CGFloat(row) * rowHeight
            targetDocY = rowDocY - topInset - usableH * 0.35

            if let range = colRange {
                let colDocX = columnX(colInBlock: range.lowerBound, originX: seqOriginX())
                targetDocX = max(0, colDocX - seqOriginX() - viewportSize.width * 0.25)
            } else {
                targetDocX = 0
            }
        } else {
            let lineLen = max(20, effectiveLineLength)
            let blockIdx = colRange.map { max(0, $0.lowerBound / lineLen) } ?? 0
            let rowDocY = topPadding + CGFloat(blockIdx) * blockHeight
                + (config.showRuler ? rowHeight : 0.0)
                + CGFloat(row) * rowHeight
            targetDocY = rowDocY - topInset - usableH * 0.35
            targetDocX = 0
        }

        let minY = -topInset
        let maxNativeY = max(minY, nativeSizerSize.height - viewportSize.height)
        let nativeY: CGFloat
        if targetDocY <= 0 {
            nativeY = max(minY, targetDocY)
        } else {
            nativeY = min(maxNativeY, targetDocY / max(1.0, verticalScrollScale))
        }

        let minX = -leftInset
        let maxNativeX = max(minX, nativeSizerSize.width - viewportSize.width)
        let nativeX: CGFloat
        if targetDocX <= 0 {
            nativeX = max(minX, targetDocX)
        } else {
            nativeX = min(maxNativeX, targetDocX / max(1.0, horizontalScrollScale))
        }

        scrollView.contentView.scroll(to: NSPoint(x: nativeX, y: nativeY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func handleViewportResize(sizerView: NSView?) {
        guard let alignment = alignment, alignment.alignmentLength > 0 else {
            syncSizerSizeIfNeeded(sizerView: sizerView)
            needsDisplay = true
            return
        }
        if config.layoutMode == .wrapped && config.autoFitWidth {
            let newLen = computeEffectiveLineLength()
            if newLen != effectiveLineLength {
                recalculateLayout(sizerView: sizerView)
                needsDisplay = true
                return
            }
        }
        recalculateLayout(sizerView: sizerView)
        needsDisplay = true
    }

    func syncSizerSizeIfNeeded(sizerView: NSView?) {
        guard let sizerView = sizerView else { return }
        if abs(sizerView.frame.size.width - nativeSizerSize.width) > 0.5 ||
            abs(sizerView.frame.size.height - nativeSizerSize.height) > 0.5 {
            sizerView.setFrameSize(nativeSizerSize)
        }
    }

    private func computeEffectiveLineLength() -> Int {
        guard config.layoutMode == .wrapped else {
            return max(1, alignment?.alignmentLength ?? 80)
        }
        if !config.autoFitWidth {
            return max(20, min(300, config.lineLength))
        }
        let availW = max(200.0, scrollView?.contentSize.width ?? bounds.width)
        let endCoordSpace: CGFloat = config.showEndCoordinates ? 62.0 : 18.0
        let gridAvail = max(200.0, availW - leftPadding - config.nameColumnWidth - 14.0 - endCoordSpace)
        let avgCell = cellWidth + (config.blockingSize > 0 ? blockGapWidth / CGFloat(config.blockingSize) : 0.0)
        let rawCols = Int(floor(gridAvail / max(6.0, avgCell)))
        return max(20, min(240, (rawCols / 5) * 5))
    }

    private func recalculateLayout(sizerView: NSView?) {
        let font = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .semibold)
        let glyphW = ceil(("W" as NSString).size(withAttributes: [.font: font]).width)
        cellWidth = config.showCellBorders ? (glyphW + 5.0) : (glyphW + 2.0)
        rowHeight = ceil(config.fontSize * 1.56)

        let minW = max(1.0, scrollView?.contentSize.width ?? max(760.0, bounds.width))
        let minH = max(1.0, scrollView?.contentSize.height ?? max(450.0, bounds.height))

        guard let alignment = alignment, alignment.alignmentLength > 0 else {
            logicalContentSize = CGSize(width: minW, height: minH)
            nativeSizerSize = logicalContentSize
            verticalScrollScale = 1.0
            horizontalScrollScale = 1.0
            syncSizerSizeIfNeeded(sizerView: sizerView)
            return
        }

        let nSeq = alignment.sequences.count
        let totalCols = alignment.alignmentLength
        let showMultiTracks = nSeq >= 2

        let contentW: CGFloat
        let contentH: CGFloat

        if config.layoutMode == .wrapped {
            effectiveLineLength = computeEffectiveLineLength()
            let totalBlocks = max(1, Int(ceil(Double(totalCols) / Double(effectiveLineLength))))

            var h: CGFloat = 0
            if config.showRuler { h += rowHeight }
            h += CGFloat(nSeq) * rowHeight
            if showMultiTracks && config.consensusStyle.showsSeqLogo { h += config.seqLogoHeight + 8 }
            if showMultiTracks && config.consensusStyle.showsClassicRow { h += rowHeight + 6 }
            if showMultiTracks && config.showConservationBar { h += conservationBarHeight + 6 }
            h += blockSpacing
            blockHeight = h

            let groupGaps = config.blockingSize > 0 ? max(0, (effectiveLineLength - 1) / config.blockingSize) : 0
            let seqAreaWidth = CGFloat(effectiveLineLength) * cellWidth + CGFloat(groupGaps) * blockGapWidth
            let endCoordWidth: CGFloat = config.showEndCoordinates ? 62.0 : 18.0
            contentW = max(minW, leftPadding + config.nameColumnWidth + 14.0 + seqAreaWidth + endCoordWidth)
            contentH = max(minH, topPadding + CGFloat(totalBlocks) * blockHeight + 24.0)
        } else {
            effectiveLineLength = totalCols
            let groupGaps = config.blockingSize > 0 ? max(0, (totalCols - 1) / config.blockingSize) : 0
            let seqAreaWidth = CGFloat(totalCols) * cellWidth + CGFloat(groupGaps) * blockGapWidth
            contentW = max(minW, leftPadding + config.nameColumnWidth + 14.0 + seqAreaWidth + 40.0)

            var h = topPadding
            if config.showRuler { h += rowHeight + 4 }
            h += CGFloat(nSeq) * rowHeight
            if showMultiTracks && config.consensusStyle.showsSeqLogo { h += config.seqLogoHeight + 10 }
            if showMultiTracks && config.consensusStyle.showsClassicRow { h += rowHeight + 8 }
            if showMultiTracks && config.showConservationBar { h += conservationBarHeight + 10 }
            h += 30.0
            contentH = max(minH, h)
        }

        logicalContentSize = CGSize(width: contentW, height: contentH)
        let nativeW = min(contentW, maxNativeScrollExtent)
        let nativeH = min(contentH, maxNativeScrollExtent)
        nativeSizerSize = CGSize(width: nativeW, height: nativeH)

        let maxLogicalY = max(1.0, contentH - minH)
        let maxNativeY = max(1.0, nativeH - minH)
        verticalScrollScale = (contentH > maxNativeScrollExtent) ? (maxLogicalY / maxNativeY) : 1.0

        let maxLogicalX = max(1.0, contentW - minW)
        let maxNativeX = max(1.0, nativeW - minW)
        horizontalScrollScale = (contentW > maxNativeScrollExtent) ? (maxLogicalX / maxNativeX) : 1.0

        syncSizerSizeIfNeeded(sizerView: sizerView)
    }

    // MARK: - 绘制入口

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rawOrigin = scrollView?.contentView.bounds.origin ?? .zero
        let topInset = scrollView?.contentInsets.top ?? 0
        let mappedOrigin = CGPoint(
            x: rawOrigin.x <= 0 ? rawOrigin.x : rawOrigin.x * horizontalScrollScale,
            y: rawOrigin.y <= 0 ? rawOrigin.y : rawOrigin.y * verticalScrollScale
        )
        renderViewport(
            in: ctx,
            viewportSize: bounds.size,
            scrollOrigin: mappedOrigin,
            contentTopInset: topInset,
            isDark: isDark
        )
    }

    /// 供 AppKit 绘制与性能基准复用的视口渲染核心
    func renderViewport(
        in ctx: CGContext,
        viewportSize: CGSize,
        scrollOrigin: CGPoint,
        contentTopInset: CGFloat,
        isDark: Bool
    ) {
        let viewportRect = CGRect(origin: .zero, size: viewportSize)
        guard let alignment = alignment, alignment.alignmentLength > 0 else {
            NSColor.textBackgroundColor.setFill()
            ctx.fill(viewportRect)
            return
        }

        let gCache = ensureGlyphCache()
        let cTable = ensureColorTable(seqType: alignment.sequenceType, isDark: isDark)

        ctx.setFillColor(cTable.backgroundCGColor)
        ctx.fill(viewportRect)

        prepareBuckets(bgCount: cTable.bgBucketColors.count, fgCount: cTable.fgBucketColors.count)

        if config.layoutMode == .wrapped {
            drawWrapped(
                in: ctx,
                viewportSize: viewportSize,
                scrollOrigin: scrollOrigin,
                alignment: alignment,
                gCache: gCache,
                cTable: cTable,
                isDark: isDark
            )
        } else {
            drawContinuous(
                in: ctx,
                viewportSize: viewportSize,
                scrollOrigin: scrollOrigin,
                contentTopInset: contentTopInset,
                alignment: alignment,
                gCache: gCache,
                cTable: cTable,
                isDark: isDark
            )
        }
    }

    // MARK: - 换行分块模式（块 + 行 + 列严格 2D 裁剪 + 批绘）

    private func drawWrapped(
        in ctx: CGContext,
        viewportSize: CGSize,
        scrollOrigin: CGPoint,
        alignment: AlignmentResult,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable,
        isDark: Bool
    ) {
        let lineLen = max(20, effectiveLineLength)
        let totalCols = alignment.alignmentLength
        let nSeq = alignment.sequences.count
        let totalBlocks = Int(ceil(Double(totalCols) / Double(lineLen)))

        let visMinY = scrollOrigin.y
        let visMaxY = scrollOrigin.y + viewportSize.height
        let visMinX = scrollOrigin.x
        let visMaxX = scrollOrigin.x + viewportSize.width

        let firstBlock = max(0, Int(floor((visMinY - topPadding) / blockHeight)))
        let lastBlock = min(totalBlocks - 1, Int(ceil((visMaxY - topPadding) / blockHeight)))
        guard firstBlock <= lastBlock else { return }

        let originX = seqOriginX()
        let refRow = min(max(0, config.referenceRowIndex), max(0, nSeq - 1))
        let borderPath = config.showCellBorders ? CGMutablePath() : nil
        let consensusBorderPath = config.consensusStyle.showsClassicRow ? CGMutablePath() : nil

        // 先收集所有可见残基与共识格到批处理桶（并绘制非批处理元素：标尺、名称、SeqLogo、保守条、行尾坐标）
        for b in firstBlock...lastBlock {
            let startCol = b * lineLen
            let endCol = min(totalCols, startCol + lineLen)
            let countInBlock = endCol - startCol
            guard countInBlock > 0 else { continue }

            // 水平列裁剪
            let (firstLocalCol, lastLocalCol) = visibleColumnRange(
                count: countInBlock,
                originX: originX,
                visMinX: visMinX,
                visMaxX: visMaxX
            )

            var docY = topPadding + CGFloat(b) * blockHeight

            // 1. 红色斜体 10 bp 刻度尺
            if config.showRuler {
                let viewY = docY - scrollOrigin.y
                if viewY + rowHeight >= 0 && viewY <= viewportSize.height && firstLocalCol <= lastLocalCol {
                    drawRuler(
                        startCol: startCol + firstLocalCol,
                        localOffsetStart: firstLocalCol,
                        count: lastLocalCol - firstLocalCol + 1,
                        originX: originX - scrollOrigin.x,
                        y: viewY,
                        font: gCache.rulerFont,
                        color: cTable.rulerNSColor
                    )
                }
                docY += rowHeight
            }

            // 2. 序列行（严格行级垂直裁剪：无论多少条序列，每帧只处理屏幕内可见的几十行！）
            let seqBlockStartY = docY
            let firstRow = max(0, Int(floor((visMinY - seqBlockStartY) / rowHeight)))
            let lastRow = min(nSeq - 1, Int(ceil((visMaxY - seqBlockStartY) / rowHeight)))

            if firstRow <= lastRow {
                let nameViewX = leftPadding - scrollOrigin.x
                let drawNames = (nameViewX + config.nameColumnWidth >= 0 && nameViewX <= viewportSize.width)

                for row in firstRow...lastRow {
                    let rowViewY = (seqBlockStartY + CGFloat(row) * rowHeight) - scrollOrigin.y
                    if drawNames {
                        let isRefHighlight = ((config.colorScheme == .diffReference || config.useDotsForMatches) && row == refRow)
                        drawSequenceNameCell(
                            ctx: ctx,
                            row: row,
                            name: alignment.sequences[row].name,
                            x: nameViewX,
                            y: rowViewY,
                            width: config.nameColumnWidth,
                            gCache: gCache,
                            cTable: cTable,
                            isHighlighted: isRefHighlight,
                            isDark: isDark
                        )
                    }

                    if firstLocalCol <= lastLocalCol {
                        collectResidueRow(
                            row: row,
                            startGlobalCol: startCol + firstLocalCol,
                            startLocalCol: firstLocalCol,
                            endLocalCol: lastLocalCol,
                            originViewX: originX - scrollOrigin.x,
                            viewY: rowViewY,
                            refRow: refRow,
                            alignment: alignment,
                            gCache: gCache,
                            cTable: cTable
                        )
                    }

                    if config.showEndCoordinates {
                        let endX = columnX(colInBlock: countInBlock - 1, originX: originX - scrollOrigin.x) + cellWidth + 8
                        if endX < viewportSize.width && endX + 60 > 0 {
                            let endPos = ungappedPosition(row: row, upToColumn: endCol - 1, alignment: alignment)
                            ("\(endPos)" as NSString).draw(
                                at: NSPoint(x: endX, y: rowViewY + 2),
                                withAttributes: [.font: gCache.smallFont, .foregroundColor: cTable.tertiaryNSColor]
                            )
                        }
                    }
                }

                if let bPath = borderPath, firstLocalCol <= lastLocalCol {
                    appendGridBorders(
                        to: bPath,
                        firstLocalCol: firstLocalCol,
                        lastLocalCol: lastLocalCol,
                        originViewX: originX - scrollOrigin.x,
                        topViewY: (seqBlockStartY + CGFloat(firstRow) * rowHeight) - scrollOrigin.y,
                        rowCount: lastRow - firstRow + 1
                    )
                }
            }
            docY += CGFloat(nSeq) * rowHeight

            // 3. Sequence Logo 堆叠共识轨道（仅多序列且视口可见时按列懒算）
            if nSeq >= 2 && config.consensusStyle.showsSeqLogo {
                docY += 6
                let viewY = docY - scrollOrigin.y
                if viewY + config.seqLogoHeight >= 0 && viewY <= viewportSize.height {
                    let maxBits = alignment.sequenceType.isNucleic ? log2(4.0) : log2(20.0)
                    let axisRect = NSRect(x: leftPadding - scrollOrigin.x, y: viewY, width: config.nameColumnWidth, height: config.seqLogoHeight)
                    if axisRect.maxX >= 0 && axisRect.minX <= viewportSize.width {
                        SeqLogoRenderer.drawLogoAxis(
                            in: ctx,
                            labelRect: axisRect,
                            maxBits: maxBits,
                            useBits: config.consensusStyle.usesBitsScale,
                            isDark: isDark
                        )
                    }
                    if firstLocalCol <= lastLocalCol {
                        for localCol in firstLocalCol...lastLocalCol {
                            let globalCol = startCol + localCol
                            let profile = cachedLogoProfile(at: globalCol, alignment: alignment)
                            let x = columnX(colInBlock: localCol, originX: originX - scrollOrigin.x)
                            let logoRect = NSRect(x: x, y: viewY, width: cellWidth, height: config.seqLogoHeight)
                            SeqLogoRenderer.drawColumnLogo(
                                in: ctx,
                                profile: profile,
                                rect: logoRect,
                                useBits: config.consensusStyle.usesBitsScale,
                                seqType: alignment.sequenceType,
                                colorScheme: config.colorScheme,
                                isDark: isDark
                            )
                        }
                    }
                }
                docY += config.seqLogoHeight + 2
            }

            // 4. MacVector 风格 IUPAC Consensus 行（仅多序列显示）
            if nSeq >= 2 && config.consensusStyle.showsClassicRow {
                docY += 5
                let viewY = docY - scrollOrigin.y
                if viewY + rowHeight >= 0 && viewY <= viewportSize.height {
                    drawConsensusLabel(
                        x: leftPadding - scrollOrigin.x,
                        y: viewY,
                        width: config.nameColumnWidth,
                        font: gCache.consLabelFont,
                        color: cTable.labelNSColor
                    )
                    if firstLocalCol <= lastLocalCol {
                        collectConsensusRow(
                            startGlobalCol: startCol + firstLocalCol,
                            startLocalCol: firstLocalCol,
                            endLocalCol: lastLocalCol,
                            originViewX: originX - scrollOrigin.x,
                            viewY: viewY,
                            alignment: alignment,
                            gCache: gCache,
                            cTable: cTable
                        )
                        if let cbPath = consensusBorderPath {
                            appendGridBorders(
                                to: cbPath,
                                firstLocalCol: firstLocalCol,
                                lastLocalCol: lastLocalCol,
                                originViewX: originX - scrollOrigin.x,
                                topViewY: viewY,
                                rowCount: 1
                            )
                        }
                    }
                }
                docY += rowHeight
            }

            // 5. 可选保守度柱状图
            if nSeq >= 2 && config.showConservationBar {
                docY += 4
                let viewY = docY - scrollOrigin.y
                if viewY + conservationBarHeight >= 0 && viewY <= viewportSize.height && firstLocalCol <= lastLocalCol {
                    drawConservationBars(
                        in: ctx,
                        startGlobalCol: startCol + firstLocalCol,
                        startLocalCol: firstLocalCol,
                        endLocalCol: lastLocalCol,
                        originViewX: originX - scrollOrigin.x,
                        viewY: viewY,
                        alignment: alignment,
                        cTable: cTable
                    )
                }
            }
        }

        // 三阶段统一批绘（填充 -> 网格线 -> CoreText 字形）
        flushBatchedCells(
            in: ctx,
            borderPath: borderPath,
            consensusBorderPath: consensusBorderPath,
            gCache: gCache,
            cTable: cTable
        )

        // 叠加用户选中区间/行高亮（Wrapped 模式）
        if !selectedRows.isEmpty {
            for b in firstBlock...lastBlock {
                let startCol = b * lineLen
                let endCol = min(totalCols, startCol + lineLen)
                let countInBlock = endCol - startCol
                guard countInBlock > 0 else { continue }
                let seqBlockStartY = topPadding + CGFloat(b) * blockHeight + (config.showRuler ? rowHeight : 0)
                let firstRow = max(0, Int(floor((visMinY - seqBlockStartY) / rowHeight)))
                let lastRow = min(nSeq - 1, Int(ceil((visMaxY - seqBlockStartY) / rowHeight)))
                guard firstRow <= lastRow else { continue }
                for row in firstRow...lastRow where selectedRows.contains(row) {
                    let rowViewY = (seqBlockStartY + CGFloat(row) * rowHeight) - scrollOrigin.y
                    if let colRange = selectedColRange {
                        let s = max(startCol, colRange.lowerBound)
                        let e = min(endCol - 1, colRange.upperBound)
                        if s <= e {
                            let x1 = columnX(colInBlock: s - startCol, originX: originX - scrollOrigin.x)
                            let x2 = columnX(colInBlock: e - startCol, originX: originX - scrollOrigin.x) + cellWidth
                            drawUserSelectionBox(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: x2 - x1, height: rowHeight))
                        }
                    } else if highlight.activeRow != row {
                        let x1 = originX - scrollOrigin.x
                        let x2 = columnX(colInBlock: countInBlock - 1, originX: x1) + cellWidth
                        drawUserSelectionRowOutline(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: max(cellWidth, x2 - x1), height: rowHeight))
                    }
                }
            }
        }

        // 叠加当前激活检索行/基序高亮框（Wrapped 模式）
        if let activeRow = highlight.activeRow, activeRow >= 0, activeRow < nSeq {
            for b in firstBlock...lastBlock {
                let startCol = b * lineLen
                let endCol = min(totalCols, startCol + lineLen)
                let countInBlock = endCol - startCol
                guard countInBlock > 0 else { continue }
                let rowViewY = (topPadding + CGFloat(b) * blockHeight
                    + (config.showRuler ? rowHeight : 0)
                    + CGFloat(activeRow) * rowHeight) - scrollOrigin.y
                if rowViewY + rowHeight < 0 || rowViewY > viewportSize.height { continue }

                if let colRange = highlight.activeColRange {
                    let s = max(startCol, colRange.lowerBound)
                    let e = min(endCol, colRange.upperBound)
                    if s < e {
                        let x1 = columnX(colInBlock: s - startCol, originX: originX - scrollOrigin.x)
                        let x2 = columnX(colInBlock: e - 1 - startCol, originX: originX - scrollOrigin.x) + cellWidth
                        drawActiveMotifBox(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: x2 - x1, height: rowHeight))
                    }
                } else {
                    let x1 = originX - scrollOrigin.x
                    let x2 = columnX(colInBlock: countInBlock - 1, originX: x1) + cellWidth
                    drawActiveRowBand(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: max(cellWidth, x2 - x1), height: rowHeight))
                }
            }
        }
    }

    // MARK: - 横向连续滚动模式（冻结左侧序列名与顶部刻度，零抖动）

    private func drawContinuous(
        in ctx: CGContext,
        viewportSize: CGSize,
        scrollOrigin: CGPoint,
        contentTopInset: CGFloat,
        alignment: AlignmentResult,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable,
        isDark: Bool
    ) {
        let totalCols = alignment.alignmentLength
        let nSeq = alignment.sequences.count
        let originX = seqOriginX()
        let refRow = min(max(0, config.referenceRowIndex), max(0, nSeq - 1))

        let visMinX = scrollOrigin.x
        let visMaxX = scrollOrigin.x + viewportSize.width
        let visMinY = scrollOrigin.y
        let visMaxY = scrollOrigin.y + viewportSize.height

        let (firstCol, lastCol) = visibleColumnRange(
            count: totalCols,
            originX: originX,
            visMinX: visMinX,
            visMaxX: visMaxX
        )

        let seqStartDocY = topPadding + (config.showRuler ? rowHeight + 4 : 0)
        let firstRow = max(0, Int(floor((visMinY - seqStartDocY) / rowHeight)))
        let lastRow = min(nSeq - 1, Int(ceil((visMaxY - seqStartDocY) / rowHeight)))

        let borderPath = config.showCellBorders ? CGMutablePath() : nil
        let consensusBorderPath = config.consensusStyle.showsClassicRow ? CGMutablePath() : nil

        if firstRow <= lastRow && firstCol <= lastCol {
            for row in firstRow...lastRow {
                let viewY = (seqStartDocY + CGFloat(row) * rowHeight) - scrollOrigin.y
                collectResidueRow(
                    row: row,
                    startGlobalCol: firstCol,
                    startLocalCol: firstCol,
                    endLocalCol: lastCol,
                    originViewX: originX - scrollOrigin.x,
                    viewY: viewY,
                    refRow: refRow,
                    alignment: alignment,
                    gCache: gCache,
                    cTable: cTable
                )
            }
            if let bPath = borderPath {
                appendGridBorders(
                    to: bPath,
                    firstLocalCol: firstCol,
                    lastLocalCol: lastCol,
                    originViewX: originX - scrollOrigin.x,
                    topViewY: (seqStartDocY + CGFloat(firstRow) * rowHeight) - scrollOrigin.y,
                    rowCount: lastRow - firstRow + 1
                )
            }
        }

        // 底部共识轨道
        var footerDocY = seqStartDocY + CGFloat(nSeq) * rowHeight
        var logoTrackViewY: CGFloat?
        var classicConsensusViewY: CGFloat?

        if nSeq >= 2 && config.consensusStyle.showsSeqLogo {
            footerDocY += 6
            let viewY = footerDocY - scrollOrigin.y
            if viewY + config.seqLogoHeight >= 0 && viewY <= viewportSize.height {
                logoTrackViewY = viewY
                if firstCol <= lastCol {
                    for col in firstCol...lastCol {
                        let profile = cachedLogoProfile(at: col, alignment: alignment)
                        let x = columnX(colInBlock: col, originX: originX - scrollOrigin.x)
                        let logoRect = NSRect(x: x, y: viewY, width: cellWidth, height: config.seqLogoHeight)
                        SeqLogoRenderer.drawColumnLogo(
                            in: ctx,
                            profile: profile,
                            rect: logoRect,
                            useBits: config.consensusStyle.usesBitsScale,
                            seqType: alignment.sequenceType,
                            colorScheme: config.colorScheme,
                            isDark: isDark
                        )
                    }
                }
            }
            footerDocY += config.seqLogoHeight + 4
        }

        if nSeq >= 2 && config.consensusStyle.showsClassicRow {
            footerDocY += 6
            let viewY = footerDocY - scrollOrigin.y
            if viewY + rowHeight >= 0 && viewY <= viewportSize.height {
                classicConsensusViewY = viewY
                if firstCol <= lastCol {
                    collectConsensusRow(
                        startGlobalCol: firstCol,
                        startLocalCol: firstCol,
                        endLocalCol: lastCol,
                        originViewX: originX - scrollOrigin.x,
                        viewY: viewY,
                        alignment: alignment,
                        gCache: gCache,
                        cTable: cTable
                    )
                    if let cbPath = consensusBorderPath {
                        appendGridBorders(
                            to: cbPath,
                            firstLocalCol: firstCol,
                            lastLocalCol: lastCol,
                            originViewX: originX - scrollOrigin.x,
                            topViewY: viewY,
                            rowCount: 1
                        )
                    }
                }
            }
            footerDocY += rowHeight
        }

        if nSeq >= 2 && config.showConservationBar {
            footerDocY += 4
            let viewY = footerDocY - scrollOrigin.y
            if viewY + conservationBarHeight >= 0 && viewY <= viewportSize.height && firstCol <= lastCol {
                drawConservationBars(
                    in: ctx,
                    startGlobalCol: firstCol,
                    startLocalCol: firstCol,
                    endLocalCol: lastCol,
                    originViewX: originX - scrollOrigin.x,
                    viewY: viewY,
                    alignment: alignment,
                    cTable: cTable
                )
            }
        }

        // 先批量绘制主网格与共识格
        flushBatchedCells(
            in: ctx,
            borderPath: borderPath,
            consensusBorderPath: consensusBorderPath,
            gCache: gCache,
            cTable: cTable
        )

        // 叠加用户选中区间/行高亮（Continuous 模式，位于冻结左侧名列之下）
        if !selectedRows.isEmpty && firstRow <= lastRow {
            for row in firstRow...lastRow where selectedRows.contains(row) {
                let rowViewY = (seqStartDocY + CGFloat(row) * rowHeight) - scrollOrigin.y
                if let colRange = selectedColRange, firstCol <= lastCol {
                    let s = max(firstCol, colRange.lowerBound)
                    let e = min(lastCol, colRange.upperBound)
                    if s <= e {
                        let x1 = columnX(colInBlock: s, originX: originX - scrollOrigin.x)
                        let x2 = columnX(colInBlock: e, originX: originX - scrollOrigin.x) + cellWidth
                        drawUserSelectionBox(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: x2 - x1, height: rowHeight))
                    }
                } else if highlight.activeRow != row {
                    drawUserSelectionRowOutline(in: ctx, rect: CGRect(x: originX - 4.0, y: rowViewY, width: max(0, viewportSize.width - (originX - 4.0)), height: rowHeight))
                }
            }
        }

        // 叠加当前激活检索行/基序高亮框（Continuous 模式，位于冻结左侧名列之下）
        if let activeRow = highlight.activeRow, activeRow >= firstRow, activeRow <= lastRow {
            let rowViewY = (seqStartDocY + CGFloat(activeRow) * rowHeight) - scrollOrigin.y
            if let colRange = highlight.activeColRange, firstCol <= lastCol {
                let s = max(firstCol, colRange.lowerBound)
                let e = min(lastCol + 1, colRange.upperBound)
                if s < e {
                    let x1 = columnX(colInBlock: s, originX: originX - scrollOrigin.x)
                    let x2 = columnX(colInBlock: e - 1, originX: originX - scrollOrigin.x) + cellWidth
                    drawActiveMotifBox(in: ctx, rect: CGRect(x: x1, y: rowViewY, width: x2 - x1, height: rowHeight))
                }
            } else {
                drawActiveRowBand(in: ctx, rect: CGRect(x: originX - 4.0, y: rowViewY, width: max(0, viewportSize.width - (originX - 4.0)), height: rowHeight))
            }
        }

        // 顶部冻结标尺（紧贴 Liquid Glass 安全区下方）
        if config.showRuler && firstCol <= lastCol {
            let rulerViewY = max(topPadding - scrollOrigin.y, contentTopInset + 2.0)
            ctx.setFillColor(cTable.backgroundCGColor)
            ctx.fill(CGRect(x: 0, y: rulerViewY - 2, width: viewportSize.width, height: rowHeight + 4))
            drawRuler(
                startCol: firstCol,
                localOffsetStart: firstCol,
                count: lastCol - firstCol + 1,
                originX: originX - scrollOrigin.x,
                y: rulerViewY,
                font: gCache.rulerFont,
                color: cTable.rulerNSColor
            )
        }

        // 左侧冻结序列名列（直接按视口坐标绘制，零滚动撕裂）
        let gutterWidth = originX - 4.0
        ctx.setFillColor(cTable.backgroundCGColor)
        ctx.fill(CGRect(x: 0, y: 0, width: gutterWidth, height: viewportSize.height))

        if firstRow <= lastRow {
            for row in firstRow...lastRow {
                let viewY = (seqStartDocY + CGFloat(row) * rowHeight) - scrollOrigin.y
                let isRefHighlight = ((config.colorScheme == .diffReference || config.useDotsForMatches) && row == refRow)
                drawSequenceNameCell(
                    ctx: ctx,
                    row: row,
                    name: alignment.sequences[row].name,
                    x: leftPadding,
                    y: viewY,
                    width: config.nameColumnWidth,
                    gCache: gCache,
                    cTable: cTable,
                    isHighlighted: isRefHighlight,
                    isDark: isDark
                )
            }
        }

        if let lY = logoTrackViewY {
            let maxBits = alignment.sequenceType.isNucleic ? log2(4.0) : log2(20.0)
            let axisRect = NSRect(x: leftPadding, y: lY, width: config.nameColumnWidth, height: config.seqLogoHeight)
            SeqLogoRenderer.drawLogoAxis(
                in: ctx,
                labelRect: axisRect,
                maxBits: maxBits,
                useBits: config.consensusStyle.usesBitsScale,
                isDark: isDark
            )
        }

        if let cY = classicConsensusViewY {
            drawConsensusLabel(
                x: leftPadding,
                y: cY,
                width: config.nameColumnWidth,
                font: gCache.consLabelFont,
                color: cTable.labelNSColor
            )
        }

        // 左上角标尺交汇区底色遮罩：避免滚动时最顶行序列名与顶部红色标尺行视觉重叠
        if config.showRuler {
            let rulerViewY = max(topPadding - scrollOrigin.y, contentTopInset + 2.0)
            ctx.setFillColor(cTable.backgroundCGColor)
            ctx.fill(CGRect(x: 0, y: 0, width: gutterWidth, height: rulerViewY + rowHeight + 2.0))
        }
    }

    // MARK: - 批处理收集与提交

    private func collectResidueRow(
        row: Int,
        startGlobalCol: Int,
        startLocalCol: Int,
        endLocalCol: Int,
        originViewX: CGFloat,
        viewY: CGFloat,
        refRow: Int,
        alignment: AlignmentResult,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable
    ) {
        let count = endLocalCol - startLocalCol + 1
        guard count > 0 else { return }

        let scheme = config.colorScheme
        let useDots = config.useDotsForMatches
        let needRef = (scheme == .macVectorClassic && useDots && row != refRow) || (scheme == .diffReference && row != refRow)
        let needCons = (scheme == .diffConsensus) || (scheme == .macVectorClassic && useDots && refRow >= alignment.sequences.count)
        let dash: UInt8 = 45
        let dot: UInt8 = 46

        func processSpan(
            _ rowBuf: UnsafeBufferPointer<UInt8>,
            _ refBuf: UnsafeBufferPointer<UInt8>?,
            _ consBuf: UnsafeBufferPointer<UInt8>?
        ) {
            let rowLen = rowBuf.count
            let refLen = refBuf?.count ?? 0
            let consLen = consBuf?.count ?? 0
            let glyphs = gCache.glyphs
            let xOffsets = gCache.xOffsets
            let baselineY = viewY + gCache.baselineOffsetY

            for offset in 0..<count {
                let localCol = startLocalCol + offset
                let globalCol = startGlobalCol + offset
                let ch: UInt8 = globalCol < rowLen ? rowBuf[globalCol] : dash
                let clampedIdx = Int(ch < 128 ? ch : 63)

                var displayByte = ch
                let bgBucket: Int
                let fgBucket: Int

                switch scheme {
                case .macVectorClassic:
                    if useDots && row != refRow && ch != dash {
                        let refCh: UInt8
                        if let rb = refBuf {
                            refCh = globalCol < refLen ? rb[globalCol] : dash
                        } else if let cb = consBuf {
                            refCh = globalCol < consLen ? cb[globalCol] : dash
                        } else {
                            refCh = dash
                        }
                        if ch == refCh {
                            displayByte = dot
                            bgBucket = cTable.matchNeutralBgBucket
                            fgBucket = cTable.matchSecondaryFgBucket
                        } else {
                            bgBucket = cTable.normalBgBucket[clampedIdx]
                            fgBucket = cTable.normalFgBucket[clampedIdx]
                        }
                    } else {
                        bgBucket = cTable.normalBgBucket[clampedIdx]
                        fgBucket = cTable.normalFgBucket[clampedIdx]
                    }

                case .monochrome, .bioChemistry:
                    bgBucket = cTable.normalBgBucket[clampedIdx]
                    fgBucket = cTable.normalFgBucket[clampedIdx]

                case .diffConsensus:
                    let consCh: UInt8 = (consBuf != nil && globalCol < consLen) ? consBuf![globalCol] : dash
                    if ch == consCh && ch != dash {
                        if useDots { displayByte = dot }
                        bgBucket = config.showCellBorders ? cTable.matchNeutralBgBucket : -1
                        fgBucket = cTable.matchSecondaryFgBucket
                    } else {
                        bgBucket = cTable.mismatchBgBucket[clampedIdx]
                        fgBucket = cTable.mismatchFgBucket[clampedIdx]
                    }

                case .diffReference:
                    if row == refRow {
                        bgBucket = cTable.normalBgBucket[clampedIdx]
                        fgBucket = cTable.normalFgBucket[clampedIdx]
                    } else {
                        let refCh: UInt8 = (refBuf != nil && globalCol < refLen) ? refBuf![globalCol] : dash
                        if ch == refCh && ch != dash {
                            if useDots { displayByte = dot }
                            bgBucket = config.showCellBorders ? cTable.matchNeutralBgBucket : -1
                            fgBucket = cTable.matchSecondaryFgBucket
                        } else {
                            bgBucket = cTable.mismatchBgBucket[clampedIdx]
                            fgBucket = cTable.mismatchFgBucket[clampedIdx]
                        }
                    }
                }

                let cellX = columnX(colInBlock: localCol, originX: originViewX)
                if bgBucket >= 0 {
                    bgRectBuckets[bgBucket].append(CGRect(x: cellX, y: viewY, width: cellWidth, height: rowHeight))
                }

                let dIdx = Int(displayByte < 128 ? displayByte : 63)
                let glyph = glyphs[dIdx]
                if glyph != 0 {
                    glyphBuckets[fgBucket].append(glyph)
                    // 关键：textMatrix=(1,-1) 会对 CTFontDrawGlyphs 的 positions.y 取反，此处传 -baselineY 才能精确落入 +baselineY 方格正中
                    posBuckets[fgBucket].append(CGPoint(x: cellX + xOffsets[dIdx], y: -baselineY))
                }
            }
        }

        withRowUTF8(row: row, alignment: alignment) { rowBuf in
            if needRef && refRow < alignment.sequences.count {
                withRowUTF8(row: refRow, alignment: alignment) { refBuf in
                    if needCons {
                        withConsensusUTF8(alignment: alignment, iupac: false) { consBuf in
                            processSpan(rowBuf, refBuf, consBuf)
                        }
                    } else {
                        processSpan(rowBuf, refBuf, nil)
                    }
                }
            } else if needCons {
                withConsensusUTF8(alignment: alignment, iupac: false) { consBuf in
                    processSpan(rowBuf, nil, consBuf)
                }
            } else {
                processSpan(rowBuf, nil, nil)
            }
        }
    }

    private func collectConsensusRow(
        startGlobalCol: Int,
        startLocalCol: Int,
        endLocalCol: Int,
        originViewX: CGFloat,
        viewY: CGFloat,
        alignment: AlignmentResult,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable
    ) {
        let count = endLocalCol - startLocalCol + 1
        guard count > 0 else { return }

        let useIUPAC = config.showIUPACConsensus
        let conservedFlags = alignment.isColumnConserved
        let isMono = (config.colorScheme == .monochrome)
        let glyphs = gCache.glyphs
        let xOffsets = gCache.xOffsets
        let baselineY = viewY + gCache.baselineOffsetY
        let dash: UInt8 = 45

        withConsensusUTF8(alignment: alignment, iupac: useIUPAC) { consBuf in
            let consLen = consBuf.count
            for offset in 0..<count {
                let localCol = startLocalCol + offset
                let globalCol = startGlobalCol + offset
                let ch: UInt8 = globalCol < consLen ? consBuf[globalCol] : dash
                let clampedIdx = Int(ch < 128 ? ch : 63)
                let isConserved = globalCol < conservedFlags.count ? conservedFlags[globalCol] : false

                let bgBucket: Int
                let fgBucket: Int
                if isConserved && !isMono {
                    bgBucket = cTable.normalBgBucket[clampedIdx] >= 0 ? cTable.normalBgBucket[clampedIdx] : cTable.variableConsensusBgBucket
                    fgBucket = cTable.normalFgBucket[clampedIdx]
                } else {
                    bgBucket = cTable.variableConsensusBgBucket
                    fgBucket = cTable.labelFgBucket
                }

                let cellX = columnX(colInBlock: localCol, originX: originViewX)
                if bgBucket >= 0 {
                    bgRectBuckets[bgBucket].append(CGRect(x: cellX, y: viewY, width: cellWidth, height: rowHeight))
                }
                let glyph = glyphs[clampedIdx]
                if glyph != 0 {
                    glyphBuckets[fgBucket].append(glyph)
                    // 同上：配合 flipped 上下文 textMatrix=(1,-1) 传 -baselineY
                    posBuckets[fgBucket].append(CGPoint(x: cellX + xOffsets[clampedIdx], y: -baselineY))
                }
            }
        }
    }

    private func flushBatchedCells(
        in ctx: CGContext,
        borderPath: CGMutablePath?,
        consensusBorderPath: CGMutablePath?,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable
    ) {
        // 阶段 1：按颜色桶批量填充背景方格
        for idx in bgRectBuckets.indices {
            let rects = bgRectBuckets[idx]
            if !rects.isEmpty {
                ctx.setFillColor(cTable.bgBucketColors[idx])
                ctx.fill(rects)
            }
        }

        // 阶段 2：单次路径绘制网格细边框
        if let path = borderPath, !path.isEmpty {
            ctx.saveGState()
            ctx.setStrokeColor(cTable.cellBorderCGColor)
            ctx.setLineWidth(0.6)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
        if let cPath = consensusBorderPath, !cPath.isEmpty {
            ctx.saveGState()
            ctx.setStrokeColor(cTable.consensusBorderCGColor)
            ctx.setLineWidth(0.65)
            ctx.addPath(cPath)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 阶段 3：按前景颜色桶批量绘制 CoreText 字形（flipped 坐标系下设置 textMatrix 保证字形正向）
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1.0, y: -1.0)
        for idx in glyphBuckets.indices {
            let count = glyphBuckets[idx].count
            guard count > 0 else { continue }
            ctx.setFillColor(cTable.fgBucketColors[idx])
            glyphBuckets[idx].withUnsafeBufferPointer { gBuf in
                posBuckets[idx].withUnsafeBufferPointer { pBuf in
                    if let gPtr = gBuf.baseAddress, let pPtr = pBuf.baseAddress {
                        CTFontDrawGlyphs(gCache.ctMonoFont, gPtr, pPtr, count, ctx)
                    }
                }
            }
        }
        ctx.restoreGState()
    }

    // MARK: - 网格线、标尺、名称与保守度辅助绘制

    private func appendGridBorders(
        to path: CGMutablePath,
        firstLocalCol: Int,
        lastLocalCol: Int,
        originViewX: CGFloat,
        topViewY: CGFloat,
        rowCount: Int
    ) {
        guard firstLocalCol <= lastLocalCol, rowCount > 0 else { return }
        let bottomViewY = topViewY + CGFloat(rowCount) * rowHeight
        let blockSize = config.blockingSize

        if blockSize <= 0 {
            let xStart = columnX(colInBlock: firstLocalCol, originX: originViewX)
            let xEnd = columnX(colInBlock: lastLocalCol, originX: originViewX) + cellWidth
            for r in 0...rowCount {
                let y = topViewY + CGFloat(r) * rowHeight
                path.move(to: CGPoint(x: xStart, y: y))
                path.addLine(to: CGPoint(x: xEnd, y: y))
            }
            for c in firstLocalCol...lastLocalCol {
                let x = columnX(colInBlock: c, originX: originViewX)
                path.move(to: CGPoint(x: x, y: topViewY))
                path.addLine(to: CGPoint(x: x, y: bottomViewY))
            }
            path.move(to: CGPoint(x: xEnd, y: topViewY))
            path.addLine(to: CGPoint(x: xEnd, y: bottomViewY))
        } else {
            // 按分组连续段绘制横竖网格线，分组留白处不连线
            var segStart = firstLocalCol
            while segStart <= lastLocalCol {
                let groupEnd = ((segStart / blockSize) + 1) * blockSize - 1
                let segEnd = min(lastLocalCol, groupEnd)
                let xStart = columnX(colInBlock: segStart, originX: originViewX)
                let xEnd = columnX(colInBlock: segEnd, originX: originViewX) + cellWidth

                for r in 0...rowCount {
                    let y = topViewY + CGFloat(r) * rowHeight
                    path.move(to: CGPoint(x: xStart, y: y))
                    path.addLine(to: CGPoint(x: xEnd, y: y))
                }
                for c in segStart...segEnd {
                    let x = columnX(colInBlock: c, originX: originViewX)
                    path.move(to: CGPoint(x: x, y: topViewY))
                    path.addLine(to: CGPoint(x: x, y: bottomViewY))
                }
                path.move(to: CGPoint(x: xEnd, y: topViewY))
                path.addLine(to: CGPoint(x: xEnd, y: bottomViewY))

                segStart = segEnd + 1
            }
        }
    }

    private func drawRuler(
        startCol: Int,
        localOffsetStart: Int,
        count: Int,
        originX: CGFloat,
        y: CGFloat,
        font: NSFont,
        color: NSColor
    ) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        for offset in 0..<count {
            let globalCol = startCol + offset
            let pos = globalCol + 1
            if pos % 10 == 0 {
                let x = columnX(colInBlock: localOffsetStart + offset, originX: originX)
                let label = "\(pos)" as NSString
                let size = label.size(withAttributes: attrs)
                label.draw(at: NSPoint(x: x + (cellWidth - size.width) / 2.0, y: y + 2), withAttributes: attrs)
            }
        }
    }

    private func drawSequenceNameCell(
        ctx: CGContext,
        row: Int,
        name: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable,
        isHighlighted: Bool,
        isDark: Bool
    ) {
        let rect = CGRect(x: x, y: y, width: width, height: rowHeight)
        let isActiveMatch = (highlight.activeRow == row)
        let isUserSelected = selectedRows.contains(row)
        let isAnyMatch = !isActiveMatch && !isUserSelected && highlight.matchedRows.contains(row)

        if isActiveMatch || isUserSelected {
            NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.34 : 0.20).setFill()
            ctx.fill(rect)
            NSColor.controlAccentColor.setFill()
            ctx.fill(CGRect(x: x, y: y, width: 3.5, height: rowHeight))
        } else if isAnyMatch {
            NSColor.systemYellow.withAlphaComponent(isDark ? 0.24 : 0.26).setFill()
            ctx.fill(rect)
        } else {
            ctx.setFillColor(cTable.nameBgCGColor)
            ctx.fill(rect)
        }

        if isActiveMatch || isUserSelected {
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(1.2)
            ctx.stroke(rect.insetBy(dx: 0.6, dy: 0.6))
        } else {
            ctx.setStrokeColor(cTable.nameBorderCGColor)
            ctx.setLineWidth(0.5)
            ctx.stroke(rect.insetBy(dx: 0.25, dy: 0.25))
        }

        let line = cachedNameLine(
            row: row,
            name: name,
            maxWidth: max(12.0, width - 10.0),
            gCache: gCache,
            cTable: cTable,
            isHighlighted: isHighlighted || isActiveMatch || isUserSelected,
            isDark: isDark
        )
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1.0, y: -1.0)
        ctx.textPosition = CGPoint(x: x + 6.0, y: y + gCache.labelBaselineOffsetY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private func drawUserSelectionBox(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.24).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(rect.insetBy(dx: 0.75, dy: 0.75))
        ctx.restoreGState()
    }

    private func drawUserSelectionRowOutline(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(1.2)
        ctx.stroke(rect.insetBy(dx: 0.6, dy: 0.6))
        ctx.restoreGState()
    }

    /// 视口坐标命中检测：返回点击所在的 (row, 可选 0-based col, 是否点在左侧序列名列)
    func hitTestCell(atViewportPoint pt: CGPoint) -> (row: Int, col: Int?, isNameCell: Bool)? {
        guard let alignment = alignment, alignment.alignmentLength > 0, !alignment.sequences.isEmpty else { return nil }
        let rawOrigin = scrollView?.contentView.bounds.origin ?? .zero
        let scrollOrigin = CGPoint(
            x: rawOrigin.x <= 0 ? rawOrigin.x : rawOrigin.x * horizontalScrollScale,
            y: rawOrigin.y <= 0 ? rawOrigin.y : rawOrigin.y * verticalScrollScale
        )
        let nSeq = alignment.sequences.count
        let totalCols = alignment.alignmentLength
        let originX = seqOriginX()

        if config.layoutMode == .continuous {
            let seqStartDocY = topPadding + (config.showRuler ? rowHeight + 4.0 : 0.0)
            let docY = pt.y + scrollOrigin.y
            let row = Int(floor((docY - seqStartDocY) / rowHeight))
            guard row >= 0, row < nSeq else { return nil }

            if pt.x <= originX - 4.0 {
                return (row, nil, true)
            }
            let docX = pt.x + scrollOrigin.x
            let col = columnIndex(atDocX: docX, originX: originX, maxCols: totalCols)
            return (row, col, false)
        } else {
            let lineLen = max(20, effectiveLineLength)
            let totalBlocks = Int(ceil(Double(totalCols) / Double(lineLen)))
            let docY = pt.y + scrollOrigin.y
            let docX = pt.x + scrollOrigin.x
            let blockIdx = Int(floor((docY - topPadding) / blockHeight))
            guard blockIdx >= 0, blockIdx < totalBlocks else { return nil }

            let seqStartY = topPadding + CGFloat(blockIdx) * blockHeight + (config.showRuler ? rowHeight : 0.0)
            let row = Int(floor((docY - seqStartY) / rowHeight))
            guard row >= 0, row < nSeq else { return nil }

            if docX <= originX - 4.0 {
                return (row, nil, true)
            }
            let blockStartCol = blockIdx * lineLen
            let countInBlock = min(lineLen, totalCols - blockStartCol)
            guard countInBlock > 0 else { return (row, nil, false) }
            if let localCol = columnIndex(atDocX: docX, originX: originX, maxCols: countInBlock) {
                return (row, blockStartCol + localCol, false)
            }
            return (row, nil, false)
        }
    }

    private func columnIndex(atDocX docX: CGFloat, originX: CGFloat, maxCols: Int) -> Int? {
        guard maxCols > 0, docX >= originX else { return nil }
        let relX = docX - originX
        let blockSize = config.blockingSize
        let rawCol: Int
        if blockSize > 0 {
            let groupStride = CGFloat(blockSize) * cellWidth + blockGapWidth
            let groupIdx = Int(floor(relX / groupStride))
            let withinGroup = relX - CGFloat(groupIdx) * groupStride
            let colInGroup = min(blockSize - 1, max(0, Int(floor(withinGroup / cellWidth))))
            rawCol = groupIdx * blockSize + colInGroup
        } else {
            rawCol = Int(floor(relX / cellWidth))
        }
        guard rawCol >= 0, rawCol < maxCols else { return nil }
        return rawCol
    }

    private func drawActiveRowBand(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1.8)
        ctx.stroke(rect.insetBy(dx: 0.9, dy: 0.9))
        ctx.restoreGState()
    }

    private func drawActiveMotifBox(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setFillColor(NSColor.systemYellow.withAlphaComponent(0.28).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor.systemOrange.cgColor)
        ctx.setLineWidth(2.0)
        ctx.stroke(rect.insetBy(dx: 0.8, dy: 0.8))
        ctx.restoreGState()
    }

    private func drawConsensusLabel(x: CGFloat, y: CGFloat, width: CGFloat, font: NSFont, color: NSColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let rect = NSRect(x: x, y: y + (rowHeight - font.pointSize) * 0.32, width: width - 6, height: rowHeight)
        ("consensus" as NSString).draw(in: rect, withAttributes: attrs)
    }

    private func drawConservationBars(
        in ctx: CGContext,
        startGlobalCol: Int,
        startLocalCol: Int,
        endLocalCol: Int,
        originViewX: CGFloat,
        viewY: CGFloat,
        alignment: AlignmentResult,
        cTable: ColorLookupTable
    ) {
        let scores = alignment.conservationScores
        var conservedRects: [CGRect] = []
        var variableRects: [CGRect] = []
        for localCol in startLocalCol...endLocalCol {
            let globalCol = startGlobalCol + (localCol - startLocalCol)
            let score = globalCol < scores.count ? scores[globalCol] : 0.0
            let barH = max(1.0, CGFloat(score) * (conservationBarHeight - 2.0))
            let x = columnX(colInBlock: localCol, originX: originViewX)
            let rect = CGRect(x: x + 0.5, y: viewY + (conservationBarHeight - barH), width: max(1.0, cellWidth - 1.0), height: barH)
            if score >= 0.999 {
                conservedRects.append(rect)
            } else {
                variableRects.append(rect)
            }
        }
        if !conservedRects.isEmpty {
            ctx.setFillColor(cTable.conservedBarCGColor)
            ctx.fill(conservedRects)
        }
        if !variableRects.isEmpty {
            ctx.setFillColor(cTable.variableBarCGColor)
            ctx.fill(variableRects)
        }
    }

    // MARK: - 坐标、缓存与零拷贝 UTF-8 访问

    private func seqOriginX() -> CGFloat {
        leftPadding + config.nameColumnWidth + 12.0
    }

    @inline(__always)
    private func columnX(colInBlock: Int, originX: CGFloat) -> CGFloat {
        let gapCount = config.blockingSize > 0 ? (colInBlock / config.blockingSize) : 0
        return originX + CGFloat(colInBlock) * cellWidth + CGFloat(gapCount) * blockGapWidth
    }

    private func visibleColumnRange(
        count: Int,
        originX: CGFloat,
        visMinX: CGFloat,
        visMaxX: CGFloat
    ) -> (Int, Int) {
        guard count > 0 else { return (1, 0) }
        let avgStride = cellWidth + (config.blockingSize > 0 ? blockGapWidth / CGFloat(config.blockingSize) : 0.0)
        let first = max(0, Int(floor((visMinX - originX) / max(4.0, avgStride))) - 2)
        let last = min(count - 1, Int(ceil((visMaxX - originX) / max(4.0, avgStride))) + 2)
        return (first, last)
    }

    private func withRowUTF8(
        row: Int,
        alignment: AlignmentResult,
        _ body: (UnsafeBufferPointer<UInt8>) -> Void
    ) {
        guard row >= 0 && row < alignment.sequences.count else {
            body(UnsafeBufferPointer(start: nil, count: 0))
            return
        }
        let handled = alignment.sequences[row].rawSequence.utf8.withContiguousStorageIfAvailable { buf -> Bool in
            body(buf)
            return true
        }
        if handled == nil {
            let arr: [UInt8]
            if let cached = fallbackSeqBytes[row] {
                arr = cached
            } else {
                let bytes = Array(alignment.sequences[row].rawSequence.utf8)
                fallbackSeqBytes[row] = bytes
                arr = bytes
            }
            arr.withUnsafeBufferPointer(body)
        }
    }

    private func withConsensusUTF8(
        alignment: AlignmentResult,
        iupac: Bool,
        _ body: (UnsafeBufferPointer<UInt8>) -> Void
    ) {
        let str = iupac ? alignment.iupacConsensus : alignment.consensus
        let handled = str.utf8.withContiguousStorageIfAvailable { buf -> Bool in
            body(buf)
            return true
        }
        if handled == nil {
            if iupac {
                if fallbackIupacBytes == nil { fallbackIupacBytes = Array(str.utf8) }
                fallbackIupacBytes!.withUnsafeBufferPointer(body)
            } else {
                if fallbackConsensusBytes == nil { fallbackConsensusBytes = Array(str.utf8) }
                fallbackConsensusBytes!.withUnsafeBufferPointer(body)
            }
        }
    }

    private func cachedLogoProfile(at col: Int, alignment: AlignmentResult) -> ColumnLogoProfile {
        if let hit = logoCache[col] {
            return hit
        }
        if logoCache.count >= maxLogoCacheEntries {
            logoCache.removeAll(keepingCapacity: true)
        }
        let profile = alignment.logoProfile(at: col)
        logoCache[col] = profile
        return profile
    }

    /// 懒计算行尾非缺口累计位置（512 列检查点缓存，仅在用户开启 showEndCoordinates 且该行可见时构建）
    private func ungappedPosition(row: Int, upToColumn: Int, alignment: AlignmentResult) -> Int {
        guard row >= 0, row < alignment.sequences.count, upToColumn >= 0 else { return 0 }
        let rowLen = alignment.sequences[row].rawSequence.utf8.count
        guard rowLen > 0 else { return 0 }
        let limit = min(upToColumn, rowLen - 1)

        var checkpoints: [Int]
        if let existing = endCoordCheckpoints[row] {
            checkpoints = existing
        } else {
            var built: [Int] = []
            built.reserveCapacity((rowLen / checkpointStride) + 1)
            var acc = 0
            withRowUTF8(row: row, alignment: alignment) { buf in
                for i in 0..<buf.count {
                    if buf[i] != 45 { acc += 1 }
                    if (i + 1) % checkpointStride == 0 {
                        built.append(acc)
                    }
                }
            }
            if endCoordCheckpoints.count > 2_048 {
                endCoordCheckpoints.removeAll(keepingCapacity: true)
            }
            endCoordCheckpoints[row] = built
            checkpoints = built
        }

        let cpIdx = (limit + 1) / checkpointStride
        var count = cpIdx > 0 && (cpIdx - 1) < checkpoints.count ? checkpoints[cpIdx - 1] : 0
        let scanStart = cpIdx * checkpointStride
        if scanStart <= limit {
            withRowUTF8(row: row, alignment: alignment) { buf in
                for i in scanStart...limit {
                    if buf[i] != 45 { count += 1 }
                }
            }
        }
        return count
    }

    private func cachedNameLine(
        row: Int,
        name: String,
        maxWidth: CGFloat,
        gCache: GlyphMetricsCache,
        cTable: ColorLookupTable,
        isHighlighted: Bool,
        isDark: Bool
    ) -> CTLine {
        if nameCacheAppearanceDark != isDark ||
            abs(nameCacheWidth - maxWidth) > 0.5 ||
            abs(nameCacheFontSize - config.fontSize) > 0.01 {
            nameLineCache.removeAll(keepingCapacity: true)
            ellipsisLineLight = nil
            ellipsisLineDark = nil
            nameCacheAppearanceDark = isDark
            nameCacheWidth = maxWidth
            nameCacheFontSize = config.fontSize
        }

        let key = NameLineKey(row: row, highlighted: isHighlighted)
        if let hit = nameLineCache[key] {
            return hit
        }
        if nameLineCache.count >= maxNameLineCacheEntries {
            nameLineCache.removeAll(keepingCapacity: true)
        }

        let fgColor = isHighlighted ? cTable.accentNSColor : cTable.labelNSColor
        let attrs: [NSAttributedString.Key: Any] = [
            .font: gCache.labelFont,
            .foregroundColor: fgColor
        ]
        let fullLine = CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: attrs))
        let lineWidth = CTLineGetTypographicBounds(fullLine, nil, nil, nil)
        let finalLine: CTLine
        if lineWidth > maxWidth {
            let ellipsis: CTLine
            if isDark {
                if let e = ellipsisLineDark {
                    ellipsis = e
                } else {
                    let e = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: gCache.labelFont, .foregroundColor: cTable.labelNSColor]))
                    ellipsisLineDark = e
                    ellipsis = e
                }
            } else {
                if let e = ellipsisLineLight {
                    ellipsis = e
                } else {
                    let e = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: gCache.labelFont, .foregroundColor: cTable.labelNSColor]))
                    ellipsisLineLight = e
                    ellipsis = e
                }
            }
            finalLine = CTLineCreateTruncatedLine(fullLine, Double(maxWidth), .middle, ellipsis) ?? fullLine
        } else {
            finalLine = fullLine
        }

        nameLineCache[key] = finalLine
        return finalLine
    }

    private func prepareBuckets(bgCount: Int, fgCount: Int) {
        if bgRectBuckets.count != bgCount {
            bgRectBuckets = Array(repeating: [], count: bgCount)
        } else {
            for i in bgRectBuckets.indices {
                bgRectBuckets[i].removeAll(keepingCapacity: true)
            }
        }
        if glyphBuckets.count != fgCount {
            glyphBuckets = Array(repeating: [], count: fgCount)
            posBuckets = Array(repeating: [], count: fgCount)
        } else {
            for i in glyphBuckets.indices {
                glyphBuckets[i].removeAll(keepingCapacity: true)
                posBuckets[i].removeAll(keepingCapacity: true)
            }
        }
    }

    // MARK: - 字体度量与颜色查表构建

    private func ensureGlyphCache() -> GlyphMetricsCache {
        if let existing = glyphCache,
           abs(existing.fontSize - config.fontSize) < 0.01,
           abs(existing.cellWidth - cellWidth) < 0.01,
           abs(existing.rowHeight - rowHeight) < 0.01 {
            return existing
        }

        let monoFont = NSFont.monospacedSystemFont(ofSize: config.fontSize, weight: .bold)
        let ctMonoFont = monoFont as CTFont
        var uniChars = [UniChar](repeating: 0, count: 128)
        for i in 0..<128 { uniChars[i] = UniChar(i) }
        var glyphs = [CGGlyph](repeating: 0, count: 128)
        CTFontGetGlyphsForCharacters(ctMonoFont, &uniChars, &glyphs, 128)

        var advances = [CGSize](repeating: .zero, count: 128)
        CTFontGetAdvancesForGlyphs(ctMonoFont, .horizontal, &glyphs, &advances, 128)

        var xOffsets = [CGFloat](repeating: 0, count: 128)
        for i in 0..<128 {
            xOffsets[i] = (cellWidth - advances[i].width) * 0.5
        }

        let ascent = CTFontGetAscent(ctMonoFont)
        let descent = CTFontGetDescent(ctMonoFont)
        let baselineOffsetY = (rowHeight + ascent - descent) * 0.5

        let labelFont = NSFont.systemFont(ofSize: min(12.5, max(10.0, config.fontSize - 0.5)), weight: .semibold)
        let ctLabelFont = labelFont as CTFont
        let labelAscent = CTFontGetAscent(ctLabelFont)
        let labelDescent = CTFontGetDescent(ctLabelFont)
        let labelBaselineOffsetY = (rowHeight + labelAscent - labelDescent) * 0.5

        let rulerFont = NSFontManager.shared.convert(
            NSFont.systemFont(ofSize: max(9.5, config.fontSize - 2.0), weight: .regular),
            toHaveTrait: .italicFontMask
        )
        let smallFont = NSFont.monospacedSystemFont(ofSize: max(9.0, config.fontSize - 2.5), weight: .regular)
        let consLabelFont = NSFontManager.shared.convert(
            NSFont.systemFont(ofSize: min(12.0, config.fontSize - 0.5), weight: .bold),
            toHaveTrait: .italicFontMask
        )

        let built = GlyphMetricsCache(
            fontSize: config.fontSize,
            cellWidth: cellWidth,
            rowHeight: rowHeight,
            monoFont: monoFont,
            ctMonoFont: ctMonoFont,
            glyphs: glyphs,
            xOffsets: xOffsets,
            baselineOffsetY: baselineOffsetY,
            labelFont: labelFont,
            ctLabelFont: ctLabelFont,
            labelBaselineOffsetY: labelBaselineOffsetY,
            rulerFont: rulerFont,
            smallFont: smallFont,
            consLabelFont: consLabelFont
        )
        glyphCache = built
        return built
    }

    private func ensureColorTable(seqType: SequenceType, isDark: Bool) -> ColorLookupTable {
        let key = ColorTableKey(
            scheme: config.colorScheme,
            seqType: seqType,
            isDark: isDark,
            showCellBorders: config.showCellBorders
        )
        if let existing = colorTable, existing.key == key {
            return existing
        }

        var bgColors: [CGColor] = []
        var bgIndexMap: [String: Int] = [:]
        var fgColors: [CGColor] = []
        var fgIndexMap: [String: Int] = [:]

        func colorKey(_ ns: NSColor) -> String {
            let rgb = ns.usingColorSpace(.sRGB) ?? ns
            let r = Int((rgb.redComponent * 255.0).rounded())
            let g = Int((rgb.greenComponent * 255.0).rounded())
            let b = Int((rgb.blueComponent * 255.0).rounded())
            let a = Int((rgb.alphaComponent * 255.0).rounded())
            return "\(r)_\(g)_\(b)_\(a)"
        }

        func internBg(_ ns: NSColor) -> Int {
            if ns == .clear || ns.alphaComponent < 0.001 { return -1 }
            let k = colorKey(ns)
            if let hit = bgIndexMap[k] { return hit }
            let idx = bgColors.count
            bgColors.append(ns.cgColor)
            bgIndexMap[k] = idx
            return idx
        }

        func internFg(_ ns: NSColor) -> Int {
            let k = colorKey(ns)
            if let hit = fgIndexMap[k] { return hit }
            let idx = fgColors.count
            fgColors.append(ns.cgColor)
            fgIndexMap[k] = idx
            return idx
        }

        var normalBg = [Int](repeating: -1, count: 128)
        var normalFg = [Int](repeating: 0, count: 128)
        var mismatchBg = [Int](repeating: -1, count: 128)
        var mismatchFg = [Int](repeating: 0, count: 128)

        let neutralDotBg = isDark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)
        let matchNeutralBgBucket = internBg(neutralDotBg)
        let matchSecondaryFgBucket = internFg(NSColor.secondaryLabelColor)

        let varConsBg = isDark ? NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.18, alpha: 1) : NSColor.white
        let variableConsensusBgBucket = internBg(varConsBg)
        let labelFgBucket = internFg(NSColor.labelColor)

        for ascii in 0..<128 {
            let ch = Character(UnicodeScalar(ascii)!)
            let normPair: (bg: NSColor, fg: NSColor)
            switch config.colorScheme {
            case .macVectorClassic, .diffReference, .diffConsensus:
                normPair = seqType.isNucleic
                    ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: isDark)
                    : BioColorPalette.macVectorProteinColors(for: ch, isDark: isDark)
            case .bioChemistry:
                normPair = seqType.isNucleic
                    ? BioColorPalette.nucleotideColors(for: ch, isDark: isDark)
                    : BioColorPalette.proteinColors(for: ch, isDark: isDark)
            case .monochrome:
                normPair = (.clear, ch == "-" ? NSColor.tertiaryLabelColor : NSColor.labelColor)
            }
            normalBg[ascii] = internBg(normPair.bg)
            normalFg[ascii] = internFg(normPair.fg)

            let mmPair = BioColorPalette.mismatchColors(for: ch, type: seqType, isDark: isDark)
            mismatchBg[ascii] = internBg(mmPair.bg)
            mismatchFg[ascii] = internFg(mmPair.fg)
        }

        let rulerNSColor = isDark
            ? NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.45, alpha: 1)
            : NSColor(calibratedRed: 0.80, green: 0.10, blue: 0.12, alpha: 1)

        let built = ColorLookupTable(
            key: key,
            bgBucketColors: bgColors,
            fgBucketColors: fgColors,
            normalBgBucket: normalBg,
            normalFgBucket: normalFg,
            mismatchBgBucket: mismatchBg,
            mismatchFgBucket: mismatchFg,
            matchNeutralBgBucket: matchNeutralBgBucket,
            matchSecondaryFgBucket: matchSecondaryFgBucket,
            variableConsensusBgBucket: variableConsensusBgBucket,
            labelFgBucket: labelFgBucket,
            backgroundCGColor: NSColor.textBackgroundColor.cgColor,
            cellBorderCGColor: (isDark ? NSColor(white: 0.08, alpha: 0.7) : NSColor(white: 0.22, alpha: 0.45)).cgColor,
            consensusBorderCGColor: (isDark ? NSColor(white: 0.40, alpha: 0.8) : NSColor(white: 0.25, alpha: 0.65)).cgColor,
            nameBgCGColor: (isDark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.97, alpha: 1)).cgColor,
            nameBorderCGColor: (isDark ? NSColor(white: 0.28, alpha: 1) : NSColor(white: 0.82, alpha: 1)).cgColor,
            rulerNSColor: rulerNSColor,
            labelNSColor: NSColor.labelColor,
            accentNSColor: NSColor.controlAccentColor,
            tertiaryNSColor: NSColor.tertiaryLabelColor,
            conservedBarCGColor: NSColor.systemTeal.cgColor,
            variableBarCGColor: NSColor.systemBlue.withAlphaComponent(0.65).cgColor
        )
        colorTable = built
        return built
    }
}
