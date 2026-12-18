import React, { useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState } from "react";
import {
  AlignmentColorScheme,
  AlignmentLayoutMetrics,
  AlignmentResult,
  ColumnLogoProfile,
  ConsensusDisplayStyle,
  SequenceType,
  clampCanvasViewport,
  computeAlignmentLayoutMetrics,
  computeVisibleWindow,
  getColumnLogoProfile,
  isNucleic,
  layoutColX
} from "@seqbench/bio-core";

export interface AlignmentCanvasConfig {
  wrapped: boolean;
  lineLength: number;
  blockingSize: 0 | 3 | 10;
  colorScheme: AlignmentColorScheme;
  referenceRowIndex: number;
  useDotsForMatches: boolean;
  showCellBorders: boolean;
  showRuler: boolean;
  consensusStyle: ConsensusDisplayStyle;
  seqLogoHeight: number;
  showIUPACConsensus: boolean;
  fontSize: number;
  darkMode: boolean;
}

export interface AlignmentCanvasHandle {
  exportPNGDataUrl: () => string | null;
}

const MAX_EXPORT_CANVAS_SIDE = 16384;
const MAX_EXPORT_CANVAS_PIXELS = 64_000_000;

function macVectorColors(ch: string, nuc: boolean, dark: boolean): [string, string] {
  if (ch === "-") return dark ? ["#26272b", "#9ca3af"] : ["#f2f4f7", "#64748b"];
  if (nuc) {
    switch (ch) {
      case "A": return ["#ffe32b", "#121212"];
      case "T": case "U": return ["#db1f29", "#ffffff"];
      case "G": return ["#26b84a", "#0d140d"];
      case "C": return ["#0f36d6", "#ffffff"];
      default: return dark ? ["#2e3038", "#e5e7eb"] : ["#ffffff", "#111827"];
    }
  }
  if ("AILMFWV".includes(ch)) return ["#2973db", "#ffffff"];
  if ("KR".includes(ch)) return ["#d92e38", "#ffffff"];
  if ("ED".includes(ch)) return ["#b833b8", "#ffffff"];
  if ("NQST".includes(ch)) return ["#29ad57", "#0d140d"];
  if (ch === "C") return ["#f07aa3", "#140f12"];
  if (ch === "G") return ["#f28f24", "#140f0a"];
  if (ch === "P") return ["#fadb33", "#14140a"];
  if ("HY".includes(ch)) return ["#1aa8b3", "#ffffff"];
  if (ch === "*") return ["#333338", "#ffffff"];
  return dark ? ["#383a42", "#e5e7eb"] : ["#ffffff", "#111827"];
}

function seqLogoInkColor(ch: string, seqType: SequenceType, scheme: AlignmentColorScheme, dark: boolean): string {
  if (scheme === "monochrome") return dark ? "#e4e4e7" : "#18181b";
  if (isNucleic(seqType)) {
    switch (ch) {
      case "A": return dark ? "#ffd838" : "#d69600";
      case "T": case "U": return dark ? "#ff575c" : "#d61f29";
      case "G": return dark ? "#38d161" : "#17943b";
      case "C": return dark ? "#52a3ff" : "#1447d1";
      default: return dark ? "#a1a1aa" : "#52525b";
    }
  }
  const [bg] = macVectorColors(ch, false, dark);
  return bg;
}

function truncateMiddle(name: string, maxChars = 22): string {
  if (name.length <= maxChars) return name;
  const keep = maxChars - 1;
  const head = Math.ceil(keep * 0.6);
  const tail = keep - head;
  return `${name.slice(0, head)}…${name.slice(name.length - tail)}`;
}

function resolveCachedLogo(
  alignment: AlignmentResult,
  col: number,
  cache: Map<number, ColumnLogoProfile>
): ColumnLogoProfile {
  const cached = cache.get(col);
  if (cached) return cached;
  const prof = getColumnLogoProfile(alignment, col);
  cache.set(col, prof);
  return prof;
}

