// A post: the place in space a hull keeps. Nothing takes such a hull away for good: pushed off, its thrusters bring it back to its
// place at a walk, near the player or far. Which way it faces there is its brain's (`capital_brain::on_post`).
use godot::builtin::{Basis, Vector3};

use crate::brain_maths::Capability;
use crate::v3::{add, col_b, col_c, length, minf, neg, scale, sub};

/// It comes back no faster than this, m/s, and slows over the last stretch: each second it goes this share of the way left, which
/// ends its way without swinging past.
pub const HOME_MPS: f64 = 15.0;
pub const HOME_SHARE: f64 = 1.0 / 16.0;
/// Velocity errors down to this are met, m/s, which leaves it within a meter of its place: a ship under way coasts through far more.
pub const FINE_MPS: f64 = 0.05;

/// A hull's place in universe coordinates and how it lies there with nothing to face: its bow and its top (World, unit).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Post {
    pub at: [f64; 3],
    pub heading: Vector3,
    pub up: Vector3,
    /// The line through the hull (its own frame, unit) that its launchers turn round; none for a hull whose roll does not matter to its guns.
    pub turns_about: Option<Vector3>,
    /// Its guns turn by themselves and tilt this far, rad: the hull never turns to face a target, it leans for one higher or lower than
    /// that. None: it brings its bow onto the target.
    pub guns_tilt: Option<f64>,
}

impl Post {
    pub fn new(at: [f64; 3], basis: &Basis) -> Post {
        Post { at, heading: neg(col_c(basis)), up: col_b(basis), turns_about: None, guns_tilt: None }
    }

    /// The way from `position` to the place, the World's origin at `origin` in universe coordinates.
    pub fn way(&self, position: Vector3, origin: [f64; 3]) -> Vector3 {
        let at = Vector3::new((self.at[0] - origin[0]) as f32, (self.at[1] - origin[1]) as f32, (self.at[2] - origin[2]) as f32);
        sub(at, position)
    }

    /// The velocity that takes a hull of drive `cap` from `position` back to its place (World frame), `rest` that of what stands still.
    pub fn way_home(&self, cap: &Capability, position: Vector3, origin: [f64; 3], rest: Vector3) -> Vector3 {
        let way = self.way(position, origin);
        let d = f64::from(length(way));
        if d < 1e-3 {
            return rest;
        }
        // Its weakest push stops it with half of what it has to spare, whichever way it faces.
        let brake = minf(minf(cap.a_main, cap.a_retro), minf(cap.a_rcs_x, cap.a_rcs_y));
        let speed = minf(minf(HOME_MPS, HOME_SHARE * d), (brake * d).sqrt());
        add(rest, scale(way, (speed / d) as f32))
    }
}
