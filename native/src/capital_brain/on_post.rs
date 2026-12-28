// A captain on a post (`capital_helm::post`): the hull never leaves its place, so it does not close, circle, make room, run or jump. It
// picks its target as any warship does and turns to face it, its whole hull with it, so its guns' tilt is always near its middle.
use godot::builtin::{Basis, Vector3};

use crate::capital_helm::post::Post;
use crate::rows::{FLAG_DISABLED, FLAG_HULK, Rows};
use crate::station_target::place;
use crate::v3::{add, col_b, col_c, cross, dot, length, neg, normalized, scale, sub, xform};

use super::targets::Pick;
use super::{Answer, CapitalJob, Course, Entry, KIND_CAPITAL, Memory, STATE_ENGAGE, STATE_IDLE, attitude, ignored, is_warship_row, order_events, threat_events};

// `BodyKind.SHIP`: a fighter or other small craft.
const KIND_SHIP: u8 = 0;
/// It turns onto a craft this share of its guns' reach off already.
const READY_SHARE: f64 = 1.3;
/// A target nearer than this to straight above or below (cosine) leaves the hull's roll as it is.
const POLE_COS: f32 = 0.95;
/// A hull rolls for its launchers while its bow is further than this off its target (cosine).
const ROLLS_COS: f32 = 0.94;

/// The rest of the think of entry `e` at row `r`, which keeps `post`: `pick` is the warship it would fight.
#[allow(clippy::too_many_arguments)]
pub(super) fn think<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    e: &Entry,
    post: &Post,
    rows: &Rows,
    row_of: &F,
    r: usize,
    pick: Option<Pick>,
    mut memory: Memory,
    mut answer: Answer,
) -> Answer {
    let ready_m = READY_SHARE * e.spec.main_range_m();
    let in_reach = pick.is_some_and(|p| answer.ordered || p.range_m <= ready_m);
    let craft = if in_reach { None } else { nearest_craft(job, e, rows, row_of, r, ready_m) };
    let to = match (craft, pick) {
        (Some(j), _) => {
            // Its guns take the craft near it by themselves, each time the best one.
            (memory.target, memory.aim) = (rows.body_ids[j], None);
            Some(rows.positions[j])
        }
        (None, Some(p)) => Some(place(rows, p.row, memory.aim)),
        (None, None) => None,
    };
    memory.state = if to.is_some() { STATE_ENGAGE } else { STATE_IDLE };
    let (heading, up) = match to {
        Some(at) => facing(post, &rows.bases[r], sub(at, rows.positions[r])),
        None => (post.heading, post.up),
    };
    answer.helm = Some(Course { heading, velocity: e.helm.velocity, up, steady: false });
    (answer.order, answer.order_aim) = if craft.is_some() { (0, None) } else { (memory.target, memory.aim) };
    answer.events |= order_events(&e.memory, &memory) | threat_events(&e.memory, &memory);
    answer.memory = memory;
    answer
}

/// How the hull lies to face `to` (World, off its middle): its bow on it, its top as near its own as that leaves. One whose launchers turn
/// about a line through it rolls instead, so that line stands square to the way it turns: its rounds bear before its bow does.
pub fn facing(post: &Post, basis: &Basis, to: Vector3) -> (Vector3, Vector3) {
    let heading = attitude::unit_or(to, post.heading);
    if let Some(axis) = post.turns_about {
        return (heading, rolled(basis, axis, heading));
    }
    if dot(heading, post.up).abs() > POLE_COS {
        return (heading, col_b(basis));
    }
    (heading, normalized(sub(post.up, scale(heading, dot(heading, post.up)))))
}

// The top of a hull that turns its bow onto `heading` about its launchers' line `axis` (its own frame), by the lesser roll. Nearly on it,
// the roll it has stays.
fn rolled(basis: &Basis, axis: Vector3, heading: Vector3) -> Vector3 {
    let (bow, top) = (neg(col_c(basis)), col_b(basis));
    let square = |v: Vector3| sub(v, scale(heading, dot(v, heading)));
    let line = normalized(cross(bow, heading)); // what the bow turns about
    if dot(bow, heading) > ROLLS_COS || dot(bow, heading) < -POLE_COS {
        // Straight on or straight behind: no way to turn is better than another.
        let kept = square(top);
        return if length(kept) > 0.1 { normalized(kept) } else { normalized(square(xform(basis, axis))) };
    }
    // The line lies along `line` or against it, whichever is nearer now; the top follows from it.
    let along = if dot(xform(basis, axis), line) < 0.0 { neg(line) } else { line };
    let across = cross(Vector3::new(0.0, 0.0, -1.0), axis); // the hull's own way square to both, at rest
    let there = cross(heading, along);
    normalized(add(scale(along, axis.y), scale(there, across.y)))
}

// The hostile small craft nearest to row `r` within `reach_m`; the one it faces stays it until another is clearly nearer.
fn nearest_craft<F: Fn(i64) -> i64>(job: &CapitalJob, e: &Entry, rows: &Rows, row_of: &F, r: usize, reach_m: f64) -> Option<usize> {
    let mut best: Option<(f64, usize)> = None;
    for j in 0..rows.positions.len() {
        let body = rows.body_ids[j];
        let gone = ignored(rows, j) || rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0;
        if j == r
            || gone
            || !matches!(rows.kinds.get(j).copied(), Some(KIND_SHIP | KIND_CAPITAL))
            || is_warship_row(rows, j)
            || rows.is_mine[j]
            || rows.spares(r, j)
            || rows.is_part_of(j, e.spec.body)
            || !job.hostile(rows, rows.faction_ix[r], j)
            || row_of(body) != j as i64
        {
            continue;
        }
        let off = f64::from(length(sub(rows.positions[j], rows.positions[r])));
        let near = if body == e.memory.target { off / job.tuning.keep_bonus.max(1.0) } else { off };
        if off <= reach_m && best.is_none_or(|(b, _)| near < b) {
            best = Some((near, j));
        }
    }
    best.map(|(_, j)| j)
}
