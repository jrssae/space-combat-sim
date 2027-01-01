// The core's shell around the capital beams (M10-T12, D12.9): GDScript registers each capital's beam emitters once, tells
// the rows when a mount stops working or the rate of fire changes, and steps them once a tick on the main thread after the
// core's sync; the tick's hits then land in one batch on the damage store (M10-T75, Q70, Q94, `land`) and GDScript draws the
// lines in one batch per kind. The maths is `beam_kernels` and `damage_store::landing`, engine-free.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use std::collections::HashMap;
use std::sync::Arc;

use crate::beam_kernels::bay_lane::Lane;
use crate::beam_kernels::pod::Pod;
use crate::beam_kernels::{self as bk, Beam, BeamDraw, BeamHit, BeamSpec, BeamWorld, Owner, Ride, Turn};
use crate::capital_gun_arcs::Arc as Swing;
use crate::crossing_kernels::{self, Crossing};
use crate::damage_rows::ScsDamageStore;
use crate::damage_store::landing::{self as dl, Ctx, LandHit};
use crate::keep_clear;
use crate::landing_batch::LandingBatch;
use crate::friend_lane::FriendLane;
use crate::on_trigger::{FireOrder, OnTrigger, Standing};
use crate::relations::Relations;
use crate::sim_core::ScsSimCore;
use crate::v3::{add, dot, normalized, sub, xform};

/// Numbers a weapon packs into for `add_beam`: kind, damage, dps, on_s, cycle_s, charge_s, range_m, turn_deg_s.
const SPEC_LEN: usize = 8;
/// Numbers a turret's line packs into for `ride`: how far up it is, its beam's muzzle and the way it points.
const RIDE_LEN: usize = 7;

/// Every capital's beam emitters as rows with no node per shot, stepped once a tick over the core's rows. Never calls the
/// engine or `Factions`: the core holds the relations, and GDScript lands what the step
/// returns.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsBeamRows {
    base: Base<RefCounted>,
    core: Option<Gd<ScsSimCore>>,
    beams: Vec<Beam>,
    owner_of: Vec<u32>,
    owners: Vec<Owner>,
    relations: Arc<Relations>,
    // The damage store the hits land on, and each owner's faction (by `owners`' order).
    store: Option<Gd<ScsDamageStore>>,
    owner_factions: Vec<StringName>,
    // Per-step scratch, kept between ticks: the step's hits with their hulls (the `Damageable`s) and bodies.
    owner_rows: Vec<i32>,
    hits: Vec<BeamHit>,
    hit_hulls: Vec<i64>,
    hit_bodies: Vec<i64>,
    draws: Vec<BeamDraw>,
    landing: LandingBatch,
    last_us: f64,
    kernel_us: f64,
    friendly_fire: bool,
    lane: FriendLane,
}

#[godot_api]
impl ScsBeamRows {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Reads the core's rows from now on.
    #[func]
    fn attach_core(&mut self, core: Gd<ScsSimCore>) -> bool {
        self.core = Some(core);
        true
    }

    /// The damage store the hits land on (M10-T75).
    #[func]
    fn attach_store(&mut self, store: Gd<ScsDamageStore>) -> bool {
        self.store = Some(store);
        true
    }

    /// Ship `body`'s faction (its true one): who its beams may hurt, and what its hits' summaries say of it.
    #[func]
    fn set_owner_faction(&mut self, body: i64, faction: StringName) {
        if let Some(o) = self.owners.iter().position(|w| w.body == body) {
            if self.owner_factions.len() < self.owners.len() {
                self.owner_factions.resize(self.owners.len(), StringName::default());
            }
            self.owner_factions[o] = faction;
        }
    }

    /// Ship `body` and its own bodies (hull and rotating sections), which its beams pass through. Again: the bodies change.
    #[func]
    fn add_owner(&mut self, body: i64, bodies: PackedInt64Array) {
        let list = bodies.as_slice().to_vec();
        match self.owners.iter_mut().find(|o| o.body == body) {
            Some(o) => o.bodies = list,
            None => {
                self.owners.push(Owner {
                    body,
                    bodies: list,
                    ..Owner::default()
                });
                self.owner_factions.push(StringName::default());
            }
        }
    }

