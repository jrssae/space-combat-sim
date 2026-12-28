use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::Basis;

use super::*;
use crate::kernels::pilot;
use crate::rows::ROLE_SURFACE;
use crate::v3::limit_length;

// A hull of boxes `(middle, half extents)`.
type Boxes = Vec<([f64; 3], [f64; 3])>;

// One row per hull: its boxes and where it lies.
fn hulls(of: &[(Boxes, Vector3)]) -> Rows {
    let mut rows = Rows::default();
    let mut surfaces = HashMap::new();
    for (k, (boxes, at)) in of.iter().enumerate() {
        let mut packed = Vec::new();
        for (c, h) in boxes {
            packed.extend([0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, c[0], c[1], c[2], h[0], h[1], h[2]]);
        }
        let s = crate::surface::from_packed(&packed, 0.0);
        let id = k as i64 + 1;
        rows.body_ids.push(id);
        rows.ids.push(id);
        rows.positions.push(*at);
        rows.velocities.push(Vector3::ZERO);
        rows.angular.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.radii.push(s.reach);
        rows.is_static.push(false);
        rows.roles.push(ROLE_SURFACE);
        surfaces.insert(id, Arc::new(s));
    }
    rows.surfaces = Some(Arc::new(surfaces));
    rows
}

// What a flight past the hulls gave: the least room to a skin, the slowest it went, how long it took, and every side it chose.
struct Flown {
    nearest: f64,
    slowest: f64,
    past_s: f64,
    track: Vec<Vector3>,
    sides: Vec<Vector3>,
}

const CRUISE: f64 = 120.0;

// Flies a ship from `from` to `goal` at 20 m/s2 as its pilot does: the way round, then avoidance. `moves` moves the hulls each tick.
fn fly(rows: &mut Rows, from: Vector3, goal: Vector3, hash: i64, moves: impl Fn(&mut Rows, f32)) -> Flown {
    let list: Vec<i32> = (0..rows.ids.len() as i32).collect();
    let dt = 1.0_f32 / 30.0;
    let mut p = from;
    let mut v = scale(normalized(sub(goal, from)), CRUISE as f32);
    let mut side = Side::default();
    let mut out = Flown { nearest: f64::INFINITY, slowest: CRUISE, past_s: f64::INFINITY, track: Vec::new(), sides: Vec::new() };
    for tick in 0..30 * 120 {
        let now_s = f64::from(tick) * f64::from(dt);
        moves(rows, dt);
        let way = Way {
            from: p,
            end: goal,
            end_moves: Vector3::ZERO,
            speed: CRUISE,
            radius: 10.0,
            wider_than: 10.0,
            berth: 0.0,
            tie_hash: hash,
            velocity: v,
            a_side: 15.0,
            a_main: 20.0,
            turn_s: 1.6,
        };
        let mut course = None;
        let wish = match steer(&[Seen { rows, list: &list }], &way, now_s, &mut side) {
            Some(v) => {
                out.sides.push(side.out);
                course = Some(v);
                v
            }
            None => scale(normalized(sub(goal, p)), CRUISE as f32),
        };
        let ship = pilot::Ship {
            position: p,
            velocity: v,
            radius: 10.0,
            a_retro: 30.0,
            rate_max_x: 1.0,
            rate_max_y: 1.0,
            a_rcs_x: 15.0,
            a_rcs_y: 15.0,
            tie_hash: hash,
        };
        let kept = pilot::avoid_on_course(rows, &ship, &list, &[], 0, &[], wish, course).v_des;
        v = add(v, limit_length(sub(kept, v), 20.0 * dt));
        p = add(p, scale(v, dt));
        out.track.push(p);
        out.slowest = out.slowest.min(f64::from(length(v)));
        for j in 0..rows.ids.len() {
            out.nearest = out.nearest.min(crate::surface::nearest_of_row(rows, j, p).map_or(f64::INFINITY, |(_, d)| d));
        }
        if f64::from(length(sub(goal, p))) < 150.0 {
            out.past_s = now_s;
            break;
        }
    }
    out
}

