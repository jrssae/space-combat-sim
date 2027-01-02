//! Guns and launchers on their pilot's trigger.

use super::*;

// Puts every mount on the trigger, held or not, with body `target` selected.
fn pull(run: &mut Run, held: bool, target: i64) {
    for m in &mut run.mounts {
        m.trigger = Some(OnTrigger { mode: 1, held, target, ..OnTrigger::default() });
    }
}

// The same, with the lines given time to close on the target before the trigger is held.
fn aim_and_pull(run: &mut Run, target: i64) {
    pull(run, false, target);
    (0..60).for_each(|_| assert!(run.tick().0.is_empty()));
    pull(run, true, target);
}

#[test]
fn guns_on_the_trigger_fire_only_while_it_is_held_and_parallel_with_no_target() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, -30.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut run = crossing_pair(&bodies, gun(ROLE_DUAL));
    pull(&mut run, false, 2);
    assert!(run.first_shots(120).is_none(), "an enemy dead ahead is the pilot's business");
    aim_and_pull(&mut run, 0);
    let (shots, tick) = run.first_shots(3).expect("fires with nothing selected");
    assert_eq!((shots.len(), tick), (2, 0));
    assert!(shots.iter().all(|s| s.velocity.x == 0.0 && s.velocity.y == 0.0), "parallel to the bow");
    assert!(run.first_shots(118).is_none(), "its cycle holds");
}

#[test]
fn guns_on_the_trigger_meet_in_one_point_ahead_at_the_selected_targets_distance() {
    for (at, faction) in [(v(0.0, -30.0, -1500.0), 2), (v(900.0, 400.0, -1500.0), 1), (v(2900.0, 0.0, -400.0), 1), (v(-300.0, 0.0, -50.0), 1)] {
        let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 8.0, 0, faction, LIVE)], gun(ROLE_DUAL));
        // Two unlike guns: one higher and nearer the bow, one slower.
        run.mounts[0].local_at = v(100.0, 70.0, -120.0);
        run.mounts[1].spec.speed_mps = 900.0;
        aim_and_pull(&mut run, 2);
        let (shots, _) = run.first_shots(3).expect("fires");
        assert_eq!(shots.len(), 2);
        for s in &shots {
            assert!(miss(s, v(0.0, 0.0, -length(at))) < 0.2, "{at:?}: on the bow's line, as far ahead of the ship as the target is away");
        }
    }
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, 1500.0), 8.0, 0, 1, LIVE)], gun(ROLE_DUAL));
    aim_and_pull(&mut run, 2);
    let (shots, _) = run.first_shots(3).expect("fires");
    assert!(shots.iter().all(|s| s.velocity.x == 0.0 && s.velocity.y == 0.0), "one astern sets no point");
}

#[test]
fn a_pilots_shots_have_no_spread_and_an_ai_ships_keep_theirs() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, -30.0, -1500.0), 40.0, 0, 1, LIVE)];
    let spec = GunSpec { spread_rad: 1.5f64.to_radians(), cycle_s: 0.1, ..gun(ROLE_DUAL) };
    for on_trigger in [true, false] {
        let mut run = crossing_pair(&bodies, spec);
        if on_trigger {
            pull(&mut run, true, 0);
        }
        let shots: Vec<Shot> = (0..60).flat_map(|_| run.tick().0).collect();
        assert!(shots.len() > 10);
        assert_eq!(shots.iter().all(|s| s.velocity.y == 0.0), on_trigger);
    }
}

#[test]
fn a_gun_whose_own_hull_stands_before_the_point_stays_parallel() {
    // Both high over the bow of a long hull (10 m up, 200 m ahead of its middle): to a near point the line runs through the bow.
    for (range, clear) in [(240.0, false), (1500.0, true)] {
        let bodies = [(1, Vector3::ZERO, 250.0, 1, 0, LIVE), (2, v(0.0, 0.0, -range), 8.0, 0, 1, LIVE)];
        let mut run = crossing_pair(&bodies, gun(ROLE_DUAL));
        run.rows = rows_of(&bodies, Some(hull()));
        for (m, x) in run.mounts.iter_mut().zip([8.0, -8.0]) {
            m.local_at = v(x, 30.0, 40.0);
        }
        aim_and_pull(&mut run, 2);
        let (shots, _) = run.first_shots(3).expect("it fires all the same");
        for s in &shots {
            if clear {
                assert!(miss(s, v(0.0, 0.0, -range)) < 0.2);
            } else {
                assert!(s.velocity.x == 0.0 && s.velocity.y == 0.0, "parallel to the bow: {:?}", s.velocity);
            }
        }
    }
}

