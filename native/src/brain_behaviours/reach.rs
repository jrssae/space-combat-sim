//! A carrier's fighter keeps within reach of its ship: past the limit it breaks off, and with nothing to attack inside it
//! the fighter waits in its place beside the hull.
use crate::rows::{FLAG_DISABLED, FLAG_HULK};

use super::Context;
use super::steer::has_attackable;
use super::tick::Tick;

// Works out this think's reach: the ship's row, whether the pilot is past the limit, and whether it flies home. A ship
// that is lost, a hulk or without power sets no limit.
pub(super) fn keep(tick: &mut Tick, ctx: &mut Context) {
    let reach = ctx.reach;
    let ship = if reach.out_m > 0.0 { tick.far_row(reach.ship_id) } else { -1 };
    if ship < 0 || tick.rows.flags[ship as usize] & (FLAG_HULK | FLAG_DISABLED) != 0 {
        ctx.out_of_reach = false;
        return;
    }
    let limit_m = if ctx.out_of_reach { reach.back_m } else { reach.out_m };
    ctx.out_of_reach = !tick.within_hull(ship as usize, tick.p.position, limit_m);
    tick.reach_row = ship;
    tick.out_of_reach = ctx.out_of_reach;
    if ctx.out_of_reach {
        tick.d.objective = -1;
    }
    tick.homing = ctx.out_of_reach || (tick.d.objective < 0 && !has_attackable(tick, ctx));
    if tick.homing {
        tick.d.leader = ship;
        tick.ctx_slot_offset = reach.place;
        ctx.attack_target_id = 0; // a new pick starts from the inner limit
    }
}

// Whether the hostile in `row` is near enough to the ship to go for: the target it was sent at always, the one it is
// fighting up to the limit, any other a margin inside it.
pub(super) fn reaches(tick: &Tick, ctx: &Context, row: usize) -> bool {
    let id = tick.rows.ids[row];
    if tick.reach_row < 0 || id == ctx.leader_target_id {
        return true;
    }
    let limit_m = if id == ctx.attack_target_id { ctx.reach.out_m } else { ctx.reach.back_m };
    tick.within_hull(tick.reach_row as usize, tick.rows.positions[row], limit_m)
}
