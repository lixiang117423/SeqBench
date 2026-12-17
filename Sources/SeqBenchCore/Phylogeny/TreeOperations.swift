import Foundation

/// 系统发育树常用拓扑变换：阶梯化、外群重定根、中点定根
public enum TreeOperations {
    /// 阶梯化排序（按子树叶节点数量排列）
    public static func ladderize(_ root: PhyloNode, ascending: Bool = false) -> PhyloNode {
        if root.isLeaf { return root }
        var copy = root
        let processed = root.children.map { ladderize($0, ascending: ascending) }
        copy.children = processed.sorted { lhs, rhs in
            if lhs.leafCount != rhs.leafCount {
                return ascending ? (lhs.leafCount < rhs.leafCount) : (lhs.leafCount > rhs.leafCount)
            }
            return (lhs.leafNames.first ?? "") < (rhs.leafNames.first ?? "")
        }
        return copy
    }

    // 无向加权图内部表示，用于精确重定根并完整保留分支长度与支持率
    private struct GraphNode {
        let id: UUID
        let name: String
        let isLeaf: Bool
    }

    private struct GraphEdge {
        let to: Int
        let length: Double
        let support: Double?
    }

    private struct UndirectedTree {
        var nodes: [GraphNode]
        var adj: [[GraphEdge]]
    }

    private static func toUndirected(_ root: PhyloNode) -> UndirectedTree {
        var nodes: [GraphNode] = []
        var adj: [[GraphEdge]] = []

        func addNode(_ n: PhyloNode) -> Int {
            let idx = nodes.count
            nodes.append(GraphNode(id: n.id, name: n.name, isLeaf: n.isLeaf))
            adj.append([])
            return idx
        }

        func addEdge(_ u: Int, _ v: Int, length: Double, support: Double?) {
            let len = max(0.0, length)
            adj[u].append(GraphEdge(to: v, length: len, support: support))
            adj[v].append(GraphEdge(to: u, length: len, support: support))
        }

        func walk(_ node: PhyloNode, parentIdx: Int?) {
            let u = addNode(node)
            if let p = parentIdx {
                addEdge(p, u, length: node.branchLength ?? 0.0, support: node.support)
            }
            for child in node.children {
                walk(child, parentIdx: u)
            }
        }

        walk(root, parentIdx: nil)

        // 若根节点度为 2，收缩根节点并将两条边合并，防止重定根后残留多余二度节点
        if !adj.isEmpty && adj[0].count == 2 {
            let e1 = adj[0][0]
            let e2 = adj[0][1]
            let combinedLen = e1.length + e2.length
            let combinedSupport = e1.support ?? e2.support
            adj[e1.to].removeAll { $0.to == 0 }
            adj[e2.to].removeAll { $0.to == 0 }
            adj[0].removeAll()
            addEdge(e1.to, e2.to, length: combinedLen, support: combinedSupport)
        }

        return UndirectedTree(nodes: nodes, adj: adj)
    }

    /// 在无向边 (u, v) 上插入新根（距 u 为 lenU，距 v 为 lenV），重建有根树
    private static func buildRootedFromSplitEdge(
        graph: UndirectedTree,
        u: Int,
        v: Int,
        lenU: Double,
        lenV: Double,
        edgeSupport: Double?
    ) -> PhyloNode {
        func buildSubtree(current: Int, parent: Int, incomingLength: Double, incomingSupport: Double?) -> PhyloNode {
            let gn = graph.nodes[current]
            var children: [PhyloNode] = []
            for edge in graph.adj[current] where edge.to != parent {
                children.append(buildSubtree(
                    current: edge.to,
                    parent: current,
                    incomingLength: edge.length,
                    incomingSupport: edge.support
                ))
            }
            return PhyloNode(
                id: gn.id,
                name: gn.name,
                branchLength: max(0.0, incomingLength),
                support: children.isEmpty ? nil : incomingSupport,
                children: children
            )
        }

        let left = buildSubtree(current: u, parent: v, incomingLength: lenU, incomingSupport: edgeSupport)
        let right = buildSubtree(current: v, parent: u, incomingLength: lenV, incomingSupport: edgeSupport)
        return PhyloNode(name: "", branchLength: nil, support: nil, children: [left, right])
    }