    /// The berths of ship `body` (`add_owner` first), which it keeps free of its own fire while a ship is in one or docking:
    /// `keep_clear::BLOCK_LEN` numbers each; empty: none.
    #[func]
    fn set_berths(&mut self, body: i64, blocks: PackedFloat64Array) {
        if let Some(o) = self.owners.iter_mut().find(|o| o.body == body) {
            o.berths = keep_clear::unpack(blocks.as_slice());
        }
    }

    /// One emitter of ship `owner` (`add_owner` first): where it sits and looks in the ship's frame, its arc's half angle,
    /// and its weapon (`SPEC_LEN` numbers). Its index, or -1 when refused.
    #[func]
    fn add_beam(
        &mut self,
        owner: i64,
        local_at: Vector3,
        local_fwd: Vector3,
        arc_half_deg: f64,
        spec: PackedFloat64Array,
    ) -> i64 {
        let s = spec.as_slice();
        let Some(o) = self.owners.iter().position(|w| w.body == owner) else {
            godot_error!("ScsBeamRows.add_beam: ship {owner} has no add_owner");
            return -1;
        };
        if s.len() != SPEC_LEN || s.iter().any(|x| !x.is_finite()) {
            godot_error!(
                "ScsBeamRows.add_beam: {} numbers (want {SPEC_LEN}, all finite)",
                s.len()
            );
            return -1;
        }
        let made = BeamSpec {
            kind: if s[0] as i64 == i64::from(bk::SUSTAINED) {
                bk::SUSTAINED
            } else {
                bk::PULSED
            },
            damage: s[1],
            dps: s[2],
            on_s: s[3],
            cycle_s: s[4],
            charge_s: s[5],
            range_m: s[6],
            turn_rad_s: s[7].to_radians(),
        };
        let mut beam = Beam::new(owner, local_at, local_fwd, arc_half_deg.to_radians(), made);
        beam.pick_wait = (self.beams.len() as u32) % bk::PICK_EVERY;
        self.beams.push(beam);
        self.owner_of.push(o as u32);
        (self.beams.len() - 1) as i64
    }

