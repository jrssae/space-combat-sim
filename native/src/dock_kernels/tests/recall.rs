// The Omega's 32 fighters called home together while it accelerates and swings about, flown by the rows as its dock flies them: who comes
// how near to whom on the way, and how long it takes until all are in.
use std::sync::Mutex;
use std::sync::atomic::{AtomicU32, Ordering};

use super::super::*;
use super::homing::{Craft, DT, MAIN, SHELL_M, hits_hull, omega, some, starfury};
use crate::brain_behaviours::way_out::{Around, Body, WayOut, Wish};
use crate::rows::Rows;
use crate::v3::{col_a, rotated};

const LANES: [f32; 3] = [-20.0, 0.0, 20.0];
const REACH_M: f32 = 654.4;
// Two nearer than this have touched: a Starfury's hulls are some 15 m across.
const TOUCH_M: f32 = 13.0;

// The Omega's turn: how fast its helm builds the turn up and stops it, rad/s2, how fast it turns at most, rad/s, and what its mains give it, m/s2.
const YAW_UP: f32 = 0.44;
const YAW_DOWN: f32 = 0.44;
const YAW_MOST: f32 = 0.534;
const GAIN: f32 = 4.4;
const SIDE_MPS2: f32 = 15.0;

struct Bird {
    craft: Craft,
    row: Row,
    lane: usize,
    place: Vector3,
    further_m: f32,
    cleared: bool,
    coming_s: f64,
    tries: i32,
    out: WayOut,
    home: bool,
}

// What came of a recall: the pairs that touched, how many came near each other or met the hull, how long it took, s, and who never came home.
struct Told {
    touches: Vec<String>,
    near: u32,
    hull: u32,
    home_s: f64,
    left: usize,
}

fn cradle(lane: usize) -> Vector3 {
    Vector3::new(LANES[lane], -13.325, -389.09)
}

fn mouth(lane: usize) -> Vector3 {
    add(cradle(lane), Vector3::new(0.0, 0.0, -265.0))
}

// `BayHolds.place` for the Omega's three lanes.
fn place(lane: usize, local: Vector3, taken: &[Vector3]) -> Vector3 {
    let out = Vector3::new(0.0, 0.0, -1.0);
    let (way, across) = match lane {
        0 => (Vector3::new(-1.0, 0.0, 0.0), Vector3::new(0.0, 1.0, 0.0)),
        1 => (Vector3::new(0.0, 1.0, 0.0), Vector3::new(1.0, 0.0, 0.0)),
        _ => (Vector3::new(1.0, 0.0, 0.0), Vector3::new(0.0, 1.0, 0.0)),
    };
    let free = |at: Vector3| {
        taken.iter().all(|&t| length(sub(t, at)) >= 49.99) && (0..3).all(|k| {
            let rel = sub(at, cradle(k));
            length(Vector3::new(rel.x, rel.y, 0.0)) >= 60.0
        })
    };
    for step in 0..24 {
        let mut best: Option<Vector3> = None;
        for ahead in 0..(step + 1).min(4) {
            for level in 0..2 {
                let at = add(add(mouth(lane), scale(out, 40.0 + 50.0 * ahead as f32)), add(scale(across, 50.0 * level as f32), scale(way, 90.0 + 50.0 * (step - ahead) as f32)));
                if best.is_none_or(|b| length(sub(at, local)) < length(sub(b, local))) && free(at) {
                    best = Some(at);
                }
            }
        }
        if let Some(at) = best {
            return at;
        }
    }
    add(mouth(lane), scale(out, 40.0 + 50.0 * (24 + taken.len()) as f32))
}

// Where the wings fly round their ship when they are called home, a little different every time.
fn formation(seed: u32) -> Vec<(Vector3, Vector3)> {
    let mut at = Vec::new();
    let vee = [(0.0, 60.0), (42.0, 19.0), (82.0, -20.0), (119.0, -60.0), (119.0, 20.0), (160.0, -20.0), (200.0, 20.0), (240.0, 62.0)];
    at.extend(vee.map(|(x, z)| Vector3::new(507.0 + x, 150.0, z)));
    at.extend(vee.map(|(x, z)| Vector3::new(-507.0 - x, 150.0, z)));
    let flat = [(0.0, -411.0), (41.0, -450.0), (-41.0, -449.0), (81.0, -410.0), (0.0, -487.0), (-80.0, -406.0), (-120.0, -367.0), (119.0, -367.0)];
    at.extend(flat.map(|(x, z)| Vector3::new(x, 759.0, z)));
    at.extend(flat.map(|(x, z)| Vector3::new(x, -768.0, z)));
    let near = |k: u32, m: f32| Vector3::new(m * (2.0 * some(k) - 1.0), m * (2.0 * some(k + 1) - 1.0), m * (2.0 * some(k + 2) - 1.0));
    at.iter().enumerate().map(|(k, &p)| (add(p, near(seed * 1000 + 6 * k as u32, 8.0)), near(seed * 1000 + 6 * k as u32 + 3, 4.0))).collect()
}

