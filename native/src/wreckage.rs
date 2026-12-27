//! The pieces of broken-up big ships as the pilots see them. They are bodies in the engine only (no hits, no damage, no rows of the
//! scan), so `CapitalWrecks` names them here when a ship comes apart, and each launch of the brains reads where they are into rows
//! of their own. Nothing but the pilots' avoidance reads those.
use std::sync::Arc;

use godot::classes::RigidBody3D;
use godot::prelude::*;

use crate::brain::ScsBrains;
use crate::row_commands::against_rest;
use crate::rows::{ROLE_SURFACE, Rows, Surfaces};
use crate::surface::{self, VOLUME_LEN};

#[derive(Default)]
pub struct Wreckage {
    pieces: Vec<Gd<RigidBody3D>>,
    surfaces: Arc<Surfaces>,
}

impl Wreckage {
    // The bodies with how many of `packed`'s volumes (`surface::from_packed`) each has, in turn; one with none is left out.
    fn new(bodies: &Array<Gd<RigidBody3D>>, counts: &[i32], packed: &[f64]) -> Wreckage {
        let mut out = Wreckage::default();
        let mut surfaces = Surfaces::new();
        let mut at = 0;
        for (body, &count) in bodies.iter_shared().zip(counts) {
            let end = (at + count.max(0) as usize * VOLUME_LEN).min(packed.len());
            let made = surface::from_packed(&packed[at..end], 0.0);
            at = end;
            if !made.volumes.is_empty() {
                surfaces.insert(body.instance_id().to_i64(), Arc::new(made));
                out.pieces.push(body);
            }
        }
        out.surfaces = Arc::new(surfaces);
        out
    }

    /// The pieces still in the world, each a row with its boxes as its surface, then each again as a ball (`Rows::add_balls`); empty while no big ship has broken up.
    /// Their speeds are against the World's `rest`, as every other speed the brains read (`against_rest`).
    pub fn rows(&self, rest: Vector3) -> Rows {
        let mut rows = Rows::default();
        for piece in self.pieces.iter().filter(|p| p.is_instance_valid() && p.is_inside_tree()) {
            let id = piece.instance_id().to_i64();
            let at = piece.get_global_transform();
            rows.body_ids.push(id);
            rows.ids.push(id);
            rows.positions.push(at.origin);
            rows.bases.push(at.basis);
            rows.velocities.push(against_rest(piece.get_linear_velocity(), rest));
            rows.angular.push(piece.get_angular_velocity());
            rows.radii.push(self.surfaces.get(&id).map_or(0.0, |s| s.reach));
            rows.is_static.push(false);
            rows.roles.push(ROLE_SURFACE);
        }
        if !rows.ids.is_empty() {
            rows.surfaces = Some(Arc::clone(&self.surfaces));
            rows.add_balls();
        }
        rows
    }
}

#[godot_api(secondary)]
impl ScsBrains {
    /// The pieces of broken-up big ships the pilots keep off from now on: `bodies`, how many volumes each has, and the volumes
    /// (`surface::VOLUME_LEN` numbers each, in the body's frame). One that leaves the world is forgotten by itself.
    #[func]
    fn set_wrecks(&mut self, bodies: Array<Gd<RigidBody3D>>, counts: PackedInt32Array, packed: PackedFloat64Array) {
        self.wreckage = Wreckage::new(&bodies, counts.as_slice(), packed.as_slice());
    }

    /// How many pieces of wrecks the pilots see now.
    #[func]
    fn wreck_count(&self) -> i64 {
        self.wreck_rows().ids.len() as i64 / 2
    }
}
