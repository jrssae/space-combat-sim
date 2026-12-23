use std::f64::consts::{FRAC_PI_2, PI};

use godot::builtin::Vector3;

use super::*;
use crate::capital_gun_kernels::{GunSpec, Mount};

const DEG: f64 = PI / 180.0;

// A swivel pair's arc: 180 degrees to one side (its middle abeam), 0 to 45 of tilt; its neighbor, if any, at `toward`.
fn swivel(toward_deg: Option<f64>, rest_deg: f64) -> Arc {
    let mut arc = Arc::new(90.0 * DEG, 45.0 * DEG, rest_deg * DEG);
    if let Some(t) = toward_deg {
        arc.neighbor = Some(1);
        arc.toward = t * DEG;
        arc.keep_off = 100.0 * DEG;
        arc.near = 40.0 * DEG;
        arc.near_tilt = 30.0 * DEG;
    }
    arc
}

// A small deterministic stream of numbers in [0, 1).
fn stream(seed: u64) -> impl FnMut() -> f64 {
    let mut s = seed;
    move || {
        s = s.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        (s >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn mount(owner: i64) -> Mount {
    let spec = GunSpec {
        traverse_rad_s: 10.0 * DEG,
        elevation_rad_s: 8.0 * DEG,
        ..GunSpec::default()
    };
    let (up, out) = (Vector3::new(0.0, 1.0, 0.0), Vector3::new(1.0, 0.0, 0.0));
    Mount::new(owner, owner, Vector3::ZERO, up, out, FRAC_PI_2, false, 0.0, spec)
}

fn near(a: f64, b: f64) -> bool {
    (a - b).abs() < 1e-9
}

#[test]
fn a_lone_pair_turns_half_round_to_its_side_and_tilts_only_away_from_its_base() {
    let arc = swivel(None, 0.0);
    for az in [-90.0, -45.0, 0.0, 60.0, 90.0] {
        for el in [0.0, 20.0, 45.0] {
            assert!(arc.allows(az * DEG, el * DEG, 0.0), "{az} {el}");
        }
    }
    assert!(!arc.allows(95.0 * DEG, 10.0 * DEG, 0.0), "past dead ahead or astern");
    assert!(!arc.allows(-120.0 * DEG, 10.0 * DEG, 0.0), "across the ship");
    assert!(!arc.allows(0.0, 50.0 * DEG, 0.0), "tilted past 45");
    assert!(!arc.allows(0.0, -5.0 * DEG, 0.0), "toward its base");
}

#[test]
fn a_hinged_pair_stays_level_and_takes_what_its_level_line_meets() {
    let arc = Arc::new(90.0 * DEG, 0.0, 0.0);
    assert!(arc.allows(70.0 * DEG, 0.0, 0.0));
    assert!(!arc.allows(70.0 * DEG, 5.0 * DEG, 0.0));
    let (_, el) = arc.lay(0.0, 0.0, 30.0 * DEG, 40.0 * DEG, 0.0, 1.0, 1.0);
    assert!(near(el, 0.0));
    assert!(arc.reaches(30.0 * DEG, 3.0 * DEG, 0.0, 4.0 * DEG), "a big hull 3 degrees over its line");
    assert!(arc.reaches(30.0 * DEG, -3.0 * DEG, 0.0, 4.0 * DEG), "or under it");
    assert!(!arc.reaches(30.0 * DEG, 6.0 * DEG, 0.0, 4.0 * DEG));
}

#[test]
fn the_slew_stays_inside_the_arc_and_never_crosses_the_ship() {
    let arc = swivel(None, 0.0);
    // From near one end to the far one: through the middle, never wrapping across the dead side.
    let (mut az, mut el) = (-85.0 * DEG, 0.0);
    for _ in 0..400 {
        let was = az;
        (az, el) = arc.lay(az, el, 85.0 * DEG, 10.0 * DEG, 0.0, 1.0 * DEG, 1.0 * DEG);
        assert!(az.abs() <= arc.half + 1e-12 && az - was <= 1.0 * DEG + 1e-12 && az >= was);
    }
    assert!(near(az, 85.0 * DEG) && near(el, 10.0 * DEG));
    // A target beyond the end: it stops at the end and does not reach it.
    let (az, _) = arc.lay(80.0 * DEG, 0.0, 170.0 * DEG, 0.0, 0.0, PI, PI);
    assert!(near(az, FRAC_PI_2));
    assert!(!arc.reaches(170.0 * DEG, 0.0, 0.0, 5.0 * DEG));
}

// A turret's arc: all the way round, 6 below level to 24 above.
fn turret() -> (Arc, f64) {
    (Arc::new(PI, 24.0 * DEG, 0.0), -6.0 * DEG)
}

#[test]
fn a_turret_turns_all_the_way_round_by_the_shorter_way() {
    let (arc, low) = turret();
    for az in [-179.0, -90.0, 0.0, 90.0, 179.0, 180.0] {
        assert!(arc.allows(az * DEG, 0.0, low) && arc.reaches(az * DEG, 0.0, low, 0.0), "{az}");
    }
    for (from, to) in [(170.0, -170.0), (-170.0, 170.0), (100.0, -100.0), (-10.0, 10.0)] {
        let (mut az, mut el, mut turned) = (from * DEG, 0.0, 0.0);
        for _ in 0..200 {
            let was = az;
            (az, el) = arc.lay(az, el, to * DEG, 0.0, low, 1.0 * DEG, 1.0 * DEG);
            assert!(az.abs() <= PI + 1e-12 && wrap(az - was).abs() <= 1.0 * DEG + 1e-12, "one step at a time");
            turned += wrap(az - was).abs();
        }
        assert!(wrap(az - to * DEG).abs() < 1e-9 && near(el, 0.0));
        assert!((turned - wrap((to - from) * DEG).abs()).abs() < 1e-9, "from {from} to {to} it turned {}", turned / DEG);
    }
    // A pair on an arc a hair short of the full circle still stops at its ends.
    let most = Arc::new(179.0 * DEG, 24.0 * DEG, 0.0);
    let (az, _) = most.lay(170.0 * DEG, 0.0, -170.0 * DEG, 0.0, low, 5.0 * DEG, 5.0 * DEG);
    assert!(near(az, 165.0 * DEG), "back the long way");
}

#[test]
fn a_turret_tilts_below_level_and_rests_level() {
    let (arc, low) = turret();
    assert!(arc.allows(0.5, -6.0 * DEG, low) && !arc.allows(0.5, -7.0 * DEG, low));
    assert!(arc.allows(0.5, 24.0 * DEG, low) && !arc.allows(0.5, 25.0 * DEG, low));
    assert!(near(arc.lay(0.0, 0.0, 0.0, -30.0 * DEG, low, 1.0, 1.0).1, low));
    let mut m = mount(1);
    (m.arc, m.min_elevation) = (Some(arc), low);
    (m.azimuth, m.elevation) = (170.0 * DEG, low);
    for _ in 0..3000 {
        idle(&mut m, 1.0 / 60.0);
    }
    assert!(near(m.azimuth, 0.0) && near(m.elevation, 0.0), "it rests level, not at its lowest");
}

#[test]
fn neither_turns_past_abeam_toward_the_other_while_the_other_is_not_well_away() {
    // The neighbor lies at the arc's -90 end (dead ahead for an aft pair).
    let mut arc = swivel(Some(-90.0), 90.0);
    assert!(near(arc.least_off(None), 0.0));
    assert!(near(arc.least_off(Some(150.0 * DEG)), 0.0), "the other is far off: free");
    assert!(near(arc.least_off(Some(95.0 * DEG)), FRAC_PI_2), "the other is near abeam: not past abeam");
    assert!(near(arc.least_off(Some(60.0 * DEG)), 100.0 * DEG), "the other is past abeam: keep 100 off");
    arc.least = FRAC_PI_2;
    let (az, _) = arc.lay(0.5, 0.0, -80.0 * DEG, 0.0, 0.0, PI, PI);
    assert!(near(arc.off(az), FRAC_PI_2), "held at abeam");
    assert!(!arc.reaches(-80.0 * DEG, 0.0, 0.0, 5.0 * DEG), "so it looks for another target");
}

#[test]
fn beside_its_neighbors_way_it_is_raised_before_it_turns_in_and_lowers_only_once_out() {
    let arc = swivel(Some(-90.0), 90.0);
    // Level at 60 off, wanting 20 off and 25 up: raised to 30 is nearer than turned out to 40.
    let (mut az, mut el) = (-30.0 * DEG, 0.0);
    let mut waited = false;
    for _ in 0..200 {
        (az, el) = arc.lay(az, el, -70.0 * DEG, 25.0 * DEG, 0.0, 2.0 * DEG, 1.0 * DEG);
        assert!(arc.allows(az, el, 0.0), "{} off at {} up", arc.off(az) / DEG, el / DEG);
        waited |= near(arc.off(az), arc.near) && el < arc.near_tilt;
    }
    assert!(waited, "it waited at the edge while it was raised");
    assert!(near(arc.off(az), 20.0 * DEG) && near(el, 30.0 * DEG));
    // Out again to a level target: raised until it is clear.
    for _ in 0..300 {
        (az, el) = arc.lay(az, el, 60.0 * DEG, 0.0, 0.0, 0.5 * DEG, 5.0 * DEG);
        assert!(arc.allows(az, el, 0.0), "{} off at {} up", arc.off(az) / DEG, el / DEG);
    }
    assert!(near(az, 60.0 * DEG) && near(el, 0.0));
    // A level target 20 off lies nearer to its place at the edge than to one raised over it: it reaches neither.
    let (to_az, to_el) = arc.nearest(-70.0 * DEG, 0.0, 0.0);
    assert!(near(arc.off(to_az), arc.near) && near(to_el, 0.0));
    assert!(!arc.reaches(-70.0 * DEG, 0.0, 0.0, 5.0 * DEG));
}

#[test]
fn two_neighbors_chasing_random_targets_never_break_the_rule() {
    // A mid pair (its neighbor astern, +90) and the aft pair beside it (its neighbor ahead, -90), stepped one after the other
    // as the rows step them, each wanting a random pose now and then, or nothing.
    let mut mounts = vec![mount(1), mount(1)];
    let (mut mid, mut aft) = (swivel(Some(90.0), -90.0), swivel(Some(-90.0), 90.0));
    (mid.neighbor, aft.neighbor) = (Some(1), Some(0));
    (mounts[0].arc, mounts[1].arc) = (Some(mid), Some(aft));
    (mounts[0].azimuth, mounts[1].azimuth) = (mid.rest, aft.rest);
    let mut next = stream(7);
    let mut want = [None; 2];
    let mut past = [0usize; 2];
    for tick in 0..120_000 {
        if tick % 400 == 0 {
            for w in &mut want {
                *w = (next() > 0.2).then(|| ((next() * 2.0 - 1.0) * PI, (next() * 60.0 - 10.0) * DEG));
            }
        }
        for i in 0..2 {
            refresh(&mut mounts, i);
            mounts[i].arc.as_mut().unwrap().want = want[i];
            idle(&mut mounts[i], 1.0 / 60.0);
            let offs = [0, 1].map(|k| mounts[k].arc.unwrap().off(mounts[k].azimuth));
            let (az, el) = (mounts[i].azimuth, mounts[i].elevation);
            assert!(az.abs() <= FRAC_PI_2 + 1e-9 && (0.0..=45.0 * DEG + 1e-9).contains(&el));
            if offs[i] < FRAC_PI_2 - 1e-6 {
                past[i] += 1;
                assert!(offs[1 - i] >= 100.0 * DEG - 1e-6, "the other only {} off at tick {tick}", offs[1 - i] / DEG);
            }
            if offs[i] < 40.0 * DEG - 1e-6 {
                assert!(el >= 30.0 * DEG - 1e-6, "{} off its neighbor at {} up, tick {tick}", offs[i] / DEG, el / DEG);
            }
        }
    }
    assert!(past[0] > 1000 && past[1] > 1000, "each turned toward the other often: {past:?}");
}

#[test]
fn an_idle_pair_waits_then_goes_back_to_rest() {
    let mut m = mount(1);
    m.arc = Some(swivel(None, 90.0));
    (m.azimuth, m.elevation) = (0.0, 20.0 * DEG);
    for _ in 0..115 {
        idle(&mut m, 1.0 / 60.0);
    }
    assert!(near(m.azimuth, 0.0), "it holds its pose a while");
    for _ in 0..700 {
        idle(&mut m, 1.0 / 60.0);
    }
    assert!(near(m.azimuth, 90.0 * DEG) && near(m.elevation, 0.0));
    let mut plain = mount(1);
    let same = plain.clone();
    idle(&mut plain, 1.0);
    assert_eq!(plain, same, "a mount without an arc is left alone");
}

#[test]
fn the_pick_takes_what_the_barrels_can_be_laid_on() {
    let arc = swivel(None, 0.0);
    let f = Frame {
        pivot: Vector3::ZERO,
        up: Vector3::new(0.0, 1.0, 0.0),
        forward: Vector3::new(1.0, 0.0, 0.0),
        side: Vector3::new(0.0, 0.0, -1.0),
    };
    let at = |x: f32, y: f32, z: f32| crate::v3::normalized(Vector3::new(x, y, z));
    assert!(arc.bears(&f, at(1.0, 0.3, 0.0), 0.0, 0.01));
    assert!(arc.bears(&f, at(0.0, 0.2, -1.0), 0.0, 0.01), "dead ahead, a little up");
    assert!(!arc.bears(&f, at(-1.0, 0.1, 0.0), 0.0, 0.01), "across the ship");
    assert!(!arc.bears(&f, at(1.0, 1.5, 0.0), 0.0, 0.01), "above 45");
    assert!(!arc.bears(&f, at(1.0, -0.2, 0.0), 0.0, 0.01), "below its base's plane");
    assert!(arc.bears(&f, at(1.0, -0.2, 0.0), 0.0, 0.25), "but for a hull that reaches up to it");
}

#[test]
fn a_ship_leaving_renumbers_the_neighbors_after_it() {
    let mut mounts = vec![mount(1), mount(1), mount(2), mount(2), mount(2)];
    for (i, k) in [(2, 4), (4, 2)] {
        let mut arc = swivel(Some(90.0), 0.0);
        arc.neighbor = Some(k);
        mounts[i].arc = Some(arc);
    }
    mounts[3].arc = Some(swivel(None, 0.0));
    mounts[4].azimuth = -0.1; // 96 degrees off its way to mount 2
    refresh(&mut mounts, 2);
    assert!(near(mounts[2].arc.unwrap().least, FRAC_PI_2), "its neighbor is near abeam");
    mounts.retain(|m| m.owner != 1);
    renumber(&mut mounts, &[0, 1]);
    assert_eq!(mounts[0].arc.unwrap().neighbor, Some(2));
    assert_eq!(mounts[2].arc.unwrap().neighbor, Some(0));
    for i in 0..3 {
        refresh(&mut mounts, i);
    }
    assert!(near(mounts[0].arc.unwrap().least, FRAC_PI_2));
    assert!(near(mounts[1].arc.unwrap().least, 0.0), "no neighbor");
}

// The floor of a pair that may dip 10 degrees to its side but less at both ends of its arc.
fn dipping(toward_deg: Option<f64>) -> Arc {
    let mut arc = swivel(toward_deg, -90.0);
    let points = [(90.0, -2.5), (-90.0, -5.0), (-82.0, -10.0), (65.0, -10.0), (72.0, -2.5)];
    arc.floor = Floor::new(&points.map(|p| (p.0 * DEG, p.1 * DEG))).unwrap();
    arc
}

#[test]
fn a_floor_by_bearing_lets_a_pair_dip_only_where_its_hull_does() {
    let (arc, lowest) = (dipping(None), -10.0 * DEG);
    for (az, low) in [(-90.0, -5.0), (-86.0, -7.5), (-82.0, -10.0), (0.0, -10.0), (65.0, -10.0), (68.5, -6.25), (72.0, -2.5), (90.0, -2.5)] {
        assert!(near(arc.floor.at(az * DEG, lowest), low * DEG), "{az}: {}", arc.floor.at(az * DEG, lowest) / DEG);
        assert!(arc.allows(az * DEG, low * DEG, lowest) && !arc.allows(az * DEG, (low - 0.1) * DEG, lowest), "{az}");
        assert!(!arc.reaches(az * DEG, (low - 3.0) * DEG, lowest, 2.0 * DEG) && arc.reaches(az * DEG, (low - 1.0) * DEG, lowest, 2.0 * DEG), "{az}");
    }
    assert!(near(arc.floor.at(0.0, -4.0 * DEG), -4.0 * DEG), "never under the mount's own lowest tilt");
    assert!(near(Floor::default().at(0.3, lowest), lowest), "without points it is the lowest tilt everywhere");
    assert_eq!(Floor::new(&[(0.0, 0.0); FLOOR_POINTS + 1]), None, "more points than it holds");
}

#[test]
fn a_dipping_pair_rises_over_its_hull_before_it_turns_there_and_always_arrives() {
    let (mut next, lowest) = (stream(9), -10.0 * DEG);
    for toward in [None, Some(90.0)] {
        let arc = dipping(toward);
        let (mut az, mut el) = (-90.0 * DEG, 0.0);
        for _ in 0..300 {
            let want = ((next() * 200.0 - 100.0) * DEG, (next() * 40.0 - 20.0) * DEG);
            let to = arc.nearest(want.0, want.1, lowest);
            for _ in 0..400 {
                let was = (az, el);
                (az, el) = arc.lay(az, el, want.0, want.1, lowest, 2.0 * DEG, 0.5 * DEG);
                assert!(arc.allows(az, el, lowest), "{} {}", az / DEG, el / DEG);
                assert!((az - was.0).abs() <= 2.0 * DEG + 1e-9, "no faster than it turns");
                assert!((el - was.1).abs() <= 0.5 * DEG + 1e-9, "no faster than it tilts");
            }
            assert!(between((az, el), to) < 1e-6, "wanted {want:?}, stands at {az} {el}, not {to:?}");
        }
    }
}