fn recall(seed: u32, in_line: bool) -> Told {
    let mut c = Carrier { position: Vector3::ZERO, basis: Basis::IDENTITY, velocity: Vector3::ZERO, spin: Vector3::ZERO, swinging: false, thrust: Vector3::ZERO };
    let (mut rows, wrecks, ship) = (omega(), Rows::default(), starfury());
    let turn_from_s = 12.0 + 4.0 * f64::from(some(seed * 1000 + 901));
    let side = if some(seed * 1000 + 902) < 0.5 { 1.0 } else { -1.0 };
    let mut birds: Vec<Bird> = Vec::new();
    for (at, v) in formation(seed) {
        let taken: Vec<Vector3> = birds.iter().map(|b| b.place).collect();
        let lane = (0..3).min_by(|&a, &b| {
            let key = |k: usize| 1e7 * birds.iter().filter(|o| o.lane == k).count() as f32 + length(sub(mouth(k), at));
            key(a).total_cmp(&key(b))
        });
        let lane = lane.unwrap_or(0);
        let mut row = Row::bay(PHASE_RETURN, cradle(lane), Basis::IDENTITY, Vector3::new(0.0, 0.0, -1.0), 265.0, 250.0, 0.0, Vector3::new(0.0, -3.689, 0.506));
        row.side_mps2 = SIDE_MPS2;
        let place = place(lane, at, &taken);
        row.hold = Some(place);
        row.further_m = 50.0 * (taken.len() % 8) as f32;
        birds.push(Bird { craft: Craft { at, v, basis: Basis::IDENTITY }, row, lane, place, further_m: row.further_m, cleared: false, coming_s: 0.0, tries: 0, out: WayOut::default(), home: false });
    }
    let mut told = Told { touches: Vec::new(), near: 0, hull: 0, home_s: 0.0, left: 0 };
    let mut met = vec![false; 32 * 32];
    let mut close = vec![false; 32 * 32];
    let (mut rate, mut steady_s, mut t) = (0.0f32, 0.5f64, 0.0f64);
    let mut spared = vec![false; 32];
    while t < 600.0 && birds.iter().any(|b| !b.home) {
        // The helm hard over for two seconds in every 32, the mains on.
        let since = t - turn_from_s;
        let helm = since > 0.0 && since % 32.0 < 2.0;
        rate = if helm { (rate + YAW_UP * DT as f32).min(YAW_MOST) } else { (rate - YAW_DOWN * DT as f32).max(0.0) };
        c.spin = Vector3::new(0.0, side * rate, 0.0);
        // Its helm takes half of the thrust while a turn builds up or stops.
        let gain = scale(col_c(&c.basis), if rate == 0.0 || rate == YAW_MOST { -GAIN } else { -0.5 * GAIN });
        c.thrust = add(c.thrust, scale(sub(gain, c.thrust), (DT / 0.25) as f32));
        let pull = rate * rate * REACH_M;
        steady_s = if pull < 4.0 { steady_s + DT } else { 0.0 };
        let swung = c.swinging;
        if pull > 8.0 { c.swinging = true } else if steady_s >= 0.5 { c.swinging = false }
        if swung && !c.swinging {
            let mut order: Vec<usize> = (0..32).filter(|&i| birds[i].row.phase == PHASE_RETURN && !birds[i].home).collect();
            order.sort_by(|&a, &b| birds[a].further_m.total_cmp(&birds[b].further_m));
            for (k, i) in order.into_iter().enumerate() {
                birds[i].further_m = 50.0 * (k % 8) as f32;
                birds[i].row.further_m = birds[i].further_m;
            }
        }
        rows.bases[0] = c.basis;
        rows.positions[0] = c.position;
        rows.velocities[0] = c.velocity;
        rows.angular[0] = c.spin;
        // Who breaks off, who comes in.
        for b in birds.iter_mut().filter(|b| b.cleared && !b.home && b.row.phase == PHASE_RETURN) {
            b.coming_s += DT;
            if c.swinging || b.coming_s >= 45.0 {
                b.tries += i32::from(!c.swinging);
                (b.cleared, b.coming_s, b.row.hold) = (false, 0.0, Some(b.place));
            }
        }
        if !c.swinging {
            for lane in 0..3 {
                if birds.iter().any(|b| b.lane == lane && b.cleared && b.row.phase == PHASE_RETURN) {
                    continue;
                }
                let next = (0..32).filter(|&i| birds[i].lane == lane && !birds[i].home && birds[i].row.phase == PHASE_RETURN).filter_map(|i| {
                    let b = &birds[i];
                    let local = xform_inv(&c.basis, sub(b.craft.at, c.position));
                    let rel = sub(local, mouth(lane));
                    let off = length(rel);
                    let before = -rel.z > -10.0 && dot(normalized(local), normalized(mouth(lane))) > 0.5;
                    ((off <= 400.0 + b.further_m && before) || length(sub(local, b.place)) <= 100.0).then_some((f64::from(off) + 1e8 * f64::from(b.tries), i))
                });
                if let Some((_, i)) = next.min_by(|a, b| a.0.total_cmp(&b.0)) {
                    birds[i].cleared = true;
                    birds[i].row.hold = None;
                }
            }
        }
        // Everybody reads where the others are, then all fly.
        let near: Vec<(usize, Vector3, Vector3)> = (0..32).filter(|&i| !birds[i].home).map(|i| (i, birds[i].craft.at, birds[i].craft.v)).collect();
        for i in 0..32 {
            if birds[i].home {
                continue;
            }
            let b = &mut birds[i];
            let (at, v) = (b.craft.at, b.craft.v);
            let o = step_row(&mut b.row, &c, at, v, MAIN, SHELL_M, DT);
            if b.row.phase != PHASE_RETURN {
                (b.craft.at, b.craft.v, b.craft.basis) = (o.position, o.velocity, o.basis);
                b.home = o.event == EVENT_DOCKED;
                continue;
            }
            let others: Vec<(Vector3, Vector3)> = near.iter().filter(|c| c.0 != i).map(|c| (c.1, c.2)).collect();
            let offset = sub(at, c.position);
            let ahead = if in_line { super::super::in_line(&b.row, &c, at, o.velocity, o.position, MAIN, &others) } else { o.velocity };
            let mut wanted = keep_off(&b.row, &c, at, v, ahead, &others);
            if !c.swinging {
                let far = ((length(offset) - 400.0) / 400.0).clamp(0.0, 1.0);
                wanted = sub(wanted, scale(cross(c.spin, offset), far));
            }
            let laned = in_lane(&b.row, xform_inv(&c.basis, offset));
            let own_s = ahead::there_in_s(o.position, at, sub(wanted, c.velocity));
            let wish = Wish { velocity: wanted, all_out: false, goes_round: false, alone: true, home: Some((1, own_s)) };
            let body = Body { now_s: t, position: at, basis: b.craft.basis, velocity: v };
            let own: &[i32] = if laned || c.swinging { &[] } else { &[0] };
            let dodge = b.out.steer(&Around::hulls(&rows, own, &[&wrecks]), &body, &ship, &wish);
            b.craft.steer(dodge.unwrap_or(wanted), scale(col_c(&o.basis), -1.0), dodge.is_some(), laned, c.thrust);
            if o.event == EVENT_AT_APPROACH && !(0..32).any(|k| k != i && birds[k].lane == birds[i].lane && birds[k].row.phase == PHASE_CAPTURE && !birds[k].home) {
                let to_hull = Basis::from_cols(xform_inv(&c.basis, col_a(&birds[i].craft.basis)), xform_inv(&c.basis, col_b(&birds[i].craft.basis)), xform_inv(&c.basis, col_c(&birds[i].craft.basis)));
                let local = xform_inv(&c.basis, sub(birds[i].craft.at, c.position));
                birds[i].row.begin_capture(local, to_hull);
            }
        }
        c.velocity = add(c.velocity, scale(gain, DT as f32));
        c.position = add(c.position, scale(c.velocity, DT as f32));
        let turned = side * rate * DT as f32;
        let up = Vector3::new(0.0, 1.0, 0.0);
        c.basis = Basis::from_cols(rotated(c.basis.col_a(), up, turned), up, rotated(c.basis.col_c(), up, turned));
        t += DT;
        for i in 0..32 {
            if birds[i].home {
                continue;
            }
            let flies = birds[i].row.phase == PHASE_RETURN;
            if flies {
                spared[i] = spared[i] || c.swinging;
                if !spared[i] && hits_hull(xform_inv(&c.basis, sub(birds[i].craft.at, c.position))) {
                    spared[i] = true;
                    told.hull += 1;
                }
            }
            for k in 0..i {
                if birds[k].home || !(flies || birds[k].row.phase == PHASE_RETURN) || (c.swinging && flies != (birds[k].row.phase == PHASE_RETURN)) {
                    continue;
                }
                let gap = length(sub(birds[i].craft.at, birds[k].craft.at));
                if gap < 2.0 * TOUCH_M && !close[32 * i + k] {
                    close[32 * i + k] = true;
                    told.near += 1;
                }
                if gap < TOUCH_M && !met[32 * i + k] {
                    met[32 * i + k] = true;
                    let does = |b: &Bird| if b.row.phase != PHASE_RETURN { "drawn in" } else if b.cleared { "cleared" } else { "bound for its place" };
                    let (mps, at) = (length(sub(birds[i].craft.v, birds[k].craft.v)), xform_inv(&c.basis, sub(birds[i].craft.at, c.position)));
                    told.touches.push(format!("{t:.1} s: {k} {} and {i} {} at {mps:.0} m/s, {at:?}", does(&birds[k]), does(&birds[i])));
                }
            }
        }
    }
    told.home_s = t;
    told.left = birds.iter().filter(|b| !b.home).count();
    told
}

