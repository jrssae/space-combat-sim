//! The steering helpers the behaviours share: a wish's seek, the detour round what is in the way, the picks that keep
//! or drop a target, and the attack's aim offset and fire lane.
use godot::builtin::Vector3;

use crate::brain_maths::{self, Capability, FlightCmd};
use crate::kernels::pilot;
use crate::rows::Rows;
use crate::surface;
use crate::v3::{RIGHT, UP, add, clampf, cross, dist_sq, distance, dot, length, normalized, scale, sub};

use super::tick::{Percept, Tick};
use super::{COVER_LEASH_M, Context, ORDER_ATTACK_MY_TARGET, ORDER_COVER_ME, ORDER_ENGAGE_AT_WILL, Ship, stands_down};

// A behaviour's wish this tick (`seek_velocity`).
#[derive(Clone, Copy, Default)]
pub(super) struct Wish {
    pub(super) velocity: Vector3,
    pub(super) has: bool,
    pub(super) all_axes: bool,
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


// The velocity that takes a ship round a big hull standing between it and `goal`, or none when the way is clear:
// out to beyond the girth of every hull in sight (so never into the slot between the spine and the drum), then round the
// hull's long axis the shorter way toward the goal's side, drifting along the axis to the goal's station. The straight way
// is tested to a keep-off distance short of the goal, so a goal on the hull itself (a mount) is reached from its own side.
pub(super) fn detour(tick: &Tick, ship: &Ship, goal: Vector3, speed: f64) -> Option<Vector3> {
    let from = tick.p.position;
    let to = sub(goal, from);
    let dist = f64::from(length(to));
    let keep = ship.radius + pilot::MARGIN_M;
    let short = keep + pilot::SLIDE_BAND_M;
    if dist <= short {
        return None;
    }
    let end = add(from, scale(to, (1.0 - short / dist) as f32));
    let (mut blocked, mut girth) = (None, 0.0_f64);
    for &r in tick.contacts {
        let j = r as usize;
        let Some(s) = tick.rows.surface(j) else {
            continue;
        };
        girth = girth.max(s.girth);
        if blocked.is_none() && surface::segment_enters(tick.rows, j, from, end, keep) {
            blocked = Some(j);
        }
    }
    let j = blocked?;
    let (basis, origin) = (&tick.rows.bases[j], tick.rows.positions[j]);
    let q = surface::into_body(basis, origin, from);
    let g = surface::into_body(basis, origin, goal);
    let r = libm::hypot(q[0], q[1]);
    let out = if r > 1e-3 { [q[0] / r, q[1] / r] } else { [1.0, 0.0] };
    let mut round = [-out[1], out[0]];
    let side = round[0] * g[0] + round[1] * g[1];
    if side < 0.0 || (side == 0.0 && ship.tie_hash & 1 == 1) {
        round = [-round[0], -round[1]];
    }
    let v = if r < girth + short {
        let k = std::f64::consts::FRAC_1_SQRT_2 * speed;
        [(out[0] + round[0]) * k, (out[1] + round[1]) * k, 0.0]
    } else {
        [round[0] * speed, round[1] * speed, clampf((g[2] - q[2]) * 0.2, -0.5 * speed, 0.5 * speed)]
    };
    Some(add(surface::from_body(basis, Vector3::ZERO, v), tick.rows.velocities[j]))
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
    if ctx.strayed {
        return false;
    }
    let row = tick.hostile_row(h);
    if tick.d.guarding && !tick.in_guard_zone(row) {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => false,
        ORDER_ATTACK_MY_TARGET => {
            ctx.leader_target_id != 0 && tick.rows.ids[row] == ctx.leader_target_id
        }
        ORDER_COVER_ME => {
            if tick.d.leader < 0 {
                return ctx.link.is_none();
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
    if ctx.strayed {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => return false,
        ORDER_ENGAGE_AT_WILL if !tick.d.guarding => return !tick.lists.hostiles.is_empty(),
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
