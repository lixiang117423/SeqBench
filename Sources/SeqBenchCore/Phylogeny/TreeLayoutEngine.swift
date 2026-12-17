import Foundation
import CoreGraphics

/// 系统发育树布局模式
public enum TreeLayoutMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case rectangular = "Rectangular"
    case circular = "Circular"

    public var id: String { rawValue }
}

/// 分支长度显示模式
public enum BranchStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case phylogram = "Phylogram"
    case cladogram = "Cladogram"

    public var id: String { rawValue }
}

/// 支持率显示格式
public enum SupportFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case percent = "Percent (0–100)"
    case decimal = "Decimal (0–1)"

    public var id: String { rawValue }
}

/// 树渲染参数配置（屏幕 Canvas 与 PDF/SVG 导出共用）
public struct TreeRenderOptions: Equatable, Sendable {
    public var layoutMode: TreeLayoutMode = .rectangular
    public var branchStyle: BranchStyle = .phylogram
    public var showSupport: Bool = true
    public var supportFormat: SupportFormat = .percent
    /// 支持率过滤阈值（归一化至 0...100 语义，自动兼容 0...1 输入值）
    public var minSupportPercent: Double = 50.0
    public var showBranchLengths: Bool = false
    public var showScaleBar: Bool = true
    public var fontSize: CGFloat = 12.0
    public var strokeWidth: CGFloat = 1.6
    public var rowSpacing: CGFloat = 24.0
    public var treeWidth: CGFloat = 560.0

    public init() {}

    /// 格式化支持率字符串；若低于阈值返回 nil
    public func formattedSupport(_ raw: Double?) -> String? {
        guard showSupport, let raw = raw else { return nil }
        // FastTree 等工具输出 0...1，NJ/IQ-TREE 输出 0...100
        let asPercent = (raw <= 1.0 && raw >= 0.0) ? (raw * 100.0) : raw
        guard asPercent >= minSupportPercent else { return nil }
        switch supportFormat {
        case .percent:
            return String(format: "%.0f", round(asPercent))
        case .decimal:
            return String(format: "%.2f", asPercent / 100.0)
        }
    }
}

/// 布局后的单个节点几何信息
public struct PositionedTreeNode: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let isLeaf: Bool
    public let branchLength: Double?
    public let support: Double?
    public let point: CGPoint
    /// 环形树角度（弧度），矩形树为 0
    public let angle: CGFloat
    public let radius: CGFloat
    public let parentID: UUID?
}

/// 矩形树折线段
public struct RectTreeEdge: Sendable {
    public let from: CGPoint
    public let to: CGPoint
    public let childID: UUID
}

/// 环形树弧段与径向段
public struct CircularTreeEdge: Sendable {
    public let center: CGPoint
    public let parentRadius: CGFloat
    public let childRadius: CGFloat
    public let parentAngle: CGFloat
    public let childAngle: CGFloat
    public let childID: UUID
}

/// 树布局计算结果
public struct TreeLayoutResult: Sendable {
    public let nodes: [PositionedTreeNode]
    public let rectEdges: [RectTreeEdge]
    public let circularEdges: [CircularTreeEdge]
    public let circularCenter: CGPoint
    public let scaleBarValue: Double
    public let scaleBarLengthPoints: CGFloat
    public let canvasSize: CGSize
}

/// 统一树布局几何引擎（屏幕渲染与矢量导出 100% 一致）
public enum TreeLayoutEngine {
    public static func compute(root: PhyloNode, options: TreeRenderOptions) -> TreeLayoutResult {
        switch options.layoutMode {
        case .rectangular:
            return computeRectangular(root: root, options: options)
        case .circular:
            return computeCircular(root: root, options: options)
        }
    }

