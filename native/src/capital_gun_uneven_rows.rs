//! How a capital's mount keeps time with the others of its ship, as the engine sets it: unevenly (`capital_gun_kernels::rain` spreads the
//! shots), or in turn (`capital_gun_kernels::one_by_one`).

use godot::prelude::*;

use crate::capital_gun_kernels::Rain;
use crate::capital_gun_rows::ScsCapitalGuns;

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// Mount `index` fires unevenly: each shot up to `share` (0 to 1) of its cycle late, by a seeded hash; with `clumps`, at one of that
    /// many moments a cycle, which the uneven guns of its ship share.
    #[func]
    fn set_mount_uneven(&mut self, index: i64, share: f64, clumps: i64) {
        let Some(i) = usize::try_from(index).ok().filter(|&i| i < self.mounts.len()) else {
            return;
        };
        let owner = self.mounts[i].owner;
        let first = self.mounts.iter().find(|m| m.owner == owner && m.rain.uneven > 0.0).unwrap_or(&self.mounts[i]);
        let battery = first.id;
        self.mounts[i].rain = Rain { uneven: share.clamp(0.0, 1.0), clumps: clumps.clamp(0, 64) as u32, battery };
    }
    /// Launcher `index` takes turns with its ship's others: its rounds leave at least `apart_s` after any of theirs (0: whenever it is ready).
    #[func]
    fn set_mount_apart(&mut self, index: i64, apart_s: f64) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.apart_s = apart_s.max(0.0);
        }
    }
}
