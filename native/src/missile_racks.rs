// The core's shell around the fighters' missile racks (`capital_gun_kernels::racks`): GDScript registers a ship's racks when it is
// built, hands over the pilot's trigger and fills them again; `ScsCapitalGuns.step` runs them right after the capitals' launchers,
// so a fighter's round is one more guided missile of the same list and the same bolt rows.
use godot::prelude::*;

use crate::capital_gun_kernels::racks::{self, Beat, Rack};
use crate::capital_gun_kernels::{self as ck, GunSpec, GunWorld, Missile, NO_MOUNT, Shot};
use crate::capital_gun_rows::{SPEC_LEN, ScsCapitalGuns};
use crate::friend_lane::FriendLane;
use crate::grid_kernels::KIND_MISSILE;
use crate::sim_core::ScsSimCore;

/// A weapon's `SPEC_LEN` numbers (`CapitalGunMounts.packed`) and its bolts' color as the kernels read them.
pub(crate) fn spec_of(s: &[f64], color: Color) -> GunSpec {
    GunSpec {
        launcher: s[0] != 0.0,
        role: (s[1] as i64).clamp(0, i64::from(ck::ROLE_PD)) as u8,
        damage: s[2],
        barrels: s[3].max(1.0) as u32,
        burst_shots: s[4].max(1.0) as u32,
        burst_spacing_s: s[5].max(0.0),
        cycle_s: s[6].max(1e-3),
        speed_mps: s[7].max(1.0),
        range_m: s[8].max(0.0),
        lifetime_s: s[9].max(1e-3),
        hit_radius_m: s[10].max(0.0),
        spread_rad: s[11].max(0.0).to_radians(),
        traverse_rad_s: s[12].max(0.0).to_radians(),
        elevation_rad_s: s[13].max(0.0).to_radians(),
        nav_gain: s[14],
        turn_rad_s: s[15].max(0.0),
        warhead: match s[16] as i64 {
            1 => ck::WARHEAD_MISSILE,
            2 => ck::WARHEAD_TORPEDO,
            _ => ck::WARHEAD_NONE,
        },
        color: [color.r, color.g, color.b, color.a],
        look: (s[17] as i64).clamp(0, 255) as u8,
        toughness: (s[18] as i64).clamp(1, 255) as u8,
        speed_up: (s[20] > 0.0).then(|| ck::SpeedUp { from_mps: s[19].max(1.0), over_s: s[20], turn_rad_s: s[21].max(0.0) }),
    }
}

/// Every rack in play, and what they did this tick.
#[derive(Default)]
pub(crate) struct RackBay {
    racks: Vec<Rack>,
    joined: i64,
    rows_of: Vec<Option<usize>>,
    wanted: Vec<Option<usize>>,
    shots: Vec<Shot>,
}

impl RackBay {
    fn of(&mut self, body: i64) -> Option<&mut Rack> {
        self.racks.iter_mut().find(|rack| rack.mount.owner == body)
    }

    /// No tick runs: nothing leaves.
    pub(crate) fn rest(&mut self) {
        self.shots.clear();
    }

    /// The racks' tick, on the same rows as the capitals' launchers. A brain's ship aims at the target of its last command.
    pub(crate) fn step<F: Fn(i64) -> Option<usize>>(&mut self, core: &ScsSimCore, world: &GunWorld<'_, F>, now_s: f64, lane: &mut FriendLane) {
        self.shots.clear();
        if self.racks.is_empty() {
            return;
        }
        self.rows_of.clear();
        self.wanted.clear();
        for rack in &self.racks {
            let body = rack.mount.owner;
            self.rows_of.push(crate::turret_kernels::firing_row(world.rows, core.row_for_kernel(body)));
            let target = core.row_commands.get(&body).map_or(0, |command| command.target);
            self.wanted.push(if target > 0 { usize::try_from(world.rows.row_of_id(target)).ok() } else { None });
        }
        let beat = Beat { now_s, tick: core.clock_tick(), seed: core.tier_seed };
        racks::step(&mut self.racks, &self.rows_of, &self.wanted, world, &core.bolts, beat, &mut self.shots, lane);
    }

