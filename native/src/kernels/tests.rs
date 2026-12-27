// The kernels' unit tests (M5-T33): the ram pass's sphere reject against the sphere test it stands in for.
use godot::builtin::{Basis, Vector3};

use super::flight;
use super::ram::{cannot_reach, clearly_apart};
use crate::rows::{FLAG_RIGID, Rows};

// Two rows: positions, velocities, radii, and whether each is a rigid body.
fn pair(at: [Vector3; 2], v: [Vector3; 2], radii: [f64; 2], rigid: [bool; 2]) -> Rows {
    Rows {
        positions: at.to_vec(),
        velocities: v.to_vec(),
        radii: radii.to_vec(),
        flags: rigid
            .iter()
            .map(|&r| if r { FLAG_RIGID } else { 0 })
            .collect(),
        ..Rows::default()
    }
}

// The closest the two spheres' centres come over the tick, sampled finely along the relative path.
fn nearest(rows: &Rows, delta: f64) -> f64 {
    let start = |j: usize| {
        let (p, v) = (rows.positions[j], rows.velocities[j]);
        let back = if rows.flags[j] & FLAG_RIGID != 0 {
            0.0
        } else {
            delta
        };
        [
            f64::from(p.x) - f64::from(v.x) * back,
            f64::from(p.y) - f64::from(v.y) * back,
            f64::from(p.z) - f64::from(v.z) * back,
        ]
    };
    let (a, b) = (start(0), start(1));
    let (va, vb) = (rows.velocities[0], rows.velocities[1]);
    let mut best = f64::INFINITY;
    for step in 0..=2000 {
        let t = delta * f64::from(step) / 2000.0;
        let dx = a[0] - b[0] + f64::from(va.x - vb.x) * t;
        let dy = a[1] - b[1] + f64::from(va.y - vb.y) * t;
        let dz = a[2] - b[2] + f64::from(va.z - vb.z) * t;
        best = best.min((dx * dx + dy * dy + dz * dz).sqrt());
    }
    best
}

fn next(state: &mut u64) -> f32 {
    *state = state
        .wrapping_mul(6_364_136_223_846_793_005)
        .wrapping_add(1_442_695_040_888_963_407);
    ((*state >> 40) as f32) / (1u64 << 24) as f32 * 2.0 - 1.0
}

#[test]
fn a_pair_is_clearly_apart_only_when_its_spheres_never_come_near() {
    let delta = 1.0 / 60.0;
    let mut seed = 33u64;
    let (mut apart, mut near) = (0, 0);
    for _ in 0..20_000 {
        let origin = Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 40_000.0;
        let offset = Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 60.0;
        let v = [
            Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 900.0,
            Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 900.0,
        ];
        let radii = [
            f64::from(next(&mut seed).abs()) * 30.0,
            f64::from(next(&mut seed).abs()) * 30.0,
        ];
        let rigid = [next(&mut seed) > 0.0, next(&mut seed) > -0.5];
        let rows = pair([origin + offset, origin], v, radii, rigid);
        let gap = nearest(&rows, delta) - radii[0] - radii[1];
        if clearly_apart(&rows, 0, 1, delta) {
            apart += 1;
            assert!(
                gap > 0.04,
                "said apart with the spheres {gap} m from touching"
            );
        } else {
            near += 1;
            assert!(gap < 1.0, "kept a pair whose spheres stay {gap} m apart");
        }
        assert_eq!(
            clearly_apart(&rows, 1, 0, delta),
            clearly_apart(&rows, 0, 1, delta)
        );
    }
    assert!(
        apart > 2000 && near > 2000,
        "both answers seen: {apart} apart, {near} near"
    );
}

#[test]
fn a_row_that_is_not_a_number_is_never_clearly_apart() {
    let rows = pair(
        [
            Vector3::new(f32::NAN, 0.0, 0.0),
            Vector3::new(9000.0, 0.0, 0.0),
        ],
        [Vector3::ZERO, Vector3::ZERO],
        [5.0, 5.0],
        [true, true],
    );
    assert!(!clearly_apart(&rows, 0, 1, 1.0 / 60.0));
    let wide = pair(
        [Vector3::ZERO, Vector3::new(9000.0, 0.0, 0.0)],
        [Vector3::ZERO, Vector3::ZERO],
        [f64::INFINITY, 5.0],
        [true, false],
    );
    assert!(!clearly_apart(&wide, 0, 1, 1.0 / 60.0));
}

