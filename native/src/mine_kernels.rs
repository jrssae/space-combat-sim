// The mines (M10-T15, Q20, D12.9): what a mine does each tick over the core's rows, with no engine type in this file
// (`test_sim_core` reads it and fails on one). A mine is a slot of the `Mines` table in its field's frame: offsets from the
// field's node, which rides the anchor, so a mine at rest moves with the anchor and a rebase moves the node. Two kinds:
//
// - **Proximity** (`PROX`): armed from the start in a minefield, goes off on a hull hostile to its layer within its trigger of
//   the hull's surface.
// - **Energy** (`ENERGY`): a ship drops it; it lies there with a wide trigger and a wide blast, and goes off by itself when its fuse
//   runs out.
//
// No mine moves under its own power: it lies where it was put, or drifts on with the velocity its ship had.
//
// A mine a ship laid is live only once its time is over and that ship's hull has been far enough away (`clear_of_layers`), and
// not while its ship's crew has made it safe (`Mines::make_safe`): then only a touch, a shot or another blast sets it off.
//
// A hull of any side that touches a mine's body sets it off. The kernel names who goes off; the blast itself is T09's
// (`BlastResolver`), landed by the caller, and a blast sets off the mines it reaches (`in_blast`). Hostility is the layer's
// against a hull's TRUE faction: a disguised ship is still an enemy to a mine (Q55). Run on the main thread in slot order,
// no randomness: the same answer however many threads the core runs.
#![allow(clippy::too_many_arguments)]

use godot::builtin::Vector3;

use crate::capital_gun_kernels::is_capital;
use crate::relations::Relations;
use crate::rows::{FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_RIGID, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::surface::{into_body, nearest};
use crate::v3::{add, dist_sq, length, scale, sub};

pub const PROX: u8 = 0;
pub const ENERGY: u8 = 1;
pub const KINDS: usize = 2;

/// Numbers a kind takes, in the order `Spec::from_slice` reads them.
pub const SPEC_LEN: usize = 8;
/// Floats a slot takes in a kind's picture: a `MultiMesh` transform, three rows of basis and origin.
pub const DRAW_LEN: usize = 12;
// A slot with no mine of the kind is drawn this small.
const HIDDEN_SCALE: f32 = 1e-4;

/// Not armed yet: its time is not over, or its layer's hull has not been far enough away. Nothing triggers it, a touch still does.
pub const DORMANT: u8 = 0;
/// Armed: its trigger works.
pub const ARMED: u8 = 1;

/// What set a mine off, as the caller reports it.
pub const CAUSE_TRIGGER: u8 = 0;
pub const CAUSE_TOUCH: u8 = 1;
// The caller's own causes (a shot, a blast reaching the mine): the step never names them, `MineField` does.
#[allow(dead_code)]
pub const CAUSE_SHOT: u8 = 2;
#[allow(dead_code)]
pub const CAUSE_BLAST: u8 = 3;
pub const CAUSE_FUSE: u8 = 4;

/// A hull this small or smaller is touched as a sphere; a bigger one by its hit volumes.
pub const FIGHTER_RADIUS_MAX_M: f64 = 50.0;
/// The trigger check of a mine runs one tick in this many (a slot's turn is its index modulo this).
pub const CHECK_TICKS: i64 = 3;
/// A laid mine ignores the touch of its own layer's ship this long, s: the mount it leaves is on that hull.
pub const OWN_GRACE_S: f64 = 6.0;
// The grid's cell, m, and the room added round a search so a mine the exact test takes is never missed.
const CELL_M: f64 = 200.0;
const PAD_REL: f64 = 1e-6;
const PAD_M: f64 = 1.0;

/// One kind's numbers: what `data/capitals/mines.json` holds.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spec {
    /// How close to a hull's surface a hostile sets it off, m.
    pub trigger_m: f64,
    /// The mine's body, what a touch must reach, m.
    pub body_m: f64,
    /// Seconds after it is laid before the trigger works.
    pub arm_s: f64,
    /// Seconds after a laid mine arms before it goes off whatever is near (0: never).
    pub fuse_s: f64,
    /// Whether only a hostile capital sets it off.
    pub capitals_only: bool,
    /// Its blast's radius, m (the chain: the mines this reaches go off with it).
    pub blast_m: f64,
    /// A hostile mine shows on the radar this close, m (own and friendly always).
    pub radar_m: f64,
    /// How far its layer's hull must have been before it arms, m.
    pub clear_m: f64,
}

