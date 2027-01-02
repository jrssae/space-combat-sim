// The docking kernel (M10-T19), beside the kernel and outside its engine-free guard (test builds only).
use super::*;

mod draw;
mod homing;
mod recall;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn still() -> Carrier {
    Carrier { position: v(0.0, 0.0, 0.0), basis: Basis::IDENTITY, velocity: Vector3::ZERO, spin: Vector3::ZERO, swinging: false, thrust: Vector3::ZERO }
}

// A cradle on the carrier's top, 40 m up, the fighter's rest point 0.8 m under its origin, the approach point 60 m out.
fn top_row(phase: i32) -> Row {
    Row::new(phase, v(0.0, 40.0, 10.0), Basis::IDENTITY, 60.0, v(0.0, -0.8, 0.0))
}

fn close(a: Vector3, b: Vector3, tol: f32) -> bool {
    length(sub(a, b)) < tol
}

#[test]
fn a_docked_fighter_rests_its_belly_on_the_pad() {
    let row = top_row(PHASE_LAUNCH);
    assert!(close(docked_origin(&row, 0.0), v(0.0, 40.8, 10.0), 1e-5));
    assert!(close(approach_point(&row), v(0.0, 100.8, 10.0), 1e-4));
}

#[test]
fn a_launch_pushes_straight_out_and_releases_at_speed() {
    let mut row = top_row(PHASE_LAUNCH);
    let carrier = Carrier { velocity: v(0.0, 0.0, -30.0), ..still() };
    let mut last = step_row(&mut row, &carrier, Vector3::ZERO, Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
    let first_height = last.position.y - 40.8;
    assert!(first_height > 0.0 && first_height < 0.01, "it starts on the pad: {first_height}");
    let mut ticks = 1;
    while last.event == EVENT_NONE {
        last = step_row(&mut row, &carrier, Vector3::ZERO, Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
        ticks += 1;
        assert!(ticks < 1000);
    }
    assert_eq!(last.event, EVENT_RELEASED);
    assert!((ticks as f64 / 60.0 - LAUNCH_S).abs() < 0.05);
    assert!(close(last.position, v(0.0, 40.8 + RELEASE_M as f32, 10.0), 1e-3));
    assert!(close(last.velocity, v(0.0, (2.0 * RELEASE_M / LAUNCH_S) as f32, -30.0), 1e-3), "the carrier's velocity and the push");
}

#[test]
fn a_launch_follows_a_turned_and_spinning_carrier() {
    // The carrier yawed a quarter turn (its +X along World -Z) and spinning about World +Y.
    let basis = Basis::from_cols(v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), v(1.0, 0.0, 0.0));
    let carrier = Carrier { position: v(100.0, 0.0, 0.0), basis, velocity: Vector3::ZERO, spin: v(0.0, 0.1, 0.0), swinging: false, thrust: Vector3::ZERO };
    let mut row = Row::new(PHASE_LAUNCH, v(40.0, 0.0, 0.0), Basis::from_cols(v(0.0, 0.0, 1.0), v(1.0, 0.0, 0.0), v(0.0, 1.0, 0.0)), 60.0, Vector3::ZERO);
    let out = step_row(&mut row, &carrier, Vector3::ZERO, Vector3::ZERO, 20.0, 150.0, 1e-6);
    assert!(close(out.position, v(100.0, 0.0, -40.0), 1e-3), "the pad in the World: {:?}", out.position);
    assert!(close(out.velocity, v(-4.0, 0.0, 0.0), 1e-3), "the spin carries the pad: {:?}", out.velocity);
}

#[test]
fn a_returning_fighter_on_the_cradles_side_flies_to_the_approach_point_and_slows() {
    let mut row = top_row(PHASE_RETURN);
    let far = step_row(&mut row, &still(), v(0.0, 2000.0, 10.0), Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
    assert!(close(far.position, v(0.0, 100.8, 10.0), 1e-3));
    assert!(far.velocity.y < -150.0 && far.velocity.y >= -(RETURN_MPS as f32));
    let near = step_row(&mut row, &still(), v(0.0, 130.8, 10.0), Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
    assert!(near.velocity.y < 0.0 && near.velocity.y > -30.0, "slow near the point: {}", near.velocity.y);
    assert_eq!(near.event, EVENT_NONE);
    let there = step_row(&mut row, &still(), v(1.0, 103.0, 10.0), v(0.0, -8.0, 0.0), 20.0, 150.0, 1.0 / 60.0);
    assert_eq!(there.event, EVENT_AT_APPROACH);
    let too_fast = step_row(&mut row, &still(), v(1.0, 103.0, 10.0), v(0.0, -60.0, 0.0), 20.0, 150.0, 1.0 / 60.0);
    assert_eq!(too_fast.event, EVENT_NONE, "not taken while it is still fast");
}

#[test]
fn a_returning_fighter_behind_the_carrier_flies_round_outside_the_hull() {
    let row = top_row(PHASE_RETURN);
    for p in [v(0.0, -500.0, 0.0), v(300.0, -200.0, 50.0), v(0.0, -90.0, -300.0)] {
        let mut at = p;
        let mut steps = 0;
        // Fly the aim points: the way to the approach point never comes inside the shell.
        while !close(return_aim(&row, at, 150.0), approach_point(&row), 1e-3) {
            let aim = return_aim(&row, at, 150.0);
            assert!(length(aim) >= 149.9, "an aim point inside the shell: {:?}", aim);
            let toward = normalized(sub(aim, at));
            at = add(at, scale(toward, 5.0));
            assert!(length(at) > 80.0, "the path cut the hull at {:?} from {:?}", at, p);
            steps += 1;
            assert!(steps < 2000, "never came round from {:?}", p);
        }
    }
}

#[test]
fn the_wanted_velocity_rides_with_a_moving_carrier() {
    let mut row = top_row(PHASE_RETURN);
    let carrier = Carrier { velocity: v(0.0, 0.0, -30.0), ..still() };
    let out = step_row(&mut row, &carrier, v(0.0, 104.0, 10.0), v(0.0, 0.0, -30.0), 20.0, 150.0, 1.0 / 60.0);
    assert!((out.velocity.z + 30.0).abs() < 1e-3);
    assert_eq!(out.event, EVENT_AT_APPROACH, "at rest against the carrier counts as slow");
}

#[test]
fn a_capture_draws_the_fighter_onto_the_pad_and_squares_it_up() {
    let mut row = top_row(PHASE_RETURN);
    let tilted = Basis::from_cols(v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), v(1.0, 0.0, 0.0));
    row.begin_capture(v(3.0, 98.0, 12.0), tilted);
    let mut last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
    assert!(close(last.position, v(3.0, 98.0, 12.0), 1.0), "it starts where it was taken");
    let mut height = last.position.y;
    while last.event == EVENT_NONE {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 150.0, 1.0 / 60.0);
        assert!(last.position.y <= height + 1e-4, "it only comes in");
        height = last.position.y;
    }
    assert_eq!(last.event, EVENT_DOCKED);
    assert!(close(last.position, v(0.0, 40.8, 10.0), 1e-3));
    assert!(close(col_c(&last.basis), v(0.0, 0.0, 1.0), 1e-3) && close(col_b(&last.basis), v(0.0, 1.0, 0.0), 1e-3));
}

#[test]
fn a_row_depends_on_nothing_but_itself() {
    // Stepped alone, or after other rows in any order, a row gives the same answer bit for bit: a split across threads cannot change it.
    let carrier = Carrier { position: v(5.0, -3.0, 9.0), velocity: v(1.0, 2.0, -30.0), spin: v(0.0, 0.02, 0.0), ..still() };
    let make = || vec![top_row(PHASE_LAUNCH), top_row(PHASE_RETURN), Row::new(PHASE_RETURN, v(30.0, -20.0, 5.0), Basis::IDENTITY, 60.0, Vector3::ZERO)];
    let at = [v(0.0, 0.0, 0.0), v(400.0, -900.0, 30.0), v(-250.0, 80.0, 10.0)];
    let run = |order: &[usize]| {
        let mut rows = make();
        let mut out = vec![None; 3];
        for _ in 0..30 {
            for &k in order {
                out[k] = Some(step_row(&mut rows[k], &carrier, at[k], Vector3::ZERO, 18.0, 150.0, 1.0 / 60.0));
            }
        }
        out.into_iter().map(|o| { let o = o.unwrap(); (o.event, o.position, o.velocity) }).collect::<Vec<_>>()
    };
    assert_eq!(run(&[0, 1, 2]), run(&[2, 0, 1]));
}

// M10-T17: a forward bay's floor point 100 m inside the mouth, facing out along -Z; the craft's attitude noses out of it.
fn bay_row(phase: i32, lift_m: f32) -> Row {
    let out = v(0.0, 0.0, -1.0);
    Row::bay(phase, v(0.0, -10.0, -400.0), Basis::IDENTITY, out, 160.0, 140.0, lift_m, v(0.0, -1.0, 0.0))
}

#[test]
fn a_bay_launch_runs_out_of_the_mouth_at_the_cradles_acceleration() {
    let mut row = bay_row(PHASE_LAUNCH, 0.0);
    let mut last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    assert!(close(last.position, v(0.0, -9.0, -400.0), 0.05), "it starts on the bay's floor: {:?}", last.position);
    let mut ticks = 1;
    while last.event == EVENT_NONE {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        ticks += 1;
        assert!(ticks < 2000);
    }
    assert_eq!(last.event, EVENT_RELEASED);
    let time_s = LAUNCH_S * (140.0 / RELEASE_M).sqrt();
    assert!((ticks as f64 / 60.0 - time_s).abs() < 0.05, "{} s", ticks as f64 / 60.0);
    assert!(close(last.position, v(0.0, -9.0, -540.0), 1e-2), "out along the mouth: {:?}", last.position);
    let accel = 2.0 * RELEASE_M / (LAUNCH_S * LAUNCH_S);
    assert!((f64::from(-last.velocity.z) - accel * time_s).abs() < 0.1, "the cradle's push, longer: {:?}", last.velocity);
    assert!(close(col_c(&last.basis), v(0.0, 0.0, 1.0), 1e-4), "nose out of the mouth all the way");
}

#[test]
fn a_lift_brings_the_fighter_up_to_the_floor_then_it_launches() {
    let mut row = bay_row(PHASE_LAUNCH, 30.0);
    assert_eq!(row.phase, PHASE_LIFT, "a launch from a lift starts on the hangar deck");
    let first = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    assert!(close(first.position, v(0.0, -39.0, -400.0), 0.05), "30 m below the floor: {:?}", first.position);
    let mut last = first;
    let mut ticks = 1;
    let mut height = first.position.y;
    while last.event != EVENT_LIFTED {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        assert!(last.position.y >= height - 1e-4 && last.velocity.y >= 0.0, "it only rises");
        assert!(close(v(last.position.x, 0.0, last.position.z), v(0.0, 0.0, -400.0), 1e-4), "straight up");
        height = last.position.y;
        ticks += 1;
        assert!(ticks < 1000);
    }
    assert!((ticks as f64 / 60.0 - LIFT_S).abs() < 0.05);
    assert!(close(last.position, v(0.0, -9.0, -400.0), 1e-3) && last.velocity.y.abs() < 0.1, "at the floor, stopped");
    assert_eq!(row.phase, PHASE_LAUNCH);
    let next = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    assert_eq!(next.event, EVENT_NONE);
    assert!(next.position.z < -400.0, "its run out begins");
}

#[test]
fn a_bay_capture_walks_into_the_hall_and_a_lift_takes_it_down() {
    let mut row = bay_row(PHASE_RETURN, 30.0);
    assert!(close(approach_point(&row), v(0.0, -9.0, -560.0), 1e-3), "the approach point is on the bay's axis outside the mouth");
    row.begin_capture(v(0.0, -9.0, -560.0), Basis::IDENTITY);
    assert!((row.capture_s - 2.0 * 160.0 / BAY_ENTRY_MPS).abs() < 1e-6, "at a walk: {}", row.capture_s);
    let mut last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    let mut ticks = 1;
    while last.event != EVENT_IN_BAY {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        ticks += 1;
        assert!(ticks < 3000);
    }
    assert!(close(last.position, v(0.0, -9.0, -400.0), 1e-3), "on the lift at the floor: {:?}", last.position);
    for _ in 0..120 {
        let wait = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        assert_eq!(wait.event, EVENT_NONE);
        assert!(close(wait.position, v(0.0, -9.0, -400.0), 1e-4), "it waits there for the lift");
    }
    row.begin_lower();
    assert_eq!(row.phase, PHASE_LOWER);
    while last.event != EVENT_DOCKED {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        ticks += 1;
        assert!(ticks < 4000);
    }
    assert!(close(last.position, v(0.0, -39.0, -400.0), 1e-3), "down on the hangar deck: {:?}", last.position);
}

#[test]
fn a_fighter_that_stands_beside_its_lane_comes_over_before_it_launches_and_goes_back_once_home() {
    let stand = v(22.0, -1.5, 0.0);
    let mut row = bay_row(PHASE_LAUNCH, 0.0);
    row.set_stand(stand);
    let mut last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    assert!(close(last.position, v(22.0, -10.5, -400.0), 0.05), "it starts where it stands: {:?}", last.position);
    let mut ticks = 1;
    while row.phase == PHASE_LIFT {
        let before = last.position;
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        let moved = scale(sub(last.position, before), 60.0);
        assert!(close(moved, last.velocity, 0.15), "its velocity is its way: {moved:?}, {:?}", last.velocity);
        assert_eq!(last.event, EVENT_NONE, "no lift has come up");
        ticks += 1;
        assert!(ticks < 1000);
    }
    assert!(close(last.position, v(0.0, -9.0, -400.0), 1e-3), "in its lane: {:?}", last.position);
    while last.event == EVENT_NONE {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
    }
    assert!(close(last.position, v(0.0, -9.0, -540.0), 1e-2), "and out: {:?}", last.position);

    let mut home = bay_row(PHASE_RETURN, 0.0);
    home.set_stand(stand);
    assert_eq!(home.phase, PHASE_RETURN);
    home.begin_capture(v(0.0, -9.0, -560.0), Basis::IDENTITY);
    let mut in_lane = false;
    loop {
        let out = step_row(&mut home, &still(), Vector3::ZERO, Vector3::ZERO, 20.0, 900.0, 1.0 / 60.0);
        in_lane |= close(out.position, v(0.0, -9.0, -400.0), 1e-2);
        if out.event == EVENT_DOCKED {
            assert!(in_lane && close(out.position, v(22.0, -10.5, -400.0), 1e-3), "by its lane to its stand: {:?}", out.position);
            break;
        }
        assert_eq!(out.event, EVENT_NONE);
    }
}

#[test]
fn a_cradle_row_keeps_its_old_launch_and_capture() {
    let row = top_row(PHASE_LAUNCH);
    assert!(!row.bay && row.lift_m == 0.0 && (row.launch_s() - LAUNCH_S).abs() < 1e-12);
    let mut caught = top_row(PHASE_RETURN);
    caught.begin_capture(v(0.0, 300.0, 10.0), Basis::IDENTITY);
    assert_eq!(caught.capture_s, CAPTURE_S, "a cradle draws in at its own pace however far");
}

// Flies the bay row as its fighter would, holding the velocity asked for, until `done`; returns where it went.
fn fly(row: &mut Row, mut at: Vector3, seconds: f64, done: impl Fn(&Out) -> bool) -> (Vec<Vector3>, Option<Out>) {
    let mut path = vec![at];
    for _ in 0..(seconds * 60.0) as usize {
        let out = step_row(row, &still(), at, Vector3::ZERO, 15.0, 700.0, 1.0 / 60.0);
        at = add(at, scale(out.velocity, 1.0 / 60.0));
        path.push(at);
        if done(&out) {
            return (path, Some(out));
        }
    }
    (path, None)
}

#[test]
fn a_launch_with_a_run_out_flies_on_out_of_its_lane_before_it_is_let_go() {
    let mut row = bay_row(PHASE_LAUNCH, 0.0);
    let way = normalized(v(0.1, 0.2, -1.0));
    row.set_run_out(way, 200.0, 0.0);
    let mut last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 15.0, 700.0, 1.0 / 60.0);
    while last.event == EVENT_NONE {
        last = step_row(&mut row, &still(), Vector3::ZERO, Vector3::ZERO, 15.0, 700.0, 1.0 / 60.0);
    }
    assert_eq!((last.event, row.phase), (EVENT_OUT, PHASE_CLEAR), "past the mouth, still the dock's");
    let start = last.position;
    let (path, end) = fly(&mut row, start, 10.0, |o| o.event != EVENT_NONE);
    let end = end.expect("it is let go");
    assert_eq!(end.event, EVENT_RELEASED);
    let gone = sub(path[path.len() - 1], start);
    assert!((dot(gone, way) - 200.0).abs() < 3.0 && length(gone) < 204.0, "200 m along its own way out: {gone:?}");
    assert!((f64::from(length(end.velocity)) - RUN_OUT_MPS).abs() < 0.01);
    assert!(close(neg(col_c(&end.basis)), way, 1e-4), "nose along it");
    // One that cannot fly is let go all the same.
    let mut stuck = bay_row(PHASE_CLEAR, 0.0);
    stuck.set_run_out(way, 200.0, 0.0);
    let ticks = (0..2000).take_while(|_| step_row(&mut stuck, &still(), start, Vector3::ZERO, 15.0, 700.0, 1.0 / 60.0).event == EVENT_NONE).count();
    assert!((ticks as f64 / 60.0 - RUN_OUT_MAX_S).abs() < 0.1, "{ticks} ticks");
}

