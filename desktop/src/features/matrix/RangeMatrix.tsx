import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent as ReactKeyboardEvent,
  type PointerEvent as ReactPointerEvent,
  type RefObject,
} from "react";
import { mapActionColors } from "../../domain/actionColors";
import {
  type AggregatedHandCell,
  formatRangeInclusion,
  groupEv,
  groupHands,
  hasWithinHandActionMixing,
  isExcludedMatrixCell,
  RANGE_INCLUSION_MEASURE,
  rangeInclusionOf,
  strategyMix,
} from "../../domain/browse";
import {
  equityByCombo,
  equityHandsForNode,
  formatEvChip,
  groupEquity,
  overlaySubLabel,
  useMatrixDisplayStore,
  weightFillFraction,
} from "../../domain/matrixDisplay";
import {
  buildStrategyPaintSegments,
  type StrategyPaintSegment,
} from "../../domain/strategyPaint";
import {
  RANKS,
  type ActionValuesPayload,
  type EvDisplayBasis,
  type MatrixMode,
  type NodePayload,
} from "../../domain/types";
import { usePhoneDemoLayout } from "../../demo/phoneLayout";
import { clampDockHeight } from "../../state/layoutStore";
import { useSettingsStore } from "../../state/settingsStore";
import { useStudyStore } from "../../state/studyStore";
import { useValueBluffsHighlightStore } from "../../state/valueBluffsHighlightStore";
import { StrategyPaintBars } from "./StrategyPaintBars";
import "../../styles/matrix-density.css";

function cellKey(row: number, col: number): string {
  return `${row}:${col}`;
}

/**
 * Legacy single-matrix width÷height from when Hands sat beside the grid in
 * `matrix-stage`. Cursor-minimal puts Hands in the permanent right rail, so the
 * single grid fills the stage (see `fillStage` below). Dual-range stays square.
 * Cell type: matrix-density.css.
 */
export const SINGLE_MATRIX_WIDTH_OVER_HEIGHT = 1.5;

/**
 * Fit a `widthOverHeight` box into the measured stage.
 * Square (ratio 1): largest square on the shorter side (dual / opponent).
 * `widthOverHeight <= 0`: fill the stage (single-matrix Cursor-minimal layout).
 * Other ratios: fill height first; width follows the aspect when the stage is
 * wide enough, otherwise uses the full stage width.
 */
export function fitAspectSize(
  boxWidth: number,
  boxHeight: number,
  widthOverHeight: number,
): { width: number; height: number } {
  const bw = Math.max(0, boxWidth);
  const bh = Math.max(0, boxHeight);
  if (!(widthOverHeight > 0)) {
    return { width: Math.floor(bw), height: Math.floor(bh) };
  }
  const ratio = widthOverHeight;
  if (ratio === 1) {
    const side = Math.floor(Math.min(bw, bh));
    return { width: side, height: side };
  }
  const height = Math.floor(bh);
  const width = Math.floor(Math.min(bw, height * ratio));
  return { width: Math.max(0, width), height: Math.max(0, height) };
}

