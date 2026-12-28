// The battle's mine layers (M10-T15, Q20), beside the kernel and outside its engine-free guard (test builds only).
use godot::builtin::Basis;

use super::*;
use crate::mine_kernels::ENERGY;
use crate::relations::{FRIENDLY, HOSTILE};
use crate::rows::{FLAG_RIGID, ROLE_COMBAT, ROLE_SURFACE};

const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;
const US: u32 = 0;
const THEM: u32 = 1;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn specs() -> [Spec; KINDS] {
    let mut s = [Spec::NONE; KINDS];
    s[ENERGY as usize] = Spec { trigger_m: 100.0, arm_s: 5.0, clear_m: 450.0, ..Spec::NONE };
    s
}

fn rows_of(bodies: &[(i64, u32, Vector3, f64)]) -> Rows {
    let mut rows = Rows::default();
    for &(body, faction, at, radius) in bodies {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(if radius > 100.0 { 1 } else { 0 });
        rows.flags.push(LIVE);
        rows.hull_ids.push(body + 1000);
        rows.handles.push(body);
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(if radius > 100.0 { ROLE_SURFACE } else { ROLE_COMBAT });
    }
    rows.node_count = bodies.len();
    rows
}

// The energy mines' mount in a G'Quan's stern.
fn layer() -> Layer {
    Layer {
        owner: 1,
        local: Vector3::ZERO,
        forward: v(0.0, 0.0, 1.0),
        kind: ENERGY,
        works: true,
        range_min_m: 0.0,
        range_m: 4000.0,
        cycle_s: 20.0,
        count: 1,
        max_in_play: 6,
        cone_cos: 45.0_f64.to_radians().cos(),
        path_s: 60.0,
        drop_mps: 20.0,
        clearance_m: 10.0,
        blast_scale: 1.0,
        trigger: None,
        next_at: 0.0,
        search_at: 0.0,
    }
}

fn lay(layers: &mut [Layer], mines: &Mines, rows: &Rows, now_s: f64) -> Vec<Lay> {
    let relations = Relations::new(2, &[FRIENDLY, HOSTILE, HOSTILE, FRIENDLY]).expect("two factions");
    let order: Vec<u32> = (0..rows.positions.len() as u32).collect();
    let owners: Vec<i32> = layers.iter().map(|l| rows.body_ids.iter().position(|&b| b == l.owner).map_or(-1, |r| r as i32)).collect();
    let view = View { rows, hull_rows: &order, owner_rows: &owners, relations: &relations, frame_velocity: Vector3::ZERO, now_s };
    let mut out = Vec::new();
    decide(layers, mines, &specs(), &view, &mut out);
    out
}

// What a G'Quan at the origin, flying ahead at 100 m/s, drops with one other ship about: at `at` flying at `velocity`.
fn before(side: u32, radius: f64, at: Vector3, velocity: Vector3) -> Vec<Lay> {
    let mut rows = rows_of(&[(1, US, Vector3::ZERO, 200.0), (2, side, at, radius)]);
    rows.velocities[0] = v(0.0, 0.0, -100.0);
    rows.velocities[1] = velocity;
    lay(&mut [layer()], &Mines::default(), &rows, 1.0)
}

#[test]
fn an_energy_mine_is_left_behind_before_a_warship_that_gives_chase() {
    let out = before(THEM, 300.0, v(0.0, 0.0, 2500.0), v(0.0, 0.0, -130.0));
    assert_eq!(out.len(), 1);
    let l = out[0];
    assert_eq!((l.kind, l.from), (ENERGY, v(0.0, 0.0, 10.0)));
    assert_eq!(l.vel, v(0.0, 0.0, -80.0), "it falls behind its ship at 20 m/s, whoever chases");
    assert_eq!(before(THEM, 300.0, v(900.0, 0.0, 2500.0), v(0.0, 0.0, -130.0)).len(), 1, "one off to the side of its wake is chasing too");
    for (what, side, radius, at, velocity) in [
        ("a warship falling back", THEM, 300.0, v(0.0, 0.0, 2500.0), v(0.0, 0.0, -50.0)),
        ("one that is there before the mine is live", THEM, 300.0, v(0.0, 0.0, 2500.0), v(0.0, 0.0, -230.0)),
        ("one too far off", THEM, 300.0, v(0.0, 0.0, 4500.0), v(0.0, 0.0, -130.0)),
        ("a fighter", THEM, 8.0, v(0.0, 0.0, 2500.0), v(0.0, 0.0, -300.0)),
        ("a friend", US, 300.0, v(0.0, 0.0, 2500.0), v(0.0, 0.0, -130.0)),
    ] {
        assert!(before(side, radius, at, velocity).is_empty(), "none for {what}");
    }
}

