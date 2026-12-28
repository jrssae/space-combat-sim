//! A captain in a fight keeps clear of civilians: small ships of no side of it, which fly or drift where the fight happens to be.
//!
//! - **Why.** A captain minds the other capitals (`apart`), stations, wrecks and rocks. A freighter is none of these, so a warship that
//!   closed in or swung onto its target went straight through it.
//! - **What it looks at.** Its own next half minute on the course it is told, flown as its helm flies it: its bow and stern swing round, a
//!   hull that turns about to brake does, and its way bends no faster than its engines push. Only when that brings its hull too near a
//!   civilian does anything change; a civilian that is merely close changes nothing.
//! - **What it does then.** Of a few other courses (slower, bent to a side, slid aside; turning as told, half as far, or not yet) it takes the
//!   one nearest its own that stays clear. Among many civilians it passes closer by rather than stand still. With no way free it takes the
//!   one that stays clear the longest; somebody no course helps against does not keep it from minding the others. While a turn waits it
//!   slides away from whoever is in its sweep, so no turn waits for long. Its target, its guns and its orders stay as they are.
//! - **A detour** round rocks or a station is only slowed, and its turn held: its line is the one that is free.
//! - **Who counts.** Every civilian but the one it is told to attack, and for raiders and a people that hunts every hostile one: those are
//!   what they came for.
//!   One that flies at the ship by itself is taken to go round it, as its pilot does, until it is very near.
//! - **A fleet that runs in** does the same as one, raiders too: `line`.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::Vector3;

use super::attitude::{nose, unit_or};
use super::clear_shot::{between, turn_s};
use super::{CapitalJob, Course, ignored};
use crate::brain_maths::K_FACE;
use crate::capital_helm::{FLIP_ENTER_MPS, FLIP_EXIT_MPS, HORIZON_S, HelmSpec, TURN_MARGIN};
use crate::rows::Rows;
use crate::v3::{UP, add, clampf, col_a, col_b, col_c, cross, dot, length, maxf, minf, normalized, rotated, scale, sub, xform_inv};

pub mod line;

/// The room between its hull and a civilian's sphere, m, and what a course it changes to, or back from, has on top.
const ROOM_M: f64 = 60.0;
const SPARE_M: f64 = 30.0;
/// The least room it passes by with where there is no way with more, m, and what such a course costs, in m/s.
const TIGHT_M: f64 = 20.0;
const TIGHT_COST: f64 = 25.0;
/// Less than this is no change of the room, m.
const SLACK_M: f64 = 0.5;
/// The steps it looks ahead in, how many and how long each, s: fine while its hull swings, coarse later. A ship that turns or slides
/// slowly looks further ahead, every step longer, up to `STRETCH_MOST` times.
const STEPS: [(usize, f64); 3] = [(16, 0.25), (16, 0.5), (12, 1.5)];
const AHEAD_S: f64 = 30.0;
/// Another course must stay clear for longer, or it would only put the meeting off: these steps on top.
const LONGER: (usize, f64) = (15, 2.0);
const STRETCH_MOST: f64 = 3.0;
/// The way aside a ship has to manage in that time, m.
const ASIDE_M: f64 = 300.0;
/// One that comes at the ship by itself is expected to go round it until it is this near, s.
const ITS_OWN_S: f64 = 10.0;
/// Slower than this it goes nowhere, m/s.
const MOVING_MPS: f64 = 3.0;
/// A turn smaller than this sweeps nothing, rad.
const TURNS_RAD: f64 = 0.09;
/// The courses it tries: shares of its speed, bends off its way (cosine, sine of 15, 30 and 55 degrees), slides, m/s, and slides past
/// somebody close ahead at a share of its speed: a big ship goes aside too slowly for a bend.
const SHARES: [f64; 4] = [1.0, 0.5, 0.25, 0.0];
const BENDS: [(f64, f64); 3] = [(0.966, 0.259), (0.866, 0.5), (0.574, 0.819)];
const SLIDES_MPS: [f64; 2] = [8.0, 20.0];
const PAST: [(f64, f64); 3] = [(0.5, 25.0), (0.25, 25.0), (0.1, 25.0)];
/// It slides away this fast while a turn waits, m/s.
const YIELD_MPS: f64 = 20.0;
/// What a course costs beside the change of its velocity in m/s: a turn put off, one flown half, its bow turned about to brake, a stop,
/// and the share of its difference from the course it flies.
const WAIT_COST: f64 = 20.0;
const HALF_COST: f64 = 10.0;
const ABOUT_COST: f64 = 40.0;
const STOP_COST: f64 = 30.0;
const CHANGE_SHARE: f64 = 0.25;
/// A course it took is kept for this many thinks while it does as was expected of it, by this much, s; then it looks for one again.
const KEPT_THINKS: u32 = 5;
const KEPT_S: f64 = 0.5;
/// What it is told has changed when its velocity has by this much, m/s.
const TOLD_MPS: f64 = 6.0;
/// With nothing clear, another course is taken only when it stays clear this much longer, s.
const WORTH_S: f64 = 1.0;

