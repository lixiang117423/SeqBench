import AppKit
import CoreGraphics
import Foundation
import SeqBenchCore

/// 比对换行视图高清矢量 PDF（同步支持 MacVector Classic 彩色方格、细边框与 IUPAC 共识行）与 PNG 导出器
public enum AlignmentPDFExporter {
    public static func toPDFData(alignment: AlignmentResult, config: AlignmentViewConfig) -> Data {
        let pageSize = CGSize(width: 842, height: 595) // A4 Landscape (pt)
        let margin: CGFloat = 28
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        let fontSize = min(10.0, max(7.0, config.fontSize - 2.5))
        let monoFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let labelFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let rulerFont = NSFontManager.shared.convert(NSFont.systemFont(ofSize: max(7.0, fontSize - 1.5)), toHaveTrait: .italicFontMask)
        let consLabelFont = NSFontManager.shared.convert(NSFont.systemFont(ofSize: fontSize, weight: .bold), toHaveTrait: .italicFontMask)
        let smallFont = NSFont.monospacedSystemFont(ofSize: max(6.5, fontSize - 2.0), weight: .regular)

        let glyphW = ceil(("W" as NSString).size(withAttributes: [.font: monoFont]).width)
        let cellW = config.showCellBorders ? (glyphW + 3.5) : (glyphW + 1.5)
        let rowH = ceil(fontSize * 1.55)
        let nameW = min(145.0, config.nameColumnWidth)
        let blockGap: CGFloat = 4.5

        let lineLen = max(20, min(120, config.lineLength))
        let totalCols = alignment.alignmentLength
        let totalBlocks = max(1, Int(ceil(Double(totalCols) / Double(lineLen))))
        let nSeq = alignment.sequences.count
        let matrices = alignment.sequences.map { Array($0.rawSequence) }
        let consensusChars = Array(alignment.consensus)
        let iupacChars = Array(alignment.iupacConsensus)
        let conservedFlags = alignment.isColumnConserved
        let logoColumns = config.consensusStyle.showsSeqLogo ? alignment.logoColumns : []
        let refRow = min(max(0, config.referenceRowIndex), max(0, nSeq - 1))

        let logoH: CGFloat = config.consensusStyle.showsSeqLogo ? max(28.0, rowH * 2.8) : 0.0
        var blockH = CGFloat(nSeq) * rowH + 20.0
        if config.showRuler { blockH += rowH }
        if config.consensusStyle.showsSeqLogo { blockH += logoH + 6.0 }
        if config.consensusStyle.showsClassicRow { blockH += rowH + 4.0 }

        func beginPage(pageIndex: Int) {
            ctx.beginPDFPage(nil)
            ctx.translateBy(x: 0, y: pageSize.height)
            ctx.scaleBy(x: 1.0, y: -1.0)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

            NSColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: pageSize))

