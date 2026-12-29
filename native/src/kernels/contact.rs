//! The contact scan's queries over one tick's rows (`ScsContactField`).
use std::cmp::Ordering;
use std::collections::HashSet;

use godot::builtin::Vector3;

use crate::rows::seen_ix;
use crate::v3::{dist_sq, dot, length, length_squared, sub};

// The closest-approach test of incoming fire, as `ContactScan` defines it.
const INCOMING_MISS_M: f64 = 15.0;
const INCOMING_HORIZON_S: f64 = 2.0;
// Grid queries pad their box so a body the 32-bit range test accepts is never in an unvisited cell.
const PAD_REL: f64 = 1e-6;
const PAD_M: f64 = 1.0;

/// One tick's scan as the queries read it: columns in scan order, bolts in group order.
pub struct View<'a> {
    pub body_ids: &'a [i64],
    pub positions: &'a [Vector3],
    pub body_faction: &'a [u32],
    // The disguise flags per body (empty for none) and the asking ship's faction index: a ship sees a disguised body as
    // the faction it broadcasts unless it is that body's own side.
    pub body_flags: &'a [u32],
    pub observer: u32,
    pub is_ship: &'a [bool],
    pub reach: &'a [f64],
    pub is_static: &'a [bool],
    pub is_mine: &'a [bool],
    pub radii: &'a [f64],
    pub bolt_positions: &'a [Vector3],
    pub bolt_velocities: &'a [Vector3],
    pub bolt_faction: &'a [u32],
    pub bolt_shooters: &'a [i64],
    /// The bodies the asking ship leaves alone (`Rows::spared_by`): none of them is its nearest hostile.
    pub spared: Option<&'a HashSet<i64>>,
}

impl View<'_> {
    /// Body `j`'s faction index as the asking ship perceives it (`rows::seen_ix`).
    pub fn seen_faction(&self, j: usize) -> u32 {
        seen_ix(self.body_flags.get(j).copied().unwrap_or(0), self.body_faction[j], self.observer)
    }
}

/// The grid over the scan: built once per rows version and only read by the queries, so every worker shares it
///.
#[derive(Default)]
pub struct Grid {
    pub max_static_radius: f64,
    pub cell_m: f64,
    // Bodies sorted by grid cell, then by scan index.
    pub cells: Vec<((i32, i32, i32), u32)>,
}

/// The scratch one query fills: one per worker, never shared.
#[derive(Default)]
pub struct Query {
    pub visited: i64,
    pub candidates: Vec<u32>,
    pub in_range: Vec<(f32, u32)>,
    pub in_reach: Vec<(f64, u32)>,
    pub ranked: Vec<(f32, u32)>,
}

/// What a query works with: the shared grid and its caller's own scratch.
pub struct Work<'a> {
    pub grid: &'a Grid,
    pub query: &'a mut Query,
}

/// Every body by its grid cell, sorted by cell then by scan index, into the caller's list (no allocation once it has
/// grown).
pub fn sorted_cells_into(
    positions: &[Vector3],
    cell_m: f64,
    cells: &mut Vec<((i32, i32, i32), u32)>,
) {
    cells.clear();
    cells.extend(positions.iter().enumerate().map(|(i, p)| {
        let key = (
            cell_of(f64::from(p.x), cell_m),
            cell_of(f64::from(p.y), cell_m),
            cell_of(f64::from(p.z), cell_m),
        );
        (key, i as u32)
    }));
    cells.sort_unstable();
}

/// `ContactScan.contacts_for`: the bodies within `range` of `at`, not `own_body_id`, in scan order.
pub fn contacts(
    view: &View,
    work: &mut Work<'_>,
    own_body_id: i64,
    at: Vector3,
    range: f64,
) -> Vec<i32> {
    let mut out = Vec::new();
    contacts_into(view, work, own_body_id, at, range, &mut out);
    out
}

