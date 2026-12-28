//! The guard: hold near a post or a guarded ship and engage what comes close.
use crate::brain_maths::{self, FlightCmd};
use crate::v3::{add, length, normalized, scale, snappedf, sub};

use super::steer::{Goal, Wish, has_attackable, seek_velocity};
use super::tick::Tick;
use super::{Context, Describe, Profile, Ship};

pub(super) struct GuardState {
    cruise_mps: f64,
    pub(super) post_error_m: f64,
}

impl GuardState {
    const SCORE: f64 = 0.25;
    const STAND_BY_SCORE: f64 = 0.1;
    const K_PER_S: f64 = 0.4;
    const NEAR_RANGE_M: f64 = 300.0;
    const NEAR_CLOSURE_MPS: f64 = 40.0;
    const FACE_DV_MPS: f64 = 20.0;
    const ON_POST_M: f64 = 50.0;

    pub(super) fn new(profile: &Profile) -> Self {
        GuardState {
            cruise_mps: profile.cruise_mps,
            post_error_m: -1.0,
        }
    }

    pub(super) fn reset(&mut self) {
        self.post_error_m = -1.0;
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        if !tick.d.guarding {
            return 0.0;
        }
        if has_attackable(tick, ctx) {
            Self::STAND_BY_SCORE
        } else {
            Self::SCORE
        }
    }

    pub(super) fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        let error = sub(tick.d.guard_point, p.position);
        self.post_error_m = f64::from(length(error));
        let cap = if self.post_error_m <= Self::NEAR_RANGE_M {
            Self::NEAR_CLOSURE_MPS
        } else {
            self.cruise_mps
        };
        let mut closure = scale(error, Self::K_PER_S as f32);
        if f64::from(length(closure)) > cap {
            closure = scale(normalized(closure), cap as f32);
        }
        let v_des = add(tick.d.guard_velocity, closure);
        wish.goal = Some(Goal { at: tick.d.guard_point, moves: tick.d.guard_velocity, speed: f64::from(length(closure)) });
        let dv = sub(v_des, p.velocity);
        if f64::from(length(dv)) > Self::FACE_DV_MPS {
            cmd.rot =
                brain_maths::face(&p.basis, dv, ship.capability.rate_max, brain_maths::K_FACE);
        }
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        d.state = if self.post_error_m >= 0.0 && self.post_error_m <= Self::ON_POST_M {
            "on post"
        } else {
            "return"
        }
        .to_string();
        d.numbers.push(("post_m", snappedf(self.post_error_m, 1.0)));
    }
}
