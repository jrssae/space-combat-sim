// Rounds that speed up after launch: the torpedo from a tube that points straight up, as the Hyperion's.
use super::*;
use crate::round_pace::lead_on;
use crate::weapon_kernels::angle_to;

const SPEEDING: SpeedUp = SpeedUp { from_mps: 50.0, over_s: 6.0, turn_rad_s: 1.2, straight_m: 150.0 };

fn torpedo() -> GunSpec {
    GunSpec {
        warhead: WARHEAD_TORPEDO,
        speed_mps: 250.0,
        lifetime_s: 43.0,
        range_m: 10_000.0,
        turn_rad_s: 0.15,
        hit_radius_m: 3.0,
        speed_up: Some(SPEEDING),
        ..launcher(ROLE_AC)
    }
}

// Our ship with one tube straight up in its back, a hostile capital of 60 m radius at `target`, and `others`.
fn tube(spec: GunSpec, target: Vector3, others: &[(i64, Vector3, f64, u8, u32, u32)]) -> Run {
    let up = Mount::new(1, 1, v(0.0, 10.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), std::f64::consts::PI, true, 0.0, spec);
    let bodies: Vec<_> = [(1, Vector3::ZERO, 20.0, 1, 0, LIVE), (2, target, 60.0, 1, 1, LIVE)].iter().chain(others).copied().collect();
    Run::with(rows_of(&bodies, None), up)
}

// Flies the round `shot` of `run` for `seconds`, as the core does: moved, then steered. Its places and velocities.
fn fly(run: &Run, shot: &Shot, rest: Vector3, seconds: f64) -> Vec<(Vector3, Vector3)> {
    let mut rows = run.rows.clone();
    let mut bolts = Bolts::default();
    bolts.insert_owned(-1, shot.start, shot.velocity, 0, 1, 3, 3.0, 150.0, [1.0; 4], 0, 99.0, 0);
    let spec = run.mounts[0].spec;
    let (leaving, speeding) = leaving(&run.mounts[0], &rows, 0, rest, rows.body_ids.iter().position(|&b| b == shot.target));
    let mut missiles =
        vec![Missile { bolt: -1, target: shot.target, mount: 0, nav_gain: spec.nav_gain, turn_rad_s: spec.turn_rad_s, warhead: 2, leaving, speeding }];
    let mut track = vec![(shot.start, shot.velocity)];
    for _ in 0..(seconds / DT) as usize {
        bolts.positions[0] = add(bolts.positions[0], scale(bolts.velocities[0], DT as f32));
        for k in 0..rows.positions.len() {
            rows.positions[k] = add(rows.positions[k], scale(rows.velocities[k], DT as f32));
        }
        let world = GunWorld {
            rows: &rows,
            hull_rows: &[],
            owner_rows: &[],
            relations: &run.relations,
            row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
            rest,
            tier_targets: false,
        };
        let mut out = Vec::new();
        steer_missiles(&mut missiles, &bolts, &run.owners, &world, DT, &mut out);
        for (i, turned) in out {
            bolts.velocities[i] = turned;
        }
        publish_thrust(&missiles, &mut bolts, rest);
        assert_eq!(bolts.thrusts.len(), usize::from(track.len() < 360), "it tells of its thrust while it speeds up");
        track.push((bolts.positions[0], bolts.velocities[0]));
    }
    track
}

fn nearest(track: &[(Vector3, Vector3)], to: Vector3) -> f64 {
    track.windows(2).map(|w| segment_distance(w[0].0, w[1].0, to)).fold(f64::INFINITY, f64::min)
}

fn launched(run: &mut Run) -> Shot {
    run.first_shots(60).expect("launched").0[0]
}

#[test]
fn from_a_tube_that_points_up_it_meets_a_level_target_at_500_m_and_one_below_at_750() {
    let below = 25f64.to_radians();
    let low = v(0.0, (-750.0 * below.sin()) as f32, (-750.0 * below.cos()) as f32);
    for at in [v(0.0, 10.0, -500.0), low, v(0.0, 10.0, -3000.0), v(4000.0, -2000.0, 7000.0)] {
        let mut run = tube(torpedo(), at, &[]);
        let shot = launched(&mut run);
        let miss = nearest(&fly(&run, &shot, Vector3::ZERO, 43.0), at);
        assert!(miss < 10.0, "{at:?}: {miss} m off");
    }
    // At one speed all along it flies past.
    let steady = GunSpec { speed_up: None, lifetime_s: 40.0, ..torpedo() };
    let mut run = tube(steady, v(0.0, 10.0, -500.0), &[]);
    let shot = launched(&mut run);
    let miss = nearest(&fly_steady(&run, &shot, 20.0), v(0.0, 10.0, -500.0));
    assert!(miss > 100.0, "{miss} m, leaving at {:?}", shot.velocity);
}

