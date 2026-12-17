import Foundation

/// 确定性伪随机数生成器（用于 MP Bootstrap 抽样）
private struct MPSplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}

/// 纯 Swift 最大简约法建树（Fitch 位掩码评分 + 站点模式压缩 + 逐步加枝 + NNI 局部搜索 + Bootstrap）
public enum MaximumParsimony {
    private struct SitePattern {
        let states: [UInt32] // 长度 = nTaxa
        let weight: Int
    }

    /// 无根二叉树邻接表表示（叶节点 0..<nTaxa，内部节点 >= nTaxa）
    private struct UnrootedTree {
        var neighbors: [[Int]]
        var nTaxa: Int

        init(nTaxa: Int) {
            self.nTaxa = nTaxa
            self.neighbors = Array(repeating: [], count: nTaxa)
        }

        mutating func addInternalNode() -> Int {
            let idx = neighbors.count
            neighbors.append([])
            return idx
        }

        mutating func addEdge(_ u: Int, _ v: Int) {
            neighbors[u].append(v)
            neighbors[v].append(u)
        }

        mutating func removeEdge(_ u: Int, _ v: Int) {
            if let idx = neighbors[u].firstIndex(of: v) {
                neighbors[u].remove(at: idx)
            }
            if let idx = neighbors[v].firstIndex(of: u) {
                neighbors[v].remove(at: idx)
            }
        }

        func allEdges() -> [(Int, Int)] {
            var edges: [(Int, Int)] = []
            for u in 0..<neighbors.count {
                for v in neighbors[u] where u < v {
                    edges.append((u, v))
                }
            }
            return edges
        }

        func internalEdges() -> [(Int, Int)] {
            var edges: [(Int, Int)] = []
            for u in nTaxa..<neighbors.count {
                for v in neighbors[u] where v >= nTaxa && u < v {
                    edges.append((u, v))
                }
            }
            return edges
        }
    }

    public static func buildTree(
        alignment: AlignmentResult,
        bootstrapReplicates: Int = 0,
        seed: UInt64 = 42,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) throws -> PhyloNode {
        let seqs = alignment.sequences
        guard seqs.count >= 3 else { throw PhylogenyError.insufficientTaxa }
        let nCols = alignment.alignmentLength
        guard nCols > 0 else { throw PhylogenyError.emptyAlignment }

        let matrices = seqs.map { Array($0.rawSequence.uppercased()) }
        guard matrices.allSatisfy({ $0.count == nCols }) else {
            throw PhylogenyError.unequalAlignmentLengths
        }

        let isNucleic = alignment.sequenceType.isNucleic
        let encoded: [[UInt32]] = matrices.map { row in
            row.map { encodeMask($0, isNucleic: isNucleic) }
        }
        let names = seqs.map(\.name)
        let allColumns = Array(0..<nCols)

        let baseUnrooted = inferUnrootedTree(encoded: encoded, columns: allColumns)
        var baseTree = convertToPhyloNodeWithBranchLengths(
            tree: baseUnrooted,
            names: names,
            encoded: encoded,
            columns: allColumns
        )

        if bootstrapReplicates > 0 {
            let allTaxa = Set(names)
            let anchor = names.min() ?? ""
            var splitCounts: [Set<String>: Int] = [:]
            var rng = MPSplitMix64(seed: seed)

            for rep in 0..<bootstrapReplicates {
                var sampledCols = [Int](repeating: 0, count: nCols)
                for c in 0..<nCols {
                    sampledCols[c] = Int(rng.next() % UInt64(nCols))
                }
                let repUnrooted = inferUnrootedTree(encoded: encoded, columns: sampledCols)
                let repPhylo = convertToPhyloNodeSimple(tree: repUnrooted, names: names)
                let repSplits = extractCanonicalSplits(root: repPhylo, allTaxa: allTaxa, anchor: anchor)
                for split in repSplits {
                    splitCounts[split, default: 0] += 1
                }
                if (rep + 1) % max(1, bootstrapReplicates / 20) == 0 || rep + 1 == bootstrapReplicates {
                    onProgress?(Double(rep + 1) / Double(bootstrapReplicates))
                }
            }

            baseTree = attachBootstrapSupports(
                node: baseTree,
                allTaxa: allTaxa,
                anchor: anchor,
                splitCounts: splitCounts,
                replicates: bootstrapReplicates,
                isRoot: true
            )
        }

        let rooted = TreeOperations.midpointRoot(baseTree)
        return TreeOperations.ladderize(rooted, ascending: false)
    }

