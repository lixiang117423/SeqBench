import Foundation
import XCTest
@testable import SeqBenchCore

final class ProvenanceTests: XCTestCase {
    func testMethodsAndProvenanceGeneration() throws {
        let events = [
            ProvenanceEvent(
                category: .alignment,
                toolName: "MAFFT (L-INS-i)",
                toolVersion: "v7.526",
                parameters: ["threads": "5"],
                inputSummary: "72 protein sequences",
                outputSummary: "642 aligned columns",
                citationKeys: ["mafft"]
            ),
            ProvenanceEvent(
                category: .phylogeny,
                toolName: "IQ-TREE 3",
                toolVersion: "3.1.4",
                parameters: ["model": "JTT+G4", "bootstrap": "1000"],
                inputSummary: "72 aligned taxa",
                outputSummary: "ML tree (72 leaves)",
                citationKeys: ["iqtree"]
            ),
            ProvenanceEvent(
                category: .hmmer,
                toolName: "HMMER (hmmsearch)",
                toolVersion: "HMMER 3.4",
                parameters: ["profiles": "PF03106_WRKY.hmm", "threshold": "E-value <= 1e-5"],
                inputSummary: "72 sequences",
                outputSummary: "85 domain hits across 72 sequences",
                citationKeys: ["hmmer"]
            )
        ]

        let snap = WorkspaceSnapshot(
            workspaceName: "AtWRKY_TAIR10",
            provenanceEvents: events
        )
        let bundle = MethodsProvenanceGenerator.generate(snapshot: snap, appVersion: "0.6.0")

        XCTAssertEqual(bundle.eventCount, 3)
        XCTAssertEqual(bundle.citationKeys, ["mafft", "iqtree", "hmmer"])
        XCTAssertTrue(bundle.methodsParagraphEN.contains("MAFFT (L-INS-i)"))
        XCTAssertTrue(bundle.methodsParagraphEN.contains("Katoh & Standley, 2013"))
        XCTAssertTrue(bundle.methodsParagraphEN.contains("Eddy, 2011"))
        XCTAssertTrue(bundle.methodsParagraphZH.contains("SeqBench v0.6.0"))
        XCTAssertTrue(bundle.bibtex.contains("@article{Katoh2013MAFFT"))
        XCTAssertTrue(bundle.bibtex.contains("@article{Eddy2011HMMER"))
        XCTAssertTrue(bundle.manifestJSON.contains("\"workspaceName\" : \"AtWRKY_TAIR10\""))

        // 验证版本字符串清理与中文 Methods 无英文碎片残留
        XCTAssertEqual(
            MethodsProvenanceGenerator.cleanVersionString("FastTree 2.1.11 Double precision (No SSE3), OpenMP (10 threads):", toolName: "FastTree (Approx. ML)"),
            "2.1.11 Double precision (No SSE3)"
        )
        XCTAssertEqual(
            MethodsProvenanceGenerator.cleanVersionString("HMMER 3.4 (Aug 2023); http://hmmer.org/", toolName: "HMMER (hmmsearch)"),
            "3.4 (Aug 2023)"
        )
        XCTAssertFalse(bundle.methodsParagraphZH.contains("protein sequences"))
        XCTAssertFalse(bundle.methodsParagraphZH.contains("aligned columns"))
        XCTAssertFalse(bundle.methodsParagraphZH.contains("domain hits across"))

        // 验证 v0.6.1 .seqbench 归档往返编码与解码
        let encoded = try WorkspaceArchiveCodec.encode(snap)
        let decoded = try WorkspaceArchiveCodec.decode(encoded)
        XCTAssertEqual(decoded.provenanceEvents.count, 3)
        XCTAssertEqual(decoded.workspaceName, "AtWRKY_TAIR10")
    }
}