impl Spec {
    /// The numbers of `s` (`SPEC_LEN` of them), or none when it has the wrong length or a number that is not finite.
    pub fn from_slice(s: &[f64]) -> Option<Spec> {
        if s.len() != SPEC_LEN || s.iter().any(|x| !x.is_finite()) {
            return None;
        }
        Some(Spec {
            trigger_m: s[0].max(0.0),
            body_m: s[1].max(0.0),
            arm_s: s[2].max(0.0),
            fuse_s: s[3].max(0.0),
            capitals_only: s[4] != 0.0,
            blast_m: s[5].max(0.0),
            radar_m: s[6].max(0.0),
            clear_m: s[7].max(0.0),
        })
    }

    /// The numbers of a kind nobody described.
    pub const NONE: Spec = Spec {
        trigger_m: 0.0,
        body_m: 3.0,
        arm_s: 0.0,
        fuse_s: 0.0,
        capitals_only: false,
        blast_m: 0.0,
        radar_m: 1000.0,
        clear_m: 0.0,
    };
}

/// The mines of one field, a slot each (a slot is reused once its mine is gone), column by column.
#[derive(Default)]
pub struct Mines {
    pub alive: Vec<bool>,
    pub kind: Vec<u8>,
    pub state: Vec<u8>,
    /// On the grid and never moving: a mine laid at rest.
    pub fixed: Vec<bool>,
    pub faction_ix: Vec<u32>,
    /// Offset from the field's node, in the node's frame (it rides the anchor), m.
    pub local: Vec<Vector3>,
    /// Velocity in that frame, m/s.
    pub vel: Vec<Vector3>,
    /// When it was laid, s.
    pub born_s: Vec<f64>,
    /// When it arms, s.
    pub ready_at: Vec<f64>,
    /// When it goes off whatever is near, s (infinite for none).
    pub fuse_at: Vec<f64>,
    /// The body of the ship that laid it, 0 for a placed mine.
    pub owner: Vec<i64>,
    /// What its kind's blast damage is multiplied by (its layer's, 1 for a placed mine).
    pub blast_scale: Vec<f64>,
    /// Its layer's hull has been `clear_m` away once, or it has no layer to spare: true for good.
    pub clear: Vec<bool>,
    /// Made safe: no trigger and no fuse.
    pub safe: Vec<bool>,
    /// The ships whose next mines are laid safe.
    safe_owners: Vec<i64>,
    /// The grid of the fixed mines, sorted by cell then slot; rebuilt when `dirty`.
    pub cells: Vec<((i32, i32, i32), u32)>,
    pub dirty: bool,
    /// The most slots there may be (a field's draw has that many instances); none: the table grows as needed.
    pub limit: Option<usize>,
    /// By kind: a mine came or went since its picture was last filled.
    redraw: [bool; KINDS],
}

impl Mines {
    pub fn len(&self) -> usize {
        self.alive.len()
    }

    pub fn is_empty(&self) -> bool {
        self.alive.is_empty()
    }

    /// How many mines are in play.
    pub fn in_play(&self) -> usize {
        self.alive.iter().filter(|&&a| a).count()
    }

    /// Makes room for `n` slots, all empty.
    pub fn reserve_slots(&mut self, n: usize) {
        self.limit = Some(n);
        while self.alive.len() < n {
            self.push_empty();
        }
    }

    fn push_empty(&mut self) {
        self.alive.push(false);
        self.kind.push(PROX);
        self.state.push(DORMANT);
        self.fixed.push(false);
        self.faction_ix.push(0);
        self.local.push(Vector3::ZERO);
        self.vel.push(Vector3::ZERO);
        self.born_s.push(0.0);
        self.ready_at.push(0.0);
        self.fuse_at.push(f64::INFINITY);
        self.owner.push(0);
        self.blast_scale.push(1.0);
        self.clear.push(true);
        self.safe.push(false);
    }

