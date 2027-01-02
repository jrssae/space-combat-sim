//! The last word before a ship meets a big hull or a piece of one. Avoidance takes a hull as it stands and brakes in front of it,
//! which fails twice: a hull that turns swings its bow and stern through the space beside it, and a ship that turns slowly
//! or has weak engines cannot stop in the room it sees. Here a ship's way is followed a few seconds on against each hull as
//! it turns; when it would be met, the ship takes the way with the most room, on its side thrusters at once and on its mains as
//! soon as the nose has come round. It does so at the last moment: an attack run breaks off by itself, so while a way out would still
//! be there a little later the ship is left to fly on. A way that leads into another craft beside it, as a wingmate, is no way out
//! while there is another that keeps off the hulls.
use std::f64::consts::PI;

use godot::builtin::{Basis, Vector3};

use crate::brain_maths::Capability;
use crate::hull_ahead::{CLEAR_M, Hull, STEP_S, Turn};
use crate::rows::Rows;
use crate::stopping::turn_time;
use crate::v3::{add, col_c, div_s, dot, length, scale, sub, xform_inv};

use super::Ship;

/// A way out moves a ship this far aside, m: the time that takes, its nose turned across first, is how far ahead it looks.
const ASIDE_M: f64 = 150.0;
const AHEAD_S: (f64, f64) = (3.0, 20.0);
/// This near the skin a ship is met, beside its own radius, and a way it has taken is left only with this much room, m.
const TOUCH_M: f64 = 3.0;
const LEAVE_M: f64 = 25.0;
/// A ship flies on while a way out is still clear this much later, s, and one on its way out goes back to its own way while one is
/// clear this much later. A way out with `CLEAR_M` of room is as good as any other.
const WAIT_S: f64 = 0.6;
const BACK_S: f64 = 1.2;
/// How often the way is looked at again, s.
const LOOK_S: f64 = 0.15;
/// A hull that turns slower than this stands still, rad/s, if its ends also swing slower than this, m/s, and one that turns counts when it
/// is met this much sooner for it, s.
const TURNING: f64 = 0.03;
const TURNING_MPS: f64 = 20.0;
const SOONER_S: f64 = 0.5;
/// With no way clear a ship stays on the one it is on, unless another gives it this much longer, s: each change costs it a turn.
const CHANGES_S: f64 = 0.5;
/// A ship this slow against a hull that does not turn is beside it, not on its way into it, m/s.
const MATCHED_MPS: f64 = 3.0;
/// Another craft this near is looked at, m, this far ahead, s, and a way out passes it with this much room beside both, m.
const CRAFT_SIGHT_M: f64 = 400.0;
const CRAFT_AHEAD_S: f64 = 5.0;
const CRAFT_CLEAR_M: f64 = 15.0;
/// The change of speed asked for on a way out, m/s: more than any ship makes before it looks again.
const FULL_MPS: f32 = 200.0;
/// As many turning hulls a pilot follows at once; more are rarely near.
const TURNS_KEPT: usize = 4;

#[derive(Default)]
pub struct WayOut {
    // The way it flies (`WAYS`), none while its own wish is clear, and when it looks again.
    way: Option<usize>,
    next_s: f64,
    // The hulls it last saw turn.
    turns: [Seen; TURNS_KEPT],
}

// A hull's spin at the last look at it.
#[derive(Clone, Copy)]
struct Seen {
    hull: i64,
    spin: Vector3,
    at_s: f64,
}

impl Default for Seen {
    // No hull: any seen is newer.
    fn default() -> Self {
        Seen { hull: 0, spin: Vector3::ZERO, at_s: f64::NEG_INFINITY }
    }
}

/// A ship as it is now: where, how it lies and how fast it goes.
pub struct Body {
    pub now_s: f64,
    pub position: Vector3,
    pub basis: Basis,
    pub velocity: Vector3,
}

