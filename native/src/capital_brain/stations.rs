//! A capital ship's way round the stations, wrecks and jumpgates ahead (§22.25): a station is kilometers of hull that stays where it is, so at
//! every think the course the helm is to fly is looked along for as far as the ship needs to turn off it, and one that comes too near
//! a station's frame, its turning drum or its long parts is bent to the nearest straight line that passes with room.
//!
//! - **How far ahead.** The time it takes to turn its bow a quarter turn and slide past the station's girth on its mains, at
//!   the speed it has; in a fight or on the way to an exit no further than it goes.
//! - **Fields** of rocks a hull is too big to thread (`fields`) stand in its way as a station does, but for what lies inside one.
//! - **The arms of a jumpgate** count as a station does. Only a ship on its way in through the mouth is let near them: its control flies it.
//! - **Jump points** count from their announcement until they fold (`points`), for all but the ships that go through them.
//! - **Wrecks** of capitals count too, led by their drift: they steer clear of nobody.
//! - **Which side.** The clear line nearest its way, of those the one nearest how it already flies; it keeps that line until
//!   its own way is clear again, so it never swings from side to side.
//! - **Where its way ends before or beside the station,** it goes round nothing but comes no faster than it can stop with room, its
//!   bow kept on its way (its side thrusters stop a big hull too late) until it is slow enough to turn as its fight wants.
//! - **Room.** The ship's own length to every side, however it lies. Nearer than that already (a launch, a fight at the
//!   hull), it only comes no nearer. Lying against the hull it does not turn, which would swing its length into it: it slides
//!   off, its bow as told.
//! - **How.** It turns and does not slow, as round rocks (`rocks`), whose detour is worked out on top of this one; only a hull with
//!   retros that comes on a station too near to turn off in time slows first. Drifting at the station with its way clear, it
//!   turns its mains onto the change.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use std::f64::consts::{FRAC_PI_2, PI, TAU};

use godot::builtin::{Basis, Vector3};

use super::attitude::{nose, unit_or};
use super::fields::Placed;
use super::points::Points;
use super::clear_shot::{LIT_COS, SETTING_OFF, between, facing, push, turn_s};
use super::rocks::{LEAN_MAX_RAD, bent_heading};
use crate::brain_maths::lean_toward;
use crate::capital_helm::{HORIZON_S, HelmSpec};
use crate::kernels::pilot::tie_angle;
use crate::rows::{FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_TIER, Rows};
use crate::surface::{into_body, sweep};
use crate::v3::{RIGHT, UP, add, clampf, cross, dot, length, maxf, minf, normalized, scale, sub};

/// Room kept from a station past the ship's own sphere, m.
pub const PAD_M: f64 = 60.0;
/// The look-ahead's bounds, s.
pub const LOOK_MIN_S: f64 = 30.0;
pub const LOOK_MAX_S: f64 = 240.0;
/// Below this speed, m/s, it goes nowhere.
const MOVING_MPS: f64 = 3.0;
/// The shares of its room it tries when it starts nearer than the whole.
const ROOMS: [f64; 4] = [1.0, 0.7, 0.45, 0.25];
/// A new line is given this much more room than it needs, a line it already flies this much less.
const NEW_ROOM: f64 = 1.15;
const KEPT_ROOM: f64 = 0.9;
/// The way it still flies while it turns onto its line is judged by this share of its room.
const OWN_ROOM: f64 = 0.8;
/// The cones round the wished way a search tries, degrees, nearest first, and the bearings tried on each.
const CONES_DEG: [f64; 10] = [6.0, 12.0, 20.0, 30.0, 42.0, 56.0, 72.0, 90.0, 115.0, 145.0];
const BEARINGS: usize = 8;
/// Nearer a hull than this share of its room it lies against it: turning, it would swing its bow or stern into it.
const AGAINST: f64 = 0.5;
/// How fast it slides off a hull it lies against, m/s, and how far off it looks for a place, as shares of its room.
const OFF_MPS: f64 = 10.0;
const OFF_SHARES: [f64; 4] = [0.25, 0.5, 1.0, 2.0];
/// A line it flies further than this off its way is given up (cosine of 110 degrees).
const GIVEN_UP_COS: f32 = -0.34;
/// The share of its brakes a stop beside a station is planned with, and the drift off its way, m/s, that is a danger.
const BRAKE_SHARE: f64 = 0.7;
const DRIFT_MPS: f64 = 10.0;
/// The share of its wished speed that is slow enough to turn before a station, however near.
const SLOW: f64 = 0.15;
/// The bow on its line (cosine), and the stern (then it brakes on its mains).
const ON_LINE_COS: f32 = 0.95;
const ASTERN_COS: f32 = -0.5;

