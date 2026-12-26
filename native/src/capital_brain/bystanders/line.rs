//! A fleet that runs in on its enemy (`FleetClosing`) keeps clear of civilians as one: slower, bent to a side or slid aside, every ship of it
//! alike, so that the line stays as it stands. Its first ship thinks for all of them.
//!
//! The look ahead and the courses are one ship's (the parent module). A course counts only when it keeps every ship of the line clear, and is
//! flown no quicker than the weakest of them can. Their bows stay on the enemy; what each is told by itself (its way out to its place, when
//! it slows down) goes on underneath.
//!
//! Engine-free (the guard in test_sim_core reads this file). No randomness.
use godot::builtin::Vector3;

use super::super::attitude::{nose, unit_or};
use super::super::{CapitalJob, MODE_HELD};
use super::{
    CHANGE_SHARE, Flown, GivesWay, KEPT_S, KEPT_THINKS, Look, MOVING_MPS, Order, ROOM_M, SPARE_M, STOP_COST, Seen, TIGHT_COST, TIGHT_M, WORTH_S, ways,
};
use crate::capital_helm::HelmSpec;
use crate::rows::{FLAG_DISABLED, FLAG_HULK, Rows};
use crate::v3::{add, dot, length, minf, sub};

/// A ship's place in a line: which line, the velocity it is to fly when nobody is in the way (World frame), and whether it may turn about to
/// brake now, as it slows down for its enemy.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Line {
    pub id: i64,
    pub told: Vector3,
    pub brakes: bool,
}

/// Faster than it is told no course may take it, m/s: the run's end is planned with that.
const FASTER_MPS: f64 = 0.5;

// One ship of the line that has somebody near: what it is told, and its turn as `Look::along` wants it.
struct Flies<'a> {
    look: Look<'a>,
    told: Order,
    brakes: bool,
    swing: Vec<Flown>,
}

impl Flies<'_> {
    // Its own course changed by `by`, as the whole line's is. Slowing for a civilian it keeps its bow where it is.
    fn order(&self, by: Vector3) -> Order {
        Order { wish: add(self.told.wish, by), steady: holds_bow(by, self.told.heading, self.brakes), ..self.told }
    }
}

/// Whether a ship of a line whose speed is changed by `by` slows on its thrusters, its bow held.
pub fn holds_bow(by: Vector3, heading: Vector3, brakes: bool) -> bool {
    !brakes && dot(by, heading) < 0.0
}

