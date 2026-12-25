//! A long hull among rocks that leave its sphere no clear line (§22.22). At speed it bends its way between them (`bends`); where that
//! finds no line and its drive pushes backward, it slows so that it can stop short of the rock ahead, turns its bow onto a gap its hull
//! fits, and goes on through it bow first.
//!
//! - **What fits.** Flying bow first, level, it needs its cross-section and a pad, not its length all round; what its bow and stern sweep
//!   while it turns onto the gap has to be clear too. Where nothing fits it settles for less pad, down to none.
//! - **Which gap.** Its own way once that is open; bound for a place among the rocks, the gap that brings it nearest there; else the
//!   one it flies while that stays open, the one nearest its way that runs on far enough, or the longest.
//! - **How fast.** What its retros can stop in the free run ahead; it stops before it turns from one gap onto another. Coming on too
//!   fast to stop short, it slides aside while it brakes, to the side that keeps it off the rocks longest.
//! - **At a walk, or told to move another way than its bow** (backing off in a fight, sliding to its post) it lies as it is told and slides,
//!   where neither the turn nor the slide meets a rock.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::{Basis, Vector3};

use super::attitude::{nose, unit_or};
use super::bends;
use super::clear_shot::{between, turn_s};
use super::rocks::{CONES_DEG, PAD_M};
use super::stations::round;
use crate::capital_helm::HelmSpec;
use crate::rows::{Rows, Surface};
use crate::surface::into_body;
use crate::v3::{UP, add, col_a, col_b, cross, dot, length, maxf, minf, normalized, scale, sub};

/// The pads it tries, as shares of the rocks' pad, and the free run ahead that is far enough to settle for a gap, in its own radii.
const PADS: [f64; 3] = [1.0, 0.5, 0.0];
const RUN_RADII: f64 = 2.0;
/// The cones past the rocks' it tries as well, degrees: back out of a pocket.
const BACK_DEG: [f64; 4] = [110.0, 130.0, 150.0, 180.0];
/// The bow and the motion on a gap (cosine of 8 degrees), and the drift off it, m/s, that still counts as on it.
const ON_COS: f32 = 0.99;
const DRIFT_MPS: f64 = 3.0;
/// Slow enough to turn on the spot, m/s, and to lie as it is told and slide.
const TURNS_MPS: f64 = 6.0;
const WALK_MPS: f64 = 15.0;
/// Told to move further off its bow than this (cosine of 60 degrees) it is not to fly bow first.
const BOW_FIRST_COS: f32 = 0.5;
/// How fast it slides aside at most while it brakes, m/s.
const DODGE_MPS: f64 = 25.0;
/// Two ways this near each other lead into the same pocket (cosine of 30 degrees).
const SAME_COS: f32 = 0.866;
/// The share of its thrust a stop is planned with.
const BRAKE_SHARE: f64 = 0.7;
/// The steps a turn's sweep is looked at in, rad (8 degrees).
const SWEEP_RAD: f64 = 0.14;
/// The furthest it turns at once (cosine of 135 degrees): nearer to right about the helm may go another way round than the one looked at.
const ABOUT_COS: f32 = -0.707;
/// The steps a slide is looked at in, m, and a stop, s; how far a slide is looked along, m, and how long a stop, s.
const SLIDE_STEP_M: f64 = 60.0;
const STOP_STEP_S: f64 = 1.5;
const SLIDE_LOOK_M: f64 = 600.0;
/// The room a slide keeps from the rocks, m.
const SLIDE_PAD_M: f64 = 0.5 * PAD_M;
const STOP_LOOK_S: f64 = 90.0;
/// A free run shorter than this is no gap, m, and how much nearer a rock it touches already it may come, m.
const WEDGED_M: f64 = 300.0;
/// How much nearer its goal a gap has to bring it to be taken for that, as a share of the way left (its own radius is always enough),
/// and to be kept.
const NEARER: f64 = 0.3;
const KEPT_NEARER: f64 = 0.05;
/// An axis nearer to straight up or down than this (cosine) has no level.
const NO_LEVEL_COS: f32 = 0.94;
const GIVE_M: f64 = 0.1;
/// A velocity too small to move it, m/s, that says which gap it turns onto at the next think.
pub(super) const HINT_MPS: f32 = 0.01;

