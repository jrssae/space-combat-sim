//! Two guns in one housing that turns: it is laid on the leading gun's target, and the other fires along it.

use super::*;
use crate::capital_gun_arcs::{Arc as Swing, between};

// A house on top of a ship at the origin, a slow gun of 6 km reach (the leader) and a quick one of 3 km in it; a fighter 2 km off the
// starboard beam and, `far` off it to port, a warship.
fn house(far: f32) -> Run {
    let spec = |range_m: f64| GunSpec { traverse_rad_s: 1.0, elevation_rad_s: 1.0, range_m, ..gun(ROLE_DUAL) };
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(2000.0, 200.0, 0.0), 8.0, 0, 1, LIVE), (3, v(-far, 300.0, 0.0), 200.0, 1, 1, LIVE)];
    let mount = |range_m: f64, mate: usize, leads: bool| {
        let mut m = Mount::new(1, 1, v(0.0, 40.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 95f64.to_radians(), false, 10.0, spec(range_m));
        m.arc = Some(Swing { mate: Some((mate, leads)), ..Swing::new(std::f64::consts::PI, 80f64.to_radians(), 0.0) });
        m.capitals_only = leads;
        m
    };
    let mut run = Run::with(rows_of(&bodies, None), mount(6000.0, 1, true));
    run.mounts.push(mount(3000.0, 0, false));
    run.owner_of = vec![0; 2];
    run
}

fn apart(run: &Run) -> f64 {
    between((run.mounts[0].azimuth, run.mounts[0].elevation), (run.mounts[1].azimuth, run.mounts[1].elevation))
}

#[test]
fn the_housing_is_laid_on_the_leaders_target_and_both_fire_at_it() {
    let mut run = house(2500.0);
    let mut by = [0, 0];
    for _ in 0..900 {
        for shot in run.tick().0 {
            by[shot.mount as usize] += 1;
            assert_eq!(shot.target, 3, "the leader's target");
            assert!(apart(&run) < 0.15, "fired {:.2} rad off the housing", apart(&run));
        }
    }
    assert!(by[0] > 0 && by[1] > 0, "{by:?}");
}

#[test]
fn with_nothing_for_the_leader_the_housing_follows_the_other_gun() {
    let mut run = house(9000.0);
    let mut fired = 0;
    for _ in 0..900 {
        for shot in run.tick().0 {
            fired += 1;
            assert_eq!((shot.mount, shot.target), (1, 2));
            assert!(apart(&run) < 0.15, "fired {:.2} rad off the housing", apart(&run));
        }
    }
    assert!(fired > 0);
}
