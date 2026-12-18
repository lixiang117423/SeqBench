import React, { useMemo, useState } from "react";
import { auditAndRepairFasta, auditAndRepairGff3, formatFasta } from "@seqbench/bio-core";
import { CheckCircle2, Download, ShieldAlert, ShieldCheck, Wrench, X } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

export const DataHealthModal: React.FC = () => {
  const { language, showDataHealth, setShowDataHealth, sequences, importText } = useAppStore();
  const [format, setFormat] = useState<"fasta" | "gff3">("fasta");
  const [rawInput, setRawInput] = useState("");
  const [filePathHint, setFilePathHint] = useState("");

  const effectiveFasta = useMemo(() => {
    if (rawInput.trim()) return rawInput;
    if (sequences.length > 0) return formatFasta(sequences, 60);
    return "";
  }, [rawInput, sequences]);

  const fastaReport = useMemo(() => {
    if (format !== "fasta" || !effectiveFasta.trim()) return null;
    return auditAndRepairFasta(effectiveFasta, filePathHint.trim() || undefined);
  }, [format, effectiveFasta, filePathHint]);

  const gff3Report = useMemo(() => {
    if (format !== "gff3" || !rawInput.trim()) return null;
    return auditAndRepairGff3(
      rawInput,
      sequences.map((s) => s.name)
    );
  }, [format, rawInput, sequences]);

  if (!showDataHealth) return null;

  const issues = format === "fasta" ? (fastaReport?.issues ?? []) : (gff3Report?.issues ?? []);

  return (
    <div className="fixed inset-0 z-50 bg-black/45 backdrop-blur-xs flex items-center justify-center p-4">
      <div className="w-full max-w-3xl max-h-[86vh] flex flex-col rounded-2xl bg-white dark:bg-zinc-900 border border-slate-200 dark:border-zinc-800 shadow-2xl overflow-hidden">
        <div className="px-5 py-3.5 border-b border-slate-200 dark:border-zinc-800 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <ShieldCheck className="w-5 h-5 text-emerald-600" />
            <div>
              <div className="font-semibold text-sm">
                {t(language, "前置数据体检与自愈网关", "Pre-Import Data Health & Self-Healing Gateway")}
              </div>
              <div className="text-[11px] text-slate-500">
                {t(
                  language,
                  "自动检测 BOM/CRLF、重复 ID、非法字符、GFF3 缺失父节点、.1 转录本后缀失配与 1-based 坐标异常",
                  "Detects BOM/CRLF, duplicate IDs, illegal chars, GFF3 orphan parents, .1 isoform suffix mismatches & 1-based coordinates"
                )}
              </div>
            </div>
          </div>
          <button onClick={() => setShowDataHealth(false)} className="p-1 rounded-lg hover:bg-slate-100 dark:hover:bg-zinc-800">
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="p-5 overflow-y-auto space-y-4 text-xs">
          <div className="flex items-center gap-2">
            <button
              onClick={() => setFormat("fasta")}
              className={`px-3 py-1.5 rounded-lg border font-medium ${
                format === "fasta" ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
            >
              FASTA
            </button>
            <button
              onClick={() => setFormat("gff3")}
              className={`px-3 py-1.5 rounded-lg border font-medium ${
                format === "gff3" ? "bg-blue-600 text-white border-blue-600" : "border-slate-200 dark:border-zinc-700"
              }`}
            >
              GFF3 / GTF
            </button>
            {format === "fasta" && (
              <input
                value={filePathHint}
                onChange={(e) => setFilePathHint(e.target.value)}
                placeholder={t(language, "可选：粘贴文件路径检测中文/空格风险", "Optional: file path to check non-ASCII/space CLI risks")}
                className="flex-1 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-transparent font-mono text-[11px]"
              />
            )}
          </div>

          <textarea
            value={rawInput}
            onChange={(e) => setRawInput(e.target.value)}
            rows={6}
            placeholder={
              format === "fasta"
                ? t(
                    language,
                    "粘贴待体检的原始 FASTA（留空则自动体检当前工作区全部序列）...",
                    "Paste raw FASTA to audit (leave blank to audit current workspace sequences)..."
                  )
                : t(language, "粘贴待体检的原始 GFF3 或 GTF 文本...", "Paste raw GFF3 or GTF text to audit...")
            }
            className="w-full p-3 rounded-xl border border-slate-200 dark:border-zinc-700 bg-slate-50 dark:bg-zinc-950 font-mono text-[11px]"
          />

          <div className="space-y-2">
            <div className="font-semibold text-slate-600 dark:text-zinc-300 flex items-center justify-between">
              <span>{t(language, `体检诊断结果 (${issues.length} 项)`, `Diagnostics (${issues.length})`)}</span>
              {format === "fasta" && fastaReport && (
                <span className="font-mono text-[11px] text-slate-500">
                  {fastaReport.originalCount} → {fastaReport.cleanedCount} seqs
                </span>
              )}
              {format === "gff3" && gff3Report && (
                <span className="font-mono text-[11px] text-slate-500">
                  {gff3Report.totalFeatures} features · {gff3Report.matchedIds} IDs matched
                </span>
              )}
            </div>

            {issues.length === 0 ? (
              <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-emerald-700 dark:text-emerald-300 flex items-center gap-2">
                <CheckCircle2 className="w-4 h-4 shrink-0" />
                <span>
                  {t(language, "未发现格式或坐标异常，数据可直接进入下游分析。", "No format or coordinate anomalies detected; ready for downstream analysis.")}
                </span>
              </div>
            ) : (
              <div className="space-y-1.5">
                {issues.map((issue) => (
                  <div
                    key={issue.id}
                    className={`p-3 rounded-xl border flex items-start gap-2.5 ${
                      issue.severity === "error"
                        ? "bg-rose-500/10 border-rose-500/30 text-rose-800 dark:text-rose-200"
                        : issue.severity === "warning"
                          ? "bg-amber-500/10 border-amber-500/30 text-amber-800 dark:text-amber-200"
                          : "bg-blue-500/10 border-blue-500/30 text-blue-800 dark:text-blue-200"
                    }`}
                  >
                    <ShieldAlert className="w-4 h-4 shrink-0 mt-0.5" />
                    <div className="flex-1 min-w-0">
                      <div className="font-semibold">
                        {language === "zh-Hans" ? issue.titleZh : issue.titleEn}
                        {issue.autoFixable && (
                          <span className="ml-2 px-1.5 py-0.5 rounded bg-emerald-600/15 text-emerald-700 dark:text-emerald-300 text-[10px]">
                            {t(language, "可一键自愈", "Auto-Fixable")}
                          </span>
                        )}
                      </div>
                      <div className="opacity-85 mt-0.5">{language === "zh-Hans" ? issue.detailZh : issue.detailEn}</div>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="px-5 py-3 border-t border-slate-200 dark:border-zinc-800 flex items-center justify-end gap-2 text-xs">
          {format === "fasta" && fastaReport && fastaReport.cleanedCount > 0 && (
            <>
              <button
                onClick={() => void saveTextDownload(fastaReport.cleanedFasta, "cleaned_sequences.fasta")}
                className="px-3 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1.5"
              >
                <Download className="w-3.5 h-3.5" /> {t(language, "导出清洗后 FASTA", "Export Cleaned FASTA")}
              </button>
              <button
                onClick={() => {
                  importText(fastaReport.cleanedFasta, "Cleaned_FASTA");
                  setShowDataHealth(false);
                }}
                className="px-3.5 py-1.5 rounded-lg bg-emerald-600 text-white font-medium flex items-center gap-1.5 hover:bg-emerald-700"
              >
                <Wrench className="w-3.5 h-3.5" /> {t(language, "一键修复并导入工作区", "One-Click Repair & Import")}
              </button>
            </>
          )}
          {format === "gff3" && gff3Report && gff3Report.totalFeatures > 0 && (
            <button
              onClick={() => void saveTextDownload(gff3Report.cleanedGff3, "cleaned_annotations.gff3")}
              className="px-3.5 py-1.5 rounded-lg bg-emerald-600 text-white font-medium flex items-center gap-1.5 hover:bg-emerald-700"
            >
              <Download className="w-3.5 h-3.5" /> {t(language, "导出修复后 GFF3", "Export Repaired GFF3")}
            </button>
          )}
        </div>
      </div>
    </div>
  );
};
