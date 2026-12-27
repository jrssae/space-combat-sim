// The civilian flight's unit tests (M5-T16), beside the kernels and outside their engine-free guard (test builds only):
// the flee rules, the role column, and what the role changes in avoidance, the tier's walks and the turrets' pick.
use godot::builtin::Basis;

use super::*;
use crate::kernels::pilot;
use crate::relations::{FRIENDLY, HOSTILE, NEUTRAL, Relations};
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_RIGID, ROLE_CIVILIAN, ROLE_COMBAT, ROLE_NAV};
use crate::tier::{self, TierRows};
use crate::turret_kernels::{self, Memory, PICK_REACH, PickMount};

const EA: u32 = 0;
const RAIDERS: u32 = 1;
const NARN: u32 = 2;

// One row per (body, faction, role, radius, position, velocity): live rigid ships.
fn rows_of(bodies: &[(i64, u32, u8, f64, Vector3, Vector3)]) -> Rows {
    let mut rows = Rows::default();
    for &(body, faction, role, radius, at, velocity) in bodies {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(velocity);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(0);
        rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
        rows.hull_ids.push(body);
        rows.handles.push(body);
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(role);
    }
    rows.node_count = bodies.len();
    rows.index_ids();
    rows
}

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn view<'a>(rows: &'a Rows, contacts: &'a [i32], fleeing: &'a [bool]) -> View<'a> {
    View {
        rows,
        contacts,
        own_row: 0,
        radius: 80.0,
        speed_mps: 130.0,
        fleeing,
        shun: -1,
        hulls: &[],
        capitals: &[],
        brake_mps2: 0.0,
    }
}

const STILL: Vector3 = Vector3::ZERO;

#[test]
fn a_row_without_the_column_is_a_combat_row() {
    let mut rows = rows_of(&[(1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL)]);
    assert!(rows.is_civilian(0));
    rows.roles.clear();
    assert_eq!(rows.role(0), ROLE_COMBAT, "hand-made rows with no roles are combat rows");
    rows.clear();
    assert!(rows.roles.is_empty(), "clear empties the column");
}

#[test]
fn the_nearest_kin_is_of_the_own_people_of_any_kind() {
    // A freighter, a Narn transport closer than the Starfury, the Starfury, a farther Saturn.
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 35.0, v(300.0, 0.0, 0.0), STILL),
        (3, EA, ROLE_COMBAT, 12.0, v(800.0, 0.0, 0.0), STILL),
        (4, EA, ROLE_CIVILIAN, 80.0, v(0.0, 0.0, 2500.0), STILL),
        (5, RAIDERS, ROLE_COMBAT, 10.0, v(0.0, 0.0, -1500.0), STILL),
    ]);
    let contacts = [1, 2, 3, 4];
    assert_eq!(nearest_kin_from(&view(&rows, &contacts, &[]), None), 2, "the Starfury, not the nearer Narn ship");
    assert_eq!(nearest_kin_from(&view(&rows, &[1, 4], &[]), None), -1, "only what the contacts list holds counts");
}

#[test]
fn no_kin_beyond_the_threat_is_run_to() {
    // M7-T55: the Starfury 3 km ahead, past the raider 1.5 km ahead: running there would pass the raider.
    let threat = v(0.0, 0.0, -1500.0);
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (3, EA, ROLE_COMBAT, 12.0, v(300.0, 0.0, -3000.0), STILL),
        (4, EA, ROLE_CIVILIAN, 80.0, v(2500.0, 0.0, 2500.0), STILL),
        (5, RAIDERS, ROLE_COMBAT, 10.0, threat, STILL),
    ]);
    let seen = view(&rows, &[1, 2], &[]);
    assert_eq!(nearest_kin_from(&seen, None), 1, "the Starfury is the nearest kin");
    assert_eq!(nearest_kin_from(&seen, Some(threat)), 2, "but the freighter behind is the one it runs to");
    let flight = flee_from(&seen, v(0.0, 0.0, 1.0), threat).unwrap();
    assert_eq!(flight.goal, 2);
    assert!(flight.velocity.z > 0.0, "away from the raider: {:?}", flight.velocity);
    // A raider already close beside it: a shelter on its side is still run to when the way only draws off from it.
    let near = v(400.0, 0.0, -100.0);
    let rows = rows_of(&[(1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL), (3, EA, ROLE_COMBAT, 12.0, v(3000.0, 0.0, 6000.0), STILL)]);
    assert_eq!(nearest_kin_from(&view(&rows, &[1], &[]), Some(near)), 1, "the way leaves the raider behind");
}