#[test]
fn a_launch_under_an_overhang_flies_straight_on_before_it_turns_out_of_its_lane() {
    let mut row = bay_row(PHASE_CLEAR, 0.0);
    let (ahead, way) = (row.out_axis, normalized(v(0.0, 0.5, -1.0)));
    row.set_run_out(way, 200.0, 360.0);
    let start = docked_origin(&row, row.launch_m as f32);
    let (path, end) = fly(&mut row, start, 20.0, |o| o.event != EVENT_NONE);
    assert_eq!(end.expect("it is let go").event, EVENT_RELEASED);
    for at in &path {
        let gone = sub(*at, start);
        assert!(dot(gone, ahead) > 358.0 || length(sub(gone, scale(ahead, dot(gone, ahead)))) < 0.1, "on its lane's axis: {gone:?}");
    }
    let turned = sub(sub(path[path.len() - 1], start), scale(ahead, 360.0));
    assert!((dot(turned, way) - 200.0).abs() < 4.0, "and 200 m along its own way: {turned:?}");
}

#[test]
fn a_held_fighter_stops_at_its_place_and_comes_in_along_its_lane_once_cleared() {
    let mut row = bay_row(PHASE_RETURN, 0.0);
    let place = v(110.0, 0.0, -600.0);
    row.hold = Some(place);
    let (path, taken) = fly(&mut row, v(900.0, 200.0, -900.0), 60.0, |o| o.event != EVENT_NONE);
    assert!(taken.is_none(), "nobody draws it in while it waits");
    let end = path[path.len() - 1];
    assert!(close(end, place, 1.0), "at its place: {end:?}");
    assert!(close(path[path.len() - 60], end, 0.5), "and stopped there");
    // At its approach point it is not taken either until it is cleared.
    let at = approach_point(&row);
    assert_eq!(step_row(&mut row, &still(), at, Vector3::ZERO, 15.0, 700.0, 1.0 / 60.0).event, EVENT_NONE);
    row.hold = None;
    let (path, taken) = fly(&mut row, end, 60.0, |o| o.event != EVENT_NONE);
    assert_eq!(taken.expect("it comes in").event, EVENT_AT_APPROACH);
    // It crosses the next lane, 20 m beside its own, well ahead of whoever waits at that lane's approach point.
    let next = add(at, v(20.0, 0.0, 0.0));
    let nearest = path.iter().map(|&p| length(sub(p, next))).fold(f32::MAX, f32::min);
    assert!(nearest > 20.0 - CAPTURE_RADIUS_M as f32, "{nearest} m from the next lane's approach point");
    let crossing = path.iter().filter(|p| (p.x - 20.0).abs() < 2.0).map(|&p| length(sub(p, next))).fold(f32::MAX, f32::min);
    assert!(crossing > 18.0, "{crossing} m from it as it crosses");
}