/// The course a captain took to keep clear, kept from one think to the next.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GivesWay {
    way: Order,
    told: Order,
    on_line: bool,
    /// How long it was to stay clear, s (infinite: as far as it looked), and the thinks it has been kept.
    clear_s: f64,
    thinks: u32,
}

impl GivesWay {
    /// What the course it took adds to the one it was told, m/s (World axes).
    pub fn by(&self) -> Vector3 {
        sub(self.way.wish, self.told.wish)
    }
}

/// The course capital `k` on row `r` takes in place of `told` to keep clear of the civilians near it, or none when `told` does.
/// `target` is the body it fights; `on_line` keeps the line as told (a detour).
#[allow(clippy::too_many_arguments)]
pub fn keep_clear<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    target: i64,
    told: &Course,
    on_line: bool,
) -> Option<(Course, GivesWay)> {
    let e = &job.entries[k];
    let wish = sub(told.velocity, job.rest);
    let preys = job.raiders_ix == Some(rows.faction_ix[r]) || e.spec.hunts_m > 0.0;
    let mut look = Look::round(job, k, rows, row_of, r, target, f64::from(length(wish)), e.spec.helm, preys)?;
    look.flipping &= e.helm.detour.is_some() == on_line;
    let bow = nose(&rows.bases[r]);
    let heading = unit_or(told.heading, bow);
    let order = Order { heading, up: told.up, wish, steady: told.steady && !on_line };
    let was = e.memory.gives_way.as_ref();
    let room = if was.is_some() { ROOM_M + SPARE_M } else { ROOM_M };
    let swing = look.swing(&order);
    let mut as_told = look.along(&order, &swing, room, false);
    let away = look.away_from(as_told.first?);
    let answer = |way: Order, clear_s: f64, thinks: u32| {
        let course = Course { heading: way.heading, velocity: add(way.wish, job.rest), up: way.up, steady: way.steady };
        Some((course, GivesWay { way, told: order, on_line, clear_s, thinks }))
    };
    if let Some(was) = was.filter(|was| was.on_line == on_line && was.thinks < KEPT_THINKS && was.told.is_like(&order)) {
        let seen = look.along(&was.way, &look.swing(&was.way), TIGHT_M, false);
        if seen.clear_s >= was.clear_s - (e.age - e.memory.thought_at) as f64 / 60.0 - KEPT_S {
            return answer(was.way, seen.clear_s, was.thinks + 1);
        }
    }
    let flies = sub(e.helm.velocity, job.rest);
    let mut tries: Vec<(f64, usize, Order)> = Vec::new();
    let mut swings: Vec<Vec<Flown>> = Vec::new();
    for (n, (face, face_cost)) in faces(bow, heading).into_iter().enumerate() {
        let up = if face == heading { told.up } else { col_b(&rows.bases[r]) };
        swings.push(look.swing(&Order { heading: face, up, ..order }));
        // A turn that waits makes room for itself.
        let base = if face == heading || on_line { wish } else { add(wish, scale(away, YIELD_MPS as f32)) };
        for v in ways(base, bow, rows, r, away, on_line) {
            let stops = f64::from(length(v)) < MOVING_MPS && f64::from(length(base)) > MOVING_MPS;
            let stop_cost = if stops { STOP_COST } else { 0.0 };
            let cost = f64::from(length(sub(v, base))) + face_cost + stop_cost + CHANGE_SHARE * f64::from(length(sub(v, flies)));
            // One whose thrusters push back weakly can hold its bow and slow on them, or turn about; a detour turns it about.
            let holds = order.steady || e.spec.helm.weak_retros && !on_line;
            tries.push((cost, n, Order { heading: face, up, wish: v, steady: holds }));
            if holds && !order.steady {
                tries.push((cost + ABOUT_COST, n, Order { heading: face, up, wish: v, steady: false }));
            }
        }
    }
    tries.sort_by(|a, b| a.0.total_cmp(&b.0)); // stable: equal ones stay in the order they were made
    while as_told.first.is_some() {
        let mut best = (f64::INFINITY, order);
        let mut longest = (as_told.clear_s + WORTH_S, order);
        for &(cost, n, way) in &tries {
            if cost >= best.0 {
                break;
            }
            let seen = look.along(&way, &swings[n], ROOM_M + SPARE_M, true);
            if seen.first.is_none() {
                best = (cost, way);
            } else if seen.clear_s == f64::INFINITY && cost + TIGHT_COST < best.0 {
                best = (cost + TIGHT_COST, way);
            } else if seen.clear_s > longest.0 {
                longest = (seen.clear_s, way);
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
        look.near.swap_remove(as_told.met);
        as_told = look.along(&order, &swing, room, false);
    }
    None
}

// The bows it tries, each with its cost: as told, half way there, and as it lies now.
fn faces(bow: Vector3, heading: Vector3) -> Vec<(Vector3, f64)> {
    if between(bow, heading) < TURNS_RAD {
        return vec![(heading, 0.0)];
    }
    let half = add(bow, heading);
    let mut out = vec![(heading, 0.0)];
    if f64::from(length(half)) > 0.2 {
        out.push((normalized(half), HALF_COST));
    }
    out.push((bow, WAIT_COST));
    out
}

// The velocities it tries for `wish`: slower, bent off its way, and slid aside or `away` from who is nearest its hull. On its line only
// the slower ones.
fn ways(wish: Vector3, bow: Vector3, rows: &Rows, r: usize, away: Vector3, on_line: bool) -> Vec<Vector3> {
    let mut out: Vec<Vector3> = SHARES.iter().map(|&share| scale(wish, share as f32)).collect();
    if on_line {
        return out;
    }
    let basis = &rows.bases[r];
    let mps = f64::from(length(wish));
    if mps > MOVING_MPS {
        let way = normalized(wish);
        let side = unit_or(cross(way, if dot(way, UP).abs() < 0.9 { UP } else { col_a(basis) }), col_a(basis));
        let up = cross(side, way);
        for (a, b) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7), (-0.7, -0.7)] {
            let aside = add(scale(side, a), scale(up, b));
            out.extend(BENDS.iter().map(|&(along, off)| scale(normalized(add(scale(way, along as f32), scale(aside, off as f32))), mps as f32)));
            out.extend(PAST.iter().map(|&(share, by)| add(scale(wish, share as f32), scale(aside, by as f32))));
        }
    }
    let sides = [away, col_a(basis), scale(col_a(basis), -1.0), col_b(basis), scale(col_b(basis), -1.0), bow, scale(bow, -1.0)];
    for by in SLIDES_MPS {
        out.extend(sides.iter().map(|&to| add(wish, scale(to, by as f32))));
    }
    out
}

