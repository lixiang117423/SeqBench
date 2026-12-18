import { PrimerPairCandidate } from "./primerDesign";
import { DNATopology, DigestFragment, RestrictionEnzyme } from "./restriction";

export interface BenchProtocolLine {
  component: string;
  stockConc: string;
  finalConc: string;
  volumeUl: number;
  note?: string;
}

export interface BenchProtocolBundle {
  title: string;
  totalVolumeUl: number;
  lines: BenchProtocolLine[];
  warnings: string[];
  markdown: string;
  tsv: string;
}

function round1(v: number): number {
  return Math.round(v * 10) / 10;
}

export function generatePcrBenchProtocol(params: {
  sequenceName: string;
  pair: PrimerPairCandidate;
  totalVolumeUl?: 20 | 50;
  polymerasePreset?: "High-Fidelity (Q5/Phusion)" | "Standard Taq";
  templateConcNgPerUl?: number;
  language?: "en" | "zh-Hans";
}): BenchProtocolBundle {
  const totalVol = params.totalVolumeUl ?? 20;
  const poly = params.polymerasePreset ?? "High-Fidelity (Q5/Phusion)";
  const templateConc = Math.max(1, params.templateConcNgPerUl ?? 25);
  const zh = params.language === "zh-Hans";

  const masterMixVol = round1(totalVol * 0.5);
  const primerVol = round1(totalVol * 0.05); // 10 uM stock -> 0.5 uM final
  const rawTemplateVol = 50 / templateConc; // target 50 ng template
  const templateVol = round1(Math.max(1.0, Math.min(4.0, rawTemplateVol)));
  const waterVol = round1(Math.max(0, totalVol - masterMixVol - primerVol * 2 - templateVol));

  const lines: BenchProtocolLine[] = [
    {
      component: zh ? `2× ${poly} 预混液` : `2× ${poly} Master Mix`,
      stockConc: "2×",
      finalConc: "1×",
      volumeUl: masterMixVol
    },
    {
      component: zh ? "正向引物 (Forward)" : "Forward Primer",
      stockConc: "10 µM",
      finalConc: "0.5 µM",
      volumeUl: primerVol,
      note: `5'-${params.pair.forward.sequence}-3' (Tm ${params.pair.forward.tmCelsius.toFixed(1)} °C)`
    },
    {
      component: zh ? "反向引物 (Reverse)" : "Reverse Primer",
      stockConc: "10 µM",
      finalConc: "0.5 µM",
      volumeUl: primerVol,
      note: `5'-${params.pair.reverse.sequence}-3' (Tm ${params.pair.reverse.tmCelsius.toFixed(1)} °C)`
    },
    {
      component: zh ? `模板 DNA (${params.sequenceName})` : `Template DNA (${params.sequenceName})`,
      stockConc: `${templateConc} ng/µL`,
      finalConc: `${round1(templateVol * templateConc)} ng`,
      volumeUl: templateVol
    },
    {
      component: zh ? "无核酸酶水 (ddH₂O)" : "Nuclease-Free Water",
      stockConc: "—",
      finalConc: `to ${totalVol} µL`,
      volumeUl: waterVol
    }
  ];

  const minTm = Math.min(params.pair.forward.tmCelsius, params.pair.reverse.tmCelsius);
  const isHiFi = poly.startsWith("High-Fidelity");
  const ta = round1(Math.max(50, Math.min(72, isHiFi ? minTm + 1.0 : minTm - 3.0)));
  const extSec = Math.max(15, Math.ceil((params.pair.productLength / 1000) * (isHiFi ? 30 : 60)));

  const warnings: string[] = [];
  if (params.pair.tmDifference > 3.0) {
    warnings.push(
      zh
        ? `正反向引物 Tm 差值为 ${params.pair.tmDifference.toFixed(1)} °C（>3 °C），建议使用梯度 PCR 优化退火温度。`
        : `Forward/Reverse ΔTm is ${params.pair.tmDifference.toFixed(1)} °C (>3 °C); consider gradient PCR around ${ta} °C.`
    );
  }
  if (params.pair.productGCPercent > 65) {
    warnings.push(
      zh
        ? `扩增产物 GC 含量较高（${params.pair.productGCPercent.toFixed(1)}%），建议加入 3% DMSO 或 GC Enhancer。`
        : `High amplicon GC (${params.pair.productGCPercent.toFixed(1)}%); consider adding 3% DMSO or GC enhancer.`
    );
  }

  const title = zh
    ? `PCR 湿实验加样与扩增方案：${params.sequenceName} (${totalVol} µL)`
    : `PCR Bench Protocol: ${params.sequenceName} (${totalVol} µL)`;

  const md: string[] = [
    `# ${title}`,
    "",
    zh
      ? `- **预期产物长度**：${params.pair.productLength} bp（GC ${params.pair.productGCPercent.toFixed(1)}%）`
      : `- **Expected Amplicon**: ${params.pair.productLength} bp (GC ${params.pair.productGCPercent.toFixed(1)}%)`,
    zh
      ? `- **聚合酶预设**：${poly} · **推荐退火温度 (Ta)**：${ta} °C`
      : `- **Polymerase Preset**: ${poly} · **Recommended Annealing (Ta)**: ${ta} °C`,
    "",
    zh ? "## 1. 反应体系加样表" : "## 1. Reaction Mix Pipetting Table",
    "",
    zh
      ? "| 组分 | 母液浓度 | 终浓度/总量 | 加样体积 (µL) | 备注 |"
      : "| Component | Stock | Final | Volume (µL) | Notes |",
    "| :--- | :--- | :--- | ---: | :--- |"
  ];
  for (const l of lines) {
    md.push(`| ${l.component} | ${l.stockConc} | ${l.finalConc} | ${l.volumeUl.toFixed(1)} | ${l.note ?? ""} |`);
  }
  md.push(`| **Total** | | | **${totalVol.toFixed(1)}** | |`);
  md.push("");
  md.push(zh ? "## 2. 热循环程序" : "## 2. Thermal Cycling Program");
  md.push("");
  md.push(zh ? "| 步骤 | 温度 | 时间 | 循环数 |" : "| Step | Temperature | Duration | Cycles |");
  md.push("| :--- | ---: | ---: | ---: |");
  md.push(`| ${zh ? "预变性" : "Initial Denaturation"} | ${isHiFi ? "98 °C" : "95 °C"} | ${isHiFi ? "30 s" : "3 min"} | 1 |`);
  md.push(`| ${zh ? "变性" : "Denaturation"} | ${isHiFi ? "98 °C" : "95 °C"} | ${isHiFi ? "10 s" : "30 s"} | 30–35 |`);
  md.push(`| ${zh ? "退火" : "Annealing"} | ${ta} °C | 20–30 s | 30–35 |`);
  md.push(`| ${zh ? "延伸" : "Extension"} | 72 °C | ${extSec} s | 30–35 |`);
  md.push(`| ${zh ? "终延伸" : "Final Extension"} | 72 °C | 2–5 min | 1 |`);
  md.push(`| ${zh ? "保存" : "Hold"} | 4 °C | ∞ | — |`);

  if (warnings.length > 0) {
    md.push("", zh ? "## 注意事项" : "## Bench Safeguards");
    for (const w of warnings) md.push(`- ${w}`);
  }

  const tsvLines = [
    ["Component", "Stock", "Final", "Volume_uL", "Note"].join("\t"),
    ...lines.map((l) => [l.component, l.stockConc, l.finalConc, l.volumeUl.toFixed(1), l.note ?? ""].join("\t")),
    ["Total", "", "", totalVol.toFixed(1), ""].join("\t")
  ];

  return {
    title,
    totalVolumeUl: totalVol,
    lines,
    warnings,
    markdown: md.join("\n") + "\n",
    tsv: tsvLines.join("\n") + "\n"
  };
}

