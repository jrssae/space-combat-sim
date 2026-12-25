// The lane run's kernel, beside the kernel and outside its engine-free guard (test builds only). The
// GDScript answers it was ported from are checked in `tests/unit/test_lane_run_parity.gd`.
use super::*;

fn cap(a_main: f64, rate: f32) -> Capability {
    Capability {
        a_main,
        a_retro: 8.0,
        a_rcs_x: 6.0,
        a_rcs_y: 5.0,
        rate_max: Vector3::new(rate, rate, rate),
        alpha_max: Vector3::new(1.0, 1.0, 1.0),
    }
}

fn mouth() -> Mouth {
    Mouth { semi: V2::new(1198.0, 753.9) }
}

#[test]
fn stopping_from_the_speed_it_allows_takes_the_distance_given() {
    for c in [cap(23.0, 1.2), cap(1.6, 0.02), cap(4.0, 0.2)] {
        for d in [5.0, 80.0, 700.0, 3000.0] {
            let v = stop_speed_mps(d, &c);
            // Forward: the turn on the weakest push, then the mains (GateLineUp.stop_m).
            let a_t = a_turning(&c);
            let r = reaction_s(&c);
            let back = if v <= a_t * r {
                v * v / (2.0 * a_t)
            } else {
                let left = v - a_t * r;
                v * r - 0.5 * a_t * r * r + left * left / (2.0 * c.a_main.max(a_t))
            };
            assert!((back - d).abs() < 1e-6 * d.max(1.0), "{d} m: {back}");
        }
    }
}

#[test]
fn the_run_in_is_uncapped_once_the_jump_axis_is_aligned() {
    let c = cap(23.0, 1.2);
    assert_eq!(run_in_cap_mps(800.0, deg_to_rad(1.0), &c), f64::INFINITY);
    assert!(run_in_cap_mps(800.0, deg_to_rad(60.0), &c) < RUN_IN_MPS);
    assert_eq!(run_in_cap_mps(HOLD_SHORT_M, deg_to_rad(60.0), &c), 0.0, "unaligned at the hold point: it stops");
}

