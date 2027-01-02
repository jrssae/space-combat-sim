//! The attack's gun run (`AttackBrain`): close, then circle the target in gun range with the nose on it.
use std::f64::consts::TAU;

use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, Pcg};
use crate::capital_brain::runs::RunTuning;
use crate::hull_ahead::turns_about;
use crate::surface;
use crate::v3::{RIGHT, UP, add, clampf, cross, div_s, dot, length, maxf, minf, normalized, rad_to_deg, scale, sub};

use super::steer::{Wish, aim_offset, lane_clear, seek_velocity};
use super::tick::Tick;
use super::{Ship, Tactics};

/// The share of its main engine a circling pilot counts on to hold its curve.
const CURVE_SHARE: f64 = 0.5;
/// How hard a circling pilot corrects its distance, 1/s.
const HOLD_GAIN: f64 = 0.35;
/// The point it aims at must lie this far (sine) off the line to the hull for a strayed pilot to turn to it; else the hull is in
/// between. Against a warship each course has its point near by; round a station the way to it may be long.
const TURNS_BACK_SIN: f64 = 0.3;
const TURNS_BACK_FAR_SIN: f64 = 0.7;
/// A warship may begin to turn this fast any moment, rad/s. Where that, or its turn now, takes the skin by faster than this, m/s, as at
/// the ends of a hull kilometers long, a circling pilot flies on toward the hull's middle: nobody outruns such a bow. Not when the middle
/// lies this near (sine) to straight behind the skin.
const MAY_TURN_RAD_S: f64 = 0.067;
const SWINGS_MPS: f64 = 80.0;
const SWINGS_SIN: f64 = 0.05;
/// Where the skin beside a circling pilot swings by faster than this, m/s, and would reach it within so many seconds, the pilot turns its
/// nose to where it must go and burns: its side thrusters alone are too weak to get clear.
const SWUNG_AT_MPS: f64 = 40.0;
const SWUNG_AT_S: f64 = 5.0;
/// The bearing a new course is judged at, rad on along it.
const COURSE_AHEAD_RAD: f64 = 0.7;
/// The first course around a target with guns is picked from this many.
const FIRST_COURSES: usize = 4;
/// A pilot that darts has this long, past its burst, to bring its nose round and get a clear shot; then it darts on without one, s.
const AIM_S: f64 = 4.5;

/// How a pilot's skill shows while it circles: how far a new course turns from the last, rad, and how long it keeps one
/// (a factor).
#[derive(Clone, Copy)]
pub(super) struct Weave {
    pub(super) spread_rad: f64,
    pub(super) pace: f64,
}

/// How a pilot stays alive near a warship: it darts across for `dart_s` with its nose where it burns, turns in, fires for
/// `burst_s`, and darts on.
#[derive(Clone, Copy)]
pub(super) struct Darts {
    pub(super) dart_s: f64,
    pub(super) burst_s: f64,
}

impl Darts {
    pub(super) fn warship(runs: &RunTuning) -> Self {
        Darts { dart_s: runs.dart_s, burst_s: runs.burst_s }
    }

    pub(super) fn hauler(runs: &RunTuning) -> Self {
        Darts { dart_s: runs.hauler_dart_s, burst_s: runs.burst_s }
    }

    pub(super) fn station(runs: &RunTuning) -> Self {
        Darts { dart_s: runs.station_dart_s, burst_s: runs.burst_s }
    }
}

/// How well the target's guns cover a bearing from it (World, unit); a circling pilot turns to where that is less.
pub(super) type Cover<'a> = &'a dyn Fn(Vector3) -> f64;

/// The gun run: it closes, firing, and then stays around its target inside gun range, its nose on it, drifting sideways on
/// its own side and changing its course and its distance every few seconds.
pub(super) struct AttackBrainState {
    pub(super) tactics: Tactics,
    pub(super) weave: Weave,
    pub(super) darts: Option<Darts>,
    pub(super) state: u8,
    pub(super) firing: bool,
    lead_error_deg: f64,
    pub(super) aim_offset_rad: (f32, f32),
    seed: i64,
    rng: Pcg,
    pub(super) last_range_m: f64,
    /// The row of the big hull the run is on: any shot that strikes it is worth firing, not only one at the point aimed at.
    pub(super) hull_row: Option<usize>,
    /// The courses flown around this target, the time left on this one, its distance from the target and its direction.
    pub(super) courses: i64,
    course_left_s: f64,
    hold_m: f64,
    along: Vector3,
    last_lead_dir: Vector3,
    /// Whether it darts now, the time left for that or for its burst, and how long it may still fire.
    darting: bool,
    dart_left_s: f64,
    burst_left_s: f64,
}

