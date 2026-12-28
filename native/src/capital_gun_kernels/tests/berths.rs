//! A station that fires its own capital mounts: against the sides that attacked it alone, and never into the space at its docks.

use super::*;
use crate::keep_clear::unpack;

// The station (body 1) with one gun on its top, and a hostile capital 2 km ahead, 400 m up.
fn scene(spec: GunSpec, free: Option<Vec<u32>>, clear: &[f64]) -> Run {
    let bodies = [(1, Vector3::ZERO, 60.0, 6, 0, FLAG_HULL_ACTIVE), (2, v(0.0, 400.0, -2000.0), 60.0, 1, 1, LIVE)];
    let mut run = Run::new(rows_of(&bodies, None), spec);
    run.owners[0].free = free;
    run.owners[0].clear = unpack(clear);
    run
}

#[test]
fn its_guns_wait_until_they_are_free_against_that_side() {
    assert!(scene(gun(ROLE_DUAL), Some(vec![]), &[]).first_shots(120).is_none());
    assert!(scene(gun(ROLE_DUAL), Some(vec![2]), &[]).first_shots(120).is_none(), "free against another side");
    assert!(scene(gun(ROLE_DUAL), Some(vec![1]), &[]).first_shots(120).is_some());
    assert!(scene(gun(ROLE_DUAL), None, &[]).first_shots(120).is_some(), "a ship asks nobody");
}

#[test]
fn no_gun_and_no_launcher_fires_into_a_berth() {
    // 1200 m long from 500 m ahead, 400 m high.
    let ahead = [0.0, 200.0, -1100.0, 0.0, 0.0, -1.0, 0.0, 1.0, 0.0, 600.0, 200.0, 200.0];
    let abeam = [1100.0, 200.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 600.0, 200.0, 200.0];
    for spec in [gun(ROLE_DUAL), launcher(ROLE_DUAL)] {
        assert!(scene(spec, Some(vec![1]), &ahead).first_shots(300).is_none());
        assert!(scene(spec, Some(vec![1]), &abeam).first_shots(300).is_some(), "a berth on another side is in nobody's way");
    }
}