/// `contacts` into the caller's list (no allocation per call).
pub fn contacts_into(
    view: &View,
    work: &mut Work<'_>,
    own_body_id: i64,
    at: Vector3,
    range: f64,
    out: &mut Vec<i32>,
) {
    let range_sq = range * range;
    gather(view, work, own_body_id, at, range, |_, d_sq| {
        f64::from(d_sq) <= range_sq
    });
    out.clear();
    out.extend(work.query.in_range.iter().map(|&(_, i)| i as i32));
}

/// `ContactScan.nearest_for` before its keeper: with `k` or fewer in range (or `k` 0 or less), all of them in scan
/// order; otherwise the nearest `k` (equal ranges to the earlier body) plus the nearest hostile ship, then -1 to say
/// the cut left something out. `hostile` flags the factions hostile to the asking one, in faction-table order.
pub fn nearest(
    view: &View,
    work: &mut Work<'_>,
    hostile: Option<&[bool]>,
    own_body_id: i64,
    at: Vector3,
    k: i64,
    range: f64,
) -> Vec<i32> {
    let mut out = Vec::new();
    nearest_into(view, work, hostile, own_body_id, at, k, range, &mut out);
    out
}

/// `nearest` into the caller's list (no allocation per call).
pub fn nearest_into(
    view: &View,
    work: &mut Work<'_>,
    hostile: Option<&[bool]>,
    own_body_id: i64,
    at: Vector3,
    k: i64,
    range: f64,
    out: &mut Vec<i32>,
) {
    let range_sq = range * range;
    // GDScript's nearest loop skips only what is beyond the range, so its test is "not greater".
    gather(view, work, own_body_id, at, range, |_, d_sq| {
        f64::from(d_sq).partial_cmp(&range_sq) != Some(Ordering::Greater)
    });
    rank_nearest(view, work.query, hostile, k, out);
}

/// `nearest_into` over `candidates` (row indices in scan order, a superset of the bodies in range) instead of the
/// grid's cells (the brains walk the ships' rows directly when the sensor range spans most of
/// the battle, which spares sorting the cells' candidates); the same answer.
#[allow(clippy::too_many_arguments)]
pub fn nearest_among(
    view: &View,
    query: &mut Query,
    candidates: &[u32],
    hostile: Option<&[bool]>,
    own_body_id: i64,
    at: Vector3,
    k: i64,
    range: f64,
    out: &mut Vec<i32>,
) {
    let range_sq = range * range;
    query.in_range.clear();
    for &i in candidates {
        let j = i as usize;
        if view.is_static[j] {
            continue;
        }
        let d_sq = dist_sq(view.positions[j], at);
        if f64::from(d_sq).partial_cmp(&range_sq) != Some(Ordering::Greater)
            && view.body_ids[j] != own_body_id
        {
            query.in_range.push((d_sq, i));
        }
    }
    query.visited = candidates.len() as i64;
    rank_nearest(view, query, hostile, k, out);
}

