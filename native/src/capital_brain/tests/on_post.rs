// A captain on a post: it fights from its place, turns onto what it fights, and never leaves.
use super::*;
use crate::capital_brain::on_post::facing;
use crate::capital_helm::post::Post;
use crate::v3::cross;

const FIGHTER: u8 = 0;

fn posted(at: Vector3) -> Entry {
    let gun = mount(v(0.0, 0.0, 0.0), v(0.0, 1.0, 0.0), 180.0, 44.0, 3000.0, MOUNT_TURRET, ROLE_DUAL);
    let mut e = entry(spec(1, vec![gun]), 0);
    let at = [f64::from(at.x), f64::from(at.y), f64::from(at.z)];
    e.helm.post = Some(Post::new(at, &Basis::IDENTITY));
    e.helm.velocity = v(0.0, 0.0, 3.0);
    e
}

#[test]
fn it_turns_onto_a_warship_and_goes_nowhere() {
    for (place, seen) in [(v(1500.0, 0.0, 0.0), "in reach"), (v(12000.0, 0.0, 0.0), "far out")] {
        let rows = rows_of(&[(1, v(0.0, 0.0, 0.0), 0), (2, place, 1)]);
        let a = &think(&mut job(vec![posted(Vector3::ZERO)]), &rows)[0];
        let course = a.helm.expect("a course");
        assert!(dot(course.heading, v(1.0, 0.0, 0.0)) > 0.99, "{seen}: its bow on it");
        assert_eq!(course.velocity, v(0.0, 0.0, 3.0), "{seen}: the way to its place is the helm's own");
        assert!(a.detour.is_none());
        assert_eq!((a.order, a.memory.state), (2, STATE_ENGAGE));
    }
}

#[test]
fn it_leans_for_a_target_above_and_keeps_its_top_up() {
    let post = Post::new([0.0; 3], &Basis::IDENTITY);
    let (heading, up) = facing(&post, &Basis::IDENTITY, v(0.0, 500.0, -500.0));
    assert!(dot(heading, normalized(v(0.0, 1.0, -1.0))) > 0.999);
    assert!(dot(heading, up).abs() < 1e-5 && up.y > 0.7, "{up:?}");
    let (_, up) = facing(&post, &Basis::IDENTITY, v(10.0, 900.0, 0.0));
    assert_eq!(up, v(0.0, 1.0, 0.0), "straight above it leaves its roll alone");
}

#[test]
fn with_guns_that_turn_by_themselves_it_only_leans_for_what_they_cannot_tilt_to() {
    let tilt = 6f64.to_radians();
    let post = Post { guns_tilt: Some(tilt), ..Post::new([0.0; 3], &Basis::IDENTITY) };
    let level = (post.heading, post.up);
    for low in [v(900.0, 0.0, 0.0), v(-700.0, 60.0, 300.0), v(0.0, -80.0, 900.0)] {
        assert_eq!(facing(&post, &Basis::IDENTITY, low), level, "{low}: its guns reach that alone");
    }
    for to in [v(500.0, 400.0, 0.0), v(-300.0, -900.0, 200.0), v(20.0, 1500.0, 900.0), v(0.0, -400.0, -700.0)] {
        let (heading, up) = facing(&post, &Basis::IDENTITY, to);
        assert!(dot(heading, up).abs() < 1e-5 && (length(up) - 1.0).abs() < 1e-5);
        let left = libm::asin(f64::from(dot(normalized(to), up)));
        assert!((left.abs() - tilt).abs() < 1e-4, "{to}: the guns' tilt takes the rest, {left}");
        let high = libm::asin(f64::from(normalized(to).y));
        let tipped = libm::acos(f64::from(up.y));
        assert!((tipped - (high.abs() - tilt)).abs() < 1e-3, "{to}: it tips no further than it must");
    }
    // Straight over it there is no bearing: it goes on the way it leans already.
    let (_, first) = facing(&post, &Basis::IDENTITY, v(300.0, 900.0, 0.0));
    let leant = Basis::from_cols(cross(first, v(0.0, 0.0, 1.0)), first, v(0.0, 0.0, 1.0));
    let (_, up) = facing(&post, &leant, v(0.0, 900.0, 0.0));
    assert!(dot(normalized(v(up.x, 0.0, up.z)), normalized(v(first.x, 0.0, first.z))) > 0.999, "{first:?} {up:?}");
}

