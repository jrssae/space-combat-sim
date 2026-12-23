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
