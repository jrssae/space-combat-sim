//! The core's members: the bodies it knows (`set_members`, `set_statics`), their slots, and the per-body states
//! the events set (sheltered, disabled, disguised).

use std::collections::HashMap;

use godot::classes::{Node, Node3D, RigidBody3D};
use godot::prelude::*;

use super::{Attrs, KIND_MINE, Member, Names, ScsSimCore, is_static_kind};

#[godot_api(secondary)]
impl ScsSimCore {
    /// Takes the tree's markers and hulls, each list in group (tree) order. What was known of a body stays known.
    #[func]
    pub fn set_members(&mut self, targetables: Array<Gd<Node>>, damageables: Array<Gd<Node>>) {
        let mut known: HashMap<i64, (Option<Attrs>, u64)> = HashMap::new();
        for m in self.markers.drain(..).chain(self.hulls.drain(..)) {
            known.insert(m.key, (m.attrs, m.active_at));
        }
        self.marker_at.clear();
        // A body's hull is the first `Damageable` under it in group order, which is child order: what both the tree
        // gather's group lookup and `Damageable.of(body)` (the broadcast scan's) take.
        let mut first_hull: HashMap<i64, (Gd<Node>, i64)> = HashMap::new();
        for (rank, hull) in damageables.iter_shared().enumerate() {
            if let Some(parent) = hull.get_parent() {
                first_hull
                    .entry(parent.instance_id().to_i64())
                    .or_insert((hull, rank as i64));
            }
        }
        for node in targetables.iter_shared() {
            let Ok(marker) = node.try_cast::<Node3D>() else {
                continue;
            };
            let Some(body) = marker
                .get_parent()
                .and_then(|p| p.try_cast::<Node3D>().ok())
            else {
                continue;
            };
            let body_id = body.instance_id().to_i64();
            let key = marker.instance_id().to_i64();
            let (attrs, active_at) = known.remove(&key).unwrap_or((None, 0));
            let (slot, generation) = self.slot_for(key);
            let (hull, hull_rank) = first_hull
                .get(&body_id)
                .map_or((None, -1), |(h, r)| (Some(h.clone()), *r));
            self.marker_at.insert(key, self.markers.len());
            let (rigid, rid) = self.flying(&body);
            self.markers.push(Member {
                key,
                rigid,
                hull,
                body,
                body_id,
                marker: Some(marker),
                attrs,
                active_at,
                generation,
                hull_rank,
                slot,
                rid,
                active: false,
                active_known: false,
            });
        }
        for (rank, hull) in damageables.iter_shared().enumerate() {
            let Some(body) = hull.get_parent().and_then(|p| p.try_cast::<Node3D>().ok()) else {
                continue;
            };
            let key = hull.instance_id().to_i64();
            let body_id = body.instance_id().to_i64();
            // The body's rank is its first hull's, whichever of its hulls this member is.
            let rank = first_hull.get(&body_id).map_or(rank as i64, |(_, r)| *r);
            let (attrs, active_at) = known.remove(&key).unwrap_or((None, 0));
            let (slot, generation) = self.slot_for(key);
            let (rigid, rid) = self.flying(&body);
            self.hulls.push(Member {
                key,
                rigid,
                body_id,
                body,
                marker: None,
                hull: Some(hull),
                attrs,
                active_at,
                generation,
                hull_rank: rank,
                slot,
                rid,
                active: false,
                active_known: false,
            });
        }
        // Whoever was known and is in neither list has left the groups.
        self.free_slots_of(known.into_keys());
        self.index_members();
    }

    /// Takes the node-less static rows (rocks by RID, mines): ids, positions, radii, factions and kinds, in order. Returns
    /// false, after logging why, when the arrays do not line up; the core then holds none.
    #[func]
    pub fn set_statics(
        &mut self,
        ids: PackedInt64Array,
        positions: PackedVector3Array,
        radii: PackedFloat64Array,
        factions: Array<StringName>,
        kinds: PackedByteArray,
    ) -> bool {
        let n = ids.len();
        if positions.len() != n || radii.len() != n || factions.len() != n || kinds.len() != n {
            godot_error!(
                "ScsSimCore.set_statics: array lengths differ (ids {n}, positions {}, radii {}, factions {}, kinds {}); \
                 the statics are dropped",
                positions.len(),
                radii.len(),
                factions.len(),
                kinds.len()
            );
            self.static_ids.clear();
            self.static_positions.clear();
            self.static_radii.clear();
            self.static_factions.clear();
            self.static_kinds.clear();
            self.build_static_block();
            return false;
        }
        self.static_ids = ids.as_slice().to_vec();
        self.static_positions = positions.as_slice().to_vec();
        self.static_radii = radii.as_slice().to_vec();
        self.static_factions = factions
            .iter_shared()
            .map(|f| self.faction_index(f))
            .collect();
        self.static_kinds = kinds.as_slice().to_vec();
        self.build_static_block();
        true
    }