// `RamResolver._sphere_reaches` as the resolver runs it, in 32 bits: the first hull's sphere (padded 0.05 m), swept in
// the second's frame, against the second's box; touching edges do not count.
fn resolver_reaches(rows: &Rows, delta: f32, radius: f32, low: [f32; 3], high: [f32; 3]) -> bool {
    let start = |j: usize| {
        if rows.flags[j] & FLAG_RIGID != 0 {
            rows.positions[j]
        } else {
            rows.positions[j] - rows.velocities[j] * delta
        }
    };
    let end = |j: usize| {
        if rows.flags[j] & FLAG_RIGID != 0 {
            rows.positions[j] + rows.velocities[j] * delta
        } else {
            rows.positions[j]
        }
    };
    let to_second = rows.bases[1].transposed();
    let second_move = end(1) - start(1);
    let centre = to_second * (start(0) - start(1));
    let moved = to_second * (end(0) - start(0) - second_move);
    let r = radius + 0.05;
    let c = [centre.x, centre.y, centre.z];
    let m = [moved.x, moved.y, moved.z];
    (0..3).all(|k| {
        let lo = (c[k] - r).min(c[k] - r + m[k]);
        let hi = (c[k] + r).max(c[k] + r + m[k]);
        lo < high[k] && hi > low[k]
    })
}

#[test]
fn a_sphere_cannot_reach_a_box_only_where_the_resolvers_test_says_no() {
    use godot::builtin::{Basis, EulerOrder};
    let delta = 1.0 / 60.0;
    let mut seed = 4401u64;
    let (mut out, mut within) = (0, 0);
    for _ in 0..20_000 {
        let origin = Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 30_000.0;
        let offset = Vector3::new(
            next(&mut seed) * 500.0,
            next(&mut seed) * 120.0,
            next(&mut seed) * 250.0,
        );
        let v = [
            Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 400.0,
            Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 30.0,
        ];
        let rigid = [true, next(&mut seed) > -0.5];
        let mut rows = pair([origin + offset, origin], v, [9.0, 614.0], rigid);
        let turn = Vector3::new(next(&mut seed), next(&mut seed), next(&mut seed)) * 3.0;
        rows.bases = vec![Basis::IDENTITY, Basis::from_euler(EulerOrder::YXZ, turn)];
        let radius = 5.0 + next(&mut seed).abs() * 10.0;
        let half = [
            60.0 + next(&mut seed).abs() * 500.0,
            20.0 + next(&mut seed).abs() * 100.0,
            40.0 + next(&mut seed).abs() * 200.0,
        ];
        let low = [-half[0], -half[1] + 10.0, -half[2]];
        let high = [half[0], half[1] + 10.0, half[2]];
        let wide = |b: [f32; 3]| [f64::from(b[0]), f64::from(b[1]), f64::from(b[2])];
        let said = cannot_reach(&rows, 0, 1, delta, f64::from(radius), wide(low), wide(high));
        let reaches = resolver_reaches(&rows, delta as f32, radius, low, high);
        if said {
            out += 1;
            assert!(
                !reaches,
                "said out of reach where the resolver's test passes"
            );
        } else {
            within += 1;
        }
        // The room is small: a sphere half a metre larger that still cannot reach by the resolver's test is rejected.
        if !said && !resolver_reaches(&rows, delta as f32, radius + 0.5, low, high) {
            panic!("kept a pair the resolver rejects with half a metre to spare");
        }
    }
    assert!(
        out > 2000 && within > 2000,
        "both answers seen: {out} out, {within} within"
    );
}

#[test]
fn a_hull_with_no_box_or_no_number_is_left_to_the_resolver() {
    let mut rows = pair(
        [Vector3::new(900.0, 0.0, 0.0), Vector3::ZERO],
        [Vector3::ZERO, Vector3::ZERO],
        [9.0, 600.0],
        [true, true],
    );
    rows.bases = vec![godot::builtin::Basis::IDENTITY; 2];
    let d = 1.0 / 60.0;
    assert!(cannot_reach(&rows, 0, 1, d, 9.0, [-100.0; 3], [100.0; 3]));
    assert!(!cannot_reach(
        &rows,
        0,
        1,
        d,
        9.0,
        [-100.0; 3],
        [900.0, 100.0, 100.0]
    ));
    assert!(!cannot_reach(
        &rows,
        0,
        1,
        d,
        f64::NAN,
        [-100.0; 3],
        [100.0; 3]
    ));
    assert!(!cannot_reach(
        &rows,
        0,
        1,
        d,
        9.0,
        [f64::NAN; 3],
        [100.0; 3]
    ));
    assert!(!cannot_reach(&rows, 0, 1, d, 9.0, [100.0; 3], [-100.0; 3]));
}

