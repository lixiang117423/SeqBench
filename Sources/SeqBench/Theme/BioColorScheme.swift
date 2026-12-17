import AppKit
import SwiftUI
import SeqBenchCore

/// 序列与比对着色的配色方案（默认 MacVector Classic 彩色方格）
public enum AlignmentColorScheme: String, CaseIterable, Identifiable {
    case macVectorClassic = "MacVector Classic"
    case diffConsensus = "Diff vs Consensus"
    case diffReference = "Diff vs Reference"
    case bioChemistry = "Soft Pastel / ClustalX"
    case monochrome = "Monochrome"

    public var id: String { rawValue }

    public func localizedName(_ lang: AppLanguage) -> String {
        switch self {
        case .macVectorClassic: return lang.t("MacVector 经典方格", "MacVector Classic")
        case .diffConsensus: return lang.t("与一致序列差异高亮", "Diff vs Consensus")
        case .diffReference: return lang.t("与参考序列差异高亮", "Diff vs Reference")
        case .bioChemistry: return lang.t("柔和色盲友好 / ClustalX", "Soft Pastel / ClustalX")
        case .monochrome: return lang.t("黑白高对比", "Monochrome")
        }
    }
}

/// 适配深浅色模式的高对比度生物序列配色工具
public enum BioColorPalette {
    /// MacVector 经典高辨识度核酸方格配色（A 黄 / T 红 / G 绿 / C 蓝）
    public static func macVectorNucleotideColors(for ch: Character, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        switch ch {
        case "A":
            return (NSColor(calibratedRed: 1.00, green: 0.89, blue: 0.17, alpha: 1), NSColor(calibratedRed: 0.07, green: 0.07, blue: 0.07, alpha: 1))
        case "T", "U":
            return (NSColor(calibratedRed: 0.86, green: 0.12, blue: 0.16, alpha: 1), .white)
        case "G":
            return (NSColor(calibratedRed: 0.15, green: 0.72, blue: 0.29, alpha: 1), NSColor(calibratedRed: 0.05, green: 0.08, blue: 0.05, alpha: 1))
        case "C":
            return (NSColor(calibratedRed: 0.06, green: 0.21, blue: 0.84, alpha: 1), .white)
        case "-":
            return isDark
                ? (NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.19, alpha: 1), NSColor.secondaryLabelColor)
                : (NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.97, alpha: 1), NSColor.secondaryLabelColor)
        default:
            return isDark
                ? (NSColor(calibratedRed: 0.18, green: 0.19, blue: 0.22, alpha: 1), NSColor.labelColor)
                : (.white, NSColor.labelColor)
        }
    }

    /// MacVector 风格高对比度蛋白质理化方格配色
    public static func macVectorProteinColors(for ch: Character, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        switch ch {
        // 疏水（鲜蓝）
        case "A", "I", "L", "M", "F", "W", "V":
            return (NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.86, alpha: 1), .white)
        // 正电（鲜红）
        case "K", "R":
            return (NSColor(calibratedRed: 0.85, green: 0.18, blue: 0.22, alpha: 1), .white)
        // 负电（洋红）
        case "E", "D":
            return (NSColor(calibratedRed: 0.72, green: 0.20, blue: 0.72, alpha: 1), .white)
        // 极性（鲜绿）
        case "N", "Q", "S", "T":
            return (NSColor(calibratedRed: 0.16, green: 0.68, blue: 0.34, alpha: 1), NSColor(calibratedRed: 0.05, green: 0.08, blue: 0.05, alpha: 1))
        // 半胱氨酸（粉红）
        case "C":
            return (NSColor(calibratedRed: 0.94, green: 0.48, blue: 0.64, alpha: 1), NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.07, alpha: 1))
        // 甘氨酸（亮橙）
        case "G":
            return (NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.14, alpha: 1), NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.04, alpha: 1))
        // 脯氨酸（亮黄）
        case "P":
            return (NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.20, alpha: 1), NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.04, alpha: 1))
        // 芳香/组氨酸（青色）
        case "H", "Y":
            return (NSColor(calibratedRed: 0.10, green: 0.66, blue: 0.70, alpha: 1), .white)
        // 终止符
        case "*":
            return (NSColor(calibratedRed: 0.20, green: 0.20, blue: 0.22, alpha: 1), .white)
        case "-":
            return isDark
                ? (NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.19, alpha: 1), NSColor.secondaryLabelColor)
                : (NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.97, alpha: 1), NSColor.secondaryLabelColor)
        default:
            return isDark
                ? (NSColor(calibratedRed: 0.22, green: 0.23, blue: 0.26, alpha: 1), NSColor.labelColor)
                : (.white, NSColor.labelColor)
        }
    }

    /// 柔和色盲友好核酸配色（单序列查看器 & Soft Pastel 模式）
    public static func nucleotideColors(for ch: Character, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        switch ch {
        case "A":
            return isDark
                ? (NSColor(calibratedRed: 0.14, green: 0.45, blue: 0.40, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.80, green: 0.94, blue: 0.90, alpha: 1), NSColor(calibratedRed: 0.06, green: 0.32, blue: 0.27, alpha: 1))
        case "C":
            return isDark
                ? (NSColor(calibratedRed: 0.15, green: 0.38, blue: 0.62, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.82, green: 0.90, blue: 0.98, alpha: 1), NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.48, alpha: 1))
        case "G":
            return isDark
                ? (NSColor(calibratedRed: 0.62, green: 0.42, blue: 0.10, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.99, green: 0.92, blue: 0.78, alpha: 1), NSColor(calibratedRed: 0.48, green: 0.28, blue: 0.03, alpha: 1))
        case "T", "U":
            return isDark
                ? (NSColor(calibratedRed: 0.66, green: 0.22, blue: 0.26, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.98, green: 0.84, blue: 0.85, alpha: 1), NSColor(calibratedRed: 0.55, green: 0.12, blue: 0.16, alpha: 1))
        case "-":
            return (.clear, NSColor.tertiaryLabelColor)
        default:
            return isDark
                ? (NSColor(white: 0.25, alpha: 1), NSColor(white: 0.85, alpha: 1))
                : (NSColor(white: 0.92, alpha: 1), NSColor(white: 0.30, alpha: 1))
        }
    }

    /// 柔和 ClustalX 风格蛋白质理化性质配色
    public static func proteinColors(for ch: Character, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        switch ch {
        case "A", "I", "L", "M", "F", "W", "V":
            return isDark
                ? (NSColor(calibratedRed: 0.18, green: 0.38, blue: 0.64, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.82, green: 0.90, blue: 0.98, alpha: 1), NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.48, alpha: 1))
        case "K", "R":
            return isDark
                ? (NSColor(calibratedRed: 0.68, green: 0.22, blue: 0.24, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.98, green: 0.84, blue: 0.85, alpha: 1), NSColor(calibratedRed: 0.55, green: 0.12, blue: 0.15, alpha: 1))
        case "E", "D":
            return isDark
                ? (NSColor(calibratedRed: 0.54, green: 0.22, blue: 0.56, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.95, green: 0.84, blue: 0.96, alpha: 1), NSColor(calibratedRed: 0.42, green: 0.12, blue: 0.45, alpha: 1))
        case "N", "Q", "S", "T":
            return isDark
                ? (NSColor(calibratedRed: 0.15, green: 0.48, blue: 0.34, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.82, green: 0.95, blue: 0.88, alpha: 1), NSColor(calibratedRed: 0.07, green: 0.35, blue: 0.22, alpha: 1))
        case "C":
            return isDark
                ? (NSColor(calibratedRed: 0.68, green: 0.36, blue: 0.50, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.99, green: 0.87, blue: 0.92, alpha: 1), NSColor(calibratedRed: 0.55, green: 0.18, blue: 0.34, alpha: 1))
        case "G":
            return isDark
                ? (NSColor(calibratedRed: 0.68, green: 0.42, blue: 0.12, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.99, green: 0.91, blue: 0.78, alpha: 1), NSColor(calibratedRed: 0.52, green: 0.28, blue: 0.04, alpha: 1))
        case "P":
            return isDark
                ? (NSColor(calibratedRed: 0.56, green: 0.52, blue: 0.14, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.78, alpha: 1), NSColor(calibratedRed: 0.42, green: 0.36, blue: 0.04, alpha: 1))
        case "H", "Y":
            return isDark
                ? (NSColor(calibratedRed: 0.14, green: 0.48, blue: 0.52, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.82, green: 0.94, blue: 0.96, alpha: 1), NSColor(calibratedRed: 0.07, green: 0.34, blue: 0.38, alpha: 1))
        case "-":
            return (.clear, NSColor.tertiaryLabelColor)
        default:
            return (.clear, NSColor.labelColor)
        }
    }

    /// 差异高亮模式下的突变位点鲜明色
    public static func mismatchColors(for ch: Character, type: SequenceType, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        if ch == "-" {
            return isDark
                ? (NSColor(calibratedRed: 0.42, green: 0.18, blue: 0.20, alpha: 0.85), NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.78, alpha: 1))
                : (NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.87, alpha: 1), NSColor(calibratedRed: 0.65, green: 0.10, blue: 0.14, alpha: 1))
        }
        return type.isNucleic
            ? macVectorNucleotideColors(for: ch, isDark: isDark)
            : macVectorProteinColors(for: ch, isDark: isDark)
    }

    /// Sequence Logo 堆叠字母高对比前景色（与 MacVector/WebLogo 语义一致，兼顾深浅背景清晰度）
    public static func seqLogoColor(
        for ch: Character,
        seqType: SequenceType,
        colorScheme: AlignmentColorScheme,
        isDark: Bool
    ) -> NSColor {
        if colorScheme == .monochrome {
            return NSColor.labelColor
        }
        if seqType.isNucleic {
            switch ch {
            case "A":
                return isDark
                    ? NSColor(calibratedRed: 1.00, green: 0.85, blue: 0.22, alpha: 1)
                    : NSColor(calibratedRed: 0.84, green: 0.59, blue: 0.00, alpha: 1)
            case "T", "U":
                return isDark
                    ? NSColor(calibratedRed: 1.00, green: 0.34, blue: 0.36, alpha: 1)
                    : NSColor(calibratedRed: 0.84, green: 0.12, blue: 0.16, alpha: 1)
            case "G":
                return isDark
                    ? NSColor(calibratedRed: 0.22, green: 0.82, blue: 0.38, alpha: 1)
                    : NSColor(calibratedRed: 0.09, green: 0.58, blue: 0.23, alpha: 1)
            case "C":
                return isDark
                    ? NSColor(calibratedRed: 0.32, green: 0.64, blue: 1.00, alpha: 1)
                    : NSColor(calibratedRed: 0.08, green: 0.28, blue: 0.82, alpha: 1)
            default:
                return NSColor.secondaryLabelColor
            }
        } else {
            switch ch {
            // 疏水（蓝）
            case "A", "I", "L", "M", "F", "W", "V":
                return isDark
                    ? NSColor(calibratedRed: 0.36, green: 0.68, blue: 1.00, alpha: 1)
                    : NSColor(calibratedRed: 0.12, green: 0.38, blue: 0.82, alpha: 1)
            // 正电（红）
            case "K", "R":
                return isDark
                    ? NSColor(calibratedRed: 1.00, green: 0.36, blue: 0.38, alpha: 1)
                    : NSColor(calibratedRed: 0.82, green: 0.14, blue: 0.18, alpha: 1)
            // 负电（紫红）
            case "E", "D":
                return isDark
                    ? NSColor(calibratedRed: 0.88, green: 0.42, blue: 0.90, alpha: 1)
                    : NSColor(calibratedRed: 0.66, green: 0.16, blue: 0.68, alpha: 1)
            // 极性（绿）
            case "N", "Q", "S", "T":
                return isDark
                    ? NSColor(calibratedRed: 0.24, green: 0.82, blue: 0.46, alpha: 1)
                    : NSColor(calibratedRed: 0.10, green: 0.58, blue: 0.28, alpha: 1)
            // 半胱氨酸（粉红）
            case "C":
                return isDark
                    ? NSColor(calibratedRed: 1.00, green: 0.52, blue: 0.70, alpha: 1)
                    : NSColor(calibratedRed: 0.82, green: 0.28, blue: 0.48, alpha: 1)
            // 甘氨酸（橙）
            case "G":
                return isDark
                    ? NSColor(calibratedRed: 1.00, green: 0.64, blue: 0.20, alpha: 1)
                    : NSColor(calibratedRed: 0.86, green: 0.44, blue: 0.04, alpha: 1)
            // 脯氨酸（琥珀金）
            case "P":
                return isDark
                    ? NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.24, alpha: 1)
                    : NSColor(calibratedRed: 0.78, green: 0.58, blue: 0.02, alpha: 1)
            // 芳香/组氨酸（青）
            case "H", "Y":
                return isDark
                    ? NSColor(calibratedRed: 0.22, green: 0.82, blue: 0.86, alpha: 1)
                    : NSColor(calibratedRed: 0.06, green: 0.54, blue: 0.58, alpha: 1)
            default:
                return NSColor.secondaryLabelColor
            }
        }
    }

    /// 起始/终止密码子翻译高亮色
    public static func translationColors(isStart: Bool, isStop: Bool, isDark: Bool) -> (bg: NSColor, fg: NSColor) {
        if isStop {
            return isDark
                ? (NSColor(calibratedRed: 0.72, green: 0.18, blue: 0.22, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.84, alpha: 1), NSColor(calibratedRed: 0.65, green: 0.08, blue: 0.12, alpha: 1))
        }
        if isStart {
            return isDark
                ? (NSColor(calibratedRed: 0.14, green: 0.52, blue: 0.32, alpha: 1), .white)
                : (NSColor(calibratedRed: 0.80, green: 0.95, blue: 0.85, alpha: 1), NSColor(calibratedRed: 0.06, green: 0.38, blue: 0.18, alpha: 1))
        }
        return (.clear, NSColor.secondaryLabelColor)
    }
}