/** Fit a width/height box into the wrap (opponent pane stays square). */
function useMeasuredAspectSize(
  wrapRef: RefObject<HTMLElement | null>,
  widthOverHeight: number,
): { width: number; height: number } {
  const [size, setSize] = useState({ width: 0, height: 0 });

  useEffect(() => {
    const el = wrapRef.current;
    if (!el) {
      return;
    }
    const measure = () => {
      const next = fitAspectSize(el.clientWidth, el.clientHeight, widthOverHeight);
      setSize((prev) =>
        prev.width === next.width && prev.height === next.height ? prev : next,
      );
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [wrapRef, widthOverHeight]);

  return size;
}

/** Fit a square matrix into the wrap's measured box (shared with opponent pane). */
export function useMeasuredSquareSide(
  wrapRef: RefObject<HTMLElement | null>,
): number {
  return useMeasuredAspectSize(wrapRef, 1).width;
}

/** Inclusion weight 0–1 → dark green (empty) to bright green (full range). */
function rangeFill(weight: number): string {
  const t = Math.max(0, Math.min(1, weight));
  const r = Math.round(36 + (46 - 36) * t);
  const g = Math.round(92 + (148 - 92) * t);
  const b = Math.round(52 + (102 - 52) * t);
  return `rgb(${r}, ${g}, ${b})`;
}

/**
 * EV relative to `scale` (the grid's max |EV|): green when positive, red when
 * negative. `scale` keeps one extreme cell at full saturation.
 */
function evFill(value: number, scale: number): string {
  if (!(scale > 0)) {
    return "var(--secondary)";
  }
  const t = Math.max(-1, Math.min(1, value / scale));
  if (t >= 0) {
    const a = Math.round(t * 180);
    return `rgb(${40 + a}, ${110 + Math.round(t * 40)}, ${70})`;
  }
  const a = Math.round(-t * 160);
  return `rgb(${160 + a}, ${70}, ${65})`;
}

/** Equity 0–1 → dull blue to bright blue. */
function equityFill(equity: number): string {
  const t = Math.max(0, Math.min(1, equity));
  const r = Math.round(40 + (36 - 40) * t);
  const g = Math.round(70 + (120 - 70) * t);
  const b = Math.round(110 + (160 - 110) * t);
  return `rgb(${r}, ${g}, ${b})`;
}

/** Largest |mixed EV| on this grid. Feeds `evFill` so colors use the full range. */
function maxAbsEv(
  cells: AggregatedHandCell[],
  node: NodePayload,
  values: ActionValuesPayload,
  basis: EvDisplayBasis,
): number {
  let max = 0;
  for (const cell of cells) {
    const ev = groupEv(node, values, cell, basis);
    if (ev) {
      max = Math.max(max, Math.abs(ev.mixed));
    }
  }
  return max || 1;
}

/**
 * Partial-inclusion outline is only meaningful on a solid range fill.
 * Strategy modes paint action bars instead, so the outline stays off.
 */
function usesRangeWeightFill(mode: MatrixMode): boolean {
  return mode === "range";
}

export function RangeMatrix() {
  const currentNode = useStudyStore((s) => s.currentNode);
  const nodeValues = useStudyStore((s) => s.nodeValues);
  const matrixMode = useStudyStore((s) => s.matrixMode);
  // Settings is the authority for local vs global EV display.
  const evDisplayBasis = useSettingsStore((s) => s.settings.evDisplayBasis);
  const selectedCell = useStudyStore((s) => s.selectedCell);
  const hoverCell = useStudyStore((s) => s.hoverCell);
  const setSelectedCell = useStudyStore((s) => s.setSelectedCell);
  const setHoverCell = useStudyStore((s) => s.setHoverCell);
  const actionFilter = useStudyStore((s) => s.actionFilter);
  const valueBluffsHighlight = useValueBluffsHighlightStore(
    (s) => s.highlightCells,
  );
  const analysisFilterLabel = useValueBluffsHighlightStore((s) => s.label);
  const analysisFilterSource = useValueBluffsHighlightStore((s) => s.source);
  const clearAnalysisHighlight = useValueBluffsHighlightStore(
    (s) => s.clearHighlight,
  );
  const equity = useStudyStore((s) => s.equity);
  const displayPrefs = useMatrixDisplayStore((s) => s.prefs);
  const dualRange = useStudyStore((s) => s.layout.dualRange);
  const matrixWidth = useStudyStore((s) => s.layout.matrixWidth);
  const lowerDockOpen = useStudyStore((s) => s.layout.lowerDock);
  const lowerDockHeight = useStudyStore((s) => s.layout.lowerDockHeight);
  const setLayout = useStudyStore((s) => s.setLayout);
  const phoneDemo = usePhoneDemoLayout();
  // Single Study grid fills the left column; CSS grid owns the rail split.
  // A user width / aspect box would leave the empty gutter Matt circled.
  const fillStage = !phoneDemo && !dualRange;
  const userWidth =
    !fillStage &&
    !phoneDemo &&
    typeof matrixWidth === "number" &&
    matrixWidth > 0
      ? matrixWidth
      : null;
  const stageRef = useRef<HTMLDivElement>(null);
  // Phone / dual-range: square. Single: fill stage (ratio 0).
  const aspectRatio = phoneDemo || dualRange ? 1 : 0;
  const size = useMeasuredAspectSize(stageRef, aspectRatio);

  const onResizePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    event.preventDefault();
    if (fillStage) {
      return;
    }
    const wrap = event.currentTarget.parentElement;
    const stage = wrap?.closest(".matrix-stage");
    const startX = event.clientX;
    const measured = wrap?.getBoundingClientRect().width ?? 0;
    const startW = measured > 0 ? measured : (userWidth ?? 0);
    const stageWidth = stage?.getBoundingClientRect().width ?? 0;
    const max = stageWidth > 480 ? Math.max(180, stageWidth - 280) : 1400;
    const onMove = (ev: PointerEvent) => {
      const next = Math.min(max, Math.max(180, startW + (ev.clientX - startX)));
      setLayout({ matrixWidth: Math.round(next) });
    };
    const onUp = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  };

  const cells = useMemo(
    () => (currentNode ? groupHands(currentNode) : []),
    [currentNode],
  );

  const byKey = useMemo(() => {
    const map = new Map<string, AggregatedHandCell>();
    for (const cell of cells) {
      map.set(cellKey(cell.row, cell.col), cell);
    }
    return map;
  }, [cells]);

  const equityMap = useMemo(() => {
    const hands = equityHandsForNode(
      equity as { pending?: boolean; oop_hands?: Array<{ combo: string; equity: number }>; ip_hands?: Array<{ combo: string; equity: number }> } | null,
      currentNode?.player,
    );
    return equityByCombo(hands);
  }, [equity, currentNode?.player]);

  const actions = currentNode?.actions;
  const colors = useMemo(() => mapActionColors(actions ?? []), [actions]);

  const evScale = useMemo(() => {
    if (!currentNode || !nodeValues || nodeValues.pending) {
      return 1;
    }
    return maxAbsEv(cells, currentNode, nodeValues, evDisplayBasis);
  }, [cells, currentNode, nodeValues, evDisplayBasis]);

  const handleMatrixGridKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
    const next = matrixArrowTarget(event.key, event.target, event.currentTarget);
    if (next) {
      event.preventDefault();
      next.focus();
    }
  };

  const matrixAria =
    matrixMode === "range"
      ? `Hand range matrix (${RANGE_INCLUSION_MEASURE})`
      : "Hand range matrix";

  const gridSizeStyle: CSSProperties | undefined = fillStage
    ? { width: "100%", height: "100%" }
    : userWidth
      ? { width: "100%", height: "100%" }
      : size.width > 0
        ? { width: size.width, height: size.height }
        : undefined;

  return (
    <div
      className="range-matrix-wrap"
      data-fill-stage={fillStage ? "true" : "false"}
      style={
        fillStage
          ? {
              width: "100%",
              maxWidth: "100%",
              flex: "1 1 auto",
              aspectRatio: "auto",
              height: "100%",
            }
          : userWidth
            ? {
                width: userWidth,
                maxWidth: "100%",
                flex: "0 0 auto",
                aspectRatio: "auto",
                height: "100%",
              }
            : undefined
      }
    >
      {valueBluffsHighlight != null &&
      analysisFilterLabel &&
      (analysisFilterSource === "equity-bands" ||
        analysisFilterSource === "categories") ? (
        <div className="matrix-analysis-filter" role="status">
          <span>{analysisFilterLabel}</span>
          <button
            type="button"
            className="toolbar-btn"
            onClick={() => clearAnalysisHighlight()}
          >
            Clear filter
          </button>
        </div>
      ) : null}
      <div className="range-matrix-stage" ref={stageRef}>
        <div
          className="range-matrix matrix-density range-matrix--no-axis"
          role="grid"
          aria-label={matrixAria}
          style={gridSizeStyle}
          onMouseLeave={() => setHoverCell(null)}
          onKeyDown={handleMatrixGridKeyDown}
        >
          {RANKS.map((rowRank, row) => (
            <MatrixRow
              key={`r-${rowRank}`}
              row={row}
              byKey={byKey}
              colors={colors.byIndex}
              matrixMode={matrixMode}
              selectedCell={selectedCell}
              hoverCell={hoverCell}
              actionFilter={actionFilter}
              valueBluffsHighlight={valueBluffsHighlight}
              currentNode={currentNode}
              nodeValues={nodeValues}
              evDisplayBasis={evDisplayBasis}
              evScale={evScale}
              equityMap={equityMap}
              displayPrefs={displayPrefs}
              setSelectedCell={setSelectedCell}
              setHoverCell={setHoverCell}
            />
          ))}
        </div>
      </div>
      {/* Column split is CSS grid (study-columns); no in-matrix width handle. */}
      {phoneDemo || fillStage ? null : (
        <div
          className="resize-handle resize-handle--vertical range-matrix__resize"
          style={
            lowerDockOpen
              ? { bottom: clampDockHeight(lowerDockHeight) }
              : undefined
          }
          onPointerDown={onResizePointerDown}
          role="separator"
          aria-orientation="vertical"
          aria-label="Resize range matrix"
          title="Drag to resize the range grid"
        />
      )}
    </div>
  );
}

