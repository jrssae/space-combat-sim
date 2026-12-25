// A capital's way round rocks (Q148): which rocks it weighs, how it bends its course, and a seeded belt crossed with a
// simple model of its helm (test builds only, outside the kernel's engine-free guard).
use godot::builtin::Basis;

use super::*;
use crate::brain_maths::Capability;
use crate::kernels::contact::sorted_cells_into;
use crate::v3::{add, distance};

// A slow 300 m hull with no retros: 1.5 m/s^2 mains, 0.3 m/s^2 side thrusters, 6 deg/s turns.
fn spec(gravitic: bool) -> HelmSpec {
    HelmSpec {
        gravitic,
        retros: gravitic,
        weak_retros: false,
        cap: Capability {
            a_main: 1.5,
            a_retro: if gravitic { 1.5 } else { 0.0 },
            a_rcs_x: if gravitic { 1.5 } else { 0.3 },
            a_rcs_y: if gravitic { 1.5 } else { 0.3 },
            rate_max: Vector3::new(0.1, 0.1, 0.1),
            alpha_max: Vector3::new(0.02, 0.02, 0.02),
        },
    }
}

// The raider strike carrier's helm as its thrusters give it (`CapitalBrainSpec.helm_numbers`): no retros, 4 m/s^2 mains,
// 2 m/s^2 side thrusters, 36 deg/s turns.
fn carrier() -> HelmSpec {
    HelmSpec {
        gravitic: false,
        retros: false,
        weak_retros: false,
        cap: Capability {
            a_main: 4.0,
            a_retro: 0.01,
            a_rcs_x: 2.0,
            a_rcs_y: 2.0,
            rate_max: Vector3::new(0.628, 0.628, 0.628),
            alpha_max: Vector3::new(0.81, 0.52, 1.02),
        },
    }
}

const HULL_M: f64 = 150.0;
const SHIP: i64 = 1;

// Row 0 the capital at `at` moving at `velocity`, then one rock per (centre, radius); `mine` makes the last one a mine.
fn rows_with(at: Vector3, velocity: Vector3, rocks: &[(Vector3, f64)], mine: bool) -> Rows {
    let mut rows = Rows::default();
    let mut push = |id: i64, p: Vector3, v: Vector3, radius: f64, is_static: bool, is_mine: bool| {
        rows.body_ids.push(id);
        rows.ids.push(id);
        rows.faction_ix.push(0);
        rows.positions.push(p);
        rows.velocities.push(v);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(if is_static { 5 } else { 1 });
        rows.flags.push(0);
        rows.hull_ids.push(0);
        rows.handles.push(id);
        rows.rigid.push(!is_static);
        rows.is_static.push(is_static);
        rows.is_mine.push(is_mine);
        rows.hull_fraction.push(if is_static { -1.0 } else { 1.0 });
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
    };
    push(SHIP, at, velocity, HULL_M, false, false);
    for (i, &(p, radius)) in rocks.iter().enumerate() {
        push(100 + i as i64, p, Vector3::ZERO, radius, true, mine && i + 1 == rocks.len());
    }
    rows.node_count = 1;
    rows.id_rows = rows.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)).collect();
    rows.id_rows.sort();
    rows
}

// The rows' grid as the AI job builds it (5 km cells).
fn grid_of(rows: &Rows) -> Grid {
    let mut grid = Grid {
        cell_m: 5000.0,
        max_static_radius: rows.radii[1..].iter().fold(0.0, |a, &b| a.max(b)),
        ..Default::default()
    };
    sorted_cells_into(&rows.positions, grid.cell_m, &mut grid.cells);
    grid
}

fn detour_of(spec: &HelmSpec, rows: &Rows, heading: Vector3, wish: Vector3) -> Option<(Vector3, Vector3)> {
    let grid = grid_of(rows);
    detour(spec, rows, &grid, &mut Query::default(), 0, heading, wish, None, 7, None)
}

const AHEAD: Vector3 = Vector3::new(0.0, 0.0, -1.0);

#[test]
fn a_rock_dead_ahead_bends_the_course_without_slowing_it() {
    let wish = scale(AHEAD, 40.0);
    let rows = rows_with(Vector3::ZERO, wish, &[(Vector3::new(0.0, 0.0, -1200.0), 60.0)], false);
    let (heading, v) = detour_of(&spec(false), &rows, AHEAD, wish).expect("a rock on its line is gone round");
    assert!(f64::from(length(v)) >= 40.0 - 1e-3, "it turns, it does not slow: {v:?}");
    assert!(f64::from(length(sub(v, wish))) > 1.0, "the course is bent");
    assert!(dot(v, AHEAD) > 0.0, "and still ahead");
    let side = sub(v, scale(AHEAD, dot(v, AHEAD)));
    assert!(dot(normalized(heading), normalized(side)) > 0.0, "its bow turns with the course: {heading:?}");
    assert!((f64::from(length(heading)) - 1.0).abs() < 1e-4);
}

