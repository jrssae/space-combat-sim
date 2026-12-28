//! An armed freighter's turrets hold a shot that would meet a friend or anybody they have no quarrel with, a civilian of no side
//! too: the warships' rule (`friend_lane`). A turret that holds stays on its attacker and fires on the first clear tick; one its pilot
//! has on the trigger never asks.
use godot::prelude::*;

use crate::friend_lane::{Asker, FriendLane, PAST_M, Sides};
use crate::sim_core::ScsSimCore;
use crate::turret_kernels::Gun;

/// What the turrets keep for it: the check, and the ticks a shot was held.
#[derive(Default)]
pub(super) struct Friends {
    lane: FriendLane,
    friendly_fire: bool,
    waits: i64,
}

impl Friends {
    pub fn begin(&mut self) {
        self.lane.begin(self.friendly_fire);
    }
}

impl ScsSimCore {
    /// Whether the turret of the ship on row `own` must hold its shot at row `target`, `range_m` away: somebody it spares would meet
    /// one of `bolts`, all leaving `start` (World velocities).
    pub(super) fn turret_waits(&mut self, own: usize, target: usize, range_m: f64, start: Vector3, bolts: &[Vector3], gun: &Gun) -> bool {
        let rest = self.frame_rest().velocity;
        let friends = &mut self.turrets.friends;
        if !friends.lane.on() {
            return false;
        }
        let rows = &self.rows;
        let sides = Sides { rows, hull_rows: &self.sweep_rows, relations: &self.turrets.relations, rest };
        let mut bodies = vec![rows.body_ids[own]];
        bodies.extend(rows.carried.iter().filter(|c| c.1 as usize == own).map(|c| rows.body_ids[c.0 as usize]));
        let by = Asker { faction: rows.faction_ix[own], own: &bodies, target: Some(target) };
        let flight_s = ((range_m + PAST_M) / gun.muzzle_speed).min(gun.lifetime_s);
        let waits = bolts.iter().any(|&bolt| friends.lane.meets(&sides, &by, start, bolt, flight_s, gun.hit_radius));
        friends.waits += i64::from(waits);
        waits
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// Whether bolts hurt friends (`settings.friendly_fire`): with it off no turret holds a shot.
    #[func]
    fn set_turret_friendly_fire(&mut self, on: bool) {
        self.turrets.friends.friendly_fire = on;
    }

    /// Ticks the ships' turrets held a shot for somebody in its line (a readout).
    #[func]
    fn turret_friend_waits(&self) -> i64 {
        self.turrets.friends.waits
    }
}