interface Selected {
  row: number;
  col: number;
  text: string;
}

interface DisplayPrefs {
  rangeWeightHeightFill: boolean;
  cellOverlay: "none" | "ev" | "equity" | "both";
  colorByOverlay: boolean;
}

interface RowProps {
  row: number;
  byKey: Map<string, AggregatedHandCell>;
  colors: string[];
  matrixMode: MatrixMode;
  selectedCell: Selected | null;
  hoverCell: Selected | null;
  actionFilter: number | null;
  /** When non-null, dim matrix cells whose label is not in the set. */
  valueBluffsHighlight: ReadonlySet<string> | null;
  currentNode: NodePayload | null;
  nodeValues: ActionValuesPayload | null;
  evDisplayBasis: EvDisplayBasis;
  evScale: number;
  equityMap: Map<string, number>;
  displayPrefs: DisplayPrefs;
  setSelectedCell: (cell: Selected | null) => void;
  setHoverCell: (cell: Selected | null) => void;
}

function MatrixRow({
  row,
  byKey,
  colors,
  matrixMode,
  selectedCell,
  hoverCell,
  actionFilter,
  valueBluffsHighlight,
  currentNode,
  nodeValues,
  evDisplayBasis,
  evScale,
  equityMap,
  displayPrefs,
  setSelectedCell,
  setHoverCell,
}: RowProps) {
  return (
    <>
      {RANKS.map((_, col) => {
        const cell = byKey.get(cellKey(row, col));
        const text =
          cell?.text ??
          (row === col
            ? `${RANKS[row]}${RANKS[col]}`
            : row < col
              ? `${RANKS[row]}${RANKS[col]}s`
              : `${RANKS[col]}${RANKS[row]}o`);
        const inclusion = cell ? rangeInclusionOf(cell) : null;
        const excluded =
          matrixMode === "range"
            ? !cell || !cell.defined || inclusion == null || inclusion <= 0
            : isExcludedMatrixCell(cell);
        const empty = excluded;
        const selected = selectedCell?.row === row && selectedCell?.col === col;
        const hovered = hoverCell?.row === row && hoverCell?.col === col;

        // Paint outputs. `segments` = shared strategy bars (passive → left).
        // `solid` = a single background (range weight, EV, or equity).
        // Empty / excluded cells leave both unset and render the empty-cell color.
        let sub = "";
        let segments: StrategyPaintSegment[] = [];
        let solid: string | null = null;
        let dimmed = false;
        let filtered = false;
        let partialInclusion = false;
        let actionMixing = false;
        let measure: string | undefined;
        let title = text;
        let cellEv: number | null = null;
        let cellEquity: number | null = null;

        if (!empty && cell) {
          // Strategy modes: one shared paint path with Hands / locks / Actions mix.
          const showStrategy =
            matrixMode === "strategy" || matrixMode === "strategy-ev";
          if (showStrategy) {
            const mix = strategyMix(cell);
            segments = buildStrategyPaintSegments(
              currentNode?.actions ?? [],
              mix,
              colors,
            );
            actionMixing = hasWithinHandActionMixing(cell);
          }

          // Range: brightness is inclusion. EV: one red/green fill plus a chip.
          // strategy-ev keeps the bars above and only adds the EV as `sub`.
          if (matrixMode === "range") {
            const weight = inclusion ?? 0;
            solid = rangeFill(weight);
            sub = formatRangeInclusion(weight);
            measure = "inclusion-weight";
            partialInclusion = weight > 1e-6 && weight < 1 - 1e-6;
            title = `${text} · ${RANGE_INCLUSION_MEASURE} ${formatRangeInclusion(weight)}%`;
          } else if (matrixMode === "ev") {
            const ev = groupEv(currentNode, nodeValues, cell, evDisplayBasis);
            if (ev) {
              cellEv = ev.mixed;
              solid = evFill(ev.mixed, evScale);
              sub = formatEvChip(ev.mixed);
            } else {
              solid = "var(--secondary)";
              sub = "—";
            }
          } else if (matrixMode === "strategy-ev") {
            const ev = groupEv(currentNode, nodeValues, cell, evDisplayBasis);
            if (ev) {
              cellEv = ev.mixed;
              sub = formatEvChip(ev.mixed);
            }
          }

          // Overlay text. EV is filled here only when the mode didn't set it
          // (strategy, range). Equity is separate so "both" can show both.
          if (
            displayPrefs.cellOverlay !== "none" &&
            (displayPrefs.cellOverlay === "ev" ||
              displayPrefs.cellOverlay === "both") &&
            cellEv == null
          ) {
            const ev = groupEv(currentNode, nodeValues, cell, evDisplayBasis);
            if (ev) {
              cellEv = ev.mixed;
            }
          }
          if (
            displayPrefs.cellOverlay === "equity" ||
            displayPrefs.cellOverlay === "both"
          ) {
            cellEquity = groupEquity(cell, equityMap, currentNode);
          }

          const overlaySub = overlaySubLabel(
            displayPrefs.cellOverlay,
            cellEv,
            cellEquity,
          );
          if (overlaySub) {
            // Additive overlay replaces mode sub when set (strategy colors stay).
            if (matrixMode === "strategy" || matrixMode === "strategy-ev") {
              sub = overlaySub;
            } else if (matrixMode === "range") {
              sub = overlaySub;
            } else if (matrixMode === "ev" && displayPrefs.cellOverlay !== "ev") {
              sub = overlaySub;
            }
          }

          // Recolor a solid cell from the overlay. Strategy bars win: if
          // `segments` is set, action colors stay and the overlay is text only.
          if (
            displayPrefs.colorByOverlay &&
            displayPrefs.cellOverlay !== "none" &&
            segments.length === 0
          ) {
            if (
              (displayPrefs.cellOverlay === "ev" ||
                displayPrefs.cellOverlay === "both") &&
              cellEv != null
            ) {
              solid = evFill(cellEv, evScale);
            } else if (
              displayPrefs.cellOverlay === "equity" &&
              cellEquity != null
            ) {
              solid = equityFill(cellEquity);
            }
          }

          // Value / Bluffs tab: dim hand classes that are not bluffs/value bets.
          // Takes priority over action-filter dimming while the tab is open.
          if (valueBluffsHighlight != null) {
            dimmed = !valueBluffsHighlight.has(text);
          } else if (actionFilter != null && cell.actionMass.length) {
            // Selected action: dim cells that barely use it, outline the rest.
            // With no overlay, the sublabel becomes that action's share of the cell.
            const share =
              cell.marginalSum > 0
                ? cell.actionMass[actionFilter] / cell.marginalSum
                : 0;
            dimmed = share < 0.02;
            filtered = share >= 0.02;
            if (showStrategy && displayPrefs.cellOverlay === "none") {
              sub = `${(share * 100).toFixed(0)}%`;
            }
          }
        }

        // Partial-inclusion chrome is only for solid weight fills, never mix bars.
        if (actionMixing || !usesRangeWeightFill(matrixMode)) {
          partialInclusion = false;
        }

        // Height fill anchors color to the bottom of the cell. The button stays
        // the empty-cell color; `--weight-fill` is the inclusion fraction (0–1).
        // EV mode is excluded: its color is the full-cell background, not a bar.
        const useHeightFill =
          displayPrefs.rangeWeightHeightFill &&
          !empty &&
          (matrixMode === "range" ||
            matrixMode === "strategy" ||
            matrixMode === "strategy-ev");
        // Prefer inclusion weight; if undefined on a live cell, keep full height.
        const fillFrac = weightFillFraction(
          useHeightFill,
          inclusion ?? (useHeightFill ? 1 : 0),
        );

        return (
          <button
            key={`${row}-${col}`}
            type="button"
            className="matrix-cell"
            role="gridcell"
            data-empty={empty}
            data-excluded={excluded}
            data-selected={selected}
            data-hover={hovered}
            data-dimmed={dimmed}
            data-filtered={filtered}
            data-partial-inclusion={partialInclusion}
            data-action-mixing={actionMixing}
            data-weight-fill={useHeightFill ? "true" : "false"}
            data-measure={measure}
            // One tab stop for the grid; arrow keys move between cells.
            tabIndex={row === 0 && col === 0 ? 0 : -1}
            style={
              // Height fill: CSS reads --weight-fill as the filled fraction.
              // Otherwise a solid color paints the whole button (EV / equity /
              // range with height fill off). Strategy-only cells have no solid.
              useHeightFill
                ? ({
                    ["--weight-fill" as string]: String(fillFrac),
                    background: "var(--empty-cell)",
                  } as CSSProperties)
                : solid
                  ? { background: solid }
                  : undefined
            }
            onMouseEnter={() => setHoverCell({ row, col, text })}
            onClick={() => setSelectedCell({ row, col, text })}
            title={title}
          >
            {/* Height fill: bars or the solid tint sit in a bottom-anchored box
                (.matrix-cell__weight-fill). Otherwise strategy bars fill the cell.
                EV with height fill off has neither child — color is the button. */}
            {useHeightFill ? (
              <div className="matrix-cell__weight-fill">
                {segments.length > 0 ? (
                  <StrategyPaintBars segments={segments} />
                ) : solid ? (
                  <div
                    className="matrix-cell__solid"
                    style={{ background: solid }}
                  />
                ) : null}
              </div>
            ) : segments.length > 0 ? (
              <StrategyPaintBars segments={segments} />
            ) : null}
            <span className="matrix-cell__label">
              <span>{text}</span>
              {sub ? <span className="matrix-cell__sub">{sub}</span> : null}
            </span>
          </button>
        );
      })}
    </>
  );
}

