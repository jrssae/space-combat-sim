// A line of warships under way: by the clear shot tests' model of the helm, told what `FleetClosing` tells them, they meet no freighter and
// stay in line (test builds only, outside the kernel's engine-free guard).
use std::sync::Arc;

use super::super::tests::{NOBODYS, freighter};
use super::super::{Hull, Pose};
use super::*;
use crate::capital_brain::clear_shot::tests::{OURS, SHIP, Sky, THEIRS, ship, v};
use crate::relations::{FRIENDLY, HOSTILE, NEUTRAL, Relations};
use crate::v3::scale;

const MPS: f32 = 90.0;
/// What a line changes its course by in a second at most, m/s: its weakest side thrusters.
const SLEW: f64 = 1.0;

// Ships of ours abreast at `xs`, under way along -z at `MPS`; the second is quicker aside than the others, and brakes by turning about.
fn abreast(xs: &[f32]) -> Sky {
    let hulls: Vec<_> = xs.iter().enumerate().map(|(k, &x)| (k as i64 + 1, v(x, 0.0, 0.0), OURS, SHIP)).collect();
    let mut specs: Vec<_> = hulls.iter().map(|h| ship(h.0, false)).collect();
    if let Some(second) = specs.get_mut(1) {
        (second.helm.retros, second.helm.weak_retros) = (false, true);
        (second.helm.cap.a_rcs_x, second.helm.cap.a_rcs_y, second.helm.cap.a_retro) = (3.0, 3.0, 0.4);
    }
    let mut sky = Sky::new(&hulls, &specs);
    sky.helms = true;
    sky.job.relations = Arc::new(Relations::new(3, &[FRIENDLY, HOSTILE, NEUTRAL, HOSTILE, FRIENDLY, NEUTRAL, NEUTRAL, NEUTRAL, FRIENDLY]).expect("three factions"));
    for (r, e) in sky.job.entries.iter_mut().enumerate() {
        sky.rows.velocities[r] = v(0.0, 0.0, -MPS);
        (e.helm.heading, e.helm.level, e.status.mode) = (v(0.0, 0.0, -1.0), true, MODE_HELD);
    }
    sky
}

// Flies `seconds` as `FleetClosing` does: every half second each is told the line's speed and its way aside, which comes on slowly. Gives the least
// gap between any ship and row `j`, and how far the ships strayed from their places against the first, m.
fn run(sky: &mut Sky, j: usize, seconds: usize) -> (f64, f64) {
    let ships = sky.job.entries.len();
    let places: Vec<_> = (0..ships).map(|r| sub(sky.rows.positions[r], sky.rows.positions[0])).collect();
    let told = v(0.0, 0.0, -MPS);
    let (mut aside, mut least, mut strayed) = (Vector3::ZERO, f64::INFINITY, 0.0_f64);
    for _ in 0..seconds * 2 {
        let way = sky.job.entries.iter().find_map(|e| e.memory.gives_way.map(|g| g.by())).unwrap_or(Vector3::ZERO);
        let step = sub(way, aside);
        let most = 0.5 * SLEW;
        aside = if f64::from(length(step)) > most { add(aside, scale(step, (most / f64::from(length(step))) as f32)) } else { way };
        for e in &mut sky.job.entries {
            e.helm.velocity = add(told, aside);
            e.helm.steady = holds_bow(aside, e.helm.heading, false);
            e.status.line = Some(Line { id: 7, told, brakes: false });
        }
        sky.fly(0.5);
        for r in 0..ships {
            let hull = Hull::of(&sky.rows, &|_| r as i64, r);
            let off = sub(sky.rows.positions[j], sky.rows.positions[r]);
            least = least.min(hull.gap(&Pose::of(&sky.rows, r), off, 500.0) - sky.rows.radii[j]);
            strayed = strayed.max(f64::from(length(sub(sub(sky.rows.positions[r], sky.rows.positions[0]), places[r]))));
        }
    }
    (least, strayed)
}

#[test]
fn a_line_goes_round_a_freighter_together() {
    for (at, drift) in [(v(30.0, 0.0, -5000.0), Vector3::ZERO), (v(600.0, 20.0, -5000.0), Vector3::ZERO), (v(-2500.0, 0.0, -5000.0), v(45.0, 0.0, 0.0))] {
        let mut blind = abreast(&[0.0, 600.0, -600.0]);
        let j = freighter(&mut blind, at, drift, NOBODYS);
        blind.rows.roles[j] = 0;
        assert!(run(&mut blind, j, 75).0 < 60.0, "nobody comes near {at:?}");
        let mut sky = abreast(&[0.0, 600.0, -600.0]);
        let j = freighter(&mut sky, at, drift, NOBODYS);
        let (gap, strayed) = run(&mut sky, j, 75);
        assert!(gap > 20.0, "{gap:.0} m off the one at {at:?}");
        assert!(strayed < 60.0, "a ship strayed {strayed:.0} m from its place, round the one at {at:?}");
        assert!(sky.rows.positions.iter().take(3).all(|p| p.z < -3500.0), "they came on");
        assert!(sky.job.entries[1..].iter().all(|e| e.memory.gives_way.is_none()), "one thinks for all");
    }
}

#[test]
fn past_it_the_line_is_told_its_course_again() {
    let mut sky = abreast(&[0.0, 600.0]);
    let j = freighter(&mut sky, v(0.0, 0.0, -3500.0), Vector3::ZERO, NOBODYS);
    run(&mut sky, j, 90);
    assert!(sky.job.entries.iter().all(|e| e.memory.gives_way.is_none()));
    assert!(length(sub(sky.rows.velocities[0], v(0.0, 0.0, -MPS))) < 1.0, "{:?}", sky.rows.velocities[0]);
}

#[test]
fn it_is_only_the_line_that_does_and_not_one_that_hunts() {
    let gives_way = |line: bool, raiders: bool, hunts: bool, faction: u32| {
        let mut sky = abreast(&[0.0, 600.0]);
        freighter(&mut sky, v(0.0, 0.0, -2500.0), Vector3::ZERO, faction);
        sky.job.raiders_ix = raiders.then_some(OURS);
        for e in &mut sky.job.entries {
            e.helm.velocity = v(0.0, 0.0, -MPS);
            e.status.line = line.then_some(Line { id: 7, told: v(0.0, 0.0, -MPS), brakes: false });
            std::sync::Arc::make_mut(&mut e.spec).hunts_m = if hunts { 8000.0 } else { 0.0 };
        }
        sky.fly(0.5);
        sky.job.entries[0].memory.gives_way.is_some()
    };
    assert!(gives_way(true, false, false, NOBODYS));
    assert!(gives_way(true, false, false, THEIRS), "an enemy's freighter is a civilian too");
    assert!(!gives_way(false, false, false, NOBODYS), "other orders are flown as given");
    assert!(gives_way(true, true, false, THEIRS), "raiders do not take their prey on the way in");
    assert!(!gives_way(true, false, true, THEIRS), "those who hunt mind nobody");
    assert!(gives_way(true, false, true, OURS), "but not for one of their own");
}

#[test]
fn a_line_with_nobody_in_its_way_flies_as_told() {
    let mut sky = abreast(&[0.0, 600.0]);
    let j = freighter(&mut sky, v(-900.0, 0.0, -4000.0), Vector3::ZERO, NOBODYS);
    let (_, strayed) = run(&mut sky, j, 60);
    assert!(strayed < 1.0 && sky.at(1).x.abs() < 1.0, "{strayed:.1} m, {:?}", sky.at(1));
}