    /// Takes the static rows' new positions after a shift (L4): the same rows, so nothing is built again; the rows
    /// hold them from the next sync, as they would after `set_statics`. Returns false, after logging why, when the count is
    /// not the statics'; nothing changes then.
    #[func]
    pub fn move_statics(&mut self, positions: PackedVector3Array) -> bool {
        let from = positions.as_slice();
        if from.len() != self.static_positions.len() || !self.static_block.take_positions(from) {
            godot_error!(
                "ScsSimCore.move_statics: {} positions for {} statics; nothing moved",
                from.len(),
                self.static_positions.len()
            );
            return false;
        }
        self.static_positions.copy_from_slice(from);
        true
    }

    /// Marks a body whose faction, name, kind, radius, place or activity may have changed: it is read again at the next
    /// sync point, and a touched body that turned active after the tick's first sync gets its row at the next one.
    #[func]
    pub fn touch(&mut self, body_id: i64) {
        self.touched.insert(body_id);
    }

    /// Marks a ship as sheltered inside a station (or out again): it keeps flying, but no other ship, turret,
    /// radar or shot sees it from the next sync on.
    #[func]
    pub fn set_sheltered(&mut self, body_id: i64, on: bool) {
        if on {
            self.sheltered.insert(body_id);
        } else {
            self.sheltered.remove(&body_id);
        }
        self.touch(body_id);
    }

    /// Marks a ship disabled (or whole again): the guns engage it only when nothing live is in reach. The ship's own
    /// disabled state is the one source (`CapitalShip`), told here from the next sync on.
    #[func]
    pub fn set_disabled(&mut self, body_id: i64, on: bool) {
        if on {
            self.disabled.insert(body_id);
        } else {
            self.disabled.remove(&body_id);
        }
        self.touch(body_id);
    }

    /// Ships marked disabled now.
    #[func]
    fn disabled_count(&self) -> i64 {
        self.disabled.len() as i64
    }

    /// Makes a ship broadcast `transponder` as its faction to every other side, or, with an empty name, shows its
    /// own again: a renegade looks like an Earth Alliance ship until it fires. The ship's own side still sees it as it is.
    #[func]
    pub fn set_disguise(&mut self, body_id: i64, transponder: StringName) {
        if transponder.is_empty() {
            self.disguised.remove(&body_id);
        } else {
            let at = self.faction_index(transponder);
            self.disguised.insert(body_id, at);
        }
        self.touch(body_id);
    }

    /// The flag bits a row of body `body_id` takes for its disguise (0 when it broadcasts its own faction).
    pub(crate) fn disguise_bits(&self, body_id: i64) -> u32 {
        self.disguised
            .get(&body_id)
            .map_or(0, |&f| (f + 1) << crate::rows::FLAG_DISGUISE_SHIFT)
    }

    /// Ships sheltered inside a station now.
    #[func]
    fn sheltered_count(&self) -> i64 {
        self.sheltered.len() as i64
    }

    /// Forgets every body's faction, name, kind and radius, so the next sync reads them all again.
    #[func]
    pub fn forget_attributes(&mut self) {
        for m in self.markers.iter_mut().chain(self.hulls.iter_mut()) {
            m.attrs = None;
        }
        self.activity_dirty = true;
    }

    /// How many times a body's attributes were read (the work count: once per activation, not per tick).
    #[func]
    pub fn attribute_reads(&self) -> i64 {
        self.attribute_reads
    }

    /// Members with a slot now (the live markers and hulls; a member that left gave its slot back).
    #[func]
    fn slot_count(&self) -> i64 {
        self.slot_of.len() as i64
    }
}

impl ScsSimCore {
    // The index of `faction` in the core's table, added on first sight.
    pub fn faction_index(&mut self, faction: StringName) -> u32 {
        if let Some(at) = self.factions.iter().position(|f| *f == faction) {
            return at as u32;
        }
        self.factions.push(faction);
        (self.factions.len() - 1) as u32
    }