/// What the ship is told: its bow (World, unit; zero: as it lies), its velocity (the rows' frame), the line it flies now, and how far
/// it goes, m (infinite when it flies on).
#[derive(Clone, Copy, Debug)]
pub struct Told {
    pub heading: Vector3,
    pub wish: Vector3,
    pub previous: Option<Vector3>,
    pub to_go: f64,
}

/// The bow and velocity (rows' frame) of the ship on row `r`, a hull of `spec`, between the rocks `near` it (row indices, all within
/// `range_m` of it), or none where it can fly as `told`.
pub fn through(spec: &HelmSpec, rows: &Rows, near: &[i32], range_m: f64, r: usize, told: &Told, tie_hash: i64) -> Option<(Vector3, Vector3)> {
    let hull = Hull::of(rows, near, r);
    let (own, bow) = (rows.velocities[r], hull.bow);
    let (own_mps, wish_mps) = (f64::from(length(own)), f64::from(length(told.wish)));
    let heading = unit_or(told.heading, bow);
    let aside = maxf(minf(minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y), spec.cap.a_retro), 1e-3);
    let way = unit_or(told.wish, bow);
    if maxf(own_mps, wish_mps) <= WALK_MPS || wish_mps > DRIFT_MPS && dot(heading, way) < BOW_FIRST_COS {
        let lies = if hull.turns_clear(heading, SLIDE_PAD_M) { heading } else { bow };
        let most = stops(aside, hull.slides_m(way));
        if lies == heading && wish_mps <= most {
            return None;
        }
        return Some((lies, scale(way, minf(wish_mps, most) as f32)));
    }
    let kept = told.previous.filter(|v| f64::from(length(*v)) > 0.0).map(normalized);
    if own_mps > WALK_MPS || told.previous.is_none_or(|v| f64::from(length(v)) > WALK_MPS) {
        if let Some(found) = bends::onto(spec, &hull, own, (way, wish_mps, told.to_go), kept, range_m, tie_hash) {
            return Some(found);
        }
        if !spec.retros {
            return Some(bends::longest(spec, &hull, own, way, wish_mps, kept, tie_hash));
        }
    }
    let (gap, free_m) = hull.gap(way, told.to_go, kept, range_m, tie_hash);
    // At the end of a pocket it backs out, or slides off to where it has a gap.
    if free_m < WEDGED_M && own_mps <= WALK_MPS {
        let (line, room_m) = hull.slide(way, kept, tie_hash);
        return Some((bow, scale(line, minf(stops(aside, room_m), WALK_MPS) as f32)));
    }
    let drift = f64::from(length(sub(own, scale(gap, dot(own, gap)))));
    if dot(bow, gap) > ON_COS && drift < DRIFT_MPS && f64::from(dot(own, gap)) > -DRIFT_MPS {
        let most = stops(spec.cap.a_retro, minf(free_m, range_m));
        // Too fast for what is left of it, it brakes as below.
        if own_mps < 1.2 * most + DRIFT_MPS {
            return Some((gap, scale(gap, minf(wish_mps, most) as f32)));
        }
    }
    if own_mps > TURNS_MPS {
        let motion = normalized(own);
        let lies = if spec.gravitic || dot(bow, motion) > 0.9 || !hull.turns_clear(motion, 0.0) { bow } else { motion };
        return Some((lies, hull.dodge(spec, own, lies)));
    }
    Some((gap, scale(gap, HINT_MPS)))
}

