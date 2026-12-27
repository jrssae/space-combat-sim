//! Blocks of space a hull does not fire through: the berths at a station's docks, each kept free of its own shots while a ship lies in it
//! or comes in (`close_taken`); an empty one is free to fire through. A block is a box in the hull's frame, turned any way. A line of
//! fire counts as endless, since a shot that misses flies on.
//!
//! Engine-free (the guard in test_sim_core reads this file).
use godot::builtin::{Basis, Vector3};

use crate::capital_targets::{KIND_CAPITAL, free_against, target_hull};
use crate::rows::{Rows, SurfaceVolume};
use crate::v3::{add, cross, dot, length, normalized, sub, xform, xform_inv};

/// The numbers a block is packed in: its middle, the way along it, its up, and its half sizes along, across and up (m).
pub const BLOCK_LEN: usize = 12;
/// A ship no faster than this against the station may be docking; a faster one flies by, and only the friend in a line of fire counts.
pub const DOCKING_MPS: f64 = 150.0;
/// A ship whose way leads into a berth within this time is on its way in. Far longer than a gun's shot flies (3 s), so none is under
/// way when it gets there.
pub const AHEAD_S: f64 = 30.0;
/// So near a berth a ship counts as in it, m.
pub const MARGIN_M: f64 = 50.0;

/// One block, its axes (along, across, up) unit vectors in the hull's frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Block {
    middle: Vector3,
    axes: [Vector3; 3],
    half: [f64; 3],
}

/// The blocks packed in `numbers`, `BLOCK_LEN` each.
pub fn unpack(numbers: &[f64]) -> Vec<Block> {
    let at = |n: &[f64]| Vector3::new(n[0] as f32, n[1] as f32, n[2] as f32);
    numbers
        .chunks_exact(BLOCK_LEN)
        .map(|n| {
            let (along, up) = (normalized(at(&n[3..])), normalized(at(&n[6..])));
            Block { middle: at(n), axes: [along, cross(along, up), up], half: [n[9], n[10], n[11]] }
        })
        .collect()
}

/// Whether a shot from `from` toward `to` (World) enters one of `blocks` of the hull at `origin`, on this side of `to` or beyond it.
pub fn crossed(blocks: &[Block], basis: &Basis, origin: Vector3, from: Vector3, to: Vector3) -> bool {
    if blocks.is_empty() {
        return false;
    }
    let start = xform_inv(basis, sub(from, origin));
    let way = xform_inv(basis, sub(to, from));
    blocks.iter().any(|b| meets(b, sub(start, b.middle), way, [0.0; 3], f64::INFINITY))
}

/// Puts into `closed` the `berths` of the station at row `r` that a ship lies in or is docking at. The station rests at `rest` (World,
/// m/s). A ship of a side its weapons are `free` against is an attacker wherever it is, never a guest.
pub fn close_taken(berths: &[Block], rows: &Rows, r: usize, rest: Vector3, free: Option<&[u32]>, closed: &mut Vec<Block>) {
    closed.clear();
    if berths.is_empty() || r >= rows.positions.len() {
        return;
    }
    let guest = |j: &usize| {
        *j != r
            && target_hull(rows, *j, true)
            && rows.kinds[*j] <= KIND_CAPITAL
            && !rows.is_static[*j]
            && rows.ids[*j] != rows.body_ids[*j] // a ship, not a piece of one with a row of its own
            && !(free.is_some() && free_against(rows, free, *j))
    };
    let guests: Vec<usize> = (0..rows.positions.len()).filter(guest).collect();
    closed.extend(berths.iter().filter(|b| guests.iter().any(|&j| takes(b, rows, r, rest, j))));
}

