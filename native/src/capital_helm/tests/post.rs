// A hull on a post, flown as a point with its own drive: pushed off it comes back and stops, whatever moves the World.
use super::*;
use crate::capital_helm::post::{HOME_MPS, Post};
use crate::v3::add;

const DT: f64 = 1.0 / 60.0;

fn on_post(at: [f64; 3]) -> Helm {
    Helm { post: Some(Post::new(at, &Basis::IDENTITY)), level: true, ..helm(FORWARD, Vector3::ZERO) }
}

// Flies it for `seconds` from `at` with `v`; gives where it ends, how fast, its top speed and the furthest it went past its place.
fn fly(h: &mut Helm, at: Vector3, v: Vector3, origin: [f64; 3], rest: Vector3, seconds: f64) -> (Vector3, Vector3, f64, f64) {
    let s = spec(true, true);
    let post = h.post.expect("a post");
    let (mut at, mut v, mut most, mut past, mut origin) = (at, v, 0.0f64, 0.0f64, origin);
    let from = post.way(at, origin);
    for _ in 0..(seconds / DT) as usize {
        h.keep_post(&s, at, origin, rest);
        let c = command(&s, h, &Basis::IDENTITY, v);
        let along = s.cap.a_main * (c.main_left + c.main_right) * 0.5 - s.cap.a_retro * (c.retro_left + c.retro_right) * 0.5;
        let a = Vector3::new(c.strafe_x * s.cap.a_rcs_x as f32, c.strafe_y * s.cap.a_rcs_y as f32, -along as f32);
        v = add(v, scale(a, DT as f32));
        at = add(at, scale(v, DT as f32));
        // The World's origin stays where it is while what stands still in it drifts by.
        for (o, r) in origin.iter_mut().zip([rest.x, rest.y, rest.z]) {
            *o -= f64::from(r) * DT;
        }
        most = most.max(f64::from(length(sub(v, rest))));
        past = past.max(-f64::from(dot(post.way(at, origin), normalized(from))));
    }
    (post.way(at, origin), sub(v, rest), most, past)
}

#[test]
fn pushed_off_it_comes_back_at_a_walk_and_stops_on_its_place() {
    for from in [Vector3::new(0.0, 0.0, 900.0), Vector3::new(-400.0, 250.0, -100.0), Vector3::new(3.0, 0.0, 0.0)] {
        let (off, v, most, past) = fly(&mut on_post([0.0; 3]), from, Vector3::ZERO, [0.0; 3], Vector3::ZERO, 240.0);
        assert!(length(off) < 1.0, "back on its place, {} m off", length(off));
        assert!(length(v) < 0.06, "and still");
        assert!(most <= HOME_MPS + 0.1, "no faster than a walk: {most}");
        assert!(past < 1.0, "it does not swing past: {past}");
    }
}

#[test]
fn hit_by_a_ram_it_stops_first_and_then_comes_back() {
    let (off, v, _, _) = fly(&mut on_post([0.0; 3]), Vector3::ZERO, Vector3::new(30.0, 0.0, -20.0), [0.0; 3], Vector3::ZERO, 300.0);
    assert!(length(off) < 1.0 && length(v) < 0.06, "{off:?} {v:?}");
}

#[test]
fn its_place_is_in_the_universe_not_in_the_worlds_frame() {
    // The World's origin lies far out and falls away under it: what stands still moves by at 40 m/s.
    let (far, rest) = ([7.0e8, -2.0e8, 5.0e7], Vector3::new(40.0, 0.0, 5.0));
    let at = [far[0] + 200.0, far[1], far[2] - 50.0];
    let (off, v, _, _) = fly(&mut on_post(at), Vector3::ZERO, rest, far, rest, 240.0);
    assert!(length(off) < 1.0, "{} m off its place", length(off));
    assert!(length(v) < 0.1, "at rest with the World's rest");
}

#[test]
fn a_ship_without_a_post_keeps_the_velocity_it_was_told() {
    let mut h = helm(FORWARD, Vector3::new(5.0, 0.0, 0.0));
    h.keep_post(&spec(true, true), Vector3::new(100.0, 0.0, 0.0), [0.0; 3], Vector3::ZERO);
    assert_eq!(h.velocity, Vector3::new(5.0, 0.0, 0.0));
}
