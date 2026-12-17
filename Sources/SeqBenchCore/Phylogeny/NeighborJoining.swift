import Foundation

/// 内置距离法建树的进化距离模型
public enum DistanceModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case pDistance = "p-distance"
    case jukesCantor = "Jukes-Cantor (JC69, DNA)"
    case kimura2P = "Kimura 2-Parameter (K2P, DNA)"
    case tamuraNei = "Tamura-Nei (TN93, DNA)"
    case poisson = "Poisson (Protein)"
    case kimuraProtein = "Kimura Protein"

    public var id: String { rawValue }
}

public enum PhylogenyError: LocalizedError {
    case insufficientTaxa
    case unequalAlignmentLengths
    case emptyAlignment

    public var errorDescription: String? {
        switch self {
        case .insufficientTaxa:
            return "At least 3 sequences are required to build a phylogenetic tree."
        case .unequalAlignmentLengths:
            return "All sequences must have equal aligned length before building a tree."
        case .emptyAlignment:
            return "Alignment length is zero."
        }
    }
}

/// 确定性伪随机数生成器（用于可复现 Bootstrap 抽样）
private struct SplitMix64: RandomNumberGenerator {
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

/// 纯 Swift 实现的距离法建树引擎（NJ / BioNJ / UPGMA / WPGMA）与 Bootstrap 支持率计算
public enum NeighborJoining {
    public static func buildTree(
        alignment: AlignmentResult,
        model: DistanceModel = .pDistance,
        bootstrapReplicates: Int = 0,
        seed: UInt64 = 42,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) throws -> PhyloNode {
        try buildDistanceTree(
            alignment: alignment,
            method: .nj,
            model: model,
            bootstrapReplicates: bootstrapReplicates,
            seed: seed,
            onProgress: onProgress
        )
    }

