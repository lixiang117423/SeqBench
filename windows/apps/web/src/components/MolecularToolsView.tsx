import React, { useMemo, useState } from "react";
import {
  DNA_STANDARD_LADDERS,
  DNATopology,
  PrimerPreset,
  SequenceRecord,
  analyzeNucleic,
  analyzePrimer,
  analyzeProtein,
  designPrimerPairs,
  digestFragmentsToTSV,
  findCpGIslands,
  findAllCuts,
  generateDigestBenchProtocol,
  generatePcrBenchProtocol,
  hydropathyProfile,
  isNucleic,
  primerPresetParameters,
  primerPairsToTSV,
  proteinPropertiesSummaryText,
  proteinPropertiesToTSV,
  renderVirtualGelSVG,
  restrictionSitesToTSV,
  simulateDigest,
  slidingWindowProfile,
  standardEnzymes
} from "@seqbench/bio-core";
import { Download, FlaskConical, Scissors, TestTubes } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

type ToolTab = "protparam" | "nucleic" | "restriction" | "primers";

function lineSVG(points: number[], color: string, min: number, max: number, width = 720, height = 180): string {
  if (points.length < 2) return "";
  const span = max - min || 1;
  const pts = points
    .map((v, i) => `${((i / (points.length - 1)) * width).toFixed(1)},${(height - ((v - min) / span) * height).toFixed(1)}`)
    .join(" ");
  return `<polyline points="${pts}" fill="none" stroke="${color}" stroke-width="1.6"/>`;
}