#[test]
fn a_static_shift_moves_only_the_owners_rows_by_the_same_32_bit_sum() {
    use super::statics::shift_owned;
    let mut seed = 71u64;
    let start: Vec<Vector3> = (0..500)
        .map(|_| Vector3::new(next(&mut seed) * 9.0e4, next(&mut seed) * 2.0e4, next(&mut seed) * 9.0e4))
        .collect();
    let worlds: Vec<i64> = (0..500).map(|i| if i % 5 == 0 { 0 } else { 42 }).collect();
    let offset = Vector3::new(-180.25, 0.003, 4999.9);
    let mut positions = start.clone();
    assert_eq!(shift_owned(&mut positions, &worlds, 42, offset), 400);
    for i in 0..500 {
        if worlds[i] == 42 {
            // The same bits as GDScript's `positions[s] += offset` on a 32-bit Vector3.
            let want = start[i] + offset;
            assert_eq!(positions[i].x.to_bits(), want.x.to_bits());
            assert_eq!(positions[i].y.to_bits(), want.y.to_bits());
            assert_eq!(positions[i].z.to_bits(), want.z.to_bits());
        } else {
            assert_eq!(positions[i], start[i], "a row of another world stays");
        }
    }
    assert_eq!(shift_owned(&mut positions, &worlds, 7, offset), 0, "no row of world 7");
}

#[test]
fn a_static_shift_with_columns_out_of_step_moves_nothing() {
    use super::statics::shift_owned;
    let mut positions = vec![Vector3::new(1.0, 2.0, 3.0); 3];
    assert_eq!(shift_owned(&mut positions, &[1, 1], 1, Vector3::ONE), 0);
    assert_eq!(positions, vec![Vector3::new(1.0, 2.0, 3.0); 3]);
}

// M6-T08: a ship's flight read against its reference's rest velocity.
fn flight_body() -> flight::Body {
    let spec = flight::Spec {
        mass: 48_000.0,
        pod_main_thrust: 360_000.0,
        pod_retro_thrust: 180_000.0,
        assist_gain_k: 2.0,
        pod_yaw_gain: 0.5,
        pod_yaw_deadzone: 0.05,
        pod_yaw_smoothing_s: 0.2,
        brake_gain_k: 1.5,
        exhaust_velocity: 0.0,
        speed_limit_mps: 9999.0,
        assist_speed_max_mps: 5000.0,
        inertia: Vector3::new(4.0e5, 5.0e5, 3.0e5),
        rcs_force_max: Vector3::new(6.0e4, 6.0e4, 6.0e4),
        rcs_torque_max: Vector3::new(1.0e5, 1.0e5, 1.0e5),
        rate_max_rad: Vector3::new(1.0, 1.0, 1.0),
    };
    let (main, retro) = (Vector3::new(0.0, 0.0, 1.0), Vector3::new(0.0, 0.0, -1.0));
    flight::Body {
        main_total: spec.pod_main_thrust * 2.0,
        retro_total: spec.pod_retro_thrust * 2.0,
        spec,
        nozzle_groups: vec![0, 1, 2, 3],
        nozzle_positions: vec![
            Vector3::new(4.0, 0.0, 5.0),
            Vector3::new(-4.0, 0.0, 5.0),
            Vector3::new(4.0, 0.0, -5.0),
            Vector3::new(-4.0, 0.0, -5.0),
        ],
        nozzle_exhausts: vec![main, main, retro, retro],
        torque_axes: [Vector3::ZERO; flight::GROUPS],
        trims: true,
    }
}

// A turn under full thrust shuts a side down only where its engines turn the ship; a long hull's burn on.
#[test]
fn a_side_is_trimmed_only_where_its_engines_turn_the_ship() {
    let cmd = flight::Cmd {
        brake: false,
        levels: [1.0, 1.0, 0.0, 0.0],
        rot: Vector3::new(0.0, 1.0, 0.0),
        ..brake()
    };
    for (arm, trimmed) in [(4.0, true), (0.01, false)] {
        let mut body = flight_body();
        body.torque_axes = [arm, -arm, -arm, arm].map(|y| Vector3::new(0.0, y, 0.0));
        body.trims = flight::trims(&body.spec, &body.torque_axes);
        assert_eq!(body.trims, trimmed, "arm {arm}");
        let mut pod_yaw = 0.0;
        let out = flight::compute(&body, &mut pod_yaw, &cmd, Vector3::ZERO, Vector3::ZERO, Vector3::ZERO, true, 1.0 / 60.0,
            flight::Drive::Full);
        assert_eq!(out.levels[0] < 1.0, trimmed, "arm {arm}");
        assert_eq!(out.levels[1], 1.0, "the side that helps the turn burns on");
        assert_eq!(out.trim > 0.0, trimmed);
    }
}