    public static func buildDistanceTree(
        alignment: AlignmentResult,
        method: TreeMethod,
        model: DistanceModel = .pDistance,
        bootstrapReplicates: Int = 0,
        seed: UInt64 = 42,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) throws -> PhyloNode {
        let seqs = alignment.sequences
        guard seqs.count >= 3 else { throw PhylogenyError.insufficientTaxa }
        let nCols = alignment.alignmentLength
        guard nCols > 0 else { throw PhylogenyError.emptyAlignment }

        let matrices: [[Character]] = seqs.map { Array($0.rawSequence) }
        guard matrices.allSatisfy({ $0.count == nCols }) else {
            throw PhylogenyError.unequalAlignmentLengths
        }
        let names = seqs.map(\.name)
        let allColumns = Array(0..<nCols)

        let baseDist = computeDistanceMatrix(matrices: matrices, columns: allColumns, model: model)
        var baseTree = clusterTree(method: method, names: names, distanceMatrix: baseDist)

        if bootstrapReplicates > 0 {
            let allTaxa = Set(names)
            let anchor = names.min() ?? ""
            var splitCounts: [Set<String>: Int] = [:]
            var rng = SplitMix64(seed: seed)

            for rep in 0..<bootstrapReplicates {
                var sampledCols = [Int](repeating: 0, count: nCols)
                for c in 0..<nCols {
                    sampledCols[c] = Int(rng.next() % UInt64(nCols))
                }
                let repDist = computeDistanceMatrix(matrices: matrices, columns: sampledCols, model: model)
                let repTree = clusterTree(method: method, names: names, distanceMatrix: repDist)
                let repSplits = extractCanonicalSplits(root: repTree, allTaxa: allTaxa, anchor: anchor)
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

        // UPGMA / WPGMA 本身产出有根超度量树，严禁再用 midpointRoot 破坏超度量根
        if method == .upgma || method == .wpgma {
            return TreeOperations.ladderize(baseTree, ascending: false)
        }
        let rooted = TreeOperations.midpointRoot(baseTree)
        return TreeOperations.ladderize(rooted, ascending: false)
    }

    private static func clusterTree(
        method: TreeMethod,
        names: [String],
        distanceMatrix: [[Double]]
    ) -> PhyloNode {
        switch method {
        case .bionj:
            return buildBioNJTree(names: names, distanceMatrix: distanceMatrix)
        case .upgma:
            return buildUPGMATree(names: names, distanceMatrix: distanceMatrix)
        case .wpgma:
            return buildWPGMATree(names: names, distanceMatrix: distanceMatrix)
        default:
            return buildNJTree(names: names, distanceMatrix: distanceMatrix)
        }
    }

    /// 计算成对距离矩阵（成对删缺口）
    public static func computeDistanceMatrix(
        matrices: [[Character]],
        columns: [Int],
        model: DistanceModel
    ) -> [[Double]] {
        let n = matrices.count
        var dist = Array(repeating: Array(repeating: 0.0, count: n), count: n)

        for i in 0..<n {
            for j in (i + 1)..<n {
                let d = pairwiseDistance(matrices[i], matrices[j], columns: columns, model: model)
                dist[i][j] = d
                dist[j][i] = d
            }
        }
        return dist
    }

    private static func pairwiseDistance(
        _ a: [Character],
        _ b: [Character],
        columns: [Int],
        model: DistanceModel
    ) -> Double {
        var valid = 0
        var diffs = 0
        var transitions = 0
        var purineTransitions = 0
        var pyrimidineTransitions = 0
        var transversions = 0
        var countA = 0, countC = 0, countG = 0, countT = 0

        for col in columns {
            let ca = a[col]
            let cb = b[col]
            if ca == "-" || cb == "-" || ca == "N" || cb == "N" || ca == "X" || cb == "X" {
                continue
            }
            valid += 1
            if model == .tamuraNei {
                let na: Character = (ca == "U") ? "T" : ca
                let nb: Character = (cb == "U") ? "T" : cb
                switch na {
                case "A": countA += 1
                case "C": countC += 1
                case "G": countG += 1
                case "T": countT += 1
                default: break
                }
                switch nb {
                case "A": countA += 1
                case "C": countC += 1
                case "G": countG += 1
                case "T": countT += 1
                default: break
                }
            }
            if ca != cb {
                diffs += 1
                if model == .kimura2P || model == .tamuraNei {
                    let na: Character = (ca == "U") ? "T" : ca
                    let nb: Character = (cb == "U") ? "T" : cb
                    if (na == "A" && nb == "G") || (na == "G" && nb == "A") {
                        transitions += 1
                        purineTransitions += 1
                    } else if (na == "C" && nb == "T") || (na == "T" && nb == "C") {
                        transitions += 1
                        pyrimidineTransitions += 1
                    } else {
                        transversions += 1
                    }
                }
            }
        }

        guard valid > 0 else { return 0.0 }
        let p = Double(diffs) / Double(valid)

        switch model {
        case .pDistance:
            return p
        case .jukesCantor:
            let term = 1.0 - (4.0 / 3.0) * p
            if term > 1e-9 {
                return max(0.0, -0.75 * log(term))
            }
            return p
        case .kimura2P:
            let P = Double(transitions) / Double(valid)
            let Q = Double(transversions) / Double(valid)
            let term1 = 1.0 - 2.0 * P - Q
            let term2 = 1.0 - 2.0 * Q
            if term1 > 1e-9 && term2 > 1e-9 {
                return max(0.0, -0.5 * log(term1) - 0.25 * log(term2))
            }
            // 超出 K2P 对数定义域时安全退化为 p-distance
            return p
        case .tamuraNei:
            let totalBases = Double(countA + countC + countG + countT)
            if totalBases > 0 {
                let gA = Double(countA) / totalBases
                let gC = Double(countC) / totalBases
                let gG = Double(countG) / totalBases
                let gT = Double(countT) / totalBases
                let gR = gA + gG
                let gY = gC + gT
                let P1 = Double(purineTransitions) / Double(valid)
                let P2 = Double(pyrimidineTransitions) / Double(valid)
                let Q = Double(transversions) / Double(valid)
                if gA > 1e-9 && gC > 1e-9 && gG > 1e-9 && gT > 1e-9 && gR > 1e-9 && gY > 1e-9 {
                    let k1 = (2.0 * gA * gG) / gR
                    let k2 = (2.0 * gC * gT) / gY
                    let k3 = 2.0 * (gR * gY - (gA * gG * gY) / gR - (gC * gT * gR) / gY)
                    let w1 = 1.0 - (gR * P1) / (2.0 * gA * gG) - Q / (2.0 * gR)
                    let w2 = 1.0 - (gY * P2) / (2.0 * gC * gT) - Q / (2.0 * gY)
                    let w3 = 1.0 - Q / (2.0 * gR * gY)
                    if w1 > 1e-9 && w2 > 1e-9 && w3 > 1e-9 {
                        return max(0.0, -k1 * log(w1) - k2 * log(w2) - k3 * log(w3))
                    }
                }
            }
            // 不满足 TN93 定义域时退化为 K2P 或 p-distance
            let P = Double(transitions) / Double(valid)
            let Q = Double(transversions) / Double(valid)
            let term1 = 1.0 - 2.0 * P - Q
            let term2 = 1.0 - 2.0 * Q
            if term1 > 1e-9 && term2 > 1e-9 {
                return max(0.0, -0.5 * log(term1) - 0.25 * log(term2))
            }
            return p
        case .poisson:
            let clamped = min(p, 0.99)
            return max(0.0, -log(1.0 - clamped))
        case .kimuraProtein:
            let inner = 1.0 - p - 0.2 * p * p
            if inner > 1e-9 {
                return max(0.0, -log(inner))
            }
            let clamped = min(p, 0.99)
            return max(0.0, -log(1.0 - clamped))
        }
    }

    private static func isTransition(_ a: Character, _ b: Character) -> Bool {
        let na: Character = (a == "U") ? "T" : a
        let nb: Character = (b == "U") ? "T" : b
        return (na == "A" && nb == "G") || (na == "G" && nb == "A") ||
               (na == "C" && nb == "T") || (na == "T" && nb == "C")
    }

    /// 标准 Saitou-Nei NJ 聚类迭代
    public static func buildNJTree(names: [String], distanceMatrix: [[Double]]) -> PhyloNode {
        var activeNodes = names.map { PhyloNode(name: $0) }
        var d = distanceMatrix

        while activeNodes.count > 3 {
            let m = activeNodes.count
            var r = [Double](repeating: 0.0, count: m)
            for i in 0..<m {
                var sum = 0.0
                for j in 0..<m where i != j {
                    sum += d[i][j]
                }
                r[i] = sum
            }

            var bestI = 0
            var bestJ = 1
            var bestQ = Double.infinity

            for i in 0..<m {
                for j in (i + 1)..<m {
                    let q = Double(m - 2) * d[i][j] - r[i] - r[j]
                    if q < bestQ {
                        bestQ = q
                        bestI = i
                        bestJ = j
                    }
                }
            }

            let dij = d[bestI][bestJ]
            let limbI = max(0.0, 0.5 * dij + (r[bestI] - r[bestJ]) / (2.0 * Double(m - 2)))
            let limbJ = max(0.0, dij - limbI)

            var nodeI = activeNodes[bestI]
            var nodeJ = activeNodes[bestJ]
            nodeI.branchLength = limbI
            nodeJ.branchLength = limbJ
            let joined = PhyloNode(name: "", branchLength: nil, support: nil, children: [nodeI, nodeJ])

            // 计算新节点到其余节点的距离
            var remainingIndices: [Int] = []
            remainingIndices.reserveCapacity(m - 2)
            for k in 0..<m where k != bestI && k != bestJ {
                remainingIndices.append(k)
            }

            let newCount = remainingIndices.count + 1
            var newD = Array(repeating: Array(repeating: 0.0, count: newCount), count: newCount)
            for (ni, oldI) in remainingIndices.enumerated() {
                for (nj, oldJ) in remainingIndices.enumerated() {
                    newD[ni][nj] = d[oldI][oldJ]
                }
                let distToNew = max(0.0, 0.5 * (d[bestI][oldI] + d[bestJ][oldI] - dij))
                newD[ni][newCount - 1] = distToNew
                newD[newCount - 1][ni] = distToNew
            }

            var nextNodes = remainingIndices.map { activeNodes[$0] }
            nextNodes.append(joined)
            activeNodes = nextNodes
            d = newD
        }

        // 收尾：合并最后 3 个（或 2 个）节点
        if activeNodes.count == 3 {
            let d01 = d[0][1], d02 = d[0][2], d12 = d[1][2]
            var n0 = activeNodes[0]
            var n1 = activeNodes[1]
            var n2 = activeNodes[2]
            n0.branchLength = max(0.0, 0.5 * (d01 + d02 - d12))
            n1.branchLength = max(0.0, 0.5 * (d01 + d12 - d02))
            n2.branchLength = max(0.0, 0.5 * (d02 + d12 - d01))
            return PhyloNode(name: "", children: [n0, n1, n2])
        } else if activeNodes.count == 2 {
            var n0 = activeNodes[0]
            var n1 = activeNodes[1]
            n0.branchLength = max(0.0, d[0][1] / 2.0)
            n1.branchLength = max(0.0, d[0][1] / 2.0)
            return PhyloNode(name: "", children: [n0, n1])
        } else {
            return activeNodes.first ?? PhyloNode(name: "")
        }
    }

    /// Gascuel (1997) BioNJ 方差加权邻接法
    public static func buildBioNJTree(names: [String], distanceMatrix: [[Double]]) -> PhyloNode {
        var activeNodes = names.map { PhyloNode(name: $0) }
        var d = distanceMatrix
        var v = distanceMatrix // 初始方差矩阵与距离矩阵成比例

        while activeNodes.count > 3 {
            let m = activeNodes.count
            var r = [Double](repeating: 0.0, count: m)
            for i in 0..<m {
                var sum = 0.0
                for j in 0..<m where i != j {
                    sum += d[i][j]
                }
                r[i] = sum
            }

            var bestI = 0
            var bestJ = 1
            var bestQ = Double.infinity
            for i in 0..<m {
                for j in (i + 1)..<m {
                    let q = Double(m - 2) * d[i][j] - r[i] - r[j]
                    if q < bestQ {
                        bestQ = q
                        bestI = i
                        bestJ = j
                    }
                }
            }

            let dij = d[bestI][bestJ]
            let vij = v[bestI][bestJ]
            let limbI = max(0.0, 0.5 * dij + (r[bestI] - r[bestJ]) / (2.0 * Double(m - 2)))
            let limbJ = max(0.0, dij - limbI)

            var nodeI = activeNodes[bestI]
            var nodeJ = activeNodes[bestJ]
            nodeI.branchLength = limbI
            nodeJ.branchLength = limbJ
            let joined = PhyloNode(name: "", branchLength: nil, support: nil, children: [nodeI, nodeJ])

            var remainingIndices: [Int] = []
            remainingIndices.reserveCapacity(m - 2)
            for k in 0..<m where k != bestI && k != bestJ {
                remainingIndices.append(k)
            }

            let lambda: Double
            if vij <= 1e-12 {
                lambda = 0.5
            } else {
                var diffVarSum = 0.0
                for k in remainingIndices {
                    diffVarSum += (v[bestJ][k] - v[bestI][k])
                }
                let rawLambda = 0.5 + diffVarSum / (2.0 * Double(m - 2) * vij)
                lambda = min(1.0, max(0.0, rawLambda))
            }

            let newCount = remainingIndices.count + 1
            var newD = Array(repeating: Array(repeating: 0.0, count: newCount), count: newCount)
            var newV = Array(repeating: Array(repeating: 0.0, count: newCount), count: newCount)
            for (ni, oldI) in remainingIndices.enumerated() {
                for (nj, oldJ) in remainingIndices.enumerated() {
                    newD[ni][nj] = d[oldI][oldJ]
                    newV[ni][nj] = v[oldI][oldJ]
                }
                let distToNew = max(0.0, lambda * (d[bestI][oldI] - limbI) + (1.0 - lambda) * (d[bestJ][oldI] - limbJ))
                let varToNew = max(0.0, lambda * v[bestI][oldI] + (1.0 - lambda) * v[bestJ][oldI] - lambda * (1.0 - lambda) * vij)
                newD[ni][newCount - 1] = distToNew
                newD[newCount - 1][ni] = distToNew
                newV[ni][newCount - 1] = varToNew
                newV[newCount - 1][ni] = varToNew
            }

            var nextNodes = remainingIndices.map { activeNodes[$0] }
            nextNodes.append(joined)
            activeNodes = nextNodes
            d = newD
            v = newV
        }

        if activeNodes.count == 3 {
            let d01 = d[0][1], d02 = d[0][2], d12 = d[1][2]
            var n0 = activeNodes[0]
            var n1 = activeNodes[1]
            var n2 = activeNodes[2]
            n0.branchLength = max(0.0, 0.5 * (d01 + d02 - d12))
            n1.branchLength = max(0.0, 0.5 * (d01 + d12 - d02))
            n2.branchLength = max(0.0, 0.5 * (d02 + d12 - d01))
            return PhyloNode(name: "", children: [n0, n1, n2])
        } else if activeNodes.count == 2 {
            var n0 = activeNodes[0]
            var n1 = activeNodes[1]
            n0.branchLength = max(0.0, d[0][1] / 2.0)
            n1.branchLength = max(0.0, d[0][1] / 2.0)
            return PhyloNode(name: "", children: [n0, n1])
        } else {
            return activeNodes.first ?? PhyloNode(name: "")
        }
    }

    /// UPGMA（非加权组平均法，输出有根超度量树）
    public static func buildUPGMATree(names: [String], distanceMatrix: [[Double]]) -> PhyloNode {
        buildUltrametricTree(names: names, distanceMatrix: distanceMatrix, weightedByClusterSize: true)
    }

    /// WPGMA（McQuitty 加权组平均法，输出有根超度量树）
    public static func buildWPGMATree(names: [String], distanceMatrix: [[Double]]) -> PhyloNode {
        buildUltrametricTree(names: names, distanceMatrix: distanceMatrix, weightedByClusterSize: false)
    }

    private static func buildUltrametricTree(
        names: [String],
        distanceMatrix: [[Double]],
        weightedByClusterSize: Bool
    ) -> PhyloNode {
        var activeNodes = names.map { PhyloNode(name: $0) }
        var heights = [Double](repeating: 0.0, count: names.count)
        var sizes = [Int](repeating: 1, count: names.count)
        var d = distanceMatrix

        while activeNodes.count > 1 {
            let m = activeNodes.count
            var bestI = 0
            var bestJ = 1
            var bestDist = Double.infinity
            for i in 0..<m {
                for j in (i + 1)..<m {
                    if d[i][j] < bestDist {
                        bestDist = d[i][j]
                        bestI = i
                        bestJ = j
                    }
                }
            }

            let newHeight = max(bestDist / 2.0, max(heights[bestI], heights[bestJ]))
            var nodeI = activeNodes[bestI]
            var nodeJ = activeNodes[bestJ]
            nodeI.branchLength = max(0.0, newHeight - heights[bestI])
            nodeJ.branchLength = max(0.0, newHeight - heights[bestJ])
            let joined = PhyloNode(name: "", branchLength: nil, support: nil, children: [nodeI, nodeJ])
            let newSize = sizes[bestI] + sizes[bestJ]

            var remaining: [Int] = []
            remaining.reserveCapacity(m - 2)
            for k in 0..<m where k != bestI && k != bestJ {
                remaining.append(k)
            }

            let newCount = remaining.count + 1
            var newD = Array(repeating: Array(repeating: 0.0, count: newCount), count: newCount)
            for (ni, oldI) in remaining.enumerated() {
                for (nj, oldJ) in remaining.enumerated() {
                    newD[ni][nj] = d[oldI][oldJ]
                }
                let distToNew: Double
                if weightedByClusterSize {
                    distToNew = (Double(sizes[bestI]) * d[bestI][oldI] + Double(sizes[bestJ]) * d[bestJ][oldI]) / Double(newSize)
                } else {
                    distToNew = 0.5 * (d[bestI][oldI] + d[bestJ][oldI])
                }
                newD[ni][newCount - 1] = distToNew
                newD[newCount - 1][ni] = distToNew
            }

            var nextNodes = remaining.map { activeNodes[$0] }
            var nextHeights = remaining.map { heights[$0] }
            var nextSizes = remaining.map { sizes[$0] }
            nextNodes.append(joined)
            nextHeights.append(newHeight)
            nextSizes.append(newSize)

            activeNodes = nextNodes
            heights = nextHeights
            sizes = nextSizes
            d = newD
        }

        return activeNodes.first ?? PhyloNode(name: "")
    }

    /// 提取无根树规范化二分集合（排除平凡分割）
    private static func extractCanonicalSplits(
        root: PhyloNode,
        allTaxa: Set<String>,
        anchor: String
    ) -> Set<Set<String>> {
        var splits: Set<Set<String>> = []
        @discardableResult
        func collect(_ node: PhyloNode) -> Set<String> {
            if node.isLeaf {
                return [node.name]
            }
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