// How much longer than `AHEAD_S` a hull of `spec` has to look ahead: until it has turned a quarter and slid aside.
fn stretch(spec: &HelmSpec) -> f64 {
    let side = maxf(minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y), 1e-3);
    clampf((turn_s(spec, std::f64::consts::FRAC_PI_2) + (2.0 * ASIDE_M / side).sqrt()) / AHEAD_S, 1.0, STRETCH_MOST)
}

/// A course as it is tried: its bow and top (zero: level), its velocity (rows' frame), and whether it brakes with its bow held.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Order {
    heading: Vector3,
    up: Vector3,
    wish: Vector3,
    steady: bool,
}

impl Order {
    fn is_like(&self, other: &Order) -> bool {
        self.steady == other.steady
            && between(self.heading, other.heading) < TURNS_RAD
            && f64::from(length(sub(self.wish, other.wish))) < TOLD_MPS
    }
}

// How a hull lies: its bow and its top (World, unit).
#[derive(Clone, Copy, Debug)]
struct Pose {
    bow: Vector3,
    top: Vector3,
}

impl Pose {
    fn of(rows: &Rows, r: usize) -> Pose {
        Pose { bow: nose(&rows.bases[r]), top: col_b(&rows.bases[r]) }
    }

    fn turned(&self, by: Vector3) -> Pose {
        let angle = length(by);
        if angle < 1e-6 {
            return *self;
        }
        let axis = scale(by, 1.0 / angle);
        Pose { bow: normalized(rotated(self.bow, axis, angle)), top: normalized(rotated(self.top, axis, angle)) }
    }
}

