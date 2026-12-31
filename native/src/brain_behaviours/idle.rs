//! The idle (`BehaviourIdle`): nothing to do, so the pilot holds with the brake or coasts. A flight's lead eases off
//! instead of braking at full while a wingman is still fighting or not yet back: a wingman on the same thrust could not
//! catch a lead that stops dead. A raider keeps the ship it has stopped.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, HORIZON_S, Pcg, hash_seed};
use crate::v3::{add, clampf, cross, dist_sq, dot, length, normalized, scale, sub};

use super::steer::{Goal, Wish, seek_velocity};
use super::tick::{Percept, Tick};
use super::{Context, Ship};

// How hard a flight's lead slows while it waits for its wingmen, m/s^2: a third of a Starfury's retros.
pub(super) const EASE_MPS2: f64 = 10.0;

pub(super) fn think(tick: &Tick, ctx: &Context, ship: &Ship, hold: bool, cmd: &mut FlightCmd, wish: &mut Wish) {
    if let Some(j) = tick.prize() {
        circle(tick, ship, j, cmd, wish);
        return;
    }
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

// How fast a raider goes round its prize, how fast it comes back to it, m/s, and how far ahead on the ring it aims, rad.
const CIRCLE_MPS: f64 = 60.0;
const CLOSE_MPS: f64 = 150.0;
const CIRCLE_AHEAD: f64 = 0.35;
// Over how long it meets the distance to its ring, s.
const ARRIVE_S: f64 = 5.0;
// Above this change of velocity its nose goes on that and not on its way, m/s.
const FACE_DV_MPS: f64 = 20.0;

// A raider with nobody to shoot at keeps the ship it has stopped: it goes round it, each on a ring of its own tilt, so that the raid
// covers every side and meets whoever comes to the rescue.
fn circle(tick: &Tick, ship: &Ship, j: usize, cmd: &mut FlightCmd, wish: &mut Wish) {
    let (p, rows) = (&tick.p, tick.rows);
    let ring_m = rows.radii[j] + tick.raiders.open_m;
    let mut rng = Pcg::seeded(hash_seed(ship.tie_hash, "ring"));
    let mut part = || rng.randf() - 0.5;
    let axis = normalized(add(Vector3::new(part(), 0.0, part()), Vector3::new(0.0, 0.5, 0.0)));
    let off = sub(p.position, rows.positions[j]);
    let flat = sub(off, scale(axis, dot(off, axis)));
    let out = if length(flat) > 1.0 { normalized(flat) } else { normalized(cross(axis, Vector3::new(1.0, 0.0, 0.0))) };
    let on = add(scale(out, libm::cos(CIRCLE_AHEAD) as f32), scale(cross(axis, out), libm::sin(CIRCLE_AHEAD) as f32));
    let goal = add(rows.positions[j], scale(on, ring_m as f32));
    let to_ring = f64::from(length(sub(off, scale(out, ring_m as f32))));
    let speed = clampf(to_ring / ARRIVE_S, CIRCLE_MPS, CLOSE_MPS);
    let v_des = add(rows.velocities[j], scale(normalized(sub(goal, p.position)), speed as f32));
    wish.goal = Some(Goal { at: goal, moves: rows.velocities[j], speed });
    let dv = sub(v_des, p.velocity);
    let nose = if f64::from(length(dv)) > FACE_DV_MPS { dv } else { v_des };
    cmd.rot = brain_maths::face(&p.basis, nose, ship.capability.rate_max, brain_maths::K_FACE);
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
