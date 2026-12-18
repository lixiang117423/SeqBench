import XCTest
@testable import SeqBenchCore

final class DataHealthAndProtocolTests: XCTestCase {
    func testFastaAuditAndRepairDetectsAndFixesDirtyInput() {
        let dirty = "\u{FEFF}>GeneA\r\nATG 123 GCT\r\n>GeneA\r\nATGAAA\r\n>EmptyRec\r\n\r\n"
        let report = DataHealthGateway.auditAndRepairFasta(dirty, filePath: "/data/实验 序列/test.fa")
        XCTAssertEqual(report.originalCount, 3)
        XCTAssertEqual(report.cleanedCount, 2)
        XCTAssertTrue(report.hasAutoFixes)

        let codes = Set(report.issues.map(\.code))
        XCTAssertTrue(codes.contains("UTF8_BOM"))
        XCTAssertTrue(codes.contains("CRLF_LINE_ENDINGS"))
        XCTAssertTrue(codes.contains("ILLEGAL_CHARACTERS"))
        XCTAssertTrue(codes.contains("DUPLICATE_IDS"))
        XCTAssertTrue(codes.contains("EMPTY_RECORDS"))
        XCTAssertTrue(codes.contains("PATH_NON_ASCII_OR_SPACE"))
        XCTAssertEqual(report.cleanedSequences[0].rawSequence, "ATGGCT")
        XCTAssertEqual(report.cleanedSequences[1].name, "GeneA_2")
    }

    func testGff3AuditRepairsOrphanParentsCoordinatesAndIsoformSuffix() {
        let dirtyGff = "chr1\tsrc\tCDS\t0\t120\t.\t+\t0\tParent=AT1G01010.1\n"
        let report = DataHealthGateway.auditAndRepairGff3(dirtyGff, referenceSeqNames: ["AT1G01010"])
        XCTAssertEqual(report.invalidCoordCount, 1)
        XCTAssertGreaterThanOrEqual(report.missingParentsSynthesized, 1)
        XCTAssertEqual(report.matchedIds, 1)
        XCTAssertEqual(report.strippedSuffixMatches, 1)
        XCTAssertTrue(report.cleanedGff3.contains("##gff-version 3"))
        XCTAssertTrue(report.cleanedGff3.contains("\tmRNA\t1\t120\t"))
    }

    func testBenchProtocolsPreserveTotalVolumeAndWarnOnGlycerolStarActivity() {
        let dna = "AAAAAGAATTCAAAAAGGATCCAAAAAAAGCTTAAAAA"
        let enzymes = RestrictionEngine.standardEnzymes.filter { ["EcoRI", "BamHI", "HindIII"].contains($0.name) }
        let frags = RestrictionEngine.simulateDigest(sequence: dna, selectedEnzymes: enzymes, topology: .linear)
        let digestProto = BenchProtocolGenerator.generateDigestProtocol(
            sequenceName: "pTest",
            enzymes: enzymes,
            fragments: frags,
            topology: .linear,
            totalVolumeUl: 20
        )
        let sumDigest = digestProto.lines.reduce(0.0) { $0 + $1.volumeUl }
        XCTAssertEqual(sumDigest, 20.0, accuracy: 0.11)
        XCTAssertTrue(digestProto.warnings.contains { $0.contains("glycerol") })
        XCTAssertTrue(digestProto.markdown.contains("pTest"))

        let template = "ATGCGATCGATCGATCGATCGATCGATCGATCGATCGATCGATCGATCGATCGATCGATCG"
            + String(repeating: "AGCTTAGCTAGCTGATCGAT", count: 20)
            + "CGTACGTACGTACGTACGTACGTACGTACGTACGTACGTAA"
        let params = PrimerDesignParameters(productSizeMin: 150, productSizeMax: 450, maxResults: 3)
        let pairs = PrimerDesignEngine.designPairs(template: template, params: params)
        XCTAssertFalse(pairs.isEmpty)
        let pcrProto = BenchProtocolGenerator.generatePCRProtocol(
            sequenceName: "WRKY1_CDS",
            pair: pairs[0],
            totalVolumeUl: 50
        )
        let sumPcr = pcrProto.lines.reduce(0.0) { $0 + $1.volumeUl }
        XCTAssertEqual(sumPcr, 50.0, accuracy: 0.11)
        XCTAssertTrue(pcrProto.markdown.contains("Thermal Cycling Program"))
    }
}