/// How far the hull on row `r` reaches to its sides and up and down from its middle, m.
pub(super) fn section(rows: &Rows, r: usize) -> (f64, f64) {
    let long = rows.radii[r];
    rows.surface(r).map_or((long, long), |surface| {
        let (middle, half) = box_round(surface);
        let reach = |k: usize| minf(middle[k].abs() + half[k], long);
        (reach(0), reach(1))
    })
}

// The middle and half sizes of the box round a hull's volumes, in its own axes, m.
fn box_round(surface: &Surface) -> ([f64; 3], [f64; 3]) {
    let mut ends = [(f64::INFINITY, f64::NEG_INFINITY); 3];
    for volume in &surface.volumes {
        for (k, end) in ends.iter_mut().enumerate() {
            // A capsule lies along its own y, its half segment and its radius in place of a box's half sizes.
            let reach = if volume.capsule {
                volume.axes[1][k].abs() * volume.half[0] + volume.half[1]
            } else {
                (0..3).map(|a| volume.axes[a][k].abs() * volume.half[a]).sum()
            };
            *end = (minf(end.0, volume.centre[k] - reach), maxf(end.1, volume.centre[k] + reach));
        }
    }
    (ends.map(|(low, high)| 0.5 * (low + high)), ends.map(|(low, high)| 0.5 * (high - low)))
}

// The side and top of a hull lying level along `axis`, none where that points nearly up or down.
fn level_on(axis: Vector3) -> Option<(Vector3, Vector3)> {
    if dot(axis, UP).abs() > NO_LEVEL_COS {
        return None;
    }
    let side = normalized(cross(axis, UP));
    Some((side, cross(side, axis)))
}

fn root(a: f64, b: f64) -> f64 {
    (a * a + b * b).sqrt()
}

// The speed `accel` can stop in `free_m`.
fn stops(accel: f64, free_m: f64) -> f64 {
    (2.0 * BRAKE_SHARE * accel * maxf(free_m, 0.0)).sqrt()
}

// A rock near the ship: where it lies from its middle, its radius, and how near the hull is to it now, m. The round the hull is taken
// for is wider than the hull, so one it seems to touch already only counts when it comes nearer.
pub(super) struct Rock {
    p: Vector3,
    radius: f64,
    now: f64,
}

pub(super) struct Hull {
    rocks: Vec<Rock>,
    basis: Basis,
    pub bow: Vector3,
    long: f64,
    pub girth: f64,
    /// The box round it as it lies: its middle and half sizes, in its own axes.
    middle: [f64; 3],
    half: [f64; 3],
    /// How far it reaches to its side and up, m, held level (a detour is flown level) or rolled as it lies, whichever is more.
    wide: f64,
    high: f64,
}

impl Hull {
    fn of(rows: &Rows, near: &[i32], r: usize) -> Hull {
        let long = rows.radii[r];
        let girth = rows.surface(r).map_or(long, |s| minf(s.girth, long));
        let (middle, half) = rows.surface(r).map_or(([0.0; 3], [girth, girth, long]), box_round);
        let (basis, bow, rocks) = (rows.bases[r], nose(&rows.bases[r]), Vec::with_capacity(near.len()));
        let mut hull = Hull { rocks, basis, bow, long, girth, middle, half, wide: girth, high: girth };
        (hull.wide, hull.high) = hull.profile();
        for &j in near {
            let (p, radius) = (sub(rows.positions[j as usize], rows.positions[r]), rows.radii[j as usize]);
            let now = hull.room(hull.bow, p, radius) - GIVE_M;
            hull.rocks.push(Rock { p, radius, now });
        }
        hull
    }

