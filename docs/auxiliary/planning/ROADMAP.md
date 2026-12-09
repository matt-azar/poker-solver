# Roadmap to a complete Pio-like solver

Heads-up NLHE study application with solving, analysis, automation, persistence, training, and interface capabilities comparable to PioSolver/PioViewer — in this project's own design. Target includes postflop and Edge-style preflop. Living ledger: [FEATURE_PARITY.md](FEATURE_PARITY.md).

Finished means a player can configure a tree, solve it, inspect a line, save, resume, lock a scenario, and train through a GUI. Study surface: Zig `solver-engine` typed IPC and the React desktop client ([DESKTOP_UI.md](../../DESKTOP_UI.md)). Comparison target: documented PioSolver 3.11 [S1][S2]. Mark unverified details unverified. “All features” means the audited list.

Separate three releases:

| Release | User outcome | Required scope |
|---|---|---|
| A: dependable postflop study tool | Build, solve, inspect EV/equity, save, reopen, and continue a useful postflop solution | M0–M5, core M6, release hygiene |
| B: complete postflop workstation | Efficient broad-range betting solves, node locks, reports, queues, trainer, profiling, rake/ICM, polished UI | M0–M11 and applicable M13 gates |
| C: full frozen-reference coverage | Add validated preflop solving and close every audited reference-feature gap | M12–M13 and entire parity ledger |

Release A is the dependable postflop study tool in the table. A finished feature includes its numerical semantics, failure behavior, saved-state behavior, UI, tests, and documentation.

## 2. Starting point and evidence

Foundation in place: one Zig public tree for flop, turn, and river. CFR+ with active-player flooring. Blocker-aware showdowns. First-public-card parallelism. Engine allocation budget (default 1024 MiB). Node-scoped browsing. `street-config` `threads` defaults to 1. The Study draft starts from machine fast defaults (on 4 or more CPUs, n−2). The host then caps the count with `WorkerBudget.maxTrainThreads`.

Flop, turn, and river are one betting tree (two, one, or zero cards left) in the Zig Session.

Also landed on the Zig Study path: conditional action EV; stop-and-keep / pause / continue; PSOL v4; check-down equity (+ buckets); made-hand categories; node locks + strategy edits; dual-session Compare (baseline snapshot on resolve-locked); pot rake; ICM and path incentives on the terminal when configured; Windows NSIS Study installer (Zig sidecar only); flop/turn draw and backdoor tags in Study. The trainer is CFR+. Compact saves, a durable batch queue, trainer packs, and preflop are still open. No head-to-head Pio performance or solution-quality equivalence. Acc / time-to-Accuracy walls are not cutover blockers.

Full-range check-down measures whether a large tree fits. Timed betting fixtures and pinned raw-table comparisons stay under the protocol that produced them. Current checks: [TESTING.md](../engineering/TESTING.md), [BENCHMARKS.md](../engineering/BENCHMARKS.md). CI has no sanitizer jobs.

## 3. Feature coverage ledger

The living inventory is [FEATURE_PARITY.md](FEATURE_PARITY.md). Each leaf feature needs: reference version/source, observed behavior, current status, milestone, acceptance test/demo, limitations, and evidence commit. Use states `unverified`, `missing`, `partial`, `verified`, and `not applicable with explanation`. Give every option inside a family its own row.