#[test]
fn fighters_the_dock_flies_step_aside_for_each_other() {
    // Head on along one line, 120 m apart: they pass with room between them, each to its own side.
    let (mut a, mut b) = (v(0.0, 0.0, 0.0), v(0.0, 0.0, 120.0));
    let (mut va, mut vb) = (v(0.0, 0.0, 30.0), v(0.0, 0.0, -30.0));
    let mut nearest = f32::MAX;
    for _ in 0..240 {
        // Each turns its velocity to the wish as fast as a Starfury's engines do.
        let follow = |now: Vector3, wish: Vector3| {
            let dv = sub(wish, now);
            add(now, scale(dv, (15.0 / 60.0 / length(dv).max(1e-6)).min(1.0)))
        };
        let wish_a = add(v(0.0, 0.0, 30.0), sidestep(a, va, &[(b, vb)], ROOM_M, AHEAD_S));
        let wish_b = add(v(0.0, 0.0, -30.0), sidestep(b, vb, &[(a, va)], ROOM_M, AHEAD_S));
        va = follow(va, wish_a);
        vb = follow(vb, wish_b);
        a = add(a, scale(va, 1.0 / 60.0));
        b = add(b, scale(vb, 1.0 / 60.0));
        nearest = nearest.min(length(sub(a, b)));
    }
    assert!(nearest > 18.0, "they passed {nearest} m apart");
    // One going away, one far beside and one long before they meet: nothing to step aside for.
    let calm = [(v(0.0, 0.0, 60.0), v(0.0, 0.0, 60.0)), (v(90.0, 0.0, 60.0), Vector3::ZERO), (v(0.0, 0.0, 2000.0), Vector3::ZERO)];
    assert_eq!(sidestep(Vector3::ZERO, v(0.0, 0.0, 30.0), &calm, ROOM_M, AHEAD_S), Vector3::ZERO);
    // However many are near, never faster than a sidestep.
    let crowd: Vec<_> = (0..20).map(|k| (v(5.0, k as f32 * 0.1, 0.0), Vector3::ZERO)).collect();
    assert!(length(sidestep(Vector3::ZERO, Vector3::ZERO, &crowd, ROOM_M, AHEAD_S)) <= SIDESTEP_MPS + 1e-3);
}

