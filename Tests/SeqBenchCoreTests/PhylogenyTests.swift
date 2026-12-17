import XCTest
@testable import SeqBenchCore

final class PhylogenyTests: XCTestCase {
    private func makeAlignedSample() -> AlignmentResult {
        // 构造等长 3 分支 DNA 比对用于确定性建树测试
        let base = SampleData.demoDNASequences().filter { $0.length == 360 || $0.length == 357 }
        // 统一补齐长度以便直接测试 NJ 与树操作
        let maxLen = base.map(\.length).max() ?? 360
        let padded = base.map { rec -> SequenceRecord in
            let padCount = max(0, maxLen - rec.length)
            return SequenceRecord(
                name: rec.name,
                rawSequence: rec.rawSequence + String(repeating: "-", count: padCount),
                type: .dna
            )
        }
        return AlignmentResult(name: "TestAln", engine: .mafftAuto, sequenceType: .dna, sequences: padded)
    }

    func testNJTreeAndBootstrapAndOperations() throws {
        let aln = makeAlignedSample()
        let treeP = try NeighborJoining.buildTree(alignment: aln, model: .pDistance, bootstrapReplicates: 50, seed: 42)
        XCTAssertEqual(treeP.leafCount, aln.sequences.count)

        let treeK2P = try NeighborJoining.buildTree(alignment: aln, model: .kimura2P, bootstrapReplicates: 20, seed: 42)
        XCTAssertEqual(treeK2P.leafCount, aln.sequences.count)

        // 验证至少存在内部支持率且落在 [0, 100]
        var supports: [Double] = []
        func collectSup(_ n: PhyloNode) {
            if let s = n.support { supports.append(s) }
            n.children.forEach(collectSup)
        }
        collectSup(treeP)
        XCTAssertFalse(supports.isEmpty)
        XCTAssertTrue(supports.allSatisfy { $0 >= 0.0 && $0 <= 100.0 })

        // 验证中点定根保持叶数与总枝长守恒
        let originalTotal = treeP.totalBranchLength
        let midRooted = TreeOperations.midpointRoot(treeP)
        XCTAssertEqual(midRooted.leafCount, treeP.leafCount)
        XCTAssertEqual(midRooted.totalBranchLength, originalTotal, accuracy: 1e-4)

        // 验证指定外群重定根将目标叶节点直接置于根下
        func findFirstLeaf(_ n: PhyloNode) -> PhyloNode? {
            if n.isLeaf { return n }
            for c in n.children {
                if let f = findFirstLeaf(c) { return f }
            }
            return nil
        }
        let targetLeaf = try XCTUnwrap(findFirstLeaf(midRooted))
        let outgroupRooted = TreeOperations.reroot(root: midRooted, outgroupNodeID: targetLeaf.id)
        XCTAssertEqual(outgroupRooted.leafCount, midRooted.leafCount)
        XCTAssertTrue(outgroupRooted.children.contains { $0.id == targetLeaf.id })
    }

    func testTreeVectorSVGAndPDFAndPNGExport() throws {
        let nwk = "((A:0.05,B:0.06)95:0.04,(C:0.03,D:0.02)88:0.05);"
        let root = try NewickParser.parse(nwk)

        var rectOpts = TreeRenderOptions()
        rectOpts.layoutMode = .rectangular
        let svgRect = TreeExporter.toSVG(root: root, options: rectOpts)
        XCTAssertTrue(svgRect.contains("<svg"))
        XCTAssertTrue(svgRect.contains("</svg>"))
        XCTAssertTrue(svgRect.contains(">A<"))

        let pdfData = TreeExporter.toPDFData(root: root, options: rectOpts)
        XCTAssertGreaterThan(pdfData.count, 200)
        let pdfHeader = String(data: pdfData.prefix(5), encoding: .ascii)
        XCTAssertEqual(pdfHeader, "%PDF-")

        var circOpts = TreeRenderOptions()
        circOpts.layoutMode = .circular
        let svgCirc = TreeExporter.toSVG(root: root, options: circOpts)
        XCTAssertTrue(svgCirc.contains("<path"))
        let pngData = try XCTUnwrap(TreeExporter.toPNGData(root: root, options: circOpts, scale: 1.5))
        XCTAssertGreaterThan(pngData.count, 200)
    }

