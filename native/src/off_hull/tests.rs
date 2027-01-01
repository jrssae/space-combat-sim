// A carrier's warships keep off its hull: a hull of the Drakh carrier's size that turns as fast as it can, and raiders beside it.
use super::*;

const HALF: Vector3 = Vector3::new(700.0, 520.0, 3441.0);
const SWEEP_M: f32 = 3600.0;
const PUSH: f32 = 10.8;
const TICK_S: f32 = 0.1;

const fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn hull() -> Hull {
    Hull { middle: Vector3::ZERO, half: HALF, sweep_m: SWEEP_M }
}

fn still() -> Motion {
    Motion { at: Vector3::ZERO, basis: Basis::IDENTITY, velocity: Vector3::ZERO, spin: Vector3::ZERO, gain: Vector3::ZERO, most: 0.105 }
}

// One tick of the hull: it gains on its spin until it turns as fast as it can.
fn turn(m: &mut Motion) {
    let faster = add(m.spin, scale(m.gain, TICK_S));
    if length(faster) <= m.most {
        m.spin = faster;
    }
    let rate = length(m.spin);
    if rate > 1e-6 {
        let axis = scale(m.spin, 1.0 / rate);
        let to = |a: Vector3| rotated(a, axis, rate * TICK_S);
        m.basis = Basis::from_cols(to(col_a(&m.basis)), to(col_b(&m.basis)), to(col_c(&m.basis)));
    }
    m.at = add(m.at, scale(m.velocity, TICK_S));
}

fn push_on(at: &mut Vector3, v: &mut Vector3, wanted: Vector3, push: f32) {
    let change = sub(wanted, *v);
    let far = length(change);
    *v = if far <= push * TICK_S { wanted } else { add(*v, scale(change, push * TICK_S / far)) };
    *at = add(*at, scale(*v, TICK_S));
}

#[test]
fn the_gap_to_the_box_is_outside_it_and_below_zero_in_it() {
    assert!((gap(&hull(), v(0.0, -620.0, 0.0)) - 100.0).abs() < 1e-3);
    assert!((gap(&hull(), v(1000.0, -920.0, 0.0)) - 500.0).abs() < 1e-3);
    assert!(gap(&hull(), v(0.0, -420.0, 0.0)) < 0.0);
}

#[test]
fn a_way_that_keeps_clear_is_left_as_it_is() {
    let wanted = v(0.0, -50.0, 0.0);
    assert_eq!(guard(&hull(), &still(), v(0.0, -900.0, 0.0), Vector3::ZERO, wanted, PUSH, None), wanted);
    let far = v(0.0, 300.0, 0.0);
    assert_eq!(guard(&hull(), &still(), v(0.0, -9000.0, 0.0), Vector3::ZERO, far, PUSH, None), far, "too far off to look");
}

// One on its way up to below its rack stops there: nothing keeps it away. Were it to fly on it would be at the keel within the time looked ahead.
#[test]
fn one_that_stops_short_of_the_hull_is_left_alone() {
    let (from, up, place) = (v(0.0, -1300.0, 0.0), v(0.0, 50.0, 0.0), v(0.0, -860.0, 0.0));
    assert_eq!(guard(&hull(), &still(), from, up, up, PUSH, Some(place)), up);
    assert_ne!(guard(&hull(), &still(), from, up, up, PUSH, None), up);
}

// The least gap of one that starts still at `from` and is told to stay there, while the hull turns about `axis` as hard as it can for a turn and more.
fn least_beside(axis: Vector3, from: Vector3, push: f32) -> f32 {
    let mut m = Motion { gain: scale(axis, 0.03), ..still() };
    let (mut at, mut speed, mut least) = (from, Vector3::ZERO, f32::INFINITY);
    for _ in 0..900 {
        let wanted = guard(&hull(), &m, at, speed, Vector3::ZERO, push, None);
        push_on(&mut at, &mut speed, wanted, push);
        turn(&mut m);
        least = least.min(gap(&hull(), xform_inv(&m.basis, sub(at, m.at))));
    }
    least
}