#[test]
fn a_fighter_bound_for_its_hold_place_never_cuts_across_the_hull() {
    // A long hull along Z, 60 m to a side, with a bay in its flank facing +X and a place 110 m out beside it.
    let mut row = Row::bay(PHASE_RETURN, v(16.0, 0.0, 70.0), Basis::from_cols(v(0.0, 0.0, 1.0), v(0.0, 1.0, 0.0), v(-1.0, 0.0, 0.0)),
        v(1.0, 0.0, 0.0), 70.0, 50.0, 0.0, Vector3::ZERO);
    let place = v(126.0, 0.0, -20.0);
    row.hold = Some(place);
    for from in [v(-1500.0, 0.0, 0.0), v(-900.0, 100.0, 900.0), v(0.0, 1400.0, 0.0), v(-100.0, -40.0, -1800.0), v(10.0, 5.0, 1300.0), v(1500.0, 0.0, 0.0)] {
        let (path, _) = fly(&mut row, from, 90.0, |_| false);
        assert!(close(path[path.len() - 1], place, 2.0), "from {from:?} it ends at {:?}", path[path.len() - 1]);
        let inside = path.iter().find(|p| p.x.abs() < 80.0 && p.y.abs() < 80.0 && p.z.abs() < 550.0);
        assert!(inside.is_none(), "from {from:?} it crossed the hull at {inside:?}");
    }
}

