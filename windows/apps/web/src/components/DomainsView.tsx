import React, { useMemo, useRef, useState } from "react";
import {
  AlignmentResult,
  HMMERMode,
  autoCurateInterProDomains,
  hmmerFormattedIEValue,
  hmmerReportToTSV,
  interProAnalysisToTSV,
  parseInterProJSON,
  renderPublicationDomainFigure,
  uid
} from "@seqbench/bio-core";
import { Download, Play, Upload } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

export const DomainsView: React.FC<{ alignment: AlignmentResult }> = ({ alignment }) => {
  const { language, toolPaths, hmmerReportsByAlignment, interProReportsByAlignment, interProSettings, runLocalHmmer, setInterProReport } = useAppStore();
  const fileRef = useRef<HTMLInputElement>(null);
  const [mode, setMode] = useState<HMMERMode>("hmmsearch");
  const [profiles, setProfiles] = useState("");
  const [thresholdMode, setThresholdMode] = useState("evalue");
  const [evalue, setEvalue] = useState("1e-5");

  const report = hmmerReportsByAlignment[alignment.id];
  const interProReport = interProReportsByAlignment[alignment.id];

  const domainSvg = useMemo(() => {
    if (!interProReport || interProReport.analyses.length === 0) return "";
    const analyses = interProReport.analyses;
    const included = new Set<string>();
    for (const a of analyses) for (const id of autoCurateInterProDomains(a)) included.add(id);
    return renderPublicationDomainFigure(analyses, included);
  }, [interProReport]);

  const onImportInterPro = async (file: File | undefined) => {
    if (!file) return;
    const text = await file.text();
    const first = alignment.sequences[0];
    if (!first) return;
    try {
      const analysis = parseInterProJSON(text, {
        sourceSequenceID: first.id,
        sequenceName: first.name,
        submittedType: first.type === "protein" ? "p" : "n",
        submittedLength: first.rawSequence.replace(/-/g, "").length,
        submittedSequence: first.rawSequence.replace(/-/g, ""),
        jobID: `import-${uid("j")}`
      });
      setInterProReport(alignment.id, {
        id: uid("iprr"),
        workspaceID: alignment.id,
        createdAt: new Date().toISOString(),
        analyses: [analysis]
      });
    } catch (e) {
      // handled by store alert
    }
  };

  return (
    <div className="h-full flex flex-col min-h-0">
      <div className="px-4 py-2 border-b border-slate-200/80 dark:border-zinc-800 flex flex-wrap items-center gap-2 text-xs">
        <span className="font-semibold">{t(language, "本地 HMMER", "Local HMMER")}</span>
        <select value={mode} onChange={(e) => setMode(e.target.value as HMMERMode)} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          <option value="hmmsearch">hmmsearch</option>
          <option value="hmmscan">hmmscan</option>
        </select>
        <input
          value={profiles}
          onChange={(e) => setProfiles(e.target.value)}
          placeholder={t(language, "HMM 文件路径（每行一个）", "HMM file paths (one per line)")}
          className="flex-1 min-w-48 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 font-mono bg-transparent"
        />
        <select value={thresholdMode} onChange={(e) => setThresholdMode(e.target.value)} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          <option value="evalue">E-value</option>
          <option value="cut_ga">--cut_ga</option>
          <option value="cut_tc">--cut_tc</option>
        </select>
        {thresholdMode === "evalue" && (
          <input value={evalue} onChange={(e) => setEvalue(e.target.value)} className="w-20 px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 font-mono bg-transparent" />
        )}
        <button
          onClick={() => void runLocalHmmer({
            alignmentId: alignment.id,
            mode,
            hmmProfilePaths: profiles.split("\n").map((p) => p.trim()).filter(Boolean),
            thresholdMode,
            evalue: Number(evalue) || 1e-5
          })}
          disabled={!profiles.trim()}
          className="px-3 py-1.5 rounded-lg bg-blue-600 text-white font-medium flex items-center gap-1.5 disabled:opacity-40"
        >
          <Play className="w-3.5 h-3.5" /> {t(language, "运行", "Run")}
        </button>
        {report && (
          <button onClick={() => void saveTextDownload(hmmerReportToTSV(report), `${alignment.name}_hmmer.tsv`)} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1">
            <Download className="w-3.5 h-3.5" /> TSV
          </button>
        )}
      </div>

      <div className="flex-1 overflow-auto p-4 space-y-4">
        {report && (
          <div className="overflow-auto border border-slate-200 dark:border-zinc-800 rounded-xl">
            <table className="w-full text-xs">
              <thead className="bg-slate-100 dark:bg-zinc-800">
                <tr>
                  <th className="px-2 py-1.5 text-left">{t(language, "序列", "Sequence")}</th>
                  <th className="px-2 py-1.5 text-left">{t(language, "结构域", "Domain")}</th>
                  <th className="px-2 py-1.5 text-left">Accession</th>
                  <th className="px-2 py-1.5 text-right">i-Evalue</th>
                  <th className="px-2 py-1.5 text-right">Score</th>
                  <th className="px-2 py-1.5 text-left">Env</th>
                </tr>
              </thead>
              <tbody>
                {report.hits.slice(0, 200).map((h) => (
                  <tr key={h.id} className="border-t border-slate-100 dark:border-zinc-800">
                    <td className="px-2 py-1.5 font-mono">{h.sequenceName}</td>
                    <td className="px-2 py-1.5 font-mono">{h.hmmName}</td>
                    <td className="px-2 py-1.5 font-mono">{h.hmmAccession}</td>
                    <td className="px-2 py-1.5 text-right font-mono">{hmmerFormattedIEValue(h)}</td>
                    <td className="px-2 py-1.5 text-right font-mono">{h.domainScore.toFixed(1)}</td>
                    <td className="px-2 py-1.5 font-mono">{h.envFrom}..{h.envTo}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        <div className="border border-slate-200 dark:border-zinc-800 rounded-xl p-3 space-y-2">
          <div className="flex items-center gap-2">
            <span className="font-semibold text-xs">{t(language, "EBI InterProScan 结果（默认关闭，需在设置中开启）", "EBI InterProScan Results (opt-in via Settings)")}</span>
            <button onClick={() => fileRef.current?.click()} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 text-xs flex items-center gap-1.5">
              <Upload className="w-3.5 h-3.5" /> {t(language, "导入 JSON", "Import JSON")}
            </button>
            {interProReport && (
              <button onClick={() => void saveTextDownload(interProAnalysisToTSV(interProReport.analyses), `${alignment.name}_interpro.tsv`)} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 text-xs flex items-center gap-1">
                <Download className="w-3.5 h-3.5" /> TSV
              </button>
            )}
            {!interProSettings.isEnabled && <span className="text-[11px] text-amber-600">{t(language, "InterPro 未启用", "InterPro disabled")}</span>}
          </div>
          <input ref={fileRef} type="file" accept=".json" className="hidden" onChange={(e) => { void onImportInterPro(e.target.files?.[0]); e.target.value = ""; }} />
          {domainSvg ? (
            <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden">
              <div className="overflow-x-auto" dangerouslySetInnerHTML={{ __html: domainSvg }} />
            </div>
          ) : (
            <div className="text-xs text-slate-400 py-6 text-center">{t(language, "尚未导入 InterProScan 结果", "No InterProScan results imported yet")}</div>
          )}
        </div>
      </div>
    </div>
  );
};
