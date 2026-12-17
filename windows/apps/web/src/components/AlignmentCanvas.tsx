import React, { useEffect, useImperativeHandle, useRef } from "react";
import {
  AlignmentColorScheme,
  AlignmentResult,
  ConsensusDisplayStyle,
  SequenceType,
  isNucleic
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

export const AlignmentCanvas = React.forwardRef<
  AlignmentCanvasHandle,
  { alignment: AlignmentResult; config: AlignmentCanvasConfig }
>(({ alignment, config }, ref) => {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useImperativeHandle(ref, () => ({
    exportPNGDataUrl: () => canvasRef.current?.toDataURL("image/png") ?? null
  }));

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const totalCols = alignment.statistics.alignmentLength;
    const nSeq = alignment.sequences.length;
    if (totalCols === 0 || nSeq === 0) return;

    const nuc = isNucleic(alignment.sequenceType);
    const cellW = config.showCellBorders ? Math.ceil(config.fontSize * 0.65) + 5 : Math.ceil(config.fontSize * 0.65) + 2;
    const rowH = Math.ceil(config.fontSize * 1.56);
    const nameW = 175;
    const padL = 12;
    const padT = 14;
    const blockGap = 6;
    const blockSpacing = 22;

    const showsSeqLogo =
      config.consensusStyle === "seqLogoBits" ||
      config.consensusStyle === "seqLogoFrequency" ||
      config.consensusStyle === "seqLogoAndClassic";
    const showsClassic =
      config.consensusStyle === "classicIUPAC" || config.consensusStyle === "seqLogoAndClassic";
    const useBits = config.consensusStyle !== "seqLogoFrequency";

    const lineLen = config.wrapped ? Math.max(20, Math.min(240, config.lineLength)) : totalCols;
    const totalBlocks = config.wrapped ? Math.max(1, Math.ceil(totalCols / lineLen)) : 1;

    let blockH = nSeq * rowH + blockSpacing;
    if (config.showRuler) blockH += rowH;
    if (showsSeqLogo) blockH += config.seqLogoHeight + 8;
    if (showsClassic) blockH += rowH + 6;

    const colX = (localCol: number) => {
      const gaps = config.blockingSize > 0 ? Math.floor(localCol / config.blockingSize) : 0;
      return padL + nameW + 12 + localCol * cellW + gaps * blockGap;
    };

    const maxGaps = config.blockingSize > 0 ? Math.floor(Math.max(0, lineLen - 1) / config.blockingSize) : 0;
    const width = Math.max(760, padL + nameW + 12 + lineLen * cellW + maxGaps * blockGap + 24);
    const height = Math.max(360, padT + totalBlocks * blockH + 24);

    const dpr = Math.min(2, window.devicePixelRatio || 1);
    canvas.width = Math.ceil(width * dpr);
    canvas.height = Math.ceil(height * dpr);
    canvas.style.width = `${width}px`;
    canvas.style.height = `${height}px`;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    const bgMain = config.darkMode ? "#09090b" : "#ffffff";
    const fgMain = config.darkMode ? "#f4f4f5" : "#0f172a";
    const borderSub = config.darkMode ? "rgba(255,255,255,0.16)" : "rgba(15,23,42,0.22)";
    ctx.fillStyle = bgMain;
    ctx.fillRect(0, 0, width, height);

    const refRow = Math.min(Math.max(0, config.referenceRowIndex), nSeq - 1);
    const stats = alignment.statistics;

    for (let b = 0; b < totalBlocks; b++) {
      const startCol = b * lineLen;
      const endCol = Math.min(totalCols, startCol + lineLen);
      const count = endCol - startCol;
      let y = padT + b * blockH;

      // 1. 红色斜体 10-bp 标尺
      if (config.showRuler) {
        ctx.font = `italic ${Math.max(9.5, config.fontSize - 2)}px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = config.darkMode ? "#f87171" : "#cc1a1f";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        for (let lc = 0; lc < count; lc++) {
          const pos = startCol + lc + 1;
          if (pos % 10 === 0) {
            ctx.fillText(String(pos), colX(lc) + cellW / 2, y + rowH / 2);
          }
        }
        y += rowH;
      }

      // 2. 序列行
      for (let row = 0; row < nSeq; row++) {
        const seq = alignment.sequences[row];
        ctx.fillStyle = config.darkMode ? "#18181b" : "#f8fafc";
        ctx.fillRect(padL, y, nameW, rowH);
        ctx.strokeStyle = borderSub;
        ctx.lineWidth = 0.6;
        ctx.strokeRect(padL + 0.3, y + 0.3, nameW - 0.6, rowH - 0.6);

        ctx.font = `600 ${Math.min(12, config.fontSize - 0.5)}px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = row === refRow && (config.colorScheme === "diffReference" || config.useDotsForMatches)
          ? "#2563eb"
          : fgMain;
        ctx.textAlign = "left";
        ctx.textBaseline = "middle";
        ctx.fillText(truncateMiddle(seq.name, 22), padL + 6, y + rowH / 2);

        ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
        ctx.textAlign = "center";
        for (let lc = 0; lc < count; lc++) {
          const gCol = startCol + lc;
          const ch = seq.rawSequence[gCol] ?? "-";
          const refCh = alignment.sequences[refRow].rawSequence[gCol] ?? "-";
          const consCh = stats.consensus[gCol] ?? "-";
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

          const x = colX(lc);
          if (bg !== "transparent") {
            ctx.fillStyle = bg;
            ctx.fillRect(x, y, cellW, rowH);
          }
          if (config.showCellBorders) {
            ctx.strokeStyle = borderSub;
            ctx.lineWidth = 0.6;
            ctx.strokeRect(x + 0.3, y + 0.3, cellW - 0.6, rowH - 0.6);
          }
          ctx.fillStyle = fg;
          ctx.fillText(displayCh, x + cellW / 2, y + rowH / 2 + 0.5);
        }
        y += rowH;
      }

      // 3. SeqLogo 矢量堆叠共识轨道
      if (showsSeqLogo) {
        y += 6;
        const logoH = config.seqLogoHeight;
        const axisX = padL + nameW - 4;
        ctx.strokeStyle = config.darkMode ? "#71717a" : "#475569";
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(axisX, y + 1);
        ctx.lineTo(axisX, y + logoH - 1);
        ctx.moveTo(axisX - 4, y + 1);
        ctx.lineTo(axisX, y + 1);
        ctx.moveTo(axisX - 4, y + logoH - 1);
        ctx.lineTo(axisX, y + logoH - 1);
        ctx.stroke();

        const maxBits = nuc ? Math.log2(4) : Math.log2(20);
        ctx.font = `600 9.5px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = config.darkMode ? "#a1a1aa" : "#475569";
        ctx.textAlign = "right";
        ctx.textBaseline = "top";
        ctx.fillText(useBits ? maxBits.toFixed(1) : "100%", axisX - 6, y);
        ctx.textBaseline = "bottom";
        ctx.fillText("0", axisX - 6, y + logoH);
        ctx.font = `italic 700 10.5px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = fgMain;
        ctx.textBaseline = "middle";
        ctx.fillText(useBits ? "SeqLogo (bits)" : "SeqLogo (%)", axisX - 28, y + logoH / 2);

        for (let lc = 0; lc < count; lc++) {
          const gCol = startCol + lc;
          const profile = stats.logoColumns[gCol];
          const x = colX(lc);
          // 基线
          ctx.strokeStyle = config.darkMode ? "rgba(255,255,255,0.18)" : "rgba(15,23,42,0.2)";
          ctx.lineWidth = 0.6;
          ctx.beginPath();
          ctx.moveTo(x, y + logoH - 0.5);
          ctx.lineTo(x + cellW, y + logoH - 0.5);
          ctx.stroke();

          if (!profile || profile.letters.length === 0) continue;
          let bottomY = y + logoH - 1;
          const usableH = logoH - 2;

          for (const item of profile.letters) {
            const frac = useBits ? item.bits / Math.max(1e-6, profile.maxBits) : item.frequency;
            const h = Math.max(0, Math.min(1, frac)) * usableH;
            if (h < 1.3) {
              bottomY -= h;
              continue;
            }
            const topY = Math.max(y, bottomY - h);
            const actualH = bottomY - topY;
            ctx.save();
            ctx.translate(x + cellW / 2, bottomY);
            // 基准字号 32px（实测紧致大写高度约 23px），按精确纵横比缩放到列宽与目标高度
            ctx.font = `900 32px "Arial Narrow", "Segoe UI", Arial, sans-serif`;
            const metrics = ctx.measureText(item.symbol);
            const glyphW = Math.max(1, metrics.width);
            const glyphH = Math.max(1, (metrics.actualBoundingBoxAscent || 23) + (metrics.actualBoundingBoxDescent || 0));
            const sx = (cellW - 1.4) / glyphW;
            const sy = actualH / glyphH;
            ctx.scale(sx, sy);
            ctx.fillStyle = seqLogoInkColor(item.symbol, alignment.sequenceType, config.colorScheme, config.darkMode);
            ctx.textAlign = "center";
            ctx.textBaseline = "alphabetic";
            ctx.fillText(item.symbol, 0, -(metrics.actualBoundingBoxDescent || 0));
            ctx.restore();
            bottomY = topY;
          }
        }
        y += logoH + 2;
      }

      // 4. 经典 IUPAC Consensus 行
      if (showsClassic) {
        y += 5;
        ctx.font = `italic 700 ${Math.min(12, config.fontSize - 0.5)}px "Segoe UI", Arial, sans-serif`;
        ctx.fillStyle = fgMain;
        ctx.textAlign = "right";
        ctx.textBaseline = "middle";
        ctx.fillText("consensus", padL + nameW - 6, y + rowH / 2);

        ctx.font = `700 ${config.fontSize}px "Cascadia Code", Consolas, monospace`;
        ctx.textAlign = "center";
        for (let lc = 0; lc < count; lc++) {
          const gCol = startCol + lc;
          const ch = config.showIUPACConsensus ? (stats.iupacConsensus[gCol] ?? "-") : (stats.consensus[gCol] ?? "-");
          const isCons = stats.isColumnConserved[gCol] ?? false;
          const x = colX(lc);
          let bg = config.darkMode ? "#18181b" : "#ffffff";
          let fg = fgMain;
          if (isCons && config.colorScheme !== "monochrome") {
            [bg, fg] = macVectorColors(ch, nuc, config.darkMode);
          }
          ctx.fillStyle = bg;
          ctx.fillRect(x, y, cellW, rowH);
          ctx.strokeStyle = config.darkMode ? "rgba(255,255,255,0.3)" : "rgba(15,23,42,0.45)";
          ctx.lineWidth = 0.65;
          ctx.strokeRect(x + 0.3, y + 0.3, cellW - 0.6, rowH - 0.6);
          ctx.fillStyle = fg;
          ctx.fillText(ch, x + cellW / 2, y + rowH / 2 + 0.5);
        }
      }
    }
  }, [alignment, config]);

  return (
    <div className="h-full w-full overflow-auto bg-white dark:bg-zinc-950">
      <canvas ref={canvasRef} className="block" />
    </div>
  );
});
AlignmentCanvas.displayName = "AlignmentCanvas";
