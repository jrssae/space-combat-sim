// A carrier's wings: the carrier leads, distances count from its hull, and an order is flown from any range.
use super::*;

// The carrier's hull: 100 m across and 1,600 m long.
const HALF_Z: f64 = 800.0;

fn carrier_wingman(order: u8, slot: Vector3) -> Brain {
    let mut brain = raider_brain(&[KIND_FORMATION, KIND_ATTACK, KIND_IDLE]);
    brain.ctx.order = order;
    brain.ctx.leader_id = STATION;
    brain.ctx.has_slot = true;
    brain.ctx.slot_offset = slot;
    brain.ctx.carrier_wing = true;
    brain.ctx.engage_radius_m = 2000.0;
    brain
}

// The carrier is on the pilot's side; an enemy stands at each of `enemies`.
fn bench_at(at: Vector3, enemies: &[Vector3]) -> Bench {
    let mut ships = vec![(RAIDER, 1, at)];
    for (k, &e) in enemies.iter().enumerate() {
        ships.push((500 + k as i64, 0, e));
    }
    let mut rows = rows_with(&ships, HALF_Z, 0.0);
    rows.faction_ix[0] = 1;
    Bench::new(rows)
}

// The behavior a brain flies.
fn flown(brain: &Brain) -> u8 {
    brain.behaviours[brain.current as usize]
}

#[test]
fn the_carrier_leads_from_beyond_sensor_range() {
    let slot = Vector3::new(300.0, 0.0, 0.0);
    let mut bench = bench_at(Vector3::new(12_000.0, 0.0, 0.0), &[]);
    let mut brain = carrier_wingman(ORDER_FORM_ON_ME, slot);
    bench.think(&mut brain, 1.0, 0, NEVER, 16);
    assert_eq!(flown(&brain), KIND_FORMATION);
    assert!((brain.formation.slot_error_m - 11_700.0).abs() < 1.0, "it flies to its place beside the hull");
    let mut lone = carrier_wingman(ORDER_FORM_ON_ME, slot);
    lone.ctx.carrier_wing = false;
    bench.think(&mut lone, 1.0, 0, NEVER, 16);
    assert_ne!(flown(&lone), KIND_FORMATION, "any other wing needs its leader in sight or its link");
}

#[test]
fn a_defended_carrier_is_measured_from_its_hull() {
    // 2,700 m ahead of the center is 1,900 m off the bow: inside the 2 km the ship is defended to.
    let near_bow = Vector3::new(0.0, 0.0, -2700.0);
    let off_side = Vector3::new(2700.0, 0.0, 0.0);
    for (enemy, fought, what) in [(near_bow, true, "1.9 km off the bow"), (off_side, false, "2.65 km off the side")] {
        let mut bench = bench_at(Vector3::new(300.0, 0.0, 0.0), &[enemy]);
        let mut brain = carrier_wingman(ORDER_COVER_ME, Vector3::new(300.0, 0.0, 0.0));
        bench.think(&mut brain, 1.0, 0, NEVER, 16);
        assert_eq!(flown(&brain) == KIND_ATTACK, fought, "{what}");
        assert_eq!(brain.wanted_target_id == 500, fought, "{what}");
    }
}

#[test]
fn a_defender_turns_back_at_the_leash_from_the_hull() {
    // The enemy is 1.5 km off the bow and its pursuer beyond it: 2.9 km, then 3.1 km from the bow.
    for (off_bow, fights) in [(2900.0, true), (3100.0, false)] {
        let at = Vector3::new(0.0, 0.0, -(HALF_Z as f32) - off_bow);
        let mut bench = bench_at(at, &[Vector3::new(0.0, 0.0, -2300.0)]);
        let mut brain = carrier_wingman(ORDER_COVER_ME, Vector3::new(300.0, 0.0, 0.0));
        bench.think(&mut brain, 1.0, 0, NEVER, 16);
        assert_eq!(flown(&brain) == KIND_ATTACK, fights, "{off_bow} m off the bow");
    }
}

