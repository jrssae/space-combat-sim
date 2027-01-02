// Emitters that fire in turn, a beam on a turret, and a gun its captain keeps.
use super::*;

const ENEMY: (i64, Vector3, f64, u8, u32, u32) = (2, Vector3::new(0.0, 0.0, -3000.0), 100.0, KIND_CAPITAL, 1, LIVE);

// Four of a sustained weapon without a charge, 5 s on every 20 s, in one group with 5 s between them.
fn four_in_turn() -> Run {
    let spec = BeamSpec { on_s: 5.0, cycle_s: 20.0, charge_s: 0.0, ..sustained() };
    let mut run = Run::new(rows_of(&[SHOOTER, ENEMY], None), spec);
    run.beams[0].turn = Some(Turn { group: 1, gap_s: 5.0, since_s: f64::INFINITY });
    run.beams = vec![run.beams[0].clone(); 4];
    run.owner_of = vec![0; 4];
    run
}

fn on_now(draws: &[BeamDraw]) -> Vec<u32> {
    draws.iter().filter(|d| d.phase == FIRING).map(|d| d.beam).collect()
}

#[test]
fn beams_that_take_turns_burn_one_at_a_time_and_all_come_round() {
    let mut run = four_in_turn();
    let mut burned = [0; 4];
    let mut dark = 0;
    for tick in 0..2700 {
        let on = on_now(&run.steps(1).1);
        assert!(on.len() <= 2, "a beam hands over to the next within a tick or two");
        dark += i32::from(on.is_empty() && tick > 120);
        for beam in on {
            burned[beam as usize] += 1;
        }
    }
    assert!(burned.iter().all(|&b| b >= 2 * 299), "each burned its full time at least twice in 45 s: {burned:?}");
    assert!(dark < 30, "with four of them there is always one on: {dark} dark ticks");
}

#[test]
fn another_group_takes_no_notice() {
    let mut run = four_in_turn();
    run.beams[1].turn = Some(Turn { group: 2, gap_s: 5.0, since_s: f64::INFINITY });
    run.steps(70);
    assert_eq!(on_now(&run.steps(1).1), vec![0, 1]);
}

#[test]
fn a_kept_gun_does_not_charge_and_stops_charging() {
    let mut run = Run::new(rows_of(&[SHOOTER, ENEMY], None), pulsed());
    run.beams[0].kept = true;
    assert!(run.steps(60).1.is_empty());
    run.beams[0].kept = false;
    assert_eq!(run.steps(10).0.len(), 0, "it charges");
    run.beams[0].kept = true;
    assert!(run.steps(60).0.is_empty());
    assert_eq!(run.beams[0].phase, READY);
}

// A turret's beam at the origin, its barrel pointing `off_deg` beside the target ahead; up or not.
fn on_turret(off_deg: f64, up: bool) -> Run {
    let mut run = Run::new(rows_of(&[SHOOTER, ENEMY], None), pulsed());
    let (s, c) = libm::sincos(off_deg.to_radians());
    run.beams[0].ride = Some(Ride { turret: 0, over_cos: 1.0, up, way: v(s as f32, 0.0, -c as f32) });
    run
}

#[test]
fn a_turrets_beam_fires_only_from_a_raised_turret_that_points_at_its_target() {
    assert_eq!(on_turret(0.1, true).steps(60).0.len(), 1);
    assert!(on_turret(0.1, false).steps(60).0.is_empty(), "folded");
    let mut away = on_turret(30.0, true);
    assert!(away.steps(60).0.is_empty(), "it waits for the turret");
    assert_eq!(away.beams[0].target, 2, "which it tells what it wants");
}

#[test]
fn a_turrets_beam_takes_nothing_straight_overhead() {
    let mut run = on_turret(0.0, true);
    if let Some(ride) = run.beams[0].ride.as_mut() {
        ride.over_cos = libm::cos(20f64.to_radians());
    }
    run.steps(20);
    assert_eq!(run.beams[0].target, 0);
}

// How long the trigger is to be held to set the gun off, and that in ticks.
const HOLD_S: f64 = 0.5;
const HOLD_TICKS: usize = 30;

// A gun that hits the whole hull, on its pilot's trigger.
fn on_the_trigger() -> Run {
    let mut run = Run::new(rows_of(&[SHOOTER, ENEMY], None), pulsed());
    run.beams[0].whole = true;
    run.beams[0].hold.need_s = HOLD_S;
    run.beams[0].trigger = OnTrigger::in_mode(5).map(|t| OnTrigger { target: 2, ..t });
    run
}

