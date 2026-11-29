const std = @import("std");
const card = @import("../poker/card.zig");
const range_mod = @import("../poker/range.zig");
const hand_eval = @import("../poker/hand_eval.zig");
const compile = @import("../game/compile.zig");
const training_state = @import("../solve/training_state.zig");
const frozen_walk = @import("../solve/frozen_walk.zig");

pub const EquityError = error{ InvalidEquity, OutOfMemory, WorkLimit, InvalidWeight };

/// Full-range turn pair-runout count. Study node-equity ceiling.
pub const full_range_turn_pair_runouts: u64 = 51_369_120;
/// Library and Equity Calculator default pair-runout ceiling.
pub const default_max_pair_runouts: u64 = 1_100_000;
/// Study node-equity pair-runout ceiling. Same count as a full-range turn.
pub const study_explorer_max_pair_runouts: u64 = full_range_turn_pair_runouts;
/// Warm FrozenCtx checkdown walks board-dead runouts only: flop C(49,2)=1176.
pub const warm_flop_enumerated_runouts: u64 = 49 * 48 / 2;
/// Full dual-range flop warm units: (1326+1326)×C(49,2).
pub const full_range_flop_warm_hand_runouts: u64 = 2 * 1326 * warm_flop_enumerated_runouts;
/// Study warm-path ceiling — admits full-range flop; not the pair-runout gate.
pub const study_warm_max_hand_runouts: u64 = full_range_flop_warm_hand_runouts;
pub const equity_distribution_buckets: usize = 10;

pub const EquityDistributionBucket = struct {
    lo: f64 = 0,
    hi: f64 = 0,
    weight: f64 = 0,
};

pub const ComboEquity = struct {
    index: i32 = 0,
    combo: []const u8 = "",
    input_weight: f64 = 0,
    defined: bool = false,
    compatible_mass: f64 = 0,
    win: f64 = 0,
    tie: f64 = 0,
    loss: f64 = 0,
    equity: f64 = 0,
};

pub const PlayerEquity = struct {
    defined: bool = false,
    win: f64 = 0,
    tie: f64 = 0,
    loss: f64 = 0,
    equity: f64 = 0,
    combos: []ComboEquity = &.{},
};

pub const ShowdownEquity = struct {
    allocator: std.mem.Allocator,
    joint_defined: bool = false,
    pair_runouts: u64 = 0,
    player0: PlayerEquity = .{},
    player1: PlayerEquity = .{},

    pub fn deinit(self: *ShowdownEquity) void {
        freePlayer(self.allocator, &self.player0);
        freePlayer(self.allocator, &self.player1);
        self.* = .{ .allocator = self.allocator };
    }
};

fn freePlayer(allocator: std.mem.Allocator, player: *PlayerEquity) void {
    for (player.combos) |row| {
        if (row.combo.len != 0) allocator.free(row.combo);
    }
    if (player.combos.len != 0) allocator.free(player.combos);
    player.* = .{};
}

fn boardBlocked(board: []const card.Card, c0: card.Card, c1: card.Card) bool {
    for (board) |b| {
        if (b == c0 or b == c1) return true;
    }
    return false;
}

fn cardsOverlap(a0: card.Card, a1: card.Card, b0: card.Card, b1: card.Card) bool {
    return a0 == b0 or a0 == b1 or a1 == b0 or a1 == b1;
}

fn compareHoles(
    board: []const card.Card,
    h0: [2]card.Card,
    h1: [2]card.Card,
) EquityError!i32 {
    return hand_eval.compareShowdown(h0[0], h0[1], h1[0], h1[1], board) catch return error.InvalidEquity;
}

/// Completions for one compatible hole-pair (4 distinct holes off the board).
/// Flop: C(45,2)=990 unordered turn+river; turn: 44 rivers; river: 1.
fn completionsPerCompatiblePair(board_len: usize) u64 {
    if (board_len == 5) return 1;
    if (board_len != 3 and board_len != 4) return 0;
    const remaining: u64 = 52 - @as(u64, @intCast(board_len)) - 4;
    if (board_len == 4) return remaining;
    return remaining * (remaining - 1) / 2;
}

/// Count legal pair-runouts in O(n0·n1) — never nest the runout list in the
/// preflight (wide flop O(n²·C(45,2)) counting alone starved Study for minutes).
fn countCompatiblePairRunouts(
    board: []const card.Card,
    combos0: []const i32,
    combos1: []const i32,
) u64 {
    const per = completionsPerCompatiblePair(board.len);
    if (per == 0) return 0;
    var legal: u64 = 0;
    for (combos0) |c0| {
        const p0 = range_mod.Range.comboCards(c0) catch continue;
        if (boardBlocked(board, p0[0], p0[1])) continue;
        for (combos1) |c1| {
            const p1 = range_mod.Range.comboCards(c1) catch continue;
            if (boardBlocked(board, p1[0], p1[1])) continue;
            if (cardsOverlap(p0[0], p0[1], p1[0], p1[1])) continue;
            legal += per;
        }
    }
    return legal;
}