#[test]
fn a_rock_clear_of_its_line_behind_it_or_past_its_look_ahead_changes_nothing() {
    let wish = scale(AHEAD, 40.0);
    let s = spec(false);
    let look_m = look_ahead_s(&s, HULL_M) * 40.0;
    let clear = HULL_M + PAD_M + MARGIN_M + 60.0 + 30.0;
    for rock in [
        Vector3::new(clear as f32, 0.0, -1000.0),
        Vector3::new(0.0, 0.0, 1500.0),
        Vector3::new(0.0, 0.0, -(look_m as f32) - 800.0),
    ] {
        let rows = rows_with(Vector3::ZERO, wish, &[(rock, 60.0)], false);
        assert_eq!(detour_of(&s, &rows, AHEAD, wish), None, "rock at {rock:?}");
    }
}

#[test]
fn it_looks_further_ahead_than_a_fighter_and_slower_hulls_further_still() {
    let s = spec(false);
    let look = look_ahead_s(&s, HULL_M);
    assert!(look > 20.0 && look <= LOOK_MAX_S, "{look}");
    let mut slow = s;
    slow.cap.rate_max = Vector3::new(0.03, 0.03, 0.03);
    slow.cap.a_main = 0.3;
    assert!(look_ahead_s(&slow, HULL_M) > look);
}

#[test]
fn a_still_hull_or_a_mine_is_no_reason_to_steer() {
    let s = spec(false);
    let rock = (Vector3::new(0.0, 0.0, -400.0), 60.0);
    let rows = rows_with(Vector3::ZERO, Vector3::ZERO, &[rock], false);
    assert_eq!(detour_of(&s, &rows, AHEAD, Vector3::ZERO), None, "holding still");
    let wish = scale(AHEAD, 40.0);
    let rows = rows_with(Vector3::ZERO, wish, &[rock], true);
    assert_eq!(detour_of(&s, &rows, AHEAD, wish), None, "mines keep their own rules");
}

#[test]
fn a_gravitic_hull_keeps_its_told_bow_and_any_other_leans_its_bow_into_the_bend() {
    let wish = scale(AHEAD, 40.0);
    let rows = rows_with(Vector3::ZERO, wish, &[(Vector3::new(0.0, 0.0, -1200.0), 60.0)], false);
    let broadside = Vector3::new(1.0, 0.0, 0.0);
    let (heading, _) = detour_of(&spec(true), &rows, broadside, wish).unwrap();
    assert_eq!(heading, broadside);
    let (heading, v) = detour_of(&spec(false), &rows, Vector3::ZERO, wish).unwrap();
    let bend = normalized(sub(v, wish));
    let lean = f64::from(dot(heading, normalized(v))).clamp(-1.0, 1.0).acos();
    assert!(lean <= LEAN_MAX_RAD + 1e-4, "within its lean of the course: {lean}");
    assert!(dot(heading, bend) > dot(normalized(v), bend), "leaning into the bend, so its mains help");
}

#[test]
fn a_rock_the_bent_course_would_meet_is_weighed_too() {
    let wish = scale(AHEAD, 40.0);
    let first = (Vector3::new(0.0, 0.0, -1200.0), 60.0);
    let rows = rows_with(Vector3::ZERO, wish, &[first], false);
    let (_, alone) = detour_of(&spec(false), &rows, AHEAD, wish).unwrap();
    // A second rock on the line the first detour flies, off the straight one.
    let side = normalized(sub(alone, scale(AHEAD, dot(alone, AHEAD))));
    let on_bent = add(scale(normalized(alone), 2000.0), scale(side, 0.0));
    let rows = rows_with(Vector3::ZERO, wish, &[first, (on_bent, 80.0)], false);
    let (_, both) = detour_of(&spec(false), &rows, AHEAD, wish).unwrap();
    assert!(distance(both, alone) > 0.5, "the second rock changes the detour: {alone:?} -> {both:?}");
}

// --- a seeded belt crossed with a model of the helm -------------------------------------------------------------------

// A deterministic stream of units in [0, 1).
struct Lcg(u64);

impl Lcg {
    fn unit(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.0 >> 11) as f64 / (1u64 << 53) as f64
    }
}

