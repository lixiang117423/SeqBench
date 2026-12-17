import XCTest
@testable import SeqBenchCore

final class ExternalToolsIntegrationTests: XCTestCase {
    func testRealMAFFTAndMUSCLE5AndFastTreePipeline() async throws {
        let paths = ToolDetector.autoDetectPaths()
        let statuses = ToolDetector.probeAll(paths: paths)
        let statusByName = Dictionary(uniqueKeysWithValues: statuses.map { ($0.name, $0) })

        // 故意在序列名中加入空格和括号，验证安全短 ID 映射与完整还原
        var demoSeqs = SampleData.demoDNASequences()
        demoSeqs[0].name = "Clade A (sample 1)"
        demoSeqs[6].name = "Outgroup: 01 [ref]"

        // 1. 测试真实 MAFFT
        if statusByName["MAFFT"]?.isAvailable == true {
            let alignRunner = AlignmentRunner()
            let mafftAln = try await alignRunner.run(
                sequences: demoSeqs,
                name: "MAFFT_Integration",
                engine: .mafftAuto,
                toolPaths: paths,
                threads: 2
            )
            XCTAssertEqual(mafftAln.sequences.count, demoSeqs.count)
            XCTAssertEqual(mafftAln.sequences[0].name, "Clade A (sample 1)")
            XCTAssertEqual(mafftAln.sequences[6].name, "Outgroup: 01 [ref]")
            XCTAssertGreaterThanOrEqual(mafftAln.alignmentLength, 360)
            XCTAssertTrue(mafftAln.sequences.allSatisfy { $0.length == mafftAln.alignmentLength })

            // 2. 用真实比对测试 FastTree（含模型选项）
            if statusByName["FastTree"]?.isAvailable == true {
                let treeRunner = TreeRunner()
                let tree = try await treeRunner.run(
                    alignment: mafftAln,
                    name: "FastTree_Integration",
                    method: .fastTree,
                    fastTreeModel: .gtrCat,
                    toolPaths: paths,
                    threads: 2
                )
                XCTAssertEqual(tree.root.leafCount, demoSeqs.count)
                XCTAssertTrue(tree.root.leafNames.contains("Clade A (sample 1)"))
                XCTAssertTrue(tree.root.leafNames.contains("Outgroup: 01 [ref]"))
                XCTAssertTrue(tree.newick.hasSuffix(";"))
            }

            // 2b. 测试真实 IQ-TREE 2/3（含单核版本兼容）
            if statusByName["IQ-TREE"]?.isAvailable == true {
                let treeRunner = TreeRunner()
                let iqTree = try await treeRunner.run(
                    alignment: mafftAln,
                    name: "IQTREE_Integration",
                    method: .iqtree,
                    toolPaths: paths
                )
                XCTAssertEqual(iqTree.root.leafCount, demoSeqs.count)
                XCTAssertTrue(iqTree.root.leafNames.contains("Clade A (sample 1)"))
                XCTAssertTrue(iqTree.newick.hasSuffix(";"))
            }

            // 1b. 测试 MAFFT 其他模式（G-INS-i / E-INS-i / FFT-NS-2）
            for mode in [AlignmentEngine.mafftGinsi, .mafftEinsi, .mafftFftns2] {
                let modeAln = try await alignRunner.run(
                    sequences: Array(demoSeqs.prefix(4)),
                    name: "MAFFT_\(mode.rawValue)",
                    engine: mode,
                    toolPaths: paths
                )
                XCTAssertEqual(modeAln.sequences.count, 4)
                XCTAssertTrue(modeAln.sequences.allSatisfy { $0.length == modeAln.alignmentLength })
            }
        }

        // 3. 测试真实 MUSCLE 5（PPP 与 Super5）
        if statusByName["MUSCLE"]?.isAvailable == true {
            XCTAssertEqual(statusByName["MUSCLE"]?.isMuscleV5, true)
            let alignRunner = AlignmentRunner()
            for eng in [AlignmentEngine.muscle5, .muscle5Super5] {
                let muscleAln = try await alignRunner.run(
                    sequences: Array(demoSeqs.prefix(4)),
                    name: "MUSCLE5_\(eng.rawValue)",
                    engine: eng,
                    toolPaths: paths,
                    threads: 2
                )
                XCTAssertEqual(muscleAln.sequences.count, 4)
                XCTAssertEqual(muscleAln.sequences[0].name, "Clade A (sample 1)")
                XCTAssertTrue(muscleAln.sequences.allSatisfy { $0.length == muscleAln.alignmentLength })
            }
        }

        // 4. 测试真实 Clustal Omega
        if statusByName["Clustal Omega"]?.isAvailable == true {
            let alignRunner = AlignmentRunner()
            let clustalAln = try await alignRunner.run(
                sequences: Array(demoSeqs.prefix(5)),
                name: "ClustalO_Integration",
                engine: .clustalOmega,
                toolPaths: paths,
                threads: 2
            )
            XCTAssertEqual(clustalAln.sequences.count, 5)
            XCTAssertEqual(clustalAln.sequences[0].name, "Clade A (sample 1)")
            XCTAssertTrue(clustalAln.sequences.allSatisfy { $0.length == clustalAln.alignmentLength })
        }

        // 5. 测试内嵌/本机 Kalign 4 与 RAxML-NG 2（优先使用 Resources/Engines-arm64）
        let stagedDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Engines-arm64")
        var stagedPaths = paths
        let stagedKalign = stagedDir.appendingPathComponent("kalign").path
        let stagedRaxml = stagedDir.appendingPathComponent("raxml-ng").path
        if FileManager.default.isExecutableFile(atPath: stagedKalign) {
            stagedPaths.kalignPath = stagedKalign
        }
        if FileManager.default.isExecutableFile(atPath: stagedRaxml) {
            stagedPaths.raxmlNGPath = stagedRaxml
        }

        if !stagedPaths.kalignPath.isEmpty {
            let alignRunner = AlignmentRunner()
            let kalignAln = try await alignRunner.run(
                sequences: Array(demoSeqs.prefix(5)),
                name: "Kalign_Integration",
                engine: .kalign,
                toolPaths: stagedPaths,
                threads: 2
            )
            XCTAssertEqual(kalignAln.sequences.count, 5)
            XCTAssertEqual(kalignAln.sequences[0].name, "Clade A (sample 1)")
            XCTAssertTrue(kalignAln.sequences.allSatisfy { $0.length == kalignAln.alignmentLength })

            if !stagedPaths.raxmlNGPath.isEmpty {
                let treeRunner = TreeRunner()
                let raxmlTree = try await treeRunner.run(
                    alignment: kalignAln,
                    name: "RAxML_Integration",
                    method: .raxmlNG,
                    bootstrapReplicates: 0,
                    toolPaths: stagedPaths,
                    threads: 2
                )
                XCTAssertEqual(raxmlTree.root.leafCount, 5)
                XCTAssertTrue(raxmlTree.root.leafNames.contains("Clade A (sample 1)"))
                XCTAssertTrue(raxmlTree.newick.hasSuffix(";"))
            }
        }
    }