// The same for a round at one speed, which tells of no thrust.
fn fly_steady(run: &Run, shot: &Shot, seconds: f64) -> Vec<(Vector3, Vector3)> {
    let mut at = (shot.start, shot.velocity);
    let mut track = vec![at];
    let target = run.rows.positions[1];
    for _ in 0..(seconds / DT) as usize {
        at.0 = add(at.0, scale(at.1, DT as f32));
        at.1 = crate::weapon_kernels::steer(at.0, at.1, target, Vector3::ZERO, 4.0, 0.15, DT);
        track.push(at);
    }
    track
}

// How far a round has come along its tube, and the way it flies then, where it has flown `m`.
fn along_the_tube(track: &[(Vector3, Vector3)], m: f64) -> Vector3 {
    let way = track.iter().scan((track[0].0, 0.0), |(last, flown), (at, v)| {
        *flown += f64::from(length(sub(*at, *last)));
        *last = *at;
        Some((*flown, *v))
    });
    normalized(way.take_while(|(flown, _)| *flown <= m).last().expect("a round").1)
}

#[test]
fn it_comes_straight_out_of_its_tube_then_curves_over_an_ai_ships_and_a_pilots_alike() {
    for (at, straight_m) in [(v(0.0, 10.0, -500.0), 50.0), (v(0.0, 10.0, -1500.0), 150.0), (v(3000.0, -400.0, 2000.0), 150.0)] {
        for piloted in [false, true] {
            let mut run = tube(torpedo(), at, &[]);
            if piloted {
                run.mounts[0].trigger = Some(OnTrigger { held: true, target: 2, ..OnTrigger::default() });
            }
            let shot = launched(&mut run);
            let track = fly(&run, &shot, Vector3::ZERO, 43.0);
            let up = v(0.0, 1.0, 0.0);
            assert!(f64::from(angle_to(along_the_tube(&track, straight_m - 3.0), up)) < 1e-3, "{at:?}: straight up at first");
            assert!(f64::from(angle_to(along_the_tube(&track, straight_m + 60.0), up)) > 0.2, "{at:?}: then it turns");
            let top = track.iter().map(|(p, _)| p.y).fold(0.0, f32::max);
            assert!(f64::from(top) > straight_m + 50.0 && top < 450.0, "{at:?}: {top} m over the ship");
            assert!(nearest(&track, at) < 10.0, "{at:?}: {} m off", nearest(&track, at));
        }
    }
}

#[test]
fn it_leaves_at_50_mps_on_top_of_its_ships_way_and_reaches_250_in_six_seconds() {
    let mut run = tube(torpedo(), v(0.0, 300.0, -6000.0), &[]);
    let (ship, rest) = (v(80.0, 0.0, -60.0), v(0.0, 0.0, 40.0));
    run.rows.velocities[0] = ship;
    let shot = launched(&mut run);
    let own = |v: Vector3| f64::from(length(sub(v, ship)));
    assert!((own(shot.velocity) - 50.0).abs() < 1e-3);
    let track = fly(&run, &shot, rest, 10.0);
    for (tick, speed) in [(180, 150.0), (360, 250.0)] {
        assert!((own(track[tick].1) - speed).abs() < 0.1, "tick {tick}: {}", own(track[tick].1));
    }
    let then = |k: usize| f64::from(length(sub(track[k].1, rest)));
    assert!((then(600) - then(361)).abs() < 0.1, "and holds its speed from there");
}

#[test]
fn it_meets_a_crossing_target_near_and_far() {
    for at in [v(0.0, 200.0, -900.0), v(2000.0, 0.0, -4000.0)] {
        let mut run = tube(torpedo(), at, &[]);
        run.rows.velocities[1] = v(-40.0, 10.0, 30.0);
        let shot = launched(&mut run);
        let track = fly(&run, &shot, Vector3::ZERO, 43.0);
        let miss = track
            .iter()
            .enumerate()
            .map(|(k, (p, _))| f64::from(length(sub(*p, add(at, scale(v(-40.0, 10.0, 30.0), (k as f64 * DT) as f32))))))
            .fold(f64::INFINITY, f64::min);
        assert!(miss < 10.0, "{at:?}: {miss} m off");
    }
}