fn passes(what: &str, f: &Flown, straight_m: f64) {
    assert!(f.past_s.is_finite(), "{what}: it never gets there, last at {:?}", f.track.last());
    assert!(f.nearest > 20.0, "{what}: {:.0} m off the skin", f.nearest);
    assert!(f.slowest > 0.25 * CRUISE, "{what}: down to {:.0} m/s", f.slowest);
    assert!(f.past_s < straight_m / CRUISE + 25.0, "{what}: it took {:.0} s", f.past_s);
}

// A long ship: a hull of many blocks with a wide middle and two fins.
fn cruiser() -> Boxes {
    let mut b: Boxes = (-7..=7).map(|k| ([0.0, 0.0, 100.0 * f64::from(k)], [40.0, 50.0, 52.0])).collect();
    b.push(([0.0, 0.0, 100.0], [200.0, 30.0, 80.0]));
    b.push(([0.0, 180.0, 500.0], [10.0, 140.0, 60.0]));
    b.push(([0.0, -180.0, 500.0], [10.0, 140.0, 60.0]));
    b
}

const LINES: [(Vector3, Vector3); 5] = [
    (Vector3::new(3000.0, 0.0, 0.0), Vector3::new(-4000.0, 0.0, 0.0)),
    (Vector3::new(0.0, 0.0, -3500.0), Vector3::new(0.0, 0.0, 4500.0)),
    (Vector3::new(0.0, 3000.0, 0.0), Vector3::new(0.0, -4000.0, 0.0)),
    (Vector3::new(2000.0, 700.0, -1800.0), Vector3::new(-2600.0, -900.0, 2300.0)),
    (Vector3::new(3000.0, 20.0, 130.0), Vector3::new(-4000.0, 20.0, 130.0)),
];

#[test]
fn a_pilot_sent_through_the_middle_of_a_long_ship_flies_round_it() {
    for (from, goal) in LINES {
        for hash in [0, 12345, 40_000] {
            let f = fly(&mut hulls(&[(cruiser(), Vector3::ZERO)]), from, goal, hash, |_, _| ());
            passes(&format!("from {from:?}, hash {hash}"), &f, f64::from(length(sub(goal, from))));
        }
    }
}

#[test]
fn it_takes_the_shorter_way_and_keeps_to_it() {
    // Across the bow end of a wall 4 km long, 300 m from that end: past the end, not over the top 700 m up.
    let wall: Boxes = vec![([0.0, 0.0, 1700.0], [50.0, 700.0, 2000.0])];
    let (from, goal) = (Vector3::new(2500.0, 0.0, 0.0), Vector3::new(-2500.0, 0.0, 0.0));
    let f = fly(&mut hulls(&[(wall, Vector3::ZERO)]), from, goal, 12345, |_, _| ());
    passes("past the end", &f, 5000.0);
    let past = f.track.iter().map(|p| p.z).fold(f32::INFINITY, f32::min);
    assert!(past < -300.0 && f.track.iter().all(|p| p.y.abs() < 300.0), "round the near end: {past}");
    let first = f.sides[0];
    assert!(f.sides.iter().all(|s| dot(*s, first) > 0.0), "one side all the way");
}

#[test]
fn a_wall_aslant_across_the_way_ends_behind_the_ship_too() {
    // A plate 3.8 km long, met at a slant 800 m from its near end: its far end lies behind the ship, and is no way out for that.
    let plate: Boxes = vec![([0.0, -1100.0, 0.0], [20.0, 1900.0, 1500.0])];
    for (from, goal) in [
        (Vector3::new(-1000.0, 0.0, 0.0), Vector3::new(1500.0, 1700.0, 0.0)),
        (Vector3::new(-700.0, -600.0, 0.0), Vector3::new(2000.0, 900.0, 0.0)),
    ] {
        for hash in [0, 12345, 40_000] {
            let f = fly(&mut hulls(&[(plate.clone(), Vector3::ZERO)]), from, goal, hash, |_, _| ());
            passes(&format!("aslant from {from:?}, hash {hash}"), &f, f64::from(length(sub(goal, from))));
            assert!(f.track.iter().all(|p| p.y > -700.0), "past the near end");
        }
    }
}