    // MARK: - 状态位掩码编码与站点压缩

    private static let dnaWildcard: UInt32 = 0b1111
    private static let proteinWildcard: UInt32 = (1 << 20) - 1
    private static let aaBitMap: [Character: UInt32] = {
        let aa = Array("ARNDCQEGHILKMFPSTWYV")
        var m: [Character: UInt32] = [:]
        for (i, ch) in aa.enumerated() {
            m[ch] = UInt32(1) << UInt32(i)
        }
        return m
    }()

    private static func encodeMask(_ ch: Character, isNucleic: Bool) -> UInt32 {
        if isNucleic {
            switch ch {
            case "A": return 1 << 0
            case "C": return 1 << 1
            case "G": return 1 << 2
            case "T", "U": return 1 << 3
            case "R": return (1 << 0) | (1 << 2)
            case "Y": return (1 << 1) | (1 << 3)
            case "S": return (1 << 1) | (1 << 2)
            case "W": return (1 << 0) | (1 << 3)
            case "K": return (1 << 2) | (1 << 3)
            case "M": return (1 << 0) | (1 << 1)
            case "B": return (1 << 1) | (1 << 2) | (1 << 3)
            case "D": return (1 << 0) | (1 << 2) | (1 << 3)
            case "H": return (1 << 0) | (1 << 1) | (1 << 3)
            case "V": return (1 << 0) | (1 << 1) | (1 << 2)
            default: return dnaWildcard
            }
        } else {
            return aaBitMap[ch] ?? proteinWildcard
        }
    }

    private static func compressPatterns(
        encoded: [[UInt32]],
        columns: [Int],
        informativeOnly: Bool
    ) -> [SitePattern] {
        let nTaxa = encoded.count
        var patternWeights: [[UInt32]: Int] = [:]

        for col in columns {
            var states = [UInt32](repeating: 0, count: nTaxa)
            for t in 0..<nTaxa {
                states[t] = encoded[t][col]
            }
            if informativeOnly {
                var counts: [UInt32: Int] = [:]
                for s in states where s.nonzeroBitCount == 1 {
                    counts[s, default: 0] += 1
                }
                let repeatedStates = counts.values.filter { $0 >= 2 }.count
                if repeatedStates < 2 {
                    continue
                }
            }
            patternWeights[states, default: 0] += 1
        }

        return patternWeights.map { SitePattern(states: $0.key, weight: $0.value) }
    }

    // MARK: - 逐步加枝 + NNI 搜索

    private static func inferUnrootedTree(encoded: [[UInt32]], columns: [Int]) -> UnrootedTree {
        let nTaxa = encoded.count
        var patterns = compressPatterns(encoded: encoded, columns: columns, informativeOnly: true)
        if patterns.isEmpty {
            patterns = compressPatterns(encoded: encoded, columns: columns, informativeOnly: false)
        }

        var tree = UnrootedTree(nTaxa: nTaxa)
        let hub = tree.addInternalNode()
        tree.addEdge(hub, 0)
        tree.addEdge(hub, 1)
        tree.addEdge(hub, 2)

        guard nTaxa > 3 else { return tree }

        // 1. 逐步加枝（Sequential Addition）
        for taxon in 3..<nTaxa {
            let candidateEdges = tree.allEdges()
            var bestEdge = candidateEdges[0]
            var bestScore = Int.max

            for edge in candidateEdges {
                var trial = tree
                let newInternal = trial.addInternalNode()
                trial.removeEdge(edge.0, edge.1)
                trial.addEdge(edge.0, newInternal)
                trial.addEdge(edge.1, newInternal)
                trial.addEdge(taxon, newInternal)

                let score = fitchScore(tree: trial, patterns: patterns, activeTaxonLimit: taxon + 1)
                if score < bestScore {
                    bestScore = score
                    bestEdge = edge
                }
            }

            let newInternal = tree.addInternalNode()
            tree.removeEdge(bestEdge.0, bestEdge.1)
            tree.addEdge(bestEdge.0, newInternal)
            tree.addEdge(bestEdge.1, newInternal)
            tree.addEdge(taxon, newInternal)
        }

        // 2. NNI 局部拓扑优化
        var currentScore = fitchScore(tree: tree, patterns: patterns, activeTaxonLimit: nTaxa)
        for _ in 0..<50 {
            var improved = false
            for (u, v) in tree.internalEdges() {
                let uOthers = tree.neighbors[u].filter { $0 != v }
                let vOthers = tree.neighbors[v].filter { $0 != u }
                guard uOthers.count == 2, vOthers.count == 2 else { continue }
                let b = uOthers[1]
                let c = vOthers[0]
                let d = vOthers[1]

                // 尝试两种 NNI 交换：swap(b, c) 和 swap(b, d)
                for target in [c, d] {
                    var trial = tree
                    trial.removeEdge(u, b)
                    trial.removeEdge(v, target)
                    trial.addEdge(u, target)
                    trial.addEdge(v, b)

                    let score = fitchScore(tree: trial, patterns: patterns, activeTaxonLimit: nTaxa)
                    if score < currentScore {
                        tree = trial
                        currentScore = score
                        improved = true
                        break
                    }
                }
                if improved { break }
            }
            if !improved { break }
        }

        return tree
    }