    /// Adds this tick's rounds to the bolt rows and to the `missiles` in flight; how many.
    pub(crate) fn launch(&mut self, core: &mut ScsSimCore, missiles: &mut Vec<Missile>, now_s: f64, rest: Vector3) -> i64 {
        for s in &self.shots {
            let i = s.mount as usize;
            let Some(r) = self.rows_of[i] else {
                continue;
            };
            let rack = &mut self.racks[i];
            let spec = rack.mount.spec;
            let id = core.add_owned_bolt(
                s.start,
                s.velocity,
                core.rows.faction_ix[r],
                rack.mount.owner,
                KIND_MISSILE,
                spec.hit_radius_m,
                spec.damage,
                spec.color,
                spec.look,
                now_s + spec.lifetime_s,
            );
            core.bolts.set_newest_owned_hits(spec.toughness);
            rack.latest = id;
            let (leaving, speeding) = ck::leaving(&rack.mount, &core.rows, r, rest);
            missiles.push(Missile {
                bolt: id,
                target: s.target,
                mount: NO_MOUNT,
                nav_gain: spec.nav_gain,
                turn_rad_s: spec.turn_rad_s,
                warhead: spec.warhead,
                leaving,
                speeding,
            });
        }
        self.shots.len() as i64
    }

    /// Appends this tick's launches: their ships, where the rounds start, the bodies they fly at (0 none), how many each has left.
    pub(crate) fn report(&self, out: &mut VarArray) {
        let rack = |s: &Shot| &self.racks[s.mount as usize];
        let ships: Vec<i64> = self.shots.iter().map(|s| rack(s).mount.owner).collect();
        let starts: Vec<Vector3> = self.shots.iter().map(|s| s.start).collect();
        let targets: Vec<i64> = self.shots.iter().map(|s| s.target).collect();
        let left: Vec<i32> = self.shots.iter().map(|s| rack(s).left as i32).collect();
        out.push(&PackedInt64Array::from(ships.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(starts.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(targets.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(left.as_slice()).to_variant());
    }

    /// Feeds what the racks hold to a digest.
    pub(crate) fn words(&self, word: &mut impl FnMut(u64)) {
        for rack in &self.racks {
            word(rack.left as u64);
            word(rack.mount.ready_at.to_bits());
        }
    }
}

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// The racks of ship `body`: a round of `spec` (`SPEC_LEN` numbers and its bolt's color) at each of `stations` (ship frame, in the
    /// order they are fired). `by_itself`: its brain launches now and then. Replaces what it had; false when refused.
    #[func]
    fn add_rack(&mut self, body: i64, stations: PackedVector3Array, spec: PackedFloat64Array, color: Color, by_itself: bool) -> bool {
        let s = spec.as_slice();
        if s.len() != SPEC_LEN || s.iter().any(|x| !x.is_finite()) || stations.is_empty() {
            godot_error!("ScsCapitalGuns.add_rack: {} numbers (want {SPEC_LEN}, all finite), {} stations", s.len(), stations.len());
            return false;
        }
        let spec = spec_of(s, color);
        if !racks::carries(&spec) {
            godot_error!("ScsCapitalGuns.add_rack: ship {body}'s weapon is no missile");
            return false;
        }
        self.remove_rack(body);
        let bay = &mut self.bay;
        bay.racks.push(Rack::new(body, bay.joined, stations.as_slice(), spec, by_itself));
        bay.joined += 1;
        true
    }

    /// Ship `body`'s racks go; its rounds in flight fly on.
    #[func]
    fn remove_rack(&mut self, body: i64) {
        self.bay.racks.retain(|rack| rack.mount.owner != body);
    }

    /// Every station of ship `body` full again.
    #[func]
    fn refill_rack(&mut self, body: i64) {
        if let Some(rack) = self.bay.of(body) {
            rack.refill();
        }
    }

    /// The pilot of ship `body` pulls the trigger with body `target` selected (0 none): one round leaves in the next step, if one is
    /// ready.
    #[func]
    fn pull_rack(&mut self, body: i64, target: i64) {
        if let Some(rack) = self.bay.of(body) {
            rack.pulled = Some(target);
        }
    }

    /// Ship `body`'s brain launches by itself, or not (its pilot holds them).
    #[func]
    fn set_rack_by_itself(&mut self, body: i64, on: bool) {
        if let Some(rack) = self.bay.of(body) {
            rack.by_itself = on;
        }
    }

    /// `[rounds left, the sim time the next may leave]` of ship `body`; empty when it has no rack.
    #[func]
    fn rack_state(&self, body: i64) -> PackedFloat64Array {
        self.bay.racks.iter().find(|rack| rack.mount.owner == body).map_or_else(PackedFloat64Array::new, |rack| {
            PackedFloat64Array::from(&[rack.left as f64, rack.mount.ready_at][..])
        })
    }

    /// How many ships have racks.
    #[func]
    fn rack_count(&self) -> i64 {
        self.bay.racks.len() as i64
    }
}
