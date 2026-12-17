import Foundation

/// 纯 Swift 内置渐进多序列比对器（k-mer 距离 + UPGMA 引导树 + Gotoh 仿射罚分 Profile-Profile 全局比对）
public enum ProgressiveAligner {
    private static let maxSupportedLength = 4000
    private static let gapOpen: Double = -6.0
    private static let gapExtend: Double = -1.0

    // 标准 20 种氨基酸顺序与 BLOSUM62 替换矩阵
    private static let aaOrder: [Character] = Array("ARNDCQEGHILKMFPSTWYV")
    private static let aaIndex: [Character: Int] = {
        var map: [Character: Int] = [:]
        for (i, ch) in aaOrder.enumerated() {
            map[ch] = i
        }
        return map
    }()

    private static let blosum62: [[Double]] = [
        // A   R   N   D   C   Q   E   G   H   I   L   K   M   F   P   S   T   W   Y   V
        [  4, -1, -2, -2,  0, -1, -1,  0, -2, -1, -1, -1, -1, -2, -1,  1,  0, -3, -2,  0], // A
        [ -1,  5,  0, -2, -3,  1,  0, -2,  0, -3, -2,  2, -1, -3, -2, -1, -1, -3, -2, -3], // R
        [ -2,  0,  6,  1, -3,  0,  0,  0,  1, -3, -3,  0, -2, -3, -2,  1,  0, -4, -2, -3], // N
        [ -2, -2,  1,  6, -3,  0,  2, -1, -1, -3, -4, -1, -3, -3, -1,  0, -1, -4, -3, -3], // D
        [  0, -3, -3, -3,  9, -3, -4, -3, -3, -1, -1, -3, -1, -2, -3, -1, -1, -2, -2, -1], // C
        [ -1,  1,  0,  0, -3,  5,  2, -2,  0, -3, -2,  1,  0, -3, -1,  0, -1, -2, -1, -2], // Q
        [ -1,  0,  0,  2, -4,  2,  5, -2,  0, -3, -3,  1, -2, -3, -1,  0, -1, -3, -2, -2], // E
        [  0, -2,  0, -1, -3, -2, -2,  6, -2, -4, -4, -2, -3, -3, -2,  0, -2, -2, -3, -3], // G
        [ -2,  0,  1, -1, -3,  0,  0, -2,  8, -3, -3, -1, -2, -1, -2, -1, -2, -2,  2, -3], // H
        [ -1, -3, -3, -3, -1, -3, -3, -4, -3,  4,  2, -3,  1,  0, -3, -2, -1, -3, -1,  3], // I
        [ -1, -2, -3, -4, -1, -2, -3, -4, -3,  2,  4, -2,  2,  0, -3, -2, -1, -2, -1,  1], // L
        [ -1,  2,  0, -1, -3,  1,  1, -2, -1, -3, -2,  5, -1, -3, -1,  0, -1, -3, -2, -2], // K
        [ -1, -1, -2, -3, -1,  0, -2, -3, -2,  1,  2, -1,  5,  0, -2, -1, -1, -1, -1,  1], // M
        [ -2, -3, -3, -3, -2, -3, -3, -3, -1,  0,  0, -3,  0,  6, -4, -2, -2,  1,  3, -1], // F
        [ -1, -2, -2, -1, -3, -1, -1, -2, -2, -3, -3, -1, -2, -4,  7, -1, -1, -4, -3, -2], // P
        [  1, -1,  1,  0, -1,  0,  0,  0, -1, -2, -2,  0, -1, -2, -1,  4,  1, -3, -2, -2], // S
        [  0, -1,  0, -1, -1, -1, -1, -2, -2, -1, -1, -1, -1, -2, -1,  1,  5, -2, -2,  0], // T
        [ -3, -3, -4, -4, -2, -2, -3, -2, -2, -3, -2, -3, -1,  1, -4, -3, -2, 11,  2, -3], // W
        [ -2, -2, -2, -3, -2, -1, -2, -3,  2, -1, -1, -2, -1,  3, -3, -2, -2,  2,  7, -1], // Y
        [  0, -3, -3, -3, -1, -2, -2, -3, -3,  3,  1, -2,  1, -1, -2, -2,  0, -3, -1,  4]  // V
    ]