fn fly_once(cmd: &flight::Cmd, v: Vector3, env: Vector3, rest: flight::Rest) -> flight::Applied {
    let mut pod_yaw = 0.0;
    let mut forces = Vec::new();
    flight::tick(&flight_body(), &mut pod_yaw, cmd, &Basis::IDENTITY, v, Vector3::ZERO, env, rest, true, 1.0 / 60.0, flight::Drive::Full,
        &mut forces)
}

fn brake() -> flight::Cmd {
    flight::Cmd {
        levels: [0.0; flight::GROUPS],
        strafe: Vector3::ZERO,
        rot: Vector3::ZERO,
        track_dir_b: Vector3::ZERO,
        track_rate_b: Vector3::ZERO,
        face_dir_b: Vector3::ZERO,
        brake: true,
        autotrack: false,
    }
}

#[test]
fn the_brake_stops_a_ship_against_its_reference_not_the_frame() {
    let v = Vector3::new(30.0, -4.0, -2500.0);
    let env = Vector3::new(0.0, -0.2, 0.05);
    let moving = fly_once(&brake(), v, env, flight::Rest { velocity: v, accel: env });
    let still = fly_once(&brake(), Vector3::ZERO, Vector3::ZERO, flight::Rest::ZERO);
    assert_eq!(moving.out_vectors[0], moving.env_force, "at rest against its reference, falling with it: no thrust, only the pull");
    assert_eq!(moving.out_vectors[2], still.out_vectors[2], "the pods do what they do for a ship at rest");
    let against_frame = fly_once(&brake(), v, env, flight::Rest::ZERO);
    assert!(against_frame.out_vectors[2].z > 1.0e5, "against the frame its retros fire hard ({})", against_frame.out_vectors[2]);
}

#[test]
fn with_no_rest_the_flight_keeps_its_bits_and_the_ceiling_rides_on_the_rest() {
    let v = Vector3::new(120.0, 7.5, -9000.0);
    let cmd = flight::Cmd { brake: false, levels: [1.0, 1.0, 0.0, 0.0], ..brake() };
    let plain = fly_once(&cmd, v, Vector3::ZERO, flight::Rest::ZERO);
    let zero = fly_once(&cmd, v, Vector3::ZERO, flight::Rest { velocity: Vector3::ZERO, accel: Vector3::ZERO });
    assert_eq!(plain.out_vectors, zero.out_vectors);
    // 9 000 m/s against the frame but 1 000 against a reference moving at 8 000: the fade leaves almost all the thrust.
    let rest = flight::Rest { velocity: Vector3::new(0.0, 0.0, -8000.0), accel: Vector3::ZERO };
    let on_rest = fly_once(&cmd, v, Vector3::ZERO, rest);
    assert!(on_rest.out_vectors[0].length() > 1.5 * plain.out_vectors[0].length(), "the fade reads the speed against the rest");
    // 12 000 m/s against the frame: cut to 9 999 on top of the rest.
    let fast = Vector3::new(0.0, 0.0, -18_000.0);
    let cut = fly_once(&cmd, fast, Vector3::ZERO, rest).clamped.expect("over the ceiling against the rest");
    assert!((f64::from(cut.z) + 17_999.0).abs() < 0.01, "8 000 + 9 999 ({})", cut.z);
    assert!(fly_once(&cmd, Vector3::new(0.0, 0.0, -15_000.0), Vector3::ZERO, rest).clamped.is_none());
}

// M6-T21: which rocks live as Jolt bodies.
fn rock_rows(at: &[Vector3], v: &[Vector3], radii: &[f64], rigid: &[bool]) -> (Rows, Vec<u32>) {
    let rows = Rows {
        positions: at.to_vec(),
        velocities: v.to_vec(),
        radii: radii.to_vec(),
        flags: rigid.iter().map(|&r| if r { FLAG_RIGID } else { 0 }).collect(),
        ..Rows::default()
    };
    let hull_rows = (0..at.len() as u32).collect();
    (rows, hull_rows)
}

// One stream step with the reaches `hull_spheres` makes (0.25 s, 20 m), the keep reach 10 % wider, no hold.
fn stream_step(stream: &mut super::rock_stream::Stream, rows: &Rows, hull_rows: &[u32], origin: Vector3, rest: Vector3)
        -> Vec<i64> {
    use super::rock_stream::hull_spheres;
    let (mut mids, mut reach) = (Vec::new(), Vec::new());
    hull_spheres(rows, hull_rows, origin, &Basis::IDENTITY, rest, 0.25, 20.0, &mut mids, &mut reach);
    let mut changes = Vec::new();
    stream.step(&mids, &reach, 1.1, 0, &mut changes);
    changes
}