// A hull in its own frame, m: its volumes as boxes, each turning part of it as the box of its sweep, and the box and the sphere round
// them all.
#[derive(Clone, Debug)]
struct Hull {
    parts: Vec<Part>,
    low: [f64; 3],
    high: [f64; 3],
    round: f64,
}

#[derive(Clone, Copy, Debug)]
struct Part {
    at: [f64; 3],
    axes: [[f64; 3]; 3],
    half: [f64; 3],
}

impl Part {
    // Whether it can be within `within` of `at` (the hull's frame): by the sphere round it.
    fn reaches(&self, at: [f64; 3], within: f64) -> bool {
        let far = [0, 1, 2].map(|k| at[k] - self.at[k]).iter().map(|d| d * d).sum::<f64>();
        let reach = maxf(within + self.half.iter().map(|h| h * h).sum::<f64>().sqrt(), 0.0);
        far <= reach * reach
    }
}

const SQUARE: [[f64; 3]; 3] = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]];

impl Hull {
    fn of<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, r: usize) -> Hull {
        let mut hull = Hull { parts: Vec::new(), low: [0.0; 3], high: [0.0; 3], round: 0.0 };
        let Some(surface) = rows.surface(r) else {
            hull.takes(Part { at: [0.0; 3], axes: SQUARE, half: [rows.radii[r]; 3] });
            return hull;
        };
        for v in &surface.volumes {
            let half = if v.capsule { [v.half[1], v.half[0] + v.half[1], v.half[1]] } else { v.half };
            hull.takes(Part { at: v.centre, axes: v.axes, half });
        }
        for h in 0..rows.positions.len() {
            if h == r || row_of(rows.body_ids[h]) == r as i64 || !rows.is_part_of(h, rows.body_ids[r]) {
                continue;
            }
            let Some(part) = rows.surface(h) else { continue };
            let at = xform_inv(&rows.bases[r], sub(rows.positions[h], rows.positions[r]));
            let axis = xform_inv(&rows.bases[r], col_c(&rows.bases[h]));
            let long = part.volumes.iter().fold(0.0, |most, v| maxf(most, maxf(v.swept[3], -v.swept[2])));
            let half = [axis.x, axis.y, axis.z].map(|along| {
                let along = f64::from(along).abs();
                along * long + (1.0 - along * along).max(0.0).sqrt() * part.girth
            });
            hull.takes(Part { at: [at.x, at.y, at.z].map(f64::from), axes: SQUARE, half });
        }
        hull
    }

    fn takes(&mut self, part: Part) {
        for k in 0..3 {
            let reach = (0..3).map(|n| part.axes[n][k].abs() * part.half[n]).sum::<f64>();
            self.low[k] = minf(self.low[k], part.at[k] - reach);
            self.high[k] = maxf(self.high[k], part.at[k] + reach);
        }
        self.round = [0, 1, 2].map(|k| maxf(-self.low[k], self.high[k])).iter().map(|d| d * d).sum::<f64>().sqrt();
        self.parts.push(part);
    }

    // The way out (World, unit) from the hull lying as `pose` to a place `off` its middle, and how far that is, m: below zero inside it.
    fn to(&self, pose: &Pose, off: Vector3) -> (Vector3, f64) {
        let right = cross(pose.bow, pose.top);
        let at = [f64::from(dot(off, right)), f64::from(dot(off, pose.top)), -f64::from(dot(off, pose.bow))];
        let mut best = ([0.0; 3], f64::INFINITY);
        for part in &self.parts {
            let near = part.to(at);
            if near.1 < best.1 {
                best = near;
            }
        }
        let [x, y, z] = best.0.map(|n| n as f32);
        (add(add(scale(right, x), scale(pose.top, y)), scale(pose.bow, -z)), best.1)
    }

    // How far a place `off` its middle is from the hull lying as `pose`, m; further than `within` it is only told that.
    fn gap(&self, pose: &Pose, off: Vector3, within: f64) -> f64 {
        let right = cross(pose.bow, pose.top);
        let at = [f64::from(dot(off, right)), f64::from(dot(off, pose.top)), -f64::from(dot(off, pose.bow))];
        let past = [0, 1, 2].map(|k| at[k] - clampf(at[k], self.low[k], self.high[k])).iter().map(|d| d * d).sum::<f64>().sqrt();
        if past > within {
            return past;
        }
        self.parts.iter().filter(|part| part.reaches(at, within)).map(|part| part.to(at).1).fold(within, minf)
    }
}