    private indirect enum GuideNode {
        case leaf(Int)
        case branch(GuideNode, GuideNode)
    }

    private struct Profile {
        var rows: [(origIndex: Int, chars: [Character])]
        var length: Int { rows.first?.chars.count ?? 0 }
    }

    public static func align(
        sequences: [SequenceRecord],
        type: SequenceType,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) throws -> [SequenceRecord] {
        guard sequences.count >= 2 else {
            throw AlignmentRunnerError.insufficientSequences
        }

        let ungapped: [[Character]] = sequences.map { Array($0.ungappedSequence.uppercased()) }
        let maxLen = ungapped.map(\.count).max() ?? 0
        guard maxLen > 0 else {
            throw AlignmentRunnerError.invalidOutput("All input sequences are empty.")
        }
        guard maxLen <= maxSupportedLength else {
            throw AlignmentRunnerError.invalidOutput(
                "Built-in Progressive Aligner supports sequences up to \(maxSupportedLength) residues (found \(maxLen)). Please use MAFFT, MUSCLE 5, or Clustal Omega for longer sequences."
            )
        }

        onProgress?("Computing k-mer distance matrix for \(sequences.count) sequences...")
        let dist = computeKmerDistanceMatrix(ungapped: ungapped, isNucleic: type.isNucleic)

        onProgress?("Building UPGMA guide tree...")
        let guide = buildUPGMAGuideTree(count: sequences.count, distanceMatrix: dist)

        var step = 0
        let totalSteps = sequences.count - 1
        let merged = alignGuideNode(guide, ungapped: ungapped, isNucleic: type.isNucleic) {
            step += 1
            onProgress?("Progressive profile alignment: \(step) / \(totalSteps)")
        }

        // 按输入顺序还原序列
        var alignedByIndex: [Int: String] = [:]
        for row in merged.rows {
            alignedByIndex[row.origIndex] = String(row.chars)
        }

        let expectedLen = merged.length
        var restored: [SequenceRecord] = []
        restored.reserveCapacity(sequences.count)
        for (idx, orig) in sequences.enumerated() {
            guard let alignedSeq = alignedByIndex[idx], alignedSeq.count == expectedLen else {
                throw AlignmentRunnerError.invalidOutput("Progressive alignment produced inconsistent length for \(orig.name).")
            }
            restored.append(SequenceRecord(
                id: orig.id,
                name: orig.name,
                description: orig.description,
                rawSequence: alignedSeq,
                type: orig.type,
                features: orig.features
            ))
        }
        return restored
    }

    // MARK: - k-mer 距离与 UPGMA 引导树

