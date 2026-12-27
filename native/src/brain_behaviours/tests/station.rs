// The brains at a big hull: the station is a contact in any crowd, a raid answers whoever fired at it first and
// aims at the station's weapon mounts, and a docking lane holds the hull the way the lane asks.
use super::*;
use crate::v3::{dot, normalized, sub};

#[test]
fn a_big_hull_near_is_a_contact_however_crowded_the_cut() {
    // The raider 300 m off the skin of a hull 10 km long, 4.5 km along it from the centre, with three friends nearer than
    // the hull's centre and a cut of the two nearest.
    let at = Vector3::new(350.0, 0.0, 4500.0);
    let ships = [
        (RAIDER, 1, at),
        (201, 1, at + Vector3::new(40.0, 0.0, 0.0)),
        (202, 1, at + Vector3::new(0.0, 60.0, 0.0)),
        (203, 1, at + Vector3::new(0.0, 0.0, 90.0)),
    ];
    let mut bench = Bench::new(rows_with(&ships, 5000.0, 0.0));
    let mut brain = raider_brain(&[KIND_IDLE]);
    bench.think(&mut brain, 1.0, 0, NEVER, 2);
    assert!(bench.scratch.contacts.contains(&0), "the hull is listed: {:?}", bench.scratch.contacts);
    assert!(bench.scratch.contacts.is_sorted(), "in row order: {:?}", bench.scratch.contacts);
    // Its centre is beyond the sensors' 5 km here and its skin 300 m off: still listed, with no cut at all.
    let far_end = Vector3::new(350.0, 0.0, 5200.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, far_end)], 5000.0, 0.0));
    bench.think(&mut brain, 1.0, 0, NEVER, 12);
    assert_eq!(bench.scratch.contacts, vec![0], "listed by its skin, not its centre");
    // Beyond the sight distance off the skin it is left to the ordinary scan (its centre here is 3 km off: listed);
    // from 6 km out along its axis neither rule lists it.
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, Vector3::new(0.0, 0.0, 11_000.0))], 5000.0, 0.0));
    bench.think(&mut brain, 1.0, 0, NEVER, 12);
    assert!(bench.scratch.contacts.is_empty(), "6 km off the bow is out of sight");
}

#[test]
fn a_raid_at_the_station_answers_whoever_fired_at_it_first() {
    // Two of the station's fighters: 300 the nearer, 301 the farther.
    let at = Vector3::new(600.0, 0.0, 0.0);
    let ships = [
        (RAIDER, 1, at),
        (300, 0, at + Vector3::new(400.0, 0.0, 0.0)),
        (301, 0, at + Vector3::new(0.0, 1500.0, 0.0)),
    ];
    let mut bench = Bench::new(rows_with(&ships, 500.0, 0.0));
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, 300, "unprovoked: the nearer fighter");
    // The farther one hit it a moment ago: it is answered first.
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 301, 9.5, 12);
    assert_eq!(brain.wanted_target_id, 301, "the one that fired at it");
    // The station's guns hit it: the station itself, though its fighters are in reach.
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, STATION, 9.5, 12);
    assert_eq!(brain.wanted_target_id, STATION, "the station that fired at it");
    // A hit long ago is forgotten.
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 100.0, STATION, 9.5, 12);
    assert_eq!(brain.wanted_target_id, 300, "an old hit no longer decides");
}

#[test]
fn away_from_any_big_hull_the_last_attacker_does_not_reorder_the_pick() {
    // The same two fighters with the station far out of sight: the pick is M5's, nearest first.
    let at = Vector3::new(0.0, 0.0, 20_000.0);
    let ships = [
        (RAIDER, 1, at),
        (300, 0, at + Vector3::new(400.0, 0.0, 0.0)),
        (301, 0, at + Vector3::new(0.0, 1500.0, 0.0)),
    ];
    let mut bench = Bench::new(rows_with(&ships, 500.0, 0.0));
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 301, 9.5, 12);
    assert_eq!(brain.wanted_target_id, 300);
}

