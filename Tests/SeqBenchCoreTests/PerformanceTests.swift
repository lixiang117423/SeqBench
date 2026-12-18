import Foundation
import XCTest
@testable import SeqBenchCore

final class PerformanceTests: XCTestCase {
    func testSequenceRecordCachedGapStatsAndCodableRoundTrip() throws {
        var rec = SequenceRecord(name: "Test1", rawSequence: "atg-ccg--taa")
        XCTAssertEqual(rec.rawSequence, "ATG-CCG--TAA")
        XCTAssertEqual(rec.length, 12)
        XCTAssertEqual(rec.ungappedLength, 9)
        XCTAssertTrue(rec.hasGaps)

        // 变更 rawSequence 后缓存必须同步更新
        rec.rawSequence = "ATGCCGTAA"
        XCTAssertEqual(rec.ungappedLength, 9)
        XCTAssertFalse(rec.hasGaps)

        // JSON 编解码往返保持兼容并恢复缓存
        let data = try JSONEncoder().encode(rec)
        let decoded = try JSONDecoder().decode(SequenceRecord.self, from: data)
        XCTAssertEqual(decoded.rawSequence, "ATGCCGTAA")
        XCTAssertEqual(decoded.ungappedLength, 9)
        XCTAssertFalse(decoded.hasGaps)
    }

    func testFastaDataParserMatchesStringParserOnEdgeCases() throws {
        let sample = "\u{FEFF}>Gene_1 desc with spaces\r\n  atg gct 123 \r\n---gaa.taa\n>Gene_2\rAUGGCUGAAUAA\r\n>\nACGT\n"
        let fromString = try FastaParser.parse(sample)
        let fromData = try FastaParser.parse(data: Data(sample.utf8))

        XCTAssertEqual(fromData.count, 3)
        XCTAssertEqual(fromData.map(\.name), fromString.map(\.name))
        XCTAssertEqual(fromData.map(\.description), fromString.map(\.description))
        XCTAssertEqual(fromData.map(\.rawSequence), fromString.map(\.rawSequence))
        XCTAssertEqual(fromData.map(\.ungappedLength), fromString.map(\.ungappedLength))
        XCTAssertEqual(fromData.map(\.hasGaps), fromString.map(\.hasGaps))
        XCTAssertEqual(fromData.map(\.type), fromString.map(\.type))
        XCTAssertEqual(fromData[0].rawSequence, "ATGGCT---GAA-TAA")
        XCTAssertEqual(fromData[0].ungappedLength, 12)
        XCTAssertTrue(fromData[0].hasGaps)
        XCTAssertEqual(fromData[2].name, "Sequence_3")
    }

