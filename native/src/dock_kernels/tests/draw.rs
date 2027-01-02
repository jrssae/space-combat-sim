// A rack that pulls its warships in: a ship flown by the rows' word with the push and the pull it has, from its place beside the carrier to its rest.
use super::super::draw::{self, Draw};
use super::*;

const DT: f64 = 1.0 / 60.0;
const PUSH: f32 = 13.5;
const PULL: f32 = 40.0;

// A rack under a keel 600 m down, its ship drawn in from 260 m below it.
fn rack(x: f32, z: f32) -> Row {
    let mut row = Row::bay(PHASE_RETURN, v(x, -300.0, z), Basis::IDENTITY, v(0.0, -1.0, 0.0), 260.0, 150.0, 0.0, Vector3::ZERO);
    (row.room_m, row.keel_m, row.side_mps2) = (320.0, 780.0, PUSH);
    row.hold = Some(v(x, -1060.0, z));
    row.draw = Some(Draw { pull_mps2: PULL, full_m: 2800.0, none_m: 3800.0, own_mps2: PUSH, size: v(100.0, 100.0, 200.0), velocity: Vector3::ZERO });
    row
}

struct Ship {
    row: Row,
    p: Vector3,
    v: Vector3,
    home_s: f64,
}

// One tick of `ship` among `fellows`: cleared in as `RackFlights.look` does it, then steered. What its velocity changed by, m/s2.
fn tick(ship: &mut Ship, carrier: &Carrier, fellows: &[(Vector3, Vector3)], now_s: f64) -> f32 {
    let before = ship.v;
    if ship.row.phase == PHASE_RETURN {
        let off = sub(ship.p, approach_point(&ship.row));
        if -off.y > 0.68 * length(off) && length(off) < 1000.0 {
            ship.row.hold = None;
        }
        let most = PUSH + draw::pull_at(&ship.row, ship.p);
        ship.row.side_mps2 = most;
        let out = step_row(&mut ship.row, carrier, ship.p, ship.v, most, 7000.0, DT);
        let wanted = draw::box_apart(&ship.row, carrier, ship.p, ship.v, out.velocity, fellows);
        let change = scale(sub(wanted, ship.v), 2.0);
        ship.v = add(ship.v, scale(change, (most / length(change).max(1e-3)).min(1.0) * DT as f32));
        ship.p = add(ship.p, scale(ship.v, DT as f32));
        if out.event == EVENT_AT_APPROACH {
            ship.row.begin_draw(ship.p, Basis::IDENTITY, ship.v);
        }
    } else {
        let out = step_row(&mut ship.row, carrier, ship.p, ship.v, PUSH, 7000.0, DT);
        (ship.p, ship.v) = (out.position, out.velocity);
        if out.event == EVENT_DOCKED {
            ship.home_s = now_s;
        }
    }
    length(sub(ship.v, before)) / DT as f32
}

fn ship(row: Row, p: Vector3) -> Ship {
    Ship { row, p, v: Vector3::ZERO, home_s: 0.0 }
}

#[test]
fn a_rack_draws_its_ship_in_on_one_smooth_way_from_beside_the_hull() {
    let mut one = ship(rack(380.0, 0.0), v(-1900.0, -1400.0, 250.0));
    let (mut hardest, mut last) = (0.0_f32, one.p);
    for k in 0..3600 {
        let push = tick(&mut one, &still(), &[], f64::from(k) * DT);
        hardest = hardest.max(push);
        assert!(length(sub(one.p, last)) < 230.0 * DT as f32, "it jumps {} m", length(sub(one.p, last)));
        let beside = length(v(one.p.x - 380.0, 0.0, one.p.z));
        assert!(beside < 80.0 || one.p.y < -560.0 - 0.9 * (beside - 60.0).min(400.0), "under the next racks' ships: {:?}", one.p);
        last = one.p;
        if one.home_s > 0.0 {
            break;
        }
    }
    assert!(one.home_s > 10.0 && one.home_s < 26.0, "home after {} s", one.home_s);
    assert!(close(one.p, v(380.0, -300.0, 0.0), 1e-2) && length(one.v) < 1.0, "at rest in its place: {:?} {:?}", one.p, one.v);
    assert!(hardest < PUSH + PULL + 2.0, "no harder than what pushes and pulls: {hardest}");
}