#[test]
fn a_pilots_round_turns_onto_the_bow_or_its_target_behind() {
    for (target, selected) in [(v(0.0, 0.0, 3000.0), 2), (v(0.0, 0.0, 3000.0), 0)] {
        let mut run = tube(torpedo(), target, &[]);
        run.mounts[0].trigger = Some(OnTrigger { held: true, target: selected, ..OnTrigger::default() });
        let shot = run.first_shots(2).expect("fires").0[0];
        let track = fly(&run, &shot, Vector3::ZERO, 20.0);
        if selected == 2 {
            assert!(nearest(&track, target) < 10.0);
        } else {
            let way = normalized(track[track.len() - 1].1);
            assert!(way.z < -0.999, "along the bow: {way:?}");
        }
    }
}

#[test]
fn a_launch_waits_for_a_friend_on_the_bend_it_will_fly_and_no_other() {
    let far = v(0.0, 10.0, -4000.0);
    let mut run = tube(torpedo(), far, &[]);
    let shot = launched(&mut run);
    let track = fly(&run, &shot, Vector3::ZERO, 8.0);
    let friend = |at: Vector3| [(3, at, 8.0, 0, 0, LIVE)];
    for seconds in [1.0, 2.5, 6.0] {
        let on_it = track[(seconds / DT) as usize].0;
        let mut run = tube(torpedo(), far, &friend(on_it));
        run.friendly_fire = true;
        assert!(run.first_shots(120).is_none(), "{seconds} s along, at {on_it:?}");
        run.rows.positions[2] = add(on_it, v(120.0, 0.0, 0.0));
        assert!(run.first_shots(2).is_some(), "beside it");
    }
}

#[test]
fn it_reaches_what_it_can_fly_to_in_nine_tenths_of_its_life() {
    // 38.7 s: 6 of them at 150 m/s in the mean.
    assert!((torpedo().reach_m() - 9075.0).abs() < 1e-6);
    let steady = GunSpec { speed_up: None, lifetime_s: 40.0, ..torpedo() };
    assert_eq!(steady.reach_m(), 9000.0);
}

#[test]
fn a_battery_is_led_true_on_a_round_that_has_just_left_its_tube() {
    // The pulses a battery 900 m off fires at it in its first seconds, each led from where the round is then.
    let target = v(0.0, 10.0, -6000.0);
    let mut run = tube(torpedo(), target, &[]);
    let shot = launched(&mut run);
    let track = fly(&run, &shot, Vector3::ZERO, 8.0);
    let from = v(300.0, 100.0, -900.0);
    let miss = |thrust: bool| {
        let k = 300; // turned onto its way, still speeding up
        let mut bolts = Bolts::default();
        bolts.insert_owned(-1, track[k].0, track[k].1, 0, 1, 3, 3.0, 150.0, [1.0; 4], 0, 99.0, 0);
        if thrust {
            let gain = 200.0 / 6.0;
            bolts.thrusts.push(crate::rows::Thrust { bolt: -1, accel: scale(normalized(track[k].1), gain), left_s: 6.0 - 5.0 });
        }
        let lead = lead_on(&bolts, 0, from, Vector3::ZERO, 0.0, 1000.0, 3.0);
        let there = track[k + (lead.t / DT).round() as usize].0;
        f64::from(length(sub(add(from, scale(lead.aim_dir, (1000.0 * lead.t) as f32)), there)))
    };
    assert!(miss(true) < 3.0, "led with its thrust: {} m", miss(true));
    assert!(miss(false) > 2.0 * miss(true), "without: {} m", miss(false));
}

#[test]
fn a_round_whose_own_bow_stands_before_its_mark_flies_on_past_the_bow_and_still_meets_it() {
    // The tube lies beside a long ship and points ahead. Her tall bow, far in front of it, stands on the line to a mark ahead and above.
    let bow = from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 50.0, -800.0, 170.0, 100.0, 200.0], 0.0);
    for at in [v(0.0, 350.0, -2500.0), v(150.0, 300.0, -3000.0)] {
        let ahead = Mount::new(1, 1, v(-187.0, -55.0, -140.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), std::f64::consts::PI, true, 0.0, torpedo());
        let bodies = [(1, Vector3::ZERO, 1010.0, 1, 0, LIVE), (2, at, 60.0, 1, 1, LIVE)];
        let mut run = Run::with(rows_of(&bodies, Some(bow.clone())), ahead);
        let shot = launched(&mut run);
        let track = fly(&run, &shot, Vector3::ZERO, 43.0);
        assert!(nearest(&track, at) < 10.0, "{at:?}: {} m off", nearest(&track, at));
        let aside = track.iter().take_while(|(p, _)| p.z > -900.0).map(|(p, _)| p.x.abs().max(p.y.abs())).fold(0.0, f32::max);
        assert!(aside < 250.0, "{at:?}: no wide way round, {aside} m aside by the bow");
    }
}
