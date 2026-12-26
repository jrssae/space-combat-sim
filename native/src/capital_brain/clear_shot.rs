//! A capital moves for a clear shot (Q239, §22.23): its guns hold for a friendly capital or station in their line
//! (`friend_lane`), so a captain whose line to its target stays blocked slides, climbs or, when that is sooner, turns and
//! flies round to the nearest place whose line is clear.
//!
//! - **Blocked.** More than half the firepower that bears on its target in reach would meet a friendly big hull's real surface.
//!   Craft never count (they pass), nor does a wreck. Closing in, it minds only what stands in its own way too.
//! - **When.** After a few seconds of it, a little different for each ship, unless the line clears by itself. Each move or
//!   vain search doubles the wait, so two ships never dance round each other, until its line has stayed clear for a while.
//! - **Where.** To a place round its target, at its range or, further off than it fights from, at the range it fights at; past a
//!   station too broad for that, somewhat further off, from where it closes in again. The place it reaches soonest of eight
//!   bearings and a ladder of distances, then the nearest that serves: its line there is clear with room to spare, the way
//!   meets no hull (moving ones led) nor rock, and it does not come to lie in a friend's line of fire. A friend on such a move
//!   counts as already where it is going, too. Past a ship it looks for a short way first: ships move on by themselves.
//! - **How much.** A search asks about two hundred surfaces a think and goes on at the next one, so no think takes long.
//! - **How.** Straight there: a big hull turns too slowly to hold a bend. The think takes the way's velocity in place of its own
//!   closing. Its facing stays, but for a move so long that turning its mains onto it is sooner: then it turns, burns, brakes
//!   and turns back, and a flank it shows its target stays toward it. It is there as soon as its line is clear, and brakes.
//!   Blocked, it does not close into what stands ahead; what it lies against, or what leaves it no room to turn, it backs off
//!   from. The detour round rocks comes after all this and wins.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use std::cell::Cell;
use std::f64::consts::{FRAC_PI_4, PI};

use godot::builtin::{Basis, Vector3};

use super::attitude::{nose, unit_or};
use super::rocks::LEAN_MAX_RAD;
use super::{CapitalJob, CapitalSpec, Entry, Memory, STATE_APPROACH, Tuning};
use crate::brain_maths::{hash_int, lean_toward};
use crate::capital_helm::{HORIZON_S, HelmSpec};
use crate::friend_lane::enters;
use crate::kernels::pilot::CLEARANCE_M;
use crate::rows::{FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::station_target;
use crate::surface::{into_body, sweep};
use crate::v3::{add, clampf, col_a, col_b, col_c, cross, dot, length, length_squared, maxf, minf, normalized, rotated, scale, sub, xform, xform_inv};

const ZERO: Vector3 = Vector3::ZERO;
/// The share of its bearing firepower blocked that has it move, and the most a new place may leave blocked.
const BLOCKED: f64 = 0.5;
const CLEAR: f64 = 0.1;
/// Closing in it looks to its line from this many of its main weapon's ranges.
const CLOSING_RANGES: f64 = 1.5;
/// Room past the guns' own clearance that a new line keeps, m.
const LINE_ROOM_M: f64 = 40.0;
/// Room kept from other hulls and rocks on a way it takes, m, and the least it goes on with once under way.
const WAY_ROOM_M: f64 = 80.0;
const WAY_LEAST_M: f64 = 30.0;
/// How far ahead the other hulls' motion is led, s: its own way there at this pace, m/s, and no further.
const LED_S: f64 = 30.0;
const LED_MPS: f64 = 20.0;
/// The distances tried, m, and the bearings round its line.
const RUNGS_M: [f64; 24] = [
    75.0, 150.0, 225.0, 300.0, 400.0, 550.0, 750.0, 1000.0, 1300.0, 1700.0, 2200.0, 2800.0, 3400.0, 4000.0, 4600.0, 5200.0, 5800.0, 6400.0, 7000.0, 7600.0, 8200.0,
    8800.0, 9400.0, 10000.0,
];
const BEARINGS: usize = 8;
/// The last stretch between two rungs is halved this often.
const HALVED: usize = 3;
/// The ranges tried, as shares of its own: further off past a station too broad to go round closely.
const ENDS: [f64; 3] = [1.0, 1.3, 1.6];
/// The ways there: straight, or first square out from its line by this share of how far aside the place lies, so that it comes
/// away from a station it lies before; the least of such a leg, m.
const OUTS: [f64; 3] = [0.0, 0.5, 0.8];
const OUT_LEAST_M: f64 = 1000.0;
/// It takes its next leg this long before the bend, s.
const BEND_S: f64 = 10.0;
/// The sharpest bend, rad.
const BEND_MOST: f64 = 1.2;
/// The furthest it goes round its target, rad (100 degrees).
const ROUND_MOST: f64 = 1.75;
/// It lights its mains with the bow this near its new heading (cosine, 25 degrees).
pub(super) const LIT_COS: f32 = 0.9;
/// It is setting off while slower than this share of its move's speed.
pub(super) const SETTING_OFF: f64 = 0.5;
/// How fast it backs off a hull it lies against, m/s.
const BACK_MPS: f64 = 10.0;
/// The room astern it wants for that, m.
const BACK_ROOM_M: f64 = 200.0;
/// It does not set off when its line clears by itself within these, s.
const SOON_S: [f64; 2] = [10.0, 20.0];
/// How long its hull is taken to lie as it does now, s.
const TURNS_IN_S: f64 = 15.0;
/// How much of the way it still has a think looks along, m.
const NEXT_M: f64 = 1000.0;
/// A way's part along an axis of the hull below this asks nothing of its thrusters there.
const ALONG_AXIS: f32 = 0.25;
/// A move is done this close to its place, m, and once it goes no faster than this, m/s.
const THERE_M: f64 = 5.0;
const STILL_MPS: f64 = 3.0;
/// The share of its braking power its way in is paced for.
const BRAKE_SHARE: f64 = 0.7;
/// The longest move past a ship on the first try, s; each try doubles it.
const PAST_SHIP_S: f64 = 45.0;
/// A search goes on at the next think once it has asked this many surfaces.
const ASKED_MOST: u32 = 200;
/// Its line clear for this long, s, forgets its earlier moves; the wait is doubled at most this often.
const FORGET_S: f64 = 60.0;
const DOUBLED_MOST: u8 = 5;

/// What the brain keeps of it between thinks.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct ClearShot {
    /// Thinks its line has been blocked, or clear, on end.
    pub held: u32,
    pub clear: u32,
    /// Moves and vain searches since its line was last clear for `FORGET_S`.
    pub tries: u8,
    /// The move under way (none: `left_m` 0): which way (World, unit), how far it has left, what leg it flies then (none: zero),
    /// and whether the bow turns onto its way.
    pub way: Vector3,
    pub left_m: f64,
    pub then: Vector3,
    pub turned: bool,
    /// It only stops: the move is over, or no longer serves.
    pub stops: bool,
    /// The ship or station it goes past: its speed is told against that, not against a target that may follow it.
    pub past: i64,
    /// Its last search found places but no way there: it backs off a little, for room to turn.
    pub backs: bool,
    /// A search under way (none: 0): the places looked at, and whether one had a clear line.
    pub looked: u32,
    pub seen: bool,
}

