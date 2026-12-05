# Lessons for future agents

Mistakes, friction, and correctness traps observed in this repository’s history and in multi-agent cloud runs. **Read this file at the start of every coding task** (not only when spawning siblings or touching solvers). Root `AGENTS.md` and `.cursor/rules/parallel-agents.mdc` point here; keep them in sync when the short digest changes.

Related always-on rule: `.cursor/rules/parallel-agents.mdc`. Licensing: `.cursor/rules/licensing.mdc`. Refresh playbook: [`AGENT_LESSONS_REFRESH.md`](AGENT_LESSONS_REFRESH.md).

**`main` product path:** Study ships Zig `solver-engine` typed IPC. Do not add an HTTP solve server or a second engine binary.

---

## 1. Parallel Cursor agents (operational friction)

### Hard rules

1. **One writer per tree.** Delegated Task / best-of-n runners may still write into shared `/workspace` even when told to use an isolated worktree. Do not `git checkout`, reset, or commit on `/workspace` while siblings run unless you have confirmed they never touch that path.
2. **Disjoint file ownership.** Assign path prefixes per agent. Serialize shared manifests (`build.zig`, `desktop/src-tauri/tauri.conf.json`, Tauri `solver_engine.rs` spawn/IPC, `host/src/dispatch.zig`, `desktop/src/engine/client.ts` / `transport.ts`) or let only the parent edit them.
3. **Parent owns forge writes.** Subagents often lack `ManagePullRequest` and must not use `gh` to create/update PRs. After a sibling pushes, the parent opens/updates the PR and subscribes CI.
4. **Snapshot before splitting.** If the tree is interleaved, commit everything onto `cursor/wip-…-<run-suffix>`, then path-checkout onto clean feature branches from the correct base (`main`).
5. **Re-check `git status` before every commit.** Restore unexpected paths with `git checkout HEAD -- <path>`.
6. **Scope shared harness edits.** A WIP snapshot’s `build.zig` / host dispatch / desktop EngineClient will list every agent’s ops. Trim to this branch only.

### What went wrong (concrete)

| Failure | Symptom | Fix |
| --- | --- | --- |
| Shared-workspace pollution | Files appear mid-turn; missing headers; SKIP/assertion counts flip | Treat `/workspace` as contended; verify worktree paths |
| Interleaved milestones | One dirty tree mixes M2/M6/M8 | WIP snapshot → path-limited feature branches |
| Parent + agent same branch | Confusing “ahead by 1”, double commits | One owner per branch name |
| Subagent no PR | Branch on origin, no GitHub PR | Parent `ManagePullRequest` immediately |
| Wrong docs from WIP | M8 wording on an M2 PR | Edit docs from `origin/main`, apply only this milestone’s rows |
| Bad stack base | Five-card work based on a tip that lacks the shared public tree | Base on the dependency branch or include its commits |

### Suggested sibling prompt clauses

```text
Work only under this worktree path: <absolute path>.
Do not modify /workspace.
Touch only these paths: <list>.
Do not edit build.zig, tauri.conf.json, solver_engine.rs, host/src/dispatch.zig,
  or desktop/src/engine/{client,transport}.ts unless listed; if you must, add only your ops.
Branch: cursor/<name>-<run-suffix> from <exact base ref>
  (use the suffix required by this cloud run, e.g. -ce85 / -c006).
  Product tip base is origin/main.
Push with git push -u origin <branch>.
Do not open a PR (parent will ManagePullRequest).
Do not change LICENSE.
Report: tip SHA, files touched, test command + counts, compare URL.
```

### Recovery checklist (interleaved tree)

1. Inventory with `git status` / `git diff --stat`.
2. Commit all dirty + untracked onto `cursor/wip-<topic>-<run-suffix>`.
3. For each feature: branch from the product tip (`origin/main`).
4. `git checkout wip -- <only that feature’s files>`.
5. Trim shared manifests, dispatch, EngineClient, and docs.
6. `zig build` + `zig build test`; desktop `npx tsc -b` / focused vitest; fix.
7. Push; parent opens PR; subscribe CI.
8. Keep WIP for archaeology until splits are pushed.

### Post-merge / branch hygiene

