// A warship in gun range that keeps its bow on its foe: by the clear shot tests' model of the helm it closes in, follows a foe that
// crosses, and stops short of one that stops, without turning about; and it does turn about against a ram and beyond its guns (test
// builds only, outside the kernel's engine-free guard).
use std::sync::Arc;

use super::*;
use crate::capital_brain::clear_shot::tests::{OURS, SHIP, Sky, THEIRS, ship, v};

const RANGE_M: f64 = 6000.0;

// Ours on a heavy hull's helm, its thrusters pushing back at `retro` m/s2 (0.4: weak; 2: a brake), closing at 80 m/s, and its foe `far`
// off its bow flying at `foe`.
fn chase(retro: f64, far: f32, foe: Vector3) -> Sky {
    let mut spec = ship(1, true);
    (spec.helm.retros, spec.helm.weak_retros) = (retro >= 1.0, retro < 1.0);
    let cap = &mut spec.helm.cap;
    (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (4.0, retro, 1.7, 1.7);
    (cap.rate_max, cap.alpha_max) = (v(0.53, 0.53, 0.53), v(0.44, 0.44, 0.44));
    let mut sky = Sky::new(
        &[
            (1, Vector3::ZERO, OURS, SHIP),
            (2, v(0.0, 0.0, -far), THEIRS, SHIP),
        ],
        &[spec],
    );
    sky.helms = true;
    sky.job.tuning.approach_mps = 80.0;
    sky.rows.velocities[1] = foe;
    sky
}

#[derive(Debug)]
struct Went {
    turns: usize,
    worst_deg: f64,
    least_m: f64,
    last_m: f64,
}

// How `seconds` of it go once the foe is in gun range: the times it turned about, its bow's furthest from its foe, how near it came.
fn went(sky: &mut Sky, seconds: usize) -> Went {
    let mut out = Went {
        turns: 0,
        worst_deg: 0.0,
        least_m: f64::INFINITY,
        last_m: 0.0,
    };
    let mut flipped = false;
    for _ in 0..seconds * 5 {
        sky.fly(0.2);
        let way = sub(sky.at(2), sky.at(1));
        let far = f64::from(length(way));
        let flips = sky.job.entries[0].helm.flipping;
        if far <= RANGE_M {
            out.turns += usize::from(flips && !flipped);
            out.worst_deg = out
                .worst_deg
                .max(f64::from(nose(&sky.rows.bases[0]).angle_to(way)).to_degrees());
        }
        flipped = flips;
        out.least_m = out.least_m.min(far);
        out.last_m = far;
    }
    out
}

#[test]
fn a_heavy_hull_closes_in_with_its_bow_on_its_foe() {
    let hold = 0.7 * RANGE_M;
    for retro in [0.4, 2.0] {
        for (far, foe) in [
            (12000.0, Vector3::ZERO),
            (12000.0, v(0.0, 0.0, 30.0)),
            (6500.0, Vector3::ZERO),
        ] {
            let g = went(&mut chase(retro, far, foe), 420);
            assert!(
                g.turns == 0 && g.worst_deg < 20.0,
                "{retro} m/s2 back, from {far} m, foe at {foe:?}: {g:?}"
            );
            assert!(
                g.least_m > 0.9 * hold,
                "it does not go past where it fights from: {g:?}"
            );
            assert!(
                foe != Vector3::ZERO || (g.last_m - hold).abs() < 150.0,
                "and gets there: {g:?}"
            );
        }
    }
}

#[test]
fn it_follows_a_foe_that_crosses_with_its_bow_on_it() {
    let g = went(&mut chase(0.4, 4500.0, v(120.0, 0.0, 0.0)), 240);
    assert!(g.turns == 0 && g.worst_deg < 45.0, "{g:?}");
}

#[test]
fn far_off_it_still_turns_about_to_slow() {
    let mut sky = chase(0.4, 12000.0, Vector3::ZERO);
    let mut turned = false;
    while length(sub(sky.at(2), sky.at(1))) > RANGE_M as f32 {
        sky.fly(0.2);
        turned |= sky.job.entries[0].helm.flipping;
    }
    assert!(turned, "beyond its guns it brakes on its mains");
}

#[test]
fn a_ram_its_thrusters_cannot_stop_is_the_one_reason_to_turn_about() {
    let mut sky = chase(0.4, 1500.0, Vector3::ZERO);
    sky.rows.velocities[0] = v(0.0, 0.0, -60.0);
    let g = went(&mut sky, 120);
    assert!(
        g.turns >= 1 && g.least_m > 460.0,
        "it turned about and stopped short: {g:?}"
    );
    // The same at a walk: its thrusters do.
    let mut sky = chase(0.4, 1500.0, Vector3::ZERO);
    sky.rows.velocities[0] = v(0.0, 0.0, -15.0);
    let g = went(&mut sky, 120);
    assert!(g.turns == 0 && g.least_m > 460.0, "{g:?}");
    // And past one that is off its way it holds its bow.
    let mut sky = chase(0.4, 1500.0, Vector3::ZERO);
    sky.rows.positions[1] = add(sky.rows.positions[1], v(1200.0, 0.0, 0.0));
    sky.rows.velocities[0] = v(0.0, 0.0, -60.0);
    assert_eq!(went(&mut sky, 20).turns, 0);
}

#[test]
fn it_turns_about_once_for_a_foe_that_stops_dead_in_a_chase() {
    let mut sky = chase(0.4, 4200.0, v(0.0, 0.0, -100.0));
    sky.rows.velocities[0] = v(0.0, 0.0, -100.0);
    assert_eq!(went(&mut sky, 60).turns, 0, "it follows with its bow on it");
    sky.rows.velocities[1] = Vector3::ZERO;
    let g = went(&mut sky, 300);
    assert!(g.turns == 1 && g.least_m > 0.5 * 0.7 * RANGE_M, "{g:?}");
    // One that comes at it as fast is met bow on.
    let g = went(&mut chase(0.4, 6000.0, v(0.0, 0.0, 50.0)), 60);
    assert!(g.turns == 0 && g.worst_deg < 20.0, "{g:?}");
}

#[test]
fn orders_and_a_withdrawal_do_not_hold_it() {
    let mut sky = chase(0.4, 4000.0, Vector3::ZERO);
    sky.fly(1.0);
    assert!(sky.job.entries[0].helm.steady);
    sky.job.entries[0].status.break_off = true;
    sky.fly(1.0);
    assert!(
        !sky.job.entries[0].helm.steady,
        "running, it turns as it likes"
    );
}

#[test]
fn the_brake_is_the_push_against_its_way() {
    let mut spec = ship(1, true);
    (spec.helm.cap.a_main, spec.helm.cap.a_retro) = (4.0, 0.4);
    (spec.helm.cap.a_rcs_x, spec.helm.cap.a_rcs_y) = (1.7, 1.7);
    let spec = Arc::new(spec);
    let ahead = v(0.0, 0.0, -1.0);
    for (way, push) in [
        (ahead, 0.4),
        (v(1.0, 0.0, 0.0), 1.7),
        (v(0.0, 0.0, 1.0), 4.0),
    ] {
        assert!(
            (brakes(&spec.helm, ahead, way) - push).abs() < 1e-6,
            "{way:?}"
        );
    }
}