| Feature family | Current position | Delivery |
|---|---|---|
| Heads-up postflop CFR, chance, blocker handling, best responses | Zig Session frozen CFR+ public tree for 3/4/5 cards; `zig build test` pins | M0, M6 |
| Conditional combo/action EV; both-player values | Host `values` IPC on decision nodes | M1 |
| Equity, action ranges, distributions, hand categories | Check-down equity + buckets; made-hand categories; flop/turn draw and backdoor tags | M2 |
| Weighted range editing, range libraries, board input | 13×13 paint, presets, nested folders under `configs/ranges` (Tauri FS Library) | M2–M3 |
| Configurable betting trees and visual line editing | `street-config 1` + tree edits; Study Build `tree_preview` / `plan_memory` | M3 |
| Stop-and-keep, pause/continue, accuracy stopping | Present over IPC; construction-time stop/pause still publishes nothing; Acc walls ≠ cutover gates | M4 |
| Full saves, resumable checkpoints, compact saves, lazy load | PSOL v4. Save modes Study and Continue. Catalogue folders. Compact and lazy load are open | M5, M10 |
| Broad practical betting-tree scale and competitive convergence | Study corpus + Zig digs; Pio parity unproven | M6 |
| Full and combo node locking, editing, re-solving | Locks + resolve_locked + strategy edits + dual-session Compare over IPC | M7 |
| Rake, ICM, opponent incentives | Pot rake, ICM, and path incentives on Zig terminals when configured; NashConv is then modeled utility | M8 |
| Turn/river and multi-flop aggregation, filtered reports | Client Compare runouts; aggregation open | M9 |
| Scriptable engine, durable batch queue, exports | Zig CLI + typed IPC; durable queue open | M9 |
| Drill trainer, packs, session statistics, hand histories | `hand-history 1` and `holdem-study-cli from-hh`. Packs, drills, and session statistics are open | M11 |
| Preflop solver, weighted flop subsets, chart editor | Missing | M12 |
| Modern study GUI: layouts, two-player grids, shortcuts, themes, localization | React Study dark-only chrome; node nav + matrix + permanent right rail; View menu dual range and lower dock; one layout in localStorage (`study-layout-v3`); help overlay lists s, x, c, 1, 2, 3, [, ], arrow keys, Esc, and ?. Home and End move in the matrix and are not on the overlay. The matrix is one tab stop. Named layout presets and localization are open | Land with each feature; finish in M13 |
| Stable delivery, help, upgrade/recovery, complete validation | Unsigned Windows NSIS (Zig sidecar) + `zig.yml` / desktop CI; signed upgrade story open | Continuous; M13 release gate |

The audit must also inspect small utilities: standalone equity calculator, preflop chart image export, clipboard formats, all-lines/line-frequency views, strategy simplification tools, range selection predicates, links/bookmarks, report exports, settings persistence, and diagnostics. Determine exact reference behavior before claiming each utility matches. Compare desktop Pro and Edge. PioCloud hosting, commercial licensing, and proprietary file compatibility enter the ledger only after an explicit scope decision.

## 4. Ordered implementation milestones

### M0 — Preserve the baseline and make publication atomic

The publication exception-safety fix is in the session. `zig.yml` runs the Zig build and tests on Linux and Windows. Desktop tests run in `ci.yml`. The parity ledger is [FEATURE_PARITY.md](FEATURE_PARITY.md). A hands-on audit of a pinned Pio installation is still open. CI has no sanitizer jobs.

Implement the already specified exception-safety fix: construct potentially throwing completed-status data before committing result ownership or terminal phase. Test throwing publication callbacks on both acceptance and cancellation paths. Preserve stop-before-publication, stop-after-completion, stale-job handling, retirement-before-replacement, and reader lifetime rules.

Pin compiler/build, configuration hashes, test fixtures, metric conventions, and benchmark protocols. Linux and Windows Zig CI and the parity ledger exist. Desktop tests run in `ci.yml`. Targeted sanitizer jobs are still absent. Report skipped tests explicitly. A short reference-product workflow for each feature family is still open.

**Gate:** publication failure exposes no result; current numerical/UI/session tests pass.

### M1 — Conditional action EV

Flop, turn, and river decision nodes return these values. A generic export stays strategy-only.

Implement the separate detailed EV specification already delivered. Force the selected legal action once, then follow the completed average strategy for both players. Support zero-probability actions and supported hands with zero own strategic reach. Normalize by compatible opponent reach; zero opponent support leaves the value undefined.

Preserve explicit player signs and the existing root-centered net-chip utility. Keep actual reach and counterfactual EV availability distinct. Expose the query explicitly; ordinary status and navigation stay cheap. Show per-combo action EV and mixed EV, with correct weighted group aggregation and visible units.