// `count` recalls from seed `from` on, on six threads, in the order of their seeds.
fn many(from: u32, count: u32, in_line: bool) -> Vec<Told> {
    let next = AtomicU32::new(from);
    let done = Mutex::new(Vec::new());
    std::thread::scope(|s| {
        for _ in 0..6 {
            s.spawn(|| loop {
                let seed = next.fetch_add(1, Ordering::Relaxed);
                if seed >= from + count {
                    break;
                }
                let told = recall(seed, in_line);
                done.lock().unwrap().push((seed, told));
            });
        }
    });
    let mut out = done.into_inner().unwrap();
    out.sort_by_key(|o| o.0);
    out.into_iter().map(|o| o.1).collect()
}

fn tell(name: &str, told: &[Told]) {
    let n = told.len() as f64;
    let mean = |f: &dyn Fn(&Told) -> f64| told.iter().map(f).sum::<f64>() / n;
    let most_s = told.iter().map(|t| t.home_s).fold(0.0, f64::max);
    println!(
        "{name}: {} of {} recalls with a touch, {:.2} near misses a recall, hull met {:.3}, home in {:.1} s (most {most_s:.0})",
        touched(told), told.len(), mean(&|t| f64::from(t.near)), mean(&|t| f64::from(t.hull)), mean(&|t| t.home_s)
    );
    for (k, t) in told.iter().enumerate() {
        for x in &t.touches {
            println!("  seed {k}: {x}");
        }
    }
}

fn touched(told: &[Told]) -> usize {
    told.iter().filter(|t| !t.touches.is_empty()).count()
}

#[test]
fn a_whole_wing_called_home_through_hard_turns_is_all_home() {
    let told = recall(0, true);
    assert_eq!((told.left, told.hull), (0, 0));
    assert!(told.home_s < 395.0, "{} s", told.home_s);
}

// `RECALLS` and `RECALLS_FROM` in the environment fly more of them, or others.
#[test]
#[ignore = "many whole recalls, some minutes"]
fn a_line_that_keeps_its_places_touches_half_as_often_and_is_home_as_soon() {
    let set = |name: &str, or: u32| std::env::var(name).ok().and_then(|c| c.parse().ok()).unwrap_or(or);
    let (from, count) = (set("RECALLS_FROM", 2000), set("RECALLS", 300));
    let (before, after) = (many(from, count, false), many(from, count, true));
    tell("only stepping aside", &before);
    tell("keeping its place", &after);
    let time = |told: &[Told]| told.iter().map(|t| t.home_s).sum::<f64>();
    assert!(3 * touched(&after) < 2 * touched(&before));
    assert!(time(&after) < 1.05 * time(&before));
}