#[test]
fn it_keeps_its_side_while_the_hull_flies_on_and_turns() {
    for (from, goal) in LINES {
        let turning = |rows: &mut Rows, dt: f32| {
            let spin = Vector3::new(0.0, 0.04, 0.0);
            rows.angular[0] = spin;
            rows.velocities[0] = Vector3::new(0.0, 0.0, 40.0);
            rows.positions[0] += rows.velocities[0] * dt;
            rows.bases[0] = Basis::from_axis_angle(Vector3::UP, 0.04 * dt) * rows.bases[0];
        };
        let f = fly(&mut hulls(&[(cruiser(), Vector3::new(0.0, 0.0, -900.0))]), from, goal, 12345, turning);
        passes(&format!("from {from:?} past a hull that turns"), &f, f64::from(length(sub(goal, from))));
        for pair in f.sides.windows(2) {
            assert!(dot(pair[0], pair[1]) > 0.7, "it changes sides from {:?} to {:?}", pair[0], pair[1]);
        }
    }
}

#[test]
fn ships_side_by_side_go_round_side_by_side() {
    // Six abreast, 43 m apart, close to the side of a carrier they are to cross: nobody turns into its neighbor's way.
    let rows = hulls(&[(cruiser(), Vector3::ZERO)]);
    for along in [-500.0_f32, -120.0, 0.0, 26.0, 300.0] {
        let outs: Vec<Vector3> = (0..6)
            .map(|k| {
                let from = Vector3::new(-450.0, 20.0, along + 43.0 * k as f32);
                let way = Way { from, end: Vector3::new(3000.0, 0.0, along), end_moves: Vector3::ZERO, speed: 200.0, radius: 10.0, wider_than: 10.0, berth: 0.0, tie_hash: 977 * k, velocity: Vector3::ZERO, a_side: 15.0, a_main: 20.0, turn_s: 1.6 };
                steer(&[Seen { rows: &rows, list: &[0] }], &way, 1.0, &mut Side::default()).expect("the hull is in the way")
            })
            .collect();
        for (k, pair) in outs.windows(2).enumerate() {
            let closing = pair[0].z - pair[1].z;
            assert!(closing < 5.0, "abreast from {along}: {k} and the next close at {closing:.0} m/s: {:?} {:?}", pair[0], pair[1]);
        }
    }
}

#[test]
fn a_tie_is_settled_by_the_ships_own_hash() {
    let ball: Boxes = vec![([0.0; 3], [200.0; 3])];
    let (from, goal) = (Vector3::new(0.0, 0.0, 2500.0), Vector3::new(0.0, 0.0, -2500.0));
    let side = |hash| fly(&mut hulls(&[(ball.clone(), Vector3::ZERO)]), from, goal, hash, |_, _| ()).sides[0];
    assert_eq!(side(1), side(1));
    assert!(dot(side(0), side(65_535)) < 0.9, "two ships of a pair part: {:?} {:?}", side(0), side(65_535));
}

#[test]
fn two_pieces_too_close_together_are_gone_round_as_one() {
    // The way leads through a slot of 30 m between two halves; a 20 m ship with its room needs 50.
    let half: Boxes = vec![([0.0; 3], [150.0, 100.0, 400.0])];
    let apart = |gap: f32| [(half.clone(), Vector3::new(0.0, 0.0, 400.0 + 0.5 * gap)), (half.clone(), Vector3::new(0.0, 0.0, -400.0 - 0.5 * gap))];
    let (from, goal) = (Vector3::new(2500.0, 0.0, 0.0), Vector3::new(-2500.0, 0.0, 0.0));
    let f = fly(&mut hulls(&apart(30.0)), from, goal, 12345, |_, _| ());
    passes("round both halves", &f, 5000.0);
    assert!(f.track.iter().any(|p| p.y.abs() > 110.0 && p.x.abs() < 150.0), "over or under them");
    // Where it fits it flies straight through.
    let f = fly(&mut hulls(&apart(400.0)), from, goal, 12345, |_, _| ());
    passes("between them", &f, 5000.0);
    assert!(f.sides.is_empty() && f.track.iter().all(|p| p.y.abs() < 5.0), "straight through a gap that is wide enough");
}