/// What the ship's helm is to fly: the bow toward `heading` (World, unit; zero: as it lies) at `wish` (the rows' frame, against
/// the World's rest), `to_go` m of it (infinite when it just flies on), and the line it flies now in place of it, if any.
/// `waits`: its captain looks for a place to fire from past what stands ahead, so it only stops in time and is not led round.
#[derive(Clone, Copy, Debug)]
pub struct Course {
    pub heading: Vector3,
    pub wish: Vector3,
    pub to_go: f64,
    pub waits: bool,
    pub previous: Option<Vector3>,
}

/// What stands in a ship's way beside the hulls of the rows: the asteroid fields it cannot thread, the jumpgates' arms, a row a gate,
/// and the jump points.
pub struct Fixed<'a> {
    pub fields: &'a [Placed<'a>],
    pub gates: &'a Rows,
    pub points: &'a Points,
    /// Whether the stations and wrecks count too: not for `past_points`.
    pub hulls: bool,
}

/// The bow and velocity (rows' frame) that take the ship on row `r` (a hull of `spec`, its seeded tie `tie_hash`) past the
/// stations and what else is `fixed` ahead of `course`, or none when its way is clear. `row_of` is the row of a body (-1 none).
pub fn detour<F: Fn(i64) -> i64>(
    spec: &HelmSpec,
    rows: &Rows,
    row_of: &F,
    r: usize,
    fixed: &Fixed,
    course: &Course,
    tie_hash: i64,
) -> Option<(Vector3, Vector3)> {
    let (own, wish) = (rows.velocities[r], course.wish);
    let (own_mps, wish_mps) = (f64::from(length(own)), f64::from(length(wish)));
    // Its course is weighed at the speed it already has when that is more.
    let speed = maxf(wish_mps, own_mps);
    if speed < MOVING_MPS {
        return None;
    }
    let sky = Sky::around(spec, rows, row_of, r, fixed, speed);
    if sky.hulls.is_empty() && sky.fields.is_empty() {
        return None;
    }
    let cap = &spec.cap;
    let way = normalized(wish);
    let goes = wish_mps >= MOVING_MPS;
    let ahead = minf(sky.far_m, course.to_go);
    let spare = if course.previous.is_some() { NEW_ROOM } else { 1.0 };
    let open_m = if goes { sky.free_m(way, sky.far_m, 1.0) } else { sky.far_m };
    let clear = !goes || sky.free_m(way, ahead, spare) >= ahead;
    if goes && !clear && sky.against {
        // Its captain, looking for a place to fire from, backs off by itself.
        let off = if course.waits { Vector3::ZERO } else { scale(sky.way_off(way, tie_hash), minf(speed, OFF_MPS) as f32) };
        return Some((course.heading, off));
    }
    if course.waits {
        return if goes && open_m < sky.far_m { stops(spec, &rows.bases[r], own, course, open_m) } else { None };
    }
    if goes && course.to_go < sky.far_m && open_m < sky.far_m && (clear || sky.beside(add(sky.at, scale(way, course.to_go as f32)))) {
        return stops(spec, &rows.bases[r], own, course, open_m);
    }
    if clear {
        // Its way is clear, but it may still drift at the station: then its mains push it onto its way, unless its hull, lying as
        // it is told to, sheds that in time.
        let change = sub(wish, own);
        if spec.gravitic || own_mps < MOVING_MPS || f64::from(length(change)) < DRIFT_MPS {
            return None;
        }
        let told = if f64::from(length(course.heading)) > 0.5 { course.heading } else { nose(&rows.bases[r]) };
        let sheds = push(spec, &facing(&rows.bases[r], told), normalized(change));
        let sheds_m = own_mps * f64::from(length(change)) / (2.0 * BRAKE_SHARE * maxf(sheds, 1e-3));
        if sky.free_m(own, sheds_m, 1.0) >= sheds_m {
            return None;
        }
        let stop_m = own_mps * quarter_turn_s(spec) + own_mps * own_mps / (2.0 * maxf(cap.a_main, 1e-3));
        return (sky.free_m(own, stop_m, 1.0) < stop_m).then(|| (normalized(change), wish));
    }
    // As round a rock it only turns, but a hull with retros takes its wished speed: leaning, its mains would drive it faster.
    let slows = spec.retros && !spec.gravitic;
    let speed = if slows { wish_mps } else { speed };
    // Each line is judged from where the ship will be on it: it flies on while it turns its mains round and burns.
    let bow = nose(&rows.bases[r]);
    let onto = |line: Vector3| onto_s(spec, bow, sub(scale(line, speed as f32), own));
    let led = |line: Vector3| {
        let (turn_s, burn_s) = onto(line);
        scale(own, (turn_s + 0.5 * burn_s) as f32)
    };
    let kept = course.previous.map(|v| (f64::from(length(v)), normalized(v))).filter(|&(mps, line)| {
        mps > MOVING_MPS && dot(line, way) > GIVEN_UP_COS && sky.free_from_m(led(line), line, sky.far_m, KEPT_ROOM) >= sky.far_m
    });
    let line = kept.map(|k| k.1).or_else(|| sky.past_edge(way, &led)).unwrap_or_else(|| sky.clear_way(way, own, tie_hash, &led));
    let v = scale(line, speed as f32);
    let bent = bent_heading(spec, course.heading, wish, v);
    if spec.gravitic {
        return Some((bent, v));
    }
    let accel = scale(sub(v, own), (1.0 / HORIZON_S) as f32);
    let leans = lean_toward(bent, accel, minf(cap.a_rcs_x, cap.a_rcs_y), LEAN_MAX_RAD);
    if slows {
        // Too near to get onto its line in time it first slows, its bow on its way; slow, it turns first and then burns, or its
        // mains would drive it at the station.
        let ((turn_s, burn_s), on) = (onto(line), unit_or(own, way));
        let late = own_mps * (turn_s + burn_s) > sky.free_m(own, sky.far_m, OWN_ROOM);
        if late && own_mps > SLOW * wish_mps && dot(bow, on) > ON_LINE_COS {
            return Some((on, Vector3::ZERO));
        }
        if own_mps < SETTING_OFF * wish_mps && dot(bow, leans) < LIT_COS {
            return Some((leans, Vector3::ZERO));
        }
    }
    Some((leans, v))
}