// A belt of `count` rocks 10 to 150 m across a box 8 x 3 x 6 km centred 5 km ahead, at least 200 m apart, from `seed`.
fn belt(seed: u64, count: usize) -> Vec<(Vector3, f64)> {
    let mut rng = Lcg(seed);
    let mut rocks: Vec<(Vector3, f64)> = Vec::new();
    let mut tries = 0;
    while rocks.len() < count && tries < count * 50 {
        tries += 1;
        let p = Vector3::new(
            ((rng.unit() - 0.5) * 8000.0) as f32,
            ((rng.unit() - 0.5) * 3000.0) as f32,
            (-5000.0 + (rng.unit() - 0.5) * 6000.0) as f32,
        );
        let radius = 10.0 + 140.0 * rng.unit() * rng.unit();
        if rocks.iter().all(|&(q, r)| f64::from(distance(p, q)) - r - radius >= 200.0) {
            rocks.push((p, radius));
        }
    }
    rocks
}

// Flies a hull of `s` from `start` along -z at `speed` through `rocks` for 300 s: its bow turns at its rate toward its
// heading, its mains push only forward and its side thrusters sideways, as the helm's seek does. Returns the rocks it rammed
// (its 150 m sphere touched one) and how far it got.
fn cross(s: &HelmSpec, speed: f32, rocks: &[(Vector3, f64)], start: Vector3, steer: bool) -> (usize, f32) {
    let wish = scale(AHEAD, speed);
    let (rate, a_main, a_side) = (f64::from(s.cap.rate_max.x), s.cap.a_main, minf(s.cap.a_rcs_x, s.cap.a_rcs_y));
    let mut rows = rows_with(start, wish, rocks, false);
    let mut bow = AHEAD;
    let mut target = (AHEAD, wish);
    let mut rammed = vec![false; rocks.len()];
    let dt = 1.0 / 60.0_f32;
    for tick in 0..(300 * 60) {
        if steer && tick % 12 == 0 {
            // The grid holds the rows' places as the job's broad phase would, refreshed with them.
            let grid = grid_of(&rows);
            let previous = (target.1 != wish).then_some(target.1);
            target = detour(s, &rows, &grid, &mut Query::default(), 0, AHEAD, wish, previous, 7, None).unwrap_or((AHEAD, wish));
        }
        let (heading, velocity) = target;
        let axis = cross_unit(bow, heading);
        let angle = f64::from(dot(bow, heading)).clamp(-1.0, 1.0).acos();
        if angle > 1e-6 {
            bow = normalized(rotated(bow, axis, angle.min(rate * f64::from(dt)) as f32));
        }
        let dv = sub(velocity, rows.velocities[0]);
        let along = f64::from(dot(dv, bow));
        let push = clampf(along / HORIZON_S, 0.0, a_main);
        let side = sub(dv, scale(bow, along as f32));
        let side_len = f64::from(length(side));
        let slide = if side_len > 1e-6 { scale(side, (minf(side_len / HORIZON_S, a_side) / side_len) as f32) } else { Vector3::ZERO };
        let accel = add(scale(bow, push as f32), slide);
        rows.velocities[0] = add(rows.velocities[0], scale(accel, dt));
        rows.positions[0] = add(rows.positions[0], scale(rows.velocities[0], dt));
        for (k, &(p, radius)) in rocks.iter().enumerate() {
            if f64::from(distance(rows.positions[0], p)) < radius + HULL_M {
                rammed[k] = true;
            }
        }
    }
    (rammed.iter().filter(|&&r| r).count(), -rows.positions[0].z)
}

fn cross_unit(a: Vector3, b: Vector3) -> Vector3 {
    let c = crate::v3::cross(a, b);
    if f64::from(length(c)) > 1e-9 { normalized(c) } else { Vector3::UP }
}

// Crosses six seeded belts in three lanes each with a hull of `s` at `speed`: the rams flying straight and steering, and
// the crossings that rammed or fell short.
fn crossings(s: &HelmSpec, speed: f32) -> (usize, usize, Vec<String>) {
    let (mut before, mut after, mut failed) = (0, 0, Vec::new());
    // Four times as dense as the densest field of the escort mission.
    for seed in 1..=6_u64 {
        let rocks = belt(seed, 400);
        for x in [-1500.0_f32, 0.0, 1500.0] {
            let start = Vector3::new(x, 0.0, 0.0);
            before += cross(s, speed, &rocks, start, false).0;
            let (rams, got) = cross(s, speed, &rocks, start, true);
            after += rams;
            if rams > 0 || got <= 9000.0 {
                failed.push(format!("seed {seed} x {x}: {rams} rams, {got:.0} m"));
            }
        }
    }
    (before, after, failed)
}

#[test]
fn a_strike_carrier_crosses_seeded_belts_to_the_far_side_without_a_ram() {
    let (before, after, failed) = crossings(&carrier(), 60.0);
    println!("strike carrier, 60 m/s: {before} rams flying straight, {after} steering round");
    assert!(before > 0, "the belts are dense enough to need steering");
    assert!(failed.is_empty(), "every crossing reaches the far side with no rock rammed: {failed:?}");
}