#[test]
fn an_energy_mine_is_left_across_a_warships_path() {
    // Abeam, 3.9 km off: one that heads for the place, one that passes 1 km astern of it, and one that is there before the mine is armed.
    let cross = |aside: f32, near: f32, speed: f32| before(THEM, 300.0, v(near, 0.0, aside), v(-speed, 0.0, -80.0));
    assert_eq!(cross(0.0, 3900.0, 150.0).len(), 1);
    assert_eq!(cross(-350.0, 3900.0, 150.0).len(), 1, "passing 50 m from its hull");
    assert!(cross(-1000.0, 3900.0, 150.0).is_empty());
    assert!(cross(0.0, 600.0, 150.0).is_empty(), "too soon");
    assert!(cross(0.0, 3900.0, 30.0).is_empty(), "in 130 s: too late");
}

#[test]
fn the_two_mounts_of_a_ship_share_its_cap() {
    let mut rows = rows_of(&[(1, US, Vector3::ZERO, 200.0), (2, THEM, v(0.0, 0.0, 2500.0), 300.0)]);
    rows.velocities[1] = v(0.0, 0.0, -50.0);
    let mut mines = Mines::default();
    for _ in 0..5 {
        mines.lay(None, ENERGY, US, Vector3::ZERO, Vector3::ZERO, crate::mine_kernels::DORMANT, 0.0, &specs()[ENERGY as usize], 1);
    }
    let mut layers = [layer(), layer()];
    assert_eq!(lay(&mut layers, &mines, &rows, 1.0).len(), 1, "five there, one more");
    assert_eq!(lay(&mut [layer(), layer()], &Mines::default(), &rows, 1.0).len(), 2);
}

#[test]
fn a_mount_that_lays_several_drops_them_side_by_side_and_never_past_its_cap() {
    let mut rows = rows_of(&[(1, US, Vector3::ZERO, 100.0), (2, THEM, v(0.0, 0.0, 2500.0), 300.0)]);
    rows.velocities[1] = v(0.0, 0.0, -50.0);
    let mut four = layer();
    four.count = 4;
    let out = lay(&mut [four.clone()], &Mines::default(), &rows, 1.0);
    assert_eq!(out.len(), 4, "four a drop");
    let xs: Vec<f32> = out.iter().map(|l| l.from.x).collect();
    assert!(xs.windows(2).all(|w| w[0] < w[1]), "dropped side by side: {xs:?}");
    let mut mines = Mines::default();
    for _ in 0..4 {
        mines.lay(None, ENERGY, US, Vector3::ZERO, v(0.0, 0.0, 20.0), crate::mine_kernels::DORMANT, 0.0, &specs()[ENERGY as usize], 1);
    }
    assert_eq!(lay(&mut [four], &mines, &rows, 1.0).len(), 2, "6 in play at most: four there, two more");
}

#[test]
fn a_disabled_ship_or_a_lost_mount_lays_nothing() {
    let mut rows = rows_of(&[(1, US, Vector3::ZERO, 100.0), (2, THEM, v(0.0, 0.0, 2500.0), 300.0)]);
    rows.velocities[1] = v(0.0, 0.0, -50.0);
    rows.flags[0] |= FLAG_DISABLED;
    let mut layers = [layer()];
    assert!(lay(&mut layers, &Mines::default(), &rows, 1.0).is_empty());
    rows.flags[0] = LIVE;
    layers[0].works = false;
    assert!(lay(&mut layers, &Mines::default(), &rows, 2.0).is_empty());
    layers[0].works = true;
    assert_eq!(lay(&mut layers, &Mines::default(), &rows, 2.0).len(), 1);
}

#[test]
fn a_layer_on_the_trigger_drops_when_it_is_pulled_with_nobody_astern() {
    let mut rows = rows_of(&[(1, US, Vector3::ZERO, 100.0), (2, THEM, v(0.0, 0.0, 2500.0), 300.0)]);
    rows.velocities[1] = v(0.0, 0.0, -50.0);
    let mut layers = [layer()];
    layers[0].trigger = Some(OnTrigger { mode: 4, held: false, target: 0, ..OnTrigger::default() });
    assert!(lay(&mut layers, &Mines::default(), &rows, 1.0).is_empty(), "a hostile astern is the pilot's business");
    let alone = rows_of(&[(1, US, Vector3::ZERO, 100.0)]);
    layers[0].trigger = Some(OnTrigger { mode: 4, held: true, target: 0, ..OnTrigger::default() });
    let out = lay(&mut layers, &Mines::default(), &alone, 2.0);
    assert_eq!((out.len(), out[0].vel), (1, v(0.0, 0.0, 20.0)), "dropped as slowly as by itself, never launched");
    assert!(lay(&mut layers, &Mines::default(), &alone, 10.0).is_empty(), "its cycle holds");
}
