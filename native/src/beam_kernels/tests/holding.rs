// A beam that burns its charge down by itself (`beam_kernels::burning`): the White Star's in the computer's hands.
use super::*;

// One beam that holds its fire on, by itself, with an enemy big hull on its line, 2 km ahead.
fn holding(spec: BeamSpec) -> Run {
    let mut run = piloted(spec);
    run.beams[0].trigger = None;
    run.beams[0].holds = true;
    run
}

#[test]
fn a_beam_that_holds_burns_its_whole_charge_in_one_go_and_again_once_it_is_full() {
    let spec = BeamSpec { cycle_s: 6.0, ..pulsed() };
    let mut run = holding(spec);
    let (hits, draws) = run.steps(300);
    assert_eq!((hits.len(), draws.len()), (300, 300), "on from the first tick, for five seconds");
    assert!(draws.iter().all(|d| d.phase == FIRING), "drawn as a steady beam");
    assert!((landed(&hits) - spec.damage).abs() < 1e-6 * spec.damage, "one cycle's damage: {}", landed(&hits));
    let (dark, _) = run.steps(85);
    assert!(dark.is_empty(), "off while it fills up: {}", dark.len());
    let (again, _) = run.steps(320);
    assert!((landed(&again) - spec.damage).abs() < 1e-6 * spec.damage, "and once more: {}", landed(&again));
}

#[test]
fn holding_lands_what_a_beam_that_pulses_does() {
    for spec in [pulsed(), BeamSpec { cycle_s: 6.0, ..pulsed() }, sustained()] {
        let minutes = 10 * 60 * 60;
        let mut pulses = holding(spec);
        pulses.beams[0].holds = false;
        let (held, pulsed) = (landed(&holding(spec).steps(minutes).0), landed(&pulses.steps(minutes).0));
        assert!((held - pulsed).abs() <= 1.5 * spec.whole_damage(), "{held} against {pulsed}");
    }
}

#[test]
fn a_beam_that_holds_goes_off_when_its_target_leaves_its_line_and_keeps_its_charge() {
    let mut run = holding(pulsed());
    run.beams[0].crossing = Some(Crossing::default());
    run.steps(60);
    let left = run.beams[0].charge;
    assert!((left - 0.8).abs() < 1e-6, "a fifth used: {left}");
    // Out of its line, still well inside the cone it holds targets in.
    run.rows.positions[1] = v(500.0, 0.0, -2000.0);
    let (_, late) = run.steps(60);
    assert!(late.len() <= 16, "off within a quarter of a second: {}", late.len());
    assert!((run.beams[0].target, run.beams[0].phase) == (2, READY), "it holds the target");
    assert!(run.beams[0].charge > left - 0.06, "filling up again: {}", run.beams[0].charge);
    // Back on its line it waits until it is full, so a hull's edge does not make it flicker.
    run.rows.positions[1] = v(0.0, 0.0, -2000.0);
    run.beams[0].charge = 0.5;
    assert!(run.steps(30).1.is_empty(), "not full");
    run.beams[0].charge = 1.0;
    assert_eq!(run.steps(30).0.len(), 30);
}

#[test]
fn a_gap_in_the_hull_does_not_cut_a_beam_that_holds() {
    let mut run = holding(pulsed());
    run.beams[0].crossing = Some(Crossing::default());
    for _ in 0..5 {
        run.steps(20);
        run.rows.positions[1] = v(500.0, 0.0, -2000.0);
        assert_eq!(run.steps(10).1.len(), 10, "it burns on through the gap");
        run.rows.positions[1] = v(0.0, 0.0, -2000.0);
    }
    assert_eq!(run.beams[0].phase, FIRING);
}

#[test]
fn a_beam_that_holds_stops_for_a_dead_target_a_cease_fire_and_a_lost_mount_and_keeps_its_charge() {
    let stops: [fn(&mut Run); 4] = [
        |run| run.rows.flags[1] |= FLAG_HULK,
        |run| run.owners[0].fire.cease = true,
        |run| run.beams[0].works = false,
        |run| run.beams[0].rate = 0.0,
    ];
    for (k, stop) in stops.iter().enumerate() {
        let mut run = holding(pulsed());
        run.steps(60);
        stop(&mut run);
        assert!(run.steps(1).1.is_empty(), "{k}: off at once");
        assert_eq!(run.beams[0].phase, READY, "{k}");
        assert!(run.beams[0].charge > 0.79 && run.beams[0].charge < 0.81, "{k}: {}", run.beams[0].charge);
    }
}

#[test]
fn a_beam_that_holds_goes_off_for_a_friend_in_its_line() {
    let mut run = holding(pulsed());
    run.rows = rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 200.0, 1, 1, LIVE), (3, v(300.0, 0.0, -1000.0), 40.0, 1, 0, LIVE)], None);
    run.lane.begin(true);
    assert_eq!(run.steps(60).0.len(), 60);
    run.rows.positions[2].x = 0.0;
    run.lane.begin(true);
    assert!(run.steps(30).1.is_empty() && run.beams[0].wait.held > 0, "off while the friend is there");
    // While it fills up it waits for its charge, not for the friend.
    run.beams[0].charge = 0.1;
    let held = run.beams[0].wait.held;
    run.steps(30);
    assert_eq!(run.beams[0].wait.held, held);
    run.beams[0].charge = 1.0;
    run.rows.positions[2].x = 300.0;
    run.lane.begin(true);
    assert!(!run.steps(60).0.is_empty(), "and on again");
}

#[test]
fn a_beam_that_holds_fills_up_more_slowly_at_half_rate() {
    let spec = BeamSpec { cycle_s: 6.0, ..pulsed() };
    let mut run = holding(spec);
    run.beams[0].rate = 0.5;
    run.steps(301);
    assert!(run.steps(170).0.is_empty(), "twice a second and a half");
    assert!(!run.steps(20).0.is_empty());
}

#[test]
fn a_pilots_trigger_comes_before_holding() {
    let mut run = piloted(pulsed());
    run.beams[0].holds = true;
    assert!(run.steps(60).1.is_empty(), "its pilot has not switched it on");
}
