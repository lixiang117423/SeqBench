import Foundation

/// 湿实验加样单组分行
public struct BenchProtocolLine: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let component: String
    public let stockConc: String
    public let finalConc: String
    public let volumeUl: Double
    public let note: String

    public init(component: String, stockConc: String, finalConc: String, volumeUl: Double, note: String = "") {
        self.id = component
        self.component = component
        self.stockConc = stockConc
        self.finalConc = finalConc
        self.volumeUl = volumeUl
        self.note = note
    }
}

/// 湿实验加样与反应程序导出口径
public struct BenchProtocolBundle: Equatable, Sendable {
    public let title: String
    public let totalVolumeUl: Double
    public let lines: [BenchProtocolLine]
    public let warnings: [String]
    public let markdown: String
    public let tsv: String
}

/// 确定性湿实验加样方案生成器（PCR + NEB 限制性酶切）
public enum BenchProtocolGenerator {
    private static func round1(_ v: Double) -> Double {
        (v * 10.0).rounded() / 10.0
    }

    public static func generatePCRProtocol(
        sequenceName: String,
        pair: PrimerPairCandidate,
        totalVolumeUl: Int = 20,
        polymerasePreset: String = "High-Fidelity (Q5/Phusion)",
        templateConcNgPerUl: Double = 25.0,
        language: AppLanguage = .en
    ) -> BenchProtocolBundle {
        let total = Double(totalVolumeUl == 50 ? 50 : 20)
        let zh = (language == .zhHans)
        let conc = max(1.0, templateConcNgPerUl)

        let masterMix = round1(total * 0.5)
        let primerVol = round1(total * 0.05)
        let templateVol = round1(max(1.0, min(4.0, 50.0 / conc)))
        let waterVol = round1(max(0.0, total - masterMix - primerVol * 2.0 - templateVol))

        let lines: [BenchProtocolLine] = [
            BenchProtocolLine(
                component: zh ? "2× \(polymerasePreset) 预混液" : "2× \(polymerasePreset) Master Mix",
                stockConc: "2×", finalConc: "1×", volumeUl: masterMix
            ),
            BenchProtocolLine(
                component: zh ? "正向引物 (Forward)" : "Forward Primer",
                stockConc: "10 µM", finalConc: "0.5 µM", volumeUl: primerVol,
                note: "5'-\(pair.forward.sequence)-3' (Tm \(String(format: "%.1f", pair.forward.tmCelsius)) °C)"
            ),
            BenchProtocolLine(
                component: zh ? "反向引物 (Reverse)" : "Reverse Primer",
                stockConc: "10 µM", finalConc: "0.5 µM", volumeUl: primerVol,
                note: "5'-\(pair.reverse.sequence)-3' (Tm \(String(format: "%.1f", pair.reverse.tmCelsius)) °C)"
            ),
            BenchProtocolLine(
                component: zh ? "模板 DNA (\(sequenceName))" : "Template DNA (\(sequenceName))",
                stockConc: "\(String(format: "%.0f", conc)) ng/µL",
                finalConc: "\(String(format: "%.1f", round1(templateVol * conc))) ng",
                volumeUl: templateVol
            ),
            BenchProtocolLine(
                component: zh ? "无核酸酶水 (ddH₂O)" : "Nuclease-Free Water",
                stockConc: "—", finalConc: "to \(Int(total)) µL", volumeUl: waterVol
            )
        ]

        let isHiFi = polymerasePreset.hasPrefix("High-Fidelity")
        let minTm = min(pair.forward.tmCelsius, pair.reverse.tmCelsius)
        let ta = round1(max(50.0, min(72.0, isHiFi ? minTm + 1.0 : minTm - 3.0)))
        let extSec = max(15, Int(ceil((Double(pair.productLength) / 1000.0) * (isHiFi ? 30.0 : 60.0))))

        var warnings: [String] = []
        if pair.tmDifference > 3.0 {
            warnings.append(
                zh
                    ? "正反向引物 Tm 差值为 \(String(format: "%.1f", pair.tmDifference)) °C（>3 °C），建议使用梯度 PCR 优化退火温度。"
                    : "Forward/Reverse ΔTm is \(String(format: "%.1f", pair.tmDifference)) °C (>3 °C); consider gradient PCR around \(ta) °C."
            )
        }
        if pair.productGCPercent > 65.0 {
            warnings.append(
                zh
                    ? "扩增产物 GC 含量较高（\(String(format: "%.1f", pair.productGCPercent))%），建议加入 3% DMSO 或 GC Enhancer。"
                    : "High amplicon GC (\(String(format: "%.1f", pair.productGCPercent))%); consider adding 3% DMSO or GC enhancer."
            )
        }

        let title = zh
            ? "PCR 湿实验加样与扩增方案：\(sequenceName) (\(Int(total)) µL)"
            : "PCR Bench Protocol: \(sequenceName) (\(Int(total)) µL)"

        var md: [String] = [
            "# \(title)",
            "",
            zh
                ? "- **预期产物长度**：\(pair.productLength) bp（GC \(String(format: "%.1f", pair.productGCPercent))%）"
                : "- **Expected Amplicon**: \(pair.productLength) bp (GC \(String(format: "%.1f", pair.productGCPercent))%)",
            zh
                ? "- **聚合酶预设**：\(polymerasePreset) · **推荐退火温度 (Ta)**：\(String(format: "%.1f", ta)) °C"
                : "- **Polymerase Preset**: \(polymerasePreset) · **Recommended Annealing (Ta)**: \(String(format: "%.1f", ta)) °C",
            "",
            zh ? "## 1. 反应体系加样表" : "## 1. Reaction Mix Pipetting Table",
            "",
            zh ? "| 组分 | 母液浓度 | 终浓度/总量 | 加样体积 (µL) | 备注 |" : "| Component | Stock | Final | Volume (µL) | Notes |",
            "| :--- | :--- | :--- | ---: | :--- |"
        ]
        for l in lines {
            md.append("| \(l.component) | \(l.stockConc) | \(l.finalConc) | \(String(format: "%.1f", l.volumeUl)) | \(l.note) |")
        }
        md.append("| **Total** | | | **\(String(format: "%.1f", total))** | |")
        md.append("")
        md.append(zh ? "## 2. 热循环程序" : "## 2. Thermal Cycling Program")
        md.append("")
        md.append(zh ? "| 步骤 | 温度 | 时间 | 循环数 |" : "| Step | Temperature | Duration | Cycles |")
        md.append("| :--- | ---: | ---: | ---: |")
        md.append("| \(zh ? "预变性" : "Initial Denaturation") | \(isHiFi ? "98 °C" : "95 °C") | \(isHiFi ? "30 s" : "3 min") | 1 |")
        md.append("| \(zh ? "变性" : "Denaturation") | \(isHiFi ? "98 °C" : "95 °C") | \(isHiFi ? "10 s" : "30 s") | 30–35 |")
        md.append("| \(zh ? "退火" : "Annealing") | \(String(format: "%.1f", ta)) °C | 20–30 s | 30–35 |")
        md.append("| \(zh ? "延伸" : "Extension") | 72 °C | \(extSec) s | 30–35 |")
        md.append("| \(zh ? "终延伸" : "Final Extension") | 72 °C | 2–5 min | 1 |")
        md.append("| \(zh ? "保存" : "Hold") | 4 °C | ∞ | — |")

        if !warnings.isEmpty {
            md.append("")
            md.append(zh ? "## 注意事项" : "## Bench Safeguards")
            for w in warnings { md.append("- \(w)") }
        }

        var tsvRows = ["Component\tStock\tFinal\tVolume_uL\tNote"]
        for l in lines {
            tsvRows.append("\(l.component)\t\(l.stockConc)\t\(l.finalConc)\t\(String(format: "%.1f", l.volumeUl))\t\(l.note)")
        }
        tsvRows.append("Total\t\t\t\(String(format: "%.1f", total))\t")

        return BenchProtocolBundle(
            title: title,
            totalVolumeUl: total,
            lines: lines,
            warnings: warnings,
            markdown: md.joined(separator: "\n") + "\n",
            tsv: tsvRows.joined(separator: "\n") + "\n"
        )
    }

