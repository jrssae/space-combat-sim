// The shell of `vortex_walls`: the walls as GDScript draws them, the ships from the core's rows.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::sim_core::ScsSimCore;
use crate::vortex_walls::{Wall, Walls};

/// Finds the ships that fly through the wall of a standing jump vortex.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsVortexWalls {
    base: Base<RefCounted>,
    walls: Walls,
    standing: Vec<Wall>,
}

#[godot_api]
impl ScsVortexWalls {
    /// Forgets last tick's vortices; `add` each that stands now, then `step`.
    #[func]
    fn clear(&mut self) {
        self.standing.clear();
    }

    /// A vortex that stands now: its frame, the half axes of its mouth, how far it is unfolded (0..1), its place's own velocity, and how
    /// deep its wall is at even steps from the axis to its rim, m.
    #[func]
    fn add(&mut self, id: i64, frame: Transform3D, half: Vector2, shown: f64, velocity: Vector3, depths: PackedFloat64Array) {
        self.standing.push(Wall {
            id,
            basis: frame.basis,
            origin: frame.origin,
            half: [f64::from(half.x), f64::from(half.y)],
            shown,
            velocity,
            depths: depths.to_vec(),
        });
    }

    /// The hulls followed at bow and stern too: their bodies, and how far each reaches from its middle, m.
    #[func]
    fn set_long(&mut self, bodies: PackedInt64Array, reaches: PackedFloat64Array) {
        self.walls.reach = bodies.as_slice().iter().copied().zip(reaches.as_slice().iter().copied()).collect();
    }

    /// The ships that went through a wall since the last step, as [index of the vortex as added, body id] pairs in one array.
    #[func]
    fn step(&mut self, core: Gd<ScsSimCore>, delta: f64) -> PackedInt64Array {
        let core = core.bind();
        let hits = self.walls.step(&self.standing, &core.rows, &core.hull_rows, delta);
        hits.iter().flat_map(|&(wall, body)| [wall as i64, body]).collect()
    }
}
