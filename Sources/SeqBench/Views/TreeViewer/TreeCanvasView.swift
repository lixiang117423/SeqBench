import SwiftUI
import SeqBenchCore

/// 交互式系统发育树画布（复用 TreeLayoutEngine，支持矩形/环形树、点击选中节点与支系高亮、缩放滚动）
struct TreeCanvasView: View {
    let root: PhyloNode
    let options: TreeRenderOptions
    let zoomScale: CGFloat
    @Binding var selectedNodeID: UUID?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = TreeLayoutEngine.compute(root: root, options: options)
        let scaledW = max(500, layout.canvasSize.width * zoomScale)
        let scaledH = max(400, layout.canvasSize.height * zoomScale)

        ScrollView([.horizontal, .vertical]) {
            Canvas { ctx, _ in
                ctx.scaleBy(x: zoomScale, y: zoomScale)
                drawTree(ctx: &ctx, layout: layout)
            }
            .frame(width: scaledW, height: scaledH)
            .contentShape(Rectangle())
            .onTapGesture { location in
                let unscaled = CGPoint(x: location.x / zoomScale, y: location.y / zoomScale)
                selectedNodeID = hitTestNode(at: unscaled, layout: layout)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func drawTree(ctx: inout GraphicsContext, layout: TreeLayoutResult) {
        let strokeColor: Color = (colorScheme == .dark) ? Color(white: 0.85) : Color(red: 0.12, green: 0.16, blue: 0.22)
        let labelColor: Color = (colorScheme == .dark) ? .white : Color(red: 0.08, green: 0.10, blue: 0.15)
        let supportColor: Color = (colorScheme == .dark) ? Color(red: 0.40, green: 0.72, blue: 1.0) : Color(red: 0.0, green: 0.40, blue: 0.80)
        let highlightColor: Color = .accentColor

        let selectedSubtreeIDs: Set<UUID> = {
            guard let selID = selectedNodeID, let node = findNode(in: root, id: selID) else { return [] }
            return collectIDs(in: node)
        }()

        // 1. 绘制分支
        if options.layoutMode == .rectangular {
            for edge in layout.rectEdges {
                var path = Path()
                path.move(to: edge.from)
                path.addLine(to: edge.to)
                let isSel = selectedSubtreeIDs.contains(edge.childID)
                ctx.stroke(
                    path,
                    with: .color(isSel ? highlightColor : strokeColor),
                    style: StrokeStyle(lineWidth: isSel ? options.strokeWidth + 0.8 : options.strokeWidth, lineCap: .round, lineJoin: .round)
                )
            }
        } else {
            for edge in layout.circularEdges {
                let isSel = selectedSubtreeIDs.contains(edge.childID)
                let edgeColor = isSel ? highlightColor : strokeColor
                let lw = isSel ? options.strokeWidth + 0.8 : options.strokeWidth

                if edge.parentRadius > 0.5 && abs(edge.childAngle - edge.parentAngle) > 1e-4 {
                    var arcPath = Path()
                    arcPath.addArc(
                        center: edge.center,
                        radius: edge.parentRadius,
                        startAngle: .radians(Double(edge.parentAngle)),
                        endAngle: .radians(Double(edge.childAngle)),
                        clockwise: edge.childAngle < edge.parentAngle
                    )
                    ctx.stroke(arcPath, with: .color(edgeColor), lineWidth: lw)
                }

                var radialPath = Path()
                let p1 = CGPoint(
                    x: edge.center.x + edge.parentRadius * cos(edge.childAngle),
                    y: edge.center.y + edge.parentRadius * sin(edge.childAngle)
                )
                let p2 = CGPoint(
                    x: edge.center.x + edge.childRadius * cos(edge.childAngle),
                    y: edge.center.y + edge.childRadius * sin(edge.childAngle)
                )
                radialPath.move(to: p1)
                radialPath.addLine(to: p2)
                ctx.stroke(radialPath, with: .color(edgeColor), style: StrokeStyle(lineWidth: lw, lineCap: .round))
            }
        }

        // 2. 绘制节点标记、叶标签与支持率
        for node in layout.nodes {
            let isSelected = (node.id == selectedNodeID)

            if isSelected {
                let dot = CGRect(x: node.point.x - 4.5, y: node.point.y - 4.5, width: 9, height: 9)
                ctx.fill(Path(ellipseIn: dot), with: .color(highlightColor))
            } else if !node.isLeaf {
                let dot = CGRect(x: node.point.x - 2.2, y: node.point.y - 2.2, width: 4.4, height: 4.4)
                ctx.fill(Path(ellipseIn: dot), with: .color(strokeColor.opacity(0.6)))
            }

            if node.isLeaf {
                let text = Text(node.name)
                    .font(.system(size: options.fontSize, weight: isSelected ? .bold : .regular))
                    .foregroundColor(isSelected ? highlightColor : labelColor)

                if options.layoutMode == .rectangular {
                    ctx.draw(text, at: CGPoint(x: node.point.x + 8, y: node.point.y), anchor: .leading)
                } else {
                    let flip = (node.angle > .pi / 2.0 && node.angle < 1.5 * .pi)
                    let offsetR = node.radius + 8.0
                    let tx = layout.circularCenter.x + offsetR * cos(node.angle)
                    let ty = layout.circularCenter.y + offsetR * sin(node.angle)
                    ctx.drawLayer { layer in
                        layer.translateBy(x: tx, y: ty)
                        layer.rotate(by: .radians(Double(flip ? node.angle + .pi : node.angle)))
                        layer.draw(text, at: .zero, anchor: flip ? .trailing : .leading)
                    }
                }
            } else if let supStr = options.formattedSupport(node.support) {
                let supText = Text(supStr)
                    .font(.system(size: max(9.0, options.fontSize - 2.5), weight: .semibold, design: .monospaced))
                    .foregroundColor(supportColor)
                ctx.draw(supText, at: CGPoint(x: node.point.x - 4, y: node.point.y - 5), anchor: .bottomTrailing)
            }

            if options.showBranchLengths, let bl = node.branchLength, bl > 0, options.layoutMode == .rectangular {
                let blText = Text(String(format: "%.3f", bl))
                    .font(.system(size: max(8.5, options.fontSize - 3.0), design: .monospaced))
                    .foregroundColor(.secondary)
                ctx.draw(blText, at: CGPoint(x: node.point.x - 4, y: node.point.y + 8), anchor: .topTrailing)
            }
        }

        // 3. 比例尺
        if options.showScaleBar && layout.scaleBarLengthPoints > 0 {
            let sx: CGFloat = 40
            let sy = layout.canvasSize.height - 24
            var bar = Path()
            bar.move(to: CGPoint(x: sx, y: sy))
            bar.addLine(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy))
            bar.move(to: CGPoint(x: sx, y: sy - 4))
            bar.addLine(to: CGPoint(x: sx, y: sy + 4))
            bar.move(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy - 4))
            bar.addLine(to: CGPoint(x: sx + layout.scaleBarLengthPoints, y: sy + 4))
            ctx.stroke(bar, with: .color(strokeColor), lineWidth: 1.5)

            let scaleLabel = Text(String(format: "%g", layout.scaleBarValue))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.secondary)
            ctx.draw(scaleLabel, at: CGPoint(x: sx + layout.scaleBarLengthPoints / 2.0, y: sy + 12), anchor: .center)
        }
    }

    private func hitTestNode(at point: CGPoint, layout: TreeLayoutResult) -> UUID? {
        var bestID: UUID?
        var bestDist: CGFloat = 18.0
        for node in layout.nodes {
            let d = hypot(node.point.x - point.x, node.point.y - point.y)
            if d < bestDist {
                bestDist = d
                bestID = node.id
            }
            // 允许直接点击矩形树叶节点标签文字选中该叶节点
            if node.isLeaf && options.layoutMode == .rectangular {
                let labelRect = CGRect(x: node.point.x, y: node.point.y - 10, width: 220, height: 20)
                if labelRect.contains(point) {
                    return node.id
                }
            }
        }
        return bestID
    }

    private func findNode(in node: PhyloNode, id: UUID) -> PhyloNode? {
        if node.id == id { return node }
        for child in node.children {
            if let f = findNode(in: child, id: id) { return f }
        }
        return nil
    }

    private func collectIDs(in node: PhyloNode) -> Set<UUID> {
        var set: Set<UUID> = [node.id]
        for child in node.children {
            set.formUnion(collectIDs(in: child))
        }
        return set
    }
}