impl ClearShot {
    /// The way it still has to go (World); zero without a move.
    pub fn to_go(&self) -> Vector3 {
        add(self.leg(), self.then)
    }

    // The leg it is on.
    fn leg(&self) -> Vector3 {
        scale(self.way, self.left_m as f32)
    }

    // Has it go straight `to` there from here.
    fn heads(&mut self, to: Vector3) {
        self.left_m = f64::from(length(to));
        self.way = unit_or(to, self.way);
    }

    // Flown at `own` since the last think. Near a leg's end it takes the next one, before it is there: it bends slowly.
    // Whether it is past the last.
    fn flies(&mut self, own: Vector3, period_s: f64) -> bool {
        let to = sub(self.leg(), scale(own, period_s as f32));
        if self.then != ZERO && f64::from(length(to)) < maxf(BEND_S * f64::from(length(own)), WAY_ROOM_M) {
            self.heads(add(to, self.then));
            self.then = ZERO;
            return false;
        }
        let past = dot(to, self.way) <= 0.0;
        self.heads(to);
        past
    }
}

/// What a move asks of a think's course: the velocity it is told against, the one across the line, how fast to close, and the
/// bow's heading and top when it turns onto its way.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Move {
    pub base: Vector3,
    pub velocity: Vector3,
    pub closing: f64,
    pub bow: Option<(Vector3, Vector3)>,
}

// Another big hull: its row and its ship's body, whether it is a station that stays where it is, whether the guns hold for
// it, how fast it moves, and the way its own move has left.
struct Big {
    row: usize,
    ship: i64,
    stays: bool,
    friend: bool,
    velocity: Vector3,
    shift: Vector3,
}

// The ship's own hull as a round bar along its keel: how far it reaches ahead of and behind its middle, and its half width, m.
pub(super) struct Bar {
    pub ahead: f64,
    pub astern: f64,
    pub half: f64,
}

// What one think weighs: the ship and its line, and all that may stand in it or in the way.
struct Scene<'a> {
    row: usize,
    rows: &'a Rows,
    at: Vector3,
    basis: Basis,
    target_at: Vector3,
    /// What its way is told against.
    base: Vector3,
    guns: Vec<(Vector3, f64)>,
    /// How far off its target it fights.
    hold_m: f64,
    bigs: Vec<Big>,
    bar: Bar,
    /// The surfaces asked so far.
    asked: Cell<u32>,
}

