// A fighter's run on a warship: it aims at one mount, and fires whenever the shot would strike the ship.
use super::*;
use crate::capital_brain::{BrainMount, CapitalSpec, ROLE_DUAL, ROLE_PD};
use crate::v3::{normalized, sub};

const MOUNT: Vector3 = Vector3::new(0.0, 52.0, 0.0);

// Whether a raider 1000 m over a warship `wide_m` across pulls the trigger with its nose `off_deg` off the mount it runs at.
fn fires(off_deg: f64, wide_m: f64) -> bool {
    let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.5 * wide_m, 50.0, 500.0];
    let at = Vector3::new(0.0, 1052.0, 0.0);
    let mut rows = rows_with(&[(RAIDER, 1, at)], 500.0, 0.0);
    rows.kinds[0] = 1;
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[0] = names.intern("warship");
    rows.names = Some(Arc::new(names));
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface::from_packed(&packed, 0.0)))])));
    let turned = off_deg.to_radians();
    let to_mount = normalized(sub(MOUNT, at));
    let (sin, cos) = (libm::sin(turned) as f32, libm::cos(turned) as f32);
    let nose = Vector3::new(to_mount.x * cos - to_mount.y * sin, to_mount.x * sin + to_mount.y * cos, 0.0);
    let right = Vector3::new(-nose.y, nose.x, 0.0);
    rows.bases[1] = Basis::from_cols(right, Vector3::new(0.0, 0.0, 1.0), Vector3::new(-nose.x, -nose.y, 0.0));
    let mut bench = Bench::new(rows);
    // Its guns cover every way in but the one from above, where an interceptor sits.
    let mount = BrainMount { at: MOUNT, aim: MOUNT, axis: Vector3::new(0.0, 1.0, 0.0), cos_half: 0.0, dps: 10.0, range_m: 3000.0, kind: 0, role: ROLE_PD, works: true, dry: false };
    let guns = BrainMount { at: Vector3::ZERO, aim: Vector3::ZERO, axis: Vector3::new(0.0, -1.0, 0.0), cos_half: -0.9, role: ROLE_DUAL, ..mount };
    let spec = CapitalSpec { body: STATION, mounts: vec![mount, guns], ..CapitalSpec::default() };
    bench.field.capitals = vec![(STATION, Arc::new(spec))];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    // Raiders leave warships alone unless they are sent at one.
    brain.ctx.objective_key = "warship".to_string();
    let mut fired = false;
    for k in 0..3 {
        fired = bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12).fire;
    }
    fired
}

#[test]
fn a_shot_that_would_strike_the_ship_is_not_held_for_the_mount() {
    assert!(fires(0.0, 400.0), "straight at the mount");
    assert!(fires(1.5, 400.0), "26 m beside it, on the same deck");
}

#[test]
fn a_shot_past_the_ship_or_far_off_the_mount_is_held() {
    assert!(!fires(1.5, 30.0), "26 m beside it, past a narrow hull");
    assert!(!fires(6.0, 400.0), "on the hull, but far off the mount it runs at");
}

// Sixty seconds of a raider sent at a warship 400 m across, flown where it wants to go: how far off the hull it is each second,
// and on how many of the hull's sides it is seen.
fn round_it(seed: i64) -> (Vec<f64>, Vec<Vector3>) {
    let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 200.0, 100.0, 500.0];
    let mut rows = rows_with(&[(RAIDER, 1, Vector3::new(100.0, 1600.0, 0.0))], 500.0, 0.0);
    rows.kinds[0] = 1;
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[0] = names.intern("warship");
    rows.names = Some(Arc::new(names));
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface::from_packed(&packed, 0.0)))])));
    let mut bench = Bench::new(rows);
    let spec = CapitalSpec { body: STATION, ..CapitalSpec::default() };
    bench.field.capitals = vec![(STATION, Arc::new(spec))];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    brain = Brain::new(brain.profile, Temperament::new(0.5, 0.5), seed, &[KIND_ATTACK, KIND_IDLE]);
    brain.ship.capability = capability();
    brain.ctx.objective_key = "warship".to_string();
    let (mut gaps, mut sides) = (Vec::new(), Vec::new());
    for k in 0..600 {
        bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12);
        let v = brain.desired_velocity;
        bench.rows.velocities[1] = v;
        let at = bench.rows.positions[1] + v * 0.1;
        move_row(&mut bench, 1, at);
        if k % 10 == 9 {
            gaps.push(surface::nearest_of_row(&bench.rows, 0, at).unwrap().1);
            sides.push(normalized(at));
        }
    }
    (gaps, sides)
}