impl AttackBrainState {
    pub(super) const APPROACH: u8 = 0;
    pub(super) const CIRCLE: u8 = 1;
    pub(super) const STATE_NAMES: [&'static str; 2] = ["approach", "circle"];

    pub(super) fn new(tactics: Tactics, seed: i64) -> Self {
        let mut s = AttackBrainState {
            tactics,
            weave: Weave { spread_rad: 0.8, pace: 1.0 },
            darts: None,
            state: Self::APPROACH,
            firing: false,
            lead_error_deg: 0.0,
            aim_offset_rad: (0.0, 0.0),
            seed,
            rng: Pcg::seeded(seed),
            last_range_m: f64::INFINITY,
            hull_row: None,
            courses: 0,
            course_left_s: 0.0,
            hold_m: 0.0,
            along: Vector3::ZERO,
            last_lead_dir: Vector3::ZERO,
            darting: false,
            dart_left_s: 0.0,
            burst_left_s: 0.0,
        };
        s.reset();
        s
    }

    pub(super) fn reset(&mut self) {
        self.rng = Pcg::seeded(self.seed);
        self.restart();
    }

    pub(super) fn restart(&mut self) {
        self.state = Self::APPROACH;
        self.firing = false;
        self.last_range_m = f64::INFINITY;
        self.courses = 0;
        self.course_left_s = 0.0;
        self.last_lead_dir = Vector3::ZERO;
        self.darting = false;
        self.dart_left_s = 0.0;
    }

    pub(super) fn circles(&self) -> bool {
        self.state == Self::CIRCLE
    }

    // `AttackBrain.engage`: one tick of the gun run. Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn engage(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        target_id: i64,
        target_position: Vector3,
        target_velocity: Vector3,
        surface_m: f64,
        cover: Option<Cover>,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        if self.firing {
            self.burst_left_s -= dt;
        }
        self.firing = false;
        let los = sub(target_position, p.position);
        let range_m = f64::from(length(los));
        if range_m < 1e-3 {
            return false;
        }
        // The run's ranges and miss gate to a big hull's skin; centre to centre for every other target.
        let (gap_m, miss_m) = if surface_m > 0.0 {
            (maxf(range_m - surface_m, 1.0), self.tactics.fire_miss_m + 0.5 * surface_m)
        } else {
            (range_m, self.tactics.fire_miss_m)
        };
        self.last_range_m = range_m;
        let los_dir = div_s(los, range_m as f32);
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            target_position,
            target_velocity,
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok { lead.aim_dir } else { los_dir };
        if self.aim_offset_rad != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, self.aim_offset_rad);
        }
        let t = self.tactics;
        let hull_gap = self.hull_row.and_then(|row| surface::nearest_of_row(tick.rows, row, p.position));
        let off_m = hull_gap.map_or(gap_m, |(_, d)| d);
        let goes_far = self.hull_row.is_some() && cover.is_none();
        self.state = match self.state {
            Self::APPROACH if t.circle_near_m > 0.0 && off_m < t.circle_far_m && gap_m < t.fire_range_m => Self::CIRCLE,
            Self::CIRCLE if (if goes_far { off_m } else { gap_m }) > t.fire_range_m => Self::APPROACH,
            kept => kept,
        };
        let mut v_des;
        let mut cap = maxf(t.max_speed_mps, f64::from(length(target_velocity)));
        // Inside gun range the nose stays on the target and every engine steers; farther out it points where it burns.
        let in_range = gap_m < t.fire_range_m;
        let mut darting = self.circles() && self.darts_now(dt);
        if self.circles() {
            let out = hull_gap.filter(|&(_, d)| d > 1e-3).map_or(scale(los_dir, -1.0), |(at, d)| div_s(sub(p.position, at), d as f32));
            let strays = gap_m > t.circle_far_m;
            let inward = self.hull_row.filter(|_| !goes_far).zip(hull_gap).and_then(|(row, (at, _))| off_the_swing(tick, row, at, out));
            let (around, speed) = self.circle(ship, out, off_m, range_m, inward, strays.then_some(los_dir), cover, dt);
            // The distance it holds is to the skin beside it: what it aims at may lie across the hull's middle and swing the other way.
            let beside = self.hull_row.zip(hull_gap).map_or(target_velocity, |(row, (at, _))| tick.velocity_at(row, at));
            v_des = add(beside, around);
            let swings = self.hull_row.is_some_and(|row| f64::from(length(sub(beside, tick.rows.moves_at(row)))) > SWUNG_AT_MPS);
            darting |= swings && f64::from(dot(sub(beside, p.velocity), out)) * SWUNG_AT_S > off_m;
            cap = cap.max(f64::from(length(beside))) + speed;
        } else {
            let closing = if gap_m > t.near_range_m { t.closing_far_mps } else { t.closing_near_mps };
            // From afar it closes on a warship, not on a part of it that swings to and fro.
            let closes_on = self.hull_row.filter(|_| !goes_far).map_or(target_velocity, |row| tick.rows.moves_at(row));
            v_des = add(closes_on, scale(los_dir, closing as f32));
            cap += closing;
        }
        let dv = sub(v_des, p.velocity);
        cmd.rot = if darting {
            let nose = if f64::from(length(dv)) > t.face_lead_delta_v_mps { normalized(dv) } else { self.along };
            brain_maths::face(&p.basis, nose, ship.capability.rate_max, brain_maths::K_FACE)
        } else if in_range {
            let omega = if self.last_lead_dir != Vector3::ZERO && dt > 0.0 {
                div_s(cross(self.last_lead_dir, lead_dir), dt as f32)
            } else {
                Vector3::ZERO
            };
            brain_maths::face_tracking(&p.basis, lead_dir, omega, ship.capability.rate_max, brain_maths::K_FACE)
        } else {
            let nose = if f64::from(length(dv)) < t.face_lead_delta_v_mps { lead_dir } else { normalized(dv) };
            brain_maths::face(&p.basis, nose, ship.capability.rate_max, brain_maths::K_FACE)
        };
        self.last_lead_dir = if in_range && !darting { lead_dir } else { Vector3::ZERO };
        self.lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
        let cone_deg = minf(t.fire_cone_deg, rad_to_deg(libm::atan(miss_m / gap_m)));
        self.firing = in_range
            && !darting
            && (self.lead_error_deg < cone_deg
                || self.lead_error_deg < t.fire_cone_deg && self.hull_row.is_some_and(|row| strikes(tick, ship, row)))
            && lane_clear(tick, range_m, target_id);
        if t.max_speed_mps > 0.0 && f64::from(length(v_des)) > cap {
            v_des = scale(normalized(v_des), cap as f32);
        }
        seek_velocity(cmd, p, &ship.capability, v_des, in_range, wish);
        self.firing
    }

    // Whether it darts this tick rather than shoots: in turns, near a warship. Each dart is a new course.
    fn darts_now(&mut self, dt: f64) -> bool {
        let Some(d) = self.darts else {
            self.darting = false;
            return false;
        };
        self.dart_left_s -= dt;
        if self.darting && self.dart_left_s <= 0.0 {
            self.darting = false;
            self.burst_left_s = d.burst_s;
            self.dart_left_s = d.burst_s + AIM_S;
        } else if !self.darting && (self.dart_left_s <= 0.0 || self.burst_left_s <= 0.0) {
            self.darting = true;
            self.dart_left_s = d.dart_s * self.weave.pace * f64::from(self.rng.randf_range(0.7, 1.3));
            self.course_left_s = 0.0;
        }
        self.darting
    }

    // The velocity around a target `off_m` away, `out` the way from it, and how fast that goes at most: along this course, in or
    // out to its distance, and inward what the curve takes. `inward`: the way off a part of the hull that swings by; `back`: the way to
    // the point it aims at, once it strays from that.
    #[allow(clippy::too_many_arguments)]
    fn circle(
        &mut self,
        ship: &Ship,
        out: Vector3,
        off_m: f64,
        range_m: f64,
        inward: Option<Vector3>,
        back: Option<Vector3>,
        cover: Option<Cover>,
        dt: f64,
    ) -> (Vector3, f64) {
        let goes_far = self.hull_row.is_some() && cover.is_none();
        self.course_left_s -= dt;
        if self.course_left_s <= 0.0 {
            let kept = self.along;
            self.new_course(out, cover);
            if goes_far && back.is_some() && kept != Vector3::ZERO {
                self.along = kept;
            }
            if self.darts.is_some() {
                self.course_left_s = f64::INFINITY;
            }
        }
        let mut hold_m = self.hold_m;
        if let Some(way) = inward {
            self.along = way;
        } else if let Some(way) = back {
            // With the hull between it and the point it goes on round an edge.
            let least = if goes_far { TURNS_BACK_FAR_SIN } else { TURNS_BACK_SIN };
            if f64::from(length(sub(way, scale(out, dot(way, out))))) > least {
                self.along = way;
            }
            hold_m = minf(hold_m, maxf(off_m, self.tactics.circle_near_m));
        }
        let t = &self.tactics;
        self.along = across(out, self.along);
        let speed = minf(t.circle_mps, (CURVE_SHARE * ship.capability.a_main * range_m).sqrt());
        let radial = clampf((hold_m - off_m) * HOLD_GAIN, -t.closing_near_mps, t.circle_mps) - speed * speed / range_m * brain_maths::HORIZON_S;
        (add(scale(self.along, speed as f32), scale(out, radial as f32)), speed + t.closing_near_mps)
    }

    // The next course: turned off this one to either side, or to the side less covered by the target's guns; the first one is any.
    fn new_course(&mut self, out: Vector3, cover: Option<Cover>) {
        let first = self.courses == 0;
        self.courses += 1;
        let t = &self.tactics;
        self.course_left_s = t.course_s * self.weave.pace * f64::from(self.rng.randf_range(0.7, 1.3));
        self.hold_m = f64::from(self.rng.randf_range(t.circle_near_m as f32, t.circle_far_m as f32));
        let from = across(out, if first { UP } else { self.along });
        let tries = match (first, cover) {
            (true, Some(_)) => FIRST_COURSES,
            (true, None) => 1,
            _ => 2,
        };
        let turn = if first {
            TAU * f64::from(self.rng.randf())
        } else {
            self.weave.spread_rad * f64::from(self.rng.randf_range(0.5, 1.5)) * if self.rng.randf() < 0.5 { 1.0 } else { -1.0 }
        };
        let mut best = f64::INFINITY;
        for k in 0..tries {
            let angle = if first { turn + TAU * k as f64 / tries as f64 } else if k == 0 { turn } else { -turn };
            let along = add(scale(from, libm::cos(angle) as f32), scale(cross(out, from), libm::sin(angle) as f32));
            let ahead = add(scale(out, libm::cos(COURSE_AHEAD_RAD) as f32), scale(along, libm::sin(COURSE_AHEAD_RAD) as f32));
            let cost = cover.map_or(0.0, |covered| covered(ahead));
            if cost < best {
                best = cost;
                self.along = along;
            }
        }
    }
}