#[test]
fn a_rock_lives_while_a_rigid_hull_could_reach_it_and_leaves_past_the_hysteresis() {
    let mut stream = super::rock_stream::Stream::default();
    assert!(stream.reset(&[Vector3::new(0.0, 0.0, -200.0), Vector3::new(5_000.0, 0.0, 0.0)], &[40.0, 40.0]));
    // A 10 m ship at rest 300 m from the first rock: 300 > 40 + 10 + 20, so nothing lives.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, 100.0)], &[Vector3::ZERO], &[10.0], &[true]);
    assert!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, Vector3::ZERO).is_empty());
    // At 400 m/s toward it the 0.25 s look covers 100 m: the reach is 50 + 10 + 20 = 80 m round a point 50 m on, so
    // 300 - 50 = 250 m is still out of it.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, 100.0)], &[Vector3::new(0.0, 0.0, -400.0)], &[10.0], &[true]);
    assert!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, Vector3::ZERO).is_empty());
    // 60 m from the rock's centre at rest: promoted, the far rock not.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, -140.0)], &[Vector3::ZERO], &[10.0], &[true]);
    assert_eq!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, Vector3::ZERO), vec![0]);
    assert!(stream.live[0] && !stream.live[1]);
    // Just past the promotion reach (70 m) but inside the demotion reach (40 + 30 * 1.1 = 73 m): it stays.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, -128.0)], &[Vector3::ZERO], &[10.0], &[true]);
    assert!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, Vector3::ZERO).is_empty());
    assert!(stream.live[0], "held by the hysteresis");
    // Out past it: demoted.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, -100.0)], &[Vector3::ZERO], &[10.0], &[true]);
    assert_eq!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, Vector3::ZERO), vec![-1]);
    assert_eq!(stream.live_count(), 0);
}

#[test]
fn a_rock_stream_reads_hulls_in_the_owners_frame_against_the_rocks_motion_and_skips_rows_out_of_jolt() {
    use super::rock_stream::hull_spheres;
    let mut stream = super::rock_stream::Stream::default();
    stream.reset(&[Vector3::ZERO], &[40.0]);
    // The owner moved 10 km along x: a ship 60 m from the rock in the owner's frame stands at x = 10 000 locally.
    let (rows, hulls) = rock_rows(&[Vector3::new(10_000.0, 0.0, 60.0)], &[Vector3::ZERO], &[10.0], &[true]);
    let origin = Vector3::new(10_000.0, 0.0, 0.0);
    assert_eq!(stream_step(&mut stream, &rows, &hulls, origin, Vector3::ZERO), vec![0]);
    // A ship at rest in the frame with the rocks flying at it at 2 000 m/s (off the anchor) wants it 300 m out.
    stream.reset(&[Vector3::ZERO], &[40.0]);
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, 300.0)], &[Vector3::ZERO], &[10.0], &[true]);
    let rest = Vector3::new(0.0, 0.0, 2_000.0);
    assert_eq!(stream_step(&mut stream, &rows, &hulls, Vector3::ZERO, rest), vec![0]);
    // A row that is not a rigid body (a tier row, a prop) wants nothing.
    let (rows, hulls) = rock_rows(&[Vector3::new(0.0, 0.0, 50.0)], &[Vector3::ZERO], &[10.0], &[false]);
    let (mut mids, mut reach) = (Vec::new(), Vec::new());
    hull_spheres(&rows, &hulls, Vector3::ZERO, &Basis::IDENTITY, Vector3::ZERO, 0.25, 20.0, &mut mids, &mut reach);
    assert!(mids.is_empty() && reach.is_empty());
    // A turned owner (a quarter turn about up): its frame's -z is the world's -x.
    let turned = Basis::from_axis_angle(Vector3::UP, std::f32::consts::FRAC_PI_2);
    let (rows, hulls) = rock_rows(&[Vector3::new(-50.0, 0.0, 0.0)], &[Vector3::ZERO], &[10.0], &[true]);
    hull_spheres(&rows, &hulls, Vector3::ZERO, &turned, Vector3::ZERO, 0.25, 20.0, &mut mids, &mut reach);
    assert!((mids[0] - Vector3::new(0.0, 0.0, -50.0)).length() < 1e-3, "{:?}", mids[0]);
}

#[test]
fn a_rock_stream_with_columns_out_of_step_holds_nothing() {
    let mut stream = super::rock_stream::Stream::default();
    assert!(!stream.reset(&[Vector3::ZERO; 2], &[1.0]));
    let mut changes = vec![7];
    stream.step(&[Vector3::ZERO], &[100.0], 1.1, 0, &mut changes);
    assert!(changes.is_empty() && stream.live_count() == 0);
}