const MATRIX_SIDE = RANKS.length;

/** Cell that an arrow / Home / End key moves focus to, or null when the key is not ours. */
export function matrixArrowTarget(
  key: string,
  from: EventTarget | null,
  grid: HTMLElement,
): HTMLElement | null {
  const cells = Array.from(grid.querySelectorAll<HTMLElement>(".matrix-cell"));
  const index = from instanceof HTMLElement ? cells.indexOf(from) : -1;
  if (index < 0) {
    return null;
  }
  const row = Math.floor(index / MATRIX_SIDE);
  const col = index % MATRIX_SIDE;
  let nextRow = row;
  let nextCol = col;
  switch (key) {
    case "ArrowUp":
      nextRow = Math.max(0, row - 1);
      break;
    case "ArrowDown":
      nextRow = Math.min(MATRIX_SIDE - 1, row + 1);
      break;
    case "ArrowLeft":
      nextCol = Math.max(0, col - 1);
      break;
    case "ArrowRight":
      nextCol = Math.min(MATRIX_SIDE - 1, col + 1);
      break;
    case "Home":
      nextCol = 0;
      break;
    case "End":
      nextCol = MATRIX_SIDE - 1;
      break;
    default:
      return null;
  }
  return cells[nextRow * MATRIX_SIDE + nextCol] ?? null;
}