/// What the ship would do unhindered: the velocity it steers for, whether it already does so with all it has, whether it does that to go
/// round a hull (one that lies still it gets round by itself, one that swings it may not), and whether nothing else keeps it off a hull
/// that lies still (a pilot's avoidance does).
pub struct Wish {
    pub velocity: Vector3,
    pub all_out: bool,
    pub goes_round: bool,
    pub alone: bool,
    /// The body of the carrier it flies home to, and for how long it flies on toward it, s: by then it is where it is bound.
    pub home: Option<(i64, f64)>,
}

impl Wish {
    // How far ahead hull `h` is looked for on the way it wishes to fly, `far_s` or less.
    fn looks_s(&self, h: &Hull, far_s: f64) -> f64 {
        self.home.filter(|home| home.0 == h.rows.body_ids[h.row]).map_or(far_s, |home| home.1.min(far_s))
    }
}

/// What a ship could meet: the big hulls among `hulls` of `rows`, the pieces of wrecks and the gates' arms in `others` (rows of their
/// own), and the small ships among `craft`, of which `own_row` is itself. The row whose id is `exempt_id` (a rammer's target) is left out.
pub struct Around<'a> {
    pub rows: &'a Rows,
    pub own_row: usize,
    pub hulls: &'a [i32],
    pub craft: &'a [i32],
    pub others: &'a [&'a Rows],
    pub exempt_id: i64,
}

impl<'a> Around<'a> {
    /// The big hulls among `hulls` of `rows` and the pieces of `wrecks`, for one whose way past small craft is somebody else's to find.
    #[cfg(test)]
    pub fn hulls(rows: &'a Rows, hulls: &'a [i32], wrecks: &'a [&'a Rows]) -> Around<'a> {
        Around { rows, own_row: usize::MAX, hulls, craft: &[], others: wrecks, exempt_id: 0 }
    }
}

// Another craft near the ship, as seen from it: where it is, how it moves against the ship, and how near the two may come, m.
struct Craft {
    at: Vector3,
    moves: Vector3,
    keep_m: f64,
}

// A way through the next seconds against a hull: from `own` at `v`, thrusting along `to` at `now` m/s2 until `turned_s`, then at
// `then`, for no more than `most` m/s in all.
struct Way {
    to: Vector3,
    now: f64,
    turned_s: f64,
    then: f64,
    most: f64,
}

impl Way {
    // How far along `to` the thrust has moved the ship after `t` s.
    fn moved(&self, t: f64) -> f64 {
        // A stretch at one thrust from speed `from`, and the speed at its end.
        let stretch = |from: f64, a: f64, t: f64| {
            let grows_s = if a > 0.0 { ((self.most - from).max(0.0) / a).min(t) } else { 0.0 };
            (from * t + a * grows_s * (t - 0.5 * grows_s), from + a * grows_s)
        };
        let (first, reached) = stretch(0.0, self.now, t.min(self.turned_s));
        if t <= self.turned_s { first } else { first + stretch(reached, self.then, t - self.turned_s).0 }
    }
}

// Where a ship goes: on `first` for `wait` s, then on `then`.
struct Course<'a> {
    first: &'a Way,
    wait: f64,
    then: &'a Way,
}

impl<'a> Course<'a> {
    fn of(way: &'a Way) -> Course<'a> {
        Course { first: way, wait: 0.0, then: way }
    }

    // How far the thrust has moved the ship off the straight way it had, after `t` s.
    fn moved(&self, t: f64) -> Vector3 {
        if t <= self.wait {
            return scale(self.first.to, self.first.moved(t) as f32);
        }
        // The speed the first way gave goes on, by its last moment's.
        let gone = self.first.moved(self.wait);
        let gained = if self.wait > 0.0 { (gone - self.first.moved(self.wait - 0.01)) / 0.01 } else { 0.0 };
        let since = t - self.wait;
        add(scale(self.first.to, (gone + gained * since) as f32), scale(self.then.to, self.then.moved(since) as f32))
    }

    fn most_thrust(&self) -> f64 {
        self.first.now.max(self.first.then).max(self.then.now).max(self.then.then)
    }
}

/// How far ahead a ship must look to have time for a way out, s.
pub fn ahead_s(cap: &Capability) -> f64 {
    let a = cap.a_main.max(cap.a_rcs_x.min(cap.a_rcs_y)).max(0.01);
    (turn_time(cap, 0.5 * PI) + (2.0 * ASIDE_M / a).sqrt()).clamp(AHEAD_S.0, AHEAD_S.1)
}

impl WayOut {
    #[cfg(test)]
    pub(super) fn is_on(&self) -> bool {
        self.way.is_some()
    }

