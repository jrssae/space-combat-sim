// The capitals' turning pieces (`rotors.rs`): how they turn, where they stand, when their bodies move, what a far shot meets.
use super::*;

const DT: f64 = 1.0 / 60.0;
const STILL: Motion =
    Motion { pose: (Basis::IDENTITY, Vector3::ZERO), velocity: Vector3::ZERO, angular: Vector3::ZERO };

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

fn drum(body: i64) -> Rotor {
    Rotor {
        body,
        hull: -body,
        pivot: v(0.0, 0.0, 100.0),
        axis: v(0.0, 0.0, 1.0),
        spin: 0.5,
        reach_m: 200.0,
        turn: 0.0,
        near: false,
        folded: false,
        stand: None,
        swing: None,
        axle: None,
    }
}

fn of(ship: i64, pieces: Vec<Rotor>) -> Rotors {
    let mut all = Rotors::default();
    all.set(ship, pieces);
    all
}

fn tick(all: &mut Rotors, ship: i64, hull: &Motion, player: Option<Vector3>) -> Vec<Placed> {
    let mut out = Vec::new();
    all.step(ship, hull, &mut std::iter::empty(), player, 2000.0, DT, &mut out);
    out
}

fn close(a: Vector3, b: Vector3, within: f32) -> bool {
    distance(a, b) <= within
}

#[test]
fn a_drum_turns_at_its_spin_near_and_far_alike_and_stays_within_one_turn() {
    let mut near = of(1, vec![drum(11)]);
    let mut far = of(1, vec![drum(11)]);
    for _ in 0..60 * 20 {
        tick(&mut near, 1, &STILL, None);
        far.turn_on(1, DT);
    }
    assert_eq!(near.of(1)[0].turn.to_bits(), far.of(1)[0].turn.to_bits(), "one turn, whoever turns it on");
    assert!((near.of(1)[0].turn - (10.0 - TAU)).abs() < 1e-9);
    let mut back = of(1, vec![Rotor { spin: -0.5, ..drum(11) }]);
    back.turn_on(1, 1.0);
    assert!((back.of(1)[0].turn - (TAU - 0.5)).abs() < 1e-12, "a spin the other way wraps up");
}

#[test]
fn a_drum_stands_on_its_pivot_turned_round_its_axis_where_the_hull_will_be() {
    let mut all = of(1, vec![Rotor { spin: 0.0, turn: TAU / 4.0, ..drum(11) }]);
    let quarter = Basis::from_cols(v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), v(1.0, 0.0, 0.0));
    let hull = Motion { pose: (quarter, v(5.0, 0.0, 0.0)), velocity: v(60.0, 0.0, 0.0), angular: Vector3::ZERO };
    let placed = tick(&mut all, 1, &hull, None)[0];
    // The pivot lies 100 m along the hull's z (its bow axis now points along x), and the hull moves 1 m in the tick.
    assert!(close(placed.pose.1, v(106.0, 0.0, 0.0), 1e-3), "{:?}", placed.pose.1);
    // Its own x stood on the hull's y after a quarter turn, its axis stays the hull's.
    assert!(close(placed.pose.0.col_a(), v(0.0, 1.0, 0.0), 1e-6), "{:?}", placed.pose.0);
    assert!(close(placed.pose.0.col_c(), v(1.0, 0.0, 0.0), 1e-6));
    let turning = Motion { angular: v(0.0, 60.0 * std::f32::consts::FRAC_PI_2, 0.0), ..STILL };
    let placed = tick(&mut all, 1, &turning, None)[0];
    assert!(close(placed.pose.1, v(100.0, 0.0, 0.0), 1e-3), "the hull's own spin carries it round: {:?}", placed.pose.1);
}

