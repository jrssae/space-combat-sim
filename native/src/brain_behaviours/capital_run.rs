// A fighter's attack runs on a capital ship (M10-T16, D12.10): it sets up out where the capital's arcs cover least (its
// beams weighed most), re-planned every couple of seconds; runs in on a subsystem (a mount covering the approach, then the
// interceptors, the engines, the bays), firing from 1 500 m; and then circles the hull in gun range, its guns on what is nearest,
// each new course to where the arcs cover less, darting between short bursts. A squadron that lost half its ships (`capital_abort`) regroups 5 km off instead. The gun run
// itself is the attack's own (`AttackBrainState`), held to the run's ranges.
use std::f64::consts::TAU;

use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, Pcg, hash_seed};
use crate::capital_brain::attitude::DIRECTIONS;
use crate::capital_brain::{
    BrainMount, CapitalSpec, MOUNT_BEAM, MOUNT_LAUNCHER, POINT_BAY, POINT_ENGINE, ROLE_AC, ROLE_AF, ROLE_DUAL, ROLE_PD,
};
use crate::capital_brain::runs::RunTuning;
use crate::prey;
use crate::surface;
use crate::v3::{add, clampf, cross, dot, length, minf, normalized, scale, sub, xform, xform_inv};

use super::{Ship, Tactics};
use super::attack_brain::{AttackBrainState, Darts};
use super::steer::{Goal, Wish, detour, lane_clear, seek_velocity};
use super::tick::{Prey, Tick};

/// The legs of a run (`LEG_NAMES`).
pub const LEG_SETUP: u8 = 0;
pub const LEG_INBOUND: u8 = 1;
pub const LEG_CIRCLE: u8 = 2;
pub const LEG_REGROUP: u8 = 3;
pub const LEG_NAMES: [&str; 4] = ["setup", "inbound", "circle", "regroup"];

/// `BodyKind.CAPITAL`.
pub const KIND_CAPITAL: u8 = 1;

// How much a mount's arc counts against an approach through it: a beam most, then the anti-fighter guns.
fn coverage_weight(m: &BrainMount) -> f64 {
    if !m.works || m.role == ROLE_PD {
        return 0.0;
    }
    match (m.kind, m.role) {
        (MOUNT_BEAM, _) => 3.0,
        (_, ROLE_AF) => 1.5,
        (_, ROLE_DUAL) => 1.0,
        (MOUNT_LAUNCHER, _) => 0.5,
        (_, ROLE_AC) => 0.5,
        _ => 0.5,
    }
}

// A gun run's numbers for shooting at one part of a prey from `from_m` in: it comes on and holds, and never circles.
fn for_a_part(t: Tactics, from_m: f64, prey: &Prey) -> Tactics {
    Tactics {
        fire_range_m: from_m,
        fire_miss_m: prey::gate_m(t.fire_miss_m, prey.part_m()),
        near_range_m: f64::INFINITY,
        circle_near_m: 0.0,
        ..t
    }
}

// What the capital's guns that bear on `dir` (its frame) weigh.
fn coverage(spec: &CapitalSpec, dir: Vector3) -> f64 {
    spec.mounts.iter().filter(|m| dot(dir, m.axis) >= m.cos_half).map(coverage_weight).sum()
}

// The set-up point is reached within this, m; the run turns in from up to this far off the planned line, rad (cos).
const SETUP_REACHED_M: f64 = 500.0;
const ON_LINE_COS: f32 = 0.9;
// Dead astern, in a hull's own frame.
const ASTERN: Vector3 = Vector3::new(0.0, 0.0, 1.0);
// A raider closing on its prey keeps to a speed it can stop from on this share of its retros, and backs off at most this fast, m/s.
const HOLD_BRAKE_SHARE: f64 = 0.7;
const HOLD_BACK_MPS: f64 = 20.0;
// The share of the arcs' weight a way round costs, and of a random tie-break per run, so a squadron spreads its runs.
const TRAVEL_COST: f64 = 0.15;
const JITTER: f64 = 0.1;
// How far past the edge of a gun's clear side a raider comes round to, as a cosine.
const GUN_ROOM_COS: f64 = 0.15;
// How fast a raider slides aside while another is in its line of fire, m/s.
const ASIDE_MPS: f64 = 15.0;
// The slowest a set-up or regroup closes on its point, m/s, and over how long it meets the distance, s.
const SETUP_MIN_MPS: f64 = 20.0;
const ARRIVE_S: f64 = 3.0;

