// A ship's beams and the traffic of its own docking bay (`beam_kernels::bay_lane`): never both in one lane.
use super::bay_lane::Lane;
use super::*;

// An enemy big hull 2 km dead ahead of the ship, whose beam's line to it runs down the lane before its bay.
fn before_the_bay(spec: BeamSpec) -> Run {
    let mut run = piloted(spec);
    run.beams[0].trigger = None;
    run.owners[0].lane = Some(Lane::new(v(0.0, 0.0, -50.0), v(0.0, 0.0, -400.0), 18.0));
    run
}

fn shut(run: &mut Run, on: bool) {
    run.owners[0].lane.as_mut().unwrap().shut = on;
}

fn quiet_s(run: &Run) -> f64 {
    run.owners[0].lane.unwrap().quiet_s
}

#[test]
fn a_line_crosses_the_lane_only_where_it_passes_near_it() {
    let lane = Lane::new(v(0.0, 0.0, -50.0), v(0.0, 0.0, -400.0), 18.0);
    let ahead = v(0.0, 0.0, -1.0);
    for (at, way, range_m, crossed) in [
        (v(0.0, 0.0, 0.0), ahead, 2000.0, true),
        (v(17.0, 0.0, 0.0), ahead, 2000.0, true),
        (v(19.0, 0.0, 0.0), ahead, 2000.0, false),
        (v(0.0, 0.0, 0.0), ahead, 30.0, false), // it ends before the lane begins
        (v(100.0, 0.0, -200.0), v(-1.0, 0.0, 0.0), 2000.0, true),
        (v(100.0, 0.0, -200.0), v(1.0, 0.0, 0.0), 2000.0, false),
        (v(100.0, 0.0, -430.0), v(-1.0, 0.0, 0.0), 2000.0, false), // past its end
        (v(100.0, 30.0, -200.0), v(-1.0, 0.0, 0.0), 2000.0, false), // over it
    ] {
        assert_eq!(lane.is_crossed(at, way, range_m), crossed, "{at} {way} {range_m}");
    }
}

#[test]
fn no_beam_lights_through_the_lane_while_it_is_shut_with_friendly_fire_off_too() {
    for holds in [false, true] {
        for spec in [pulsed(), sustained()] {
            let mut run = before_the_bay(spec);
            run.beams[0].holds = holds;
            shut(&mut run, true);
            assert!(run.steps(600).0.is_empty(), "held for the craft in the lane");
            shut(&mut run, false);
            assert!(!run.steps(600).0.is_empty(), "and it fires once the lane is free");
        }
    }
}

#[test]
fn a_beam_that_is_on_goes_off_at_once_and_keeps_the_rest_of_its_time() {
    let mut run = before_the_bay(sustained());
    while run.beams[0].phase != FIRING {
        run.steps(1);
    }
    let before = run.steps(30).0.len();
    assert_eq!((before, quiet_s(&run)), (30, 0.0), "it burns down the lane");
    shut(&mut run, true);
    assert!(run.steps(60).0.is_empty(), "dark from the next tick on");
    assert!((quiet_s(&run) - 60.0 * DT).abs() < 1e-9, "the lane has been quiet since");
    let left = run.beams[0].left_s;
    assert!(left > 0.0 && run.beams[0].phase == CHARGING, "charged still");
    shut(&mut run, false);
    assert!(!run.steps(2).0.is_empty(), "on again as soon as the lane is free");
}

#[test]
fn a_pilots_beam_holds_for_the_lane_too() {
    let mut run = piloted(sustained());
    run.owners[0].lane = Some(Lane::new(v(0.0, 0.0, -50.0), v(0.0, 0.0, -400.0), 18.0));
    shut(&mut run, true);
    run.beams[0].switch(true);
    let charge = run.beams[0].charge;
    assert!(run.steps(60).0.is_empty());
    assert_eq!(run.beams[0].charge, charge, "its charge is kept");
    shut(&mut run, false);
    assert_eq!(run.steps(30).0.len(), 30, "the trigger is still held");
}

#[test]
fn a_beam_beside_the_lane_fires_on() {
    let mut run = before_the_bay(sustained());
    run.beams[0].local_at = v(120.0, 0.0, 0.0);
    shut(&mut run, true);
    run.owners[0].lane.as_mut().unwrap().to = v(0.0, 0.0, -200.0);
    assert!(!run.steps(600).0.is_empty());
    assert!(quiet_s(&run) > 1.0e6, "nothing ever crossed it");
}