#[test]
fn a_fighter_slows_to_turn_in_to_its_place_and_does_not_swing_into_the_lane() {
    let mut row = bay_row(PHASE_RETURN, 0.0);
    let place = v(160.0, 40.0, -600.0);
    row.hold = Some(place);
    let (mut at, mut vel) = (v(1500.0, 400.0, 300.0), Vector3::ZERO);
    let mut nearest = f32::MAX;
    for _ in 0..(90 * 60) {
        let out = step_row(&mut row, &still(), at, vel, 15.0, 850.0, 1.0 / 60.0);
        // Its engines turn the velocity to the one asked for at 10 m/s2 at most.
        let dv = sub(out.velocity, vel);
        vel = add(vel, scale(dv, (10.0 / 60.0 / length(dv).max(1e-6)).min(1.0)));
        at = add(at, scale(vel, 1.0 / 60.0));
        nearest = nearest.min(length(v(at.x, at.y, 0.0)));
    }
    assert!(close(at, place, 3.0), "it ends at its place: {at:?}");
    assert!(nearest > 100.0, "it came {nearest} m from the lane's axis");
}

#[test]
fn a_fighter_cleared_in_from_under_the_prow_flies_out_past_it_first() {
    // The bay looks out along -Z; the hull reaches 200 m past the approach point, to 100 m below the lane.
    let mut row = bay_row(PHASE_RETURN, 0.0);
    let mouth = approach_point(&row);
    let start = add(mouth, v(0.0, -400.0, -60.0));
    let out = row.out_axis;
    let through = |way: &[Vector3]| {
        way.iter().any(|&p| {
            let rel = sub(p, mouth);
            let along = dot(rel, out);
            along < 200.0 && length(sub(rel, scale(out, along))) > PROW_BESIDE_M && length(sub(rel, scale(out, along))) < 100.0
        })
    };
    let taken = |o: &Out| o.event == EVENT_AT_APPROACH;
    let (straight, _) = fly(&mut row, start, 90.0, taken);
    assert!(through(&straight), "with no word of the prow it cuts through it");
    let mut row = bay_row(PHASE_RETURN, 0.0);
    row.prow_m = 200.0;
    let (round, end) = fly(&mut row, start, 90.0, taken);
    assert!(!through(&round), "it comes round the prow");
    assert!(end.is_some(), "and is taken in");
}

#[test]
fn a_fighter_plans_with_the_braking_the_carriers_thrust_leaves_it() {
    let ahead = v(0.0, 0.0, -30.0);
    assert_eq!(brake_against(36.0, Vector3::ZERO, v(1.0, 0.0, 0.0)), 36.0, "a carrier that coasts takes nothing");
    assert!((brake_against(36.0, ahead, v(0.0, 0.0, 1.0)) - 6.0).abs() < 1e-3, "met head on");
    assert_eq!(brake_against(36.0, ahead, v(0.0, 0.0, -1.0)), 36.0, "from astern the thrust helps, and is not counted on");
    assert_eq!(brake_against(20.0, ahead, v(0.0, 0.0, 1.0)), LEAST_BRAKE_MPS2, "a carrier it cannot keep up with");
}

#[test]
fn beside_a_swinging_carrier_a_returning_fighter_stands_off_and_does_not_turn_with_it() {
    let carrier = Carrier { velocity: v(0.0, 0.0, -30.0), spin: v(0.0, 0.6, 0.0), swinging: true, ..still() };
    let mut row = Row::new(PHASE_RETURN, v(0.0, 0.0, 0.0), Basis::IDENTITY, 60.0, Vector3::ZERO);
    let near = step_row(&mut row, &carrier, v(100.0, 0.0, 0.0), carrier.velocity, 20.0, 300.0, 1.0 / 60.0);
    assert!(near.velocity.x > 5.0 && near.velocity.y == 0.0 && (near.velocity.z + 30.0).abs() < 1e-3, "straight out: {:?}", near.velocity);
    let away = step_row(&mut row, &carrier, v(300.0, 0.0, 0.0), carrier.velocity, 20.0, 300.0, 1.0 / 60.0);
    assert!(close(away.velocity, carrier.velocity, 1e-3) && away.event == EVENT_NONE, "and there it waits: {:?}", away.velocity);
}