#[test]
fn a_freighter_shelters_on_the_far_side_of_a_warship_of_its_people() {
    let threat = v(0.0, 0.0, -1500.0);
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 35.0, v(300.0, 0.0, 0.0), STILL),
        (3, EA, ROLE_COMBAT, 12.0, v(800.0, 0.0, 0.0), STILL),
        (5, RAIDERS, ROLE_COMBAT, 10.0, threat, STILL),
    ]);
    let contacts = [1, 2, 3];
    let away = v(0.0, 0.0, 1.0);
    let flight = flee_from(&view(&rows, &contacts, &[]), away, threat).expect("a kin to run to");
    assert_eq!(flight.goal, 2);
    assert!(flight.shelter, "a warship is a shelter");
    let point = shelter_point(rows.positions[2], threat, standoff_m(80.0, 12.0));
    let from_threat = normalized(sub(rows.positions[2], threat));
    assert!(dot(sub(point, rows.positions[2]), from_threat) > 0.0, "the point lies beyond the warship from the threat");
    assert!((f64::from(length(sub(point, rows.positions[2]))) - 240.0).abs() < 0.01, "three of the freighter's radii");
    let dir = normalized(flight.velocity);
    assert!(dot(dir, normalized(point)) > 0.99, "it heads for that point: {dir:?}");
    let pace = minf(130.0, f64::from(length(point)) / ARRIVE_S);
    assert!((f64::from(length(flight.velocity)) - pace).abs() < 0.01, "slowing into it over ARRIVE_S, at most the run's speed");
}

#[test]
fn a_freighter_slows_into_its_shelter_no_faster_than_it_can_brake() {
    // M7-T55: 1.4 km out at the run's speed a Saturn could never stop there; it comes in at what its retro can stop.
    let threat = v(0.0, 0.0, -1500.0);
    let rows = rows_of(&[(1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL), (3, EA, ROLE_COMBAT, 12.0, v(1200.0, 0.0, 0.0), STILL)]);
    let mut seen = view(&rows, &[1], &[]);
    seen.brake_mps2 = 0.5;
    let flight = flee_from(&seen, v(0.0, 0.0, 1.0), threat).unwrap();
    let point = shelter_point(rows.positions[1], threat, standoff_m(80.0, 12.0));
    let stop = (2.0 * 0.5 * f64::from(length(point))).sqrt();
    assert!((f64::from(length(flight.velocity)) - stop).abs() < 0.01, "{} m/s, its stopping speed {stop}", length(flight.velocity));
    assert!(dot(normalized(flight.velocity), normalized(point)) > 0.99, "toward the point");
}

#[test]
fn at_the_shelter_it_holds_with_the_warship() {
    let threat = v(0.0, 0.0, -1500.0);
    let warship_v = v(20.0, 0.0, 0.0);
    let warship = v(0.0, 0.0, -300.0);
    let point = shelter_point(warship, threat, standoff_m(80.0, 12.0));
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, point, STILL),
        (3, EA, ROLE_COMBAT, 12.0, warship, warship_v),
    ]);
    let flight = flee_from(&view(&rows, &[1], &[]), v(0.0, 0.0, 1.0), threat).unwrap();
    assert!(f64::from(length(sub(flight.velocity, warship_v))) < 0.01, "it matches the warship there");
}