/// One fighter's runs on its capital target.
pub struct CapitalRun {
    pub leg: u8,
    target_id: i64,
    plan_s: f64,
    /// The way in, in the capital's frame (unit), and the point aimed at there.
    pub dir_local: Vector3,
    pub aim_local: Option<Vector3>,
    course: i64,
    pub runs: i64,
    seed: i64,
    rng: Pcg,
    pub goal: Vector3,
    pub firing: bool,
    pub last_range_m: f64,
    /// A raider's run that closes on its prey no faster than it can stop: nothing for the avoidance to do about that hull.
    pub holds_off: bool,
}

impl CapitalRun {
    pub fn new(seed: i64) -> Self {
        CapitalRun {
            leg: LEG_SETUP,
            target_id: 0,
            plan_s: 0.0,
            dir_local: Vector3::new(0.0, 0.0, -1.0),
            aim_local: None,
            course: 0,
            runs: 0,
            seed,
            rng: Pcg::seeded(hash_seed(seed, "capital runs")),
            goal: Vector3::ZERO,
            firing: false,
            last_range_m: f64::INFINITY,
            holds_off: false,
        }
    }

    /// A new target, or the brain's reset: the run starts over from its set-up, planned at once.
    pub fn restart(&mut self, target_id: i64) {
        self.leg = LEG_SETUP;
        self.target_id = target_id;
        self.plan_s = f64::INFINITY;
        self.course = 0;
        self.runs = 0;
        self.rng = Pcg::seeded(hash_seed(self.seed, "capital runs"));
        self.firing = false;
        self.last_range_m = f64::INFINITY;
    }

    /// One think of the run on capital `spec` at row `t` (its marker `target_id`): the flight into `cmd`; whether the trigger
    /// is held. `abort`: the squadron lost half its ships, so it regroups off the capital and holds its fire.
    #[allow(clippy::too_many_arguments)]
    pub fn engage(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        gun: &mut AttackBrainState,
        spec: &CapitalSpec,
        t: usize,
        target_id: i64,
        runs: &RunTuning,
        abort: bool,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        if target_id != self.target_id {
            self.restart(target_id);
        }
        self.firing = false;
        self.plan_s += dt;
        let rows = tick.rows;
        let (centre, basis, radius) = (rows.positions[t], rows.bases[t], rows.radii[t]);
        let p = &tick.p;
        let from_centre = sub(p.position, centre);
        let range_m = f64::from(length(from_centre));
        self.last_range_m = range_m;
        let target_v = rows.velocities[t];
        let out_dir = if range_m > 1e-3 { normalized(from_centre) } else { Vector3::new(0.0, 1.0, 0.0) };
        if abort {
            self.enter(LEG_REGROUP);
        } else if self.leg == LEG_REGROUP {
            self.enter(LEG_SETUP);
            self.plan_s = f64::INFINITY;
            gun.restart();
        }
        if self.leg == LEG_SETUP && self.plan_s >= runs.replan_s {
            self.plan(spec, xform_inv(&basis, out_dir));
        }
        match self.leg {
            LEG_SETUP => {
                let world_dir = normalized(xform(&basis, self.dir_local));
                let setup_m = runs.open_m + radius;
                self.goal = add(centre, scale(world_dir, setup_m as f32));
                let to_goal = sub(self.goal, p.position);
                let d = f64::from(length(to_goal));
                let on_line = dot(out_dir, world_dir) > ON_LINE_COS && range_m < setup_m + SETUP_REACHED_M;
                // One that is on top of it already starts from there.
                if d < SETUP_REACHED_M || on_line || range_m < runs.fire_from_m + radius {
                    self.enter(LEG_INBOUND);
                } else {
                    self.fly_to(tick, ship, self.goal, target_v, d, gun.tactics.closing_far_mps, cmd, wish);
                    return false;
                }
            }
            LEG_REGROUP => {
                self.goal = add(centre, scale(out_dir, (runs.regroup_m + radius) as f32));
                let d = f64::from(length(sub(self.goal, p.position)));
                self.fly_to(tick, ship, self.goal, target_v, d, gun.tactics.closing_far_mps, cmd, wish);
                return false;
            }
            _ => {}
        }
        // The attack's own gun run, held to the run's ranges: it fires inside `fire_from_m` and then circles the hull from
        // `fire_to_m` to `circle_to_m` off it, where its arcs cover least, in darts and bursts.
        if self.course != gun.courses {
            self.course = gun.courses;
            self.runs += 1;
            self.aim_local = aim_on(spec, xform_inv(&basis, out_dir));
        }
        let held = gun.tactics;
        gun.tactics.fire_range_m = held.fire_range_m.max(runs.fire_from_m);
        // On a hull kilometers long the part may lie out of gun range while the pilot is already at the skin: it takes one near by.
        let at_local = xform_inv(&basis, from_centre);
        let is_far = |part: Vector3| f64::from(length(sub(part, at_local))) > gun.tactics.fire_range_m;
        let near_m = if self.leg == LEG_CIRCLE { gun.tactics.fire_range_m } else { runs.circle_to_m };
        if self.aim_local.is_some_and(is_far) && surface::nearest_of_row(rows, t, p.position).is_some_and(|(_, off_m)| off_m < near_m) {
            self.aim_local = aim_near(spec, at_local, runs.circle_to_m);
        }
        let aim_point = match self.aim_local {
            Some(local) => add(centre, xform(&basis, local)),
            None => surface::nearest_of_row(rows, t, p.position).map_or(centre, |(at, _)| at),
        };
        gun.tactics.circle_near_m = runs.fire_to_m;
        gun.tactics.circle_far_m = runs.circle_to_m;
        gun.darts = Some(Darts::warship(runs));
        self.goal = aim_point;
        gun.hull_row = Some(t);
        let covered = |out: Vector3| coverage(spec, xform_inv(&basis, out));
        self.firing = gun.engage(tick, ship, target_id, aim_point, tick.velocity_at(t, aim_point), 0.0, Some(&covered), dt, cmd, wish);
        gun.hull_row = None;
        gun.darts = None;
        gun.tactics = held;
        self.enter(if gun.circles() { LEG_CIRCLE } else { LEG_INBOUND });
        self.firing
    }

