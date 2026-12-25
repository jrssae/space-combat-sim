// Big hulls and asteroid fields: seeded fields crossed rock by rock on a model of the helm, a goal inside one, who goes round one that
// is too dense for it and how, and how a ship inside gets out (test builds only, outside the kernel's engine-free guard).
use super::*;
use crate::capital_brain::clear_shot::tests::{LONG, OURS, SHIP, Sky, THEIRS, ship, v};
use crate::capital_brain::{CapitalSpec, EXIT_FOUND, MODE_HELD};
use crate::v3::distance;

const ZERO: Vector3 = Vector3::ZERO;
const HALF: [f64; 3] = [6000.0, 1500.0, 3000.0];
const MIDDLE: Vector3 = Vector3::new(0.0, 0.0, -9000.0);
const CRUISE: f32 = 60.0;
/// Rocks in the field: somewhat more than the game's densest, and too many for any of the three hulls (over four a cubic kilometer).
const USUAL: usize = 200;
const TOO_DENSE: usize = 900;
const SEEDS: std::ops::RangeInclusive<u64> = 1..=4;

// The Omega's, the Nova's and the Hyperion's helm numbers and half sizes, as the game gives them.
fn hulls() -> [(&'static str, CapitalSpec, [f64; 3]); 3] {
    let made = |a_main: f64, a_retro: f64, side: f64, rate: f32, alpha: f32| {
        let mut spec = ship(1, true);
        let cap = &mut spec.helm.cap;
        (cap.a_main, cap.a_retro, cap.a_rcs_x, cap.a_rcs_y) = (a_main, a_retro, side, side);
        (cap.rate_max, cap.alpha_max) = (v(rate, rate, rate), v(alpha, alpha, alpha));
        spec
    };
    [
        ("omega", made(4.4, 2.2, 1.7, 0.534, 0.44), LONG),
        ("nova", made(4.0, 1.0, 1.8, 0.565, 0.466), [138.0, 216.0, 727.0]),
        ("hyperion", made(4.0, 2.0, 1.9, 0.597, 0.49), [154.0, 170.0, 594.0]),
    ]
}

// A deterministic stream of units in [0, 1).
struct Lcg(u64);

impl Lcg {
    fn unit(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.0 >> 11) as f64 / (1u64 << 53) as f64
    }
}

// The rocks of a field of `HALF` round `MIDDLE`, 10 to 150 m, 200 m apart at least.
fn rocks(seed: u64, count: usize) -> Vec<(Vector3, f64)> {
    let mut rng = Lcg(seed);
    let mut out: Vec<(Vector3, f64)> = Vec::new();
    while out.len() < count {
        let radius = 10.0 + 140.0 * rng.unit().powi(3);
        let at = HALF.map(|h| ((2.0 * rng.unit() - 1.0) * (h - radius)) as f32);
        let p = add(MIDDLE, v(at[0], at[1], at[2]));
        if out.iter().all(|&(q, r)| f64::from(distance(p, q)) - r - radius >= 200.0) {
            out.push((p, radius));
        }
    }
    out
}

// A ship of `spec` and `half` at `at` cruising along -z, and the field of `seed` as rocks and, `whole`, as the box they fill.
fn before(spec: &CapitalSpec, half: [f64; 3], at: Vector3, seed: u64, count: usize) -> Sky {
    let mut sky = Sky::new(&[(1, at, OURS, half)], std::slice::from_ref(spec));
    sky.helms = true;
    sky.rows.rigid[0] = true;
    sky.rows.velocities[0] = v(0.0, 0.0, -CRUISE);
    let e = &mut sky.job.entries[0];
    (e.helm.heading, e.helm.velocity, e.helm.level) = (v(0.0, 0.0, -1.0), v(0.0, 0.0, -CRUISE), true);
    e.status.mode = MODE_HELD;
    // No rock lies against it where it starts.
    let mut field = rocks(seed, count);
    let clear = |p: Vector3, radius: f64| {
        let q = sub(p, at);
        let off = [f64::from(q.x), f64::from(q.y), f64::from(q.z)].iter().zip(half).map(|(q, h)| maxf(q.abs() - h, 0.0).powi(2)).sum::<f64>().sqrt();
        off > radius + 150.0
    };
    field.retain(|&(p, radius)| clear(p, radius));
    for &(p, radius) in &field {
        sky.rock(p, radius);
    }
    let rock = *sky.rows.body_ids.last().unwrap();
    let middle = sub(MIDDLE, field.last().unwrap().0);
    sky.job.fields = vec![Field { rock, middle, ..of(count) }];
    sky
}

