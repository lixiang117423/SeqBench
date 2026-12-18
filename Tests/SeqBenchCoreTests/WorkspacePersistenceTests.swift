import XCTest
@testable import SeqBenchCore

final class WorkspacePersistenceTests: XCTestCase {

    func testWorkspaceSnapshotCompressedArchiveRoundTrip() throws {
        let feat = SequenceFeature(
            type: "primer_bind",
            label: "GeneA_F1",
            start: 1,
            end: 20,
            strand: 1,
            qualifiers: ["tm": "60.2°C"]
        )
        let seq1 = SequenceRecord(
            name: "GeneA_CDS",
            description: "Linear CDS",
            rawSequence: "ATGGCTAGCAAAGGAGAAGAACTTTTCACTGGAGTTGTCCCAATTCTTGTTGAATTAGAT",
            type: .dna,
            features: [feat]
        )
        let seq2 = SequenceRecord(
            name: "GeneB_CDS",
            description: "Linear CDS",
            rawSequence: "ATGGCTAGCAAAGGAGAAGAACTTTTCACTGGAGTTGTCCCAATTCTTGTTGAATTAGAC",
            type: .dna
        )
        let aln = AlignmentResult(
            name: "GeneAB_Aligned",
            engine: .builtInProgressive,
            sequenceType: .dna,
            sequences: [seq1, seq2],
            commandLine: "built-in"
        )
        let root = PhyloNode(name: "", branchLength: nil, support: nil, children: [
            PhyloNode(name: "GeneA_CDS", branchLength: 0.02),
            PhyloNode(name: "GeneB_CDS", branchLength: 0.03)
        ])
        let tree = TreeResult(
            name: "GeneAB_Tree",
            method: .nj,
            sourceAlignmentID: aln.id,
            root: root,
            originalRoot: root,
            newick: NewickSerializer.serialize(root)
        )

        let snapshot = WorkspaceSnapshot(
            workspaceName: "TestProject",
            sequences: [seq1, seq2],
            alignments: [aln],
            trees: [tree],
            selection: .alignment(aln.id),
            activeAlignmentTabRaw: "Properties",
            alignmentDisplayFrame: 1,
            alignmentGeneticCode: .standard,
            openedFileMap: ["/tmp/fake/genes.fa": .alignment(aln.id)]
        )

        XCTAssertFalse(snapshot.isEmpty)

        // 1. 内存压缩与无损回环验证
        let encoded = try WorkspaceArchiveCodec.encode(snapshot)
        XCTAssertTrue(encoded.starts(with: Data("SQBW01\n".utf8)))

        let decoded = try WorkspaceArchiveCodec.decode(encoded)
        XCTAssertEqual(decoded.schemaVersion, WorkspaceSnapshot.currentSchemaVersion)
        XCTAssertEqual(decoded.workspaceName, "TestProject")
        XCTAssertEqual(decoded.sequences.count, 2)
        XCTAssertEqual(decoded.sequences[0].features.count, 1)
        XCTAssertEqual(decoded.sequences[0].features[0].label, "GeneA_F1")
        XCTAssertEqual(decoded.alignments.count, 1)
        XCTAssertEqual(decoded.alignments[0].id, aln.id)
        XCTAssertEqual(decoded.alignments[0].sequences.count, 2)
        XCTAssertEqual(decoded.trees.count, 1)
        XCTAssertEqual(decoded.trees[0].sourceAlignmentID, aln.id)
        XCTAssertEqual(decoded.selection, WorkspaceSelectionSnapshot.alignment(aln.id))
        XCTAssertEqual(decoded.activeAlignmentTabRaw, "Properties")
        XCTAssertEqual(decoded.alignmentDisplayFrame, 1)
        XCTAssertEqual(decoded.openedFileMap["/tmp/fake/genes.fa"], WorkspaceSelectionSnapshot.alignment(aln.id))

        // 2. 磁盘原子读写验证（写入 ~/tmp/seqbench/，绝不碰 /tmp）
        let testDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("tmp/seqbench/workspace_tests", isDirectory: true)
        let testFile = testDir.appendingPathComponent("roundtrip_test.seqbench")
        try WorkspaceArchiveCodec.save(snapshot, to: testFile)

        let reloaded = try WorkspaceArchiveCodec.load(from: testFile)
        XCTAssertEqual(reloaded.workspaceName, "TestProject")
        XCTAssertEqual(reloaded.sequences.map(\.rawSequence), [seq1.rawSequence, seq2.rawSequence])
        XCTAssertEqual(reloaded.alignments[0].name, "GeneAB_Aligned")
    }

    func testWorkspaceArchiveCodecPlainJSONFallbackAndEmptyState() throws {
        let empty = WorkspaceSnapshot()
        XCTAssertTrue(empty.isEmpty)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let rawJSON = try encoder.encode(empty)

        let decoded = try WorkspaceArchiveCodec.decode(rawJSON)
        XCTAssertTrue(decoded.isEmpty)
        XCTAssertEqual(decoded.selection, .welcome)
    }
}