/// `detour` past the jump points alone, for a ship told `heading` and `wish` whose captain minds the stations and wrecks itself.
pub fn past_points(spec: &HelmSpec, rows: &Rows, r: usize, points: &Points, (heading, wish): (Vector3, Vector3), previous: Option<Vector3>, tie_hash: i64) -> Option<(Vector3, Vector3)> {
    let fixed = Fixed { fields: &[], gates: &Rows::default(), points, hulls: false };
    detour(spec, rows, &|_| -1, r, &fixed, &Course { heading, wish, to_go: f64::INFINITY, waits: false, previous }, tie_hash)
}

// The course of a ship with a station `open_m` along its way, the hull lying as `basis`, flying at `own`: none while it could stop
// from there in the attitude it is told, else its bow on its way and no faster than its retros can stop.
fn stops(spec: &HelmSpec, basis: &Basis, own: Vector3, course: &Course, open_m: f64) -> Option<(Vector3, Vector3)> {
    let (way, wish_mps) = (normalized(course.wish), f64::from(length(course.wish)));
    let own_mps = maxf(f64::from(dot(own, way)), 0.0);
    let from = |brake: f64, left_m: f64| (2.0 * BRAKE_SHARE * brake * maxf(left_m, 0.0)).sqrt();
    let told = if f64::from(length(course.heading)) > 0.5 { course.heading } else { nose(basis) };
    if maxf(own_mps, wish_mps) <= from(push(spec, &facing(basis, told), way), open_m) {
        return None;
    }
    if spec.gravitic {
        let most = from(minf(spec.cap.a_retro, minf(spec.cap.a_rcs_x, spec.cap.a_rcs_y)), open_m);
        return (wish_mps > most).then(|| (course.heading, scale(way, most as f32)));
    }
    // It brakes on its retros, or on its mains when its stern lies that way or it has none (the helm then flips it).
    let bow = nose(basis);
    let astern = dot(bow, way) < ASTERN_COS;
    let (line, brake) = if astern { (scale(way, -1.0), spec.cap.a_main) } else { (way, if spec.retros { spec.cap.a_retro } else { spec.cap.a_main }) };
    let turns_s = turn_s(spec, if spec.retros || astern { between(bow, line) } else { PI });
    let most = from(brake, open_m - own_mps * turns_s);
    let on_line = dot(told, line) > ON_LINE_COS;
    if wish_mps <= most && on_line {
        return None;
    }
    Some((if on_line { told } else { line }, scale(way, minf(wish_mps, most) as f32)))
}