fn aim_mount(brain: &Brain) -> i64 {
    brain
        .describe()
        .numbers
        .iter()
        .find(|(k, _)| *k == "aim_mount")
        .map_or(-1, |(_, v)| *v as i64)
}

#[test]
fn a_run_on_the_station_aims_at_its_weapon_mounts_first() {
    // The raider above the hull's top, nearer mount 4 (z = +200) than mount 2 (z = -300).
    let at = Vector3::new(0.0, 900.0, 150.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.0));
    let top = |z: f32| Vector3::new(0.0, 52.0, z);
    bench.field.sub_points = vec![
        SubPoint { row: 0, slot: 2, local: top(-300.0), target: 0 },
        SubPoint { row: 0, slot: 4, local: top(200.0), target: 0 },
    ];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, STATION, 9.5, 12);
    assert_eq!(brain.wanted_target_id, STATION);
    assert_eq!(aim_mount(&brain), 4, "the nearest working mount");
    // The wish closes on the mount, not on the hull's centre.
    let to_mount = normalized(sub(top(200.0), at));
    let wish = normalized(brain.desired_velocity);
    assert!(dot(wish, to_mount) > 0.99, "flying at the mount: {wish:?} against {to_mount:?}");
    // Nearer the other mount now, the run keeps the one it began on while that works.
    bench.rows.positions[1] = Vector3::new(0.0, 900.0, -280.0);
    bench.think(&mut brain, 10.1, STATION, 9.5, 12);
    assert_eq!(aim_mount(&brain), 4, "kept while it works");
    // Knocked out (gone from the points): the other mount.
    bench.field.sub_points.remove(1);
    bench.think(&mut brain, 10.2, STATION, 9.5, 12);
    assert_eq!(aim_mount(&brain), 2, "the next working mount");
    // None left: the nearest skin, straight below.
    bench.field.sub_points.clear();
    bench.think(&mut brain, 10.3, STATION, 9.5, 12);
    assert_eq!(aim_mount(&brain), -1);
    let wish = normalized(brain.desired_velocity);
    assert!(wish.y < -0.99, "at the skin below: {wish:?}");
}

#[test]
fn a_run_on_one_station_never_aims_at_the_guns_of_another() {
    // A second hull of the same side has the only gun, and the raider was sent at the first.
    let at = Vector3::new(0.0, 900.0, 150.0);
    let other = Vector3::new(0.0, 900.0, 60_000.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at), (300, 0, other)], 500.0, 0.0));
    bench.field.sub_points = vec![SubPoint { row: 2, slot: 4, local: Vector3::ZERO, target: 0 }];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, STATION, 9.5, 12);
    assert_eq!(brain.wanted_target_id, STATION);
    assert_eq!(aim_mount(&brain), -1, "no gun of its own: the nearest skin");
    assert!(normalized(brain.desired_velocity).y < -0.99, "at the skin below: {:?}", brain.desired_velocity);
}

#[test]
fn a_mount_on_the_turning_drum_is_led_with_its_skin_speed() {
    // A mount 50 m out on a hull spinning at 0.148 rad/s about +z moves at 7.4 m/s; the approach's wish carries it.
    let at = Vector3::new(0.0, 900.0, 0.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.148));
    bench.field.sub_points = vec![SubPoint { row: 0, slot: 1, local: Vector3::new(0.0, 50.0, 0.0), target: 0 }];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, STATION, 9.5, 12);
    // w x r = (0, 0, 0.148) x (0, 50, 0) = (-7.4, 0, 0).
    assert!((brain.desired_velocity.x + 7.4).abs() < 0.05, "the skin's speed in the wish: {:?}", brain.desired_velocity);
}

fn lane(points: &[[f64; 3]], holds: &[f64], faces: &[Vector3], spins: &[Vector3]) -> Route {
    Route {
        points: points.to_vec(),
        demos: vec![0; points.len()],
        holds: holds.to_vec(),
        cruise_mps: 40.0,
        precise: true,
        arrival_m: 15.0,
        faces: faces.to_vec(),
        spins: spins.to_vec(),
        ..Route::default()
    }
}

