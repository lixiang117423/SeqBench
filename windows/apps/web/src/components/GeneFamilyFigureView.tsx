import React, { useMemo, useRef, useState } from "react";
import {
  AlignmentResult,
  BranchStyle,
  PublicationDomainPalette,
  defaultGeneFamilyFigureConfig,
  renderGeneFamilyFigure
} from "@seqbench/bio-core";
import { Download, FileText, GitBranch, Play, Printer, Upload } from "lucide-react";
import { useAppStore } from "../store/useAppStore";
import { t } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

function svgToPngDataUrl(svg: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    const blob = new Blob([svg], { type: "image/svg+xml" });
    const url = URL.createObjectURL(blob);
    img.onload = () => {
      const canvas = document.createElement("canvas");
      canvas.width = img.width;
      canvas.height = img.height;
      const ctx = canvas.getContext("2d");
      if (!ctx) {
        URL.revokeObjectURL(url);
        reject(new Error("No 2d context"));
        return;
      }
      ctx.fillStyle = "#FFFFFF";
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.drawImage(img, 0, 0);
      URL.revokeObjectURL(url);
      resolve(canvas.toDataURL("image/png"));
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error("SVG rasterization failed"));
    };
    img.src = url;
  });
}

export const GeneFamilyFigureView: React.FC<{ alignment: AlignmentResult }> = ({ alignment }) => {
  const { language, trees, hmmerReportsByAlignment, interProReportsByAlignment, gff3ByAlignment, loadGff3ForAlignment, runLocalHmmer, setShowMethods, toolPaths } = useAppStore();
  const gffRef = useRef<HTMLInputElement>(null);
  const [showTree, setShowTree] = useState(true);
  const [showDomain, setShowDomain] = useState(true);
  const [showStructure, setShowStructure] = useState(true);
  const [palette, setPalette] = useState<PublicationDomainPalette>("okabe_ito");
  const [branchStyle, setBranchStyle] = useState<BranchStyle>("phylogram");
  const [profiles, setProfiles] = useState("");
  const [busyPng, setBusyPng] = useState(false);

  const tree = useMemo(() => [...trees].reverse().find((tr) => tr.sourceAlignmentId === alignment.id) ?? null, [trees, alignment.id]);
  const hmmerReport = hmmerReportsByAlignment[alignment.id];
  const interProReport = interProReportsByAlignment[alignment.id];
  const gff3 = gff3ByAlignment[alignment.id];

  const svg = useMemo(() => {
    if (!tree) return "";
    const config = {
      ...defaultGeneFamilyFigureConfig(),
      showTreePanel: showTree,
      showDomainPanel: showDomain,
      showGeneStructurePanel: showStructure,
      palette,
      treeBranchStyle: branchStyle
    };
    return renderGeneFamilyFigure(tree, hmmerReport, interProReport, gff3, alignment.sequences, config);
  }, [tree, hmmerReport, interProReport, gff3, alignment.sequences, showTree, showDomain, showStructure, palette, branchStyle]);

  const exportPng = async () => {
    if (!svg) return;
    setBusyPng(true);
    try {
      const dataUrl = await svgToPngDataUrl(svg);
      const a = document.createElement("a");
      a.href = dataUrl;
      a.download = `${alignment.name}_genefamily.png`;
      a.click();
    } finally {
      setBusyPng(false);
    }
  };

  const printSvg = () => {
    if (!svg) return;
    const win = window.open("", "_blank");
    if (!win) return;
    win.document.write(svg);
    win.document.close();
    win.print();
  };

  return (
    <div className="h-full flex flex-col min-h-0">
      <div className="px-4 py-2 border-b border-slate-200/80 dark:border-zinc-800 flex flex-wrap items-center gap-2 text-xs">
        <span className="font-semibold flex items-center gap-1.5"><GitBranch className="w-3.5 h-3.5" /> {t(language, "三联图", "3-Panel Figure")}</span>
        <label className="flex items-center gap-1"><input type="checkbox" checked={showTree} onChange={(e) => setShowTree(e.target.checked)} /> Tree</label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={showDomain} onChange={(e) => setShowDomain(e.target.checked)} /> Domains</label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={showStructure} onChange={(e) => setShowStructure(e.target.checked)} /> {t(language, "基因结构", "Gene Structure")}</label>
        <select value={palette} onChange={(e) => setPalette(e.target.value as PublicationDomainPalette)} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          {(["okabe_ito", "nature_npg", "cell_classic", "pastel_academic"] as PublicationDomainPalette[]).map((p) => <option key={p} value={p}>{p}</option>)}
        </select>
        <select value={branchStyle} onChange={(e) => setBranchStyle(e.target.value as BranchStyle)} className="px-2 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-900">
          <option value="phylogram">phylogram</option>
          <option value="cladogram">cladogram</option>
          <option value="rectangular">rectangular</option>
        </select>
        <button onClick={() => gffRef.current?.click()} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1.5">
          <Upload className="w-3.5 h-3.5" /> GFF3
        </button>
        <input ref={gffRef} type="file" accept=".gff,.gff3" className="hidden" onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ""; if (f) void f.text().then((txt) => loadGff3ForAlignment(alignment.id, txt, f.name)); }} />
        <input
          value={profiles}
          onChange={(e) => setProfiles(e.target.value)}
          placeholder={t(language, "HMM 路径（运行 HMMER）", "HMM path (run HMMER)")}
          className="w-52 px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 font-mono bg-transparent"
        />
        <button
          onClick={() => void runLocalHmmer({ alignmentId: alignment.id, mode: "hmmsearch", hmmProfilePaths: profiles.split("\n").map((p) => p.trim()).filter(Boolean), thresholdMode: "evalue", evalue: 1e-5 })}
          disabled={!profiles.trim()}
          className="px-2.5 py-1.5 rounded-lg bg-blue-600 text-white font-medium flex items-center gap-1.5 disabled:opacity-40"
        >
          <Play className="w-3.5 h-3.5" />
        </button>
        <div className="ml-auto flex items-center gap-1.5">
          <button onClick={() => void saveTextDownload(svg, `${alignment.name}_genefamily.svg`, "image/svg+xml")} disabled={!svg} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 disabled:opacity-40">
            <Download className="w-3.5 h-3.5" /> SVG
          </button>
          <button onClick={() => void exportPng()} disabled={!svg || busyPng} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 disabled:opacity-40">
            <Download className="w-3.5 h-3.5" /> PNG
          </button>
          <button onClick={printSvg} disabled={!svg} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1 disabled:opacity-40">
            <Printer className="w-3.5 h-3.5" /> {t(language, "打印", "Print")}
          </button>
          <button onClick={() => setShowMethods(true)} className="px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1">
            <FileText className="w-3.5 h-3.5" /> {t(language, "方法与溯源", "Methods")}
          </button>
        </div>
      </div>

      <div className="flex-1 overflow-auto p-4">
        {tree ? (
          <div className="rounded-xl border border-slate-200 dark:border-zinc-800 overflow-hidden bg-white">
            <div className="overflow-x-auto" dangerouslySetInnerHTML={{ __html: svg }} />
          </div>
        ) : (
          <div className="h-full flex items-center justify-center text-sm text-slate-400">
            {t(language, "请先在进化树标签页构建系统发育树", "Build a phylogenetic tree from the Tree tab first")}
          </div>
        )}
      </div>
    </div>
  );
};
