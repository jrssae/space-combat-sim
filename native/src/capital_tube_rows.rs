//! The launchers' tubes and their ships' magazines as the engine sets and reads them (`capital_gun_kernels::one_by_one`).

use godot::prelude::*;

use crate::capital_gun_kernels::one_by_one::{Magazine, Tubes};
use crate::capital_gun_rows::ScsCapitalGuns;

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// Launcher `index` has `tubes` tubes, which load from its ship's magazine `magazine` (0 first; the next free place makes a new one) and
    /// bring it `rounds` more rounds.
    #[func]
    fn set_mount_tubes(&mut self, index: i64, tubes: i64, magazine: i64, rounds: i64) {
        let (Some(i), Ok(at)) = (usize::try_from(index).ok().filter(|&i| i < self.mounts.len()), usize::try_from(magazine)) else {
            return;
        };
        let magazines = &mut self.owners[self.owner_of[i] as usize].magazines;
        if at > magazines.len() {
            godot_error!("ScsCapitalGuns.set_mount_tubes: mount {index} names magazine {at} of {}", magazines.len());
            return;
        }
        if at == magazines.len() {
            magazines.push(Magazine::default());
        }
        let more = u32::try_from(rounds).unwrap_or(0);
        magazines[at].full += more;
        magazines[at].left += more;
        self.mounts[i].tubes = Some(Tubes::new(usize::try_from(tubes).unwrap_or(1).min(64), at));
    }

    /// Launcher `index`'s tubes: `[loaded at now_s, all of them]`; empty for a mount without.
    #[func]
    fn mount_tubes(&self, index: i64, now_s: f64) -> PackedInt64Array {
        let tubes = usize::try_from(index).ok().and_then(|i| self.mounts.get(i)).and_then(|m| m.tubes.as_ref());
        tubes.map_or_else(PackedInt64Array::new, |t| {
            let (loaded, all) = t.count(now_s);
            PackedInt64Array::from(&[loaded as i64, all as i64][..])
        })
    }

    /// Launcher `index`'s tubes, each with its mouth at one of `mouths` from the launcher's place, in the ship's frame.
    #[func]
    fn set_mount_tube_mouths(&mut self, index: i64, mouths: PackedVector3Array) {
        if let Some(tubes) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)).and_then(|m| m.tubes.as_mut()) {
            tubes.mouths = mouths.to_vec();
        }
    }

    /// Which of launcher `index`'s tubes are loaded at `now_s`, a bit each from the lowest, no more than the `at_most` that
    /// fire first; 0 for a mount without.
    #[func]
    fn tubes_loaded(&self, index: i64, now_s: f64, at_most: i64) -> i64 {
        usize::try_from(index).ok().and_then(|i| self.mounts.get(i)).and_then(|m| m.tubes.as_ref()).map_or(0, |t| t.loaded(now_s, at_most.max(0) as usize) as i64)
    }

    /// Whether mount `index` is a launcher with no round left for it.
    #[func]
    fn is_dry(&self, index: i64) -> bool {
        usize::try_from(index).ok().filter(|&i| i < self.mounts.len()).is_some_and(|i| self.owners[self.owner_of[i] as usize].is_dry(&self.mounts[i]))
    }

    /// The rounds left in each of ship `body`'s magazines.
    #[func]
    fn rounds_left(&self, body: i64) -> PackedInt32Array {
        self.owners.iter().find(|o| o.body == body).map_or_else(PackedInt32Array::new, |o| o.magazines.iter().map(|g| g.left as i32).collect())
    }

    /// Ship `body`'s magazines hold `left` rounds each, never more than they were built for.
    #[func]
    fn set_rounds_left(&mut self, body: i64, left: PackedInt32Array) {
        if let Some(o) = self.owners.iter_mut().find(|o| o.body == body) {
            for (g, &n) in o.magazines.iter_mut().zip(left.as_slice()) {
                g.left = u32::try_from(n).unwrap_or(0).min(g.full);
            }
        }
    }

    /// Ship `body`'s magazines are full and every tube is loaded: a new ship.
    #[func]
    fn refill_magazines(&mut self, body: i64) {
        if let Some(o) = self.owners.iter_mut().find(|o| o.body == body) {
            o.refill();
            for m in self.mounts.iter_mut().filter(|m| m.owner == body && m.tubes.is_some()) {
                m.load();
            }
        }
    }

    /// The ships that fired the last round of a magazine since the last call.
    #[func]
    fn take_ran_dry(&mut self) -> PackedInt64Array {
        self.owners.iter_mut().filter_map(|o| std::mem::take(&mut o.ran_dry).then_some(o.body)).collect()
    }
}