// Whether the ship at row `j` lies in berth `b` of the station at row `r`, or is slow and heads into it.
fn takes(b: &Block, rows: &Rows, r: usize, rest: Vector3, j: usize) -> bool {
    let way = sub(rows.velocities[j], rest);
    if f64::from(length(way)) > DOCKING_MPS {
        return false;
    }
    let here = |p: Vector3| sub(xform_inv(&rows.bases[r], sub(p, rows.positions[r])), b.middle);
    let way = xform_inv(&rows.bases[r], way);
    if !meets(b, here(rows.positions[j]), way, [rows.radii[j] + MARGIN_M; 3], AHEAD_S) {
        return false;
    }
    // Its hull, not the sphere round it: a long ship beside a berth is not in it.
    rows.surface(j).is_none_or(|s| {
        s.volumes.iter().any(|v| {
            let to_world = |q: [f64; 3]| xform(&rows.bases[j], Vector3::new(q[0] as f32, q[1] as f32, q[2] as f32));
            let sides = v.axes.map(|a| xform_inv(&rows.bases[r], to_world(a)));
            meets(b, here(add(rows.positions[j], to_world(v.centre))), way, b.axes.map(|axis| reach_along(v, sides, axis) + MARGIN_M), AHEAD_S)
        })
    })
}

// How far volume `v`, its own axes at `sides`, reaches from its middle along `axis`.
fn reach_along(v: &SurfaceVolume, sides: [Vector3; 3], axis: Vector3) -> f64 {
    let share = sides.map(|s| f64::from(dot(s, axis)).abs());
    if v.capsule { share[1] * v.half[0] + v.half[1] } else { share.iter().zip(v.half).map(|(s, h)| s * h).sum() }
}