// The numbers of a field of `HALF` with `count` rocks.
fn of(count: usize) -> Field {
    let spacing_m = (8.0 * HALF[0] * HALF[1] * HALF[2] / count as f64).cbrt();
    Field { rock: 1, middle: ZERO, basis: Basis::IDENTITY, half: HALF, spacing_m, rock_m: 60.0 }
}

// How far outside the field's box a place lies, m.
fn outside(p: Vector3) -> f64 {
    let d = sub(p, MIDDLE);
    [f64::from(d.x).abs() - HALF[0], f64::from(d.y).abs() - HALF[1], f64::from(d.z).abs() - HALF[2]].into_iter().fold(f64::NEG_INFINITY, maxf)
}

// Flies `seconds` or until `done`: how many rocks touched the box of the ship's hull, how near its middle came to the field, its least speed, and the time.
fn flown(sky: &mut Sky, half: [f64; 3], seconds: usize, done: impl Fn(&Sky) -> bool) -> (usize, f64, f64, usize) {
    let mut rammed = vec![false; sky.rows.positions.len()];
    let (mut least, mut slowest) = (f64::INFINITY, f64::INFINITY);
    for t in 0..seconds {
        for _ in 0..5 {
            sky.fly(0.2);
            for j in (0..rammed.len()).filter(|&j| sky.rows.is_static[j]) {
                let q = into_body(&sky.rows.bases[0], sky.rows.positions[0], sky.rows.positions[j]);
                let off = (0..3).map(|k| maxf(q[k].abs() - half[k], 0.0).powi(2)).sum::<f64>().sqrt();
                rammed[j] |= off < sky.rows.radii[j];
            }
        }
        least = minf(least, outside(sky.at(1)));
        slowest = minf(slowest, f64::from(length(sky.rows.velocities[0])));
        if done(sky) {
            return (rammed.iter().filter(|&&r| r).count(), least, slowest, t);
        }
    }
    (rammed.iter().filter(|&&r| r).count(), least, slowest, seconds)
}

// How one flight went: the rocks it touched, its least speed, whether it got where it was going, and a line that says so.
struct Flight {
    rams: usize,
    least: f64,
    time: usize,
    there: bool,
    line: String,
}

// `fly` for each hull and seed from each of `starts`, side by side.
fn flights(starts: &[Vector3], fly: impl Fn(&CapitalSpec, [f64; 3], u64, Vector3) -> (Sky, (usize, f64, f64, usize), bool) + Sync) -> Vec<Flight> {
    let hulls = hulls();
    let jobs = hulls.iter().flat_map(|h| SEEDS.flat_map(move |seed| starts.iter().map(move |&at| (h, seed, at))));
    std::thread::scope(|scope| {
        let hands: Vec<_> = jobs
            .map(|((name, spec, half), seed, at)| {
                let fly = &fly;
                scope.spawn(move || {
                    let (sky, (rams, least, slowest, t), there) = fly(spec, *half, seed, at);
                    let line = format!("{name} seed {seed} from {at:?}: {rams} rams, {least:.0} m off, {slowest:.0} m/s at least, {t} s, at {:?}", sky.at(1));
                    Flight { rams, least, time: t, there, line }
                })
            })
            .collect();
        hands.into_iter().map(|h| h.join().unwrap()).collect()
    })
}

