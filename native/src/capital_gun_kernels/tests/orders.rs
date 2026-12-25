//! Guns and launchers under what their ship's pilot orders those that fire by themselves (`FireOrder`).

use super::*;

const CEASE: FireOrder = FireOrder { cease: true, on_target: false, on_part: false };
const ON_TARGET: FireOrder = FireOrder { cease: false, on_target: true, on_part: false };
const ON_PART: FireOrder = FireOrder { cease: false, on_target: true, on_part: true };

fn beats(run: &mut Run, n: u32) {
    for _ in 0..n * PICK_EVERY {
        run.tick();
    }
}

#[test]
fn under_a_cease_fire_a_turret_tracks_and_fires_at_once_when_released() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 500.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut run = Run::new(rows_of(&bodies, None), gun(ROLE_DUAL));
    run.owners[0].fire = CEASE;
    assert!(run.first_shots(600).is_none(), "no shot in ten seconds");
    assert_eq!(run.mounts[0].target, 2, "it holds its target");
    // The target goes over to the other side: the barrel follows.
    let before = run.mounts[0].azimuth;
    run.rows.positions[1] = v(1500.0, 500.0, 0.0);
    assert!(run.first_shots(600).is_none());
    assert!((run.mounts[0].azimuth - before).abs() > 1.0, "turned with it");
    run.owners[0].fire = FireOrder::default();
    let (_, tick) = run.first_shots(10).expect("free again, it fires");
    assert_eq!(tick, 0, "at once: it was on its target all along");
}

#[test]
fn a_burst_already_begun_finishes_and_no_other_begins() {
    let mut spec = gun(ROLE_DUAL);
    spec.burst_shots = 3;
    spec.burst_spacing_s = 0.2;
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 500.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut run = Run::new(rows_of(&bodies, None), spec);
    run.first_shots(600).expect("the burst's first shot");
    run.owners[0].fire = CEASE;
    let more: usize = (0..1200).map(|_| run.tick().0.len()).sum();
    assert_eq!(more, 2, "its other two shots, then nothing for 20 s");
    assert_eq!(run.mounts[0].burst_fired, 0);
}

#[test]
fn a_cease_fire_holds_launchers_and_guns_that_cross_ahead_but_nothing_on_the_trigger() {
    let bodies = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, -30.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut crossing = crossing_pair(&bodies, gun(ROLE_DUAL));
    crossing.owners[0].fire = CEASE;
    assert!(crossing.first_shots(600).is_none());
    for m in &mut crossing.mounts {
        m.trigger = Some(OnTrigger { mode: 1, held: true, target: 0, ..OnTrigger::default() });
    }
    assert!(crossing.first_shots(3).is_some(), "the trigger is the pilot's own word");
    let above = [(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, v(0.0, 500.0, -1500.0), 8.0, 0, 1, LIVE)];
    let mut run = Run::new(rows_of(&above, None), launcher(ROLE_AF));
    run.owners[0].fire = CEASE;
    assert!(run.first_shots(600).is_none());
    run.owners[0].fire = FireOrder::default();
    assert!(run.first_shots(PICK_EVERY as usize).is_some());
}

// Two hostile capitals, the nearer 2 and the ordered 3, and a fighter 4 that is out of reach at first.
fn two_capitals() -> [(i64, Vector3, f64, u8, u32, u32); 4] {
    [
        (1, Vector3::ZERO, 60.0, 1, 0, LIVE),
        (2, v(0.0, 500.0, -1500.0), 300.0, 1, 1, LIVE),
        (3, v(0.0, 500.0, 2500.0), 300.0, 1, 1, LIVE),
        (4, v(500.0, 500.0, 90000.0), 8.0, 0, 1, LIVE),
    ]
}

#[test]
fn an_anti_fighter_gun_takes_the_pilots_warship_while_no_fighter_is_about() {
    let mut run = turrets(&two_capitals(), gun(ROLE_AF), 4, true);
    beats(&mut run, 2);
    assert!(targets(&run).contains(&2), "at will they spread over both: {:?}", targets(&run));
    run.owners[0].order = 3;
    beats(&mut run, 2);
    assert!(targets(&run).contains(&2), "its brain's order does not move them");
    run.owners[0].fire = ON_TARGET;
    beats(&mut run, 1);
    assert_eq!(targets(&run), vec![3; 4], "its pilot's does, every one");
    run.rows.positions[3] = v(500.0, 500.0, 2000.0);
    beats(&mut run, 2);
    assert_eq!(targets(&run), vec![4; 4], "a fighter comes in: it is theirs first");
    run.rows.positions[3] = v(500.0, 500.0, 90000.0);
    beats(&mut run, 2);
    assert_eq!(targets(&run), vec![3; 4], "and gone, the pilot's target again");
}

#[test]
fn a_gun_the_pilots_target_does_not_bear_on_picks_its_own() {
    let mut bodies = two_capitals();
    bodies[2].1 = v(0.0, -2500.0, 0.0); // under the ship, below every arc
    for role in [ROLE_AF, ROLE_DUAL, ROLE_AC] {
        let mut run = Run::new(rows_of(&bodies, None), gun(role));
        run.owners[0].order = 3;
        run.owners[0].fire = ON_TARGET;
        beats(&mut run, 1);
        assert_eq!(run.mounts[0].target, 2, "role {role}");
    }
}

#[test]
fn every_gun_aims_at_the_part_its_pilot_picked_and_only_heavy_ones_at_the_brains() {
    let part = v(20.0, 30.0, 150.0);
    for (role, fire, aimed) in [
        (ROLE_AC, ON_TARGET, true),
        (ROLE_DUAL, ON_TARGET, false),
        (ROLE_DUAL, ON_PART, true),
        (ROLE_AF, ON_PART, true),
        (ROLE_DUAL, FireOrder::default(), false),
    ] {
        let mut run = Run::new(rows_of(&two_capitals(), None), gun(role));
        run.owners[0].order = 3;
        run.owners[0].order_aim = Some(part);
        run.owners[0].fire = fire;
        beats(&mut run, 1);
        assert_eq!(run.mounts[0].target, 3);
        assert_eq!(run.mounts[0].aim_local == part, aimed, "role {role} {fire:?}");
    }
}

#[test]
fn a_ship_sheltered_in_a_station_is_no_target_until_it_is_out() {
    let sheltered = LIVE | crate::rows::FLAG_SHELTERED;
    let bodies = [(1, v(0.0, 0.0, 0.0), 60.0, 1, 0, LIVE), (2, v(0.0, 400.0, -2000.0), 8.0, 0, 1, sheltered)];
    let mut run = Run::new(rows_of(&bodies, None), gun(ROLE_DUAL));
    assert!(run.first_shots(120).is_none());
    run.rows.flags[1] = LIVE;
    assert!(run.first_shots(60).is_some());
}