    /// 指定任意节点（叶节点或内部节点）作为外群重定根
    public static func reroot(root: PhyloNode, outgroupNodeID: UUID) -> PhyloNode {
        guard root.id != outgroupNodeID else { return root }
        let graph = toUndirected(root)
        guard let targetIdx = graph.nodes.firstIndex(where: { $0.id == outgroupNodeID }),
              !graph.adj[targetIdx].isEmpty else {
            return root
        }

        // 在原树中找到指向目标节点的父边，若目标在原根直连则取第一条有效邻边
        let edge: GraphEdge
        if let parentID = findParentID(in: root, targetID: outgroupNodeID),
           let parentIdx = graph.nodes.firstIndex(where: { $0.id == parentID }),
           let found = graph.adj[targetIdx].first(where: { $0.to == parentIdx }) {
            edge = found
        } else {
            edge = graph.adj[targetIdx][0]
        }

        let half = edge.length / 2.0
        return buildRootedFromSplitEdge(
            graph: graph,
            u: targetIdx,
            v: edge.to,
            lenU: half,
            lenV: half,
            edgeSupport: edge.support
        )
    }

    private static func findParentID(in node: PhyloNode, targetID: UUID) -> UUID? {
        for child in node.children {
            if child.id == targetID {
                return node.id
            }
            if let found = findParentID(in: child, targetID: targetID) {
                return found
            }
        }
        return nil
    }

    /// 中点定根（寻找树直径最长叶间路径并在精确中点插入新根）
    public static func midpointRoot(_ root: PhyloNode) -> PhyloNode {
        let graph = toUndirected(root)
        guard let startLeaf = graph.nodes.indices.first(where: { graph.nodes[$0].isLeaf && !graph.adj[$0].isEmpty }) else {
            return root
        }

        func farthest(from source: Int) -> (node: Int, dist: Double, parent: [Int: Int], parentEdge: [Int: GraphEdge]) {
            var bestNode = source
            var bestDist = -1.0
            var parentMap: [Int: Int] = [:]
            var edgeMap: [Int: GraphEdge] = [:]
            var visited = Set<Int>()

            func dfs(_ u: Int, _ distSoFar: Double) {
                visited.insert(u)
                if graph.nodes[u].isLeaf && distSoFar > bestDist {
                    bestDist = distSoFar
                    bestNode = u
                }
                for e in graph.adj[u] where !visited.contains(e.to) {
                    parentMap[e.to] = u
                    edgeMap[e.to] = e
                    dfs(e.to, distSoFar + e.length)
                }
            }
            dfs(source, 0.0)
            return (bestNode, bestDist, parentMap, edgeMap)
        }

        let pass1 = farthest(from: startLeaf)
        let pass2 = farthest(from: pass1.node)
        let diameter = pass2.dist
        guard diameter > 0 else { return root }

        // 回溯最长路径 [endpointA ... endpointB]
        var pathNodes: [Int] = []
        var cur = pass2.node
        while true {
            pathNodes.append(cur)
            if cur == pass1.node { break }
            guard let prev = pass2.parent[cur] else { break }
            cur = prev
        }
        pathNodes.reverse()

        let half = diameter / 2.0
        var acc = 0.0
        for i in 0..<(pathNodes.count - 1) {
            let u = pathNodes[i]
            let v = pathNodes[i + 1]
            guard let edge = graph.adj[u].first(where: { $0.to == v }) else { continue }
            if acc + edge.length >= half || i == pathNodes.count - 2 {
                let lenU = max(0.0, half - acc)
                let lenV = max(0.0, edge.length - lenU)
                return buildRootedFromSplitEdge(
                    graph: graph,
                    u: u,
                    v: v,
                    lenU: lenU,
                    lenV: lenV,
                    edgeSupport: edge.support
                )
            }
            acc += edge.length
        }

        return root
    }
}