/// The look-ahead of a hull flying `spec`'s helm with a sphere of `radius` at a station that reaches `girth` off its axis, s.
pub fn look_ahead_s(spec: &HelmSpec, radius: f64, girth: f64) -> f64 {
    let cap = &spec.cap;
    let push = maxf(maxf(cap.a_main, minf(cap.a_rcs_x, cap.a_rcs_y)), 1e-3);
    clampf(quarter_turn_s(spec) + (2.0 * (girth + radius + PAD_M) / push).sqrt(), LOOK_MIN_S, LOOK_MAX_S)
}

// How long it takes a hull with its bow along `bow` to change its velocity by `change` on its mains: to turn onto it, and to burn, s.
fn onto_s(spec: &HelmSpec, bow: Vector3, change: Vector3) -> (f64, f64) {
    let cap = &spec.cap;
    let mps = f64::from(length(change));
    if spec.gravitic || mps < MOVING_MPS {
        return (0.0, mps / maxf(minf(cap.a_rcs_x, cap.a_rcs_y), 1e-3));
    }
    (turn_s(spec, minf(between(bow, change), LEAN_MAX_RAD)), mps / maxf(cap.a_main, 1e-3))
}

// How long it takes to turn its bow a quarter turn from rest, s.
fn quarter_turn_s(spec: &HelmSpec) -> f64 {
    let cap = &spec.cap;
    let rate = maxf(minf(f64::from(cap.rate_max.x), f64::from(cap.rate_max.y)), 1e-3);
    let alpha = maxf(minf(f64::from(cap.alpha_max.x), f64::from(cap.alpha_max.y)), 1e-4);
    FRAC_PI_2 / rate + rate / alpha
}

/// Whether a station, a wreck or an arm of one of `gates` comes within `wide` of the straight way from `from` to `to`, m (the rows'
/// places, now).
pub fn on_way<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, gates: &Rows, from: Vector3, to: Vector3, wide: f64) -> bool {
    (0..rows.positions.len()).any(|h| stands(rows, row_of, h) && enters(rows, h, from, to, wide).is_some())
        || (0..gates.positions.len()).any(|g| enters(gates, g, from, to, wide).is_some())
}

// Whether row `h` is a hull that steers clear of nobody: a station's, or a capital's wreck.
fn stands<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, h: usize) -> bool {
    let Some(surface) = rows.surface(h) else {
        return false;
    };
    if rows.flags[h] & FLAG_HULL_ACTIVE == 0 || rows.flags[h] & FLAG_TIER != 0 {
        return false;
    }
    // A capital's turning part is named by its ship, which flies and has a captain of its own; a station's body does neither.
    let ship = if surface.named_by != 0 { surface.named_by } else { rows.body_ids[h] };
    let body = usize::try_from(row_of(ship)).ok().filter(|&b| b < rows.positions.len()).unwrap_or(h);
    !rows.rigid[body] || rows.flags[body] & FLAG_HULK != 0
}

// A station, a wreck or a gate's arms: the rows it is in, its row, and the room the ship keeps from it, m.
struct Hull<'a> {
    rows: &'a Rows,
    row: usize,
    room: f64,
}

// The stations, wrecks and gates a ship at `at` could meet, and how far it looks, m.
struct Sky<'a> {
    at: Vector3,
    hulls: Vec<Hull<'a>>,
    fields: Vec<(Placed<'a>, f64)>,
    far_m: f64,
    /// The room it wants, m, and whether it lies against a hull (`AGAINST`).
    room: f64,
    against: bool,
    /// The speed it flies at, m/s: what drifts is led by the time a way takes.
    speed: f64,
}

impl Hull<'_> {
    fn enters(&self, a: Vector3, b: Vector3, wide: f64) -> Option<f64> {
        enters(self.rows, self.row, a, b, wide)
    }
}