/// One think of capital `k` at row `r`, fighting target row `j` in the attitude `memory.attitude` (its bow toward `heading`):
/// the move to make now, if any. `period_s` is the time between thinks.
#[allow(clippy::too_many_arguments)]
pub fn step<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    j: usize,
    heading: Vector3,
    memory: &mut Memory,
    period_s: f64,
) -> Option<Move> {
    let e = &job.entries[k];
    let t = &job.tuning;
    let mut m = memory.clear;
    let target_at = station_target::place(rows, j, memory.aim);
    let range_m = f64::from(length(sub(target_at, rows.positions[r])));
    let basis = facing(&rows.bases[r], heading);
    // Closing in, all its guns count: it goes round what stands before its target rather than into it.
    let moving = m.left_m > 0.0;
    let closing = memory.state == STATE_APPROACH;
    let guns = if closing && !moving && range_m > CLOSING_RANGES * e.spec.main_range_m() {
        Vec::new()
    } else {
        bearing_guns(&e.spec, memory, &basis, if closing || moving { 0.0 } else { range_m })
    };
    if !job.friendly_fire || t.clear_shot_most_m <= 0.0 || guns.is_empty() {
        memory.clear = ClearShot::default();
        return None;
    }
    let mut scene = Scene {
        row: r,
        rows,
        at: rows.positions[r],
        basis,
        target_at,
        base: rows.velocities[j],
        guns,
        hold_m: t.stand_range_m(&e.spec, rows, r, j),
        bigs: Vec::new(),
        bar: bar_of(rows, r),
        asked: Cell::new(0),
    };
    // Closing in it goes round only what stands in its own way; beside others it comes nearer first.
    let hold_m = scene.hold_m;
    let (mut stop, mut moves) = (None, !closing);
    find_bigs(job, k, rows, row_of, r, j, moving, t.clear_shot_most_m, &mut scene.bigs);
    // What it came round: a ship moves on, so it wants room to close in past it; past a station it fights from where its guns reach.
    let past = scene.bigs.iter().find(|b| b.ship == m.past).map(|b| (b.velocity, b.stays));
    let reach_m = if past.is_some_and(|p| p.1) { e.spec.main_range_m() } else { hold_m };
    let mut stop_base = rows.velocities[j];
    if moving {
        // It stops as its fight does, against its target; past a station, against that.
        let stays = past.is_none_or(|p| p.1);
        scene.base = if m.stops && !stays { rows.velocities[j] } else { past.map_or(ZERO, |p| p.0) };
        let own = sub(rows.velocities[r], scene.base);
        let over = m.flies(own, period_s);
        let along = f64::from(dot(own, m.way));
        let (bow, later) = (nose(&rows.bases[r]), if m.turned { m.way } else { nose(&scene.basis) });
        let next = NEXT_M;
        // As it lies now it flies on a little only; it is there as soon as its line is clear, wherever that is.
        let serves = !m.stops
            && !over
            && (m.left_m > THERE_M || m.then != ZERO)
            && scene.blocked(m.to_go(), CLEARANCE_M) <= BLOCKED
            && scene.way_free(&m, minf(next, maxf(along, BACK_MPS) * TURNS_IN_S), &[bow], WAY_LEAST_M)
            && scene.way_free(&m, next, &[later], WAY_LEAST_M)
            && !scene.may_close(range_m > hold_m, bow)
            && !(scene.has_shot(ZERO, range_m > reach_m) && lanes(job, k, rows, row_of, r).iter().all(|&lane| !scene.in_lane(ZERO, lane)));
        if !serves {
            // It keeps its bow on its way until it has lost its speed there: its side thrusters alone would take minutes.
            if !stays {
                scene.base = rows.velocities[j];
            }
            let own = sub(rows.velocities[r], scene.base);
            let speed = f64::from(length(own));
            m.stops = speed > STILL_MPS && (stays || !scene.may_close(range_m > hold_m, bow));
            m.then = ZERO;
            m.way = if m.stops { normalized(own) } else { m.way };
            m.left_m = if m.stops { speed * speed / (2.0 * BRAKE_SHARE * maxf(braking(&e.spec.helm, &scene.basis, m.way, m.turned), 1e-3)) } else { 0.0 };
        }
    } else {
        // Come round a station for its line, it wants that wholly clear, with room to spare: it took long enough to get there.
        let round = past.is_some_and(|p| p.1);
        let room = CLEARANCE_M + if round { LINE_ROOM_M } else { 0.0 };
        let now = scene.blocked(ZERO, room);
        let most = if round { CLEAR } else { BLOCKED };
        if now > most {
            m.held += 1;
            m.clear = 0;
            // What goes on standing right ahead is not flown into, and what it lies against is backed off from, with room astern.
            let bow = nose(&rows.bases[r]);
            let held_s = f64::from(m.held) * period_s;
            m.backs &= range_m < e.spec.main_range_m();
            if (m.backs || m.looked > 0 || held_s >= t.clear_shot_wait_s) && !scene.free_ahead(bow) {
                let backs = (m.backs || scene.touches(bow)) && scene.free_astern(bow);
                stop = Some(if backs { -BACK_MPS } else { 0.0 });
                moves = !backs || m.backs;
            }
        } else {
            m.held = 0;
            m.backs = false;
            m.looked = 0;
            m.clear = m.clear.saturating_add(1);
            // Its move over, it closes in again once its bow is back: pushed off before, it would slide behind what it came round.
            m.turned &= dot(nose(&rows.bases[r]), nose(&scene.basis)) < LIT_COS;
            if m.turned {
                stop = Some(0.0);
            }
            // From where it came round a station to, it does not close in through it.
            if m.past != 0 && range_m > hold_m && range_m <= reach_m && reach_m > hold_m && !scene.free_ahead(nose(&rows.bases[r])) {
                stop = Some(0.0);
                stop_base = past.map_or(ZERO, |p| p.0);
            }
            // A friend on such a move is let past.
            if closing && scene.bigs.iter().any(|b| b.shift != ZERO) && !scene.free_ahead(nose(&rows.bases[r])) {
                stop = Some(0.0);
            }
            if f64::from(m.clear) * period_s >= FORGET_S {
                m.tries = 0;
            }
        }
        let spread = 1.0 + 0.5 * share(hash_int(e.ordinal));
        let wait_s = t.clear_shot_wait_s * spread * f64::from(1u32 << m.tries.min(DOUBLED_MOST));
        // Backed off, it looks again at once.
        let wait_s = if m.backs { minf(wait_s, BACK_ROOM_M / BACK_MPS) } else { wait_s };
        let goes_on = m.looked > 0;
        let due = now > most && moves && (goes_on || f64::from(m.held) * period_s >= wait_s);
        if due && (goes_on || !scene.clears_itself(rows.velocities[r], rows.velocities[j], room)) {
            m.held = 0;
            if !goes_on {
                m.backs = false;
                m.seen = false;
                m.tries = m.tries.saturating_add(1);
            }
            if let Some((ship, velocity, stays)) = scene.stands_in_line().map(|b| (b.ship, b.velocity, b.stays)) {
                (scene.base, m.past) = (velocity, ship);
                // A ship soon moves on by itself, so past one it goes a short way first; a station stays.
                let most_s = if stays { f64::INFINITY } else { PAST_SHIP_S * f64::from(1u32 << (m.tries - 1).min(DOUBLED_MOST)) };
                m = search(job, k, row_of, r, &scene, m, most_s, t);
            }
        }
    }
    memory.clear = m;
    if m.left_m <= 0.0 {
        return stop.map(|closing| Move { base: stop_base, velocity: ZERO, closing, bow: None });
    }
    Some(course(e, t, &scene, &m, rows.velocities[r]))
}