#[test]
fn a_wing_sent_at_a_target_flies_to_it_from_any_range() {
    let mut bench = bench_at(Vector3::new(300.0, 0.0, 0.0), &[Vector3::new(14_000.0, 0.0, 0.0), Vector3::new(1500.0, 0.0, 0.0)]);
    let mut brain = carrier_wingman(ORDER_ATTACK_MY_TARGET, Vector3::ZERO);
    brain.ctx.has_slot = false;
    brain.ctx.leader_id = RAIDER;
    brain.ctx.leader_target_id = 500;
    bench.think(&mut brain, 1.0, 0, NEVER, 16);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_ATTACK, 500), "past the nearer enemy it was not sent at");
    // A friend is never flown at, whoever names it.
    brain.ctx.leader_target_id = STATION;
    bench.think(&mut brain, 5.0, 0, NEVER, 16);
    assert_ne!(flown(&brain), KIND_ATTACK);
}

#[test]
fn a_fighter_on_its_way_out_of_a_bay_flies_that_before_it_goes_for_a_far_target() {
    let mut bench = bench_at(Vector3::new(300.0, 0.0, 0.0), &[Vector3::new(14_000.0, 0.0, 0.0)]);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ctx.order = ORDER_ATTACK_MY_TARGET;
    brain.ctx.leader_id = RAIDER;
    brain.ctx.leader_target_id = 500;
    brain.ctx.route = Some(Route { points: vec![[1200.0, 0.0, 0.0]], demos: vec![0], holds: vec![0.0], cruise_mps: 90.0, ..Route::default() });
    bench.think(&mut brain, 1.0, 0, NEVER, 16);
    assert_eq!(flown(&brain), KIND_FOLLOW_PATH);
    brain.ctx.route = None;
    bench.think(&mut brain, 5.0, 0, NEVER, 16);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_ATTACK, 500));
}

// The velocity a wingman at rest in its place asks for, its carrier turning at `spin` rad/s about its up.
fn wish_in_a_turn(spin: f32) -> Vector3 {
    let slot = Vector3::new(400.0, 0.0, 0.0);
    let mut bench = bench_at(slot, &[]);
    bench.rows.angular[0] = Vector3::new(0.0, spin, 0.0);
    let mut brain = carrier_wingman(ORDER_FORM_ON_ME, slot);
    bench.think(&mut brain, 1.0, 0, NEVER, 16);
    brain.desired_velocity
}

#[test]
fn a_place_beside_the_hull_turns_with_it() {
    // Turning to port (about +y) the starboard side swings forward, a carrier at rest too.
    let still = wish_in_a_turn(0.0);
    let turning = wish_in_a_turn(0.02);
    assert!(still.length() < 0.5, "at rest in its place: {still:?}");
    assert!(turning.z < -7.0 && turning.z > -11.0, "0.02 rad/s at 400 m is 8 m/s ahead, and some to catch up: {turning:?}");
}

// What a pilot on an attack flies with a friend at rest 120 m ahead of it, between it and its enemy.
fn flown_at_a_friend(carrier_wing: bool) -> brain_maths::FlightCmd {
    let at = Vector3::new(5000.0, 0.0, 0.0);
    let friend = Vector3::new(5010.0, 0.0, -120.0);
    let mut rows = rows_with(&[(RAIDER, 1, at), (MATE, 1, friend), (500, 0, Vector3::new(5000.0, 0.0, -3500.0))], HALF_Z, 0.0);
    rows.faction_ix[0] = 1;
    rows.velocities[1] = Vector3::new(0.0, 0.0, -90.0);
    let mut bench = Bench::new(rows);
    let mut brain = carrier_wingman(ORDER_ENGAGE_AT_WILL, Vector3::ZERO);
    brain.ctx.has_slot = false;
    brain.ctx.carrier_wing = carrier_wing;
    let out = bench.think(&mut brain, 1.0, 0, NEVER, 16);
    assert_eq!(flown(&brain), KIND_ATTACK);
    out.flight
}

#[test]
fn a_fighter_on_an_attack_keeps_off_its_friends() {
    let (with, without) = (flown_at_a_friend(true), flown_at_a_friend(false));
    assert!(with.retro_left > 0.5, "it brakes off the friend in its way: {with:?}");
    assert!(without.retro_left == 0.0, "any other pilot only dodges it: {without:?}");
}

