// The core's shell around the capital turrets, launchers and interceptor batteries (M10-T14, M10-T13, D12.9): GDScript registers each
// capital's mounts once, tells the rows when a mount stops working or the rate of fire changes, and steps them once a tick from
// `SimCore.step_now`, before the bolts move: the interceptors' pulses meet what they meet, the batteries fire, the missiles in flight are
// steered, then every gun aims and fires, its shots added as owned bolt rows (with their toughness, Q81) that the core's hit sweep lands
// like any other. A ship that is a far (tier) row fires as seeded rolls instead (M10-T85, `capital_far_fire`), its hits landed here on the
// damage store in one batch. The maths is `capital_gun_kernels`, `capital_intercepts` and `capital_far_fire`, engine-free.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use std::collections::HashMap;
use std::sync::Arc;

use crate::capital_far_fire::{self as cf, Clock, Far, FarHit, FarShot};
use crate::capital_gun_arcs as arcs;
use crate::damage_rows::ScsDamageStore;
use crate::damage_store::landing::{Ctx, LandHit};
use crate::keep_clear;
use crate::landing_batch::LandingBatch;
use crate::relations::Relations;
use crate::rows::{FLAG_DISABLED, FLAG_HULK, FLAG_TIER};
use crate::capital_gun_kernels::{self as ck, GunWorld, Missile, Mount, Owner, Shot, Tally};
use crate::capital_intercepts::{GuardView, Guards, Met, PulseShot};
use crate::grid_kernels::{KIND_INTERCEPT, KIND_MISSILE};
use crate::gun_house;
use crate::intercept_kernels::Battery;
use crate::missile_racks::{self, RackBay};
use crate::on_trigger::{FireOrder, OnTrigger, Standing};
use crate::sim_core::{Digest, KIND_BOLT, ScsSimCore};
use crate::turret_fold;
use crate::v3::{add, normalized, xform};

/// Numbers a weapon packs into for `add_mount`: launcher, role (3: an interceptor battery), damage, barrels, burst shots,
/// burst spacing (s), cycle (s), speed (m/s), range (m), lifetime (s), hit radius (m), spread (deg), traverse (deg/s),
/// elevation (deg/s), nav gain, turn (rad/s), warhead, look, toughness (the pulses one of its shots takes, Q81), and for a round
/// that speeds up its launch speed (m/s), how long until full speed (s, 0: none) and its turn at launch (rad/s).
pub(crate) const SPEC_LEN: usize = 22;

/// Every capital's gun turrets and launchers as rows with no node, stepped once a tick over the core's rows. Never calls
/// the engine or `Factions`: the core holds the relations.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsCapitalGuns {
    base: Base<RefCounted>,
    core: Option<Gd<ScsSimCore>>,
    pub(crate) mounts: Vec<Mount>,
    pub(crate) owner_of: Vec<u32>,
    pub(crate) owners: Vec<Owner>,
    missiles: Vec<Missile>,
    relations: Arc<Relations>,
    guards: Guards,
    next_id: i64,
    // Per-step scratch, kept between ticks.
    owner_rows: Vec<i32>,
    shots: Vec<Shot>,
    steers: Vec<(usize, Vector3)>,
    tally: Tally,
    scratch: ck::Scratch,
    pulse_shots: Vec<PulseShot>,
    mets: Vec<Met>,
    shooter_rows: Vec<i32>,
    bolts_total: i64,
    missiles_total: i64,
    last_us: f64,
    kernel_us: f64,
    friendly_fire: bool,
    // The far fire (M10-T85): its state, the tick's hits and the mounts that fired, each owner's far row, each warhead's blast at
    // its centre, the store the hits land on, the batch's buffers.
    pub(crate) far: Far,
    far_hits: Vec<FarHit>,
    far_shots: Vec<FarShot>,
    far_rows: Vec<i32>,
    warheads: [f64; 3],
    store: Option<Gd<ScsDamageStore>>,
    landing: LandingBatch,
    far_us: f64,
    /// The fighters' missile racks (`missile_racks`).
    pub(crate) bay: RackBay,
}

#[godot_api]
impl ScsCapitalGuns {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Reads the core's rows, and adds its shots to the core's bolts, from now on.
    #[func]
    fn attach_core(&mut self, core: Gd<ScsSimCore>) -> bool {
        self.core = Some(core);
        true
    }

    /// `settings.friendly_fire`: while on, a mount that fires by itself holds a shot that would meet a friend (`friend_lane`).
    #[func]
    fn set_friendly_fire(&mut self, on: bool) {
        self.friendly_fire = on;
    }

    /// The damage store the far fire's hits land on (M10-T85).
    #[func]
    fn attach_store(&mut self, store: Gd<ScsDamageStore>) -> bool {
        self.store = Some(store);
        true
    }

    /// Each warhead's blast at its centre (`[none, missile, torpedo]` hull points), which a far round adds to its own hit:
    /// out there no blast row goes off.
    #[func]
    fn set_warheads(&mut self, damage: PackedFloat64Array) {
        let d = damage.as_slice();
        for (k, w) in self.warheads.iter_mut().enumerate() {
            *w = d.get(k).copied().filter(|x| x.is_finite()).unwrap_or(0.0).max(0.0);
        }
    }