    // The gap to take and how far it runs free, m.
    fn gap(&self, way: Vector3, to_go: f64, kept: Option<Vector3>, range_m: f64, tie_hash: i64) -> (Vector3, f64) {
        let run_m = minf(RUN_RADII * self.long, range_m);
        // Its own way comes first once it is open as far as its goal, or as it looks.
        let open_m = self.free_m(way, PAD_M);
        if open_m >= minf(to_go, range_m) && self.turns_clear(way, PAD_M) {
            return (way, open_m);
        }
        if to_go.is_finite() && let Some(found) = self.toward(way, to_go, kept, tie_hash) {
            return found;
        }
        // The line it flies or turns onto is kept until it runs short of half of what a new one has to have: turning from one to
        // another half way swings it into a rock.
        if let Some(line) = kept {
            let free_m = self.free_m(line, 0.0);
            if free_m >= 0.5 * run_m && self.turns_clear(line, 0.0) {
                return (line, free_m);
            }
        }
        let mut longest = (self.bow, 0.0);
        // Backing out of a pocket it does not take the same pocket for a gap again.
        let backs = kept.is_some_and(|k| dot(k, self.bow) < -SAME_COS);
        // A gap that runs on as far as it looks comes first, however far off its way: a shorter one may be a pocket.
        for (pad, run_m) in [range_m, run_m].into_iter().flat_map(|far| PADS.map(|share| (share * PAD_M, far))) {
            let cones = CONES_DEG.into_iter().chain(BACK_DEG).flat_map(|cone| round(way, cone, tie_hash));
            for line in [way, self.bow].into_iter().chain(cones) {
                let free_m = self.free_m(line, pad);
                if free_m <= longest.1 && free_m < run_m || backs && free_m < range_m && dot(line, self.bow) > SAME_COS || !self.turns_clear(line, pad) {
                    continue;
                }
                if free_m >= run_m {
                    return (line, free_m);
                }
                longest = (line, free_m);
            }
        }
        longest
    }

    // Bound for a place among the rocks, `to_go` m along `way`: the gap that brings it nearest there and how far it runs free, m; the
    // one it flies while that still brings it nearer; none when no gap brings it much nearer.
    fn toward(&self, way: Vector3, to_go: f64, kept: Option<Vector3>, tie_hash: i64) -> Option<(Vector3, f64)> {
        let nearer_m = |line: Vector3, free_m: f64| {
            let cos = dot(line, way);
            let aside = f64::from(length(sub(way, scale(line, cos)))) * to_go;
            let short = maxf(f64::from(cos) * to_go - free_m, 0.0);
            to_go - (aside * aside + short * short).sqrt()
        };
        if let Some(line) = kept {
            let free_m = self.free_m(line, 0.0);
            if nearer_m(line, free_m) > KEPT_NEARER * to_go && free_m > 0.25 * self.long && self.turns_clear(line, 0.0) {
                return Some((line, free_m));
            }
        }
        PADS.into_iter().find_map(|share| {
            let pad = share * PAD_M;
            let (mut most, mut found) = (minf(NEARER * to_go, self.long), None);
            for line in std::iter::once(way).chain(CONES_DEG.into_iter().flat_map(|cone| round(way, cone, tie_hash))) {
                let free_m = self.free_m(line, pad);
                let nearer = nearer_m(line, free_m);
                if nearer > most && self.turns_clear(line, pad) {
                    (most, found) = (nearer, Some((line, free_m)));
                }
            }
            found
        })
    }

    /// How far it flies bow first along `line` before its hull, `pad` wider than it is, meets a rock, m.
    pub fn free_m(&self, line: Vector3, pad: f64) -> f64 {
        self.free_from_m(Vector3::ZERO, line, pad)
    }

    /// The same from the place `off` its own.
    pub fn free_from_m(&self, off: Vector3, line: Vector3, pad: f64) -> f64 {
        let level = level_on(line);
        self.rocks.iter().fold(f64::INFINITY, |free, rock| {
            let p = sub(rock.p, off);
            let along = f64::from(dot(p, line));
            let pad = minf(pad, rock.now);
            if along < 0.0 || self.across(sub(p, scale(line, along as f32)), level) - rock.radius >= pad {
                return free;
            }
            minf(free, maxf(along - maxf(rock.radius + pad, 0.0) - self.long, 0.0))
        })
    }