#[test]
fn a_tap_does_nothing_and_a_hold_sets_the_gun_off() {
    let mut run = on_the_trigger();
    assert!(run.steps(120).1.is_empty(), "nobody holds it");
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS / 2);
    assert!((run.beams[0].hold.share() - 0.5).abs() < 1e-6, "half held");
    run.beams[0].switch(false);
    assert!(run.steps(60).1.is_empty(), "let go too early");
    assert_eq!((run.beams[0].phase, run.beams[0].hold.share()), (READY, 0.0), "and the next press starts from nothing");
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS - 1);
    assert_eq!(run.beams[0].phase, READY);
    run.steps(1);
    assert_eq!(run.beams[0].phase, CHARGING);
}

#[test]
fn a_gun_set_off_charges_and_fires_though_its_pilot_lets_go() {
    let mut run = on_the_trigger();
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS);
    run.beams[0].switch(false);
    let hits = run.steps(60).0;
    assert_eq!((hits.len(), hits[0].damage), (1, pulsed().damage), "one shot, all of its damage");
    assert_eq!(run.beams[0].phase, COOLING);
}

#[test]
fn after_its_shot_a_trigger_still_held_starts_nothing() {
    let mut run = on_the_trigger();
    let cycle = (pulsed().cycle_s * 60.0) as usize;
    run.beams[0].switch(true);
    assert_eq!(run.steps(HOLD_TICKS + 60).0.len(), 1);
    run.beams[0].works = false; // no power for a while, the pilot's finger still down
    for _ in 0..60 {
        run.beams[0].switch(true);
        run.steps(1);
    }
    run.beams[0].works = true;
    for _ in 0..2 * cycle {
        run.beams[0].switch(true);
        assert!(run.steps(1).0.is_empty());
    }
    assert_eq!(run.beams[0].phase, READY);
    run.beams[0].switch(false);
    run.beams[0].switch(true);
    assert_eq!(run.steps(HOLD_TICKS + 60).0.len(), 1, "a new press does");
}

#[test]
fn a_press_made_before_the_gun_is_ready_again_sets_nothing_off() {
    let mut run = on_the_trigger();
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS + 1);
    run.beams[0].switch(false);
    for _ in 0..2 * (pulsed().cycle_s * 60.0) as usize {
        run.beams[0].switch(true); // pressed again as it charges, and held from there on
        run.steps(1);
    }
    assert_eq!((run.beams[0].phase, run.beams[0].hold.share()), (READY, 0.0));
}

#[test]
fn a_friend_in_its_line_does_not_keep_a_pilots_gun_from_charging_and_firing() {
    let mut run = on_the_trigger();
    run.rows = rows_of(&[SHOOTER, ENEMY, (3, v(0.0, 0.0, -1000.0), 40.0, 0, 0, LIVE)], None);
    run.lane.begin(true);
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS);
    assert_eq!(run.beams[0].phase, CHARGING, "its pilot's word goes");
    let hits = run.steps(60).0;
    assert_eq!((hits.len(), hits[0].hull), (1, 2), "what is in the way is struck, here row 2");
    run.beams[0] = Beam { trigger: None, phase: READY, ..run.beams[0].clone() };
    run.beams[0].timer = 0.0;
    run.lane.begin(true);
    assert!(run.steps(120).0.is_empty(), "a captain's waits for the friend");
}

#[test]
fn only_the_loss_of_the_gun_stops_its_charge() {
    let mut run = on_the_trigger();
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS + 1);
    assert_eq!(run.beams[0].phase, CHARGING);
    run.beams[0].works = false;
    assert!(run.steps(60).0.is_empty());
    assert_eq!(run.beams[0].phase, COOLING);
}

#[test]
fn a_ship_without_power_keeps_the_guns_cooling() {
    let mut run = on_the_trigger();
    run.beams[0].switch(true);
    run.steps(HOLD_TICKS + 60);
    run.beams[0].works = false;
    let left = run.beams[0].timer;
    run.steps(60);
    assert_eq!((run.beams[0].phase, run.beams[0].timer), (COOLING, left));
    assert!(!run.beams[0].trigger.is_some_and(|t| t.held));
}

#[test]
fn an_emitter_shot_off_as_it_lights_up_does_not_hold_up_the_rest() {
    let mut run = four_in_turn();
    run.steps(70);
    let first = on_now(&run.steps(1).1);
    assert_eq!(first, vec![0]);
    run.beams[0].works = false;
    let mut others = Vec::new();
    for _ in 0..600 {
        others.extend(on_now(&run.steps(1).1));
    }
    assert!(others.contains(&1) && others.contains(&2), "the next ones take their turns: {others:?}");
}