    /// Ship `body` and its own bodies (hull and rotating sections), which never block or take its fire. Again: they change.
    #[func]
    fn add_owner(&mut self, body: i64, bodies: PackedInt64Array) {
        let list = bodies.as_slice().to_vec();
        match self.owners.iter_mut().find(|o| o.body == body) {
            Some(o) => o.bodies = list,
            None => self.owners.push(Owner { body, bodies: list, ..Owner::default() }),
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

    /// How many berths of ship `body` are closed to its fire now.
    #[func]
    fn closed_berths(&self, body: i64) -> i64 {
        self.owners.iter().find(|o| o.body == body).map_or(0, |o| o.clear.len() as i64)
    }

    /// One mount of ship `owner` (`add_owner` first): where it sits in the ship's frame, the cone it covers (`half_deg` round
    /// `axis`, azimuth 0 toward `zero`) and the wider one it picks targets in (`pick_half_deg`), whether its barrel rests on
    /// the axis (a fixed gun, a launcher), its barrel's length, and its weapon (`SPEC_LEN` numbers and its bolts' colour). Its
    /// index, or -1 when refused.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn add_mount(
        &mut self,
        owner: i64,
        local_at: Vector3,
        axis: Vector3,
        zero: Vector3,
        half_deg: f64,
        pick_half_deg: f64,
        rest_on_axis: bool,
        barrel_m: f64,
        spec: PackedFloat64Array,
        color: Color,
    ) -> i64 {
        let s = spec.as_slice();
        let Some(o) = self.owners.iter().position(|w| w.body == owner) else {
            godot_error!("ScsCapitalGuns.add_mount: ship {owner} has no add_owner");
            return -1;
        };
        if s.len() != SPEC_LEN || s.iter().any(|x| !x.is_finite()) {
            godot_error!("ScsCapitalGuns.add_mount: {} numbers (want {SPEC_LEN}, all finite)", s.len());
            return -1;
        }
        let made = missile_racks::spec_of(s, color);
        self.next_id += 1;
        let mut mount = Mount::new(
            owner,
            self.next_id,
            local_at,
            axis,
            zero,
            half_deg.to_radians(),
            rest_on_axis,
            barrel_m,
            made,
        )
        .with_pick_cone(pick_half_deg.max(half_deg).to_radians());
        mount.pick_wait = (self.mounts.len() as u32) % ck::PICK_EVERY;
        self.mounts.push(mount);
        self.owner_of.push(o as u32);
        (self.mounts.len() - 1) as i64
    }

    /// Ship `body` leaves: its mounts go, the rest keep their order (GDScript drops the same entries). Its missiles in
    /// flight fly on, guided as before (`capital_gun_kernels::remove_owner`).
    #[func]
    fn remove_owner(&mut self, body: i64) {
        if let Some(o) = self.owners.iter().position(|w| w.body == body) {
            self.far.remove_owner(o);
        }
        let gone: Vec<usize> = (0..self.mounts.len()).filter(|&i| self.mounts[i].owner == body).collect();
        ck::remove_owner(&mut self.mounts, &mut self.owners, &mut self.owner_of, &mut self.missiles, body);
        arcs::renumber(&mut self.mounts, &gone);
        self.guards.forget(body);
    }

    /// How mount `index` picks beyond its role, as its ship's loadout asks: `spread` takes a target no other spreading gun of
    /// its ship holds before one they hold; `capitals_only` never takes a fighter. `in_turn`: its barrels fire one after the
    /// other, each once a cycle, not all together.
    #[func]
    fn set_mount_picks(&mut self, index: i64, spread: bool, capitals_only: bool, in_turn: bool) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.spread = spread;
            m.capitals_only = capitals_only;
            m.in_turn = in_turn;
        }
    }

    /// Mount `index`, a gun, takes turns with its ship's other such guns (`capital_gun_kernels::turns`).
    #[func]
    fn set_mount_turns(&mut self, index: i64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.takes_turns = !m.spec.launcher;
        }
    }

    /// Ship `body`'s guns that take turns are linked, all firing together, or fire one after the other again.
    #[func]
    fn set_turns_linked(&mut self, body: i64, linked: bool) {
        if let Some(o) = self.owners.iter_mut().find(|o| o.body == body) {
            o.turn.linked = linked;
        }
    }

    /// Mount `index` left with a piece of its ship (`away`), or is part of it: what its ship counts (`standing`).
    #[func]
    fn set_away(&mut self, index: i64, away: bool) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.away = away;
        }
    }

    /// Mount `index` is still loading what it fired where it was before: ready no sooner than `ready_at` (sim seconds).
    #[func]
    fn keep_reload(&mut self, index: i64, ready_at: f64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i))
            && ready_at.is_finite()
        {
            m.ready_at = m.ready_at.max(ready_at);
        }
    }

    /// Mount `index` turns through an arc to one side (`capital_gun_arcs`), its `axis` and `zero` given as the arc's own: up
    /// to `half_deg` each side of its middle and `max_elevation_deg` high, resting at `rest_deg`. Its neighbor (`neighbor`, -1
    /// none) lies at azimuth `toward_deg`; the two share the rule `keep_off_deg`, `near_deg`, `near_tilt_deg`.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_mount_arc(
        &mut self,
        index: i64,
        half_deg: f64,
        max_elevation_deg: f64,
        rest_deg: f64,
        neighbor: i64,
        toward_deg: f64,
        keep_off_deg: f64,
        near_deg: f64,
        near_tilt_deg: f64,
    ) {
        let numbers = [half_deg, max_elevation_deg, rest_deg, toward_deg, keep_off_deg, near_deg, near_tilt_deg];
        let count = self.mounts.len();
        let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) else {
            return;
        };
        if numbers.iter().any(|x| !x.is_finite()) {
            godot_error!("ScsCapitalGuns.set_mount_arc: mount {index} given a number that is not finite");
            return;
        }
        let mut arc = arcs::Arc::new(half_deg.to_radians(), max_elevation_deg.to_radians().max(m.min_elevation), rest_deg.to_radians());
        arc.neighbor = usize::try_from(neighbor).ok().filter(|&k| k < count);
        arc.toward = arcs::wrap(toward_deg.to_radians());
        arc.keep_off = keep_off_deg.max(0.0).to_radians();
        arc.near = near_deg.max(0.0).to_radians();
        arc.near_tilt = near_tilt_deg.to_radians().clamp(m.min_elevation, arc.max_elevation);
        m.azimuth = arc.rest;
        m.elevation = m.min_elevation.max(0.0); // level, as it rests
        m.arc = Some(arc);
    }

    /// How high mount `index`, which has an arc, holds its barrels at rest, deg; level without this.
    #[func]
    fn set_mount_rest_tilt(&mut self, index: i64, tilt_deg: f64) {
        let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) else {
            return;
        };
        if let Some(arc) = m.arc.as_mut().filter(|_| tilt_deg.is_finite()) {
            arc.rest_tilt = tilt_deg.to_radians().clamp(m.min_elevation, arc.max_elevation);
            m.elevation = arc.rest_tilt;
        }
    }

    /// Mount `index`, a launcher on an arc, lets a round go at a target up to `launch_deg` off its tubes' way.
    #[func]
    fn set_mount_launch(&mut self, index: i64, launch_deg: f64) {
        if let Some(arc) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)).and_then(|m| m.arc.as_mut())
            && launch_deg.is_finite()
        {
            arc.launch = launch_deg.to_radians().clamp(0.0, std::f64::consts::PI);
        }
    }

    /// How low mount `index`, which has an arc, may tilt by where it points: `[azimuth, elevation, ...]` in deg, in the arc's frame.
    #[func]
    fn set_mount_floor(&mut self, index: i64, points_deg: PackedFloat64Array) {
        let points: Vec<(f64, f64)> = points_deg.as_slice().chunks_exact(2).map(|p| (p[0].to_radians(), p[1].to_radians())).collect();
        let Some(arc) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)).and_then(|m| m.arc.as_mut()) else {
            return;
        };
        match arcs::Floor::new(&points).filter(|_| points.iter().all(|p| p.0.is_finite() && p.1.is_finite())) {
            Some(floor) => arc.floor = floor,
            None => {
                godot_error!("ScsCapitalGuns.set_mount_floor: mount {index} given over {} points or a number that is not finite", arcs::FLOOR_POINTS);
            }
        }
    }

    /// Mount `index`'s barrels as its model has them: the trunnion in the turning frame and each muzzle in the tilting one
    /// (Godot axes, -z down the barrel).
    #[func]
    fn set_mount_barrels(&mut self, index: i64, trunnion: Vector3, muzzles: PackedVector3Array) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i))
            && !muzzles.is_empty()
        {
            m.battery = Battery::with(trunnion, muzzles.as_slice(), m.spec.cycle_s * muzzles.len() as f64);
        }
    }

    /// Mount `index`'s barrels stand round its ship's hull, far apart: their bolts meet at the target, no nearer than
    /// `nearest_m`, and nothing of that ship is in their way.
    #[func]
    fn set_mount_meeting(&mut self, index: i64, nearest_m: f64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.meet_m = Some(nearest_m.max(1.0));
            m.body[1] = ck::ROUND_HULL;
        }
    }

    /// The bodies that move with mount `index` (of its ship's bodies: what tilts, and a housing that only turns, 0 without one):
    /// they never block that mount's own line of fire.
    #[func]
    fn set_mount_body(&mut self, index: i64, body: i64, housing: i64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.body = [body, housing];
        }
    }

    /// The angles every mount on an arc of ship `body` shows now, in mount order: `[azimuth, elevation, ...]` (rad), for the
    /// models drawn on them.
    #[func]
    fn arc_poses(&self, body: i64) -> PackedFloat64Array {
        let mut out = PackedFloat64Array::new();
        for m in self.mounts.iter().filter(|m| m.owner == body && m.arc.is_some()) {
            out.push(m.azimuth);
            out.push(m.elevation);
        }
        out
    }

    /// Mount `index` is locked ahead and its shots cross on the ship's middle line at its target's range
    /// (`crossing_kernels`), no nearer than `nearest_m` ahead of the ship's origin; its barrels stand `apart_m` from one another.
    #[func]
    fn set_mount_crossing(&mut self, index: i64, nearest_m: f64, apart_m: f64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.set_crossing(nearest_m, apart_m);
        }
    }

    /// Mount `index`'s crossing shots turn up and down too, so they meet on the bow's own line.
    #[func]
    fn set_mount_crossing_at_point(&mut self, index: i64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.cross_at_point();
        }
    }

    /// Mount `index` fires only on its ship's pilot's trigger, in weapon mode `mode`; 0: by itself.
    #[func]
    fn set_mount_trigger(&mut self, index: i64, mode: i64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.trigger = OnTrigger::in_mode(mode);
        }
    }

    /// Ship `body`'s pilot holds the trigger in weapon mode `mode` (0: lets go) with body `target` selected (0: none), and
    /// the part picked there at `part` in its frame (zero: its middle).
    #[func]
    fn pull_trigger(&mut self, body: i64, mode: i64, target: i64, part: Vector3) {
        for t in self.mounts.iter_mut().filter(|m| m.owner == body).filter_map(|m| m.trigger.as_mut()) {
            t.pull(mode, target, [part.x, part.y, part.z]);
        }
    }

    /// Whether the guns that aim by themselves on ship `body`'s trigger in weapon mode `mode` have the selected target inside their
    /// cone: 1 one has, 0 none has, -1 there is no such gun or nothing selected.
    #[func]
    fn trigger_bears(&self, body: i64, mode: i64) -> i64 {
        let aims = self.mounts.iter().filter(|m| m.owner == body && m.works && m.aims_on_trigger());
        aims.filter_map(|m| m.trigger.filter(|t| i64::from(t.mode) == mode && m.target != 0)).map(|t| i64::from(t.bears)).max().unwrap_or(-1)
    }

    /// Where the shots on ship `body`'s trigger in weapon mode `mode` cross: how far ahead of it their lines close on, m, and how far they
    /// have closed from parallel, 0 to 1. Both 0: parallel, or none of them crosses.
    #[func]
    fn trigger_crossing(&self, body: i64, mode: i64) -> Vector2 {
        let on = |b: &&Mount| b.owner == body && b.works && b.trigger.is_some_and(|t| i64::from(t.mode) == mode);
        let guns = self.mounts.iter().any(|m| on(&m) && !m.spec.launcher);
        let far = self.owners.iter().find(|o| guns && o.body == body).map_or((0.0, 0.0), |o| o.pilots.sight());
        Vector2::new(far.0 as f32, far.1 as f32)
    }

    /// The lines ship `body`'s crossing guns fire down now for a target `target` (0: none, so parallel; on a pilot's
    /// trigger: the pilot's own), in mount order: each barrel's muzzle and its way (unit), World. Empty when the ship is not in the rows.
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
        let world = GunWorld {
            rows: &guard.rows,
            hull_rows: &guard.sweep_rows,
            owner_rows: &[],
            relations: &self.relations,
            row_of,
            rest: guard.frame_rest().velocity,
            tier_targets: true,
        };
        let j = (target != 0).then(|| (world.row_of)(target)).flatten();
        for (m, c) in self.mounts.iter().filter(|m| m.owner == body).filter_map(|m| m.crossing.as_ref().map(|c| (m, c))) {
            let (basis, origin) = (&guard.rows.bases[r], guard.rows.positions[r]);
            let range_m = j.filter(|_| m.trigger.is_none()).map(|j| ck::crossing_range(m, c, &world, r, j));
            for k in 0..m.spec.barrels.max(1) {
                let (start, way) = match self.owners.iter().find(|o| m.trigger.is_some() && o.body == body) {
                    Some(owner) => {
                        let muzzle = c.muzzle(m.tip(), k, m.spec.barrels);
                        (add(origin, xform(basis, muzzle)), normalized(xform(basis, ck::piloted::way(m, owner, &world, r, muzzle))))
                    }
                    None => m.crossing_line(c, basis, origin, range_m, k),
                };
                out.push(start);
                out.push(way);
            }
        }
        out
    }

    /// Whether mount `index` works, and its ship's rate of fire (0 to 1).
    #[func]
    fn set_works(&mut self, index: i64, works: bool, rate: f64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.works = works;
            m.rate = if rate.is_finite() { rate.clamp(0.0, 1.0) } else { 0.0 };
        }
    }

    /// The target ship `body`'s brain gives its anti-capital and dual mounts (0: they pick their own).
    #[func]
    fn set_order(&mut self, body: i64, target: i64) {
        self.set_order_at(body, target, Vector3::ZERO, false, false);
    }

    /// `set_order` with the point the heavy weapons aim at on the target, in its frame, when `has_aim` (M10-T16: a subsystem), and
    /// whether the ship was `ordered` onto it (its spreading heavy guns take it then) or its brain picked it.
    #[func]
    fn set_order_at(&mut self, body: i64, target: i64, aim: Vector3, has_aim: bool, ordered: bool) {
        if let Some(o) = self.owners.iter_mut().find(|w| w.body == body) {
            ck::take_order(o, &mut self.mounts, target, has_aim.then_some(aim), ordered);
        }
    }

    /// What ship `body`'s pilot orders the guns and launchers that fire by themselves (`on_trigger::FireOrder`; all false: at
    /// will). Never its interceptors, nor what is on the trigger.
    #[func]
    fn set_fire_order(&mut self, body: i64, cease: bool, on_target: bool, on_part: bool) {
        let Some(o) = self.owners.iter_mut().find(|w| w.body == body) else {
            return;
        };
        let let_go = o.fire.on_part && !on_part;
        o.fire = FireOrder { cease, on_target, on_part };
        if let_go {
            // They pick again at once, or they would go on aiming at a part no longer picked.
            for m in self.mounts.iter_mut().filter(|m| m.owner == body && m.trigger.is_none() && m.spec.role != ck::ROLE_PD) {
                m.target = 0;
                m.pick_wait = 0;
            }
        }
    }

    /// Ship `body`'s guns and launchers that fire by themselves and its interceptors: `[guns, of those working, of those holding a
    /// target, holding the ship's ordered one, interceptors, of those working]` (readouts).
    #[func]
    fn standing(&self, body: i64) -> PackedInt64Array {
        let order = self.owners.iter().find(|w| w.body == body).map_or(0, |o| o.order);
        let (mut guns, mut guards) = (Standing::default(), Standing::default());
        for m in self.mounts.iter().filter(|m| m.owner == body && m.trigger.is_none() && m.house.is_none() && !m.away) {
            let of = if m.spec.role == ck::ROLE_PD { &mut guards } else { &mut guns };
            of.count(m.works, m.target, order);
        }
        PackedInt64Array::from(&[guns.all, guns.working, guns.engaged, guns.on_order, guards.all, guards.working][..])
    }

    /// How long ship `body`'s guns and launchers held for a friend in their line: `[ticks held, ticks with something to fire at, the
    /// longest hold]` over all its mounts (readouts).
    #[func]
    fn friend_waits(&self, body: i64) -> PackedInt64Array {
        PackedInt64Array::from(crate::friend_lane::sum(self.mounts.iter().filter(|m| m.owner == body).map(|m| &m.wait)).as_slice())
    }

    /// Ship `body`'s mounts ready at once and looking for a target now (the console's test shot). How many it has.
    #[func]
    fn ready_now(&mut self, body: i64) -> i64 {
        let mut n = 0;
        for m in self.mounts.iter_mut().filter(|m| m.owner == body) {
            m.load();
            m.burst_fired = 0;
            m.pick_wait = 0;
            m.target = 0;
            n += 1;
        }
        n
    }

    #[func]
    fn count(&self) -> i64 {
        self.mounts.len() as i64
    }

    /// Missiles and torpedoes in flight now.
    #[func]
    fn missile_count(&self) -> i64 {
        self.missiles.len() as i64
    }

    /// The warhead of bolt `bolt_id` when it is one of these missiles (`capital_gun_kernels::WARHEAD_*`), else 0.
    #[func]
    fn warhead_of(&self, bolt_id: i64) -> i64 {
        self.missiles.iter().find(|m| m.bolt == bolt_id).map_or(0, |m| i64::from(m.warhead))
    }

    /// Mount `index`'s state: `[target body, azimuth, elevation (rad), ready at (s), shots, works, rate]`; empty when none.
    #[func]
    fn state(&self, index: i64) -> VarArray {
        let mut out = VarArray::new();
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get(i)) {
            out.push(&m.target.to_variant());
            out.push(&m.azimuth.to_variant());
            out.push(&m.elevation.to_variant());
            out.push(&m.ready_at.to_variant());
            out.push(&m.shots.to_variant());
            out.push(&m.works.to_variant());
            out.push(&m.rate.to_variant());
        }
        out
    }

    /// `[bolts fired, missiles launched, shots the own hull blocked, picks that found a target, candidates the own hull hid]` so
    /// far (readouts).
    #[func]
    fn readouts(&self) -> PackedInt64Array {
        PackedInt64Array::from(
            &[self.bolts_total, self.missiles_total, self.tally.blocked, self.tally.picks, self.tally.hidden][..],
        )
    }

    /// The interceptors' counts since the rows were made: `[pulses fired, pulses that met a shot, bolts down, heavy bolts down,
    /// missiles down, torpedoes down, pulses in flight]` (readouts).
    #[func]
    fn intercept_readouts(&self) -> PackedInt64Array {
        let t = &self.guards.tally;
        PackedInt64Array::from(
            &[t.pulses, t.met, t.down[0], t.down[1], t.down[2], t.down[3], self.guards.book.pulses.len() as i64][..],
        )
    }

    /// Ship `body`'s share: `[hostile shots its batteries saw headed for its own hull, of those shot down]`.
    #[func]
    fn intercept_share(&self, body: i64) -> PackedInt64Array {
        let (seen, down) = self.guards.share_of(body);
        PackedInt64Array::from(&[seen, down][..])
    }

    /// Wall-clock microseconds of the last step, and of its kernels alone (readouts, never gameplay).
    #[func]
    fn last_us(&self) -> f64 {
        self.last_us
    }

    #[func]
    fn kernel_us(&self) -> f64 {
        self.kernel_us
    }

    /// A hash of every mount's aim, target, gate and shots and of the missiles in flight, for comparing runs byte for byte
    /// (targets by their rows, which a seeded run lays out alike, not by instance ids).
    #[func]
    fn digest(&self) -> i64 {
        let mut h = Digest::default();
        let mut word = |w: u64| h.word(w);
        let row = |id: i64| self.core.as_ref().map_or(-1, |c| c.bind().row_of_id(id));
        for m in &self.mounts {
            word(m.azimuth.to_bits());
            word(m.elevation.to_bits());
            word(row(m.target) as u64);
            for c in [m.aim_local.x, m.aim_local.y, m.aim_local.z] {
                word(u64::from(c.to_bits()));
            }
            word(m.ready_at.to_bits());
            word(m.shots as u64);
            word(m.battery.next as u64);
            if let Some(f) = &m.fold {
                word(f.up.to_bits());
            }
            if m.takes_turns {
                word(m.turn_at.to_bits());
            }
        }
        let t = &self.guards.tally;
        for w in [t.pulses, t.met, t.down[0], t.down[1], t.down[2], t.down[3]] {
            word(w as u64);
        }
        for missile in &self.missiles {
            word(u64::from(missile.mount));
            word(row(missile.target) as u64);
        }
        self.bay.words(&mut word);
        h.0 as i64
    }

    /// Lands the last step's far hits from `start` on the damage store in one batch (M10-T85) at sim time `now_s`, with the friendly
    /// fire setting and god mode as they are: `LandingBatch::land`'s answer.
    #[func]
    fn land_far(&mut self, start: i64, now_s: f64, friendly_fire: bool, god_mode: bool) -> VarArray {
        let started = std::time::Instant::now();
        let (Some(mut core), Some(mut store)) = (self.core.clone(), self.store.clone()) else {
            return VarArray::new();
        };
        let start = usize::try_from(start).unwrap_or(0).min(self.far_hits.len());
        self.gather(&core, &store, start);
        let ctx = Ctx { blast: false, friendly_fire, god_mode, relations: &self.relations };
        let out = self.landing.land(&mut core, &mut store, start, now_s, &ctx);
        self.landing.us += started.elapsed().as_secs_f64() * 1e6;
        out
    }

    /// Far hit `index` of the last step, for a kill or a hit the batch leaves to GDScript: `[mount, hull (Damageable), body,
    /// point, surface volume, damage, shooter body]`; empty when none.
    #[func]
    fn far_hit(&self, index: i64) -> VarArray {
        let mut out = VarArray::new();
        if let Some(h) = usize::try_from(index).ok().and_then(|i| self.far_hits.get(i)) {
            out.push(&i64::from(h.mount).to_variant());
            out.push(&h.hull.to_variant());
            out.push(&h.body.to_variant());
            out.push(&h.point.to_variant());
            out.push(&i64::from(h.volume).to_variant());
            out.push(&h.damage.to_variant());
            out.push(&h.shooter.to_variant());
        }
        out
    }

    /// The far fire's counts since the rows were made: `[ships' rolls, bolts rolled, rounds launched, hits, rounds shot down,
    /// bolts shot down, rounds lost (target gone or missed), rounds in flight]` (readouts).
    #[func]
    fn far_readouts(&self) -> PackedInt64Array {
        let t = &self.far.tally;
        PackedInt64Array::from(
            &[t.rolls, t.bolts, t.rounds, t.hits, t.rounds_down, t.bolts_down, t.rounds_lost, self.far.rounds.len() as i64][..],
        )
    }

    /// Loses the far rounds on their way to body `target`, which went back to its pool.
    #[func]
    fn lose_far_rounds_at(&mut self, target: i64) {
        self.far.lose_rounds_at(target);
    }

    /// Wall-clock microseconds of the last step's far rolls, and of its far landings so far (readouts, never gameplay).
    #[func]
    fn far_us(&self) -> f64 {
        self.far_us
    }

    #[func]
    fn far_land_us(&self) -> f64 {
        self.landing.us
    }

    /// Keeps every far hit the batch lands (tests), or stops and clears.
    #[func]
    fn set_far_log(&mut self, on: bool) {
        self.landing.log.switch(on);
    }

    /// The far hits landed since `set_far_log`: `[Damageables, bodies, shooters, damage, points removed, points]`.
    #[func]
    fn far_log(&self) -> VarArray {
        self.landing.log.columns()
    }

    /// One tick at sim time `now_s` (from `SimCore.step_now`, after the sync and before the bolts move): the interceptors' pulses
    /// meet what their last move touched, the batteries fire at what comes at their ships and friends, the missiles in flight
    /// are steered, then every gun aims and fires; each pulse and shot an owned bolt row (a missile's of the missile kind, a
    /// pulse's of the interceptor kind). Returns `[shots' mounts, their starts, their bolt ids, whether each is a missile
    /// (bytes), the body each was fired at, pulses' mounts, their starts, their barrels, meetings' mounts (-1 gone), the shots'
    /// ids, where they met, the shots' colours, whether each went down (bytes), what each was (`capital_intercepts::SHOT_*`)]`.
    #[func]
    fn step(&mut self, now_s: f64, delta: f64) -> VarArray {
        let started = std::time::Instant::now();
        self.shots.clear();
        self.steers.clear();
        self.pulse_shots.clear();
        let mut out = VarArray::new();
        let Some(mut core) = self.core.clone() else {
            return out;
        };
        self.relations = Arc::clone(&core.bind().relations);
        let live = delta.is_finite() && delta > 0.0;
        // Each bolt's shooter's row, for what the guarding ship perceives of it (Q55): only while there are batteries.
        let guarding = !self.guards.book.pulses.is_empty() || self.mounts.iter().any(|m| m.spec.role == ck::ROLE_PD);
        self.shooter_rows.clear();
        if guarding {
            let c = core.bind();
            self.shooter_rows.extend(c.bolts.shooters.iter().map(|&b| i32::try_from(c.row_for_kernel(b)).unwrap_or(-1)));
        }
        let kernel_started = std::time::Instant::now();
        if live && guarding {
            let mut c = core.bind_mut();
            let c = &mut *c;
            self.guards.meet(
                &self.mounts,
                &mut c.bolts,
                &c.rows,
                &self.shooter_rows,
                &self.relations,
                &self.missiles,
                &mut self.mets,
            );
        } else {
            self.mets.clear();
        }
        let guard = core.bind();
        self.owner_rows.clear();
        let rows = &guard.rows;
        // A ship fires from a live rigid body in play, not from a tier row (the far fire is the tier's); a station from where it lies,
        // against the sides that attacked it.
        self.owner_rows.extend(self.owners.iter_mut().map(|o| {
            let row = guard.row_for_kernel(o.body);
            o.free = guard.station_free_sides(row);
            keep_clear::close_taken(&o.berths, rows, usize::try_from(row).unwrap_or(usize::MAX), guard.anchored_velocity(), o.free.as_deref(), &mut o.clear);
            let fires = if o.free.is_some() { crate::grid_kernels::firing_row(rows, row) } else { crate::turret_kernels::firing_row(rows, row) };
            fires.map_or(-1, |r| r as i32)
        }));
        let world = GunWorld {
            rows,
            hull_rows: &guard.sweep_rows,
            owner_rows: &self.owner_rows,
            relations: &self.relations,
            row_of: |id: i64| usize::try_from(guard.row_for_kernel(id)).ok(),
            rest: guard.frame_rest().velocity,
            tier_targets: true,
        };
        let tick = guard.clock_tick();
        self.scratch.lane.begin(self.friendly_fire);
        if live {
            if guarding {
                let view = GuardView { relations: &self.relations, shooter_rows: &self.shooter_rows };
                self.guards.step(
                    &mut self.mounts,
                    &self.owners,
                    &self.owner_of,
                    &world,
                    &view,
                    &guard.bolts,
                    &self.missiles,
                    now_s,
                    delta,
                    tick,
                    &mut self.pulse_shots,
                );
            }
            turret_fold::step(&mut self.mounts, &self.owners, &self.owner_of, &world, delta);
            gun_house::step(&mut self.mounts, &self.owners, &self.owner_of, &world, delta);
            ck::steer_missiles(&mut self.missiles, &guard.bolts, &self.owners, &world, delta, &mut self.steers);
            ck::step(
                &mut self.mounts,
                &mut self.owners,
                &self.owner_of,
                &world,
                now_s,
                delta,
                tick,
                &mut self.shots,
                &mut self.scratch,
                &mut self.tally,
            );
            self.bay.step(&guard, &world, now_s, &mut self.scratch.lane);
        } else {
            self.bay.rest();
        }
        self.kernel_us = kernel_started.elapsed().as_secs_f64() * 1e6;
        // The far ships (M10-T85): live tier rows only; a hulk or a disabled ship fires nothing.
        let far_started = std::time::Instant::now();
        self.far_hits.clear();
        self.far_shots.clear();
        self.landing.us = 0.0;
        self.far_rows.clear();
        self.far_rows.extend(self.owners.iter().map(|o| {
            let r = guard.row_for_kernel(o.body);
            match usize::try_from(r) {
                Ok(i) if i < rows.flags.len() && rows.flags[i] & FLAG_TIER != 0 && rows.flags[i] & (FLAG_HULK | FLAG_DISABLED) == 0 => {
                    i as i32
                }
                _ => -1,
            }
        }));
        if live && (self.far_rows.iter().any(|&r| r >= 0) || !self.far.rounds.is_empty()) {
            let far_world = GunWorld {
                rows,
                hull_rows: &guard.sweep_rows,
                owner_rows: &self.far_rows,
                relations: &self.relations,
                row_of: |id: i64| usize::try_from(guard.row_for_kernel(id)).ok(),
                rest: guard.frame_rest().velocity,
                tier_targets: true,
            };
            let clock = Clock {
                now_s,
                tick,
                ticks_per_s: (1.0 / delta).round().max(1.0) as i64,
                seed: guard.tier_seed,
            };
            gun_house::step(&mut self.mounts, &self.owners, &self.owner_of, &far_world, delta);
            self.scratch.lane.begin(false); // a far ship's rolls land on their target alone
            cf::step(
                &mut self.far,
                &mut self.mounts,
                &mut self.owners,
                &self.owner_of,
                &far_world,
                &clock,
                &self.warheads,
                &mut self.scratch,
                &mut self.tally,
                &mut self.far_hits,
                &mut self.far_shots,
            );
        }
        self.far_us = far_started.elapsed().as_secs_f64() * 1e6;
        let faction_of = |mount: u32| {
            let o = self.owner_of[mount as usize] as usize;
            usize::try_from(self.owner_rows[o]).map_or(0, |r| rows.faction_ix[r])
        };
        let factions: Vec<u32> = self.shots.iter().map(|s| faction_of(s.mount)).collect();
        let pulse_factions: Vec<u32> = self.pulse_shots.iter().map(|s| faction_of(s.mount)).collect();
        let rest = guard.frame_rest().velocity;
        drop(guard);
        let mut c = core.bind_mut();
        for &(i, v) in &self.steers {
            if i < c.bolts.owned {
                c.bolts.velocities[i] = v;
            }
        }
        let np = self.pulse_shots.len();
        let mut pulse_mounts = Vec::with_capacity(np);
        let mut pulse_starts = Vec::with_capacity(np);
        let mut pulse_barrels = Vec::with_capacity(np);
        for (k, p) in self.pulse_shots.iter().enumerate() {
            let m = &self.mounts[p.mount as usize];
            let spec = m.spec;
            let id = c.add_owned_bolt(
                p.start,
                p.velocity,
                pulse_factions[k],
                m.owner,
                KIND_INTERCEPT,
                spec.hit_radius_m,
                0.0,
                spec.color,
                spec.look,
                now_s + spec.lifetime_s,
            );
            self.guards.note_pulse(id, p.mount_id, p.target, p.meet_at);
            pulse_mounts.push(p.mount as i32);
            pulse_starts.push(p.start);
            pulse_barrels.push(i32::from(p.barrel));
        }
        let n = self.shots.len();
        let mut mounts = Vec::with_capacity(n);
        let mut starts = Vec::with_capacity(n);
        let mut ids = Vec::with_capacity(n);
        let mut missile = Vec::with_capacity(n);
        let mut targets = Vec::with_capacity(n);
        for (k, s) in self.shots.iter().enumerate() {
            let m = &self.mounts[s.mount as usize];
            let spec = m.spec;
            let id = c.add_owned_bolt(
                s.start,
                s.velocity,
                factions[k],
                m.owner,
                if spec.launcher { KIND_MISSILE } else { KIND_BOLT },
                spec.hit_radius_m,
                spec.damage,
                spec.color,
                spec.look,
                now_s + spec.lifetime_s,
            );
            c.bolts.set_newest_owned_hits(spec.toughness);
            if spec.launcher {
                let owner_row = self.owner_rows[self.owner_of[s.mount as usize] as usize];
                let (leaving, speeding) = usize::try_from(owner_row).map_or((None, None), |r| ck::leaving(m, &c.rows, r, rest));
                self.missiles.push(Missile {
                    bolt: id,
                    target: s.target,
                    mount: s.mount,
                    nav_gain: spec.nav_gain,
                    turn_rad_s: spec.turn_rad_s,
                    warhead: spec.warhead,
                    leaving,
                    speeding,
                });
                self.missiles_total += 1;
            } else {
                self.bolts_total += 1;
            }
            mounts.push(s.mount as i32);
            starts.push(s.start);
            ids.push(id);
            missile.push(u8::from(spec.launcher));
            targets.push(s.target);
        }
        self.missiles_total += self.bay.launch(&mut c, &mut self.missiles, now_s, rest);
        ck::publish_thrust(&self.missiles, &mut c.bolts, rest);
        drop(c);
        out.push(&PackedInt32Array::from(mounts.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(starts.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(ids.as_slice()).to_variant());
        out.push(&PackedByteArray::from(missile.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(targets.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(pulse_mounts.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(pulse_starts.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(pulse_barrels.as_slice()).to_variant());
        let mets = &self.mets;
        let met_mounts: Vec<i32> = mets.iter().map(|m| m.mount).collect();
        let met_ids: Vec<i64> = mets.iter().map(|m| m.shot).collect();
        let met_points: Vec<Vector3> = mets.iter().map(|m| m.at).collect();
        let met_colors: Vec<Color> = mets.iter().map(|m| Color::from_rgba(m.color[0], m.color[1], m.color[2], m.color[3])).collect();
        let met_down: Vec<u8> = mets.iter().map(|m| u8::from(m.downed)).collect();
        let met_kinds: Vec<u8> = mets.iter().map(|m| m.kind).collect();
        out.push(&PackedInt32Array::from(met_mounts.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(met_ids.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(met_points.as_slice()).to_variant());
        out.push(&PackedColorArray::from(met_colors.as_slice()).to_variant());
        out.push(&PackedByteArray::from(met_down.as_slice()).to_variant());
        out.push(&PackedByteArray::from(met_kinds.as_slice()).to_variant());
        let far_mounts: Vec<i32> = self.far_shots.iter().map(|f| f.mount as i32).collect();
        let far_targets: Vec<i64> = self.far_shots.iter().map(|f| f.target).collect();
        out.push(&PackedInt32Array::from(far_mounts.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(far_targets.as_slice()).to_variant());
        out.push(&(self.far_hits.len() as i64).to_variant());
        self.bay.report(&mut out);
        self.last_us = started.elapsed().as_secs_f64() * 1e6;
        out
    }
}

impl ScsCapitalGuns {
    // The far hits from `start` as the batch takes them: each one's target, shooter and their factions, the shooter's disguise,
    // and the point in the hit body's frame (from its row, which a far body has instead of a node in play).
    fn gather(&mut self, core: &Gd<ScsSimCore>, store: &Gd<ScsDamageStore>, start: usize) {
        self.landing.hits.clear();
        let core = core.bind();
        let store = store.bind();
        let index_of: HashMap<&StringName, u32> = core.factions.iter().enumerate().map(|(i, f)| (f, i as u32)).collect();
        for h in &self.far_hits[start..] {
            let shooter_faction = usize::try_from(core.row_of_id(h.shooter))
                .ok()
                .and_then(|r| core.rows.faction_ix.get(r).copied())
                .unwrap_or(u32::MAX);
            self.landing.hits.push(LandHit {
                target: h.hull,
                body: h.body,
                shooter: h.shooter,
                shooter_faction,
                target_faction: store.target_factions.get(&h.hull).and_then(|f| index_of.get(f)).copied(),
                disguise: core.disguised.get(&h.shooter).copied(),
                damage: h.damage,
                point: h.point,
                volume: h.volume,
                local: Some(h.local),
                whole: false,
            });
        }
    }
}
