// The core's shell around the big hulls' surfaces (M7-T06): GDScript hands a body's volumes over once (the station's frame
// and drum), the role column marks its row, and the hit sweep, the rams, avoidance, the fire lane and the brains read them
// from the rows. The maths is `surface`, engine-free.
use std::sync::Arc;

use godot::prelude::*;

use crate::rows::Surface;
use crate::sim_core::ScsSimCore;
use crate::solid_point;
use crate::surface;

/// The surfaces made last, each with the numbers it was made from: a ship of a kind seen before takes its copy of one, since finding the
/// faces of its hulls costs milliseconds.
#[derive(Default)]
pub(crate) struct Shapes(Vec<(PackedFloat64Array, PackedFloat64Array, Surface)>);

const SHAPES_KEPT: usize = 16;

impl Shapes {
    fn of(&mut self, packed: &PackedFloat64Array, hulls: &PackedFloat64Array) -> Surface {
        let same = |a: &PackedFloat64Array, b: &PackedFloat64Array| {
            a.len() == b.len() && a.as_slice().iter().zip(b.as_slice()).all(|(x, y)| x.to_bits() == y.to_bits())
        };
        if let Some(kept) = self.0.iter().find(|k| same(&k.0, packed) && same(&k.1, hulls)) {
            return kept.2.clone();
        }
        let mut made = surface::from_packed(packed.as_slice(), 0.0);
        surface::add_hulls(&mut made, hulls.as_slice());
        if self.0.len() == SHAPES_KEPT {
            self.0.remove(0);
        }
        self.0.push((packed.clone(), hulls.clone(), made.clone()));
        made
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// Gives body `body_id` a surface: its volumes (`surface::VOLUME_LEN` numbers each, in its body frame), the convex hulls
    /// some of them are fitted to (`surface::add_hulls`: volume index, point count, points; empty for none) and its spin
    /// (rad/s about its own +z). Its row reads the role at the next sync. Replaces what the body had, keeping its owner
    /// (`set_surface_owner`).
    #[func]
    fn set_surface(
        &mut self,
        body_id: i64,
        packed: PackedFloat64Array,
        hulls: PackedFloat64Array,
        spin_rad_s: f64,
    ) {
        let mut made = self.shapes.of(&packed, &hulls);
        made.spin_rad_s = if spin_rad_s.is_finite() { spin_rad_s } else { 0.0 };
        if let Some(had) = self.surfaces.get(&body_id) {
            made.port = had.port;
            made.named_by = had.named_by;
            made.turns = had.turns;
            made.vital = had.vital;
            made.middle = had.middle;
        }
        Arc::make_mut(&mut self.surfaces).insert(body_id, Arc::new(made));
        self.touch(body_id);
    }

    /// Replaces the volumes of body `body_id`'s surface from number `from` on (`surface::set_tail`; `packed` and `hulls` as
    /// `set_surface` takes them): the leaves of a door in the hull, told anew as they move. No-op without a surface.
    #[func]
    fn set_surface_tail(&mut self, body_id: i64, from: i64, packed: PackedFloat64Array, hulls: PackedFloat64Array) {
        if let Some(held) = Arc::make_mut(&mut self.surfaces).get_mut(&body_id) {
            surface::set_tail(Arc::make_mut(held), from.max(0) as usize, packed.as_slice(), hulls.as_slice());
        }
    }

    /// Says whose hull body `body_id`'s surface is (M7-T55): `named_by` the body whose row's name it goes by (0: its own),
    /// and whether it is a neutral port that shelters a fleeing civilian of any people. No-op without a surface.
    #[func]
    fn set_surface_owner(&mut self, body_id: i64, named_by: i64, port: bool) {
        if let Some(held) = Arc::make_mut(&mut self.surfaces).get_mut(&body_id) {
            let held = Arc::make_mut(held);
            held.named_by = named_by;
            held.port = port;
        }
    }

    /// Says where body `body_id` has its center of mass, body frame: it turns about that. No-op without a surface.
    #[func]
    fn set_surface_middle(&mut self, body_id: i64, at: Vector3) {
        if let Some(held) = Arc::make_mut(&mut self.surfaces).get_mut(&body_id) {
            Arc::make_mut(held).middle = at;
        }
    }

    /// Names the middle of the part of body `body_id`'s hull whose loss ends the fight, body frame. No-op without a surface.
    #[func]
    fn set_surface_vital(&mut self, body_id: i64, at: Vector3) {
        if let Some(held) = Arc::make_mut(&mut self.surfaces).get_mut(&body_id) {
            Arc::make_mut(held).vital = Some(at);
        }
    }

    /// Where a hull of `packed` volumes and `hulls` (as `set_surface` takes them) is surely solid, body frame: a point inside
    /// each volume, in order, then the solid spot nearest each of `places` (`solid_point::points`).
    #[func]
    fn solid_points(packed: PackedFloat64Array, hulls: PackedFloat64Array, places: PackedVector3Array) -> PackedVector3Array {
        let wide: Vec<[f64; 3]> = places.as_slice().iter().map(|p| [f64::from(p.x), f64::from(p.y), f64::from(p.z)]).collect();
        solid_point::points(packed.as_slice(), hulls.as_slice(), &wide)
            .iter()
            .map(|p| Vector3::new(p[0] as f32, p[1] as f32, p[2] as f32))
            .collect()
    }

    /// Takes body `body_id`'s surface away (its row is an ordinary hull again from the next sync).
    #[func]
    fn clear_surface(&mut self, body_id: i64) {
        if Arc::make_mut(&mut self.surfaces).remove(&body_id).is_some() {
            self.touch(body_id);
        }
    }

    /// How many bodies have a surface, and how many volumes body `body_id`'s has (0 without one).
    #[func]
    fn surface_count(&self) -> i64 {
        self.surfaces.len() as i64
    }

    #[func]
    fn surface_volume_count(&self, body_id: i64) -> i64 {
        self.surfaces
            .get(&body_id)
            .map_or(0, |s| s.volumes.len() as i64)
    }

    /// The distance from World point `p` to row `body_id`'s surface as its row stands (INF when the body has no row or
    /// no surface): what the brains measure ranges to.
    #[func]
    fn surface_distance(&self, body_id: i64, p: Vector3) -> f64 {
        (0..self.rows.body_ids.len())
            .find(|&j| self.rows.body_ids[j] == body_id)
            .and_then(|j| surface::nearest_of_row(&self.rows, j, p))
            .map_or(f64::INFINITY, |(_, d)| d)
    }
}
