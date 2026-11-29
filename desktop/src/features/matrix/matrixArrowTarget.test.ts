import { describe, expect, it } from "vitest";
import { matrixArrowTarget } from "./RangeMatrix";

function buildGrid(): { grid: HTMLElement; cells: HTMLElement[] } {
  const grid = document.createElement("div");
  const cells: HTMLElement[] = [];
  for (let index = 0; index < 169; index += 1) {
    const cell = document.createElement("button");
    cell.className = "matrix-cell";
    grid.appendChild(cell);
    cells.push(cell);
  }
  return { grid, cells };
}

describe("matrixArrowTarget", () => {
  it("moves one cell per arrow key", () => {
    const { grid, cells } = buildGrid();
    const from = cells[14]!; // row 1, col 1
    expect(matrixArrowTarget("ArrowRight", from, grid)).toBe(cells[15]);
    expect(matrixArrowTarget("ArrowLeft", from, grid)).toBe(cells[13]);
    expect(matrixArrowTarget("ArrowDown", from, grid)).toBe(cells[27]);
    expect(matrixArrowTarget("ArrowUp", from, grid)).toBe(cells[1]);
  });

  it("stops at the grid edges instead of wrapping", () => {
    const { grid, cells } = buildGrid();
    expect(matrixArrowTarget("ArrowLeft", cells[13]!, grid)).toBe(cells[13]);
    expect(matrixArrowTarget("ArrowRight", cells[12]!, grid)).toBe(cells[12]);
    expect(matrixArrowTarget("ArrowUp", cells[5]!, grid)).toBe(cells[5]);
    expect(matrixArrowTarget("ArrowDown", cells[168]!, grid)).toBe(cells[168]);
  });

  it("jumps to row ends on Home / End", () => {
    const { grid, cells } = buildGrid();
    expect(matrixArrowTarget("Home", cells[20]!, grid)).toBe(cells[13]);
    expect(matrixArrowTarget("End", cells[20]!, grid)).toBe(cells[25]);
  });

  it("ignores other keys and targets outside the grid", () => {
    const { grid, cells } = buildGrid();
    expect(matrixArrowTarget("Enter", cells[0]!, grid)).toBeNull();
    expect(matrixArrowTarget("ArrowDown", document.body, grid)).toBeNull();
  });
});