#[test]
fn a_pads_fighter_keeps_more_room_until_it_is_on_its_own_lane() {
    let carrier = still();
    let row = top_row(PHASE_RETURN); // its lane: up from (0, 40, 10)
    let wanted = v(0.0, -10.0, 0.0);
    let aside = |row: &Row, p: Vector3, other: Vector3| length(sub(keep_off(row, &carrier, p, Vector3::ZERO, wanted, &[(other, Vector3::ZERO)]), wanted));
    // On its lane it passes the next one's, 25 m away; beside it, it stays clear of a fighter 50 m off.
    assert_eq!(aside(&row, v(0.0, 120.0, 10.0), v(0.0, 120.0, 35.0)), 0.0);
    assert!(aside(&row, v(0.0, 120.0, 10.0), v(0.0, 120.0, 30.0)) > 0.0);
    assert!(aside(&row, v(0.0, 120.0, 30.0), v(0.0, 120.0, 80.0)) > 0.0);
    // A bay's fighter, smaller, keeps the room it had.
    let mut bay = bay_row(PHASE_RETURN, 0.0);
    bay.hold = Some(v(110.0, 0.0, -600.0));
    assert_eq!(aside(&bay, v(300.0, 0.0, -600.0), v(350.0, 0.0, -600.0)), 0.0);
    assert!(aside(&bay, v(300.0, 0.0, -600.0), v(335.0, 0.0, -600.0)) > 0.0);
}

#[test]
fn each_fighter_flies_round_to_its_pad_at_a_distance_of_its_own() {
    let mut row = top_row(PHASE_RETURN);
    let from = v(0.0, -300.0, 20.0);
    let near = length(return_aim(&row, from, 150.0));
    row.further_m = 100.0;
    assert!((length(return_aim(&row, from, 150.0)) - near - 100.0).abs() < 0.01);
    // Once its pad is on its side it flies straight in.
    assert!(close(return_aim(&row, v(0.0, 300.0, 20.0), 150.0), approach_point(&row), 1e-4));
}

#[test]
fn a_warship_under_the_keel_flies_straight_to_a_place_that_lies_there_too() {
    let mut row = top_row(PHASE_RETURN);
    row.hold = Some(v(0.0, 200.0, 20.0));
    let beside = v(400.0, 120.0, 20.0);
    assert!(!close(return_aim(&row, beside, 500.0), v(0.0, 200.0, 20.0), 1.0), "a fighter comes from in front");
    row.keel_m = 100.0;
    assert!(close(return_aim(&row, beside, 500.0), v(0.0, 200.0, 20.0), 1e-4));
    assert!(!close(return_aim(&row, v(400.0, 90.0, 20.0), 500.0), v(0.0, 200.0, 20.0), 1.0), "beside the hull it goes round too");
    assert!(!close(return_aim(&row, v(0.0, -300.0, 20.0), 500.0), v(0.0, 200.0, 20.0), 1.0), "from the other side it goes round");
}

#[test]
fn two_warships_close_no_faster_than_they_can_stop() {
    let mut row = top_row(PHASE_RETURN);
    (row.room_m, row.side_mps2) = (320.0, 13.5);
    row.hold = Some(v(0.0, 2000.0, 0.0));
    let (mut p, mut q) = (v(-900.0, 1000.0, 0.0), v(900.0, 1000.0, 0.0));
    let (mut u, mut w) = (v(120.0, 0.0, 0.0), v(-120.0, 0.0, 0.0));
    let mut least = f32::INFINITY;
    for _ in 0..600 {
        let (a, b) = (hold_apart(&row, &still(), p, v(120.0, 0.0, 30.0), &[(q, w)]), hold_apart(&row, &still(), q, v(-120.0, 0.0, 30.0), &[(p, u)]));
        let push = |now: Vector3, to: Vector3| {
            let change = sub(to, now);
            add(now, scale(change, (row.side_mps2 * 0.1 / length(change).max(1e-3)).min(1.0)))
        };
        (u, w) = (push(u, a), push(w, b));
        (p, q) = (add(p, scale(u, 0.1)), add(q, scale(w, 0.1)));
        least = least.min(length(sub(q, p)));
    }
    assert!(least > 200.0, "they stop a length apart: {least} m");
    assert!(u.z > 25.0, "and go on beside each other: {u}");
    // One that flies away with the others is held up by none.
    let away = hold_apart(&row, &still(), p, v(-100.0, 0.0, 0.0), &[(q, w)]);
    assert!(close(away, v(-100.0, 0.0, 0.0), 1e-3));
}

// A bay facing ahead whose lane turns down by a fifth of its way 100 m out.
fn bent_row(phase: i32) -> Row {
    let mut row = Row::bay(phase, v(10.0, 0.0, 0.0), Basis::IDENTITY, v(0.0, 0.0, -1.0), 300.0, 300.0, 0.0, Vector3::ZERO);
    row.bend = Bend::new(row.out_axis, 100.0, v(0.0, -0.2, -1.0), 200.0);
    row
}

#[test]
fn a_bent_lane_is_one_smooth_curve_and_knows_its_own_length() {
    let bend = bent_row(PHASE_LAUNCH).bend.unwrap();
    let out = v(0.0, 0.0, -1.0);
    let mut last = Vector3::ZERO;
    for k in 0..600 {
        let along = 0.5 * k as f32;
        let (at, turn) = bend.at(out, along);
        let step = length(sub(at, last));
        assert!(k == 0 || (step - 0.5).abs() < 1e-3, "{step} at {along}");
        assert!(k == 0 || dot(normalized(sub(at, last)), xform(&turn, out)) > 0.999_99, "it runs the way it says");
        assert!((bend.along(out, at) - f64::from(along)).abs() < 1e-2, "{} at {along}", bend.along(out, at));
        assert!((bend.along(out, add(at, v(3.0, 0.0, 0.0))) - f64::from(along)).abs() < 1e-2, "beside it as well");
        last = at;
    }
    assert!(close(bend.at(out, 50.0).0, v(0.0, 0.0, -50.0), 1e-4), "straight out of the bay");
    let (far, turn) = bend.at(out, 300.0);
    assert!(close(xform(&turn, out), bend.way, 1e-5));
    assert!((far.y - -0.2 * (-far.z - 100.0)).abs() < 1e-2, "past the corner it lies on the line down from it: {far:?}");
    assert!(Bend::new(out, 100.0, out, 200.0).is_none(), "a lane that goes straight on has no bend");
}