function renderAlignmentViewport(
  ctx: CanvasRenderingContext2D,
  alignment: AlignmentResult,
  config: AlignmentCanvasConfig,
  metrics: AlignmentLayoutMetrics,
  scrollLeft: number,
  scrollTop: number,
  viewportW: number,
  viewportH: number,
  logoCache: Map<number, ColumnLogoProfile>
): void {
  const { nSeq, totalCols, cellW, rowH, nameW, padL, padT, seqStartX, lineLen, blockH } = metrics;
  const bgMain = config.darkMode ? "#09090b" : "#ffffff";
  const fgMain = config.darkMode ? "#f4f4f5" : "#0f172a";
  const borderSub = config.darkMode ? "rgba(255,255,255,0.16)" : "rgba(15,23,42,0.22)";
  const nameBg = config.darkMode ? "#18181b" : "#f8fafc";

  ctx.fillStyle = bgMain;
  ctx.fillRect(0, 0, viewportW, viewportH);

  if (totalCols === 0 || nSeq === 0) return;

  const nuc = isNucleic(alignment.sequenceType);
  const useBits = config.consensusStyle !== "seqLogoFrequency";
  const refRow = Math.min(Math.max(0, config.referenceRowIndex), nSeq - 1);
  const refRaw = alignment.sequences[refRow].rawSequence;
  const stats = alignment.statistics;

  const win = computeVisibleWindow(metrics, scrollLeft, scrollTop, viewportW, viewportH);
  const { logicalScrollLeft, logicalScrollTop } = win;
  const viewTop = logicalScrollTop;
  const viewBottom = logicalScrollTop + viewportH;

  const drawCell = (row: number, gCol: number, sx: number, sy: number, rawSeq: string) => {
    const ch = gCol < rawSeq.length ? rawSeq[gCol] : "-";
    const refCh = gCol < refRaw.length ? refRaw[gCol] : "-";
    const consCh = gCol < stats.consensus.length ? stats.consensus[gCol] : "-";
    let displayCh = ch;
    let bg = "transparent";
    let fg = fgMain;

    if (config.colorScheme === "monochrome") {
      fg = ch === "-" ? "#94a3b8" : fgMain;
    } else if (config.colorScheme === "diffConsensus") {
      if (ch === consCh && ch !== "-") {
        if (config.useDotsForMatches) displayCh = ".";
        bg = config.darkMode ? "#1f2026" : "#f5f5f5";
        fg = "#64748b";
      } else {
        [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
      }
    } else if (config.colorScheme === "diffReference") {
      if (row === refRow) {
        [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
      } else if (ch === refCh && ch !== "-") {
        if (config.useDotsForMatches) displayCh = ".";
        bg = config.darkMode ? "#1f2026" : "#f5f5f5";
        fg = "#64748b";
      } else {
        [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
      }
    } else {
      if (config.useDotsForMatches && row !== refRow && ch === refCh && ch !== "-") {
        displayCh = ".";
        bg = config.darkMode ? "#1f2026" : "#f5f5f5";
        fg = "#64748b";
      } else {
        [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
      }
    }

    if (bg !== "transparent") {
      ctx.fillStyle = bg;
      ctx.fillRect(sx, sy, cellW, rowH);
    }
    if (config.showCellBorders) {
      ctx.strokeStyle = borderSub;
      ctx.lineWidth = 0.6;
      ctx.strokeRect(sx + 0.3, sy + 0.3, cellW - 0.6, rowH - 0.6);
    }
    ctx.fillStyle = fg;
    ctx.fillText(displayCh, sx + cellW / 2, sy + rowH / 2 + 0.5);
  };

  const drawLogoAxis = (axisX: number, sy: number, logoH: number) => {
    ctx.strokeStyle = config.darkMode ? "#71717a" : "#475569";
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(axisX, sy + 1);
    ctx.lineTo(axisX, sy + logoH - 1);
    ctx.moveTo(axisX - 4, sy + 1);
    ctx.lineTo(axisX, sy + 1);
    ctx.moveTo(axisX - 4, sy + logoH - 1);
    ctx.lineTo(axisX, sy + logoH - 1);
    ctx.stroke();

    const maxBits = nuc ? Math.log2(4) : Math.log2(20);
    ctx.font = `600 9.5px "Segoe UI", Arial, sans-serif`;
    ctx.fillStyle = config.darkMode ? "#a1a1aa" : "#475569";
    ctx.textAlign = "right";
    ctx.textBaseline = "top";
    ctx.fillText(useBits ? maxBits.toFixed(1) : "100%", axisX - 6, sy);
    ctx.textBaseline = "bottom";
    ctx.fillText("0", axisX - 6, sy + logoH);
    ctx.font = `italic 700 10.5px "Segoe UI", Arial, sans-serif`;
    ctx.fillStyle = fgMain;
    ctx.textBaseline = "middle";
    ctx.fillText(useBits ? "SeqLogo (bits)" : "SeqLogo (%)", axisX - 28, sy + logoH / 2);
  };

  const drawLogoColumn = (gCol: number, sx: number, sy: number, logoH: number) => {
    ctx.strokeStyle = config.darkMode ? "rgba(255,255,255,0.18)" : "rgba(15,23,42,0.2)";
    ctx.lineWidth = 0.6;
    ctx.beginPath();
    ctx.moveTo(sx, sy + logoH - 0.5);
    ctx.lineTo(sx + cellW, sy + logoH - 0.5);
    ctx.stroke();

    const profile = resolveCachedLogo(alignment, gCol, logoCache);
    if (!profile || profile.letters.length === 0) return;

    let bottomY = sy + logoH - 1;
    const usableH = logoH - 2;

    for (const item of profile.letters) {
      const frac = useBits ? item.bits / Math.max(1e-6, profile.maxBits) : item.frequency;
      const h = Math.max(0, Math.min(1, frac)) * usableH;
      if (h < 1.3) {
        bottomY -= h;
        continue;
      }
      const topY = Math.max(sy, bottomY - h);
      const actualH = bottomY - topY;
      ctx.save();
      ctx.translate(sx + cellW / 2, bottomY);
      ctx.font = `900 32px "Arial Narrow", "Segoe UI", Arial, sans-serif`;
      const tm = ctx.measureText(item.symbol);
      const glyphW = Math.max(1, tm.width);
      const glyphH = Math.max(1, (tm.actualBoundingBoxAscent || 23) + (tm.actualBoundingBoxDescent || 0));
      ctx.scale((cellW - 1.4) / glyphW, actualH / glyphH);
      ctx.fillStyle = seqLogoInkColor(item.symbol, alignment.sequenceType, config.colorScheme, config.darkMode);
      ctx.textAlign = "center";
      ctx.textBaseline = "alphabetic";
      ctx.fillText(item.symbol, 0, -(tm.actualBoundingBoxDescent || 0));
      ctx.restore();
      bottomY = topY;
    }
  };

  const drawConsensusCell = (gCol: number, sx: number, sy: number) => {
    const ch = config.showIUPACConsensus ? (stats.iupacConsensus[gCol] ?? "-") : (stats.consensus[gCol] ?? "-");
    const isCons = stats.isColumnConserved[gCol] ?? false;
    let bg = config.darkMode ? "#18181b" : "#ffffff";
    let fg = fgMain;
    if (isCons && config.colorScheme !== "monochrome") {
      [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
    }
    ctx.fillStyle = bg;
    ctx.fillRect(sx, sy, cellW, rowH);
    ctx.strokeStyle = config.darkMode ? "rgba(255,255,255,0.3)" : "rgba(15,23,42,0.45)";
    ctx.lineWidth = 0.65;
    ctx.strokeRect(sx + 0.3, sy + 0.3, cellW - 0.6, rowH - 0.6);
    ctx.fillStyle = fg;
    ctx.fillText(ch, sx + cellW / 2, sy + rowH / 2 + 0.5);
  };

  const drawNameCell = (row: number, sx: number, sy: number) => {
    const seq = alignment.sequences[row];
    ctx.fillStyle = nameBg;
    ctx.fillRect(sx, sy, nameW, rowH);
    ctx.strokeStyle = borderSub;
    ctx.lineWidth = 0.6;
    ctx.strokeRect(sx + 0.3, sy + 0.3, nameW - 0.6, rowH - 0.6);

    ctx.font = `600 ${Math.min(12, config.fontSize - 0.5)}px "Segoe UI", Arial, sans-serif`;
    ctx.fillStyle =
      row === refRow && (config.colorScheme === "diffReference" || config.useDotsForMatches)
        ? "#2563eb"
        : fgMain;
    ctx.textAlign = "left";
    ctx.textBaseline = "middle";
    ctx.fillText(truncateMiddle(seq.name, 22), sx + 6, sy + rowH / 2);
  };

  if (!metrics.wrapped) {
    // === 连续模式：2D 行列裁剪 + 左侧名称列固定 ===
    const colStart = win.firstCol;
    const colEnd = win.lastCol;
    const rowStart = win.firstRow;
    const rowEnd = win.lastRow;
    const rowsWorldY = padT + (metrics.showRuler ? rowH : 0);
    const logoWorldY = rowsWorldY + nSeq * rowH + 6;
    const classicWorldY =
      rowsWorldY + nSeq * rowH + (metrics.showsSeqLogo ? config.seqLogoHeight + 8 : 0) + 5;

    ctx.save();
    ctx.beginPath();
    ctx.rect(seqStartX - 2, 0, Math.max(0, viewportW - (seqStartX - 2)), viewportH);
    ctx.clip();

    if (metrics.showRuler && padT + rowH >= viewTop && padT <= viewBottom) {
      const sy = padT - logicalScrollTop;
      ctx.font = `italic ${Math.max(9.5, config.fontSize - 2)}px "Segoe UI", Arial, sans-serif`;
      ctx.fillStyle = config.darkMode ? "#f87171" : "#cc1a1f";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      for (let c = colStart; c <= colEnd; c++) {
        const pos = c + 1;
        if (pos % 10 === 0) {
          ctx.fillText(String(pos), layoutColX(metrics, c) - logicalScrollLeft + cellW / 2, sy + rowH / 2);
        }
      }
    }

    ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    for (let row = rowStart; row <= rowEnd; row++) {
      const worldY = rowsWorldY + row * rowH;
      if (worldY + rowH < viewTop || worldY > viewBottom) continue;
      const sy = worldY - logicalScrollTop;
      const rawSeq = alignment.sequences[row].rawSequence;
      for (let c = colStart; c <= colEnd; c++) {
        drawCell(row, c, layoutColX(metrics, c) - logicalScrollLeft, sy, rawSeq);
      }
    }

    if (metrics.showsSeqLogo && logoWorldY + config.seqLogoHeight >= viewTop && logoWorldY <= viewBottom) {
      const sy = logoWorldY - logicalScrollTop;
      for (let c = colStart; c <= colEnd; c++) {
        drawLogoColumn(c, layoutColX(metrics, c) - logicalScrollLeft, sy, config.seqLogoHeight);
      }
    }

    if (metrics.showsClassic && classicWorldY + rowH >= viewTop && classicWorldY <= viewBottom) {
      const sy = classicWorldY - logicalScrollTop;
      ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      for (let c = colStart; c <= colEnd; c++) {
        drawConsensusCell(c, layoutColX(metrics, c) - logicalScrollLeft, sy);
      }
    }

    ctx.restore();

    // 绘制固定在左侧的名称面板
    const stickyW = seqStartX - 2;
    ctx.fillStyle = bgMain;
    ctx.fillRect(0, 0, stickyW, viewportH);
    ctx.strokeStyle = borderSub;
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(stickyW - 0.5, 0);
    ctx.lineTo(stickyW - 0.5, viewportH);
    ctx.stroke();

    for (let row = rowStart; row <= rowEnd; row++) {
      const worldY = rowsWorldY + row * rowH;
      if (worldY + rowH < viewTop || worldY > viewBottom) continue;
      drawNameCell(row, padL, worldY - logicalScrollTop);
    }

    if (metrics.showsSeqLogo && logoWorldY + config.seqLogoHeight >= viewTop && logoWorldY <= viewBottom) {
      drawLogoAxis(padL + nameW - 4, logoWorldY - logicalScrollTop, config.seqLogoHeight);
    }

    if (metrics.showsClassic && classicWorldY + rowH >= viewTop && classicWorldY <= viewBottom) {
      const sy = classicWorldY - logicalScrollTop;
      ctx.font = `italic 700 ${Math.min(12, config.fontSize - 0.5)}px "Segoe UI", Arial, sans-serif`;
      ctx.fillStyle = fgMain;
      ctx.textAlign = "right";
      ctx.textBaseline = "middle";
      ctx.fillText("consensus", padL + nameW - 6, sy + rowH / 2);
    }
    return;
  }

  // === 换行分块模式：按可见块 + 块内可见行 + 可见列裁剪 ===
  for (let b = win.firstBlock; b <= win.lastBlock; b++) {
    const startCol = b * lineLen;
    const endCol = Math.min(totalCols, startCol + lineLen);
    const count = endCol - startCol;
    const lcStart = Math.max(0, win.firstCol);
    const lcEnd = Math.min(count - 1, win.lastCol);
    let worldY = padT + b * blockH;

    if (metrics.showRuler) {
      if (worldY + rowH >= viewTop && worldY <= viewBottom) {
        const sy = worldY - logicalScrollTop;
        ctx.font = `italic ${Math.max(9.5, config.fontSize - 2)}px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = config.darkMode ? "#f87171" : "#cc1a1f";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        for (let lc = lcStart; lc <= lcEnd; lc++) {
          const pos = startCol + lc + 1;
          if (pos % 10 === 0) {
            ctx.fillText(String(pos), layoutColX(metrics, lc) - logicalScrollLeft + cellW / 2, sy + rowH / 2);
          }
        }
      }
      worldY += rowH;
    }

    const rStart = Math.max(0, Math.floor((viewTop - worldY) / rowH) - 1);
    const rEnd = Math.min(nSeq - 1, Math.ceil((viewBottom - worldY) / rowH) + 1);
    for (let row = rStart; row <= rEnd; row++) {
      const rowWorldY = worldY + row * rowH;
      if (rowWorldY + rowH < viewTop || rowWorldY > viewBottom) continue;
      const sy = rowWorldY - logicalScrollTop;
      drawNameCell(row, padL - logicalScrollLeft, sy);

      ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      const rawSeq = alignment.sequences[row].rawSequence;
      for (let lc = lcStart; lc <= lcEnd; lc++) {
        drawCell(row, startCol + lc, layoutColX(metrics, lc) - logicalScrollLeft, sy, rawSeq);
      }
    }
    worldY += nSeq * rowH;

    if (metrics.showsSeqLogo) {
      worldY += 6;
      if (worldY + config.seqLogoHeight >= viewTop && worldY <= viewBottom) {
        const sy = worldY - logicalScrollTop;
        drawLogoAxis(padL + nameW - 4 - logicalScrollLeft, sy, config.seqLogoHeight);
        for (let lc = lcStart; lc <= lcEnd; lc++) {
          drawLogoColumn(startCol + lc, layoutColX(metrics, lc) - logicalScrollLeft, sy, config.seqLogoHeight);
        }
      }
      worldY += config.seqLogoHeight + 2;
    }

    if (metrics.showsClassic) {
      worldY += 5;
      if (worldY + rowH >= viewTop && worldY <= viewBottom) {
        const sy = worldY - logicalScrollTop;
        ctx.font = `italic 700 ${Math.min(12, config.fontSize - 0.5)}px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = fgMain;
        ctx.textAlign = "right";
        ctx.textBaseline = "middle";
        ctx.fillText("consensus", padL + nameW - 6 - logicalScrollLeft, sy + rowH / 2);

        ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        for (let lc = lcStart; lc <= lcEnd; lc++) {
          drawConsensusCell(startCol + lc, layoutColX(metrics, lc) - logicalScrollLeft, sy);
        }
      }
    }
  }
}

export const AlignmentCanvas = React.forwardRef<
  AlignmentCanvasHandle,
  { alignment: AlignmentResult; config: AlignmentCanvasConfig }
>(({ alignment, config }, ref) => {
  const containerRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const rafRef = useRef<number | null>(null);
  const logoCacheRef = useRef<Map<number, ColumnLogoProfile>>(new Map());
  const [viewport, setViewport] = useState<{ width: number; height: number }>({ width: 960, height: 600 });

  useEffect(() => {
    logoCacheRef.current.clear();
  }, [alignment]);

  const metrics = useMemo(
    () =>
      computeAlignmentLayoutMetrics(
        alignment.sequences.length,
        alignment.statistics.alignmentLength,
        config
      ),
    [
      alignment.sequences.length,
      alignment.statistics.alignmentLength,
      config.wrapped,
      config.lineLength,
      config.blockingSize,
      config.showCellBorders,
      config.showRuler,
      config.consensusStyle,
      config.seqLogoHeight,
      config.fontSize
    ]
  );

  const paint = useCallback(() => {
    const container = containerRef.current;
    const canvas = canvasRef.current;
    if (!container || !canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const { width: vw, height: vh } = clampCanvasViewport(
      container.clientWidth || viewport.width,
      container.clientHeight || viewport.height
    );
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const targetW = Math.ceil(vw * dpr);
    const targetH = Math.ceil(vh * dpr);
    if (canvas.width !== targetW) canvas.width = targetW;
    if (canvas.height !== targetH) canvas.height = targetH;

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    renderAlignmentViewport(
      ctx,
      alignment,
      config,
      metrics,
      container.scrollLeft,
      container.scrollTop,
      vw,
      vh,
      logoCacheRef.current
    );
  }, [alignment, config, metrics, viewport.width, viewport.height]);

  useImperativeHandle(
    ref,
    () => ({
      exportPNGDataUrl: () => {
        const dpr = Math.min(2, window.devicePixelRatio || 1);
        const fullW = Math.ceil(metrics.logicalW * dpr);
        const fullH = Math.ceil(metrics.logicalH * dpr);
        if (
          fullW > 0 &&
          fullH > 0 &&
          fullW <= MAX_EXPORT_CANVAS_SIDE &&
          fullH <= MAX_EXPORT_CANVAS_SIDE &&
          fullW * fullH <= MAX_EXPORT_CANVAS_PIXELS
        ) {
          const offscreen = document.createElement("canvas");
          offscreen.width = fullW;
          offscreen.height = fullH;
          const ctx = offscreen.getContext("2d");
          if (ctx) {
            ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
            renderAlignmentViewport(
              ctx,
              alignment,
              config,
              metrics,
              0,
              0,
              metrics.logicalW,
              metrics.logicalH,
              logoCacheRef.current
            );
            return offscreen.toDataURL("image/png");
          }
        }
        return canvasRef.current?.toDataURL("image/png") ?? null;
      }
    }),
    [alignment, config, metrics]
  );

  // 监听容器尺寸变化，锁定画布 backing store 在视口尺寸以内
  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    const syncSize = () => {
      const next = clampCanvasViewport(container.clientWidth, container.clientHeight);
      setViewport((prev) => (prev.width === next.width && prev.height === next.height ? prev : next));
    };
    syncSize();
    const ro = new ResizeObserver(syncSize);
    ro.observe(container);
    return () => ro.disconnect();
  }, []);

  // 切换数据集或换行/连续模式时回到左上角起点
  useEffect(() => {
    const container = containerRef.current;
    if (container) {
      container.scrollLeft = 0;
      container.scrollTop = 0;
    }
  }, [alignment.id, config.wrapped]);

  // 初始绘制与依赖变更重绘
  useEffect(() => {
    paint();
  }, [paint]);

  // 滚动时通过 rAF 合批重绘当前视口
  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    const onScroll = () => {
      if (rafRef.current !== null) return;
      rafRef.current = window.requestAnimationFrame(() => {
        rafRef.current = null;
        paint();
      });
    };
    container.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      container.removeEventListener("scroll", onScroll);
      if (rafRef.current !== null) {
        window.cancelAnimationFrame(rafRef.current);
        rafRef.current = null;
      }
    };
  }, [paint]);

  const spacerW = Math.max(viewport.width, metrics.cssScrollW);
  const spacerH = Math.max(viewport.height, metrics.cssScrollH);

  return (
    <div ref={containerRef} className="relative h-full w-full overflow-auto bg-white dark:bg-zinc-950">
      <div style={{ width: `${spacerW}px`, height: `${spacerH}px`, position: "relative" }}>
        <canvas
          ref={canvasRef}
          className="block sticky top-0 left-0 pointer-events-none"
          style={{ width: `${viewport.width}px`, height: `${viewport.height}px` }}
        />
      </div>
    </div>
  );
});
AlignmentCanvas.displayName = "AlignmentCanvas";
