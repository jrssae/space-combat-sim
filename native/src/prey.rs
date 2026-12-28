// What raiders prey on and who shoots at them: a small civilian craft's parts as an attacker sees them (its engines and guns that
// still work), who fired at each ship, and the raiders' numbers. Raiders steal: they stop whoever shoots at them, then shoot
// out a hauler's engines, and leave it alone once it cannot move. Engine-free: plain data in, plain answers out.
use std::collections::HashMap;

use godot::builtin::Vector3;

use crate::v3::{add, cross, dist_sq, dot, length, normalized, scale, sub};

/// A small civilian craft's live parts, in its own frame, and how near one a shot must land to hit it, m.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Craft {
    pub engines: Vec<Vector3>,
    pub guns: Vec<Vector3>,
    pub reach_m: f64,
}

/// The civilian craft by body id.
pub type Crafts = HashMap<i64, Craft>;

/// Who last shot at each body (the shooter's body and when, s): the far tier's shots, which fly no bolt to be seen coming.
pub type ShotsAt = HashMap<i64, (i64, f64)>;

/// The raiders' numbers (`capitals.json`, `capital_brain.raiders`): how near they shoot from, how near they stay, how far out they
/// come round, how long a ship that shot at them stays
/// the first to stop, how far off dead astern a run at the engines may come in (cosine), and how near an engine or a gun of a
/// big ship a shot must land to hit it, m.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tuning {
    pub fire_from_m: f64,
    pub hold_m: f64,
    pub open_m: f64,
    pub replan_s: f64,
    pub shot_at_s: f64,
    pub astern_cos: f64,
    pub part_m: f64,
}

impl Default for Tuning {
    fn default() -> Self {
        Tuning {
            fire_from_m: 550.0,
            hold_m: 400.0,
            open_m: 800.0,
            replan_s: 2.0,
            shot_at_s: 5.0,
            astern_cos: std::f64::consts::FRAC_1_SQRT_2,
            part_m: 20.0,
        }
    }
}

/// The ship a raider stops first: the one that shot at it, until its fire has been over for a while. A second shooter takes its
/// place only then, so a raider under fire from two does not change its mind with every shot.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Shooter {
    pub id: i64,
    pub at_s: f64,
}

impl Shooter {
    /// `id` shot at it at `at_s`.
    pub fn note(&mut self, id: i64, at_s: f64, memory_s: f64) {
        if id == 0 {
            return;
        }
        if id == self.id {
            self.at_s = self.at_s.max(at_s);
        } else if self.id == 0 || at_s - self.at_s > memory_s {
            *self = Shooter { id, at_s };
        }
    }

    /// It cannot answer yet at `now_s`, for it is dodging: one still to answer stays so.
    pub fn wait(&mut self, now_s: f64, memory_s: f64) {
        if self.live(now_s, memory_s) != 0 {
            self.at_s = now_s;
        }
    }

    /// The shooter still to answer at `now_s`, 0 for none.
    pub fn live(&self, now_s: f64, memory_s: f64) -> i64 {
        if self.id != 0 && now_s - self.at_s <= memory_s { self.id } else { 0 }
    }
}

/// The part of `parts` nearest `at`; the earlier one of two as near.
pub fn nearest(parts: impl Iterator<Item = Vector3>, at: Vector3) -> Option<Vector3> {
    let mut best: Option<(f32, Vector3)> = None;
    for p in parts {
        let d = dist_sq(p, at);
        if best.is_none_or(|(b, _)| d < b) {
            best = Some((d, p));
        }
    }
    best.map(|(_, p)| p)
}

/// How far a shot at a part may be aimed off its middle, as a share of how near it must land.
pub const AIM_SHARE: f64 = 0.4;

/// The miss a pilot's fire gate allows on a part hit within `part_m` (0 for none): its own `miss_m`, or more on a big part.
pub fn gate_m(miss_m: f64, part_m: f64) -> f64 {
    miss_m.max(AIM_SHARE * part_m)
}

/// How far above the skin round a gun a shot at it must come from, as the cosine off the gun's side: flatter than this the hull
/// takes it.
pub const GUN_CLEAR_COS: f64 = 0.2;

/// The side of the hull a gun at `gun` stands on, in the hull's frame: out from its long axis, so a gun on the back of a long
/// ship is on its top wherever it stands along it. One on the axis is on the bow or the stern.
pub fn side_of(gun: Vector3) -> Vector3 {
    let out = Vector3::new(gun.x, gun.y, 0.0);
    if length(out) > 1.0 {
        normalized(out)
    } else if length(gun) > 1.0 {
        normalized(gun)
    } else {
        Vector3::new(0.0, 1.0, 0.0)
    }
}

/// Whether a shot from `from` at the gun at `gun` has the hull behind the gun and not before it.
pub fn is_clear(gun: Vector3, from: Vector3) -> bool {
    f64::from(dot(normalized(sub(from, gun)), side_of(gun))) > GUN_CLEAR_COS
}