    private static func fitchScore(
        tree: UnrootedTree,
        patterns: [SitePattern],
        activeTaxonLimit: Int
    ) -> Int {
        guard !patterns.isEmpty else { return 0 }
        let root = tree.nTaxa // 第一个内部节点作为评估根

        // 预计算后序遍历顺序（仅做一次，复用于所有站点模式）
        var parent = [Int](repeating: -1, count: tree.neighbors.count)
        var order: [Int] = []
        order.reserveCapacity(tree.neighbors.count)
        var stack = [root]
        parent[root] = root
        while let u = stack.popLast() {
            order.append(u)
            for v in tree.neighbors[u] where v != parent[u] {
                if v < tree.nTaxa && v >= activeTaxonLimit { continue }
                parent[v] = u
                stack.append(v)
            }
        }

        var children = Array(repeating: [Int](), count: tree.neighbors.count)
        for u in order where u != root {
            children[parent[u]].append(u)
        }

        var totalScore = 0
        var nodeStates = [UInt32](repeating: 0, count: tree.neighbors.count)

        for pat in patterns {
            var steps = 0
            for u in order.reversed() {
                if u < tree.nTaxa {
                    nodeStates[u] = pat.states[u]
                } else {
                    let ch = children[u]
                    if ch.count == 2 {
                        let a = nodeStates[ch[0]]
                        let b = nodeStates[ch[1]]
                        let inter = a & b
                        if inter != 0 {
                            nodeStates[u] = inter
                        } else {
                            nodeStates[u] = a | b
                            steps += 1
                        }
                    } else if ch.count == 3 {
                        // 三分根节点：两两合并 + 补齐第三支
                        let s0 = nodeStates[ch[0]]
                        let s1 = nodeStates[ch[1]]
                        let s2 = nodeStates[ch[2]]
                        let inter01 = s0 & s1
                        let merged01: UInt32
                        if inter01 != 0 {
                            merged01 = inter01
                        } else {
                            merged01 = s0 | s1
                            steps += 1
                        }
                        if (merged01 & s2) != 0 {
                            nodeStates[u] = merged01 & s2
                        } else {
                            nodeStates[u] = merged01 | s2
                            steps += 1
                        }
                    } else if let first = ch.first {
                        nodeStates[u] = nodeStates[first]
                    }
                }
            }
            totalScore += steps * pat.weight
        }
        return totalScore
    }

    // MARK: - 简约变化估算枝长与 PhyloNode 转换

    private static func convertToPhyloNodeSimple(tree: UnrootedTree, names: [String]) -> PhyloNode {
        let root = tree.nTaxa
        func build(_ u: Int, parent: Int) -> PhyloNode {
            if u < tree.nTaxa {
                return PhyloNode(name: names[u], branchLength: 0.01)
            }
            let kids = tree.neighbors[u].filter { $0 != parent }.map { build($0, parent: u) }
            return PhyloNode(name: "", branchLength: parent == -1 ? nil : 0.01, children: kids)
        }
        return build(root, parent: -1)
    }