    /// One think of a raider's run on `prey` at row `t` (its marker `target_id`): at the engine nearest it, from astern where
    /// the hull is not in the way, or with `guns` at the nearest gun, from that gun's side of the hull. It comes round to where
    /// the shot is clear, closes in and stays there, firing; whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn stop(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        gun: &mut AttackBrainState,
        prey: &Prey,
        guns: bool,
        t: usize,
        target_id: i64,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        if target_id != self.target_id {
            self.restart(target_id);
        }
        self.plan_s += dt;
        self.holds_off = false;
        let (n, p, rows) = (&tick.raiders, &tick.p, tick.rows);
        let (centre, basis) = (rows.positions[t], rows.bases[t]);
        let at_local = xform_inv(&basis, sub(p.position, centre));
        let gunner = if guns { prey.gun(at_local) } else { None };
        let part = gunner.or_else(|| prey.engine(at_local)).unwrap_or(Vector3::ZERO);
        let (side, side_cos) = gunner.map_or((ASTERN, n.astern_cos), |g| (prey::side_of(g), prey::GUN_CLEAR_COS));
        self.aim_local = Some(part);
        let aim_point = add(centre, xform(&basis, part));
        let from_part = sub(at_local, part);
        let gap = f64::from(length(from_part));
        self.last_range_m = gap;
        let v_point = tick.velocity_at(t, aim_point);
        let bearing = if gap > 1e-3 { normalized(from_part) } else { side };
        if f64::from(dot(bearing, side)) < side_cos {
            if self.leg != LEG_SETUP || self.plan_s >= n.replan_s {
                self.enter(LEG_SETUP);
                self.plan_s = 0.0;
                self.dir_local = if gunner.is_some() {
                    prey::turned(bearing, side, side_cos + GUN_ROOM_COS)
                } else {
                    self.way_in(bearing, side, n.astern_cos)
                };
            }
            self.firing = false;
            let out = clampf(gap, n.hold_m, n.open_m);
            self.goal = add(aim_point, scale(xform(&basis, self.dir_local), out as f32));
            let d = f64::from(length(sub(self.goal, p.position)));
            self.fly_to(tick, ship, self.goal, v_point, d, gun.tactics.closing_far_mps, cmd, wish);
            if gap < n.open_m {
                // Close by it slides round with its nose on the prey, ready to shoot as it gets there.
                cmd.rot = brain_maths::face(&tick.p.basis, sub(aim_point, tick.p.position), ship.capability.rate_max, brain_maths::K_FACE);
                let way = wish.velocity;
                self.firing = self.shoot_in_passing(tick, ship, gun, prey, gunner.is_some(), t, target_id, dt, cmd, wish);
                seek_velocity(cmd, &tick.p, &ship.capability, way, true, wish);
            }
            return self.firing;
        }
        if self.leg != LEG_INBOUND || gun.state != AttackBrainState::APPROACH {
            self.enter(LEG_INBOUND);
            gun.restart();
        }
        let held = gun.tactics;
        gun.tactics = for_a_part(held, n.fire_from_m, prey);
        let room = gap - n.hold_m;
        let stops_from = (2.0 * HOLD_BRAKE_SHARE * ship.capability.a_retro * room.abs()).sqrt();
        gun.tactics.closing_near_mps = if room > 0.0 { minf(stops_from, held.closing_far_mps) } else { -minf(stops_from, HOLD_BACK_MPS) };
        self.holds_off = gap > 0.5 * n.hold_m;
        self.goal = aim_point;
        self.firing = gun.engage(tick, ship, target_id, aim_point, v_point, 0.0, None, dt, cmd, wish);
        gun.tactics = held;
        if !self.firing && gap < n.fire_from_m && !lane_clear(tick, gap, target_id) {
            let aside = scale(self.aside(bearing), ASIDE_MPS as f32);
            seek_velocity(cmd, &tick.p, &ship.capability, add(wish.velocity, aside), true, wish);
        }
        self.firing
    }

    // On its way round to an engine it shoots at a gun it has a clear shot at, and on its way to a gun at an engine: whether the
    // trigger is held, with the nose turned there.
    #[allow(clippy::too_many_arguments)]
    fn shoot_in_passing(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        gun: &mut AttackBrainState,
        prey: &Prey,
        to_gun: bool,
        t: usize,
        target_id: i64,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let n = &tick.raiders;
        let (centre, basis) = (tick.rows.positions[t], tick.rows.bases[t]);
        let at_local = xform_inv(&basis, sub(tick.p.position, centre));
        let part = if to_gun { prey.engine(at_local) } else { prey.gun(at_local) };
        let is_clear = |at: Vector3| {
            if to_gun { f64::from(dot(normalized(sub(at_local, at)), ASTERN)) > n.astern_cos } else { prey::is_clear(at, at_local) }
        };
        let Some(part) = part.filter(|&at| is_clear(at) && f64::from(length(sub(at_local, at))) < n.fire_from_m) else {
            return false;
        };
        self.aim_local = Some(part);
        if gun.state != AttackBrainState::APPROACH {
            gun.restart();
        }
        let held = gun.tactics;
        gun.tactics = for_a_part(held, n.fire_from_m, prey);
        let aim_point = add(centre, xform(&basis, part));
        let firing = gun.engage(tick, ship, target_id, aim_point, tick.velocity_at(t, aim_point), 0.0, None, dt, cmd, wish);
        gun.tactics = held;
        firing
    }

    // Across `line`, to this pilot's own side of it, so two that block each other's line of fire part.
    pub(super) fn aside(&self, line: Vector3) -> Vector3 {
        let helper = if line.y.abs() < 0.95 { Vector3::new(0.0, 1.0, 0.0) } else { Vector3::new(1.0, 0.0, 0.0) };
        let right = normalized(cross(line, helper));
        let turn = TAU * f64::from(Pcg::seeded(hash_seed(self.seed, "aside")).randf());
        add(scale(right, libm::cos(turn) as f32), scale(cross(right, line), libm::sin(turn) as f32))
    }

    // The way in to a part from `bearing` (the hull's frame, from the part): the least way round to within `side_cos` of `side`, a
    // seeded share apart, so a wing comes in from several sides.
    fn way_in(&mut self, bearing: Vector3, side: Vector3, side_cos: f64) -> Vector3 {
        let mut best: Option<(f64, Vector3)> = None;
        for d in DIRECTIONS {
            if f64::from(dot(d, side)) < side_cos {
                continue;
            }
            let cost = TRAVEL_COST * 0.5 * (1.0 - f64::from(dot(d, bearing))) + JITTER * f64::from(self.rng.randf());
            if best.is_none_or(|(c, _)| cost < c) {
                best = Some((cost, d));
            }
        }
        best.map_or(side, |(_, d)| d)
    }

    fn enter(&mut self, leg: u8) {
        self.leg = leg;
    }

    // The way in least covered by the capital's arcs, a little for the way round from `bearing` (the fighter's own bearing
    // from the capital, its frame), and a seeded share per run; then the point to run at on that side.
    fn plan(&mut self, spec: &CapitalSpec, bearing: Vector3) {
        self.plan_s = 0.0;
        let total: f64 = spec.mounts.iter().map(coverage_weight).sum::<f64>().max(1.0);
        let mut best: Option<(f64, usize)> = None;
        for (k, d) in DIRECTIONS.iter().enumerate() {
            let covered = coverage(spec, *d);
            let way = 0.5 * (1.0 - f64::from(dot(*d, bearing)));
            let cost = covered + total * (TRAVEL_COST * way + JITTER * f64::from(self.rng.randf()));
            if best.is_none_or(|(c, _)| cost < c) {
                best = Some((cost, k));
            }
        }
        self.dir_local = DIRECTIONS[best.map_or(0, |(_, k)| k)];
        self.aim_local = aim_on(spec, self.dir_local);
    }

    pub fn leg_name(&self) -> &'static str {
        LEG_NAMES[usize::from(self.leg).min(LEG_NAMES.len() - 1)]
    }
}

