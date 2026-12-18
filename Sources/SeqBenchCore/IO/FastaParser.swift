import Foundation

public enum SequenceParseError: LocalizedError {
    case emptyInput
    case invalidFormat(String)
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "The input contains no valid sequence data."
        case .invalidFormat(let detail):
            return "Invalid sequence format: \(detail)"
        case .unreadableFile(let path):
            return "Unable to read sequence file at \(path)."
        }
    }
}

/// FASTA 格式高性能解析与序列化器（单趟 UTF-8 查表 + 原始指针写入，零多余拷贝）
public enum FastaParser {
    /// 256 字节 ASCII 清洗查表：0=跳过，45='-'，42='*'，65...90='A'...'Z'
    private static let asciiCleanTable: [UInt8] = {
        var tbl = [UInt8](repeating: 0, count: 256)
        for b in 65...90 { tbl[b] = UInt8(b) }        // A-Z
        for b in 97...122 { tbl[b] = UInt8(b - 32) }  // a-z -> A-Z
        tbl[45] = 45 // '-'
        tbl[46] = 45 // '.' -> '-'
        tbl[42] = 42 // '*'
        return tbl
    }()

    /// 直接从原始 Data（支持 mmap）单趟解析 FASTA
    public static func parse(data: Data) throws -> [SequenceRecord] {
        guard !data.isEmpty else {
            throw SequenceParseError.emptyInput
        }
        return try data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            return try parse(utf8Bytes: bytes)
        }
    }

    /// 解析 FASTA 文本（兼容 BOM、CRLF 及无 '>' 头的纯序列输入）
    public static func parse(_ text: String) throws -> [SequenceRecord] {
        if let records = try text.utf8.withContiguousStorageIfAvailable({ buf -> [SequenceRecord] in
            try parse(utf8Bytes: buf)
        }) {
            return records
        }
        let bytes = Array(text.utf8)
        return try bytes.withUnsafeBufferPointer { buf in
            try parse(utf8Bytes: buf)
        }
    }

    /// 单趟 UTF-8 字节状态机解析器（256B LUT + 可复用原生内存缓冲，避免每字节 COW 检查）
    static func parse(utf8Bytes: UnsafeBufferPointer<UInt8>) throws -> [SequenceRecord] {
        let count = utf8Bytes.count
        guard count > 0, let base = utf8Bytes.baseAddress else {
            throw SequenceParseError.emptyInput
        }

        // 跳过 UTF-8 BOM (EF BB BF)
        var i = 0
        if count >= 3 && base[0] == 0xEF && base[1] == 0xBB && base[2] == 0xBF {
            i = 3
        }

        var records: [SequenceRecord] = []
        var sawHeader = false
        var currentName: String?
        var currentDesc = ""

        // 手动管理单块复用原始字节缓冲，彻底消除每字节 Array.append COW 开销
        var bufCap = max(4_096, min(count, 262_144))
        var seqPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: bufCap)
        defer { seqPtr.deallocate() }
        var writeIdx = 0
        var gapCount = 0

        @inline(__always)
        func ensureCapacity(extra: Int) {
            let needed = writeIdx + extra
            if needed <= bufCap { return }
            var newCap = bufCap
            while newCap < needed { newCap &*= 2 }
            let newPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: newCap)
            if writeIdx > 0 {
                newPtr.initialize(from: seqPtr, count: writeIdx)
            }
            seqPtr.deallocate()
            seqPtr = newPtr
            bufCap = newCap
        }

        @inline(__always)
        func flushCurrent() {
            guard let name = currentName else { return }
            if writeIdx > 0 {
                let slice = UnsafeBufferPointer(start: seqPtr, count: writeIdx)
                let seqType = SequenceTypeDetector.detect(utf8Bytes: slice)
                let seqStr = String(decoding: slice, as: UTF8.self)
                records.append(SequenceRecord(
                    name: name,
                    description: currentDesc,
                    precleanedSequence: seqStr,
                    ungappedLength: writeIdx - gapCount,
                    hasGaps: gapCount > 0,
                    type: seqType
                ))
            }
            currentName = nil
            currentDesc = ""
            writeIdx = 0
            gapCount = 0
        }

        asciiCleanTable.withUnsafeBufferPointer { lutBuf in
            guard let lut = lutBuf.baseAddress else { return }

            while i < count {
                // 定位当前行 [lineStart, lineEnd)
                let lineStart = i
                while i < count && base[i] != 10 && base[i] != 13 { // '\n', '\r'
                    i &+= 1
                }
                let lineEnd = i
                if i < count {
                    if base[i] == 13 && (i &+ 1) < count && base[i &+ 1] == 10 {
                        i &+= 2
                    } else {
                        i &+= 1
                    }
                }

                // 去除行首空白（空格、制表符）
                var s = lineStart
                while s < lineEnd && (base[s] == 32 || base[s] == 9) {
                    s &+= 1
                }
                if s >= lineEnd { continue }

                if base[s] == 62 { // '>'
                    if !sawHeader {
                        writeIdx = 0
                        gapCount = 0
                        sawHeader = true
                    } else {
                        flushCurrent()
                    }

                    var hStart = s &+ 1
                    while hStart < lineEnd && (base[hStart] == 32 || base[hStart] == 9) {
                        hStart &+= 1
                    }
                    var hEnd = lineEnd
                    while hEnd > hStart && (base[hEnd &- 1] == 32 || base[hEnd &- 1] == 9) {
                        hEnd &-= 1
                    }

                    if hStart >= hEnd {
                        currentName = "Sequence_\(records.count + 1)"
                        currentDesc = ""
                    } else {
                        var split = hStart
                        while split < hEnd && base[split] != 32 && base[split] != 9 {
                            split &+= 1
                        }
                        let nameBuf = UnsafeBufferPointer(start: base + hStart, count: split - hStart)
                        currentName = String(decoding: nameBuf, as: UTF8.self)
                        if split < hEnd {
                            var dStart = split &+ 1
                            while dStart < hEnd && (base[dStart] == 32 || base[dStart] == 9) {
                                dStart &+= 1
                            }
                            if dStart < hEnd {
                                let descBuf = UnsafeBufferPointer(start: base + dStart, count: hEnd - dStart)
                                currentDesc = String(decoding: descBuf, as: UTF8.self)
                            } else {
                                currentDesc = ""
                            }
                        } else {
                            currentDesc = ""
                        }
                    }
                } else if !sawHeader || currentName != nil {
                    let lineLen = lineEnd - s
                    ensureCapacity(extra: lineLen)
                    var p = s
                    var w = writeIdx
                    var g = gapCount
                    while p < lineEnd {
                        let mapped = lut[Int(base[p])]
                        if mapped != 0 {
                            seqPtr[w] = mapped
                            w &+= 1
                            if mapped == 45 { g &+= 1 }
                        }
                        p &+= 1
                    }
                    writeIdx = w
                    gapCount = g
                }
            }
        }

        if sawHeader {
            flushCurrent()
            guard !records.isEmpty else {
                throw SequenceParseError.emptyInput
            }
            return records
        } else {
            guard writeIdx > 0 else {
                throw SequenceParseError.emptyInput
            }
            let slice = UnsafeBufferPointer(start: seqPtr, count: writeIdx)
            let seqType = SequenceTypeDetector.detect(utf8Bytes: slice)
            let seqStr = String(decoding: slice, as: UTF8.self)
            return [SequenceRecord(
                name: "Untitled_1",
                description: "",
                precleanedSequence: seqStr,
                ungappedLength: writeIdx - gapCount,
                hasGaps: gapCount > 0,
                type: seqType
            )]
        }
    }

    /// 导出标准 FASTA 文本（UTF-8 直接切片）
    public static func format(_ records: [SequenceRecord], lineWidth: Int = 80) -> String {
        let width = max(20, lineWidth)
        var outBytes: [UInt8] = []
        var estimatedSize = 0
        for rec in records {
            estimatedSize += rec.name.utf8.count + rec.description.utf8.count + rec.length + (rec.length / width) + 8
        }
        outBytes.reserveCapacity(estimatedSize)

        for rec in records {
            outBytes.append(62) // '>'
            outBytes.append(contentsOf: rec.name.utf8)
            if !rec.description.isEmpty {
                outBytes.append(32) // ' '
                outBytes.append(contentsOf: rec.description.utf8)
            }
            outBytes.append(10) // '\n'

            let appendChunks: (UnsafeBufferPointer<UInt8>) -> Void = { buf in
                var idx = 0
                let total = buf.count
                while idx < total {
                    let end = min(idx + width, total)
                    outBytes.append(contentsOf: buf[idx..<end])
                    outBytes.append(10)
                    idx = end
                }
            }

            if rec.rawSequence.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
                appendChunks(buf)
                return true
            }) == nil {
                let bytes = Array(rec.rawSequence.utf8)
                bytes.withUnsafeBufferPointer { appendChunks($0) }
            }
        }
        return String(decoding: outBytes, as: UTF8.self)
    }

    static func stripBOM(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }
}
