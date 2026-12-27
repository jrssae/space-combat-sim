//! A gun that aims at a part of a big hull because its own hull hid the middle looks again while it holds that target.

use super::*;

const SHIP: usize = 0;
const TARGET: usize = 1;
const TOWER: Vector3 = Vector3 { x: 0.0, y: 80.0, z: 0.0 };

// A gun on a deck that hides the target's middle but not the tower on it.
fn behind_the_deck(order: i64, order_aim: Option<Vector3>) -> Run {
    let bodies = [(1, v(0.0, 0.0, 0.0), 210.0, 1, 0, LIVE), (2, v(0.0, -60.0, -1500.0), 120.0, 1, 1, LIVE)];
    let mut rows = rows_of(&bodies, Some(hull()));
    rows.roles[TARGET] = ROLE_SURFACE;
    let target = from_packed(
        &[
            0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 30.0, 20.0, 100.0, //
            0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 80.0, 0.0, 10.0, 20.0, 10.0,
        ],
        0.0,
    );
    if let Some(map) = rows.surfaces.as_mut() {
        Arc::make_mut(map).insert(2, Arc::new(target));
    }
    let mut run = Run::new(rows, gun(ROLE_AC));
    (run.owners[SHIP].order, run.owners[SHIP].order_aim) = (order, order_aim);
    run
}

fn look(run: &mut Run) {
    for _ in 0..=PICK_EVERY {
        run.tick();
    }
}

#[test]
fn a_gun_aims_at_the_middle_again_once_its_own_hull_no_longer_hides_it() {
    for order in [0, 2] {
        let mut run = behind_the_deck(order, None);
        run.tick();
        assert_eq!((run.mounts[0].target, run.mounts[0].aim_local), (2, TOWER), "the part that shows");
        look(&mut run);
        assert_eq!(run.mounts[0].aim_local, TOWER, "it stays there while the middle is hidden");
        run.rows.positions[TARGET] = v(0.0, 200.0, -1500.0);
        look(&mut run);
        assert_eq!((run.mounts[0].target, run.mounts[0].aim_local), (2, Vector3::ZERO), "all of it shows now");
    }
}

#[test]
fn a_part_its_captain_named_stays_the_aim() {
    let mut run = behind_the_deck(2, Some(TOWER));
    run.rows.positions[TARGET] = v(0.0, 200.0, -1500.0);
    look(&mut run);
    look(&mut run);
    assert_eq!((run.mounts[0].target, run.mounts[0].aim_local), (2, TOWER));
}