// The nearest `k` of the query's bodies in range, as `nearest_into` describes them.
fn rank_nearest(
    view: &View,
    query: &mut Query,
    hostile: Option<&[bool]>,
    k: i64,
    out: &mut Vec<i32>,
) {
    out.clear();
    let in_range = &query.in_range;
    // k of 0 or less means no cut: every contact in range, as `ContactScan.nearest_for` defines it.
    if k <= 0 || in_range.len() <= k as usize {
        out.extend(in_range.iter().map(|&(_, i)| i as i32));
        return;
    }
    let mut nearest_hostile: Option<(f32, u32)> = None;
    for &(d_sq, i) in in_range {
        let j = i as usize;
        let is_hostile =
            view.is_ship[j] && hostile.is_some_and(|row| flagged(row, view.seen_faction(j))) && !view.spared.is_some_and(|s| s.contains(&view.body_ids[j]));
        if is_hostile && nearest_hostile.is_none_or(|(best, _)| d_sq < best) {
            nearest_hostile = Some((d_sq, i));
        }
    }
    // Ranked by range, then by scan index (in_range is in scan order, so a stable sort keeps that).
    let k = k as usize;
    query.ranked.clear();
    query.ranked.extend_from_slice(&query.in_range);
    query
        .ranked
        .select_nth_unstable_by(k - 1, |a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    out.extend(query.ranked[..k].iter().map(|&(_, i)| i as i32));
    if let Some((_, h)) = nearest_hostile
        && !out.contains(&(h as i32))
    {
        out.push(h as i32);
    }
    out.push(-1);
}

/// `ContactScan.statics_for`: the rocks and mines whose surface is within `range` of `at`, not `own_body_id`; with
/// `k` or fewer, all of them, otherwise the `k` nearest by surface distance (equal ones to the earlier row); in scan
/// order. A mine counts only when `friendly` holds its faction; with no row, none do.
pub fn statics(
    view: &View,
    work: &mut Work<'_>,
    friendly: &[bool],
    own_body_id: i64,
    at: Vector3,
    k: i64,
    range: f64,
) -> Vec<i32> {
    let mut out = Vec::new();
    statics_into(view, work, friendly, own_body_id, at, k, range, &mut out);
    out
}

/// `statics` into the caller's list (no allocation per call).
pub fn statics_into(
    view: &View,
    work: &mut Work<'_>,
    friendly: &[bool],
    own_body_id: i64,
    at: Vector3,
    k: i64,
    range: f64,
    out: &mut Vec<i32>,
) {
    out.clear();
    if k <= 0 {
        return;
    }
    let reach = range.abs();
    work.query.in_reach.clear();
    let pad = reach + work.grid.max_static_radius;
    collect_candidates(view, work, at, pad, reach.is_finite());
    for &i in &work.query.candidates {
        let j = i as usize;
        if !view.is_static[j] || view.body_ids[j] == own_body_id {
            continue;
        }
        if view.is_mine[j] && !flagged(friendly, view.body_faction[j]) {
            continue; // another side's mine: unknown to this one
        }
        // `position.distance_to(at) - radius`, with GDScript's 32-bit length.
        let surface = f64::from(length(sub(at, view.positions[j]))) - view.radii[j];
        if surface <= reach {
            work.query.in_reach.push((surface, i));
        }
    }
    let k = k as usize;
    if work.query.in_reach.len() > k {
        work.query
            .in_reach
            .select_nth_unstable_by(k - 1, |a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
        work.query.in_reach.truncate(k);
        work.query.in_reach.sort_unstable_by_key(|e| e.1);
    }
    out.extend(work.query.in_reach.iter().map(|&(_, i)| i as i32));
}

/// `ContactScan.broadcasts_for`: the bodies beyond `near` and within their own reach, not `own_body_id`, in scan order.
pub fn broadcasts(view: &View, own_body_id: i64, at: Vector3, near: f64) -> Vec<i32> {
    let mut out = Vec::new();
    broadcasts_into(view, own_body_id, at, near, &mut out);
    out
}

/// `broadcasts` into the caller's list (no allocation per call).
pub fn broadcasts_into(
    view: &View,
    own_body_id: i64,
    at: Vector3,
    near: f64,
    out: &mut Vec<i32>,
) {
    out.clear();
    for i in 0..view.positions.len() {
        if broadcast_one(view, i, own_body_id, at, near) {
            out.push(i as i32);
        }
    }
}

/// `broadcasts_into` over the rows `broadcasters` (in row order: the rows with a reach, listed once per tick), the
/// same list since a row without a reach is never heard.
pub fn broadcasts_among(
    view: &View,
    broadcasters: &[u32],
    own_body_id: i64,
    at: Vector3,
    near: f64,
    out: &mut Vec<i32>,
) {
    out.clear();
    for &i in broadcasters {
        if broadcast_one(view, i as usize, own_body_id, at, near) {
            out.push(i as i32);
        }
    }
}

// Whether row `i` is heard from `at`: beyond `near`, within its own reach, not the ship's own body.
fn broadcast_one(view: &View, i: usize, own_body_id: i64, at: Vector3, near: f64) -> bool {
    if view.body_ids[i] == own_body_id {
        return false;
    }
    let d_sq = f64::from(dist_sq(view.positions[i], at));
    let reach = view.reach.get(i).copied().unwrap_or(0.0);
    d_sq > near * near && d_sq <= reach * reach
}

/// `ContactScan.incoming_fire`: hostile bolts, not this ship's own, that pass within 15 m in the next 2 s.
pub fn incoming(
    view: &View,
    hostile: &[bool],
    own_body_id: i64,
    at: Vector3,
    velocity: Vector3,
) -> i64 {
    (0..view.bolt_positions.len())
        .filter(|&i| incoming_one(view, i, hostile, own_body_id, at, velocity))
        .count() as i64
}

/// Whether bolt `i` counts as incoming fire for a ship at `at` moving at `velocity` (one bolt of `incoming`).
pub fn incoming_one(
    view: &View,
    i: usize,
    hostile: &[bool],
    own_body_id: i64,
    at: Vector3,
    velocity: Vector3,
) -> bool {
    if !flagged(hostile, view.bolt_faction[i]) || view.bolt_shooters[i] == own_body_id {
        return false;
    }
    let rel_pos = sub(view.bolt_positions[i], at);
    let rel_vel = sub(view.bolt_velocities[i], velocity);
    let reach = f64::from(length(rel_vel)) * INCOMING_HORIZON_S + INCOMING_MISS_M + 1.0;
    if f64::from(length_squared(rel_pos)) > reach * reach {
        return false;
    }
    closest_approach(rel_pos, rel_vel, INCOMING_HORIZON_S) < INCOMING_MISS_M
}

/// The shooter (a body id) of a bolt of any side, not `own_body_id`'s, that passes within `miss_m` of a ship at `at`
/// in the incoming-fire horizon (a civilian is frightened by fire that comes close, whoever fires it); the
/// earliest bolt row among them, 0 for none. Walks the bolts near enough through the grid of their cells, as
/// `incoming_near` does.
#[allow(clippy::too_many_arguments)]
pub fn close_fire_from(
    view: &View,
    own_body_id: i64,
    at: Vector3,
    velocity: Vector3,
    miss_m: f64,
    bolt_cells: &[((i32, i32, i32), u32)],
    cell_m: f64,
    reach_max: f64,
    candidates: &mut Vec<u32>,
) -> i64 {
    candidates.clear();
    let pad = reach_max * (1.0 + PAD_REL) + PAD_M;
    let lo = |v: f32| cell_of(f64::from(v) - pad, cell_m);
    let hi = |v: f32| cell_of(f64::from(v) + pad, cell_m);
    let (lx, ly, lz) = (lo(at.x), lo(at.y), lo(at.z));
    let (hx, hy, hz) = (hi(at.x), hi(at.y), hi(at.z));
    let span = |l: i32, h: i32| i64::from(h) - i64::from(l) + 1;
    let columns = span(lx, hx).checked_mul(span(ly, hy));
    if cell_m > 0.0 && reach_max.is_finite() && columns.is_some_and(|c| c <= bolt_cells.len() as i64) {
        for cx in lx..=hx {
            for cy in ly..=hy {
                let start = bolt_cells.partition_point(|e| e.0 < (cx, cy, lz));
                let end = bolt_cells.partition_point(|e| e.0 <= (cx, cy, hz));
                candidates.extend(bolt_cells[start..end].iter().map(|e| e.1));
            }
        }
    } else {
        candidates.extend(0..view.bolt_positions.len() as u32);
    }
    let mut first: Option<u32> = None;
    for &i in candidates.iter() {
        let b = i as usize;
        let shooter = view.bolt_shooters[b];
        if shooter == own_body_id || shooter == 0 || first.is_some_and(|f| f <= i) {
            continue;
        }
        let rel_pos = sub(view.bolt_positions[b], at);
        let rel_vel = sub(view.bolt_velocities[b], velocity);
        let reach = f64::from(length(rel_vel)) * INCOMING_HORIZON_S + miss_m + 1.0;
        if f64::from(length_squared(rel_pos)) <= reach * reach
            && closest_approach(rel_pos, rel_vel, INCOMING_HORIZON_S) < miss_m
        {
            first = Some(i);
        }
    }
    first.map_or(0, |i| view.bolt_shooters[i as usize])
}

/// `incoming` over the bolts a grid of their cells (`sorted_cells_into`) puts within `reach_max` of `at`: the same count
/// when no bolt can be incoming from farther than `reach_max` (the caller bounds it by the fastest bolt plus the
/// ship's own speed, times the horizon, plus the miss distance). `candidates` is the caller's scratch.
pub fn incoming_near(
    view: &View,
    hostile: &[bool],
    own_body_id: i64,
    at: Vector3,
    velocity: Vector3,
    bolt_cells: &[((i32, i32, i32), u32)],
    cell_m: f64,
    reach_max: f64,
    candidates: &mut Vec<u32>,
) -> i64 {
    candidates.clear();
    let pad = reach_max * (1.0 + PAD_REL) + PAD_M;
    let lo = |v: f32| cell_of(f64::from(v) - pad, cell_m);
    let hi = |v: f32| cell_of(f64::from(v) + pad, cell_m);
    let (lx, ly, lz) = (lo(at.x), lo(at.y), lo(at.z));
    let (hx, hy, hz) = (hi(at.x), hi(at.y), hi(at.z));
    let span = |l: i32, h: i32| i64::from(h) - i64::from(l) + 1;
    let columns = span(lx, hx).checked_mul(span(ly, hy));
    let grid_usable = cell_m > 0.0
        && reach_max.is_finite()
        && columns.is_some_and(|c| c <= bolt_cells.len() as i64);
    if grid_usable {
        for cx in lx..=hx {
            for cy in ly..=hy {
                let start = bolt_cells.partition_point(|e| e.0 < (cx, cy, lz));
                let end = bolt_cells.partition_point(|e| e.0 <= (cx, cy, hz));
                candidates.extend(bolt_cells[start..end].iter().map(|e| e.1));
            }
        }
    } else {
        candidates.extend(0..view.bolt_positions.len() as u32);
    }
    candidates
        .iter()
        .filter(|&&i| incoming_one(view, i as usize, hostile, own_body_id, at, velocity))
        .count() as i64
}

/// The shooter (a body id) of the earliest bolt `incoming_near` counted, a hit or a near miss to come; 0 for none.
/// `candidates` are the ones it left.
pub fn incoming_from(view: &View, hostile: &[bool], own_body_id: i64, at: Vector3, velocity: Vector3, candidates: &[u32]) -> i64 {
    candidates
        .iter()
        .filter(|&&i| view.bolt_shooters[i as usize] != 0 && incoming_one(view, i as usize, hostile, own_body_id, at, velocity))
        .min()
        .map_or(0, |&i| view.bolt_shooters[i as usize])
}

// Fills `in_range` with the bodies near `at` that `accept` takes by squared distance, but not `own_body_id` and never
// a rock or mine, in scan order.
fn gather(
    view: &View,
    work: &mut Work<'_>,
    own_body_id: i64,
    at: Vector3,
    range: f64,
    accept: impl Fn(usize, f32) -> bool,
) {
    work.query.in_range.clear();
    collect_candidates(view, work, at, range.abs(), range.is_finite());
    for &i in &work.query.candidates {
        let j = i as usize;
        if view.is_static[j] {
            continue;
        }
        let d_sq = dist_sq(view.positions[j], at);
        if accept(j, d_sq) && view.body_ids[j] != own_body_id {
            work.query.in_range.push((d_sq, i));
        }
    }
}

// Fills `candidates` with the bodies in the grid cells within `reach` of `at`, in scan order, or every body when
// that box would hold more cells than bodies. Counts them as the latest query's visits.
fn collect_candidates(view: &View, work: &mut Work<'_>, at: Vector3, reach: f64, finite: bool) {
    work.query.candidates.clear();
    let pad = reach * (1.0 + PAD_REL) + PAD_M;
    let cell_m = work.grid.cell_m;
    let lo = |v: f32| cell_of(f64::from(v) - pad, cell_m);
    let hi = |v: f32| cell_of(f64::from(v) + pad, cell_m);
    let (lx, ly, lz) = (lo(at.x), lo(at.y), lo(at.z));
    let (hx, hy, hz) = (hi(at.x), hi(at.y), hi(at.z));
    // A huge range saturates the cell indices, so the box can hold more cells than a 64-bit count: too many to walk.
    let span = |l: i32, h: i32| i64::from(h) - i64::from(l) + 1;
    let columns = span(lx, hx).checked_mul(span(ly, hy));
    let grid_usable =
        cell_m > 0.0 && finite && columns.is_some_and(|c| c <= work.grid.cells.len() as i64);
    if grid_usable {
        let cells = &work.grid.cells;
        let candidates = &mut work.query.candidates;
        for cx in lx..=hx {
            for cy in ly..=hy {
                let start = cells.partition_point(|e| e.0 < (cx, cy, lz));
                let end = cells.partition_point(|e| e.0 <= (cx, cy, hz));
                candidates.extend(cells[start..end].iter().map(|e| e.1));
            }
        }
        candidates.sort_unstable();
    } else {
        work.query.candidates.extend(0..view.positions.len() as u32);
    }
    work.query.visited = work.query.candidates.len() as i64;
}

// Whether faction `index` is flagged in `row` (hostile, or friendly for a friendly row); a row too short says no.
fn flagged(row: &[bool], index: u32) -> bool {
    row.get(index as usize).copied().unwrap_or(false)
}

// The grid cell holding coordinate `v`.
fn cell_of(v: f64, cell_m: f64) -> i32 {
    if cell_m > 0.0 {
        (v / cell_m).floor() as i32
    } else {
        0
    }
}

// `AvoidanceMath.closest_approach`: 64-bit scalars around 32-bit vectors, as GDScript evaluates it.
fn closest_approach(rel_pos: Vector3, rel_vel: Vector3, horizon_s: f64) -> f64 {
    let speed_sq = f64::from(length_squared(rel_vel));
    if speed_sq < 1e-12 {
        return f64::from(length(rel_pos));
    }
    let raw = -f64::from(dot(rel_pos, rel_vel)) / speed_sq;
    let t = if raw < 0.0 {
        0.0
    } else if raw > horizon_s {
        horizon_s
    } else {
        raw
    };
    // A Vector3 times a float rounds the float to 32 bits first.
    let t32 = t as f32;
    let at = Vector3::new(
        rel_pos.x + rel_vel.x * t32,
        rel_pos.y + rel_vel.y * t32,
        rel_pos.z + rel_vel.z * t32,
    );
    f64::from(length(at))
}

/// Completes the sorted list `contacts` (row indices): of a big hull with one part among them all parts are, however far off the others'
/// middles stand, so that nobody plans a way round half a station. `carried` names each part's row and the ship's it rides on.
pub fn see_whole_hulls(carried: &[(u32, u32)], contacts: &mut Vec<i32>) {
    let mut follow = |known: u32, other: u32| {
        if contacts.binary_search(&(known as i32)).is_ok()
            && let Err(at) = contacts.binary_search(&(other as i32))
        {
            contacts.insert(at, other as i32);
        }
    };
    carried.iter().for_each(|&(part, whole)| follow(part, whole));
    carried.iter().for_each(|&(part, whole)| follow(whole, part));
}
