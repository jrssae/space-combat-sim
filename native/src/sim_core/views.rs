//! What the core's readers see of the rows: counts, lookups, positions, and the snapshots the scan and the selection take.

use std::sync::Arc;

use godot::prelude::*;

use crate::relations::Relations;
use crate::row_commands::{IdMap, IdSet};
use crate::rows::FLAG_TIER;
use crate::threads::Threads;
use crate::v3::{col_b, col_c, neg, normalized};

use super::{Rows, ScsSimCore, is_static_kind};
use super::names::{faction_names, names_of};
use super::reads::marker_active;

// The snapshot the scan takes of the rows, built here (it crosses the boundary).
trait RowsSnapshot {
    fn to_array(
        &self,
        names: PackedStringArray,
        faction_names: Array<StringName>,
        count: usize,
        node_count: usize,
    ) -> VarArray;
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// The physics frame of the last `sync_in`, and of the last bolt sync.
    #[func]
    fn tick(&self) -> i64 {
        self.tick
    }

    /// Rows now: the bodies, the statics and the late rows together.
    #[func]
    pub fn row_count(&self) -> i64 {
        self.rows.body_ids.len() as i64
    }

    /// The body rows (before the statics).
    #[func]
    fn node_count(&self) -> i64 {
        self.rows.node_count as i64
    }

    #[func]
    fn static_count(&self) -> i64 {
        self.static_ids.len() as i64
    }

    #[func]
    fn bolt_count(&self) -> i64 {
        self.bolts.ids.len() as i64
    }

    /// Every faction the core has seen, in the order the rows, the relations, and hostility rows index it.
    #[func]
    fn factions(&self) -> Array<StringName> {
        self.factions.iter().cloned().collect()
    }

    /// How many factions the core knows now (the relations must cover them all).
    #[func]
    fn faction_count(&self) -> i64 {
        self.factions.len() as i64
    }

    /// How the core's factions regard each other: `matrix[a * count + b]` is what faction `a` takes `b` for (`Factions.Relation`). Every
    /// kernel goes by it from its next step on.
    #[func]
    fn set_relations(&mut self, count: i64, matrix: PackedByteArray) -> bool {
        let Some(relations) = usize::try_from(count).ok().and_then(|n| Relations::new(n, matrix.as_slice())) else {
            godot_error!("ScsSimCore.set_relations: {} entries for {count} factions", matrix.len());
            return false;
        };
        self.relations = Arc::new(relations);
        true
    }

    /// The handle of the row body `body_id` has now, or 0.
    #[func]
    fn handle_of(&self, body_id: i64) -> i64 {
        self.row_of_id
            .get(&body_id)
            .map_or(0, |&r| self.rows.handles[r as usize])
    }

    /// The row a handle points at now, or -1 (its body left, or came back as a new row).
    #[func]
    fn row_of(&self, handle: i64) -> i64 {
        self.row_of_handle
            .get(&handle)
            .map_or(-1, |&r| i64::from(r))
    }

    /// The row of body `body_id` now, or -1.
    #[func]
    pub fn row_of_id(&self, body_id: i64) -> i64 {
        self.row_of_id.get(&body_id).map_or(-1, |&r| i64::from(r))
    }

    /// `rows_version` for the crate's own readers (the brain host's grid).
    pub fn rows_version_now(&self) -> i64 {
        self.rows_version
    }

    /// The worker threads for the crate's per-ship passes.
    pub fn worker_threads(&self) -> &Threads {
        &self.threads
    }

    /// The rows by body id, and the bodies touched since the last sync point (a job's snapshot copies both).
    pub(crate) fn body_rows(&self) -> &IdMap<u32> {
        &self.row_of_id
    }

    pub(crate) fn touched_set(&self) -> &IdSet {
        &self.touched
    }

    /// Where body `body_id` flies when its node does not: a body in the tier or a rotating section of one, as the rows hold it.
    /// None for a body in play.
    pub fn far_frame(&self, body_id: i64) -> Option<(Basis, Vector3)> {
        match usize::try_from(self.row_of_id(body_id)) {
            Ok(r) => (self.rows.flags[r] & FLAG_TIER != 0).then(|| (self.rows.bases[r], self.rows.positions[r])),
            Err(_) => self.rows.piece(body_id, None).map(|p| (*p.basis, p.origin)),
        }
    }

