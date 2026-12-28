//! A ring of guns round its ship's hull: its barrels stand far apart, and their bolts meet at the target.

use super::*;
use crate::capital_gun_arcs::Arc as Swing;

const APART_M: f32 = 47.0;

// A ring round the middle of the shooter's long hull with four barrels, two on either side, tilting 60 degrees up and down; the target
// (body 2) `off` from it.
fn ring(off: Vector3, meet_m: Option<f64>) -> Run {
    let spec = GunSpec { barrels: 4, ..gun(ROLE_DUAL) };
    let mut mount = Mount::new(1, 1, Vector3::ZERO, v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 150f64.to_radians(), false, 7.0, spec);
    mount.arc = Some(Swing::new(180f64.to_radians(), 60f64.to_radians(), 0.0));
    let muzzles = [v(-APART_M, 11.0, -7.0), v(-APART_M, -11.0, -7.0), v(APART_M, 11.0, -7.0), v(APART_M, -11.0, -7.0)];
    mount.battery = Battery::with(Vector3::ZERO, &muzzles, 1.0);
    mount.meet_m = meet_m;
    if meet_m.is_some() {
        mount.body = [0, ROUND_HULL];
    }
    Run::with(rows_of(&[(1, Vector3::ZERO, 200.0, 1, 0, LIVE), (2, off, 8.0, 0, 1, LIVE)], Some(hull())), mount)
}

// How far from `at` a shot passes.
fn miss(shot: &Shot, at: Vector3) -> f64 {
    let way = normalized(shot.velocity);
    let to = sub(at, shot.start);
    f64::from(length(sub(to, scale(way, dot(to, way)))))
}

#[test]
fn its_four_bolts_meet_at_a_fighter_on_every_side() {
    for off in [v(0.0, 0.0, -2000.0), v(900.0, 700.0, 1100.0), v(-400.0, -500.0, 300.0), v(1500.0, 0.0, 0.0)] {
        let (shots, _) = ring(off, Some(150.0)).first_shots(600).unwrap_or_else(|| panic!("fires at {off}"));
        assert_eq!(shots.len(), 4, "all together");
        // It fires as soon as its line passes inside the fighter, 8 m wide.
        assert!(shots.iter().all(|s| miss(s, off) < 8.0), "{off}: {:?}", shots.iter().map(|s| miss(s, off)).collect::<Vec<_>>());
    }
}

#[test]
fn its_bolts_cross_no_nearer_than_it_says() {
    let (shots, _) = ring(v(0.0, 0.0, -90.0), Some(150.0)).first_shots(600).expect("fires");
    assert!(shots.iter().all(|s| miss(s, v(0.0, 0.0, -150.0)) < 1.0));
}

#[test]
fn a_mount_without_the_rule_fires_along_its_barrels_and_its_hull_hides_what_lies_behind_it() {
    let mut run = ring(v(1500.0, 0.0, 0.0), None);
    run.rows.surfaces = None;
    let (shots, _) = run.first_shots(600).expect("fires");
    assert!(shots.iter().all(|s| miss(s, v(1500.0, 0.0, 0.0)) > 40.0));
}
