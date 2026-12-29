// The wing at a big hull: slots inside the hull follow the leader's way, the trail rides the hull, and wingmen keep
// off each other and off the leader's burn.
use super::*;

// A wingman (the brain's row, id `RAIDER`, faction 1) on `slot` behind `LEADER`, both flying -z at 100 m/s, the leader
// at `leader_at` and the wingman `behind` m astern of it; `MATE` (another wingman) at `mate_at` when given.
fn wing_bench(leader_at: Vector3, behind: f64, mate_at: Option<Vector3>) -> Bench {
    let mut ships = vec![(LEADER, 1, leader_at), (RAIDER, 1, leader_at + Vector3::new(0.0, 0.0, behind as f32))];
    if let Some(at) = mate_at {
        ships.push((MATE, 1, at));
    }
    let mut rows = rows_with(&ships, 1000.0, 0.0);
    for v in rows.velocities.iter_mut().skip(1) {
        *v = Vector3::new(0.0, 0.0, -100.0);
    }
    Bench::new(rows)
}

// Flies the bench's leader and wingman 0.25 s on along -z, thinking at each step for `steps` steps.
fn fly_on(bench: &mut Bench, brain: &mut Brain, steps: usize) {
    for k in 0..steps {
        for r in 1..3 {
            let v = bench.rows.velocities[r];
            bench.rows.positions[r] += v * 0.25;
        }
        bench.think(brain, 0.25 * k as f64, 0, NEVER, 12);
    }
}

#[test]
fn a_wingman_whose_slot_lies_inside_the_hull_follows_the_leaders_own_way() {
    // The leader skims the 100 m box 30 m above its top; the slot 80 m below it lies inside the hull. The wingman leaves
    // the slot and flies the leader's way (its height), never down into the hull.
    let mut bench = wing_bench(Vector3::new(0.0, 80.0, 600.0), 100.0, None);
    let mut brain = wingman(Vector3::new(0.0, -80.0, 40.0));
    fly_on(&mut bench, &mut brain, 16);
    assert!(brain.formation.trailing, "on the trail");
    assert!(brain.desired_velocity.y > -5.0, "not down to the slot: {:?}", brain.desired_velocity);
    // The same slot 80 m above the leader is clear: formation as before.
    let mut bench = wing_bench(Vector3::new(0.0, 80.0, 600.0), 100.0, None);
    let mut brain = wingman(Vector3::new(0.0, 80.0, 40.0));
    fly_on(&mut bench, &mut brain, 16);
    assert!(!brain.formation.trailing, "in formation");
}

#[test]
fn the_trail_is_kept_relative_to_the_hull_so_a_rebase_leaves_it() {
    let mut bench = wing_bench(Vector3::new(0.0, 80.0, 600.0), 100.0, None);
    let mut brain = wingman(Vector3::new(0.0, -80.0, 40.0));
    fly_on(&mut bench, &mut brain, 16);
    let before = brain.desired_velocity;
    // Every row moved 3 km, as a rebase moves them: the same wish.
    let mut moved = wing_bench(Vector3::new(0.0, 80.0, 600.0), 100.0, None);
    let mut twin = wingman(Vector3::new(0.0, -80.0, 40.0));
    fly_on(&mut moved, &mut twin, 15);
    for p in moved.rows.positions.iter_mut() {
        *p += Vector3::new(3000.0, 0.0, 0.0);
    }
    moved = Bench::new(moved.rows.clone());
    fly_on_from(&mut moved, &mut twin, 15);
    assert!((twin.desired_velocity - before).length() < 1e-3, "{:?} {before:?}", twin.desired_velocity);
}

// One more step of `fly_on`, as its step `k`.
fn fly_on_from(bench: &mut Bench, brain: &mut Brain, k: usize) {
    for r in 1..3 {
        let v = bench.rows.velocities[r];
        bench.rows.positions[r] += v * 0.25;
    }
    bench.think(brain, 0.25 * k as f64, 0, NEVER, 12);
}

