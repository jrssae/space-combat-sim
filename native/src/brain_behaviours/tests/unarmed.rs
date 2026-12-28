// An enemy's ships without a gun: no pilot takes one for a target by itself, near or far; one it was sent at it does, and raiders
// and peoples that hunt go after them. With nobody else about the fight is over.
use super::*;
use crate::rows::ROLE_CIVILIAN;

const UNARMED: i64 = 500;
const ARMED: i64 = 600;
const HERE: Vector3 = Vector3::new(0.0, 20_000.0, 0.0);
const PILOT: &[u8] = &[KIND_RAM, KIND_RETREAT, KIND_EVADE, KIND_ATTACK, KIND_GUARD, KIND_FORMATION, KIND_FOLLOW_PATH, KIND_IDLE];

// A pilot far from any station with an enemy's freighter without a gun 900 m ahead of it, one with guns `armed_m` off it, and `friends`
// beside it (each so far to its right, m).
fn beside_with(armed_m: Option<f32>, friends: &[(i64, f32)]) -> Bench {
    let mut ships = vec![(RAIDER, 1, HERE), (UNARMED, 0, HERE + Vector3::new(0.0, 0.0, -900.0))];
    if let Some(m) = armed_m {
        ships.push((ARMED, 0, HERE + Vector3::new(0.0, 0.0, -m)));
    }
    ships.extend(friends.iter().map(|&(id, x)| (id, 1, HERE + Vector3::new(x, 0.0, 0.0))));
    let mut rows = rows_with(&ships, 300.0, 0.0);
    for r in 0..rows.ids.len() {
        if ![UNARMED, ARMED].contains(&rows.ids[r]) {
            continue;
        }
        rows.roles[r] = ROLE_CIVILIAN;
        rows.radii[r] = 30.0;
    }
    rows.prey.harmless = Arc::new([UNARMED].into());
    Bench::new(rows)
}

fn beside(armed_m: Option<f32>) -> Bench {
    beside_with(armed_m, &[])
}

fn patrol() -> Option<Route> {
    Some(Route { points: vec![[0.0, 20_000.0, 9000.0]], demos: vec![0], holds: vec![0.0], cruise_mps: 80.0, yield_to_attack: true, ..Route::default() })
}

fn flown(brain: &Brain) -> u8 {
    brain.behaviours[brain.current as usize]
}

#[test]
fn a_pilot_goes_past_an_unarmed_freighter_for_an_armed_one() {
    let mut bench = beside(Some(2500.0));
    let mut brain = raider_brain(PILOT);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_ATTACK, ARMED));
    bench.rows.prey.harmless = Arc::default();
    let mut brain = raider_brain(PILOT);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, UNARMED, "with a gun the nearer is the target");
}

#[test]
fn raiders_and_peoples_that_hunt_go_after_it() {
    let mut bench = beside(Some(2500.0));
    bench.rows.prey.hunters = vec![false, true];
    let mut brain = raider_brain(PILOT);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, UNARMED);
    bench.rows.prey.hunters = vec![true, false];
    let mut brain = raider_brain(PILOT);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ARMED, "its own people's doing, not the freighter's");
}

#[test]
fn with_only_unarmed_enemies_left_it_flies_its_patrol_guards_its_post_or_forms_up() {
    for hull_fraction in [1.0, 0.1] {
        let mut bench = beside(None);
        bench.hull_fraction = hull_fraction;
        let mut brain = raider_brain(PILOT);
        brain.retreat.retune(&Profile { retreat_below: 0.3, ..brain.profile });
        brain.ram.retune(&Temperament::new(0.5, 1.0));
        brain.ctx.route = patrol();
        for k in 0..200 {
            let out = bench.think(&mut brain, 10.0 + 0.25 * f64::from(k), 0, NEVER, 12);
            assert!(!out.fire);
            assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_FOLLOW_PATH, TARGET_NONE), "think {k} at hull {hull_fraction}");
        }
        let mut brain = raider_brain(PILOT);
        brain.ctx.guard_post = Some([0.0, 20_000.0, 500.0]);
        bench.think(&mut brain, 10.0, 0, NEVER, 12);
        assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_GUARD, TARGET_NONE));
    }
}

#[test]
fn a_ship_in_its_slot_holds_its_fire_at_one() {
    for (armed, shoots_at) in [(None, 0), (Some(1000.0), ARMED)] {
        let mut bench = beside_with(armed, &[(LEADER, 60.0)]);
        let slotted = wingman(Vector3::new(-60.0, 0.0, 0.0));
        let mut brain = raider_brain(&[KIND_ATTACK, KIND_FORMATION, KIND_IDLE]);
        brain.ctx = slotted.ctx;
        bench.think(&mut brain, 10.0, 0, NEVER, 12);
        assert_eq!((flown(&brain), brain.formation.target_id().max(0)), (KIND_FORMATION, shoots_at));
    }
}

#[test]
fn one_it_was_sent_at_it_attacks_by_order_or_as_its_objective() {
    let mut bench = beside(Some(2500.0));
    let mut brain = raider_brain(PILOT);
    brain.ctx.order = ORDER_ATTACK_MY_TARGET;
    brain.ctx.leader_target_id = UNARMED;
    brain.ctx.route = patrol();
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_ATTACK, UNARMED));
    // Selected by the leader is not ordered.
    brain.ctx.order = ORDER_ENGAGE_AT_WILL;
    bench.think(&mut brain, 20.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ARMED);

    let mut bench = beside(None);
    let mut names = crate::rows::NameTable::default();
    let freighter = names.intern("freighter");
    bench.rows.names = Some(Arc::new(names));
    bench.rows.name_ids[2] = freighter;
    let mut brain = raider_brain(PILOT);
    brain.ctx.objective_key = "freighter".to_string();
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_ATTACK, UNARMED));
}

#[test]
fn it_never_hides_an_armed_enemy_from_a_pilot_in_a_crowd() {
    // The pilot sees its two nearest, and the nearest it may fight: not the freighter that is nearer.
    let mut bench = beside_with(Some(2500.0), &[(LEADER, 200.0), (MATE, -200.0)]);
    let mut brain = raider_brain(PILOT);
    bench.think(&mut brain, 10.0, 0, NEVER, 2);
    assert_eq!(brain.wanted_target_id, ARMED);
}

#[test]
fn a_civilian_still_runs_from_one_and_never_turns_on_it() {
    let mut bench = beside(None);
    bench.rows.roles[1] = ROLE_CIVILIAN;
    let mut brain = raider_brain(&[KIND_RETREAT, KIND_ATTACK, KIND_IDLE]);
    brain.retreat.retreat_within_m = 2000.0;
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!((flown(&brain), brain.wanted_target_id), (KIND_RETREAT, TARGET_NONE));
    assert!(brain.desired_velocity.z > 0.0, "away from it: {:?}", brain.desired_velocity);
}