/// Boards the warm FrozenCtx checkdown enumerates (board cards dead; holes live).
pub fn warmEnumeratedRunouts(board_len: usize) u64 {
    if (board_len == 5) return 1;
    if (board_len == 4) return 52 - 4;
    if (board_len == 3) return warm_flop_enumerated_runouts;
    return 0;
}

/// Warm-path work units: (n0+n1)×enumerated runouts (prefix/block, not pair walks).
pub fn countWarmHandRunouts(n0: usize, n1: usize, board_len: usize) u64 {
    const runouts = warmEnumeratedRunouts(board_len);
    if (runouts == 0) return 0;
    return (@as(u64, @intCast(n0)) + @as(u64, @intCast(n1))) * runouts;
}

/// Check-down showdown equity for a fixed board (Phase 4: river first; flop/turn via enumeration).
/// Tie contributes half. Values are pot fractions in [0, 1], not chip EV.
pub fn showdownEquity(
    allocator: std.mem.Allocator,
    board: []const card.Card,
    range0: range_mod.Range,
    range1: range_mod.Range,
    max_pair_runouts: u64,
) EquityError!ShowdownEquity {
    if (board.len != 3 and board.len != 4 and board.len != 5) return error.InvalidEquity;
    card.validateBoard(board) catch return error.InvalidEquity;

    var result = ShowdownEquity{ .allocator = allocator };
    errdefer result.deinit();

    // Collect positive-weight combos.
    var combos0 = std.ArrayList(i32).init(allocator);
    defer combos0.deinit();
    var combos1 = std.ArrayList(i32).init(allocator);
    defer combos1.deinit();
    var index: i32 = 0;
    while (index < card.combo_count) : (index += 1) {
        if (range0.weights[@intCast(index)] > 0) combos0.append(index) catch return error.OutOfMemory;
        if (range1.weights[@intCast(index)] > 0) combos1.append(index) catch return error.OutOfMemory;
    }

    result.player0.combos = try allocComboRows(allocator, combos0.items, range0);
    result.player1.combos = try allocComboRows(allocator, combos1.items, range1);

    // Work preflight before allocating runout lists / showdown bins.
    const legal = countCompatiblePairRunouts(board, combos0.items, combos1.items);
    result.pair_runouts = legal;
    if (legal > max_pair_runouts) return error.WorkLimit;

    if (board.len == 5) {
        try fillRiverEquity(&result, board, range0, range1, combos0.items, combos1.items);
        return result;
    }

    // Flop/turn: enumerate remaining boards (Phase 4 supports with work limit).
    var dead: [52]bool = .{false} ** 52;
    for (board) |c| dead[@intCast(c)] = true;
    var runouts = std.ArrayList([2]card.Card).init(allocator);
    defer runouts.deinit();
    if (board.len == 4) {
        var c: i32 = 0;
        while (c < 52) : (c += 1) {
            if (dead[@intCast(c)]) continue;
            runouts.append(.{ c, -1 }) catch return error.OutOfMemory;
        }
    } else {
        // Unordered flop completions C(n,2) — match C++ showdown_equity / Study.
        var t: i32 = 0;
        while (t < 52) : (t += 1) {
            if (dead[@intCast(t)]) continue;
            var r: i32 = t + 1;
            while (r < 52) : (r += 1) {
                if (dead[@intCast(r)]) continue;
                runouts.append(.{ t, r }) catch return error.OutOfMemory;
            }
        }
    }

    try fillRunoutEquity(&result, board, range0, range1, combos0.items, combos1.items, runouts.items);
    return result;
}

fn allocComboRows(allocator: std.mem.Allocator, combos: []const i32, range: range_mod.Range) EquityError![]ComboEquity {
    var rows = allocator.alloc(ComboEquity, combos.len) catch return error.OutOfMemory;
    errdefer allocator.free(rows);
    for (combos, 0..) |combo, i| {
        var buf: [4]u8 = undefined;
        const text = range_mod.Range.comboText(combo, &buf) catch return error.InvalidEquity;
        rows[i] = .{
            .index = combo,
            .combo = allocator.dupe(u8, text) catch return error.OutOfMemory,
            .input_weight = range.weights[@intCast(combo)],
        };
    }
    return rows;
}