#[test]
fn ships_of_two_rows_pass_each_other_and_of_two_in_one_row_one_goes_under() {
    for (z, home_s) in [(270.0, 27.0), (60.0, 40.0), (0.0, 40.0)] {
        let mut both = [ship(rack(380.0, 0.0), v(-1600.0, -1400.0, 0.0)), ship(rack(-380.0, z), v(1600.0, -1400.0, z))];
        let mut least = f32::INFINITY;
        for k in 0..2400 {
            let at: Vec<(Vector3, Vector3)> = both.iter().map(|s| (s.p, s.v)).collect();
            for i in 0..2 {
                if both[i].home_s == 0.0 {
                    tick(&mut both[i], &still(), &at[1 - i..2 - i], f64::from(k) * DT);
                }
            }
            let r = sub(both[0].p, both[1].p).abs();
            least = least.min((r.x - 100.0).max(r.y - 100.0).max(r.z - 200.0));
        }
        assert!(least > 0.0, "they touch {z} m apart: {least}");
        for s in &both {
            assert!(s.home_s > 0.0 && s.home_s < home_s, "{z} m apart: home after {} and {} s", both[0].home_s, both[1].home_s);
        }
    }
}

#[test]
fn the_pull_ends_far_out_and_a_row_without_it_comes_up_by_itself() {
    let mut row = rack(0.0, 0.0);
    assert_eq!(draw::pull_at(&row, v(2000.0, -1000.0, 0.0)), PULL);
    assert!((draw::pull_at(&row, v(3300.0, -560.0, 0.0)) - 0.5 * PULL).abs() < 0.1);
    assert_eq!(draw::pull_at(&row, v(5000.0, -1000.0, 0.0)), 0.0);
    assert!(draw::comes_in(&row, v(2000.0, -800.0, 0.0)) && !draw::comes_in(&row, v(2000.0, -700.0, 0.0)), "only from under the keel");
    row.draw = None;
    assert_eq!(draw::pull_at(&row, v(0.0, -700.0, 0.0)), 0.0);
    assert!(!draw::comes_in(&row, v(0.0, -900.0, 0.0)));
    row.begin_draw(v(0.0, -560.0, 0.0), Basis::IDENTITY, Vector3::ZERO);
    assert!((row.capture_s - 2.0 * 260.0 / BAY_ENTRY_MPS).abs() < 1e-3, "at a walk");
}

// A number in 0..1, the same every time for the same `seed`.
fn dice(seed: &mut u32) -> f32 {
    *seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
    (*seed >> 8) as f32 / (1u32 << 24) as f32
}

// How far the boxes of `a` and `b` are apart, m; below 0 they touch.
fn gap(a: &Ship, b: &Ship) -> f32 {
    let r = sub(a.p, b.p).abs();
    (r.x - 100.0).max(r.y - 97.0).max(r.z - 200.0)
}

// `tick`, but what pushes the ship changes no faster than a rack lets go and takes hold.
fn lagged(ship: &mut Ship, push: &mut Vector3, fellows: &[(Vector3, Vector3)], now_s: f64) {
    let (p, was) = (ship.p, ship.v);
    let flying = ship.row.phase == PHASE_RETURN;
    tick(ship, &still(), fellows, now_s);
    if flying {
        let change = sub(scale(sub(ship.v, was), 1.0 / DT as f32), *push);
        *push = add(*push, scale(change, (PULL / 0.7 * DT as f32 / length(change).max(1e-3)).min(1.0)));
        ship.v = add(was, scale(*push, DT as f32));
        ship.p = add(p, scale(ship.v, DT as f32));
    }
}

