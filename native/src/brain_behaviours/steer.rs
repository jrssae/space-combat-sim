//! The steering helpers the behaviours share: a wish's seek, the detour round what is in the way, the picks that keep
//! or drop a target, and the attack's aim offset and fire lane.
use godot::builtin::Vector3;

use crate::brain_maths::{self, Capability, FlightCmd};
use crate::kernels::pilot;
use crate::rows::Rows;
use crate::surface;
use crate::v3::{RIGHT, UP, add, clampf, cross, dist_sq, distance, dot, length, normalized, scale, sub};

use super::reach::reaches;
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
    detour_round(tick, ship, goal, speed, 0.0, 0.0)
}

// `detour` of a run on `goal` that breaks off `break_m` before it: a part of the hull nearer the goal than that is never reached,
// so it does not send the run round.
pub(super) fn detour_run(tick: &Tick, ship: &Ship, goal: Vector3, speed: f64, break_m: f64) -> Option<Vector3> {
    let way = sub(goal, tick.p.position);
    let dist = f64::from(length(way));
    let break_m = break_m.max(ship.radius + pilot::MARGIN_M + pilot::SLIDE_BAND_M);
    if dist <= break_m {
        return None;
    }
    let end = add(tick.p.position, scale(way, (1.0 - break_m / dist) as f32));
    round_hull(tick, ship, goal, end, speed, 0.0, 0.0, true)
}

// `detour`, round only the hulls larger than `wider_than` m (a civilian goes round what is bigger than itself). With a `berth`, m,
// it keeps that much farther off, and everybody bound for the far side goes round the same way, so that two wings changing sides
// pass one over the hull and one under it.
pub(super) fn detour_round(
    tick: &Tick,
    ship: &Ship,
    goal: Vector3,
    speed: f64,
    wider_than: f64,
    berth: f64,
) -> Option<Vector3> {
    let from = tick.p.position;
    let to = sub(goal, from);
    let dist = f64::from(length(to));
    let short = ship.radius + pilot::MARGIN_M + pilot::SLIDE_BAND_M;
    if dist <= short + berth {
        return None;
    }
    let end = add(from, scale(to, (1.0 - (short + berth) / dist) as f32));
    round_hull(tick, ship, goal, end, speed, wider_than, berth, false)
}

// The way round the first hull that stands between the ship and `end` (the straight way to `goal`, as far as it is flown). A run
// (`closes`) comes in on the hull from afar while it goes round; anybody else keeps the distance it has.
#[allow(clippy::too_many_arguments)]
fn round_hull(
    tick: &Tick,
    ship: &Ship,
    goal: Vector3,
    end: Vector3,
    speed: f64,
    wider_than: f64,
    berth: f64,
    closes: bool,
) -> Option<Vector3> {
    let from = tick.p.position;
    let keep = ship.radius + pilot::MARGIN_M;
    let short = keep + pilot::SLIDE_BAND_M;
    let (mut blocked, mut girth) = (None, 0.0_f64);
    for &r in tick.contacts {
        let j = r as usize;
        let Some(s) = tick.rows.surface(j) else {
            continue;
        };
        if tick.rows.radii[j] <= wider_than {
            continue;
        }
        girth = girth.max(s.girth);
        if blocked.is_none() && surface::segment_enters(tick.rows, j, from, end, keep + berth) {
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
    let across = -(out[0] * g[0] + out[1] * g[1]) > FAR_SIDE_COS * libm::hypot(g[0], g[1]);
    if berth > 0.0 && across {
        // The one way round.
    } else if side < 0.0 || (side == 0.0 && ship.tie_hash & 1 == 1) {
        round = [-round[0], -round[1]];
    }
    let edge = girth + short + berth;
    let speed = if berth > 0.0 { speed.min(ROUND_MPS + ROUND_GAIN_PER_S * (r - edge).max(0.0)) } else { speed };
    let along = clampf((g[2] - q[2]) * 0.2, -0.5 * speed, 0.5 * speed);
    let v = if berth > 0.0 {
        // Out by degrees, the less the farther out it is: a wing peels off side by side. From beyond, straight at the edge of the way
        // round.
        let k = if r < edge {
            clampf((edge - r) / berth, 0.0, 1.0) * std::f64::consts::FRAC_1_SQRT_2
        } else {
            -(1.0 - (edge / r) * (edge / r)).sqrt()
        };
        let (o, a) = (k * speed, (1.0 - k * k).sqrt() * speed);
        [out[0] * o + round[0] * a, out[1] * o + round[1] * a, along * (1.0 - k.max(0.0))]
    } else if r < girth + short {
        let k = std::f64::consts::FRAC_1_SQRT_2 * speed;
        [(out[0] + round[0]) * k, (out[1] + round[1]) * k, 0.0]
    } else if closes {
        // Straight at the edge of the way round.
        let a = (girth + short) / r;
        let k = (1.0 - a * a).sqrt();
        [(round[0] * a - out[0] * k) * speed, (round[1] * a - out[1] * k) * speed, along]
    } else {
        [round[0] * speed, round[1] * speed, along]
    };
    Some(add(surface::from_body(basis, Vector3::ZERO, v), tick.rows.moves_at(j)))
}

/// A goal more than 135 degrees round a hull from the ship is on its far side (the cosine short of the opposite point).
const FAR_SIDE_COS: f64 = std::f64::consts::FRAC_1_SQRT_2;
/// How fast a ship that keeps a berth goes round a hull at most, m/s, and how much faster for each meter still to go to the way round.
const ROUND_MPS: f64 = 130.0;
const ROUND_GAIN_PER_S: f64 = 0.1;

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

/// How long the nose takes to come round by `angle` rad from rest to rest: up to its turn rate and down again, s.
pub(super) fn turn_time(cap: &Capability, angle: f64) -> f64 {
    let rate = f64::from(cap.rate_max.x.min(cap.rate_max.y)).max(0.01);
    let alpha = f64::from(cap.alpha_max.x.min(cap.alpha_max.y));
    if alpha <= 0.0 {
        angle / rate
    } else if rate * rate / alpha <= angle {
        angle / rate + rate / alpha
    } else {
        2.0 * (angle / alpha).sqrt()
    }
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
            ctx.leader_target_id != 0 && tick.rows.ids[row] == ctx.leader_target_id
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