fn fillRiverEquity(
    result: *ShowdownEquity,
    board: []const card.Card,
    range0: range_mod.Range,
    range1: range_mod.Range,
    combos0: []const i32,
    combos1: []const i32,
) EquityError!void {
    _ = range0;
    _ = range1;
    var joint: f64 = 0;
    var win0: f64 = 0;
    var tie0: f64 = 0;
    var loss0: f64 = 0;

    for (combos0, 0..) |c0, row0| {
        const p0 = range_mod.Range.comboCards(c0) catch continue;
        if (boardBlocked(board, p0[0], p0[1])) continue;
        const w0 = result.player0.combos[row0].input_weight;
        for (combos1, 0..) |c1, row1| {
            const p1 = range_mod.Range.comboCards(c1) catch continue;
            if (boardBlocked(board, p1[0], p1[1])) continue;
            if (cardsOverlap(p0[0], p0[1], p1[0], p1[1])) continue;
            const w1 = result.player1.combos[row1].input_weight;
            const mass = w0 * w1;
            if (mass == 0) continue;
            const cmp = try compareHoles(board, .{ p0[0], p0[1] }, .{ p1[0], p1[1] });
            joint += mass;
            result.player0.combos[row0].compatible_mass += w1;
            result.player1.combos[row1].compatible_mass += w0;
            if (cmp > 0) {
                win0 += mass;
                result.player0.combos[row0].win += w1;
                result.player1.combos[row1].loss += w0;
            } else if (cmp < 0) {
                loss0 += mass;
                result.player0.combos[row0].loss += w1;
                result.player1.combos[row1].win += w0;
            } else {
                tie0 += mass;
                result.player0.combos[row0].tie += w1;
                result.player1.combos[row1].tie += w0;
            }
        }
    }

    if (joint <= 0) return;
    result.joint_defined = true;
    finalizePlayer(&result.player0, win0, tie0, loss0, joint);
    finalizePlayer(&result.player1, loss0, tie0, win0, joint);
}

fn fillRunoutEquity(
    result: *ShowdownEquity,
    board: []const card.Card,
    range0: range_mod.Range,
    range1: range_mod.Range,
    combos0: []const i32,
    combos1: []const i32,
    runouts: []const [2]card.Card,
) EquityError!void {
    _ = range0;
    _ = range1;
    const per_pair = completionsPerCompatiblePair(board.len);
    if (per_pair == 0 or runouts.len == 0) return;
    const inv_runouts: f64 = 1.0 / @as(f64, @floatFromInt(per_pair));

    const allocator = result.allocator;
    const holes0 = allocator.alloc([2]card.Card, combos0.len) catch return error.OutOfMemory;
    defer allocator.free(holes0);
    const holes1 = allocator.alloc([2]card.Card, combos1.len) catch return error.OutOfMemory;
    defer allocator.free(holes1);
    const live0 = allocator.alloc(bool, combos0.len) catch return error.OutOfMemory;
    defer allocator.free(live0);
    const live1 = allocator.alloc(bool, combos1.len) catch return error.OutOfMemory;
    defer allocator.free(live1);
    const ranks0 = allocator.alloc(hand_eval.HandValue, combos0.len) catch return error.OutOfMemory;
    defer allocator.free(ranks0);
    const ranks1 = allocator.alloc(hand_eval.HandValue, combos1.len) catch return error.OutOfMemory;
    defer allocator.free(ranks1);
    const ranked0 = allocator.alloc(bool, combos0.len) catch return error.OutOfMemory;
    defer allocator.free(ranked0);
    const ranked1 = allocator.alloc(bool, combos1.len) catch return error.OutOfMemory;
    defer allocator.free(ranked1);

    @memset(live0, false);
    @memset(live1, false);
    for (combos0, 0..) |c0, i| {
        const p0 = range_mod.Range.comboCards(c0) catch continue;
        holes0[i] = p0;
        if (!boardBlocked(board, p0[0], p0[1])) live0[i] = true;
    }
    for (combos1, 0..) |c1, i| {
        const p1 = range_mod.Range.comboCards(c1) catch continue;
        holes1[i] = p1;
        if (!boardBlocked(board, p1[0], p1[1])) live1[i] = true;
    }

    // Compatible-mass is runout-independent for off-board pairs — fill once.
    for (combos0, 0..) |_, row0| {
        if (!live0[row0]) continue;
        const p0 = holes0[row0];
        const w0 = result.player0.combos[row0].input_weight;
        if (!(w0 > 0)) continue;
        for (combos1, 0..) |_, row1| {
            if (!live1[row1]) continue;
            const p1 = holes1[row1];
            if (cardsOverlap(p0[0], p0[1], p1[0], p1[1])) continue;
            const w1 = result.player1.combos[row1].input_weight;
            if (!(w1 > 0)) continue;
            result.player0.combos[row0].compatible_mass += w1;
            result.player1.combos[row1].compatible_mass += w0;
        }
    }

    var joint: f64 = 0;
    var win0: f64 = 0;
    var tie0: f64 = 0;
    var loss0: f64 = 0;
    var board_buf: [5]card.Card = undefined;
    @memcpy(board_buf[0..board.len], board);

    // Runout-outer: evaluate each hand once per board, then compare ranks.
    // Avoids O(n0·n1·runouts) full showdown re-evals on wide flop/turn ranges.
    for (runouts) |ro| {
        var len = board.len;
        board_buf[len] = ro[0];
        len += 1;
        if (board.len == 3) {
            board_buf[len] = ro[1];
            len += 1;
        }
        const full = board_buf[0..len];

        @memset(ranked0, false);
        @memset(ranked1, false);
        for (combos0, 0..) |_, row0| {
            if (!live0[row0]) continue;
            const p0 = holes0[row0];
            if (p0[0] == ro[0] or p0[1] == ro[0]) continue;
            if (board.len == 3 and (p0[0] == ro[1] or p0[1] == ro[1])) continue;
            var cards: [7]card.Card = undefined;
            cards[0] = p0[0];
            cards[1] = p0[1];
            @memcpy(cards[2 .. 2 + full.len], full);
            ranks0[row0] = hand_eval.evaluate(cards[0 .. 2 + full.len]) catch return error.InvalidEquity;
            ranked0[row0] = true;
        }
        for (combos1, 0..) |_, row1| {
            if (!live1[row1]) continue;
            const p1 = holes1[row1];
            if (p1[0] == ro[0] or p1[1] == ro[0]) continue;
            if (board.len == 3 and (p1[0] == ro[1] or p1[1] == ro[1])) continue;
            var cards: [7]card.Card = undefined;
            cards[0] = p1[0];
            cards[1] = p1[1];
            @memcpy(cards[2 .. 2 + full.len], full);
            ranks1[row1] = hand_eval.evaluate(cards[0 .. 2 + full.len]) catch return error.InvalidEquity;
            ranked1[row1] = true;
        }

        for (combos0, 0..) |_, row0| {
            if (!ranked0[row0]) continue;
            const p0 = holes0[row0];
            const w0 = result.player0.combos[row0].input_weight;
            if (!(w0 > 0)) continue;
            for (combos1, 0..) |_, row1| {
                if (!ranked1[row1]) continue;
                const p1 = holes1[row1];
                if (cardsOverlap(p0[0], p0[1], p1[0], p1[1])) continue;
                const w1 = result.player1.combos[row1].input_weight;
                if (!(w1 > 0)) continue;
                const mass = w0 * w1;
                const scale = mass * inv_runouts;
                const cmp = hand_eval.compareValues(ranks0[row0], ranks1[row1]);
                // joint / compatible_mass are filled once above; only W/T/L here.
                if (cmp > 0) {
                    win0 += scale;
                    result.player0.combos[row0].win += w1 * inv_runouts;
                    result.player1.combos[row1].loss += w0 * inv_runouts;
                } else if (cmp < 0) {
                    loss0 += scale;
                    result.player0.combos[row0].loss += w1 * inv_runouts;
                    result.player1.combos[row1].win += w0 * inv_runouts;
                } else {
                    tie0 += scale;
                    result.player0.combos[row0].tie += w1 * inv_runouts;
                    result.player1.combos[row1].tie += w0 * inv_runouts;
                }
            }
        }
    }

    // Joint mass = sum of compatible pair weights (runout-independent).
    for (combos0, 0..) |_, row0| {
        if (!live0[row0]) continue;
        const w0 = result.player0.combos[row0].input_weight;
        if (!(w0 > 0)) continue;
        joint += w0 * result.player0.combos[row0].compatible_mass;
    }

    if (joint <= 0) return;
    result.joint_defined = true;
    finalizePlayer(&result.player0, win0, tie0, loss0, joint);
    finalizePlayer(&result.player1, loss0, tie0, win0, joint);
}