#[test]
fn its_body_moves_near_the_player_with_a_margin_on_the_way_out_and_never_while_folded() {
    let mut all = of(1, vec![drum(11)]);
    // The skin reaches 200 m from the pivot at z 100, so it is 2000 m off the player at z 2300.
    let near_at = |all: &mut Rotors, z: f32| tick(all, 1, &STILL, Some(v(0.0, 0.0, z)))[0].near;
    assert!(!near_at(&mut all, 2310.0));
    assert!(near_at(&mut all, 2290.0));
    assert!(near_at(&mut all, 2490.0), "it stays in play over the margin");
    assert!(!near_at(&mut all, 2510.0));
    assert!(!near_at(&mut all, 2490.0), "and comes back only within the radius");
    all.of_mut(1)[0].folded = true;
    let turn = all.of(1)[0].turn;
    assert!(!near_at(&mut all, 0.0), "folded in a vortex it keeps what it was");
    assert!(all.of(1)[0].turn > turn, "and turns on");
    all.of_mut(1)[0].folded = false;
    assert!(tick(&mut all, 1, &STILL, None)[0].near, "without a live player every drum moves");
}

#[test]
fn a_turning_gun_stands_where_it_aims() {
    let stand = Stand {
        at: v(0.0, 10.0, 0.0),
        up: v(0.0, 1.0, 0.0),
        zero: v(0.0, 0.0, -1.0),
        trunnion: v(0.0, 1.0, -2.0),
        unrest: Basis::IDENTITY,
        turns_only: false,
    };
    let (basis, at) = stand.held([0.0, 0.0]);
    assert!(close(at, v(0.0, 11.0, -2.0), 1e-6) && close(basis.col_c(), v(0.0, 0.0, 1.0), 1e-6), "at rest: {basis:?} {at:?}");
    // A quarter turn round the axis points it along `up` x `zero`, which is -x; raised, it points up.
    let (basis, at) = stand.held([TAU / 4.0, 0.0]);
    assert!(close(scale(basis.col_c(), -1.0), v(-1.0, 0.0, 0.0), 1e-6) && close(at, v(-2.0, 11.0, 0.0), 1e-5), "{basis:?} {at:?}");
    let (basis, _) = stand.held([0.0, TAU / 4.0]);
    assert!(close(scale(basis.col_c(), -1.0), v(0.0, 1.0, 0.0), 1e-6), "{basis:?}");
    let (basis, at) = Stand { turns_only: true, ..stand }.held([TAU / 4.0, 1.0]);
    assert!(close(at, stand.at, 1e-6) && close(basis.col_b(), stand.up, 1e-6), "a housing stays on its base, level");
}

#[test]
fn guns_take_their_aims_in_order_past_the_drums_between_them() {
    let gun = |body| Rotor {
        spin: 0.0,
        stand: Some((
            Stand { at: Vector3::ZERO, up: v(0.0, 1.0, 0.0), zero: v(0.0, 0.0, -1.0), trunnion: Vector3::ZERO, unrest: Basis::IDENTITY, turns_only: false },
            [0.0, 0.0],
        )),
        ..drum(body)
    };
    let mut all = of(1, vec![gun(11), drum(12), gun(13)]);
    let mut out = Vec::new();
    all.step(1, &STILL, &mut [[0.1, 0.2], [0.3, 0.4]].into_iter(), None, 2000.0, DT, &mut out);
    assert_eq!(out.len(), 3);
    assert_eq!(all.of(1)[0].stand.unwrap().1, [0.1, 0.2]);
    assert_eq!(all.of(1)[2].stand.unwrap().1, [0.3, 0.4]);
}

