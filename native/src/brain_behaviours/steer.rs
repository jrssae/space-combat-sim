//! The steering helpers the behaviours share: a wish's seek, the detour round what is in the way, the picks that keep
//! or drop a target, and the attack's aim offset and fire lane.
use godot::builtin::Vector3;

use crate::brain_maths::{self, Capability, FlightCmd};
use crate::kernels::pilot;
use crate::kernels::round::{self, Seen, Side, Way};
use crate::rows::Rows;
use crate::stopping::turn_time;
use crate::surface;
use crate::v3::{RIGHT, UP, add, cross, dist_sq, distance, dot, length, normalized, scale, sub};

use super::reach::reaches;
use super::tick::{Percept, Tick};
use super::{COVER_LEASH_M, Context, ORDER_ATTACK_MY_TARGET, ORDER_COVER_ME, ORDER_ENGAGE_AT_WILL, Ship, stands_down};

// A behaviour's wish this tick (`seek_velocity`).
#[derive(Clone, Copy, Default)]
pub(super) struct Wish {
    pub(super) velocity: Vector3,
    pub(super) has: bool,
    pub(super) all_axes: bool,
    // Where it is bound, when it flies straight there: a big hull in between is gone round.
    pub(super) goal: Option<Goal>,
    // The side by which it goes round one, the brain's own.
    pub(super) side: Side,
}

// A place a pilot flies to, how fast that moves itself, and how fast the pilot comes on, m/s.
#[derive(Clone, Copy)]
pub(super) struct Goal {
    pub(super) at: Vector3,
    pub(super) moves: Vector3,
    pub(super) speed: f64,
}

// `AiBehaviour.seek_velocity`: the thrust toward `v_des` into `cmd` and the wish recorded.
pub(super) fn seek_velocity(
    cmd: &mut FlightCmd,
    p: &Percept,
    cap: &Capability,
    v_des: Vector3,
    all_axes: bool,
    wish: &mut Wish,
) {
    wish.velocity = v_des;
    wish.has = true;
    wish.all_axes = all_axes;
    brain_maths::apply_seek(
        cmd,
        &brain_maths::seek(
            p.velocity,
            v_des,
            &p.basis,
            cap,
            brain_maths::HORIZON_S,
            all_axes,
        ),
    );
}


// The velocity that takes a ship round the big hulls standing between it and `goal`, which moves at `moves`, or none when the way is
// clear (`kernels::round`, the one rule for it). The straight way is tested to a keep-off distance short of the goal, so a goal on the
// hull itself (a mount) is reached from its own side.
pub(super) fn detour(tick: &Tick, ship: &Ship, goal: Goal, side: &mut Side) -> Option<Vector3> {
    detour_round(tick, ship, goal, 0.0, 0.0, side)
}

// `detour` of a run on `goal` that breaks off `break_m` before it: a part of the hull nearer the goal than that is never reached,
// so it does not send the run round.
pub(super) fn detour_run(tick: &Tick, ship: &Ship, goal: Goal, break_m: f64, side: &mut Side) -> Option<Vector3> {
    go_round(tick, ship, goal, break_m.max(ship.radius + pilot::MARGIN_M + pilot::SLIDE_BAND_M), 0.0, 0.0, side)
}

// `detour`, round only the hulls larger than `wider_than` m (a civilian goes round what is bigger than itself). With a `berth`, m,
// it keeps that much farther off, and everybody bound for the far side goes round the same way, so that two wings changing sides
// pass one over the hull and one under it.
pub(super) fn detour_round(tick: &Tick, ship: &Ship, goal: Goal, wider_than: f64, berth: f64, side: &mut Side) -> Option<Vector3> {
    go_round(tick, ship, goal, ship.radius + pilot::MARGIN_M + pilot::SLIDE_BAND_M + berth, wider_than, berth, side)
}

// The way round what stands in the way to `short` m before the goal.
fn go_round(tick: &Tick, ship: &Ship, goal: Goal, short: f64, wider_than: f64, berth: f64, side: &mut Side) -> Option<Vector3> {
    let from = tick.p.position;
    let to = sub(goal.at, from);
    let dist = f64::from(length(to));
    if dist <= short {
        return None;
    }
    let cap = &ship.capability;
    let way = Way {
        from,
        end: add(from, scale(to, (1.0 - short / dist) as f32)),
        end_moves: goal.moves,
        speed: goal.speed,
        radius: ship.radius,
        wider_than,
        berth,
        tie_hash: ship.tie_hash,
        velocity: tick.p.velocity,
        a_side: cap.a_rcs_x.min(cap.a_rcs_y),
        a_main: cap.a_main,
        turn_s: turn_time(cap, 0.75 * std::f64::consts::PI), // it brakes as well, so the nose comes round farther than square
    };
    let seen = [Seen { rows: tick.rows, list: tick.contacts }, Seen { rows: tick.wrecks, list: tick.wreck_pieces }];
    round::steer(&seen, &way, tick.p.now_s, side)
}