fn finalizePlayer(player: *PlayerEquity, win: f64, tie: f64, loss: f64, joint: f64) void {
    player.defined = true;
    player.win = win / joint;
    player.tie = tie / joint;
    player.loss = loss / joint;
    player.equity = player.win + 0.5 * player.tie;
    for (player.combos) |*row| {
        if (!(row.compatible_mass > 0)) continue;
        row.defined = true;
        const w = row.win / row.compatible_mass;
        const t = row.tie / row.compatible_mass;
        const l = row.loss / row.compatible_mass;
        row.win = w;
        row.tie = t;
        row.loss = l;
        row.equity = w + 0.5 * t;
    }
}

/// Check-down equity at a compiled game's board using its range weights / hands.
pub fn checkdownEquity(
    allocator: std.mem.Allocator,
    game: compile.CompiledGame,
    max_pair_runouts: u64,
) EquityError!ShowdownEquity {
    var r0 = range_mod.Range{};
    var r1 = range_mod.Range{};
    for (game.hands.combos[0], 0..) |combo, i| {
        r0.weights[@intCast(combo)] = game.hands.range_w[0][i];
    }
    for (game.hands.combos[1], 0..) |combo, i| {
        r1.weights[@intCast(combo)] = game.hands.range_w[1][i];
    }
    return showdownEquity(allocator, game.board, r0, r1, max_pair_runouts);
}