impl Part {
    // The way out of it (the hull's frame, unit) to `at`, and how far that is, m: below zero inside it.
    fn to(&self, at: [f64; 3]) -> ([f64; 3], f64) {
        let d = [0, 1, 2].map(|k| at[k] - self.at[k]);
        let along = self.axes.map(|axis| (0..3).map(|k| axis[k] * d[k]).sum::<f64>());
        let past = [0, 1, 2].map(|n| along[n].abs() - self.half[n]);
        let deep = (0..3).fold(0, |most, n| if past[n] > past[most] { n } else { most });
        let (out, far) = if past[deep] > 0.0 {
            let out = [0, 1, 2].map(|n| maxf(past[n], 0.0));
            (out, out.iter().map(|x| x * x).sum::<f64>().sqrt())
        } else {
            ([0, 1, 2].map(|n| if n == deep { 1.0 } else { 0.0 }), past[deep])
        };
        let size = if far > 0.0 { far } else { 1.0 };
        let way = [0, 1, 2].map(|k| (0..3).map(|n| self.axes[n][k] * out[n].copysign(along[n]) / size).sum::<f64>());
        (way, far)
    }
}

// A civilian near it: where it is from the ship's middle, how it moves (rows' frame), its size and the gap between the two now, m.
#[derive(Clone, Copy, Debug)]
struct Passer {
    off: Vector3,
    drift: Vector3,
    radius: f64,
    start: f64,
}

impl Passer {
    // One seen `off` the ship. One that would run into the ship even if that lay still goes round it by itself.
    fn seen(hull: &Hull, pose: &Pose, off: Vector3, drift: Vector3, radius: f64, stretch: f64) -> Passer {
        let within = ROOM_M + SPARE_M + radius;
        let start = hull.gap(pose, off, within) - radius;
        let mut passer = Passer { off, drift, radius, start };
        let mut t = 0.0;
        for (count, step) in STEPS {
            for _ in 0..count {
                t += step * stretch;
                let there = add(off, scale(drift, t as f32));
                if hull.gap(pose, there, within) - radius + SLACK_M >= minf(ROOM_M, start) {
                    continue;
                }
                if t > ITS_OWN_S {
                    let toward = scale(hull.to(pose, off).0, -1.0);
                    passer.drift = sub(drift, scale(toward, dot(drift, toward).max(0.0)));
                }
                return passer;
            }
        }
        passer
    }
}

// What a look ahead asks: the ship on row `r` of `rows`, its hull and helm, and the civilians near it.
struct Look<'a> {
    spec: HelmSpec,
    hull: Hull,
    near: Vec<Passer>,
    rows: &'a Rows,
    r: usize,
    stretch: f64,
    flipping: bool,
}