// What move `m` asks of the ship's course, flying at `own`.
fn course(e: &Entry, t: &Tuning, scene: &Scene<'_>, m: &ClearShot, own: Vector3) -> Move {
    let to_target = sub(scene.target_at, scene.at);
    let own = sub(own, scene.base);
    let brake = braking(&e.spec.helm, &scene.basis, m.way, m.turned);
    let speed = if m.stops { 0.0 } else { minf(t.approach_mps, (2.0 * BRAKE_SHARE * brake * (m.left_m + f64::from(length(m.then)))).sqrt()) };
    let velocity = scale(m.way, speed as f32);
    let still = Move { base: scene.base, velocity: ZERO, closing: 0.0, bow: None };
    if !m.turned {
        return Move { velocity, ..still };
    }
    // It leans against what takes it off its way, and brakes on its retros or its mains, whichever way its bow is nearer.
    let cap = &e.spec.helm.cap;
    let accel = scale(sub(velocity, own), (1.0 / HORIZON_S) as f32);
    let bow = if m.stops { scale(m.way, if dot(nose(&scene.rows.bases[scene.row]), m.way) < 0.0 { -1.0 } else { 1.0 }) } else { lean_toward(m.way, accel, minf(cap.a_rcs_x, cap.a_rcs_y), LEAN_MAX_RAD) };
    let bow = bow_onto(&scene.basis, to_target, bow);
    // Setting off, its mains wait until the bow is nearly round: lit before, they push it at its target.
    let lit = m.stops || f64::from(length(own)) > SETTING_OFF * speed || dot(nose(&scene.rows.bases[scene.row]), bow.0) > LIT_COS;
    Move { velocity: if lit { velocity } else { ZERO }, bow: Some(bow), ..still }
}

// The bow along `way` for a hull that fights lying as `basis`: one that shows its target a flank keeps showing it.
fn bow_onto(basis: &Basis, to_target: Vector3, way: Vector3) -> (Vector3, Vector3) {
    let line = normalized(to_target);
    let bow = nose(basis);
    if dot(bow, line).abs() > 0.5 {
        return (way, ZERO);
    }
    let flat = |v: Vector3| normalized(sub(v, scale(line, dot(v, line))));
    let (from, to) = (flat(bow), flat(way));
    let angle = libm::atan2f(dot(cross(from, to), line), dot(from, to));
    (way, rotated(col_b(basis), line, angle))
}

