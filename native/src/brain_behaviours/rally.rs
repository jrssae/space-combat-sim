//! The rally: with nothing to attack, a wingman closes on the nearest wingmate in a fight.
use crate::brain_maths::{self, FlightCmd};
use crate::v3::{add, dist_sq, length, normalized, scale, sub};

use super::steer::{Goal, Wish, has_attackable, seek_velocity};
use super::tick::Tick;
use super::{Context, Describe, ORDER_HOLD_POSITION, Profile, Ship};

pub(super) struct RallyState {
    closure_mps: f64,
    to: i32,
    to_id: i64,
}

impl RallyState {
    const SCORE: f64 = 0.2;
    const ARRIVE_M: f64 = 1500.0;
    const EXTRA_MPS: f64 = 100.0;
    const FACE_DV_MPS: f64 = 20.0;

    pub(super) fn new(profile: &Profile) -> Self {
        RallyState {
            closure_mps: profile.cruise_mps + Self::EXTRA_MPS,
            to: -1,
            to_id: 0,
        }
    }

    pub(super) fn reset(&mut self) {}

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        self.to = -1;
        self.to_id = 0;
        // A ship told to hold its position does not leave it for a wingmate's fight.
        if ctx.wing_ids.is_empty() || ctx.order == ORDER_HOLD_POSITION || has_attackable(tick, ctx) {
            return 0.0;
        }
        let mut nearest = f64::INFINITY;
        for list in [tick.contacts, tick.broadcasts] {
            for &r in list {
                let row = r as usize;
                if tick.rows.target_ids[row] > 0 && ctx.wing_ids.contains(&tick.rows.ids[row]) {
                    let d2 = f64::from(dist_sq(tick.rows.positions[row], tick.p.position));
                    if d2 > Self::ARRIVE_M * Self::ARRIVE_M && d2 < nearest {
                        nearest = d2;
                        self.to = r;
                        self.to_id = tick.rows.ids[row];
                    }
                }
            }
        }
        if self.to >= 0 { Self::SCORE } else { 0.0 }
    }

    pub(super) fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        if self.to < 0 {
            return;
        }
        let p = &tick.p;
        let t = self.to as usize;
        let los = sub(tick.rows.positions[t], p.position);
        wish.goal = Some(Goal { at: tick.rows.positions[t], moves: tick.rows.velocities[t], speed: self.closure_mps });
        let v_des = add(
            tick.rows.velocities[t],
            scale(normalized(los), self.closure_mps as f32),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > Self::FACE_DV_MPS {
                dv
            } else {
                los
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        if self.to_id != 0 {
            d.names.push(("state", self.to_id));
        } else {
            d.state = "none".to_string();
        }
    }
}