fn handBlocksCards(game: compile.CompiledGame, player: usize, hand: usize, turn: i32, river: i32) bool {
    const c0 = game.hands.hole_low[player][hand];
    const c1 = game.hands.hole_high[player][hand];
    for (game.board) |b| {
        if (b == c0 or b == c1) return true;
    }
    if (turn >= 0 and (@as(card.Card, @intCast(turn)) == c0 or @as(card.Card, @intCast(turn)) == c1)) return true;
    if (river >= 0 and (@as(card.Card, @intCast(river)) == c0 or @as(card.Card, @intCast(river)) == c1)) return true;
    return false;
}

fn handStructurallySupported(game: compile.CompiledGame, player: usize, hand: usize, turn: i32, river: i32) bool {
    if (!(game.hands.range_w[player][hand] > 0)) return false;
    if (handBlocksCards(game, player, hand, turn, river)) return false;
    const opp: usize = 1 - player;
    const n_opp: usize = @intCast(@max(game.hands.nHands(opp), 0));
    const a0 = game.hands.hole_low[player][hand];
    const a1 = game.hands.hole_high[player][hand];
    var oh: usize = 0;
    while (oh < n_opp) : (oh += 1) {
        if (!(game.hands.range_w[opp][oh] > 0)) continue;
        if (handBlocksCards(game, opp, oh, turn, river)) continue;
        const b0 = game.hands.hole_low[opp][oh];
        const b1 = game.hands.hole_high[opp][oh];
        if (a0 == b0 or a0 == b1 or a1 == b0 or a1 == b1) continue;
        return true;
    }
    return false;
}

fn zeroCard(game: compile.CompiledGame, reach: []f64, player: usize, dealt: i32) void {
    if (dealt < 0) return;
    const dealt_c: card.Card = @intCast(dealt);
    var hand: usize = 0;
    while (hand < reach.len) : (hand += 1) {
        if (!(reach[hand] > 0)) continue;
        const c0 = game.hands.hole_low[player][hand];
        const c1 = game.hands.hole_high[player][hand];
        if (c0 == dealt_c or c1 == dealt_c) reach[hand] = 0;
    }
}

fn zeroUnsupported(game: compile.CompiledGame, reach: []f64, player: usize, turn: i32, river: i32) void {
    var hand: usize = 0;
    while (hand < reach.len) : (hand += 1) {
        if (!(reach[hand] > 0)) continue;
        if (!handStructurallySupported(game, player, hand, turn, river)) reach[hand] = 0;
    }
}

/// C++ `StreetBatchSolver::Engine::replay_weights`: independent per-player reach
/// along the betting/chance line (own actions × card removal). Same scale for
/// flop, turn, and river Study inspect / equity / categories — unit-weight live
/// hands stay ≈ 1 (not deal-joint mass). Caller frees q0/q1.
pub fn replayReachWeights(
    allocator: std.mem.Allocator,
    game: compile.CompiledGame,
    sigma: []const f32,
    node_index: u32,
    turn: i32,
    river: i32,
) EquityError!struct { q0: []f64, q1: []f64 } {
    if (node_index >= game.nodes.len) return error.InvalidEquity;

    var chain_buf: [128]u32 = undefined;
    var depth: usize = 0;
    var at = node_index;
    while (true) {
        if (depth >= chain_buf.len) return error.InvalidEquity;
        chain_buf[depth] = at;
        depth += 1;
        const parent = game.nodes[at].parent;
        if (parent < 0) break;
        at = @intCast(parent);
    }
    std.mem.reverse(u32, chain_buf[0..depth]);
    if (depth == 0 or chain_buf[0] != 0) return error.InvalidEquity;

    const n0: usize = @intCast(@max(game.hands.nHands(0), 0));
    const n1: usize = @intCast(@max(game.hands.nHands(1), 0));
    const q0 = allocator.alloc(f64, n0) catch return error.OutOfMemory;
    errdefer allocator.free(q0);
    const q1 = allocator.alloc(f64, n1) catch return error.OutOfMemory;
    errdefer allocator.free(q1);
    if (n0 != 0) @memcpy(q0, game.hands.range_w[0][0..n0]);
    if (n1 != 0) @memcpy(q1, game.hands.range_w[1][0..n1]);

    var seen_turn: i32 = -1;
    var seen_river: i32 = -1;
    zeroUnsupported(game, q0, 0, seen_turn, seen_river);
    zeroUnsupported(game, q1, 1, seen_turn, seen_river);

    var step: usize = 0;
    while (step + 1 < depth) : (step += 1) {
        const current = chain_buf[step];
        const next = chain_buf[step + 1];
        const node = game.nodes[current];
        if (game.nodes[next].parent != @as(i32, @intCast(current))) return error.InvalidEquity;

        if (node.kind == .chance) {
            const dealt: i32 = if (node.deal_which == 1) turn else river;
            if (dealt < 0) return error.InvalidEquity;
            zeroCard(game, q0, 0, dealt);
            zeroCard(game, q1, 1, dealt);
            if (node.deal_which == 1) {
                seen_turn = dealt;
            } else {
                seen_river = dealt;
            }
            zeroUnsupported(game, q0, 0, seen_turn, seen_river);
            zeroUnsupported(game, q1, 1, seen_turn, seen_river);
            continue;
        }

        if (node.kind != .decision) return error.InvalidEquity;
        const action = game.nodes[next].parent_action;
        if (action < 0) return error.InvalidEquity;
        const player: usize = if (node.player == 0) 0 else 1;
        const acting = if (player == 0) q0 else q1;
        var hand: usize = 0;
        while (hand < acting.len) : (hand += 1) {
            if (!(acting[hand] > 0)) continue;
            if (!handStructurallySupported(game, player, hand, seen_turn, seen_river)) {
                acting[hand] = 0;
                continue;
            }
            if (node.n_actions <= 1) continue;
            const key = game.cardKey(node, @intCast(hand), seen_turn, seen_river) catch {
                acting[hand] = 0;
                continue;
            };
            if (key < 0 or @as(usize, @intCast(key)) >= node.slot_of.len) {
                acting[hand] = 0;
                continue;
            }
            const slot_i = node.slot_of[@intCast(key)];
            if (slot_i < 0) {
                acting[hand] = 0;
                continue;
            }
            const base: usize = @intCast(game.slots[@intCast(slot_i)].base);
            const sigma_i = base + @as(usize, @intCast(action));
            if (sigma_i >= sigma.len) {
                acting[hand] = 0;
                continue;
            }
            acting[hand] *= @as(f64, @floatCast(sigma[sigma_i]));
        }
    }

    if (seen_turn != turn or seen_river != river) return error.InvalidEquity;
    return .{ .q0 = q0, .q1 = q1 };
}

