//! The idle (`BehaviourIdle`): nothing to do, so the pilot holds with the brake or coasts. A flight's lead eases off
//! instead of braking at full while a wingman is still fighting or not yet back: a wingman on the same thrust could not
//! catch a lead that stops dead.
use crate::brain_maths::FlightCmd;
use crate::v3::{dist_sq, length, scale};

use super::steer::{Wish, seek_velocity};
use super::tick::Tick;
use super::{Context, Ship};

// How hard a flight's lead slows while it waits for its wingmen, m/s^2: a third of a Starfury's retros.
pub(super) const EASE_MPS2: f64 = 10.0;

pub(super) fn think(tick: &Tick, ctx: &Context, ship: &Ship, hold: bool, cmd: &mut FlightCmd, wish: &mut Wish) {
    if !hold {
        return;
    }
    let p = &tick.p;
    let speed = f64::from(length(p.velocity));
    if !waits_for_its_wing(tick, ctx) || speed <= EASE_MPS2 * crate::brain_maths::HORIZON_S {
        cmd.brake = true;
        return;
    }
    let v_des = scale(p.velocity, (1.0 - EASE_MPS2 * crate::brain_maths::HORIZON_S / speed) as f32);
    seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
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
