//! The tick's sync points: the rows filled from the engine (`sync_in`, then `sync_bolts`), the touched bodies read
//! again, the rows written back and the rebase shift.

use std::sync::Arc;

use godot::prelude::*;

use crate::rows::ROLE_SURFACE;
use crate::v3::add;

use super::{FLAG_HULL_ACTIVE, FLAG_LATE, FLAG_TIER, Names, ScsSimCore};
use super::reads::{hull_only_active, marker_active};

// A wall clock read in laps, for the readouts.
struct PartClock(std::time::Instant);

#[godot_api(secondary)]
impl ScsSimCore {
    /// How many `sync_in` calls ran.
    #[func]
    pub fn syncs(&self) -> i64 {
        self.syncs as i64
    }

    /// The sim clock's tick count (`SimClock.ticks`, ticks since its last reset) for the coming sync: the tier's beat and the
    /// seeded rolls and spreads count on it, so a scene plays the same however its first frames fell. The core's
    /// own sync count also holds whatever ticks a scene ran before its clock started, which differ with a slow load or a
    /// process's first scene. Negative: back to the sync count.
    #[func]
    pub fn set_sim_tick(&mut self, tick: i64) {
        self.sim_tick = (tick >= 0).then_some(tick);
    }

    /// The tick the beats and seeded rolls use now: the sim clock's, or the sync count when no clock was given (unit tests
    /// driving the core by hand).
    pub(crate) fn clock_tick(&self) -> i64 {
        self.sim_tick.unwrap_or_else(|| self.syncs())
    }

    /// The tick's first sync point: builds this tick's rows from the bodies, the statics after the bodies, and keeps only
    /// the owned bolts (`ScsBoltSync` reads the node bolts after it). `tick` stamps the rows. Returns the body row count.
    #[func]
    pub fn sync_in(&mut self, tick: i64, delta: f64) -> i64 {
        if self.open {
            self.close_tick();
        }
        // The owned bolts a hit spent last tick go now, as a spent node is gone by its next tick.
        crate::bolt_kernels::drop_spent(&mut self.bolts);
        self.open = true;
        self.tick = tick;
        self.syncs += 1;
        self.rows_version += 1;
        let mut clock = PartClock::new();
        // The tier's integration for the current tick. The body rows read below are a tick older, so a tier row
        // leads them by one tick's motion; a demote and promote pair still steps the ship exactly once a tick.
        self.tier_step(delta);
        self.sync_parts[0] = clock.lap();
        let now = self.syncs;
        let mut rows = std::mem::take(&mut self.rows);
        rows.clear();
        self.row_name_ids.clear();
        self.row_rids.clear();
        self.row_ranks.clear();
        self.compact_names();
        self.seen.clear();
        self.parked_since_sync.clear();
        let cached = !self.activity_dirty;
        let mut markers = std::mem::take(&mut self.markers);
        for m in markers.iter_mut() {
            // A body's activity is checked again only when it was touched (hidden, shown, destroyed) or first seen; the facade's events cover every change the pool and the resolvers make.
            if !cached || !m.active_known || self.touched.contains(&m.body_id) {
                m.active = marker_active(m, &mut self.sync_reads);
                m.active_known = true;
            }
            if !m.active {
                m.active_at = 0; // out of play: when it comes back it is a new row
                continue;
            }
            if !self.seen.insert(m.body_id) {
                continue;
            }
            self.fresh_attrs(m, now);
            self.push_member(&mut rows, m);
        }
        self.markers = markers;
        self.activity_dirty = false;
        let mut hulls = std::mem::take(&mut self.hulls);
        for m in hulls.iter_mut() {
            if self.seen.contains(&m.body_id) {
                continue;
            }
            // As for the markers: checked again only when touched or first asked. A body whose marker turned
            // inactive was touched for it, so its hull is checked in that same sync.
            if !cached || !m.active_known || self.touched.contains(&m.body_id) {
                let names = self.names.get_or_insert_with(Names::new);
                m.active = hull_only_active(m, names, &mut self.sync_reads);
                m.active_known = true;
            }
            if !m.active {
                m.active_at = 0;
                continue;
            }
            self.seen.insert(m.body_id);
            self.fresh_attrs(m, now);
            self.push_member(&mut rows, m);
        }
        self.hulls = hulls;
        rows.node_count = rows.body_ids.len();
        self.sync_parts[1] = clock.lap();
        rows.extend_from(&self.static_block);
        self.statics_current = true;
        let with_statics = rows.body_ids.len();
        self.row_name_ids.resize(with_statics, 0);
        self.row_rids.resize(with_statics, Rid::Invalid);
        self.row_ranks.resize(with_statics, i64::MAX);
        self.sync_parts[2] = clock.lap();
        // The tier's rows after the statics: contacts to the brains, out of the scan GDScript builds.
        let tier_base = rows.body_ids.len();
        self.tier.append_to(&mut rows);
        for (k, body_id) in self.tier.body_ids.iter().enumerate() {
            rows.flags[tier_base + k] |= self.disguise_bits(*body_id);
        }
        // The tier's capitals keep their rotating sections: a shot meets them where they stand.
        for i in (0..self.tier.len()).filter(|&i| self.tier.roles[i] == ROLE_SURFACE) {
            let hull = (self.tier.bases[i], self.tier.positions[i]);
            self.rotors.far_parts(self.tier.body_ids[i], &hull, self.tier.velocities[i], &mut rows.far_parts);
        }
        rows.far_parts.sort_unstable_by_key(|p| p.body);
        // A tier ship's selection is its own: its brain sees what it holds, as a near brain does.
        for (k, body_id) in self.tier.body_ids.iter().enumerate() {
            if let Some(&target) = self.latest_target.get(body_id) {
                rows.target_ids[tier_base + k] = target;
            }
        }
        self.row_name_ids.extend_from_slice(&self.tier_name_ids);
        self.row_rids.resize(rows.body_ids.len(), Rid::Invalid);
        self.row_ranks.resize(rows.body_ids.len(), i64::MAX);
        self.rows = rows;
        self.touched.clear();
        self.sync_parts[3] = clock.lap();
        self.index_rows();
        self.sync_parts[4] = clock.lap();
        self.bolts.truncate_to_owned();
        self.rows.node_count as i64
    }

