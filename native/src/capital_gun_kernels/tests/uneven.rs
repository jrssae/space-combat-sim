//! Guns that fire unevenly: a battery rains, no two guns on one beat, at the rate its cycle gives.

use super::*;

const SECONDS: usize = 80;

// Fifteen plain turrets on one ship with a capital in reach, and the ticks each fired at.
fn fired(uneven: f64, clumps: u32) -> Vec<Vec<usize>> {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 500.0, -1500.0), 300.0, 1, 1, LIVE)];
    let mut run = turrets(&bodies, GunSpec { cycle_s: 4.0, ..gun(ROLE_AC) }, 15, false);
    let battery = run.mounts[0].id;
    for m in &mut run.mounts {
        m.rain = Rain { uneven, clumps, battery };
    }
    let mut out = vec![Vec::new(); 15];
    for tick in 0..SECONDS * 60 {
        for shot in run.tick().0 {
            out[shot.mount as usize].push(tick);
        }
    }
    out
}

fn most_at_once(fired: &[Vec<usize>]) -> usize {
    let mut at = vec![0; SECONDS * 60];
    fired.iter().flatten().for_each(|&t| at[t] += 1);
    at.into_iter().max().unwrap_or(0)
}

#[test]
fn an_uneven_battery_rains_at_the_rate_of_its_cycle() {
    let (plain, rain) = (fired(0.0, 0), fired(1.0, 0));
    assert_eq!(most_at_once(&plain), 15, "plain guns fire as one");
    assert!(most_at_once(&rain) <= 4, "{} at once", most_at_once(&rain));
    for (k, own) in rain.iter().enumerate() {
        assert!(own.len().abs_diff(SECONDS / 4) <= 1, "gun {k}: {} shots in {SECONDS} s", own.len());
        let gaps: Vec<usize> = own.windows(2).map(|w| w[1] - w[0]).collect();
        assert!(gaps.iter().max() > gaps.iter().min().map(|g| g + 60).as_ref(), "gun {k} keeps no beat: {gaps:?}");
    }
    assert_eq!(rain, fired(1.0, 0), "the same every time");
}

#[test]
fn a_battery_with_clumps_fires_some_shots_alone_and_some_together() {
    let rain = fired(1.0, 6);
    for (k, own) in rain.iter().enumerate() {
        assert!(own.len().abs_diff(SECONDS / 4) <= 1, "gun {k}: {} shots in {SECONDS} s", own.len());
    }
    // The shots in the order they fell, cut into clumps where nothing falls for a tenth of a second.
    let mut all: Vec<usize> = rain.iter().flatten().copied().collect();
    all.sort_unstable();
    let mut sizes = vec![1];
    for w in all.windows(2) {
        if w[1] - w[0] > 6 { sizes.push(1) } else { *sizes.last_mut().unwrap() += 1 }
    }
    let share = |f: fn(usize) -> bool| sizes.iter().filter(|&&n| f(n)).count() as f64 / sizes.len() as f64;
    assert!(share(|n| n == 1) > 0.15, "some alone: {sizes:?}");
    assert!(share(|n| n >= 4) > 0.15, "some in clumps: {sizes:?}");
    assert!(share(|n| n >= 12) < 0.05, "never the whole battery: {sizes:?}");
    assert_eq!(rain, fired(1.0, 6), "the same every time");
}