// `m` with the move to the place with a clear line it reaches soonest, within `most_s`; without a move when there is none, or
// when it looks on at the next think.
#[allow(clippy::too_many_arguments)]
fn search<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    row_of: &F,
    r: usize,
    scene: &Scene<'_>,
    mut m: ClearShot,
    most_s: f64,
    t: &Tuning,
) -> ClearShot {
    if scene.blocked(ZERO, CLEARANCE_M + LINE_ROOM_M) <= CLEAR {
        return ClearShot { looked: 0, ..m }; // a friend moving off clears it
    }
    let e = &job.entries[k];
    let helm = &e.spec.helm;
    let to_target = sub(scene.target_at, scene.at);
    let (range_m, line) = (f64::from(length(to_target)), unit_or(to_target, nose(&scene.basis)));
    let up = square_to(line, xform(&scene.basis, Vector3::new(0.0, 1.0, 0.0)), xform(&scene.basis, Vector3::new(1.0, 0.0, 0.0)));
    let side = cross(line, up);
    let bow = nose(&scene.rows.bases[r]);
    let lanes = lanes(job, k, scene.rows, row_of, r);
    // Further off than it fights from, it closes in on the way if it can.
    let hold_m = scene.hold_m;
    let reach_m = if most_s.is_finite() { hold_m } else { e.spec.main_range_m() };
    let mut ends: Vec<f64> = ENDS.iter().map(|share| share * range_m).collect();
    if range_m > hold_m {
        ends.push(hold_m);
    }
    let has_shot = |to: Vector3, end_m: f64| {
        scene.has_shot(to, end_m > reach_m) && !lanes.iter().any(|&lane| scene.in_lane(to, lane) && !scene.in_lane(ZERO, lane))
    };
    let reaches = |m: &ClearShot| {
        let last = nose(&scene.basis);
        let bows = if m.turned { [normalized(add(bow, m.way)), m.way] } else { [last, last] };
        scene.way_free(m, minf(m.left_m, BACK_MPS * TURNS_IN_S), &[bow], WAY_LEAST_M) && scene.way_free(m, f64::INFINITY, &bows, WAY_ROOM_M)
    };
    // The place `far` round its target toward `bearing`, `end_m` off it.
    let place = |bearing: Vector3, end_m: f64, far: f64| {
        let (sin, cos) = libm::sincos(far / maxf(end_m, 1.0));
        add(to_target, scale(sub(scale(bearing, sin as f32), scale(line, cos as f32)), end_m as f32))
    };
    // Every way there, the soonest first.
    let mut ways: Vec<(f64, Way)> = Vec::with_capacity(BEARINGS * RUNGS_M.len() * 8);
    for b in 0..BEARINGS {
        let (sin, cos) = libm::sincos(FRAC_PI_4 * b as f64);
        let bearing = normalized(add(scale(up, cos as f32), scale(side, sin as f32)));
        // Of two ways as quick, each ship has its own favorite.
        let taste = 1.0 + 0.05 * share(hash_int(e.ordinal * BEARINGS as i64 + b as i64));
        for &end_m in &ends {
            // What it still has to close in once there.
            let nearer_s = (end_m - hold_m).max(0.0) / t.approach_mps;
            for (rung, &far) in RUNGS_M.iter().enumerate() {
                let to = place(bearing, end_m, far);
                if far > ROUND_MOST * end_m {
                    break;
                }
                for out in OUTS {
                    let first = scale(bearing, (out * f64::from(dot(to, bearing))) as f32);
                    let long = f64::from(length(first) + length(sub(to, first)));
                    let bend = if out > 0.0 { between(first, sub(to, first)) } else { 0.0 };
                    if long > t.clear_shot_most_m || bend > BEND_MOST || out > 0.0 && f64::from(length(first)) < OUT_LEAST_M {
                        continue;
                    }
                    let (slide_s, mut turned_s) = takes_s(helm, &scene.basis, bow, if out > 0.0 { first } else { to }, long, t.approach_mps);
                    if out > 0.0 {
                        turned_s += turn_s(helm, bend);
                    }
                    for (least_s, turned) in [(slide_s, false), (turned_s, true)] {
                        if least_s.is_finite() && least_s <= most_s {
                            ways.push(((least_s + nearer_s) * taste, Way { bearing, end_m, rung, to, out, turned }));
                        }
                    }
                }
            }
        }
    }
    ways.sort_by(|a, b| a.0.total_cmp(&b.0));
    let from = m;
    let goes = move |to: Vector3, way: &Way| {
        let first = scale(way.bearing, (way.out * f64::from(dot(to, way.bearing))) as f32);
        let mut m = ClearShot { turned: way.turned, stops: false, looked: 0, then: ZERO, ..from };
        m.heads(if way.out > 0.0 { first } else { to });
        if way.out > 0.0 {
            m.then = sub(to, first);
        }
        m
    };
    // Several ways lead to one place, so its line is asked once.
    let mut shots: Vec<(Vector3, bool)> = Vec::new();
    let mut found = None;
    for (at, (_, way)) in ways.iter().enumerate().skip(m.looked as usize) {
        if scene.asked.get() > ASKED_MOST {
            return ClearShot { looked: at as u32, ..m };
        }
        let known = shots.iter().find(|s| s.0 == way.to).map(|s| s.1);
        let shot = known.unwrap_or_else(|| has_shot(way.to, way.end_m));
        if known.is_none() {
            shots.push((way.to, shot));
        }
        m.seen |= shot;
        if shot && reaches(&goes(way.to, way)) {
            found = Some(way);
            break;
        }
    }
    let Some(way) = found else {
        return ClearShot { looked: 0, backs: m.seen, ..m };
    };
    let (mut short, mut far) = (if way.rung > 0 { RUNGS_M[way.rung - 1] } else { 0.0 }, RUNGS_M[way.rung]);
    let mut best = goes(way.to, way);
    for _ in 0..HALVED {
        let middle = 0.5 * (short + far);
        let to = place(way.bearing, way.end_m, middle);
        let nearer = goes(to, way);
        if has_shot(to, way.end_m) && reaches(&nearer) {
            (best, far) = (nearer, middle);
        } else {
            short = middle;
        }
    }
    best
}

// A way a search looks at: round its target toward `bearing` to `end_m` off it, `RUNGS_M[rung]` round; the place is `to` from
// here, and its first leg goes out by the share `out` (`OUTS`).
struct Way {
    bearing: Vector3,
    end_m: f64,
    rung: usize,
    to: Vector3,
    out: f64,
    turned: bool,
}

// How long the ship, its bow along `bow` now and its hull lying as `basis` in its fight, takes for a way of `far` that sets
// off along `to`: sliding, and turning its mains onto its way and back.
fn takes_s(helm: &HelmSpec, basis: &Basis, bow: Vector3, to: Vector3, far: f64, most_mps: f64) -> (f64, f64) {
    let way = normalized(to);
    let sideways = push(helm, basis, way);
    let slide_s = travel_s(far, sideways, sideways, most_mps);
    if helm.gravitic {
        return (slide_s, f64::INFINITY);
    }
    let (main, brake) = mains(helm);
    let turns = |to: Vector3| turn_s(helm, between(to, way));
    // Turning back counts half: its line clears on the way, and its flanks fire from then on.
    let turns_s = turns(bow) + 0.5 * turns(nose(basis)) + if helm.retros { 0.0 } else { turn_s(helm, PI) };
    (slide_s, turns_s + travel_s(far, main, brake, most_mps))
}

