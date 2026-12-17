import React, { useMemo, useState } from "react";
import { TreeLayoutOptions, TreeResult, computeTreeLayout, exportTreeSVG } from "@seqbench/bio-core";
import { Download, PanelRight, RotateCcw, ZoomIn, ZoomOut } from "lucide-react";
import { ladderize, midpointRoot, rerootOutgroup, useAppStore } from "../store/useAppStore";
import { t, treeMethodLabel } from "../i18n/zhEn";
import { saveTextDownload } from "../bridge/tauriBridge";

export const TreeWorkspace: React.FC<{ tree: TreeResult }> = ({ tree }) => {
  const { language, transformTree, resetTree, showFileSidebar, toggleFileSidebar } = useAppStore();
  const [opts, setOpts] = useState<TreeLayoutOptions>({
    layoutMode: "rectangular",
    branchStyle: "phylogram",
    showSupport: true,
    supportThreshold: 50
  });
  const [zoom, setZoom] = useState(1);
  const [selectedNodeId, setSelectedNodeId] = useState<string | null>(null);

  const layout = useMemo(() => computeTreeLayout(tree.root, opts), [tree.root, opts]);
  const byId = useMemo(() => new Map(layout.nodes.map((n) => [n.node.id, n])), [layout.nodes]);
  const cx = layout.width / 2;
  const cy = layout.height / 2;

  return (
    <div className="h-full flex flex-col">
      <div className="px-4 py-2 border-b border-slate-200 dark:border-zinc-800 flex flex-wrap items-center gap-2 text-xs bg-slate-50/70 dark:bg-zinc-900/60">
        <span className="font-semibold">{tree.name}</span>
        <span className="text-slate-500">{treeMethodLabel(tree.method, language)}</span>

        <div className="flex rounded-lg border border-slate-200 dark:border-zinc-700 overflow-hidden ml-2">
          <button
            onClick={() => setOpts({ ...opts, layoutMode: "rectangular" })}
            className={`px-2.5 py-1 ${opts.layoutMode === "rectangular" ? "bg-blue-600 text-white" : ""}`}
          >
            {t(language, "矩形树", "Rectangular")}
          </button>
          <button
            onClick={() => setOpts({ ...opts, layoutMode: "circular" })}
            className={`px-2.5 py-1 ${opts.layoutMode === "circular" ? "bg-blue-600 text-white" : ""}`}
          >
            {t(language, "环形树", "Circular")}
          </button>
        </div>

        <div className="flex rounded-lg border border-slate-200 dark:border-zinc-700 overflow-hidden">
          <button
            onClick={() => setOpts({ ...opts, branchStyle: "phylogram" })}
            className={`px-2.5 py-1 ${opts.branchStyle === "phylogram" ? "bg-blue-600 text-white" : ""}`}
          >
            {t(language, "进化距离", "Phylogram")}
          </button>
          <button
            onClick={() => setOpts({ ...opts, branchStyle: "cladogram" })}
            className={`px-2.5 py-1 ${opts.branchStyle === "cladogram" ? "bg-blue-600 text-white" : ""}`}
          >
            {t(language, "等长拓扑", "Cladogram")}
          </button>
        </div>

        <button
          onClick={() => transformTree(tree.id, (r) => ladderize(midpointRoot(r), false))}
          className="px-2.5 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 hover:bg-slate-100 dark:hover:bg-zinc-800"
        >
          {t(language, "中点定根", "Midpoint")}
        </button>
        <button
          onClick={() => transformTree(tree.id, (r) => ladderize(r, false))}
          className="px-2.5 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 hover:bg-slate-100 dark:hover:bg-zinc-800"
        >
          {t(language, "阶梯排序", "Ladderize")}
        </button>
        {selectedNodeId && selectedNodeId !== tree.root.id && (
          <button
            onClick={() => {
              transformTree(tree.id, (r) => ladderize(rerootOutgroup(r, selectedNodeId), false));
              setSelectedNodeId(null);
            }}
            className="px-2.5 py-1 rounded-lg bg-blue-600 text-white font-medium"
          >
            {t(language, "设为外群", "Set Outgroup")}
          </button>
        )}
        <button
          onClick={() => {
            resetTree(tree.id);
            setSelectedNodeId(null);
          }}
          className="p-1.5 rounded-lg border border-slate-200 dark:border-zinc-700"
          title={t(language, "重置原始根", "Reset Root")}
        >
          <RotateCcw className="w-3.5 h-3.5" />
        </button>

        <div className="ml-auto flex items-center gap-1.5">
          <button onClick={() => setZoom((z) => Math.max(0.4, z - 0.15))} className="p-1 rounded hover:bg-slate-200 dark:hover:bg-zinc-800">
            <ZoomOut className="w-3.5 h-3.5" />
          </button>
          <span className="font-mono w-10 text-center">{Math.round(zoom * 100)}%</span>
          <button onClick={() => setZoom((z) => Math.min(3, z + 0.15))} className="p-1 rounded hover:bg-slate-200 dark:hover:bg-zinc-800">
            <ZoomIn className="w-3.5 h-3.5" />
          </button>
          <button
            onClick={() => void saveTextDownload(tree.newick, `${tree.name}.nwk`)}
            className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1"
          >
            <Download className="w-3 h-3" /> NWK
          </button>
          <button
            onClick={() => void saveTextDownload(exportTreeSVG(tree.root, opts), `${tree.name}.svg`, "image/svg+xml")}
            className="px-2 py-1 rounded-lg border border-slate-200 dark:border-zinc-700 flex items-center gap-1"
          >
            <Download className="w-3 h-3" /> SVG
          </button>
          <button
            onClick={toggleFileSidebar}
            className={`p-1.5 rounded-lg border ${
              showFileSidebar ? "bg-blue-600/15 border-blue-500/40 text-blue-600" : "border-slate-200 dark:border-zinc-700"
            }`}
            title={t(language, "折叠 / 展开右侧文件栏", "Toggle Right File Sidebar")}
          >
            <PanelRight className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      <div className="flex-1 overflow-auto bg-white dark:bg-zinc-950 p-4">
        <svg
          width={layout.width * zoom}
          height={layout.height * zoom}
          viewBox={`0 0 ${layout.width} ${layout.height}`}
          className="mx-auto"
        >
          <g className="stroke-slate-700 dark:stroke-zinc-300" strokeWidth={1.6} fill="none" strokeLinecap="round">
            {layout.nodes.map((ln) => {
              if (!ln.parentId) return null;
              const p = byId.get(ln.parentId);
              if (!p) return null;
              if (opts.layoutMode === "rectangular") {
                return <path key={ln.node.id} d={`M ${p.x} ${p.y} V ${ln.y} H ${ln.x}`} />;
              }
              const xMid = cx + Math.cos(ln.angle) * p.radius;
              const yMid = cy + Math.sin(ln.angle) * p.radius;
              const sweep = ln.angle >= p.angle ? 1 : 0;
              const arc = p.radius > 0.5 ? `A ${p.radius} ${p.radius} 0 0 ${sweep} ${xMid} ${yMid} ` : "";
              return <path key={ln.node.id} d={`M ${p.x} ${p.y} ${arc}L ${ln.x} ${ln.y}`} />;
            })}
          </g>

          {layout.nodes.map((ln) => {
            const isLeaf = ln.node.children.length === 0;
            const isSel = selectedNodeId === ln.node.id;
            const supVal = ln.node.support !== undefined ? (ln.node.support <= 1 ? ln.node.support * 100 : ln.node.support) : null;
            return (
              <g key={ln.node.id} onClick={() => setSelectedNodeId(ln.node.id)} className="cursor-pointer">
                <circle
                  cx={ln.x}
                  cy={ln.y}
                  r={isSel ? 5 : isLeaf ? 3 : 2.5}
                  className={isSel ? "fill-blue-600" : isLeaf ? "fill-emerald-600" : "fill-slate-400 hover:fill-blue-500"}
                />
                {isLeaf && opts.layoutMode === "rectangular" && (
                  <text x={ln.x + 8} y={ln.y + 4} className="text-xs fill-slate-900 dark:fill-zinc-100 select-none">
                    {ln.node.name}
                  </text>
                )}
                {isLeaf && opts.layoutMode === "circular" && (() => {
                  const deg = (ln.angle * 180) / Math.PI;
                  const flip = deg > 90 || deg < -90;
                  const tx = cx + Math.cos(ln.angle) * (ln.radius + 8);
                  const ty = cy + Math.sin(ln.angle) * (ln.radius + 8);
                  return (
                    <text
                      x={tx}
                      y={ty}
                      textAnchor={flip ? "end" : "start"}
                      transform={`rotate(${flip ? deg + 180 : deg} ${tx} ${ty})`}
                      className="text-xs fill-slate-900 dark:fill-zinc-100 select-none"
                    >
                      {ln.node.name}
                    </text>
                  );
                })()}
                {!isLeaf && opts.showSupport && supVal !== null && supVal >= opts.supportThreshold && (
                  <text x={ln.x - 5} y={ln.y - 4} textAnchor="end" className="text-[10px] fill-blue-600 dark:fill-blue-400 font-mono">
                    {Math.round(supVal)}
                  </text>
                )}
              </g>
            );
          })}
        </svg>
      </div>
    </div>
  );
};