    /// Every mine ship `owner` has in play is `safe` or not from now on, and so are those it lays later. Never a placed one.
    pub fn make_safe(&mut self, owner: i64, safe: bool) {
        if owner == 0 {
            return;
        }
        self.forget_safe(owner);
        if safe {
            self.safe_owners.push(owner);
        }
        for i in 0..self.len() {
            if self.alive[i] && self.owner[i] == owner {
                self.safe[i] = safe;
            }
        }
    }

    /// Ship `owner` lays live mines again; those in play stay as they are.
    pub fn forget_safe(&mut self, owner: i64) {
        self.safe_owners.retain(|&o| o != owner);
    }

    /// Whether ship `owner` lays its mines safe.
    pub fn lays_safe(&self, owner: i64) -> bool {
        self.safe_owners.contains(&owner)
    }

    /// Whether mine `i` would go off by itself: armed, and not made safe.
    pub fn is_live(&self, i: usize) -> bool {
        !self.safe[i] && self.state[i] == ARMED
    }

    /// Ship `owner`'s mines in play: `(live, not live yet, made safe)`.
    pub fn standing(&self, owner: i64) -> (usize, usize, usize) {
        let mut n = (0, 0, 0);
        for i in (0..self.len()).filter(|&i| self.alive[i] && self.owner[i] == owner) {
            if self.safe[i] {
                n.2 += 1;
            } else if self.is_live(i) {
                n.0 += 1;
            } else {
                n.1 += 1;
            }
        }
        n
    }

    /// Whether no slot is free for a new mine.
    pub fn is_full(&self) -> bool {
        self.limit.is_some_and(|n| self.len() >= n) && self.alive.iter().all(|&a| a)
    }

    /// Lays a mine in the first free slot (or `at_slot`, when it is free) and returns the slot, or none when the table is
    /// full. `state` is `ARMED` for a placed mine, `DORMANT` for one just dropped; `vel` is its velocity. One a ship lays
    /// (`owner`) armed still waits until that ship is clear of it.
    pub fn lay(
        &mut self,
        at_slot: Option<usize>,
        kind: u8,
        faction_ix: u32,
        local: Vector3,
        vel: Vector3,
        state: u8,
        now_s: f64,
        spec: &Spec,
        owner: i64,
    ) -> Option<usize> {
        let slot = match at_slot {
            Some(s) if s < self.len() && !self.alive[s] => s,
            Some(_) => return None,
            None => match self.alive.iter().position(|&a| !a) {
                Some(free) => free,
                None if self.limit.is_none_or(|n| self.alive.len() < n) => {
                    self.push_empty();
                    self.alive.len() - 1
                }
                None => return None,
            },
        };
        let still = vel == Vector3::ZERO;
        let clear = owner == 0;
        let waits_s = if state == ARMED { 0.0 } else { spec.arm_s };
        let state = if state == ARMED && !clear { DORMANT } else { state };
        self.alive[slot] = true;
        self.kind[slot] = kind;
        self.state[slot] = state;
        self.fixed[slot] = still;
        self.faction_ix[slot] = faction_ix;
        self.local[slot] = local;
        self.vel[slot] = vel;
        self.born_s[slot] = now_s;
        self.ready_at[slot] = now_s + waits_s;
        self.fuse_at[slot] = f64::INFINITY;
        self.owner[slot] = owner;
        self.blast_scale[slot] = 1.0;
        self.clear[slot] = clear;
        self.safe[slot] = !clear && self.lays_safe(owner);
        self.dirty = true;
        self.redraw[kind as usize] = true;
        Some(slot)
    }

    /// Takes the mine out of play (it went off, or made room for a new one).
    pub fn retire(&mut self, slot: usize) -> bool {
        if slot >= self.len() || !self.alive[slot] {
            return false;
        }
        self.alive[slot] = false;
        if self.fixed[slot] {
            self.dirty = true;
        }
        self.fixed[slot] = false;
        self.redraw[self.kind[slot] as usize] = true;
        true
    }

