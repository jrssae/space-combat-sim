// A capital's target (D12.10, Q17): the hostile warship in sensor range that best repays its heavy weapons, by threat
// times value over the time it takes to kill (getting there included), weighed by the faction's doctrine; the part of it
// to aim at is `aim`'s. A ship of a people that hunts (`CapitalSpec::hunts_m`) goes for the nearest other craft close to it while no
// warship fights it.
use godot::builtin::Vector3;

use crate::rows::{FLAG_DISABLED, FLAG_HULK, Rows};
use crate::station_target::{self, is_station, place};
use crate::v3::{length, scale, sub};

use super::aim::{aim, aim_at_kind, solid_middle};
use super::{CapitalJob, CapitalSpec, KIND_CAPITAL, Memory, PART_NONE, Status, Tuning, ignored, is_piece, is_warship_row, range_sq};

// `BodyKind.SHIP`: a fighter or other small craft.
const KIND_SHIP: u8 = 0;

// A hull the brain has no entry for (a station, a stand-in): its threat in dps, its worth and hull points per metre of
// radius.
const UNKNOWN_DPS: f64 = 50.0;
const UNKNOWN_VALUE_PER_M: f64 = 1.0 / 150.0;
const UNKNOWN_HP_PER_M: f64 = 100.0;
// A disabled or drifting hull is worth only this share of a live one (it fights no more).
const DISABLED_SHARE: f64 = 0.05;

/// The target a think picked: its body and row, how far it is, and the point to aim at in its frame (none: its centre).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pick {
    pub body: i64,
    pub row: usize,
    pub range_m: f64,
    pub aim: Option<Vector3>,
    /// Where its bow goes for guns locked ahead: the part it was ordered onto, else solid hull near the middle (none: its centre).
    pub bow: Option<Vector3>,
}

/// The best hostile warship for capital `spec` at row `r`, or none; it leaves a liner alone (`Rows::spares`).
pub fn choose<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    spec: &CapitalSpec,
    memory: &Memory,
    rows: &Rows,
    row_of: &F,
    r: usize,
    own_ix: u32,
) -> Option<Pick> {
    let t = &job.tuning;
    let sensor_sq = (t.sensor_m * t.sensor_m) as f32;
    let own_dps = spec.dps().max(1.0);
    let main_range = spec.main_range_m();
    let mut best: Option<(f64, Pick)> = None;
    // The best of the warships whose fire hit it lately.
    let mut foe: Option<(f64, Pick)> = None;
    for j in 0..rows.positions.len() {
        if j == r || ignored(rows, j) || rows.is_part_of(j, spec.body) || !is_warship_row(rows, j) {
            continue;
        }
        if !job.hostile(rows, own_ix, j) || rows.spares(r, j) || range_sq(rows, r, j) > sensor_sq {
            continue;
        }
        // A rotor's row stands in for its hull's (both are rows); the hull's own row is the target.
        if row_of(rows.body_ids[j]) != j as i64 {
            continue;
        }
        let station = is_station(rows, j);
        // A station is as near as its skin.
        let range_m = if station {
            station_target::skin(rows, j, rows.positions[r]).map_or(0.0, |(_, d)| d)
        } else {
            f64::from(length(sub(rows.positions[j], rows.positions[r])))
        };
        let other = job.entry_of(rows.body_ids[j]);
        let (threat, value, hull_max) = match other {
            Some(o) => (o.spec.dps(), o.spec.value, o.spec.hull_max),
            None => (UNKNOWN_DPS, rows.radii[j] * UNKNOWN_VALUE_PER_M, rows.radii[j] * UNKNOWN_HP_PER_M),
        };
        let hp_left = rows.hull_fraction[j].max(0.0) * hull_max.max(1.0);
        let travel_s = (range_m - main_range).max(0.0) / t.approach_mps.max(1.0);
        let ttk = (hp_left / own_dps + travel_s).max(1.0);
        let mut score = libm::pow(threat + 1.0, spec.doctrine.threat_w) * libm::pow(value.max(0.01), spec.doctrine.value_w) / ttk;
        if rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0 {
            score *= DISABLED_SHARE;
        }
        if rows.body_ids[j] == memory.target {
            score *= t.keep_bonus;
        }
        let pick = Pick { body: rows.body_ids[j], row: j, range_m, aim: None, bow: None };
        if best.is_none_or(|(b, _)| score > b) {
            best = Some((score, pick));
        }
        let fights_it = !station && rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) == 0 && job.struck_by.contains(&(spec.body, pick.body));
        if fights_it && foe.is_none_or(|(b, _)| score > b) {
            foe = Some((score, pick));
        }
    }
    let mut best = best.map(|(_, pick)| pick);
    // A station can wait: a warship that fights it comes first.
    if let Some((_, foe)) = foe.filter(|_| best.is_some_and(|p| is_station(rows, p.row))) {
        best = Some(foe);
    }
    // So can a wreck, for one that hunts.
    if best.is_none_or(|p| is_station(rows, p.row) || rows.flags[p.row] & (FLAG_DISABLED | FLAG_HULK) != 0) {
        best = close_craft(job, spec, memory, rows, row_of, r, own_ix).or(best);
    }
    let mut pick = best?;
    at_station(job, spec, memory, rows, r, &mut pick);
    if let Some(other) = job.entry_of(pick.body) {
        pick.aim = aim(spec, &other.spec, other.memory.state, rows, r, pick.row, t.outgunned_ratio);
        pick.bow = solid_middle(&other.spec);
    }
    Some(pick)
}

