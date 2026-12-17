import XCTest
@testable import SeqBenchCore

final class AlignmentV2Tests: XCTestCase {
    func testIUPACConsensusAndConservedFlags() {
        // Col 0: A,A,A -> A (conserved)
        // Col 1: A,G,A -> R (variable)
        // Col 2: C,T,C -> Y (variable)
        // Col 3: A,C,T -> H (variable)
        // Col 4: G,G,- -> G (variable because of gap!)
        // Col 5: -,-,- -> - (variable)
        let seqs = [
            SequenceRecord(name: "S1", rawSequence: "AACAG-"),
            SequenceRecord(name: "S2", rawSequence: "AGTCG-"),
            SequenceRecord(name: "S3", rawSequence: "AACT--")
        ]
        let aln = AlignmentResult(name: "IUPACTest", engine: .mafftAuto, sequenceType: .dna, sequences: seqs)
        XCTAssertEqual(aln.iupacConsensus, "ARYHG-")
        XCTAssertEqual(aln.isColumnConserved, [true, false, false, false, false, false])
        XCTAssertEqual(aln.statistics.identicalColumns, 1)
        XCTAssertEqual(aln.statistics.variableColumns, 5)
    }

    func testInPlaceCodonTranslationPreservesGapsAndNames() {
        // ATG(M) GCT(A) ---(-) GAA(E) TAA(*)
        let seqs = [
            SequenceRecord(name: "Gene_1", rawSequence: "ATGGCT---GAATAA", type: .dna),
            SequenceRecord(name: "Gene_2", rawSequence: "ATGGCTGTTGAATAA", type: .dna),
            SequenceRecord(name: "Gene_3", rawSequence: "ATGGCT--TGAATAA", type: .dna)
        ]
        let dnaAln = AlignmentResult(name: "CDS", engine: .mafftAuto, sequenceType: .dna, sequences: seqs)
        let aaAln = dnaAln.translatedToProtein(frame: 1, table: .standard)

        XCTAssertEqual(aaAln.sequenceType, .protein)
        XCTAssertEqual(aaAln.alignmentLength, 5)
        XCTAssertEqual(aaAln.sequences.map(\.name), ["Gene_1", "Gene_2", "Gene_3"])
        XCTAssertEqual(aaAln.sequences[0].rawSequence, "MA-E*")
        XCTAssertEqual(aaAln.sequences[1].rawSequence, "MAVE*")
        XCTAssertEqual(aaAln.sequences[2].rawSequence, "MAXE*")
    }

    func testPairwiseMatrixCalculationAndExports() {
        let seqs = [
            SequenceRecord(name: "SeqA", rawSequence: "ATGGCT--AA"),
            SequenceRecord(name: "SeqB", rawSequence: "ATGGCT--AT"),
            SequenceRecord(name: "SeqC", rawSequence: "ATCGCT--TT")
        ]
        let aln = AlignmentResult(name: "MatTest", engine: .mafftAuto, sequenceType: .dna, sequences: seqs)
        let matrix = PairwiseMatrixCalculator.compute(for: aln)

        XCTAssertEqual(matrix.sequenceNames, ["SeqA", "SeqB", "SeqC"])
        // SeqA vs SeqB: 8 compared sites (cols 6,7 are dual gaps), 7 matches, 1 diff -> 87.5%
        XCTAssertEqual(matrix.cells[0][1].comparedSites, 8)
        XCTAssertEqual(matrix.cells[0][1].diffCount, 1)
        XCTAssertEqual(matrix.cells[0][1].identityPercent, 87.5, accuracy: 1e-6)
        XCTAssertEqual(matrix.cells[1][0].identityPercent, 87.5, accuracy: 1e-6)

        // SeqA vs SeqC: 8 compared sites, 5 matches, 3 diffs -> 62.5%
        XCTAssertEqual(matrix.cells[0][2].diffCount, 3)
        XCTAssertEqual(matrix.cells[0][2].identityPercent, 62.5, accuracy: 1e-6)

        let tsv = matrix.toTSV()
        XCTAssertTrue(tsv.contains("Sequence\tSeqA\tSeqB\tSeqC"))
        XCTAssertTrue(tsv.contains("87.50"))
        let csv = matrix.toCSV()
        XCTAssertTrue(csv.contains("Sequence,SeqA,SeqB,SeqC"))
    }

    func testUnalignedWorkspacePadding() {
        let seqs = [
            SequenceRecord(name: "Short", rawSequence: "ATGAAA"),
            SequenceRecord(name: "Long", rawSequence: "ATGAAACCCGGG")
        ]
        let ws = AlignmentResult.unalignedWorkspace(name: "RawSet", sequences: seqs)
        XCTAssertTrue(ws.isUnaligned)
        XCTAssertEqual(ws.alignmentLength, 12)
        XCTAssertEqual(ws.sequences[0].rawSequence, "ATGAAA------")
        XCTAssertEqual(ws.sequences[1].rawSequence, "ATGAAACCCGGG")
    }

