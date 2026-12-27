//! The hit columns: the hull and sweep rows the resolvers read, and this tick's bolt hits on them.

use std::collections::HashMap;

use godot::prelude::*;

use crate::v3::{add, col_b, col_c, sub};

use super::{KIND_BEAM, KIND_INTERCEPT, ScsSimCore};

#[godot_api(secondary)]
impl ScsSimCore {
    /// How many hull rows there are (active hulls), without their columns.
    #[func]
    fn hull_count(&self) -> i64 {
        self.hull_rows.len() as i64
    }

    /// The hull rows (an active hull each, in the `damageable` group's order) as `[body_ids, hull_ids, rigid, positions,
    /// velocities, radii, bases, rigid_rows]`: the bases as three columns (x, y and z axes) a hull, and the indices of
    /// the rigid hulls among them. What the resolvers need beside the pairs.
    #[func]
    fn hull_columns(&self) -> VarArray {
        self.columns_of(&self.hull_rows)
    }

    // The columns of `list`'s hulls (`Rows::hull_at`'s indices), in its order (see `hull_columns`).
    fn columns_of(&self, list: &[u32]) -> VarArray {
        let r = &self.rows;
        let n = list.len();
        let mut body_ids = Vec::with_capacity(n);
        let mut hull_ids = Vec::with_capacity(n);
        let mut rigid = Vec::with_capacity(n);
        let mut positions = Vec::with_capacity(n);
        let mut velocities = Vec::with_capacity(n);
        let mut radii = Vec::with_capacity(n);
        let mut bases = Vec::with_capacity(n * 3);
        let mut rigid_rows: Vec<i32> = Vec::new();
        for (k, &j) in list.iter().enumerate() {
            let hull = r.hull_at(j);
            body_ids.push(hull.body);
            hull_ids.push(hull.hull);
            let is_rigid = r.rigid.get(j as usize).copied().unwrap_or(false);
            rigid.push(u8::from(is_rigid));
            if is_rigid {
                rigid_rows.push(k as i32);
            }
            positions.push(hull.origin);
            velocities.push(hull.velocity);
            radii.push(hull.radius);
            let b = hull.basis;
            bases.push(Vector3::new(b.rows[0].x, b.rows[1].x, b.rows[2].x));
            bases.push(col_b(b));
            bases.push(col_c(b));
        }
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(body_ids.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(hull_ids.as_slice()).to_variant());
        out.push(&PackedByteArray::from(rigid.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(positions.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(velocities.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(radii.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(bases.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(rigid_rows.as_slice()).to_variant());
        out
    }

    /// The bolts as `[ids, starts, ends, radii, kinds, beams, shooters, factions, damage, colors, spent, owned, velocities,
    /// last_steps, order]`: a bolt's segment this tick (`end - last_step` to `end`), its hit radius, its kind
    /// (`SimCore.KIND_*`), which bolts are beams, and what a hit lands with, which rows a hit already spent, how
    /// many rows at the front the core owns, the velocities and the steps themselves, and the bolts in launch order (the
    /// order the resolver lands hits in, as the node path's group order was).
    #[func]
    fn bolt_columns(&self) -> VarArray {
        let b = &self.bolts;
        let starts: Vec<Vector3> = (0..b.ids.len())
            .map(|i| sub(b.positions[i], b.last_steps[i]))
            .collect();
        let beams: Vec<i32> = (0..b.ids.len())
            .filter(|&i| b.kinds[i] == KIND_BEAM)
            .map(|i| i as i32)
            .collect();
        let factions: Array<StringName> = b
            .faction_ix
            .iter()
            .map(|&f| self.factions[f as usize].clone())
            .collect();
        let colors: Vec<Color> = b
            .colors
            .iter()
            .map(|c| Color::from_rgba(c[0], c[1], c[2], c[3]))
            .collect();
        let spent: Vec<u8> = b.spent.iter().map(|&s| u8::from(s)).collect();
        let mut out = VarArray::new();
        out.push(&PackedInt64Array::from(b.ids.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(starts.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(b.positions.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(b.radii.as_slice()).to_variant());
        out.push(&PackedByteArray::from(b.kinds.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(beams.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(b.shooters.as_slice()).to_variant());
        out.push(&factions.to_variant());
        out.push(&PackedFloat64Array::from(b.damage.as_slice()).to_variant());
        out.push(&PackedColorArray::from(colors.as_slice()).to_variant());
        out.push(&PackedByteArray::from(spent.as_slice()).to_variant());
        out.push(&(b.owned as i64).to_variant());
        out.push(&PackedVector3Array::from(b.velocities.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(b.last_steps.as_slice()).to_variant());
        out.push(
            &PackedInt32Array::from(crate::bolt_kernels::launch_order(b).as_slice()).to_variant(),
        );
        out
    }

    /// The hit resolver's bolts for one tick (L2): only the bolts with a live pair, in launch order, and what the
    /// narrow phase reads of them and of the hulls they pair with. `hull_keys` (`bolt * hulls + hull`, ascending, the
    /// hulls in the sweep's order (`swept`), as `pairs_core` gives them) lose the pairs of spent bolts and of a bolt with its own
    /// shooter's hull or one of its rotating sections (a capital's missiles leave through its drum); `rock_keys` (`bolt * rock_count + rock`) lose those of spent bolts. Returns `[index, id, start, end,
    /// radius, shooter, faction, damage, color, hull_first, hull_next, rock_first, rock_next, hull_slots, rock_keys, beams,
    /// beam_ids, owned, bolt_count, hull_body_ids, hull_ids, hull_positions, hull_velocities, hull_bases, hull_total]`: one
    /// entry per bolt kept in the first thirteen (ranges into `hull_slots` and `rock_keys`); per kept hull pair the paired
    /// hull's slot in the hull columns that follow (only hulls some kept pair names, bases three columns each); the beams'
    /// indices and ids; the rows the core owns, the bolt count and the hull count. Then, per kept hull pair, where along
    /// the bolt's tick it enters a big hull's surface (the station; -1 for any other hull, which GDScript sweeps
    /// itself): a pair whose bolt misses the surface is not kept, so 4 km of bounding sphere costs GDScript nothing. Last,
    /// per kept hull pair, the index of the surface volume it enters first (-1 for any other hull): a capital's hit lands
    /// on that volume's section.
    /// `delta` is the tick, the hull's own move across it taken off the bolt's end as the resolver does.
    #[func]
    fn hit_bolts(
        &self,
        hull_keys: PackedInt64Array,
        rock_keys: PackedInt64Array,
        rock_count: i64,
        delta: f64,
    ) -> VarArray {
        let b = &self.bolts;
        let n = b.ids.len();
        let hull_total = self.swept_count();
        let hulls = (hull_total as i64).max(1);
        let rocks = rock_count.max(1);
        // Each bolt's run of kept keys in the filtered lists.
        let mut kept_hulls: Vec<i32> = Vec::with_capacity(hull_keys.len());
        let mut kept_t: Vec<f64> = Vec::with_capacity(hull_keys.len());
        let mut kept_volume: Vec<i32> = Vec::with_capacity(hull_keys.len());
        let mut hull_range = vec![(0i32, 0i32); n];
        let mut slot_of_hull: HashMap<usize, i32> = HashMap::new();
        let mut hull_list: Vec<u32> = Vec::new();
        for &key in hull_keys.as_slice() {
            let i = (key / hulls) as usize;
            let j = (key - i as i64 * hulls) as usize;
            if i >= n || b.spent[i] || b.kinds[i] == KIND_INTERCEPT {
                continue;
            }
            let Some(index) = self.swept(j) else {
                continue;
            };
            // A ship's own bolts and missiles pass through its own hull and rotating sections.
            if self.rows.is_part_of(index as usize, b.shooters[i]) {
                continue;
            }
            let (surface_t, volume) = match self.rows.surface_at(index as usize) {
                Some(surface) => match self.surface_entry(surface, index, i, delta) {
                    Some((t, k)) => (t, k as i32),
                    None => continue, // the bolt passes the big hull's volumes
                },
                None if j >= self.sweep_rows.len() => continue, // a rotating section is nothing but its surface
                None => (-1.0, -1),
            };
            if hull_range[i].1 == hull_range[i].0 {
                hull_range[i] = (kept_hulls.len() as i32, kept_hulls.len() as i32);
            }
            let slot = *slot_of_hull.entry(j).or_insert_with(|| {
                hull_list.push(index);
                (hull_list.len() - 1) as i32
            });
            kept_hulls.push(slot);
            kept_t.push(surface_t);
            kept_volume.push(volume);
            hull_range[i].1 = kept_hulls.len() as i32;
        }
        let mut kept_rocks: Vec<i64> = Vec::with_capacity(rock_keys.len());
        let mut rock_range = vec![(0i32, 0i32); n];
        for &key in rock_keys.as_slice() {
            let i = (key / rocks) as usize;
            if i >= n || b.spent[i] || b.kinds[i] == KIND_INTERCEPT {
                continue;
            }
            if rock_range[i].1 == rock_range[i].0 {
                rock_range[i] = (kept_rocks.len() as i32, kept_rocks.len() as i32);
            }
            kept_rocks.push(key);
            rock_range[i].1 = kept_rocks.len() as i32;
        }
        let mut index = Vec::new();
        let mut ids = Vec::new();
        let mut starts = Vec::new();
        let mut ends = Vec::new();
        let mut radii = Vec::new();
        let mut shooters = Vec::new();
        let mut factions: Array<StringName> = Array::new();
        let mut damage = Vec::new();
        let mut colors = Vec::new();
        let (mut hf, mut hn, mut rf, mut rn) = (Vec::new(), Vec::new(), Vec::new(), Vec::new());
        for i in crate::bolt_kernels::launch_order(b) {
            let i = i as usize;
            let (h0, h1) = hull_range[i];
            let (r0, r1) = rock_range[i];
            if h0 == h1 && r0 == r1 {
                continue;
            }
            index.push(i as i32);
            ids.push(b.ids[i]);
            starts.push(sub(b.positions[i], b.last_steps[i]));
            ends.push(b.positions[i]);
            radii.push(b.radii[i]);
            shooters.push(b.shooters[i]);
            factions.push(&self.factions[b.faction_ix[i] as usize]);
            damage.push(b.damage[i]);
            let c = b.colors[i];
            colors.push(Color::from_rgba(c[0], c[1], c[2], c[3]));
            hf.push(h0);
            hn.push(h1);
            rf.push(r0);
            rn.push(r1);
        }
        let beams: Vec<i32> = (0..n)
            .filter(|&i| b.kinds[i] == KIND_BEAM)
            .map(|i| i as i32)
            .collect();
        let beam_ids: Vec<i64> = beams.iter().map(|&i| b.ids[i as usize]).collect();
        let mut out = VarArray::new();
        out.push(&PackedInt32Array::from(index.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(ids.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(starts.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(ends.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(radii.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(shooters.as_slice()).to_variant());
        out.push(&factions.to_variant());
        out.push(&PackedFloat64Array::from(damage.as_slice()).to_variant());
        out.push(&PackedColorArray::from(colors.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(hf.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(hn.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(rf.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(rn.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(kept_hulls.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(kept_rocks.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(beams.as_slice()).to_variant());
        out.push(&PackedInt64Array::from(beam_ids.as_slice()).to_variant());
        out.push(&(b.owned as i64).to_variant());
        out.push(&(n as i64).to_variant());
        let columns = self.columns_of(&hull_list);
        for k in [0, 1, 3, 4, 6] {
            out.push(&columns.at(k));
        }
        out.push(&(hull_total as i64).to_variant());
        out.push(&PackedFloat64Array::from(kept_t.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(kept_volume.as_slice()).to_variant());
        out
    }

    /// Bolt `index`'s kind and the renderer's look it is drawn with, as `kind + 256 x look`: what its hit throws off a hull.
    #[func]
    fn bolt_kind_look(&self, index: i64) -> i64 {
        let b = &self.bolts;
        let Some(i) = usize::try_from(index).ok().filter(|&i| i < b.kinds.len()) else {
            return i64::from(KIND_BEAM) + 256 * i64::from(crate::rows::LOOK_NONE);
        };
        i64::from(b.kinds[i]) + 256 * i64::from(b.looks[i])
    }

    /// The way out of volume `volume` of body `body_id`'s surface at `at` (body frame, just off it), of length 1; zero
    /// without that surface or for a point inside it.
    #[func]
    fn surface_normal(&self, body_id: i64, volume: i64, at: Vector3) -> Vector3 {
        let q = [f64::from(at.x), f64::from(at.y), f64::from(at.z)];
        let Some(v) = self
            .surfaces
            .get(&body_id)
            .and_then(|s| usize::try_from(volume).ok().and_then(|k| s.volumes.get(k)))
        else {
            return Vector3::ZERO;
        };
        let (_, near) = crate::surface::nearest_on(v, q);
        let out = Vector3::new((q[0] - near[0]) as f32, (q[1] - near[1]) as f32, (q[2] - near[2]) as f32);
        out.try_normalized().unwrap_or(Vector3::ZERO)
    }

    /// The bolts as the scan's `incoming_fire` arrays: `[positions, velocities, factions, shooters]`.
    #[func]
    fn bolt_scan(&self) -> VarArray {
        let b = &self.bolts;
        let factions: Array<StringName> = b
            .faction_ix
            .iter()
            .map(|&f| self.factions[f as usize].clone())
            .collect();
        let mut out = VarArray::new();
        out.push(&PackedVector3Array::from(b.positions.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(b.velocities.as_slice()).to_variant());
        out.push(&factions.to_variant());
        out.push(&PackedInt64Array::from(b.shooters.as_slice()).to_variant());
        out
    }
}

impl ScsSimCore {
    // How many hulls the hit sweep takes: the sweep rows, then the rotating sections of the tier's capitals.
    fn swept_count(&self) -> usize {
        self.sweep_rows.len() + self.rows.far_parts.len()
    }

    // The sweep's hull `k`, as `Rows::hull_at`'s index.
    fn swept(&self, k: usize) -> Option<u32> {
        match k.checked_sub(self.sweep_rows.len()) {
            None => Some(self.sweep_rows[k]),
            Some(part) => (part < self.rows.far_parts.len()).then(|| self.rows.part_index(part)),
        }
    }

    // Where bolt `i`'s path this tick enters `surface`, big hull `index`'s, as a fraction of it, and the volume it
    // enters (a capital's section), or none: the path taken into the hull's frame at its pose this tick, the hull's
    // own move off its end, as `HitResolver` does.
    fn surface_entry(&self, surface: &crate::rows::Surface, index: u32, i: usize, delta: f64) -> Option<(f64, usize)> {
        let b = &self.bolts;
        let start = sub(b.positions[i], b.last_steps[i]);
        let hull = self.rows.hull_at(index);
        let moved = add(hull.origin, crate::v3::scale(hull.velocity, delta as f32));
        let a = crate::surface::into_body(hull.basis, hull.origin, start);
        let end = crate::surface::into_body(hull.basis, moved, b.positions[i]);
        crate::surface::sweep(surface, a, end, b.radii[i])
    }
}