    // 计算节点深度（Phylogram 按累计分支长度，Cladogram 按拓扑层级）
    private static func computeDepths(root: PhyloNode, style: BranchStyle) -> (depths: [UUID: Double], maxDepth: Double) {
        var depths: [UUID: Double] = [:]
        var maxDepth = 0.0

        func heightToLeaf(_ node: PhyloNode) -> Int {
            if node.isLeaf { return 0 }
            return 1 + (node.children.map(heightToLeaf).max() ?? 0)
        }

        let maxTopoHeight = max(1, heightToLeaf(root))

        func walk(_ node: PhyloNode, currentDepth: Double) {
            if style == .cladogram && node.isLeaf {
                depths[node.id] = Double(maxTopoHeight)
                maxDepth = max(maxDepth, Double(maxTopoHeight))
                return
            }
            depths[node.id] = currentDepth
            maxDepth = max(maxDepth, currentDepth)
            for child in node.children {
                let step: Double
                if style == .phylogram {
                    step = max(0.0, child.branchLength ?? 0.01)
                } else {
                    step = 1.0
                }
                walk(child, currentDepth: currentDepth + step)
            }
        }

        walk(root, currentDepth: 0.0)
        return (depths, max(maxDepth, 1e-6))
    }

    private static func computeRectangular(root: PhyloNode, options: TreeRenderOptions) -> TreeLayoutResult {
        let marginLeft: CGFloat = 40
        let marginTop: CGFloat = 36
        let marginBottom: CGFloat = options.showScaleBar ? 62 : 36
        let maxLabelChars = root.leafNames.map(\.count).max() ?? 10
        let labelSpace = max(150.0, CGFloat(maxLabelChars) * options.fontSize * 0.68 + 36.0)

        let (depths, maxDepth) = computeDepths(root: root, style: options.branchStyle)
        let leafCount = max(1, root.leafCount)
        let plotWidth = max(260.0, options.treeWidth)
        let plotHeight = CGFloat(max(1, leafCount - 1)) * options.rowSpacing

        var yCoords: [UUID: CGFloat] = [:]
        var leafIndex = 0
        func assignY(_ node: PhyloNode) -> CGFloat {
            if node.isLeaf {
                let y = marginTop + CGFloat(leafIndex) * options.rowSpacing
                leafIndex += 1
                yCoords[node.id] = y
                return y
            }
            let childYs = node.children.map(assignY)
            let mid = ((childYs.first ?? marginTop) + (childYs.last ?? marginTop)) / 2.0
            yCoords[node.id] = mid
            return mid
        }
        _ = assignY(root)

        var nodes: [PositionedTreeNode] = []
        var edges: [RectTreeEdge] = []

        func buildGeometry(_ node: PhyloNode, parentID: UUID?) {
            let x = marginLeft + CGFloat((depths[node.id] ?? 0.0) / maxDepth) * plotWidth
            let y = yCoords[node.id] ?? marginTop
            let pt = CGPoint(x: x, y: y)

            nodes.append(PositionedTreeNode(
                id: node.id,
                name: node.name,
                isLeaf: node.isLeaf,
                branchLength: node.branchLength,
                support: node.support,
                point: pt,
                angle: 0,
                radius: 0,
                parentID: parentID
            ))

            for child in node.children {
                let cx = marginLeft + CGFloat((depths[child.id] ?? 0.0) / maxDepth) * plotWidth
                let cy = yCoords[child.id] ?? marginTop
                // 先竖直分支，再水平延伸至子节点
                let elbow = CGPoint(x: x, y: cy)
                edges.append(RectTreeEdge(from: pt, to: elbow, childID: child.id))
                edges.append(RectTreeEdge(from: elbow, to: CGPoint(x: cx, y: cy), childID: child.id))
                buildGeometry(child, parentID: node.id)
            }
        }
        buildGeometry(root, parentID: nil)

        let (scaleVal, scalePx) = niceScaleBar(maxDepth: maxDepth, plotSpan: plotWidth, style: options.branchStyle)
        let totalWidth = marginLeft + plotWidth + labelSpace
        let totalHeight = marginTop + plotHeight + marginBottom

        return TreeLayoutResult(
            nodes: nodes,
            rectEdges: edges,
            circularEdges: [],
            circularCenter: .zero,
            scaleBarValue: scaleVal,
            scaleBarLengthPoints: scalePx,
            canvasSize: CGSize(width: totalWidth, height: max(240, totalHeight))
        )
    }