const AXES: [Vector3; 9] = [
    v(1.0, 0.0, 0.0),
    v(-1.0, 0.0, 0.0),
    v(0.0, 1.0, 0.0),
    v(0.0, 0.0, 1.0),
    v(0.0, 0.0, -1.0),
    v(0.7, 0.7, 0.0),
    v(-0.6, 0.0, 0.8),
    v(0.57, 0.57, 0.57),
    v(0.6, -0.5, 0.6),
];

// In formation on its flanks, whichever way it turns.
#[test]
fn beside_a_hull_that_turns_they_are_never_touched() {
    for axis in AXES {
        for x in [-1990.0, -950.0, 950.0, 1990.0] {
            for z in [-750.0, 250.0, 750.0] {
                let least = least_beside(axis, v(x, -1320.0, z), PUSH);
                assert!(least > 110.0, "about {axis}, from {x}, {z}: {least:.0} m");
            }
        }
    }
}

// On their way there or home one may be right under it: with its main drive it still gets away.
#[test]
fn nor_right_below_it() {
    for axis in AXES {
        for (x, z) in [(0.0, -830.0), (0.0, 1060.0), (380.0, 250.0)] {
            let least = least_beside(axis, v(x, -1320.0, z), 20.0);
            assert!(least > 110.0, "about {axis}, from {x}, {z}: {least:.0} m");
        }
    }
}

#[test]
fn on_their_own_they_leave_the_ball_and_go_round_it() {
    let (h, m) = (hull(), Motion { velocity: v(0.0, 0.0, -90.0), ..still() });
    // From under the belly to a target above: down, out and round.
    let (mut at, mut speed, goal) = (v(190.0, -500.0, 500.0), v(0.0, -67.0, -90.0), v(0.0, 9000.0, 0.0));
    let mut carrier = m;
    let (mut out, mut least, mut there) = (false, f32::INFINITY, false);
    for _ in 0..3000 {
        let to = add(goal, carrier.at);
        let wish = add(carrier.velocity, scale(normalized(sub(to, at)), 250.0));
        let wanted = keep_out(&h, &carrier, at, speed, wish, PUSH, Some(to), 1).unwrap_or(wish);
        push_on(&mut at, &mut speed, wanted, PUSH);
        turn(&mut carrier);
        let d = length(sub(at, carrier.at));
        out |= d > SWEEP_M + ROOM_M;
        if out {
            least = least.min(d);
        }
        there |= length(sub(at, to)) < 600.0;
    }
    assert!(out && there, "out {out}, there {there}");
    assert!(least > SWEEP_M, "{least:.0} m from the middle once out");
}

#[test]
fn bound_for_a_place_inside_they_wait_outside() {
    let (h, m) = (hull(), still());
    let (mut at, mut speed, goal) = (v(8000.0, 0.0, 0.0), Vector3::ZERO, v(1500.0, 0.0, 0.0));
    for _ in 0..2000 {
        let wish = scale(normalized(sub(goal, at)), 250.0);
        let wanted = keep_out(&h, &m, at, speed, wish, PUSH, Some(goal), 0).unwrap_or(wish);
        push_on(&mut at, &mut speed, wanted, PUSH);
        assert!(length(at) > SWEEP_M, "{:.0} m", length(at));
    }
    assert!(length(at) < SWEEP_M + 2.0 * ROOM_M && length(speed) < 10.0, "{:.0} m, {:.0} m/s", length(at), length(speed));
}

#[test]
fn a_hull_that_reaches_farther_aft_is_kept_off_there() {
    let hull = Hull::new(Vector3::new(0.0, 0.0, 400.0), HALF);
    assert!((gap(&hull, Vector3::new(0.0, 0.0, HALF.z + 500.0)) - 100.0).abs() < 0.1, "astern");
    assert!((gap(&hull, Vector3::new(0.0, 0.0, -HALF.z)) - 400.0).abs() < 0.1, "ahead");
    assert!((hull.reach_m(Vector3::new(0.0, 0.0, 1.0)) - HALF.z - 400.0).abs() < 0.1);
    assert!(hull.sweep_m > HALF.z + 400.0);
}