    func testToolPathsBackwardCompatibleDecodingAndBundledFlag() throws {
        // 模拟旧版仅保存 4 个字段的 UserDefaults JSON，验证不会解码失败
        let legacyJSON = """
        {"mafftPath":"/opt/homebrew/bin/mafft","musclePath":"","fastTreePath":"","iqtreePath":""}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ToolPaths.self, from: legacyJSON)
        XCTAssertEqual(decoded.mafftPath, "/opt/homebrew/bin/mafft")
        XCTAssertEqual(decoded.clustaloPath, "")
        XCTAssertEqual(decoded.raxmlNGPath, "")
        XCTAssertEqual(decoded.threadCount, 0)
        let expectedHalf = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)
        XCTAssertEqual(ToolPaths.defaultHalfThreadCount, expectedHalf)
        XCTAssertEqual(ToolPaths.resolvedThreadCount(0), expectedHalf)
        XCTAssertEqual(ToolPaths.resolvedThreadCount(3), 3)
        XCTAssertTrue(ToolPaths.availableThreadChoices.contains(0))
        XCTAssertTrue(ToolPaths.availableThreadChoices.contains(expectedHalf))

        let bundledStatus = ToolStatus(
            name: "MAFFT",
            path: "/Applications/SeqBench.app/Contents/Resources/Engines/bin/mafft",
            isAvailable: true,
            versionText: "v7.526",
            isBundled: true
        )
        XCTAssertTrue(bundledStatus.isBundled)
    }
}