#[test]
fn the_pilots_crossing_stays_put_while_a_raider_circles() {
    let spec = GunSpec { cycle_s: 0.1, ..gun(ROLE_DUAL) };
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -2000.0), 8.0, 0, 1, LIVE)], spec);
    aim_and_pull(&mut run, 2);
    let mut shots = 0;
    for k in 0..240 {
        // Round the ship from dead ahead to 85 degrees off, turning its velocity end for end every half second.
        let (sin, cos) = (85f32.to_radians() * k as f32 / 240.0).sin_cos();
        run.rows.positions[1] = v(2000.0 * sin, 0.0, -2000.0 * cos);
        run.rows.velocities[1] = scale(v(cos, 0.0, sin), if k / 30 % 2 == 0 { 300.0 } else { -300.0 });
        for s in run.tick().0 {
            shots += 1;
            assert!(miss(&s, v(0.0, 0.0, -2000.0)) < 0.2, "tick {k}: 2000 m all the way");
        }
    }
    assert!(shots > 60, "{shots}");
}

#[test]
fn both_sides_meet_a_fleeing_raider_when_their_shots_arrive() {
    for own in [0.0f32, -120.0] {
        let spec = GunSpec { cycle_s: 0.1, lifetime_s: 5.0, ..gun(ROLE_DUAL) };
        let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 0.0, -3500.0), 8.0, 0, 1, LIVE)], spec);
        run.rows.velocities[0] = v(0.0, 0.0, own);
        run.rows.velocities[1] = v(0.0, 0.0, -300.0 + own);
        aim_and_pull(&mut run, 2);
        let (shots, _) = run.first_shots(3).expect("fires");
        assert_eq!(shots.len(), 2);
        for s in &shots {
            let to = sub(run.rows.positions[1], s.start);
            let past = sub(s.velocity, run.rows.velocities[1]);
            let nearest_s = dot(to, past) / dot(past, past);
            let off = length(sub(to, scale(past, nearest_s)));
            assert!(off < 1.0, "its own ship at {own} m/s: a shot passes {off} m off");
        }
    }
}

#[test]
fn a_burst_on_the_trigger_fires_out_once_begun() {
    let spec = GunSpec { burst_shots: 3, burst_spacing_s: 0.5, ..gun(ROLE_DUAL) };
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE)], spec);
    pull(&mut run, true, 0);
    assert_eq!(run.tick().0.len(), 2);
    pull(&mut run, false, 0);
    let rest: usize = (0..200).map(|_| run.tick().0.len()).sum();
    assert_eq!(rest, 4, "the other two shots of each side, and no new burst");
}

// A pair of guns of three rounds a burst, 6 s to fill again, and the ticks their rounds leave in with the trigger as `held` says.
fn bursts(run: &mut Run, ticks: usize, held: impl Fn(usize) -> bool) -> Vec<usize> {
    (0..ticks)
        .filter(|&k| {
            for t in run.mounts.iter_mut().filter_map(|m| m.trigger.as_mut()) {
                t.pull(i64::from(held(k)), 0, [0.0; 3]);
            }
            !run.tick().0.is_empty()
        })
        .collect()
}

fn burst_guns() -> Run {
    let spec = GunSpec { burst_shots: 3, burst_spacing_s: 0.5, cycle_s: 6.0, ..gun(ROLE_DUAL) };
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE)], spec);
    pull(&mut run, false, 0);
    run
}

#[test]
fn every_shot_of_a_burst_takes_its_share_of_the_store() {
    let mut run = burst_guns();
    assert_eq!(bursts(&mut run, 1, |k| k == 0), [0]);
    let now = run.now_s;
    assert!((run.mounts[0].ready_at - now - 2.0).abs() < 0.05, "a third of 6 s: {}", run.mounts[0].ready_at - now);
    assert_eq!(bursts(&mut run, 100, |_| false), [29, 59], "the other two, half a second apart");
    assert!((run.mounts[0].ready_at - now - 6.0).abs() < 0.05, "and the burst costs what it always did");
}

#[test]
fn a_press_fires_the_rounds_that_are_in_store() {
    // Pressed again so long after the first press: how many more leave.
    for (after_s, rounds) in [(1.5, 0), (2.2, 1), (4.2, 2), (6.2, 3)] {
        let mut run = burst_guns();
        let again = (after_s * 60.0) as usize;
        let shots = bursts(&mut run, again + 100, |k| k == 0 || k == again);
        assert_eq!(shots.len(), 3 + rounds, "{after_s} s on");
    }
}

