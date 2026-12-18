import React, { useMemo, useState } from "react";
import {
  AlignmentResult,
  BlastProgram,
  blastScoreTier,
  blastScoreTierColor,
  blastToPairwiseText,
  blastToTSV,
  formattedEValue,
  hitBestEValue,
  hitMaxScore,
  hitQueryCoverPercent,
  hspFormattedPairwiseText,
  hspPercentIdentity,
  renderBlastGraphicSummarySVG
} from "@seqbench/bio-core";
import { Download, Play } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

export const BlastView: React.FC<{ alignment: AlignmentResult }> = ({ alignment }) => {
  const { language, toolPaths, blastReportsByAlignment, runLocalBlast } = useAppStore();
  const [program, setProgram] = useState<BlastProgram>(alignment.sequenceType === "protein" ? "blastp" : "blastn");
  const [databasePath, setDatabasePath] = useState("");
  const [isFastaSubject, setIsFastaSubject] = useState(false);
  const [outfmt, setOutfmt] = useState(15);
  const [selectedHit, setSelectedHit] = useState("");

  const report = blastReportsByAlignment[alignment.id];
  const query = report?.queries[0];

  const alignBlock = useMemo(() => {
    if (!report) return "";
    return report.queries
      .flatMap((q) => q.hits.flatMap((h) => h.hsps.map(hspFormattedPairwiseText)))
      .slice(0, 6)
      .join("\n\n");
  }, [report]);

  return (
    <div className="h-full flex flex-col min-h-0">
      <div className="px-4 py-2 border-b border-slate-200/80 dark:border-zinc-800 flex flex-wrap items-center gap-2 text-xs">
        <select value={program} onChange={(e) => setProgram(e.target.value as BlastProgram)} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          {(["blastn", "blastp", "blastx", "tblastn", "tblastx"] as BlastProgram[]).map((p) => <option key={p} value={p}>{p}</option>)}
        </select>
        <input
          value={databasePath}
          onChange={(e) => setDatabasePath(e.target.value)}
          placeholder={t(language, "数据库前缀或 Subject FASTA 路径", "DB prefix or Subject FASTA path")}
          className="flex-1 min-w-52 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 font-mono bg-transparent"
        />
        <label className="flex items-center gap-1.5">
          <input type="checkbox" checked={isFastaSubject} onChange={(e) => setIsFastaSubject(e.target.checked)} />
          {t(language, "Subject FASTA", "Subject FASTA")}
        </label>
        <select value={outfmt} onChange={(e) => setOutfmt(Number(e.target.value))} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          <option value={15}>outfmt 15 (JSON2)</option>
          <option value={6}>outfmt 6 (TSV)</option>
        </select>
        <button
          onClick={() => void runLocalBlast({ alignmentId: alignment.id, program, databasePath, isFastaSubject, outfmt })}
          disabled={!databasePath.trim()}
          className="px-3 py-1.5 rounded-lg bg-blue-600 text-white font-medium flex items-center gap-1.5 disabled:opacity-40"
        >
          <Play className="w-3.5 h-3.5" /> {t(language, "运行", "Run")}
        </button>
        {report && (
          <div className="ml-auto flex items-center gap-1.5">
            <button onClick={() => void saveTextDownload(blastToTSV(report.queries), `${alignment.name}_blast.tsv`)} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1">
              <Download className="w-3.5 h-3.5" /> TSV
            </button>
            <button onClick={() => void saveTextDownload(blastToPairwiseText(report.queries), `${alignment.name}_blast.txt`)} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1">
              <Download className="w-3.5 h-3.5" /> {t(language, "成对", "Pairwise")}
            </button>
          </div>
        )}
      </div>

      <div className="flex-1 overflow-auto p-4 space-y-4">
        {!report && (
          <div className="h-full flex items-center justify-center text-sm text-slate-400">
            {t(language, "配置本地 BLAST 数据库或 Subject FASTA 后运行", "Configure a local BLAST DB or Subject FASTA and run")}
          </div>
        )}

        {report && query && (
          <>
            <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden">
              <div className="overflow-x-auto" dangerouslySetInnerHTML={{ __html: renderBlastGraphicSummarySVG(query) }} />
            </div>

            <div className="overflow-auto border border-slate-200 dark:border-zinc-800 rounded-xl">
              <table className="w-full text-xs">
                <thead className="bg-slate-100 dark:bg-zinc-800 sticky top-0">
                  <tr>
                    <th className="px-2 py-1.5 text-left">{t(language, "登录号", "Accession")}</th>
                    <th className="px-2 py-1.5 text-left">{t(language, "描述", "Title")}</th>
                    <th className="px-2 py-1.5 text-right">{t(language, "得分", "Score")}</th>
                    <th className="px-2 py-1.5 text-right">E-value</th>
                    <th className="px-2 py-1.5 text-right">% Ident</th>
                    <th className="px-2 py-1.5 text-right">Cover %</th>
                  </tr>
                </thead>
                <tbody>
                  {query.hits.map((hit) => (
                    <tr
                      key={hit.id}
                      onClick={() => setSelectedHit(hit.id)}
                      className={`border-t border-slate-100 dark:border-zinc-800 cursor-pointer ${selectedHit === hit.id ? "bg-blue-600/10" : ""}`}
                    >
                      <td className="px-2 py-1.5 font-mono">{hit.accession}</td>
                      <td className="px-2 py-1.5 truncate max-w-80">{hit.title}</td>
                      <td className="px-2 py-1.5 text-right font-mono">
                        <span className="px-1.5 py-0.5 rounded text-white text-[10px]" style={{ backgroundColor: blastScoreTierColor(blastScoreTier(hit.hsps[0]?.bitScore ?? 0)) }}>
                          {hitMaxScore(hit).toFixed(1)}
                        </span>
                      </td>
                      <td className="px-2 py-1.5 text-right font-mono">{formattedEValue(hitBestEValue(hit))}</td>
                      <td className="px-2 py-1.5 text-right font-mono">{hit.hsps[0] ? hspPercentIdentity(hit.hsps[0]).toFixed(1) : "-"}</td>
                      <td className="px-2 py-1.5 text-right font-mono">{hitQueryCoverPercent(hit, query.queryLength).toFixed(1)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            {alignBlock && (
              <pre className="p-3 rounded-xl bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-800 text-xs font-mono overflow-auto max-h-96 whitespace-pre-wrap">
                {alignBlock}
              </pre>
            )}
          </>
        )}
      </div>
    </div>
  );
};