// Whether something `size` big along the block's axes, starting at `start` (from the block's middle), meets block `b` before it has
// gone `most` times `way`.
fn meets(b: &Block, start: Vector3, way: Vector3, size: [f64; 3], most: f64) -> bool {
    let (mut near, mut far) = (0.0_f64, most);
    for ((axis, half), more) in b.axes.iter().zip(b.half).zip(size) {
        let half = half + more;
        let (s, w) = (f64::from(dot(start, *axis)), f64::from(dot(way, *axis)));
        if w.abs() < 1e-9 {
            if s.abs() > half {
                return false;
            }
            continue;
        }
        let (a, z) = ((-half - s) / w, (half - s) / w);
        near = near.max(a.min(z));
        far = far.min(a.max(z));
    }
    near <= far
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rows::{FLAG_HULL_ACTIVE, ROLE_COMBAT, ROLE_SURFACE, Surface};
    use crate::surface::from_packed;

    const HERE: Vector3 = Vector3::new(1000.0, 0.0, 0.0);

    // A block 200 m long, 100 wide and 40 high, its middle 300 m ahead (-z).
    fn ahead() -> Vec<Block> {
        unpack(&[0.0, 0.0, -300.0, 0.0, 0.0, -1.0, 0.0, 1.0, 0.0, 100.0, 50.0, 20.0])
    }

    fn shot(from: Vector3, to: Vector3) -> bool {
        crossed(&ahead(), &Basis::IDENTITY, HERE, from + HERE, to + HERE)
    }

    #[test]
    fn a_shot_through_a_block_or_on_into_it_is_crossed() {
        assert!(shot(Vector3::ZERO, Vector3::new(0.0, 0.0, -1000.0)));
        assert!(shot(Vector3::ZERO, Vector3::new(0.0, 0.0, -100.0)), "it flies on past what it was fired at");
        assert!(shot(Vector3::new(0.0, 0.0, -300.0), Vector3::new(0.0, 500.0, -300.0)), "from inside it");
    }

    #[test]
    fn a_shot_beside_over_or_away_from_it_is_not() {
        assert!(!shot(Vector3::ZERO, Vector3::new(0.0, 0.0, 1000.0)));
        assert!(!shot(Vector3::new(60.0, 0.0, 0.0), Vector3::new(60.0, 0.0, -1000.0)));
        assert!(!shot(Vector3::new(0.0, 25.0, 0.0), Vector3::new(0.0, 25.0, -1000.0)));
        assert!(!crossed(&[], &Basis::IDENTITY, HERE, HERE, Vector3::ZERO));
    }

    #[test]
    fn a_block_turns_with_its_own_axes_and_with_its_hull() {
        // Along +x instead: what lay ahead is free, what lies abeam is not.
        let abeam = unpack(&[300.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 100.0, 50.0, 20.0]);
        let free = |to: Vector3, basis: &Basis| !crossed(&abeam, basis, HERE, HERE, HERE + to);
        assert!(free(Vector3::new(0.0, 0.0, -500.0), &Basis::IDENTITY));
        assert!(!free(Vector3::new(500.0, 0.0, 0.0), &Basis::IDENTITY));
        // The hull a quarter turn to port: its +x looks along the World's -z.
        let turned = Basis::from_cols(Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(1.0, 0.0, 0.0));
        assert!(!free(Vector3::new(0.0, 0.0, -500.0), &turned));
        assert!(free(Vector3::new(500.0, 0.0, 0.0), &turned));
    }

    // Body 1 is the station at HERE; body 2 a ship of side 1 at `at` from it, `radius` round or with `hull`, at `way` against a station
    // that rests at `REST`. Whether its berth is closed.
    const REST: Vector3 = Vector3::new(0.0, 400.0, 0.0);

    fn closed(at: Vector3, way: Vector3, radius: f64, hull: Option<Surface>, free: Option<&[u32]>) -> bool {
        let mut rows = Rows::default();
        for (body, place, going, side, kind) in [(1, HERE, REST, 0, 6), (2, HERE + at, REST + way, 1, 1)] {
            rows.body_ids.push(body);
            rows.ids.push(body + 5000);
            rows.faction_ix.push(side);
            rows.positions.push(place);
            rows.velocities.push(going);
            rows.bases.push(Basis::IDENTITY);
            rows.radii.push(radius);
            rows.kinds.push(kind);
            rows.flags.push(FLAG_HULL_ACTIVE);
            rows.is_static.push(false);
            rows.is_mine.push(false);
            rows.roles.push(if body == 2 && hull.is_some() { ROLE_SURFACE } else { ROLE_COMBAT });
        }
        rows.surfaces = hull.map(|h| std::sync::Arc::new(std::collections::HashMap::from([(2_i64, std::sync::Arc::new(h))])));
        let mut out = ahead();
        close_taken(&ahead(), &rows, 0, REST, free, &mut out);
        !out.is_empty()
    }

    #[test]
    fn a_berth_is_closed_while_a_ship_lies_in_it_and_open_when_empty() {
        let still = Vector3::ZERO;
        assert!(closed(Vector3::new(0.0, 0.0, -300.0), still, 20.0, None, Some(&[])));
        assert!(!closed(Vector3::new(0.0, 0.0, -2000.0), still, 20.0, None, Some(&[])), "one that waits far out");
        assert!(!closed(Vector3::new(400.0, 0.0, -300.0), still, 20.0, None, Some(&[])), "one beside it");
        assert!(!closed(Vector3::new(0.0, 0.0, -300.0), still, 20.0, None, Some(&[1])), "an attacker is no guest");
        assert!(closed(Vector3::new(0.0, 0.0, -300.0), still, 20.0, None, Some(&[2])), "though another side attacks");
    }

    #[test]
    fn a_ship_on_its_way_in_closes_it_and_one_that_flies_by_does_not() {
        let out = Vector3::new(0.0, 0.0, -2000.0);
        let on = |way: Vector3| closed(out, way, 20.0, None, Some(&[]));
        assert!(on(Vector3::new(0.0, 0.0, 80.0)), "some 20 s off");
        assert!(!on(Vector3::new(0.0, 0.0, 30.0)), "still 50 s off");
        assert!(!on(Vector3::new(0.0, 0.0, -80.0)), "on its way out");
        assert!(!on(Vector3::new(60.0, 0.0, 60.0)), "its way leads past");
        assert!(!on(Vector3::new(0.0, 0.0, 400.0)), "far too fast to dock");
    }

    #[test]
    fn a_long_ship_counts_by_its_hull_not_by_the_sphere_round_it() {
        // 1,200 m long and 80 across, lying along z: beside the berth it is free, turned across it is in.
        let hull = |x: f64, z: f64| Some(from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, x, 20.0, z], 0.0));
        let abeam = Vector3::new(400.0, 0.0, -300.0);
        assert!(!closed(abeam, Vector3::ZERO, 600.0, hull(40.0, 600.0), None));
        assert!(closed(abeam, Vector3::ZERO, 600.0, hull(600.0, 40.0), None));
        assert!(closed(Vector3::new(0.0, 0.0, -950.0), Vector3::ZERO, 600.0, hull(40.0, 600.0), None), "its bow is in");
    }
}