// `v` laid square to unit `out`, unit; any such way when it lies along it.
fn across(out: Vector3, v: Vector3) -> Vector3 {
    let flat = sub(v, scale(out, dot(v, out)));
    if f64::from(length(flat)) > 1e-3 { normalized(flat) } else { normalized(cross(out, if out.y.abs() < 0.9 { UP } else { RIGHT })) }
}

// The way along the skin toward the middle of the hull on row `row`, when the skin `at` beside the ship, `out` the way off it, lies where
// the hull swings by fast or soon may.
fn off_the_swing(tick: &Tick, row: usize, at: Vector3, out: Vector3) -> Option<Vector3> {
    let rows = tick.rows;
    let arm = sub(at, turns_about(rows, row));
    let may_mps = MAY_TURN_RAD_S * f64::from(length(arm));
    if may_mps.max(f64::from(length(cross(rows.angular[row], arm)))) < SWINGS_MPS {
        return None;
    }
    let inward = scale(normalized(arm), -1.0);
    let flat = sub(inward, scale(out, dot(inward, out)));
    (f64::from(length(flat)) > SWINGS_SIN).then(|| normalized(flat))
}

// Whether a bolt fired now, straight ahead, strikes the hull on row `row` before it burns out.
fn strikes(tick: &Tick, ship: &Ship, row: usize) -> bool {
    let (p, rows) = (&tick.p, tick.rows);
    let Some(hull) = rows.surface(row) else {
        return false;
    };
    let from = add(p.position, p.muzzle_offset);
    let flight = add(scale(p.forward, ship.muzzle_speed_mps as f32), sub(p.velocity, rows.velocities[row]));
    let to = add(from, scale(flight, ship.weapon_lifetime_s as f32));
    let (basis, origin) = (&rows.bases[row], rows.positions[row]);
    surface::sweep(hull, surface::into_body(basis, origin, from), surface::into_body(basis, origin, to), 0.0).is_some()
}
