//! What a ship that withdrew asks the core before it comes back. The rule is in `crate::fights`.

use godot::prelude::*;

use super::ScsSimCore;

#[godot_api(secondary)]
impl ScsSimCore {
    /// Where faction `side` (its index here) or a friend of it still fights: the World positions of the first ally with an enemy
    /// within `reach_m` and of that enemy; empty when none does. The turrets' relations must be up to date.
    #[func]
    fn ally_and_foe(&self, side: i64, reach_m: f64) -> PackedVector3Array {
        let Ok(side) = u32::try_from(side) else {
            return PackedVector3Array::new();
        };
        crate::fights::ally_and_foe(&self.rows, &self.turrets.relations, self.turrets.stride, side, reach_m)
            .map_or_else(PackedVector3Array::new, |(r, j)| PackedVector3Array::from([self.rows.positions[r], self.rows.positions[j]]))
    }
}
