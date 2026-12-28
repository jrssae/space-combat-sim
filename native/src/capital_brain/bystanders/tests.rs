// Captains and civilians: by the clear shot tests' model of the helm, a warship that closes in, turns or flies on meets no freighter and
// still gets where it is going (test builds only, outside the kernel's engine-free guard).
use std::sync::Arc;

use super::*;
use crate::capital_brain::clear_shot::tests::{LONG, OURS, SHIP, Sky, THEIRS, ship, v};
use crate::capital_brain::{MODE_HELD, STATE_ENGAGE, STATE_IDLE};
use crate::relations::{FRIENDLY, HOSTILE, NEUTRAL, Relations};
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_RIGID, ROLE_CIVILIAN, ROLE_COMBAT};

pub(super) const NOBODYS: u32 = 2;
const FREIGHTER_M: f64 = 90.0;
/// A long hull whose flank guns look past its sides.
const KEEL: [f64; 3] = [30.0, 30.0, 700.0];

// One of ours at the origin on today's quick helm (30 degrees a second, 4 m/s2 ahead, 1.8 aside), its bow along -z, and its foe at `foe`.
fn duel(foe: Vector3, half: [f64; 3]) -> Sky {
    let mut spec = ship(1, false);
    spec.helm.retros = false;
    spec.helm.weak_retros = true;
    spec.mounts.iter_mut().for_each(|m| m.cos_half = 0.5); // its flanks bear, its bow does not
    let cap = &mut spec.helm.cap;
    (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (4.0, 0.4, 1.8, 1.8);
    (cap.rate_max, cap.alpha_max) = (v(0.56, 0.56, 0.56), v(0.46, 0.46, 0.46));
    let mut sky = Sky::new(&[(1, Vector3::ZERO, OURS, half), (99, foe, THEIRS, SHIP)], &[spec]);
    sky.helms = true;
    sky.rows.rigid[0] = true;
    sky.job.tuning.approach_mps = 80.0;
    let table = [
        FRIENDLY, HOSTILE, NEUTRAL, //
        HOSTILE, FRIENDLY, NEUTRAL, //
        NEUTRAL, NEUTRAL, FRIENDLY,
    ];
    sky.job.relations = Arc::new(Relations::new(3, &table).expect("three factions"));
    sky.job.entries[0].helm.level = true;
    sky
}

// A freighter of `faction` at `at`, drifting at `drift`; its row.
pub(super) fn freighter(sky: &mut Sky, at: Vector3, drift: Vector3, faction: u32) -> usize {
    sky.rock(at, FREIGHTER_M);
    let rows = &mut sky.rows;
    let j = rows.ids.len() - 1;
    (rows.velocities[j], rows.faction_ix[j], rows.kinds[j], rows.flags[j]) = (drift, faction, 0, FLAG_RIGID | FLAG_HULL_ACTIVE);
    (rows.rigid[j], rows.is_static[j], rows.hull_fraction[j], rows.roles[j]) = (true, false, 1.0, ROLE_CIVILIAN);
    j
}

// Flies `seconds` and gives the least gap between our hull and row `j` meanwhile, m.
fn least_gap(sky: &mut Sky, j: usize, seconds: usize) -> f64 {
    let mut least = f64::INFINITY;
    for _ in 0..seconds * 4 {
        sky.fly(0.25);
        let hull = Hull::of(&sky.rows, &|_| 0, 0);
        let off = sub(sky.rows.positions[j], sky.rows.positions[0]);
        least = least.min(hull.gap(&Pose::of(&sky.rows, 0), off, 500.0) - sky.rows.radii[j]);
    }
    least
}

// The same with a rule that does not know the freighter for a civilian: what happened before.
fn unseen(mut sky: Sky, j: usize, seconds: usize) -> f64 {
    sky.rows.roles[j] = ROLE_COMBAT;
    least_gap(&mut sky, j, seconds)
}

fn off_its_foe(sky: &Sky) -> f64 {
    f64::from(length(sub(sky.at(99), sky.at(1))))
}

#[test]
fn closing_in_it_goes_round_a_freighter_on_its_way() {
    let scene = || {
        let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
        let j = freighter(&mut sky, v(40.0, 20.0, -2600.0), Vector3::ZERO, NOBODYS);
        (sky, j)
    };
    let (sky, j) = scene();
    assert!(unseen(sky, j, 60) < 0.0, "nothing is in its way");
    let (mut sky, j) = scene();
    let gap = least_gap(&mut sky, j, 90);
    assert!(gap > 30.0, "{gap:.0} m");
    // It is in its fight about as soon as with nobody there.
    let mut alone = duel(v(0.0, 0.0, -9000.0), LONG);
    alone.fly(90.0);
    assert!(off_its_foe(&sky) < off_its_foe(&alone) + 300.0, "{:.0} against {:.0} m", off_its_foe(&sky), off_its_foe(&alone));
    assert_eq!(sky.job.entries[0].memory.target, 99);
}

#[test]
fn it_meets_nobody_who_crosses_its_way() {
    for (from, drift) in [(-1500.0, 45.0), (-1500.0, 30.0), (1800.0, -60.0)] {
        let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
        let j = freighter(&mut sky, v(from, 0.0, -2600.0), v(drift, 0.0, 0.0), NOBODYS);
        let gap = least_gap(&mut sky, j, 90);
        assert!(gap > 20.0, "{gap:.0} m, from {from} at {drift}");
    }
}

#[test]
fn a_turn_waits_for_a_freighter_in_its_sweep_but_not_for_ever() {
    // Its foe stands off its bow where its flanks bear: it turns through a quarter, its bow or stern through the freighter beside it.
    for x in [300.0, -300.0, 500.0] {
        for z in [-450.0, 450.0] {
            let scene = || {
                let mut sky = duel(v(0.0, 0.0, -4200.0), KEEL);
                let j = freighter(&mut sky, v(x, 0.0, z), Vector3::ZERO, NOBODYS);
                (sky, j)
            };
            let (mut sky, j) = scene();
            let gap = least_gap(&mut sky, j, 60);
            assert!(gap > 0.0, "{gap:.0} m, freighter at {x}, {z}");
            let off = f64::from(nose(&sky.rows.bases[0]).angle_to(normalized(sub(sky.at(99), sky.at(1))))).to_degrees();
            assert!((40.0..140.0).contains(&off), "its flank bears after a minute: {off:.0} degrees, freighter at {x}, {z}");
        }
    }
    let mut sky = duel(v(0.0, 0.0, -4200.0), KEEL);
    let j = freighter(&mut sky, v(500.0, 0.0, -450.0), Vector3::ZERO, NOBODYS);
    let mut other = duel(v(0.0, 0.0, -4200.0), KEEL);
    let i = freighter(&mut other, v(-500.0, 0.0, -450.0), Vector3::ZERO, NOBODYS);
    assert!(unseen(sky, j, 60).min(unseen(other, i, 60)) < 0.0, "no turn sweeps through it");
}

#[test]
fn a_freighter_that_is_merely_near_changes_nothing() {
    let mut alone = duel(v(0.0, 0.0, -9000.0), SHIP);
    let mut sky = duel(v(0.0, 0.0, -9000.0), SHIP);
    freighter(&mut sky, v(900.0, 0.0, -2500.0), Vector3::ZERO, NOBODYS);
    freighter(&mut sky, v(-900.0, 300.0, -1000.0), v(0.0, 0.0, -20.0), OURS);
    alone.fly(60.0);
    sky.fly(60.0);
    assert_eq!(sky.at(1), alone.at(1));
}

#[test]
fn one_that_comes_at_it_by_itself_is_left_to_its_pilot_until_it_is_near() {
    let mut sky = duel(v(0.0, 0.0, -4200.0), SHIP);
    sky.fly(60.0);
    let from = sky.at(1);
    let j = freighter(&mut sky, add(from, v(0.0, 1500.0, 0.0)), v(0.0, -60.0, 0.0), NOBODYS);
    sky.fly(10.0);
    assert!(!sky.job.entries[0].memory.gives_way.is_some());
    let gap = least_gap(&mut sky, j, 6);
    assert!(sky.job.entries[0].memory.gives_way.is_some() || gap > 0.0, "{gap:.0} m");
}

#[test]
fn raiders_do_not_shy_from_their_prey_nor_anybody_from_an_ordered_target() {
    let prey = |faction: u32, raiders: Option<u32>, ordered: bool| {
        let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
        let j = freighter(&mut sky, v(40.0, 20.0, -1500.0), Vector3::ZERO, faction);
        sky.job.raiders_ix = raiders;
        if ordered {
            sky.job.entries[0].status.ordered = sky.rows.body_ids[j];
        }
        let near = keep_clear(&sky.job, 0, &sky.rows, &|_| 0, 0, 99, &straight_on(80.0), false);
        near.is_some()
    };
    assert!(prey(NOBODYS, Some(OURS), false), "a raider keeps off one that is no enemy");
    assert!(!prey(THEIRS, Some(OURS), false), "but not off its prey");
    assert!(prey(THEIRS, None, false), "a warship keeps off its enemy's freighters too");
    assert!(!prey(THEIRS, None, true), "but not off the one it was told to attack");
}

fn straight_on(mps: f32) -> Course {
    Course { heading: v(0.0, 0.0, -1.0), velocity: v(0.0, 0.0, -mps), ..Default::default() }
}

#[test]
fn on_a_detour_it_only_slows() {
    let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
    sky.rows.velocities[0] = v(0.0, 0.0, -20.0);
    freighter(&mut sky, v(0.0, 0.0, -1400.0), Vector3::ZERO, NOBODYS);
    let course = keep_clear(&sky.job, 0, &sky.rows, &|_| 0, 0, 99, &straight_on(60.0), true).expect("it is in the way").0;
    assert!(course.velocity.x == 0.0 && course.velocity.y == 0.0 && course.velocity.z > -60.0, "{:?}", course.velocity);
}

#[test]
fn with_no_fight_it_goes_round_and_takes_its_course_up_again() {
    let mut sky = duel(v(0.0, 0.0, 90000.0), LONG);
    (sky.job.entries[0].helm.heading, sky.job.entries[0].helm.velocity) = (v(0.0, 0.0, -1.0), v(0.0, 0.0, -40.0));
    sky.rows.velocities[0] = v(0.0, 0.0, -40.0);
    let j = freighter(&mut sky, v(0.0, 0.0, -2200.0), Vector3::ZERO, NOBODYS);
    let gap = least_gap(&mut sky, j, 120);
    assert!(gap > 20.0, "{gap:.0} m");
    let e = &sky.job.entries[0];
    assert_eq!(e.memory.state, STATE_IDLE);
    assert_eq!(e.helm.velocity, v(0.0, 0.0, -40.0));
    assert!(sky.at(1).z < -3000.0, "it is past: {:?}", sky.at(1));
}

#[test]
fn orders_are_flown_as_given() {
    let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
    let e = &mut sky.job.entries[0];
    e.status.mode = MODE_HELD;
    (e.helm.heading, e.helm.velocity) = (v(0.0, 0.0, -1.0), v(0.0, 0.0, -40.0));
    freighter(&mut sky, v(0.0, 0.0, -1500.0), Vector3::ZERO, NOBODYS);
    sky.fly(5.0);
    assert_eq!(sky.job.entries[0].helm.velocity, v(0.0, 0.0, -40.0));
    assert!(!sky.job.entries[0].memory.gives_way.is_some());
}

#[test]
fn a_hull_that_turns_slowly_keeps_clear_too() {
    for (x, z) in [(40.0, -2600.0), (500.0, -500.0), (-500.0, 500.0)] {
        let mut sky = duel(v(0.0, 0.0, -6500.0), LONG);
        let mut spec = (*sky.job.entries[0].spec).clone();
        (spec.helm.cap.rate_max, spec.helm.cap.alpha_max) = (v(0.05, 0.05, 0.05), v(0.01, 0.01, 0.01));
        sky.job.entries[0].spec = Arc::new(spec);
        let j = freighter(&mut sky, v(x, 0.0, z), Vector3::ZERO, NOBODYS);
        let gap = least_gap(&mut sky, j, 150);
        assert!(gap > 0.0, "{gap:.0} m, freighter at {x}, {z}");
        assert_eq!(sky.job.entries[0].memory.state, STATE_ENGAGE);
    }
}

// Its look ahead against the helm itself: where the two put the ship half a minute on.
#[test]
fn the_look_ahead_flies_as_the_helm_does() {
    for (heading, wish) in [(v(1.0, 0.0, 0.0), v(0.0, 0.0, -30.0)), (v(0.0, 0.0, -1.0), v(20.0, 0.0, -60.0)), (v(-0.7, 0.0, 0.7), Vector3::ZERO)] {
        for steady in [true, false] {
            let mut sky = duel(v(0.0, 0.0, -90000.0), LONG);
            sky.rows.velocities[0] = v(0.0, 0.0, -30.0);
            let helm = &mut sky.job.entries[0].helm;
            (helm.heading, helm.velocity, helm.steady) = (heading, wish, steady);
            let mut ship = Flown { pose: Pose::of(&sky.rows, 0), spin: Vector3::ZERO, velocity: sky.rows.velocities[0], moved: Vector3::ZERO, flipping: false };
            let order = Order { heading, up: Vector3::ZERO, wish, steady };
            let spec = sky.job.entries[0].spec.clone();
            let mut worst = (0.0_f64, 0.0_f64);
            for (count, step) in STEPS {
                for _ in 0..count {
                    let face = ship.push(&spec.helm, &order, step);
                    ship.turn(&spec.helm, face, order.up, step);
                    sky.drift(step);
                    worst.0 = worst.0.max(f64::from(length(sub(ship.moved, sky.at(1)))));
                    worst.1 = worst.1.max(between(ship.pose.bow, nose(&sky.rows.bases[0])));
                }
            }
            assert!(worst.0 < 60.0 && worst.1 < 0.35, "{:.0} m, {:.0} degrees off, steady {steady}, {heading:?}", worst.0, worst.1.to_degrees());
        }
    }
}

#[test]
fn among_many_it_passes_closer_by_rather_than_stand_still() {
    // Freighters on a grid across its way, about 300 m of room between two of them.
    let mut sky = duel(v(0.0, 0.0, -9000.0), KEEL);
    let mut rows = Vec::new();
    for x in -4..=4 {
        for y in -4..=4 {
            let at = v(x as f32 * 300.0 + 40.0, y as f32 * 300.0 + 30.0, -1500.0 - 400.0 * ((x + y) as f32).abs());
            rows.push(freighter(&mut sky, at, Vector3::ZERO, NOBODYS));
        }
    }
    let mut least = f64::INFINITY;
    for _ in 0..90 * 4 {
        sky.fly(0.25);
        let hull = Hull::of(&sky.rows, &|_| 0, 0);
        for &j in &rows {
            least = least.min(hull.gap(&Pose::of(&sky.rows, 0), sub(sky.rows.positions[j], sky.rows.positions[0]), 500.0) - sky.rows.radii[j]);
        }
    }
    let mut alone = duel(v(0.0, 0.0, -9000.0), KEEL);
    alone.fly(90.0);
    assert!(least > 0.0, "{least:.0} m");
    assert!(off_its_foe(&sky) < off_its_foe(&alone) + 1500.0, "{:.0} against {:.0} m", off_its_foe(&sky), off_its_foe(&alone));
}

#[test]
fn one_already_close_beside_it_gets_no_closer() {
    for drift in [0.0, -3.0] {
        let mut sky = duel(v(0.0, 0.0, -9000.0), LONG);
        let half = Hull::of(&sky.rows, &|_| 0, 0).high;
        let j = freighter(&mut sky, v((half[0] + FREIGHTER_M + 25.0) as f32, 0.0, -300.0), v(drift, 0.0, 0.0), NOBODYS);
        let gap = least_gap(&mut sky, j, 60);
        assert!(gap > 10.0, "{gap:.0} m, drifting at {drift}");
    }
}

#[test]
fn a_place_among_the_hulls_parts_is_measured_to_the_parts() {
    // A keel with a wing across it: a place over the wing is in the box round them, not in the hull.
    let mut hull = Hull { parts: Vec::new(), low: [0.0; 3], high: [0.0; 3], round: 0.0 };
    hull.takes(Part { at: [0.0; 3], axes: SQUARE, half: [50.0, 150.0, 800.0] });
    hull.takes(Part { at: [0.0, 0.0, 300.0], axes: SQUARE, half: [450.0, 20.0, 100.0] });
    let pose = Pose { bow: v(0.0, 0.0, -1.0), top: UP };
    let gap = |x: f32, y: f32, z: f32| hull.gap(&pose, v(x, y, z), 250.0);
    assert!((gap(300.0, 120.0, 300.0) - 100.0).abs() < 1e-3);
    assert!((gap(300.0, 10.0, 300.0) + 10.0).abs() < 1e-3, "inside the wing, under its top");
    assert!((gap(0.0, 0.0, -1200.0) - 400.0).abs() < 1e-3, "far off: to the box");
    let (way, far) = hull.to(&pose, v(300.0, 120.0, 300.0));
    assert!(way.angle_to(UP) < 1e-3 && (far - 100.0).abs() < 1e-3, "{way:?} {far}");
}

#[test]
fn one_it_cannot_avoid_does_not_hide_the_next() {
    // One freighter is a second from its middle whatever it does; the other lies dead ahead, far enough off to go round.
    let mut sky = duel(v(0.0, 0.0, -9000.0), KEEL);
    sky.rows.velocities[0] = v(0.0, 0.0, -30.0);
    freighter(&mut sky, v(-170.0, 0.0, 0.0), v(50.0, 0.0, -30.0), NOBODYS);
    let ahead = freighter(&mut sky, v(20.0, 0.0, -2300.0), Vector3::ZERO, NOBODYS);
    let changed = |sky: &Sky| keep_clear(&sky.job, 0, &sky.rows, &|_| 0, 0, 99, &straight_on(80.0), false).map(|(course, _)| course.velocity);
    let way = changed(&sky).expect("somebody is in its way");
    assert!(length(sub(way, v(0.0, 0.0, -80.0))) > 5.0, "{way:?}");
    sky.rows.positions[ahead] = v(3000.0, 0.0, 0.0);
    assert!(changed(&sky).is_none(), "with nobody ahead it would fly on: {:?}", changed(&sky));
}