#[test]
fn a_freighter_runs_to_a_freighter_of_its_people_and_then_on_together() {
    let threat = v(0.0, 0.0, -1500.0);
    let away = v(0.0, 0.0, 1.0);
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_CIVILIAN, 80.0, v(1200.0, 0.0, 0.0), STILL),
    ]);
    let flight = flee_from(&view(&rows, &[1], &[]), away, threat).unwrap();
    assert_eq!(flight.goal, 1);
    assert!(!flight.shelter);
    assert!(dot(normalized(flight.velocity), v(1.0, 0.0, 0.0)) > 0.99, "toward it");
    // Toward a kin on the threat's side it swings away from the threat.
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_CIVILIAN, 80.0, v(1000.0, 0.0, -1000.0), STILL),
    ]);
    let flight = flee_from(&view(&rows, &[1], &[]), away, threat).unwrap();
    assert!(dot(flight.velocity, away) >= 0.0, "not into the threat: {:?}", flight.velocity);
    // Together: straight away.
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_CIVILIAN, 80.0, v(250.0, 0.0, 0.0), STILL),
    ]);
    let flight = flee_from(&view(&rows, &[1], &[]), away, threat).unwrap();
    assert!(f64::from(length(sub(flight.velocity, scale(away, 130.0)))) < 0.01, "on away together");
}

#[test]
fn with_no_kin_and_no_group_the_plain_retreat_stands() {
    let threat = v(0.0, 0.0, -1500.0);
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 35.0, v(300.0, 0.0, 0.0), STILL),
        (5, RAIDERS, ROLE_COMBAT, 10.0, threat, STILL),
    ]);
    assert!(flee_from(&view(&rows, &[1, 2], &[]), v(0.0, 0.0, 1.0), threat).is_none());
}

#[test]
fn panic_reaches_kin_within_about_radar_range_only() {
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_CIVILIAN, 80.0, v(4500.0, 0.0, 0.0), v(0.0, 0.0, 130.0)),
        (3, EA, ROLE_CIVILIAN, 80.0, v(0.0, 5600.0, 0.0), STILL),
        (4, NARN, ROLE_CIVILIAN, 35.0, v(200.0, 0.0, 0.0), STILL),
        (5, EA, ROLE_COMBAT, 12.0, v(100.0, 0.0, 0.0), STILL),
    ]);
    let contacts = [1, 2, 3, 4];
    let none = [false; 5];
    assert_eq!(nearest_alarm(&view(&rows, &contacts, &[]), &none), -1, "no alarm, no panic");
    let far = [false, false, true, false, false];
    assert_eq!(nearest_alarm(&view(&rows, &contacts, &[]), &far), -1, "5.6 km is beyond the alarm");
    let near = [false, true, true, true, true];
    assert_eq!(nearest_alarm(&view(&rows, &contacts, &[]), &near), 1, "4.5 km is within; another people's or a warship's not");
    let flight = flee_alarm(&view(&rows, &contacts, &[]), 1);
    assert!(dot(normalized(flight.velocity), v(0.0, 0.0, 1.0)) > 0.99, "it runs with the alarmed ship");
    assert_eq!(PANIC_RANGE_M, 5000.0);
}

#[test]
fn fleeing_civilians_of_one_people_close_up() {
    let threat = v(0.0, 0.0, -1500.0);
    let away = v(0.0, 0.0, 1.0);
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 35.0, v(-900.0, 0.0, 0.0), STILL),
        (3, NARN, ROLE_CIVILIAN, 35.0, v(-1500.0, 0.0, 0.0), STILL),
    ]);
    // Seen from the first Narn ship (row 1): its kin, row 2, flees 600 m off.
    let mut seen = view(&rows, &[0, 2], &[]);
    seen.own_row = 1;
    let fleeing = [true, false, true];
    seen.fleeing = &fleeing;
    let (centre, _, n) = fleeing_group(&seen);
    assert_eq!(n, 1, "only its own people's fleeing civilians");
    assert_eq!(centre, rows.positions[2]);
    let flight = flee_from(&seen, away, threat).unwrap();
    assert!(flight.velocity.x < 0.0, "it closes on its group: {:?}", flight.velocity);
    // Within the group's gap there is no pull.
    let (pulled, grouped) = close_up(&seen, scale(away, 130.0));
    assert!(grouped);
    assert!(pulled.x < 0.0);
    let rows = rows_of(&[
        (1, NARN, ROLE_CIVILIAN, 35.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 35.0, v(-200.0, 0.0, 0.0), STILL),
    ]);
    let fleeing = [false, true];
    let mut close = view(&rows, &[1], &fleeing);
    close.radius = 35.0;
    let (pulled, grouped) = close_up(&close, scale(away, 130.0));
    assert!(grouped);
    assert_eq!(pulled, scale(away, 130.0), "already together");
}