#[test]
fn a_held_trigger_fires_full_bursts_at_the_guns_own_rate() {
    let shots = bursts(&mut burst_guns(), 60 * 18, |_| true);
    assert_eq!(shots.len(), 9, "three bursts in 18 s: {shots:?}");
    assert!((359..=362).contains(&(shots[3] - shots[0])), "{shots:?}");
}

#[test]
fn a_gun_with_a_small_swing_meets_the_point_with_the_others() {
    let axis = v(0.0, 0.0, -1.0);
    let mount = Mount::new(1, 1, v(0.0, -17.0, -200.0), axis, v(0.0, 1.0, 0.0), 3f64.to_radians(), true, 0.0, gun(ROLE_AC));
    for (target, point) in [(0, None), (2, Some(length(v(60.0, 0.0, -2200.0))))] {
        let rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(60.0, 0.0, -2200.0), 8.0, 0, 1, LIVE)], None);
        let mut run = Run::with(rows, mount.clone());
        aim_and_pull(&mut run, target);
        let (shots, _) = run.first_shots(2).expect("fires on the pilot's word");
        match point {
            Some(m) => assert!(miss(&shots[0], v(0.0, 0.0, -m)) < 0.2),
            None => assert!(shots[0].velocity.x == 0.0 && shots[0].velocity.y == 0.0),
        }
    }
}

// A long hull with a launcher on its side facing out, as the Omega's, and what else is in play.
fn broadside(others: &[(i64, Vector3, f64, u8, u32, u32)], role: u8) -> Run {
    let spec = GunSpec {
        launcher: true, warhead: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, nav_gain: 4.0, turn_rad_s: 0.6, ..gun(role)
    };
    let mount = Mount::new(1, 1, v(21.0, 0.0, 100.0), v(1.0, 0.0, 0.0), v(0.0, 0.0, -1.0), 45f64.to_radians(), true, 0.0, spec);
    let bodies: Vec<_> = [(1, Vector3::ZERO, 200.0, 1, 0, LIVE)].iter().chain(others).copied().collect();
    Run::with(rows_of(&bodies, Some(hull())), mount)
}

// Flies the round `shot` of `run`'s launcher for `seconds`, the ship and the rest standing still: its track.
fn fly(run: &Run, shot: &Shot, seconds: f64) -> Vec<Vector3> {
    let rows = &run.rows;
    let world = GunWorld {
        rows,
        hull_rows: &[],
        owner_rows: &[],
        relations: &run.relations,
        row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
        rest: Vector3::ZERO,
        tier_targets: false,
    };
    let mut bolts = Bolts::default();
    bolts.insert_owned(-1, shot.start, shot.velocity, 0, 1, 3, 2.0, 40.0, [1.0; 4], 0, 99.0, 0);
    let (m, spec) = (&run.mounts[0], run.mounts[0].spec);
    let (leaving, speeding) = leaving(m, rows, 0, Vector3::ZERO, None);
    assert!(leaving.is_some(), "a pilot's round");
    let mut missiles =
        vec![Missile { bolt: -1, target: shot.target, mount: 0, nav_gain: spec.nav_gain, turn_rad_s: spec.turn_rad_s, warhead: 1, leaving, speeding }];
    let mut track = vec![shot.start];
    for _ in 0..(seconds / DT) as usize {
        let mut out = Vec::new();
        steer_missiles(&mut missiles, &bolts, &run.owners, &world, DT, &mut out);
        for (i, turned) in out {
            assert!((f64::from(length(turned)) - 350.0).abs() < 0.1, "it holds its speed");
            bolts.velocities[i] = turned;
        }
        bolts.positions[0] = add(bolts.positions[0], scale(bolts.velocities[0], DT as f32));
        track.push(bolts.positions[0]);
    }
    track
}

fn assert_clear_of_the_hull(track: &[Vector3]) {
    for at in track {
        assert!(at.x.abs() > 20.0 || at.y.abs() > 10.0 || at.z.abs() > 200.0, "through its own ship at {at:?}");
    }
}