    private static func computeCircular(root: PhyloNode, options: TreeRenderOptions) -> TreeLayoutResult {
        let (depths, maxDepth) = computeDepths(root: root, style: options.branchStyle)
        let leafCount = max(1, root.leafCount)
        let maxLabelChars = root.leafNames.map(\.count).max() ?? 10
        let labelMargin = max(120.0, CGFloat(maxLabelChars) * options.fontSize * 0.62 + 24.0)
        let outerRadius = max(160.0, min(360.0, CGFloat(leafCount) * 14.0))
        let canvasSpan = (outerRadius + labelMargin + 40.0) * 2.0
        let center = CGPoint(x: canvasSpan / 2.0, y: canvasSpan / 2.0)

        // 留出 18 度缺口，避免首尾标签重叠
        let totalSweep = CGFloat.pi * 2.0 * 0.94
        let startAngle = -CGFloat.pi / 2.0 + CGFloat.pi * 0.06
        var angles: [UUID: CGFloat] = [:]
        var leafIndex = 0

        func assignAngle(_ node: PhyloNode) -> CGFloat {
            if node.isLeaf {
                let frac = leafCount > 1 ? CGFloat(leafIndex) / CGFloat(leafCount - 1) : 0.0
                let a = startAngle + frac * totalSweep
                leafIndex += 1
                angles[node.id] = a
                return a
            }
            let childAngles = node.children.map(assignAngle)
            let mid = ((childAngles.first ?? startAngle) + (childAngles.last ?? startAngle)) / 2.0
            angles[node.id] = mid
            return mid
        }
        _ = assignAngle(root)

        var nodes: [PositionedTreeNode] = []
        var edges: [CircularTreeEdge] = []

        func buildGeometry(_ node: PhyloNode, parentID: UUID?) {
            let r = CGFloat((depths[node.id] ?? 0.0) / maxDepth) * outerRadius
            let a = angles[node.id] ?? 0.0
            let pt = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))

            nodes.append(PositionedTreeNode(
                id: node.id,
                name: node.name,
                isLeaf: node.isLeaf,
                branchLength: node.branchLength,
                support: node.support,
                point: pt,
                angle: a,
                radius: r,
                parentID: parentID
            ))

            for child in node.children {
                let cr = CGFloat((depths[child.id] ?? 0.0) / maxDepth) * outerRadius
                let ca = angles[child.id] ?? a
                edges.append(CircularTreeEdge(
                    center: center,
                    parentRadius: r,
                    childRadius: cr,
                    parentAngle: a,
                    childAngle: ca,
                    childID: child.id
                ))
                buildGeometry(child, parentID: node.id)
            }
        }
        buildGeometry(root, parentID: nil)

        let (scaleVal, scalePx) = niceScaleBar(maxDepth: maxDepth, plotSpan: outerRadius, style: options.branchStyle)
        return TreeLayoutResult(
            nodes: nodes,
            rectEdges: [],
            circularEdges: edges,
            circularCenter: center,
            scaleBarValue: scaleVal,
            scaleBarLengthPoints: scalePx,
            canvasSize: CGSize(width: canvasSpan, height: canvasSpan + (options.showScaleBar ? 36 : 0))
        )
    }

    /// 计算美观的比例尺数值（1, 2, 5 × 10^k）
    private static func niceScaleBar(maxDepth: Double, plotSpan: CGFloat, style: BranchStyle) -> (Double, CGFloat) {
        guard style == .phylogram, maxDepth > 0 else { return (0, 0) }
        let target = maxDepth * 0.2
        let exp = floor(log10(target))
        let base = pow(10.0, exp)
        let norm = target / base
        let nice: Double
        if norm < 1.5 { nice = 1.0 * base }
        else if norm < 3.5 { nice = 2.0 * base }
        else if norm < 7.5 { nice = 5.0 * base }
        else { nice = 10.0 * base }
        let px = CGFloat(nice / maxDepth) * plotSpan
        return (nice, max(24.0, px))
    }
}
