import XCTest
@testable import SeqBenchCore

final class BlastTests: XCTestCase {
    func testBlastSettingsDefaultOnlineDisabledAndRoundTrip() {
        let suiteName = "seqbench.test.blast.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = BlastSettings.loadSaved(defaults: defaults)
        XCTAssertFalse(initial.isOnlineEnabled)
        XCTAssertTrue(initial.savedLocalDatabases.isEmpty)

        var updated = initial
        updated.isOnlineEnabled = true
        updated.email = "lab@example.edu"
        updated.savedLocalDatabases = [
            LocalBlastDatabase(name: "Soybean_Wm82", path: "/data/wm82_db", isFastaSource: false, isNucleic: true)
        ]
        updated.save(defaults: defaults)

        let reloaded = BlastSettings.loadSaved(defaults: defaults)
        XCTAssertTrue(reloaded.isOnlineEnabled)
        XCTAssertEqual(reloaded.email, "lab@example.edu")
        XCTAssertEqual(reloaded.savedLocalDatabases.count, 1)
        XCTAssertEqual(reloaded.savedLocalDatabases[0].name, "Soybean_Wm82")
    }

    func testNCBIOnlineClientBlocksWhenDisabled() async {
        let client = NCBIBlastClient()
        let disabled = BlastSettings(isOnlineEnabled: false)
        let q = SequenceRecord(name: "Q1", rawSequence: "ATGGCTAGCAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTTAA", type: .dna)

        do {
            _ = try await client.runOnline(
                queries: [q],
                database: "core_nt",
                params: BlastSearchParameters(program: .blastn),
                settings: disabled
            )
            XCTFail("Expected BlastError.onlineDisabled when isOnlineEnabled == false")
        } catch let err as BlastError {
            XCTAssertEqual(err, .onlineDisabled)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQBlastProtocolHelpers() {
        let params = BlastSearchParameters(
            program: .blastn,
            blastnTask: .megablast,
            evalue: 1e-5,
            maxTargetSeqs: 50,
            entrezQuery: "Glycine max[Organism]"
        )
        let body = String(
            decoding: NCBIBlastClient.buildPutFormBody(
                queryFASTA: ">Q1\nATGCGT\n",
                database: "core_nt",
                params: params,
                email: "user@uni.edu"
            ),
            as: UTF8.self
        )
        XCTAssertTrue(body.contains("CMD=Put"))
        XCTAssertTrue(body.contains("PROGRAM=blastn"))
        XCTAssertTrue(body.contains("DATABASE=core_nt"))
        XCTAssertTrue(body.contains("MEGABLAST=on"))
        XCTAssertTrue(body.contains("ENTREZ_QUERY=Glycine%20max%5BOrganism%5D"))
        XCTAssertTrue(body.contains("EMAIL=user%40uni.edu"))

        let putHTML = """
        <!--QBlastInfoBegin
            RID = ABC12345016
            RTOE = 22
        QBlastInfoEnd
        -->
        """
        let parsedPut = NCBIBlastClient.parsePutResponse(putHTML)
        XCTAssertEqual(parsedPut?.rid, "ABC12345016")
        XCTAssertEqual(parsedPut?.rtoe, 22)

        let readyInfo = NCBIBlastClient.parseStatusResponse("QBlastInfoBegin\n\tStatus=READY\n\tThereAreHits=yes\nQBlastInfoEnd")
        XCTAssertEqual(readyInfo.status, "READY")
        XCTAssertEqual(readyInfo.hasHits, true)

        let waitingInfo = NCBIBlastClient.parseStatusResponse("Status=WAITING")
        XCTAssertEqual(waitingInfo.status, "WAITING")
        XCTAssertNil(waitingInfo.hasHits)
    }

    func testJSON2ParserSearchAndBl2SeqAndIntervalMergedQueryCover() throws {
        let json2 = """
        {
          "BlastOutput2": [
            {
              "report": {
                "program": "blastn",
                "version": "BLASTN 2.17.0+",
                "search_target": { "db": "local_test" },
                "results": {
                  "search": {
                    "query_id": "Query_1",
                    "query_title": "Rpg1b_query",
                    "query_len": 100,
                    "hits": [
                      {
                        "num": 1,
                        "description": [
                          { "id": "gnl|BL_ORD_ID|0", "accession": "0", "title": "Gm13g190400 NB-ARC resistance gene" }
                        ],
                        "len": 1200,
                        "hsps": [
                          {
                            "num": 1, "bit_score": 215.4, "score": 230, "evalue": 1e-55,
                            "identity": 58, "gaps": 0, "align_len": 60,
                            "query_from": 1, "query_to": 60, "query_strand": "Plus",
                            "hit_from": 10, "hit_to": 69, "hit_strand": "Plus",
                            "qseq": "ATGGCTAGCAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAA",
                            "hseq": "ATGGCTAGCAAAGCTAAAGGTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAA",
                            "midline": "||||||||||||||||||| ||||||||||||||||||||||||||||||||||||||||"
                          },
                          {
                            "num": 2, "bit_score": 72.0, "score": 78, "evalue": 1e-15,
                            "identity": 35, "gaps": 1, "align_len": 40,
                            "query_from": 41, "query_to": 80, "query_strand": "Plus",
                            "hit_from": 100, "hit_to": 139, "hit_strand": "Plus",
                            "qseq": "GCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTA",
                            "hseq": "GCTAAAGCTAAAGCTAAAG-TAAAGCTAAAGCTAAAGCTA",
                            "midline": "||||||||||||||||||| ||||||||||||||||||||"
                          }
                        ]
                      }
                    ]
                  }
                }
              }
            }
          ]
        }
        """

        let queries = try BlastJSON2Parser.parse(
            data: Data(json2.utf8),
            defaultProgram: .blastn,
            databaseLabel: "Soybean_DB",
            isOnline: false
        )
        XCTAssertEqual(queries.count, 1)
        let q = queries[0]
        XCTAssertEqual(q.hits.count, 1)
        let hit = q.hits[0]
        // gnl|BL_ORD_ID|0 应自动清洗为标题首词
        XCTAssertEqual(hit.accession, "Gm13g190400")
        XCTAssertEqual(hit.bestScoreTier, .over200)
        XCTAssertEqual(hit.hsps[1].scoreTier, .s50to80)
        // [1..60] ∪ [41..80] = [1..80] → 80%（而非简单相加 100%）
        XCTAssertEqual(hit.queryCoverPercent(queryLength: 100), 80.0, accuracy: 0.01)

        // 验证 Pairwise 文本、TSV 与 SVG 导出
        let pairwise = hit.hsps[0].formattedPairwiseText()
        XCTAssertTrue(pairwise.contains("Query  1      "))
        XCTAssertTrue(pairwise.contains("Sbjct  10     "))

        let tsv = BlastExporter.toTSV(queries: queries)
        XCTAssertTrue(tsv.contains("Gm13g190400"))
        XCTAssertTrue(tsv.contains("80.0"))

        let svg = BlastSVGExporter.renderGraphicSummary(query: q)
        XCTAssertTrue(svg.hasPrefix("<?xml version=\"1.0\""))
        XCTAssertTrue(svg.contains("#DC2626"))
        XCTAssertTrue(svg.contains("Gm13g190400"))
    }

    func testBlastXMLFallbackParser() throws {
        let xml = """
        <?xml version="1.0"?>
        <BlastOutput>
          <BlastOutput_program>blastp</BlastOutput_program>
          <BlastOutput_version>BLASTP 2.17.0+</BlastOutput_version>
          <BlastOutput_db>nr</BlastOutput_db>
          <BlastOutput_iterations>
            <Iteration>
              <Iteration_query-ID>Query_1</Iteration_query-ID>
              <Iteration_query-def>Rpg1b_prot</Iteration_query-def>
              <Iteration_query-len>120</Iteration_query-len>
              <Iteration_hits>
                <Hit>
                  <Hit_num>1</Hit_num>
                  <Hit_id>ref|NP_001234567.1|</Hit_id>
                  <Hit_def>disease resistance protein Rpg1-b [Glycine max]</Hit_def>
                  <Hit_accession>NP_001234567</Hit_accession>
                  <Hit_len>1150</Hit_len>
                  <Hit_hsps>
                    <Hsp>
                      <Hsp_num>1</Hsp_num>
                      <Hsp_bit-score>155.2</Hsp_bit-score>
                      <Hsp_score>391</Hsp_score>
                      <Hsp_evalue>2.5e-42</Hsp_evalue>
                      <Hsp_query-from>1</Hsp_query-from>
                      <Hsp_query-to>100</Hsp_query-to>
                      <Hsp_hit-from>5</Hsp_hit-from>
                      <Hsp_hit-to>104</Hsp_hit-to>
                      <Hsp_identity>92</Hsp_identity>
                      <Hsp_positive>96</Hsp_positive>
                      <Hsp_gaps>0</Hsp_gaps>
                      <Hsp_align-len>100</Hsp_align-len>
                      <Hsp_qseq>MKTAYIAKQRQISFV</Hsp_qseq>
                      <Hsp_hseq>MKTAYIAKQRQISFV</Hsp_hseq>
                      <Hsp_midline>MKTAYIAKQRQISFV</Hsp_midline>
                    </Hsp>
                  </Hit_hsps>
                </Hit>
              </Iteration_hits>
            </Iteration>
          </BlastOutput_iterations>
        </BlastOutput>
        """
        let queries = try BlastXMLParser.parse(
            data: Data(xml.utf8),
            defaultProgram: .blastp,
            databaseLabel: "nr",
            isOnline: true,
            rid: "TESTRID01"
        )
        XCTAssertEqual(queries.count, 1)
        XCTAssertEqual(queries[0].hits.count, 1)
        XCTAssertEqual(queries[0].hits[0].accession, "NP_001234567")
        XCTAssertEqual(queries[0].hits[0].bestScoreTier, .s80to200)
        XCTAssertNotNil(queries[0].hits[0].ncbiRecordURL(isNucleicDB: false))
    }

    func testRealLocalBlastAgainstSelectedSequencesEndToEnd() async throws {
        let paths = ToolDetector.autoDetectPaths()
        let blastn = paths.blastExecutablePath(for: "blastn")
        let makeblastdb = paths.blastExecutablePath(for: "makeblastdb")
        try XCTSkipIf(
            blastn.isEmpty || makeblastdb.isEmpty || !FileManager.default.isExecutableFile(atPath: blastn),
            "Local BLAST+ not installed on this runner; skipping real local BLAST+ integration test."
        )

        let query = SequenceRecord(
            name: "QueryGene",
            rawSequence: "ATGCGATCGTTCGACCTGGAACGTATCAAGCTGCAGTTTGGCTACGAACGTCTGATCCAGGAGATGGACACCTAA",
            type: .dna
        )
        let hitSubject = SequenceRecord(
            name: "HomologA",
            rawSequence: "GGATGCGATCGTTCGACCTGGAACGTATCAAGCTGCAGTTTGGCTACGAACGTGTGATCCAGGAGATGGACACCTAACC",
            type: .dna
        )
        let unrelated = SequenceRecord(
            name: "UnrelatedB",
            rawSequence: "TTAACCGGAATTCCGGAATTCCGGAATTCCGGAATTCCGGAATTCCGGAATTCCGGAA",
            type: .dna
        )

        let runner = LocalBlastRunner()
        let report = try await runner.runAgainstSequences(
            queries: [query],
            subjects: [hitSubject, unrelated],
            params: BlastSearchParameters(program: .blastn, blastnTask: .blastn, evalue: 1e-3, maxTargetSeqs: 10),
            toolPaths: paths
        )

        XCTAssertEqual(report.mode, .localSequences)
        XCTAssertEqual(report.queries.count, 1)
        let firstQuery = try XCTUnwrap(report.queries.first)
        XCTAssertEqual(firstQuery.hits.count, 1)
        let firstHit = try XCTUnwrap(firstQuery.hits.first)
        XCTAssertEqual(firstHit.accession, "HomologA")
        XCTAssertGreaterThan(firstHit.maxScore, 50.0)
        XCTAssertEqual(report.localSubjectFASTA["HomologA"], hitSubject.rawSequence)
    }
}
