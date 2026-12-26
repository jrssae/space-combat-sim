//! How unevenly a capital's mount fires, as the engine sets it (`capital_gun_kernels::rain` spreads the shots).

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
}