#[test]
fn a_latched_ship_holds_its_nose_on_the_axis_and_a_reversed_one_its_tail() {
    let c = cap(23.0, 1.2);
    let mut lane = Lane {
        gate_basis: Basis::IDENTITY,
        mouth: mouth(),
        lane: V2::default(),
        speed_mps: 250.0,
        open_in_s: 2.0,
        hold_short: false,
        paced: false,
        reverse: false,
        latched: true,
    };
    // Nose 90 degrees off the axis (+Z): the command turns it, the mains and RCS both work (every axis).
    let side = Basis::from_cols(Vector3::new(0.0, 0.0, 1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(-1.0, 0.0, 0.0));
    let at = Vector3::new(0.0, 0.0, -2000.0);
    let cmd = lane_command(&lane, at, at, Vector3::ZERO, Vector3::new(0.0, 0.0, 100.0), &side, &c);
    assert!(cmd.rot.length() > 0.1, "it turns toward the axis");
    lane.reverse = true;
    let tail = lane_command(&lane, at, at, Vector3::ZERO, Vector3::new(0.0, 0.0, 100.0), &side, &c);
    assert!((cmd.rot.y + tail.rot.y).abs() < 1e-4 || (cmd.rot.x + tail.rot.x).abs() < 1e-4, "the other way round");
}

#[test]
fn a_shut_vortex_holds_a_latched_ship_short_of_the_plane() {
    let c = cap(23.0, 1.2);
    let lane = Lane {
        gate_basis: Basis::IDENTITY,
        mouth: mouth(),
        lane: V2::default(),
        speed_mps: 250.0,
        open_in_s: f64::INFINITY,
        hold_short: true,
        paced: false,
        reverse: false,
        latched: true,
    };
    let nose_in = Basis::from_cols(Vector3::new(-1.0, 0.0, 0.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, -1.0));
    let at = Vector3::new(0.0, 0.0, -(WAIT_SHORT_M as f32) - 10.0);
    // Moving in at 100 m/s with 10 m to the hold point: it brakes (retros), it does not burn on.
    let cmd = lane_command(&lane, at, at, Vector3::ZERO, Vector3::new(0.0, 0.0, 100.0), &nose_in, &c);
    assert!(cmd.retro_left > 0.5 && cmd.main_left == 0.0, "{cmd:?}");
}

#[test]
fn a_held_ship_flies_to_its_waiting_point_and_slows_there() {
    let c = cap(23.0, 1.2);
    let far = hold(Vector3::ZERO, Vector3::ZERO, &Basis::IDENTITY, Vector3::new(0.0, 0.0, -3000.0), Vector3::ZERO, &c);
    assert!(far.main_left > 0.5, "far off: under way toward it");
    let there = hold(Vector3::ZERO, Vector3::new(0.0, 0.0, -150.0), &Basis::IDENTITY, Vector3::new(0.0, 0.0, -20.0),
        Vector3::ZERO, &c);
    assert!(there.retro_left > 0.5, "arriving fast: it brakes");
}

#[test]
fn a_held_ship_that_turns_slowly_does_not_overshoot_its_waiting_point() {
    let c = cap(4.0, 0.2);
    let ahead = |dist: f32| hold(Vector3::ZERO, Vector3::new(0.0, 0.0, -60.0), &Basis::IDENTITY, Vector3::new(0.0, 0.0, -dist), Vector3::ZERO, &c);
    assert!(stop_speed_mps(200.0, &c) < 60.0, "too fast to stop there with its turn counted");
    assert!(ahead(200.0).retro_left > 0.5, "it brakes already");
    assert!(ahead(5000.0).main_left > 0.5, "and burns on where there is room");
}

#[test]
fn the_join_point_lies_ahead_on_the_lane_and_behind_the_plane_out_past_the_arms() {
    let lane = V2::new(70.0, -20.0);
    assert_eq!(line_up_target_of(Vector3::new(0.0, 0.0, -2000.0), lane), Vector3::new(70.0, -20.0, -800.0));
    assert_eq!(line_up_target_of(Vector3::new(500.0, 0.0, -100.0), lane), Vector3::new(70.0, -20.0, -300.0));
    let behind = line_up_target_of(Vector3::new(10.0, 0.0, 50.0), V2::default());
    assert!(V2::new(behind.x, behind.y).length() >= DETOUR_RADIUS_M - 1e-3 && behind.z == 50.0);
}

#[test]
fn an_order_unpacks_and_runs_its_lane_in_the_gate_frame() {
    // A gate 1 000 m along +X turned to face +X (its departure axis, +Z local, is World +X); the ship 2 km in front.
    let mut f = vec![0.0; ORDER_FLOATS];
    f[0] = 1.0;
    f[1..4].copy_from_slice(&[1000.0, 0.0, 0.0]);
    f[4..13].copy_from_slice(&[0.0, 0.0, -1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0]);
    f[16] = 1198.0;
    f[17] = 753.9;
    f[20] = 250.0;
    f[21] = -1.0;
    f[22] = 8.0;
    let orders = unpack(&f, &[42]);
    assert_eq!(orders.len(), 1);
    let o = &orders[0];
    assert!(o.run && o.lane.latched && o.lane.open_in_s == f64::INFINITY);
    let c = cap(23.0, 1.2);
    let nose_x = Basis::from_cols(Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(-1.0, 0.0, 0.0));
    let cmd = order_command(o, [0.0; 3], Vector3::new(-1000.0, 0.0, 0.0), Vector3::ZERO, &nose_x, &c);
    assert!(cmd.main_left > 0.0, "nose on the axis, shut vortex 2 km out: it creeps in on its mains ({cmd:?})");
    assert!(cmd.rot.length() < 1e-3, "already facing through");
    // The same ship, held at a point 3 km behind it.
    let mut held = *o;
    held.run = false;
    held.hold_at = [-4000.0, 0.0, 0.0];
    let back = order_command(&held, [0.0; 3], Vector3::new(-1000.0, 0.0, 0.0), Vector3::ZERO, &nose_x, &c);
    assert!(back.rot.length() > 0.1, "it turns for its waiting point behind it");
    // A shorter or missing pack gives no order rather than a wrong one.
    assert!(unpack(&f[..ORDER_FLOATS - 1], &[42]).is_empty());
}