#[test]
fn a_piece_on_an_axle_goes_round_on_the_gun_that_carries_it() {
    let stand = Stand { at: v(0.0, 5.0, 0.0), up: v(0.0, 1.0, 0.0), zero: v(0.0, 0.0, -1.0), trunnion: Vector3::ZERO, unrest: Basis::IDENTITY, turns_only: false };
    let crest = |aim, turn| Rotor { axis: v(0.0, 1.0, 0.0), spin: 0.5, turn, stand: Some((stand, aim)), axle: Some(v(0.0, 2.0, -3.0)), ..drum(11) };
    let hull = (Basis::IDENTITY, Vector3::ZERO);
    let (basis, at) = crest([0.0, 0.0], TAU / 4.0).pose(&hull);
    assert!(close(at, v(0.0, 7.0, -3.0), 1e-5) && close(scale(basis.col_c(), -1.0), v(-1.0, 0.0, 0.0), 1e-6), "{basis:?} {at:?}");
    let (basis, at) = crest([TAU / 4.0, 0.0], TAU / 4.0).pose(&hull);
    assert!(close(at, v(-3.0, 7.0, 0.0), 1e-5) && close(scale(basis.col_c(), -1.0), v(0.0, 0.0, 1.0), 1e-6), "the gun's turn and its own: {basis:?} {at:?}");
    let mut all = of(1, vec![crest([0.0, 0.0], 0.0)]);
    let mut out = Vec::new();
    all.step(1, &STILL, &mut std::iter::empty(), None, 2000.0, 2.0, &mut out);
    assert!((out[0].turn - 1.0).abs() < 1e-9, "it goes round at its own spin");
}

#[test]
fn a_far_ship_shows_its_drums_and_not_its_guns_or_what_is_folded() {
    let gun = Rotor {
        stand: Some((
            Stand { at: Vector3::ZERO, up: v(0.0, 1.0, 0.0), zero: v(0.0, 0.0, -1.0), trunnion: Vector3::ZERO, unrest: Basis::IDENTITY, turns_only: false },
            [0.0, 0.0],
        )),
        ..drum(12)
    };
    let all = of(1, vec![drum(11), gun, Rotor { folded: true, ..drum(13) }]);
    let mut parts = Vec::new();
    all.far_parts(1, &(Basis::IDENTITY, v(1000.0, 0.0, 0.0)), v(5.0, 0.0, 0.0), &mut parts);
    all.far_parts(2, &(Basis::IDENTITY, Vector3::ZERO), Vector3::ZERO, &mut parts);
    assert_eq!(parts, vec![FarPart { body: 11, hull: -11, basis: Basis::IDENTITY, origin: v(1000.0, 0.0, 100.0), velocity: v(5.0, 0.0, 0.0) }]);
}

#[test]
fn a_ship_that_left_has_no_pieces() {
    let mut all = of(1, vec![drum(11)]);
    all.remove(1);
    assert!(all.of(1).is_empty() && all.of_mut(1).is_empty());
    assert!(tick(&mut all, 1, &STILL, None).is_empty());
}

#[test]
fn a_posed_part_goes_to_the_pose_it_was_told_near_and_far_alike_and_stops_there() {
    let part = |closed: f64| Rotor { spin: 0.0, swing: Some(Swing { open: 0.0, closed, speed: 0.25, shut: false, slides: false, width: 1.0 }), ..drum(11) };
    for closed in [0.5, -0.5] {
        let mut near = of(1, vec![part(closed), drum(12)]);
        let mut far = of(1, vec![part(closed), drum(12)]);
        tick(&mut near, 1, &STILL, None);
        far.turn_on(1, DT);
        assert_eq!(near.of(1)[0].turn, 0.0, "open until told");
        near.close(1, true);
        far.close(1, true);
        for _ in 0..60 {
            tick(&mut near, 1, &STILL, None);
            far.turn_on(1, DT);
        }
        assert!((near.of(1)[0].turn - 0.5 * closed).abs() < 1e-9, "half way after half its time: {}", near.of(1)[0].turn);
        assert_eq!(near.of(1)[0].turn.to_bits(), far.of(1)[0].turn.to_bits(), "one turn, whoever turns it on");
        for _ in 0..90 {
            tick(&mut near, 1, &STILL, None);
        }
        assert_eq!(near.of(1)[0].turn, closed, "exactly closed, and it stays");
        near.close(1, false);
        for _ in 0..150 {
            tick(&mut near, 1, &STILL, None);
        }
        assert_eq!(near.of(1)[0].turn, 0.0, "exactly open again");
        assert!(near.of(1)[1].turn > 0.0, "a drum beside it turns on");
    }
}

