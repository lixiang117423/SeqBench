import XCTest
@testable import SeqBenchCore

final class InterProTests: XCTestCase {
    func testSettingsDefaultDisabledAndPersistenceRoundTrip() {
        let suiteName = "seqbench.test.interpro.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 默认必须严格关闭
        let initial = InterProSettings.loadSaved(defaults: defaults)
        XCTAssertFalse(initial.isEnabled)
        XCTAssertEqual(initial.email, "")
        XCTAssertFalse(initial.isEmailValid)
        XCTAssertEqual(initial.selectedApplications, InterProDatabaseOption.corePresetIDs)

        var modified = initial
        modified.isEnabled = true
        modified.email = "researcher@example.edu"
        modified.selectedApplications = ["PfamA", "SMART"]
        modified.includeGOTerms = false
        modified.save(defaults: defaults)

        let reloaded = InterProSettings.loadSaved(defaults: defaults)
        XCTAssertTrue(reloaded.isEnabled)
        XCTAssertTrue(reloaded.isEmailValid)
        XCTAssertEqual(reloaded.email, "researcher@example.edu")
        XCTAssertEqual(reloaded.selectedApplications, ["PfamA", "SMART"])
        XCTAssertFalse(reloaded.includeGOTerms)
    }

    func testClientBlocksNetworkCallsWhenFeatureDisabled() async {
        let client = InterProClient()
        let disabledSettings = InterProSettings(isEnabled: false, email: "user@example.edu")
        let prot = SequenceRecord(name: "NLR_1", rawSequence: "MKTAYIAKQRQISFVKSHFSRQLEERLGLIEVQAPILSRVGDGTQDNLSGAEKAVQVKVKALPDAQFEVVHSLAKWK", type: .protein)

        do {
            _ = try await client.runSingle(record: prot, settings: disabledSettings)
            XCTFail("Expected InterProError.featureDisabled when isEnabled == false")
        } catch let error as InterProError {
            XCTAssertEqual(error, .featureDisabled)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await client.runBatch(records: [prot], settings: disabledSettings)
            XCTFail("Expected InterProError.featureDisabled on batch when isEnabled == false")
        } catch let error as InterProError {
            XCTAssertEqual(error, .featureDisabled)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPrepareSequencePayloadForProteinAndDNA() throws {
        // 蛋白序列：去缺口与终止符 *
        let prot = SequenceRecord(name: "P1", rawSequence: "MKT--AYIAKQRQISFV*", type: .protein)
        let prepProt = try InterProClient.prepareSequencePayload(record: prot)
        XCTAssertEqual(prepProt.stype, "p")
        XCTAssertEqual(prepProt.sequence, "MKTAYIAKQRQISFV")
        XCTAssertEqual(prepProt.length, 15)

        // 过短蛋白应拒绝
        let shortProt = SequenceRecord(name: "Short", rawSequence: "MKTAY", type: .protein)
        XCTAssertThrowsError(try InterProClient.prepareSequencePayload(record: shortProt))

        // DNA 序列：ATG + 12 个密码子 + TAA（42 bp → 13 aa）
        let dnaSeq = "GGATGAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTAAAGCTTAA"
        let dnaRec = SequenceRecord(name: "Gene1", rawSequence: dnaSeq, type: .dna)

        let prepORF = try InterProClient.prepareSequencePayload(record: dnaRec, strategy: .translateLongestORF)
        XCTAssertEqual(prepORF.stype, "p")
        XCTAssertEqual(prepORF.translatedFrame, 3)
        XCTAssertEqual(prepORF.translatedNucleicStart, 3)
        XCTAssertEqual(prepORF.length, 13)
        XCTAssertTrue(prepORF.sequence.hasPrefix("M"))

        let prepF1 = try InterProClient.prepareSequencePayload(record: dnaRec, strategy: .translateFrame1)
        XCTAssertEqual(prepF1.stype, "p")
        XCTAssertEqual(prepF1.translatedFrame, 1)
        XCTAssertGreaterThanOrEqual(prepF1.length, 10)

        let prepSix = try InterProClient.prepareSequencePayload(record: dnaRec, strategy: .ebiSixFrame)
        XCTAssertEqual(prepSix.stype, "n")
        XCTAssertEqual(prepSix.length, dnaSeq.count)
    }

    func testBuildRunFormBodyEncoding() {
        let data = InterProClient.buildRunFormBody(
            email: "user+lab@uni.edu",
            sequence: ">Seq1\nMKTAYIAKQRQISFV\n",
            stype: "p",
            applications: ["PfamA", "SMART"],
            goTerms: true,
            pathways: false,
            title: "Test Job"
        )
        let body = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(body.contains("email=user%2Blab%40uni.edu"))
        XCTAssertTrue(body.contains("stype=p"))
        XCTAssertTrue(body.contains("goterms=true"))
        XCTAssertTrue(body.contains("pathways=false"))
        XCTAssertTrue(body.contains("appl=PfamA&appl=SMART"))
        XCTAssertTrue(body.contains("title=Test%20Job"))

        // 全选 24 库时省略 appl 以沿用 EBI 全库默认
        let fullData = InterProClient.buildRunFormBody(
            email: "user@uni.edu",
            sequence: "MKTAYIAKQRQISFV",
            stype: "p",
            applications: InterProDatabaseOption.allIDs,
            goTerms: true,
            pathways: true
        )
        let fullBody = String(decoding: fullData, as: UTF8.self)
        XCTAssertFalse(fullBody.contains("appl="))
    }

    func testParseInterProJSONProteinAndNucleotideAndExports() throws {
        let proteinJSON = """
        {
          "interproscan-version": "5.72-103.0",
          "results": [
            {
              "sequence": "MKTAYIAKQRQISFVKSHFSRQLEERLGLIEVQAPILSRVGDGTQDNLSGAEKAVQVKVKALPDAQFEVVHSLAKWK",
              "matches": [
                {
                  "signature": {
                    "accession": "PF00931",
                    "name": "NB-ARC",
                    "description": "NB-ARC domain",
                    "signatureLibraryRelease": { "library": "PFAM", "version": "37.0" },
                    "entry": {
                      "accession": "IPR002182",
                      "name": "NB-ARC",
                      "description": "NB-ARC domain",
                      "type": "DOMAIN",
                      "goXRefs": [
                        { "identifier": "GO:0043531", "name": "ADP binding", "category": "MOLECULAR_FUNCTION" }
                      ],
                      "pathwayXRefs": [
                        { "identifier": "R-HSA-168256", "name": "Immune System", "databaseName": "REACTOME" }
                      ]
                    }
                  },
                  "evalue": 1.2e-35,
                  "score": 124.5,
                  "locations": [
                    {
                      "start": 10,
                      "end": 62,
                      "evalue": 1.2e-35,
                      "score": 124.5,
                      "location-fragments": [
                        { "start": 10, "end": 62, "dc-status": "CONTINUOUS" }
                      ]
                    }
                  ]
                },
                {
                  "signature": {
                    "accession": "Coil",
                    "name": "Coil",
                    "description": null,
                    "signatureLibraryRelease": { "library": "COILS", "version": "2.2.1" },
                    "entry": null
                  },
                  "locations": [
                    { "start": 65, "end": 75 }
                  ]
                }
              ]
            }
          ]
        }
        """

        let seqID = UUID()
        let parsed = try InterProJSONParser.parse(
            data: Data(proteinJSON.utf8),
            sourceSequenceID: seqID,
            sequenceName: "Rpg1b_NLR",
            submittedType: "p",
            submittedLength: 77,
            submittedSequence: "MKTAYIAKQRQISFVKSHFSRQLEERLGLIEVQAPILSRVGDGTQDNLSGAEKAVQVKVKALPDAQFEVVHSLAKWK",
            nucleicStrategy: .translateLongestORF,
            translatedFrame: 1,
            translatedNucleicStart: 1,
            translatedNucleicEnd: 231,
            jobID: "iprscan5-R20261218-test"
        )

        XCTAssertEqual(parsed.interProScanVersion, "5.72-103.0")
        XCTAssertEqual(parsed.hits.count, 2)
        XCTAssertEqual(parsed.hits[0].interProAccession, "IPR002182")
        XCTAssertEqual(parsed.hits[0].start, 10)
        XCTAssertEqual(parsed.hits[0].end, 62)
        XCTAssertEqual(parsed.uniqueGOTerms.count, 1)
        XCTAssertEqual(parsed.uniquePathways.count, 1)
        XCTAssertNil(parsed.hits[1].interProAccession)

        // 验证 DNA 坐标回推与 Feature 转换
        let dnaFeatures = parsed.toSequenceFeatures(sourceType: .dna)
        XCTAssertEqual(dnaFeatures.count, 2)
        XCTAssertEqual(dnaFeatures[0].start, 28) // 1 + (10 - 1) * 3
        XCTAssertEqual(dnaFeatures[0].end, 186)  // 1 + 62 * 3 - 1
        XCTAssertEqual(dnaFeatures[0].strand, 1)

        // 验证 TSV 与矢量 SVG 导出
        let tsv = parsed.toTSV()
        XCTAssertTrue(tsv.contains("IPR002182"))
        XCTAssertTrue(tsv.contains("GO:0043531"))

        let svg = InterProSVGExporter.render(analyses: [parsed])
        XCTAssertTrue(svg.hasPrefix("<?xml version=\"1.0\""))
        XCTAssertTrue(svg.contains("NB-ARC"))
        XCTAssertTrue(svg.contains("#FFFFFF"))

        // 验证 stype=n openReadingFrames 解析
        let nucJSON = """
        {
          "interproscan-version": "5.72-103.0",
          "results": [
            {
              "openReadingFrames": [
                {
                  "start": 100,
                  "end": 400,
                  "strand": "REVERSE",
                  "protein": {
                    "sequence": "MKTAYIAKQRQISFVKSHFSRQLEERLGLIEVQAPILSRVGDGTQDNLSGAEKAVQVKVKALPDAQFEVVHSLAKWK",
                    "matches": [
                      {
                        "signature": {
                          "accession": "SM00297",
                          "name": "LRR",
                          "signatureLibraryRelease": { "library": "SMART", "version": "9.0" },
                          "entry": { "accession": "IPR001611", "name": "Leu-rich_rpt", "type": "REPEAT" }
                        },
                        "locations": [{ "start": 5, "end": 30, "evalue": 1e-6 }]
                      }
                    ]
                  }
                }
              ]
            }
          ]
        }
        """
        let parsedNuc = try InterProJSONParser.parse(
            data: Data(nucJSON.utf8),
            sourceSequenceID: UUID(),
            sequenceName: "GenomicContig",
            submittedType: "n",
            submittedLength: 500,
            submittedSequence: String(repeating: "ATG", count: 166),
            nucleicStrategy: .ebiSixFrame,
            jobID: "iprscan5-R20261218-nuc"
        )
        XCTAssertEqual(parsedNuc.hits.count, 1)
        XCTAssertEqual(parsedNuc.hits[0].orfStrand, -1)
        XCTAssertEqual(parsedNuc.hits[0].orfNucleicStart, 100)
        XCTAssertEqual(parsedNuc.hits[0].orfNucleicEnd, 400)
    }

    func testOptionalEmailFallbackAndNLRAutoCurationAndPublicationSVG() {
        // 留空邮箱自动回退至默认标识邮箱，格式错误邮箱仍拦截
        var s = InterProSettings(isEnabled: true, email: "")
        XCTAssertTrue(s.isEmailEmptyOrValid)
        XCTAssertEqual(s.effectiveEmail, InterProSettings.fallbackContactEmail)

        s.email = "not-an-email"
        XCTAssertFalse(s.isEmailEmptyOrValid)

        s.email = "lab@soybean.edu"
        XCTAssertTrue(s.isEmailEmptyOrValid)
        XCTAssertEqual(s.effectiveEmail, "lab@soybean.edu")

        // 模拟真实 Plant NBS-LRR（Rpg1b）全部 8 条命中，验证智能去冗余只保留经典非重叠 4 结构域
        let hits: [InterProDomainHit] = [
            InterProDomainHit(library: "PANTHER", signatureAccession: "PTHR33463", signatureName: "Plant_NBS-LRR", interProAccession: "IPR050905", interProName: "Plant_NBS-LRR", interProType: "FAMILY", start: 22, end: 845, evalue: 1.6e-84),
            InterProDomainHit(library: "SUPERFAMILY", signatureAccession: "SSF52540", signatureName: "P-loop_NTPase", interProAccession: "IPR027417", interProName: "P-loop_NTPase", interProType: "HOMOLOGOUS_SUPERFAMILY", start: 152, end: 413, evalue: 2.98e-47),
            InterProDomainHit(library: "PFAM", signatureAccession: "PF00931", signatureName: "NB-ARC", interProAccession: "IPR002182", interProName: "NB-ARC", interProType: "DOMAIN", start: 161, end: 328, evalue: 1.6e-39),
            InterProDomainHit(library: "PFAM", signatureAccession: "PF23559", signatureName: "WHD_DRP", interProAccession: "IPR058922", interProName: "WHD_DRP", interProType: "DOMAIN", start: 415, end: 483, evalue: 2.9e-10),
            InterProDomainHit(library: "PFAM", signatureAccession: "PF23598", signatureName: "LRR_R13L4/SHOC2-like", interProAccession: "IPR055414", interProName: "LRR_R13L4/SHOC2-like", interProType: "DOMAIN", start: 568, end: 832, evalue: 2.4e-9),
            InterProDomainHit(library: "COILS", signatureAccession: "Coil", signatureName: "Coil", start: 33, end: 60),
            InterProDomainHit(library: "CDD", signatureAccession: "cd00882", signatureName: "Ras_like_GTPase", start: 180, end: 237, evalue: 8.8e-5),
            InterProDomainHit(library: "SUPERFAMILY", signatureAccession: "SSF52058", signatureName: "L domain-like", interProType: "HOMOLOGOUS_SUPERFAMILY", start: 475, end: 844, evalue: 1.28e-31)
        ]

        let analysis = InterProSequenceAnalysis(
            sourceSequenceID: UUID(),
            sequenceName: "Rpg1b-Wm82",
            submittedType: "p",
            submittedLength: 870,
            submittedSequence: String(repeating: "A", count: 870),
            jobID: "iprscan5-nlr-test",
            hits: hits
        )

        let curatedIDs = InterProDomainCurator.autoCurate(analysis: analysis)
        let curatedNames = Set(hits.filter { curatedIDs.contains($0.id) }.map(\.displayName))
        XCTAssertEqual(curatedNames, Set(["Coil", "NB-ARC", "WHD_DRP", "LRR_R13L4/SHOC2-like"]))

        let svg = InterProSVGExporter.renderPublicationFigure(
            analyses: [analysis],
            includedHitIDs: curatedIDs,
            config: PublicationDomainFigureConfig()
        )
        XCTAssertTrue(svg.hasPrefix("<?xml version=\"1.0\""))
        XCTAssertTrue(svg.contains("NB-ARC"))
        XCTAssertTrue(svg.contains("WHD_DRP"))
        XCTAssertTrue(svg.contains("870 aa"))
    }
}
