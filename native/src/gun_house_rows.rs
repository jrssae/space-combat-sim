// The shell of `gun_house`: what GDScript tells the rows of a housing that turns with several weapons on it, or two guns.
use godot::prelude::*;

use crate::capital_gun_arcs as arcs;
use crate::capital_gun_rows::ScsCapitalGuns;
use crate::gun_house::{House, Perch};

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// Mount `index`, on an arc, is a housing without a weapon of its own: it turns at `turn_dps` and tilts at `lift_dps` about `trunnion`,
    /// and its beams leave at `muzzles` in the frame that tilts, in the order `fold_lines` and `lead_folds` name them.
    #[func]
    fn set_mount_house(&mut self, index: i64, trunnion: Vector3, muzzles: PackedVector3Array, turn_dps: f64, lift_dps: f64) {
        let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)).filter(|m| m.arc.is_some()) else {
            godot_error!("ScsCapitalGuns.set_mount_house: mount {index} has no arc");
            return;
        };
        m.battery.trunnion = trunnion;
        (m.spec.traverse_rad_s, m.spec.elevation_rad_s) = (turn_dps.max(0.0).to_radians(), lift_dps.max(0.0).to_radians());
        m.house = Some(House::new(muzzles.as_slice()));
    }

    /// Launcher `index` rides on housing `house` of its ship: its rounds lie at `cells` in the frame that tilts, in the order they leave,
    /// and point along `way` there.
    #[func]
    fn set_mount_perch(&mut self, index: i64, house: i64, cells: PackedVector3Array, way: Vector3) {
        let there = usize::try_from(house).ok().and_then(|h| self.mounts.get(h)).is_some_and(|h| h.house.is_some());
        match usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)).filter(|_| there && !cells.is_empty()) {
            Some(m) => m.perch = Some(Perch { house: (house - index) as isize, cells: cells.as_slice().to_vec(), way }),
            None => {
                godot_error!("ScsCapitalGuns.set_mount_perch: mount {index} has no housing {house} or no cells");
            }
        }
    }

    /// Mounts `index` and `leader`, both with an arc, stand in one housing, which is the leader's (`housemates`).
    #[func]
    fn set_mount_housing(&mut self, index: i64, leader: i64) {
        let (Some(i), Some(k)) = (usize::try_from(index).ok(), usize::try_from(leader).ok()) else {
            return;
        };
        for (own, mate) in [(i, (k, false)), (k, (i, true))] {
            if let Some(arc) = self.mounts.get_mut(own).and_then(|m| m.arc.as_mut()) {
                arc.mate = Some(mate);
            }
        }
    }

    /// The shots of mount `index`'s barrels, which stand side by side, meet at its target.
    #[func]
    fn set_mount_barrels_meet(&mut self, index: i64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.meet_m = Some(1.0);
        }
    }

    /// How far mount `index` is off its rest, deg (tests and the console).
    #[func]
    fn off_rest_deg(&self, index: i64) -> f64 {
        let on = usize::try_from(index).ok().and_then(|i| self.mounts.get(i));
        on.and_then(|m| m.arc.map(|a| arcs::between((m.azimuth, m.elevation), (a.rest, a.rest_tilt)).to_degrees())).unwrap_or(0.0)
    }
}
