#!/usr/bin/env swift
// SeqBench 原生 macOS 应用图标生成器（输出全套 10 种分辨率 .iconset PNG 供 iconutil 打包 .icns）

import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIconImage(pixelSize: Int) -> NSImage {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    // 统一按 1024×1024 逻辑坐标绘制，保证各尺寸缩放锐利一致
    let scale = size / 1024.0
    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS Big Sur ~ macOS 27 图标网格安全外边距（~100pt）与平滑超椭圆圆角
    let inset: CGFloat = 96.0
    let iconRect = CGRect(x: inset, y: inset, width: 1024.0 - inset * 2.0, height: 1024.0 - inset * 2.0)
    let cornerRadius: CGFloat = 188.0
    let squirclePath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // 1. 外部柔和投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0, green: 0.05, blue: 0.14, alpha: 0.36))
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.14, blue: 0.28, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. 深海靛蓝 → 液态宝石蓝 → 极光青翠多段渐变背景
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.04, green: 0.11, blue: 0.24, alpha: 1.0), // 深海靛蓝
        CGColor(red: 0.06, green: 0.29, blue: 0.49, alpha: 1.0), // 宝石蓝
        CGColor(red: 0.07, green: 0.56, blue: 0.48, alpha: 1.0)  // 极光翠
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.54, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
        options: []
    )

    // 顶部液态玻璃柔和反光高光弧
    let glowColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.28),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: 512, y: 880),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 760),
        endRadius: 520,
        options: []
    )

    // 底层微弱序列网格纹（呼应多序列比对工作台）
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06))
    ctx.setLineWidth(2.0)
    for step in stride(from: iconRect.minX + 64, to: iconRect.maxX, by: 64) {
        ctx.move(to: CGPoint(x: step, y: iconRect.minY))
        ctx.addLine(to: CGPoint(x: step, y: iconRect.maxY))
    }
    for step in stride(from: iconRect.minY + 64, to: iconRect.maxY, by: 64) {
        ctx.move(to: CGPoint(x: iconRect.minX, y: step))
        ctx.addLine(to: CGPoint(x: iconRect.maxX, y: step))
    }
    ctx.strokePath()

    // 3. 中央 DNA 双螺旋与四色碱基对齐横条（黄 A / 红 T / 绿 G / 蓝 C）
    let rungSpecs: [(y: CGFloat, color: CGColor)] = [
        (720, CGColor(red: 1.00, green: 0.88, blue: 0.20, alpha: 1.0)), // A 黄
        (582, CGColor(red: 0.94, green: 0.26, blue: 0.30, alpha: 1.0)), // T 红
        (442, CGColor(red: 0.20, green: 0.82, blue: 0.44, alpha: 1.0)), // G 绿
        (304, CGColor(red: 0.24, green: 0.56, blue: 0.98, alpha: 1.0))  // C 蓝
    ]

    func strand1X(forY y: CGFloat) -> CGFloat {
        let t = (y - 220.0) / 584.0
        return 512.0 + sin(t * .pi * 1.65 - 0.35) * 185.0
    }

    func strand2X(forY y: CGFloat) -> CGFloat {
        let t = (y - 220.0) / 584.0
        return 512.0 - sin(t * .pi * 1.65 - 0.35) * 185.0
    }

    // 绘制四色圆角碱基配对横条
    for spec in rungSpecs {
        let x1 = strand1X(forY: spec.y)
        let x2 = strand2X(forY: spec.y)
        let minX = min(x1, x2) + 12
        let width = max(44, abs(x2 - x1) - 24)
        let barRect = CGRect(x: minX, y: spec.y - 26, width: width, height: 52)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: 26, cornerHeight: 26, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.30))
        ctx.addPath(barPath)
        ctx.setFillColor(spec.color)
        ctx.fillPath()
        ctx.restoreGState()

        // 碱基横条顶部高光
        ctx.saveGState()
        ctx.addPath(barPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.45))
        ctx.setLineWidth(3.5)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 绘制两条晶莹磨砂白 DNA 磷酸骨架曲线
    func drawBackbone(_ xFunc: (CGFloat) -> CGFloat, alpha: CGFloat) {
        let path = CGMutablePath()
        let samples = 60
        for i in 0...samples {
            let y = 230.0 + CGFloat(i) / CGFloat(samples) * 564.0
            let pt = CGPoint(x: xFunc(y), y: y)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: CGColor(red: 0, green: 0.06, blue: 0.14, alpha: 0.38))
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 0.96, green: 0.99, blue: 1.0, alpha: alpha))
        ctx.setLineWidth(44.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    drawBackbone(strand2X, alpha: 0.78)
    drawBackbone(strand1X, alpha: 0.96)

    ctx.restoreGState()

    // 4. 外缘玻璃内发光描边
    ctx.saveGState()
    let rimPath = CGPath(roundedRect: iconRect.insetBy(dx: 2, dy: 2), cornerWidth: cornerRadius - 2, cornerHeight: cornerRadius - 2, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
    ctx.setLineWidth(4.0)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: NSSize(width: pixelSize, height: pixelSize))
    image.addRepresentation(rep)
    return image
}

let entries: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for entry in entries {
    let img = renderIconImage(pixelSize: entry.pixels)
    guard let tiff = img.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode \(entry.name)\n", stderr)
        exit(1)
    }
    let dest = outputDir.appendingPathComponent(entry.name)
    try png.write(to: dest, options: .atomic)
}

print("Generated 10 iconset PNGs in \(outputDir.path)")
