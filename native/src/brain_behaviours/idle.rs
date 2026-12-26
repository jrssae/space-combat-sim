//! The idle (`BehaviourIdle`): nothing to do, so the pilot holds with the brake or coasts. A flight's lead eases off
//! instead of braking at full while a wingman is still fighting or not yet back: a wingman on the same thrust could not
//! catch a lead that stops dead.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, HORIZON_S};
use crate::v3::{dist_sq, dot, length, scale, sub};

use super::steer::{Wish, seek_velocity};
use super::tick::{Percept, Tick};
use super::{Context, Ship};

// How hard a flight's lead slows while it waits for its wingmen, m/s^2: a third of a Starfury's retros.
pub(super) const EASE_MPS2: f64 = 10.0;

pub(super) fn think(tick: &Tick, ctx: &Context, ship: &Ship, hold: bool, cmd: &mut FlightCmd, wish: &mut Wish) {
    if !hold {
        return;
    }
    let p = &tick.p;
    let speed = f64::from(length(p.velocity));
    if !waits_for_its_wing(tick, ctx) || speed <= EASE_MPS2 * HORIZON_S {
        cmd.brake = true;
        return;
    }
    let v_des = scale(p.velocity, (1.0 - EASE_MPS2 * HORIZON_S / speed) as f32);
    seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
}

// Below this a ship on its thrusters is as good as stopped, m/s; and how near its way (cosine) its bow lies to brake as it is.
const STOPPED_MPS: f64 = 2.0;
const BOW_ON_COS: f64 = 0.85;

/// A ship with only its retros and side thrusters stops: its bow on its way, for the retros push hardest, and `aside` (m/s) the
/// speed sideways that takes it clear of what lies ahead.
pub(super) fn brake_on_thrusters(p: &Percept, ship: &Ship, aside: Vector3) -> FlightCmd {
    let mut cmd = FlightCmd::default();
    let speed = f64::from(length(p.velocity));
    let dodges = f64::from(length(aside)) > brain_maths::COAST_BELOW_MPS;
    if !dodges && (speed < STOPPED_MPS || f64::from(dot(p.forward, p.velocity)) > BOW_ON_COS * speed) {
        cmd.brake = true;
        return cmd;
    }
    let cap = &ship.capability;
    brain_maths::apply_seek(&mut cmd, &brain_maths::seek(p.velocity, aside, &p.basis, cap, HORIZON_S, true));
    cmd.rot = brain_maths::face(&p.basis, sub(p.velocity, aside), cap.rate_max, brain_maths::K_FACE);
    cmd
}

// Whether the pilot leads a flight (it has a rejoin distance and no leader) with a wingmate in sight or heard that has a
// target selected or is farther than the rejoin distance.
fn waits_for_its_wing(tick: &Tick, ctx: &Context) -> bool {
    if ctx.rejoined_m <= 0.0 || ctx.leader_id != 0 || ctx.wing_ids.is_empty() {
        return false;
    }
    let rejoined_sq = ctx.rejoined_m * ctx.rejoined_m;
    for list in [tick.contacts, tick.broadcasts] {
        for &r in list {
            let row = r as usize;
            if ctx.wing_ids.contains(&tick.rows.ids[row])
                && (tick.rows.target_ids[row] > 0
                    || f64::from(dist_sq(tick.rows.positions[row], tick.p.position)) > rejoined_sq)
            {
                return true;
            }
        }
    }
    false
}
