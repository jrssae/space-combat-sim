//! A beam at a station: only the one its captain sends it at, on the point named there.

use super::*;

// A hostile station 6 km long across the bow, its near side 1 km off.
fn scene() -> Run {
    let mut rows = rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 3200.0, 6, 1, FLAG_HULL_ACTIVE)], None);
    rows.roles[1] = crate::rows::ROLE_SURFACE;
    rows.rigid[1] = false;
    let long = from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 3000.0, 500.0, 1000.0], 0.0);
    rows.surfaces = Some(Arc::new(HashMap::from([(2, Arc::new(long))])));
    Run::new(rows, pulsed())
}

#[test]
fn it_takes_the_station_its_captain_names_and_no_other() {
    let mut run = scene();
    assert!(run.steps(600).0.is_empty(), "flying by it");
    run.owners[0].order = 2;
    run.owners[0].order_aim = Some(v(300.0, 0.0, 1000.0));
    let (hits, _) = run.steps(1200);
    let at = hits.first().expect("it lands").point;
    assert!(length(sub(at, v(300.0, 0.0, -1000.0))) < 20.0, "on the point: {at:?}");
}

#[test]
fn a_small_beam_has_it_only_for_want_of_a_ship() {
    let mut run = scene();
    run.beams[0].small_craft = true;
    run.owners[0].order = 2;
    run.owners[0].order_aim = Some(v(0.0, 0.0, 1000.0));
    run.steps(1);
    assert_eq!(run.beams[0].target, 2);
    let fighter = rows_of(&[SHOOTER, (2, v(0.0, 0.0, -2000.0), 3200.0, 6, 1, FLAG_HULL_ACTIVE), (3, v(0.0, 0.0, -800.0), 8.0, 0, 1, LIVE)], None);
    let surfaces = run.rows.surfaces.take();
    run.rows = Rows { surfaces, ..fighter };
    run.rows.roles[1] = crate::rows::ROLE_SURFACE;
    run.rows.rigid[1] = false;
    run.beams[0].phase = READY;
    run.steps(1);
    assert_eq!(run.beams[0].target, 3);
}