**Gate:** independent pair-and-runout oracle agreement, exact turn-bluff fixtures, root EV reconstruction, no table mutation, bounded query workspace, stale-response and lifetime tests. The profile epoch follows mutations, tiny compatible mass uses a direct sum, and the value worker joins on shutdown. No new 300-iteration campaign unless solver behavior changes. M1 stays open until those checks pass.

### M2 — Range and equity analysis with a useful study screen

Create a shared range model/editor: 13×13 grid, exact combos, arbitrary nonnegative weights, brush/select controls, text import/export, copy/paste, undo/redo, and presets. Named presets under `configs/ranges` support nested folders. Study Library reads them through Tauri FS (`library_*`), not an HTTP ranges API. Clearly distinguish input weights, strategy-conditioned weights, compatible-pair marginals, and combo counts.

Add exact showdown equity per combo and range, conditional on the current board and compatible opponent distribution. State whether an equity display assumes check-down, and keep that label separate from strategic EV. Check-down equity distributions are ten fixed buckets on the host `equity` payload; the Study Equity dock tab draws histograms, a band filter, and an OOP vs IP chart from compact hand rows. Made-hand categories cover five-card boards; flop/turn expose multi-label draw/backdoor tags. Support a standalone equity-calculator workflow.

Build coordinated OOP/IP grids, selected-combo details, all-action strategy bars, equity/EV modes, range-after-action views, and runout switching that preserves the intended betting history where legal. Make missing/unsupported data visibly different from zero.

**Gate:** independent weighted equity enumeration including ties/blockers; aggregate totals reconcile; range text and grid round-trip; no accidental average of unweighted hand categories. A user can explain one mixed strategy and compare adjacent runouts without exporting the entire tree.

### M3 — Complete tree configuration and visual editing

Version a canonical game/tree configuration. Include board, initial contributions/dead money, effective stacks, weighted ranges, and per-player/per-street bet, raise, and donk settings. Specify pot percentages, chip amounts, raise multiples, geometric sizing, rounding, minimum legal raises, short all-ins, all-in thresholds, size merging, and deduplication.

Pio's documented builder includes sizing expressions, betting caps, forced lines and line editing [S3]. Turn these into leaf items in our ledger, including less-used spread-limit/limit-style options if required for literal reference coverage. A size restriction and a node lock are separate ledger items.

Add a visual tree preview with add/remove/force line operations, explicit canonical action labels, saved templates, and a pre-build memory plan. Distinguish estimated engine allocation from measured allocation and whole-process memory. Validate before destructive replacement of a useful current solution. Study Build calls host `tree_preview` and `plan_memory`. Those ops compile a temporary tree and do not replace the loaded session. Force, Remove, and AddSize round-trip in `street-config 1`.

**Gate:** canonical configuration rebuilds the same tree; every displayed sizing rule has legal-edge-case tests; edits invalidate derived results; failed estimates/builds explain the offending configuration. Curated small trees match independent enumerators.

### M4 — Solve control that preserves useful work

Introduce separate operations: cancel-and-discard, stop-and-keep, pause at a safe boundary, resume, and finish at a target. Existing cancellation must retain its tested semantics. A stop-and-keep publishes a coherent evaluated average at a complete algorithm boundary. Cancellation during construction publishes nothing.

Provide iteration, elapsed-time and measured-gap targets, configurable evaluation cadence, convergence history, and honest progress information. Study `time_limit` stops at an iteration boundary. Eval cadence comes from the job `samples` field, capped so a refresh is at most 10 iterations apart, unless the caller sets `eval_every`. Targets can only be declared achieved at an actual evaluated checkpoint. Continue keeps the open session: regrets, average weights, and iteration numbering stay. Host `solve` accepts `time_limit` and `eval_every`.

Design immutable solution revisions and an exclusive training owner. Browsing and training use a snapshot when the budget has room for one. Otherwise suspend browsing and show that state.