/// The point a run in along `dir` (the capital's frame) aims at: a working mount whose arc covers the way in, the strongest
/// nearest the way; else an interceptor on that side; else an engine; else a bay; else none (the nearest skin).
pub fn aim_on(spec: &CapitalSpec, dir: Vector3) -> Option<Vector3> {
    let near_side = |at: Vector3| dot(normalized(at), dir) > 0.0;
    let along = |at: Vector3| -f64::from(dot(at, dir));
    let covering = spec
        .mounts
        .iter()
        .filter(|m| m.works && m.role != ROLE_PD && dot(dir, m.axis) >= m.cos_half && near_side(m.at))
        .min_by(|a, b| (-coverage_weight(a), along(a.at)).partial_cmp(&(-coverage_weight(b), along(b.at))).unwrap_or(std::cmp::Ordering::Equal));
    if let Some(m) = covering {
        return Some(m.at);
    }
    let pd = spec
        .mounts
        .iter()
        .filter(|m| m.works && m.role == ROLE_PD && near_side(m.at))
        .min_by(|a, b| along(a.at).total_cmp(&along(b.at)));
    if let Some(m) = pd {
        return Some(m.at);
    }
    for kind in [POINT_ENGINE, POINT_BAY] {
        let found = spec
            .points
            .iter()
            .filter(|p| p.works && p.kind == kind)
            .min_by(|a, b| along(a.at).total_cmp(&along(b.at)));
        if let Some(p) = found {
            return Some(p.at);
        }
    }
    None
}

