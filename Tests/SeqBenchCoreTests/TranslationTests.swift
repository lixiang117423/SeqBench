import XCTest
@testable import SeqBenchCore

final class TranslationTests: XCTestCase {
    func testReverseComplementWithIUPAC() {
        XCTAssertEqual(TranslationEngine.reverseComplement("ATGC-RYSWKM"), "KMWSRY-GCAT")
        XCTAssertEqual(TranslationEngine.reverseComplement("ATGGCT"), "AGCCAT")
    }

    func testStandardAndMitochondrialTranslation() {
        // ATG(M) TGA(Stop in Table 1, W in Table 2) ATA(I in Table 1, M in Table 2) TAA(*)
        let dna = "ATGTGAAAATAA"
        XCTAssertEqual(TranslationEngine.translateString(dna, frame: 1, table: .standard), "M*K*")
        XCTAssertEqual(TranslationEngine.translateString(dna, frame: 1, table: .vertebrateMitochondrial), "MWK*")

        let dna2 = "ATGATATGA"
        XCTAssertEqual(TranslationEngine.translateString(dna2, frame: 1, table: .standard), "MI*")
        XCTAssertEqual(TranslationEngine.translateString(dna2, frame: 1, table: .vertebrateMitochondrial), "MMW")
    }

    func testSixFrameCoordinatesAndORFs() {
        let sample = SampleData.demoDNASequences()[0]
        let orfs = TranslationEngine.findORFs(sample.rawSequence, minAminoAcids: 100, bothStrands: true, table: .standard)
        XCTAssertFalse(orfs.isEmpty)
        XCTAssertEqual(orfs[0].frame, 1)
        XCTAssertEqual(orfs[0].start, 1)
        XCTAssertEqual(orfs[0].end, 360)
        XCTAssertEqual(orfs[0].aaLength, 119)

        let negRes = TranslationEngine.translate(sample.rawSequence, frame: -1, table: .standard)
        XCTAssertEqual(negRes.first?.dnaEnd, sample.length)
        XCTAssertEqual(negRes.first?.dnaStart, sample.length - 2)
    }

    func testIUPACMotifSearchBothStrands() {
        // 正链含 GAATTC，反向互补链也匹配
        let seq = "AAAAGAATTCCCCGGATCC"
        let hits = TranslationEngine.search(in: seq, query: "GARYTC", isNucleic: true, supportIUPAC: true, searchReverseComplement: true)
        XCTAssertTrue(hits.contains { $0.start == 5 && $0.end == 10 && $0.strand == 1 })
    }
}