    /// Emitter `index` is locked ahead and its line crosses the ship's middle line at its target's range
    /// (`crossing_kernels`), no nearer than `nearest_m` ahead of the ship's origin.
    #[func]
    fn set_beam_crossing(&mut self, index: i64, nearest_m: f64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.crossing = Some(Crossing { nearest_m: nearest_m.max(0.0), apart: Vector3::ZERO, to_point: false });
        }
    }

    /// Emitter `index` is a small one against small craft (`beam_kernels::Beam::small_craft`).
    #[func]
    fn set_beam_small_craft(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.small_craft = true;
        }
    }

    /// Emitter `index` swings so wide that its own ship can stand in its line (`beam_kernels::Beam::past_own_hull`).
    #[func]
    fn set_beam_past_own_hull(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.past_own_hull = true;
        }
    }

    /// Emitter `index` turns in a cone its hull's loadout gives it (`beam_kernels::Beam::in_cone`).
    #[func]
    fn set_beam_in_cone(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.in_cone = true;
        }
    }

    /// Emitter `index` takes turns with the others of its ship in `group`: `gap_s` at least between two of them lighting up.
    #[func]
    fn set_beam_turn(&mut self, index: i64, group: i64, gap_s: f64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.turn = Some(Turn { group, gap_s: gap_s.max(0.0), since_s: f64::INFINITY });
        }
    }

    /// Emitter `index` is the barrel of its ship's folding turret `turret` (in mount order), which cannot reach within `over_deg` of
    /// straight up.
    #[func]
    fn set_beam_ride(&mut self, index: i64, turret: i64, over_deg: f64) {
        if let (Some(b), Ok(turret)) = (usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)), usize::try_from(turret)) {
            b.ride = Some(Ride { turret, over_cos: libm::cos(over_deg.to_radians()), up: false, way: b.local_fwd });
        }
    }

    /// Emitter `index`, on a housing, is as free as that is: the housing stands at `at`, turns `half_deg` each way from `zero` about `axis`,
    /// tilts from `tilt_deg.x` to `tilt_deg.y`, and its beam leaves it `far_m` out (`beam_kernels::pod`).
    #[func]
    fn set_beam_pod(&mut self, index: i64, at: Vector3, axis: Vector3, zero: Vector3, half_deg: f64, tilt_deg: Vector2, far_m: f64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            let arc = Swing::new(half_deg.to_radians(), f64::from(tilt_deg.y).to_radians(), 0.0);
            b.pod = Some(Pod { at, axis, zero, arc, lowest: f64::from(tilt_deg.x).to_radians(), far_m: far_m.max(0.0) });
        }
    }

    /// Emitter `index` takes the nearest hostile, fighter or capital (`beam_kernels::Beam::any_craft`).
    #[func]
    fn set_beam_any_craft(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.any_craft = true;
        }
    }

    /// Where ship `body`'s turrets hold their beams now (`ScsCapitalGuns.fold_lines`); returns the body each turret's beam wants.
    #[func]
    fn ride(&mut self, body: i64, lines: PackedFloat64Array) -> PackedInt64Array {
        let mut wants = vec![0_i64; lines.len() / RIDE_LEN];
        for b in self.beams.iter_mut().filter(|b| b.owner == body) {
            let Some(mut ride) = b.ride else {
                continue;
            };
            let Some(l) = lines.as_slice().chunks_exact(RIDE_LEN).nth(ride.turret) else {
                continue;
            };
            ride.up = l[0] >= 1.0;
            b.local_at = Vector3::new(l[1] as f32, l[2] as f32, l[3] as f32);
            ride.way = Vector3::new(l[4] as f32, l[5] as f32, l[6] as f32);
            b.ride = Some(ride);
            wants[ride.turret] = if b.works { b.target } else { 0 };
        }
        PackedInt64Array::from(wants.as_slice())
    }

    /// Emitter `index` does not charge while `kept`: its captain thinks it too dear for the target it holds.
    #[func]
    fn keep_beam(&mut self, index: i64, kept: bool) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.kept = kept;
        }
    }

    /// Emitter `index`'s damage goes to the whole hull it strikes, whatever part that was; a pilot sets it off by holding the trigger `hold_s`.
    #[func]
    fn set_beam_whole(&mut self, index: i64, hold_s: f64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.whole = true;
            b.hold.need_s = if hold_s.is_finite() { hold_s.max(0.0) } else { 0.0 };
        }
    }

    /// Emitter `index` by itself burns its charge down as a pilot's does, while its target stays in its line (`beam_kernels::Beam::holds`).
    #[func]
    fn set_beam_holds(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.holds = true;
        }
    }

    /// Emitter `index` on its pilot's trigger turns on the selected target itself (`beam_kernels::Beam::swings`).
    #[func]
    fn set_beam_swings(&mut self, index: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.swings = true;
        }
    }

    /// Emitter `index` fires only while its ship's pilot switches it on, in weapon mode `mode`; 0: by itself.
    #[func]
    fn set_beam_trigger(&mut self, index: i64, mode: i64) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.trigger = OnTrigger::in_mode(mode);
        }
    }

    /// Ship `body`'s pilot has body `target` selected (0: none).
    #[func]
    fn aim_trigger(&mut self, body: i64, target: i64) {
        for t in self.beams.iter_mut().filter(|b| b.owner == body).filter_map(|b| b.trigger.as_mut()) {
            t.target = target;
        }
    }

    /// Ship `body`'s pilot switches its beams of weapon mode `mode` on, each that has any charge; the rest, and with 0 all, go off.
    #[func]
    fn switch_trigger(&mut self, body: i64, mode: i64) {
        for b in self.beams.iter_mut().filter(|b| b.owner == body) {
            b.switch(b.trigger.is_some_and(|t| i64::from(t.mode) == mode));
        }
    }

    /// Craft leave ship `body` and come home along the straight lane from `from` to `to` (its frame), `radius_m` round
    /// (`beam_kernels::bay_lane`).
    #[func]
    fn set_bay_lane(&mut self, body: i64, from: Vector3, to: Vector3, radius_m: f64) {
        if let Some(o) = self.owners.iter_mut().find(|o| o.body == body) {
            o.lane = Some(Lane::new(from, to, radius_m.max(0.0)));
        }
    }

    /// Shuts ship `body`'s lane to its own beams while craft fly there, or opens it to them again.
    #[func]
    fn shut_bay_lane(&mut self, body: i64, shut: bool) {
        if let Some(lane) = self.owners.iter_mut().find(|o| o.body == body).and_then(|o| o.lane.as_mut()) {
            lane.shut = shut;
        }
    }

    /// How long none of ship `body`'s beams has burned through its lane, s (infinite: never, or it has none).
    #[func]
    fn bay_lane_quiet_s(&self, body: i64) -> f64 {
        self.owners.iter().find(|o| o.body == body).and_then(|o| o.lane).map_or(f64::INFINITY, |lane| lane.quiet_s)
    }

    /// Whether any beam on ship `body`'s trigger is switched on.
    #[func]
    fn trigger_on(&self, body: i64) -> bool {
        self.beams.iter().any(|b| b.owner == body && b.trigger.is_some_and(|t| t.held))
    }

    /// Where the shots on ship `body`'s trigger in weapon mode `mode` cross: how far ahead of it their lines close on, m, and how far they
    /// have closed from parallel, 0 to 1. Both 0: parallel, or none of them crosses.
    #[func]
    fn trigger_crossing(&self, body: i64, mode: i64) -> Vector2 {
        let on = |b: &&Beam| b.owner == body && b.works && b.trigger.is_some_and(|t| i64::from(t.mode) == mode);
        let any = self.beams.iter().any(|b| on(&b));
        let far = self.owners.iter().find(|o| any && o.body == body).map_or((0.0, 0.0), |o| o.pilots.sight());
        Vector2::new(far.0 as f32, far.1 as f32)
    }

    /// Where the beam that swings on ship `body`'s trigger in weapon mode `mode` points now: its lens and its way (unit), in the ship's
    /// frame; of several, the one nearest its line on the selected target. Empty: none swings.
    #[func]
    fn trigger_swing(&self, body: i64, mode: i64) -> PackedVector3Array {
        let mut out = PackedVector3Array::new();
        let Some(guard) = self.core.as_ref().map(|c| c.bind()) else {
            return out;
        };
        let row_of = |id: i64| usize::try_from(guard.row_for_kernel(id)).ok();
        let Some(r) = row_of(body) else {
            return out;
        };
        let (basis, origin) = (&guard.rows.bases[r], guard.rows.positions[r]);
        let mut best = f32::NEG_INFINITY;
        for b in self.beams.iter().filter(|b| b.owner == body && b.works && b.swings && b.crossing.is_none()) {
            let Some(t) = b.trigger.filter(|t| i64::from(t.mode) == mode) else {
                continue;
            };
            let to = (t.target != 0).then(|| row_of(t.target)).flatten().map(|j| sub(guard.rows.positions[j], add(origin, xform(basis, b.local_at))));
            let on = to.map_or(0.0, |to| dot(normalized(to), xform(basis, b.aim)));
            if on > best {
                best = on;
                out = PackedVector3Array::from(&[b.local_at, b.aim]);
            }
        }
        out
    }

    /// The lines ship `body`'s crossing beams take now for a target `target` (0: none, so parallel; on a pilot's trigger: the
    /// pilot's own), in emitter order: the lens and the way (unit), World. Empty when the ship is not in the rows.
    #[func]
    fn crossing_lines(&self, body: i64, target: i64) -> PackedVector3Array {
        let mut out = PackedVector3Array::new();
        let Some(guard) = self.core.as_ref().map(|c| c.bind()) else {
            return out;
        };
        let row_of = |id: i64| usize::try_from(guard.row_for_kernel(id)).ok();
        let Some(r) = row_of(body) else {
            return out;
        };
        let (basis, origin) = (&guard.rows.bases[r], guard.rows.positions[r]);
        let at = (target != 0).then(|| row_of(target)).flatten().map(|j| guard.rows.positions[j]);
        for b in self.beams.iter().filter(|b| b.owner == body) {
            if let Some(c) = &b.crossing {
                let crossing_m = at.map(|at| c.range_m(basis, origin, at));
                let way = if b.trigger.is_some() { b.aim } else { crossing_kernels::direction(b.local_at, crossing_m) };
                out.push(add(origin, xform(basis, b.local_at)));
                out.push(normalized(xform(basis, way)));
            }
        }
        out
    }

    /// Ship `body` leaves: its emitters go, the rest keep their order (GDScript drops the same entries).
    #[func]
    fn remove_owner(&mut self, body: i64) {
        let Some(o) = self.owners.iter().position(|w| w.body == body) else {
            return;
        };
        self.beams.retain(|b| b.owner != body);
        self.owners.remove(o);
        if o < self.owner_factions.len() {
            self.owner_factions.remove(o);
        }
        let owners = &self.owners;
        self.owner_of = self
            .beams
            .iter()
            .map(|b| owners.iter().position(|w| w.body == b.owner).unwrap_or(0) as u32)
            .collect();
    }

    /// Emitter `index` left with a piece of its ship (`away`), or is part of it: what its ship counts (`standing`).
    #[func]
    fn set_away(&mut self, index: i64, away: bool) {
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get_mut(i)) {
            b.away = away;
        }
    }

    /// Whether emitter `index`'s mount works, and its ship's rate of fire (0 to 1).
    #[func]
    fn set_works(&mut self, index: i64, works: bool, rate: f64) {
        if let Some(b) = usize::try_from(index)
            .ok()
            .and_then(|i| self.beams.get_mut(i))
        {
            b.works = works;
            b.rate = if rate.is_finite() {
                rate.clamp(0.0, 1.0)
            } else {
                0.0
            };
        }
    }

    /// The target ship `body`'s brain gives its beams (0: they pick their own).
    #[func]
    fn set_order(&mut self, body: i64, target: i64) {
        self.set_order_at(body, target, Vector3::ZERO, false);
    }

    /// `set_order` with the point the beams sweep on the target, in its frame, when `has_aim` (M10-T16: a subsystem).
    #[func]
    fn set_order_at(&mut self, body: i64, target: i64, aim: Vector3, has_aim: bool) {
        if let Some(o) = self.owners.iter_mut().find(|w| w.body == body) {
            o.order = target;
            o.order_aim = has_aim.then_some(aim);
        }
    }

    /// What ship `body`'s pilot orders the emitters that fire by themselves (`on_trigger::FireOrder`; all false: at will), never
    /// those on the trigger. A beam sweeps the order's aim point whether or not the pilot picked it.
    #[func]
    fn set_fire_order(&mut self, body: i64, cease: bool, on_target: bool, on_part: bool) {
        if let Some(o) = self.owners.iter_mut().find(|w| w.body == body) {
            o.fire = FireOrder { cease, on_target, on_part };
        }
    }

    /// Ship `body`'s emitters that fire by themselves: `[emitters, of those working, of those holding a target, holding the
    /// ship's ordered one]` (readouts).
    #[func]
    fn standing(&self, body: i64) -> PackedInt64Array {
        let order = self.owners.iter().find(|w| w.body == body).map_or(0, |o| o.order);
        let mut s = Standing::default();
        for b in self.beams.iter().filter(|b| b.owner == body && b.trigger.is_none() && !b.away) {
            s.count(b.works, b.target, order);
        }
        PackedInt64Array::from(&[s.all, s.working, s.engaged, s.on_order][..])
    }

    /// `settings.friendly_fire`: while on, an emitter that fires by itself holds a shot that would meet a friend (`friend_lane`).
    #[func]
    fn set_friendly_fire(&mut self, on: bool) {
        self.friendly_fire = on;
    }

    /// How long ship `body`'s emitters held for a friend in their line, as `ScsCapitalGuns.friend_waits` (one triple; readouts).
    #[func]
    fn friend_waits(&self, body: i64) -> PackedInt64Array {
        PackedInt64Array::from(crate::friend_lane::sum(self.beams.iter().filter(|b| b.owner == body).map(|b| &b.wait)).as_slice())
    }

    /// Ship `body`'s cooling emitters ready at once and looking for a target now (the console's test shot).
    #[func]
    fn ready_now(&mut self, body: i64) -> i64 {
        let mut n = 0;
        for b in self.beams.iter_mut().filter(|b| b.owner == body) {
            if b.phase == bk::COOLING {
                b.phase = bk::READY;
                b.timer = 0.0;
            }
            b.charge = 1.0;
            b.pick_wait = 0;
            n += 1;
        }
        n
    }

    #[func]
    fn count(&self) -> i64 {
        self.beams.len() as i64
    }

    /// Emitter `index`'s state: `[phase, seconds left in it, target body, aim (ship frame), works, rate, charge, how much of the pilot's hold is done]`; empty when none.
    #[func]
    fn state(&self, index: i64) -> VarArray {
        let mut out = VarArray::new();
        if let Some(b) = usize::try_from(index).ok().and_then(|i| self.beams.get(i)) {
            out.push(&i64::from(b.phase).to_variant());
            out.push(&b.timer.to_variant());
            out.push(&b.target.to_variant());
            out.push(&b.aim.to_variant());
            out.push(&b.works.to_variant());
            out.push(&b.rate.to_variant());
            out.push(&b.charge.to_variant());
            out.push(&b.hold.share().to_variant());
        }
        out
    }

    /// Wall-clock microseconds of the last step, and of its kernel alone (readouts, never gameplay).
    #[func]
    fn last_us(&self) -> f64 {
        self.last_us
    }

    #[func]
    fn kernel_us(&self) -> f64 {
        self.kernel_us
    }

    /// Wall-clock microseconds of the tick's landing so far (every `land` call since the step).
    #[func]
    fn land_us(&self) -> f64 {
        self.landing.us
    }

    /// Keeps every landed hit from now on (true) or stops and forgets them (false): the tests' native hit log.
    #[func]
    fn set_hit_log(&mut self, on: bool) {
        self.landing.log.switch(on);
    }

    /// How many hits the log holds.
    #[func]
    fn hit_log_size(&self) -> i64 {
        self.landing.log.len() as i64
    }

    /// The hits landed since `set_hit_log(true)`: `[summary targets, bodies, shooters, damage, points removed, points]`.
    #[func]
    fn hit_log(&self) -> VarArray {
        self.landing.log.columns()
    }

    /// Lands the step's hits from `start` on the damage store in one batch at sim time `now_s`, with the friendly fire setting and god
    /// mode as they are: `LandingBatch::land`'s answer.
    #[func]
    fn land(&mut self, start: i64, now_s: f64, friendly_fire: bool, god_mode: bool) -> VarArray {
        let started = std::time::Instant::now();
        let (Some(mut core), Some(mut store)) = (self.core.clone(), self.store.clone()) else {
            return VarArray::new();
        };
        let start = usize::try_from(start).unwrap_or(0).min(self.hits.len());
        self.gather(&core, &store, start);
        let ctx = Ctx { blast: false, friendly_fire, god_mode, relations: &self.relations };
        let out = self.landing.land(&mut core, &mut store, start, now_s, &ctx);
        self.landing.us += started.elapsed().as_secs_f64() * 1e6;
        out
    }

    /// One tick of every emitter over the core's rows (after its sync). Returns `[hits' emitters, their hull ids (the
    /// Damageables), body ids, points, surface volumes (-1 for a sphere), damage, lines' emitters, their phases (charging,
    /// firing for a sustained beam, cooling for a pulse just fired), starts, ends, whether each ends on a hull]`.
    #[func]
    fn step(&mut self, delta: f64) -> VarArray {
        let started = std::time::Instant::now();
        self.hits.clear();
        self.draws.clear();
        let mut out = VarArray::new();
        let Some(core) = self.core.clone() else {
            return out;
        };
        let guard = core.bind();
        self.relations = Arc::clone(&guard.relations);
        self.owner_rows.clear();
        self.owner_rows
            .extend(self.owners.iter_mut().map(|o| {
                let row = guard.row_of_id(o.body);
                o.free = guard.station_free_sides(row);
                keep_clear::close_taken(&o.berths, &guard.rows, usize::try_from(row).unwrap_or(usize::MAX), guard.anchored_velocity(), o.free.as_deref(), &mut o.clear);
                row as i32
            }));
        let world = BeamWorld {
            rows: &guard.rows,
            hull_rows: &guard.sweep_rows,
            owner_rows: &self.owner_rows,
            relations: &self.relations,
            row_of: |id: i64| usize::try_from(guard.row_of_id(id)).ok(),
        };
        let kernel_started = std::time::Instant::now();
        self.lane.begin(self.friendly_fire);
        if delta.is_finite() && delta > 0.0 {
            bk::step(
                &mut self.beams,
                &mut self.owners,
                &self.owner_of,
                &world,
                delta,
                &mut self.lane,
                &mut self.hits,
                &mut self.draws,
            );
        }
        self.kernel_us = kernel_started.elapsed().as_secs_f64() * 1e6;
        let rows = &guard.rows;
        let n = self.hits.len();
        let mut emitters = Vec::with_capacity(n);
        let mut hulls = Vec::with_capacity(n);
        let mut bodies = Vec::with_capacity(n);
        let mut points = Vec::with_capacity(n);
        let mut volumes = Vec::with_capacity(n);
        let mut damage = Vec::with_capacity(n);
        self.hit_hulls.clear();
        self.hit_bodies.clear();
        self.landing.us = 0.0;
        for h in &self.hits {
            let met = rows.hull_at(h.hull);
            emitters.push(h.beam as i32);
            hulls.push(met.hull);
            bodies.push(met.body);
            self.hit_hulls.push(met.hull);
            self.hit_bodies.push(met.body);
            points.push(h.point);
            volumes.push(h.volume);
            damage.push(h.damage);
        }
        let m = self.draws.len();
        let mut lines = Vec::with_capacity(m);
        let mut phases = Vec::with_capacity(m);
        let mut starts = Vec::with_capacity(m);
        let mut ends = Vec::with_capacity(m);
        let mut ended = Vec::with_capacity(m);
        for d in &self.draws {
            lines.push(d.beam as i32);
            phases.push(d.phase);
            starts.push(d.from);
            ends.push(d.to);
            ended.push(u8::from(d.hit));
        }
        out.push(&PackedInt32Array::from(emitters.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(hulls.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(bodies.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(points.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(volumes.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(damage.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(lines.as_slice()).to_variant());
        out.push(&PackedByteArray::from(phases.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(starts.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(ends.as_slice()).to_variant());
        out.push(&PackedByteArray::from(ended.as_slice()).to_variant());
        drop(guard);
        self.last_us = started.elapsed().as_secs_f64() * 1e6;
        out
    }
}

impl ScsBeamRows {
    // The hits from `start` as the batch takes them: each one's target, shooter and their factions, the shooter's disguise,
    // and the point in the hit body's frame (once a body: from the rows for one in the tier, else read from the engine, on the main
    // thread) when its target needs it.
    fn gather(&mut self, core: &Gd<ScsSimCore>, store: &Gd<ScsDamageStore>, start: usize) {
        self.landing.hits.clear();
        let core = core.bind();
        let store = store.bind();
        let index_of: HashMap<&StringName, u32> = core.factions.iter().enumerate().map(|(i, f)| (f, i as u32)).collect();
        let mut frames: HashMap<i64, Option<(Basis, Vector3)>> = HashMap::new();
        for k in start..self.hits.len() {
            let h = self.hits[k];
            let o = self.owner_of[h.beam as usize] as usize;
            let shooter = self.owners[o].body;
            let target = self.hit_hulls[k];
            let body = self.hit_bodies[k];
            let needs_frame = store.targets.get(&target).is_some_and(|t| t.route != dl::ROUTE_PLAIN || t.layout != 0);
            let local = if needs_frame {
                let frame = *frames.entry(body).or_insert_with(|| {
                    if let Some(far) = core.far_frame(body) {
                        return Some(far);
                    }
                    let node = InstanceId::try_from_i64(body).and_then(|id| Gd::<Node3D>::try_from_instance_id(id).ok());
                    node.filter(|n| n.is_inside_tree()).map(|n| {
                        let x = n.get_global_transform();
                        (x.basis, x.origin)
                    })
                });
                frame.map(|(b, origin)| crate::v3::affine_inverse_xform(&b, origin, h.point))
            } else {
                None
            };
            self.landing.hits.push(LandHit {
                target,
                body,
                shooter,
                shooter_faction: self.owner_factions.get(o).and_then(|f| index_of.get(f)).copied().unwrap_or(u32::MAX),
                target_faction: store.target_factions.get(&target).and_then(|f| index_of.get(f)).copied(),
                disguise: core.disguised.get(&shooter).copied(),
                damage: h.damage,
                point: h.point,
                volume: h.volume,
                local,
                whole: self.beams[h.beam as usize].whole,
            });
        }
    }
}