/// The bearing nearest `bearing` that is within `cos` of `side` (all unit vectors).
pub fn turned(bearing: Vector3, side: Vector3, cos: f64) -> Vector3 {
    let along = f64::from(dot(bearing, side));
    if along >= cos {
        return bearing;
    }
    let mut across = sub(bearing, scale(side, along as f32));
    if length(across) < 1e-3 {
        let helper = if side.z.abs() < 0.9 { Vector3::new(0.0, 0.0, 1.0) } else { Vector3::new(1.0, 0.0, 0.0) };
        across = cross(side, helper);
    }
    add(scale(side, cos as f32), scale(normalized(across), libm::sqrt(1.0 - cos * cos) as f32))
}

/// The gun to shoot at from `from`: the nearest the hull does not cover, else the nearest.
pub fn gun_from(guns: impl Iterator<Item = Vector3> + Clone, from: Vector3) -> Option<Vector3> {
    nearest(guns.clone().filter(|&g| is_clear(g, from)), from).or_else(|| nearest(guns, from))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_shooter_is_answered_until_its_fire_is_over() {
        let mut s = Shooter::default();
        assert_eq!(s.live(0.0, 5.0), 0);
        s.note(7, 10.0, 5.0);
        assert_eq!(s.live(15.0, 5.0), 7);
        assert_eq!(s.live(15.1, 5.0), 0);
    }

    #[test]
    fn a_big_part_need_not_be_aimed_at_as_closely_as_a_fighter() {
        assert_eq!(gate_m(3.0, 0.0), 3.0);
        assert_eq!(gate_m(3.0, 20.0), 8.0);
        assert_eq!(gate_m(9.0, 20.0), 9.0);
    }

    #[test]
    fn a_bearing_turns_no_farther_than_the_side_wants() {
        let (up, astern) = (Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, 1.0));
        let to = turned(astern, up, 0.6);
        assert!((to.y - 0.6).abs() < 1e-5 && (to.z - 0.8).abs() < 1e-5 && to.x == 0.0);
        assert_eq!(turned(up, up, 0.6), up, "already there");
        let from_below = turned(Vector3::new(0.0, -1.0, 0.0), up, 0.6);
        assert!((from_below.y - 0.6).abs() < 1e-5 && (length(from_below) - 1.0).abs() < 1e-5);
    }

    #[test]
    fn a_shooter_is_not_forgotten_during_a_dodge() {
        let mut s = Shooter::default();
        s.note(7, 10.0, 5.0);
        for t in [11.0, 14.0, 18.0] {
            s.wait(t, 5.0);
        }
        assert_eq!(s.live(22.0, 5.0), 7);
        assert_eq!(s.live(23.5, 5.0), 0);
        s.wait(24.0, 5.0);
        assert_eq!(s.live(24.0, 5.0), 0, "one forgotten stays so");
    }

    #[test]
    fn a_second_shooter_waits_for_the_first_to_stop() {
        let mut s = Shooter::default();
        s.note(7, 10.0, 5.0);
        s.note(8, 11.0, 5.0);
        assert_eq!(s.live(11.0, 5.0), 7, "one at a time");
        s.note(7, 12.0, 5.0);
        s.note(8, 16.0, 5.0);
        assert_eq!(s.live(16.0, 5.0), 7, "it fired again meanwhile");
        s.note(8, 17.1, 5.0);
        assert_eq!(s.live(17.1, 5.0), 8);
    }

    #[test]
    fn the_nearest_part_and_the_earlier_of_two_as_near() {
        let parts = [Vector3::new(5.0, 0.0, 0.0), Vector3::new(-5.0, 0.0, 0.0), Vector3::new(0.0, 9.0, 0.0)];
        assert_eq!(nearest(parts.into_iter(), Vector3::ZERO), Some(parts[0]));
        assert_eq!(nearest(parts.into_iter(), Vector3::new(0.0, 8.0, 0.0)), Some(parts[2]));
        assert_eq!(nearest(std::iter::empty(), Vector3::ZERO), None);
    }

    #[test]
    fn a_gun_behind_the_hull_is_no_target() {
        let flank = Vector3::new(14.0, 5.0, -115.0);
        let top = Vector3::new(0.0, 16.0, 23.0);
        let guns = [flank, top];
        let astern_above = Vector3::new(-100.0, 400.0, 900.0);
        assert_eq!(gun_from(guns.into_iter(), astern_above), Some(top));
        assert_eq!(gun_from(guns.into_iter(), Vector3::new(500.0, 0.0, 100.0)), Some(flank), "the top one is nearer, and edge-on");
        assert!(!is_clear(top, Vector3::new(180.0, -239.0, 290.0)), "from below, however far astern");
        assert!(!is_clear(flank, Vector3::new(-100.0, 0.0, -300.0)), "from the other side");
        assert!(is_clear(flank, Vector3::new(400.0, 0.0, 300.0)));
        assert_eq!(gun_from([flank].into_iter(), Vector3::new(-300.0, 0.0, 0.0)), Some(flank), "the only one: to be flown round to");
        let nose = Vector3::new(0.0, 0.0, -90.0);
        assert!(is_clear(nose, Vector3::new(50.0, 0.0, -600.0)) && !is_clear(nose, Vector3::new(50.0, 0.0, 600.0)));
    }
}