export const MolecularToolsView: React.FC<{ sequence: SequenceRecord; initialTab?: ToolTab }> = ({ sequence, initialTab }) => {
  const { language } = useAppStore();
  const nucleic = isNucleic(sequence.type);
  const [tab, setTab] = useState<ToolTab>(initialTab ?? (nucleic ? "nucleic" : "protparam"));
  const [topology, setTopology] = useState<DNATopology>("Linear");
  const [enzymeQuery, setEnzymeQuery] = useState("");
  const [selected, setSelected] = useState<Set<string>>(new Set(["EcoRI", "BamHI"]));
  const [agarose, setAgarose] = useState(1.0);
  const [ladder, setLadder] = useState("1 kb Plus");
  const [preset, setPreset] = useState<PrimerPreset>("Standard PCR");
  const [targetStart, setTargetStart] = useState("");
  const [targetEnd, setTargetEnd] = useState("");
  const [primerCheck, setPrimerCheck] = useState("");
  const [protocolVolUl, setProtocolVolUl] = useState<20 | 50>(20);

  const protein = useMemo(() => (!nucleic ? analyzeProtein(sequence.rawSequence, sequence.name) : null), [sequence, nucleic]);
  const nuc = useMemo(() => (nucleic ? analyzeNucleic(sequence) : null), [sequence, nucleic]);
  const hydro = useMemo(() => (protein ? hydropathyProfile(sequence.rawSequence, 9) : []), [sequence, protein]);
  const gcWindows = useMemo(() => (nucleic ? slidingWindowProfile(sequence.rawSequence, 50, 50) : []), [sequence, nucleic]);
  const cpgIslands = useMemo(() => (nucleic ? findCpGIslands(sequence.rawSequence) : []), [sequence, nucleic]);

  const enzymes = useMemo(() => {
    const q = enzymeQuery.trim().toLowerCase();
    const list = q ? standardEnzymes.filter((e) => e.name.toLowerCase().includes(q)) : standardEnzymes;
    return list.slice(0, 60);
  }, [enzymeQuery]);

  const selectedEnzymes = useMemo(() => standardEnzymes.filter((e) => selected.has(e.name)), [selected]);
  const cutSummaries = useMemo(
    () => (nucleic ? findAllCuts(sequence.rawSequence, topology, selectedEnzymes) : []),
    [sequence, topology, selectedEnzymes, nucleic]
  );
  const fragments = useMemo(
    () => (nucleic ? simulateDigest(sequence.rawSequence, selectedEnzymes, topology) : []),
    [sequence, topology, selectedEnzymes, nucleic]
  );

  const primerParams = useMemo(() => {
    const params = primerPresetParameters(preset, sequence.rawSequence.length);
    if (targetStart.trim() && targetEnd.trim()) {
      params.targetStart = Number(targetStart);
      params.targetEnd = Number(targetEnd);
    }
    return params;
  }, [preset, sequence, targetStart, targetEnd]);

  const pairs = useMemo(
    () => (nucleic ? designPrimerPairs(sequence.rawSequence, primerParams) : []),
    [sequence, primerParams, nucleic]
  );
  const primerMetrics = useMemo(() => (primerCheck.trim() ? analyzePrimer(primerCheck.trim()) : null), [primerCheck]);

  const hydroSvg = useMemo(() => {
    if (hydro.length < 2) return "";
    const scores = hydro.map((p) => p.score);
    const min = Math.min(...scores);
    const max = Math.max(...scores);
    const line = lineSVG(scores, "#2563EB", min, max);
    return `<svg xmlns="http://www.w3.org/2000/svg" width="720" height="190" viewBox="0 0 720 190"><rect width="100%" height="100%" fill="#FFFFFF"/><line x1="0" y1="${(180 - ((0 - min) / (max - min || 1)) * 180).toFixed(1)}" x2="720" y2="${(180 - ((0 - min) / (max - min || 1)) * 180).toFixed(1)}" stroke="#9CA3AF" stroke-width="1" stroke-dasharray="3,3"/>${line}</svg>`;
  }, [hydro]);

  const gcSvg = useMemo(() => {
    if (gcWindows.length < 2) return "";
    const gc = gcWindows.map((p) => p.gcPercent);
    const skew = gcWindows.map((p) => p.gcSkew * 50 + 50);
    const line = lineSVG(gc, "#16A34A", 0, 100) + lineSVG(skew, "#DC2626", 0, 100);
    return `<svg xmlns="http://www.w3.org/2000/svg" width="720" height="190" viewBox="0 0 720 190"><rect width="100%" height="100%" fill="#FFFFFF"/><line x1="0" y1="90" x2="720" y2="90" stroke="#E5E7EB" stroke-width="1"/>${line}</svg>`;
  }, [gcWindows]);

  const tabs: Array<[ToolTab, string]> = nucleic
    ? [["nucleic", t(language, "核酸性质", "Nucleic")], ["restriction", t(language, "限制性酶切", "Restriction")], ["primers", t(language, "引物设计", "Primers")]]
    : [["protparam", "ProtParam"]];

  return (
    <div className="h-full flex flex-col min-h-0">
      <div className="px-4 py-2 border-b border-slate-200/80 dark:border-zinc-800 flex items-center gap-1.5 flex-wrap">
        <div className="fluent-panel rounded-full p-0.5 flex items-center gap-0.5">
          {tabs.map(([key, label]) => (
            <button
              key={key}
              onClick={() => setTab(key)}
              className={`px-3 py-1 rounded-full text-xs font-medium flex items-center gap-1.5 ${
                tab === key ? "bg-blue-600/15 text-blue-700 dark:text-blue-300 font-semibold" : "hover:bg-slate-200/60 dark:hover:bg-zinc-800"
              }`}
            >
              {key === "protparam" && <FlaskConical className="w-3.5 h-3.5" />}
              {key === "nucleic" && <TestTubes className="w-3.5 h-3.5" />}
              {key === "restriction" && <Scissors className="w-3.5 h-3.5" />}
              {label}
            </button>
          ))}
        </div>
        <span className="ml-auto text-xs px-2 py-0.5 rounded-full bg-slate-100 dark:bg-zinc-800">{sequence.name}</span>
      </div>

      <div className="flex-1 overflow-auto p-5">
        {tab === "protparam" && protein && (
          <div className="grid grid-cols-2 gap-5 max-w-4xl">
            <div className="space-y-1.5 text-xs">
              {[
                [t(language, "分子量", "Molecular Weight"), `${protein.molecularWeightDa.toFixed(2)} Da`],
                [t(language, "理论等电点 pI", "Theoretical pI"), protein.theoreticalPI.toFixed(2)],
                [t(language, "不稳定指数", "Instability Index"), `${protein.instabilityIndex.toFixed(2)} (${protein.isStable ? "Stable" : "Unstable"})`],
                [t(language, "脂肪族指数", "Aliphatic Index"), protein.aliphaticIndex.toFixed(2)],
                ["GRAVY", protein.gravy.toFixed(3)],
                [t(language, "280nm 消光系数(还原)", "Extinction (Reduced)"), `${protein.extinctionCoeffReduced} M⁻¹cm⁻¹`],
                [t(language, "280nm 消光系数(胱氨酸)", "Extinction (Cystine)"), `${protein.extinctionCoeffCystine} M⁻¹cm⁻¹`],
                [t(language, "分子式", "Formula"), `${protein.formula.c > 0 ? `C${protein.formula.c}H${protein.formula.h}N${protein.formula.n}O${protein.formula.o}${protein.formula.s ? `S${protein.formula.s}` : ""}` : "-"}`],
                [t(language, "净电荷 (pH 7.0 / 7.4)", "Net Charge (pH 7.0 / 7.4)"), `${protein.netChargeAtPH7.toFixed(2)} / ${protein.netChargeAtPH74.toFixed(2)}`]
              ].map(([k, v], i) => (
                <div key={i} className="flex justify-between py-1.5 px-3 rounded-lg bg-slate-50 dark:bg-zinc-900">
                  <span className="text-slate-500 dark:text-zinc-400">{k}</span>
                  <span className="font-mono font-medium">{v}</span>
                </div>
              ))}
              <button
                onClick={() => void saveTextDownload(proteinPropertiesToTSV([protein]), `${sequence.name}_protparam.tsv`)}
                className="mt-2 px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 text-xs flex items-center gap-1.5"
              >
                <Download className="w-3.5 h-3.5" /> Table 1 TSV
              </button>
            </div>
            <div className="space-y-3">
              <div className="text-xs font-semibold">{t(language, "Kyte-Doolittle 亲疏水滑窗", "Kyte-Doolittle Hydropathy")}</div>
              {hydroSvg ? <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden" dangerouslySetInnerHTML={{ __html: hydroSvg }} /> : <div className="text-xs text-slate-400">{t(language, "序列过短", "Sequence too short")}</div>}
              <div className="text-xs">
                <div className="font-semibold mb-1">{t(language, "氨基酸组成", "Amino Acid Composition")}</div>
                <div className="grid grid-cols-5 gap-1 font-mono">
                  {protein.composition.filter((c) => c.count > 0).map((c) => (
                    <div key={c.code} className="px-1.5 py-1 rounded bg-slate-50 dark:bg-zinc-900 text-center">
                      <div className="font-semibold">{c.code}</div>
                      <div className="text-[10px]">{c.count}</div>
                      <div className="text-[10px] text-slate-500">{c.percent.toFixed(1)}%</div>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          </div>
        )}

        {tab === "nucleic" && nuc && (
          <div className="grid grid-cols-2 gap-5 max-w-4xl">
            <div className="space-y-1.5 text-xs">
              {[
                [t(language, "长度", "Length"), `${nuc.length} bp`],
                ["GC%", `${nuc.gcPercent.toFixed(2)}%`],
                ["AT%", `${nuc.atPercent.toFixed(2)}%`],
                [t(language, "嘌呤 / 嘧啶", "Purine / Pyrimidine"), `${nuc.purinePercent.toFixed(1)}% / ${nuc.pyrimidinePercent.toFixed(1)}%`],
                [t(language, "单链分子量", "ss MW"), `${nuc.ssMWKDa.toFixed(2)} kDa`],
                [t(language, "双链分子量", "ds MW"), `${nuc.dsMWKDa.toFixed(2)} kDa`],
                ["A / T / G / C", `${nuc.countA} / ${nuc.countT + nuc.countU} / ${nuc.countG} / ${nuc.countC}`]
              ].map(([k, v], i) => (
                <div key={i} className="flex justify-between py-1.5 px-3 rounded-lg bg-slate-50 dark:bg-zinc-900">
                  <span className="text-slate-500 dark:text-zinc-400">{k}</span>
                  <span className="font-mono font-medium">{v}</span>
                </div>
              ))}
              <div className="font-semibold pt-2">{t(language, `CpG 岛 (${cpgIslands.length})`, `CpG Islands (${cpgIslands.length})`)}</div>
              <div className="space-y-1">
                {cpgIslands.slice(0, 8).map((isl) => (
                  <div key={isl.id} className="flex justify-between px-3 py-1.5 rounded bg-emerald-500/10 font-mono text-[11px]">
                    <span>{isl.start}..{isl.end}</span>
                    <span>GC {isl.gcPercent.toFixed(1)}% · OE {isl.obsExpRatio.toFixed(2)}</span>
                  </div>
                ))}
              </div>
            </div>
            <div>
              <div className="text-xs font-semibold mb-2">{t(language, "GC% 与 GC-Skew 滑窗", "GC% & GC-Skew Windows")}</div>
              {gcSvg ? <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden" dangerouslySetInnerHTML={{ __html: gcSvg }} /> : null}
              <div className="flex gap-4 mt-2 text-[11px] text-slate-500">
                <span className="flex items-center gap-1"><span className="w-3 h-0.5 bg-green-600 inline-block" /> GC%</span>
                <span className="flex items-center gap-1"><span className="w-3 h-0.5 bg-red-600 inline-block" /> GC-Skew</span>
              </div>
            </div>
          </div>
        )}

        {tab === "restriction" && (
          <div className="grid grid-cols-[260px_1fr] gap-5 max-w-5xl min-h-0">
            <div className="space-y-2 text-xs">
              <div className="flex gap-2">
                <select value={topology} onChange={(e) => setTopology(e.target.value as DNATopology)} className="flex-1 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                  <option value="Linear">Linear</option>
                  <option value="Circular">Circular</option>
                </select>
                <select value={agarose} onChange={(e) => setAgarose(Number(e.target.value))} className="flex-1 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                  {[0.8, 1.0, 1.5, 2.0].map((p) => <option key={p} value={p}>{p}%</option>)}
                </select>
              </div>
              <input value={enzymeQuery} onChange={(e) => setEnzymeQuery(e.target.value)} placeholder={t(language, "搜索酶名...", "Search enzymes...")} className="w-full px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent" />
              <div className="max-h-48 overflow-y-auto border border-slate-200 dark:border-zinc-800 rounded-lg p-1.5 space-y-0.5">
                {enzymes.map((e) => (
                  <label key={e.name} className="flex items-center gap-2 px-1.5 py-1 rounded hover:bg-slate-100 dark:hover:bg-zinc-800">
                    <input
                      type="checkbox"
                      checked={selected.has(e.name)}
                      onChange={(ev) => {
                        const next = new Set(selected);
                        if (ev.target.checked) next.add(e.name);
                        else next.delete(e.name);
                        setSelected(next);
                      }}
                    />
                    <span className="font-mono">{e.name}</span>
                    <span className="ml-auto text-[10px] opacity-60">{e.recognitionSite}</span>
                  </label>
                ))}
              </div>
              <select value={ladder} onChange={(e) => setLadder(e.target.value)} className="w-full px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {DNA_STANDARD_LADDERS.map((l) => <option key={l.name} value={l.name}>{l.name}</option>)}
              </select>
              <button
                onClick={() => void saveTextDownload(digestFragmentsToTSV(fragments, sequence.name), `${sequence.name}_digest.tsv`)}
                className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center justify-center gap-1.5"
              >
                <Download className="w-3.5 h-3.5" /> {t(language, "片段 TSV", "Fragments TSV")}
              </button>
              <div className="flex gap-1.5">
                <select
                  value={protocolVolUl}
                  onChange={(e) => setProtocolVolUl(Number(e.target.value) as 20 | 50)}
                  className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
                >
                  <option value={20}>20 µL</option>
                  <option value={50}>50 µL</option>
                </select>
                <button
                  onClick={() => {
                    const proto = generateDigestBenchProtocol({
                      sequenceName: sequence.name,
                      enzymes: selectedEnzymes,
                      fragments,
                      topology,
                      totalVolumeUl: protocolVolUl,
                      language
                    });
                    void saveTextDownload(proto.markdown, `${sequence.name}_digest_protocol_${protocolVolUl}uL.md`);
                  }}
                  className="flex-1 px-2.5 py-1.5 rounded-lg bg-emerald-600/10 border border-emerald-500/30 text-emerald-700 dark:text-emerald-300 font-medium flex items-center justify-center gap-1"
                >
                  <TestTubes className="w-3.5 h-3.5" /> {t(language, "加样方案", "Protocol")}
                </button>
              </div>
            </div>
            <div className="space-y-3 min-w-0">
              <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden" dangerouslySetInnerHTML={{ __html: renderVirtualGelSVG(fragments, ladder, agarose) }} />
              <div className="overflow-auto border border-slate-200 dark:border-zinc-800 rounded-xl">
                <table className="w-full text-xs">
                  <thead className="bg-slate-100 dark:bg-zinc-800">
                    <tr>
                      <th className="px-2 py-1.5 text-left">#</th>
                      <th className="px-2 py-1.5 text-right">bp</th>
                      <th className="px-2 py-1.5 text-left">{t(language, "左端", "Left")}</th>
                      <th className="px-2 py-1.5 text-left">{t(language, "右端", "Right")}</th>
                      <th className="px-2 py-1.5 text-right">GC%</th>
                    </tr>
                  </thead>
                  <tbody>
                    {fragments.map((f) => (
                      <tr key={f.id} className="border-t border-slate-100 dark:border-zinc-800">
                        <td className="px-2 py-1 font-mono">{f.index}</td>
                        <td className="px-2 py-1 text-right font-mono">{f.length}</td>
                        <td className="px-2 py-1 font-mono">{f.leftEnzyme}</td>
                        <td className="px-2 py-1 font-mono">{f.rightEnzyme}</td>
                        <td className="px-2 py-1 text-right font-mono">{f.gcPercent.toFixed(1)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}

        {tab === "primers" && (
          <div className="grid grid-cols-[260px_1fr] gap-5 max-w-5xl">
            <div className="space-y-2 text-xs">
              <select value={preset} onChange={(e) => setPreset(e.target.value as PrimerPreset)} className="w-full px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
                {(["Standard PCR", "RT-qPCR", "Cloning / Full-Length", "Custom"] as PrimerPreset[]).map((p) => <option key={p} value={p}>{p}</option>)}
              </select>
              <div className="flex gap-2">
                <input value={targetStart} onChange={(e) => setTargetStart(e.target.value)} placeholder="Start" className="flex-1 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent font-mono" />
                <input value={targetEnd} onChange={(e) => setTargetEnd(e.target.value)} placeholder="End" className="flex-1 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent font-mono" />
              </div>
              <button
                onClick={() => void saveTextDownload(primerPairsToTSV(pairs, sequence.name), `${sequence.name}_primers.tsv`)}
                className="w-full px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center justify-center gap-1.5"
              >
                <Download className="w-3.5 h-3.5" /> {t(language, "引物 TSV", "Primers TSV")}
              </button>
              <div className="flex gap-1.5">
                <select
                  value={protocolVolUl}
                  onChange={(e) => setProtocolVolUl(Number(e.target.value) as 20 | 50)}
                  className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900"
                >
                  <option value={20}>20 µL</option>
                  <option value={50}>50 µL</option>
                </select>
                <button
                  disabled={pairs.length === 0}
                  onClick={() => {
                    if (pairs.length === 0) return;
                    const proto = generatePcrBenchProtocol({
                      sequenceName: sequence.name,
                      pair: pairs[0],
                      totalVolumeUl: protocolVolUl,
                      language
                    });
                    void saveTextDownload(proto.markdown, `${sequence.name}_pcr_protocol_${protocolVolUl}uL.md`);
                  }}
                  className="flex-1 px-2.5 py-1.5 rounded-lg bg-emerald-600/10 border border-emerald-500/30 text-emerald-700 dark:text-emerald-300 font-medium flex items-center justify-center gap-1 disabled:opacity-40"
                >
                  <TestTubes className="w-3.5 h-3.5" /> {t(language, "PCR 加样方案", "PCR Protocol")}
                </button>
              </div>
              <div className="pt-2 border-t border-slate-200 dark:border-zinc-800">
                <div className="font-semibold mb-1">{t(language, "引物检查器", "Primer Checker")}</div>
                <input value={primerCheck} onChange={(e) => setPrimerCheck(e.target.value)} placeholder="5'-ACGT...-3'" className="w-full px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent font-mono" />
                {primerMetrics && (
                  <div className="mt-2 space-y-1">
                    <div className="flex justify-between"><span>Tm</span><span className="font-mono">{primerMetrics.tmCelsius.toFixed(2)} °C</span></div>
                    <div className="flex justify-between"><span>GC%</span><span className="font-mono">{primerMetrics.gcPercent.toFixed(1)}%</span></div>
                    {primerMetrics.warnings.map((w, i) => <div key={i} className="text-amber-600">{w}</div>)}
                  </div>
                )}
              </div>
            </div>
            <div className="overflow-auto border border-slate-200 dark:border-zinc-800 rounded-xl">
              <table className="w-full text-xs">
                <thead className="bg-slate-100 dark:bg-zinc-800">
                  <tr>
                    <th className="px-2 py-1.5 text-left">#</th>
                    <th className="px-2 py-1.5 text-left">{t(language, "正向引物", "Forward")}</th>
                    <th className="px-2 py-1.5 text-left">{t(language, "反向引物", "Reverse")}</th>
                    <th className="px-2 py-1.5 text-right">bp</th>
                    <th className="px-2 py-1.5 text-right">ΔTm</th>
                  </tr>
                </thead>
                <tbody>
                  {pairs.map((p) => (
                    <tr key={p.id} className="border-t border-slate-100 dark:border-zinc-800">
                      <td className="px-2 py-1 font-mono">{p.rank}</td>
                      <td className="px-2 py-1 font-mono">{p.forward.sequence}</td>
                      <td className="px-2 py-1 font-mono">{p.reverse.sequence}</td>
                      <td className="px-2 py-1 text-right font-mono">{p.productLength}</td>
                      <td className="px-2 py-1 text-right font-mono">{p.tmDifference.toFixed(2)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}
      </div>
    </div>
  );
};