impl Scene<'_> {
    // The share of its bearing firepower a friendly hull stands in the way of, the ship `off` its place, the hulls grown by `room`.
    fn blocked(&self, off: Vector3, room: f64) -> f64 {
        let (mut held, mut all) = (0.0, 0.0);
        for &(at, weight) in &self.guns {
            all += weight;
            if self.line_met(add(add(self.at, off), at), room) {
                held += weight;
            }
        }
        held / maxf(all, 1e-9)
    }

    // Whether all flying on as they do, itself at `own` and its target at `foe` (velocities), has its line clear by `room` soon.
    fn clears_itself(&self, own: Vector3, foe: Vector3, room: f64) -> bool {
        let on = |p: Vector3, v: Vector3, s: f64| add(p, scale(v, s as f32));
        SOON_S.iter().any(|&s| {
            let to = on(self.target_at, foe, s);
            let held = |g: &&(Vector3, f64)| {
                self.bigs.iter().filter(|b| b.friend).any(|b| {
                    let its = scale(b.velocity, s as f32);
                    self.meets(b, sub(on(add(self.at, g.0), own, s), its), sub(to, its), room)
                })
            };
            let all: f64 = self.guns.iter().map(|g| g.1).sum();
            self.guns.iter().filter(held).map(|g| g.1).sum::<f64>() <= CLEAR * all
        })
    }

    // Whether its guns fire from `off` its place with room to spare; `closing`: its whole hull goes down that line later.
    fn has_shot(&self, off: Vector3, closing: bool) -> bool {
        let room = if closing { self.bar.half + WAY_LEAST_M } else { CLEARANCE_M + LINE_ROOM_M };
        self.line_clear(off, room) && self.blocked(off, CLEARANCE_M + LINE_ROOM_M) <= CLEAR
    }

    // Whether, further `off` than it fights from, it may fly straight in again: its guns fire and nothing stands ahead.
    fn may_close(&self, off: bool, bow: Vector3) -> bool {
        off && self.blocked(ZERO, CLEARANCE_M) <= CLEAR && self.free_ahead(bow)
    }

    // The friend that stands in most of its lines.
    fn stands_in_line(&self) -> Option<&Big> {
        let share = |b: &Big| {
            self.guns.iter().filter(|g| self.meets(b, add(self.at, g.0), self.target_at, CLEARANCE_M)).map(|g| g.1).sum::<f64>()
        };
        self.bigs.iter().filter(|b| b.friend).max_by(|a, b| share(a).total_cmp(&share(b)))
    }

    // Whether the line from its middle, `off` its place, is clear by `room`: the cheap first question.
    fn line_clear(&self, off: Vector3, room: f64) -> bool {
        !self.line_met(add(self.at, off), room)
    }

    fn line_met(&self, from: Vector3, room: f64) -> bool {
        self.bigs.iter().filter(|b| b.friend).any(|b| self.meets(b, add(from, neg_shift(b)), sub(self.target_at, b.shift), room))
    }

    // Whether the segment from `a` to `b` enters hull `big` where it stands now, grown by `room`.
    fn meets(&self, big: &Big, a: Vector3, b: Vector3, room: f64) -> bool {
        if apart(a, b, self.rows.positions[big.row]) > self.rows.radii[big.row] + room {
            return false;
        }
        self.asked.set(self.asked.get() + 1);
        enters(self.rows, big.row, a, b, room)
    }

    // Whether the segment from `a` to `b` comes within `room` of hull `big`; `beside`: it may start nearer than that, as long as
    // its own hull fits.
    fn nears(&self, big: &Big, a: Vector3, b: Vector3, room: f64, beside: bool) -> bool {
        let (rows, j) = (self.rows, big.row);
        if apart(a, b, rows.positions[j]) > rows.radii[j] + room {
            return false;
        }
        let Some(surface) = rows.surface(j) else {
            return false;
        };
        self.asked.set(self.asked.get() + 1);
        let (a, b) = (into_body(&rows.bases[j], rows.positions[j], a), into_body(&rows.bases[j], rows.positions[j], b));
        match sweep(surface, a, b, room) {
            Some((share, _)) if share == 0.0 && beside => sweep(surface, a, b, self.bar.half).is_some(),
            found => found.is_some(),
        }
    }

    // Whether it lies against another hull, or nearly, its bow along `bow`.
    fn touches(&self, bow: Vector3) -> bool {
        self.keel(bow).any(|p| {
            let at = add(self.at, p);
            self.bigs.iter().any(|b| self.nears(b, at, at, self.bar.half + 0.5 * WAY_ROOM_M, false))
        })
    }

    // The points along its keel its hull is stood for, the bow along `bow`.
    fn keel(&self, bow: Vector3) -> impl Iterator<Item = Vector3> + '_ {
        let long = self.bar.ahead + self.bar.astern;
        let n = (long / maxf(self.bar.half + WAY_ROOM_M, 1.0)).ceil().clamp(1.0, 8.0) as usize;
        (0..=n).map(move |i| scale(bow, (self.bar.ahead - long * i as f64 / n as f64) as f32))
    }

    // Whether its hull, its bow along each of `bows`, gets `far` along move `m` clear of every other hull, led as far as it takes, and
    // every rock.
    fn way_free(&self, m: &ClearShot, far: f64, bows: &[Vector3], room: f64) -> bool {
        let (first, more) = (minf(far, m.left_m), minf(far - minf(far, m.left_m), f64::from(length(m.then))));
        self.piece_free(ZERO, scale(m.way, first as f32), bows, true, room)
            && (more <= 0.0 || {
                let then = normalized(m.then);
                self.piece_free(m.leg(), add(m.leg(), scale(then, more as f32)), &[if m.turned { then } else { bows[0] }], false, room)
            })
    }

    // Whether its hull, its bow along `bow`, has the next stretch toward its target clear.
    fn free_ahead(&self, bow: Vector3) -> bool {
        let to_target = sub(self.target_at, self.at);
        let next = minf(NEXT_M, f64::from(length(to_target)));
        self.piece_free(ZERO, scale(normalized(to_target), next as f32), &[bow], true, WAY_LEAST_M)
    }

    // Whether there is a place for its hull a little further off its target.
    fn free_astern(&self, bow: Vector3) -> bool {
        let there = scale(normalized(sub(self.target_at, self.at)), -BACK_ROOM_M as f32);
        self.piece_free(there, there, &[bow], false, WAY_LEAST_M)
    }

    // Whether its hull gets straight from `from` to `to` off its place; `first`: it starts where it lies now.
    fn piece_free(&self, from: Vector3, to: Vector3, bows: &[Vector3], first: bool, room: f64) -> bool {
        let room = self.bar.half + room;
        let rows = self.rows;
        let led_s = minf(LED_S, f64::from(length(to)) / LED_MPS);
        for (n, &bow) in bows.iter().enumerate() {
            if n > 0 && bow == bows[n - 1] {
                continue;
            }
            for point in self.keel(bow) {
                let a = add(add(self.at, point), from);
                let b = add(add(self.at, point), to);
                for big in &self.bigs {
                    let led = sub(b, scale(sub(big.velocity, self.base), led_s as f32));
                    let moved = |p: Vector3| sub(p, big.shift);
                    if self.nears(big, a, led, room, first) || big.shift != ZERO && self.nears(big, moved(a), moved(b), room, first) {
                        return false;
                    }
                }
            }
        }
        let middle = add(self.at, scale(add(from, to), 0.5));
        let reach = 0.5 * f64::from(length(sub(to, from))) + maxf(self.bar.ahead, self.bar.astern) + room;
        !(0..rows.positions.len()).any(|j| {
            rows.is_static[j]
                && !rows.is_mine[j]
                && rows.surface(j).is_none()
                && f64::from(length(sub(rows.positions[j], middle))) < reach + rows.radii[j]
                && bows.iter().any(|&bow| {
                    self.keel(bow).any(|p| {
                        let at = add(self.at, p);
                        apart(add(at, from), add(at, to), rows.positions[j]) < rows.radii[j] + room
                    })
                })
        })
    }

    // Whether its hull, `off` its place, stands in the line `lane` a friend fires along.
    fn in_lane(&self, off: Vector3, lane: (Vector3, Vector3)) -> bool {
        let bow = nose(&self.basis);
        self.keel(bow).any(|p| apart(lane.0, lane.1, add(add(self.at, off), p)) < self.bar.half + CLEARANCE_M + LINE_ROOM_M)
    }
}