    /// Fills `out` with `kind`'s picture, `DRAW_LEN` floats a slot (one with no mine of the kind is hidden), each mine where it is
    /// `fraction` of the way from the last tick's place to this one's, `tick_s` apart. False, and nothing filled, when the
    /// picture it had still holds: none of them moves, and none came or went.
    pub fn picture(&mut self, kind: u8, tick_s: f64, fraction: f64, out: &mut Vec<f32>) -> bool {
        let shown = |m: &Mines, i: usize| m.alive[i] && m.kind[i] == kind;
        let moves = (0..self.len()).any(|i| shown(self, i) && self.vel[i] != Vector3::ZERO);
        if !moves && !self.redraw[kind as usize] {
            return false;
        }
        self.redraw[kind as usize] = false;
        out.clear();
        out.resize(self.len() * DRAW_LEN, 0.0);
        for (i, row) in out.chunks_exact_mut(DRAW_LEN).enumerate() {
            let mut size = HIDDEN_SCALE;
            if shown(self, i) {
                size = 1.0;
                // A drifting mine has taken this tick's step.
                let at = add(self.local[i], scale(self.vel[i], ((fraction - 1.0) * tick_s) as f32));
                (row[3], row[7], row[11]) = (at.x, at.y, at.z);
            }
            (row[0], row[5], row[10]) = (size, size, size);
        }
        true
    }

    /// Builds the grid of the fixed mines again.
    pub fn rebuild_grid(&mut self) {
        self.cells.clear();
        for i in 0..self.len() {
            if self.alive[i] && self.fixed[i] {
                let p = self.local[i];
                self.cells.push(((cell_of(f64::from(p.x)), cell_of(f64::from(p.y)), cell_of(f64::from(p.z))), i as u32));
            }
        }
        self.cells.sort_unstable();
        self.dirty = false;
    }
}

/// What a step reads of the world, all of it from this tick's sync.
pub struct World<'a> {
    pub rows: &'a Rows,
    /// The hull rows (the sweep's order: near hulls, then tier rows).
    pub hull_rows: &'a [u32],
    /// The relations table by the core's faction indices, `factions` square (true: hostile).
    pub relations: &'a Relations,
    /// The field's node in the World frame.
    pub origin: Vector3,
    /// The local frame's velocity against its anchor (the mines drift with the anchor).
    pub frame_velocity: Vector3,
    pub tick: i64,
    pub now_s: f64,
    pub delta: f64,
}

/// What a step decided: the mines that go off (ascending, with their cause).
#[derive(Default)]
pub struct StepOut {
    pub dets: Vec<(u32, u8)>,
    fired: Vec<u8>,
    // The mines not on the grid this tick, so a hull's search does not walk every slot.
    mobile: Vec<u32>,
}

impl StepOut {
    pub fn clear(&mut self) {
        self.dets.clear();
    }

    /// Whether mine `slot` goes off by this step.
    pub fn goes_off(&self, slot: usize) -> bool {
        self.fired.get(slot).is_some_and(|&f| f != 0)
    }
}

fn cell_of(v: f64) -> i32 {
    (v / CELL_M).floor() as i32
}

/// Whether a hull can set a mine off and be hurt by it: a rigid active hull in play or a low-attention tier row, never a ship
/// sheltered inside a station.
pub fn can_trigger(flags: u32) -> bool {
    flags & FLAG_SHELTERED == 0 && (flags & FLAG_TIER != 0 || (flags & FLAG_RIGID != 0 && flags & FLAG_HULL_ACTIVE != 0))
}

fn wide(p: Vector3) -> [f64; 3] {
    [f64::from(p.x), f64::from(p.y), f64::from(p.z)]
}

/// How far hull row `j` is from World point `p`, measured to its nearest hit volume (its surface when it has one, its
/// bounding sphere else; 0 inside); infinite when it is `limit` or more away (nothing of a hull is nearer than its sphere).
pub fn hull_gap(rows: &Rows, j: usize, p: Vector3, limit: f64) -> f64 {
    let d = wide(sub(p, rows.positions[j]));
    let centre = (d[0] * d[0] + d[1] * d[1] + d[2] * d[2]).sqrt();
    let sphere = centre - rows.radii[j];
    if sphere.is_nan() || sphere >= limit {
        return f64::INFINITY;
    }
    if let Some(s) = rows.surface(j) {
        return nearest(s, into_body(&rows.bases[j], rows.positions[j], p)).map_or(f64::INFINITY, |(g, _, _)| g);
    }
    sphere.max(0.0)
}