impl<'a> Sky<'a> {
    fn around<F: Fn(i64) -> i64>(spec: &HelmSpec, rows: &'a Rows, row_of: &F, r: usize, fixed: &Fixed<'a>, speed: f64) -> Self {
        let at = rows.positions[r];
        let radius = rows.radii[r];
        let room = radius + PAD_M;
        let mut sky = Sky { at, hulls: Vec::new(), fields: Vec::new(), far_m: 0.0, room, against: false, speed };
        let hulls = (0..rows.positions.len()).filter(|&h| fixed.hulls && h != r && stands(rows, row_of, h)).map(|h| (rows, h));
        let gates = fixed.gates;
        for (rows, h) in hulls.chain((0..gates.positions.len()).map(|g| (gates, g))).chain(fixed.points.of(rows.body_ids[r])) {
            let Some(surface) = rows.surface(h) else {
                continue;
            };
            let look_m = speed * look_ahead_s(spec, radius, surface.girth);
            if f64::from(length(sub(rows.positions[h], at))) > look_m + rows.radii[h] + room {
                continue;
            }
            sky.far_m = maxf(sky.far_m, look_m);
            let own_room = ROOMS.iter().map(|share| share * room).find(|&wide| enters(rows, h, at, at, wide * NEW_ROOM).is_none());
            sky.against |= own_room.is_none_or(|own| own < AGAINST * room);
            sky.hulls.push(Hull { rows, row: h, room: own_room.unwrap_or(0.0) });
        }
        for field in fixed.fields {
            let look_m = speed * look_ahead_s(spec, radius, field.girth());
            let off = field.outside_m(at);
            // One it stands in is behind it already: the way out is `fields`' to say.
            if off <= 0.0 || off > look_m + room {
                continue;
            }
            sky.far_m = maxf(sky.far_m, look_m);
            let own_room = ROOMS.iter().map(|share| share * room).find(|wide| off > wide * NEW_ROOM);
            sky.fields.push((*field, own_room.unwrap_or(0.0)));
        }
        sky
    }

    // How far of `far_m` along `v` the ship gets before it comes nearer a station than `share` of its room, m.
    fn free_m(&self, v: Vector3, far_m: f64, share: f64) -> f64 {
        self.free_from_m(Vector3::ZERO, v, far_m, share)
    }

    // The same from the place `off` its own it reaches first.
    fn free_from_m(&self, off: Vector3, v: Vector3, far_m: f64, share: f64) -> f64 {
        let from = add(self.at, off);
        let to = add(from, scale(normalized(v), far_m as f32));
        let time_s = (far_m / self.speed) as f32;
        let hulls = self.hulls.iter().fold(1.0, |least, h| {
            let led = if h.rows.rigid[h.row] { sub(to, scale(h.rows.velocities[h.row], time_s)) } else { to };
            minf(least, h.enters(from, led, h.room * share).unwrap_or(1.0))
        });
        far_m * self.fields.iter().fold(hulls, |least, (f, room)| minf(least, f.enters(from, to, room * share).unwrap_or(1.0)))
    }

    // Whether a place lies nearer a station than its room.
    fn beside(&self, p: Vector3) -> bool {
        self.hulls.iter().any(|h| h.enters(p, p, h.room).is_some()) || self.fields.iter().any(|(f, room)| f.outside_m(p) < *room)
    }

    // The way past the nearest edge of the field ahead that lets it through, or none: a field is wide, and a line that is merely
    // clear for now may run along its face.
    fn past_edge(&self, way: Vector3, led: &impl Fn(Vector3) -> Vector3) -> Option<Vector3> {
        let to = add(self.at, scale(way, self.far_m as f32));
        let (field, _) = self.fields.iter().find(|(f, room)| f.enters(self.at, to, *room).is_some())?;
        field.sides(self.at, way).into_iter().find_map(|side| {
            let bent = |cone: f64| {
                let (sin, cos) = libm::sincos(cone.to_radians());
                add(scale(way, cos as f32), scale(side, sin as f32))
            };
            CONES_DEG.into_iter().filter(|cone| *cone <= 90.0).map(bent).find(|&line| self.free_from_m(led(line), line, self.far_m, NEW_ROOM) >= self.far_m)
        })
    }

    // The direction nearest `way` that soonest takes it off the hull it lies against, to where it no longer does.
    fn way_off(&self, way: Vector3, tie_hash: i64) -> Vector3 {
        let least = AGAINST * NEW_ROOM * self.room;
        let free = |line: &Vector3, far_m: f64| {
            let p = add(self.at, scale(*line, far_m as f32));
            !self.hulls.iter().any(|h| h.enters(p, p, least).is_some())
        };
        let lines: Vec<Vector3> = CONES_DEG.iter().flat_map(|&cone| round(way, cone, tie_hash)).collect();
        let found = OFF_SHARES.iter().find_map(|share| lines.iter().find(|line| free(line, share * self.room)));
        found.copied().unwrap_or(scale(way, -1.0))
    }