    /// The velocity that takes the ship out of the way of the hulls `around` it, or none while `wish` is clear of them.
    pub fn steer(&mut self, around: &Around, p: &Body, ship: &Ship, wish: &Wish) -> Option<Vector3> {
        let &Around { rows, own_row, hulls, craft, others, exempt_id } = around;
        let far_s = ahead_s(&ship.capability);
        let near = |rows: &Rows, j: usize| {
            let closing = f64::from(length(sub(p.velocity, rows.moves_at(j))));
            if closing < MATCHED_MPS && !turns(rows.angular[j], rows.radii[j]) {
                return false;
            }
            let push = 0.5 * ship.capability.a_main * far_s * far_s;
            f64::from(length(sub(rows.positions[j], p.position))) - rows.radii[j] < closing * far_s + push + CLEAR_M
        };
        let hulls = hulls.iter().map(|&r| r as usize).filter(|&j| {
            rows.surface(j).is_some() && rows.mover(j) == j && (exempt_id == 0 || rows.ids[j] != exempt_id) && near(rows, j)
        });
        let mut hulls = hulls.peekable();
        let mut pieces = others
            .iter()
            .flat_map(|&rows| (0..rows.positions.len()).map(move |j| (rows, j)))
            .filter(|&(rows, j)| rows.surface(j).is_some() && near(rows, j))
            .peekable();
        if hulls.peek().is_none() && pieces.peek().is_none() {
            self.way = None;
            return None;
        }
        if p.now_s >= self.next_s {
            // Wingmates do not look all in one tick.
            self.next_s = p.now_s + LOOK_S * (1.0 + 0.25 * (ship.tie_hash & 3) as f64);
            let near: Vec<Hull> = hulls
                .map(|j| Hull::whole(rows, j, self.turn_of(rows.body_ids[j], rows.angular[j], rows.radii[j], p.now_s)))
                .chain(pieces.map(|(rows, j)| Hull::piece(rows, j)))
                .collect();
            let craft: Vec<Craft> = craft
                .iter()
                .map(|&r| r as usize)
                .filter(|&j| j != own_row && rows.rigid[j] && rows.surface(j).is_none() && (exempt_id == 0 || rows.ids[j] != exempt_id))
                .filter_map(|j| Craft::seen(rows, j, p, ship.radius))
                .collect();
            self.way = self.choose(&near, &craft, p, ship, wish, far_s);
        }
        self.way.map(|way| add(p.velocity, scale(direction(way), FULL_MPS)))
    }

    // How the hull of body `id`, which reaches `radius`, turns, from its spin now and at the last look.
    fn turn_of(&mut self, id: i64, spin: Vector3, radius: f64, now_s: f64) -> Turn {
        if !turns(spin, radius) {
            return Turn::steady(Vector3::ZERO);
        }
        let now = Seen { hull: id, spin, at_s: now_s };
        if let Some(last) = self.turns.iter_mut().find(|seen| seen.hull == id) {
            let last = std::mem::replace(last, now);
            return Turn::seen(spin, last.spin, now_s - last.at_s, radius);
        }
        // The one not seen for the longest makes room.
        if let Some(oldest) = self.turns.iter_mut().min_by(|a, b| a.at_s.total_cmp(&b.at_s)) {
            *oldest = now;
        }
        Turn::steady(spin)
    }