    /// Whether its hull lying along `axis`, `off` its place, clears every rock by `pad` (or as it clears it now).
    pub fn clears(&self, axis: Vector3, off: Vector3, pad: f64) -> bool {
        self.rocks.iter().all(|rock| self.room(axis, sub(rock.p, off), rock.radius) >= minf(pad, rock.now))
    }

    // How near its hull lying along `axis`, level, comes to a rock at `p` of `radius`, m (negative: how deep it lies in it).
    fn room(&self, axis: Vector3, p: Vector3, radius: f64) -> f64 {
        let along = f64::from(dot(p, axis));
        let across = self.across(sub(p, scale(axis, along as f32)), level_on(axis));
        let past = along.abs() - self.long;
        let near = if past > 0.0 { root(maxf(across, 0.0), past) } else { across };
        near - radius
    }

    // How far a place `q` off its axis (square to it) lies outside its cross-section, m, `level` its side and top; without one (an
    // axis that points up or down) it is round.
    fn across(&self, q: Vector3, level: Option<(Vector3, Vector3)>) -> f64 {
        let Some((side, top)) = level else {
            return f64::from(length(q)) - self.girth;
        };
        let (x, y) = (f64::from(dot(q, side)).abs() - self.wide, f64::from(dot(q, top)).abs() - self.high);
        if x > 0.0 && y > 0.0 { root(x, y) } else { maxf(x, y) }
    }

    // How far it reaches to its side and up, held level or as it lies, whichever is more, m.
    fn profile(&self) -> (f64, f64) {
        let Some((side, top)) = level_on(self.bow) else {
            return (self.girth, self.girth);
        };
        let reach = [0, 1].map(|k| self.middle[k].abs() + self.half[k]);
        let own = [col_a(&self.basis), col_b(&self.basis)];
        let rolled = |to: Vector3| (0..2).map(|k| f64::from(dot(own[k], to)).abs() * reach[k]).sum::<f64>();
        (minf(maxf(reach[0], rolled(side)), self.girth), minf(maxf(reach[1], rolled(top)), self.girth))
    }

    // Whether its bow and stern clear every rock, by `pad`, as it turns onto `line`; it comes no nearer to one it is as near to already.
    fn turns_clear(&self, line: Vector3, pad: f64) -> bool {
        if dot(self.bow, line) < ABOUT_COS {
            return false;
        }
        let steps = (between(self.bow, line) / SWEEP_RAD).ceil().max(1.0) as i64;
        let reach = self.long + self.girth + pad;
        self.rocks.iter().filter(|rock| f64::from(length(rock.p)) < reach + rock.radius).all(|rock| {
            let least = minf(pad, rock.now);
            (1..=steps).all(|k| {
                let part = k as f32 / steps as f32;
                let axis = add(scale(self.bow, 1.0 - part), scale(line, part));
                self.room(normalized(axis), rock.p, rock.radius) >= least
            })
        })
    }

    // How near the box round it comes to a rock at `p` of `radius` as it lies, m. A slide is judged by that and not by the round its
    // girth sweeps: between rocks to both sides of its thin beam it would seem to touch them all and never move.
    fn beside(&self, p: Vector3, radius: f64) -> f64 {
        let q = into_body(&self.basis, Vector3::ZERO, p);
        let off = |k: usize| maxf((q[k] - self.middle[k]).abs() - self.half[k], 0.0);
        (off(0) * off(0) + off(1) * off(1) + off(2) * off(2)).sqrt() - radius
    }

    // How far it slides along `way` as it lies before it comes nearer a rock than its pad, m.
    fn slides_m(&self, way: Vector3) -> f64 {
        let steps = (SLIDE_LOOK_M / SLIDE_STEP_M) as i64;
        let near = |rock: &&Rock| f64::from(length(rock.p)) - rock.radius < self.long + self.girth + SLIDE_LOOK_M + PAD_M;
        let near: Vec<(&Rock, f64)> = self.rocks.iter().filter(near).map(|rock| (rock, self.beside(rock.p, rock.radius) - GIVE_M)).collect();
        let clear = |step: &i64| {
            let off = scale(way, (*step as f64 * SLIDE_STEP_M) as f32);
            near.iter().all(|&(rock, now)| self.beside(sub(rock.p, off), rock.radius) >= minf(SLIDE_PAD_M, now))
        };
        (1..=steps).take_while(clear).last().unwrap_or(0) as f64 * SLIDE_STEP_M
    }

