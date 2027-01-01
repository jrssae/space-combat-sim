//! A capital's guns at a station: only the one its captain sends them at, at the point named there, and after every live ship in
//! reach for the guns that are no heavy ones.

use super::*;

const STATION: i64 = 2;

// The shooter and a hostile station 1200 m over it: 6 km long, its middle 2.2 km up. `more` rows after them.
fn scene(more: &[(i64, Vector3, f64, u8, u32, u32)], spec: GunSpec) -> Run {
    let mut bodies = vec![(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (STATION, v(0.0, 2200.0, 0.0), 3200.0, 6, 1, FLAG_HULL_ACTIVE)];
    bodies.extend_from_slice(more);
    let mut rows = rows_of(&bodies, None);
    rows.roles[1] = ROLE_SURFACE;
    let long = from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 500.0, 1000.0, 3000.0], 0.0);
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(long))])));
    Run::new(rows, spec)
}

// Sent at it, with the point `z` along its lower deck to hit.
fn sent(mut run: Run, z: f32) -> Run {
    run.owners[0].order = STATION;
    run.owners[0].order_aim = Some(v(0.0, -1000.0, z));
    run
}

#[test]
fn a_station_nobody_is_sent_at_is_left_alone() {
    for role in [ROLE_AF, ROLE_DUAL, ROLE_AC] {
        assert!(scene(&[], gun(role)).first_shots(120).is_none());
    }
}

#[test]
fn every_gun_fires_at_the_point_its_captain_names() {
    for role in [ROLE_AF, ROLE_DUAL, ROLE_AC] {
        let (shots, _) = sent(scene(&[], gun(role)), -900.0).first_shots(120).expect("it fires");
        let want = normalized(sub(v(0.0, 1200.0, -900.0), shots[0].start));
        assert!(f64::from(dot(normalized(shots[0].velocity), want)) > 0.9999, "at that point, role {role}");
    }
}

#[test]
fn a_point_out_of_reach_is_not_fired_at_however_near_the_rest_of_the_hull() {
    assert!(sent(scene(&[], GunSpec { range_m: 2000.0, ..gun(ROLE_AC) }), -2900.0).first_shots(120).is_none());
}

#[test]
fn an_anti_fighter_gun_leaves_the_station_for_a_fighter_and_a_heavy_one_does_not() {
    let fighter = (3, v(0.0, 600.0, -1500.0), 8.0, 0, 1, LIVE);
    let mut light = sent(scene(&[], gun(ROLE_AF)), 0.0);
    light.first_shots(60);
    assert_eq!(light.mounts[0].target, STATION);
    let mut light = sent(scene(&[fighter], gun(ROLE_AF)), 0.0);
    light.mounts[0].target = STATION;
    light.mounts[0].aim_local = v(0.0, -1000.0, 0.0);
    light.first_shots(60);
    assert_eq!(light.mounts[0].target, 3);
    let mut heavy = sent(scene(&[fighter], gun(ROLE_AC)), 0.0);
    heavy.first_shots(60);
    assert_eq!(heavy.mounts[0].target, STATION);
}

#[test]
fn a_missile_flies_for_the_point_and_not_the_middle() {
    let run = sent(scene(&[], launcher(ROLE_DUAL)), -900.0);
    let mut missiles = vec![Missile {
        bolt: -1,
        target: STATION,
        mount: 0,
        nav_gain: 4.0,
        turn_rad_s: 0.6,
        warhead: WARHEAD_MISSILE,
        leaving: None,
        speeding: None,
    }];
    let rows = &run.rows;
    let mut bolts = Bolts::default();
    bolts.ids = vec![-1];
    bolts.positions = vec![v(0.0, 200.0, 0.0)];
    bolts.velocities = vec![v(0.0, 350.0, 0.0)];
    bolts.shooters = vec![1];
    bolts.faction_ix = vec![0];
    bolts.spent = vec![false];
    bolts.owned = 1;
    let world = GunWorld {
        rows,
        hull_rows: &[0, 1],
        owner_rows: &[0],
        relations: &run.relations,
        row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
        rest: Vector3::ZERO,
        tier_targets: false,
    };
    let mut turned = Vec::new();
    steer_missiles(&mut missiles, &bolts, &run.owners, &world, DT, &mut turned);
    assert!(turned[0].1.z < -0.5, "it turns toward the bow end, where its ship aims: {:?}", turned[0].1);
}

#[test]
fn a_missile_flies_for_the_hull_where_a_ships_middle_is_open_space() {
    // Two beams of a truss, 20 m thick, 30 m over and under her middle, and for the second ship one through it.
    let beam = |y: f64| [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, y, 0.0, 10.0, 10.0, 200.0];
    for (boxes, off) in [(vec![beam(30.0), beam(-31.0)], v(0.0, 20.0, 0.0)), (vec![beam(0.0)], Vector3::ZERO)] {
        let at = v(0.0, 0.0, -1700.0);
        let mut rows = rows_of(&[(1, Vector3::ZERO, 60.0, 1, 0, LIVE), (2, at, 200.0, 1, 1, LIVE)], None);
        rows.roles[1] = ROLE_SURFACE;
        rows.surfaces = Some(Arc::new(HashMap::from([(2, Arc::new(from_packed(&boxes.concat(), 0.0)))])));
        assert_eq!(mark_on(&rows, 1, &[], 1, Vector3::ZERO), add(at, off));
    }
}