#[test]
fn a_live_rock_is_held_for_the_hold_steps_after_its_last_hull_leaves() {
    let mut stream = super::rock_stream::Stream::default();
    stream.reset(&[Vector3::ZERO], &[40.0]);
    let (near, reach) = (vec![Vector3::new(0.0, 0.0, 50.0)], vec![30.0]);
    let mut changes = Vec::new();
    stream.step(&near, &reach, 1.1, 3, &mut changes);
    assert_eq!(changes, vec![0], "promoted");
    for step in 1..=3 {
        stream.step(&[], &[], 1.1, 3, &mut changes);
        assert!(changes.is_empty() && stream.live[0], "held through step {step} with no hull near");
    }
    stream.step(&[], &[], 1.1, 3, &mut changes);
    assert_eq!(changes, vec![-1], "demoted after the hold");
    stream.step(&near, &reach, 1.1, 3, &mut changes);
    assert_eq!(changes, vec![0], "and promoted again when a hull comes back");
}

#[test]
fn the_rock_grid_finds_what_a_test_of_every_pair_finds() {
    // A slab of rocks of 20 to 200 m over 20 by 5 by 20 km and hulls of every reach: the grid's answer equals the brute force.
    let mut seed = 5u64;
    let rocks: Vec<Vector3> = (0..800)
        .map(|_| Vector3::new(next(&mut seed) * 1.0e4, next(&mut seed) * 2.5e3, next(&mut seed) * 1.0e4))
        .collect();
    let radii: Vec<f64> = (0..800).map(|_| 20.0 + 180.0 * f64::from(next(&mut seed).abs())).collect();
    let mids: Vec<Vector3> = (0..400)
        .map(|_| Vector3::new(next(&mut seed) * 1.2e4, next(&mut seed) * 3.0e3, next(&mut seed) * 1.2e4))
        .collect();
    let reach: Vec<f64> = (0..400).map(|i| [30.0, 80.0, 400.0, 3_000.0][i % 4]).collect();
    let mut stream = super::rock_stream::Stream::default();
    stream.reset(&rocks, &radii);
    let mut changes = Vec::new();
    stream.step(&mids, &reach, 1.0, 0, &mut changes);
    let mut want = Vec::new();
    for s in 0..rocks.len() {
        let near = mids.iter().zip(&reach).any(|(m, r)| f64::from((rocks[s] - *m).length_squared()) <= (r + radii[s]).powi(2));
        if near {
            want.push(s as i64);
        }
    }
    assert!(!want.is_empty());
    assert_eq!(changes, want);
    // A hull outside the grid finds nothing and costs nothing.
    stream.step(&[Vector3::new(1.0e6, 0.0, 0.0)], &[100.0], 1.0, 0, &mut changes);
    assert_eq!(stream.visited, 0);
}

// --- the ram broad phase (`ram::pairs`) ------------------------------------------------------------------------------

const PHASE_DELTA: f64 = 1.0 / 60.0;

// The pairs of `rows` (every row a rigid hull, in order) the broad phase hands over, with `always` added.
fn phase_pairs(rows: &Rows, hull_rows: &[u32], always: &[i64]) -> Vec<i64> {
    super::ram::pairs(&mut super::ram::Scratch::default(), rows, hull_rows, PHASE_DELTA, always).to_vec()
}

