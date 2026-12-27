//! The jumpgates' arms as the computer's pilots and captains see them. A gate is no ship and has no row of the scan, so `GateArms` names
//! its body here with the boxes of its arms, and each launch of the brains reads where it is into rows of their own. Nothing but the
//! steering reads those.
use std::sync::Arc;

use godot::classes::StaticBody3D;
use godot::prelude::*;

use crate::rows::{Rows, Surfaces};
use crate::sim_core::ScsSimCore;
use crate::surface::{self, VOLUME_LEN};

#[derive(Default)]
pub struct Gates {
    bodies: Vec<Gd<StaticBody3D>>,
    surfaces: Arc<Surfaces>,
}

impl Gates {
    // The bodies with how many of `packed`'s volumes (`surface::from_packed`) each has, in turn; one with none is left out.
    fn new(bodies: &Array<Gd<StaticBody3D>>, counts: &[i32], packed: &[f64]) -> Gates {
        let mut out = Gates::default();
        let mut surfaces = Surfaces::new();
        let mut at = 0;
        for (body, &count) in bodies.iter_shared().zip(counts) {
            let end = (at + count.max(0) as usize * VOLUME_LEN).min(packed.len());
            let made = surface::from_packed(&packed[at..end], 0.0);
            at = end;
            if !made.volumes.is_empty() {
                surfaces.insert(body.instance_id().to_i64(), Arc::new(made));
                out.bodies.push(body);
            }
        }
        out.surfaces = Arc::new(surfaces);
        out
    }

    /// The gates still in the world, a row each with its arms as its surface. A gate rests with the World, against which the brains read
    /// every speed, so it stands still.
    pub fn rows(&self) -> Rows {
        let mut rows = Rows::default();
        for gate in self.bodies.iter().filter(|b| b.is_instance_valid() && b.is_inside_tree()) {
            let at = gate.get_global_transform();
            let id = gate.instance_id().to_i64();
            rows.add_still(id, at.basis, at.origin, self.surfaces.get(&id).map_or(0.0, |s| s.reach));
        }
        rows.surfaces = Some(Arc::clone(&self.surfaces));
        rows
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// The jumpgates' bodies from now on: `bodies`, how many volumes each has, and the volumes (`surface::VOLUME_LEN` numbers each, in
    /// the body's frame). One that leaves the world is forgotten by itself.
    #[func]
    fn set_gates(&mut self, bodies: Array<Gd<StaticBody3D>>, counts: PackedInt32Array, packed: PackedFloat64Array) {
        self.gates = Gates::new(&bodies, counts.as_slice(), packed.as_slice());
    }

    /// How many gates the pilots steer round now.
    #[func]
    fn gate_count(&self) -> i64 {
        self.gates.rows().ids.len() as i64
    }
}

#[cfg(test)]
pub(crate) mod tests;