    // The slot and generation of member `key`, made on first sight: a freed slot first, its generation count carried on.
    fn slot_for(&mut self, key: i64) -> (u32, u32) {
        if let Some(&known) = self.slot_of.get(&key) {
            return known;
        }
        let slot = self.free_slots.pop().unwrap_or_else(|| {
            self.slot_generation.push(0);
            (self.slot_generation.len() - 1) as u32
        });
        let generation = self.slot_generation[slot as usize];
        self.slot_of.insert(key, (slot, generation));
        (slot, generation)
    }

    // Gives the slots of the members that left the groups back, so the map holds only the live members; the lowest slot is
    // taken first (the map's order is not a stable one).
    fn free_slots_of(&mut self, gone: impl Iterator<Item = i64>) {
        for key in gone {
            if let Some((slot, _)) = self.slot_of.remove(&key) {
                self.free_slots.push(slot);
            }
        }
        self.free_slots.sort_unstable_by(|a, b| b.cmp(a));
    }

    // The rocks and mines as rows, made once for every sync to copy.
    fn build_static_block(&mut self) {
        let n = self.static_ids.len();
        self.statics_current = false;
        let block = &mut self.static_block;
        block.clear();
        block.body_ids.extend_from_slice(&self.static_ids);
        block.ids.extend_from_slice(&self.static_ids);
        block.faction_ix.extend_from_slice(&self.static_factions);
        block.positions.extend_from_slice(&self.static_positions);
        block.velocities.resize(n, Vector3::ZERO);
        block.bases.resize(n, Basis::IDENTITY);
        block.angular.resize(n, Vector3::ZERO);
        block.radii.extend_from_slice(&self.static_radii);
        block.kinds.extend_from_slice(&self.static_kinds);
        block.flags.resize(n, 0);
        block.hull_ids.resize(n, 0);
        block.handles.resize(n, 0);
        block.rigid.resize(n, false);
        block.is_static.extend(self.static_kinds.iter().map(|&k| is_static_kind(k)));
        block.is_mine.extend(self.static_kinds.iter().map(|&k| k == KIND_MINE));
        block.hull_fraction.resize(n, -1.0);
        block.target_ids.resize(n, -1);
        block.reach.resize(n, 0.0);
        block.name_ids.resize(n, 0);
        block.roles.resize(n, crate::rows::ROLE_COMBAT);
        self.static_sorted.clear();
        self.static_sorted
            .extend(self.static_ids.iter().enumerate().map(|(at, &id)| (id, at as u32)));
        self.static_sorted.sort_unstable();
    }

    // Lists the members by body, so an event finds a body's members without walking them all.
    fn index_members(&mut self) {
        let markers = self.markers.len();
        self.members_by_body.clear();
        self.members_by_body.extend(
            self.markers
                .iter()
                .map(|m| m.body_id)
                .chain(self.hulls.iter().map(|m| m.body_id))
                .enumerate()
                .map(|(at, body_id)| (body_id, at as u32)),
        );
        self.members_by_body.sort_unstable();
        debug_assert!(self.members_by_body.len() == markers + self.hulls.len());
        // A selection is kept only for a body that is still a member or flies in the tier (L9: freed bodies' go).
        let (by_body, tier) = (&self.members_by_body, &self.tier);
        self.latest_target.retain(|body_id, _| {
            by_body.binary_search_by_key(body_id, |e| e.0).is_ok() || tier.index_of(*body_id).is_some()
        });
    }

    // Calls `each` with the attributes of every member of body `body_id` that has them read.
    pub(super) fn for_attrs_of(&mut self, body_id: i64, mut each: impl FnMut(&mut Attrs)) {
        let first = self.members_by_body.partition_point(|e| e.0 < body_id);
        let markers = self.markers.len();
        for &(body, at) in &self.members_by_body[first..] {
            if body != body_id {
                break;
            }
            let at = at as usize;
            let m = if at < markers {
                &mut self.markers[at]
            } else {
                &mut self.hulls[at - markers]
            };
            if let Some(a) = m.attrs.as_mut() {
                each(a);
            }
        }
    }
}

impl ScsSimCore {
    // `body` as a rigid body that flies, none for any other node, and its body in Jolt. A hull tied to the World's anchor (a station
    // built as a capital) is as solid as any, but it goes nowhere.
    fn flying(&mut self, body: &Gd<Node3D>) -> (Option<Gd<RigidBody3D>>, Rid) {
        let Ok(rigid) = body.clone().try_cast::<RigidBody3D>() else {
            return (None, Rid::Invalid);
        };
        let rid = rigid.get_rid();
        let anchored = &self.names.get_or_insert_with(Names::new).anchored_group;
        (if rigid.is_in_group(anchored) { None } else { Some(rigid) }, rid)
    }
}