fn boardThroughNode(
    game: compile.CompiledGame,
    turn: i32,
    river: i32,
    out: *[5]card.Card,
) EquityError![]const card.Card {
    var n: usize = 0;
    for (game.board) |c| {
        if (n >= out.len) return error.InvalidEquity;
        out[n] = c;
        n += 1;
    }
    if (turn >= 0) {
        if (n >= out.len) return error.InvalidEquity;
        out[n] = @intCast(turn);
        n += 1;
    }
    if (river >= 0) {
        if (n >= out.len) return error.InvalidEquity;
        out[n] = @intCast(river);
        n += 1;
    }
    if (n != 3 and n != 4 and n != 5) return error.InvalidEquity;
    return out[0..n];
}

fn resolveSigmaForEquity(
    allocator: std.mem.Allocator,
    game: compile.CompiledGame,
    published: training_state.PublishedPolicy,
    owned: *?[]f32,
) EquityError![]const f32 {
    if (published.average.len != 0) return published.average;
    var uniform = training_state.TrainingState.init(allocator, game) catch return error.OutOfMemory;
    defer uniform.deinit();
    owned.* = allocator.dupe(f32, uniform.sigma) catch return error.OutOfMemory;
    return owned.*.?;
}

fn rangesFromReach(
    game: compile.CompiledGame,
    q0: []const f64,
    q1: []const f64,
) struct { r0: range_mod.Range, r1: range_mod.Range } {
    var r0 = range_mod.Range{};
    var r1 = range_mod.Range{};
    for (game.hands.combos[0], 0..) |combo, i| {
        if (i < q0.len and q0[i] > 0 and std.math.isFinite(q0[i])) {
            r0.weights[@intCast(combo)] = q0[i];
        }
    }
    for (game.hands.combos[1], 0..) |combo, i| {
        if (i < q1.len and q1[i] > 0 and std.math.isFinite(q1[i])) {
            r1.weights[@intCast(combo)] = q1[i];
        }
    }
    return .{ .r0 = r0, .r1 = r1 };
}

/// Compatible-mass (runout-independent) for compiled hands under reach weights.
fn fillCompatibleMassFromReach(
    game: compile.CompiledGame,
    q0: []const f64,
    q1: []const f64,
    turn: i32,
    river: i32,
    rows0: []ComboEquity,
    rows1: []ComboEquity,
) void {
    var h0: usize = 0;
    while (h0 < rows0.len) : (h0 += 1) {
        if (!(q0[h0] > 0)) continue;
        if (handBlocksCards(game, 0, h0, turn, river)) continue;
        const a0 = game.hands.hole_low[0][h0];
        const a1 = game.hands.hole_high[0][h0];
        var h1: usize = 0;
        while (h1 < rows1.len) : (h1 += 1) {
            if (!(q1[h1] > 0)) continue;
            if (handBlocksCards(game, 1, h1, turn, river)) continue;
            const b0 = game.hands.hole_low[1][h1];
            const b1 = game.hands.hole_high[1][h1];
            if (a0 == b0 or a0 == b1 or a1 == b0 or a1 == b1) continue;
            rows0[h0].compatible_mass += q1[h1];
            rows1[h1].compatible_mass += q0[h0];
        }
    }
}