#[test]
fn a_wingman_does_not_close_on_a_wingmate_it_could_not_stop_short_of_near_a_hull_or_away_from_one() {
    // A wingmate 60 m to the side flying with it, the wingman already drifting at it at 40 m/s; its slot lies beyond the
    // wingmate, but the wish has no way toward it: near the hull, and away from any hull too.
    for leader_at in [Vector3::new(0.0, 300.0, 600.0), Vector3::new(0.0, 300.0, 9000.0)] {
        let mut bench = wing_bench(leader_at, 0.0, Some(leader_at + Vector3::new(60.0, 0.0, 0.0)));
        bench.rows.velocities[2] = Vector3::new(40.0, 0.0, -100.0);
        bench.rows.velocities[3] = Vector3::new(0.0, 0.0, -100.0);
        let mut brain = wingman(Vector3::new(150.0, 0.0, 0.0));
        bench.think(&mut brain, 0.0, 0, NEVER, 12);
        assert!(brain.desired_velocity.x <= 1e-3, "at {leader_at:?}, no closing: {:?}", brain.desired_velocity);
    }
    // Away from a hull, with room to stop (the wingmate 300 m off), the wish goes for the slot.
    let leader_at = Vector3::new(0.0, 300.0, 9000.0);
    let mut bench = wing_bench(leader_at, 0.0, Some(leader_at + Vector3::new(300.0, 0.0, 0.0)));
    bench.rows.velocities[2] = Vector3::new(40.0, 0.0, -100.0);
    bench.rows.velocities[3] = Vector3::new(0.0, 0.0, -100.0);
    let mut brain = wingman(Vector3::new(150.0, 0.0, 0.0));
    bench.think(&mut brain, 0.0, 0, NEVER, 12);
    assert!(brain.desired_velocity.x > 1.0, "for the slot: {:?}", brain.desired_velocity);
}

#[test]
fn a_wingman_whose_slot_swings_across_its_leader_comes_round_over_it_from_the_left_and_under_it_from_the_right() {
    // The leader turned about, so a slot behind it now lies ahead on the other side, straight across the leader
    // from the wingman. The wingman comes round at its own distance instead of through the leader: over its top from its
    // left, under it from its right, so the two arms never meet. Away from any hull.
    let leader_at = Vector3::new(0.0, 300.0, 9000.0);
    for (side, up) in [(-1.0_f32, 1.0_f32), (1.0, -1.0)] {
        let mut bench = wing_bench(leader_at, 0.0, None);
        bench.rows.positions[2] = leader_at + Vector3::new(40.0 * side, 0.0, 40.0);
        let mut brain = wingman(Vector3::new(-40.0 * side, 0.0, -40.0));
        bench.think(&mut brain, 0.0, 0, NEVER, 12);
        assert!(brain.formation.swing_axis.is_some(), "side {side}: coming round");
        let rise = brain.desired_velocity.y * up;
        assert!(rise > 5.0, "side {side}: {:?}", brain.desired_velocity);
    }
    // A slot it is already beside is flown to straight.
    let mut bench = wing_bench(leader_at, 0.0, None);
    bench.rows.positions[2] = leader_at + Vector3::new(-60.0, 0.0, 40.0);
    let mut brain = wingman(Vector3::new(-40.0, 0.0, 40.0));
    bench.think(&mut brain, 0.0, 0, NEVER, 12);
    assert!(brain.formation.swing_axis.is_none(), "straight to the slot");
}

#[test]
fn a_wingman_coming_round_keeps_off_the_line_its_leader_burns_back_along() {
    // The leader turned about and burns back at 30 m/s^2 toward the wing behind it: a wingman coming round from straight
    // behind it aims 50 m off that line, not down it; an aim already wide of it, or ahead, is kept.
    let leader_at = Vector3::new(0.0, 300.0, 9000.0);
    let mut bench = wing_bench(leader_at, 0.0, None);
    bench.rows.positions[2] = leader_at + Vector3::new(0.0, 0.0, 80.0);
    let mut brain = wingman(Vector3::new(0.0, 0.0, -80.0));
    for k in 0..2 {
        bench.rows.velocities[1] = Vector3::new(0.0, 0.0, -100.0 + 30.0 * 0.25 * k as f32);
        bench.think(&mut brain, 0.25 * k as f64, 0, NEVER, 12);
    }
    let aim = FormationState::clear_of_burn(
        bench.rows.positions[1],
        Vector3::new(0.0, 0.0, 30.0),
        Vector3::new(0.0, 1.0, 0.0),
        leader_at + Vector3::new(0.0, 0.0, 60.0),
    );
    let off = aim - bench.rows.positions[1];
    assert!(brain.formation.swing_axis.is_some(), "coming round");
    assert!(libm::hypotf(off.x, off.y) >= 49.9, "off the line: {off:?}");
    for kept in [Vector3::new(70.0, 0.0, 60.0), Vector3::new(0.0, 0.0, -60.0)] {
        let burn = Vector3::new(0.0, 0.0, 30.0);
        let aim = FormationState::clear_of_burn(leader_at, burn, Vector3::new(0.0, 1.0, 0.0), leader_at + kept);
        assert_eq!(aim, leader_at + kept);
    }
}