    func testBioNJUPGMAWPGMAAndDistanceModels() throws {
        let aln = makeAlignedSample()

        // 验证全部 6 种距离模型均可正常计算非负对称距离矩阵
        let matrices = aln.sequences.map { Array($0.rawSequence) }
        let cols = Array(0..<aln.alignmentLength)
        for model in DistanceModel.allCases {
            let d = NeighborJoining.computeDistanceMatrix(matrices: matrices, columns: cols, model: model)
            XCTAssertEqual(d.count, aln.sequences.count)
            for i in 0..<d.count {
                XCTAssertEqual(d[i][i], 0.0, accuracy: 1e-12)
                for j in 0..<d.count {
                    XCTAssertGreaterThanOrEqual(d[i][j], 0.0)
                    XCTAssertEqual(d[i][j], d[j][i], accuracy: 1e-12)
                }
            }
        }

        // BioNJ + TN93 + Bootstrap
        let bionj = try NeighborJoining.buildDistanceTree(
            alignment: aln,
            method: .bionj,
            model: .tamuraNei,
            bootstrapReplicates: 30,
            seed: 42
        )
        XCTAssertEqual(bionj.leafCount, aln.sequences.count)

        // UPGMA + JC69：验证超度量性质（所有叶到根距离相等）
        let upgma = try NeighborJoining.buildDistanceTree(
            alignment: aln,
            method: .upgma,
            model: .jukesCantor,
            bootstrapReplicates: 30,
            seed: 42
        )
        XCTAssertEqual(upgma.leafCount, aln.sequences.count)
        var rootToLeafDists: [Double] = []
        func collectLeafDists(_ node: PhyloNode, acc: Double) {
            let d = acc + (node.branchLength ?? 0.0)
            if node.isLeaf {
                rootToLeafDists.append(d)
            } else {
                node.children.forEach { collectLeafDists($0, acc: d) }
            }
        }
        collectLeafDists(upgma, acc: 0.0)
        XCTAssertEqual(rootToLeafDists.count, aln.sequences.count)
        if let first = rootToLeafDists.first {
            for dist in rootToLeafDists {
                XCTAssertEqual(dist, first, accuracy: 1e-5)
            }
        }

        // WPGMA + Kimura Protein（对蛋白样本）
        let protRaw = SampleData.demoProteinSequences()
        let protAligned = try ProgressiveAligner.align(sequences: protRaw, type: .protein)
        let protAln = AlignmentResult(name: "ProtAln", engine: .builtInProgressive, sequenceType: .protein, sequences: protAligned)
        let wpgma = try NeighborJoining.buildDistanceTree(
            alignment: protAln,
            method: .wpgma,
            model: .kimuraProtein,
            bootstrapReplicates: 20,
            seed: 42
        )
        XCTAssertEqual(wpgma.leafCount, protRaw.count)
    }

    func testMaximumParsimonyWithBootstrap() throws {
        let aln = makeAlignedSample()
        let mpTree = try MaximumParsimony.buildTree(alignment: aln, bootstrapReplicates: 30, seed: 42)
        XCTAssertEqual(mpTree.leafCount, aln.sequences.count)
        XCTAssertGreaterThan(mpTree.totalBranchLength, 0.0)

        var supports: [Double] = []
        func collectSup(_ n: PhyloNode) {
            if let s = n.support { supports.append(s) }
            n.children.forEach(collectSup)
        }
        collectSup(mpTree)
        XCTAssertFalse(supports.isEmpty)
        XCTAssertTrue(supports.allSatisfy { $0 >= 0.0 && $0 <= 100.0 })
    }
}