// `all` called home at once: how near two of them came, how far one rose above the point its rack takes it at before it was taken (m), and when
// the last was home, s.
fn fly_home(mut all: Vec<Ship>) -> (f32, f32, f64) {
    let (mut least, mut highest, mut last) = (f32::INFINITY, f32::NEG_INFINITY, 0.0_f64);
    let mut push = vec![Vector3::ZERO; all.len()];
    for k in 0..7200 {
        let at: Vec<(usize, Vector3, Vector3)> = all.iter().enumerate().filter(|s| s.1.home_s == 0.0).map(|(i, s)| (i, s.p, s.v)).collect();
        for &(i, ..) in &at {
            let fellows: Vec<(Vector3, Vector3)> = at.iter().filter(|a| a.0 != i).map(|a| (a.1, a.2)).collect();
            lagged(&mut all[i], &mut push[i], &fellows, f64::from(k) * DT);
            last = last.max(all[i].home_s);
            if all[i].row.phase == PHASE_RETURN {
                highest = highest.max(all[i].p.y - approach_point(&all[i].row).y);
            }
        }
        for (n, a) in at.iter().enumerate() {
            least = at[..n].iter().fold(least, |l, b| l.min(gap(&all[a.0], &all[b.0])));
        }
    }
    assert!(all.iter().all(|s| s.home_s > 0.0), "some never come home");
    (least, highest, last)
}

// The rack of ship `i` of forty, eight rows of five.
fn rack_of(i: usize) -> Row {
    rack(190.0 * ((i % 5) as f32 - 2.0), 270.0 * ((i / 5) as f32 - 3.5))
}

// Forty ships strewn over `spread` under the keel, each moving its own way.
fn crowd(mut seed: u32, spread: Vector3) -> Vec<Ship> {
    let mut all: Vec<Ship> = Vec::new();
    while all.len() < 40 {
        let mut d = || 2.0 * dice(&mut seed) - 1.0;
        let mut one = ship(rack_of(all.len()), v(spread.x * d(), -850.0 - 0.5 * spread.y * (d() + 1.0), spread.z * d()));
        one.v = scale(v(d(), d(), d()), 40.0);
        // They start where they can still stop.
        if all.iter().all(|o| gap(o, &one) > 20.0 + length(sub(o.v, one.v)).powi(2) / 40.0) {
            all.push(one);
        }
    }
    all
}

#[test]
fn forty_in_formation_on_both_flanks_are_home_in_half_a_minute() {
    let flank = |i: usize| if (i / 5) % 2 == 0 { -1.0 } else { 1.0 };
    let all = (0..40).map(|i| {
        let (column, row) = ((i % 5) as f32 - 2.0, (i / 5) as f32 - 3.5);
        ship(rack_of(i), v(2028.0 * flank(i) + 350.0 * column, -1470.0, 270.0 * row - 200.0 * flank(i)))
    });
    let (least, highest, last) = fly_home(all.collect());
    assert!(least > 20.0 && highest < 45.0 && last < 30.0, "{least} m apart, {highest} m too high, home after {last} s");
}

#[test]
fn forty_strewn_about_come_home_without_touching_each_other_or_the_hull() {
    for (name, spread) in [("wide", v(2400.0, 2200.0, 2600.0)), ("close", v(900.0, 1200.0, 1300.0)), ("flat", v(3000.0, 600.0, 1300.0))] {
        for seed in 1..4 {
            let (least, highest, last) = fly_home(crowd(7919 * seed, spread));
            assert!(least > 0.0, "{name} {seed}: two overlap by {} m", -least);
            assert!(highest < 45.0, "{name} {seed}: one rises {highest} m above its rack's point");
            assert!(last < 80.0, "{name} {seed}: the last is home after {last} s");
        }
    }
}