// The flights through a field of `count` rocks, straight on at `mps`, until a kilometer past its far side.
fn runs(starts: &[Vector3], count: usize, mps: f32) -> Vec<Flight> {
    flights(starts, |spec, half, seed, at| {
        let mut sky = before(spec, half, at, seed, count);
        sky.rows.velocities[0] = v(0.0, 0.0, -mps);
        let past = |s: &Sky| s.at(1).z < MIDDLE.z - HALF[2] as f32 - 1000.0;
        let flown = flown(&mut sky, half, 500, past);
        let there = past(&sky);
        (sky, flown, there)
    })
}

// None of `flights` touched a rock, and every one got there.
fn all_well(flights: &[Flight], what: &str) {
    let bad: Vec<&str> = flights.iter().filter(|f| f.rams > 0 || !f.there).map(|f| f.line.as_str()).collect();
    assert!(!flights.is_empty() && bad.is_empty(), "{what}: {bad:#?}");
}

const OUTSIDE: [Vector3; 2] = [Vector3::new(-900.0, 200.0, 0.0), Vector3::new(700.0, -400.0, -3000.0)];
const INSIDE: [Vector3; 4] =
    [Vector3::new(-900.0, 200.0, -7500.0), Vector3::new(1500.0, -300.0, -8500.0), Vector3::new(0.0, 0.0, -9000.0), Vector3::new(3000.0, 500.0, -6500.0)];

#[test]
fn big_hulls_on_orders_fly_through_a_field_between_its_rocks() {
    let flights = runs(&OUTSIDE, USUAL, CRUISE);
    all_well(&flights, "through it");
    for f in &flights {
        assert!(f.least < -500.0, "well inside, not over the top: {}", f.line);
        // Ten kilometers at most, and no crawling.
        assert!(f.time < 230, "{}", f.line);
    }
}

#[test]
fn a_field_too_dense_for_them_they_go_round_whole() {
    let flights = runs(&OUTSIDE[..1], TOO_DENSE, CRUISE);
    all_well(&flights, "round it");
    assert!(flights.iter().all(|f| f.least > 0.0), "{:#?}", flights.iter().map(|f| &f.line).collect::<Vec<_>>());
}

#[test]
fn a_big_hull_that_finds_itself_inside_a_field_leaves_it_without_a_ram() {
    for mps in [0.0, 30.0, 60.0] {
        all_well(&runs(&INSIDE, USUAL, mps), &format!("from {mps} m/s"));
    }
}

#[test]
fn a_big_hull_whose_way_out_lies_among_the_rocks_gets_there_without_a_ram() {
    for (from, exit) in [(v(0.0, 0.0, -3500.0), v(0.0, 300.0, -8000.0)), (v(900.0, 200.0, -7000.0), v(-2500.0, 0.0, -9500.0))] {
        let flights = flights(&[from], |spec, half, seed, at| {
            let mut sky = leaving(spec, half, at, seed, USUAL, exit);
            sky.rows.velocities[0] = v(0.0, 0.0, -30.0);
            let near = |s: &Sky| f64::from(distance(s.at(1), exit)) < 500.0;
            let flown = flown(&mut sky, half, 600, near);
            let there = near(&sky);
            (sky, flown, there)
        });
        all_well(&flights, &format!("to {exit:?}"));
    }
}

#[test]
fn a_hull_whose_sphere_has_no_room_between_the_rocks_minds_the_field() {
    for (half, minds) in [(LONG, true), (SHIP, false)] {
        let mut sky = Sky::new(&[(1, MIDDLE, OURS, half)], &[]);
        sky.rock(ZERO, 50.0);
        sky.rows.index_ids();
        let rock = *sky.rows.ids.last().unwrap();
        let field = |rock: i64| [Field { rock, ..of(USUAL) }];
        assert_eq!(close(&field(rock), &sky.rows, 0).len(), usize::from(minds), "{half:?}");
        assert!(close(&field(rock + 1), &sky.rows, 0).is_empty(), "a field whose rock is gone is gone");
    }
}

