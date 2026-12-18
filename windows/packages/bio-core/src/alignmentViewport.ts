import { ConsensusDisplayStyle } from "./models";

// 防止超出 Chromium/WebView2 单画布 ~32,767 px 上限及 CSS LayoutUnit 滚动极限
export const MAX_CANVAS_CSS_SIDE = 4096;
export const MAX_SCROLL_CSS_EXTENT = 10_000_000;

export interface AlignmentViewportConfig {
  wrapped: boolean;
  lineLength: number;
  blockingSize: 0 | 3 | 10;
  showCellBorders: boolean;
  showRuler: boolean;
  consensusStyle: ConsensusDisplayStyle;
  seqLogoHeight: number;
  fontSize: number;
}

export interface AlignmentLayoutMetrics {
  nSeq: number;
  totalCols: number;
  wrapped: boolean;
  cellW: number;
  rowH: number;
  nameW: number;
  padL: number;
  padT: number;
  seqStartX: number;
  blockGap: number;
  blockingSize: 0 | 3 | 10;
  blockSpacing: number;
  lineLen: number;
  totalBlocks: number;
  blockH: number;
  showRuler: boolean;
  showsSeqLogo: boolean;
  showsClassic: boolean;
  seqLogoHeight: number;
  logicalW: number;
  logicalH: number;
  cssScrollW: number;
  cssScrollH: number;
}

export interface VisibleAlignmentWindow {
  logicalScrollLeft: number;
  logicalScrollTop: number;
  firstBlock: number;
  lastBlock: number;
  firstRow: number;
  lastRow: number;
  firstCol: number;
  lastCol: number;
}

export function clampCanvasViewport(clientW: number, clientH: number): { width: number; height: number } {
  const width = Math.max(300, Math.min(MAX_CANVAS_CSS_SIDE, Math.floor(clientW || 960)));
  const height = Math.max(200, Math.min(MAX_CANVAS_CSS_SIDE, Math.floor(clientH || 600)));
  return { width, height };
}

export function computeAlignmentLayoutMetrics(
  nSeq: number,
  totalCols: number,
  config: AlignmentViewportConfig
): AlignmentLayoutMetrics {
  const cellW = config.showCellBorders
    ? Math.ceil(config.fontSize * 0.65) + 5
    : Math.ceil(config.fontSize * 0.65) + 2;
  const rowH = Math.ceil(config.fontSize * 1.56);
  const nameW = 175;
  const padL = 12;
  const padT = 14;
  const seqStartX = padL + nameW + 12;
  const blockGap = 6;
  const blockSpacing = 22;

  const showsSeqLogo =
    config.consensusStyle === "seqLogoBits" ||
    config.consensusStyle === "seqLogoFrequency" ||
    config.consensusStyle === "seqLogoAndClassic";
  const showsClassic =
    config.consensusStyle === "classicIUPAC" || config.consensusStyle === "seqLogoAndClassic";

  const lineLen = config.wrapped ? Math.max(20, Math.min(240, config.lineLength)) : Math.max(1, totalCols);
  const totalBlocks = config.wrapped ? Math.max(1, Math.ceil(totalCols / lineLen)) : 1;

  let blockH = nSeq * rowH + blockSpacing;
  if (config.showRuler) blockH += rowH;
  if (showsSeqLogo) blockH += config.seqLogoHeight + 8;
  if (showsClassic) blockH += rowH + 6;

  const maxGaps = config.blockingSize > 0 ? Math.floor(Math.max(0, lineLen - 1) / config.blockingSize) : 0;
  const logicalW = Math.max(760, seqStartX + lineLen * cellW + maxGaps * blockGap + 24);
  const logicalH = Math.max(360, padT + totalBlocks * blockH + 24);

  const cssScrollW = Math.min(logicalW, MAX_SCROLL_CSS_EXTENT);
  const cssScrollH = Math.min(logicalH, MAX_SCROLL_CSS_EXTENT);

  return {
    nSeq,
    totalCols,
    wrapped: config.wrapped,
    cellW,
    rowH,
    nameW,
    padL,
    padT,
    seqStartX,
    blockGap,
    blockingSize: config.blockingSize,
    blockSpacing,
    lineLen,
    totalBlocks,
    blockH,
    showRuler: config.showRuler,
    showsSeqLogo,
    showsClassic,
    seqLogoHeight: config.seqLogoHeight,
    logicalW,
    logicalH,
    cssScrollW,
    cssScrollH
  };
}