#[test]
fn avoidance_sees_a_big_civilian_hull_early() {
    // A fighter at 150 m/s on a course that passes 40 m from a 130 m freighter's centre, 9 s out: past the ship-sized
    // horizon, inside the one a sideways burn needs to clear the hull.
    let freighter = v(0.0, 40.0, -1350.0);
    let ship = pilot::Ship {
        position: STILL,
        velocity: v(0.0, 0.0, -150.0),
        radius: 8.0,
        a_retro: 40.0,
        rate_max_x: 1.0,
        rate_max_y: 1.0,
        a_rcs_x: 2.0,
        a_rcs_y: 2.0,
        tie_hash: 7,
    };
    let wish = v(0.0, 0.0, -150.0);
    for (role, dodges) in [(ROLE_COMBAT, false), (ROLE_CIVILIAN, true)] {
        let rows = rows_of(&[(9, EA, role, 130.0, freighter, STILL)]);
        let avoided = pilot::avoid(&rows, &ship, &[0], &[], 0, wish);
        assert_eq!(avoided.v_des != wish, dodges, "role {role}: {:?}", avoided.v_des);
    }
}

#[test]
fn avoidance_flies_through_a_navigation_marker() {
    // M7-T27: a station bay's marker sits on the docking lane at the tunnel's mouth. A ship on the lane flies through it; the
    // same point as a body is dodged.
    let ship = pilot::Ship {
        position: STILL,
        velocity: v(0.0, 0.0, -45.0),
        radius: 20.0,
        a_retro: 20.0,
        rate_max_x: 1.0,
        rate_max_y: 1.0,
        a_rcs_x: 2.0,
        a_rcs_y: 2.0,
        tie_hash: 3,
    };
    let wish = v(0.0, 0.0, -45.0);
    for (role, dodges) in [(ROLE_COMBAT, true), (ROLE_NAV, false)] {
        let rows = rows_of(&[(5, EA, role, 0.0, v(0.0, 0.0, -150.0), STILL)]);
        let avoided = pilot::avoid(&rows, &ship, &[0], &[], 0, wish);
        assert_eq!(avoided.v_des != wish, dodges, "role {role}: {:?}", avoided.v_des);
    }
}

#[test]
fn the_tier_measures_a_civilian_hull_from_its_skin() {
    let rows = rows_of(&[
        (1, EA, ROLE_COMBAT, 130.0, v(10_050.0, 0.0, 0.0), STILL),
        (2, EA, ROLE_CIVILIAN, 130.0, v(10_050.0, 0.0, 0.0), STILL),
    ]);
    let mut out = Vec::new();
    tier::far_bodies(&rows, STILL, 0, 10_000.0, 8, &mut out);
    assert_eq!(out, vec![1], "the freighter's near end is still inside");
    let mut t = TierRows::default();
    t.add(0, 3, 3, -1, 0, v(10_100.0, 0.0, 0.0), STILL, Basis::IDENTITY, STILL, 1);
    t.add(0, 4, 4, -2, 0, v(10_100.0, 0.0, 0.0), STILL, Basis::IDENTITY, STILL, 2);
    t.radii[0] = 130.0;
    t.radii[1] = 130.0;
    t.roles[1] = ROLE_CIVILIAN;
    tier::near_rows(&t, STILL, 10_000.0, 8, &mut out);
    assert_eq!(out, vec![4], "the freighter is promoted when its skin comes in");
    let mut appended = Rows::default();
    t.append_to(&mut appended);
    assert_eq!(appended.roles, vec![ROLE_COMBAT, ROLE_CIVILIAN], "the tier keeps the role in the scan");
    t.remove(3);
    assert_eq!(t.roles, vec![ROLE_CIVILIAN], "and in step when a row leaves");
}

