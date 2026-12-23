//! The evasion: a pilot under fire jinks off the shooter's line, on a leash to its lead.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, Pcg, Temperament};
use crate::v3::{
    RIGHT, UP, add, clampf, cross, deg_to_rad, dist_sq, div_s, dot, length, length_squared, neg, normalized, rotated,
    scale, snappedf, sub,
};

use super::formation::FormationState;
use super::steer::{Wish, seek_velocity};
use super::tick::Tick;
use super::{Context, Describe, Ship};

pub(super) struct EvadeState {
    seed: i64,
    rng: Pcg,
    side: Vector3,
    pub(super) jink_left_s: f64,
    pub(super) jinks: i64,
    threat: i32,
    threat_id: i64,
    reason: u8,
    base_velocity: Vector3,
    fresh: bool,
    // Past the leash (`Context.leash_m`): the evasion is carrying the ship back toward its lead.
    pub(super) leashed: bool,
    pub(super) lock_until_jinks: i64,
    jink_scale: f64,
    spread_deg: f64,
    reaction_s: f64,
    awareness: f64,
    threat_since_s: f64,
    cos_cone: f64,
}

impl EvadeState {
    const RANGE_M: f64 = 1200.0;
    const NOSE_CONE_DEG: f64 = 15.0;
    const HIT_MEMORY_S: f64 = 2.0;
    const TAIL_SCORE_MIN: f64 = 0.75;
    const INCOMING_SCORE: f64 = 0.6;
    const HIT_SCORE: f64 = 0.5;
    const JINK_MIN_S: f32 = 2.0;
    const JINK_MAX_S: f32 = 4.0;
    const JINK_SPEED_MPS: f32 = 100.0;
    const REVERSAL_SPREAD_DEG: f64 = 45.0;
    const LEASH_CLOSE_MPS: f32 = 150.0;
    const LEASH_BACK: f64 = 0.5;
    const REASON_NAMES: [&'static str; 4] = ["", "tail", "fire", "hit"];

    pub(super) fn new(seed: i64) -> Self {
        let mut s = EvadeState {
            seed,
            rng: Pcg::seeded(seed),
            side: Vector3::ZERO,
            jink_left_s: 0.0,
            jinks: 0,
            threat: -1,
            threat_id: 0,
            reason: 0,
            base_velocity: Vector3::ZERO,
            fresh: true,
            leashed: false,
            lock_until_jinks: 0,
            jink_scale: 1.0,
            spread_deg: Self::REVERSAL_SPREAD_DEG,
            reaction_s: 0.0,
            awareness: 1.0,
            threat_since_s: f64::NEG_INFINITY,
            cos_cone: libm::cos(deg_to_rad(Self::NOSE_CONE_DEG)),
        };
        s.reset();
        s
    }

    pub(super) fn reset(&mut self) {
        self.rng = Pcg::seeded(self.seed);
        self.side = Vector3::ZERO;
        self.jink_left_s = 0.0;
        self.jinks = 0;
        self.threat = -1;
        self.threat_id = 0;
        self.reason = 0;
        self.fresh = true;
        self.leashed = false;
        self.lock_until_jinks = 0;
        self.threat_since_s = f64::NEG_INFINITY;
    }

    pub(super) fn retune(&mut self, t: &Temperament) {
        self.jink_scale = t.jink_factor();
        self.spread_deg = t.reversal_spread_deg();
        self.reaction_s = t.reaction_s();
        self.awareness = t.awareness();
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let p = &tick.p;
        self.threat = -1;
        self.threat_id = 0;
        self.reason = 0;
        let mut best = 0.0;
        for h in 0..tick.lists.hostiles.len() {
            let d = tick.lists.ranges[h];
            if d > Self::RANGE_M || d < 1e-3 {
                continue;
            }
            let off = neg(tick.lists.offsets[h]);
            if dot(p.forward, off) <= 0.0 {
                continue;
            }
            let row = tick.hostile_row(h);
            if f64::from(dot(tick.forward_of(row), div_s(off, d as f32))) < self.cos_cone {
                continue;
            }
            let s = Self::TAIL_SCORE_MIN + (1.0 - Self::TAIL_SCORE_MIN) * (1.0 - d / Self::RANGE_M);
            if s > best {
                best = s;
                self.threat = row as i32;
                self.reason = 1;
            }
        }
        if best < Self::INCOMING_SCORE && p.incoming_fire > 0 {
            best = Self::INCOMING_SCORE;
            self.reason = 2;
        }
        if best > 0.0 {
            if self.threat_since_s == f64::NEG_INFINITY {
                self.threat_since_s = p.now_s;
            }
            if p.now_s - self.threat_since_s < self.reaction_s - 1e-6 {
                best = 0.0;
                self.threat = -1;
                self.reason = 0;
            }
        } else {
            self.threat_since_s = f64::NEG_INFINITY;
        }
        if best < Self::HIT_SCORE && p.now_s - p.last_hit_s < Self::HIT_MEMORY_S {
            best = Self::HIT_SCORE;
            self.reason = 3;
        }
        if best > 0.0 && self.threat < 0 {
            self.threat = Self::likely_shooter(tick);
        }
        if self.threat >= 0 {
            self.threat_id = tick.rows.ids[self.threat as usize];
        }
        if best > 0.0
            && self.reason != 3
            && self.threat >= 0
            && self.threat_id != ctx.attack_target_id
        {
            best = clampf(best * self.awareness, 0.0, 1.0);
        }
        best
    }

    pub(super) fn enter(&mut self) {
        self.fresh = true;
        self.leashed = false;
        self.lock_until_jinks = 0;
    }

    pub(super) fn on_hit(&mut self) {
        self.lock_until_jinks = if self.fresh { 2 } else { self.jinks + 2 };
    }

    pub(super) fn locked(&self) -> bool {
        self.jinks < self.lock_until_jinks
    }

    pub(super) fn think(&mut self, tick: &Tick, ship: &Ship, dt: f64, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        let mut line_of_fire = p.forward;
        if self.threat >= 0 {
            let at = tick.rows.positions[self.threat as usize];
            if f64::from(dist_sq(at, p.position)) > 1e-6 {
                line_of_fire = normalized(sub(p.position, at));
            }
        }
        if self.fresh {
            self.fresh = false;
            self.base_velocity = p.velocity;
            self.jinks = 0;
            self.new_jink(line_of_fire);
        } else {
            self.jink_left_s -= dt;
            if self.jink_left_s <= 0.0 {
                self.new_jink(line_of_fire);
            }
        }
        self.keep_to_leash(tick);
        let across = self.across(line_of_fire);
        let mut v_des = add(self.base_velocity, scale(across, Self::JINK_SPEED_MPS));
        if tick.ctx_leash_m > 0.0 || tick.out_of_reach {
            // On a leash it jinks among its wing, or comes back into it: it keeps off its wingmates as a ship rejoining
            // its slot does. A seeded fight lost two to a jink across the formation without this.
            v_des = FormationState::kept_apart(tick, ship, v_des);
        }
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 1.0 {
                dv
            } else {
                across
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    // `BehaviourEvade._keep_to_leash`: a wingman on a leash does not let a chaser drag it off. Past the leash the jinks
    // ride on a course back toward its lead (its row, else where the wing's link puts it); back, it stays with the lead.
    // Past its carrier's reach every evasion heads back.
    fn keep_to_leash(&mut self, tick: &Tick) {
        if tick.ctx_leash_m <= 0.0 && !tick.out_of_reach && !self.leashed {
            return;
        }
        let p = &tick.p;
        let (lead_at, lead_velocity) = if tick.d.leader >= 0 {
            let l = tick.d.leader as usize;
            (tick.rows.positions[l], tick.rows.velocities[l])
        } else if let Some(link) = tick.ctx_link {
            (p.local_of(link), tick.ctx_link_velocity)
        } else {
            self.leashed = false;
            return;
        };
        let to_lead = sub(lead_at, p.position);
        let away_m = length(to_lead);
        let was = self.leashed;
        let limit = match tick.ctx_leash_m {
            _ if tick.out_of_reach => 0.0,
            leash_m if leash_m <= 0.0 => f64::INFINITY,
            leash_m if was => Self::LEASH_BACK * leash_m,
            leash_m => leash_m,
        };
        self.leashed = f64::from(away_m) > limit;
        if self.leashed {
            self.base_velocity = add(lead_velocity, scale(div_s(to_lead, away_m), Self::LEASH_CLOSE_MPS));
        } else if was {
            self.base_velocity = lead_velocity;
        }
    }

    // `BehaviourEvade._likely_shooter`: the nearest hostile aiming at us, else the one pointing closest.
    fn likely_shooter(tick: &Tick) -> i32 {
        let mut aiming: i32 = -1;
        let mut aiming_d2 = f64::INFINITY;
        let mut closest: i32 = -1;
        let mut closest_dot = f64::NEG_INFINITY;
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let off = sub(tick.p.position, tick.rows.positions[row]);
            let d2 = f64::from(length_squared(off));
            if d2 < 1e-6 {
                continue;
            }
            let d = f64::from(dot(tick.forward_of(row), div_s(off, d2.sqrt() as f32)));
            if d >= libm::cos(deg_to_rad(Self::NOSE_CONE_DEG)) && d2 < aiming_d2 {
                aiming_d2 = d2;
                aiming = row as i32;
            }
            if d > closest_dot {
                closest_dot = d;
                closest = row as i32;
            }
        }
        if aiming >= 0 { aiming } else { closest }
    }

    fn new_jink(&mut self, line_of_fire: Vector3) {
        if self.jinks == 0 {
            let angle = self.rng.randf_range(0.0, std::f32::consts::TAU);
            self.side = rotated(Self::perpendicular(line_of_fire), line_of_fire, angle);
        } else {
            let spread = self.spread_deg as f32;
            let angle = deg_to_rad(f64::from(self.rng.randf_range(-spread, spread)));
            self.side = rotated(neg(self.across(line_of_fire)), line_of_fire, angle as f32);
        }
        self.jink_left_s =
            f64::from(self.rng.randf_range(Self::JINK_MIN_S, Self::JINK_MAX_S)) * self.jink_scale;
        self.jinks += 1;
    }

    fn across(&self, line_of_fire: Vector3) -> Vector3 {
        let s = sub(self.side, scale(line_of_fire, dot(self.side, line_of_fire)));
        if f64::from(length_squared(s)) < 0.01 {
            return Self::perpendicular(line_of_fire);
        }
        normalized(s)
    }

    fn perpendicular(v: Vector3) -> Vector3 {
        let helper = if f64::from(dot(v, UP)).abs() < 0.95 {
            UP
        } else {
            RIGHT
        };
        normalized(cross(v, helper))
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        d.state = format!(
            "jink {} ({})",
            self.jinks,
            Self::REASON_NAMES[usize::from(self.reason)]
        );
        d.names.push(("threat", self.threat_id));
        d.numbers
            .push(("jink_left_s", snappedf(self.jink_left_s, 0.1)));
    }
}