**Gate:** uninterrupted N+M iterations equal N then resume M under the same deterministic implementation. Gates cover pause/stop/replace/failure races without sleeps. Users can stop a long solve, inspect it, then improve it.

### M5 — Reliable saves, reload and recovery

Define a versioned native container with configuration, structural fingerprint, action/combo order, algorithm/version parameters, iteration/averaging state, precision, utility model, locks, and checksums. The shipped file is one PSOL v4. Save mode Study sets `study_only` and drops trainer tables. Save mode Continue keeps them. Separate study and checkpoint files are not the format.

Implement atomic save/replace, load validation, bounded decompression and allocations, corruption/truncation handling, unsupported-version errors, and migration fixtures. Rebuild disposable rank caches at load time. Recent solutions are listed in Library. File → Open solution… and the Study Open button open the solutions catalogue. The catalogue has user folders. Tags, solution previews, and a richer overwrite flow remain open.

**Gate:** fresh-process load reproduces strategies, values, node queries and configuration; continuation matches an uninterrupted run. Interrupted writes preserve the prior file. Over-budget load fails cleanly without leaking the old/new engine. Full-size saves work before compact/lazy formats.

### M6 — Practical scale and competitive time-to-accuracy

Run this workstream alongside product development, but land changes separately. Build a benchmark corpus spanning river/turn/flop, broad and narrow ranges, varied boards, asymmetric distributions, multiple bet sizes/raises, and representative stacks. Include cold construction/cache fill, training, evaluation, browsing and peak memory.

Evaluate algorithm alternatives such as discounted or predictive regret methods, and document the exact update and averaging semantics. Pio 3.10 documents a newer algorithm and different memory and performance modes [S4]. Choose a method by measured time to a common quality target.

Investigate exact suit isomorphisms, compact slot indexing, memory layout, SIMD, task granularity, and best-response parallelism. Training tables are three `f32` arrays (`regret`, `strategy_sum`, `sigma`): 12 bytes per hand-action entry while training. Publish adds a separate average. Optional 16-bit block compression is still open. Exact symmetry reduction must respect board, weighted ranges, locks and incentives; arbitrary suit-asymmetric inputs can destroy a symmetry. Approximate bucketing is its own labeled mode. Exact postflop cards remain the default.

Address stored-index limits with checked wider/segmented representations when required. Keep the small enumerator as an oracle. Scale one batch solver, and publish a hardware profile for each supported tree size, including which trees fit in 1 GiB.

Five-card boards already solve on the shared Zig Session tree. Cards still to come are two, one, or zero. Remaining M6 work is scale and time-to-accuracy.

**Gate:** each optimization passes an appropriate oracle or parity gate and budget failure tests. Five-card public-tree pins stay green. Algebra-preserving kernel changes retain pins. Algorithm and precision changes compare on solution quality. Publish same-machine paired measurements, including evaluation cost and variance. Multi-size full-range betting trees must converge within a declared hardware envelope before broad practical parity is claimed.

### M7 — Strategy editing, node locking and constrained re-solving

Locks and strategy edits ship over typed IPC (`list_locks`, `put_lock`, `delete_lock`, `resolve_locked`, strategy-edit ops). Default lock scope is the selected board. Dual-session Compare retains an immutable baseline average on resolve-locked and diffs via host `compare`. PSOL v4 stores the CFR+ trainer. Strategy edits are session overlays. Lock code is `engine/src/solve/node_lock.zig`.

Implement immutable scenario forks, manual strategy editing, full-node and selected-combo locks, validated probability rows, lock visualization, copy/paste, presets, undo, unlock and reset. The UI separates editing a stored strategy from locking selected hands against later updates [S5].

Locked actions remain part of reach, terminal values, averaging, and opponent optimization. Specify warm-start versus reset behavior. General partial-action constraints, when supported, use an explicit feasible-probability set.

Add baseline-versus-modified comparison: strategy changes, both-player EV changes, and where the response changes. Recompute the correct metrics for a constrained game. Report constrained deviation gains separately from unrestricted gains against the resulting profile.