// Whether hulls `i` and `j` come within their radii of each other over the tick: the closest approach of the relative
// straight-line motion, in 64 bits. It mirrors the first step of `RamResolver._sweep_pair` (`SweepMath.segment_sphere` of the
// relative path against the sum of the radii), the test the broad phase must never be stricter than.
fn spheres_meet(rows: &Rows, i: usize, j: usize) -> bool {
    let d = |a: f32, b: f32| f64::from(a) - f64::from(b);
    let rel = [
        d(rows.positions[i].x, rows.positions[j].x),
        d(rows.positions[i].y, rows.positions[j].y),
        d(rows.positions[i].z, rows.positions[j].z),
    ];
    let mv = [
        d(rows.velocities[i].x, rows.velocities[j].x) * PHASE_DELTA,
        d(rows.velocities[i].y, rows.velocities[j].y) * PHASE_DELTA,
        d(rows.velocities[i].z, rows.velocities[j].z) * PHASE_DELTA,
    ];
    let len_sq: f64 = mv.iter().map(|m| m * m).sum();
    let t = if len_sq > 0.0 {
        (-(rel[0] * mv[0] + rel[1] * mv[1] + rel[2] * mv[2]) / len_sq).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let dist_sq: f64 = (0..3).map(|k| (rel[k] + mv[k] * t).powi(2)).sum();
    dist_sq.sqrt() <= rows.radii[i] + rows.radii[j]
}

// A seeded crowd of 60 hulls round `centre`: 1 to 15 m across in a 300 m box, at up to 1 500 m/s (25 m per tick).
fn phase_crowd(seed: &mut u64, centre: Vector3) -> (Rows, Vec<u32>) {
    let (mut at, mut v, mut radii) = (Vec::new(), Vec::new(), Vec::new());
    for _ in 0..60 {
        at.push(centre + Vector3::new(next(seed) * 150.0, next(seed) * 150.0, next(seed) * 150.0));
        let speed = f32::midpoint(next(seed), 1.0) * 1500.0;
        v.push(Vector3::new(next(seed), next(seed), next(seed)) * speed);
        radii.push(1.0 + 14.0 * f64::from(f32::midpoint(next(seed), 1.0)));
    }
    rock_rows(&at, &v, &radii, &[true; 60])
}

fn every_meeting_pair_is_a_candidate(centre: Vector3) {
    let mut seed = 20_261_102u64;
    let (mut meeting, mut candidates) = (0usize, 0usize);
    for crowd in 0..40 {
        let (rows, hulls) = phase_crowd(&mut seed, centre);
        let found = phase_pairs(&rows, &hulls, &[]);
        candidates += found.len();
        for i in 0..60usize {
            for j in (i + 1)..60 {
                if spheres_meet(&rows, i, j) {
                    meeting += 1;
                    assert!(found.contains(&((i * 60 + j) as i64)), "crowd {crowd}: {i}-{j} meets but is no candidate");
                }
            }
        }
    }
    assert!(meeting > 40, "the crowds are dense enough to have meetings to miss ({meeting})");
    assert!(candidates < 40 * 60 * 59 / 4, "and most pairs are skipped ({candidates} candidates)");
}

#[test]
fn every_pair_whose_spheres_meet_in_the_tick_is_a_ram_phase_candidate() {
    every_meeting_pair_is_a_candidate(Vector3::ZERO);
}

#[test]
fn and_so_it_is_45_km_from_the_origin() {
    every_meeting_pair_is_a_candidate(Vector3::new(45_000.0, -3000.0, 12_000.0));
}

#[test]
fn the_ram_phase_pairs_come_in_a_full_pass_order_without_repeats() {
    let mut seed = 20_261_103u64;
    let (rows, hulls) = phase_crowd(&mut seed, Vector3::ZERO);
    let found = phase_pairs(&rows, &hulls, &[5 * 60 + 7, 5 * 60 + 7]);
    assert!(found.len() > 1);
    for (k, &key) in found.iter().enumerate() {
        let (i, j) = (key / 60, key % 60);
        assert!(i < j, "i < j in {key}");
        if k > 0 {
            assert!(key > found[k - 1], "ascending, no repeats");
        }
    }
}

#[test]
fn still_hulls_whose_spheres_touch_are_a_candidate_and_far_ones_are_not() {
    let at = [Vector3::ZERO, Vector3::new(0.0, 15.0, 0.0), Vector3::new(0.0, 0.0, 250.0)];
    let (rows, hulls) = rock_rows(&at, &[Vector3::ZERO; 3], &[10.0, 5.0, 10.0], &[true; 3]);
    assert_eq!(phase_pairs(&rows, &hulls, &[]), vec![1], "only the touching pair");
}

#[test]
fn hulls_far_apart_at_both_ends_of_the_tick_that_cross_in_it_are_a_candidate() {
    // 50 m per tick each way (3 000 m/s), 50 m apart before and after (z = +-25): only the paths through the tick meet.
    let at = [Vector3::new(0.0, 0.0, 25.0), Vector3::new(0.0, 0.0, -25.0)];
    let v = [Vector3::new(0.0, 0.0, -3000.0), Vector3::new(0.0, 0.0, 3000.0)];
    let (rows, hulls) = rock_rows(&at, &v, &[10.0, 10.0], &[true; 2]);
    assert_eq!(phase_pairs(&rows, &hulls, &[]), vec![1]);
}

#[test]
fn a_spread_out_lattice_has_no_ram_phase_candidates() {
    let at: Vec<Vector3> = (0..48)
        .map(|i| Vector3::new((i % 8) as f32 * 250.0, 0.0, (i / 8) as f32 * 250.0))
        .collect();
    let (rows, hulls) = rock_rows(&at, &[Vector3::ZERO; 48], &[10.0; 48], &[true; 48]);
    assert!(phase_pairs(&rows, &hulls, &[]).is_empty());
}

#[test]
fn the_pairs_jolt_holds_in_contact_are_always_in_the_ram_phase() {
    let at = [Vector3::ZERO, Vector3::new(500.0, 0.0, 0.0), Vector3::new(0.0, 0.0, 15.0)];
    let (rows, hulls) = rock_rows(&at, &[Vector3::ZERO; 3], &[10.0; 3], &[true; 3]);
    assert_eq!(phase_pairs(&rows, &hulls, &[1, 2]), vec![1, 2], "the far contact pair, and the near pair once");
}

#[test]
fn no_hulls_no_ram_phase_pairs() {
    assert!(phase_pairs(&Rows::default(), &[], &[]).is_empty());
}

#[test]
fn the_hit_sweep_takes_the_tiers_drums_after_its_rows() {
    use crate::rows::FarPart;
    let mut rows = pair([Vector3::ZERO, Vector3::new(900.0, 0.0, 0.0)], [Vector3::ZERO; 2], [10.0, 20.0], [true; 2]);
    (rows.body_ids, rows.hull_ids, rows.bases) = (vec![1, 2], vec![-1, -2], vec![Basis::IDENTITY; 2]);
    let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 40.0, 0.0];
    rows.surfaces = Some(std::sync::Arc::new([(9, std::sync::Arc::new(crate::surface::from_packed(&packed, 0.0)))].into_iter().collect()));
    let velocity = Vector3::new(0.0, 100.0, 0.0);
    rows.far_parts.push(FarPart { body: 9, hull: -9, basis: Basis::IDENTITY, origin: Vector3::new(5000.0, 0.0, 0.0), velocity });
    let (mut mids, mut reach) = (Vec::new(), Vec::new());
    super::sweep::hull_spheres(&rows, &[1, 0], 0.1, &mut mids, &mut reach);
    assert_eq!(mids, [Vector3::new(900.0, 0.0, 0.0), Vector3::ZERO, Vector3::new(5000.0, 5.0, 0.0)]);
    assert_eq!(reach, [20.0, 10.0, 45.0]);
}