#[test]
fn a_wingman_holds_off_a_hull_its_leader_flies_into() {
    // The leader flies into the hull's end face at 100 m/s and on inside; the wingman 600 m out behind it, its slot
    // just outside the face, asks to close on the face no faster than it could still stop short of it (a turn, then the
    // retros), outside avoidance's band. Far from any hull the same wish follows the leader.
    let mut bench = wing_bench(Vector3::new(0.0, 0.0, 980.0), 600.0, None);
    let mut brain = wingman(Vector3::new(0.0, 0.0, 40.0));
    bench.think(&mut brain, 0.0, 0, NEVER, 12);
    let turn = 0.5 * std::f64::consts::PI / 1.5 + 1.0;
    let gap = 1580.0 - 1000.0 - (8.0 + pilot::MARGIN_M + pilot::SLIDE_BAND_M);
    let most = 30.0 * ((turn * turn + 2.0 * gap / 30.0).sqrt() - turn);
    let closing = -f64::from(brain.desired_velocity.z);
    assert!(closing <= most + 0.5, "closing {closing} against at most {most}");
    let mut far = wing_bench(Vector3::new(0.0, 0.0, 9980.0), 600.0, None);
    let mut brain = wingman(Vector3::new(0.0, 0.0, 40.0));
    far.think(&mut brain, 0.0, 0, NEVER, 12);
    assert!(-f64::from(brain.desired_velocity.z) > most + 5.0, "{:?}", brain.desired_velocity);
}

#[test]
fn a_wingman_that_follows_its_leader_past_a_hull_is_not_braked_by_the_face_it_passes() {
    // The leader flies along the hull 45 m over its top, the wingman's slot is inside the hull: it follows the leader's way, which passes
    // the end face clear of the keep-off distance, at the leader's pace.
    let mut bench = wing_bench(Vector3::new(0.0, 95.0, 1100.0), 235.0, None);
    let mut brain = wingman(Vector3::new(0.0, -80.0, 40.0));
    let mut followed = 0;
    for step in 0..14 {
        for r in 1..3 {
            bench.rows.positions[r].z -= 25.0;
        }
        bench.think(&mut brain, 0.25 * f64::from(step), 0, NEVER, 12);
        if brain.formation.trailing {
            followed += 1;
            assert!(brain.desired_velocity.z < -90.0, "{:?} at {:?}", brain.desired_velocity, bench.rows.positions[2]);
        }
    }
    assert!(followed > 6, "on the trail for {followed} thinks");
}

#[test]
fn keeping_off_friends_walls_off_the_closing_and_with_none_the_answer_is_avoids() {
    // A wingmate 200 m ahead at rest, the ship closing on it at 100 m/s (a stop across the nose needs 400 m): with
    // the wingmate kept off the answer does not close on it; with no friends kept off it is `avoid`'s, bit for bit.
    let rows = rows_with(&[(RAIDER, 1, Vector3::new(0.0, 0.0, 9000.0)), (MATE, 1, Vector3::new(0.0, 0.0, 8800.0))], 1000.0, 0.0);
    let ship = pilot::Ship {
        position: rows.positions[1],
        velocity: Vector3::new(0.0, 0.0, -100.0),
        radius: 8.0,
        a_retro: 30.0,
        rate_max_x: 1.5,
        rate_max_y: 1.5,
        a_rcs_x: 20.0,
        a_rcs_y: 20.0,
        tie_hash: 5,
    };
    let wish = Vector3::new(30.0, 0.0, -100.0);
    let plain = pilot::avoid(&rows, &ship, &[2], &[], 0, wish);
    let none = pilot::avoid_keeping_off(&rows, &ship, &[2], &[], 0, &[], wish);
    assert_eq!(plain.v_des, none.v_des);
    let kept = pilot::avoid_keeping_off(&rows, &ship, &[2], &[], 0, &[2], wish);
    assert!(kept.v_des.z >= -1e-3, "no closing: {:?}", kept.v_des);
    assert!((kept.v_des.x - plain.v_des.x).abs() < 1e-3, "across it is left alone: {:?} {:?}", kept.v_des, plain.v_des);
}