**Gate:** tiny locked games agree with independent exact optimization; locked rows never drift; unlocked rows respond; saves preserve locks; all cached analyses invalidate on revision changes. An end-to-end demo edits a tendency, locks it, solves a response, and compares the result with the baseline still available.

### M8 — Rake, ICM and opponent incentives

The terminal order is chip+rake, then optional ICM, then path incentive deltas. Deal-by-deal evaluation uses `engine/src/kernel/terminal.zig`. Production frozen CFR+ uses `FrozenCtx.modeledTerminal` in `engine/src/solve/frozen_walk.zig`. Empty ICM and empty incentives leave the chip terminal unchanged. CFR and best response use each seat's modeled utility. Pot-rake rate/cap collection is in [RAKE.md](../payoffs/RAKE.md). ICM is in [ICM.md](../payoffs/ICM.md). Incentives are in [INCENTIVES.md](../payoffs/INCENTIVES.md). `street-config 1` carries `rake-rate`, `rake-cap`, optional `icm-stacks` / `icm-payouts`, and optional `incentive` / `edge-tag` lines.

Next: previews and scenario persistence, combo/draw auto-tags, runout incentives. Keep chip EV and modeled utility separately labeled. Do not claim chip Nash-gap under active incentives.

Pio exposes rake/ICM configuration and opponent profiling [S6, S7]. State convergence claims for the game that was solved. Zero-sum CFR guarantees cover the zero-sum chip model. Use both unilateral deviation gains as diagnostics, and check a general-sum model on its own fixtures before calling it supported. Check a constant-sum surrogate against the incentives it is meant to represent.

**Gate:** terminal payouts match independent examples; each player's best response is independently checked; metric labels and units remain correct. General-sum fixtures reach the declared tolerance, or the mode states its limitation. Zero-rake/plain-chip mode retains existing results.

### M9 — Reports, automation and batch solving

Current saves are PSOL v4. Study Compare runouts reports one betting line across turn or river cards, with action frequencies, EV, and equity. `holdem-study-cli` (`plan`, `solve`, `from-hh`) and Build Export job / Import job share `holdem-study-job/1`. Still open: hand-category breakdowns on that report, charts, CSV, and multi-flop reports over explicitly weighted board sets with board-texture filters. Pio's 3.9 release specifically adds richer flop aggregation [S8].

Every report states its weighting measure. Weight each report by compatible-pair mass. Distinguish ex-ante board frequency, frequency conditional on reaching a line, and an intentionally uniform study-board sample.

Version the engine command/API contract and expose all supported core operations independently of the UI. Add scripting examples, schema discovery, deterministic exits/errors and streaming progress. A UPI-compatible adapter is an optional interoperability layer with its own tests.

Build a persistent job queue: templates × boards × scenarios, sequential default execution, resource admission, pause/retry/cancel, restart recovery, logs, checksummed output manifests, and report generation. Isolate failures by job. Include self-play hand-history export with documented semantics and supported target formats. The versioned `hand-history 1` document in [HAND_HISTORY.md](../notes/HAND_HISTORY.md) is the first export contract for one HU hand (board, stacks/pot, optional holes or range labels, action line, terminal pot/outcome).

**Gate:** generated reports match a direct small-tree aggregation oracle; CLI and UI produce equivalent results; an interrupted batch resumes with each completed job kept once. Start with a small reproducible board subset, then scale.

### M10 — Compact saves, fast browsing and subtree reconstruction

After full save correctness, add indexed/chunked storage, optional compression, lazy loading and bounded eviction. Specify which operations require full materialization. Pio documents partial loads and compact saves with omitted streets [S9].

Treat omitted-street reconstruction as a separate mathematical feature. Persist sufficient boundary information and define the reconstruction algorithm, target accuracy and permitted operations. State the guarantee that comes with solving a subtree from a range snapshot. An exact stored-node load and an approximate recomputation are separate operations.