    /// The last first sync's parts, wall-clock microseconds: `[tier step, bodies, statics, tier rows, lookups]` (readouts
    /// only).
    #[func]
    fn sync_parts_us(&self) -> PackedInt64Array {
        PackedInt64Array::from(&self.sync_parts[..])
    }

    /// The tick's later sync point (the hit resolver's, after the bolts moved): reads the bodies that were touched since
    /// the first sync again (a ship back from the pool gets its row now, a parked one loses its hull) and keeps only the
    /// owned bolts for `ScsBoltSync` to read the node bolts after. Returns the bolt row count.
    #[func]
    pub fn sync_bolts(&mut self) -> i64 {
        if !self.touched.is_empty() {
            self.resync_touched();
        }
        self.bolts.truncate_to_owned();
        self.bolts.ids.len() as i64
    }

    /// Reads the bodies touched since the last sync point again (a hull destroyed by the hit resolver leaves the ram
    /// resolver's rows), without reading the bolts. Returns how many were touched.
    #[func]
    pub fn resync_touched_now(&mut self) -> i64 {
        let touched = self.touched.len() as i64;
        if touched > 0 {
            self.resync_touched();
        }
        touched
    }

    /// Bodies touched since the last sync point and not read again yet.
    #[func]
    fn touched_count(&self) -> i64 {
        self.touched.len() as i64
    }

    /// The tick's last point: closes the tick's engine-call count. The seam where later tasks write rows back.
    #[func]
    pub fn sync_out(&mut self) {
        self.close_tick();
    }

    /// Moves every node and bolt row by `offset`, as the World's rebase moved their nodes; the static rows are taken again
    /// from `StaticRows` at the next sync.
    #[func]
    pub fn shift(&mut self, offset: Vector3) {
        self.rows_version += 1;
        for i in 0..self.rows.positions.len() {
            if self.rows.handles[i] != 0 {
                self.rows.positions[i] = add(self.rows.positions[i], offset);
            }
        }
        for p in self.bolts.positions.iter_mut() {
            *p = add(*p, offset);
        }
        for p in self.rows.far_parts.iter_mut() {
            p.origin = add(p.origin, offset);
        }
        self.tier.shift(offset);
    }

    /// Engine calls of the last closed tick: `[sync, fallbacks]`: the sync points' reads, which grow with the bodies and
    /// bolts, and the flight step's reads of the physics server for ships without a row. The kernels make none: they live
    /// in `kernels/`, which holds no engine type (`test_sim_core` reads its files).
    #[func]
    pub fn engine_calls(&self) -> PackedInt64Array {
        PackedInt64Array::from(&self.last_calls[..])
    }

    /// Counts the flight step's fallback reads of the physics server (a ship without a row this tick).
    #[func]
    pub fn note_fallback_read(&mut self, calls: i64) {
        self.fallback_reads += calls;
    }

    /// A velocity rebase's part in the rows (D64): every velocity the core holds between sync points loses `dv`,
    /// and the rows count as moved, so a think taken before it is declined as for a rebase.
    pub(crate) fn boost_rows(&mut self, dv: Vector3) {
        self.rows_version += 1;
        self.rows.boost(dv);
        self.bolts.boost(dv);
        self.tier.boost(dv);
        self.capitals.boost(dv);
    }
}