#[test]
fn a_launcher_on_the_trigger_reaches_a_selected_enemy_wherever_it_lies() {
    for at in [
        v(0.0, 0.0, -3000.0),
        v(3000.0, 0.0, 100.0),
        v(-3000.0, 0.0, 100.0),
        v(-1500.0, 0.0, 0.0),
        v(0.0, 0.0, 3000.0),
        v(300.0, -2500.0, 900.0),
        v(0.0, 9.0, -6500.0),
    ] {
        for role in [ROLE_AF, ROLE_AC] {
            let mut run = broadside(&[(2, at, 8.0, 0, 1, LIVE)], role);
            pull(&mut run, false, 2);
            assert!(run.first_shots(60).is_none(), "not without the trigger");
            pull(&mut run, true, 2);
            let (shots, _) = run.first_shots(2).expect("fires");
            assert_eq!(shots[0].target, 2);
            let track = fly(&run, &shots[0], 26.0);
            assert_clear_of_the_hull(&track);
            let miss = track.windows(2).map(|w| segment_distance(w[0], w[1], at)).fold(f64::INFINITY, f64::min);
            assert!(miss < 10.0, "{at:?}: missed by {miss} m");
        }
    }
}

#[test]
fn a_launcher_on_the_trigger_fires_along_the_bow_with_no_enemy_selected() {
    for (selected, faction) in [(0, 1), (2, 2), (99, 1)] {
        let mut run = broadside(&[(2, v(0.0, 0.0, 3000.0), 8.0, 0, faction, LIVE)], ROLE_AF);
        pull(&mut run, true, selected);
        let (shots, _) = run.first_shots(2).expect("fires");
        assert_eq!(shots[0].target, 0, "a friend is nothing to guide it at");
        let track = fly(&run, &shots[0], 10.0);
        assert_clear_of_the_hull(&track);
        let end = track[track.len() - 1];
        let way = sub(end, track[track.len() - 2]);
        assert!(way.x.abs() < 1e-3 && way.y.abs() < 1e-3 && way.z < 0.0, "straight ahead: {way:?}");
        assert!(end.x.abs() < 400.0, "beside the ship's line");
        assert!(run.first_shots(60).is_none(), "its cycle holds");
    }
}

#[test]
fn a_piloted_round_leaves_with_its_ships_motion_and_turns_as_seen_from_it() {
    let mut run = broadside(&[], ROLE_AF);
    run.rows.velocities[0] = v(0.0, 150.0, 200.0);
    pull(&mut run, true, 0);
    let (shots, _) = run.first_shots(2).expect("fires");
    let l = leaving(&run.mounts[0], &run.rows, 0, v(0.0, 0.0, 50.0), None);
    assert_eq!(l, (Some(launchers::Leaving { bow: Some(v(0.0, 0.0, -1.0)), base: v(0.0, 150.0, 150.0), straight_m: 0.0 }), None));
    let own = sub(shots[0].velocity, run.rows.velocities[0]);
    assert!((f64::from(length(own)) - 350.0).abs() < 0.01 && own.x > 0.0 && own.z < 0.0, "{own:?}");
}

#[test]
fn an_ai_launcher_keeps_its_arc_and_range() {
    for (at, fires) in [(v(3000.0, 0.0, 100.0), true), (v(0.0, 0.0, -3000.0), false), (v(9000.0, 0.0, 100.0), false)] {
        let mut run = broadside(&[(2, at, 8.0, 0, 1, LIVE)], ROLE_AF);
        assert_eq!(run.first_shots(60).is_some(), fires, "{at:?}");
        assert_eq!(leaving(&run.mounts[0], &run.rows, 0, Vector3::ZERO, None), (None, None));
    }
}

#[test]
fn barrels_in_turn_share_the_cycle_on_the_trigger_and_off_it() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, -30.0, -1500.0), 8.0, 0, 1, LIVE)];
    for on_trigger in [true, false] {
        let mut run = crossing_pair(&bodies, GunSpec { barrels: 2, cycle_s: 0.5, spread_rad: 0.0, ..gun(ROLE_DUAL) });
        for m in &mut run.mounts {
            m.set_crossing(500.0, 4.0);
            m.in_turn = true;
        }
        if on_trigger {
            pull(&mut run, true, 2);
        }
        let mut left = Vec::new(); // the starts of the first mount's shots, tick by tick
        for tick in 0..121 {
            let of_one: Vec<Shot> = run.tick().0.into_iter().filter(|s| s.mount == 0).collect();
            assert!(of_one.len() <= 1, "tick {tick}: one barrel at a time");
            left.extend(of_one.iter().map(|s| (tick, s.start.x)));
        }
        assert_eq!(left.iter().map(|s| s.0).collect::<Vec<_>>(), [0, 15, 30, 45, 60, 75, 90, 105, 120], "each barrel twice a second");
        assert!((left[0].1 - left[1].1).abs() > 3.0, "from one barrel, then the other");
        assert_eq!(left[0].1, left[2].1, "and round again");
    }
}