**Gate:** full and lazy representations agree on stored data; reconstructed results satisfy a published error/quality contract against full saves. Truncated/compressed corruption fails safely; eviction respects active readers and budgets. Measure file size, cold/warm load, first-node latency and reconstruction time.

### M11 — Trainer and study sessions

The `hand-history 1` document is the played-hand record. `holdem-study-cli from-hh` reads a five-card file and writes a `holdem-study-job/1` job. Packs, drills, and session statistics are still open. Build training packs from saved solutions and scenario filters: position, board texture, hand category, action history, street and selected lines. Sample legal deals from the declared joint distribution. Provide reproducible seeds and a diagnostic mode that oversamples rare situations while labeling that sampling choice.

Deliver table view, action controls, instant/delayed feedback, combo strategy and EV, local decision cost, review history, bookmarks, and session statistics. Score a mixed action by its EV, including low-frequency actions in the mix. Show local EV loss and whole-strategy exploitability as separate numbers.

Add multi-spot packs, multiline drills, keyboard operation, customizable table themes and bounded extension support. Pio's newer trainer emphasizes targeted filters and immediate on-table feedback [S10]; 3.11 adds themes and multiline sessions [S1]. Keep theme execution isolated from solver/session state.

**Gate:** legal-deal sampling passes exact small-distribution checks; feedback reproduces M1 values; seeded sessions replay; loading a wrong/missing solution revision fails explicitly; a complete drill/review workflow works without developer tools.

### M12 — Preflop research and implementation

Treat this as a separate major program after the postflop engine, saved formats and automation are stable. Start with exact small games, then a heads-up preflop tree with blinds, positions, initial contributions, limps, opens, reraises, all-ins and proper postflop transitions. “6-max BTN versus BB” names starting ranges for a heads-up tree.

Add weighted flop subsets, conditional card-removal probabilities, postflop tree templates per preflop exit, suit mapping and range transport. Pio's documented preflop construction composes preflop lines, postflop exits and flop subsets [S11]. Its Edge offering identifies preflop as requiring substantially more hardware [S12].

Write a memory/time feasibility study before a large implementation. Decide exact versus abstracted dimensions explicitly. If using buckets, compressed boundaries or sampled boards, version the abstraction and report its error scope. Report deviation gains as exploitability of the solved restricted game.

Provide preflop grid views, range export, chart creation/images, subset management, batch solving and continuation. Set the benchmark on workstation-scale hardware.

**Gate:** forced small subsets agree with brute-force composition; total chance mass and suit remaps are correct; increasing subset/abstraction fidelity produces documented stability results. Compare selected matched preflop trees with the reference. Only then mark Edge-style parity complete.

### M13 — Reference audit, interface completion and release

Finish the feature ledger against an actual pinned reference installation. Walk every relevant menu, dialog, configuration field and complete user journey. Record evidence and close discrepancies; a missing reference installation leaves the audit open.

Ship a coherent application used through a modern, easy-to-use GUI: setup/library, tree builder, solve monitor, analysis browser, range explorer, scenarios/locks, reports/queue, trainer, settings/help. The Study page is node navigation above the range matrix, a permanent right rail (Actions and Hands), and a lower analysis dock. View can show a dual range matrix, hide the lower dock, and reset the layout. That layout is stored in localStorage (`study-layout-v3`). Chrome is dark-only. A stored light or system preference is dropped on read. Solve, Continue, Pause, and Stop sit in the status bar. The help overlay (`?`) lists `s` Solve, `x` Stop, `c` Continue, `1` Strategy, `2` Range, `3` EV, `[` Back, `]` Forward, arrow keys to move in the matrix, `Esc` Clear selection, and `?` Toggle help. Home and End move to the ends of the current matrix row and are not on the overlay. The matrix is one tab stop. The Study assistant opens on the right the first time. A dragged position is kept. Hands frequency view shows Freq · EV once that node's values have settled. The Solve menu lists Solve (S), Continue (C), Pause, Stop (X), Calculate EV, Resolve locked, and Compare to baseline. Still open on this milestone: named layouts, localization, saved-solution and node bookmarks, and deep links with revision identity. Pio's browser, layout, and URI features are the reference [S13, S14]. The interface is a product surface: fast to learn, dense enough for daily study, and complete enough that the CLI is optional.

