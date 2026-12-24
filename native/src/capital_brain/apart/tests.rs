// Capitals keeping apart: what a course is cut to beside another hull, and by the clear shot tests' model of the helm that ships
// abreast close on one target and turn without touching (test builds only, outside the kernel's engine-free guard).
use std::sync::Arc;

use super::*;
use crate::capital_brain::clear_shot::tests::{LONG, OURS, SHIP, Sky, THEIRS, ship, v};

// The least gap between any two of ours over `seconds`, m.
fn least_gap(sky: &mut Sky, ours: usize, seconds: usize) -> f64 {
    let mut least = f64::INFINITY;
    for _ in 0..seconds {
        sky.fly(1.0);
        for a in 0..ours {
            for b in a + 1..ours {
                let rows = &sky.rows;
                let (x, y) = (bar_of(rows, a), bar_of(rows, b));
                let (d, _) = between_bars(sub(rows.positions[a], rows.positions[b]), &x, nose(&rows.bases[a]), &y, nose(&rows.bases[b]));
                least = least.min(d - x.half - y.half);
            }
        }
    }
    least
}

// `n` of ours `spacing` apart, `far` from their one foe, of an Omega's size and on its helm: it turns by a degree a second and pushes
// 0.1 m/s2 aside.
fn abreast(n: usize, spacing: f32, far: f32) -> Sky {
    let mut hulls = vec![];
    for k in 0..n {
        hulls.push((k as i64 + 1, v(spacing * (k as f32 - 0.5 * (n as f32 - 1.0)), 0.0, 0.0), OURS, LONG));
    }
    hulls.push((99, v(0.0, 0.0, -far), THEIRS, SHIP));
    let brains: Vec<_> = (0..n)
        .map(|k| {
            let mut spec = ship(k as i64 + 1, false);
            let cap = &mut spec.helm.cap;
            (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (1.2, 0.6, 0.1, 0.1);
            (cap.rate_max, cap.alpha_max) = (v(0.0175, 0.0175, 0.0175), v(0.0018, 0.0018, 0.0018));
            spec
        })
        .collect();
    let mut sky = Sky::new(&hulls, &brains);
    sky.helms = true;
    sky
}

// The same on quick helms: about 30 degrees a second, 4 m/s2 ahead and 1.7 aside, closing in at 80 m/s. Their foe has a captain too,
// told to stay where it is.
fn quick_abreast(n: usize, spacing: f32, far: f32) -> Sky {
    let mut sky = abreast(n, spacing, far);
    sky.job.tuning.approach_mps = 80.0;
    let mut foe = sky.job.entries[0].clone();
    foe.ordinal = n as i64;
    foe.status.mode = crate::capital_brain::MODE_HELD;
    foe.spec = Arc::new(ship(99, false));
    sky.job.entries.push(foe);
    for e in &mut sky.job.entries[..n] {
        let mut spec = (*e.spec).clone();
        let cap = &mut spec.helm.cap;
        (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (4.4, 2.2, 1.7, 1.7);
        (cap.rate_max, cap.alpha_max) = (v(0.53, 0.53, 0.53), v(0.44, 0.44, 0.44));
        spec.mounts.iter_mut().for_each(|m| m.range_m = 4500.0); // it closes in to where it could no longer stop short at that speed
        e.spec = Arc::new(spec);
    }
    sky
}

#[test]
fn quick_ones_abreast_do_not_touch_either() {
    let mut worst = (f64::INFINITY, String::new());
    for (n, spacing) in [(2, 1000.0), (2, 1200.0), (2, 2000.0), (2, 3000.0), (3, 1200.0), (3, 2600.0)] {
        for far in [4500.0, 6000.0, 8000.0] {
            let gap = least_gap(&mut quick_abreast(n, spacing, far), n, 200);
            if gap < worst.0 {
                worst = (gap, format!("{n} at {spacing} m, {far} m off"));
            }
        }
    }
    assert!(worst.0 > 100.0, "{:.0} m: {}", worst.0, worst.1);
}

#[test]
fn closing_on_a_foe_dead_ahead_it_keeps_its_bow_there() {
    let mut sky = quick_abreast(1, 0.0, 8000.0);
    sky.job.entries[0].spec = {
        let mut spec = (*sky.job.entries[0].spec).clone();
        spec.mounts.iter_mut().for_each(|m| (m.axis, m.cos_half) = (v(0.0, 0.0, -1.0), 0.9));
        Arc::new(spec)
    };
    let mut off = 0.0_f64;
    for _ in 0..120 {
        sky.fly(1.0);
        off = off.max(f64::from(nose(&sky.rows.bases[0]).angle_to(v(0.0, 0.0, -1.0))));
    }
    assert!(off < 0.1, "its bow swung {:.0} degrees off", off.to_degrees());
}

#[test]
fn ships_abreast_close_in_and_turn_without_touching() {
    let mut worst = f64::INFINITY;
    for (n, spacing) in [(2, 1000.0), (2, 2000.0), (2, 3000.0), (3, 1200.0), (3, 2600.0)] {
        for far in [4500.0, 8000.0] {
            let mut sky = abreast(n, spacing, far);
            let gap = least_gap(&mut sky, n, 400);
            worst = worst.min(gap);
        }
    }
    assert!(worst > 100.0, "{worst:.0} m");
}

#[test]
fn without_the_room_they_do_touch() {
    let mut touched = 0;
    for spacing in [1000.0, 2000.0, 3000.0] {
        for (n, clear) in [(2, true), (2, false), (3, true), (3, false)] {
            let mut sky = abreast(n, spacing, 9000.0);
            sky.job.tuning.apart_m = 0.0;
            if !clear {
                sky.job.tuning.clear_shot_most_m = 0.0;
            }
            let gap = least_gap(&mut sky, n, 400);
            touched += usize::from(gap < 0.0);
        }
    }
    assert!(touched >= 3, "the scene shows little: {touched} of 12 touch");
}

#[test]
fn a_ship_alone_or_far_from_others_keeps_its_course() {
    let mut a = abreast(2, 14000.0, 4500.0);
    let mut b = abreast(2, 14000.0, 4500.0);
    b.job.tuning.apart_m = 0.0;
    a.fly(60.0);
    b.fly(60.0);
    assert_eq!(a.at(1), b.at(1));
}
