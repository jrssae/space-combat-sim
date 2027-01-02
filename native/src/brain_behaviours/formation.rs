//! The formation: hold a slot on the leader, rejoin from afar, keep off friends and hulls, and fire from the slot.
use std::f64::consts::TAU;

use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd};
use crate::hull_ahead::turns_about;
use crate::kernels::pilot;
use crate::kernels::round::Side;
use crate::relations;
use crate::surface;
use crate::v3::{
    add, cross, deg_to_rad, dist_sq, div_s, dot, length, length_squared, limit_length, maxf, minf, neg, normalized,
    rad_to_deg, rotated, scale, snappedf, sub,
};

use super::steer::{Goal, Wish, aim_offset, detour_round, has_attackable, lane_clear, seek_velocity};
use super::sweep::Sweep;
use super::tick::Tick;
use super::{Context, Describe, ORDER_HOLD_POSITION, Profile, Ship, TARGET_NONE, Tactics};

pub(super) struct FormationState {
    far_closure_mps: f64,
    pub(super) slot_error_m: f64,
    pub(super) on_link: bool,
    // The leader's way near a big hull, newest last: points relative to that hull's place, so a rebase leaves them.
    crumbs: [Vector3; FormationState::CRUMBS],
    crumb_count: usize,
    crumb_head: usize,
    crumb_hull: i64,
    last_crumb_s: f64,
    pub(super) trailing: bool,
    // The axis a wingman comes round its leader about while its slot lies across the leader, kept until it is
    // round, so every wingman goes the way the slots went.
    pub(super) swing_axis: Option<Vector3>,
    last_leader_id: i64,
    last_leader_velocity: Vector3,
    last_s: f64,
    cos_slow_down: f64,
    max_lean_rad: f64,
    // Shooting from the slot: the hostile the nose follows (0 none) and whether the trigger is held.
    fire_target_id: i64,
    pub(super) firing: bool,
    // The hostile led at the last think and where: how fast the lead turns, which the nose is fed forward.
    last_lead: (i64, Vector3),
    // Stopped where it was under the order to hold position.
    pub(super) holding: bool,
    // On a long rejoin: closing faster than formation's own until it has braked back to it.
    catching_up: bool,
    // Weapons free in formation: since when the slot has slipped while shooting, and whether it flies back first.
    off_since_s: f64,
    returning: bool,
    // Its carrier swings round: it keeps clear of the hull until the turn slows.
    pub(super) sweep: Sweep,
}

/// A long rejoin's closing cap: a ship in formation `distance_m` from its slot, closing at `towards_mps`, on the rejoin
/// already (`on`) or not, with the band's `beyond_m` and `fast_mps`, formation's own far closure `base_mps` from `settle_m` in,
/// and the braking it plans with, m/s^2. The cap follows the braking curve down to `base_mps` at `settle_m`, at most
/// `fast_mps`; the rejoin starts beyond `beyond_m` and ends once the ship is back to formation's own closing or inside
/// `settle_m`. Returns the cap (0 when it is off) and whether the rejoin goes on.
#[allow(clippy::too_many_arguments)]
pub fn catch_up_cap(
    distance_m: f64,
    towards_mps: f64,
    on: bool,
    beyond_m: f64,
    fast_mps: f64,
    base_mps: f64,
    settle_m: f64,
    brake_mps2: f64,
) -> (f64, bool) {
    let on = if distance_m > beyond_m && beyond_m > 0.0 {
        true
    } else {
        on && distance_m > settle_m && towards_mps > base_mps
    };
    if !on {
        return (0.0, false);
    }
    let curve = (base_mps * base_mps + 2.0 * brake_mps2.max(0.1) * (distance_m - settle_m).max(0.0)).sqrt();
    (curve.min(fast_mps).max(base_mps), true)
}

// What a ship in formation shoots with: its attack's fire gate and this tick's aim error.
#[derive(Clone, Copy)]
pub(super) struct Gunner {
    pub(super) tactics: Tactics,
    pub(super) aim: (f32, f32),
}