    // None while the wish is clear of every hull, or there is time yet, or what is in its way is avoidance's to end; else the way it
    // is on while that stays clear, else the one with the most room, of those with enough the nearest to the wish. One that leads into
    // another craft counts only when no other keeps off the hulls.
    fn choose(&self, hulls: &[Hull], craft: &[Craft], p: &Body, ship: &Ship, wish: &Wish, far_s: f64) -> Option<usize> {
        let room = if self.way.is_some() { LEAVE_M } else { TOUCH_M };
        let wished = wished_way(p, &ship.capability, wish);
        let spent = |h: &Hull| wish.all_out || (wish.goes_round && h.turn.turns());
        let met = |h: &Hull| {
            let Some(soon) = met_at(h, p, ship.radius + room, &Course::of(&wished), wish.looks_s(h, far_s), true) else {
                return false;
            };
            spent(h)
                || wish.alone
                || self.way.is_some()
                || (h.turn.turns() && met_at(h, p, ship.radius + room, &Course::of(&wished), far_s, false).is_none_or(|still| still > soon + SOONER_S))
        };
        // One that already does all it can gains nothing by waiting.
        let (any, at_once) = hulls.iter().filter(|h| met(h)).fold((false, false), |(_, at_once), h| (true, at_once || spent(h)));
        if !any {
            return None;
        }
        let ways = |way: usize| full_way(p, &ship.capability, direction(way));
        let mut order: [(f32, usize); WAYS] = std::array::from_fn(|way| (dot(direction(way), wished.to), way));
        order.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
        let (past_craft, into_craft): (Vec<usize>, Vec<usize>) =
            order.iter().map(|o| o.1).partition(|&way| !craft.iter().any(|c| c.is_met(&ways(way))));
        if !at_once {
            let wait = if self.way.is_some() { BACK_S } else { WAIT_S };
            let later = |way: usize| {
                let course = Course { first: &wished, wait, then: &ways(way) };
                least_room(hulls, p, ship.radius, &course, far_s + wait, CLEAR_M - 1.0) >= CLEAR_M
            };
            if past_craft.iter().any(|&way| later(way)) {
                return None;
            }
        }
        if let Some(way) = self.way
            && past_craft.contains(&way)
            && least_room(hulls, p, ship.radius, &Course::of(&ways(way)), far_s, CLEAR_M - 1.0) >= CLEAR_M
        {
            return Some(way);
        }
        let (mut best, mut most) = (order[0].1, f64::NEG_INFINITY);
        for ways_left in [past_craft, into_craft] {
            for way in ways_left {
                let room = least_room(hulls, p, ship.radius, &Course::of(&ways(way)), far_s, most);
                if room >= CLEAR_M {
                    return Some(way);
                }
                if room > most {
                    (best, most) = (way, room);
                }
            }
            if most > 0.0 {
                break;
            }
        }
        if most < 0.0
            && let Some(way) = self.way
            && least_room(hulls, p, ship.radius, &Course::of(&ways(way)), far_s, f64::NEG_INFINITY) > most - CHANGES_S
        {
            best = way;
        }
        // Every way meets a hull at once: the ship touches it already, as in a launch bay, and no way is better than another.
        (most > -far_s - 1.0).then_some(best)
    }
}

// Whether a hull at `spin` that reaches `radius` turns fast enough to matter to a ship beside it.
fn turns(spin: Vector3, radius: f64) -> bool {
    let rate = f64::from(length(spin));
    rate >= TURNING || rate * radius >= TURNING_MPS
}

impl Craft {
    // The craft of row `j`, if it is near. Two that already fly closer than the room between them may stay so, not close in.
    fn seen(rows: &Rows, j: usize, p: &Body, radius: f64) -> Option<Craft> {
        let at = sub(rows.positions[j], p.position);
        let far_m = f64::from(length(at));
        let keep_m = (radius + rows.radii[j] + CRAFT_CLEAR_M).min(far_m - 1.0);
        (far_m < CRAFT_SIGHT_M).then(|| Craft { at, moves: sub(rows.velocities[j], p.velocity), keep_m })
    }

