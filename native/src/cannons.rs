// The pulse cannons as rows (M4-T35, docs/architecture.md 17.13): every registered cannon's gate, capacitor and muzzles,
// stepped in one call a tick over the core's rows. A cannon fires when its ship's row command (or the trigger GDScript
// pushed) holds the trigger and `bolt_kernels::Gate` allows it; each shot becomes an owned bolt row at the muzzle's World
// position with the velocity `PulseCannon.step` computes. `PulseCannon` keeps the muzzle flash and the signal.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::bolt_kernels::{self, Capacitor, Gate};
use crate::rows::{FLAG_HULK, FLAG_HULL, FLAG_RIGID, FLAG_TIER};
use crate::sim_core::{KIND_BOLT, ScsSimCore};
use crate::station_target;
use crate::tier_fire;
use crate::v3::{add, length, normalized, scale, xform};

// How long a lance's row may stay when no hit resolver retires it, s (the resolver retires it in the tick it is laid).
const LANCE_ROW_S: f64 = 0.05;

// One registered cannon: its ship, its muzzles in the ship's frame, its gate and what its bolts carry.
struct Cannon {
    body_id: i64,
    muzzles: Vec<Vector3>,
    gate: Gate,
    muzzle_speed: f64,
    convergence_m: f64,
    lifetime_s: f64,
    damage: f64,
    hit_radius: f64,
    color: [f32; 4],
    look: u8,
    // A lance's reach, m (M10-T58): above 0 each shot is an instant line this long instead of a bolt.
    lance_range_m: f64,
    faction: StringName,
    // The trigger GDScript last pushed (used when the ship flies no row command) and a pending mode cycle.
    trigger: bool,
    weapon_next: bool,
    // Whether the cannon's node processes (a parked ship's does not).
    live: bool,
    // What the tier's rolls scale this hull's shot chance by (M4-T22 fix round 1, `ShipSpec.tier_hit_scale`).
    tier_scale: f64,
}

/// The pulse cannons stepped as rows over the core.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsCannons {
    base: Base<RefCounted>,
    slots: Vec<Option<Cannon>>,
    fired: Vec<usize>,
    // The last step's shots as `(slot, muzzle, bolt id)` triples with each shot's start, and the live slots whose ship
    // had no row.
    shots: Vec<i64>,
    shot_at: Vec<Vector3>,
    fallback: Vec<i32>,
    shots_total: i64,
    // The tier ships' cannons found this step (slot and row), fired after the rest, and that pass's time (M4-T22).
    tier_slots: Vec<(usize, usize)>,
    tier_us: f64,
}

#[godot_api]
impl ScsCannons {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Registers a cannon on body `body_id` with its muzzles (origins in the body's frame, in muzzle order), its gate
    /// (`interval_s` per bolt, the capacitor's capacity, cost per shot and recharge per second) and what its bolts carry.
    /// Returns the slot, or -1 for no muzzles.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn register(
        &mut self,
        body_id: i64,
        muzzles: PackedVector3Array,
        interval_s: f64,
        capacity: f64,
        cost_per_shot: f64,
        recharge_per_s: f64,
        muzzle_speed: f64,
        convergence_m: f64,
        lifetime_s: f64,
        damage: f64,
        hit_radius: f64,
        color: Color,
        look: i64,
        faction: StringName,
    ) -> i64 {
        if muzzles.is_empty() {
            godot_error!("ScsCannons.register: a cannon needs at least one muzzle; not registered");
            return -1;
        }
        let cannon = Cannon {
            body_id,
            muzzles: muzzles.as_slice().to_vec(),
            gate: Gate::new(
                muzzles.len(),
                interval_s,
                Some(Capacitor::new(capacity, cost_per_shot, recharge_per_s)),
            ),
            muzzle_speed,
            convergence_m,
            lifetime_s,
            damage,
            hit_radius,
            color: [color.r, color.g, color.b, color.a],
            look: u8::try_from(look).unwrap_or(crate::rows::LOOK_NONE),
            lance_range_m: 0.0,
            faction,
            trigger: false,
            weapon_next: false,
            live: true,
            tier_scale: 1.0,
        };
        if let Some(free) = self.slots.iter().position(Option::is_none) {
            self.slots[free] = Some(cannon);
            free as i64
        } else {
            self.slots.push(Some(cannon));
            (self.slots.len() - 1) as i64
        }
    }