fn neg_shift(b: &Big) -> Vector3 {
    scale(b.shift, -1.0)
}

// Every other big hull in play within `most_m` of the ship or its line, but its target's own parts among the friends.
#[allow(clippy::too_many_arguments)]
fn find_bigs<F: Fn(i64) -> i64>(
    job: &CapitalJob,
    k: usize,
    rows: &Rows,
    row_of: &F,
    r: usize,
    target: usize,
    moving: bool,
    most_m: f64,
    out: &mut Vec<Big>,
) {
    let e = &job.entries[k];
    let (own, own_ix) = (e.spec.body, rows.faction_ix[r]);
    let (at, to) = (rows.positions[r], rows.positions[target]);
    for h in 0..rows.positions.len() {
        let Some(surface) = rows.surface(h) else {
            continue;
        };
        if h == r || rows.is_part_of(h, own) || rows.flags[h] & FLAG_HULL_ACTIVE == 0 || rows.flags[h] & (FLAG_TIER | FLAG_SHELTERED) != 0 {
            continue;
        }
        if apart(at, to, rows.positions[h]) > most_m + rows.radii[h] {
            continue;
        }
        // A turning part flies with its ship; a hull with no body of its own stands still.
        let ship = if surface.named_by != 0 { surface.named_by } else { rows.body_ids[h] };
        let body = usize::try_from(row_of(ship)).ok().filter(|&b| b < rows.positions.len()).unwrap_or(h);
        let velocity = if rows.rigid[body] { rows.velocities[body] } else { ZERO };
        // Two that set off at once: the one that joined first has its way.
        let shift = job.entry_of(ship).filter(|o| !moving || o.ordinal < e.ordinal).map_or(ZERO, |o| going(o));
        out.push(Big {
            row: h,
            ship,
            stays: !rows.rigid[body],
            friend: rows.flags[h] & FLAG_HULK == 0 && !rows.is_part_of(h, rows.body_ids[target]) && !job.hostile(rows, own_ix, h),
            velocity,
            shift,
        });
    }
}

// The way capital `o` has left on a move of its own (World).
fn going(o: &Entry) -> Vector3 {
    o.memory.clear.to_go()
}

// The lines its friends fire along: each from its place, or where its own move takes it, to its target.
fn lanes<F: Fn(i64) -> i64>(job: &CapitalJob, k: usize, rows: &Rows, row_of: &F, r: usize) -> Vec<(Vector3, Vector3)> {
    let place = |body: i64| usize::try_from(row_of(body)).ok().filter(|&h| body != 0 && h < rows.positions.len());
    let own_ix = rows.faction_ix[r];
    job.entries
        .iter()
        .enumerate()
        .filter(|&(o, _)| o != k)
        .filter_map(|(_, o)| {
            let (from, to) = (place(o.spec.body)?, place(o.memory.target)?);
            (to != r && !job.hostile(rows, own_ix, from)).then(|| (add(rows.positions[from], going(o)), station_target::place(rows, to, o.memory.aim)))
        })
        .collect()
}

// Its working mounts that bear on a target `range_m` off in the attitude it holds, gathered in six parts of the hull (bow,
// middle and stern, above and below): each part's middle (World, off the ship's) and firepower.
fn bearing_guns(spec: &CapitalSpec, memory: &Memory, basis: &Basis, range_m: f64) -> Vec<(Vector3, f64)> {
    let long = spec.mounts.iter().fold(1.0f32, |l, m| l.max(m.at.z.abs()));
    let mut parts = [(ZERO, 0.0f64); 6];
    for (i, m) in spec.mounts.iter().enumerate() {
        let bears = memory.bearings.get(i).is_some_and(|bits| bits & (1 << memory.attitude) != 0);
        if !m.fights() || !bears || m.range_m < range_m {
            continue;
        }
        let along = if m.at.z < -long / 3.0 { 0 } else if m.at.z > long / 3.0 { 2 } else { 1 };
        let part = &mut parts[along + if m.at.y < 0.0 { 3 } else { 0 }];
        part.0 = add(part.0, scale(m.at, m.dps as f32));
        part.1 += m.dps;
    }
    parts.iter().filter(|p| p.1 > 0.0).map(|p| (xform(basis, scale(p.0, (1.0 / p.1) as f32)), p.1)).collect()
}

