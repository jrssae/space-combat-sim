// What a hunting ship's turrets take, and what its battery sees coming.
use godot::builtin::Basis;

use super::*;
use crate::kernels::contact::sorted_cells_into;
use crate::relations::{FRIENDLY, NEUTRAL};
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_RIGID};
use crate::turret_kernels::{LINE_LIFT_M, PICK_REACH};

const OWN: i64 = 1;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// Factions: 0 the ship's, 1 hostile to it, 2 neutral.
fn table() -> Relations {
    Relations::new(3, &[FRIENDLY, HOSTILE, NEUTRAL, HOSTILE, FRIENDLY, HOSTILE, NEUTRAL, HOSTILE, FRIENDLY]).expect("three factions")
}

fn rows_of(ships: &[(i64, u32, Vector3)]) -> Rows {
    let mut rows = Rows::default();
    for &(body, faction, at) in ships {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.radii.push(8.0);
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.reach.push(0.0);
        rows.faction_ix.push(faction);
        rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
        rows.kinds.push(0);
        rows.roles.push(0);
    }
    rows
}

fn picked(rows: &Rows, hull: &[Volume]) -> i64 {
    let mut grid = Grid { cell_m: 5000.0, ..Grid::default() };
    sorted_cells_into(&rows.positions, grid.cell_m, &mut grid.cells);
    let m = PickMount {
        slot: 0,
        stamp: 1,
        body: OWN,
        faction_ix: 0,
        local: v(0.0, 10.0, 0.0),
        up: v(0.0, 1.0, 0.0),
        min_elevation: 0.0,
        reach_m: 1500.0 * PICK_REACH,
        kind: crate::grid_kernels::MOUNT_TURRET,
        line_lift_m: LINE_LIFT_M,
        limits: None,
        only: 0,
        lead: None,
        avoid: 0,
    };
    let find = |b| rows.body_ids.iter().position(|&x| x == b).map_or(-1, |r| r as i64);
    pick(rows, &find, &m, &table(), hull, &grid, &mut Query::default(), &mut Vec::new())
}

fn slab(half: [f64; 3]) -> Volume {
    Volume::new(false, Basis::IDENTITY, Vector3::ZERO, half)
}

#[test]
fn a_hunting_turret_takes_the_nearest_hostile_that_never_fired() {
    let mut rows = rows_of(&[(OWN, 0, Vector3::ZERO), (2, 1, v(0.0, 600.0, 0.0)), (3, 1, v(0.0, 400.0, 0.0)), (4, 2, v(0.0, 100.0, 0.0)), (5, 0, v(0.0, 90.0, 0.0))]);
    assert_eq!(picked(&rows, &[]), 3, "the nearest hostile, no neutral and no friend");
    rows.flags[2] |= FLAG_DISABLED;
    assert_eq!(picked(&rows, &[]), 2, "one that fights before one that cannot");
    rows.flags[1] = FLAG_RIGID;
    assert_eq!(picked(&rows, &[]), 3, "the wreck once nobody else is left");
}

#[test]
fn a_hunting_turret_leaves_what_it_cannot_reach_or_its_own_hull_hides() {
    let hull = [slab([30.0, 9.0, 60.0])];
    assert_eq!(picked(&rows_of(&[(OWN, 0, Vector3::ZERO), (2, 1, v(0.0, 3000.0, 0.0))]), &hull), 0, "out of reach");
    let below = rows_of(&[(OWN, 0, Vector3::ZERO), (2, 1, v(0.0, -500.0, 0.0)), (3, 1, v(0.0, 900.0, 0.0))]);
    assert_eq!(picked(&below, &hull), 3, "the one in sight, not the nearer one under the ship");
    assert_eq!(picked(&rows_of(&[(OWN, 0, Vector3::ZERO), (2, 1, v(0.0, -500.0, 0.0))]), &hull), 0, "nothing through its own hull");
}

fn bolts_of(list: &[(u32, Vector3, Vector3)]) -> Bolts {
    let mut b = Bolts::default();
    for (k, &(faction, at, velocity)) in list.iter().enumerate() {
        b.ids.push(-(k as i64) - 1);
        b.positions.push(at);
        b.velocities.push(velocity);
        b.last_steps.push(Vector3::ZERO);
        b.faction_ix.push(faction);
        b.shooters.push(9);
        b.kinds.push(crate::intercept_kernels::KIND_BOLT);
        b.radii.push(0.3);
        b.damage.push(6.0);
        b.expires_at.push(5.0);
        b.spent.push(false);
    }
    b
}

#[test]
fn a_battery_sees_hostile_shots_that_will_meet_its_ship_and_no_others() {
    let rows = rows_of(&[(OWN, 0, Vector3::ZERO)]);
    let hull = [slab([10.0, 10.0, 50.0]), Volume::new(true, Basis::IDENTITY, v(0.0, 0.0, 80.0), [20.0, 5.0, 0.0])];
    let bolts = bolts_of(&[
        (1, v(0.0, 0.0, -650.0), v(0.0, 0.0, 300.0)),  // onto the bow, 600 m away
        (1, v(40.0, 0.0, -650.0), v(0.0, 0.0, 300.0)), // past it
        (0, v(0.0, 0.0, -650.0), v(0.0, 0.0, 300.0)),  // a friend's
        (1, v(400.0, 0.0, 80.0), v(-300.0, 0.0, 0.0)), // onto the capsule
        (1, v(0.0, 0.0, -650.0), v(0.0, 0.0, -300.0)), // on its way out
    ]);
    let mut out = Vec::new();
    incoming(&rows, 0, &hull, &bolts, 0, &table(), Vector3::ZERO, 1500.0, 0.0, &mut out);
    assert_eq!(out.iter().map(|c| c.bolt).collect::<Vec<_>>(), vec![0, 3]);
    assert!((out[0].hit_in_s - 2.0).abs() < 0.01, "{}", out[0].hit_in_s);
    assert!((out[1].hit_in_s - 395.0 / 300.0).abs() < 0.05, "{}", out[1].hit_in_s);
}