export function layoutColX(metrics: AlignmentLayoutMetrics, localCol: number): number {
  const gaps = metrics.blockingSize > 0 ? Math.floor(localCol / metrics.blockingSize) : 0;
  return metrics.seqStartX + localCol * metrics.cellW + gaps * metrics.blockGap;
}

export function localColFromWorldX(metrics: AlignmentLayoutMetrics, worldX: number, maxCols: number): number {
  if (maxCols <= 0) return 0;
  const rel = worldX - metrics.seqStartX;
  if (rel <= 0) return 0;
  if (metrics.blockingSize <= 0) {
    return Math.min(maxCols - 1, Math.floor(rel / metrics.cellW));
  }
  const groupW = metrics.blockingSize * metrics.cellW + metrics.blockGap;
  const fullGroups = Math.floor(rel / groupW);
  const rem = rel - fullGroups * groupW;
  const inGroup = Math.min(metrics.blockingSize - 1, Math.floor(rem / metrics.cellW));
  return Math.min(maxCols - 1, fullGroups * metrics.blockingSize + inGroup);
}

export function mapScrollToLogical(
  scrollPos: number,
  logicalExtent: number,
  cssExtent: number,
  viewportExtent: number
): number {
  if (logicalExtent <= cssExtent) return Math.max(0, scrollPos);
  const maxCssScroll = Math.max(1, cssExtent - viewportExtent);
  const maxLogicalScroll = Math.max(0, logicalExtent - viewportExtent);
  const frac = Math.max(0, Math.min(1, scrollPos / maxCssScroll));
  return frac * maxLogicalScroll;
}

export function computeVisibleWindow(
  metrics: AlignmentLayoutMetrics,
  scrollLeft: number,
  scrollTop: number,
  viewportW: number,
  viewportH: number
): VisibleAlignmentWindow {
  const logicalScrollLeft = mapScrollToLogical(scrollLeft, metrics.logicalW, metrics.cssScrollW, viewportW);
  const logicalScrollTop = mapScrollToLogical(scrollTop, metrics.logicalH, metrics.cssScrollH, viewportH);

  if (metrics.nSeq === 0 || metrics.totalCols === 0) {
    return {
      logicalScrollLeft,
      logicalScrollTop,
      firstBlock: 0,
      lastBlock: -1,
      firstRow: 0,
      lastRow: -1,
      firstCol: 0,
      lastCol: -1
    };
  }

  if (metrics.wrapped) {
    const firstBlock = Math.max(0, Math.floor((logicalScrollTop - metrics.padT) / metrics.blockH));
    const lastBlock = Math.min(
      metrics.totalBlocks - 1,
      Math.floor((logicalScrollTop + viewportH - metrics.padT) / metrics.blockH)
    );
    const firstCol = Math.max(0, localColFromWorldX(metrics, logicalScrollLeft, metrics.lineLen) - 1);
    const lastCol = Math.min(
      metrics.lineLen - 1,
      localColFromWorldX(metrics, logicalScrollLeft + viewportW, metrics.lineLen) + 1
    );
    return {
      logicalScrollLeft,
      logicalScrollTop,
      firstBlock,
      lastBlock,
      firstRow: 0,
      lastRow: metrics.nSeq - 1,
      firstCol,
      lastCol
    };
  }

  const rowsStartY = metrics.padT + (metrics.showRuler ? metrics.rowH : 0);
  const firstRow = Math.max(0, Math.floor((logicalScrollTop - rowsStartY) / metrics.rowH) - 1);
  const lastRow = Math.min(
    metrics.nSeq - 1,
    Math.ceil((logicalScrollTop + viewportH - rowsStartY) / metrics.rowH) + 1
  );
  // 连续模式下左侧名称列固定，序列视口从 seqStartX 开始
  const visibleSeqLeftWorld = logicalScrollLeft + metrics.seqStartX;
  const visibleSeqRightWorld = logicalScrollLeft + viewportW;
  const firstCol = Math.max(0, localColFromWorldX(metrics, visibleSeqLeftWorld, metrics.totalCols) - 1);
  const lastCol = Math.min(
    metrics.totalCols - 1,
    localColFromWorldX(metrics, visibleSeqRightWorld, metrics.totalCols) + 1
  );

  return {
    logicalScrollLeft,
    logicalScrollTop,
    firstBlock: 0,
    lastBlock: 0,
    firstRow,
    lastRow,
    firstCol,
    lastCol
  };
}