#[test]
fn turrets_cover_a_civilian_hull_within_two_km_of_skin() {
    // Two 130 m freighters 2.15 km apart (1.89 km of space between them) and the raider shooting the second.
    let rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 130.0, STILL, STILL),
        (2, NARN, ROLE_CIVILIAN, 130.0, v(2150.0, 0.0, 0.0), STILL),
        (3, RAIDERS, ROLE_COMBAT, 10.0, v(700.0, 300.0, 0.0), STILL),
    ]);
    let find = |b: i64| rows.body_ids.iter().position(|&x| x == b).map_or(-1, |r| r as i64);
    let table = [
        FRIENDLY, HOSTILE, NEUTRAL, //
        HOSTILE, FRIENDLY, HOSTILE, //
        NEUTRAL, HOSTILE, FRIENDLY,
    ];
    let t = Relations::new(3, &table).expect("three factions");
    let mount = PickMount {
        slot: 0,
        stamp: 1,
        body: 1,
        faction_ix: EA,
        local: v(0.0, 20.0, 0.0),
        up: v(0.0, 1.0, 0.0),
        min_elevation: (-10_f64).to_radians(),
        reach_m: 1500.0 * PICK_REACH,
        kind: 0,
        line_lift_m: crate::turret_kernels::LINE_LIFT_M,
        limits: None,
        only: 0,
        lead: None,
        avoid: 0,
    };
    let mut memory = Memory::default();
    memory.note(2, 3, 0.0, false);
    assert_eq!(turret_kernels::pick(&rows, &find, &mount, &memory, &t, 1.0, &[]), 3,
        "the role alone makes it a civilian, measured between skins");
    let mut combat = rows.clone();
    combat.roles = vec![ROLE_COMBAT; 3];
    assert_eq!(turret_kernels::pick(&combat, &find, &mount, &memory, &t, 1.0, &[]), 0, "a neutral warship 2.15 km off is not");
}

// A capital 400 m long on row `j`: its kind, its body's surface, and how its captain knows it.
fn make_capital(rows: &mut Rows, j: usize, civilian: bool, guns: bool) -> (i64, Arc<CapitalSpec>) {
    rows.kinds[j] = KIND_CAPITAL;
    rows.roles[j] = crate::rows::ROLE_SURFACE;
    rows.radii[j] = 210.0;
    let mut packed = vec![0.0; surface::VOLUME_LEN];
    for (at, value) in [(1, 1.0), (5, 1.0), (9, 1.0), (13, 40.0), (14, 30.0), (15, 200.0)] {
        packed[at] = value;
    }
    let map = Arc::make_mut(rows.surfaces.get_or_insert_default());
    map.insert(rows.body_ids[j], Arc::new(surface::from_packed(&packed, 0.0)));
    let gun = BrainMount {
        at: STILL,
        aim: STILL,
        axis: v(0.0, 1.0, 0.0),
        cos_half: 0.0,
        dps: 10.0,
        range_m: 5000.0,
        kind: 0,
        role: crate::capital_brain::ROLE_AC,
        works: guns,
        dry: false,
    };
    (rows.body_ids[j], Arc::new(CapitalSpec { body: rows.body_ids[j], civilian, mounts: vec![gun], ..CapitalSpec::default() }))
}

#[test]
fn a_freighter_shelters_close_behind_a_capital_of_its_people_that_can_fight() {
    // Broadside on to the raider, 6 km off by its middle and among nobody's contacts.
    let threat = v(0.0, 0.0, -1500.0);
    let warship = v(6000.0, 0.0, 0.0);
    let mut rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_COMBAT, 210.0, warship, STILL),
        (3, EA, ROLE_CIVILIAN, 80.0, v(1500.0, 0.0, 0.0), STILL),
        (5, RAIDERS, ROLE_COMBAT, 10.0, threat, STILL),
    ]);
    let known = [make_capital(&mut rows, 1, false, true)];
    let mut seen = view(&rows, &[2], &[]);
    seen.hulls = &[1];
    seen.capitals = &known;
    assert!(!under_cover(&seen));
    let flight = flee_from(&seen, v(0.0, 0.0, 1.0), threat).unwrap();
    assert_eq!((flight.goal, flight.shelter), (1, true), "before the freighter that is nearer");
    let behind = sub(flight.point, warship);
    assert!(dot(behind, sub(warship, threat)) > 0.0, "on its far side from the raider");
    let off = f64::from(length(behind));
    assert!((off - 210.0 - 240.0).abs() < 1.0, "three of its own radii beyond the ends of the hull: {off}");
}

