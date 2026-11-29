export type ShortcutAction =
  | "solve"
  | "stop"
  | "continue"
  | "help"
  | "mode-strategy"
  | "mode-range"
  | "mode-ev"
  | "save"
  | "open"
  | "escape";

export interface ShortcutBinding {
  key: string;
  action: ShortcutAction;
  label: string;
}

export const SHORTCUTS: ShortcutBinding[] = [
  { key: "s", action: "solve", label: "Solve" },
  { key: "x", action: "stop", label: "Stop" },
  { key: "c", action: "continue", label: "Continue" },
  { key: "1", action: "mode-strategy", label: "Strategy" },
  { key: "2", action: "mode-range", label: "Range" },
  { key: "3", action: "mode-ev", label: "EV" },
  { key: "?", action: "help", label: "Toggle help" },
];

/** Help-overlay rows: matched shortcuts plus keys handled by Study path nav and the matrix. */
export const SHORTCUT_HELP: { key: string; label: string }[] = [
  ...SHORTCUTS.filter((entry) => entry.action !== "help"),
  { key: "[", label: "Back" },
  { key: "]", label: "Forward" },
  { key: "← ↑ → ↓", label: "Move in matrix" },
  { key: "Esc", label: "Clear selection" },
  { key: "?", label: "Toggle help" },
];

export function isTypingTarget(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) {
    return false;
  }
  const tag = target.tagName;
  if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") {
    return true;
  }
  return target.isContentEditable;
}

export function matchShortcut(event: KeyboardEvent): ShortcutAction | null {
  if (event.metaKey || event.ctrlKey || event.altKey) {
    return null;
  }
  // Normalize case so "Escape" / "ESCAPE" / "escape" all match.
  const key = event.key.toLowerCase();
  // Escape must work even while focus is in a field (close dialogs/drawers).
  if (key === "escape") {
    return "escape";
  }
  if (isTypingTarget(event.target)) {
    return null;
  }
  if (key === "?" || (event.shiftKey && key === "/")) {
    return "help";
  }
  const hit = SHORTCUTS.find((entry) => entry.key === key);
  return hit?.action ?? null;
}