#[test]
fn how_dense_is_too_dense_goes_by_the_hull_and_by_the_rocks() {
    let verdict = |spec: &HelmSpec, half: [f64; 3], spacing_m: f64, rock_m: f64| {
        let sky = Sky::new(&[(1, ZERO, OURS, half)], &[]);
        too_dense(spec, &sky.rows, 0, &Field { spacing_m, rock_m, ..of(USUAL) })
    };
    for (name, spec, half) in hulls() {
        assert!(!verdict(&spec.helm, half, 1129.0, 41.0), "{name} flies through the densest field the game has");
        assert!(verdict(&spec.helm, half, 600.0, 41.0), "{name} goes round one seven times as dense");
    }
    let (_, spec, half) = hulls()[0].clone();
    assert!(verdict(&spec.helm, half, 850.0, 110.0) && !verdict(&spec.helm, half, 850.0, 41.0), "bigger rocks leave less room");
    assert!(verdict(&spec.helm, [290.0, 1100.0, 809.0], 1129.0, 41.0), "a hull two kilometers tall goes round what an Omega flies through");
    let weak = HelmSpec { retros: false, ..spec.helm.clone() };
    let small = [112.0, 116.0, 139.0];
    assert!(verdict(&weak, small, 600.0, 41.0) && !verdict(&spec.helm, small, 600.0, 41.0), "one that cannot brake needs more room");
}

// Ours, an Omega at `at`, and a hostile that lies still at `foe`, with the field between or round them.
fn fight(at: Vector3, foe: Vector3, count: usize) -> Sky {
    let (_, spec, half) = hulls()[0].clone();
    let mut sky = before(&spec, half, at, 1, count);
    let other = Sky::new(&[(1, at, OURS, half), (2, foe, THEIRS, SHIP)], std::slice::from_ref(&spec));
    // The foe's row after the rocks: only its place, side and kind matter here.
    sky.rows.body_ids.push(2);
    sky.rows.ids.push(2);
    let (o, r) = (&other.rows, &mut sky.rows);
    r.faction_ix.push(o.faction_ix[1]);
    r.positions.push(o.positions[1]);
    r.velocities.push(ZERO);
    r.bases.push(o.bases[1]);
    r.angular.push(ZERO);
    r.radii.push(o.radii[1]);
    r.kinds.push(o.kinds[1]);
    r.flags.push(o.flags[1]);
    r.hull_ids.push(o.hull_ids[1]);
    r.handles.push(o.handles[1]);
    r.rigid.push(true);
    r.is_static.push(false);
    r.is_mine.push(false);
    r.hull_fraction.push(1.0);
    r.target_ids.push(-1);
    r.reach.push(0.0);
    r.name_ids.push(0);
    r.roles.push(o.roles[1]);
    r.velocities[0] = ZERO;
    sky.job.entries[0].status.mode = crate::capital_brain::MODE_AUTO;
    sky
}

#[test]
fn it_goes_into_a_field_after_an_enemy_inside() {
    let foe = v(500.0, 0.0, -10500.0);
    let (_, _, half) = hulls()[0].clone();
    let mut sky = fight(v(0.0, 0.0, 0.0), foe, USUAL);
    let (rams, least, _, _) = flown(&mut sky, half, 400, |_| false);
    assert_eq!(rams, 0);
    let range = f64::from(distance(sky.at(1), foe));
    let stand = sky.job.tuning.gun_stand_m(&sky.job.entries[0].spec);
    assert!(least < 0.0 && range < 1.3 * stand, "{least:.0} m off the field, {range:.0} m off its enemy, of {stand:.0}");
}

#[test]
fn too_near_its_enemy_among_the_rocks_it_backs_off() {
    let (at, foe) = (v(0.0, 0.0, -7500.0), v(0.0, 0.0, -10300.0));
    let (_, _, half) = hulls()[0].clone();
    let mut sky = fight(at, foe, USUAL);
    let (rams, _, _, _) = flown(&mut sky, half, 200, |_| false);
    assert_eq!(rams, 0);
    assert!(distance(sky.at(1), foe) > 3300.0, "{:.0} m", distance(sky.at(1), foe));
}