#[test]
fn a_launch_follows_a_bent_lane_with_its_nose_and_runs_out_from_its_end() {
    let mut row = bent_row(PHASE_LAUNCH);
    row.set_run_out(v(0.0, -1.0, -1.0), 50.0, 0.0);
    let (bend, carrier) = (row.bend.unwrap(), still());
    let mut was = v(10.0, 0.0, 0.0);
    for _ in 0..2000 {
        let o = step_row(&mut row, &carrier, was, Vector3::ZERO, 20.0, 500.0, 1.0 / 60.0);
        let speed = length(o.velocity);
        assert!(speed < 1.0 || dot(neg(col_c(&o.basis)), scale(o.velocity, 1.0 / speed)) > 0.999_99, "nose along the lane");
        assert!((o.position.x - 10.0).abs() < 1e-3);
        was = o.position;
        if o.event == EVENT_OUT {
            assert!(close(o.position, add(v(10.0, 0.0, 0.0), bend.at(row.out_axis, 300.0).0), 1e-2));
            assert!(close(normalized(o.velocity), bend.way, 1e-3));
            let next = step_row(&mut row, &carrier, was, o.velocity, 20.0, 500.0, 1.0 / 60.0);
            assert_eq!((row.phase, next.event), (PHASE_CLEAR, EVENT_NONE), "its run out is counted from the lane's end");
            return;
        }
    }
    panic!("it never came out");
}

#[test]
fn a_capture_comes_in_along_a_bent_lane_from_rest_to_rest() {
    let mut row = bent_row(PHASE_RETURN);
    let (bend, start) = (row.bend.unwrap(), v(10.0, 0.0, 0.0));
    let from = add(approach_point(&row), v(4.0, 3.0, 0.0));
    assert!(close(approach_point(&row), add(start, bend.at(row.out_axis, 300.0).0), 1e-4));
    row.begin_capture(from, Basis::IDENTITY);
    let (mut was, mut fastest) = (from, 0.0_f32);
    for k in 0..4000 {
        let o = step_row(&mut row, &still(), was, Vector3::ZERO, 20.0, 500.0, 1.0 / 60.0);
        let moved = scale(sub(o.position, was), 60.0);
        fastest = fastest.max(length(moved));
        assert!(length(sub(moved, o.velocity)) < 3.0, "its speed is what it flies at: {:?} {:?}", moved, o.velocity);
        let rel = sub(o.position, start);
        let off = length(sub(rel, bend.at(row.out_axis, bend.along(row.out_axis, rel) as f32).0));
        assert!(off < 5.1 && (off < 0.01 || row.age_s < SETTLE_SHARE * row.capture_s + 0.02), "{off} m beside the lane at tick {k}");
        was = o.position;
        if o.event == EVENT_DOCKED {
            assert!(close(o.position, start, 1e-3) && length(o.velocity) < 0.5);
            assert!(f64::from(fastest) < 1.6 * 300.0 / row.capture_s && row.capture_s > 10.0);
            return;
        }
    }
    panic!("it never docked");
}

#[test]
fn a_cleared_fighter_joins_a_bent_lane_along_its_far_end() {
    let mut row = bent_row(PHASE_RETURN);
    let far = row.bend.unwrap().way;
    let at = add(approach_point(&row), add(scale(far, 80.0), v(0.0, -60.0, 0.0)));
    let (track, end) = fly(&mut row, at, 90.0, |o| o.event == EVENT_AT_APPROACH);
    assert!(end.is_some(), "it got there");
    for p in &track {
        assert!(dot(sub(*p, approach_point(&row)), far) > -5.0, "never past the approach point: {p:?}");
    }
    assert!(close(neg(col_c(&end.unwrap().basis)), far, 1e-4), "and turns to lie along the lane there");
}

#[test]
fn a_fighter_flying_home_keeps_its_place_behind_the_one_ahead() {
    let carrier = Carrier { velocity: v(0.0, 0.0, -50.0), ..still() };
    let row = Row { hold: Some(v(0.0, 0.0, -900.0)), side_mps2: 15.0, ..Row::bay(PHASE_RETURN, v(0.0, 0.0, -300.0), Basis::IDENTITY, v(0.0, 0.0, -1.0), 100.0, 50.0, 0.0, Vector3::ZERO) };
    // At 150 m/s to starboard past the carrier's bow, bound for a point 600 m on.
    let (at, wanted, aim) = (v(-800.0, 0.0, -900.0), v(150.0, 0.0, -50.0), v(-200.0, 0.0, -900.0));
    let mps = |row: &Row, r: Vector3, w: Vector3| {
        let out = sub(in_line(row, &carrier, at, wanted, aim, 30.0, &[(add(at, r), add(carrier.velocity, w))]), carrier.velocity);
        assert!(out.y == 0.0 && out.z.abs() < 1e-3, "it stays on its way: {out:?}");
        out.x
    };
    let slow = v(40.0, 0.0, 0.0);
    assert!((mps(&row, v(LINE_GAP_M, 0.0, 0.0), slow) - 40.0).abs() < 0.01, "at its place it flies as fast as the one ahead");
    let closing = mps(&row, v(160.0, 10.0, 0.0), slow);
    assert!((closing - 40.0 - (2.0 * LINE_SHARE * 15.0 * 100.0).sqrt()).abs() < 0.1, "as fast as it can still shed: {closing}");
    for (r, w, why) in [
        (v(500.0, 0.0, 0.0), v(140.0, 0.0, 0.0), "far enough ahead and as fast"),
        (v(100.0, 30.0, 0.0), slow, "beside its way"),
        (v(-60.0, 0.0, 0.0), slow, "behind it"),
        (v(100.0, 0.0, 0.0), Vector3::ZERO, "waiting at its place: a step aside passes that one"),
        (v(100.0, 0.0, 0.0), v(-60.0, 0.0, 0.0), "coming the other way"),
        (v(700.0, 0.0, 0.0), slow, "past where it is bound"),
    ] {
        assert_eq!(mps(&row, r, w), 150.0, "{why}");
    }
    let launched = Row { phase: PHASE_CLEAR, ..row };
    assert_eq!(mps(&launched, v(60.0, 0.0, 0.0), slow), 150.0, "a launch runs out");
}

