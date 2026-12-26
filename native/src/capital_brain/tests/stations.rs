//! A computer-flown capital and a hostile station: it takes one with no warship to fight, holds off its skin and, once the grid has
//! hit it, aims at a gun that holds it.

use super::*;

const STATION: i64 = 9;

fn gun(slot: u32, x: f32, target: i64) -> AimPoint {
    AimPoint { slot, body: STATION, local: v(x, 1005.0, 0.0), target }
}

// The ship at the origin and a station of `side` 6 km long, its top deck `below_m` under it; other ships as `more`.
fn scene(below_m: f32, side: u32, more: &[(i64, Vector3, u32)]) -> (CapitalJob, Rows) {
    let mut ships = vec![(1, Vector3::ZERO, 0), (STATION, v(0.0, -below_m - 1000.0, 0.0), side)];
    ships.extend_from_slice(more);
    let mut rows = rows_of(&ships);
    rows.kinds[1] = 6;
    rows.rigid[1] = false;
    rows.radii[1] = 3200.0;
    let long = from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 3000.0, 1000.0, 500.0], 0.0);
    Arc::make_mut(rows.surfaces.as_mut().expect("surfaces")).insert(STATION, Arc::new(long));
    let mut entries = vec![entry(broadside(1), 0)];
    entries.extend(more.iter().map(|m| entry(broadside(m.0), 1)));
    (job(entries), rows)
}

fn first(job: &mut CapitalJob, rows: &Rows) -> Answer {
    let a = think(job, rows).into_iter().find(|a| a.body == 1).expect("it thinks");
    settle(job);
    a
}

#[test]
fn it_takes_a_hostile_station_and_holds_off_its_skin() {
    let (mut j, rows) = scene(12000.0, 1, &[]);
    let a = first(&mut j, &rows);
    assert_eq!((a.order, a.memory.state), (STATION, STATE_APPROACH));
    let at = a.order_aim.expect("a point on it");
    assert!((at.y - 1000.0).abs() < 1.0 && at.x.abs() < 1.0, "the skin nearest it: {at:?}");
    assert!(a.helm.expect("a course").velocity.y < -5.0, "it closes");
    // 4.2 km off the deck is where its guns fight from, though the middle is a kilometer further.
    let (mut j, rows) = scene(4200.0, 1, &[]);
    let a = first(&mut j, &rows);
    assert_eq!(a.memory.state, STATE_ENGAGE);
    assert!(a.helm.expect("a course").velocity.y.abs() < 3.0, "it stays there");
}

#[test]
fn a_friendly_station_is_no_target() {
    let (mut j, rows) = scene(4200.0, 0, &[]);
    assert_eq!(first(&mut j, &rows).order, 0);
}

#[test]
fn once_hit_it_aims_at_a_gun_that_holds_it() {
    let (mut j, rows) = scene(4200.0, 1, &[]);
    j.guns = vec![gun(0, 100.0, 0), gun(1, 900.0, 1)];
    let skin = first(&mut j, &rows).order_aim;
    assert_ne!(skin, Some(j.guns[1].local), "not before it is hit");
    j.struck_by = vec![(1, STATION)];
    let a = first(&mut j, &rows);
    assert_eq!(a.order_aim, Some(j.guns[1].local));
    assert_ne!(a.events & EVENT_ORDER, 0, "its guns are told");
    j.guns.remove(1); // knocked out
    j.guns[0].target = 1;
    assert_eq!(first(&mut j, &rows).order_aim, Some(j.guns[0].local), "the next that holds it");
}

#[test]
fn a_warship_that_hit_it_comes_before_the_station() {
    // A far one with little worth: alone it would lose to the station beside it.
    let (mut j, rows) = scene(4200.0, 1, &[(5, v(0.0, 25000.0, 0.0), 1)]);
    Arc::make_mut(&mut j.entries[1].spec).value = 0.01;
    assert_eq!(first(&mut j, &rows).order, STATION);
    j.struck_by = vec![(1, 5)];
    assert_eq!(first(&mut j, &rows).order, 5);
}

#[test]
fn a_station_with_a_vital_part_is_fought_from_out_before_it() {
    // The ship 4.2 km over the middle of the station's deck, whose vital part lies at its -x end.
    let (mut j, mut rows) = scene(4200.0, 1, &[]);
    let surfaces = Arc::make_mut(rows.surfaces.as_mut().expect("surfaces"));
    Arc::make_mut(surfaces.get_mut(&STATION).expect("its hull")).vital = Some(v(-2500.0, 0.0, 0.0));
    let a = first(&mut j, &rows);
    assert_eq!((a.order, a.memory.state), (STATION, STATE_APPROACH), "near enough, yet not before it");
    let at = a.order_aim.expect("a point on it");
    assert!((at.x + 3000.0).abs() < 1.0, "it aims at that end: {at:?}");
    let way = a.helm.expect("a course").velocity;
    assert!(way.x < -20.0, "it comes round: {way:?}");
    // Out before that end, yet too near, it goes on out; at its stand-off it fights as any other.
    rows.positions[1] = v(3000.0 + 2500.0, 0.0, 0.0);
    let a = first(&mut j, &rows);
    assert_eq!(a.memory.state, STATE_APPROACH);
    assert!(a.helm.expect("a course").velocity.x < -5.0, "out, not in");
    rows.positions[1] = v(3000.0 + 4200.0, 367.0, 0.0); // five degrees off that line it is still coming round
    assert_eq!(first(&mut j, &rows).memory.state, STATE_APPROACH);
    rows.positions[1] = v(3000.0 + 4200.0, 0.0, 0.0);
    let a = first(&mut j, &rows);
    assert_eq!(a.memory.state, STATE_ENGAGE);
    assert!(length(a.helm.expect("a course").velocity) < 3.0, "it stays there");
}