impl<'a> Look<'a> {
    // Capital `k` of `job` on row `r`, that fights `target` and is to fly `mps`, on a helm of `spec`; none with no civilian near enough to
    // matter. One that `preys` minds no hostile one.
    #[allow(clippy::too_many_arguments)]
    fn round<F: Fn(i64) -> i64>(
        job: &CapitalJob,
        k: usize,
        rows: &'a Rows,
        row_of: &F,
        r: usize,
        target: i64,
        mps: f64,
        spec: HelmSpec,
        preys: bool,
    ) -> Option<Look<'a>> {
        let e = &job.entries[k];
        let stretch = stretch(&spec);
        let own_mps = maxf(f64::from(length(rows.velocities[r])), mps);
        let hostile_left = |j: usize| {
            job.hostile(rows, rows.faction_ix[r], j) && (preys || rows.body_ids[j] == target || rows.body_ids[j] == e.status.ordered)
        };
        let mut hull: Option<Hull> = None;
        let mut near: Vec<Passer> = Vec::new();
        for j in 0..rows.positions.len() {
            if !rows.is_civilian(j) || j == r || ignored(rows, j) || !rows.rigid[j] {
                continue;
            }
            let (off, drift) = (sub(rows.positions[j], rows.positions[r]), rows.velocities[j]);
            let reach = (own_mps + f64::from(length(drift))) * AHEAD_S * stretch + rows.radii[r] + rows.radii[j] + ROOM_M + SPARE_M;
            if f64::from(length(off)) > reach || hostile_left(j) {
                continue;
            }
            let hull = hull.get_or_insert_with(|| Hull::of(rows, row_of, r));
            near.push(Passer::seen(hull, &Pose::of(rows, r), off, drift, rows.radii[j], stretch));
        }
        Some(Look { spec, hull: hull?, near, rows, r, stretch, flipping: e.helm.flipping })
    }

    // Away from civilian `n`, by the shortest way.
    fn away_from(&self, n: usize) -> Vector3 {
        let (pose, passer) = (Pose::of(self.rows, self.r), &self.near[n]);
        scale(self.hull.to(&pose, passer.off).0, -1.0)
    }

    // The steps it looks ahead in, each its length and its end, s.
    fn steps(&self) -> impl Iterator<Item = (f64, f64)> {
        let mut t = 0.0;
        let stretch = self.stretch;
        STEPS.into_iter().chain([LONGER]).flat_map(|(count, step)| std::iter::repeat_n(step, count)).map(move |step| {
            t += step * stretch;
            (step * stretch, t)
        })
    }

    // The ship as it lies and turns at the end of each step while it takes up `order`'s heading: the same for every velocity as long as it
    // does not turn about to brake.
    fn swing(&self, order: &Order) -> Vec<Flown> {
        let mut ship = self.ship();
        self.steps()
            .map(|(step, _)| {
                ship.turn(&self.spec, order.heading, order.up, step);
                ship
            })
            .collect()
    }

    // The ship as it is now; its roll is flown apart from its turn.
    fn ship(&self) -> Flown {
        let (pose, spin) = (Pose::of(self.rows, self.r), self.rows.angular[self.r]);
        let spin = sub(spin, scale(pose.bow, dot(spin, pose.bow)));
        Flown { pose, spin, velocity: self.rows.velocities[self.r], moved: Vector3::ZERO, flipping: self.flipping }
    }

    // What the ship meets as it takes up `order`, turning as `swing`: who comes nearer than `room` (or than now, when that is less) first,
    // and how long everybody keeps `TIGHT_M`. `longer` looks further ahead for the first of the two.
    fn along(&self, order: &Order, swing: &[Flown], room: f64, longer: bool) -> Seen {
        let mut ship = self.ship();
        let mut seen = Seen { first: None, clear_s: f64::INFINITY, met: 0 };
        let mut about = false;
        let most_mps = 1.2 * maxf(f64::from(length(ship.velocity)), f64::from(length(order.wish))) + 1.0;
        let mut soonest = vec![0.0; self.near.len()]; // when each can be near at all, s
        for ((step, t), as_swung) in self.steps().zip(swing) {
            let further = t > 1.02 * AHEAD_S * self.stretch;
            if further && (seen.first.is_some() || !longer) {
                break;
            }
            let face = ship.push(&self.spec, order, step);
            about |= ship.flipping;
            if about {
                ship.turn(&self.spec, face, order.up, step);
            } else {
                (ship.pose, ship.spin) = (as_swung.pose, as_swung.spin);
            }
            for (n, p) in self.near.iter().enumerate() {
                if t < soonest[n] {
                    continue;
                }
                let off = sub(add(p.off, scale(p.drift, t as f32)), ship.moved);
                // Once somebody is too near for `room`, only `TIGHT_M` is still asked.
                let (wide, tight) = (minf(room, p.start), minf(TIGHT_M, p.start));
                let least = if seen.first.is_none() { wide } else { tight };
                let far = f64::from(length(off)) - self.hull.round - p.radius - least;
                if far > 0.0 {
                    soonest[n] = t + far / (most_mps + f64::from(length(p.drift)));
                    continue;
                }
                let gap = self.hull.gap(&ship.pose, off, least + p.radius) - p.radius + SLACK_M;
                if gap < wide {
                    seen.first.get_or_insert(n);
                }
                if gap < tight && !further {
                    (seen.clear_s, seen.met) = (t, n);
                    return seen;
                }
            }
        }
        seen
    }
}