#[test]
fn warships_first_then_the_fighters_near_it() {
    let mut rows = rows_of(&[(1, v(0.0, 0.0, 0.0), 0), (2, v(0.0, 0.0, 2000.0), 1), (3, v(-800.0, 0.0, 0.0), 1)]);
    rows.kinds[2] = FIGHTER;
    rows.roles[2] = 0;
    let a = &think(&mut job(vec![posted(Vector3::ZERO)]), &rows)[0];
    assert_eq!(a.order, 2, "the warship in reach");
    rows.positions[1] = v(0.0, 0.0, 9000.0);
    let a = &think(&mut job(vec![posted(Vector3::ZERO)]), &rows)[0];
    assert_eq!(a.order, 0, "its guns pick among the fighters by themselves");
    assert!(dot(a.helm.expect("a course").heading, v(-1.0, 0.0, 0.0)) > 0.99, "it faces the fighter in reach");
    rows.faction_ix[2] = 0;
    let a = &think(&mut job(vec![posted(Vector3::ZERO)]), &rows)[0];
    assert_eq!(a.order, 2, "a friend's fighter is none");
}

#[test]
fn hurt_and_disarmed_it_still_stands_and_with_nobody_there_it_lies_as_it_was_placed() {
    let mut rows = rows_of(&[(1, v(300.0, 0.0, 0.0), 0), (2, v(1500.0, 0.0, 0.0), 1)]);
    rows.hull_fraction[0] = 0.12;
    let mut e = posted(Vector3::ZERO);
    let mut spec = (*e.spec).clone();
    spec.mounts[0].works = false;
    e.spec = Arc::new(spec);
    e.status.break_off = true;
    e.status.reactor = 0.2;
    let a = &think(&mut job(vec![e]), &rows)[0];
    assert_eq!(a.memory.state, STATE_ENGAGE);
    assert_eq!(a.events & EVENT_WITHDRAW, 0, "it asks for no way out");
    rows.faction_ix[1] = 0;
    let a = &think(&mut job(vec![posted(Vector3::ZERO)]), &rows)[0];
    let course = a.helm.expect("a course");
    assert_eq!((course.heading, course.up, a.memory.state), (v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), STATE_IDLE));
}

// A platform whose launchers turn about the line through its sides, lying as `basis`: the way its bow and its sides point once it lies as told.
fn rolls_for(basis: &Basis, to: Vector3) -> (Vector3, Vector3) {
    let post = Post { turns_about: Some(v(1.0, 0.0, 0.0)), ..Post::new([0.0; 3], &Basis::IDENTITY) };
    let (heading, up) = facing(&post, basis, to);
    assert!(dot(heading, up).abs() < 1e-4, "square: {heading:?} {up:?}");
    assert!((crate::v3::length(up) - 1.0).abs() < 1e-4, "{up:?}");
    (heading, crate::v3::cross(heading, up))
}

#[test]
fn its_launchers_line_lies_square_to_the_way_it_turns() {
    for to in [v(1000.0, 0.0, 0.0), v(-900.0, 0.0, -500.0), v(0.0, 700.0, -100.0), v(500.0, 600.0, 400.0)] {
        let (heading, side) = rolls_for(&Basis::IDENTITY, to);
        assert!(dot(heading, normalized(to)) > 0.999, "its bow comes onto it");
        // The bow and the target both lie in the plane the launchers turn in.
        assert!(dot(side, v(0.0, 0.0, -1.0)).abs() < 1e-4 && dot(side, heading).abs() < 1e-4, "{to:?}: {side:?}");
    }
}

#[test]
fn nearly_on_its_target_it_keeps_the_roll_it_has() {
    let lies = Basis::from_cols(v(0.6, 0.8, 0.0), v(-0.8, 0.6, 0.0), v(0.0, 0.0, 1.0));
    let (_, side) = rolls_for(&lies, v(100.0, 50.0, -1000.0));
    assert!(dot(side, v(0.6, 0.8, 0.0)) > 0.98, "{side:?}");
    let (_, side) = rolls_for(&lies, v(0.0, 0.0, 1000.0));
    assert!(dot(side, v(0.6, 0.8, 0.0)).abs() > 0.98, "right behind it no roll is better: {side:?}");
}
