// The shell around a station's radar outline (`radar_outline`): the pieces of one big hull, handed over once.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::radar_kernel::radius_for_range;
use crate::radar_outline::{self, Block, Outline};
use crate::rows::Surface;
use crate::surface;

/// One station's hull for the player's radar, in the pieces that move on their own (its frame, its drum).
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsRadarHull {
    pieces: Vec<(Surface, Vec<Block>)>,
    base: Base<RefCounted>,
}

#[godot_api]
impl ScsRadarHull {
    /// Adds a piece by its hit volumes (`surface::VOLUME_LEN` numbers each) and the convex hulls they are fitted to
    /// (`surface::add_hulls`), in its own body frame.
    #[func]
    fn add_piece(&mut self, volumes: PackedFloat64Array, hulls: PackedFloat64Array) {
        let mut made = surface::from_packed(volumes.as_slice(), 0.0);
        surface::add_hulls(&mut made, hulls.as_slice());
        let blocks = radar_outline::blocks(&made);
        self.pieces.push((made, blocks));
    }

    /// How many blocks the outline is drawn from (tests).
    #[func]
    fn block_count(&self) -> i64 {
        self.pieces.iter().map(|(_, b)| b.len() as i64).sum()
    }

    /// The point of the hull nearest World point `p`, its pieces at `places` now (their order); `p` itself for a hull without volumes.
    #[func]
    fn nearest(&self, places: Array<Transform3D>, p: Vector3) -> Vector3 {
        let mut best = (f64::INFINITY, p);
        for ((made, _), place) in self.pieces.iter().zip(places.iter_shared()) {
            if let Some((d, q, _)) = surface::nearest(made, surface::into_body(&place.basis, place.origin, p))
                && d < best.0
            {
                best = (d, surface::from_body(&place.basis, place.origin, q));
            }
        }
        best.1
    }

    /// The point of the skin a tool at World point `p` is nearest to (`surface::nearest_skin`): `[how far, which piece it is on, the point
    /// in that piece's frame (three numbers)]`; empty for a hull without volumes.
    #[func]
    fn nearest_skin(&self, places: Array<Transform3D>, p: Vector3) -> PackedFloat64Array {
        let mut best: Option<[f64; 5]> = None;
        for (i, ((made, _), place)) in self.pieces.iter().zip(places.iter_shared()).enumerate() {
            if let Some((d, q)) = surface::nearest_skin(made, surface::into_body(&place.basis, place.origin, p))
                && best.is_none_or(|b| d < b[0])
            {
                best = Some([d, i as f64, q[0], q[1], q[2]]);
            }
        }
        best.map_or_else(PackedFloat64Array::new, |b| PackedFloat64Array::from(b.as_slice()))
    }

    /// The outline as a ship at `own_position` with attitude `own_basis`, `near_m` from the hull, has it on its radar: `[points on a unit
    /// radar, how many each convex polygon has]`, nothing of it nearer to the center than the hull is.
    #[func]
    fn outline(&self, places: Array<Transform3D>, own_position: Vector3, own_basis: Basis, near_m: f64) -> VarArray {
        let mut out = Outline::default();
        for ((_, blocks), place) in self.pieces.iter().zip(places.iter_shared()) {
            radar_outline::add_outline(blocks, &place.basis, place.origin, own_position, &own_basis, &mut out);
        }
        let out = radar_outline::clear(out, radius_for_range(near_m) as f32);
        varray![&PackedVector2Array::from(out.points.as_slice()), &PackedInt32Array::from(out.counts.as_slice())]
    }

    /// An outline on a radar of `radius_px` at `centre` as `[points, triangle indices]`, each polygon grown by `grow_px`.
    #[func]
    fn triangles(points: PackedVector2Array, counts: PackedInt32Array, centre: Vector2, radius_px: f64, grow_px: f64) -> VarArray {
        let (at, indices) = radar_outline::triangles(points.as_slice(), counts.as_slice(), centre, radius_px as f32, grow_px as f32);
        varray![&PackedVector2Array::from(at.as_slice()), &PackedInt32Array::from(indices.as_slice())]
    }
}