    func testSeqLogoInformationContentAndFrequencies() {
        // Col 0: A,A,A,A -> 100% conserved, 2.0 bits
        // Col 1: A,A,G,G -> 50/50, H=1.0, totalBits=1.0, each 0.5 bits
        // Col 2: A,C,G,T -> uniform, H=2.0, totalBits=0.0, each freq=0.25
        // Col 3: A,-,-,- -> 1/4 occupancy, H=0, totalBits=0.25*2.0=0.5 bits, freq=0.25
        // Col 4: -,-,-,- -> empty
        let seqs = [
            SequenceRecord(name: "S1", rawSequence: "AAAA-"),
            SequenceRecord(name: "S2", rawSequence: "AAC--"),
            SequenceRecord(name: "S3", rawSequence: "AGG--"),
            SequenceRecord(name: "S4", rawSequence: "AGT--")
        ]
        let aln = AlignmentResult(name: "LogoTest", engine: .mafftAuto, sequenceType: .dna, sequences: seqs)
        XCTAssertEqual(aln.logoColumns.count, 5)

        let c0 = aln.logoColumns[0]
        XCTAssertEqual(c0.maxBits, 2.0, accuracy: 1e-6)
        XCTAssertEqual(c0.totalBits, 2.0, accuracy: 1e-6)
        XCTAssertEqual(c0.letters.count, 1)
        XCTAssertEqual(c0.letters[0].symbol, "A")
        XCTAssertEqual(c0.letters[0].bits, 2.0, accuracy: 1e-6)
        XCTAssertEqual(c0.letters[0].frequency, 1.0, accuracy: 1e-6)

        let c1 = aln.logoColumns[1]
        XCTAssertEqual(c1.totalBits, 1.0, accuracy: 1e-6)
        XCTAssertEqual(c1.letters.count, 2)
        XCTAssertEqual(c1.letters[0].bits, 0.5, accuracy: 1e-6)
        XCTAssertEqual(c1.letters[1].bits, 0.5, accuracy: 1e-6)

        let c2 = aln.logoColumns[2]
        XCTAssertEqual(c2.totalBits, 0.0, accuracy: 1e-6)
        XCTAssertEqual(c2.letters.count, 4)
        XCTAssertTrue(c2.letters.allSatisfy { abs($0.frequency - 0.25) < 1e-6 })

        let c3 = aln.logoColumns[3]
        XCTAssertEqual(c3.occupancy, 0.25, accuracy: 1e-6)
        XCTAssertEqual(c3.totalBits, 0.5, accuracy: 1e-6)
        XCTAssertEqual(c3.letters.count, 1)
        XCTAssertEqual(c3.letters[0].symbol, "A")

        let c4 = aln.logoColumns[4]
        XCTAssertEqual(c4.totalBits, 0.0, accuracy: 1e-6)
        XCTAssertTrue(c4.letters.isEmpty)

        // 蛋白最大信息量 log2(20) ≈ 4.321928
        let protSeqs = [
            SequenceRecord(name: "P1", rawSequence: "MK", type: .protein),
            SequenceRecord(name: "P2", rawSequence: "MR", type: .protein),
            SequenceRecord(name: "P3", rawSequence: "MK", type: .protein)
        ]
        let protAln = AlignmentResult(name: "ProtLogo", engine: .mafftAuto, sequenceType: .protein, sequences: protSeqs)
        XCTAssertEqual(protAln.logoColumns[0].maxBits, log2(20.0), accuracy: 1e-6)
        XCTAssertEqual(protAln.logoColumns[0].totalBits, log2(20.0), accuracy: 1e-6)
        // Col 1: K(2), R(1) -> 升序排列，R 在下，K 在顶
        XCTAssertEqual(protAln.logoColumns[1].letters.map(\.symbol), ["R", "K"])
    }

    func testBuiltInProgressiveAlignerDNAAndProtein() throws {
        let dnaSeqs = SampleData.demoDNASequences()
        let dnaAligned = try ProgressiveAligner.align(sequences: dnaSeqs, type: .dna)
        XCTAssertEqual(dnaAligned.count, dnaSeqs.count)
        let dnaLen = dnaAligned[0].length
        XCTAssertGreaterThanOrEqual(dnaLen, 360)
        XCTAssertTrue(dnaAligned.allSatisfy { $0.length == dnaLen })
        for (orig, aln) in zip(dnaSeqs, dnaAligned) {
            XCTAssertEqual(aln.name, orig.name)
            XCTAssertEqual(aln.ungappedSequence, orig.ungappedSequence)
        }

        let protSeqs = SampleData.demoProteinSequences()
        let protAligned = try ProgressiveAligner.align(sequences: protSeqs, type: .protein)
        XCTAssertEqual(protAligned.count, protSeqs.count)
        let protLen = protAligned[0].length
        XCTAssertGreaterThan(protLen, 0)
        XCTAssertTrue(protAligned.allSatisfy { $0.length == protLen })
        for (orig, aln) in zip(protSeqs, protAligned) {
            XCTAssertEqual(aln.name, orig.name)
            XCTAssertEqual(aln.ungappedSequence, orig.ungappedSequence)
        }
    }
}