fn allocHandRowsFromGame(
    allocator: std.mem.Allocator,
    game: compile.CompiledGame,
    player: usize,
    reach: []const f64,
) EquityError![]ComboEquity {
    const n = game.hands.combos[player].len;
    var rows = allocator.alloc(ComboEquity, n) catch return error.OutOfMemory;
    errdefer allocator.free(rows);
    var hand: usize = 0;
    while (hand < n) : (hand += 1) {
        const combo = game.hands.combos[player][hand];
        var buf: [4]u8 = undefined;
        const text = range_mod.Range.comboText(combo, &buf) catch return error.InvalidEquity;
        const w = if (hand < reach.len) reach[hand] else 0;
        rows[hand] = .{
            .index = combo,
            .combo = allocator.dupe(u8, text) catch return error.OutOfMemory,
            .input_weight = if (w > 0 and std.math.isFinite(w)) w else 0,
        };
    }
    return rows;
}

/// Study node check-down on a warm FrozenCtx (Session ranks after train).
/// Same reach + board semantics as `checkdownEquityAtNode`, but O(hands·runouts)
/// via RunoutRanks prefix/block cuts instead of O(n0·n1·runouts) pair walks.
/// WorkLimit uses warm hand×runout units (`max_hand_runouts`), not pair-runouts.
pub fn checkdownEquityAtNodeOnCtx(
    allocator: std.mem.Allocator,
    ctx: *frozen_walk.FrozenCtx,
    game: compile.CompiledGame,
    published: training_state.PublishedPolicy,
    node_index: u32,
    turn: i32,
    river: i32,
    max_hand_runouts: u64,
) EquityError!ShowdownEquity {
    if (ctx.game.hands.combos[0].len != game.hands.combos[0].len) return error.InvalidEquity;
    if (ctx.game.hands.combos[1].len != game.hands.combos[1].len) return error.InvalidEquity;

    var owned_sigma: ?[]f32 = null;
    defer if (owned_sigma) |buf| allocator.free(buf);
    const sigma = try resolveSigmaForEquity(allocator, game, published, &owned_sigma);

    const reach = try replayReachWeights(allocator, game, sigma, node_index, turn, river);
    defer {
        allocator.free(reach.q0);
        allocator.free(reach.q1);
    }

    const ranges = rangesFromReach(game, reach.q0, reach.q1);
    var board_buf: [5]card.Card = undefined;
    const board = try boardThroughNode(game, turn, river, &board_buf);

    // Packaging still reports pair-runouts; gate on warm O(hands·runouts) work.
    var combos0 = std.ArrayList(i32).init(allocator);
    defer combos0.deinit();
    var combos1 = std.ArrayList(i32).init(allocator);
    defer combos1.deinit();
    var index: i32 = 0;
    while (index < card.combo_count) : (index += 1) {
        if (ranges.r0.weights[@intCast(index)] > 0) combos0.append(index) catch return error.OutOfMemory;
        if (ranges.r1.weights[@intCast(index)] > 0) combos1.append(index) catch return error.OutOfMemory;
    }
    const legal = countCompatiblePairRunouts(board, combos0.items, combos1.items);
    const warm_work = countWarmHandRunouts(combos0.items.len, combos1.items.len, board.len);

    var result = ShowdownEquity{ .allocator = allocator };
    errdefer result.deinit();
    result.pair_runouts = legal;
    if (warm_work > max_hand_runouts) return error.WorkLimit;

    result.player0.combos = try allocHandRowsFromGame(allocator, game, 0, reach.q0);
    result.player1.combos = try allocHandRowsFromGame(allocator, game, 1, reach.q1);
    fillCompatibleMassFromReach(game, reach.q0, reach.q1, turn, river, result.player0.combos, result.player1.combos);

    const win0 = allocator.alloc(f64, ctx.n0) catch return error.OutOfMemory;
    defer allocator.free(win0);
    const tie0 = allocator.alloc(f64, ctx.n0) catch return error.OutOfMemory;
    defer allocator.free(tie0);
    const loss0 = allocator.alloc(f64, ctx.n0) catch return error.OutOfMemory;
    defer allocator.free(loss0);
    const win1 = allocator.alloc(f64, ctx.n1) catch return error.OutOfMemory;
    defer allocator.free(win1);
    const tie1 = allocator.alloc(f64, ctx.n1) catch return error.OutOfMemory;
    defer allocator.free(tie1);
    const loss1 = allocator.alloc(f64, ctx.n1) catch return error.OutOfMemory;
    defer allocator.free(loss1);

    // Pins relative to CompiledGame.board (Session FrozenCtx street).
    const turn_pin: i32 = if (game.board.len == 3) turn else -1;
    const river_pin: i32 = if (game.board.len <= 4) river else -1;
    ctx.checkdownWinTieLoss(
        reach.q0,
        reach.q1,
        turn_pin,
        river_pin,
        win0,
        tie0,
        loss0,
        win1,
        tie1,
        loss1,
    ) catch return error.InvalidEquity;

    var joint: f64 = 0;
    var agg_win0: f64 = 0;
    var agg_tie0: f64 = 0;
    var agg_loss0: f64 = 0;
    var h0: usize = 0;
    while (h0 < result.player0.combos.len) : (h0 += 1) {
        const row = &result.player0.combos[h0];
        if (!(row.input_weight > 0)) continue;
        joint += row.input_weight * row.compatible_mass;
        // win0[h] is Σ opp_mass over runouts (already × inv); match fillRunoutEquity.
        row.win = win0[h0];
        row.tie = tie0[h0];
        row.loss = loss0[h0];
        agg_win0 += row.input_weight * win0[h0];
        agg_tie0 += row.input_weight * tie0[h0];
        agg_loss0 += row.input_weight * loss0[h0];
    }
    var h1: usize = 0;
    while (h1 < result.player1.combos.len) : (h1 += 1) {
        const row = &result.player1.combos[h1];
        if (!(row.input_weight > 0)) continue;
        row.win = win1[h1];
        row.tie = tie1[h1];
        row.loss = loss1[h1];
    }

    if (joint <= 0) return result;
    result.joint_defined = true;
    // Joint W/T/L use hero-weighted opponent masses (same as fillRunoutEquity scale).
    finalizePlayer(&result.player0, agg_win0, agg_tie0, agg_loss0, joint);
    finalizePlayer(&result.player1, agg_loss0, agg_tie0, agg_win0, joint);
    return result;
}