    /// Forgets a cannon; its slot may be reused.
    #[func]
    fn unregister(&mut self, slot: i64) {
        if let Some(entry) = usize::try_from(slot)
            .ok()
            .and_then(|i| self.slots.get_mut(i))
        {
            *entry = None;
        }
    }

    #[func]
    fn count(&self) -> i64 {
        self.slots.iter().filter(|s| s.is_some()).count() as i64
    }

    /// This tick's combat command as GDScript hands it: the held trigger and a mode cycle (taken once, at the step).
    #[func]
    fn set_trigger(&mut self, slot: i64, fire: bool, weapon_next: bool) {
        if let Some(c) = self.cannon_mut(slot) {
            c.trigger = fire;
            c.weapon_next = c.weapon_next || weapon_next;
        }
    }

    /// What the tier's rolls scale this cannon's shot chance by (its hull's `tier_hit_scale`, M4-T22 fix round 1).
    #[func]
    fn set_tier_scale(&mut self, slot: i64, scale: f64) {
        if let Some(c) = self.cannon_mut(slot) {
            c.tier_scale = scale.max(0.0);
        }
    }

    /// Makes the cannon fire lances `range_m` long instead of bolts (M10-T58, a fighter's beam pulses); 0 for bolts again.
    #[func]
    fn set_lance(&mut self, slot: i64, range_m: f64) {
        if let Some(c) = self.cannon_mut(slot) {
            c.lance_range_m = if range_m.is_finite() { range_m.max(0.0) } else { 0.0 };
        }
    }

    /// Whether the cannon's node processes; a parked ship's cannon neither fires nor recharges.
    #[func]
    fn set_live(&mut self, slot: i64, live: bool) {
        if let Some(c) = self.cannon_mut(slot) {
            c.live = live;
        }
    }

    #[func]
    fn set_faction(&mut self, slot: i64, faction: StringName) {
        if let Some(c) = self.cannon_mut(slot) {
            c.faction = faction;
        }
    }

    /// The fire mode: true for linked (every muzzle together), false for alternating.
    #[func]
    fn linked(&self, slot: i64) -> bool {
        self.cannon(slot).is_some_and(|c| c.gate.linked)
    }

    #[func]
    fn set_linked(&mut self, slot: i64, linked: bool) {
        if let Some(c) = self.cannon_mut(slot) {
            c.gate.linked = linked;
        }
    }

    /// Forgets the cooldown and the muzzle turn and refills the capacitor (a respawn).
    #[func]
    fn reset(&mut self, slot: i64) {
        if let Some(c) = self.cannon_mut(slot) {
            c.gate.reset();
            c.weapon_next = false;
        }
    }

    #[func]
    fn cooldown_remaining(&self, slot: i64, now_s: f64) -> f64 {
        self.cannon(slot)
            .map_or(0.0, |c| c.gate.cooldown_remaining(now_s))
    }

    /// The capacitor's charge 0..1 at `now_s`.
    #[func]
    fn charge_fraction(&self, slot: i64, now_s: f64) -> f64 {
        self.cannon(slot).map_or(1.0, |c| {
            c.gate
                .capacitor
                .as_ref()
                .map_or(1.0, |cap| cap.fraction_at(now_s))
        })
    }

    #[func]
    fn set_charge_fraction(&mut self, slot: i64, fraction: f64, now_s: f64) {
        if let Some(cap) = self
            .cannon_mut(slot)
            .and_then(|c| c.gate.capacitor.as_mut())
        {
            cap.set_fraction(fraction, now_s);
        }
    }