// A station of 5 by 5 blocks, each `half` m to a side, in one row, and how a ship sent through it at 120 m/s fares: how near it came
// to the skin and whether it is past it after a minute.
fn past_a_station(half: f64, start: (f32, f32)) -> (f64, bool) {
    use crate::rows::{FLAG_HULL_ACTIVE, ROLE_SURFACE};
    use crate::v3::{add, length, normalized, scale, sub};
    let block = |i: i32, k: i32| {
        let at = [f64::from(i) * 2.0 * half, f64::from(k) * 2.0 * half];
        vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, at[0], at[1], 0.0, half, half, 2.0 * half]
    };
    let packed: Vec<f64> = (-2..=2).flat_map(|i| (-2..=2).flat_map(move |k| block(i, k))).collect();
    let surface = crate::surface::from_packed(&packed, 0.0);
    let rows = Rows {
        body_ids: vec![1],
        ids: vec![1],
        positions: vec![Vector3::ZERO],
        velocities: vec![Vector3::ZERO],
        bases: vec![Basis::IDENTITY],
        radii: vec![surface.reach],
        rigid: vec![false],
        is_static: vec![false],
        flags: vec![FLAG_HULL_ACTIVE],
        kinds: vec![6],
        roles: vec![ROLE_SURFACE],
        surfaces: Some(std::sync::Arc::new([(1, std::sync::Arc::new(surface))].into_iter().collect())),
        ..Rows::default()
    };
    let (mut p, mut v) = (Vector3::new(start.0, start.1, -900.0), Vector3::new(0.0, 0.0, 120.0));
    let (goal, mut nearest, dt) = (Vector3::new(0.0, 0.0, 6000.0), f64::INFINITY, 1.0 / 60.0_f32);
    for _ in 0..3600 {
        let ship = super::pilot::Ship {
            position: p,
            velocity: v,
            radius: 10.0,
            a_retro: 30.0,
            rate_max_x: 1.0,
            rate_max_y: 1.0,
            a_rcs_x: 15.0,
            a_rcs_y: 15.0,
            tie_hash: 12345,
        };
        let wish = super::pilot::avoid(&rows, &ship, &[0], &[], 0, scale(normalized(sub(goal, p)), 120.0)).v_des;
        let dv = sub(wish, v);
        let most = 20.0 * dt / length(dv).max(1e-6);
        v = add(v, scale(dv, most.min(2.0 * dt)));
        p = add(p, scale(v, dt));
        nearest = nearest.min(crate::surface::nearest_of_row(&rows, 0, p).map_or(f64::INFINITY, |(_, d)| d));
    }
    (nearest, p.z > 200.0)
}

#[test]
fn a_ship_goes_round_a_compact_station_from_any_line_through_it() {
    for start in [(0.0, 0.0), (60.0, 0.0), (0.0, -50.0), (-40.0, 40.0), (80.0, 30.0)] {
        let (nearest, past) = past_a_station(18.0, start);
        assert!(past, "from {start:?} it hangs before the station");
        assert!(nearest > 20.0, "from {start:?} it came within {nearest:.0} m");
    }
}