// A pilot of a carrier's wing at will, with no leader of its own, kept within `out_m` of the hull and back within `back_m`.
fn kept_near(order: u8, out_m: f64, back_m: f64) -> Brain {
    let mut brain = carrier_wingman(order, Vector3::ZERO);
    brain.ctx.leader_id = 0;
    brain.ctx.has_slot = false;
    brain.ctx.reach = Reach { ship_id: STATION, out_m, back_m, place: Vector3::new(300.0, 0.0, 0.0) };
    brain
}

// A point `m` meters off the bow.
fn off_bow(m: f32) -> Vector3 {
    Vector3::new(0.0, 0.0, -(HALF_Z as f32) - m)
}

#[test]
fn a_fighter_past_its_reach_breaks_off_and_fights_again_once_back() {
    let mut brain = kept_near(ORDER_ENGAGE_AT_WILL, 4000.0, 3500.0);
    let enemy = off_bow(3400.0);
    let mut now_s = 0.0;
    for (at_m, fights) in [(3900.0, true), (4100.0, false), (3900.0, false), (3600.0, false), (3450.0, true), (3900.0, true)] {
        now_s += 1.0;
        let mut bench = bench_at(off_bow(at_m), &[enemy]);
        bench.think(&mut brain, now_s, 0, NEVER, 16);
        let doing = if fights { KIND_ATTACK } else { KIND_FORMATION };
        assert_eq!(flown(&brain), doing, "{at_m} m off the bow");
        if !fights {
            assert!(brain.desired_velocity.z > 50.0, "{at_m} m off the bow it heads home: {:?}", brain.desired_velocity);
        }
    }
}

#[test]
fn a_fighter_goes_for_nothing_beyond_its_reach() {
    let place = Vector3::new(300.0, 0.0, 0.0);
    let mut brain = kept_near(ORDER_ENGAGE_AT_WILL, 4000.0, 3500.0);
    let mut now_s = 0.0;
    // Picked inside the margin, kept up to the limit, dropped past it, and not picked again at the edge.
    for (enemy_m, fights) in [(3700.0, false), (3400.0, true), (3900.0, true), (4100.0, false), (3900.0, false), (3400.0, true)] {
        now_s += 1.0;
        let mut bench = bench_at(place, &[off_bow(enemy_m)]);
        bench.think(&mut brain, now_s, 0, NEVER, 16);
        assert_eq!(flown(&brain) == KIND_ATTACK, fights, "an enemy {enemy_m} m off the bow");
        if !fights {
            assert_eq!(flown(&brain), KIND_FORMATION, "it waits in its place");
            assert!(brain.formation.slot_error_m < 1.0);
        }
    }
}

#[test]
fn a_fighter_sent_at_a_target_has_its_own_limit() {
    let mut brain = kept_near(ORDER_ATTACK_MY_TARGET, 10_000.0, 9500.0);
    brain.ctx.leader_target_id = 500;
    let enemy = off_bow(9900.0);
    let mut now_s = 0.0;
    for (at_m, fights) in [(1000.0, true), (9800.0, true), (10_100.0, false), (9800.0, false), (9400.0, true)] {
        now_s += 1.0;
        let mut bench = bench_at(off_bow(at_m), &[enemy]);
        bench.think(&mut brain, now_s, 0, NEVER, 16);
        assert_eq!(flown(&brain) == KIND_ATTACK, fights, "{at_m} m off the bow");
    }
}

#[test]
fn a_lost_or_dark_carrier_sets_no_limit() {
    let enemy = off_bow(7000.0);
    for (flags, limited) in [(0, true), (FLAG_HULK, false), (FLAG_DISABLED, false)] {
        let mut bench = bench_at(off_bow(6000.0), &[enemy]);
        bench.rows.flags[0] |= flags;
        let mut brain = kept_near(ORDER_ENGAGE_AT_WILL, 4000.0, 3500.0);
        bench.think(&mut brain, 1.0, 0, NEVER, 16);
        assert_eq!(flown(&brain) == KIND_ATTACK, !limited, "flags {flags}");
    }
    let mut bench = bench_at(off_bow(6000.0), &[enemy]);
    let mut brain = kept_near(ORDER_ENGAGE_AT_WILL, 4000.0, 3500.0);
    brain.ctx.reach.ship_id = 999; // out of play
    bench.think(&mut brain, 1.0, 0, NEVER, 16);
    assert_eq!(flown(&brain), KIND_ATTACK);
}