// What the line meets with every ship's course changed by `by`: the first ship that comes too near somebody, and how long all of them keep
// `TIGHT_M`; each with the place of its ship in `line`.
fn meets(line: &[Flies<'_>], by: Vector3, room: f64, longer: bool) -> (Option<(usize, usize)>, Seen, usize) {
    let mut first = None;
    let mut least = (Seen { first: None, clear_s: f64::INFINITY, met: 0 }, 0);
    for (n, ship) in line.iter().enumerate() {
        let seen = ship.look.along(&ship.order(by), &ship.swing, room, longer);
        first = first.or(seen.first.map(|who| (n, who)));
        if seen.clear_s < least.0.clear_s {
            least = (seen, n);
        }
    }
    (first, least.0, least.1)
}

/// What the line of capital `k` does to keep clear, when `k` thinks for it: how its course changes is every ship's change
/// (`GivesWay::by`). None when it goes on as told.
pub fn keep_clear<F: Fn(i64) -> i64>(job: &CapitalJob, k: usize, rows: &Rows, row_of: &F) -> Option<GivesWay> {
    let e = &job.entries[k];
    let own = e.status.line?;
    let ships: Vec<(usize, usize, Line)> = job
        .entries
        .iter()
        .enumerate()
        .filter_map(|(n, other)| {
            let line = other.status.line.filter(|l| l.id == own.id && other.status.mode == MODE_HELD)?;
            let r = usize::try_from(row_of(other.spec.body)).ok().filter(|&r| r < rows.positions.len())?;
            (rows.flags[r] & (FLAG_DISABLED | FLAG_HULK) == 0 && rows.hull_fraction[r] != 0.0).then_some((n, r, line))
        })
        .collect();
    let &(first, r, _) = ships.first()?;
    if first != k {
        return None;
    }
    let mut line: Vec<Flies> = Vec::new();
    for &(n, r, told) in &ships {
        let other = &job.entries[n];
        let wish = sub(told.told, job.rest);
        let spec = weakest(&ships, job, &other.spec.helm);
        if let Some(look) = Look::round(job, n, rows, row_of, r, 0, f64::from(length(wish)), spec, other.spec.hunts_m > 0.0) {
            let heading = unit_or(other.helm.heading, nose(&rows.bases[r]));
            let told_so = Order { heading, up: Vector3::ZERO, wish, steady: false };
            let swing = look.swing(&told_so);
            line.push(Flies { look, told: told_so, brakes: told.brakes, swing });
        }
    }
    let bow = nose(&rows.bases[r]);
    let order = Order { heading: unit_or(e.helm.heading, bow), up: Vector3::ZERO, wish: sub(own.told, job.rest), steady: false };
    let was = e.memory.gives_way.as_ref();
    let room = if was.is_some() { ROOM_M + SPARE_M } else { ROOM_M };
    let (met_first, mut as_told, mut at) = meets(&line, Vector3::ZERO, room, false);
    let (n, who) = met_first?;
    let away = line[n].look.away_from(who);
    let answer = |wish: Vector3, clear_s: f64, thinks: u32| {
        Some(GivesWay { way: Order { wish, ..order }, told: order, on_line: false, clear_s, thinks })
    };
    if let Some(was) = was.filter(|was| was.thinks < KEPT_THINKS && was.told.is_like(&order)) {
        let (_, seen, _) = meets(&line, was.by(), TIGHT_M, false);
        if seen.clear_s >= was.clear_s - (e.age - e.memory.thought_at) as f64 / 60.0 - KEPT_S {
            return answer(add(order.wish, was.by()), seen.clear_s, was.thinks + 1);
        }
    }
    let flies = sub(e.helm.velocity, job.rest);
    let mps = f64::from(length(order.wish));
    let mut tries: Vec<(f64, Vector3)> = ways(order.wish, bow, rows, r, away, false)
        .into_iter()
        .filter(|&v| f64::from(dot(sub(v, order.wish), order.heading)) <= FASTER_MPS)
        .map(|v| {
            let stop = if f64::from(length(v)) < MOVING_MPS && mps > MOVING_MPS { STOP_COST } else { 0.0 };
            (f64::from(length(sub(v, order.wish))) + stop + CHANGE_SHARE * f64::from(length(sub(v, flies))), v)
        })
        .collect();
    tries.sort_by(|a, b| a.0.total_cmp(&b.0)); // stable: equal ones stay in the order they were made
    loop {
        let mut best = (f64::INFINITY, order.wish);
        let mut longest = (as_told.clear_s + WORTH_S, order.wish);
        for &(cost, v) in &tries {
            if cost >= best.0 {
                break;
            }
            let (too_near, seen, _) = meets(&line, sub(v, order.wish), ROOM_M + SPARE_M, true);
            if too_near.is_none() {
                best = (cost, v);
            } else if seen.clear_s == f64::INFINITY && cost + TIGHT_COST < best.0 {
                best = (cost + TIGHT_COST, v);
            } else if seen.clear_s > longest.0 {
                longest = (seen.clear_s, v);
            }
        }
        if best.0 < f64::INFINITY {
            return answer(best.1, f64::INFINITY, 0);
        }
        if longest.0 > as_told.clear_s + WORTH_S {
            return answer(longest.1, longest.0, 0);
        }
        if as_told.clear_s == f64::INFINITY {
            return None;
        }
        // Nothing helps against the one it meets first: it minds the others.
        line[at].look.near.swap_remove(as_told.met);
        let left = meets(&line, Vector3::ZERO, room, false);
        left.0?;
        (as_told, at) = (left.1, left.2);
    }
}

// `helm` with the engines of the weakest ship of the line in every direction. One that cannot brake but by turning about does not count for
// the retros.
fn weakest(ships: &[(usize, usize, Line)], job: &CapitalJob, helm: &HelmSpec) -> HelmSpec {
    let mut out = *helm;
    for &(n, _, _) in ships {
        let other = &job.entries[n].spec.helm;
        let (cap, least) = (&other.cap, &mut out.cap);
        least.a_main = minf(least.a_main, cap.a_main);
        least.a_rcs_x = minf(least.a_rcs_x, cap.a_rcs_x);
        least.a_rcs_y = minf(least.a_rcs_y, cap.a_rcs_y);
        if other.retros || other.weak_retros || other.gravitic {
            least.a_retro = minf(least.a_retro, cap.a_retro);
        }
    }
    out
}

#[cfg(test)]
mod tests;