impl ScsSimCore {
    // Reads the bodies touched since the first sync again: a row in place, or a new row at the end for a body that turned
    // active since (a ship back from the pool).
    fn resync_touched(&mut self) {
        self.rows_version += 1;
        let now = self.syncs;
        let mut markers = std::mem::take(&mut self.markers);
        let mut hulls = std::mem::take(&mut self.hulls);
        let mut rows = std::mem::take(&mut self.rows);
        for m in markers.iter_mut().chain(hulls.iter_mut()) {
            if !self.touched.contains(&m.body_id) {
                continue;
            }
            let names = self.names.get_or_insert_with(Names::new);
            let active = if m.marker.is_some() {
                marker_active(m, &mut self.sync_reads)
            } else {
                hull_only_active(m, names, &mut self.sync_reads)
            };
            m.active = active;
            m.active_known = true;
            match self.row_of_id.get(&m.body_id).copied() {
                Some(r) if rows.handles[r as usize] == Self::handle(m) => {
                    let r = r as usize;
                    if active {
                        m.attrs = Some(self.read_attrs(m));
                        self.attribute_reads += 1;
                        self.refresh_member(&mut rows, r, m);
                    } else {
                        // Parked or destroyed since: the row stays (the scan's indices hold) but no kernel treats it as a hull.
                        rows.flags[r] &= !FLAG_HULL_ACTIVE;
                        self.parked_since_sync.insert(m.body_id);
                        m.active_at = 0;
                    }
                }
                Some(_) => {}
                None if active && !self.seen.contains(&m.body_id) => {
                    self.seen.insert(m.body_id);
                    self.fresh_attrs(m, now);
                    self.push_member(&mut rows, m);
                    let last = rows.flags.len() - 1;
                    rows.flags[last] |= FLAG_LATE;
                }
                None => {}
            }
        }
        self.markers = markers;
        self.hulls = hulls;
        self.rows = rows;
        self.touched.clear();
        self.index_rows();
    }

    // Rebuilds the lookups over the rows: by body id, by handle, by marker id (the kernels'), and the hull rows in the
    // resolvers' order.
    fn index_rows(&mut self) {
        if self.statics_current {
            let mut scratch = std::mem::take(&mut self.id_scratch);
            self.rows
                .index_ids_around(self.rows.node_count, &self.static_sorted, &mut scratch);
            self.id_scratch = scratch;
        } else {
            self.rows.index_ids();
        }
        self.row_of_id.clear();
        self.row_of_handle.clear();
        self.sweep_rows.clear();
        let mut ranked = std::mem::take(&mut self.hull_scratch);
        ranked.clear();
        for i in 0..self.rows.body_ids.len() {
            if self.rows.handles[i] == 0 {
                continue;
            }
            self.row_of_id.insert(self.rows.body_ids[i], i as u32);
            self.row_of_handle.insert(self.rows.handles[i], i as u32);
            if self.rows.flags[i] & FLAG_HULL_ACTIVE != 0 {
                ranked.push((self.row_ranks[i], i as u32));
            }
        }
        ranked.sort_unstable();
        self.hull_rows.clear();
        self.hull_rows.extend(ranked.iter().map(|&(_, i)| i));
        self.hull_scratch = ranked;
        self.sweep_rows.extend_from_slice(&self.hull_rows);
        self.sweep_rows.extend(
            (0..self.rows.body_ids.len())
                .filter(|&i| self.rows.flags[i] & FLAG_TIER != 0)
                .map(|i| i as u32),
        );
        self.mark_stealth();
        // The rows name their names through the table as it stands now.
        if self.names_stale || self.rows.names.is_none() {
            self.names_shared = Arc::new(self.name_table.clone());
            self.names_stale = false;
        }
        if !self
            .rows
            .names
            .as_ref()
            .is_some_and(|held| Arc::ptr_eq(held, &self.names_shared))
        {
            self.rows.names = Some(Arc::clone(&self.names_shared));
        }
        // The big hulls' surfaces as they stand.
        if !self
            .rows
            .surfaces
            .as_ref()
            .is_some_and(|held| Arc::ptr_eq(held, &self.surfaces))
        {
            self.rows.surfaces = Some(Arc::clone(&self.surfaces));
        }
        self.rows.mark_carried(|body| self.row_of_id.get(&body).copied());
    }

    fn close_tick(&mut self) {
        self.last_calls = [self.sync_reads, self.fallback_reads];
        self.sync_reads = 0;
        self.fallback_reads = 0;
        self.open = false;
    }
}

impl PartClock {
    fn new() -> Self {
        Self(std::time::Instant::now())
    }

    // Microseconds since the last lap.
    fn lap(&mut self) -> i64 {
        let now = std::time::Instant::now();
        let us = now.duration_since(self.0).as_micros() as i64;
        self.0 = now;
        us
    }
}
