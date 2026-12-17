import React, { useMemo } from "react";
import { AlignmentResult, computePairwiseMatrix, pairwiseMatrixToDelimited } from "@seqbench/bio-core";
import { Download } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

export const PairwiseMatrixView: React.FC<{ alignment: AlignmentResult }> = ({ alignment }) => {
  const { language } = useAppStore();
  const matrix = useMemo(() => computePairwiseMatrix(alignment), [alignment]);

  const cellBg = (pct: number, isDiag: boolean) => {
    if (isDiag) return "bg-slate-200/70 dark:bg-zinc-800 font-semibold";
    if (pct >= 95) return "bg-emerald-500/25";
    if (pct >= 85) return "bg-teal-500/20";
    if (pct >= 70) return "bg-amber-500/20";
    return "bg-rose-500/20";
  };

  return (
    <div className="h-full flex flex-col p-4 gap-3">
      <div className="flex items-center justify-between">
        <div className="text-xs text-slate-600 dark:text-zinc-400">
          {t(language, "上三角/全矩阵展示成对一致性百分比（%）与差异位点数", "Pairwise % identity and difference counts (ignoring dual gaps)")}
        </div>
        <div className="flex gap-2">
          <button
            onClick={() => void saveTextDownload(pairwiseMatrixToDelimited(matrix, "\t"), `${alignment.name}_matrix.tsv`)}
            className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
          >
            <Download className="w-3.5 h-3.5" /> TSV
          </button>
          <button
            onClick={() => void saveTextDownload(pairwiseMatrixToDelimited(matrix, ","), `${alignment.name}_matrix.csv`)}
            className="px-2.5 py-1 text-xs rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 hover:bg-slate-100 dark:hover:bg-zinc-800"
          >
            <Download className="w-3.5 h-3.5" /> CSV
          </button>
        </div>
      </div>

      <div className="flex-1 overflow-auto border border-slate-200 dark:border-zinc-800 rounded-xl bg-white dark:bg-zinc-900">
        <table className="w-full border-collapse text-xs font-mono">
          <thead className="sticky top-0 bg-slate-100 dark:bg-zinc-800 z-10">
            <tr>
              <th className="p-2 text-left border-b border-r border-slate-200 dark:border-zinc-700">Sequence</th>
              {matrix.sequenceNames.map((n) => (
                <th key={n} className="p-2 border-b border-slate-200 dark:border-zinc-700 whitespace-nowrap">
                  {n}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {matrix.sequenceNames.map((rowName, i) => (
              <tr key={rowName}>
                <td className="p-2 font-semibold border-r border-b border-slate-200 dark:border-zinc-800 whitespace-nowrap bg-slate-50 dark:bg-zinc-900">
                  {rowName}
                </td>
                {matrix.cells[i].map((cell, j) => (
                  <td
                    key={j}
                    className={`p-2 text-center border-b border-slate-200/70 dark:border-zinc-800 ${cellBg(cell.identityPercent, i === j)}`}
                    title={`${cell.identicalSites}/${cell.comparedSites} identical (${cell.diffCount} diffs)`}
                  >
                    <div>{cell.identityPercent.toFixed(1)}%</div>
                    {i !== j && <div className="text-[10px] opacity-65">{cell.diffCount} diff</div>}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
};
