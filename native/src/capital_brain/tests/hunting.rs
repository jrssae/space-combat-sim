// Ships of a people that hunts (`CapitalSpec::hunts_m`): what they attack beside the warships that fight them (test builds only, outside
// the kernel's engine-free guard).
use super::*;
use crate::rows::{FLAG_HULK, ROLE_CIVILIAN};

const CLOSE_M: f64 = 8000.0;

// `ships` with those at `craft` small ones: civilians, or fighters with `fighters`.
fn sky(ships: &[(i64, Vector3, u32)], craft: &[usize], fighters: bool) -> Rows {
    let mut rows = rows_of(ships);
    for &k in craft {
        (rows.kinds[k], rows.roles[k], rows.radii[k]) = (0, if fighters { 0 } else { ROLE_CIVILIAN }, 60.0);
    }
    rows
}

fn hunter(body: i64) -> CapitalSpec {
    CapitalSpec { hunts_m: CLOSE_M, ..broadside(body) }
}

fn target_of(spec: CapitalSpec, rows: &Rows) -> i64 {
    think(&mut job(vec![entry(spec, 0)]), rows)[0].memory.target
}

#[test]
fn a_hunter_attacks_a_freighter_that_passes_and_anybody_else_does_not() {
    let rows = sky(&[(1, Vector3::ZERO, 0), (2, v(5000.0, 0.0, 0.0), 1)], &[1], false);
    assert_eq!(target_of(broadside(1), &rows), 0);
    let a = &think(&mut job(vec![entry(hunter(1), 0)]), &rows)[0];
    assert_eq!((a.order, a.memory.state), (2, STATE_APPROACH));
    // It has done with a wreck.
    let mut dead = rows.clone();
    dead.flags[1] |= FLAG_HULK;
    assert_eq!(target_of(hunter(1), &dead), 0);
}

#[test]
fn it_attacks_the_nearest_craft_close_to_it_but_none_of_its_own_side() {
    let at = |own: f32, near: f32, far: f32| [(1, Vector3::ZERO, 0), (2, v(own, 0.0, 0.0), 0), (3, v(near, 0.0, 0.0), 1), (4, v(0.0, far, 0.0), 1)];
    assert_eq!(target_of(hunter(1), &sky(&at(900.0, 3000.0, 5000.0), &[1, 2, 3], false)), 3);
    assert_eq!(target_of(hunter(1), &sky(&at(900.0, 6000.0, 5000.0), &[1, 2, 3], false)), 4);
    assert_eq!(target_of(hunter(1), &sky(&at(900.0, 6000.0, 5000.0), &[1, 2, 3], true)), 4, "fighters too");
    assert_eq!(target_of(hunter(1), &sky(&at(900.0, 9000.0, 9000.0), &[1, 2, 3], false)), 0, "these are not close");
}

#[test]
fn a_warship_that_fights_comes_before_any_freighter_and_a_wreck_after() {
    let mut rows = sky(&[(1, Vector3::ZERO, 0), (2, v(1500.0, 0.0, 0.0), 1), (3, v(0.0, 0.0, -20000.0), 1)], &[1], false);
    assert_eq!(target_of(hunter(1), &rows), 3);
    rows.flags[2] |= FLAG_HULK;
    assert_eq!(target_of(hunter(1), &rows), 2);
    rows.positions[1] = v(15000.0, 0.0, 0.0);
    assert_eq!(target_of(hunter(1), &rows), 3, "with nothing close it finishes the wreck, as anybody does");
}

#[test]
fn it_stays_with_the_craft_it_is_after_until_another_is_clearly_nearer() {
    let mut rows = sky(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(0.0, 0.0, -4100.0), 1)], &[1, 2], false);
    let mut j = job(vec![entry(hunter(1), 0)]);
    assert_eq!(think(&mut j, &rows)[0].memory.target, 2);
    settle(&mut j);
    rows.positions[1] = v(4300.0, 0.0, 0.0);
    assert_eq!(think(&mut j, &rows)[0].memory.target, 2);
    rows.positions[1] = v(6000.0, 0.0, 0.0);
    assert_eq!(think(&mut j, &rows)[0].memory.target, 3);
}

#[test]
fn it_goes_along_with_a_freighter_but_does_not_race_after_a_fighter() {
    let mut rows = sky(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4200.0), 1)], &[1], true);
    let pace = Tuning::default().approach_mps;
    for (drift, mps) in [(v(20.0, 0.0, 0.0), 20.0), (v(300.0, 0.0, 0.0), pace)] {
        rows.velocities[1] = drift;
        let velocity = think(&mut job(vec![entry(hunter(1), 0)]), &rows)[0].helm.expect("it steers").velocity;
        assert!((f64::from(velocity.x) - mps).abs() < 1.0, "{velocity:?} beside one at {drift:?}");
    }
}

#[test]
fn it_sends_its_fighters_after_a_freighter_close_to_it() {
    let rows = sky(&[(1, Vector3::ZERO, 0), (2, v(5000.0, 0.0, 0.0), 1), (3, v(12000.0, 0.0, 0.0), 1), (4, v(3000.0, 0.0, 0.0), 0)], &[1, 2, 3], false);
    let threat = |spec: CapitalSpec| think(&mut job(vec![entry(CapitalSpec { carrier: true, ..spec }, 0)]), &rows)[0].memory.threat_fighters;
    assert_eq!((threat(hunter(1)), threat(broadside(1))), (1, 0));
}

#[test]
fn a_captain_leaves_an_enemys_liner_alone_unless_its_people_go_after_those_or_it_was_told_to() {
    let mut rows = sky(&[(1, Vector3::ZERO, 0), (2, v(5000.0, 0.0, 0.0), 1), (3, v(0.0, 0.0, -15000.0), 1)], &[], false);
    rows.prey.harmless = std::sync::Arc::new([2].into());
    assert_eq!(target_of(broadside(1), &rows), 3, "the warship behind it is a target");
    rows.positions[2] = v(0.0, 0.0, -90000.0);
    assert_eq!(target_of(broadside(1), &rows), 0);
    let mut ordered = entry(broadside(1), 0);
    ordered.status.ordered = 2;
    assert_eq!(think(&mut job(vec![ordered]), &rows)[0].memory.target, 2);
    rows.prey.hunters = vec![true];
    assert_eq!(target_of(broadside(1), &rows), 2);
}