#[test]
fn a_ship_that_drifts_past_a_lanes_first_point_turns_its_nose_against_the_drift() {
    let at = Vector3::new(0.0, 0.0, 20_000.0);
    for (drift, turns) in [(0.0, false), (20.0, true)] {
        let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.0));
        bench.rows.velocities[1] = Vector3::new(drift, 0.0, -20.0);
        let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
        brain.ctx.route = Some(lane(&[[0.0, 0.0, 19_900.0]], &[0.0], &[Vector3::ZERO], &[Vector3::ZERO]));
        let out = bench.think(&mut brain, 1.0, 0, NEVER, 12);
        assert_eq!(out.flight.rot.y < -0.05, turns, "to the left of a point dead ahead, at a drift of {drift}: {:?}", out.flight.rot);
        assert!(brain.desired_velocity.z < -39.0, "still flown at: {:?}", brain.desired_velocity);
    }
}

#[test]
fn a_docking_lane_matches_the_tunnels_roll_on_its_way_in() {
    // Far from any hull, flying +z down a lane whose second leg asks for the drum's turn about +z.
    let at = Vector3::new(0.0, 0.0, 20_000.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.0));
    bench.rows.bases[1] = Basis::from_cols(Vector3::new(-1.0, 0.0, 0.0), Vector3::UP, Vector3::new(0.0, 0.0, -1.0));
    let spin = Vector3::new(0.0, 0.0, 0.148);
    let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ctx.route = Some(lane(
        &[[0.0, 0.0, 20_100.0], [0.0, 0.0, 21_000.0]],
        &[0.0, 0.0],
        &[Vector3::ZERO, Vector3::ZERO],
        &[Vector3::ZERO, spin],
    ));
    let out = bench.think(&mut brain, 1.0, 0, NEVER, 12);
    assert_eq!(out.flight.rot.z, 0.0, "no roll asked on the first leg");
    assert!(out.flight.main_left > 0.0, "it flies up the lane");
    // Past the first waypoint (within the lane's 15 m), the roll is the drum's about the nose, as a share of the roll rate.
    bench.rows.positions[1] = Vector3::new(0.0, 0.0, 20_095.0);
    let out = bench.think(&mut brain, 1.1, 0, NEVER, 12);
    let want = brain_maths::match_roll(&bench.rows.bases[1], spin, capability().rate_max);
    assert!(want.abs() > 0.05, "a roll worth commanding: {want}");
    assert_eq!(f64::from(out.flight.rot.z), f64::from(want as f32), "far from the drum: its rate alone");
    // The roll is about the nose: turned the other way round, the same drum asks the opposite roll.
    assert!((want.abs() - 0.148 / 2.0).abs() < 1e-6, "0.148 rad/s of a 2 rad/s roll rate: {want}");
}