// The nearest craft of any kind not on the side of capital `spec` within its `hunts_m` (by its skin), warships left out: they are
// `choose`'s. The one it is after stays it until another is clearly nearer.
fn close_craft<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    spec: &CapitalSpec,
    memory: &Memory,
    rows: &Rows,
    row_of: &F,
    r: usize,
    own_ix: u32,
) -> Option<Pick> {
    let mut best: Option<(f64, Pick)> = None;
    for j in 0..if spec.hunts_m > 0.0 { rows.positions.len() } else { 0 } {
        let body = rows.body_ids[j];
        if !matches!(rows.kinds.get(j).copied(), Some(KIND_SHIP | KIND_CAPITAL))
            || is_warship_row(rows, j)
            || is_piece(rows, j)
            || rows.is_mine[j]
            || rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0
            || !attackable(job, spec, rows, r, j, own_ix)
            || row_of(body) != j as i64
        {
            continue;
        }
        let range_m = f64::from(length(sub(rows.positions[j], rows.positions[r])));
        let off = range_m - rows.radii[j];
        let near = if body == memory.target { off / job.tuning.keep_bonus.max(1.0) } else { off };
        if off <= spec.hunts_m && best.is_none_or(|(b, _)| near < b) {
            best = Some((near, Pick { body, row: j, range_m, aim: None, bow: None }));
        }
    }
    best.map(|(_, pick)| pick)
}

/// The velocity of its target on row `j` that a captain goes along with (the rows' frame): all of a big ship's, of a small one's no more
/// than its own pace in a fight, or it would race after every fighter.
pub fn drift(rows: &Rows, j: usize, t: &Tuning) -> Vector3 {
    let v = rows.velocities[j];
    let mps = f64::from(length(v));
    if rows.kinds.get(j).copied() != Some(KIND_SHIP) || mps <= t.approach_mps { v } else { scale(v, (t.approach_mps / mps) as f32) }
}

/// The target the player's orders name for capital `spec` at row `r` (M10-T77, Q101), whatever its range or kind, while it is in
/// the rows, alive and hostile to the ship as it sees it; its aim the ordered kind of part when one stands, else the brain's
/// own. Told to attack with no such target, the hostile nearest to itself. None without an order (the brain picks its own).
pub fn ordered<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    spec: &CapitalSpec,
    status: &Status,
    memory: &Memory,
    rows: &Rows,
    row_of: &F,
    r: usize,
    own_ix: u32,
) -> Option<Pick> {
    let named = usize::try_from(row_of(status.ordered))
        .ok()
        .filter(|&j| status.ordered != 0 && j < rows.positions.len() && attackable(job, spec, rows, r, j, own_ix));
    let j = match named {
        Some(j) => j,
        None if status.ordered_attack => nearest_hostile(job, spec, rows, row_of, r, own_ix)?,
        None => return None,
    };
    let body = rows.body_ids[j];
    let mut pick = Pick {
        body,
        row: j,
        range_m: f64::from(length(sub(rows.positions[j], rows.positions[r]))),
        aim: None,
        bow: None,
    };
    at_station(job, spec, memory, rows, r, &mut pick);
    if let Some(other) = job.entry_of(body) {
        let wanted = if named.is_some() && status.ordered_part != PART_NONE {
            aim_at_kind(spec, &other.spec, status.ordered_part, rows, r, j)
        } else {
            None
        };
        pick.bow = wanted.or_else(|| solid_middle(&other.spec));
        pick.aim = wanted.or_else(|| aim(spec, &other.spec, other.memory.state, rows, r, j, job.tuning.outgunned_ratio));
    }
    Some(pick)
}

// Where on a station that is `pick` capital `spec` at row `r` aims (`station_target::aim`), its bow too; it fights from off that point.
fn at_station(job: &CapitalJob, spec: &CapitalSpec, memory: &Memory, rows: &Rows, r: usize, pick: &mut Pick) {
    if !is_station(rows, pick.row) {
        return;
    }
    let was = memory.aim.filter(|_| memory.target == pick.body);
    let hit = job.struck_by.contains(&(spec.body, pick.body));
    pick.aim = station_target::aim(rows, pick.row, rows.positions[r], spec.body, was, hit, &job.guns);
    pick.bow = pick.aim;
    pick.range_m = f64::from(length(sub(place(rows, pick.row, pick.aim), rows.positions[r])));
}

// Whether row `j` is a live hostile body capital `spec` at row `r` may be sent at.
fn attackable(job: &CapitalJob, spec: &CapitalSpec, rows: &Rows, r: usize, j: usize, own_ix: u32) -> bool {
    j != r && !ignored(rows, j) && !rows.is_part_of(j, spec.body) && job.hostile(rows, own_ix, j)
}

// The hostile ship or warship nearest to capital row `r` (no civilian, mine or rotating section), at any range.
fn nearest_hostile<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    spec: &CapitalSpec,
    rows: &Rows,
    row_of: &F,
    r: usize,
    own_ix: u32,
) -> Option<usize> {
    let mut best: Option<(f32, usize)> = None;
    for j in 0..rows.positions.len() {
        if !attackable(job, spec, rows, r, j, own_ix) || rows.is_civilian(j) || rows.spares(r, j) || rows.is_mine[j] || is_piece(rows, j) {
            continue;
        }
        if !(is_warship_row(rows, j) || rows.kinds.get(j).copied() == Some(KIND_SHIP)) || row_of(rows.body_ids[j]) != j as i64 {
            continue;
        }
        let d = range_sq(rows, r, j);
        if best.is_none_or(|(b, _)| d < b) {
            best = Some((d, j));
        }
    }
    best.map(|(_, j)| j)
}
