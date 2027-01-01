//! Housings that turn and tilt on their ship with several weapons on them (the Narn platform's): lasers whose lines lie along the housing,
//! and launchers whose rounds lie in it and leave where it points them, ahead or astern. The housing is a mount without a weapon of its own.
//! It is laid on what its beams burn or want, else on its ship's target, else on what a launcher on it holds, and it goes back to its rest
//! with nothing to aim at. Near ships and far ones go through the same step, so a fight looks the same from any distance. No engine type in
//! this file but the maths builtins, and nothing allocated per tick.
use godot::builtin::{Basis, Vector3};

use crate::capital_gun_arcs as arcs;
use crate::capital_gun_kernels::{GunWorld, Mount, Owner, aim_point};
use crate::capital_targets::target_hull;
use crate::intercept_kernels::muzzle_point;
use crate::station_target::is_station;
use crate::turret_kernels as tk;
use crate::v3::{add, length, normalized, scale, sub};
use crate::weapon_kernels::angle_to;

/// Without a target its beams' lines meet this far ahead, m.
const IDLE_MEET_M: f64 = 3000.0;
/// A round that cannot steer leaves straight at where its target will be, and only while that lies within this of its cell's way, rad.
const RAIL_RAD: f64 = 0.21;

/// A housing: its beams' muzzles in the frame that tilts, the bodies those beams want (0: none), and how far off its aim point is, m.
#[derive(Clone, Debug, PartialEq)]
pub struct House {
    pub muzzles: Vec<Vector3>,
    pub leads: Vec<i64>,
    pub meet_m: f64,
}

impl House {
    pub fn new(muzzles: &[Vector3]) -> House {
        House { muzzles: muzzles.to_vec(), leads: vec![0; muzzles.len()], meet_m: IDLE_MEET_M }
    }
}

/// A launcher's place on a housing: how many mounts further on in the list that is, where each of its rounds lies in the frame that tilts,
/// in the order they leave, and the way they point there.
#[derive(Clone, Debug, PartialEq)]
pub struct Perch {
    pub house: isize,
    pub cells: Vec<Vector3>,
    pub way: Vector3,
}

impl Mount {
    /// Where muzzle `k` of a housing is and the way its beam leaves it, in the ship's frame: all of them meet at its aim point.
    pub fn house_line(&self, k: usize) -> Option<(Vector3, Vector3)> {
        let house = self.house.as_ref()?;
        let f = tk::frame(&Basis::IDENTITY, Vector3::ZERO, self.local_at, self.axis, self.zero);
        let at = muzzle_point(&f, self.azimuth, self.elevation, self.battery.trunnion, *house.muzzles.get(k)?);
        let pin = muzzle_point(&f, self.azimuth, self.elevation, self.battery.trunnion, Vector3::ZERO);
        let meets = add(pin, scale(tk::direction_of(&f, self.azimuth, self.elevation), house.meet_m as f32));
        Some((at, normalized(sub(meets, at))))
    }

    /// The way a round of a launcher on a housing leaves, for one whose target will be along `toward` and whose cell points along `cell`
    /// (World): one that steers comes straight out of its cell, one that does not flies at its target.
    pub fn off_perch(&self, cell: Vector3, toward: Vector3) -> Vector3 {
        if self.spec.pace().launch_turn_rad_s > 0.0 { cell } else { toward }
    }

    /// Whether a round may leave its cell along `out`: always, but for one on a housing that does not point near enough to that way yet.
    pub fn on_rail(&self, cell: Vector3, out: Vector3) -> bool {
        self.perch.is_none() || f64::from(angle_to(cell, out)) <= RAIL_RAD
    }
}