export function generateDigestBenchProtocol(params: {
  sequenceName: string;
  enzymes: RestrictionEnzyme[];
  fragments: DigestFragment[];
  topology: DNATopology;
  totalVolumeUl?: 20 | 50;
  dnaAmountUg?: number;
  dnaConcNgPerUl?: number;
  language?: "en" | "zh-Hans";
}): BenchProtocolBundle {
  const totalVol = params.totalVolumeUl ?? 20;
  const dnaAmountUg = Math.max(0.1, params.dnaAmountUg ?? 1.0);
  const dnaConc = Math.max(10, params.dnaConcNgPerUl ?? 200);
  const zh = params.language === "zh-Hans";

  const bufferVol = round1(totalVol * 0.1); // 10x rCutSmart -> 1x
  const enzymeVolEach = 1.0;
  const totalEnzymeVol = round1(params.enzymes.length * enzymeVolEach);
  const rawDnaVol = (dnaAmountUg * 1000) / dnaConc;
  const maxDnaVol = Math.max(1.0, totalVol - bufferVol - totalEnzymeVol);
  const dnaVol = round1(Math.min(maxDnaVol, Math.max(0.5, rawDnaVol)));
  const waterVol = round1(Math.max(0, totalVol - bufferVol - totalEnzymeVol - dnaVol));

  const lines: BenchProtocolLine[] = [
    {
      component: zh ? `DNA 底物 (${params.sequenceName}, ${params.topology})` : `DNA Substrate (${params.sequenceName}, ${params.topology})`,
      stockConc: `${dnaConc} ng/µL`,
      finalConc: `${round1((dnaVol * dnaConc) / 1000)} µg`,
      volumeUl: dnaVol
    },
    {
      component: zh ? "10× rCutSmart 缓冲液" : "10× rCutSmart Buffer",
      stockConc: "10×",
      finalConc: "1×",
      volumeUl: bufferVol
    },
    ...params.enzymes.map((e) => ({
      component: e.name,
      stockConc: "10–20 U/µL",
      finalConc: "10–20 U",
      volumeUl: enzymeVolEach,
      note: `${e.recognitionSite} (${e.overhangType})`
    })),
    {
      component: zh ? "无核酸酶水 (ddH₂O)" : "Nuclease-Free Water",
      stockConc: "—",
      finalConc: `to ${totalVol} µL`,
      volumeUl: waterVol
    }
  ];

  const warnings: string[] = [];
  if (totalEnzymeVol > totalVol * 0.1) {
    warnings.push(
      zh
        ? `限制酶总加入量 (${totalEnzymeVol.toFixed(1)} µL) 超过反应总体积的 10%（甘油浓度 >5% 易引发星号活性），建议将总体系放大至 50 µL。`
        : `Total enzyme volume (${totalEnzymeVol.toFixed(1)} µL) exceeds 10% of reaction volume (>5% glycerol star-activity risk); scale reaction up to 50 µL.`
    );
  }
  if (params.enzymes.length === 0) {
    warnings.push(
      zh ? "未选择任何限制性内切酶，当前方案仅作空白对照模板。" : "No restriction enzymes selected; protocol represents an undigested control."
    );
  }

  const bandSizes = params.fragments.map((f) => `${f.length} bp`).join(", ");
  const title = zh
    ? `限制性酶切湿实验加样方案：${params.sequenceName} (${totalVol} µL)`
    : `Restriction Digest Bench Protocol: ${params.sequenceName} (${totalVol} µL)`;

  const md: string[] = [
    `# ${title}`,
    "",
    zh
      ? `- **酶切组合**：${params.enzymes.map((e) => e.name).join(" + ") || "None"} · **DNA 拓扑**：${params.topology}`
      : `- **Enzymes**: ${params.enzymes.map((e) => e.name).join(" + ") || "None"} · **Topology**: ${params.topology}`,
    zh
      ? `- **预期电泳条带 (${params.fragments.length} 条)**：${bandSizes || "无切点"}`
      : `- **Expected Gel Bands (${params.fragments.length})**: ${bandSizes || "Uncut"}`,
    zh
      ? "- **温育条件**：37 °C 温育 15–60 min（高保真 HF 酶通常 15 min 即可完全酶切）。"
      : "- **Incubation**: 37 °C for 15–60 min (15 min for NEB High-Fidelity HF enzymes).",
    "",
    zh ? "## 反应体系加样表" : "## Reaction Mix Pipetting Table",
    "",
    zh
      ? "| 组分 | 母液浓度 | 终浓度/总量 | 加样体积 (µL) | 备注 |"
      : "| Component | Stock | Final | Volume (µL) | Notes |",
    "| :--- | :--- | :--- | ---: | :--- |"
  ];
  for (const l of lines) {
    md.push(`| ${l.component} | ${l.stockConc} | ${l.finalConc} | ${l.volumeUl.toFixed(1)} | ${l.note ?? ""} |`);
  }
  md.push(`| **Total** | | | **${totalVol.toFixed(1)}** | |`);

  if (warnings.length > 0) {
    md.push("", zh ? "## 湿实验安全提示" : "## Bench Safeguards");
    for (const w of warnings) md.push(`- ${w}`);
  }

  const tsvLines = [
    ["Component", "Stock", "Final", "Volume_uL", "Note"].join("\t"),
    ...lines.map((l) => [l.component, l.stockConc, l.finalConc, l.volumeUl.toFixed(1), l.note ?? ""].join("\t")),
    ["Total", "", "", totalVol.toFixed(1), ""].join("\t")
  ];

  return {
    title,
    totalVolumeUl: totalVol,
    lines,
    warnings,
    markdown: md.join("\n") + "\n",
    tsv: tsvLines.join("\n") + "\n"
  };
}
