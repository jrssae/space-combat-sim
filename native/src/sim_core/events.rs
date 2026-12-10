//! The core's state from events (a hull's points, a ship's selection), the selection check and what the ram stage reads.

use godot::prelude::*;

use super::{FLAG_TIER, ScsSimCore, clamp01};

#[godot_api(secondary)]
impl ScsSimCore {
    /// A hull's points changed (`Damageable.damaged`, a heal): its column reads `clamp(hp / max_hp)` from the next sync.
    #[func]
    fn note_hull(&mut self, body_id: i64, hp: f64, max_hp: f64) {
        let fraction = clamp01(hp / max_hp);
        // A tier row reads the hull its body's `Damageable` has left (here, not through a watch of its own).
        if let Some(i) = self.tier.index_of(body_id) {
            self.tier.hull_fraction[i] = fraction;
        }
        self.for_attrs_of(body_id, |a| {
            if a.health.is_some() {
                a.hull_fraction = fraction;
            }
        });
    }

    /// A ship's selection changed (`TargetingController.target_changed`): its column reads it from the next sync.
    #[func]
    fn note_selection(&mut self, body_id: i64, selected_id: i64) {
        let target = if selected_id != 0 { selected_id } else { -1 };
        self.latest_target.insert(body_id, target);
        self.for_attrs_of(body_id, |a| {
            if a.targeting.is_some() {
                a.target_id = target;
            }
        });
    }

    /// A row's hull column (0..1, -1 without a hull) and selection column (a `Targetable` id, -1 for none).
    #[func]
    fn row_hull_fraction(&self, row: i64) -> f64 {
        self.row_index(row)
            .map_or(-1.0, |r| self.rows.hull_fraction[r])
    }

    #[func]
    fn row_target_id(&self, row: i64) -> i64 {
        self.row_index(row).map_or(-1, |r| self.rows.target_ids[r])
    }

    /// Runs the selection check of body `body_id`'s AI targeting controller here: its
    /// selection must be a row within `sensor_range_m` or the target's own reach, and not its own ship.
    #[func]
    fn watch_selection(&mut self, body_id: i64, sensor_range_m: f64) {
        self.unwatch_selection(body_id);
        self.selection_watch.push((body_id, sensor_range_m));
    }

    #[func]
    fn unwatch_selection(&mut self, body_id: i64) {
        self.selection_watch.retain(|(b, _)| *b != body_id);
    }

    #[func]
    fn watched_selections(&self) -> i64 {
        self.selection_watch.len() as i64
    }

    /// What the player's radar shows: every row with a marker (a targetable in play, not parked since the sync) or
    /// in the low-attention tier, not body `own_body`, within `sensor_range` of `own_position` or its own broadcast reach, as `[marker ids,
    /// positions, faction indices (into `factions`), reach, civilian (1 for a civilian hull)]` in row order. One pass over the rows,
    /// near and tier alike, instead of a walk of the targetable nodes each frame; the positions are the tick's rows.
    #[func]
    fn radar_contacts(&self, own_position: Vector3, own_body: i64, sensor_range: f64) -> VarArray {
        let r = &self.rows;
        let mut ids: Vec<i64> = Vec::new();
        let mut positions: Vec<Vector3> = Vec::new();
        let mut faction_ix: Vec<i32> = Vec::new();
        let mut reach: Vec<f64> = Vec::new();
        let mut civilian: Vec<u8> = Vec::new();
        // The player sees a disguised ship as the faction it broadcasts, unless it is the ship's own side.
        let observer = r
            .body_ids
            .iter()
            .position(|&b| b == own_body)
            .map_or(u32::MAX, |i| r.faction_ix[i]);
        for i in 0..r.body_ids.len() {
            let marked =
                r.flags[i] & FLAG_TIER != 0 || (r.ids[i] != r.body_ids[i] && !r.is_static[i]);
            if !marked
                || r.body_ids[i] == own_body
                || r.is_sheltered(i)
                || self.parked_since_sync.contains(&r.body_ids[i])
            {
                continue;
            }
            let p = r.positions[i];
            let dx = f64::from(p.x) - f64::from(own_position.x);
            let dy = f64::from(p.y) - f64::from(own_position.y);
            let dz = f64::from(p.z) - f64::from(own_position.z);
            if (dx * dx + dy * dy + dz * dz).sqrt() > sensor_range.max(r.reach[i]) {
                continue;
            }
            ids.push(r.ids[i]);
            positions.push(p);
            faction_ix.push(r.seen_ix(i, observer) as i32);
            reach.push(r.reach[i]);
            civilian.push(u8::from(r.is_civilian(i)));
        }
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(ids.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(positions.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(faction_ix.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(reach.as_slice()).to_variant());
        out.push(&PackedByteArray::from(civilian.as_slice()).to_variant());
        out
    }

    /// The watched bodies whose selection the controllers would clear now (`TargetingController._check_selection`): no
    /// row for the target (parked, gone), the ship's own marker, or out of reach, the range in 64 bits as
    /// `TargetingSystem.range_between` takes it. The selection is the latest the events gave.
    #[func]
    fn selection_clears(&self) -> PackedInt64Array {
        let mut out: Vec<i64> = Vec::new();
        for &(body_id, sensor_range) in &self.selection_watch {
            let Some(&r) = self.row_of_id.get(&body_id) else {
                continue; // no row: a parked ship's controller does not run either
            };
            if self.rows.flags[r as usize] & FLAG_TIER != 0 {
                continue; // in the low-attention tier: its controller is parked with it
            }
            let target = self.latest_target.get(&body_id).copied().unwrap_or(-1);
            if target <= 0 {
                continue;
            }
            let tr = self.rows.row_of_id(target);
            let Ok(t) = usize::try_from(tr) else {
                out.push(body_id);
                continue;
            };
            if self.rows.body_ids[t] == body_id || self.rows.is_sheltered(t) {
                out.push(body_id);
                continue;
            }
            let from = self.rows.positions[r as usize];
            let to = self.rows.positions[t];
            let dx = f64::from(to.x) - f64::from(from.x);
            let dy = f64::from(to.y) - f64::from(from.y);
            let dz = f64::from(to.z) - f64::from(from.z);
            let range = (dx * dx + dy * dy + dz * dz).sqrt();
            let reach = if sensor_range > self.rows.reach[t] {
                sensor_range
            } else {
                self.rows.reach[t]
            };
            if range > reach {
                out.push(body_id);
            }
        }
        PackedInt64Array::from(out.as_slice())
    }
}