#[test]
fn an_evasion_past_the_reach_heads_home() {
    // The enemy sits behind on its tail, its nose on the pilot.
    let mut toward_home = Vec::new();
    for out_m in [0.0, 4000.0] {
        let at = off_bow(4500.0);
        let mut bench = bench_at(at, &[off_bow(4000.0)]);
        bench.rows.velocities[1] = Vector3::new(0.0, 0.0, -200.0);
        let mut brain = raider_brain(&[KIND_EVADE, KIND_FORMATION, KIND_ATTACK, KIND_IDLE]);
        brain.ctx = kept_near(ORDER_ENGAGE_AT_WILL, out_m, 0.875 * out_m).ctx;
        bench.think(&mut brain, 1.0, 500, 1.0, 16);
        bench.think(&mut brain, 1.1, 500, 1.0, 16);
        assert_eq!(flown(&brain), KIND_EVADE);
        toward_home.push(brain.desired_velocity.z);
    }
    assert!(toward_home[0] < 0.0 && toward_home[1] > 100.0, "{toward_home:?}");
}

// Flies a fighter at rest at `at` beside the carrier for `seconds` as the hull turns about `axis`, up to `rate` rad/s as a big hull
// gathers way, its thrusters alone, its nose where it is. Returns the least room it had to the hull's skin and where it ends.
fn beside_a_swinging_hull(at: Vector3, axis: Vector3, rate: f32, seconds: f64) -> (f64, Vector3) {
    let cap = Capability { a_main: 15.0, a_retro: 15.0, a_rcs_x: 15.0, a_rcs_y: 15.0, ..capability() };
    let mut bench = bench_at(at, &[]);
    let mut brain = carrier_wingman(ORDER_FORM_ON_ME, at);
    brain.ship.capability = cap;
    let dt = 1.0_f32 / 60.0;
    let (mut spin, mut least) = (0.0_f32, f64::INFINITY);
    for t in 0..(seconds * 60.0) as i64 {
        spin = (spin + 0.44 * dt).min(rate);
        bench.rows.bases[0] = Basis::from_axis_angle(axis, spin * dt) * bench.rows.bases[0];
        bench.rows.angular[0] = axis * spin;
        let cmd = bench.think(&mut brain, t as f64 / 60.0, 0, NEVER, 16).flight;
        let along = (cmd.retro_left - cmd.main_left) as f32;
        let push = Vector3::new(cmd.strafe_x, cmd.strafe_y, along) * 15.0;
        bench.rows.velocities[1] += push * dt;
        let to = bench.rows.positions[1] + bench.rows.velocities[1] * dt;
        move_row(&mut bench, 1, to);
        least = least.min(surface::nearest_of_row(&bench.rows, 0, to).unwrap().1);
    }
    (least, bench.rows.positions[1])
}

#[test]
fn a_fighter_flies_clear_of_a_hull_that_swings_toward_it() {
    let beside = Vector3::new(450.0, 150.0, 0.0);
    for axis in [Vector3::UP, -Vector3::UP] {
        let (least, _) = beside_a_swinging_hull(beside, axis, 0.53, 12.0);
        assert!(least > 40.0, "yawing about {axis:?} the hull came within {least:.0} m");
    }
    // Above, a place lies just outside the circle the bow makes.
    let above = Vector3::new(0.0, 720.0, -400.0);
    for axis in [Vector3::RIGHT, -Vector3::RIGHT] {
        let (least, _) = beside_a_swinging_hull(above, axis, 0.53, 12.0);
        assert!(least > 40.0, "pitching about {axis:?} the hull came within {least:.0} m");
    }
}

#[test]
fn a_fighter_follows_its_place_round_in_a_slow_turn() {
    let (least, end) = beside_a_swinging_hull(Vector3::new(450.0, 0.0, 0.0), Vector3::UP, 0.02, 30.0);
    assert!(least > 380.0, "{least:.0} m off the skin");
    assert!(end.z < -150.0, "it went round with the hull: {end:?}");
}

#[test]
fn a_fighter_out_of_the_hulls_reach_stays_where_it_is_until_the_turn_slows() {
    let at = Vector3::new(1000.0, 0.0, 0.0);
    let (_, end) = beside_a_swinging_hull(at, Vector3::UP, 0.53, 10.0);
    assert!((end - at).length() < 30.0, "it neither flees nor chases its place: {end:?}");
}