// What a course meets: the first civilian it passes too near, if any, and how long it stays clear of them all, s (infinite: as far as
// it looks), until which one.
struct Seen {
    first: Option<usize>,
    clear_s: f64,
    met: usize,
}

// The ship as it is flown ahead: how it lies, turns, moves, how far it has come, and whether it is turned about to brake.
#[derive(Clone, Copy, Debug)]
struct Flown {
    pose: Pose,
    spin: Vector3,
    velocity: Vector3,
    moved: Vector3,
    flipping: bool,
}

impl Flown {
    // Its way in `step` seconds on its helm (`capital_helm::command`), in one go, and where its bow is to turn meanwhile.
    fn push(&mut self, spec: &HelmSpec, order: &Order, step: f64) -> Vector3 {
        let cap = &spec.cap;
        let dv = sub(order.wish, self.velocity);
        let aft = -f64::from(dot(dv, order.heading));
        let steady = order.steady && spec.weak_retros;
        self.flipping = if spec.retros || spec.gravitic || steady {
            false
        } else if self.flipping {
            f64::from(length(dv)) > FLIP_EXIT_MPS && aft > 0.0
        } else {
            aft > FLIP_ENTER_MPS
        };
        let face = if self.flipping { unit_or(dv, order.heading) } else { order.heading };
        // Its engines, as it lies.
        let right = cross(self.pose.bow, self.pose.top);
        let axis = |way: Vector3, plus: f64, minus: f64| {
            let wanted = f64::from(dot(dv, way)) / HORIZON_S;
            scale(way, clampf(wanted, -minus, plus) as f32)
        };
        let back = if spec.retros || spec.gravitic || steady || self.flipping && spec.weak_retros { cap.a_retro } else { 0.0 };
        let push = add(add(axis(self.pose.bow, cap.a_main, back), axis(right, cap.a_rcs_x, cap.a_rcs_x)), axis(self.pose.top, cap.a_rcs_y, cap.a_rcs_y));
        let gains = scale(push, minf(step, HORIZON_S) as f32);
        self.moved = add(self.moved, scale(add(self.velocity, scale(gains, 0.5)), step as f32));
        self.velocity = add(self.velocity, gains);
        face
    }

    // Its turn onto `face` in `step` seconds: paced so that it can stop there, a half turn about its own top.
    fn turn(&mut self, spec: &HelmSpec, face: Vector3, up: Vector3, step: f64) {
        let cap = &spec.cap;
        let alpha = maxf(minf(f64::from(cap.alpha_max.x), f64::from(cap.alpha_max.y)), 1e-6);
        let rate = minf(f64::from(cap.rate_max.x), f64::from(cap.rate_max.y));
        let angle = between(self.pose.bow, face);
        let about = if dot(self.pose.bow, face) < -0.98 { scale(self.pose.top, -1.0) } else { unit_or(cross(self.pose.bow, face), Vector3::ZERO) };
        let gain = minf(K_FACE, TURN_MARGIN * (2.0 * alpha / maxf(angle, 1e-6)).sqrt());
        let wanted = scale(about, minf(minf(rate, gain * angle), angle / step) as f32);
        let change = sub(wanted, self.spin);
        let most = (alpha * step) as f32;
        self.spin = if length(change) > most { add(self.spin, scale(normalized(change), most)) } else { wanted };
        self.pose = self.pose.turned(scale(self.spin, step as f32));
        // Its roll onto the top it is told, or level.
        let level = if length(up) > 1e-6 { up } else { UP };
        let across = sub(level, scale(self.pose.bow, dot(level, self.pose.bow)));
        if length(across) > 0.3 {
            let across = normalized(across);
            let rolls = between(self.pose.top, across);
            let share = minf(1.0, TURN_MARGIN * f64::from(cap.rate_max.z) * step / maxf(rolls, 1e-6));
            let top = add(self.pose.top, scale(sub(across, self.pose.top), share as f32));
            let square = sub(top, scale(self.pose.bow, dot(top, self.pose.bow)));
            self.pose.top = unit_or(square, self.pose.top);
        }
    }
}

#[cfg(test)]
mod tests;