#[test]
fn a_docking_lane_backs_a_freighter_in_and_holds_it_stern_to_the_bay() {
    // The lane runs +z to the hold point; the nose is kept on -z (away from the bay), so the way in is astern.
    let at = Vector3::new(0.0, 0.0, 20_000.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.0));
    let away = Vector3::new(0.0, 0.0, -1.0);
    let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ctx.route = Some(lane(&[[0.0, 0.0, 20_400.0]], &[30.0], &[away], &[Vector3::ZERO]));
    let out = bench.think(&mut brain, 1.0, 0, NEVER, 12);
    assert!(out.flight.retro_left > 0.0 && out.flight.main_left == 0.0, "astern on the retros: {:?}", out.flight);
    assert!(f64::from(length(out.flight.rot)) < 1e-6, "nose already away from the bay: {:?}", out.flight.rot);
    assert!(brain.desired_velocity.z > 0.0 && brain.desired_all_axes, "toward the bay on every thruster");
    // Nose toward the bay (not yet turned): it turns where it is and makes no way.
    bench.rows.bases[1] = Basis::from_cols(Vector3::new(-1.0, 0.0, 0.0), Vector3::UP, Vector3::new(0.0, 0.0, -1.0));
    let out = bench.think(&mut brain, 1.05, 0, NEVER, 12);
    assert!(f64::from(length(brain.desired_velocity)) < 1e-6, "no way made until it has turned: {:?}", brain.desired_velocity);
    assert!(f64::from(length(out.flight.rot)) > 0.5, "turning: {:?}", out.flight.rot);
    bench.rows.bases[1] = Basis::IDENTITY;
    // Close in it creeps: far slower than cruise 30 m short of a waypoint that holds.
    bench.rows.positions[1] = Vector3::new(0.0, 0.0, 20_370.0);
    bench.think(&mut brain, 1.1, 0, NEVER, 12);
    assert!(brain.desired_velocity.z < 20.0, "slowing into the hold: {:?}", brain.desired_velocity);
    // Arrived (inside 15 m): the brake, and the nose still held away from the bay when it has swung off.
    bench.rows.positions[1] = Vector3::new(0.0, 0.0, 20_392.0);
    let (s, c) = libm::sincosf(0.3);
    bench.rows.bases[1] = Basis::from_cols(Vector3::new(c, 0.0, -s), Vector3::UP, Vector3::new(s, 0.0, c));
    let out = bench.think(&mut brain, 1.2, 0, NEVER, 12);
    assert!(out.flight.brake, "holding");
    assert!(out.flight.rot.y.abs() > 0.05, "the hold turns the nose back: {:?}", out.flight.rot);
}

#[test]
fn a_docking_lanes_hold_in_the_drum_keeps_turning_with_it() {
    // Waiting in the void behind the doors: a hold that asks for the drum's turn is not the brake (which stops
    // the roll and leaves a wide hull askew in the doorway) but the roll, kept on its point by the thrusters.
    let at = Vector3::new(0.0, 0.0, 20_000.0);
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.0));
    let spin = Vector3::new(0.0, 0.0, 0.148);
    let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ctx.route = Some(lane(&[[0.0, 0.0, 20_000.0]], &[600.0], &[Vector3::ZERO], &[spin]));
    let out = bench.think(&mut brain, 1.0, 0, NEVER, 12);
    assert!(!out.flight.brake, "no brake while it waits: {:?}", out.flight);
    let want = brain_maths::match_roll(&bench.rows.bases[1], spin, capability().rate_max);
    assert!(want.abs() > 0.05, "a roll worth commanding: {want}");
    assert_eq!(f64::from(out.flight.rot.z), f64::from(want as f32), "turning with the drum");
    assert!(f64::from(length(brain.desired_velocity)) < 1e-3, "on its point, it stays: {:?}", brain.desired_velocity);
    // Drifted 10 m off its point: pulled gently back.
    bench.rows.positions[1] = Vector3::new(10.0, 0.0, 20_000.0);
    let out = bench.think(&mut brain, 1.1, 0, NEVER, 12);
    assert!(!out.flight.brake);
    let back = brain.desired_velocity;
    assert!(back.x < -0.5 && f64::from(length(back)) <= 2.0 + 1e-4, "back toward its point, slowly: {back:?}");
}

