import Foundation

/// SnapGene 原生二进制格式（.dna / .prot / .rna）解析器
/// 支持标准大端 TLV 数据包（Cookie、DNA/RNA/Protein 序列体、Features XML、Primers XML、Notes XML）
public enum SnapGeneParser {
    private static let magicBytes: [UInt8] = Array("SnapGene".utf8)

    /// 快速检测数据是否以 SnapGene 二进制 Cookie 头（type=9 + "SnapGene"）起始
    public static func looksLikeSnapGene(_ data: Data) -> Bool {
        guard data.count >= 13 else { return false }
        return data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress else { return false }
            guard base[0] == 9 else { return false }
            for i in 0..<8 {
                if base[5 + i] != magicBytes[i] { return false }
            }
            return true
        }
    }

    /// 解析 SnapGene 二进制数据为单条带特征/引物注释的 SequenceRecord
    public static func parse(data: Data, defaultName: String = "SnapGene_Sequence") throws -> SequenceRecord {
        guard data.count >= 19 else {
            throw SequenceParseError.invalidFormat("SnapGene file is truncated or too small.")
        }

        var sawCookie = false
        var cookieSeqType: SequenceType?
        var rawSeqString: String?
        var packetSeqType: SequenceType?
        var topologyLabel: String?
        var strandnessLabel: String?

        var features: [SequenceFeature] = []
        var primers: [SequenceFeature] = []
        var notes = SnapGeneNotes()

        let totalCount = data.count
        var offset = 0

        while offset + 5 <= totalCount {
            let packetType = data[offset]
            let b0 = UInt64(data[offset + 1])
            let b1 = UInt64(data[offset + 2])
            let b2 = UInt64(data[offset + 3])
            let b3 = UInt64(data[offset + 4])
            let payloadLen64 = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
            let payloadStart = offset + 5

            guard payloadLen64 <= UInt64(totalCount - payloadStart) else {
                throw SequenceParseError.invalidFormat("SnapGene packet length exceeds file bounds.")
            }
            let payloadLen = Int(payloadLen64)
            let payloadEnd = payloadStart + payloadLen
            let payload = data.subdata(in: payloadStart..<payloadEnd)
            offset = payloadEnd

            switch packetType {
            case 9:
                // Cookie 包：8B "SnapGene" + 2B typeOfSequence + 2B exportVer + 2B importVer
                guard payload.count >= 14 else {
                    throw SequenceParseError.invalidFormat("Invalid SnapGene header cookie.")
                }
                let headMagic = Array(payload[0..<8])
                guard headMagic == magicBytes else {
                    throw SequenceParseError.invalidFormat("Missing SnapGene magic header.")
                }
                sawCookie = true
                let typeCode = (UInt16(payload[8]) << 8) | UInt16(payload[9])
                switch typeCode {
                case 1: cookieSeqType = .dna
                case 2: cookieSeqType = .protein
                case 3: cookieSeqType = .rna
                default: cookieSeqType = nil
                }

            case 0, 21, 32:
                // 主序列包：0=DNA，21=Protein，32=RNA；首字节为属性标志位，其余为 ASCII 序列
                guard payload.count >= 2 else { continue }
                let flags = payload[0]
                if packetType == 0 || packetType == 32 {
                    topologyLabel = (flags & 0x01) != 0 ? "Circular" : "Linear"
                    strandnessLabel = (flags & 0x02) != 0 ? (packetType == 32 ? "dsRNA" : "dsDNA") : (packetType == 32 ? "ssRNA" : "ssDNA")
                }
                if packetType == 0 {
                    packetSeqType = .dna
                } else if packetType == 21 {
                    packetSeqType = .protein
                } else if packetType == 32 {
                    packetSeqType = .rna
                }

                let seqSlice = payload.subdata(in: 1..<payload.count)
                let decoded = String(decoding: seqSlice, as: UTF8.self)
                let cleaned = SequenceRecord.cleanSequence(decoded)
                if !cleaned.isEmpty {
                    rawSeqString = cleaned
                }

            case 10:
                // Features XML
                features.append(contentsOf: parseFeaturesXML(payload))

            case 5:
                // Primers XML
                primers.append(contentsOf: parsePrimersXML(payload))

            case 6:
                // Notes XML
                notes = parseNotesXML(payload)

            default:
                // 其余包（如酶切位点、历史树、ZTR 测序峰图等）安全跳过
                break
            }
        }

        guard sawCookie else {
            throw SequenceParseError.invalidFormat("Not a valid SnapGene binary file (missing cookie).")
        }
        guard let sequence = rawSeqString, !sequence.isEmpty else {
            throw SequenceParseError.invalidFormat("No sequence payload found in SnapGene file.")
        }

        let resolvedType = packetSeqType ?? cookieSeqType ?? SequenceTypeDetector.detect(sequence)
        let gapStats = SequenceRecord.scanGapStats(sequence.utf8)

        let cleanDefault = defaultName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String
        if !notes.customMapLabel.isEmpty {
            resolvedName = notes.customMapLabel
        } else if !cleanDefault.isEmpty {
            resolvedName = cleanDefault
        } else if !notes.accessionNumber.isEmpty {
            resolvedName = notes.accessionNumber
        } else {
            resolvedName = "SnapGene_Sequence"
        }

        var descParts: [String] = []
        if let topo = topologyLabel, let strandness = strandnessLabel {
            descParts.append("\(topo) \(strandness)")
        } else if let topo = topologyLabel {
            descParts.append(topo)
        }
        if !notes.descriptionText.isEmpty {
            descParts.append(notes.descriptionText)
        }
        if !notes.commentsText.isEmpty && notes.commentsText != notes.descriptionText {
            descParts.append(notes.commentsText)
        }
        if !notes.accessionNumber.isEmpty {
            descParts.append("Acc: \(notes.accessionNumber)")
        }

        let allFeatures = (features + primers).sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.end < rhs.end
        }

        return SequenceRecord(
            name: resolvedName,
            description: descParts.joined(separator: " | "),
            precleanedSequence: sequence,
            ungappedLength: gapStats.ungapped,
            hasGaps: gapStats.hasGaps,
            type: resolvedType,
            features: allFeatures
        )
    }

    // MARK: - XML 解析器（Features / Primers / Notes）

    private static func parseFeaturesXML(_ data: Data) -> [SequenceFeature] {
        let delegate = FeaturesXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.features
    }

    private static func parsePrimersXML(_ data: Data) -> [SequenceFeature] {
        let delegate = PrimersXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.primers
    }

    private static func parseNotesXML(_ data: Data) -> SnapGeneNotes {
        let delegate = NotesXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.notes
    }

    fileprivate static func parseRangeString(_ text: String) -> (start: Int, end: Int)? {
        let parts = text.split(separator: "-")
        guard parts.count == 2,
              let s = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let e = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              s >= 1, e >= 1 else {
            return nil
        }
        return (min(s, e), max(s, e))
    }

    fileprivate static func stripHTMLTags(_ input: String) -> String {
        var out = String()
        out.reserveCapacity(input.count)
        var inTag = false
        for ch in input {
            if ch == "<" {
                inTag = true
            } else if ch == ">" {
                inTag = false
            } else if !inTag {
                out.append(ch)
            }
        }
        return out
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct SnapGeneNotes {
    var customMapLabel: String = ""
    var accessionNumber: String = ""
    var descriptionText: String = ""
    var commentsText: String = ""
}

private final class FeaturesXMLDelegate: NSObject, XMLParserDelegate {
    var features: [SequenceFeature] = []

    private var inFeature = false
    private var featureName = ""
    private var featureType = "misc_feature"
    private var featureStrand = 1
    private var minStart: Int?
    private var maxEnd: Int?
    private var qualifiers: [String: String] = [:]
    private var currentQualifierName: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "Feature":
            inFeature = true
            featureName = attributeDict["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            featureType = attributeDict["type"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "misc_feature"
            let dir = attributeDict["directionality"] ?? "1"
            featureStrand = (dir == "2") ? -1 : 1
            minStart = nil
            maxEnd = nil
            qualifiers = [:]
            currentQualifierName = nil

        case "Segment" where inFeature:
            if let rangeStr = attributeDict["range"],
               let (s, e) = SnapGeneParser.parseRangeString(rangeStr) {
                minStart = min(minStart ?? s, s)
                maxEnd = max(maxEnd ?? e, e)
            }

        case "Q" where inFeature:
            currentQualifierName = attributeDict["name"]

        case "V" where inFeature:
            if let qName = currentQualifierName {
                let rawVal = attributeDict["text"] ?? attributeDict["int"] ?? attributeDict["predefined"] ?? ""
                let cleaned = SnapGeneParser.stripHTMLTags(rawVal)
                if !cleaned.isEmpty {
                    if let existing = qualifiers[qName], !existing.isEmpty {
                        qualifiers[qName] = "\(existing); \(cleaned)"
                    } else {
                        qualifiers[qName] = cleaned
                    }
                }
            }

        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "Q" {
            currentQualifierName = nil
        } else if elementName == "Feature" && inFeature {
            if let s = minStart, let e = maxEnd {
                let label = featureName.isEmpty
                    ? (qualifiers["gene"] ?? qualifiers["label"] ?? qualifiers["product"] ?? featureType)
                    : featureName
                features.append(SequenceFeature(
                    type: featureType,
                    label: label,
                    start: s,
                    end: e,
                    strand: featureStrand,
                    qualifiers: qualifiers
                ))
            }
            inFeature = false
        }
    }
}

private final class PrimersXMLDelegate: NSObject, XMLParserDelegate {
    var primers: [SequenceFeature] = []

    private var inPrimer = false
    private var primerName = ""
    private var primerSeq = ""
    private var seenBindings: Set<String> = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "Primer":
            inPrimer = true
            primerName = attributeDict["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Primer"
            primerSeq = attributeDict["sequence"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            seenBindings.removeAll(keepingCapacity: true)

        case "BindingSite" where inPrimer:
            // SnapGene 常对同一结合位点同时写入标准项与 simplified="1" 项，去重避免重复显示
            if attributeDict["simplified"] == "1" { return }
            guard let loc = attributeDict["location"],
                  let (s, e) = SnapGeneParser.parseRangeString(loc) else { return }
            let boundStrand = attributeDict["boundStrand"] ?? "0"
            let strand = (boundStrand == "1") ? -1 : 1
            let dedupKey = "\(s)-\(e)-\(strand)"
            guard seenBindings.insert(dedupKey).inserted else { return }

            var quals: [String: String] = [:]
            if !primerSeq.isEmpty { quals["sequence"] = primerSeq }
            if let tm = attributeDict["meltingTemperature"], !tm.isEmpty {
                quals["Tm"] = "\(tm) °C"
            }
            primers.append(SequenceFeature(
                type: "primer_bind",
                label: primerName,
                start: s,
                end: e,
                strand: strand,
                qualifiers: quals
            ))

        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "Primer" {
            inPrimer = false
        }
    }
}

private final class NotesXMLDelegate: NSObject, XMLParserDelegate {
    var notes = SnapGeneNotes()
    private var currentElement = ""
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let cleaned = SnapGeneParser.stripHTMLTags(buffer)
        switch elementName {
        case "CustomMapLabel":
            if !cleaned.isEmpty { notes.customMapLabel = cleaned }
        case "AccessionNumber":
            if !cleaned.isEmpty { notes.accessionNumber = cleaned }
        case "Description":
            if !cleaned.isEmpty { notes.descriptionText = cleaned }
        case "Comments":
            if !cleaned.isEmpty { notes.commentsText = cleaned }
        default:
            break
        }
        currentElement = ""
        buffer = ""
    }
}