    /// The gate's state as `[ready_at_s, next_alternating, linked]`, and setting it (carrying a gate over from the
    /// GDScript gate when a cannon joins the kernel).
    #[func]
    fn gate_state(&self, slot: i64) -> PackedFloat64Array {
        match self.cannon(slot) {
            Some(c) => PackedFloat64Array::from(
                &[
                    c.gate.ready_at(),
                    c.gate.next_alternating() as f64,
                    f64::from(u8::from(c.gate.linked)),
                ][..],
            ),
            None => PackedFloat64Array::new(),
        }
    }

    #[func]
    fn set_gate_state(&mut self, slot: i64, ready_at_s: f64, next_alternating: i64, linked: bool) {
        if let Some(c) = self.cannon_mut(slot) {
            c.gate
                .set_ready_at(ready_at_s, usize::try_from(next_alternating).unwrap_or(0));
            c.gate.linked = linked;
        }
    }

    /// One tick of every live cannon at sim time `now_s`: the trigger from the ship's row command (or the one pushed),
    /// the gate, and a bolt row per firing muzzle from the ship's row. Returns `[shots, positions, fallback]`: the shots
    /// as `(slot, muzzle, bolt id)` triples in firing order with each shot's start, and the live slots whose ship has no
    /// row this tick (GDScript steps those with `step_one` from the node, or skips them).
    #[func]
    fn step(&mut self, mut core: Gd<ScsSimCore>, now_s: f64, _delta: f64) -> VarArray {
        self.shots.clear();
        self.shot_at.clear();
        self.fallback.clear();
        let mut c = core.bind_mut();
        self.tier_slots.clear();
        for slot in 0..self.slots.len() {
            let Some(cannon) = self.slots[slot].as_mut() else {
                continue;
            };
            let row = c.row_for_kernel(cannon.body_id);
            if let Some(r) = usize::try_from(row)
                .ok()
                .filter(|&r| c.rows.flags[r] & FLAG_TIER != 0)
            {
                self.tier_slots.push((slot, r)); // fired below: a tier shot makes no bolt, so the order of the rows holds
                continue;
            }
            if !cannon.live {
                continue;
            }
            let Ok(r) = usize::try_from(row) else {
                self.fallback.push(slot as i32);
                continue;
            };
            if c.rows.flags[r] & FLAG_RIGID == 0 {
                self.fallback.push(slot as i32);
                continue;
            }
            let basis = c.rows.bases[r];
            let position = c.rows.positions[r];
            let velocity = c.rows.velocities[r];
            Self::fire_from(
                cannon,
                slot,
                &mut c,
                &basis,
                position,
                velocity,
                now_s,
                &mut self.fired,
                &mut self.shots,
                &mut self.shot_at,
            );
        }
        // The ships in the low-attention tier (M4-T22): each parked cannon's gate fires, each shot a roll, no bolt.
        let started = std::time::Instant::now();
        for &(slot, r) in &self.tier_slots {
            if let Some(cannon) = self.slots[slot].as_mut() {
                let tick = c.clock_tick();
                Self::fire_in_tier(cannon, &mut c, r, now_s, tick, &mut self.fired);
            }
        }
        self.tier_us = started.elapsed().as_nanos() as f64 / 1000.0;
        self.shots_total += self.shot_at.len() as i64;
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(self.shots.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(self.shot_at.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(self.fallback.as_slice()).to_variant());
        out
    }

    /// `step` for one cannon whose ship the core had no row for, with the pose and velocity GDScript read from the node.
    /// Returns `[shots, positions]`: its shots as `(slot, muzzle, bolt id)` triples and each shot's start.
    #[func]
    fn step_one(
        &mut self,
        mut core: Gd<ScsSimCore>,
        slot: i64,
        basis: Basis,
        position: Vector3,
        velocity: Vector3,
        now_s: f64,
    ) -> VarArray {
        let mut shots: Vec<i64> = Vec::new();
        let mut shot_at: Vec<Vector3> = Vec::new();
        if let Some(cannon) = usize::try_from(slot)
            .ok()
            .filter(|&i| i < self.slots.len())
            .and_then(|i| self.slots[i].as_mut())
        {
            let mut c = core.bind_mut();
            Self::fire_from(
                cannon,
                slot as usize,
                &mut c,
                &basis,
                position,
                velocity,
                now_s,
                &mut self.fired,
                &mut shots,
                &mut shot_at,
            );
            self.shots_total += shot_at.len() as i64;
        }
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(shots.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(shot_at.as_slice()).to_variant());
        out
    }

    /// The last step's pass over the tier ships' cannons, microseconds (wall clock; a readout, M4-T22).
    #[func]
    fn tier_us(&self) -> f64 {
        self.tier_us
    }

    /// Bolts fired by the kernel so far.
    #[func]
    fn shots_total(&self) -> i64 {
        self.shots_total
    }
}

impl ScsCannons {
    // The gate and the shots of one cannon from a pose, as `PulseCannon.step` and `_spawn` make them.
    #[allow(clippy::too_many_arguments)]
    fn fire_from(
        cannon: &mut Cannon,
        slot: usize,
        core: &mut ScsSimCore,
        basis: &Basis,
        position: Vector3,
        velocity: Vector3,
        now_s: f64,
        fired: &mut Vec<usize>,
        shots: &mut Vec<i64>,
        shot_at: &mut Vec<Vector3>,
    ) {
        if cannon.weapon_next {
            cannon.weapon_next = false;
            cannon.gate.cycle_mode();
        }
        let trigger = core
            .live_command(cannon.body_id)
            .map_or(cannon.trigger, |rc| rc.fire);
        cannon.gate.update(now_s, trigger, fired);
        if fired.is_empty() {
            return;
        }
        let faction_ix = core.faction_index(cannon.faction.clone());
        for &m in fired.iter() {
            let muzzle = bolt_kernels::muzzle_world(basis, position, cannon.muzzles[m]);
            if cannon.lance_range_m > 0.0 {
                let end = bolt_kernels::lance_end(basis, position, muzzle, cannon.convergence_m, cannon.lance_range_m);
                let id = core.add_owned_lance(
                    muzzle,
                    end,
                    faction_ix,
                    cannon.body_id,
                    cannon.hit_radius,
                    cannon.damage,
                    cannon.color,
                    now_s + LANCE_ROW_S,
                );
                shots.push(slot as i64);
                shots.push(m as i64);
                shots.push(id);
                shot_at.push(muzzle);
                continue;
            }
            let shot = bolt_kernels::shot_velocity(
                basis,
                position,
                velocity,
                muzzle,
                cannon.convergence_m,
                cannon.muzzle_speed,
            );
            let id = core.add_owned_bolt(
                muzzle,
                shot,
                faction_ix,
                cannon.body_id,
                KIND_BOLT,
                cannon.hit_radius,
                cannon.damage,
                cannon.color,
                cannon.look,
                now_s + cannon.lifetime_s,
            );
            shots.push(slot as i64);
            shots.push(m as i64);
            shots.push(id);
            shot_at.push(muzzle);
        }
    }

