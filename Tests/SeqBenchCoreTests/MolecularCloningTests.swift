import XCTest
@testable import SeqBenchCore

final class MolecularCloningTests: XCTestCase {

    // MARK: - 1. ProtParam & Hydropathy Tests

    func testProtParamUbiquitinAndInsulinAccuracyAgainstBiopython() {
        // Human Ubiquitin (76 aa) — verified against Biopython Bio.SeqUtils.ProtParam
        // Reference: MW=8564.7357 Da, pI=6.5616, II=36.0553, GRAVY=-0.4895, Ext=(1490, 1490)
        let ubiq = "MQIFVKTLTGKTITLEVEPSDTIENVKAKIQDKEGIPPDQQRLIFAGKQLEDGRTLSDYNIQKESTLHLVLRLRGG"
        let uProps = ProteinPropertiesEngine.analyze(sequence: ubiq, name: "Ubiquitin")
        XCTAssertEqual(uProps.length, 76)
        XCTAssertEqual(uProps.standardResidueCount, 76)
        XCTAssertEqual(uProps.ambiguousResidueCount, 0)
        XCTAssertEqual(uProps.molecularWeightDa, 8564.74, accuracy: 0.25)
        XCTAssertEqual(uProps.molecularWeightKDa, 8.565, accuracy: 0.01)
        XCTAssertEqual(uProps.theoreticalPI, 6.56, accuracy: 0.05)
        XCTAssertEqual(uProps.instabilityIndex, 36.055, accuracy: 0.05)
        XCTAssertTrue(uProps.isStable)
        XCTAssertEqual(uProps.gravy, -0.4895, accuracy: 0.005)
        XCTAssertEqual(uProps.extinctionCoeffReduced, 1490)
        XCTAssertEqual(uProps.extinctionCoeffCystine, 1490)
        XCTAssertEqual(uProps.aliphaticIndex, 100.00, accuracy: 0.01)
        XCTAssertGreaterThan(uProps.totalAtoms, 1000)

        // Human Insulin B-chain (30 aa, contains 2 Cys -> 1 cystine disulfide)
        // Reference: MW=3429.9208 Da, pI=6.9037, II=9.847, GRAVY=0.22, Ext=(2980, 3105)
        let insB = "FVNQHLCGSHLVEALYLVCGERGFFYTPKT"
        let iProps = ProteinPropertiesEngine.analyze(sequence: insB, name: "InsulinB")
        XCTAssertEqual(iProps.length, 30)
        XCTAssertEqual(iProps.molecularWeightDa, 3429.92, accuracy: 0.25)
        XCTAssertEqual(iProps.theoreticalPI, 6.90, accuracy: 0.05)
        XCTAssertEqual(iProps.instabilityIndex, 9.847, accuracy: 0.05)
        XCTAssertEqual(iProps.gravy, 0.220, accuracy: 0.005)
        XCTAssertEqual(iProps.extinctionCoeffReduced, 2980)
        XCTAssertEqual(iProps.extinctionCoeffCystine, 3105)

        // Hydropathy sliding window
        let profile = ProteinPropertiesEngine.hydropathyProfile(sequence: ubiq, windowSize: 9)
        XCTAssertEqual(profile.count, 76 - 9 + 1)
        XCTAssertEqual(profile.first?.position, 5)
        XCTAssertEqual(profile.last?.position, 72)

        // Ambiguous / gap handling & empty safety
        let noisy = ProteinPropertiesEngine.analyze(sequence: "MQIF-X*VK", name: "Noisy")
        XCTAssertEqual(noisy.length, 7)
        XCTAssertEqual(noisy.standardResidueCount, 6)
        XCTAssertEqual(noisy.ambiguousResidueCount, 1)

        let empty = ProteinPropertiesEngine.analyze(sequence: "", name: "Empty")
        XCTAssertEqual(empty.length, 0)
        XCTAssertEqual(empty.molecularWeightDa, 0)
    }

