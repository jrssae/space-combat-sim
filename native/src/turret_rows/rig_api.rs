//! What the game tells the core of a deployable turret's rig (`turret_kernels::rig`) and reads back of it: how it stows, its
//! limits, its barrels and volleys, how tough its shots are, its charge, the one target a mount set aside may take, and the poses its model shows.
use godot::prelude::*;

use crate::grid_kernels::MOUNT_INTERCEPTOR;
use crate::intercept_kernels as ik;
use crate::sim_core::ScsSimCore;

#[godot_api(secondary)]
impl ScsSimCore {
    /// The interceptor pulses each shot of a gun takes, 1 until set. False for no gun in the slot.
    #[func]
    fn set_turret_toughness(&mut self, slot: i64, pulses: i64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        self.turrets.mounts.gun[s].toughness = pulses.clamp(1, 255) as u8;
        true
    }

    /// Lets a mount stow behind its doors: `deploy_s` from stowed to ready, the barrels parked at `park_elevation_deg` until the
    /// share `unpark_at` of the way out, and whether it starts out (`deployed`). A stowed mount neither picks nor fires.
    /// `deploy_s` 0 or less makes it a mount that never stows again. False for no mount.
    #[func]
    fn set_turret_deploy(&mut self, slot: i64, deploy_s: f64, park_elevation_deg: f64, unpark_at: f64, deployed: bool) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        let stamp = self.turrets.new_stamp();
        let m = &mut self.turrets.mounts;
        let rest = m.rest_elevation(s);
        let r = m.rig_mut(s);
        r.set_deploy(deploy_s, park_elevation_deg.to_radians(), unpark_at, deployed);
        let (stows, elevation) = (r.deploy_rate > 0.0, r.deploy_elevation(rest));
        if stows && !deployed {
            m.azimuth[s] = 0.0;
            m.elevation[s] = elevation;
            m.target[s] = 0;
            m.stamp[s] = stamp;
        }
        true
    }

    /// Calls a mount that stows out (`out`) or back in. One on its way in drops its target at once, turns back to its rest and
    /// folds away; a pick made for it before is dropped. False for a mount that does not stow.
    #[func]
    fn set_turret_deployed(&mut self, slot: i64, out: bool) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        let stamp = self.turrets.new_stamp();
        let m = &mut self.turrets.mounts;
        let Some(r) = m.rig[s].as_mut().filter(|r| r.deploy_rate > 0.0) else {
            return false;
        };
        if r.want != out {
            r.want = out;
            r.hold();
            m.target[s] = 0;
            m.stamp[s] = stamp;
        }
        true
    }

    /// Makes `lead` and `other` the two guns of one split twin: each aims and fires on its own, the second leaves the lead's
    /// target to it while another is in reach, and when both hold one target their shots come half an interval apart. The
    /// game keeps their casemate, doors and health as one. False when either is no mount or they are the same.
    #[func]
    fn set_turret_pair(&mut self, lead: i64, other: i64) -> bool {
        let (Some(a), Some(b)) = (self.mount_slot(lead), self.mount_slot(other)) else {
            return false;
        };
        self.turrets.mounts.pair(a, b)
    }

    /// How far a mount turns to each side of its rest and how high its barrels lift, degrees (180 and 90: no limit). The pick
    /// takes a target inside them first and the gun never fires outside them. False for no mount.
    #[func]
    fn set_turret_limits(&mut self, slot: i64, traverse_deg: f64, max_elevation_deg: f64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        let r = self.turrets.mounts.rig_mut(s);
        r.traverse = if traverse_deg >= 180.0 { f64::INFINITY } else { traverse_deg.max(0.0).to_radians() };
        r.max_elevation = max_elevation_deg.clamp(0.0, 90.0).to_radians();
        true
    }

    /// How high a mount's barrels rest above its base, degrees (0 to 90): a gun on a slope resting toward its body's zenith.
    /// The rest never lies below the arc's floor. A mount out with no target turns to it at once; one stowed comes out to it.
    /// Set before `set_turret_deploy`. False for no mount.
    #[func]
    fn set_turret_rest(&mut self, slot: i64, elevation_deg: f64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        let m = &mut self.turrets.mounts;
        m.rig_mut(s).rest_elevation = elevation_deg.clamp(0.0, 90.0).to_radians();
        if m.target[s] == 0 && m.ready(s) {
            m.azimuth[s] = 0.0;
            m.elevation[s] = m.rest_elevation(s);
        }
        true
    }

    /// A mount's rest direction (azimuth 0) in its body's frame, laid flat on its base: where a gun in a bay looks out. False
    /// for no mount or a direction along the base's axis.
    #[func]
    fn set_turret_forward(&mut self, slot: i64, forward: Vector3) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        self.turrets.mounts.set_forward(s, forward)
    }

    /// A gun's own barrels: each head's pivot in the mount's frame (the heads turn as one), the trunnion in a head's yaw frame
    /// and the muzzles in its pitch frame, in firing order, `volley` of them from each head at a time (metres, Godot axes, -z
    /// down the barrel). Each shot of the gun is then a volley of bolts from those muzzles, turned onto the lead. False for
    /// no gun in the slot.
    #[func]
    fn set_turret_barrels(&mut self, slot: i64, heads: PackedVector3Array, trunnion: Vector3, muzzles: PackedVector3Array, volley: i64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        if self.turrets.mounts.kind[s] == MOUNT_INTERCEPTOR {
            return false;
        }
        let r = self.turrets.mounts.rig_mut(s);
        r.volley = usize::try_from(volley).unwrap_or(1).max(1);
        r.set_barrels(heads.as_slice(), trunnion, muzzles.as_slice());
        true
    }

    /// How many of a battery's barrels fire together at the shot it chose (its pairs); 1 fires them one at a time. False for
    /// no battery in the slot.
    #[func]
    fn set_battery_volley(&mut self, slot: i64, volley: i64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        if self.turrets.mounts.kind[s] != MOUNT_INTERCEPTOR {
            return false;
        }
        self.turrets.mounts.rig_mut(s).volley = usize::try_from(volley).unwrap_or(1).clamp(1, ik::MAX_BARRELS);
        true
    }

    /// How long a mount charges before each shot, s (its lens glows): the charge begins that long before the gun is ready, so
    /// its cadence stays its own, and is dropped when its gate shuts. False for no mount.
    #[func]
    fn set_turret_charge(&mut self, slot: i64, charge_s: f64) -> bool {
        let Some(s) = self.mount_slot(slot) else {
            return false;
        };
        let r = self.turrets.mounts.rig_mut(s);
        r.charge_s = charge_s.max(0.0);
        r.hold();
        true
    }

    /// A mount's rig as it stands: `deploy` (0 stowed to 1 out), `want` (wanted out), `ready`, `stows`, `next` (the barrel next
    /// in turn), `volley`, `heads`, `muzzles`, `charge` (0 to 1 at `now_s`), `charge_s`, `traverse` and `max_elevation` (rad), and `partner` (a
    /// split twin's other gun, -1 for none). Empty for a mount without one.
    #[func]
    fn turret_rig(&self, slot: i64, now_s: f64) -> VarDictionary {
        let mut out = VarDictionary::new();
        let Some(r) = self.mount_slot(slot).and_then(|s| self.turrets.mounts.rig[s]) else {
            return out;
        };
        out.set("deploy", r.deploy);
        out.set("want", r.want);
        out.set("ready", r.ready());
        out.set("stows", r.deploy_rate > 0.0);
        out.set("next", r.next as i64);
        out.set("volley", r.volley as i64);
        out.set("heads", r.head_count as i64);
        out.set("muzzles", r.muzzle_count as i64);
        out.set("charge", r.charge(now_s));
        out.set("charge_s", r.charge_s);
        out.set("traverse", r.traverse);
        out.set("max_elevation", r.max_elevation);
        let s = self.mount_slot(slot).unwrap_or_default();
        out.set("partner", self.turrets.mounts.partner_of(s).map_or(-1, |p| p as i64));
        out
    }

    /// Every slot's pose at `now_s`, five numbers a slot: azimuth, elevation, the share deployed (1 for a mount that never
    /// stows), the charge under way (0 to 1) and the barrel that fires next (a battery's, or a gun's on each head). What the
    /// turrets' models show each frame.
    #[func]
    fn turret_poses(&self, now_s: f64) -> PackedFloat32Array {
        let m = &self.turrets.mounts;
        let mut out = Vec::with_capacity(m.taken.len() * 5);
        for s in 0..m.taken.len() {
            out.push(m.azimuth[s] as f32);
            out.push(m.elevation[s] as f32);
            out.push(m.rig[s].map_or(1.0, |r| r.deploy) as f32);
            out.push(m.rig[s].map_or(0.0, |r| r.charge(now_s)) as f32);
            let battery = self.turrets.batteries.get(s).copied().flatten();
            out.push(battery.map_or_else(|| m.rig[s].map_or(0, |r| r.next), |b| b.next) as f32);
        }
        PackedFloat32Array::from(out.as_slice())
    }

    /// Sets a mount aside (`aside`): it is put up to be looked at, and attackers are not shown it as a point to aim at
    /// (`grid_points`). It picks and fires as before.
    #[func]
    fn set_turret_aside(&mut self, slot: i64, aside: bool) {
        if let Some(s) = self.mount_slot(slot) {
            self.turrets.mounts.aside[s] = aside;
        }
    }

    /// Tells a mount the one thing it may shoot at (`Mounts::only`): a gun the body `id`, an interceptor the projectiles
    /// whose shooter is `id`; 0 gives it back to the grid's rules, a negative id lets it take nothing. It drops the target
    /// it holds.
    #[func]
    fn set_turret_only(&mut self, slot: i64, id: i64) {
        if let Some(s) = self.mount_slot(slot) {
            self.turrets.mounts.only[s] = id;
            self.turrets.mounts.target[s] = 0;
        }
    }
}