#[test]
fn an_opening_on_its_way_stays_open() {
    // A frame of four beams round a hole 300 m wide.
    let ring: Boxes = vec![
        ([0.0, 250.0, 0.0], [350.0, 100.0, 100.0]),
        ([0.0, -250.0, 0.0], [350.0, 100.0, 100.0]),
        ([250.0, 0.0, 0.0], [100.0, 350.0, 100.0]),
        ([-250.0, 0.0, 0.0], [100.0, 350.0, 100.0]),
    ];
    let f = fly(&mut hulls(&[(ring, Vector3::ZERO)]), Vector3::new(20.0, 0.0, 2500.0), Vector3::new(20.0, 0.0, -2500.0), 7, |_, _| ());
    passes("through the ring", &f, 5000.0);
    assert!(f.sides.is_empty(), "no way round is looked for");
}

#[test]
fn the_blades_of_a_turning_hull_are_gone_round_however_they_stand() {
    // Two blades 400 m long that turn about the hull's long axis: the way crosses the circle they sweep, 300 m off that axis.
    let mut rows = hulls(&[(vec![([0.0, 250.0, 0.0], [40.0, 200.0, 60.0]), ([0.0, -250.0, 0.0], [40.0, 200.0, 60.0])], Vector3::ZERO)]);
    let mut turning = (*rows.surfaces.as_ref().unwrap()[&1]).clone();
    turning.spin_rad_s = 0.2;
    rows.surfaces = Some(Arc::new(HashMap::from([(1, Arc::new(turning))])));
    let (from, goal) = (Vector3::new(300.0, 0.0, -2500.0), Vector3::new(300.0, 0.0, 2500.0));
    for eighth in 0..8 {
        rows.bases[0] = turned(eighth as f32 * std::f32::consts::FRAC_PI_4);
        let f = fly(&mut rows, from, goal, 7, |rows, dt| rows.bases[0] = rows.bases[0] * turned(0.2 * dt));
        passes(&format!("blades at {eighth} eighths"), &f, 5000.0);
        assert!(f.slowest > 0.8 * CRUISE, "blades at {eighth} eighths: down to {:.0} m/s", f.slowest);
        let first = f.sides.first().expect("the way is met though no blade stands in it");
        assert!(f.sides.iter().all(|s| dot(*s, *first) > 0.0), "one side all the way");
    }
}

// Turned about the long axis.
fn turned(angle: f32) -> Basis {
    Basis::from_axis_angle(Vector3::BACK, angle)
}

#[test]
fn a_place_on_the_near_side_and_a_way_off_the_skin_are_free() {
    let rows = hulls(&[(cruiser(), Vector3::ZERO)]);
    let free = |from: Vector3, end: Vector3| {
        let way = Way { from, end, end_moves: Vector3::ZERO, speed: 100.0, radius: 10.0, wider_than: 10.0, berth: 0.0, tie_hash: 5, velocity: Vector3::ZERO, a_side: 15.0, a_main: 20.0, turn_s: 1.6 };
        steer(&[Seen { rows: &rows, list: &[0] }], &way, 1.0, &mut Side::default()).is_none()
    };
    assert!(free(Vector3::new(1500.0, 0.0, -400.0), Vector3::new(100.0, 0.0, -400.0)), "to 60 m off the near side");
    assert!(free(Vector3::new(50.0, 0.0, -400.0), Vector3::new(1500.0, 0.0, -400.0)), "away from 10 m off the skin");
    assert!(free(Vector3::new(50.0, 0.0, -600.0), Vector3::new(50.0, 0.0, -300.0)), "along the skin");
    assert!(!free(Vector3::new(1500.0, 0.0, -400.0), Vector3::new(-1500.0, 0.0, -400.0)), "to the far side");
}

#[test]
fn a_ship_goes_round_a_compact_station_from_any_line_through_it() {
    // A station of 5 by 5 blocks, 36 m to a side, in one row.
    let blocks: Boxes = (-2..=2).flat_map(|i| (-2..=2).map(move |k| ([36.0 * f64::from(i), 36.0 * f64::from(k), 0.0], [18.0, 18.0, 36.0]))).collect();
    for start in [(0.0, 0.0), (60.0, 0.0), (0.0, -50.0), (-40.0, 40.0), (80.0, 30.0)] {
        let from = Vector3::new(start.0, start.1, -900.0);
        let f = fly(&mut hulls(&[(blocks.clone(), Vector3::ZERO)]), from, Vector3::new(0.0, 0.0, 6000.0), 12345, |_, _| ());
        passes(&format!("from {start:?}"), &f, 6900.0);
    }
}