#[test]
fn a_docking_lanes_turn_squares_the_hull_to_an_opening_turned_in_the_drum() {
    // Holding by the turning station: the roll matches the drum's turn and brings the hull's top to the drum's up turned
    // by the lane's `rolls` about the spin (an opening turned 45 degrees in its drum); with no turn, to the drum's own up.
    let at = Vector3::new(0.0, 0.0, 560.0);
    let spin = Vector3::new(0.0, 0.0, 0.148);
    let mut rolls = Vec::new();
    for turn in [0.0_f32, core::f32::consts::FRAC_PI_4] {
        let mut bench = Bench::new(rows_with(&[(RAIDER, 1, at)], 500.0, 0.148));
        let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
        let mut route = lane(&[[0.0, 0.0, 560.0]], &[600.0], &[Vector3::ZERO], &[spin]);
        route.rolls = vec![turn];
        brain.ctx.route = Some(route);
        let out = bench.think(&mut brain, 1.0, 0, NEVER, 12);
        let basis = &bench.rows.bases[1];
        let up = crate::v3::rotated(Vector3::UP, normalized(spin), turn);
        let want = (brain_maths::match_roll(basis, spin, capability().rate_max)
            + brain_maths::align_roll(basis, up, capability().rate_max, brain_maths::K_FACE))
        .clamp(-1.0, 1.0);
        assert_eq!(f64::from(out.flight.rot.z), f64::from(want as f32), "turn {turn}: square to the turned up");
        rolls.push(out.flight.rot.z);
    }
    assert!((rolls[1] - rolls[0]).abs() > 0.05, "the turn changes the roll: {rolls:?}");
}

// A raider over the station's top with two of its guns at 300 m and 200 m along it, and what it aims at.
fn raider_over_guns(held_by_second: i64) -> (Bench, Brain) {
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, Vector3::new(0.0, 900.0, 150.0))], 500.0, 0.0));
    let gun = |slot: u32, z: f32, target: i64| SubPoint { row: 0, slot, local: Vector3::new(0.0, 52.0, z), target };
    bench.field.sub_points = vec![gun(2, -300.0, held_by_second), gun(4, 200.0, 0)];
    (bench, raider_brain(&[KIND_ATTACK, KIND_IDLE]))
}

#[test]
fn a_raider_with_nobody_to_fight_takes_a_hostile_station() {
    // 3 km over it: past the 2 km a hull is a contact at, within the sensors' reach.
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, Vector3::new(0.0, 3000.0, 0.0))], 500.0, 0.0));
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, STATION);
    // Out of its sensors' reach, or no enemy: left alone.
    let mut far = Bench::new(rows_with(&[(RAIDER, 1, Vector3::new(0.0, 6000.0, 0.0))], 500.0, 0.0));
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    far.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_ne!(brain.wanted_target_id, STATION);
    let mut own = rows_with(&[(RAIDER, 1, Vector3::new(0.0, 3000.0, 0.0))], 500.0, 0.0);
    own.faction_ix[0] = 1;
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    Bench::new(own).think(&mut brain, 10.0, 0, NEVER, 12);
    assert_ne!(brain.wanted_target_id, STATION);
}

#[test]
fn a_ship_in_reach_comes_before_the_station() {
    let at = Vector3::new(0.0, 1200.0, 0.0);
    let ships = [(RAIDER, 1, at), (300, 0, at + Vector3::new(0.0, 3500.0, 0.0))];
    let mut bench = Bench::new(rows_with(&ships, 500.0, 0.0));
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, 300, "though the station is far nearer");
}

#[test]
fn a_raider_the_grid_has_hit_goes_for_a_gun_that_holds_it() {
    let (mut bench, mut brain) = raider_over_guns(RAIDER);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(aim_mount(&brain), 4, "not hit: the nearest gun");
    bench.think(&mut brain, 10.1, STATION, 10.0, 12);
    assert_eq!(aim_mount(&brain), 2, "hit: the one that holds it");
    // It stays on that one though it turns to somebody else and the other takes the raider.
    bench.field.sub_points[0].target = 0;
    bench.field.sub_points[1].target = RAIDER;
    bench.think(&mut brain, 10.2, STATION, 10.0, 12);
    assert_eq!(aim_mount(&brain), 2);
    bench.field.sub_points.remove(0);
    bench.think(&mut brain, 10.3, STATION, 10.0, 12);
    assert_eq!(aim_mount(&brain), 4, "until it is out");
    let (mut bench, mut brain) = raider_over_guns(0);
    bench.think(&mut brain, 10.0, STATION, 9.5, 12);
    assert_eq!(aim_mount(&brain), 4, "with none that holds it, the nearest");
}