#[test]
fn a_far_shot_meets_a_posed_part_where_it_stands() {
    let part = Rotor { spin: 0.0, turn: TAU / 4.0, swing: Some(Swing { open: 0.0, closed: TAU / 4.0, speed: 1.0, shut: true, slides: false, width: 1.0 }), ..drum(11) };
    let mut parts = Vec::new();
    of(1, vec![part]).far_parts(1, &(Basis::IDENTITY, Vector3::ZERO), Vector3::ZERO, &mut parts);
    assert_eq!(parts.len(), 1);
    assert!(close(parts[0].basis.col_a(), v(0.0, 1.0, 0.0), 1e-6), "turned a quarter: {:?}", parts[0].basis);
}

#[test]
fn a_part_that_draws_in_is_drawn_narrower_along_its_axis_the_more_it_is_closed_and_its_body_keeps_its_width() {
    let part = |turn: f64| Rotor {
        axis: v(0.0, 1.0, 0.0),
        turn,
        swing: Some(Swing { open: 0.0, closed: TAU / 4.0, speed: 1.0, shut: true, slides: false, width: 0.5 }),
        ..drum(11)
    };
    let hull: Pose = (Basis::IDENTITY, v(1.0, 2.0, 3.0));
    assert_eq!(part(0.0).drawn(&hull), part(0.0).pose(&hull), "open, as built");
    for (turn, width) in [(TAU / 8.0, 0.75), (TAU / 4.0, 0.5)] {
        let (body, drawn) = (part(turn).pose(&hull), part(turn).drawn(&hull));
        assert_eq!(drawn.1, body.1);
        assert!(close(drawn.0.col_b(), scale(body.0.col_b(), width), 1e-6), "along its axis: {:?}", drawn.0);
        assert!(close(drawn.0.col_a(), body.0.col_a(), 1e-6) && close(drawn.0.col_c(), body.0.col_c(), 1e-6), "not across it");
        assert!((length(body.0.col_b()) - 1.0).abs() < 1e-6);
    }
}

#[test]
fn a_part_built_closed_slides_open_along_its_axis_and_back() {
    let part = Rotor { spin: 0.0, swing: Some(Swing { open: -84.0, closed: 0.0, speed: 42.0, shut: true, slides: true, width: 1.0 }), ..drum(11) };
    let mut all = of(1, vec![part]);
    let hull = Motion { pose: (turned(v(0.0, 1.0, 0.0), TAU / 4.0), v(10.0, 0.0, 0.0)), ..STILL };
    let stands = |all: &mut Rotors| tick(all, 1, &hull, None)[0].pose;
    let (basis, origin) = stands(&mut all);
    assert!(close(origin, v(110.0, 0.0, 0.0), 1e-3), "closed, where it was built: {origin:?}");
    all.close(1, false);
    (0..60).for_each(|_| all.turn_on(1, DT));
    assert!((all.of(1)[0].turn + 42.0).abs() < 1e-6, "half way after half its time");
    (0..61).for_each(|_| all.turn_on(1, DT));
    let (still, out) = stands(&mut all);
    assert!(close(out, v(26.0, 0.0, 0.0), 1e-3), "84 m along the hull's own axis: {out:?}");
    assert_eq!(still, basis, "it slides, it does not turn");
    all.close(1, true);
    (0..121).for_each(|_| all.turn_on(1, DT));
    assert_eq!(all.of(1)[0].turn, 0.0, "exactly closed");
}

#[test]
fn a_drum_set_going_turns_on_from_where_it_stood() {
    let mut all = of(1, vec![Rotor { spin: 0.0, turn: 1.0, ..drum(11) }]);
    all.turn_on(1, 1.0);
    assert_eq!(all.of(1)[0].turn, 1.0);
    all.spin(1, 0, 0.5);
    all.spin(1, 7, 0.5); // no such piece
    all.turn_on(1, 1.0);
    assert_eq!(all.of(1)[0].turn, 1.5);
}