    // The way it can slide a good stretch as it lies, astern first, then the one nearest `way`, or the longest, and how far; one it slides already it keeps.
    fn slide(&self, way: Vector3, kept: Option<Vector3>, tie_hash: i64) -> (Vector3, f64) {
        if let Some(line) = kept {
            let free_m = self.slides_m(line);
            if free_m >= 2.0 * SLIDE_STEP_M {
                return (line, free_m);
            }
        }
        let astern = scale(self.bow, -1.0);
        let mut longest = (astern, 0.0);
        let cones = CONES_DEG.into_iter().chain(BACK_DEG).flat_map(|cone| round(way, cone, tie_hash));
        for line in [astern, way].into_iter().chain(cones) {
            let free_m = self.slides_m(line);
            if free_m > longest.1 {
                longest = (line, free_m);
            }
            if free_m >= 0.5 * SLIDE_LOOK_M {
                break;
            }
        }
        longest
    }

    // The velocity to brake toward from `own`, the hull lying along `lies`: nothing, or a slide to the side that keeps it off the rocks
    // when it cannot stop short of them.
    fn dodge(&self, spec: &HelmSpec, own: Vector3, lies: Vector3) -> Vector3 {
        let mut best = (f64::NEG_INFINITY, Vector3::ZERO);
        for side in std::iter::once(Vector3::ZERO).chain(round(lies, 90.0, 0)) {
            let slide = scale(side, DODGE_MPS as f32);
            let least = self.stopping(spec, own, lies, slide);
            // Straight on is good enough with half a pad to spare.
            if side == Vector3::ZERO && least > SLIDE_PAD_M {
                return slide;
            }
            if least > best.0 {
                best = (least, slide);
            }
        }
        best.1
    }

    // How near it comes to a rock while it brakes from `own`, lying along `lies`, sliding at `slide` until it has stopped, m; where it
    // meets one, less than any distance, and the less the sooner.
    fn stopping(&self, spec: &HelmSpec, own: Vector3, lies: Vector3, slide: Vector3) -> f64 {
        let aside = maxf(minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y), 1e-3);
        let turns_s = turn_s(spec, between(self.bow, lies));
        let mut on_mps = f64::from(dot(own, lies));
        let mut off = sub(own, scale(lies, on_mps as f32));
        let (mut place, mut least) = (Vector3::ZERO, f64::INFINITY);
        for step in 1..=(STOP_LOOK_S / STOP_STEP_S) as i64 {
            let t = step as f64 * STOP_STEP_S;
            if t > turns_s {
                on_mps = maxf(on_mps.abs() - spec.cap.a_retro * STOP_STEP_S, 0.0) * on_mps.signum();
            }
            // Once it has stopped along its bow it stops its slide too.
            let change = sub(if on_mps == 0.0 { Vector3::ZERO } else { slide }, off);
            let most = aside * STOP_STEP_S;
            off = if f64::from(length(change)) > most { add(off, scale(normalized(change), most as f32)) } else { add(off, change) };
            place = add(place, scale(add(off, scale(lies, on_mps as f32)), STOP_STEP_S as f32));
            for rock in &self.rocks {
                let room = self.room(lies, sub(rock.p, place), rock.radius) - minf(rock.now, 0.0);
                if room < 0.0 {
                    return -1e6 + 10.0 * t + maxf(room, -1e3) * 1e-3;
                }
                least = minf(least, room);
            }
            if on_mps == 0.0 && off == Vector3::ZERO {
                break;
            }
        }
        least
    }
}

#[cfg(test)]
mod tests;
