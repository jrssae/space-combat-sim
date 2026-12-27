//! Blocks of space a hull never fires through: the berths at a station's docks, kept free of its own shots whether a ship lies there
//! or not. A block is a box in the hull's frame, turned any way. A line of fire counts as endless, since a shot that misses flies on.
//!
//! Engine-free (the guard in test_sim_core reads this file).
use godot::builtin::{Basis, Vector3};

use crate::v3::{cross, dot, normalized, sub, xform_inv};

/// The numbers a block is packed in: its middle, the way along it, its up, and its half sizes along, across and up (m).
pub const BLOCK_LEN: usize = 12;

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
    blocks.iter().any(|b| meets(b, sub(start, b.middle), way))
}

// Whether the ray from `start` (from the block's middle) along `way` meets block `b`.
fn meets(b: &Block, start: Vector3, way: Vector3) -> bool {
    let (mut near, mut far) = (0.0_f64, f64::INFINITY);
    for (axis, half) in b.axes.iter().zip(b.half) {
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
}
