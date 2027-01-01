//! Beams on housings that turn through an arc (`pod`): what they take, and what they leave to the pods that reach it.

use super::*;
use crate::beam_kernels::pod::Pod;
use crate::capital_gun_arcs::Arc as Swing;

const SEAT: Vector3 = Vector3::new(0.0, 20.0, 0.0);

// A ship (body 7) with a pod on its back that turns all round and tilts from level to 60 degrees, its beam leaving 30 m out, astern now; and
// a fighter (body 2) and a capital (body 3) at `fighter` and `capital`.
fn with_pod(half_deg: f64, fighter: Vector3, capital: Vector3) -> Run {
    let bodies = [(7, Vector3::ZERO, 250.0, KIND_CAPITAL, 0, LIVE), (2, fighter, 6.0, KIND_SHIP, 1, LIVE), (3, capital, 80.0, KIND_CAPITAL, 1, LIVE)];
    let mut run = Run::new(rows_of(&bodies, Some(hull())), BeamSpec { range_m: 4000.0, ..sustained() });
    run.owners[0].body = 7;
    run.owners[0].bodies = vec![7];
    let mut b = Beam::new(7, v(0.0, 20.0, 30.0), v(0.0, 0.0, -1.0), std::f64::consts::PI, run.beams[0].spec);
    b.any_craft = true;
    b.past_own_hull = true;
    b.ride = Some(Ride { turret: 0, over_cos: 1.0, up: true, way: v(0.0, 0.0, 1.0) });
    let arc = Swing::new(half_deg.to_radians(), 60f64.to_radians(), 0.0);
    b.pod = Some(Pod { at: SEAT, axis: v(0.0, 1.0, 0.0), zero: v(0.0, 0.0, -1.0), arc, lowest: 0.0, far_m: 30.0 });
    run.beams[0] = b;
    run
}

#[test]
fn it_takes_the_nearest_of_either_class_that_its_arc_reaches() {
    let (near, far) = (v(0.0, 500.0, -1500.0), v(0.0, 800.0, -3000.0));
    for (half, fighter, capital, takes) in [
        (180.0, near, far, 2),
        (180.0, far, near, 3),
        (180.0, v(0.0, -900.0, -1500.0), far, 3), // the fighter is under its deck
        (180.0, v(0.0, 2000.0, -300.0), far, 3),  // and here over its barrels' highest tilt
        (60.0, v(0.0, 500.0, 1500.0), far, 3),    // and here behind an arc that ends 60 degrees off the bow
        (60.0, v(0.0, 500.0, 1500.0), v(0.0, 800.0, 3000.0), 0),
    ] {
        let mut run = with_pod(half, fighter, capital);
        run.steps(1);
        assert_eq!(run.beams[0].target, takes, "{half} deg, fighter {fighter}, capital {capital}");
    }
}

#[test]
fn it_holds_a_target_behind_its_barrels_and_fires_once_they_point_at_it() {
    let at = v(0.0, 20.0, -1500.0);
    let mut run = with_pod(180.0, at, v(0.0, -3000.0, 0.0));
    assert!(run.steps(120).0.is_empty(), "its barrels point astern");
    assert_eq!(run.beams[0].target, 2, "but its housing turns to it");
    run.beams[0].local_at = v(0.0, 20.0, -30.0);
    if let Some(ride) = run.beams[0].ride.as_mut() {
        ride.way = v(0.0, 0.0, -1.0);
    }
    let (hits, _) = run.steps(120);
    assert!(!hits.is_empty() && hits.iter().all(|h| h.hull == 1), "{hits:?}");
}