    /// The row a kernel may read for body `body_id` between sync points, or -1: none when the body was touched since the
    /// last sync (hidden, shown, teleported by the pool), since its row is then stale and the engine must be asked.
    pub fn row_for_kernel(&self, body_id: i64) -> i64 {
        if self.touched.contains(&body_id) {
            return -1;
        }
        self.row_of_id(body_id)
    }

    /// The body a row reads its contacts from (the ram phase's), for tests.
    #[func]
    fn row_rid(&self, row: i64) -> Rid {
        self.row_index(row)
            .and_then(|r| self.row_rids.get(r).copied())
            .unwrap_or(Rid::Invalid)
    }

    #[func]
    fn row_position(&self, row: i64) -> Vector3 {
        self.row_index(row).map_or(
            Vector3::new(f32::INFINITY, f32::INFINITY, f32::INFINITY),
            |r| self.rows.positions[r],
        )
    }

    #[func]
    fn row_flags(&self, row: i64) -> i64 {
        self.row_index(row)
            .map_or(0, |r| i64::from(self.rows.flags[r]))
    }

    /// Every row's position (bodies, statics, late rows), and the bolts'.
    #[func]
    fn positions(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.rows.positions.as_slice())
    }

    #[func]
    fn bolt_positions(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.bolts.positions.as_slice())
    }

    #[func]
    fn static_positions(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.static_positions.as_slice())
    }

    /// The node rows' body ids and positions (the static rows left out), in row order.
    #[func]
    fn body_ids(&self) -> PackedInt64Array {
        let ids: Vec<i64> = (0..self.rows.body_ids.len())
            .filter(|&i| self.rows.handles[i] != 0)
            .map(|i| self.rows.body_ids[i])
            .collect();
        PackedInt64Array::from(ids.as_slice())
    }

    #[func]
    fn body_positions(&self) -> PackedVector3Array {
        let positions: Vec<Vector3> = (0..self.rows.body_ids.len())
            .filter(|&i| self.rows.handles[i] != 0)
            .map(|i| self.rows.positions[i])
            .collect();
        PackedVector3Array::from(positions.as_slice())
    }

    /// The scan's node rows as `[body_ids, ids, factions, positions, velocities, forwards, ups, radii, is_ship, kinds,
    /// names, hull_ids, node_count, statics]`: the arrays `ContactScan` keeps, without the static rows (the scan appends
    /// those from `StaticRows` itself) and without rows added after the first sync.
    #[func]
    fn snapshot(&mut self) -> VarArray {
        let count = self.rows.node_count.min(self.rows.body_ids.len());
        // The two columns of engine strings are made again only when a row's faction or name changed; the scan
        // gets copies of its own, since it appends the statics to them.
        let cache = &mut self.scan_cache;
        if !(cache.valid
            && cache.faction_ix == self.rows.faction_ix[..count]
            && cache.name_ids == self.row_name_ids[..count])
        {
            cache.faction_ix.clear();
            cache.faction_ix.extend_from_slice(&self.rows.faction_ix[..count]);
            cache.name_ids.clear();
            cache.name_ids.extend_from_slice(&self.row_name_ids[..count]);
            cache.factions = Some(faction_names(&cache.faction_ix, &self.factions));
            cache.names = names_of(&cache.name_ids, &self.display_names);
            cache.valid = true;
            cache.builds += 1;
        }
        let factions = cache
            .factions
            .as_ref()
            .map_or_else(Array::new, |a| a.duplicate_shallow());
        self.rows
            .to_array(cache.names.clone(), factions, count, self.rows.node_count)
    }

    /// How often `snapshot` made its faction and name columns again (the work count: not once a call).
    #[func]
    fn snapshot_builds(&self) -> i64 {
        self.scan_cache.builds
    }

    /// Bodies whose selection the core holds (members and tier rows; a freed body's goes with it).
    #[func]
    fn selections_held(&self) -> i64 {
        self.latest_target.len() as i64
    }

    /// `snapshot` with the static rows too (the registry's face), late rows left out.
    #[func]
    pub fn snapshot_all(&self) -> VarArray {
        let count = (self.rows.node_count + self.static_ids.len()).min(self.rows.body_ids.len());
        self.rows.to_array(
            names_of(&self.row_name_ids[..count.min(self.row_name_ids.len())], &self.display_names),
            faction_names(&self.rows.faction_ix[..count], &self.factions),
            count,
            self.rows.node_count,
        )
    }

    /// The broadcast scan, `ContactScan.from_broadcasters` for the markers `ids` (the broadcasters, in their order): a row
    /// for each one that is active, read now, as `snapshot` gives rows, plus a last entry: the positions in `ids` that gave
    /// a row. A body's second marker gets its own row here, as it does there.
    #[func]
    pub fn select(&mut self, ids: PackedInt64Array) -> VarArray {
        let mut rows = Rows::default();
        let mut found: Vec<i32> = Vec::new();
        // The selection's names, rids and ranks go to lists of their own; the core's rows keep theirs.
        let core_names = std::mem::take(&mut self.row_name_ids);
        let core_rids = std::mem::take(&mut self.row_rids);
        let core_ranks = std::mem::take(&mut self.row_ranks);
        let mut markers = std::mem::take(&mut self.markers);
        // A parked marker whose ship flies as a tier row is heard from its row, built on the first miss.
        let mut tier_of: Option<std::collections::HashMap<i64, usize>> = None;
        for (j, id) in ids.as_slice().iter().enumerate() {
            let active = self
                .marker_at
                .get(id)
                .copied()
                .filter(|&at| marker_active(&markers[at], &mut self.sync_reads));
            let Some(at) = active else {
                if self.tier.is_empty() {
                    continue;
                }
                let map = tier_of.get_or_insert_with(|| {
                    self.tier
                        .marker_ids
                        .iter()
                        .enumerate()
                        .map(|(i, &m)| (m, i))
                        .collect()
                });
                if let Some(&i) = map.get(id) {
                    self.tier.push_row(i, &mut rows);
                    if let Some(f) = rows.flags.last_mut() {
                        *f |= self.disguise_bits(self.tier.body_ids[i]);
                    }
                    self.row_name_ids.push(self.tier_name_ids[i]);
                    found.push(j as i32);
                }
                continue;
            };
            let m = &mut markers[at];
            if m.attrs.is_none() || self.touched.contains(&m.body_id) {
                m.attrs = Some(self.read_attrs(m));
                self.attribute_reads += 1;
            }
            self.push_member(&mut rows, m);
            found.push(j as i32);
        }
        self.markers = markers;
        let names = std::mem::replace(&mut self.row_name_ids, core_names);
        self.row_rids = core_rids;
        self.row_ranks = core_ranks;
        rows.node_count = rows.body_ids.len();
        let mut out = rows.to_array(
            names_of(&names, &self.display_names),
            faction_names(&rows.faction_ix, &self.factions),
            rows.node_count,
            rows.node_count,
        );
        out.push(&PackedInt32Array::from(found.as_slice()).to_variant());
        out
    }
}