// The squared distance from `p` to the move from `end - step` to `end`, in 64 bits.
fn segment_point_dist_sq(end: Vector3, step: [f64; 3], p: Vector3) -> f64 {
    let e = wide(end);
    let a = [e[0] - step[0], e[1] - step[1], e[2] - step[2]];
    let q = wide(p);
    let rel = [q[0] - a[0], q[1] - a[1], q[2] - a[2]];
    let len_sq = step[0] * step[0] + step[1] * step[1] + step[2] * step[2];
    let t = if len_sq > 0.0 {
        ((rel[0] * step[0] + rel[1] * step[1] + rel[2] * step[2]) / len_sq).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let d = [rel[0] - t * step[0], rel[1] - t * step[1], rel[2] - t * step[2]];
    d[0] * d[0] + d[1] * d[1] + d[2] * d[2]
}

// Calls `f` with every fixed mine whose grid cell lies in the box `reach` round World point `centre` (padded so the exact test
// never misses one).
fn each_fixed_near(mines: &Mines, origin: Vector3, centre: Vector3, reach: f64, mut f: impl FnMut(usize)) {
    let pad = reach.abs() * (1.0 + PAD_REL) + PAD_M;
    let rel = [
        f64::from(centre.x) - f64::from(origin.x),
        f64::from(centre.y) - f64::from(origin.y),
        f64::from(centre.z) - f64::from(origin.z),
    ];
    if !(rel.iter().all(|c| c.is_finite()) && pad.is_finite()) {
        return;
    }
    let (lx, ly, lz) = (cell_of(rel[0] - pad), cell_of(rel[1] - pad), cell_of(rel[2] - pad));
    let (hx, hy, hz) = (cell_of(rel[0] + pad), cell_of(rel[1] + pad), cell_of(rel[2] + pad));
    // One slab of cells per x, its rows within the box's y, then the box's z: a capital's wide box costs a few slabs.
    let cells = &mines.cells;
    for cx in lx..=hx {
        let start = cells.partition_point(|e| e.0 < (cx, ly, i32::MIN));
        let end = cells.partition_point(|e| e.0 <= (cx, hy, i32::MAX));
        for e in &cells[start..end] {
            if e.0.2 >= lz && e.0.2 <= hz && mines.alive[e.1 as usize] {
                f(e.1 as usize);
            }
        }
    }
}

// The mines in play that are not on the grid (they drift), in slot order.
fn mobile_slots(mines: &Mines, out: &mut Vec<u32>) {
    out.clear();
    for i in 0..mines.len() {
        if mines.alive[i] && !mines.fixed[i] {
            out.push(i as u32);
        }
    }
}

// Calls `f` with every mine in play that a search round World point `centre` could reach: the grid's, then the
// `mobile` ones.
fn each_near(mines: &Mines, mobile: &[u32], origin: Vector3, centre: Vector3, reach: f64, mut f: impl FnMut(usize)) {
    each_fixed_near(mines, origin, centre, reach, &mut f);
    for &i in mobile {
        f(i as usize);
    }
}

fn world_of(mines: &Mines, origin: Vector3, i: usize) -> Vector3 {
    add(origin, mines.local[i])
}

fn flag(out: &mut StepOut, slot: usize, cause: u8) {
    if out.fired[slot] == 0 {
        out.fired[slot] = cause + 1;
    }
}

/// One tick of the mines in `mines`: they drift and arm, the triggers and touches are checked over the hulls, fuses run out.
/// Fills `out`; the caller goes off with `out.dets`, retiring each.
pub fn step(mines: &mut Mines, specs: &[Spec; KINDS], w: &World, out: &mut StepOut) {
    out.clear();
    if mines.dirty {
        mines.rebuild_grid();
    }
    let n = mines.len();
    out.fired.clear();
    out.fired.resize(n, 0);
    drift_and_arm(mines, specs, w);
    let mut mobile = std::mem::take(&mut out.mobile);
    mobile_slots(mines, &mut mobile);
    triggers_and_touches(mines, &mobile, specs, w, out);
    out.mobile = mobile;
    for i in 0..n {
        if !mines.alive[i] || mines.state[i] != ARMED {
            continue;
        }
        if mines.safe[i] {
            // Its fuse stands still, and runs from the start when the mine is made live.
            hold_fuse(mines, i, &specs[mines.kind[i] as usize], w.now_s);
        } else if mines.fuse_at[i] <= w.now_s {
            flag(out, i, CAUSE_FUSE);
        }
    }
    for (i, &f) in out.fired.iter().enumerate() {
        if f > 0 {
            out.dets.push((i as u32, f - 1));
        }
    }
}

/// The oldest mine with no ship's hull within its radar range, so nobody sees it go: the one a full field takes out for a
/// new one. `spared`: mines that may not go. None when every mine has company.
pub fn oldest_alone(mines: &Mines, specs: &[Spec; KINDS], rows: &Rows, hull_rows: &[u32], origin: Vector3, spared: impl Fn(usize) -> bool) -> Option<usize> {
    let mut by_age: Vec<usize> = (0..mines.len()).filter(|&i| mines.alive[i] && !spared(i)).collect();
    by_age.sort_by(|&a, &b| mines.born_s[a].total_cmp(&mines.born_s[b]).then(a.cmp(&b)));
    by_age.into_iter().find(|&i| {
        let (at, near_m) = (world_of(mines, origin, i), specs[mines.kind[i] as usize].radar_m);
        !hull_rows.iter().any(|&r| can_trigger(rows.flags[r as usize]) && hull_gap(rows, r as usize, at, near_m) < near_m)
    })
}

/// Notes which mines their layer's hull is clear of, by the kind's `clear_m`: once clear, for good. `row_of` gives a body's row
/// (-1: none). A layer destroyed or gone has no crew left to spare, so its mines count as clear. Call before each `step`.
pub fn clear_of_layers(mines: &mut Mines, specs: &[Spec; KINDS], rows: &Rows, origin: Vector3, row_of: impl Fn(i64) -> i64) {
    for i in 0..mines.len() {
        if !mines.alive[i] || mines.clear[i] {
            continue;
        }
        let layer = usize::try_from(row_of(mines.owner[i])).ok().filter(|&j| {
            let f = rows.flags[j];
            f & (FLAG_HULL_ACTIVE | FLAG_TIER) != 0 && f & FLAG_HULK == 0
        });
        let limit = specs[mines.kind[i] as usize].clear_m;
        mines.clear[i] = layer.is_none_or(|j| hull_gap(rows, j, world_of(mines, origin, i), limit) >= limit);
    }
}

// Mine `i`'s fuse, when it has one lit, burns its whole length from now.
fn hold_fuse(mines: &mut Mines, i: usize, spec: &Spec, now_s: f64) {
    if mines.fuse_at[i].is_finite() {
        mines.fuse_at[i] = now_s + spec.fuse_s;
    }
}

// A drifting mine moves on, and a laid one arms, its fuse lit, when its time has come and its layer is clear of it.
fn drift_and_arm(mines: &mut Mines, specs: &[Spec; KINDS], w: &World) {
    let dt = w.delta as f32;
    for i in 0..mines.len() {
        if !mines.alive[i] {
            continue;
        }
        if !mines.fixed[i] && mines.vel[i] != Vector3::ZERO {
            mines.local[i] = add(mines.local[i], scale(mines.vel[i], dt));
        }
        if mines.state[i] == DORMANT && mines.ready_at[i] <= w.now_s && mines.clear[i] {
            let fuse_s = specs[mines.kind[i] as usize].fuse_s;
            mines.state[i] = ARMED;
            mines.fuse_at[i] = if fuse_s > 0.0 { w.now_s + fuse_s } else { f64::INFINITY };
        }
    }
}

// Each hull of the tick against the mines near it: a hostile within a mine's trigger of its surface, or any hull whose body
// touches a mine's, sets the mine off.
fn triggers_and_touches(mines: &Mines, mobile: &[u32], specs: &[Spec; KINDS], w: &World, out: &mut StepOut) {
    let phase = w.tick.rem_euclid(CHECK_TICKS) as usize;
    let widest = specs.iter().map(|s| s.trigger_m.max(s.body_m)).fold(0.0, f64::max);
    for &r in w.hull_rows {
        let j = r as usize;
        if !can_trigger(w.rows.flags[j]) {
            continue;
        }
        let radius = w.rows.radii[j];
        let hull_at = w.rows.positions[j];
        let faction = w.rows.faction_ix[j];
        let capital = is_capital(w.rows, j);
        let v = if w.frame_velocity == Vector3::ZERO { w.rows.velocities[j] } else { add(w.rows.velocities[j], w.frame_velocity) };
        let step = [f64::from(v.x) * w.delta, f64::from(v.y) * w.delta, f64::from(v.z) * w.delta];
        let half = 0.5 * (step[0] * step[0] + step[1] * step[1] + step[2] * step[2]).sqrt();
        if !half.is_finite() {
            continue;
        }
        let mid = Vector3::new(
            (f64::from(hull_at.x) - 0.5 * step[0]) as f32,
            (f64::from(hull_at.y) - 0.5 * step[1]) as f32,
            (f64::from(hull_at.z) - 0.5 * step[2]) as f32,
        );
        let owner_body = w.rows.body_ids[j];
        each_near(mines, mobile, w.origin, mid, radius + widest + half, |i| {
            if out.fired[i] != 0 {
                return;
            }
            let spec = &specs[mines.kind[i] as usize];
            let at = world_of(mines, w.origin, i);
            // A touch: any side's hull whose body reaches the mine's, along this tick's move.
            let grace = mines.owner[i] != 0 && mines.owner[i] == owner_body && w.now_s - mines.born_s[i] < OWN_GRACE_S;
            let touched = if grace {
                false
            } else if radius <= FIGHTER_RADIUS_MAX_M {
                let reach = spec.body_m + radius;
                segment_point_dist_sq(hull_at, step, at) <= reach * reach
            } else {
                hull_gap(w.rows, j, at, spec.body_m + 1.0) <= spec.body_m
            };
            if touched {
                flag(out, i, CAUSE_TOUCH);
                return;
            }
            if mines.state[i] != ARMED || mines.safe[i] || i % CHECK_TICKS as usize != phase {
                return;
            }
            if (spec.capitals_only && !capital) || !w.relations.hostile(mines.faction_ix[i], faction) {
                return;
            }
            let near = if radius <= FIGHTER_RADIUS_MAX_M {
                ((f64::from(dist_sq(hull_at, at))).sqrt() - radius).max(0.0)
            } else {
                hull_gap(w.rows, j, at, spec.trigger_m + 1.0)
            };
            if near <= spec.trigger_m {
                flag(out, i, CAUSE_TRIGGER);
            }
        });
    }
}

/// The mines in play whose body a blast of `radius_m` at World point `centre` reaches, ascending.
pub fn in_blast(mines: &Mines, specs: &[Spec; KINDS], origin: Vector3, centre: Vector3, radius_m: f64, out: &mut Vec<u32>) {
    let first = out.len();
    let reach = radius_m + specs.iter().map(|s| s.body_m).fold(0.0, f64::max);
    let mut mobile = Vec::new();
    mobile_slots(mines, &mut mobile);
    each_near(mines, &mobile, origin, centre, reach, |i| {
        let r = radius_m + specs[mines.kind[i] as usize].body_m;
        if f64::from(dist_sq(centre, world_of(mines, origin, i))) <= r * r {
            out.push(i as u32);
        }
    });
    out[first..].sort_unstable();
}

/// The mines a viewer of faction `viewer` sees on its radar from World point `from`: every mine within `range_m` that is not
/// hostile to it (its own and its friends', always) and every hostile one within its kind's radar range. Appends slots to `out` in ascending order.
pub fn radar(mines: &Mines, specs: &[Spec; KINDS], w: &World, from: Vector3, viewer: u32, range_m: f64, out: &mut Vec<u32>) {
    for i in 0..mines.len() {
        if !mines.alive[i] {
            continue;
        }
        let d = f64::from(length(sub(world_of(mines, w.origin, i), from)));
        let own = !w.relations.hostile(viewer, mines.faction_ix[i]);
        let reach = if own { range_m } else { range_m.min(specs[mines.kind[i] as usize].radar_m) };
        if d <= reach {
            out.push(i as u32);
        }
    }
}

#[cfg(test)]
mod tests;