#[test]
fn a_liner_a_wreck_a_disabled_hull_and_one_with_no_guns_left_shelter_nobody() {
    let threat = v(0.0, 0.0, -1500.0);
    let away = v(0.0, 0.0, 1.0);
    for (what, civilian, guns, flag, company) in [
        ("a liner", true, true, 0, true),
        ("no gun left", false, false, 0, true),
        ("a wreck", false, true, FLAG_HULK, false),
        ("disabled", false, true, FLAG_DISABLED, false),
    ] {
        let mut rows = rows_of(&[
            (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
            (2, EA, ROLE_COMBAT, 210.0, v(300.0, 0.0, 0.0), STILL),
            (3, EA, ROLE_COMBAT, 60.0, v(300.0, 0.0, 200.0), STILL),
            (5, RAIDERS, ROLE_COMBAT, 10.0, threat, STILL),
        ]);
        let known = [make_capital(&mut rows, 1, civilian, guns)];
        make_capital(&mut rows, 2, false, true);
        rows.rigid[2] = false; // a drum of the first
        let map = Arc::make_mut(rows.surfaces.as_mut().unwrap());
        Arc::make_mut(map.get_mut(&3).unwrap()).named_by = 2;
        rows.mark_carried(|body| (body == 2).then_some(1));
        rows.flags[1] |= flag;
        let mut seen = view(&rows, &[1], &[]);
        seen.hulls = &[1, 2];
        seen.capitals = &known;
        assert!(!under_cover(&seen), "{what}: beside it a civilian is under no guns");
        assert_eq!(nearest_station(&seen, STATION_SIGHT_M), None, "{what}: no station, nor is its drum");
        assert_eq!(nearest_kin_from(&seen, None), if company { 1 } else { -1 }, "{what}");
        let flight = flee_from(&seen, away, threat);
        assert_eq!(flight.map(|f| f.shelter), company.then_some(false), "{what}");
        if let Some(f) = flight {
            assert!(f64::from(length(sub(f.velocity, scale(away, 130.0)))) < 0.01, "{what}: beside it, on away from the raider");
        }
    }
}

#[test]
fn a_station_and_its_drum_shelter_until_it_is_a_wreck() {
    let mut rows = rows_of(&[
        (1, EA, ROLE_CIVILIAN, 80.0, STILL, STILL),
        (2, EA, ROLE_COMBAT, 210.0, v(3000.0, 0.0, 0.0), STILL),
        (3, EA, ROLE_COMBAT, 210.0, v(600.0, 0.0, 0.0), STILL),
    ]);
    for j in [1, 2] {
        make_capital(&mut rows, j, false, true);
        rows.kinds[j] = 6;
        rows.rigid[j] = false;
    }
    let map = Arc::make_mut(rows.surfaces.as_mut().unwrap());
    Arc::make_mut(map.get_mut(&3).unwrap()).named_by = 2;
    rows.mark_carried(|body| (body == 2).then_some(1));
    let mut seen = view(&rows, &[], &[]);
    seen.hulls = &[1, 2];
    assert_eq!(nearest_station(&seen, STATION_SIGHT_M).map(|(j, _)| j), Some(2), "its drum is the nearer");
    assert!(under_cover(&seen));
    rows.flags[1] |= FLAG_HULK;
    let mut seen = view(&rows, &[], &[]);
    seen.hulls = &[1, 2];
    assert!(!under_cover(&seen), "a wrecked one has no guns");
}
