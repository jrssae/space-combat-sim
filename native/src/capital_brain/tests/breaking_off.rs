// Breaking off: which way a ship runs, how far it turns, and what sends it (test builds only, outside the engine-free guard).
use super::*;

fn angle_deg(a: Vector3, b: Vector3) -> f64 {
    libm::acos(f64::from(dot(a, b)).clamp(-1.0, 1.0)).to_degrees()
}

// Our ship at the origin, its bow at -Z, and enemies at `at`; what it does once its captain breaks off.
fn runs(at: &[Vector3]) -> Course {
    let mut ships = vec![(1, Vector3::ZERO, 0)];
    ships.extend(at.iter().enumerate().map(|(k, &p)| (k as i64 + 2, p, 1)));
    let rows = rows_of(&ships);
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].status.break_off = true;
    j.entries[0].status.run_mps = 120.0;
    let a = think(&mut j, &rows)[0].clone();
    assert_eq!(a.memory.state, STATE_WITHDRAW);
    assert_ne!(a.events & EVENT_WITHDRAW, 0, "it asks for a way out");
    a.helm.unwrap()
}

#[test]
fn it_turns_off_its_enemy_by_the_shortest_way_and_runs() {
    for (foe, bow_turns) in [(v(0.0, 0.0, -4000.0), 120.0), (v(4000.0, 0.0, 0.0), 30.0), (v(0.0, 0.0, 4000.0), 0.0), (v(2000.0, 0.0, 3000.0), 0.0)] {
        let c = runs(&[foe]);
        assert!((angle_deg(c.heading, v(0.0, 0.0, -1.0)) - bow_turns).abs() < 0.5, "{foe:?}: {:?}", c.heading);
        assert!(angle_deg(c.heading, foe) > 119.0, "its stern quarter to it");
        assert!((f64::from(length(c.velocity)) - 120.0).abs() < 0.1);
        assert!(c.heading.y.abs() < 1e-3, "it stays level");
    }
}

#[test]
fn of_two_enemies_the_nearer_counts_more() {
    let c = runs(&[v(3000.0, 0.0, 0.0), v(0.0, 0.0, 9000.0)]);
    assert!(angle_deg(c.heading, v(3000.0, 0.0, 0.0)) > 110.0);
}

#[test]
fn with_no_enemy_near_it_keeps_its_bow_and_its_speed() {
    for foes in [vec![], vec![v(25000.0, 0.0, 0.0)]] {
        let c = runs(&foes);
        assert_eq!((c.heading, c.velocity), (v(0.0, 0.0, -1.0), Vector3::ZERO), "its fighters may be docking");
    }
}

#[test]
fn with_its_own_point_ahead_it_does_not_slow() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    let s = &mut j.entries[0].status;
    (s.break_off, s.run_mps, s.exit, s.exit_at) = (true, 120.0, EXIT_AHEAD, [0.0, 0.0, -900.0]);
    let c = think(&mut j, &rows)[0].helm.unwrap();
    assert!((f64::from(length(c.velocity)) - 120.0).abs() < 0.1, "{:?}", c.velocity);
    assert!(angle_deg(c.heading, v(0.0, 0.0, -1.0)) < 0.1);
}

#[test]
fn a_ship_with_no_heavy_weapon_left_runs_way_out_or_none() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut heavy = broadside(1);
    for m in &mut heavy.mounts {
        m.role = ROLE_AC;
    }
    for exit in [EXIT_UNKNOWN, EXIT_NONE] {
        let mut armed = heavy.clone();
        let mut j = job(vec![entry(armed.clone(), 0)]);
        j.entries[0].status.exit = exit;
        assert_eq!(think(&mut j, &rows)[0].memory.state, STATE_ENGAGE);
        for m in &mut armed.mounts {
            m.works = false;
        }
        let mut j = job(vec![entry(armed, 0)]);
        j.entries[0].status.exit = exit;
        assert_eq!(think(&mut j, &rows)[0].memory.state, STATE_WITHDRAW);
    }
    let mut dry = heavy.clone();
    dry.mounts[0].dry = true;
    assert!(!dry.mounts[0].fights() && dry.dps() < heavy.dps(), "a launcher with no round left is no weapon");
    assert!(!retreat::disarmed(&dry), "the others are");
    for m in &mut dry.mounts {
        m.dry = true;
    }
    assert!(retreat::disarmed(&dry));
    let mut both = heavy.clone(); // its heavy guns are gone, one that serves against fighters and big ships alike is not
    for m in &mut both.mounts {
        m.works = false;
    }
    let last = both.mounts.len() - 1;
    both.mounts[last].role = ROLE_DUAL;
    both.mounts[last].works = true;
    assert!(!retreat::disarmed(&both), "it can still fight a big ship");
    both.mounts[last].works = false;
    assert!(retreat::disarmed(&both));
    let mut unarmed = broadside(1);
    unarmed.mounts.clear();
    assert!(!retreat::disarmed(&unarmed), "a hull built without any is no beaten ship");
}

#[test]
fn under_way_its_bow_follows_the_way_it_flies() {
    let level = Basis::IDENTITY;
    let way = Some(v(0.0, 0.0, -1.0));
    let sliding = v(40.0, 0.0, -60.0);
    let c = retreat::course(way, &level, sliding, Vector3::ZERO, 150.0);
    assert!(angle_deg(c.heading, sliding) < 0.1, "{:?}", c.heading);
    let slow = retreat::course(way, &level, v(10.0, 0.0, 0.0), Vector3::ZERO, 150.0);
    assert!(angle_deg(slow.heading, v(0.0, 0.0, -1.0)) < 0.1, "a slow drift turns nothing");
    let toward = retreat::course(way, &level, v(0.0, 0.0, 80.0), Vector3::ZERO, 150.0);
    assert!(angle_deg(toward.heading, v(0.0, 0.0, -1.0)) < 0.1, "nor flying at its enemies");
}
