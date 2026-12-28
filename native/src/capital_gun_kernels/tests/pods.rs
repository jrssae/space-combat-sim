//! Launchers that turn: a box of tubes on a stud out of its ship's side, which goes all the way round toward the target before a round leaves.

use super::*;
use crate::capital_gun_arcs::{Arc as Swing, wrap};
use crate::v3::xform;

const TURN_DEG_S: f64 = 30.0;
const MOUTHS: [Vector3; 2] = [Vector3::new(-6.0, 33.0, -26.0), Vector3::new(-12.0, 13.0, -26.0)];

// A pod on the starboard side, turning about the way out, its tubes ahead at rest; a warship (body 2) `off` from it.
fn pod(off: Vector3) -> Run {
    let spec = GunSpec { traverse_rad_s: TURN_DEG_S.to_radians(), elevation_rad_s: 0.0, role: ROLE_AC, warhead: WARHEAD_TORPEDO, ..launcher(ROLE_AC) };
    let mut mount = Mount::new(1, 1, v(50.0, 0.0, 0.0), v(1.0, 0.0, 0.0), v(0.0, 0.0, -1.0), 90f64.to_radians(), false, 0.0, spec);
    let mut arc = Swing::new(180f64.to_radians(), 0.0, 0.0);
    arc.launch = 60f64.to_radians();
    mount.arc = Some(arc);
    (mount.azimuth, mount.elevation) = (0.0, 0.0);
    mount.battery = Battery::with(Vector3::ZERO, &MOUTHS, 12.0);
    Run::with(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, off, 300.0, 1, 1, LIVE)], None), mount)
}

#[test]
fn it_fires_at_once_at_what_its_tubes_look_at_from_the_mouth_whose_turn_it_is() {
    let mut run = pod(v(0.0, 0.0, -3000.0));
    let (first, at) = run.first_shots(60).expect("fires");
    assert!(at <= 1, "no turn to make: {at}");
    let (second, _) = run.first_shots(1000).expect("fires again");
    let from = |k: usize, out: Vector3| {
        // The pod's frame on the ship: its right is down, its way out starboard.
        let m = MOUTHS[k];
        add(add(v(50.0, 0.0, 0.0), v(m.y, -m.x, m.z)), scale(normalized(out), CELL_CLEAR_M as f32))
    };
    for (k, shot) in [(0, first[0]), (1, second[0])] {
        assert!(length(sub(shot.start, from(k, shot.velocity))) < 1.0, "{k}: {:?}", shot.start);
    }
}

#[test]
fn it_turns_all_the_way_round_by_the_shorter_way_and_fires_only_once_laid() {
    for (off, degrees) in [(v(50.0, 2500.0, 0.0), 90.0), (v(50.0, -2500.0, 0.0), 90.0), (v(50.0, 200.0, 3000.0), 176.0), (v(50.0, -200.0, 3000.0), 176.0)] {
        let mut run = pod(off);
        let (shots, at) = run.first_shots(600).unwrap_or_else(|| panic!("fires at {off}"));
        let s = at as f64 * DT;
        assert!((s - degrees / TURN_DEG_S).abs() < 0.25, "{off}: after {s} s");
        let m = &run.mounts[0];
        let looks = m.cell_way(&Basis::IDENTITY);
        assert!(f64::from(dot(looks, normalized(sub(off, v(50.0, 0.0, 0.0))))) > 0.99, "{off}: {looks:?}");
        assert!(f64::from(dot(normalized(shots[0].velocity), looks)) > 0.99, "{off}: along its tubes");
    }
}

#[test]
fn a_target_out_along_its_stud_waits_for_the_ship_to_roll() {
    let mut run = pod(v(3000.0, 0.0, -600.0));
    assert!(run.first_shots(300).is_none(), "80 degrees off the plane it turns in");
    // The ship rolls a quarter round its bow and the same place in its own frame moves off the stud.
    run.rows.bases[0] = Basis::from_cols(v(0.0, 1.0, 0.0), v(-1.0, 0.0, 0.0), v(0.0, 0.0, 1.0));
    let (_, at) = run.first_shots(600).expect("fires now");
    assert!(at > 0);
    let looks = run.mounts[0].cell_way(&run.rows.bases[0]);
    assert!(f64::from(dot(looks, normalized(v(3000.0, 0.0, -600.0)))) > 0.98, "{looks:?}");
}

#[test]
fn with_nobody_there_it_goes_back_to_look_ahead() {
    let mut run = pod(v(50.0, 2500.0, 0.0));
    run.first_shots(600).expect("fires");
    assert!(run.mounts[0].azimuth.abs() > 1.0);
    run.rows.flags[1] = FLAG_RIGID; // gone from play
    for _ in 0..900 {
        run.tick();
    }
    assert!(wrap(run.mounts[0].azimuth).abs() < 1e-6);
    assert!(f64::from(dot(xform(&Basis::IDENTITY, run.mounts[0].cell_way(&Basis::IDENTITY)), v(0.0, 0.0, -1.0))) > 0.999);
}

// A torpedo launcher that does not turn is no different in what it picks.
#[test]
fn a_torpedo_takes_capitals_only() {
    let mut spec = launcher(ROLE_AC);
    spec.warhead = WARHEAD_TORPEDO;
    let mount = Mount::new(1, 1, v(0.0, 0.0, -200.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 45f64.to_radians(), true, 0.0, spec);
    let bodies = [(1, v(0.0, 0.0, 0.0), 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -2000.0), 8.0, 0, 1, LIVE)];
    let mut run = Run::with(rows_of(&bodies, None), mount);
    assert!(run.first_shots(60).is_none());
    run.rows.radii[1] = 400.0;
    run.rows.kinds[1] = 1;
    assert!(run.first_shots(60).is_some());
}
