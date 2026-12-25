// The core's shell around how the low-attention tier's rows are drawn (`tier_draw.rs`): GDScript describes each look once
// and each ship's own marks and gun poses at its demotion, and has every batch filled and handed to the renderer once a frame.
use godot::classes::RenderingServer;
use godot::classes::rendering_server::MultimeshTransformFormat;
use godot::prelude::*;

use crate::rotors::Pose;
use crate::sim_core::ScsSimCore;
use crate::tier_draw::{self, Level, Look, Part, Swap, View};

/// Floats a level of a swap and a part of a look take in `tier_set_look`'s arrays (`FarHullLook` packs them).
const SWAP_LEN: usize = 7;
const PART_LEN: usize = 27;

/// Where a batch's instances go: how many its multimesh has room for and how many of them it shows.
#[derive(Clone)]
pub(crate) struct BatchMesh {
    multimesh: Rid,
    room: usize,
    shown: usize,
}

fn vector(v: &[f64]) -> Vector3 {
    Vector3::new(v[0] as f32, v[1] as f32, v[2] as f32)
}

// An index as the arrays hold it: below zero for none.
fn place(v: f64) -> Option<usize> {
    (v >= 0.0).then_some(v as usize)
}

fn pose(t: Transform3D) -> Pose {
    (t.basis, t.origin)
}