impl ScsSimCore {
    pub(super) fn row_index(&self, row: i64) -> Option<usize> {
        usize::try_from(row)
            .ok()
            .filter(|&r| r < self.rows.body_ids.len())
    }
}

impl RowsSnapshot for Rows {
    // The first `count` rows as the `VarArray` `snapshot` documents (forwards and ups from the bases), `node_count` of
    // them nodes, with their names and faction names as the caller made them.
    fn to_array(
        &self,
        names: PackedStringArray,
        faction_names: Array<StringName>,
        count: usize,
        node_count: usize,
    ) -> VarArray {
        let count = count.min(self.body_ids.len());
        let forwards: Vec<Vector3> = self.bases[..count]
            .iter()
            .map(|b| neg(normalized(col_c(b))))
            .collect();
        let ups: Vec<Vector3> = self.bases[..count]
            .iter()
            .map(|b| normalized(col_b(b)))
            .collect();
        let is_ship: Vec<u8> = self.rigid[..count].iter().map(|&r| u8::from(r)).collect();
        let statics = self.kinds[..count]
            .iter()
            .filter(|&&k| is_static_kind(k))
            .count() as i64;
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(&self.body_ids[..count]).to_variant());
        out.push(&PackedInt64Array::from(&self.ids[..count]).to_variant());
        out.push(&faction_names.to_variant());
        out.push(&PackedVector3Array::from(&self.positions[..count]).to_variant());
        out.push(&PackedVector3Array::from(&self.velocities[..count]).to_variant());
        out.push(&PackedVector3Array::from(forwards.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(ups.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(&self.radii[..count]).to_variant());
        out.push(&PackedByteArray::from(is_ship.as_slice()).to_variant());
        out.push(&PackedByteArray::from(&self.kinds[..count]).to_variant());
        out.push(&names.to_variant());
        out.push(&PackedInt64Array::from(&self.hull_ids[..count]).to_variant());
        out.push(&(node_count.min(count) as i64).to_variant());
        out.push(&statics.to_variant());
        out
    }
}