// The hull on row `r` as a bar, from its surface's volumes (its sphere without one).
pub(super) fn bar_of(rows: &Rows, r: usize) -> Bar {
    let Some(surface) = rows.surface(r) else {
        return Bar { ahead: 0.0, astern: 0.0, half: rows.radii[r] };
    };
    let mut bar = Bar { ahead: 0.0, astern: 0.0, half: 0.0 };
    for v in &surface.volumes {
        let size = if v.capsule { [v.half[1], v.half[0] + v.half[1], v.half[1]] } else { v.half };
        let reach = |k: usize| (0..3).map(|n| v.axes[n][k].abs() * size[n]).sum::<f64>();
        bar.ahead = maxf(bar.ahead, reach(2) - v.centre[2]);
        bar.astern = maxf(bar.astern, reach(2) + v.centre[2]);
        bar.half = maxf(bar.half, maxf(reach(0) + v.centre[0].abs(), reach(1) + v.centre[1].abs()));
    }
    // Its round ends reach as far as its hull does.
    bar.ahead = maxf(bar.ahead - bar.half, 0.0);
    bar.astern = maxf(bar.astern - bar.half, 0.0);
    bar
}

// The hull as it lies once its bow has come onto `heading` by the shortest turn.
pub(super) fn facing(basis: &Basis, heading: Vector3) -> Basis {
    let bow = nose(basis);
    let axis = cross(bow, heading);
    let sin = length(axis);
    if sin < 1e-4 {
        return *basis;
    }
    let angle = libm::atan2f(sin, dot(bow, heading));
    let turn = |v: Vector3| rotated(v, scale(axis, 1.0 / sin), angle);
    Basis::from_cols(turn(col_a(basis)), turn(col_b(basis)), turn(col_c(basis)))
}

// `want` square to `line`, or `other` when it lies along it.
fn square_to(line: Vector3, want: Vector3, other: Vector3) -> Vector3 {
    let flat = |v: Vector3| sub(v, scale(line, dot(v, line)));
    let first = flat(want);
    normalized(if length_squared(first) > 0.25 { first } else { flat(other) })
}

// How hard it pushes along `way` with its hull lying as `basis`, m/s2, both to start and to stop; a hull that cannot brake
// along its keel has none that way.
pub(super) fn push(helm: &HelmSpec, basis: &Basis, way: Vector3) -> f64 {
    let (cap, b) = (&helm.cap, xform_inv(basis, way));
    let keel = if helm.retros || helm.gravitic { minf(cap.a_main, cap.a_retro) } else { 0.0 };
    [(b.x, cap.a_rcs_x), (b.y, cap.a_rcs_y), (b.z, keel)]
        .iter()
        .filter(|(part, _)| part.abs() > ALONG_AXIS)
        .fold(f64::INFINITY, |least, &(part, a)| minf(least, a / f64::from(part.abs())))
}

// What it brakes with on its way, its bow turned onto it or its hull lying as `basis`, m/s2.
fn braking(helm: &HelmSpec, basis: &Basis, way: Vector3, turned: bool) -> f64 {
    if turned { mains(helm).1 } else { push(helm, basis, way) }
}

// Its mains' push and what it brakes with, its bow on its way.
fn mains(helm: &HelmSpec) -> (f64, f64) {
    (helm.cap.a_main, if helm.retros { helm.cap.a_retro } else { helm.cap.a_main })
}

// How long a move of `far` takes from rest to rest, s.
fn travel_s(far: f64, push: f64, brake: f64, most_mps: f64) -> f64 {
    if push <= 0.0 || brake <= 0.0 {
        return f64::INFINITY;
    }
    let slow = 1.0 / push + 1.0 / brake;
    let top = (2.0 * far / slow).sqrt();
    if top <= most_mps { top * slow } else { far / most_mps + 0.5 * most_mps * slow }
}

// How long it takes to turn by `angle`, s.
pub(super) fn turn_s(helm: &HelmSpec, angle: f64) -> f64 {
    let rate = maxf(minf(f64::from(helm.cap.rate_max.x), f64::from(helm.cap.rate_max.y)), 1e-4);
    let alpha = maxf(minf(f64::from(helm.cap.alpha_max.x), f64::from(helm.cap.alpha_max.y)), 1e-5);
    if angle < rate * rate / alpha { 2.0 * (angle / alpha).sqrt() } else { angle / rate + rate / alpha }
}

// The angle between two ways, rad.
pub(super) fn between(a: Vector3, b: Vector3) -> f64 {
    libm::acos(clampf(f64::from(dot(normalized(a), normalized(b))), -1.0, 1.0))
}

// How near the segment from `a` to `b` comes to `p`, m.
fn apart(a: Vector3, b: Vector3, p: Vector3) -> f64 {
    let (run, to) = (sub(b, a), sub(p, a));
    let along = clampf(f64::from(dot(to, run)) / maxf(f64::from(length_squared(run)), 1e-9), 0.0, 1.0);
    f64::from(length(sub(to, scale(run, along as f32))))
}

// A hash as a share from 0 to 1.
fn share(hash: i64) -> f64 {
    hash.rem_euclid(1024) as f64 / 1024.0
}

#[cfg(test)]
pub(super) mod tests;