    func testTiledStatsAndLazyLogoParityWithRaggedAndTies() {
        // Col 0: A,A,A -> conserved A, '*', 2.0 bits
        // Col 1: C,A,C -> consensus C, iupac M, ':', 2/3
        // Col 2: G,A,- -> tie G(1) vs A(1) -> ASCII smaller 'A', iupac R, occupancy 2/3
        // Col 3: T,-,(virtual -) -> ragged sequence 3 ends at col 3!
        let seqs = [
            SequenceRecord(name: "S1", rawSequence: "ACGT"),
            SequenceRecord(name: "S2", rawSequence: "AAA-"),
            SequenceRecord(name: "S3", rawSequence: "AC") // 长度更短，检验虚拟右补齐
        ]
        let aln = AlignmentResult(name: "RaggedTest", engine: .unaligned, sequenceType: .dna, sequences: seqs)
        XCTAssertEqual(aln.alignmentLength, 4)
        XCTAssertEqual(aln.consensus, "ACAT")
        XCTAssertEqual(aln.iupacConsensus, "AMRT")
        XCTAssertEqual(aln.isColumnConserved, [true, false, false, false])
        XCTAssertTrue(aln.statistics.logoColumns.isEmpty) // 默认不急切分配全量 SeqLogo

        // 按需单列与全量 SeqLogo 保持完全一致
        let lazyAll = aln.logoColumns
        XCTAssertEqual(lazyAll.count, 4)
        for col in 0..<4 {
            XCTAssertEqual(aln.logoProfile(at: col), lazyAll[col])
        }
        XCTAssertEqual(lazyAll[0].totalBits, 2.0, accuracy: 1e-6)
        XCTAssertEqual(lazyAll[3].occupancy, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(lazyAll[3].letters.map(\.symbol), ["T"])

        // 检验 Clustal 导出对虚拟右补齐序列的正确性
        let clustal = AlignmentExporter.toClustal(aln, lineWidth: 60)
        XCTAssertTrue(clustal.contains("AC-- 2"))
    }

    func testLargeVirtualPaddedUnalignedWorkspace() {
        // 500 条序列，1 条 20,000 bp + 499 条 500 bp -> 10,000,000 虚拟格，应跳过实体化尾部 '-'
        var seqs: [SequenceRecord] = []
        seqs.reserveCapacity(500)
        seqs.append(SequenceRecord(name: "LongSeq", rawSequence: String(repeating: "ACGT", count: 5_000), type: .dna))
        let shortBody = String(repeating: "ACGT", count: 125)
        for i in 1..<500 {
            seqs.append(SequenceRecord(name: "Short_\(i)", rawSequence: shortBody, type: .dna))
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let ws = AlignmentResult.unalignedWorkspace(name: "VirtualPadTest", sequences: seqs)
        let elapsed = CFAbsoluteTimeGetCurrent() - t0

        XCTAssertTrue(ws.isUnaligned)
        XCTAssertEqual(ws.alignmentLength, 20_000)
        // 确认未将 499 条短序列膨胀成 20,000 bp 字符串
        XCTAssertEqual(ws.sequences[1].length, 500)
        XCTAssertEqual(ws.logoProfile(at: 19_999).letters.map(\.symbol), ["T"])
        XCTAssertLessThan(elapsed, 2.0)
    }

    func testLargeMultiSequenceParseAndWorkspaceBenchmark() throws {
        // 构造 2,000 条 × 5,000 bp ≈ 10 MB 多序列 FASTA
        let seqCount = 2_000
        let seqLen = 5_000
        let unit = "ACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT" // 80 bp
        var seqBody = String()
        seqBody.reserveCapacity(seqLen + 100)
        for _ in 0..<(seqLen / 80) {
            seqBody.append(unit)
            seqBody.append("\n")
        }
        seqBody.append("ACGTACGTACGTACGTACGTACGTACGTACGTACGTACGT\n") // +40 = 5000 bp

        var fasta = Data()
        fasta.reserveCapacity(seqCount * (seqLen + 90))
        let bodyData = Data(seqBody.utf8)
        for i in 0..<seqCount {
            fasta.append(contentsOf: ">Seq_\(i) synthetic_gene_\(i)\n".utf8)
            fasta.append(bodyData)
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let records = try FastaParser.parse(data: fasta)
        let tParse = CFAbsoluteTimeGetCurrent() - t0

        let t1 = CFAbsoluteTimeGetCurrent()
        let ws = AlignmentResult.unalignedWorkspace(name: "Bench10MB", sequences: records)
        let tWorkspace = CFAbsoluteTimeGetCurrent() - t1

        XCTAssertEqual(records.count, seqCount)
        XCTAssertEqual(ws.alignmentLength, seqLen)
        XCTAssertEqual(ws.statistics.identicalColumns, seqLen)
        XCTAssertTrue(ws.statistics.logoColumns.isEmpty)
        XCTAssertLessThan(tParse + tWorkspace, 3.0)
    }

    func testAlignmentSearchByNameRowNumberAndMotif() {
        let seqs = [
            SequenceRecord(name: "CDRT_Ec01g000010", description: "kinase family", rawSequence: "ATGGCTGAATTCAAA"),
            SequenceRecord(name: "CDRT_Ec07g009520", description: "NLR resistance gene", rawSequence: "CCCGAATTCGGG"),
            SequenceRecord(name: "CDRT_Ec07g009530", description: "WRKY transcription factor", rawSequence: "TTTTAAAAATGCCC")
        ]
        let aln = AlignmentResult.unalignedWorkspace(name: "SearchTest", sequences: seqs)

        // 1. 忽略大小写按名称检索
        let nameHits = aln.searchByName("ec07g0095")
        XCTAssertEqual(nameHits.map(\.row), [1, 2])
        XCTAssertNil(nameHits[0].colRange)

        // 2. description 兜底检索
        let descHits = aln.searchByName("nlr")
        XCTAssertEqual(descHits.map(\.row), [1])

        // 3. #行号直跳（1-based）
        let rowJump = aln.searchByName("#2")
        XCTAssertEqual(rowJump.map(\.row), [1])

        // 4. Motif 精确列区间检索与上限控制
        let motifHits = aln.searchByMotif("gaattc")
        XCTAssertEqual(motifHits.count, 2)
        XCTAssertEqual(motifHits[0], AlignmentSearchHit(row: 0, colRange: 6..<12))
        XCTAssertEqual(motifHits[1], AlignmentSearchHit(row: 1, colRange: 3..<9))

        let cappedHits = aln.searchByMotif("A", maxHits: 3)
        XCTAssertEqual(cappedHits.count, 3)
    }
}
