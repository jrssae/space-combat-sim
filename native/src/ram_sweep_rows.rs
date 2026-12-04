// The ram resolver's swept test's shell (M10-T68): keeps each hull's volumes between ticks, keyed by its `Damageable`, and
// runs the engine-free test (`ram_sweep.rs`) for one pair per call, on the main thread.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use std::collections::HashMap;

use godot::prelude::*;

use crate::ram_sweep::{sweep_pair, Box3, Hull, Pose, Scratch};

/// `sweep`'s answers.
const MISS: i64 = 0;
const HIT: i64 = 1;
const NEEDS_FIRST: i64 = 2;
const NEEDS_SECOND: i64 = 3;
// Ticks a hull's volumes are kept unused before they are let go (a hull that left play), and how often that is checked.
const UNUSED_TICKS: u64 = 600;
const CHECK_TICKS: u64 = 60;

struct Kept {
    version: i64,
    used: u64,
    hull: Hull,
}

/// The volumes of every hull the resolver has swept, and the test over them. `push` a hull's volumes when `sweep` asks for
/// them (unknown, or a `version` other than the one kept), then ask again; `end_tick` once per tick.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsRamSweep {
    base: Base<RefCounted>,
    hulls: HashMap<i64, Kept>,
    scratch: Scratch,
    tick: u64,
    point: Vector3,
    placed: i64,
}

#[godot_api]
impl ScsRamSweep {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Keeps hull `hull_id`'s volumes as of `version`: its bounding radius, its box and its volumes whole and shrunk, in
    /// the flat form (`RamResolver._flat_volumes`). False when the two lists do not pair up (nothing is kept).
    #[func]
    fn push(
        &mut self,
        hull_id: i64,
        version: i64,
        radius: f64,
        bounds: Aabb,
        volumes: PackedFloat64Array,
        cores: PackedFloat64Array,
    ) -> bool {
        let bounds = Box3 { position: bounds.position, size: bounds.size };
        let Some(hull) = Hull::from_flat(radius, bounds, volumes.as_slice(), cores.as_slice()) else {
            self.hulls.remove(&hull_id);
            return false;
        };
        self.hulls.insert(hull_id, Kept { version, used: self.tick, hull });
        true
    }

    /// `RamResolver._sweep_pair` for hulls `first_id` and `second_id` at their poses: 1 when they ram (the point is
    /// `point`), 0 when not, 2 or 3 when the first or the second hull's volumes are unknown or older than `version`.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn sweep(
        &mut self,
        first_id: i64,
        first_version: i64,
        first_basis: Basis,
        first_start: Vector3,
        first_end: Vector3,
        second_id: i64,
        second_version: i64,
        second_basis: Basis,
        second_start: Vector3,
        second_end: Vector3,
        deep: bool,
    ) -> i64 {
        let tick = self.tick;
        let Some(mine) = self.hulls.get_mut(&first_id).filter(|k| k.version == first_version) else {
            return NEEDS_FIRST;
        };
        mine.used = tick;
        let Some(theirs) = self.hulls.get_mut(&second_id).filter(|k| k.version == second_version) else {
            return NEEDS_SECOND;
        };
        theirs.used = tick;
        let (Some(mine), Some(theirs)) = (self.hulls.get(&first_id), self.hulls.get(&second_id)) else {
            return MISS;
        };
        let at = Pose { basis: first_basis, start: first_start, end: first_end };
        let their_at = Pose { basis: second_basis, start: second_start, end: second_end };
        let swept = sweep_pair(&mine.hull, &at, &theirs.hull, &their_at, deep, &mut self.scratch);
        self.placed += swept.placed as i64;
        match swept.point {
            Some(point) => {
                self.point = point;
                HIT
            }
            None => MISS,
        }
    }

    /// Where the last ram `sweep` found happened (World-local).
    #[func]
    fn point(&self) -> Vector3 {
        self.point
    }

    /// Volumes placed in another hull's frame so far (a work count, M4-T34).
    #[func]
    fn placed(&self) -> i64 {
        self.placed
    }

    /// How many hulls' volumes are kept.
    #[func]
    fn hull_count(&self) -> i64 {
        self.hulls.len() as i64
    }

    /// One tick over: lets go of hulls no sweep has used for a while.
    #[func]
    fn end_tick(&mut self) {
        self.tick += 1;
        if self.tick.is_multiple_of(CHECK_TICKS) {
            let tick = self.tick;
            self.hulls.retain(|_, k| tick - k.used <= UNUSED_TICKS);
        }
    }
}