    // The direction nearest `way` with a clear line, cone by cone, of a cone's clear ones the one nearest how it flies; with none
    // clear, the one that goes furthest, or back. `led` is how far off its place it is by the time it flies a line;
    // with none clear from there, the lines from its place are tried.
    fn clear_way(&self, way: Vector3, own: Vector3, tie_hash: i64, led: &dyn Fn(Vector3) -> Vector3) -> Vector3 {
        let mut furthest = (0.0, scale(way, -1.0));
        for leads in [true, false] {
            for cone in CONES_DEG {
                let mut best: Option<(f32, Vector3)> = None;
                for line in round(way, cone, tie_hash) {
                    let free_m = self.free_from_m(if leads { led(line) } else { Vector3::ZERO }, line, self.far_m, NEW_ROOM);
                    if free_m > furthest.0 {
                        furthest = (free_m, line);
                    }
                    let near = dot(line, own);
                    if free_m >= self.far_m && best.is_none_or(|(b, _)| near > b) {
                        best = Some((near, line));
                    }
                }
                if let Some((_, line)) = best {
                    return line;
                }
            }
        }
        furthest.1
    }
}

// The directions `cone` degrees off `way`, from its seeded bearing on.
pub(super) fn round(way: Vector3, cone: f64, tie_hash: i64) -> impl Iterator<Item = Vector3> {
    let side = normalized(cross(way, if f64::from(dot(way, UP)).abs() < 0.9 { UP } else { RIGHT }));
    let up = cross(side, way);
    let (sin, cos) = libm::sincos(cone.to_radians());
    let turn = tie_angle(tie_hash);
    (0..BEARINGS).map(move |k| {
        let (bs, bc) = libm::sincos(turn + TAU * k as f64 / BEARINGS as f64);
        normalized(add(scale(way, cos as f32), add(scale(side, (sin * bc) as f32), scale(up, (sin * bs) as f32))))
    })
}

// The share of the way from `a` to `b` at which it comes within `wide` of hull `h`, or none. A turning drum counts as the round it
// sweeps, so no way leads through a gap that will have turned shut.
fn enters(rows: &Rows, h: usize, a: Vector3, b: Vector3, wide: f64) -> Option<f64> {
    let surface = rows.surface(h)?;
    let place = |p: Vector3| into_body(&rows.bases[h], rows.positions[h], p);
    let (a, b) = (place(a), place(b));
    if surface.spin_rad_s == 0.0 {
        return sweep(surface, a, b, wide).map(|(share, _)| share);
    }
    surface.volumes.iter().filter_map(|v| enters_round(a, b, v.swept[1] + wide, v.swept[2] - wide, v.swept[3] + wide)).reduce(minf)
}

// The share of the way from `a` to `b` (a hull's own frame) at which it enters the round of radius `wide` about the hull's z axis
// from `low` to `high` along it, or none; 0 when it starts inside.
fn enters_round(a: [f64; 3], b: [f64; 3], wide: f64, low: f64, high: f64) -> Option<f64> {
    let d = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
    let (mut from, mut to) = (0.0, 1.0);
    if d[2].abs() < 1e-9 {
        if a[2] < low || a[2] > high {
            return None;
        }
    } else {
        let (s, e) = ((low - a[2]) / d[2], (high - a[2]) / d[2]);
        from = maxf(from, minf(s, e));
        to = minf(to, maxf(s, e));
    }
    // Where it is as near the axis as `wide`: a quadratic in the share.
    let (aa, bb, cc) = (d[0] * d[0] + d[1] * d[1], a[0] * d[0] + a[1] * d[1], a[0] * a[0] + a[1] * a[1] - wide * wide);
    if aa < 1e-9 {
        if cc > 0.0 {
            return None;
        }
    } else {
        let root = bb * bb - aa * cc;
        if root < 0.0 {
            return None;
        }
        from = maxf(from, (-bb - root.sqrt()) / aa);
        to = minf(to, (-bb + root.sqrt()) / aa);
    }
    (from <= to).then_some(from)
}

#[cfg(test)]
mod tests;