/// Study node check-down equity: both players' strategy-conditioned reach along
/// the line, board through the node, pair enumeration. Zero-weight hands are
/// omitted from showdownEquity inputs and aggregates (ZR-95 / audit P0-2).
/// Prefer `checkdownEquityAtNodeOnCtx` when a warm Session FrozenCtx is held.
pub fn checkdownEquityAtNode(
    allocator: std.mem.Allocator,
    game: compile.CompiledGame,
    published: training_state.PublishedPolicy,
    node_index: u32,
    turn: i32,
    river: i32,
    max_pair_runouts: u64,
) EquityError!ShowdownEquity {
    var owned_sigma: ?[]f32 = null;
    defer if (owned_sigma) |buf| allocator.free(buf);
    const sigma = try resolveSigmaForEquity(allocator, game, published, &owned_sigma);

    const reach = try replayReachWeights(allocator, game, sigma, node_index, turn, river);
    defer {
        allocator.free(reach.q0);
        allocator.free(reach.q1);
    }

    const ranges = rangesFromReach(game, reach.q0, reach.q1);
    var board_buf: [5]card.Card = undefined;
    const board = try boardThroughNode(game, turn, river, &board_buf);
    return showdownEquity(allocator, board, ranges.r0, ranges.r1, max_pair_runouts);
}

pub fn emptyEquityDistribution() [equity_distribution_buckets]EquityDistributionBucket {
    var buckets: [equity_distribution_buckets]EquityDistributionBucket = undefined;
    var i: usize = 0;
    while (i < equity_distribution_buckets) : (i += 1) {
        buckets[i] = .{
            .lo = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(equity_distribution_buckets)),
            .hi = @as(f64, @floatFromInt(i + 1)) / @as(f64, @floatFromInt(equity_distribution_buckets)),
            .weight = 0,
        };
    }
    return buckets;
}

/// Ten-bucket Study histogram over [0,1]; last bucket includes 1.0.
pub fn equityDistribution(equities: []const f64, weights: []const f64) EquityError![equity_distribution_buckets]EquityDistributionBucket {
    if (equities.len != weights.len) return error.InvalidEquity;
    var buckets = emptyEquityDistribution();
    for (equities, weights) |eq_in, weight| {
        if (!std.math.isFinite(weight) or weight < 0.0) return error.InvalidWeight;
        if (weight == 0.0) continue;
        if (!std.math.isFinite(eq_in)) return error.InvalidEquity;
        var equity = eq_in;
        if (equity < 0.0) equity = 0.0 else if (equity > 1.0) equity = 1.0;
        var index: usize = @intFromFloat(equity * @as(f64, @floatFromInt(equity_distribution_buckets)));
        if (index >= equity_distribution_buckets) index = equity_distribution_buckets - 1;
        buckets[index].weight += weight;
    }
    return buckets;
}

pub fn equityDistributionFromPlayer(player: PlayerEquity) EquityError![equity_distribution_buckets]EquityDistributionBucket {
    var eqs: [1326]f64 = undefined;
    var ws: [1326]f64 = undefined;
    var n: usize = 0;
    for (player.combos) |row| {
        if (!row.defined or !(row.input_weight > 0)) continue;
        eqs[n] = row.equity;
        ws[n] = row.input_weight;
        n += 1;
    }
    return equityDistribution(eqs[0..n], ws[0..n]);
}