#[test]
fn in_a_bays_lane_a_fighter_keeps_its_place_too_and_before_a_pad_it_only_steps_aside() {
    let bay = Row { side_mps2: 15.0, ..Row::bay(PHASE_RETURN, v(0.0, 0.0, -300.0), Basis::IDENTITY, v(0.0, 0.0, -1.0), 100.0, 50.0, 0.0, Vector3::ZERO) };
    let (at, wanted, aim) = (v(0.0, 0.0, -760.0), v(0.0, 0.0, 45.0), v(0.0, 0.0, -450.0));
    let mps = |row: &Row, r: Vector3, brakes_to: f32| in_line(row, &still(), at, wanted, aim, 30.0, &[(add(at, r), v(0.0, 0.0, brakes_to))]).z;
    assert!(in_lane(&bay, at), "it flies in the lane");
    // The one on the next lane of the bay, 13 m beside, brakes for the mouth.
    assert!((mps(&bay, v(13.0, 0.0, LINE_GAP_M), 12.0) - 12.0).abs() < 0.01, "no faster than the one ahead");
    assert_eq!(mps(&bay, v(40.0, 0.0, LINE_GAP_M), 12.0), 45.0, "a lane farther off is none of its line");
    assert_eq!(mps(&bay, v(13.0, 0.0, LINE_GAP_M), 5.0), 45.0, "nor one that creeps in");
    let pad = Row { bay: false, ..bay };
    assert!(in_lane(&pad, at));
    assert_eq!(mps(&pad, v(13.0, 0.0, LINE_GAP_M), 12.0), 45.0, "before a pad it flies on");
}

#[test]
fn a_fighter_out_of_the_lanes_slows_for_one_it_closes_on_and_keeps_its_way() {
    let carrier = Carrier { velocity: v(0.0, 0.0, -50.0), swinging: true, ..still() };
    let row = Row { hold: Some(v(0.0, 0.0, -900.0)), side_mps2: 15.0, ..Row::bay(PHASE_RETURN, v(0.0, 0.0, -300.0), Basis::IDENTITY, v(0.0, 0.0, -1.0), 100.0, 50.0, 0.0, Vector3::ZERO) };
    let (at, wanted) = (v(-800.0, 0.0, -900.0), v(60.0, 0.0, -50.0));
    let own = |r: Vector3, w: Vector3| sub(slowed_apart(&row, &carrier, at, wanted, &[(add(at, r), add(carrier.velocity, w))]), carrier.velocity);
    for (r, w, mps, why) in [
        (v(60.0, 0.0, 0.0), Vector3::ZERO, (2.0 * LINE_SHARE * 15.0 * 40.0).sqrt(), "as fast as it can shed"),
        (v(60.0, 0.0, 0.0), v(-20.0, 0.0, 0.0), (2.0 * LINE_SHARE * 15.0 * 40.0).sqrt() - 20.0, "slower for one that comes at it"),
        (v(APART_M, 0.0, 0.0), Vector3::ZERO, 0.0, "no nearer than this"),
        (v(60.0, 0.0, 0.0), v(60.0, 0.0, 0.0), 60.0, "one that flies ahead as fast"),
        (v(0.0, 40.0, 0.0), Vector3::ZERO, 60.0, "one beside it"),
        (v(-30.0, 0.0, 0.0), v(60.0, 0.0, 0.0), 60.0, "one behind it"),
        (v(130.0, 0.0, 0.0), Vector3::ZERO, 60.0, "one far off"),
    ] {
        let out = own(r, w);
        assert!((out.x - mps).abs() < 1e-3 && out.y == 0.0 && out.z.abs() < 1e-3, "{why}: {out:?}, not {mps}");
    }
}

#[test]
#[ignore = "a timing"]
fn the_line_cost() {
    let row = Row { hold: Some(v(0.0, 0.0, -900.0)), side_mps2: 15.0, ..top_row(PHASE_RETURN) };
    let others: Vec<(Vector3, Vector3)> = (0..31).map(|k| (v(-700.0 + 40.0 * k as f32, 5.0, -900.0), v(60.0 + k as f32, 0.0, 0.0))).collect();
    let time = |line: bool| {
        let (mut sum, start) = (0.0, std::time::Instant::now());
        for k in 0..1_000_000 {
            let (at, wanted) = (v(-800.0 + (k % 100) as f32, 0.0, -900.0), v(150.0, 0.0, 0.0));
            let slowed = if line { in_line(&row, &still(), at, wanted, v(400.0, 0.0, -900.0), 30.0, std::hint::black_box(&others)) } else { wanted };
            sum += keep_off(&row, &still(), at, wanted, slowed, std::hint::black_box(&others)).x;
        }
        (start.elapsed().as_secs_f64() * 1e3, sum)
    };
    println!("among 32 craft: {:.0} ns a craft a tick stepping aside, {:.0} ns with its place in the line", time(false).0, time(true).0);
}
