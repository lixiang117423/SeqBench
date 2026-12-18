import Foundation
import XCTest
@testable import SeqBenchCore

final class GFF3AndGeneFamilyFigureTests: XCTestCase {
    func testGFF3StrandNormalizationAndCanonicalIsoform() throws {
        let gffText = """
        ##gff-version 3
        Chr1\tTAIR10\tgene\t1001\t2000\t.\t+\t.\tID=AT1G01010;Name=AT1G01010
        Chr1\tTAIR10\tmRNA\t1001\t2000\t.\t+\t.\tID=AT1G01010.1;Parent=AT1G01010
        Chr1\tTAIR10\tfive_prime_UTR\t1001\t1050\t.\t+\t.\tParent=AT1G01010.1
        Chr1\tTAIR10\tCDS\t1051\t1300\t.\t+\t0\tParent=AT1G01010.1
        Chr1\tTAIR10\tCDS\t1501\t1900\t.\t+\t0\tParent=AT1G01010.1
        Chr1\tTAIR10\tthree_prime_UTR\t1901\t2000\t.\t+\t.\tParent=AT1G01010.1
        Chr1\tTAIR10\tgene\t5001\t6000\t.\t-\t.\tID=AT1G02020;Name=AT1G02020
        Chr1\tTAIR10\tmRNA\t5001\t6000\t.\t-\t.\tID=AT1G02020.1;Parent=AT1G02020
        Chr1\tTAIR10\tCDS\t5701\t6000\t.\t-\t0\tParent=AT1G02020.1
        Chr1\tTAIR10\tCDS\t5001\t5200\t.\t-\t0\tParent=AT1G02020.1
        ##FASTA
        >Chr1
        ACGTACGT
        """
        let parsed = try GFF3Parser.parse(text: gffText, sourceFileName: "test.gff3")
        XCTAssertEqual(parsed.totalGenesParsed, 2)

        let plusRec = try XCTUnwrap(GFF3Parser.match(sequenceName: "AtWRKY1_AT1G01010.1", in: parsed))
        XCTAssertEqual(plusRec.geneLength, 1000)
        XCTAssertEqual(plusRec.introns.count, 1)
        XCTAssertEqual(plusRec.introns[0].start, 300) // 1300 - 1001 + 1
        XCTAssertEqual(plusRec.introns[0].end, 500)   // 1501 - 1001

        // 负链基因应转换为 5'->3' 方向：5701..6000 为 5' 第一外显子 (0..300)
        let minusRec = try XCTUnwrap(GFF3Parser.match(sequenceName: "AT1G02020", in: parsed))
        XCTAssertEqual(minusRec.strand, "-")
        XCTAssertEqual(minusRec.segments.first?.relativeStart, 0)
        XCTAssertEqual(minusRec.segments.first?.relativeEnd, 300)
        XCTAssertEqual(minusRec.segments.last?.relativeStart, 800)
        XCTAssertEqual(minusRec.segments.last?.relativeEnd, 1000)
    }

    func testGeneFamilyThreePanelSVGExport() throws {
        let root = try NewickParser.parse("((AT1G01010.1:0.12,AT1G02020.1:0.18)95:0.08,AT1G03030.1:0.25);")
        let tree = TreeResult(
            name: "WRKY_ML",
            method: .iqtree,
            root: root,
            originalRoot: root,
            newick: NewickSerializer.serialize(root),
            commandLine: "iqtree3 -B 1000",
            stderrLog: ""
        )
        let seqs = [
            SequenceRecord(name: "AT1G01010.1", rawSequence: String(repeating: "A", count: 320), type: .protein),
            SequenceRecord(name: "AT1G02020.1", rawSequence: String(repeating: "A", count: 280), type: .protein),
            SequenceRecord(name: "AT1G03030.1", rawSequence: String(repeating: "A", count: 410), type: .protein)
        ]
        let hmmer = HMMERReport(
            mode: .hmmsearch,
            hmmerVersion: "HMMER 3.4",
            hmmProfileNames: ["PF03106_WRKY.hmm"],
            thresholdSummary: "E-value <= 1e-5",
            hits: [
                HMMERDomainHit(
                    sequenceID: seqs[0].id, sequenceName: "AT1G01010.1", sequenceLength: 320,
                    hmmName: "WRKY", hmmAccession: "PF03106.21", hmmLength: 59,
                    fullSeqEValue: 1e-22, fullSeqScore: 80, domainIndex: 1, domainTotal: 1,
                    cEValue: 1e-22, iEValue: 1e-22, domainScore: 80,
                    hmmFrom: 1, hmmTo: 59, aliFrom: 120, aliTo: 178, envFrom: 118, envTo: 180, accuracy: 0.98
                )
            ],
            sequenceLengths: Dictionary(uniqueKeysWithValues: seqs.map { ($0.id.uuidString, $0.ungappedLength) }),
            commandLineSummary: "hmmsearch --domtblout ..."
        )

        var cfg = GeneFamilyFigureConfig()
        cfg.title = "Arabidopsis WRKY Family"
        let svg = GeneFamilyFigureSVGExporter.render(
            tree: tree,
            hmmerReport: hmmer,
            interProReport: nil,
            gff3Result: nil,
            sequences: seqs,
            config: cfg
        )
        XCTAssertTrue(svg.contains("<svg"))
        XCTAssertTrue(svg.contains("AT1G01010.1"))
        XCTAssertTrue(svg.contains("WRKY"))
        XCTAssertTrue(svg.contains("Phylogenetic Tree"))
        XCTAssertTrue(svg.contains("Conserved Domains (aa)"))
        XCTAssertTrue(svg.contains("Gene Structure"))
    }
}
