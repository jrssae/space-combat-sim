use super::*;
use crate::capital_gun_arcs::Arc;
use crate::capital_gun_kernels::GunSpec;
use crate::relations::Relations;
use crate::rows::Rows;

const DT: f64 = 1.0 / 60.0;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// Our ship (body 1) at the origin and a hostile one (body 2) at `target`.
fn rows(target: Vector3) -> Rows {
    let mut rows = Rows::default();
    for (body, at) in [(1, Vector3::ZERO), (2, target)] {
        rows.body_ids.push(body);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
    }
    rows
}

// A turret on the hull's top that turns all the way round, its beam 6 m over its pin, its barrels resting ahead.
fn turret(id: i64) -> Mount {
    let spec = GunSpec { traverse_rad_s: 2.0, elevation_rad_s: 2.0, ..GunSpec::default() };
    let mut m = Mount::new(1, id, v(0.0, 20.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 100f64.to_radians(), false, 0.0, spec);
    (m.azimuth, m.elevation) = (0.0, 0.0);
    m.arc = Some(Arc::new(std::f64::consts::PI, 70f64.to_radians(), 0.0));
    m.fold = Some(Fold::new(2.0, v(0.0, 6.0, -25.0)));
    m
}

struct Run {
    mounts: Vec<Mount>,
    owner: Owner,
    rows: Rows,
}

impl Run {
    fn new(target: Vector3) -> Run {
        Run { mounts: vec![turret(1), turret(2)], owner: Owner { body: 1, bodies: vec![1], ..Owner::default() }, rows: rows(target) }
    }

    fn seconds(&mut self, s: f64) {
        let rows = &self.rows;
        let world = GunWorld {
            rows,
            hull_rows: &[],
            owner_rows: &[0],
            relations: &Relations::default(),
            row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
            rest: Vector3::ZERO,
            tier_targets: false,
        };
        for _ in 0..(s / DT).round() as usize {
            step(&mut self.mounts, std::slice::from_ref(&self.owner), &[0, 0], &world, DT);
            for m in &mut self.mounts {
                arcs::idle(m, DT);
            }
        }
    }

    fn up(&self) -> [f64; 2] {
        [0, 1].map(|k| self.mounts[k].fold.unwrap().up)
    }
}

#[test]
fn all_of_a_ships_turrets_rise_when_one_has_a_target_and_fold_after_a_quiet_while() {
    let mut run = Run::new(v(500.0, 300.0, -2000.0));
    run.seconds(5.0);
    assert_eq!(run.up(), [0.0, 0.0], "folded in peace");
    run.mounts[0].fold.as_mut().unwrap().lead = 2;
    run.seconds(1.0);
    assert!(run.up().iter().all(|u| (u - 0.5).abs() < 0.02), "half way in half its time: {:?}", run.up());
    assert_eq!(run.mounts[0].azimuth, 0.0, "it does not turn before it is up");
    run.seconds(3.0);
    assert_eq!(run.up(), [1.0, 1.0]);
    assert!(run.mounts[0].is_up() && run.mounts[0].azimuth.abs() > 0.2, "up, it turns to its target");
    run.mounts[0].fold.as_mut().unwrap().lead = 0;
    run.seconds(11.0);
    assert_eq!(run.up(), [1.0, 1.0], "still up a while after");
    run.seconds(15.0);
    assert_eq!(run.up(), [0.0, 0.0]);
    assert!(run.mounts[0].azimuth.abs() < 1e-3, "it turned back to its rest first");
}

#[test]
fn a_target_of_the_ship_raises_them_too_and_a_mount_that_never_folds_is_always_up() {
    let mut run = Run::new(v(0.0, 0.0, -9000.0));
    run.owner.order = 2;
    run.seconds(2.1);
    assert_eq!(run.up(), [1.0, 1.0]);
    run.mounts[0].fold = None;
    assert!(run.mounts[0].is_up());
}

#[test]
fn the_beam_itself_lies_on_the_target_not_the_pin() {
    let target = v(700.0, 900.0, -1500.0);
    let mut run = Run::new(target);
    run.mounts[0].fold.as_mut().unwrap().lead = 2;
    run.seconds(6.0);
    let (at, way) = run.mounts[0].beam_line();
    let to = sub(target, at);
    let miss = length(sub(to, scale(way, dot(to, way))));
    assert!(miss < 0.5, "the beam passes {miss} m from the middle of its target");
}

#[test]
fn a_shot_to_stop_comes_before_the_beams_target() {
    let mut run = Run::new(v(2000.0, 20.0, 0.0));
    run.mounts[0].fold.as_mut().unwrap().lead = 2;
    run.seconds(6.0);
    let was = run.mounts[0].azimuth;
    for _ in 0..60 {
        run.mounts[0].arc.as_mut().unwrap().want = Some((-was, 0.0));
        run.seconds(DT);
    }
    assert!((run.mounts[0].azimuth - was).abs() > 1.0, "it turned to the shot");
}