/// The share of its strongest engine a civilian counts on to stop short of a big hull.
pub(super) const STOP_SHARE: f64 = 0.7;
/// How long its nose takes to settle after the half turn before that stop, s.
const STOP_SETTLE_S: f64 = 1.0;
/// The room a civilian's stop leaves between its keep-off distance and a big hull's skin, m.
const STOP_GAP_M: f64 = 50.0;

// The fastest a ship may close on a wall `room` m off and still stop short of it, the better of two stops at
// `STOP_SHARE` of the engine: its retro straight away (it runs nose first), or its nose turned half round and then its
// main engine. A slow-turning hull brakes on its retro; a nimble one with a weak retro flips.
pub(super) fn stop_speed(cap: &Capability, room: f64) -> f64 {
    if room <= 0.0 {
        return 0.0;
    }
    let (a, turn_s) = stop_terms(cap);
    let at = a * turn_s;
    let flipped = (at * at + 2.0 * a * room).sqrt() - at;
    let retro = (2.0 * STOP_SHARE * cap.a_retro.max(0.0) * room).sqrt();
    flipped.max(retro)
}

// The deceleration a flipped stop counts on and the time its half turn takes first: up to its turn rate and down again
// at its angular acceleration (a freighter takes seconds to start a turn), then the settle.
pub(super) fn stop_terms(cap: &Capability) -> (f64, f64) {
    let a = STOP_SHARE * cap.a_main.max(cap.a_retro).max(0.01);
    (a, turn_time(cap, std::f64::consts::PI) + STOP_SETTLE_S)
}

// `v` with its closing speed on every big hull larger than the ship (a station, a capital) cut to what the ship's own
// brakes can stop from before the skin (`stop_speed`), part by part, and on the face its way meets; the way along the
// skin is kept. A civilian runs to a shelter and back to its route with this, so it never arrives faster than it can stop.
pub(super) fn stop_short(tick: &Tick, ship: &Ship, v: Vector3) -> Vector3 {
    let cap = &ship.capability;
    let (a, turn_s) = stop_terms(cap);
    let at = tick.p.position;
    let keep = ship.radius + pilot::MARGIN_M + STOP_GAP_M;
    let mut out = v;
    for &r in tick.hulls {
        let j = r as usize;
        if j >= tick.rows.ids.len() || j == tick.own_row || tick.rows.body_ids[j] == ship.own_body_id {
            continue;
        }
        let Some(s) = tick.rows.surface(j) else {
            continue;
        };
        if tick.rows.radii[j] <= ship.radius {
            continue;
        }
        let hull_v = tick.rows.moves_at(j);
        let speed = f64::from(length(sub(out, hull_v))).max(f64::from(length(sub(tick.p.velocity, hull_v))));
        let look = keep + speed * turn_s + speed * speed / (2.0 * a);
        // A bound first: the skin is never nearer than the centre less the hull's radius.
        if f64::from(length(sub(tick.rows.positions[j], at))) - tick.rows.radii[j] > look {
            continue;
        }
        let mut cut = |near: Vector3, d: f64| {
            let off = sub(at, near);
            let len = f64::from(length(off));
            if len < 1e-3 {
                return;
            }
            let n = scale(off, (1.0 / len) as f32);
            let closing = -f64::from(dot(sub(out, hull_v), n));
            let most = stop_speed(cap, d - keep);
            if closing > most {
                out = add(out, scale(n, (closing - most) as f32));
            }
        };
        if s.sweeps() {
            surface::near_swept(tick.rows, j, at, look, 2.0 * keep, &mut cut);
        } else {
            surface::near_volumes(tick.rows, j, at, look, &mut cut);
        }
        // The face the way meets: a plate met face on whose nearest point is an edge the way passes wide of.
        let w = sub(out, hull_v);
        let w_len = f64::from(length(w));
        if w_len > 1.0
            && let Some((t, n)) = surface::path_entry(tick.rows, j, at, w, look / w_len, keep)
        {
            let falling = -f64::from(dot(w, n));
            let most = stop_speed(cap, falling * t);
            if falling > most {
                out = add(out, scale(n, (falling - most) as f32));
            }
        }
    }
    out
}

// The first row of `list` named `wanted`, as `AiContext._named` finds it among the contacts every tick (a parked
// or far row with the same name earlier in the rows never hides the listed one); -1 for none.
pub(super) fn first_named(rows: &Rows, list: &[i32], wanted: &str) -> i32 {
    // An empty wanted name, or one no row was ever given, matches nothing.
    let wanted = rows.name_id(wanted);
    if wanted == 0 {
        return -1;
    }
    list.iter()
        .copied()
        .find(|&r| r >= 0 && rows.name_ids[r as usize] == wanted)
        .unwrap_or(-1)
}