    func testProtParamBatchTSVExport() {
        let r1 = SequenceRecord(name: "NLR_1", rawSequence: "MQIFVKTLTGKTITLEVEPSDTIENVK", type: .protein)
        let r2 = SequenceRecord(name: "NLR_2", rawSequence: "FVNQHLCGSHLVEALYLVCGERGFFYTPKT", type: .protein)
        let batch = ProteinPropertiesEngine.analyzeBatch([r1, r2])
        let tsv = ProteinPropertiesEngine.toTSV(batch)
        let lines = tsv.split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("Sequence_ID\tLength_aa\tMW_Da\tMW_kDa\tTheoretical_pI"))
        XCTAssertTrue(lines[1].hasPrefix("NLR_1\t27\t"))
        XCTAssertTrue(lines[2].hasPrefix("NLR_2\t30\t"))
    }

    // MARK: - 2. Nucleic Properties & CpG Island Tests

    func testNucleicSlidingWindowAndCpGIslands() {
        // 300 bp AT-rich flanking + 260 bp strong CpG island + 300 bp AT-rich flanking
        let atFlank = String(repeating: "AATTATATAATTAATATTAA", count: 15) // 300 bp, GC=0%
        let cpgCore = String(repeating: "CGCGCGTACGCGCGAACGCG", count: 13) // 260 bp, GC=80%, high CpG Obs/Exp
        let seq = atFlank + cpgCore + atFlank
        let rec = SequenceRecord(name: "Promoter_Test", description: "Circular plasmid", rawSequence: seq, type: .dna)

        let props = NucleicPropertiesEngine.analyze(rec)
        XCTAssertEqual(props.length, 860)
        XCTAssertTrue(props.detectedCircular)
        XCTAssertGreaterThan(props.dsMWKDa, props.ssMWKDa)

        let profile = NucleicPropertiesEngine.slidingWindowProfile(sequence: seq, windowSize: 50, step: 10)
        XCTAssertFalse(profile.isEmpty)
        let peakGC = profile.map(\.gcPercent).max() ?? 0
        XCTAssertGreaterThan(peakGC, 75.0)

        let islands = NucleicPropertiesEngine.findCpGIslands(sequence: seq, minLength: 200, minGC: 0.50, minObsExp: 0.60)
        XCTAssertEqual(islands.count, 1)
        if let isl = islands.first {
            XCTAssertGreaterThanOrEqual(isl.length, 200)
            XCTAssertGreaterThanOrEqual(isl.gcPercent, 50.0)
            XCTAssertGreaterThanOrEqual(isl.obsExpRatio, 0.60)
            let feat = isl.toSequenceFeature(index: 1)
            XCTAssertEqual(feat.type, "CpG_island")
        }

        // Pure AT sequence should have 0 CpG islands
        let noIslands = NucleicPropertiesEngine.findCpGIslands(sequence: atFlank + atFlank)
        XCTAssertTrue(noIslands.isEmpty)
    }

    // MARK: - 3. Restriction Enzyme & Digest Tests

    func testRestrictionEnzymeLibraryIntegrity() {
        let lib = RestrictionEngine.standardEnzymes
        XCTAssertGreaterThanOrEqual(lib.count, 150)

        let uniqueNames = Set(lib.map(\.name))
        XCTAssertEqual(uniqueNames.count, lib.count, "Enzyme names must be unique")

        let ecoRI = lib.first(where: { $0.name == "EcoRI" })
        XCTAssertEqual(ecoRI?.recognitionSite, "GAATTC")
        XCTAssertEqual(ecoRI?.overhangType, .fivePrime)
        XCTAssertEqual(ecoRI?.isPalindromic, true)

        let ecoRV = lib.first(where: { $0.name == "EcoRV" })
        XCTAssertEqual(ecoRV?.overhangType, .blunt)

        let kpnI = lib.first(where: { $0.name == "KpnI" })
        XCTAssertEqual(kpnI?.overhangType, .threePrime)

        let bsaI = lib.first(where: { $0.name == "BsaI" })
        XCTAssertEqual(bsaI?.isTypeIIS, true)
        XCTAssertEqual(bsaI?.isPalindromic, false)
    }

    func testLinearAndCircularRestrictionDigests() {
        let ecoRI = RestrictionEngine.standardEnzymes.first(where: { $0.name == "EcoRI" })!
        let hindIII = RestrictionEngine.standardEnzymes.first(where: { $0.name == "HindIII" })!

        // 100 bp + GAATTC (pos 101..106, cut at 101) + 200 bp + AAGCTT (pos 307..312, cut at 307) + 150 bp = 462 bp
        let seq = String(repeating: "A", count: 100) + "GAATTC" + String(repeating: "C", count: 200) + "AAGCTT" + String(repeating: "T", count: 150)
        XCTAssertEqual(seq.count, 462)

        // Linear double digest -> 3 fragments: 101, 206, 155 (sum = 462)
        let linFrags = RestrictionEngine.simulateDigest(sequence: seq, selectedEnzymes: [ecoRI, hindIII], topology: .linear)
        XCTAssertEqual(linFrags.count, 3)
        XCTAssertEqual(linFrags.map(\.length).sorted(), [101, 155, 206])
        XCTAssertEqual(linFrags.reduce(0) { $0 + $1.length }, 462)

        // Circular double digest -> 2 fragments: 206 and (155 + 101 = 256), sum = 462
        let circFrags = RestrictionEngine.simulateDigest(sequence: seq, selectedEnzymes: [ecoRI, hindIII], topology: .circular)
        XCTAssertEqual(circFrags.count, 2)
        XCTAssertEqual(circFrags.map(\.length).sorted(), [206, 256])
        XCTAssertEqual(circFrags.reduce(0) { $0 + $1.length }, 462)
        XCTAssertTrue(circFrags.contains(where: { $0.wrapsOrigin }))

        // Circular single cut -> 1 linearized fragment of exact full length 462
        let singleCirc = RestrictionEngine.simulateDigest(sequence: seq, selectedEnzymes: [ecoRI], topology: .circular)
        XCTAssertEqual(singleCirc.count, 1)
        XCTAssertEqual(singleCirc[0].length, 462)

        // Origin-spanning EcoRI site: ends with GAA, starts with TTC
        let originSeq = "TTC" + String(repeating: "C", count: 100) + "GAA"
        let originCuts = RestrictionEngine.findAllCuts(in: originSeq, topology: .circular, enzymes: [ecoRI])
        XCTAssertEqual(originCuts.first?.cutCount, 1)
    }

    func testTypeIISBsaIBothStrands() {
        let bsaI = RestrictionEngine.standardEnzymes.first(where: { $0.name == "BsaI" })!
        // + strand GGTCTC at 21..26 (0-based 20..25) -> topCut = 20 + 7 = 27, bottomCut = 20 + 11 = 31
        // - strand GAGACC at 61..66 (0-based 60..65) -> topCut = 66 - 11 = 55, bottomCut = 66 - 7 = 59
        let seq = String(repeating: "A", count: 20) + "GGTCTC" + String(repeating: "T", count: 34) + "GAGACC" + String(repeating: "A", count: 20)
        let summary = RestrictionEngine.findAllCuts(in: seq, topology: .linear, enzymes: [bsaI]).first!
        XCTAssertEqual(summary.cutCount, 2)
        let fwdHit = summary.hits.first(where: { $0.strand == 1 })
        let revHit = summary.hits.first(where: { $0.strand == -1 })
        XCTAssertEqual(fwdHit?.cutPosition, 27)
        XCTAssertEqual(fwdHit?.bottomCutPosition, 31)
        XCTAssertEqual(revHit?.cutPosition, 55)
        XCTAssertEqual(revHit?.bottomCutPosition, 59)
    }

    // MARK: - 4. Primer Thermodynamics & Design Tests

    func testPrimerThermodynamicsAndSecondaryStructures() {
        let oligo = "ATGGCTAGCAAAGGAGAAGA" // 20 nt, 45% GC
        let condStd = PrimerReactionConditions(monovalentMM: 50, magnesiumMM: 1.5, dntpMM: 0.2, primerConcNM: 250)
        let condNoMg = PrimerReactionConditions(monovalentMM: 50, magnesiumMM: 0.0, dntpMM: 0.0, primerConcNM: 250)

        let tmWithMg = PrimerThermodynamics.calculateTm(sequence: oligo, conditions: condStd)
        let tmNoMg = PrimerThermodynamics.calculateTm(sequence: oligo, conditions: condNoMg)
        // Standard 20-mer 45% GC Tm should be in realistic 52–64 °C range, and Mg2+ stabilizes duplex (higher Tm)
        XCTAssertGreaterThan(tmWithMg, 52.0)
        XCTAssertLessThan(tmWithMg, 64.0)
        XCTAssertGreaterThan(tmWithMg, tmNoMg)

        // Hairpin detection on explicit stem-loop oligo (GCGCGC + TTTT + GCGCGC)
        let hairpinOligo = "AAAGCGCGCTTTTGCGCGCTTT"
        let hp = PrimerThermodynamics.predictHairpin(sequence: hairpinOligo)
        XCTAssertNotNil(hp)
        XCTAssertLessThan(hp?.deltaG ?? 0, -2.0)

        // Self-dimer detection on palindromic oligo
        let palOligo = "AAAGAATTCGCGCGAATTCTTT"
        let sd = PrimerThermodynamics.predictSelfDimer(sequence: palOligo)
        XCTAssertNotNil(sd)
        XCTAssertLessThan(sd?.deltaG ?? 0, -4.0)

        // Hetero-dimer detection on 3'-complementary primers
        let hd = PrimerThermodynamics.predictDimer(seqA: "ATGCTAGCTAGCGCCGGCC", seqB: "TTAACCTTAAGGGCCGGCG")
        XCTAssertNotNil(hd)
        XCTAssertLessThan(hd?.deltaG ?? 0, -4.0)
    }

    func testAutomatedPrimerDesignAndTemplateChecker() {
        // Construct a realistic 1,000 bp non-repetitive pseudo-gene sequence (~50% GC)
        let motifs = [
            "ATGGCTAGCAAAGGAGAAGAACTTTTCACTGGAGTTGTCCCAATTCTTGTTGAATTAGATGGTGATGTTAATGGGCACAA",
            "ATTTTCTGTCAGTGGAGAGGGTGAAGGTGATGCAACATACGGAAAACTTACCCTTAAATTTATTTGCACTACTGGAAAAC",
            "TACCTGTTCCATGGCCAACACTTGTCACTACTTTCTCTTATGGTGTTCAATGCTTTTCAAGATACCCAGATCATATGAAA",
            "CAGCATGACTTTTTCAAGAGTGCCATGCCCGAAGGTTATGTACAGGAAAGAACTATATTTTTCAAAGATGACGGGAACTA",
            "CAAGACACGTGCTGAAGTCAAGTTTGAAGGTGATACCCTTGTTAATAGAATCGAGTTAAAAGGTATTGATTTTAAAGAAG",
            "ATGGAAACATTCTTGGACACAAATTGGAATACAACTATAACTCACACAATGTATACATCATGGCAGACAAACAAAAGAAT",
            "GGAATCAAAGTTAACTTCAAAATTAGACACAACATTGAAGATGGAAGCGTTCAACTAGCAGACCATTATCAACAAAATAC",
            "TCCAATTGGCGATGGCCCTGTCCTTTTACCAGACAACCATTACCTGTCCACACAATCTGCCCTTTCGAAAGATCCCAACG",
            "AAAAGAGAGACCACATGGTCCTTCTTGAGTTTGTAACAGCTGCTGGGATTACACATGGCATGGATGAACTATACAAATAA",
            "CGATCGATGCGATCGTAGCTGATCGATGCTAGCTAGCTGATCGATCGATGCTAGCTGATCGATGCTAGCTGATCGATCGA",
            "GTCAGTCAGTGCATGCTAGCTAGTCGATCGTAGCTAGCTAGTCGATCGTAGCTAGCTGATCGATGCTAGCTAGCTAGCTA",
            "TGCATGCATGCATGCTAGCTAGTCGATCGTAGCTAGCTGATCGATGCTAGCTAGCTGATCGATGCTAGCTAGCTGATCGA"
        ]
        let template = motifs.joined()

        // 1. Standard PCR preset
        let pcrParams = PrimerDesignParameters.preset(.standardPCR, sequenceLength: template.count)
        let pcrPairs = PrimerDesignEngine.designPairs(template: template, params: pcrParams)
        XCTAssertFalse(pcrPairs.isEmpty, "Should design valid PCR primer pairs on realistic GFP-like CDS")
        if let top = pcrPairs.first {
            XCTAssertGreaterThanOrEqual(top.productLength, pcrParams.productSizeMin)
            XCTAssertLessThanOrEqual(top.productLength, pcrParams.productSizeMax)
            XCTAssertLessThanOrEqual(top.tmDifference, pcrParams.maxTmDiff)

            // Verify exact binding back on template
            let fHits = PrimerThermodynamics.findBindingSites(primer: top.forward.sequence, in: template, maxMismatches: 0)
            let rHits = PrimerThermodynamics.findBindingSites(primer: top.reverse.sequence, in: template, maxMismatches: 0)
            XCTAssertTrue(fHits.contains(where: { $0.start == top.forwardStart && $0.strand == 1 }))
            XCTAssertTrue(rHits.contains(where: { $0.start == top.reverseStart && $0.strand == -1 }))

            // Feature conversion
            let feats = PrimerDesignEngine.pairToFeatures(top, labelPrefix: "GFP")
            XCTAssertEqual(feats.count, 2)
            XCTAssertEqual(feats[0].strand, 1)
            XCTAssertEqual(feats[1].strand, -1)
        }

        // 2. RT-qPCR preset
        let qpcrParams = PrimerDesignParameters.preset(.rtQPCR, sequenceLength: template.count)
        let qpcrPairs = PrimerDesignEngine.designPairs(template: template, params: qpcrParams)
        XCTAssertFalse(qpcrPairs.isEmpty, "Should design valid RT-qPCR primer pairs")
        if let qTop = qpcrPairs.first {
            XCTAssertGreaterThanOrEqual(qTop.productLength, 80)
            XCTAssertLessThanOrEqual(qTop.productLength, 200)
            XCTAssertLessThanOrEqual(qTop.tmDifference, 1.0)
        }
    }
}