    public static func generateDigestProtocol(
        sequenceName: String,
        enzymes: [RestrictionEnzyme],
        fragments: [DigestFragment],
        topology: DNATopology,
        totalVolumeUl: Int = 20,
        dnaAmountUg: Double = 1.0,
        dnaConcNgPerUl: Double = 200.0,
        language: AppLanguage = .en
    ) -> BenchProtocolBundle {
        let total = Double(totalVolumeUl == 50 ? 50 : 20)
        let zh = (language == .zhHans)
        let conc = max(10.0, dnaConcNgPerUl)
        let bufferVol = round1(total * 0.1)
        let enzymeVolEach = 1.0
        let totalEnzymeVol = round1(Double(enzymes.count) * enzymeVolEach)
        let maxDnaVol = max(1.0, total - bufferVol - totalEnzymeVol)
        let dnaVol = round1(min(maxDnaVol, max(0.5, (max(0.1, dnaAmountUg) * 1000.0) / conc)))
        let waterVol = round1(max(0.0, total - bufferVol - totalEnzymeVol - dnaVol))

        var lines: [BenchProtocolLine] = [
            BenchProtocolLine(
                component: zh ? "DNA 底物 (\(sequenceName), \(topology.rawValue))" : "DNA Substrate (\(sequenceName), \(topology.rawValue))",
                stockConc: "\(String(format: "%.0f", conc)) ng/µL",
                finalConc: "\(String(format: "%.1f", round1((dnaVol * conc) / 1000.0))) µg",
                volumeUl: dnaVol
            ),
            BenchProtocolLine(
                component: zh ? "10× rCutSmart 缓冲液" : "10× rCutSmart Buffer",
                stockConc: "10×", finalConc: "1×", volumeUl: bufferVol
            )
        ]
        for enz in enzymes {
            lines.append(BenchProtocolLine(
                component: enz.name,
                stockConc: "10–20 U/µL",
                finalConc: "10–20 U",
                volumeUl: enzymeVolEach,
                note: "\(enz.recognitionSite) (\(enz.overhangType.rawValue))"
            ))
        }
        lines.append(BenchProtocolLine(
            component: zh ? "无核酸酶水 (ddH₂O)" : "Nuclease-Free Water",
            stockConc: "—", finalConc: "to \(Int(total)) µL", volumeUl: waterVol
        ))

        var warnings: [String] = []
        if totalEnzymeVol > total * 0.1 {
            warnings.append(
                zh
                    ? "限制酶总加入量 (\(String(format: "%.1f", totalEnzymeVol)) µL) 超过反应总体积的 10%（甘油浓度 >5% 易引发星号活性），建议将总体系放大至 50 µL。"
                    : "Total enzyme volume (\(String(format: "%.1f", totalEnzymeVol)) µL) exceeds 10% of reaction volume (>5% glycerol star-activity risk); scale reaction up to 50 µL."
            )
        }

        let bandSizes = fragments.map { "\($0.length) bp" }.joined(separator: ", ")
        let title = zh
            ? "限制性酶切湿实验加样方案：\(sequenceName) (\(Int(total)) µL)"
            : "Restriction Digest Bench Protocol: \(sequenceName) (\(Int(total)) µL)"

        var md: [String] = [
            "# \(title)",
            "",
            zh
                ? "- **酶切组合**：\(enzymes.map(\.name).joined(separator: " + ")) · **DNA 拓扑**：\(topology.rawValue)"
                : "- **Enzymes**: \(enzymes.map(\.name).joined(separator: " + ")) · **Topology**: \(topology.rawValue)",
            zh
                ? "- **预期电泳条带 (\(fragments.count) 条)**：\(bandSizes.isEmpty ? "无切点" : bandSizes)"
                : "- **Expected Gel Bands (\(fragments.count))**: \(bandSizes.isEmpty ? "Uncut" : bandSizes)",
            zh
                ? "- **温育条件**：37 °C 温育 15–60 min（高保真 HF 酶通常 15 min 即可完全酶切）。"
                : "- **Incubation**: 37 °C for 15–60 min (15 min for NEB High-Fidelity HF enzymes).",
            "",
            zh ? "## 反应体系加样表" : "## Reaction Mix Pipetting Table",
            "",
            zh ? "| 组分 | 母液浓度 | 终浓度/总量 | 加样体积 (µL) | 备注 |" : "| Component | Stock | Final | Volume (µL) | Notes |",
            "| :--- | :--- | :--- | ---: | :--- |"
        ]
        for l in lines {
            md.append("| \(l.component) | \(l.stockConc) | \(l.finalConc) | \(String(format: "%.1f", l.volumeUl)) | \(l.note) |")
        }
        md.append("| **Total** | | | **\(String(format: "%.1f", total))** | |")
        if !warnings.isEmpty {
            md.append("")
            md.append(zh ? "## 湿实验安全提示" : "## Bench Safeguards")
            for w in warnings { md.append("- \(w)") }
        }

        var tsvRows = ["Component\tStock\tFinal\tVolume_uL\tNote"]
        for l in lines {
            tsvRows.append("\(l.component)\t\(l.stockConc)\t\(l.finalConc)\t\(String(format: "%.1f", l.volumeUl))\t\(l.note)")
        }
        tsvRows.append("Total\t\t\t\(String(format: "%.1f", total))\t")

        return BenchProtocolBundle(
            title: title,
            totalVolumeUl: total,
            lines: lines,
            warnings: warnings,
            markdown: md.joined(separator: "\n") + "\n",
            tsv: tsvRows.joined(separator: "\n") + "\n"
        )
    }
}