    private static func computeKmerDistanceMatrix(ungapped: [[Character]], isNucleic: Bool) -> [[Double]] {
        let n = ungapped.count
        let k = isNucleic ? 4 : 2
        let kmerSets: [Set<String>] = ungapped.map { chars in
            guard chars.count >= k else { return [] }
            var set = Set<String>()
            set.reserveCapacity(chars.count - k + 1)
            for i in 0...(chars.count - k) {
                set.insert(String(chars[i..<(i + k)]))
            }
            return set
        }

        var dist = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                let d: Double
                let minSize = min(kmerSets[i].count, kmerSets[j].count)
                if minSize > 0 {
                    let shared = kmerSets[i].intersection(kmerSets[j]).count
                    d = 1.0 - Double(shared) / Double(minSize)
                } else {
                    let maxL = max(1, max(ungapped[i].count, ungapped[j].count))
                    d = Double(abs(ungapped[i].count - ungapped[j].count)) / Double(maxL)
                }
                dist[i][j] = d
                dist[j][i] = d
            }
        }
        return dist
    }

    private static func buildUPGMAGuideTree(count: Int, distanceMatrix: [[Double]]) -> GuideNode {
        var nodes: [GuideNode] = (0..<count).map { .leaf($0) }
        var sizes: [Int] = Array(repeating: 1, count: count)
        var d = distanceMatrix

        while nodes.count > 1 {
            let m = nodes.count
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

            let mergedNode: GuideNode = .branch(nodes[bestI], nodes[bestJ])
            let mergedSize = sizes[bestI] + sizes[bestJ]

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
                let avg = (Double(sizes[bestI]) * d[bestI][oldI] + Double(sizes[bestJ]) * d[bestJ][oldI]) / Double(mergedSize)
                newD[ni][newCount - 1] = avg
                newD[newCount - 1][ni] = avg
            }

            var nextNodes = remaining.map { nodes[$0] }
            var nextSizes = remaining.map { sizes[$0] }
            nextNodes.append(mergedNode)
            nextSizes.append(mergedSize)
            nodes = nextNodes
            sizes = nextSizes
            d = newD
        }

        return nodes[0]
    }

    // MARK: - Gotoh 仿射罚分 Profile-Profile 全局比对

    private static func alignGuideNode(
        _ node: GuideNode,
        ungapped: [[Character]],
        isNucleic: Bool,
        onMerge: () -> Void
    ) -> Profile {
        switch node {
        case .leaf(let idx):
            return Profile(rows: [(origIndex: idx, chars: ungapped[idx])])
        case .branch(let left, let right):
            let pA = alignGuideNode(left, ungapped: ungapped, isNucleic: isNucleic, onMerge: onMerge)
            let pB = alignGuideNode(right, ungapped: ungapped, isNucleic: isNucleic, onMerge: onMerge)
            onMerge()
            return alignProfiles(pA, pB, isNucleic: isNucleic)
        }
    }

    private static func columnFrequencies(_ profile: Profile) -> [[(Character, Double)]] {
        let cols = profile.length
        let nRows = Double(profile.rows.count)
        var result: [[(Character, Double)]] = []
        result.reserveCapacity(cols)
        for c in 0..<cols {
            var counts: [Character: Int] = [:]
            for r in profile.rows {
                let ch = r.chars[c]
                if ch != "-" {
                    counts[ch, default: 0] += 1
                }
            }
            let freqs = counts.map { ($0.key, Double($0.value) / nRows) }
            result.append(freqs)
        }
        return result
    }

    private static func pairScore(_ a: Character, _ b: Character, isNucleic: Bool) -> Double {
        if isNucleic {
            let na: Character = (a == "U") ? "T" : a
            let nb: Character = (b == "U") ? "T" : b
            if na == nb { return 2.0 }
            if (na == "A" && nb == "G") || (na == "G" && nb == "A") ||
               (na == "C" && nb == "T") || (na == "T" && nb == "C") {
                return -0.5
            }
            return -1.5
        } else {
            if let ia = aaIndex[a], let ib = aaIndex[b] {
                return blosum62[ia][ib]
            }
            return (a == b) ? 2.0 : -1.0
        }
    }

    private static func alignProfiles(_ pA: Profile, _ pB: Profile, isNucleic: Bool) -> Profile {
        let m = pA.length
        let n = pB.length
        let stride = n + 1
        let total = (m + 1) * stride
        let negInf = -1e15

        let freqA = columnFrequencies(pA)
        let freqB = columnFrequencies(pB)

        var M = [Double](repeating: negInf, count: total)
        var Ix = [Double](repeating: negInf, count: total) // 消耗 A，B 插入缺口
        var Iy = [Double](repeating: negInf, count: total) // 消耗 B，A 插入缺口

        // 回溯编码：高 2 位表来源状态（0=M, 1=Ix, 2=Iy）
        var traceM = [UInt8](repeating: 0, count: total)
        var traceIx = [UInt8](repeating: 0, count: total)
        var traceIy = [UInt8](repeating: 0, count: total)

        M[0] = 0.0
        for i in 1...m {
            let idx = i * stride
            Ix[idx] = gapOpen + Double(i - 1) * gapExtend
            traceIx[idx] = (i == 1) ? 0 : 1
        }
        for j in 1...n {
            Iy[j] = gapOpen + Double(j - 1) * gapExtend
            traceIy[j] = (j == 1) ? 0 : 2
        }

        for i in 1...m {
            let fa = freqA[i - 1]
            let rowOffset = i * stride
            let prevRowOffset = (i - 1) * stride
            for j in 1...n {
                let fb = freqB[j - 1]
                var matchScore = 0.0
                for (ca, wa) in fa {
                    for (cb, wb) in fb {
                        matchScore += wa * wb * pairScore(ca, cb, isNucleic: isNucleic)
                    }
                }

                let idx = rowOffset + j
                let diagIdx = prevRowOffset + (j - 1)
                let upIdx = prevRowOffset + j
                let leftIdx = rowOffset + (j - 1)

                // M[i, j]
                var bestM = M[diagIdx]
                var srcM: UInt8 = 0
                if Ix[diagIdx] > bestM { bestM = Ix[diagIdx]; srcM = 1 }
                if Iy[diagIdx] > bestM { bestM = Iy[diagIdx]; srcM = 2 }
                M[idx] = bestM + matchScore
                traceM[idx] = srcM

                // Ix[i, j]（来自上方）
                let fromMUp = M[upIdx] + gapOpen
                let fromIxUp = Ix[upIdx] + gapExtend
                let fromIyUp = Iy[upIdx] + gapOpen
                if fromIxUp >= fromMUp && fromIxUp >= fromIyUp {
                    Ix[idx] = fromIxUp
                    traceIx[idx] = 1
                } else if fromMUp >= fromIyUp {
                    Ix[idx] = fromMUp
                    traceIx[idx] = 0
                } else {
                    Ix[idx] = fromIyUp
                    traceIx[idx] = 2
                }

                // Iy[i, j]（来自左方）
                let fromMLeft = M[leftIdx] + gapOpen
                let fromIyLeft = Iy[leftIdx] + gapExtend
                let fromIxLeft = Ix[leftIdx] + gapOpen
                if fromIyLeft >= fromMLeft && fromIyLeft >= fromIxLeft {
                    Iy[idx] = fromIyLeft
                    traceIy[idx] = 2
                } else if fromMLeft >= fromIxLeft {
                    Iy[idx] = fromMLeft
                    traceIy[idx] = 0
                } else {
                    Iy[idx] = fromIxLeft
                    traceIy[idx] = 1
                }
            }
        }

        // 选择终点最优状态
        let endIdx = m * stride + n
        var state: UInt8 = 0
        var bestEnd = M[endIdx]
        if Ix[endIdx] > bestEnd { bestEnd = Ix[endIdx]; state = 1 }
        if Iy[endIdx] > bestEnd { state = 2 }

        // 回溯操作序列：0=对齐(i-1, j-1), 1=仅消耗A(B插'-'), 2=仅消耗B(A插'-')
        var ops: [UInt8] = []
        ops.reserveCapacity(m + n)
        var i = m
        var j = n
        while i > 0 || j > 0 {
            let idx = i * stride + j
            if i == 0 {
                ops.append(2)
                j -= 1
            } else if j == 0 {
                ops.append(1)
                i -= 1
            } else if state == 0 {
                let prev = traceM[idx]
                ops.append(0)
                i -= 1
                j -= 1
                state = prev
            } else if state == 1 {
                let prev = traceIx[idx]
                ops.append(1)
                i -= 1
                state = prev
            } else {
                let prev = traceIy[idx]
                ops.append(2)
                j -= 1
                state = prev
            }
        }
        ops.reverse()

        let outLen = ops.count
        var mergedRows: [(origIndex: Int, chars: [Character])] = []
        mergedRows.reserveCapacity(pA.rows.count + pB.rows.count)

        for r in pA.rows {
            var out: [Character] = []
            out.reserveCapacity(outLen)
            var ci = 0
            for op in ops {
                if op == 0 || op == 1 {
                    out.append(r.chars[ci])
                    ci += 1
                } else {
                    out.append("-")
                }
            }
            mergedRows.append((origIndex: r.origIndex, chars: out))
        }

        for r in pB.rows {
            var out: [Character] = []
            out.reserveCapacity(outLen)
            var cj = 0
            for op in ops {
                if op == 0 || op == 2 {
                    out.append(r.chars[cj])
                    cj += 1
                } else {
                    out.append("-")
                }
            }
            mergedRows.append((origIndex: r.origIndex, chars: out))
        }

        return Profile(rows: mergedRows)
    }
}