- **Follow-ups on a merged head never reach `main`.** If more work lands on a branch after its PR merged (#208), rebase onto `origin/main` as a **new** PR. Do not assume the old head is still mergeable.
- Closed/merged PR heads and orphan `cursor/*` branches are pruned daily (`.github/workflows/prune-stale-branches.yml`, #199). Finish and open the PR before assuming the remote branch will stay.

---

## 2. Architecture and module boundaries

### Zig `solver-engine` IPC (current product)

Packaged Study talks to Zig over **typed IPC** (protocol 2, inherited stdin/stdout pipes via Tauri).

| Trap | Symptom | Do / Don't |
| --- | --- | --- |
| HTTP fallthrough while IPC is active | `Engine unreachable: Failed to fetch` after a healthy sidecar spawn (#288) | **Don't** `fetch("")` from Library/Study when IPC transport is selected. |
| Public demo on GitHub Pages | Blank shell or `/demo/…` 404 under `matt-azar.github.io/poker-solver/` | Deploy `dist-public-demo` with `PUBLIC_DEMO_BASE=/poker-solver/`; pack fetches must honor Vite `BASE_URL` (`withBase`). Private `?preview=` QA stays a separate entry. One-time: Pages source = GitHub Actions. |
| River-beta live browser vs demo/Tauri | Agents wire `?river-beta=1` into public-demo builds or assume Tauri pipes | Keep three entries **separate**: precomputed `?demo=` / Pages, private `?preview=`, and live river-beta (`services/river-beta/` + `?river-beta=1`). Public demo builds must never arm river-beta. Each visitor gets an **isolated** Zig sidecar via the Python service. The frames are typed IPC. Turn and flop live solving stay out of that service (#415/#416/#422). |
| River-beta session reaped / degraded | Banner stuck; Solve after idle; `ensureEngine` “succeeds” while disconnected | Treat only `connected` as success; reconnect when degraded. On `no_session`, show Session lost + **Reconnect** (fresh isolated sidecar + auto-solve). Service-down boots still mount the banner for Retry. Surface idle remaining / bounds summary from the service (#422). |
| Library needs live pipes | Templates/ranges fail until solve works | Serve templates/ranges via **Tauri FS** (`library_*`) without requiring a healthy engine session (#288, #289) |
| Console PE under GUI shell | Blank console; closing it kills the sidecar and bricks Study (#290) | Link `solver-engine` with Windows **GUI subsystem**; pass `CREATE_NO_WINDOW` on spawn as defense in depth. Keep CLI tools Console. |
| `reg.exe` LocalDumps on setup | Several brief console flashes on every Windows Study start (not the sidecar) | `diagnostics::register_local_dumps` spawns Console-subsystem `reg add` — pass `CREATE_NO_WINDOW` (and null stdio) (#377). Sidecar already has the flag; do not blame or strip `solver-engine` GUI/`CREATE_NO_WINDOW` for these flashes. |
| AVX-512 via `-Dcpu=native` | `0xc000001d` illegal instruction on older hosts | On x86_64, `zig build` defaults to `x86_64_v2` when `-Dcpu` is omitted (ZR-175). Scripts and Windows CI still pass `-Dcpu=x86_64_v2`. Use `ZIG_CPU` / `-Dcpu=native` only for host-only digs (#288, #289, #362) |
| stderr not drained | Windows ready handshake deadlocks when parent redirects stderr | Drain sidecar stderr during spawn/ready (#288) |
| Sync Tauri IPC commands | Slow `values`/compile blocks native UI thread; Status/Stop/Close cannot run | Rust owns the connection (#380): `ensure_solver_engine` / `solver_engine_request` / `kill_solver_engine_cmd` are **async**; dedicated stdin writer + stdout reader per launch; kill handle independent of writer; no per-invoke `spawn_blocking` for pipe I/O. Ready handshake must not block Tauri setup. |
| Unbounded IPC admission | Status floods / large frames starve Stop; Write queue grows without bound | `AdmissionBoard` (#381): cap outstanding count + queued bytes; reserve slots for cancel/pause; coalesce status; control priority between frames. Deadlines start at admission — `expired-before-write` vs `unknown-after-write` (never auto-replay Save/Open/Solve). Solve/Resolve use short admit timeout (ZR-106). |
| Queue saturation treated as a dead sidecar | Status flood or admission text hung-kills a live solve | Typed `queue_saturation` and admission / queued-bytes text are congestion backoff (`desktop/src/domain/sessionRecovery.ts`, #459). Soft status timeouts during Solving, or with an unsaved Complete solution, must leave the child running. |
| Exclusive mutation gate | Save or Open returns `busy` during train, or train begin returns `busy` during Save | Build, Open, Save, Solve, Continue, Resolve locked, and synchronous lock/strategy edits share `exclusiveMutationBusy` (#479). Status, cancel, and pause stay available. |
| Payload above 16 MiB | Host or desktop encode/read fails; a 64 MiB CLI reader still accepts the frame | Protocol 2 ceiling is `max_payload_bytes` (16 MiB) on the Zig host and the desktop Rust framer (#455). `holdem-study-cli` and the river-beta Python reader still accept 64 MiB. |
| Parent stdin EOF joins train first | Sidecar stays up after the UI exits, or a later Continue looks cancelled | `shutdownOnParentEof` requests stop, supersedes analysis and preview, joins Save/Open then the other workers, then requests stop again so teardown cannot clear the latch (#456). |
| Stringly IPC errors drop host codes | Study sees generic invoke strings; soft status timeouts look like pipe death | Typed fail-once recovery (#382): `solver_ipc::IpcError` taxonomy + serde envelopes. Host `ok:false` stays invoke **Ok** so TS reads `error_code`. Slow status = degraded timeout; child exit / malformed framing / write failure = `connection_loss` (fail waiters **once** on that launch only). Late replies/kills stay launch-scoped like hung kill. |
| Host smokes ≠ UI-thread claims | Zig/Linux contract smokes green while packaged Windows Study still freezes Status/Stop | `study-contract-smoke` / host overlap tests do **not** prove Tauri command-boundary concurrency. UI-thread / WebView claims need packaged Windows gates (`scripts/desktop/ipc-async-acceptance.ps1` + `ipc-test-sidecar`). |
| Timeout / retry / UI masking | Hang “fixed” in copy or poll budget while sidecar still starves or UI still blocks | Prefer root-cause ownership (IPC headroom, job/launch scope, async Rust boundary, join hygiene) over raising status timeouts, blind retries, or masking hung-kills in the UI (#372–#382). |
| `Cargo.toml` deps after `[target.'cfg(windows)'.dependencies]` | Linux `use tokio` / pin crates “undeclared” | Keys after a target table belong to that table. Keep shared pins (incl. `tokio`) under `[dependencies]` (#380). |
| Lifecycle mutex around whole RPC | Mid-train `values` stalls behind `solve` | Hold lifecycle mutex only for spawn/take/kill; dedicated writer thread (not a stdin mutex held across awaits); demux stdout by `request_id` (#282, #380) |
| Timeout kills train | One slow RPC aborts an in-flight solve | Kill on write/`Broken pipe`/shutdown; **don't** nuke train on a single RPC timeout (#289) |
| IPC stdin starved mid-flop | Packaged Windows Solve → `status-poll-hung` / `session-dead` while sidecar is **hot CPU + growing RSS** (not a crash) | Root cause (#372): MT train uses too many cores and/or begin frees a GiB tree under `session.mu`, so status never replies in time. Cap train threads (`WorkerBudget.maxTrainThreads` = n−2 on ≥4 CPUs), prefer IPC thread scheduling on Windows, free detached solutions **after** unlock, and never nest `budget.live` under `session.mu`. Soft status timeouts during building/solving must not hung-kill; do **not** “fix” poll timeouts as the fix. |
| Preview mutates session | Build Preview / plan-memory wipes a loaded Study | `tree_preview` / `plan_memory` must temp-compile **without** `begin_config` / `clearSolution` (#295) |
| Status omits iterations / sync begin | Packaged flop Solve looks frozen at “Solving — 0” until done | Host `status` must publish `iterations` + `iterations_requested`; run `begin_config` **off** the stdin loop so polls stay live during flop compile; Study awaits admit only and polls for progress (ZR-120) |
| Continue re-begins config | Continue broken after pause | `continueSolve` = host `solve` on the **open** session (no `begin_config`); mint a fresh job id (#292) |
| Study `stop` ≠ host cancel | Stop leaves jobs running | Map Study stop → host job **cancel** (#284) |
| Cancel ignores job id | Stale Stop kills `train-current` / lost solutions | Job-scoped Stop/Pause (#373+): register begin+train `active_job_id` before dispatch; `cancel`/`pause` match that id under `job_mu`; idempotent for the live id; `not_running` for completed/unknown ids — **never** `requestStop()` / pause-latch for a stale id. Clear active identity on worker terminal. |
| Hung kill ignores launch id | Watchdog/UI kill after Reconnect tears down engine B | Launch-scoped kill (#375): `kill_solver_engine_cmd` requires `expected_launch_id`; mismatch / empty id is a no-op or error — never blind-kill. Capture the hung launch id before clearing transport; clear IPC transport only when it still names that launch. |
| Analysis supersession detaches | Orphan workers UAF HostState on teardown; clear shared `analysis_running` / WorkerBudget while newer work is live | Analysis is one persistent worker. Join it on teardown. Do not `detach` it and do not spawn a new analysis thread per request (#476). Compare still parks prior threads and joins them (#375/#378). Return budget only for the generation that still owns the slot. Release the publish lease before the blocking stdout write once the reply body is owned. |
| Fake node equity | Equity looks like root on every node | Study node equity must **replay reach weights** (own actions × card removal) then check-down on the node board (#293). Calculator jobs (`start_equity_job`…) are a **different** IPC surface (#297). |
| Wide-range flop EV/equity “never loads” | Solve OK; Study EV + bottom equity tabs spin for minutes (then maybe appear) | Root cause is compute/serialization, not IPC timeouts: (1) frozen root `values` must use **threaded** first-card `response_walk` via `WorkerBudget` analysis borrow — do not force `initEval`+`serial_chance=true` after train; (2) equity preflight must count pair-runouts in **O(n0·n1)** (closed-form completions), never nest the runout list; evaluate runout-outer with cached ranks; (3) do **not** prefetch non-root flop/turn child `/values` (deal-by-deal saturates the single analysis worker). Prefer these over raising RPC timeouts. |
| Flop facing (Root x) EV overlay blank | Solve OK; strategy paints; Overlay=EV / Color never shows cell numbers at IP-after-check | Starting-board **non-root** `values` must reuse warm FrozenCtx + path-conditioned `response_walk` (`replayReachWeights` → `prepareResponseWithReach`), not deal-by-deal. Always-on analysis queues values ahead of equity — a hung facing values stalls both overlays. Turn/river **pins** stay deal-by-deal. |
| Post-#384 EV/equity still slow on big trees | Solve OK. Root values and equity still take a long time on wide flops. | After train, Session already has warm `FrozenCtx` ranks. Do **not** `initEval` a private ctx per values. That rebuilds the whole flop and turn rank cache. Hold `acquireFrozenCtxForAnalysis` and `actionValuesFrozenOnCtx` / `checkdownEquityAtNodeOnCtx` (O(hands·runouts) prefix and block showdown). Mid-train returns Busy, then pair enumeration or a private eval fallback. Prefer the warm context over timeout bumps. |
| Warm equity / After Call `WorkLimit` on wide flop | ~496 combos/player: Study equity + Value/Bluffs After Call return `work_limit` after a good solve | Warm path must gate on **hand×runout** work (`study_warm_max_hand_runouts`), not the obsolete pair-runout ceiling. `value_bluffs_post_call` must reuse `checkdownEquityAtNodeOnCtx` (same warm Session hold as equity), not cold pair enumeration. |
| Starting-board equity gate (fixed) | Historical desktop 501 / `node_equity_unsupported` on non-root equity | Reach-aware host equity shipped (#291→#293); do not reintroduce the 501 gate |
| Tree-edit path tokens | Soft-unapplied edits / wrong AddSize | Match compact↔display labels (Bet/Raise/all-in); Apply AddSize with pot-cap / all-in / min-raise rules; report unapplied edits (#296) |
| `parseConfig` over host | Library Apply template 501 | Street-config parse may stay **local TS** (no host op, no session mutation) (#294) |

**Pointers:** `docs/DESKTOP_UI.md`, `host/`, `engine/`, `desktop/src-tauri/src/solver_engine.rs` / `solver_admission.rs` / `solver_ipc.rs`, PRs #254/#280–#297, Windows hang episode #364–#382.

### Zig frozen CFR / rematch correctness

- **Heap-stable runout ranks:** do not store `RunoutRanks` by value in a hash map and hand out pointers — concurrent inserts rehash and UAF under MT Acc-stop (#266). Store heap-stable pointers; fill off-lock.
- **Locks on train:** freeze / floorAndFreeze must `findForRunout` + `applyLockToStrategy` after regret matching (#278). Having `LockSet` types is not enough.
- **Frozen-root action EV:** Study latency path may use `response_walk`, but reported aev must match conditional **`Q_i`** (divide CF raw by `prior * joint_scale * open`) (#279).
- **Flop-scale aev reach:** non-root `actionValuesDealByDeal` must weight by opponent betting-path reach for **`card_mode ≠ 0`** ancestors, and skip hole pairs that collide with fixed turn/river (#277).
- Persist chance workers / ranks across Session train/eval when required (#270, #276); don't respawn every chance if the pool is Session-scoped.
- Persist `FrozenCtx` carefully across Acc-stop cycles; Acc-stop that rebuilds ranks every iter stresses the map (#266).

**Do:** Pin rematches against the deal-by-deal fixtures before claiming Study parity.  
**Don't:** Treat soft Acc-stop wall-clock scoreboard wins as correctness GO.

### One production postflop engine (M6)

A flop, turn, and river are **one** betting tree with two, one, or zero cards left. On `main`, production Study uses the Zig Session frozen public-tree path for all three board lengths.

| Board | Product path |
| --- | --- |
| 3, 4, or 5 cards | Zig Session / `solver-engine` IPC |

**Do:** Keep five-card rematch pins in `zig build test`.  
**Don't:** Add a second shipping engine for five-card boards.  
**Pointers:** `docs/ARCHITECTURE.md`, `docs/auxiliary/planning/ROADMAP.md` M6, `engine/`.

### Public tree and oracle pins

- Zig Session frozen public-tree CFR is the production path for flop, turn, and river Study.

**Do:** Pin public-tree changes against rematch fixtures (`zig build test`) before scaling.  
**Don't:** Change only the frozen kernel and skip the oracle fixtures.

### Engine layout

Engine code lives under `engine/` and `host/`. Those modules do not import `desktop/`.

**Don't:** Couple engine modules to `desktop/`.

### Utility sign and player index

- River/street: **player 0 = OOP**, terminal utility is **P0 net chips** (root-centered); IP is the negation under chip zero-sum.
- **ICM on frozen CFR+:** Production train/BR uses `frozen_walk.applyTerminal`, not deal-by-deal `traversal`. That path must call `modeledTerminal` (chip → ICM cache / `applyIcmTerminal` → incentives). Wiring ICM only in `kernel/terminal.zig` / `action_ev` leaves Study solving chip EV while displaying ICM action values — Fold can be +prize EV while the average strategy still Calls. Rematch: `engine/src/solve/frozen_icm_rematch_test.zig` (true 40% equity bubble; paid bust place). Precompute pre-hand equity + distinct terminal ICM deltas in `icm.TerminalCache` — do not recompute Malmuth-Harville on every showdown visit.
- **ICM starting stacks must be positive:** Do not pad already-out seats as zeros. Seat-order bust place assignment would give `150/1500/8350/0` + `50/30/15/5` a busted 150 the `5` instead of `15`. Enter the remaining field and its prizes only (`validateStartingStacks` / `IcmConfig.validate`). Post-hand zeros (bust this hand) still take the finishing prize.
- **ICM Continue vs chip-trained saves:** Open restores regrets/strategy sums. Pre-fix ICM checkpoints trained in chips; Continuing after the modeled-ICM fix mixes objectives. PSOL `flag_icm_modeled_train` marks post-fix ICM trainer tables; Open strips Continue when ICM is on and the flag is absent. Cash saves need no flag.

**Do:** Treat reported solver EV as OOP/`u0` unless a dual-payoff API says otherwise.  
**Pointers:** `docs/RIVER.md`, `docs/MATHEMATICS.md`, Zig Session / CFR modules under `engine/`.

### Frozen pass, threads, CFR+ floor

- Config `threads` is the frozen-pass worker count. The per-deal walk stays serial.
- Parallelism splits the **first future public card** only (turn→rivers, flop→turns).
- Shipped trainer is CFR+ (`trainFrozenCfrPlus`). PSOL v4 stores that algorithm byte and rejects any other. Settings shows a read-only CFR+ field and sets the draft to `cfr_plus` when the dialog opens. The host trains CFR+ only.
- CFR+: sum counterfactual regret across the frozen pass, then **floor only the updating player**. Leave the opponent table alone.

**Pointers:** `docs/STREETS.md` (frozen threads), Zig frozen CFR under `engine/`, historical commits `9e0d87d`, `6a597df`, `e2ad8df`.

### Session / publication lifecycle

- Build completed status **before** marking a solution queryable (a throw must not leave a half-published browseable solve).
- Stop before any completed iteration publishes **nothing**.
- Stop-and-keep / continue keep solution identity; join analysis workers on shutdown before destroying the session.

**Pointers:** ROADMAP M0/M4; Zig host job lifecycle; historical commits `8ab3503`, `27236ac`, `40e81d6`.

### Open and save

Keep status polling across Open and Save. Let `engineClient.open` and `save` wait until `running` clears. Treat `stopPolling` aborts as shutdown cancel. Do not surface raw AbortError text in the status bar. A failed Open must leave the prior `solution_id` intact.

| Trap | Symptom | Do / Don't |
| --- | --- | --- |
| Generic catalogue "Save failed" | Host rejected save (size/path/busy) but modal shows only "Save failed" | Wrap IPC save/open into `EngineError`; surface `Error.message` in `saveSolution` / `openSolution` — never keep only `instanceof EngineError` |
| 512 MiB PSOL gate | Flop training Save fails after a healthy solve (~GiB live tables) | `max_psol_bytes` is **4 GiB**; oversize → `PsolTooLarge` / `psol_too_large`, not bare `InvalidPsol` |
| Windows `\\?\` solutions root | Catalogue path from `solutions_root` canonicalize breaks Zig `openDir` | Strip verbatim prefixes before handing paths to the engine |
| Full checkpoint always | Flop `.psol` ~3× larger than needed for Study | Catalogue mode **Study** sends `study_only: true` and drops trainer tables. Mode **Continue** keeps them. Never drop trainer tables on Save without that choice |

**Pointers:** `desktop/src/state/studyStore.ts` (`openSolution` / `saveSolution`), `formats/src/psol_v4.zig`, `desktop/src-tauri/src/solutions.rs`, `desktop/src/domain/requestScope.ts`.

### Study analysis scheduling (EV / equity / runouts)

The host has **one persistent analysis worker** and a bounded queue (depth 8) for `node`, `values`, `equity`, `categories`, `line_card_report`, and `value_bluffs_post_call` (#476). Each metric has its own generation. A newer request supersedes only that metric. A `values`, `categories`, or report call does not cancel an in-flight `node`. The queue prefers `node`, then values and equity, then categories, then reports. Identical queued work for the same solution, policy revision, node, and metric is coalesced. A running walk finishes unless its own metric generation is stale. Teardown and parent stdin EOF call `supersedeAllAnalysis`.

After async Tauri IPC (#380), Study can overlap admits. The desktop client still admits `node` immediately and serializes the other analysis admits. An aborted analysis job that has not reached transport send is dropped before `solverEngineRequest`. Cache keys that ignore host `policy_revision` can keep a stale uniform strategy after final publish.

**Do:**

- Look up a cached metric before enqueueing another one, so a status read does not replace sibling work.
- Keep the client serialization: `node` admits immediately; other analysis admits wait. `pollAnalysis` must await the full ready or failed lifecycle.
- Retry transient `superseded` / `nothing_published` while the analysis token is current. `superseded` means a newer request for that same metric, or a coalesced duplicate.
- Cache pages by solution / node / `policy_revision` (profile epoch; also `analysis_revision` alias); restore on navigate instead of recomputing. Soft re-inspect when status `policy_revision` advances past the painted node.
- Settled permanent failures (e.g. work-limit) must not thrash auto-resubmit; transient/settled errors must not stick forever when the node/revision changed.
- Return analysis budget only for the generation that still owns the slot.

**Don't:** Treat a late `values` call as a cancel of `node`. Don't fire equity and values in parallel from the client and expect both to run at once. Don't clear a failed payload to `null` in a way that creates an infinite auto-retry loop. Don't mask `SolverIpcError` as a generic `"Analysis request failed"` — keep host `error_code` visible for recovery.

**Pointers:** PRs #181, #182, #184, #188, #190, #476; `docs/EXPLORER.md`; `desktop/src/engine/transport.ts` analysis IPC serial; `studySessionController.pollAnalysis`.

### Local EV vs Global / root-centered

Zig `values` primary columns are **local decision EV** (`utility_basis: "local"`, Fold≈0). Dual `root_centered.{action_ev,value,node_ev,cell_ev}` keeps Settings Global refetch-free. `local_offset` (= `-U_i(fold-now)`) stays on the payload for diagnostics and legacy root-only clients; Study must not re-derive local via a fragile client shift when Zig already sent local.

**169-cell EV:** Prefer Zig `values.cell_ev` / `root_centered.cell_ev` in `groupEv` — per-cell client joins over ~1k hands are a matrix paint hotspot (~170–370 ms). Aggregates use the same posterior-weighted math as desktop `groupEv` (inspect `marginal` × values).

- Decision and chance nodes must store `state.contrib` so `local_offset` includes chips already invested on prior streets — half the starting pot alone is wrong after bet/call (#184).
- **Fold baseline (host + legacy TS):** index Fold from `values.actions` (same order as `action_ev`). Indexing Fold from `node.actions` or using `row[foldIdx] ?? 0` turns a miss into baseline 0 and makes Local conversion a **silent no-op** (#182).
- Prefer the Settings store for `evDisplayBasis` over a stale study-store copy.
- Fixtures that only face a bet with actor `contrib = 0` can mask a zero-contrib bug (offset looks like “half pot” and tests still pass).

**Pointers:** PRs #182, #184; `host/src/format_study_bodies.zig`; `desktop/src/domain/browse.ts`.

### Node lock vs line lock

Default lock scope is **`node`** (Pio `lock_node`): keep turn/river cards from `node_id` so locking one river does **not** silently lock every runout on that betting line (#201). Explicit `scope: "line"` stores `pN.t-1.r-1` (Pio `lock_line`). Engine lookup: exact runout first, then line fallback. PSOL: `lock N at T R …` vs `lock N line …`; legacy lines without `at`/`line` open as line locks.

At a flop root, `t-1.r-1` is both the node id and the line key — **do not infer scope from cards alone**; keep an explicit `LockScope` / `scope` field. A node lock must not overwrite a line lock for the same infoset.

**Per-combo freeze (Pio):** Locking must store each combo’s own action mix (`combo_actions` / `combo_probs`), not average rows into one shared mix. Publish must re-apply the effective lock (warm-start pre-lock mass and zero-reach uniform fallback otherwise leak). BR / Accuracy must use the locked mix for locked combos (constrained Nash gap). Unlocking a combo on one river must target that board’s `node_id` so a line lock is overridden locally — do not erase the shared line record. Regression: `engine/src/solve/lock_per_combo_correctness_test.zig`.

**Board-local mask ops:** `LockKey` includes `scope` so flop-root node (`at -1 -1`) ≠ line. Selected put merges into the effective mask (A then B keeps A). Selected put on one river materializes the line onto that board first so other line-covered combos stay locked. Unlock-selected converts full-node shared rows with `n_hands`. Unlock-node on a board inserts an unlock-all sentinel when only a line exists — never deletes the line via UI fallback. Regressions: `lock_scope_mask_test.zig`.

**Don't:** Strip turn/river from lock keys “for infoset convenience.”

### Study equity path vs Equity Calculator

- Host `equity` must use **reach-weighted** `replayReachWeights` on the node board (#293). When Session ranks are warm, prefer `checkdownEquityAtNodeOnCtx` (FrozenCtx RunoutRanks). Otherwise use `checkdownEquityAtNode` pair enumeration. Returning starting-board check-down at every node is a regression.
- **Equity Calculator** is a separate IPC job surface (`start_equity_job` / `get_equity_job` / `cancel_equity_job`) — multiway Auto/Exact/Monte Carlo — not Study node equity (#297).
- Work limits: never silently sample when over the pair-runout ceiling. Study packaging ceilings and calculator defaults differ; keep host constants aligned with what Tauri/Study expect.
- Warm the **current** decision (queue + identity-keyed cache). Do **not** full-tree frontload EV/equity into the save (#184, #190, #191).

User-facing Study copy says **Equity** (not “Check-down equity”); the quantity is still check-down pot fraction, not chip EV (#189). The dock tab label is **Equity**.

Study chrome is dark-only. Do not restore a light or system theme toggle, and do not list a light theme as remaining work. A stored light or system preference is dropped on read. View stores one layout in localStorage (`study-layout-v3`): lower dock, dual range, and sizes. The Study page is node navigation above the matrix and a permanent right rail (Actions and Hands). Solve, Continue, Pause, and Stop are in the status bar. Visible metrics are Iter, EV, and Acc. Time, ETA, Rate, Job, and Mem are under More. The help overlay lists `s` Solve, `x` Stop, `c` Continue, `1` Strategy, `2` Range, `3` EV, `[` Back, `]` Forward, arrow keys in the matrix, `Esc` Clear selection, and `?` Toggle help. Do not shrink that list. Home and End move to the ends of the current matrix row and are not on the overlay. The matrix is one tab stop. The Study assistant opens on the right the first time. A dragged position is kept. Hands frequency view shows Freq · EV once that node's values have settled. There is no board shortcut. Value / Bluffs size toggles keep a combo at the selected size's frequency. After call uses, for each combo, the Call child of that combo's highest-frequency enabled size (#463, #489, #490).

Hands / Eq overlay: wire acting-seat equity (not an empty `Map`); look up via normalized `comboKey` (suit-order variants); gate ready/pending with solution+node id so navigate does not show another node’s Eq (#170). Node inspect must fill strategy-conditioned `reach` / `marginal` or the matrix treats every cell as undefined (#292).

### Frozen parallel + cold action EV

- Train/BR and cold average-value walks may steal **first future public card** tasks across workers; nested chance stays serial on the claiming worker (#177, #194).
- Wall-clock “parallel must beat serial” asserts are flaky on cold or shared CI VMs. Pin numerical parity. Soften or skip timing gates (#201).

### Solve progress / Accuracy stop

- Progress: iteration counter every train step; EV / gap / Accuracy refresh about every 10 iters (or denser if Samples is raised) (#180). `time_limit: 0` stops after the first completed iteration.
- Early-stop uses **Pio Accuracy** (`NashConv / 2`). Compare the threshold to **Accuracy chips**, not raw NashConv (off-by-2 early/late stop). Host `solve` and `gate-bench --accuracy` use a pot fraction (`0.005` = 0.5% of pot). `gate-bench` can take `chips` instead. The Build Accuracy field is percent of pot (`0.5` in the field = engine fraction `0.005`). Do not send the percent number as the engine fraction. Pio UPI’s chips-default unit is not our product default (#179). Keep `nash_gap` as NashConv for reporting.
- **Acc-stop honesty (ZR-153):** `CompiledGame.pot` is **tenths**. Threshold chips = `accuracy_pot_fraction * tenthsToChips(pot)` — never multiply the fraction by raw tenths (10× threshold → false early “Accuracy reached”). After `train(1)`, publish cadence may leave a **stale** average; Study `trainGated` and gate-bench Acc checkpoints must `ensurePublishedExact()` so the evaluated average matches the reported iteration.

---

## 3. Codebase layout and conventions

### Config formats (easy to mix up)

| Kind | Format | Example |
| --- | --- | --- |
| Street / PSOL canonical | `street-config 1` text, LF, trailing newline (CRLF accepted on parse) | `configs/street_default.txt` |
| `configs/river_default.json` | Sample only. The parser reads `street-config 1`. | — |
| Five-card spots | `street-config 1` | `configs/street_default.txt` |

Street text: omit empty size lists; chip sizes as `20c`; nonnegative = pot fraction.  
`street-config-check <file>` parses a file and prints board length, pot, and stack. Iterations, accuracy, and the train thread cap stay off the document and go out through host `solve`.

`holdem-study-cli` commands are `plan`, `solve`, and `from-hh`. They read `holdem-study-job/1` JSON. Build **Export job** / **Import job** use that same JSON. `from-hh` accepts a five-card `hand-history 1` file. Build Import rejects `first-to-act` other than 0. The CLI accepts the field. `solve` spawns an isolated `solver-engine`.

**Don't:** Invent JSON street configs, revive `river-config 1`, or put iteration caps inside `street-config 1`. Don't invent a second job schema.

### Study / street-config bet arrays

- A missing size field and an empty list are the same: no sizes. There is no `{0.5, 1}` default. Empty bets are check-only.
- Raise lists do not copy bet sizes. An empty raise list is no pot-fraction raise. Multiples, `e`, and `a` can still apply. When multiples are set and both raise lists are empty, the engine uses only the multiples.
- A zero-length per-street list still falls back to the shared list. A one-element explicit-empty sentinel (`-`, stored as `-4e9`) does not. `e` / `2e` / `3e` / `a` / `Nx` stay sentinels until the decision node. Study Build blank bet is check-only. A blank raise box is no pot-fraction raises. On import, empty street lists are filled from the shared list so the text rebuilds the same tree.
- `max_raises` counts facing raises only (opening street bets do not consume the cap). A listed size above the remaining stack is all-in. Token `a` is an explicit all-in. There is no `geometric` config/CLI/job flag — list `e` / `a` per street.
- **Build donk UI:** Turn/River donk size fields only — there is no Flop donk control (#195). AI context packs CI-reject stale “Flop donk” claims.

**Don't:** Invent a `{0.5, 1}` bet default or copy bet sizes into an empty raise list. See [STREETS.md](../../STREETS.md).

### Betting-tree files vs spot drafts

Build **Save tree / Open tree** uses client JSON `holdem-study-betting-tree` v1 (`desktop/src/domain/bettingTreeFile.ts`): sizes, caps, `tree_edits` only. It must **not** rewrite board, ranges, or stop criteria (#203).

### Create Build spot from Study

Eligible only at **street-start** turn/river OOP decisions (#193). Copy **raw** strategy-conditioned reaches (not posterior marginals), node pot, and effective remaining stack; reuse source sizing via host `get_config`; clear path-scoped tree edits / incentives / ICM. When IP aggressed on the prior street, **bake donk sizes** into OOP’s starting-street bets (new trees have no prior aggressor). Verify root legal actions with `tree_preview`; open Build for review — do **not** auto-solve. Midstreet extraction (facing bet / street contrib) stays out of scope until `StreetSpec` carries initial betting state. No Study control calls `createBuildSpotFromHere`. The context strip shows Compare runouts, Save, and Open.

### Study UI paint order

Matrix, Hands, Node Locking, and the Actions mix bar paint **passive → aggressive** left-to-right through one shared path: `buildStrategyPaintSegments` + `StrategyPaintBars` (order from `orderActionIndicesByAggression`). Do **not** rebuild flex segment markup or reverse paint order in a feature component — that is how Hands and the matrix drifted apart. Frequency sliders and Action filter blocks stay in **engine action order** (index-bound) (#185). Hands metric lists may use `orderActionIndicesAggressiveFirst` (text only).

### Study UI copy (no permanent teaching / no internal jargon)

- Do **not** ship permanently visible how-to lectures (“click to…”, “expand branches…”, empty-state tutorials, tip strips). Assume the user knows the product; keep control labels, field names, errors, status, units that encode meaning (`%`), and help behind explicit Help/Settings.
- Do **not** put engine/API/debug wording in chrome or tooltips: snake_case field names (`estimated_peak_bytes`), “not RSS” disclaimers, `Pio lock_line`, `street-config`, CLI binary names, `dry-run plan`, etc. Visible memory/plan strips show Plan peak, Budget, decision count, deal count, pot, and stack.

### AI context packs / Study assistant

- Packs under `docs/ai-context/{help,setup-assistant,unified}.md` are **generated**. Edit `docs/ai-context/source/`, then `cd desktop && npm run sync:ai-context`. CI `npm run check:ai-context` fails on drift or forbidden stale UI phrases (#196).
- Assistant entry is menu-bar **Assistant** (not Help → Study assistant). No Build-page Setup assistant. Workspaces include **Equity**.
- Bounded Study evidence tools (`query_node_strategy`, `list_bluff_candidates`, `query_selected_hand_analysis`) read the **current** Study decision only; they may peek ≤2 hops for a path hint and wait on the analysis scheduler, but must **not** start solves, open filesystem/HTTP beyond the engine client, or **navigate the Study tree**. Prefer honest absences over invented mixes (#197).
- Unified chat: help/how-to stays on `answer_user` + evidence tools; poker terms (3BP, 100NL) alone never force setup. Assemble `unified.md` once (no re-injecting help+setup wholes). Serialize evidence by trimming rows **before** JSON so tool results stay valid.
- `contextSnapshot` v2 carries published-solution identity, node path/seat/board, strategy, selected-hand analysis, and readiness — including equity + NashConv/Accuracy gaps. Published/node boards must **not** fall back to the Build draft board.
- Build Preview and Solve must share one `buildJob` serializer with host `tree_preview` (#192).

**Pointers:** `docs/ai-context/README.md`, `docs/STUDY_SETUP_ASSISTANT.md`.

### Tests

`zig build test`, `scripts/zig/study-contract-smoke.py`, `cd desktop && npm test`, and `npx tsc -b`. See [TESTING.md](TESTING.md).

### Platform gaps

- **Zig CI:** after engine/host changes run `zig build` + `zig build test` (`.github/workflows/zig.yml`). On x86_64 the default CPU is `x86_64_v2` (ZR-175). Windows CI still passes `-Dcpu=x86_64_v2`. `-Dcpu=native` can emit AVX-512 (#288/#289).
- **Desktop `tsc -b`:** Study store nullability fails `desktop` / installer CI when vitest is green (#190/#191). After lifecycle/IPC client changes, run `cd desktop && npx tsc -b`.
- **CI path gate:** `dorny/paths-filter` needs `pull-requests: read` under restricted `GITHUB_TOKEN` scopes; fail the aggregate `ci` job if the path gate itself fails (#200).
- **NSIS / installer hooks:** wait for **`windows-installer`** green before merge on spawn/NSIS changes (#158/#159/#161). The stable installer ships `solver-engine.exe`. `windows-installer-e2e` runs Stage A, Stage B, DelayedReply, BlockedWrite, NormalClosePending, and StaleCallAfterReconnect (#467).
- **NSIS silent install `/D=`:** Tauri’s template starts `InstallDir` as relative `placeholder\PRODUCTNAME` and only rewrites to `%LOCALAPPDATA%\PRODUCTNAME` when `$INSTDIR` still equals that placeholder string. Running `/S` from a repo cwd can resolve the relative path first so files land under `<cwd>\placeholder\…` while E2E searches LocalAppData (`lastCompletedStep=silent-install`, #404). **Do** pass absolute `/D=%LOCALAPPDATA%\Holdem Study` as the last unquoted arg. **Don’t** rely on `/S` alone or bump Study timeouts to mask a missing install layout.
- **NSIS UI exe ≠ productName:** install folder / DisplayName is `Holdem Study`, but Tauri `MAINBINARYNAME` follows the Cargo package (`poker-solver-study.exe`). After `/D=` succeeds, E2E that only looks for `Holdem Study.exe` fails while `solver-engine.exe` is present (#410 tip). **Do** resolve UI via registry `MainBinaryName` / both known names (same as `diagnostics.rs`). **Don’t** assume the exe basename equals `productName`.
- **Tauri sidecar spawn (Zig):** `externalBin` → `binaries/solver-engine`. The installed file is `<exe_dir>/solver-engine.exe`. Spawn the absolute path beside the app. Packaged UI must **statically import** `@tauri-apps/api/core`. Own the child via IPC ready and launch id.
- **NSIS upgrade + sidecar lock:** PREINSTALL must kill the UI via `nsis_tauri_utils::KillProcessCurrentUser` (do **not** re-insert Tauri 2.5 `CheckIfAppIsRunning`), then `taskkill` / delete `solver-engine.exe`. Never `taskkill` `explorer.exe` (Windows shell).
- **Packaged security:** production CSP (#242); assistant secrets in OS **keyring** (#243).
- **Engine path:** Study uses `solver-engine` typed IPC. Do not add a second engine binary.

### Licensing

Do not change `LICENSE`, SPDX, or license metadata. `UNLICENSED` ≠ Unlicense. See `.cursor/rules/licensing.mdc`.

### Branch / PR hygiene (cloud)

- Branches: `cursor/<descriptive-name>-<run-suffix>`, lowercase (suffix comes from the cloud-run instructions).
- Prefer the **product tip** as `base_branch` (`main`).
- Update `docs/auxiliary/planning/FEATURE_PARITY.md` **only** in the commit that demonstrates the row change.
- When UI chrome moves, update `docs/ai-context/source/` + `sync:ai-context` and player docs in the **same** change when packs claim those labels.

---

## 4. Poker / solver correctness traps

### NashConv vs Pio Accuracy

Here the printed Nash gap is **NashConv** = sum of both players’ unilateral BR gains (`(u0(BR0)-u0) + (u1(BR1)-u1)`). Under zero-sum chips that equals `u0(BR0) + u1(BR1)`. Pio **Accuracy** is the **average** of those gains (`NashConv / 2`).

**Do:** Accuracy stops use **Accuracy / pot** by default (optional `chips` unit). A study bar of ≤ 0.001 means Pio Accuracy/pot, not NashConv/pot.  
**Pointers:** `docs/auxiliary/planning/ROADMAP.md` §6, `docs/MATHEMATICS.md`, `docs/auxiliary/reference/HUNL.md`.

### Own-reach averaging and CF regret

- Average strategy accumulates with the **acting player’s** reach (× iteration weight for CFR+).
- Counterfactual regret uses **opponent × chance** reach.
- A hand can have a slot and receive CF values with **zero own strategic reach**.
- Structural support (off-board / no compatible opponent) ≠ tiny floating-point residual reach.

### Tiny compatible mass / blockers

When blocker subtraction cancels the live compatible mass, **sum compatible opponent mass directly** — do not invent a uniform opponent. If compatible mass `D_i(h) = 0`, action EV is **undefined** (null), not zero.

**Pointers:** commit `a803d22`, `docs/MATHEMATICS.md` (conditional action values), ROADMAP M1 gate.

### Chance

Next public cards are **pair-conditional** (remaining deck given both holes + board). At zero joint reach, chance card weights are null. Chance probabilities stay independent of thread count. Action EV is not defined on chance nodes. The host rejects those requests.

### Conditional action EV

Force the action **once**, then follow the **stored average** (not a best response). Root-centered chips; IP displayed with sign flip. Profile **epoch** must invalidate the value cache on training / reset / average edits — **not** when a reader merely rebuilds the average.

On historically flop/turn-only pages, river `/values` returned 400 until river EV work landed — check current branch before assuming river values exist.

**Don't:** Mutate regrets/strategy during a values query.  
**Pointers:** `docs/MATHEMATICS.md`, commits `1bb5b6d`, `a123c8e`, `27236ac`.

### Equity ≠ chip EV

Check-down equity is a **fraction of the pot** under check-down. Strategic EV is **root-centered chips**. Keep units and labels separate (`docs/EQUITY.md`, `checkdownEquityAtNode` in `engine/src/analysis/equity.zig`).

**Categories:** five-card boards → exclusive made-hand mass; flop/turn → multi-label draw/backdoor tags (`model: "draws"`, `exclusive: false`). Host `categories` JSON lists names parallel to seat fractions. Do not reintroduce the Zig cutover `available=false` short-board banner.

### Memory budget

`StreetSpec.memory_mib` (default 1024, zero rejected) bounds **engine-owned heap** charged before allocate. Not process RSS. `estimated_peak_bytes` is a plan; `peak_allocated_bytes` is measured. Stacks, RSS, exports, and some caches sit outside the budget.

**Pointers:** `docs/STREETS.md`, host `plan_memory` / status `peak_allocated_bytes`, commits `56d6f38`, `3e9b9ef`.

### Hard limits agents rediscover the hard way

| Limit | Where | Agent mistake |
| --- | --- | --- |
| ≤ 8 legal actions at a decision | `engine/src/game/compile.zig` node `child[8]`; `frozen_walk.zig` `max_actions` | Large size lists without merging |
| No public-terminal count cap | `memory_mib` bounds engine heap | Do not add a 200k terminal cap or raise one that is not there |
| Equity work limit ~1.1e6 pair-runouts | library / Equity Calculator default | Full-range turn rejected; don't silently sample |
| Study equity ceiling 51,369,120 pair-runouts | host constant `study_explorer_max_pair_runouts` (`engine/src/analysis/equity.zig`). `solver-engine` has no `--max-pair-runouts` flag | Dense flop check-down can still return `WorkLimit`. Warm path uses `study_warm_max_hand_runouts` (hand×runout), not this pair-runout ceiling |
| Public tree depth / history caps | street index | Pathological trees |

### Labels and node ids

- Infosets: `OOP AhAd | <place> | <path>` (five-card street labels may omit place to match river — follow the branch you are on).
- Actions: `Check`, `Call`, `Bet N`, `Raise to N`, all-in variants via chip labels.
- Node ids: `p0.t-1.r-1` style. Leading zeros are accepted. Overflow, junk, or the wrong solution returns a host error reply.
- Solution/job tokens: `sN` / `jN`, whole-token parse.

### Betting semantics (street)

Sizes are pot fractions unless negative / `Nc` chip form, or a Pio sentinel (`e`, `Ne`, `a`, `Nx`, `-`). Street-specific lists replace shared lists on that street. Empty raise list with non-empty raise-multiples does not fall back to bet sizes. Geometric = equal pot fractions over streets left at that node (river = all-in fraction). `2e` is two equal bets from the current pot and stack, not twice the root fraction — TS encoding must match the engine size rules; do not revive helpers that multiply the geometric fraction or a global geometric flag. Donk sizes only after IP aggression previous street; explicit-empty donk checks. `allow-three-bet 0` removes the re-raise. Build has no No 3-bet control. **Max raises** writes `max-raises`. There is no `--no-three-bet` flag. All-in threshold (Pio: fraction of **starting stack**, not pot%) snaps a size that would commit more than that fraction to all-in; default `0.5` (more than half the stack). A listed size above remaining stack is always re-interpreted as all-in (DS-26). List `a` explicitly for an all-in size. Legacy Study 0.1.6 `allow-all-in` on the wire is **honored** on parse (when `0`, oversized sizes drop — check-only river) so PSOL reopen tree+strategy match; never silent-ignore (that diverges trees / breaks Continue). `formatStreetConfig` does not emit it. Layout mismatch on open → `IncompatibleSave` / `incompatible_save`, not bare `InvalidPsol`.

**Pointers:** `docs/STREETS.md`, Zig `street_config` under `engine/`.

### Five-card / river join specifics

- `betting_streets = 6 - board_size`; `street_kind = street + (size - 3)` maps onto flop/turn/river size lists.
- Five-card rank cache: one key `reserve_key(-1, -1)`; no post-street chance.
- Five-card rematch pins need compatible infoset labels (place segment policy).
- Five-card fixtures often set `max-raises` to 2. The street-config default is 1. Convert fixtures when pinning.

---

## 5. Roadmap and “done” claims

Release A emphasis: M0→M5 plus **core M6**. Most `FEATURE_PARITY.md` rows are `partial` / `missing`; none are Pio-`verified`.

| Claim | Reality check |
| --- | --- |
| Conditional action EV “done” | M1 gate: profile epoch, tiny compatible mass, value-worker shutdown |
| M2 study screen “done” | Categories/draws/composition/undo still thin even if one slice lands |
| M5 saves “done” | PSOL exists; compact/lazy/multi-file library does not |
| M6 “done” | Zig Session five-card pins + study corpus; Pio timing/quality unproven |
| M8 rake/ICM | Chip → ICM → incentives on **every** train/eval terminal: kernel + **frozen** `modeledTerminal` + `TerminalCache` (`frozen_walk.zig`). Skipping ICM in frozen CFR+ trains chip Call when prize EV prefers Fold (`frozen_icm_rematch_test.zig`). Starting stacks must be positive (remaining field); post-hand zeros take paid last place; pre-fix ICM PSOL disables Continue without `flag_icm_modeled_train`. |
| “As fast as Pio” | Forbidden without matched protocol (`docs/auxiliary/planning/ROADMAP.md` §6); Acc walls ≠ cutover gates |

**Do:** Update ledger rows only with the demonstrating commit.  
**Don't:** Mark milestones complete from a single happy-path smoke (IPC contract or otherwise).

Cross-cutting invariants (ROADMAP §5): card removal, pair-conditional chance, zero-own-reach counterfactuals, own-reach averaging, pass-level updates, utility signs, immutable published analysis. Faster code that breaks these fails the project contract.

---

## 6. What worked (keep doing)

- Oracle / rematch pins on tiny fixtures before scaling (`zig build test`).
- Flush solver phase lines so interrupted study runs still show construction/cache/last eval.
- Explicit units in UI/API (`chips` / `root_centered` vs `fraction of the pot` / Equity).
- Parent-integrated parallel tracks with disjoint paths and immediate PR open after push.
- `zig build test` + `scripts/zig/study-contract-smoke.py` + desktop vitest/`tsc -b` locally before push; watch for unexpected SKIP / soft-gated IPC stubs.
- After Study client/analysis changes: desktop vitest **and** `npx tsc -b`; after assistant/UI label moves: `npm run check:ai-context`.
- Pin numerical rematch parity for EV/BR/Acc-stop; treat wall-clock scoreboard asserts as soft.
- Restack parallel Zig IPC slices onto tip carefully; keep `dispatch.zig` / `client.ts` append-friendly.
- Capture packaged Windows hangs with LocalDumps + diagnostics zips before guessing; fix IPC headroom / job+launch scope / async Rust ownership rather than timeout bandaids (#372–#382).

---

## 7. Keeping this doc fresh

- Durable scheduled refresh: Cursor Automation [Update docs](https://cursor.com/automations/138d322b-ddfd-11f1-ba91-f63b1661ac50) plus the paste-ready prompt in [`AGENT_LESSONS_REFRESH.md`](AGENT_LESSONS_REFRESH.md). Prefer the **product tip** base (`main`).
- When a PR fixes an agent-rediscovered trap, add a short **Do/Don't** here in the same PR when practical.
- Update the short digest in `.cursor/rules/parallel-agents.mdc` and root `AGENTS.md` whenever a new trap belongs in every agent’s always-on context.

---

## 8. Quick pointers

| Topic | Start here |
| --- | --- |
| Docs index | `docs/README.md` |
| Module map | `docs/ARCHITECTURE.md` |
| Street tree / budget / frozen | `docs/STREETS.md` |
| River chips / oracle | `docs/RIVER.md` |
| Math / EV / NashConv | `docs/MATHEMATICS.md` |
| Study UI / Zig IPC | `docs/DESKTOP_UI.md` |
| River-beta live browser | `desktop/src/river-beta/README.md`, `services/river-beta/README.md` |
| Equity | `docs/EQUITY.md` |
| Assistant / AI packs | `docs/STUDY_SETUP_ASSISTANT.md`, `docs/ai-context/README.md` |
| Zig release / cutover gates | `docs/auxiliary/engineering/ZIG_RELEASE_GATES.md` |
| Milestones / gates | `docs/auxiliary/planning/ROADMAP.md`, `docs/auxiliary/planning/FEATURE_PARITY.md` |
| Testing / benches | `docs/auxiliary/engineering/TESTING.md`, `benchmarks/study/README.md` |
| Lessons refresh automation | `docs/auxiliary/engineering/AGENT_LESSONS_REFRESH.md` |