// `ContactScan._keep`: adds row `i` to a nearest-k selection when it is in range, not the ship's own and not in it yet.
pub(super) fn keep(rows: &Rows, chosen: &mut Vec<i32>, i: i32, own_body_id: i64, at: Vector3, range_sq: f64) {
    if i < 0 {
        return;
    }
    let j = i as usize;
    if rows.body_ids[j] != own_body_id
        && !chosen.contains(&i)
        && f64::from(dist_sq(rows.positions[j], at)) <= range_sq
        && !rows.is_static[j]
        && !rows.is_sheltered(j)
    {
        chosen.push(i);
    }
}

// `AiContext.may_attack` for hostile `h` (a place in the hostile list).
pub(super) fn may_attack(tick: &Tick, ctx: &Context, h: usize) -> bool {
    if ctx.strayed || ctx.out_of_reach {
        return false;
    }
    let row = tick.hostile_row(h);
    if !reaches(tick, ctx, row) {
        return false;
    }
    if tick.d.guarding && !tick.in_guard_zone(row) {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => false,
        ORDER_ATTACK_MY_TARGET => {
            let id = tick.rows.ids[row];
            (ctx.leader_target_id != 0 && id == ctx.leader_target_id)
                || (tick.shot_at_by != 0 && id == tick.shot_at_by && ctx.is_on_its_own_errand())
        }
        ORDER_COVER_ME => {
            if tick.d.leader < 0 {
                return ctx.link.is_none();
            }
            // A carrier is covered from its hull, not from a center far inside it.
            if ctx.carrier_wing {
                let lead = tick.d.leader as usize;
                return tick.within_hull(lead, tick.p.position, COVER_LEASH_M)
                    && tick.within_hull(lead, tick.rows.positions[row], ctx.engage_radius_m);
            }
            let leader_at = tick.rows.positions[tick.d.leader as usize];
            if f64::from(dist_sq(tick.p.position, leader_at)) > COVER_LEASH_M * COVER_LEASH_M {
                return false;
            }
            f64::from(dist_sq(tick.rows.positions[row], leader_at))
                <= ctx.engage_radius_m * ctx.engage_radius_m
        }
        _ => true,
    }
}

// `AiContext.has_attackable`.
pub(super) fn has_attackable(tick: &Tick, ctx: &Context) -> bool {
    if ctx.strayed || ctx.out_of_reach {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => return false,
        ORDER_ENGAGE_AT_WILL if !tick.d.guarding && tick.reach_row < 0 => return !tick.lists.hostiles.is_empty(),
        _ => {}
    }
    (0..tick.lists.hostiles.len()).any(|h| may_attack(tick, ctx, h))
}

pub(super) fn may_retreat(ctx: &Context) -> bool {
    !stands_down(ctx.order)
}

// Whether a flight's wingman is too far from its lead to fight (`Context.strayed`): past `cohesion_m` it has
// strayed, and stays so until it is back within `rejoined_m`, so the flight fights as a group. The lead is where its row
// is, or where the wing's link puts it while it is out of sight.
pub(super) fn strayed(tick: &Tick, ctx: &Context) -> bool {
    if ctx.cohesion_m <= 0.0 {
        return false;
    }
    let lead_at = if tick.d.leader >= 0 {
        tick.rows.positions[tick.d.leader as usize]
    } else if let Some(link) = ctx.link {
        tick.p.local_of(link)
    } else {
        return false;
    };
    let away_m = f64::from(distance(tick.p.position, lead_at));
    away_m > if ctx.strayed { ctx.rejoined_m } else { ctx.cohesion_m }
}

// The lead turned by the aim error (`AttackBrain._offset`, `AttackSlash._offset`).
pub(super) fn aim_offset(lead_dir: Vector3, aim: (f32, f32)) -> Vector3 {
    let helper = if f64::from(dot(lead_dir, UP)).abs() < 0.95 {
        UP
    } else {
        RIGHT
    };
    let right = normalized(cross(lead_dir, helper));
    let up = cross(right, lead_dir);
    normalized(add(
        add(lead_dir, scale(right, libm::tan(f64::from(aim.0)) as f32)),
        scale(up, libm::tan(f64::from(aim.1)) as f32),
    ))
}

// `FireLane.clear_seen` along the nose.
pub(super) fn lane_clear(tick: &Tick, range_m: f64, target_id: i64) -> bool {
    pilot::fire_lane(
        tick.rows,
        tick.relations,
        tick.rows.faction_ix[tick.own_row],
        tick.contacts,
        tick.p.position,
        tick.p.forward,
        range_m,
        target_id,
        tick.p.friendly_fire,
    )
}
