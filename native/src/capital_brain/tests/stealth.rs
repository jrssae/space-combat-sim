//! A computer-flown capital against a stealthy ship: it closes until it has the lock, and the one that gives it stays there.

use super::*;
use crate::rows::Lock;
use crate::stealth::SHARED;

// The ship at the origin with guns of 12 km, body 2 a stealthy ship `far` m ahead, and what the side holds.
fn scene(far: f32, locks: Vec<Lock>) -> (CapitalJob, Rows) {
    let mut spec = broadside(1);
    for m in &mut spec.mounts {
        m.range_m = 12000.0;
    }
    let cap = &mut spec.helm.cap;
    (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (2.0, 1.0, 1.0, 1.0); // it closes only as fast as it can stop
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -far), 1)]);
    rows.stealth.levels = vec![0, SHARED];
    rows.stealth.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
    rows.stealth.close_share = 0.9;
    rows.stealth.locks = locks;
    (job(vec![entry(spec, 0), entry(broadside(2), 1)]), rows)
}

fn held(giver: i64) -> Vec<Lock> {
    vec![Lock { target: 2, faction: 0, giver }]
}

// How fast the first ship means to close on the target, m/s, and its state and aim.
fn closing(far: f32, locks: Vec<Lock>) -> (f32, u8, Option<Vector3>) {
    let (mut j, rows) = scene(far, locks);
    let a = think(&mut j, &rows).into_iter().find(|a| a.body == 1).expect("it thinks");
    (-a.helm.expect("a course").velocity.z, a.memory.state, a.memory.aim)
}

#[test]
fn it_closes_inside_its_lock_distance_and_a_friends_lock_leaves_it_at_its_guns_range() {
    let (mut plain, mut rows) = scene(8400.0, vec![]);
    rows.stealth.levels.clear();
    let a = &think(&mut plain, &rows)[0];
    assert_eq!(a.memory.state, STATE_ENGAGE, "no stealth: at 0.7 of its guns' range");
    let (speed, state, aim) = closing(8400.0, vec![]);
    assert!(speed > 39.0 && state == STATE_APPROACH && aim.is_none(), "no lock: it comes, and has no part to aim at");
    let (speed, state, aim) = closing(8400.0, held(9));
    assert!(speed.abs() < 0.5 && state == STATE_ENGAGE, "a friend gives it: {speed}");
    assert!(aim.is_some(), "with a lock it picks a part");
    let (speed, ..) = closing(5400.0, held(1));
    assert!(speed.abs() < 0.5, "the giver holds at 0.9 of 6 km: {speed}");
    let (speed, ..) = closing(5400.0, held(9));
    assert!(speed < -30.0, "another may go back out: {speed}");
    let (speed, ..) = closing(7000.0, held(0));
    assert!(speed > 30.0, "the giver is gone: the next one comes at once");
}

#[test]
fn over_ten_minutes_the_giver_holds_its_place_without_swinging_out() {
    let (mut j, mut rows) = scene(8000.0, vec![]);
    j.entries.truncate(1);
    let (mut nearest, mut farthest) = (f64::INFINITY, 0.0_f64);
    for step in 0..3000 {
        let far = f64::from(length(sub(rows.positions[1], rows.positions[0])));
        rows.stealth.locks = if far <= 6000.0 { held(1) } else { vec![] };
        if step > 1500 {
            (nearest, farthest) = (nearest.min(far), farthest.max(far));
        }
        think(&mut j, &rows);
        let velocity = j.answers[0].helm.map_or(Vector3::ZERO, |c| c.velocity);
        settle(&mut j);
        rows.positions[0] = add(rows.positions[0], scale(velocity, 0.2));
    }
    assert!(nearest > 5300.0 && farthest < 5600.0, "between {nearest} and {farthest} m");
}