    // Whether the ship comes too near it on `way` while it flies straight on.
    fn is_met(&self, way: &Way) -> bool {
        let steps = (CRAFT_AHEAD_S / STEP_S) as i32;
        (1..=steps).any(|k| {
            let t = f64::from(k) * STEP_S;
            let apart = sub(add(self.at, scale(self.moves, t as f32)), scale(way.to, way.moved(t) as f32));
            f64::from(length(apart)) < self.keep_m
        })
    }
}

// `Hull::follow` for a ship on `course`.
fn follow(h: &Hull, p: &Body, reach: f64, course: &Course, far_s: f64, beat: f64, turning: bool) -> (f64, Option<f64>) {
    let own = sub(p.position, h.rows.positions[h.row]);
    let v = sub(p.velocity, h.rows.velocities[h.row]);
    let speed = f64::from(length(v));
    let at = |t: f64| add(add(own, scale(v, t as f32)), course.moved(t));
    h.follow(at, |t| speed + course.most_thrust() * (t + 1.0), reach, far_s, beat, turning)
}

fn met_at(h: &Hull, p: &Body, reach: f64, course: &Course, far_s: f64, turning: bool) -> Option<f64> {
    follow(h, p, reach, course, far_s, f64::NEG_INFINITY, turning).1
}

// The least room on `course` against every hull, less than none when one is met, the sooner the less; `beat` once it is no more than that.
fn least_room(hulls: &[Hull], p: &Body, radius: f64, course: &Course, far_s: f64, beat: f64) -> f64 {
    let mut least = f64::INFINITY;
    for h in hulls {
        let (room, met) = follow(h, p, radius + TOUCH_M, course, far_s, beat.max(0.0), true);
        least = least.min(met.map_or(room, |t| t - far_s - 1.0));
        if least <= beat {
            return beat;
        }
    }
    least
}

// The 26 ways out: along the World's axes and between them.
const WAYS: usize = 26;

fn direction(way: usize) -> Vector3 {
    let k = if way >= 13 { way + 1 } else { way };
    let to = Vector3::new((k % 3) as f32 - 1.0, (k / 3 % 3) as f32 - 1.0, (k / 9) as f32 - 1.0);
    div_s(to, length(to))
}

// What the thrusters give along `to` as the ship lies, m/s2: no more than the weakest axis it needs.
fn thrust_along(p: &Body, cap: &Capability, to: Vector3) -> f64 {
    let own = xform_inv(&p.basis, to);
    let share = |x: f32, most: f64| if x.abs() < 1e-3 { f64::INFINITY } else { most / f64::from(x.abs()) };
    share(own.x, cap.a_rcs_x).min(share(own.y, cap.a_rcs_y)).min(share(own.z, if own.z < 0.0 { cap.a_main } else { cap.a_retro }))
}

// All it has along `to`: the thrusters now, the mains once its nose is there.
fn full_way(p: &Body, cap: &Capability, to: Vector3) -> Way {
    let angle = libm::acos(f64::from(-dot(col_c(&p.basis), to)).clamp(-1.0, 1.0));
    let now = thrust_along(p, cap, to);
    Way { to, now, turned_s: turn_time(cap, angle), then: cap.a_main.max(now), most: f64::INFINITY }
}

// The way it flies as it steers now.
fn wished_way(p: &Body, cap: &Capability, wish: &Wish) -> Way {
    let change = sub(wish.velocity, p.velocity);
    let most = f64::from(length(change));
    if most < 1.0 {
        return Way { to: scale(col_c(&p.basis), -1.0), now: 0.0, turned_s: 0.0, then: 0.0, most: 0.0 };
    }
    let to = div_s(change, most as f32);
    if wish.all_out || wish.goes_round {
        return Way { most, ..full_way(p, cap, to) };
    }
    let now = thrust_along(p, cap, to);
    Way { to, now, turned_s: 0.0, then: now, most }
}

#[cfg(test)]
mod tests;
