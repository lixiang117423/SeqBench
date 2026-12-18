import Foundation
import XCTest
@testable import SeqBenchCore

final class HMMERTests: XCTestCase {
    func testParseDomtbloutBothModes() {
        let seqA = SequenceRecord(name: "AtWRKY1", rawSequence: String(repeating: "A", count: 420), type: .protein)
        let idMap = ["seq_0": seqA]

        // hmmsearch: target = sequence (seq_0), query = HMM (WRKY)
        let searchLine = """
        # comment header
        seq_0 - 420 WRKY PF03106.21 59 1.2e-25 89.4 0.1 1 2 2.4e-26 2.4e-26 88.2 0.1 1 58 201 258 201 259 0.98 WRKY DNA-binding domain
        """
        let searchHits = HMMERRunner.parseDomtblout(searchLine, mode: .hmmsearch, idToRecord: idMap)
        XCTAssertEqual(searchHits.count, 1)
        XCTAssertEqual(searchHits[0].sequenceName, "AtWRKY1")
        XCTAssertEqual(searchHits[0].sequenceID, seqA.id)
        XCTAssertEqual(searchHits[0].hmmName, "WRKY")
        XCTAssertEqual(searchHits[0].hmmAccession, "PF03106.21")
        XCTAssertEqual(searchHits[0].envFrom, 201)
        XCTAssertEqual(searchHits[0].envTo, 259)

        // hmmscan: target = HMM (WRKY), query = sequence (seq_0)
        let scanLine = """
        WRKY PF03106.21 59 seq_0 - 420 1.2e-25 89.4 0.1 1 1 2.4e-26 2.4e-26 88.2 0.1 1 58 201 258 201 259 0.98 WRKY DNA-binding domain
        """
        let scanHits = HMMERRunner.parseDomtblout(scanLine, mode: .hmmscan, idToRecord: idMap)
        XCTAssertEqual(scanHits.count, 1)
        XCTAssertEqual(scanHits[0].sequenceName, "AtWRKY1")
        XCTAssertEqual(scanHits[0].hmmName, "WRKY")
        XCTAssertEqual(scanHits[0].hmmAccession, "PF03106.21")
    }

    func testRealLocalHMMERWRKYSearch() async throws {
        let paths = ToolDetector.autoDetectPaths()
        let hmmsearch = paths.hmmerExecutablePath(for: "hmmsearch")
        try XCTSkipIf(hmmsearch.isEmpty, "hmmsearch not installed locally")

        let profilePath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/HMMProfiles/PF03106_WRKY.hmm").path
        try XCTSkipIf(!FileManager.default.fileExists(atPath: profilePath), "PF03106_WRKY.hmm not found")

        // 含标准双 WRKY 保守基序的典型植物 WRKY 蛋白序列片段
        let wrkySeq = SequenceRecord(
            name: "Demo_WRKY1",
            rawSequence: "MSSTTTDDGYNWRKYGQKQVKGSENPRSYYKCTYPNCPTKKKVERSLDGQITEIIYKGTHNHPKPQ" +
                         "SSSSSSSSSSDDGYNWRKYGQKHVKGSEFPRSYYKCTHPNCEVKKLFERSHDGQITDIIYKGAHNHPKPP",
            type: .protein
        )
        let nonWrky = SequenceRecord(
            name: "Demo_Control",
            rawSequence: "MKTLLLTLVVVTIVCLDLGYTQLKNDVSVKAVTGGVSLKDAVQALRKAGVTVEIVGG",
            type: .protein
        )

        let req = HMMERRequest(
            mode: .hmmsearch,
            hmmProfilePaths: [profilePath],
            thresholdMode: .evalue,
            domainIEvalueCutoff: 1e-4,
            threads: 2,
            hmmerBinDir: paths.hmmerBinDir
        )
        let report = try await HMMERRunner.run(sequences: [wrkySeq, nonWrky], request: req)
        XCTAssertEqual(report.matchedSequenceCount, 1)
        XCTAssertEqual(report.hits.count, 2, "Double-WRKY protein should yield 2 WRKY domain hits")
        XCTAssertTrue(report.hits.allSatisfy { $0.hmmName == "WRKY" && $0.sequenceName == "Demo_WRKY1" })

        let tsv = report.toTSV()
        XCTAssertTrue(tsv.contains("Demo_WRKY1"))
        XCTAssertTrue(tsv.contains("PF03106"))

        let features = report.toSequenceFeatures(for: wrkySeq.id)
        XCTAssertEqual(features.count, 2)
    }
}