// A gun that turns within 30 degrees of the bow (a turret whose base faces ahead), alone on a ship at the origin, `target` as body 2.
fn bow_turret(target: Vector3) -> Run {
    let spec = GunSpec { cycle_s: 0.1, traverse_rad_s: 12.0, elevation_rad_s: 6.0, ..gun(ROLE_DUAL) };
    let mount = Mount::new(1, 1, Vector3::ZERO, v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 30f64.to_radians(), false, 0.0, spec);
    Run::with(rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, target, 8.0, 0, 1, LIVE)], None), mount)
}

// `off` degrees from the bow toward `side` degrees round it, 2 km away.
fn off_bow(off: f64, side: f64) -> Vector3 {
    let (o, s) = (off.to_radians(), side.to_radians());
    scale(v((o.sin() * s.cos()) as f32, (o.sin() * s.sin()) as f32, -o.cos() as f32), 2000.0)
}

fn off_degrees(shot: &Shot, way: Vector3) -> f64 {
    f64::from(dot(normalized(shot.velocity), normalized(way))).clamp(-1.0, 1.0).acos().to_degrees()
}

#[test]
fn a_turning_gun_on_the_trigger_hits_the_selected_target_all_round_its_cone_and_never_by_itself() {
    for side in [0.0, 90.0, 180.0, 270.0, 45.0] {
        let at = off_bow(29.0, side);
        let mut run = bow_turret(at);
        aim_and_pull(&mut run, 2);
        let (shots, tick) = run.first_shots(3).expect("fires");
        assert_eq!(tick, 0, "at once");
        assert!(off_degrees(&shots[0], at) < 0.3, "{side}: {}", off_degrees(&shots[0], at));
        assert!(run.mounts[0].trigger.unwrap().bears);
    }
}

#[test]
fn a_turning_gun_on_the_trigger_fires_straight_ahead_outside_its_cone_and_with_no_target() {
    let ahead = v(0.0, 0.0, -1.0);
    for (at, target) in [(off_bow(31.0, 0.0), 2), (off_bow(31.0, 90.0), 2), (off_bow(120.0, 200.0), 2), (off_bow(10.0, 0.0), 0)] {
        let mut run = bow_turret(at);
        aim_and_pull(&mut run, target);
        let (shots, _) = run.first_shots(3).expect("fires");
        assert!(off_degrees(&shots[0], ahead) < 0.3, "{at:?}");
        assert!(!run.mounts[0].trigger.unwrap().bears);
    }
    // One that leaves the cone lets the bolts go straight again.
    let mut run = bow_turret(off_bow(20.0, 0.0));
    aim_and_pull(&mut run, 2);
    run.first_shots(3).expect("fires");
    run.rows.positions[1] = off_bow(50.0, 0.0);
    run.tick();
    let (shots, _) = run.first_shots(20).expect("fires on");
    assert!(off_degrees(&shots[0], ahead) < 0.3);
}

#[test]
fn a_turning_gun_on_the_trigger_goes_for_the_part_picked() {
    let at = off_bow(5.0, 0.0);
    let mut run = bow_turret(at);
    for held in [false, true] {
        run.mounts[0].trigger = Some(OnTrigger { mode: 1, held, target: 2, part: [0.0, 300.0, 0.0], ..OnTrigger::default() });
        if !held {
            (0..60).for_each(|_| assert!(run.tick().0.is_empty()));
        }
    }
    let (shots, _) = run.first_shots(3).expect("fires");
    assert!(off_degrees(&shots[0], add(at, v(0.0, 300.0, 0.0))) < 0.3);
}

#[test]
fn guns_that_cross_at_a_point_all_hit_a_target_on_the_bows_line_from_high_and_low() {
    let target = v(0.0, 0.0, -3000.0);
    let mut run = crossing_pair(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, target, 8.0, 0, 1, LIVE)], gun(ROLE_DUAL));
    assert!(run.first_shots(60).is_none(), "level, they pass under it");
    for (m, y) in run.mounts.iter_mut().zip([370.0, -370.0]) {
        m.local_at.y = y;
        m.cross_at_point();
    }
    let (shots, _) = run.first_shots(3).expect("both lines meet it");
    assert_eq!(shots.len(), 2);
    assert!(shots.iter().all(|s| miss(s, target) < 0.1 && s.start.y.abs() == 370.0));
}
