//! Where a side still fights: what a ship that withdrew asks before it comes back to its allies, and one that comes out of a jump point.
use godot::builtin::Vector3;

use crate::rows::{FLAG_DISABLED, FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, ROLE_NAV, Rows};
use crate::turret_kernels::{REL_FRIENDLY, REL_HOSTILE, relation};
use crate::v3::dist_sq;

const KIND_MISSILE: u8 = 3;

/// The first row of faction `side` or its friends that has an enemy of its own within `reach_m`, and the nearest of those; none
/// when no ally fights. `table` and `stride` are the factions' relations as the turrets hold them.
pub fn ally_and_foe(rows: &Rows, table: &[u8], stride: usize, side: u32, reach_m: f64) -> Option<(usize, usize)> {
    let armed: Vec<usize> = (0..rows.body_ids.len()).filter(|&r| fights(rows, r)).collect();
    let near_sq = (reach_m * reach_m) as f32;
    armed.iter().filter(|&&r| rows.faction_ix[r] == side || relation(table, stride, side, rows.faction_ix[r]) == REL_FRIENDLY).find_map(|&r| {
        armed
            .iter()
            .filter(|&&j| relation(table, stride, rows.faction_ix[r], rows.seen_ix(j, rows.faction_ix[r])) == REL_HOSTILE)
            .map(|&j| (dist_sq(rows.positions[r], rows.positions[j]), j))
            .filter(|&(d, _)| d <= near_sq)
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .map(|(_, j)| (r, j))
    })
}

/// Whether an enemy of faction `side` that can fight is within `reach_m` of `at`.
pub fn foe_near(rows: &Rows, table: &[u8], stride: usize, side: u32, at: Vector3, reach_m: f64) -> bool {
    let near_sq = (reach_m * reach_m) as f32;
    (0..rows.body_ids.len()).any(|j| fights(rows, j) && dist_sq(rows.positions[j], at) <= near_sq && relation(table, stride, side, rows.seen_ix(j, side)) == REL_HOSTILE)
}

// Whether row `r` is a working warship, fighter or station, with a marker of its own.
fn fights(rows: &Rows, r: usize) -> bool {
    rows.flags[r] & (FLAG_HULL_ACTIVE | FLAG_TIER) != 0
        && rows.flags[r] & (FLAG_HULK | FLAG_SHELTERED | FLAG_DISABLED) == 0
        && rows.ids[r] != rows.body_ids[r]
        && !rows.is_static[r]
        && !rows.is_civilian(r)
        && rows.kinds[r] != KIND_MISSILE
        && rows.role(r) != ROLE_NAV
        && rows.hull_fraction[r] != 0.0
}

#[cfg(test)]
mod tests;
