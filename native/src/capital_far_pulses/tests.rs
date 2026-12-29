// The far batteries' shared pulses, beside the kernel and outside its engine-free guard (test builds only).
use super::*;

const SPEED_MPS: f64 = 250.0;

// Four pulses a second that always meet, on a round's whole way from 1 500 m.
fn battery(mount: i64) -> Battery {
    Battery {
        mount,
        cycle_s: 0.25,
        pulse_mps: 2000.0,
        spread_rad: 0.0,
        pulse_radius_m: 2.5,
        away_m: std::array::from_fn(|k| (k as f64 + 0.5) * 187.5),
    }
}

fn round(at_s: f64, hits: u8) -> Threat {
    Threat { at_s, hits, speed_mps: SPEED_MPS, radius_m: 3.0, step_m: 187.5, close_s: 0.0 }
}

#[test]
fn a_salvo_shares_a_batterys_pulses() {
    let mut pulses = Pulses::default();
    let down = (0..20).filter(|_| pulses.take(&[battery(1)], &round(100.0, 3), |_| 0.0)).count();
    // 6 s of fire is 24 pulses: eight rounds of three.
    assert_eq!(down, 8);
    assert!(pulses.take(&[battery(1)], &round(110.0, 3), |_| 0.0), "its fire is its own again once the salvo has landed");
}

#[test]
fn two_batteries_take_twice_as_many() {
    let count = |guards: &[Battery]| {
        let mut pulses = Pulses::default();
        (0..40).filter(|_| pulses.take(guards, &round(100.0, 3), |_| 0.0)).count()
    };
    let (one, two) = (count(&[battery(1)]), count(&[battery(1), battery(2)]));
    assert!((2 * one..=2 * one + 1).contains(&two), "{one} by one, {two} by two");
}

#[test]
fn rounds_that_come_apart_do_not_share() {
    let mut pulses = Pulses::default();
    assert!((0..50).all(|k| pulses.take(&[battery(1)], &round(100.0 + 7.0 * f64::from(k), 3), |_| 0.0)));
}

#[test]
fn a_miss_is_made_up_for_until_there_is_no_time() {
    let mut pulses = Pulses::default();
    let guard = Battery { spread_rad: 1.0, ..battery(1) };
    assert!(pulses.take(&[guard], &round(100.0, 1), |n| if n < 5 { 0.9 } else { 0.0 }), "the sixth pulse meets it");
    assert!(!pulses.take(&[guard], &round(200.0, 1), |_| 0.9), "none does");
}

#[test]
fn a_battery_fires_only_where_it_bears() {
    let mut blind = battery(1);
    blind.away_m = [f64::NAN; WATCH_STEPS];
    assert!(!Pulses::default().take(&[blind], &round(100.0, 1), |_| 0.0));
    // It sees the last quarter of the way only: 1.5 s, six pulses at most.
    let mut late = battery(1);
    late.away_m[2..].fill(f64::NAN);
    let mut pulses = Pulses::default();
    let down = (0..10).filter(|_| pulses.take(&[late], &round(100.0, 1), |_| 0.0)).count();
    assert!((5..=6).contains(&down), "{down}");
}

#[test]
fn close_to_the_hull_a_battery_fires_on_until_the_round_is_down() {
    let count = |close_s: f64| {
        let mut pulses = Pulses::default();
        (0..40).filter(|&k| pulses.take(&[battery(1)], &Threat { close_s, ..round(100.0 + f64::from(k) * 0.5, 3) }, |_| 0.0)).count()
    };
    assert!(count(3.0) < count(0.0), "the pulses it wastes are missing for the next: {} and {}", count(3.0), count(0.0));
}

#[test]
fn a_battery_that_changes_its_rate_starts_a_new_book_and_one_that_is_gone_leaves_none() {
    let mut pulses = Pulses::default();
    let slow = Battery { cycle_s: 0.5, ..battery(1) };
    while pulses.take(&[battery(1)], &round(100.0, 3), |_| 0.0) {}
    assert!(pulses.take(&[slow], &round(100.0, 3), |_| 0.0));
    pulses.keep(|mount| mount != 1);
    assert_eq!(pulses.count(), 0);
}

// Prints the cost of a heavy salvo (`--ignored --nocapture`): no test of a wall clock.
#[test]
#[ignore = "a measurement"]
fn the_cost_of_six_hundred_rounds_at_six_batteries() {
    let guards: Vec<Battery> = (0..6).map(battery).collect();
    let mut pulses = Pulses::default();
    let started = std::time::Instant::now();
    let down = (0..60_000).filter(|&k| pulses.take(&guards, &round(100.0 + f64::from(k) / 100.0, 3), |n| if n % 2 == 0 { 0.0 } else { 0.9 })).count();
    println!("{:.3} us a round, {down} down of 60 000 that land 100 a second", started.elapsed().as_secs_f64() * 1e6 / 60_000.0);
}