Deliver an installer/package for the primary platform, versioned settings, upgrade migration, crash diagnostics, clean shutdown, offline operation and testable uninstall behavior. The engine boundary is Zig `solver-engine` typed IPC on inherited pipes. Validate imported files and control requests. Land packaging and GUI work with the features they belong to. The finished interface is the M13 surface.

**Gate:** a fresh-machine user can install, configure a game, solve to a stated quality, inspect a rare runout, save/reopen/resume, lock and compare a scenario, queue reports, and complete a drill in the GUI, without a terminal. Every parity-ledger item has evidence or a prominently stated limitation. Full reference parity requires every required ledger item to be resolved.

## 5. Cross-cutting contracts

Use explicit domain objects for game configuration, public tree, algorithm state, immutable solution revision, payoff model, analysis result and persistent manifest. Keep their versions separate. Query caches must key the exact profile, game, utility and constraints. A changed range, lock or payoff invalidates derived values.

Keep a primary service/API boundary between engine and interface. GUI, CLI, reports, and the trainer read values and ranges from the engine. Standardize IDs, units, errors and cancellation before more clients accumulate.

Continue engine-owned allocation charging. New EV workspaces, readers, report caches, queue workers and decompression buffers need explicit ownership and limits; native stacks/RSS exclusions remain visible. A resource limit fails the operation. Accuracy and the action set stay as configured.

Preserve these mathematical invariants: card removal, fixed pair-conditional chance, supported zero-own-reach counterfactuals, own-reach averaging, pass-level update contracts, consistent utility signs, and immutable published analysis. Zero-sum identities apply in zero-sum modes.

## 6. How we establish quality and speed parity

Define a matching-case manifest: board/ranges with weights, pot/contributions, stacks, every betting line, rake/ICM, payoff convention, algorithm settings, thread count and precision. Verify the games match before comparing outputs.

Pio Accuracy is the average of the two unilateral best-response improvements; NashConv is their sum. Stopping and study targets use Pio Accuracy (pot fraction by default) [S15]. For ordinary chip EV, reconcile root-centered and reference display conventions with known fold/call examples.

Compare best-response quality, root EV, representative combo/action EV and aggregate strategies. Different equilibrium mixtures can share the same quality. Use independent tiny-game oracles and, where supported, cross-evaluate exported profiles.

Measure time to the same normalized deviation target on matched trees and hardware. Separate cold/warm starts, cache init, training, evaluation and end-to-end wall. Record compiler, power state, thermal conditions, memory, repetition order and variance. Benchmark Pio's pinned algorithm on the same machine.

Choose explicit release service-level targets after measuring a representative corpus: solve time at stated quality, largest supported tree per RAM tier, first-node latency, cached navigation latency, save/load time and cancellation response. An initial correctness target for ordinary postflop benchmarks is measured Pio Accuracy/pot at or below 0.001, with stricter targets where the tree allows.

## 7. Dependencies and execution policy for Cursor

Main path: M0 → M1 → M2 → M3 → M4 → M5. Performance M6 runs as a separately reviewed stream after M0; five-card production already shares the street tree — scale that one kernel. M7 needs M1/M4 and scenario persistence. M8 needs the numerical contract and payoff refactor. M9 needs stable configurations, analysis and saves. M10 depends on M5/M6; M11 depends on M1/M2/M5; M12 depends on demonstrated M6 scale plus M5/M9. M13 is continuous, with a final audit after required features land.