#[test]
fn it_fights_an_enemy_inside_a_field_too_dense_for_it_from_the_edge_nearest_it() {
    let foe = v(500.0, 900.0, -9000.0);
    let (_, _, half) = hulls()[0].clone();
    let mut sky = fight(v(0.0, 0.0, 2000.0), foe, TOO_DENSE);
    let (rams, least, _, _) = flown(&mut sky, half, 500, |_| false);
    assert_eq!(rams, 0);
    assert!(least > 0.0, "it never enters the field: {least:.0} m");
    let range = f64::from(distance(sky.at(1), foe));
    let stand = sky.job.tuning.gun_stand_m(&sky.job.entries[0].spec);
    assert!(range < 1.3 * stand, "and it has its enemy in range: {range:.0} m of {stand:.0}");
}

#[test]
fn a_fight_inside_a_field_stays_there_and_rams_nothing() {
    let (_, _, half) = hulls()[0].clone();
    let mut sky = fight(v(-1500.0, 200.0, -7500.0), v(2000.0, 200.0, -9500.0), USUAL);
    let (rams, _, _, _) = flown(&mut sky, half, 300, |_| false);
    assert_eq!(rams, 0);
    assert!(outside(sky.at(1)) < 0.0, "at {:?}", sky.at(1));
}

// A ship ordered out of the fight through `exit`.
fn leaving(spec: &CapitalSpec, half: [f64; 3], at: Vector3, seed: u64, count: usize, exit: Vector3) -> Sky {
    let mut sky = before(spec, half, at, seed, count);
    let status = &mut sky.job.entries[0].status;
    (status.mode, status.ordered_out) = (crate::capital_brain::MODE_AUTO, true);
    (status.exit, status.exit_at) = (EXIT_FOUND, [f64::from(exit.x), f64::from(exit.y), f64::from(exit.z)]);
    sky
}

#[test]
fn a_way_out_beyond_a_field_too_dense_for_it_is_flown_to_round_it() {
    let (_, spec, half) = hulls()[0].clone();
    let exit = v(0.0, 0.0, -16000.0);
    let mut sky = leaving(&spec, half, v(0.0, 0.0, -3500.0), 2, TOO_DENSE, exit);
    let (rams, least, _, t) = flown(&mut sky, half, 500, |s| f64::from(distance(s.at(1), exit)) < 500.0);
    assert_eq!(rams, 0);
    assert!(t < 500 && least > 0.0, "it gets there and never enters: {t} s, {least:.0} m, {:?}", sky.at(1));
}

#[test]
fn orders_close_in_are_left_alone() {
    let (_, spec, half) = hulls()[0].clone();
    let mut sky = before(&spec, half, OUTSIDE[1], 1, TOO_DENSE);
    sky.fly(1.0);
    assert!(sky.job.entries[0].helm.detour.is_some(), "it turns off 2 km short of the field");
    let mut sky = before(&spec, half, OUTSIDE[1], 1, TOO_DENSE);
    sky.job.entries[0].status.close_in = true;
    sky.fly(1.0);
    assert!(sky.job.entries[0].helm.detour.is_none());
}

#[test]
fn a_short_way_out_beats_the_long_way_through() {
    let field = of(TOO_DENSE);
    let placed = Placed { field: &field, at: MIDDLE };
    let ahead = v(0.0, 0.0, -1.0);
    let up = placed.way_out(v(0.0, 900.0, -9000.0), ahead, None);
    assert!(up.y > 0.4, "600 m under the top it climbs out: {up:?}");
    assert_eq!(placed.way_out(v(0.0, 0.0, -11800.0), ahead, None), ahead, "200 m from the far side it flies on");
}

#[test]
fn it_passes_a_field_over_its_nearest_edge_and_not_along_its_face() {
    let (_, spec, half) = hulls()[0].clone();
    let mut sky = before(&spec, half, OUTSIDE[0], 1, TOO_DENSE);
    let past = |s: &Sky| s.at(1).z < MIDDLE.z - HALF[2] as f32;
    let (_, least, _, t) = flown(&mut sky, half, 400, past);
    assert!(t < 400 && least > 0.0, "{t} s, {least:.0} m");
    assert!((sky.at(1).x - OUTSIDE[0].x).abs() < 500.0, "over the top, 1.3 km off, not 5 km to the side: {:?}", sky.at(1));
}