    private static func convertToPhyloNodeWithBranchLengths(
        tree: UnrootedTree,
        names: [String],
        encoded: [[UInt32]],
        columns: [Int]
    ) -> PhyloNode {
        let root = tree.nTaxa
        let nodeCount = tree.neighbors.count
        var parent = [Int](repeating: -1, count: nodeCount)
        var order: [Int] = []
        order.reserveCapacity(nodeCount)
        var stack = [root]
        parent[root] = root
        while let u = stack.popLast() {
            order.append(u)
            for v in tree.neighbors[u] where v != parent[u] {
                parent[v] = u
                stack.append(v)
            }
        }
        var children = Array(repeating: [Int](), count: nodeCount)
        for u in order where u != root {
            children[parent[u]].append(u)
        }

        // 用全量位点执行 Fitch 上行 + 下行重构，按每条边的状态变化次数估算枝长
        let allPatterns = compressPatterns(encoded: encoded, columns: columns, informativeOnly: false)
        var edgeChanges = [Double](repeating: 0.0, count: nodeCount)
        var upState = [UInt32](repeating: 0, count: nodeCount)
        var finalState = [UInt32](repeating: 0, count: nodeCount)
        let denom = Double(max(1, columns.count))

        for pat in allPatterns {
            let w = Double(pat.weight)
            for u in order.reversed() {
                if u < tree.nTaxa {
                    upState[u] = pat.states[u]
                } else {
                    let ch = children[u]
                    if ch.count == 2 {
                        let inter = upState[ch[0]] & upState[ch[1]]
                        upState[u] = (inter != 0) ? inter : (upState[ch[0]] | upState[ch[1]])
                    } else if ch.count == 3 {
                        let i01 = upState[ch[0]] & upState[ch[1]]
                        let m01 = (i01 != 0) ? i01 : (upState[ch[0]] | upState[ch[1]])
                        let i012 = m01 & upState[ch[2]]
                        upState[u] = (i012 != 0) ? i012 : (m01 | upState[ch[2]])
                    } else if let first = ch.first {
                        upState[u] = upState[first]
                    }
                }
            }

            // 下行选定单一确定状态（取最低有效位）
            let rootMask = upState[root]
            finalState[root] = rootMask != 0 ? (rootMask & (~rootMask &+ 1)) : 1
            for u in order where u != root {
                let pState = finalState[parent[u]]
                let uMask = upState[u]
                if (uMask & pState) != 0 {
                    finalState[u] = pState
                } else {
                    finalState[u] = uMask != 0 ? (uMask & (~uMask &+ 1)) : pState
                    edgeChanges[u] += w
                }
            }
        }

        func build(_ u: Int) -> PhyloNode {
            if u < tree.nTaxa {
                return PhyloNode(name: names[u], branchLength: edgeChanges[u] / denom)
            }
            let kids = children[u].map { build($0) }
            let len: Double? = (u == root) ? nil : (edgeChanges[u] / denom)
            return PhyloNode(name: "", branchLength: len, children: kids)
        }
        return build(root)
    }

    // MARK: - Bootstrap 规范化二分统计

    private static func extractCanonicalSplits(
        root: PhyloNode,
        allTaxa: Set<String>,
        anchor: String
    ) -> Set<Set<String>> {
        var splits: Set<Set<String>> = []
        @discardableResult
        func collect(_ node: PhyloNode) -> Set<String> {
            if node.isLeaf { return [node.name] }
            var subset: Set<String> = []
            for child in node.children {
                subset.formUnion(collect(child))
            }
            let comp = allTaxa.subtracting(subset)
            if subset.count >= 2 && comp.count >= 2 {
                let canonical = subset.contains(anchor) ? comp : subset
                splits.insert(canonical)
            }
            return subset
        }
        collect(root)
        return splits
    }

    private static func attachBootstrapSupports(
        node: PhyloNode,
        allTaxa: Set<String>,
        anchor: String,
        splitCounts: [Set<String>: Int],
        replicates: Int,
        isRoot: Bool
    ) -> PhyloNode {
        if node.isLeaf { return node }
        var copy = node
        copy.children = node.children.map {
            attachBootstrapSupports(
                node: $0,
                allTaxa: allTaxa,
                anchor: anchor,
                splitCounts: splitCounts,
                replicates: replicates,
                isRoot: false
            )
        }
        if !isRoot {
            let subset = Set(copy.leafNames)
            let comp = allTaxa.subtracting(subset)
            if subset.count >= 2 && comp.count >= 2 {
                let canonical = subset.contains(anchor) ? comp : subset
                let count = splitCounts[canonical] ?? 0
                copy.support = Double(count) / Double(replicates) * 100.0
            }
        }
        return copy
    }
}
