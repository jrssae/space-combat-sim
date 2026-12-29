//! Following a path: waypoints, docking lanes and the flight demos with their results.
use godot::builtin::Vector3;

use crate::brain_maths::{self, Capability, FlightCmd, Manoeuvre};
use crate::v3::{
    add, clampf, distance, div_s, dot, length, length_squared, maxf, minf, normalized, rotated, scale, snappedf, sub,
};

use super::retreat::RetreatState;
use super::steer::{Goal, Wish, detour_round, has_attackable, seek_velocity, stop_short, stop_speed};
use super::tick::{Percept, Tick};
use super::{Context, Describe, PathResult, Route, Ship, TARGET_NONE};

#[derive(Default)]
pub(super) struct PathState {
    pub(super) index: usize,
    pub(super) phase: u8,
    pub(super) lag_m: f64,
    manoeuvre: Option<Manoeuvre>,
    pub(super) visited: Vec<i32>,
    pub(super) results: Vec<PathResult>,
    demo_due: bool,
    pub(super) hold_left_s: f64,
    // A civilian's leg back to its route after a flee, until it reaches the next point: flown round any hull bigger than
    // itself and never faster at one than it can stop from.
    pub(super) rejoining: bool,
}

impl PathState {
    const SCORE: f64 = 0.5;
    const STAND_BY_SCORE: f64 = 0.1;
    const RUN_UP_FRACTION: f64 = 0.9;
    const LEAD: u8 = 0;
    const WAIT: u8 = 1;
    const RUN_UP: u8 = 2;
    const DEMO: u8 = 3;
    const HOLD: u8 = 4;
    const DONE: u8 = 5;
    const PHASE_NAMES: [&'static str; 6] = ["lead", "wait", "run_up", "demo", "hold", "done"];
    const ARRIVAL_M: f64 = 150.0;

    pub(super) fn reset(&mut self) {
        self.index = 0;
        self.phase = Self::LEAD;
        self.lag_m = 0.0;
        self.manoeuvre = None;
        self.visited.clear();
        self.results.clear();
        self.demo_due = false;
        self.hold_left_s = 0.0;
        self.rejoining = false;
    }

    pub(super) fn enter(&mut self) {
        if self.phase == Self::DEMO
            && let Some(m) = &self.manoeuvre
        {
            self.manoeuvre = Manoeuvre::create(m.kind);
        }
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let Some(route) = &ctx.route else {
            return 0.0;
        };
        if route.points.is_empty() || self.phase == Self::DONE {
            return 0.0;
        }
        if route.yield_to_attack && has_attackable(tick, ctx) {
            return Self::STAND_BY_SCORE;
        }
        Self::SCORE
    }

    // `Route.lag_to`: the distance to the pace ship, INF out of sight, 0 without pacing.
    fn lag_to(tick: &Tick, route: &Route) -> f64 {
        if route.pace_id == 0 {
            return 0.0;
        }
        for k in 0..tick.contacts.len() {
            let row = tick.row(k);
            if tick.rows.ids[row] == route.pace_id {
                return f64::from(distance(tick.p.position, tick.rows.positions[row]));
            }
        }
        f64::INFINITY
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        route: &Option<Route>,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) {
        let Some(route) = route else {
            return;
        };
        if route.points.is_empty() {
            return;
        }
        let p = &tick.p;
        self.lag_m = Self::lag_to(tick, route);
        self.settle(p, route);
        match self.phase {
            Self::LEAD if self.rejoins(tick, route) => {
                let goal = p.local_of(route.points[self.index]);
                let mut speed = route.pace_speed(self.lag_m);
                // A point it holds at is reached slowly enough to stop there.
                if route.holds[self.index] > 0.0 {
                    let left = f64::from(length(sub(goal, p.position))) - 0.5 * Self::arrival_m(route);
                    speed = minf(speed, stop_speed(&ship.capability, left));
                }
                Self::rejoin(tick, cmd, ship, goal, speed, wish);
            }
            Self::LEAD if route.precise => self.fly_lane(tick, cmd, ship, route, wish),
            Self::LEAD => {
                let (at, speed) = (p.local_of(route.points[self.index]), route.pace_speed(self.lag_m));
                self.fly(cmd, p, ship, sub(at, p.position), speed, wish);
                wish.goal = Some(Goal { at, moves: Vector3::ZERO, speed });
            }
            Self::RUN_UP => {
                let dir = self.run_up_direction(p, route);
                self.fly(cmd, p, ship, dir, route.cruise_mps, wish);
            }
            Self::DEMO => {
                let Some(m) = self.manoeuvre.as_mut() else {
                    return;
                };
                *cmd = m.step(&p.pose(), &ship.capability, dt);
                wish.velocity = m.desired_velocity;
                wish.has = m.has_desired_velocity;
                wish.all_axes = false;
                if m.done {
                    self.finish_demo(route);
                }
            }
            Self::HOLD => {
                self.hold_left_s -= dt;
                // A hold in the turning drum keeps turning with it: the brake would stop the roll, and a wide hull
                // left behind by the drum meets the doorway's edge on its way out.
                if route.precise && Self::lane_spin(route, self.index).is_some() {
                    self.hold_lane(tick, cmd, ship, route, wish);
                    return;
                }
                cmd.brake = true;
                // A docking lane's hold keeps the hull as the lane asked (a freighter stern to the bay).
                if route.precise
                    && let Some(face) = route.faces.get(self.index)
                    && f64::from(length_squared(*face)) > 1e-12
                {
                    cmd.rot = brain_maths::face(&p.basis, *face, ship.capability.rate_max, brain_maths::K_FACE);
                }
            }
            _ => cmd.brake = true,
        }
    }

    pub(super) fn target_id(&self, route: &Option<Route>) -> i64 {
        if self.phase == Self::WAIT
            && let Some(r) = route
            && r.pace_id != 0
        {
            return r.pace_id;
        }
        TARGET_NONE
    }

    // `BehaviourFollowPath._settle`: through the phases until one has something to fly this tick.
    fn settle(&mut self, p: &Percept, route: &Route) {
        for _ in 0..Self::PHASE_NAMES.len() {
            let before = self.phase;
            match self.phase {
                Self::LEAD => {
                    if Route::should_wait(self.lag_m, false) {
                        self.phase = Self::WAIT;
                    } else if f64::from(length(sub(
                        p.local_of(route.points[self.index]),
                        p.position,
                    ))) < Self::arrival_m(route)
                        || Self::passed(p, route, self.index)
                    {
                        self.arrive(route);
                    }
                }
                Self::WAIT => {
                    if !Route::should_wait(self.lag_m, true) {
                        self.phase = if self.demo_due {
                            Self::RUN_UP
                        } else {
                            Self::LEAD
                        };
                    }
                }
                Self::RUN_UP => {
                    if Route::should_wait(self.lag_m, true) {
                        self.phase = Self::WAIT;
                    } else if !self.manoeuvre.as_ref().is_some_and(Manoeuvre::needs_speed)
                        || f64::from(length(p.velocity)) >= Self::RUN_UP_FRACTION * route.cruise_mps
                    {
                        self.phase = Self::DEMO;
                    }
                }
                Self::HOLD if self.hold_left_s <= 0.0 => self.advance(route),
                _ => {}
            }
            if self.phase == before {
                return;
            }
        }
    }

    fn arrive(&mut self, route: &Route) {
        self.rejoining = false;
        self.visited.push(self.index as i32);
        let demo = route.demos[self.index];
        if demo != 0 {
            self.demo_due = true;
            self.manoeuvre = Manoeuvre::create(demo - 1);
            self.phase = Self::RUN_UP;
        } else if route.holds[self.index] > 0.0 {
            self.hold_left_s = route.holds[self.index];
            self.phase = Self::HOLD;
        } else {
            self.advance(route);
        }
    }

    fn finish_demo(&mut self, route: &Route) {
        if let Some(m) = &self.manoeuvre {
            self.results.push(PathResult {
                outcome: m.result(),
                demo: m.kind,
                index: self.index as i64,
            });
        }
        self.demo_due = false;
        let hold = route.holds[self.index];
        if hold > 0.0 {
            self.hold_left_s = hold;
            self.phase = Self::HOLD;
        } else {
            self.advance(route);
        }
    }

    fn advance(&mut self, route: &Route) {
        self.demo_due = false;
        let next = route.next_index(self.index);
        if next < 0 {
            self.phase = Self::DONE;
            return;
        }
        self.index = next as usize;
        self.phase = Self::LEAD;
    }

    fn run_up_direction(&self, p: &Percept, route: &Route) -> Vector3 {
        let next = route.next_index(self.index);
        if next >= 0 {
            let to = sub(p.local_of(route.points[next as usize]), p.position);
            if f64::from(length(to)) > Self::ARRIVAL_M {
                return to;
            }
        }
        if f64::from(length(p.velocity)) > 1.0 {
            p.velocity
        } else {
            p.forward
        }
    }

    // How near a waypoint counts as reached: a docking lane's own distance, else `ARRIVAL_M`.
    fn arrival_m(route: &Route) -> f64 {
        if route.precise && route.arrival_m > 0.0 {
            route.arrival_m
        } else {
            Self::ARRIVAL_M
        }
    }

    // Whether a docking lane's waypoint that does not hold lies behind the ship along its leg: flown past, a little wide.
    fn passed(p: &Percept, route: &Route, index: usize) -> bool {
        if !route.precise || index == 0 || route.holds[index] > 0.0 {
            return false;
        }
        let goal = p.local_of(route.points[index]);
        let leg = sub(goal, p.local_of(route.points[index - 1]));
        f64::from(length(leg)) > 1.0 && f64::from(dot(sub(goal, p.position), leg)) <= 0.0
    }

    // One tick along a docking lane: along the leg to the waypoint with the sideways error steered out, slowing
    // into a waypoint that holds; the nose where the lane asks (a freighter backs in), any thruster doing the work; and
    // the hull turning with the lane's spin (a ship matches the drum's roll before its tunnel).
    fn fly_lane(&mut self, tick: &Tick, cmd: &mut FlightCmd, ship: &Ship, route: &Route, wish: &mut Wish) {
        let p = &tick.p;
        const LANE_GAIN: f64 = 0.5;
        const BRAKE_SHARE: f64 = 0.4;
        const CREEP_MPS: f64 = 3.0;
        let cap = &ship.capability;
        let goal = p.local_of(route.points[self.index]);
        let to = sub(goal, p.position);
        let d = f64::from(length(to));
        let toward = if d > 1e-6 { div_s(to, d as f32) } else { p.forward };
        let mut speed = route.cruise_mps;
        if route.holds[self.index] > 0.0 {
            let a_slow = BRAKE_SHARE * maxf(minf(cap.a_retro, minf(cap.a_rcs_x, cap.a_rcs_y)), 0.01);
            let stop = (2.0 * a_slow * maxf(d - 0.5 * Self::arrival_m(route), 0.0)).sqrt();
            speed = minf(speed, maxf(stop, CREEP_MPS));
        }
        let face = route.faces.get(self.index).copied().unwrap_or(Vector3::ZERO);
        let fixed = f64::from(length_squared(face)) > 1e-12;
        // A lane's first point has no leg to be steered along. The nose goes on the change of velocity: kept on the point, a freighter
        // that drifts past it circles it for good, as its thrusters are too weak to stop the drift.
        if self.index == 0 && !fixed && route.holds[0] <= 0.0 && Self::lane_spin(route, 0).is_none() {
            RetreatState::burn(cmd, p, ship, scale(toward, speed as f32), toward, wish);
            return;
        }
        let mut along = toward;
        let mut v_des = scale(toward, speed as f32);
        if self.index > 0 {
            let from = p.local_of(route.points[self.index - 1]);
            let leg = sub(goal, from);
            if f64::from(length(leg)) > 1.0 {
                along = normalized(leg);
                let off = sub(p.position, from);
                let side = sub(off, scale(along, dot(off, along)));
                let mut pull = scale(side, -LANE_GAIN as f32);
                let most = 0.5 * speed;
                if f64::from(length(pull)) > most {
                    pull = scale(normalized(pull), most as f32);
                }
                // Past the waypoint (an overshoot) the way along the leg is back to it.
                let left = f64::from(dot(to, along));
                let ahead = clampf(left / maxf(Self::arrival_m(route), 1.0), -1.0, 1.0);
                v_des = add(scale(along, (speed * ahead) as f32), pull);
            }
        }
        let nose = if fixed { face } else { along };
        // A nose the lane fixes is brought round before the leg is flown (a freighter turns, then backs in): no way
        // made beyond a quarter turn off, all of it within `ALIGNED_COS`.
        if fixed {
            const ALIGNED_COS: f64 = 0.9;
            let cos = f64::from(dot(p.forward, normalized(face)));
            v_des = scale(v_des, clampf(cos / ALIGNED_COS, 0.0, 1.0) as f32);
        }
        cmd.rot = brain_maths::face(&p.basis, nose, cap.rate_max, brain_maths::K_FACE);
        if let Some(spin) = Self::lane_spin(route, self.index) {
            cmd.rot.z = Self::lane_roll(tick, cap, spin, Self::lane_turn(route, self.index)) as f32;
        }
        seek_velocity(cmd, p, cap, v_des, true, wish);
    }

    // The turn rate a docking lane's waypoint asks to match about the nose, if any.
    fn lane_spin(route: &Route, index: usize) -> Option<Vector3> {
        route
            .spins
            .get(index)
            .copied()
            .filter(|s| f64::from(length_squared(*s)) > 1e-12)
    }

    // How far the lane's square up is turned about its spin from the turning surface's own up (radians).
    fn lane_turn(route: &Route, index: usize) -> f32 {
        route.rolls.get(index).copied().unwrap_or(0.0)
    }

    // The roll that turns the hull with the lane's spin and lies it square in the turning hull nearby: its top to the
    // surface's up turned by `turn` about the spin (an opening turned in its drum).
    fn lane_roll(tick: &Tick, cap: &Capability, spin: Vector3, turn: f32) -> f64 {
        let p = &tick.p;
        let mut roll = brain_maths::match_roll(&p.basis, spin, cap.rate_max);
        // Turning as fast as the tunnel is not yet lying square in it: the hull's top is also brought to the
        // turning hull's own (a 40 m span does not pass a 34 m tunnel on its side).
        if let Some(j) = tick
            .contacts
            .iter()
            .map(|&r| r as usize)
            .find(|&j| tick.rows.surface(j).is_some_and(|s| s.spin_rad_s != 0.0))
        {
            let up = if turn != 0.0 { rotated(tick.up_of(j), normalized(spin), turn) } else { tick.up_of(j) };
            roll += brain_maths::align_roll(&p.basis, up, cap.rate_max, brain_maths::K_FACE);
        }
        clampf(roll, -1.0, 1.0)
    }

    // Holding at a docking lane's waypoint that turns (the void behind the drum's doors): kept on the point by the
    // thrusters, the nose where it was or where the lane asks, the hull turning square with the drum.
    fn hold_lane(&mut self, tick: &Tick, cmd: &mut FlightCmd, ship: &Ship, route: &Route, wish: &mut Wish) {
        const HOLD_GAIN: f64 = 0.3;
        const HOLD_MPS: f64 = 2.0;
        let p = &tick.p;
        let cap = &ship.capability;
        let to = sub(p.local_of(route.points[self.index]), p.position);
        let mut v_des = scale(to, HOLD_GAIN as f32);
        if f64::from(length(v_des)) > HOLD_MPS {
            v_des = scale(normalized(v_des), HOLD_MPS as f32);
        }
        let face = route.faces.get(self.index).copied().unwrap_or(Vector3::ZERO);
        let nose = if f64::from(length_squared(face)) > 1e-12 { face } else { p.forward };
        cmd.rot = brain_maths::face(&p.basis, nose, cap.rate_max, brain_maths::K_FACE);
        if let Some(spin) = Self::lane_spin(route, self.index) {
            cmd.rot.z = Self::lane_roll(tick, cap, spin, Self::lane_turn(route, self.index)) as f32;
        }
        seek_velocity(cmd, p, cap, v_des, true, wish);
    }

    // Whether this tick's leg is a civilian's way back to its route after a flee: any leg of a free route, or the way to a
    // docking lane's first point (from wherever the flee left it, not along the lane, so not trusted against the hulls).
    pub(super) fn rejoins(&self, tick: &Tick, route: &Route) -> bool {
        self.rejoining && self.phase == Self::LEAD && tick.own_civilian() && (!route.precise || self.index == 0)
    }

    // A civilian's leg back to its route after a flee: toward `goal` at `speed`, round any hull bigger than itself that
    // stands in the way, slowed to what it can stop from before a hull's skin, its nose on the change of velocity so the
    // main engine does what a freighter's weak thrusters cannot.
    fn rejoin(tick: &Tick, cmd: &mut FlightCmd, ship: &Ship, goal: Vector3, speed: f64, wish: &mut Wish) {
        let p = &tick.p;
        let to = sub(goal, p.position);
        let d = f64::from(length(to));
        let dir = if d > 1e-6 { div_s(to, d as f32) } else { p.forward };
        let v = detour_round(tick, ship, Goal { at: goal, moves: Vector3::ZERO, speed }, ship.radius, 0.0, &mut wish.side).unwrap_or(scale(dir, speed as f32));
        RetreatState::burn(cmd, p, ship, stop_short(tick, ship, v), dir, wish);
    }

    // `BehaviourFollowPath._fly`: nose along `to`, velocity toward it at `speed`.
    fn fly(
        &mut self,
        cmd: &mut FlightCmd,
        p: &Percept,
        ship: &Ship,
        to: Vector3,
        speed: f64,
        wish: &mut Wish,
    ) {
        let d = f64::from(length(to));
        let dir = if d > 1e-6 {
            div_s(to, d as f32)
        } else {
            p.forward
        };
        cmd.rot = brain_maths::face(&p.basis, dir, ship.capability.rate_max, brain_maths::K_FACE);
        seek_velocity(
            cmd,
            p,
            &ship.capability,
            scale(dir, speed as f32),
            false,
            wish,
        );
    }

    pub(super) fn describe(&self, route: &Option<Route>, d: &mut Describe) {
        d.state = Self::PHASE_NAMES[usize::from(self.phase)].to_string();
        match route {
            Some(r) => d
                .texts
                .push(("nav", format!("NAV {}/{}", self.index + 1, r.points.len()))),
            None => d.texts.push(("nav", "none".to_string())),
        }
        d.numbers.push((
            "lag_m",
            if self.lag_m < f64::INFINITY {
                snappedf(self.lag_m, 1.0)
            } else {
                -1.0
            },
        ));
        let demo = match route {
            Some(r)
                if self.phase != Self::DONE
                    && self.index < r.points.len()
                    && r.demos[self.index] != 0 =>
            {
                brain_maths::MANOEUVRE_NAMES[usize::from(r.demos[self.index] - 1)].to_string()
            }
            _ => "none".to_string(),
        };
        d.texts.push(("demo", demo));
        if self.phase == Self::DEMO
            && let Some(m) = &self.manoeuvre
        {
            d.texts.push(("step", m.state_name()));
        }
    }
}
