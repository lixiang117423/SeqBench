import XCTest
@testable import SeqBenchCore

final class ParserTests: XCTestCase {
    func testFastaWithBOMAndCRLF() throws {
        let input = "\u{FEFF}>Seq_A synthetic gene 1\r\nATG GCT\r\nGAA TAA\r\n>Seq_B\r\nAUGGCUGAAUAA\r\n"
        let records = try FastaParser.parse(input)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].name, "Seq_A")
        XCTAssertEqual(records[0].description, "synthetic gene 1")
        XCTAssertEqual(records[0].rawSequence, "ATGGCTGAATAA")
        XCTAssertEqual(records[0].type, .dna)

        XCTAssertEqual(records[1].name, "Seq_B")
        XCTAssertEqual(records[1].type, .rna)

        let formatted = FastaParser.format(records, lineWidth: 20)
        let reparsed = try FastaParser.parse(formatted)
        XCTAssertEqual(reparsed.map(\.rawSequence), records.map(\.rawSequence))
    }

    func testPlainRawSequenceParsing() throws {
        let records = try FastaParser.parse("  atgc gtac 1234  \n")
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].name, "Untitled_1")
        XCTAssertEqual(records[0].rawSequence, "ATGCGTAC")
        XCTAssertEqual(records[0].gcContent ?? 0, 0.5, accuracy: 1e-6)
    }

    func testGenBankMultiRecordAndFeatures() throws {
        let gb = """
        LOCUS       SYNTH01                   24 bp    DNA     linear   UNK 01-JAN-2026
        DEFINITION  Synthetic test locus one.
        ACCESSION   SYNTH_ACC1
        FEATURES             Location/Qualifiers
             CDS             1..18
                             /gene="synA"
                             /product="synthetic protein A"
             misc_feature    complement(10..24)
                             /label="rev_box"
        ORIGIN
                1 atggctgaac tgaaataa ccggtt
        //
        LOCUS       SYNTH02                   12 bp    DNA     linear   UNK 01-JAN-2026
        DEFINITION  Synthetic test locus two.
        ORIGIN
                1 atgtttttttaa
        //
        """
        let records = try GenBankParser.parse(gb)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[0].name, "SYNTH_ACC1")
        XCTAssertEqual(records[0].rawSequence, "ATGGCTGAACTGAAATAACCGGTT")
        XCTAssertEqual(records[0].features.count, 2)
        XCTAssertEqual(records[0].features[0].label, "synA")
        XCTAssertEqual(records[0].features[0].start, 1)
        XCTAssertEqual(records[0].features[0].end, 18)
        XCTAssertEqual(records[0].features[0].strand, 1)
        XCTAssertEqual(records[0].features[1].strand, -1)
        XCTAssertEqual(records[0].features[1].label, "rev_box")
        XCTAssertEqual(records[1].name, "SYNTH02")
        XCTAssertEqual(records[1].rawSequence, "ATGTTTTTTTAA")
    }

    func testNewickRoundTrip() throws {
        let nwk = "(('Taxon A (1)':0.0123,Taxon_B:1.5e-3)0.952:0.045,(Taxon_C:0.03,Taxon_D:0.02)98.5/100:0.01);"
        let root = try NewickParser.parse(nwk)
        XCTAssertEqual(root.leafCount, 4)
        XCTAssertEqual(Set(root.leafNames), Set(["Taxon A (1)", "Taxon_B", "Taxon_C", "Taxon_D"]))
        XCTAssertEqual(root.children[0].support ?? 0, 0.952, accuracy: 1e-6)
        XCTAssertEqual(root.children[1].support ?? 0, 100.0, accuracy: 1e-6)

        let serialized = NewickSerializer.serialize(root)
        let reparsed = try NewickParser.parse(serialized)
        XCTAssertEqual(Set(reparsed.leafNames), Set(root.leafNames))
    }

    func testClustalExport() {
        let seqs = [
            SequenceRecord(name: "Seq1", rawSequence: "ATGGCT-AATAA"),
            SequenceRecord(name: "Seq2", rawSequence: "ATGGCTGAATAA")
        ]
        let aln = AlignmentResult(name: "Test", engine: .mafftAuto, sequenceType: .dna, sequences: seqs)
        let clustal = AlignmentExporter.toClustal(aln, lineWidth: 60)
        XCTAssertTrue(clustal.hasPrefix("CLUSTAL W"))
        XCTAssertTrue(clustal.contains("Seq1"))
        XCTAssertTrue(clustal.contains("ATGGCT-AATAA 11"))
    }

    func testSnapGeneBinaryParsingAndErrorHandling() throws {
        func appendPacket(_ data: inout Data, type: UInt8, payload: Data) {
            data.append(type)
            var beLen = UInt32(payload.count).bigEndian
            withUnsafeBytes(of: &beLen) { data.append(contentsOf: $0) }
            data.append(payload)
        }

        var binary = Data()
        // Cookie: "SnapGene" + DNA (1) + export (13) + import (13)
        var cookie = Data("SnapGene".utf8)
        cookie.append(contentsOf: [0, 1, 0, 13, 0, 13])
        appendPacket(&binary, type: 9, payload: cookie)

        // DNA sequence: flags=0x03 (Circular dsDNA) + "atggctgaataa"
        var seqPayload = Data([0x03])
        seqPayload.append(Data("atggctgaataa".utf8))
        appendPacket(&binary, type: 0, payload: seqPayload)

        // Features XML
        let featXML = """
        <?xml version="1.0"?><Features><Feature name="DemoCDS" directionality="1" type="CDS"><Segment range="1-12"/><Q name="product"><V text="demo protein"/></Q></Feature></Features>
        """
        appendPacket(&binary, type: 10, payload: Data(featXML.utf8))

        // Primers XML (with duplicate simplified binding site that must be deduplicated)
        let primerXML = """
        <?xml version="1.0"?><Primers><Primer name="P1-R" sequence="TTATTC"><BindingSite location="7-12" boundStrand="1" meltingTemperature="52"/><BindingSite simplified="1" location="7-12" boundStrand="1" meltingTemperature="52"/></Primer></Primers>
        """
        appendPacket(&binary, type: 5, payload: Data(primerXML.utf8))

        // Notes XML
        let notesXML = "<Notes><Description>&lt;html&gt;&lt;body&gt;Synthetic plasmid&lt;/body&gt;&lt;/html&gt;</Description></Notes>"
        appendPacket(&binary, type: 6, payload: Data(notesXML.utf8))

        XCTAssertTrue(SnapGeneParser.looksLikeSnapGene(binary))
        let rec = try SnapGeneParser.parse(data: binary, defaultName: "Plasmid_Demo")
        XCTAssertEqual(rec.name, "Plasmid_Demo")
        XCTAssertEqual(rec.type, .dna)
        XCTAssertEqual(rec.rawSequence, "ATGGCTGAATAA")
        XCTAssertEqual(rec.ungappedLength, 12)
        XCTAssertTrue(rec.description.contains("Circular dsDNA"))
        XCTAssertTrue(rec.description.contains("Synthetic plasmid"))
        XCTAssertEqual(rec.features.count, 2)
        XCTAssertEqual(rec.features[0].label, "DemoCDS")
        XCTAssertEqual(rec.features[0].type, "CDS")
        XCTAssertEqual(rec.features[0].start, 1)
        XCTAssertEqual(rec.features[0].end, 12)
        XCTAssertEqual(rec.features[0].strand, 1)
        XCTAssertEqual(rec.features[1].label, "P1-R")
        XCTAssertEqual(rec.features[1].type, "primer_bind")
        XCTAssertEqual(rec.features[1].start, 7)
        XCTAssertEqual(rec.features[1].end, 12)
        XCTAssertEqual(rec.features[1].strand, -1)

        // 损坏/非 SnapGene 二进制应明确报错
        XCTAssertThrowsError(try SnapGeneParser.parse(data: Data("NotSnapGeneBinaryData".utf8)))
    }
}