/// One tick of every housing whose ship has a row in `world.owner_rows`, before its guns are: the launchers on it are where it holds them
/// now, then it turns on.
pub fn step<F: Fn(i64) -> Option<usize>>(mounts: &mut [Mount], owners: &[Owner], owner_of: &[u32], world: &GunWorld<'_, F>, dt: f64) {
    for i in 0..mounts.len() {
        if let Some(h) = mounts[i].perch.as_ref().and_then(|p| i.checked_add_signed(p.house))
            && world.owner_rows[owner_of[i] as usize] >= 0
        {
            seat(mounts, i, h, &owners[owner_of[i] as usize]);
        }
    }
    for i in 0..mounts.len() {
        if mounts[i].house.is_none() || !mounts[i].works || mounts[i].rate <= 0.0 {
            continue;
        }
        let o = owner_of[i] as usize;
        let Ok(r) = usize::try_from(world.owner_rows[o]) else {
            continue;
        };
        let at = goal(mounts, i, &owners[o], world);
        let m = &mut mounts[i];
        let want = at.and_then(|(j, at)| angles(m, world, r, j, at, dt));
        if let Some(house) = m.house.as_mut() {
            house.meet_m = want.map_or(IDLE_MEET_M, |w| w.2);
        }
        if let Some(arc) = m.arc.as_mut() {
            arc.want = want.map(|w| (w.0, w.1));
        }
        arcs::idle(m, dt);
    }
}

// Puts launcher `i` where housing `h` holds the round it fires next.
fn seat(mounts: &mut [Mount], i: usize, h: usize, owner: &Owner) {
    let Some(on) = mounts.get(h) else {
        return;
    };
    let f = tk::frame(&Basis::IDENTITY, Vector3::ZERO, on.local_at, on.axis, on.zero);
    let level = tk::Frame { pivot: Vector3::ZERO, ..f };
    let (azimuth, elevation, trunnion) = (on.azimuth, on.elevation, on.battery.trunnion);
    let m = &mut mounts[i];
    let gone = m.tubes.as_ref().and_then(|t| owner.magazines.get(t.magazine)).map_or(m.shots.max(0) as usize, |g| (g.full - g.left.min(g.full)) as usize);
    let Some(perch) = m.perch.as_ref().filter(|p| !p.cells.is_empty()) else {
        return;
    };
    let cell = perch.cells[gone.min(perch.cells.len() - 1)];
    m.local_at = muzzle_point(&f, azimuth, elevation, trunnion, cell);
    m.axis = normalized(muzzle_point(&level, azimuth, elevation, Vector3::ZERO, perch.way));
}

// What housing `i` is laid on: a row and the place on it (World).
fn goal<F: Fn(i64) -> Option<usize>>(mounts: &[Mount], i: usize, owner: &Owner, world: &GunWorld<'_, F>) -> Option<(usize, Vector3)> {
    let rows = world.rows;
    let live = |body: i64| {
        let j = (body != 0).then(|| (world.row_of)(body)).flatten().filter(|&j| target_hull(rows, j, true) || is_station(rows, j))?;
        let aim = owner.order_aim.filter(|_| body == owner.order).unwrap_or(Vector3::ZERO);
        Some((j, aim_point(rows, j, aim)))
    };
    let on_it = |k: usize| mounts[k].perch.as_ref().is_some_and(|p| k.checked_add_signed(p.house) == Some(i));
    let first = (0..i).rev().take_while(|&k| mounts[k].owner == mounts[i].owner).last().unwrap_or(i);
    let ship = first..first + mounts[first..].iter().take_while(|m| m.owner == mounts[i].owner).count();
    let beams = mounts[i].house.iter().flat_map(|h| h.leads.iter().copied()).find_map(live);
    beams.or_else(|| live(owner.order)).or_else(|| ship.filter(|&k| on_it(k)).find_map(|k| live(mounts[k].target)))
}

// The angles that lay a housing's middle line on `at` of row `j` next tick, and how far off that is from its pin. One whose pin stands
// before or beside the axis it turns about carries it round as it turns, so the pin is taken where it will be at the bearing found first.
fn angles<F: Fn(i64) -> Option<usize>>(m: &Mount, world: &GunWorld<'_, F>, r: usize, j: usize, at: Vector3, dt: f64) -> Option<(f64, f64, f64)> {
    let rows = world.rows;
    let f = tk::frame(&rows.bases[r], rows.positions[r], m.local_at, m.axis, m.zero);
    let there = add(at, scale(sub(rows.velocities[j], rows.velocities[r]), dt as f32));
    let (mut azimuth, mut elevation) = tk::angles_of(&f, normalized(sub(there, f.pivot)));
    let mut far = 0.0;
    for _ in 0..2 {
        let to = sub(there, muzzle_point(&f, azimuth, 0.0, m.battery.trunnion, Vector3::ZERO));
        far = f64::from(length(to));
        if far < 1.0 {
            return None;
        }
        (azimuth, elevation) = tk::angles_of(&f, normalized(to));
    }
    Some((azimuth, elevation, far))
}