#[test]
fn a_fighter_stays_around_a_warship_in_gun_range() {
    let (gaps, sides) = round_it(7);
    let around = &gaps[20..];
    assert!(around.iter().all(|&g| (300.0..1000.0).contains(&g)), "never away from it, never on top of it: {gaps:?}");
    assert!(sides.iter().any(|s| sides.iter().any(|o| crate::v3::dot(*s, *o) < 0.0)), "it goes round to other sides");
}

#[test]
fn every_fighter_takes_its_own_side() {
    let apart = (1..=4).flat_map(|a| (1..a).map(move |b| (a, b))).filter(|&(a, b)| {
        let (one, other) = (round_it(a).1[20], round_it(b).1[20]);
        crate::v3::dot(one, other) < 0.9
    });
    assert!(apart.count() >= 4, "most of four are on sides of their own");
}

// For how many of sixty seconds close by a ship of `radius_m` without a surface, no civilian unless `role` says so, a raider with its
// nose kept on it holds its fire.
fn silent_s(radius_m: f64, role: u8) -> f64 {
    let mut rows = rows_with(&[(RAIDER, 1, Vector3::new(0.0, 0.0, 600.0))], 500.0, 0.0);
    rows.kinds[0] = 0;
    rows.roles[0] = role;
    rows.radii[0] = radius_m;
    rows.surfaces = None;
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[0] = names.intern("hauler");
    rows.names = Some(Arc::new(names));
    let mut bench = Bench::new(rows);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    brain.ctx.objective_key = "hauler".to_string();
    let mut silent = 0;
    for k in 0..3600 {
        if !bench.think(&mut brain, 10.0 + f64::from(k) / 60.0, 0, NEVER, 12).fire {
            silent += 1;
        }
    }
    f64::from(silent) / 60.0
}

#[test]
fn an_armed_hauler_is_dodged_between_bursts_and_a_freighter_is_not() {
    let armed = silent_s(80.0, crate::rows::ROLE_COMBAT);
    assert!(armed > 10.0, "a ship too big for a fighter that is no civilian: {armed} s without a shot");
    for (radius_m, role, who) in [(8.0, crate::rows::ROLE_COMBAT, "a fighter"), (80.0, crate::rows::ROLE_CIVILIAN, "a freighter")] {
        let silent = silent_s(radius_m, role);
        assert!(silent < 0.5 * armed, "{who}: {silent} s without a shot, {armed} s at an armed hauler");
    }
}

// Twenty seconds of a fighter sent at a warship 7 km long, from rest `at`, while she turns at `spin` rad/s: the least room it had to her
// skin. Her one gun lies aft, where she swings the other way.
fn beside_a_long_warship(at: Vector3, spin: Vector3) -> f64 {
    let mut f = super::way_out::flight(at, Vector3::new(0.0, 0.0, -1.0), Vector3::ZERO, capability());
    let rows = &mut f.bench.rows;
    rows.kinds[0] = 1;
    rows.radii[0] = 3510.0;
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[0] = names.intern("warship");
    rows.names = Some(Arc::new(names));
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(hull(3500.0, 0.0)))])));
    let gun = Vector3::new(0.0, 52.0, 1000.0);
    let mount = BrainMount { at: gun, aim: gun, axis: Vector3::UP, cos_half: -1.0, dps: 10.0, range_m: 3000.0, kind: 0, role: ROLE_DUAL, works: true, dry: false };
    f.bench.field.capitals = vec![(STATION, Arc::new(CapitalSpec { body: STATION, mounts: vec![mount], ..CapitalSpec::default() }))];
    f.brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    f.brain.ship.capability = capability();
    f.brain.ctx.objective_key = "warship".to_string();
    f.spin = spin;
    f.seconds = 20.0;
    f.fly().0
}

#[test]
fn a_fighter_keeps_clear_of_the_bow_of_a_long_warship_that_swings_at_it() {
    for (at, spin) in [
        (Vector3::new(0.0, 600.0, -1000.0), Vector3::new(0.07, 0.0, 0.0)),
        (Vector3::new(600.0, 0.0, -1000.0), Vector3::new(0.0, -0.07, 0.0)),
        (Vector3::new(-500.0, 100.0, -800.0), Vector3::new(0.0, 0.07, 0.0)),
    ] {
        let least = beside_a_long_warship(at, spin);
        assert!(least > 150.0, "from {at:?} the hull came within {least:.0} m");
    }
}