// A part of a look, `far` 0 for one of the full hull's and else its level, from 1: `[batch, swap, far, section, held, end_m, reach, tinted, middle (3), basis by rows (9), origin (3), custom (4)]`.
fn part_of(v: &[f64]) -> Part {
    Part {
        batch: v[0].max(0.0) as usize,
        section: place(v[3]),
        held: place(v[4]),
        at: (Basis { rows: [vector(&v[11..]), vector(&v[14..]), vector(&v[17..])] }, vector(&v[20..])),
        middle: vector(&v[8..]),
        reach: v[6] as f32,
        end_m: v[5],
        custom: [v[23] as f32, v[24] as f32, v[25] as f32, v[26] as f32],
        tinted: v[7] != 0.0,
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// What the rows of far hull class `class` are drawn with: rotating sections, each its place among the ship's turning pieces, the pieces'
    /// swaps to their far levels as `[section, middle (3), from m, to m, level]`, where level 0 starts the next piece's and the others follow
    /// it, and the meshes as `part_of` reads them.
    #[func]
    fn tier_set_look(&mut self, class: i64, sections: PackedInt32Array, swaps: PackedFloat64Array, parts: PackedFloat64Array) {
        let Ok(class) = usize::try_from(class) else {
            return;
        };
        let mut look = Look { sections: sections.as_slice().iter().map(|&k| k.max(0) as usize).collect(), ..Look::default() };
        for v in swaps.as_slice().chunks_exact(SWAP_LEN) {
            if v[6] == 0.0 {
                look.swaps.push(Swap { section: place(v[0]), near: Vec::new(), levels: Vec::new() });
            }
            if let Some(swap) = look.swaps.last_mut() {
                swap.levels.push(Level { middle: vector(&v[1..]), from_m: v[4], to_m: v[5], parts: Vec::new() });
            }
        }
        for v in parts.as_slice().chunks_exact(PART_LEN) {
            match place(v[1]).and_then(|k| look.swaps.get_mut(k)) {
                Some(swap) => match place(v[2] - 1.0).and_then(|k| swap.levels.get_mut(k)) {
                    Some(level) => level.parts.push(part_of(v)),
                    None => swap.near.push(part_of(v)),
                },
                None => look.loose.push(part_of(v)),
            }
        }
        if self.tier_looks.len() <= class {
            self.tier_looks.resize_with(class + 1, Look::default);
        }
        self.tier_looks[class] = look;
    }

    /// What of body `body_id`'s look is its own: its coloring `tint`, the poses its guns are held in, and its marks, unit quads
    /// each with its batch and the swap that hides it, -1 for none (`marks`, in pairs), its pose and its custom data.
    #[func]
    fn tier_set_own(
        &mut self,
        body_id: i64,
        tint: f64,
        held: Array<Transform3D>,
        marks: PackedInt32Array,
        mark_poses: Array<Transform3D>,
        mark_customs: PackedColorArray,
    ) -> bool {
        let Some(i) = self.tier.index_of(body_id) else {
            return false;
        };
        let own = &mut self.tier.own[i];
        own.tint = tint as f32;
        own.held = held.iter_shared().map(pose).collect();
        own.marks = marks
            .as_slice()
            .chunks_exact(2)
            .zip(mark_poses.iter_shared())
            .zip(mark_customs.as_slice())
            .map(|((of, at), c)| {
                let side = at.basis.col_a() + at.basis.col_b();
                let part = Part {
                    batch: of[0].max(0) as usize,
                    section: None,
                    held: None,
                    at: pose(at),
                    middle: Vector3::ZERO,
                    reach: 0.5 * side.length(),
                    end_m: 0.0,
                    custom: [c.r, c.g, c.b, c.a],
                    tinted: false,
                };
                (usize::try_from(of[1]).ok(), part)
            })
            .collect();
        true
    }

    /// The multimesh batch `batch` fills.
    #[func]
    fn tier_set_batch(&mut self, batch: i64, multimesh: Rid) {
        let Ok(batch) = usize::try_from(batch) else {
            return;
        };
        if self.tier_meshes.len() <= batch {
            self.tier_meshes.resize(batch + 1, None);
        }
        self.tier_meshes[batch] = Some(BatchMesh { multimesh, room: 0, shown: 0 });
    }

    /// Fills every batch for the last view (`tier_set_view`) at `zoom`, its swaps `swap_scale` times as far out, at the rows' poses
    /// plus `offset`: how many rows are drawn as hulls, then the batches with any instance.
    #[func]
    fn tier_draw(&mut self, offset: Vector3, zoom: f64, swap_scale: f64) -> PackedInt32Array {
        let view = View { eye: self.tier_eye, zoom, swap_scale, offset };
        let shown = tier_draw::fill(&self.tier, &self.rotors, &self.tier_looks, &view, &mut self.tier_batches);
        let filled = self.tier_batches.data.iter().enumerate().filter(|(_, d)| !d.is_empty()).map(|(k, _)| k as i32);
        std::iter::once(shown as i32).chain(filled).collect()
    }

    /// Hands every filled batch to its multimesh. One that outgrows its room gets some to spare, so ships that come and go
    /// seldom make the renderer allocate.
    #[func]
    fn tier_upload(&mut self) {
        let mut server = RenderingServer::singleton();
        for ((data, (lo, hi)), mesh) in self.tier_batches.data.iter_mut().zip(&self.tier_batches.boxes).zip(&mut self.tier_meshes) {
            let count = data.len() / tier_draw::STRIDE;
            let Some(mesh) = mesh.as_mut().filter(|_| count > 0) else {
                continue;
            };
            if count > mesh.room {
                mesh.room = (count + count / 4).next_multiple_of(4);
                mesh.shown = 0;
                server
                    .multimesh_allocate_data_ex(mesh.multimesh, mesh.room as i32, MultimeshTransformFormat::TRANSFORM_3D)
                    .custom_data_format(true)
                    .done();
            }
            if count != mesh.shown {
                mesh.shown = count;
                server.multimesh_set_visible_instances(mesh.multimesh, count as i32);
            }
            let filled = data.len();
            data.resize(mesh.room * tier_draw::STRIDE, 0.0);
            let buffer = PackedFloat32Array::from(data.as_slice());
            data.truncate(filled);
            // The box first: without one of its own the renderer would work it out from every instance.
            server.multimesh_set_custom_aabb(mesh.multimesh, Aabb::new(*lo, *hi - *lo));
            server.multimesh_set_physics_interpolated(mesh.multimesh, false); // the node turns it on; the rows are interpolated already
            server.multimesh_set_buffer(mesh.multimesh, &buffer);
        }
    }

    /// Batch `batch`'s instances as last filled, `tier_draw::STRIDE` floats each, for the tests and readouts.
    #[func]
    fn tier_batch(&self, batch: i64) -> PackedFloat32Array {
        let data = usize::try_from(batch).ok().and_then(|k| self.tier_batches.data.get(k));
        data.map_or_else(PackedFloat32Array::new, |d| PackedFloat32Array::from(d.as_slice()))
    }

    /// The box round batch `batch`'s instances.
    #[func]
    fn tier_batch_box(&self, batch: i64) -> Aabb {
        let bounds = usize::try_from(batch).ok().and_then(|k| self.tier_batches.boxes.get(k));
        bounds.map_or_else(Aabb::default, |(lo, hi)| Aabb::new(*lo, *hi - *lo))
    }
}