Landed and tested (not a completed M2 or Pio parity claim): check-down equity + buckets with study band filtering and an OOP vs IP chart, the Equity Calculator, five-card made-hand categories, flop/turn draw/backdoor categories, nested range folders, stop-and-keep, PSOL v4 with Save modes Study and Continue, solution-catalogue folders, Library recent solutions, dual-session Compare, Compare runouts, dark-only chrome, street-config templates, named range presets, street-first node locks, and `holdem-study-cli from-hh`. Still ahead: compact saves, multi-flop reports, a durable queue, trainer packs, preflop. M3 visual line editor + plan-memory dry-run, M7 free-form strategy editing, and M8 `category_tag` / dual-utility incentives landed on this track.

Per milestone: small specification, invariants and failure modes, reviewable commits, relevant checks, user-workflow demo, ledger update with evidence. Keep accepted tests. Rerun a historical campaign when the solver behavior it checks has changed.

## 8. Sources and reference boundaries

Official reference material checked October 27, 2026. These sources establish reference features; milestone designs, ordering and acceptance criteria above are our engineering recommendations. Pio's speed claims are the vendor's measurements.

- [S1: PioSolver 3.11 release](https://piosolver.com/blog/2026-10-01-trainer-skins/) — themes, multiline trainer scenarios and UI changes.
- [S2: User manual scope](https://piosolver.com/docs/viewer/) — documentation explicitly non-exhaustive.
- [S3: Postflop tree building](https://piosolver.com/docs/viewer/postflop_tree_building/) — sizing, caps, forced/edited lines.
- [S4: PioSolver 3.10 release](https://piosolver.com/blog/2026-07-01-new-alg/) — new algorithm and compressed saves.
- [S5: Node locking](https://piosolver.com/docs/viewer/node_locking/) — editing, full-range and combo locks.
- [S6: UPI commands](https://piosolver.com/docs/upi/commands/) — engine operations, rake and ICM configuration.
- [S7: Opponent profiling](https://piosolver.com/blog/2023-12-28-incentives/) — incentives and tendencies.
- [S8: Flop aggregation](https://piosolver.com/blog/2026-02-04-flop-aggregation-reports/) — board/hand category reports.
- [S9: Saving trees](https://piosolver.com/docs/viewer/saving_trees/) — partial/full loads and operation restrictions; [feature overview](https://piosolver.com/docs/feature_overview/) for omitted-street saves.
- [S10: Trainer redesign](https://piosolver.com/blog/2025-07-20-new-trainer/) — packs, filters and feedback.
- [S11: Preflop construction commands](https://piosolver.com/docs/upi/commands/) — preflop exits, schematic trees and subsets.
- [S12: Product comparison](https://piosolver.com/docs/product_comparison/) — Pro/Edge scope and preflop hardware expectations.
- [S13: Feature overview](https://piosolver.com/docs/feature_overview/) and [release history](https://piosolver.com/blog/) — browsing, analysis and layouts.
- [S14: Viewer URI links](https://piosolver.com/docs/viewer/uri_protocol/) — navigation integration.
- [S15: Meaning of numbers](https://piosolver.com/docs/viewer/numbers_in_piosolver/) — weights, matchups, EV and reported exploitability.

## Appendix: historical phases 1-10

Narrative history of eras and design decisions (including these phases): [PROJECT_HISTORY.md](../notes/PROJECT_HISTORY.md).

The phases below were the kernel plan through the baseline reviewed above. They are complete. Section 2 is the starting point for the milestones in this document.

| Phase | Status |
| --- | --- |
| 1. Repository and tests | Complete |
| 2. Early CFR trainer fixtures (removed; Hold’em rematch pins remain) | Complete |
| 3. Generalized CFR engine + CFR+ | Complete |
| 4. Early multi-street trainer fixture (removed) | Complete |
| 5. Hold’em cards, evaluator, ranges | Complete |
| 6. Heads-up river solver | Complete |
| 7. Performance optimization | Complete |
| 8. Turn and flop solving | Complete |
| 9. Graphical strategy explorer | Complete |
| 10. Full HUNL research | Complete |

Phase 10 recorded abstraction limits for unrestricted HUNL. [HUNL.md](../reference/HUNL.md) is the current write-up.