#[test]
fn a_wingman_keeps_off_where_its_braking_leader_will_be() {
    // The leader 70 m ahead brakes at 30 m/s^2 from the wingman's 100 m/s, its slot straight through the leader. Seen at
    // its velocity now it is hardly closing, no wall yet; seen a settle on, its burn walls it off: the wish
    // closes no faster than the leader will be moving.
    let leader_at = Vector3::new(0.0, 300.0, 9000.0);
    let mut bench = wing_bench(leader_at, 70.0, None);
    let mut brain = wingman(Vector3::new(0.0, 0.0, -60.0));
    for k in 0..2 {
        bench.rows.velocities[1] = Vector3::new(0.0, 0.0, -100.0 + 30.0 / 60.0 * k as f32);
        bench.think(&mut brain, k as f64 / 60.0, 0, NEVER, 12);
    }
    let then = -100.0 + 30.0 / 60.0 + 30.0 * 1.0;
    assert!(brain.desired_velocity.z >= then - 1e-3, "{:?} against {then}", brain.desired_velocity);
}

#[test]
fn a_wingman_between_a_friend_ahead_and_one_closing_from_behind_keeps_off_the_nearer() {
    // A wingmate 40 m ahead flies with the wingman at 100 m/s; another 60 m astern closes on it at 40 m/s. Fleeing the
    // one astern would close on the one ahead: the nearer has the last word, in the brain's wish and in avoidance's.
    let at = Vector3::new(0.0, 300.0, 9000.0);
    let mut bench = wing_bench(at + Vector3::new(0.0, 0.0, -40.0), 40.0, Some(at + Vector3::new(0.0, 0.0, 60.0)));
    bench.rows.velocities[3] = Vector3::new(0.0, 0.0, -140.0);
    let mut brain = wingman(Vector3::new(0.0, 0.0, 40.0));
    bench.think(&mut brain, 0.0, 0, NEVER, 12);
    assert!(brain.desired_velocity.z >= -100.0 - 1e-3, "no closing on the one ahead: {:?}", brain.desired_velocity);
    let ship = pilot::Ship {
        position: bench.rows.positions[2],
        velocity: Vector3::new(0.0, 0.0, -100.0),
        radius: 8.0,
        a_retro: 30.0,
        rate_max_x: 1.5,
        rate_max_y: 1.5,
        a_rcs_x: 20.0,
        a_rcs_y: 20.0,
        tie_hash: 5,
    };
    for friends in [[1, 3], [3, 1]] {
        let kept = pilot::avoid_keeping_off(&bench.rows, &ship, &friends, &[], 0, &friends, Vector3::new(0.0, 0.0, -100.0));
        assert!(kept.v_des.z >= -100.0 - 1e-3, "friends {friends:?}: {:?}", kept.v_des);
    }
}

#[test]
fn a_joining_wingman_braking_off_a_wingmate_keeps_its_nose_on_the_wish() {
    // A wingmate 70 m ahead at 60 m/s, the wingman closing on it at 100 m/s, nose already on its wish, and its slot 300 m
    // to the side: the wish brakes and slides. Kept off the wingmate it holds its nose on the wish and brakes on the
    // retros instead of turning toward the change it asks for.
    let at = Vector3::new(0.0, 300.0, 9000.0);
    let mut bench = wing_bench(at + Vector3::new(0.0, 0.0, -1000.0), 1000.0, Some(at + Vector3::new(0.0, 0.0, -70.0)));
    bench.rows.velocities[3] = Vector3::new(0.0, 0.0, -60.0);
    let basis = Basis::from_axis_angle(Vector3::new(0.0, 1.0, 0.0), -std::f32::consts::FRAC_PI_4);
    bench.rows.bases[2] = basis;
    let mut brain = wingman(Vector3::new(300.0, 0.0, 1000.0));
    let out = bench.think(&mut brain, 0.0, 0, NEVER, 12);
    let wish = brain.desired_velocity;
    let change = wish - Vector3::new(0.0, 0.0, -100.0);
    assert!(change.z > 1.0 && change.x > change.z, "brakes and slides: {wish:?}");
    let rate = brain.ship.capability.rate_max;
    let nose = brain_maths::face(&basis, wish, rate, brain_maths::K_FACE);
    let turn = brain_maths::face(&basis, change, rate, brain_maths::K_FACE);
    assert!((turn - nose).length() > 0.1, "the two differ: {turn:?} {nose:?}");
    assert!((out.flight.rot - nose).length() < 1e-4, "{:?} against {nose:?}", out.flight.rot);
}
