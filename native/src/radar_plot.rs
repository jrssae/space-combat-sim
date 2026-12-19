// The shell around the radar kernel (M4-T23): `RadarModel.plot` hands its packed contacts here once a frame.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::radar_kernel::{self, Plot};

/// The radar sphere's plot for the HUD (`RadarModel.plot`, M4-T23). Stateless but for its scratch.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsRadarPlot {
    plot: Plot,
    base: Base<RefCounted>,
}

#[godot_api]
impl ScsRadarPlot {
    /// The plot of contacts `ids` at World `positions` with broadcast `reach`, each of faction `faction_ix` (an index into
    /// `faction_relations`, how the viewer regards each faction as `Factions.Relation`), mark `marks` (`Targetable.RadarMark`)
    /// and extent `extents` (a station's bounding radius, m), seen from a ship at `own_position` with attitude `own_basis`,
    /// `selected_id` drawn last: `[order (contact indices, far to near), their ids, points, ranges, colours, rims, point units,
    /// stalk units (foot, point), stalk colours, selected index, categories, shapes, extents (a station's half-size on a unit
    /// radar, `radar_kernel::extent_on_radar`)]`. Each contact's colour is its category's in `palette` (in `TargetCategories.Category` order),
    /// never its hull's. A contact beyond `ident_range_m` with no reach is unknown (M5-T25), unless it is
    /// `known_id`. Columns of different lengths, a faction index outside the relations or a palette short of a category are
    /// refused with an error and an empty plot (code review, M5-T47), never truncated or painted a stand-in colour.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn plot(
        &mut self,
        ids: PackedInt64Array,
        positions: PackedVector3Array,
        reach: PackedFloat64Array,
        faction_ix: PackedInt32Array,
        marks: PackedByteArray,
        extents: PackedFloat64Array,
        faction_relations: PackedByteArray,
        palette: PackedColorArray,
        own_position: Vector3,
        own_basis: Basis,
        selected_id: i64,
        ident_range_m: f64,
        known_id: i64,
    ) -> VarArray {
        let contacts = radar_kernel::Contacts {
            ids: ids.as_slice(),
            positions: positions.as_slice(),
            reach: reach.as_slice(),
            faction_ix: faction_ix.as_slice(),
            marks: marks.as_slice(),
            extents: extents.as_slice(),
            faction_relations: faction_relations.as_slice(),
        };
        let plotted = palette.len() >= radar_kernel::CATEGORIES
            && radar_kernel::plot(
                &contacts,
                own_position,
                &own_basis,
                selected_id,
                ident_range_m,
                known_id,
                &mut self.plot,
            );
        if !plotted {
            godot_error!(
                "ScsRadarPlot.plot: columns do not line up (ids {}, positions {}, reach {}, faction_ix {}, marks {}, extents {}), a \
                 faction index is outside the {} relations, or the palette holds {} colours of {}; nothing plotted",
                ids.len(),
                positions.len(),
                reach.len(),
                faction_ix.len(),
                marks.len(),
                extents.len(),
                faction_relations.len(),
                palette.len(),
                radar_kernel::CATEGORIES
            );
            self.plot = Plot::default();
            self.plot.selected = -1;
            return Self::empty_result();
        }
        let p = &self.plot;
        let colours = palette.as_slice();
        let id_list = ids.as_slice();
        let m = p.order.len();
        let mut order = PackedInt32Array::new();
        let mut drawn_ids = PackedInt64Array::new();
        let mut cols = PackedColorArray::new();
        let mut stalk_cols = PackedColorArray::new();
        let mut units = PackedVector2Array::new();
        let mut stalks = PackedVector2Array::new();
        order.resize(m);
        drawn_ids.resize(m);
        cols.resize(m);
        stalk_cols.resize(m);
        units.resize(m);
        stalks.resize(2 * m);
        let (order_s, ids_s, cols_s) = (order.as_mut_slice(), drawn_ids.as_mut_slice(), cols.as_mut_slice());
        let (stalk_cols_s, units_s, stalks_s) = (stalk_cols.as_mut_slice(), units.as_mut_slice(), stalks.as_mut_slice());
        for (k, &i) in p.order.iter().enumerate() {
            let c = colours[p.categories[k] as usize];
            let (ux, uy) = p.units[k];
            order_s[k] = i as i32;
            ids_s[k] = id_list[i as usize];
            cols_s[k] = c;
            stalk_cols_s[k] = Color::from_rgba(c.r, c.g, c.b, 0.5);
            units_s[k] = Vector2::new(ux, uy);
            stalks_s[2 * k] = Vector2::new(p.feet[k].0, p.feet[k].1);
            stalks_s[2 * k + 1] = Vector2::new(ux, uy);
        }
        let mut out = VarArray::new();
        out.push(&order.to_variant());
        out.push(&drawn_ids.to_variant());
        out.push(&PackedVector3Array::from(p.points.as_slice()).to_variant());
        out.push(&PackedFloat64Array::from(p.ranges.as_slice()).to_variant());
        out.push(&cols.to_variant());
        out.push(&PackedByteArray::from(p.rims.as_slice()).to_variant());
        out.push(&units.to_variant());
        out.push(&stalks.to_variant());
        out.push(&stalk_cols.to_variant());
        out.push(&i64::from(p.selected).to_variant());
        out.push(&PackedByteArray::from(p.categories.as_slice()).to_variant());
        out.push(&PackedByteArray::from(p.shapes.as_slice()).to_variant());
        out.push(&PackedFloat32Array::from(p.extents.as_slice()).to_variant());
        out
    }

    /// The multimesh buffers of a plot's marks on a screen radar (`radar_kernel::fill_dots`): `[plain buffers (one per
    /// shape), plain counts, rim buffers (one per shape), rim counts, backing buffer, backing count]`. `units`, `colours`,
    /// `shapes`, `rims` and `extents` are the plot's; a station's mark takes `mark_scale` for a mesh `station_half_width` wide; `held` the multimeshes' instance counts now (the plain ones by shape, the rim ones
    /// by shape, the backing), so a buffer comes sized for the multimesh that will hold it (`grown_capacity`) and the painter
    /// hands it over whole. An empty buffer for no marks.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn dot_buffers(
        &self,
        units: PackedVector2Array,
        colours: PackedColorArray,
        shapes: PackedByteArray,
        rims: PackedByteArray,
        extents: PackedFloat32Array,
        selected_index: i64,
        centre: Vector2,
        radius_px: f64,
        backing_radius: f64,
        dot_radius: f64,
        station_half_width: f64,
        backing_colour: Color,
        backings: bool,
        held: PackedInt32Array,
    ) -> VarArray {
        let n = units.len().min(colours.len()).min(shapes.len()).min(rims.len());
        let selected = i32::try_from(selected_index).unwrap_or(-1);
        let counts = radar_kernel::dot_counts(&shapes.as_slice()[..n], &rims.as_slice()[..n], selected, backings);
        let held_of = |k: usize| held.as_slice().get(k).map_or(0, |&h| h.max(0) as usize);
        let sized = |count: usize, k: usize| {
            let mut buffer = PackedFloat32Array::new();
            buffer.resize(radar_kernel::grown_capacity(held_of(k), count) * radar_kernel::DOT_STRIDE);
            buffer
        };
        let shapes_n = radar_kernel::SHAPES;
        let mut plain: Vec<PackedFloat32Array> = (0..shapes_n).map(|s| sized(counts.plain[s], s)).collect();
        let mut rim: Vec<PackedFloat32Array> = (0..shapes_n).map(|s| sized(counts.rim[s], shapes_n + s)).collect();
        let mut backing = sized(counts.backing, 2 * shapes_n);
        {
            let mut buffers = radar_kernel::DotBuffers {
                plain: plain.iter_mut().map(|b| b.as_mut_slice()).collect(),
                rim: rim.iter_mut().map(|b| b.as_mut_slice()).collect(),
                backing: backing.as_mut_slice(),
            };
            radar_kernel::fill_dots(
                &units.as_slice()[..n],
                &colours.as_slice()[..n],
                &shapes.as_slice()[..n],
                &rims.as_slice()[..n],
                extents.as_slice(),
                selected,
                centre,
                radius_px as f32,
                (backing_radius as f32, dot_radius as f32, station_half_width as f32),
                backing_colour,
                &mut buffers,
            );
        }
        let as_array = |buffers: &[PackedFloat32Array]| {
            let mut out = VarArray::new();
            for b in buffers {
                out.push(&b.to_variant());
            }
            out
        };
        let as_counts = |c: &[usize; radar_kernel::SHAPES]| PackedInt32Array::from_iter(c.iter().map(|&k| k as i32));
        let mut out = VarArray::new();
        out.push(&as_array(&plain).to_variant());
        out.push(&as_counts(&counts.plain).to_variant());
        out.push(&as_array(&rim).to_variant());
        out.push(&as_counts(&counts.rim).to_variant());
        out.push(&backing.to_variant());
        out.push(&(counts.backing as i64).to_variant());
        out
    }

    /// The scale of a mark that spans `extent` of a unit radar (a plot's `extents`), on a radar of `radius_px`, for a mesh
    /// `half_width` wide (`radar_kernel::mark_scale`): `dot_radius` for no extent, the station's real size up to its cap.
    #[func]
    fn mark_scale(&self, extent: f64, radius_px: f64, dot_radius: f64, half_width: f64) -> f64 {
        f64::from(radar_kernel::mark_scale(extent as f32, radius_px as f32, dot_radius as f32, half_width as f32))
    }
}

impl ScsRadarPlot {
    // A plot with nothing drawn, in `plot`'s shape.
    fn empty_result() -> VarArray {
        let mut out = VarArray::new();
        out.push(&PackedInt32Array::new().to_variant());
        out.push(&PackedInt64Array::new().to_variant());
        out.push(&PackedVector3Array::new().to_variant());
        out.push(&PackedFloat64Array::new().to_variant());
        out.push(&PackedColorArray::new().to_variant());
        out.push(&PackedByteArray::new().to_variant());
        out.push(&PackedVector2Array::new().to_variant());
        out.push(&PackedVector2Array::new().to_variant());
        out.push(&PackedColorArray::new().to_variant());
        out.push(&(-1_i64).to_variant());
        out.push(&PackedByteArray::new().to_variant());
        out.push(&PackedByteArray::new().to_variant());
        out.push(&PackedFloat32Array::new().to_variant());
        out
    }
}