    // A tier ship's shots (M4-T22): the gate as on its body, each shot rolled against the target its pilot wants from the
    // shot's range and the pilot's skill (rolled on the sim clock's `tick`); a hit is kept for GDScript to land through the target's
    // `Damageable`.
    fn fire_in_tier(
        cannon: &mut Cannon,
        core: &mut ScsSimCore,
        r: usize,
        now_s: f64,
        tick: i64,
        fired: &mut Vec<usize>,
    ) {
        if core.rows.flags[r] & FLAG_HULK != 0 {
            return;
        }
        let command = core.live_command(cannon.body_id).copied();
        let rc = command.unwrap_or_default();
        let target = if rc.target > 0 {
            usize::try_from(core.rows.row_of_id(rc.target))
                .ok()
                .filter(|&j| {
                    core.rows.flags[j] & FLAG_HULL != 0
                        && core.rows.body_ids[j] != cannon.body_id
                        && !core.rows.is_sheltered(j)
                })
        } else {
            None
        };
        let trigger = command.map_or(cannon.trigger, |rc| rc.fire);
        cannon.gate.update(now_s, trigger, fired);
        if fired.is_empty() {
            return;
        }
        if let Some(j) = target {
            core.note_shot_at(core.rows.body_ids[j], cannon.body_id, now_s);
        }
        let ordinal = core
            .tier
            .index_of(cannon.body_id)
            .map_or(0, |i| core.tier.ordinal[i]);
        for &m in fired.iter() {
            core.tier_shots_total += 1;
            let Some(j) = target else {
                continue;
            };
            let b = &core.rows.bases[r];
            let forward = Vector3::new(-b.rows[0].z, -b.rows[1].z, -b.rows[2].z);
            if station_target::is_station(&core.rows, j) {
                // A station is far too big to miss or to hit in its middle: the shot strikes where its line meets the hull.
                let bolt = add(core.rows.velocities[r], scale(forward, cannon.muzzle_speed as f32));
                let reach_m = f64::from(length(bolt)) * cannon.lifetime_s;
                if let Some(at) = station_target::line_meets(&core.rows, j, core.rows.positions[r], normalized(bolt), reach_m) {
                    core.tier_hits_total += 1;
                    let body = core.rows.body_ids[j];
                    core.tier_hits.push(body, cannon.body_id, cannon.damage, at);
                }
                continue;
            }
            // The point it aims at: a part of its target its pilot goes for, else the target's middle.
            let part = (rc.part_m > 0.0).then(|| add(core.rows.positions[j], xform(&core.rows.bases[j], rc.part_at)));
            let aim_at = part.unwrap_or(core.rows.positions[j]);
            let excess = tier_fire::gate_excess_m(
                core.rows.positions[r],
                core.rows.velocities[r],
                forward,
                aim_at,
                core.rows.velocities[j],
                cannon.muzzle_speed,
                rc.cone_rad,
                rc.miss_m,
            );
            let range = f64::from(crate::v3::distance(core.rows.positions[r], aim_at));
            // A wide flat hull presents less than its sphere: the target's own term, when it is a tier row.
            let presented = core
                .tier
                .index_of(core.rows.body_ids[j])
                .map_or(1.0, |i| core.tier.target_scales[i]);
            let closing = tier_fire::closing_speed(
                core.rows.positions[r],
                core.rows.velocities[r],
                aim_at,
                core.rows.velocities[j],
            );
            let chance = |radius_m: f64| {
                tier_fire::hit_chance(
                    range,
                    radius_m,
                    cannon.hit_radius,
                    cannon.muzzle_speed,
                    closing,
                    rc.aim_error_rad,
                    rc.miss_m,
                    cannon.muzzle_speed * cannon.lifetime_s,
                    excess,
                ) * cannon.tier_scale
            };
            let hull_m = core.rows.radii[j] * presented;
            let drawn = tier_fire::roll(core.tier_seed, tick, ordinal, m as i64);
            // One draw says it all: on the part, else past it on the hull round it, else a miss.
            let at = match part {
                Some(at) if drawn < chance(rc.part_m) => Some(at),
                Some(_) => (drawn < chance(hull_m.min(rc.part_m * tier_fire::ROUND_PART))).then_some(core.rows.positions[j]),
                None => (drawn < chance(hull_m)).then_some(core.rows.positions[j]),
            };
            if let Some(at) = at {
                core.tier_hits_total += 1;
                let body = core.rows.body_ids[j];
                core.tier_hits.push(body, cannon.body_id, cannon.damage, at);
            }
        }
    }

    fn cannon(&self, slot: i64) -> Option<&Cannon> {
        usize::try_from(slot)
            .ok()
            .and_then(|i| self.slots.get(i))
            .and_then(Option::as_ref)
    }

    fn cannon_mut(&mut self, slot: i64) -> Option<&mut Cannon> {
        usize::try_from(slot)
            .ok()
            .and_then(|i| self.slots.get_mut(i))
            .and_then(Option::as_mut)
    }
}
