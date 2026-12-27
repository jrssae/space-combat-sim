//! What the mounts of a capital may take for a target: one rule for its beams and its guns, over the core's rows. How far a mount
//! reaches and where it bears is the weapon's own (`beam_kernels`, `capital_gun_kernels`). Engine-free.
use godot::builtin::Vector3;

use crate::relations::Relations;
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::station_target::sent_at;

pub const KIND_SHIP: u8 = 0;
pub const KIND_CAPITAL: u8 = 1;

/// Whether row `j` is a hull in play: active (not a tier row) and not a mine.
pub fn live_hull(rows: &Rows, j: usize) -> bool {
    let flags = rows.flags[j];
    flags & FLAG_HULL_ACTIVE != 0 && flags & FLAG_TIER == 0 && !rows.is_mine[j]
}

/// Whether row `j` is a hull a weapon may take: one in play, or with `tier` also a far (tier) row (M10-T85).
pub fn target_hull(rows: &Rows, j: usize, tier: bool) -> bool {
    live_hull(rows, j) || (tier && rows.flags[j] & FLAG_TIER != 0 && !rows.is_mine[j])
}

/// Whether the ship at row `r` takes row `j` for a hostile one, by what `j` broadcasts.
pub fn hostile(rows: &Rows, relations: &Relations, r: usize, j: usize) -> bool {
    let observer = rows.faction_ix[r];
    relations.hostile(observer, rows.seen_ix(j, observer))
}

/// Whether row `j` is a live ship or capital that the ship at row `r` perceives as hostile; a station, or one it `spares`, only by its
/// orders (`sent`: the body and the aim point). `own` are its ship's own bodies; `tier` as `target_hull` has it.
pub fn enemy(rows: &Rows, relations: &Relations, r: usize, own: &[i64], sent: (i64, Option<Vector3>), j: usize, tier: bool) -> bool {
    if j >= rows.positions.len() || !target_hull(rows, j, tier) || rows.flags[j] & FLAG_SHELTERED != 0 || rows.is_static[j] {
        return false;
    }
    let kind = rows.kinds[j];
    if (kind != KIND_SHIP && kind != KIND_CAPITAL && !sent_at(rows, j, sent.0, sent.1)) || own.contains(&rows.body_ids[j]) {
        return false;
    }
    // Only a ship with a target marker is a target (its row's id is the marker's, not the body's): a hull-only piece, such as a
    // capital's rotating section, is not, though it still stops a line.
    rows.ids[j] != rows.body_ids[j] && hostile(rows, relations, r, j) && (rows.body_ids[j] == sent.0 || !rows.spares(r, j))
}

/// Whether weapons that are `free` against these sides alone (none: against any) may fire at row `j`.
pub fn free_against(rows: &Rows, free: Option<&[u32]>, j: usize) -> bool {
    free.is_none_or(|sides| sides.contains(&rows.faction_ix[j]))
}

#[cfg(test)]
mod tests;