impl FormationState {
    const SCORE: f64 = 0.25;
    const STAND_BY_SCORE: f64 = 0.1;
    const K_PER_S: f32 = 0.4;
    const LEAD_S: f32 = 0.5;
    const NEAR_CLOSURE_MPS: f64 = 60.0;
    const FAR_RANGE_M: f64 = 1500.0;
    const FAR_EXTRA_MPS: f64 = 100.0;
    const ALIGN_RANGE_M: f64 = 150.0;
    const IN_SLOT_M: f64 = 25.0;
    const FACE_DV_MPS: f64 = 30.0;
    // A ship shooting on its way to its slot turns to a burn once it wants more than this, m/s.
    const BURN_FIRST_MPS: f64 = 45.0;
    const MAX_LEAN_DEG: f64 = 40.0;
    const MAX_PATH_RATE_RAD_S: f32 = 0.35;
    const FEED_FORWARD_FULL_MPS: f64 = 30.0;
    // The trail: how many of the leader's points are kept, how often one is laid, the least a wingman trails it by,
    // and how many points are tried for a clear way.
    const CRUMBS: usize = 64;
    const CRUMB_S: f64 = 0.25;
    const TRAIL_S: f64 = 0.5;
    const TRAIL_TRIES: usize = 16;
    // A friendly ship nearer than this is pushed off, m, at up to this speed, m/s (twice a Starfury's keep-off: slots 56 m
    // apart are left alone).
    const SEPARATION_M: f64 = pilot::KEEP_OFF_FRIEND_M;
    // The most friends `kept_apart` keeps off at once, the nearest.
    const WALLS: usize = 8;
    const SEPARATION_MPS: f64 = 40.0;
    // The moment a wingman takes to start a stop short of a friend, s.
    const SETTLE_S: f64 = 1.0;
    // Coming round the leader: how far round the aim leads the ship, and where it is round, rad; how far out,
    // against its slot's distance, a ship still comes round rather than flying in; how far off the leader's way a wingman
    // aims while the leader burns toward it harder than `SWING_BURN_MPS2`, m.
    const SWING_STEP_RAD: f64 = 0.785;
    const SWING_DONE_RAD: f64 = 0.35;
    const SWING_REACH: f64 = 3.0;
    const SWING_CLEAR_M: f64 = 50.0;
    const SWING_BURN_MPS2: f64 = 8.0;
    // A wish closing on a big hull slower than this is no fall, m/s.
    const HOLD_MATCHED_MPS: f64 = 3.0;
    // A ship in its slot turns its guns on a hostile this far off its leader's nose at most, deg.
    const FIRE_ARC_DEG: f64 = 40.0;
    // How much farther out than round another hull a fighter goes round the carrier it flies with, m.
    const CARRIER_BERTH_M: f64 = 200.0;
    // The same beside the hull on its way to a place astern of a carrier that leaves, m.
    const LEAVING_BERTH_M: f64 = 60.0;
    // A long rejoin brakes on this share of the ship's stronger of its mains and retros, so it never overshoots.
    const CATCH_UP_BRAKE_SHARE: f64 = 0.75;

    pub(super) fn new(profile: &Profile) -> Self {
        FormationState {
            far_closure_mps: profile.cruise_mps + Self::FAR_EXTRA_MPS,
            slot_error_m: -1.0,
            on_link: false,
            crumbs: [Vector3::ZERO; Self::CRUMBS],
            crumb_count: 0,
            crumb_head: 0,
            crumb_hull: 0,
            last_crumb_s: f64::NEG_INFINITY,
            trailing: false,
            swing_axis: None,
            last_leader_id: 0,
            last_leader_velocity: Vector3::ZERO,
            last_s: f64::NEG_INFINITY,
            cos_slow_down: libm::cos(deg_to_rad(180.0 - brain_maths::RETRO_CONE_DEG)),
            max_lean_rad: deg_to_rad(Self::MAX_LEAN_DEG),
            fire_target_id: 0,
            firing: false,
            last_lead: (0, Vector3::ZERO),
            holding: false,
            catching_up: false,
            off_since_s: f64::NEG_INFINITY,
            returning: false,
            sweep: Sweep::default(),
        }
    }

    pub(super) fn reset(&mut self) {
        self.slot_error_m = -1.0;
        self.on_link = false;
        self.last_leader_id = 0;
        self.last_s = f64::NEG_INFINITY;
        self.crumb_count = 0;
        self.crumb_hull = 0;
        self.last_crumb_s = f64::NEG_INFINITY;
        self.trailing = false;
        self.swing_axis = None;
        self.fire_target_id = 0;
        self.firing = false;
        self.last_lead = (0, Vector3::ZERO);
        self.holding = false;
        self.catching_up = false;
        self.off_since_s = f64::NEG_INFINITY;
        self.returning = false;
        self.sweep.reset();
    }

    pub(super) fn enter(&mut self) {
        self.last_s = f64::NEG_INFINITY;
        self.sweep.reset();
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        // Holding position needs no leader: the ship stops where it is.
        if ctx.order == ORDER_HOLD_POSITION {
            return Self::SCORE;
        }
        if !(ctx.has_slot || tick.homing) || (tick.d.leader < 0 && ctx.link.is_none()) {
            return 0.0;
        }
        if has_attackable(tick, ctx) {
            Self::STAND_BY_SCORE
        } else {
            Self::SCORE
        }
    }

    // Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        dt: f64,
        hold: bool,
        gunner: Option<Gunner>,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        self.fire_target_id = 0;
        self.firing = false;
        let last_lead = std::mem::replace(&mut self.last_lead, (0, Vector3::ZERO));
        self.holding = hold;
        // Hold position: the brake stops the ship against the reference and keeps it there.
        if hold {
            self.on_link = false;
            self.trailing = false;
            cmd.brake = true;
            return false;
        }
        let leader = tick.d.leader;
        let slot;
        let mut slot_velocity;
        let mut slot_accel = Vector3::ZERO;
        let mut leader_accel = Vector3::ZERO;
        self.on_link = false;
        if leader >= 0 {
            let l = leader as usize;
            let leader_position = tick.rows.positions[l];
            let leader_velocity = tick.rows.velocities[l];
            let leader_id = tick.rows.ids[l];
            let forward = tick.forward_of(l);
            let up = tick.up_of(l);
            slot = slot_point(leader_position, forward, up, tick.ctx_slot_offset);
            slot_velocity = leader_velocity;
            let on_hull = tick.rows.surface(l).is_some();
            let since = p.now_s - self.last_s;
            let speed_sq = f64::from(length_squared(leader_velocity));
            let followed = leader_id == self.last_leader_id
                && dt > 0.0
                && (since - dt).abs() < 0.5 * dt
                && speed_sq > 1.0;
            if followed {
                leader_accel = div_s(
                    sub(leader_velocity, self.last_leader_velocity),
                    since as f32,
                );
            }
            let arm = sub(slot, leader_position);
            if on_hull {
                // A place beside a carrier turns with its hull, however little of its way it is under.
                let spin = limit_length(tick.rows.angular[l], Self::MAX_PATH_RATE_RAD_S);
                let arm = sub(slot, turns_about(tick.rows, l));
                slot_velocity = add(slot_velocity, cross(spin, arm));
                slot_accel = add(leader_accel, cross(spin, cross(spin, arm)));
            } else if followed {
                let mut path_rate = limit_length(
                    div_s(cross(leader_velocity, leader_accel), speed_sq as f32),
                    Self::MAX_PATH_RATE_RAD_S,
                );
                path_rate = scale(
                    path_rate,
                    minf(1.0, speed_sq.sqrt() / Self::FEED_FORWARD_FULL_MPS) as f32,
                );
                slot_velocity = add(slot_velocity, cross(path_rate, arm));
                slot_accel = add(leader_accel, cross(path_rate, cross(path_rate, arm)));
            }
            self.last_leader_id = leader_id;
            self.last_leader_velocity = leader_velocity;
            self.last_s = p.now_s;
        } else if let Some(link) = tick.ctx_link {
            self.on_link = true;
            slot = p.local_of(link);
            slot_velocity = tick.ctx_link_velocity;
        } else {
            return false;
        }
        let to_slot = sub(slot, p.position);
        self.slot_error_m = f64::from(length(to_slot));
        // Near a big hull a slot inside or beside the skin, or across the hull, is left for the leader's own way.
        self.trailing = false;
        if leader >= 0
            && tick.rows.surface(leader as usize).is_some()
            && let Some(v_des) = self.sweep.keep_clear(tick, ship, leader as usize, slot)
        {
            // Its nose stays where it is, so every thruster pushes at once.
            self.catching_up = false;
            cmd.rot = Vector3::ZERO;
            seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
            return false;
        }
        if leader >= 0 {
            let l = leader as usize;
            if tick.rows.surface(l).is_none() {
                self.lay_crumb(tick, tick.rows.positions[l], p.now_s);
            } else {
                self.crumb_count = 0; // a hull's own way leads through its hull: its wing goes round it
            }
            if let Some(v_des) = self.trail(tick, ship, (slot, slot_velocity), l, &mut wish.side) {
                let v_des = Self::held_off(tick, ship, v_des);
                self.trailing = true;
                cmd.rot = brain_maths::face(
                    &p.basis,
                    self.heading(p.velocity, v_des, None),
                    ship.capability.rate_max,
                    brain_maths::K_FACE,
                );
                seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
                return false;
            }
        }
        // Round a carrier `trail` has already taken the ship; only a leader its own size is swung round.
        let aim = if leader >= 0 && tick.rows.surface(leader as usize).is_none() {
            let l = leader as usize;
            let (forward, up) = (tick.forward_of(l), tick.up_of(l));
            let leader_at = tick.rows.positions[l];
            let aim = self.swing(leader_at, forward, up, p.position, slot).unwrap_or(slot);
            Self::clear_of_burn(leader_at, leader_accel, up, aim)
        } else {
            slot
        };
        let error = add(sub(aim, p.position), scale(sub(slot_velocity, p.velocity), Self::LEAD_S));
        let mut cap = if self.slot_error_m <= Self::FAR_RANGE_M {
            Self::NEAR_CLOSURE_MPS
        } else {
            self.far_closure_mps
        };
        // A long rejoin: far off the ship closes fast, and brakes back to formation's own closing in time.
        let (catch_up_m, catch_up_mps) = tick.ctx_catch_up;
        if catch_up_mps > self.far_closure_mps {
            let towards = if self.slot_error_m > 1e-3 {
                f64::from(dot(sub(p.velocity, slot_velocity), to_slot)) / self.slot_error_m
            } else {
                0.0
            };
            let brake = Self::CATCH_UP_BRAKE_SHARE * ship.capability.a_retro.max(ship.capability.a_main);
            let (fast_cap, on) = catch_up_cap(
                self.slot_error_m,
                towards,
                self.catching_up,
                catch_up_m,
                catch_up_mps,
                self.far_closure_mps,
                Self::FAR_RANGE_M,
                brake,
            );
            self.catching_up = on;
            cap = cap.max(fast_cap);
        } else {
            self.catching_up = false;
        }
        let mut v_des = add(
            add(
                slot_velocity,
                limit_length(scale(error, Self::K_PER_S), cap as f32),
            ),
            scale(slot_accel, brain_maths::HORIZON_S as f32),
        );
        // Every friendly ship is kept off, not only near a big hull: a wing re-forming after its leader turns
        // about must not come back through itself.
        let walled;
        (v_des, walled) = Self::kept_apart_burning(tick, ship, v_des, leader, leader_accel);
        v_des = Self::held_off(tick, ship, v_des);
        let rate = ship.capability.rate_max;
        let to_burn_mps = f64::from(length(sub(v_des, p.velocity)));
        let free = self.weapons_free(tick, gunner.is_some(), leader, to_burn_mps);
        // In or near its slot the ship turns its guns on a hostile in reach, and the thrusters keep the slot; farther out,
        // while weapons are free, only for a shot: its nose is wanted for the way back otherwise.
        let near = self.slot_error_m <= Self::ALIGN_RANGE_M || free.is_some() && self.slot_error_m <= tick.ctx_form_fire.1;
        let shot = match gunner {
            Some(g) if leader >= 0 && (near || free.is_some()) => {
                self.shot(tick, ship, &g, tick.forward_of(leader as usize), free)
            }
            _ => None,
        };
        if leader >= 0 && (near || shot.is_some()) {
            let l = leader as usize;
            let a_need = div_s(sub(v_des, p.velocity), brain_maths::HORIZON_S as f32);
            let nose = brain_maths::lean_toward(
                tick.forward_of(l),
                a_need,
                minf(ship.capability.a_rcs_x, ship.capability.a_rcs_y),
                self.max_lean_rad,
            );
            let mut rot = match shot {
                Some((lead_dir, _)) if free.is_some() => {
                    let mut lead_omega = Vector3::ZERO;
                    if last_lead.0 == self.fire_target_id && dt > 0.0 {
                        lead_omega = div_s(cross(last_lead.1, lead_dir), dt as f32);
                    }
                    self.last_lead = (self.fire_target_id, lead_dir);
                    brain_maths::face_tracking(&p.basis, lead_dir, lead_omega, rate, brain_maths::K_FACE)
                }
                _ => brain_maths::face(&p.basis, shot.map_or(nose, |s| s.0), rate, brain_maths::K_FACE),
            };
            rot.z =
                brain_maths::align_roll(&p.basis, tick.up_of(l), rate, brain_maths::K_FACE) as f32;
            cmd.rot = rot;
            seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
            self.firing = shot.is_some_and(|s| s.1);
        } else {
            let leader_forward = if leader >= 0 {
                Some(tick.forward_of(leader as usize))
            } else {
                None
            };
            // Kept off a wingmate and slowing, the ship keeps its nose and brakes on the retros: a turn toward the
            // wish would cost the braking that keeps it off.
            let braking = f64::from(dot(sub(v_des, p.velocity), p.velocity)) < 0.0;
            let heading = if walled && braking {
                v_des
            } else {
                self.heading(p.velocity, v_des, leader_forward)
            };
            cmd.rot = brain_maths::face(&p.basis, heading, rate, brain_maths::K_FACE);
            seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
        }
        self.firing
    }

    // The shot a ship in formation takes: where its nose goes and whether the trigger is held. The nearest hostile
    // ship inside the guns' range and within `FIRE_ARC_DEG` of the leader's nose (`forward`) is led as an attack leads it;
    // the trigger is held on the attack's own gate (the lead inside the cone, no friend in the lane). None with no such
    // hostile.
    /// `free`, weapons free: a hostile within that radius of this point (the leader) first, then any other in the guns'
    /// range, both from any bearing, and with none a big hull whose skin is in reach, at its nearest point. Otherwise a big hull
    /// is left to an attack run on its mounts.
    fn shot(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        gunner: &Gunner,
        forward: Vector3,
        free: Option<(Vector3, f64)>,
    ) -> Option<(Vector3, bool)> {
        let p = &tick.p;
        let t = &gunner.tactics;
        let cos_arc = libm::cos(deg_to_rad(Self::FIRE_ARC_DEG));
        // The best so far: whether it is one near the leader, its place in the list and its range.
        let mut best: Option<(bool, usize, f64)> = None;
        let mut hull: Option<(usize, Vector3, f64)> = None;
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            if tick.rows.surface(row).is_some() {
                if free.is_some()
                    && let Some((at, d)) = surface::nearest_of_row(tick.rows, row, p.position)
                    && d > 1e-3
                    && d < hull.map_or(t.fire_range_m, |(_, _, best_d)| best_d)
                {
                    hull = Some((row, at, d));
                }
                continue;
            }
            let range_m = tick.lists.ranges[h];
            if range_m < 1e-3 || range_m >= t.fire_range_m {
                continue;
            }
            let first = free.is_some_and(|(at, radius)| {
                f64::from(dist_sq(tick.rows.positions[row], at)) <= radius * radius
            });
            let in_arc = f64::from(dot(tick.lists.offsets[h], forward)) >= range_m * cos_arc;
            if free.is_none() && !in_arc {
                continue;
            }
            if best.is_none_or(|(f, _, m)| first && !f || first == f && range_m < m) {
                best = Some((first, h, range_m));
            }
        }
        let (row, target_at, range_m) = match best {
            Some((_, h, range_m)) => (tick.hostile_row(h), tick.rows.positions[tick.hostile_row(h)], range_m),
            None => hull?,
        };
        let id = tick.rows.ids[row];
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            target_at,
            if best.is_some() { tick.rows.velocities[row] } else { tick.velocity_at(row, target_at) },
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok {
            lead.aim_dir
        } else {
            div_s(sub(target_at, p.position), range_m as f32)
        };
        if gunner.aim != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, gunner.aim);
        }
        let lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
        let cone_deg = minf(t.fire_cone_deg, rad_to_deg(libm::atan(t.fire_miss_m / range_m)));
        self.fire_target_id = id;
        Some((lead_dir, lead_error_deg < cone_deg && lane_clear(tick, range_m, id)))
    }

    // Weapons free in formation: under FORM ON ME with a gunner, the leader's place and the engage radius. A ship on its way
    // to its slot fires too, while it coasts there: its nose is its own as long as the way asks for no burn
    // (`to_burn_mps`, the change of velocity it still wants). A burn may wait while the slot has slipped no more than the leash,
    // for no longer than the limit; past either the ship burns first and shoots again once that is done. Never on a
    // long rejoin. None otherwise.
    fn weapons_free(&mut self, tick: &Tick, gunner: bool, leader: i32, to_burn_mps: f64) -> Option<(Vector3, f64)> {
        let (engage_m, leash_m, off_slot_s) = tick.ctx_form_fire;
        let now = tick.p.now_s;
        if !gunner || leader < 0 || engage_m <= 0.0 || self.catching_up {
            self.off_since_s = f64::NEG_INFINITY;
            self.returning = false;
            return None;
        }
        if self.returning {
            if self.slot_error_m > Self::IN_SLOT_M && to_burn_mps > Self::FACE_DV_MPS {
                return None;
            }
            self.returning = false;
            self.off_since_s = f64::NEG_INFINITY;
        }
        if self.slot_error_m <= Self::IN_SLOT_M {
            self.off_since_s = f64::NEG_INFINITY;
        } else if self.off_since_s == f64::NEG_INFINITY {
            self.off_since_s = now;
        }
        let waited = self.slot_error_m > leash_m || (self.off_since_s.is_finite() && now - self.off_since_s > off_slot_s);
        if waited && to_burn_mps > Self::BURN_FIRST_MPS {
            self.returning = true;
            return None;
        }
        Some((tick.rows.positions[leader as usize], engage_m))
    }

    // The hostile the ship's guns follow from its slot, for its targeting computer.
    pub(super) fn target_id(&self) -> i64 {
        if self.fire_target_id != 0 {
            self.fire_target_id
        } else {
            TARGET_NONE
        }
    }

    // The point a wingman at `own` flies for instead of `slot` while the slot lies across its leader at `leader_at` (the
    // leader turned about, so a straight way back to the slot runs through the leader and the rest of the wing). The
    // ship comes round a step at a time at its own distance from the leader, over the leader's top from its left and under
    // it from its right (`forward`, `up`), so the two arms pass on different levels and each arm's ships on their own
    // circles. None when the slot is not across.
    fn swing(
        &mut self,
        leader_at: Vector3,
        forward: Vector3,
        up: Vector3,
        own: Vector3,
        slot: Vector3,
    ) -> Option<Vector3> {
        let rel_own = sub(own, leader_at);
        let rel_slot = sub(slot, leader_at);
        let (r_own, r_slot) = (f64::from(length(rel_own)), f64::from(length(rel_slot)));
        if r_own < 1.0 || r_slot < 1.0 || r_own > Self::SWING_REACH * r_slot + Self::SWING_CLEAR_M {
            self.swing_axis = None;
            return None;
        }
        if self.swing_axis.is_none() {
            if f64::from(dot(rel_own, rel_slot)) >= 0.0 {
                return None;
            }
            let over = if f64::from(dot(rel_own, cross(forward, up))) > 0.0 { neg(up) } else { up };
            let turn = cross(rel_own, over);
            self.swing_axis = Some(if f64::from(length(turn)) > 0.1 * r_own {
                normalized(turn)
            } else {
                normalized(cross(rel_own, rel_slot))
            });
        }
        let axis = self.swing_axis?;
        let (a_own, a_slot) = (f64::from(dot(rel_own, axis)), f64::from(dot(rel_slot, axis)));
        let flat_own = sub(rel_own, scale(axis, a_own as f32));
        let flat_slot = sub(rel_slot, scale(axis, a_slot as f32));
        let (f_own, f_slot) = (f64::from(length(flat_own)), f64::from(length(flat_slot)));
        let mut angle = libm::atan2(f64::from(dot(cross(flat_own, flat_slot), axis)), f64::from(dot(flat_own, flat_slot)));
        if angle < 0.0 {
            angle += TAU;
        }
        if f_own < 1.0 || angle < Self::SWING_DONE_RAD || angle > TAU - Self::SWING_DONE_RAD {
            self.swing_axis = None;
            return None;
        }
        let step = minf(angle, Self::SWING_STEP_RAD);
        let k = step / angle;
        let out = rotated(div_s(flat_own, f_own as f32), axis, step as f32);
        let aim = add(
            scale(out, (f_own + (f_slot - f_own) * k) as f32),
            scale(axis, (a_own + (a_slot - a_own) * k) as f32),
        );
        Some(add(leader_at, aim))
    }

    // `aim` moved off the line its leader at `leader_at` comes along while it burns toward the ship harder than
    // `SWING_BURN_MPS2` (turned about, it brakes back into the wing behind it faster than a wingman still turning
    // can), to `SWING_CLEAR_M` from it, on the side the aim is (`up` when it is on the line).
    pub(super) fn clear_of_burn(leader_at: Vector3, leader_accel: Vector3, up: Vector3, aim: Vector3) -> Vector3 {
        let burn = f64::from(length(leader_accel));
        if burn <= Self::SWING_BURN_MPS2 {
            return aim;
        }
        let a_dir = div_s(leader_accel, burn as f32);
        let rel = sub(aim, leader_at);
        let along = f64::from(dot(rel, a_dir));
        let lateral = sub(rel, scale(a_dir, along as f32));
        let wide = f64::from(length(lateral));
        if along <= 0.0 || wide >= Self::SWING_CLEAR_M {
            return aim;
        }
        let flat_up = sub(up, scale(a_dir, dot(up, a_dir)));
        let side = if wide > 1.0 { div_s(lateral, wide as f32) } else { normalized(flat_up) };
        add(leader_at, add(scale(a_dir, along as f32), scale(side, Self::SWING_CLEAR_M as f32)))
    }

    // Lays the leader's point at `at` every `CRUMB_S` while a big hull is in sight, relative to the first resting one (the
    // turning drum's place is its axis, which does not turn). The trail is dropped when no hull is in sight or it changes.
    fn lay_crumb(&mut self, tick: &Tick, at: Vector3, now_s: f64) {
        let hull = tick
            .contacts
            .iter()
            .map(|&r| r as usize)
            .find(|&j| tick.rows.surface(j).is_some_and(|s| s.spin_rad_s == 0.0))
            .or_else(|| tick.contacts.iter().map(|&r| r as usize).find(|&j| tick.rows.surface(j).is_some()));
        let Some(h) = hull else {
            self.crumb_count = 0;
            self.crumb_hull = 0;
            return;
        };
        if tick.rows.body_ids[h] != self.crumb_hull {
            self.crumb_count = 0;
            self.crumb_hull = tick.rows.body_ids[h];
            self.last_crumb_s = f64::NEG_INFINITY;
        }
        if now_s - self.last_crumb_s < Self::CRUMB_S {
            return;
        }
        self.last_crumb_s = now_s;
        self.crumbs[self.crumb_head] = sub(at, tick.rows.positions[h]);
        self.crumb_head = (self.crumb_head + 1) % Self::CRUMBS;
        self.crumb_count = (self.crumb_count + 1).min(Self::CRUMBS);
    }

    // The velocity that takes the ship along the leader's way instead of to `slot`, or none while the slot is
    // clear of every big hull in sight and so is the straight way to it. On the trail the ship flies to the newest point of
    // the leader's way it reaches in a straight line that is old enough to keep it behind (its place in the formation sets
    // how far, so the wing goes through in file); with none, round the hull.
    fn trail(&self, tick: &Tick, ship: &Ship, (slot, moves): (Vector3, Vector3), l: usize, side: &mut Side) -> Option<Vector3> {
        let p = &tick.p;
        let keep = ship.radius + pilot::MARGIN_M;
        // Round its own carrier it leaves room to get away, should the hull swing meanwhile: half as much as its place has.
        let berth = match surface::nearest_of_row(tick.rows, l, slot) {
            Some((_, d)) => {
                let past = |at: Vector3| surface::past_the_ends(tick.rows, l, at);
                let most = match (past(slot), past(p.position)) {
                    (false, _) => Self::CARRIER_BERTH_M,
                    (true, false) => Self::LEAVING_BERTH_M,
                    (true, true) => 0.0, // astern of a ship that leaves: the shortest way
                };
                (0.5 * d - keep).clamp(0.0, most)
            }
            None => 0.0,
        };
        let clear_of = |a: Vector3, b: Vector3| {
            tick.contacts.iter().all(|&r| {
                let j = r as usize;
                tick.rows.surface(j).is_none() || !surface::way::segment_enters(tick.rows, j, a, b, keep + berth)
            })
        };
        let near_skin = tick.contacts.iter().any(|&r| {
            let j = r as usize;
            tick.rows.surface(j).is_some()
                && surface::nearest_of_row(tick.rows, j, slot)
                    .is_some_and(|(_, d)| d < keep + 0.5 * pilot::SLIDE_BAND_M)
        });
        if !near_skin && clear_of(p.position, slot) {
            return None;
        }
        let leader_v = tick.rows.velocities[l];
        let speed = maxf(f64::from(length(leader_v)), 30.0);
        if self.crumb_count > 0 {
            let hull_at = tick
                .contacts
                .iter()
                .map(|&r| r as usize)
                .find(|&j| tick.rows.body_ids[j] == self.crumb_hull)
                .map(|j| tick.rows.positions[j]);
            if let Some(origin) = hull_at {
                let offset = tick.ctx_slot_offset;
                let behind_m = 1.5 * (f64::from(length(offset)) + maxf(f64::from(offset.x), 0.0));
                let skip = ((Self::TRAIL_S + behind_m / speed) / Self::CRUMB_S).ceil() as usize;
                for k in (skip..self.crumb_count).take(Self::TRAIL_TRIES) {
                    let at = (self.crumb_head + Self::CRUMBS - 1 - k) % Self::CRUMBS;
                    let point = add(origin, self.crumbs[at]);
                    if clear_of(p.position, point) {
                        let error = sub(point, p.position);
                        let closure = limit_length(scale(error, Self::K_PER_S), Self::NEAR_CLOSURE_MPS as f32);
                        return Some(Self::kept_apart(tick, ship, add(scale(normalized(error), speed as f32), closure)));
                    }
                }
            }
        }
        detour_round(tick, ship, Goal { at: slot, moves, speed: self.far_closure_mps }, 0.0, berth, side)
    }

    // `v_des` kept off every friendly ship (everywhere): one the ship is closing on within the room it
    // needs to stop is a wall the wish may not close on, and one nearer than `SEPARATION_M` is pushed off. A wing pushed off its slots (by a big
    // hull, or its leader turning about) comes back fast, and must not come back through its leader or a wingmate.
    pub(super) fn kept_apart(tick: &Tick, ship: &Ship, v_des: Vector3) -> Vector3 {
        Self::kept_apart_burning(tick, ship, v_des, -1, Vector3::ZERO).0
    }

    // `kept_apart`, with row `burner` (the leader) burning at `accel`: it is kept off where its burn will have it moving
    // once the ship has settled, not where it moves now. A leader turned about brakes back into its wing harder than a
    // wingman still turning can, and a wish matched to its velocity now comes through it.
    // Also whether a wingmate's wall changed the wish (the leader's is left to the slot's own braking).
    pub(super) fn kept_apart_burning(
        tick: &Tick,
        ship: &Ship,
        v_des: Vector3,
        burner: i32,
        accel: Vector3,
    ) -> (Vector3, bool) {
        let p = &tick.p;
        // The worst stop: across the nose on the side thrusters, after a moment to settle; near a big hull, after
        // avoidance's urgent turn as well, since a ship pulling out of the hull's way may be turned away.
        let a_stop = maxf(minf(ship.capability.a_rcs_x, ship.capability.a_rcs_y), 0.01);
        let settle_s = if tick.contacts.iter().any(|&r| tick.rows.surface(r as usize).is_some()) {
            let rate = f64::from(ship.capability.rate_max.x.min(ship.capability.rate_max.y));
            0.5 * std::f64::consts::PI / maxf(rate, 0.01) + Self::SETTLE_S
        } else {
            Self::SETTLE_S
        };
        // The walls in reach, at most `WALLS` of the nearest; the nearest has the last word, so a friend closing from
        // behind cannot push the wish into one braking ahead.
        let mut walls = [(Vector3::ZERO, 0.0_f64, Vector3::ZERO, false); Self::WALLS];
        let mut wall_count = 0;
        for &r in tick.contacts {
            let j = r as usize;
            if j == tick.own_row
                || !tick.rows.rigid[j]
                || tick.rows.surface(j).is_some()
                || tick.relation(j) != relations::FRIENDLY
            {
                continue;
            }
            let mut c_velocity = tick.rows.velocities[j];
            if j as i32 == burner {
                c_velocity = add(c_velocity, scale(accel, settle_s as f32));
            }
            let Some((away, d)) = pilot::closing_wall(
                p.position,
                p.velocity,
                tick.rows.positions[j],
                c_velocity,
                Self::SEPARATION_M,
                settle_s,
                a_stop,
            ) else {
                continue;
            };
            let mate = j as i32 != burner;
            if wall_count < Self::WALLS {
                walls[wall_count] = (away, d, c_velocity, mate);
                wall_count += 1;
            } else if let Some(far) = (0..Self::WALLS).max_by(|&a, &b| walls[a].1.total_cmp(&walls[b].1)) {
                if d < walls[far].1 {
                    walls[far] = (away, d, c_velocity, mate);
                }
            }
        }
        walls[..wall_count].sort_by(|a, b| b.1.total_cmp(&a.1));
        let mut out = v_des;
        let mut walled = false;
        for &(away, d, c_velocity, mate) in &walls[..wall_count] {
            let into = -f64::from(dot(sub(out, c_velocity), away));
            if into > 0.0 {
                out = add(out, scale(away, into as f32));
                walled = walled || mate;
            }
            if d < Self::SEPARATION_M {
                let push = (Self::SEPARATION_M - d) / Self::SEPARATION_M * Self::SEPARATION_MPS;
                out = add(out, scale(away, push as f32));
                walled = walled || mate;
            }
        }
        (out, walled)
    }

    // `v_des` held off every big hull in sight: a wish that would carry the ship at a hull's face faster than it
    // could still stop short of it (a turn, then the retros, as avoidance reckons a stop) closes no faster than that, and
    // along the face it is left alone. The face is taken outside avoidance's slide band, so a wing whose leader flies into
    // the station holds off short of it instead of following it in and leaving avoidance to pull it out.
    fn held_off(tick: &Tick, ship: &Ship, v_des: Vector3) -> Vector3 {
        let p = &tick.p;
        let keep = ship.radius + pilot::MARGIN_M;
        let a_stop = maxf(ship.capability.a_retro, 0.01);
        let rate = f64::from(ship.capability.rate_max.x.min(ship.capability.rate_max.y));
        let turn_s = 0.5 * std::f64::consts::PI / maxf(rate, 0.01) + 1.0;
        let mut out = v_des;
        for &r in tick.contacts {
            let j = r as usize;
            if tick.rows.surface(j).is_none() {
                continue;
            }
            let c_velocity = tick.rows.moves_at(j);
            let w = sub(out, c_velocity);
            let speed = f64::from(length(w));
            if speed <= Self::HOLD_MATCHED_MPS {
                continue;
            }
            let stop_s = turn_s + speed / a_stop;
            // A way that passes the hull outside the keep-off distance is no fall, even through the band. One that does not is stopped
            // outside the band; a ship already inside it holds off the keep-off distance itself.
            let Some(inner) = surface::path_entry(tick.rows, j, p.position, w, stop_s + pilot::SLIDE_BAND_M / speed, keep) else {
                continue;
            };
            let band = surface::path_entry(tick.rows, j, p.position, w, stop_s, keep + pilot::SLIDE_BAND_M);
            let Some((t, n)) = band.or(Some(inner).filter(|&(t, _)| t <= stop_s)) else {
                continue;
            };
            let falling = -f64::from(dot(w, n));
            if falling <= Self::HOLD_MATCHED_MPS {
                continue;
            }
            let gap = falling * t;
            let most = a_stop * ((turn_s * turn_s + 2.0 * gap / a_stop).sqrt() - turn_s);
            if falling > most {
                out = add(out, scale(n, (falling - most) as f32));
            }
        }
        out
    }

    // `BehaviourFormation._heading`.
    fn heading(
        &self,
        velocity: Vector3,
        v_des: Vector3,
        leader_forward: Option<Vector3>,
    ) -> Vector3 {
        let dv = sub(v_des, velocity);
        let dv_len = f64::from(length(dv));
        if f64::from(length_squared(v_des)) < 1.0 {
            if dv_len > Self::FACE_DV_MPS {
                return dv;
            }
            return leader_forward.unwrap_or(Vector3::ZERO);
        }
        let along = normalized(v_des);
        if dv_len > Self::FACE_DV_MPS && f64::from(dot(dv, along)) > -self.cos_slow_down * dv_len {
            return dv;
        }
        v_des
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        let mut state = "in slot";
        if self.slot_error_m < 0.0 || self.slot_error_m > Self::ALIGN_RANGE_M {
            state = "joining";
        } else if self.slot_error_m > Self::IN_SLOT_M {
            state = "closing";
        }
        if self.on_link {
            state = "joining (link)";
        }
        if self.trailing {
            state = "trailing";
        }
        if self.sweep.on {
            state = "clear of the turn";
        }
        if self.holding {
            d.state = "holding".to_string();
            return;
        }
        d.state = state.to_string();
        d.numbers
            .push(("slot_error_m", snappedf(self.slot_error_m, 0.1)));
        if self.fire_target_id != 0 {
            d.names.push(("target", self.fire_target_id));
            d.flags.push(("firing", self.firing));
        }
    }
}

// `Formation.slot_point`: the World point of a body-frame offset from a leader.
fn slot_point(position: Vector3, forward: Vector3, up: Vector3, body_offset: Vector3) -> Vector3 {
    let right = cross(forward, up);
    sub(
        add(
            add(position, scale(right, body_offset.x)),
            scale(up, body_offset.y),
        ),
        scale(forward, body_offset.z),
    )
}