// The nearest working gun within `reach_m` of `at` (the capital's frame) that bears on it, so the hull is not in between; none:
// the nearest skin.
fn aim_near(spec: &CapitalSpec, at: Vector3, reach_m: f64) -> Option<Vector3> {
    spec.mounts
        .iter()
        .filter(|m| m.works && dot(normalized(sub(at, m.at)), m.axis) >= m.cos_half)
        .map(|m| (f64::from(length(sub(at, m.at))), m.at))
        .filter(|&(away_m, _)| away_m < reach_m)
        .min_by(|a, b| a.0.total_cmp(&b.0))
        .map(|(_, gun)| gun)
}

impl CapitalRun {
    // Flies toward `goal` (World) as fast as it can still meet it, round any big hull in the way.
    #[allow(clippy::too_many_arguments)]
    fn fly_to(
        &self,
        tick: &Tick,
        ship: &Ship,
        goal: Vector3,
        target_v: Vector3,
        d: f64,
        max_mps: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) {
        let p = &tick.p;
        let speed = (d / ARRIVE_S).clamp(SETUP_MIN_MPS, max_mps.max(SETUP_MIN_MPS));
        let way = if d > 1e-3 { normalized(sub(goal, p.position)) } else { p.forward };
        let v_des = detour(tick, ship, Goal { at: goal, moves: target_v, speed }, &mut wish.side).unwrap_or_else(|| add(target_v, scale(way, speed as f32)));
        let dv = sub(v_des, p.velocity);
        let face = if f64::from(length(dv)) > 1.0 { normalized(dv) } else { way };
        cmd.rot = brain_maths::face(&p.basis, face, ship.capability.rate_max, brain_maths::K_FACE);
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }
}