#[test]
fn a_goal_that_flies_at_the_hull_is_met_in_front_of_it() {
    // A leader 100 m before a wall, bound for it: it turns off before the wall, so its wingman does not set out round the wall.
    let rows = hulls(&[(vec![([0.0; 3], [300.0, 300.0, 50.0])], Vector3::ZERO)]);
    let mut way = Way {
        from: Vector3::new(0.0, 0.0, 700.0),
        end: Vector3::new(0.0, 0.0, 150.0),
        end_moves: Vector3::new(0.0, 0.0, -100.0),
        speed: 160.0,
        radius: 10.0,
        wider_than: 10.0,
        berth: 0.0,
        tie_hash: 1,
        velocity: Vector3::new(0.0, 0.0, -100.0),
        a_side: 15.0,
        a_main: 20.0,
        turn_s: 1.6,
    };
    let seen = [Seen { rows: &rows, list: &[0] }];
    assert!(steer(&seen, &way, 0.0, &mut Side::default()).is_none());
    way.end.z = -300.0;
    assert!(steer(&seen, &way, 0.0, &mut Side::default()).is_some(), "one beyond it is gone round to");
}

#[test]
fn a_ship_too_heavy_to_get_aside_in_time_brakes_as_it_goes_round() {
    // 700 m before a wall that reaches 300 m to each side, at 60 m/s: a fighter just turns, a freighter would be in it before it is aside.
    let rows = hulls(&[(vec![([0.0; 3], [300.0, 300.0, 50.0])], Vector3::ZERO)]);
    let toward = |a_side: f64, a_main: f64, turn_s: f64| {
        let way = Way {
            from: Vector3::new(0.0, 0.0, 750.0),
            end: Vector3::new(0.0, 0.0, -2000.0),
            end_moves: Vector3::ZERO,
            speed: 60.0,
            radius: 100.0,
            wider_than: 100.0,
            berth: 0.0,
            tie_hash: 1,
            velocity: Vector3::new(0.0, 0.0, -60.0),
            a_side,
            a_main,
            turn_s,
        };
        let mut side = Side::default();
        let wish = steer(&[Seen { rows: &rows, list: &[0] }], &way, 0.0, &mut side).unwrap();
        assert!((f64::from(length(wish)) - 60.0).abs() < 0.5, "{wish:?}");
        (-f64::from(wish.z), side.tight(0.0))
    };
    let (fighter, fighter_tight) = toward(15.0, 20.0, 1.6);
    let (freighter, freighter_tight) = toward(0.5, 1.5, 15.0);
    assert!(fighter > 45.0 && !fighter_tight, "{fighter}");
    assert!(freighter < 25.0 && freighter_tight, "{freighter}");
}

#[test]
fn a_ship_that_keeps_pace_behind_a_hull_flies_on() {
    let mut rows = hulls(&[(vec![([0.0; 3], [200.0, 200.0, 50.0])], Vector3::ZERO)]);
    rows.velocities[0] = Vector3::new(0.0, 0.0, -98.0);
    let mut way = Way {
        from: Vector3::new(0.0, 0.0, 450.0),
        end: Vector3::new(0.0, 0.0, -30_000.0),
        end_moves: Vector3::ZERO,
        speed: 100.0,
        radius: 10.0,
        wider_than: 10.0,
        berth: 0.0,
        tie_hash: 1,
        velocity: Vector3::new(0.0, 0.0, -100.0),
        a_side: 15.0,
        a_main: 20.0,
        turn_s: 1.6,
    };
    assert!(steer(&[Seen { rows: &rows, list: &[0] }], &way, 0.0, &mut Side::default()).is_none(), "it comes 2 m nearer a second");
    way.speed = 130.0;
    assert!(steer(&[Seen { rows: &rows, list: &[0] }], &way, 0.0, &mut Side::default()).is_some(), "it overtakes the hull");
}
