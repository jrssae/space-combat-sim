//! The core's stealthy ships: which bodies are, the locks their enemies' sides share, and what the HUD, the radar and the
//! console read of them. The rules are in `crate::stealth`.

use godot::prelude::*;

use crate::stealth;

use super::ScsSimCore;

#[godot_api(secondary)]
impl ScsSimCore {
    /// Gives a ship its stealth (0 none, 1 a big ship's, whose lock a side shares, 2 a small one's, 3 none, but
    /// silent to its enemies), from the next sync on.
    #[func]
    pub fn set_stealth(&mut self, body_id: i64, level: i64) {
        if (1..=3).contains(&level) {
            self.stealthy.insert(body_id, level as u8);
        } else {
            self.stealthy.remove(&body_id);
        }
        self.touch(body_id);
    }

    /// Ship `body_id` tells what a silent hostile warship is from `range_m`, 0: as near as any other.
    #[func]
    fn set_sight(&mut self, body_id: i64, range_m: f64) {
        self.sights.retain(|&(body, _)| body != body_id);
        if range_m > 0.0 {
            self.sights.push((body_id, range_m));
        }
    }

    /// The rules: how near a warship and a fighter must come to lock a level 1 ship, then a level 2 one, m; how near a round without
    /// a lock homes, m; and to what share of its lock distance a computer-flown capital closes. False, after logging why, when
    /// there are not four distances.
    #[func]
    fn set_stealth_rules(&mut self, ranges_m: PackedFloat64Array, home_m: f64, close_share: f64) -> bool {
        let &[big, big_small, small, small_small] = ranges_m.as_slice() else {
            godot_error!("ScsSimCore.set_stealth_rules: {} distances, not 4; the rules stay", ranges_m.len());
            return false;
        };
        self.lock_ranges_m = [[big, big_small], [small, small_small]];
        self.lock_uses = [home_m, close_share];
        true
    }

    /// The tick's shared locks, after its first sync and before anything reads the rows (`SimCore` calls it while any ship is
    /// stealthy, with the turrets' relations brought up to date). A side keeps one no one of it has any more for `hold_ticks`.
    /// Returns how many the sides hold.
    #[func]
    fn step_locks(&mut self, hold_ticks: i64) -> i64 {
        let tick = self.clock_tick();
        self.shared_locks.step(&mut self.rows, &self.turrets.relations, tick, hold_ticks);
        self.rows.stealth.locks.len() as i64
    }

    /// The lock of ship `own_body` on the target with marker `target_id`: `[needed, locked, giver body, i_give]`: whether the
    /// target takes a lock at all, whether the ship has it, the ship it comes from (its own body, a friend's, or 0 while it only
    /// lasts out its time), and whether this ship is the one its side has it from. A ship or a target without a row takes none.
    #[func]
    fn lock_state(&self, own_body: i64, target_id: i64) -> PackedInt64Array {
        let state = match (self.stealth_row(own_body), self.target_row(target_id)) {
            (Some(r), Some(j)) => stealth::state(&self.rows, &self.turrets.relations, r, j),
            _ => stealth::LockState { locked: true, ..Default::default() },
        };
        PackedInt64Array::from([i64::from(state.needed), i64::from(state.locked), state.giver, i64::from(state.i_give)])
    }

    /// Whether ship `body_id`'s stealth still hides it: 0 it has none, 1 hidden, 2 an enemy has the lock on it.
    #[func]
    fn spotted(&self, body_id: i64) -> i64 {
        self.stealth_row(body_id).map_or(0, |j| stealth::spotted(&self.rows, &self.turrets.relations, j))
    }

    /// Whether the broadcast of the target with marker `target_id` reaches ship `own_body` where it is: never a hostile stealthy
    /// ship's.
    #[func]
    fn hears(&self, own_body: i64, target_id: i64) -> bool {
        let (Some(r), Some(j)) = (self.stealth_row(own_body), self.target_row(target_id)) else {
            return false;
        };
        let reach = self.reach_to(Some(r), j);
        let away = self.rows.positions[r] - self.rows.positions[j];
        let (x, y, z) = (f64::from(away.x), f64::from(away.y), f64::from(away.z));
        reach > stealth::NAMED_M && (x * x + y * y + z * z).sqrt() <= reach
    }

    /// How far ship `body_id`'s broadcast reaches ship `own_body`, m (`stealth::reach_to`), or -1 when either has no row.
    #[func]
    fn broadcast_to(&self, own_body: i64, body_id: i64) -> f64 {
        match (self.stealth_row(own_body), self.stealth_row(body_id)) {
            (Some(r), Some(j)) => self.reach_to(Some(r), j),
            _ => -1.0,
        }
    }

    /// Stealthy ships known, in play or parked.
    #[func]
    fn stealthy_count(&self) -> i64 {
        self.stealthy.values().filter(|&&level| level != stealth::QUIET).count() as i64
    }

    /// Row `row`'s stealth level as the rows carry it now (0 for none or no such row).
    #[func]
    fn row_stealth(&self, row: i64) -> i64 {
        self.row_index(row).map_or(0, |r| i64::from(stealth::level(&self.rows, r)))
    }

    /// The shared locks now, three numbers each: the stealthy ship's body, the index of the faction that has the lock, and the
    /// body of the friend it comes from (0 while it only lasts out its time).
    #[func]
    fn shared_locks(&self) -> PackedInt64Array {
        self.rows.stealth.locks.iter().flat_map(|l| [l.target, i64::from(l.faction), l.giver]).collect()
    }
}

impl ScsSimCore {
    // Writes each stealthy ship's level to its row, near or far, once the rows can be found by body.
    pub(super) fn mark_stealth(&mut self) {
        let marks = &mut self.rows.stealth;
        marks.levels.clear();
        if self.stealthy.is_empty() {
            return;
        }
        marks.ranges_m = self.lock_ranges_m;
        marks.sights.clone_from(&self.sights);
        [marks.home_m, marks.close_share] = self.lock_uses;
        marks.levels.resize(self.rows.body_ids.len(), stealth::NONE);
        for (body_id, &level) in &self.stealthy {
            if let Some(&r) = self.row_of_id.get(body_id) {
                marks.levels[r as usize] = level;
            }
        }
    }

    // How far row `j`'s broadcast reaches the ship of row `r`.
    pub(super) fn reach_to(&self, r: Option<usize>, j: usize) -> f64 {
        stealth::reach_to(&self.rows, &self.turrets.relations, r, j)
    }

    // Whether row `j` is a stealthy ship hostile to row `r` that it has no lock on, so nothing of it aims there.
    pub(crate) fn hides(&self, r: usize, j: usize) -> bool {
        stealth::hides(&self.rows, &self.turrets.relations, r, j)
    }

    fn stealth_row(&self, body_id: i64) -> Option<usize> {
        self.row_of_id.get(&body_id).map(|&r| r as usize)
    }

    fn target_row(&self, target_id: i64) -> Option<usize> {
        usize::try_from(self.rows.row_of_id(target_id)).ok()
    }
}