            let header = "\(alignment.name)  |  \(nSeq) sequences × \(totalCols) cols  |  Page \(pageIndex)"
            (header as NSString).draw(
                at: NSPoint(x: margin, y: 12),
                withAttributes: [.font: NSFont.systemFont(ofSize: 9.0, weight: .semibold), .foregroundColor: NSColor.darkGray]
            )
        }

        func endPage() {
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }

        var pageIdx = 1
        var cursorY: CGFloat = margin + 8
        beginPage(pageIndex: pageIdx)

        let originX = margin + nameW + 10
        func colX(_ localCol: Int) -> CGFloat {
            let gaps = config.blockingSize > 0 ? (localCol / config.blockingSize) : 0
            return originX + CGFloat(localCol) * cellW + CGFloat(gaps) * blockGap
        }

        let nameStyle = NSMutableParagraphStyle()
        nameStyle.lineBreakMode = .byTruncatingMiddle
        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right
        let rulerColor = NSColor(calibratedRed: 0.80, green: 0.10, blue: 0.12, alpha: 1)

        for b in 0..<totalBlocks {
            if cursorY + blockH > pageSize.height - margin && cursorY > margin + 20 {
                endPage()
                pageIdx += 1
                beginPage(pageIndex: pageIdx)
                cursorY = margin + 8
            }

            let startCol = b * lineLen
            let endCol = min(totalCols, startCol + lineLen)
            let countInBlock = endCol - startCol
            var y = cursorY

            if config.showRuler {
                for localCol in 0..<countInBlock {
                    let pos = startCol + localCol + 1
                    if pos % 10 == 0 {
                        let s = "\(pos)" as NSString
                        let sz = s.size(withAttributes: [.font: rulerFont])
                        s.draw(
                            at: NSPoint(x: colX(localCol) + (cellW - sz.width) / 2.0, y: y + 1),
                            withAttributes: [.font: rulerFont, .foregroundColor: rulerColor]
                        )
                    }
                }
                y += rowH
            }

            for row in 0..<nSeq {
                let nameRect = NSRect(x: margin, y: y, width: nameW, height: rowH)
                NSColor(white: 0.97, alpha: 1).setFill()
                ctx.fill(nameRect)
                ctx.setStrokeColor(NSColor(white: 0.80, alpha: 1).cgColor)
                ctx.setLineWidth(0.45)
                ctx.stroke(nameRect)
                (alignment.sequences[row].name as NSString).draw(
                    in: NSRect(x: margin + 4, y: y + 2, width: nameW - 8, height: rowH),
                    withAttributes: [.font: labelFont, .foregroundColor: NSColor.black, .paragraphStyle: nameStyle]
                )

                for localCol in 0..<countInBlock {
                    let gCol = startCol + localCol
                    let ch = gCol < matrices[row].count ? matrices[row][gCol] : "-"
                    var displayCh = ch
                    var bg: NSColor = .clear
                    var fg: NSColor = .black

                    switch config.colorScheme {
                    case .macVectorClassic:
                        let refC = (refRow < matrices.count && gCol < matrices[refRow].count) ? matrices[refRow][gCol] : "-"
                        if config.useDotsForMatches && row != refRow && ch == refC && ch != "-" {
                            displayCh = "."
                            bg = NSColor(white: 0.96, alpha: 1)
                            fg = NSColor.darkGray
                        } else {
                            let p = alignment.sequenceType.isNucleic
                                ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: false)
                                : BioColorPalette.macVectorProteinColors(for: ch, isDark: false)
                            bg = p.bg; fg = p.fg
                        }
                    case .monochrome:
                        fg = (ch == "-") ? .gray : .black
                    case .bioChemistry:
                        let p = alignment.sequenceType.isNucleic
                            ? BioColorPalette.nucleotideColors(for: ch, isDark: false)
                            : BioColorPalette.proteinColors(for: ch, isDark: false)
                        bg = p.bg; fg = p.fg
                    case .diffConsensus:
                        let cons = gCol < consensusChars.count ? consensusChars[gCol] : "-"
                        if ch == cons && ch != "-" {
                            if config.useDotsForMatches { displayCh = "." }
                            bg = NSColor(white: 0.96, alpha: 1)
                            fg = NSColor.darkGray
                        } else {
                            let p = BioColorPalette.mismatchColors(for: ch, type: alignment.sequenceType, isDark: false)
                            bg = p.bg; fg = p.fg
                        }
                    case .diffReference:
                        let refC = (refRow < matrices.count && gCol < matrices[refRow].count) ? matrices[refRow][gCol] : "-"
                        if row == refRow {
                            let p = alignment.sequenceType.isNucleic
                                ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: false)
                                : BioColorPalette.macVectorProteinColors(for: ch, isDark: false)
                            bg = p.bg; fg = p.fg
                        } else if ch == refC && ch != "-" {
                            if config.useDotsForMatches { displayCh = "." }
                            bg = NSColor(white: 0.96, alpha: 1)
                            fg = NSColor.darkGray
                        } else {
                            let p = BioColorPalette.mismatchColors(for: ch, type: alignment.sequenceType, isDark: false)
                            bg = p.bg; fg = p.fg
                        }
                    }

                    let cellRect = NSRect(x: colX(localCol), y: y, width: cellW, height: rowH)
                    if bg != .clear {
                        bg.setFill()
                        ctx.fill(cellRect)
                    }
                    if config.showCellBorders {
                        ctx.setStrokeColor(NSColor(white: 0.25, alpha: 0.45).cgColor)
                        ctx.setLineWidth(0.45)
                        ctx.stroke(cellRect)
                    }
                    let s = String(displayCh) as NSString
                    let sz = s.size(withAttributes: [.font: monoFont])
                    s.draw(
                        at: NSPoint(x: cellRect.minX + (cellW - sz.width) / 2.0, y: cellRect.minY + (rowH - sz.height) / 2.0),
                        withAttributes: [.font: monoFont, .foregroundColor: fg]
                    )
                }

                if config.showEndCoordinates {
                    let endPos = alignment.ungappedEndPosition(row: row, upToColumn: endCol - 1)
                    ("\(endPos)" as NSString).draw(
                        at: NSPoint(x: colX(countInBlock - 1) + cellW + 6, y: y + 2),
                        withAttributes: [.font: smallFont, .foregroundColor: NSColor.gray]
                    )
                }
                y += rowH
            }

            if config.consensusStyle.showsSeqLogo {
                y += 4
                let maxBits = alignment.sequenceType.isNucleic ? log2(4.0) : log2(20.0)
                let axisRect = NSRect(x: margin, y: y, width: nameW, height: logoH)
                SeqLogoRenderer.drawLogoAxis(
                    in: ctx,
                    labelRect: axisRect,
                    maxBits: maxBits,
                    useBits: config.consensusStyle.usesBitsScale,
                    isDark: false
                )
                for localCol in 0..<countInBlock {
                    let gCol = startCol + localCol
                    guard gCol < logoColumns.count else { continue }
                    let logoRect = NSRect(x: colX(localCol), y: y, width: cellW, height: logoH)
                    SeqLogoRenderer.drawColumnLogo(
                        in: ctx,
                        profile: logoColumns[gCol],
                        rect: logoRect,
                        useBits: config.consensusStyle.usesBitsScale,
                        seqType: alignment.sequenceType,
                        colorScheme: config.colorScheme,
                        isDark: false
                    )
                }
                y += logoH + 2
            }

            if config.consensusStyle.showsClassicRow {
                y += 3
                ("consensus" as NSString).draw(
                    in: NSRect(x: margin, y: y + 2, width: nameW - 4, height: rowH),
                    withAttributes: [.font: consLabelFont, .foregroundColor: NSColor.black, .paragraphStyle: rightStyle]
                )
                for localCol in 0..<countInBlock {
                    let gCol = startCol + localCol
                    let ch = (config.showIUPACConsensus && gCol < iupacChars.count)
                        ? iupacChars[gCol]
                        : (gCol < consensusChars.count ? consensusChars[gCol] : "-")
                    let isCons = gCol < conservedFlags.count ? conservedFlags[gCol] : false
                    let cellRect = NSRect(x: colX(localCol), y: y, width: cellW, height: rowH)

                    let bg: NSColor
                    let fg: NSColor
                    if isCons && config.colorScheme != .monochrome {
                        let p = alignment.sequenceType.isNucleic
                            ? BioColorPalette.macVectorNucleotideColors(for: ch, isDark: false)
                            : BioColorPalette.macVectorProteinColors(for: ch, isDark: false)
                        bg = p.bg; fg = p.fg
                    } else {
                        bg = .white; fg = .black
                    }
                    bg.setFill()
                    ctx.fill(cellRect)
                    ctx.setStrokeColor(NSColor(white: 0.25, alpha: 0.65).cgColor)
                    ctx.setLineWidth(0.5)
                    ctx.stroke(cellRect)

                    let s = String(ch) as NSString
                    let sz = s.size(withAttributes: [.font: monoFont])
                    s.draw(
                        at: NSPoint(x: cellRect.minX + (cellW - sz.width) / 2.0, y: cellRect.minY + (rowH - sz.height) / 2.0),
                        withAttributes: [.font: monoFont, .foregroundColor: fg]
                    )
                }
            }

            cursorY += blockH
        }

        endPage()
        ctx.closePDF()
        return mutableData as Data
    }

    public static func toPNGData(alignment: AlignmentResult, config: AlignmentViewConfig, scale: CGFloat = 2.0) -> Data? {
        let pdfData = toPDFData(alignment: alignment, config: config)
        guard let imageRep = NSPDFImageRep(data: pdfData) else { return nil }
        let bounds = imageRep.bounds
        let pxW = max(1, Int(ceil(bounds.width * scale)))
        let pxH = max(1, Int(ceil(bounds.height * scale)))

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: pxW, height: pxH).fill()
        imageRep.draw(in: NSRect(x: 0, y: 0, width: pxW, height: pxH))
        NSGraphicsContext.restoreGraphicsState()

        return bitmap.representation(using: .png, properties: [:])
    }
}
