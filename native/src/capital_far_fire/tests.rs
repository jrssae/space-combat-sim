// The far capitals' fire (M10-T85), beside the kernel and outside its engine-free guard (test builds only).
use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::Basis;

use super::*;
use crate::capital_gun_kernels::{GunSpec, ROLE_AC, ROLE_AF, ROLE_DUAL, WARHEAD_MISSILE, WARHEAD_NONE};
use crate::relations::{FRIENDLY, HOSTILE, Relations};
use crate::rows::{FLAG_DISGUISE_SHIFT, FLAG_TIER, ROLE_COMBAT, ROLE_SURFACE, Surface};
use crate::surface::from_packed;

const TPS: i64 = 60;
const KIND_SHIP: u8 = 0;
const KIND_CAPITAL: u8 = 1;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// A long box along z (half extents 20 x 10 x 200) round its centre.
fn hull() -> Surface {
    from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 10.0, 200.0], 0.0)
}

// Tier rows of (body, position, radius, kind, faction, flags); every capital holds `hull()`.
fn rows_of(bodies: &[(i64, Vector3, f64, u8, u32, u32)]) -> Rows {
    let mut rows = Rows::default();
    let mut map = HashMap::new();
    for &(body, at, radius, kind, faction, flags) in bodies {
        rows.body_ids.push(body);
        rows.ids.push(body + 5000);
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(radius);
        rows.kinds.push(kind);
        rows.flags.push(flags);
        rows.hull_ids.push(body + 1000);
        rows.handles.push(body);
        rows.rigid.push(false);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(if kind == KIND_CAPITAL { ROLE_SURFACE } else { ROLE_COMBAT });
        if kind == KIND_CAPITAL {
            map.insert(body, Arc::new(hull()));
        }
    }
    rows.node_count = bodies.len();
    rows.surfaces = Some(Arc::new(map));
    rows
}

fn gun(role: u8) -> GunSpec {
    GunSpec {
        launcher: false,
        role,
        damage: 30.0,
        barrels: 1,
        burst_shots: 3,
        burst_spacing_s: 0.5,
        cycle_s: 3.0,
        speed_mps: 1800.0,
        range_m: 4000.0,
        lifetime_s: 2.5,
        hit_radius_m: 1.0,
        spread_rad: 0.2f64.to_radians(),
        traverse_rad_s: 1.0,
        elevation_rad_s: 1.0,
        nav_gain: 0.0,
        turn_rad_s: 0.0,
        speed_up: None,
        warhead: WARHEAD_NONE,
        color: [1.0; 4],
        look: 0,
        toughness: 1,
    }
}

// Factions 0 and 1 hostile to each other, 2 friendly to everyone.
fn table() -> Relations {
    Relations::new(3, &[FRIENDLY, HOSTILE, FRIENDLY, HOSTILE, FRIENDLY, FRIENDLY, FRIENDLY, FRIENDLY, FRIENDLY]).expect("three factions")
}

struct Run {
    rows: Rows,
    mounts: Vec<Mount>,
    owners: Vec<Owner>,
    owner_of: Vec<u32>,
    owner_rows: Vec<i32>,
    relations: Relations,
    far: Far,
    tick: i64,
    hits: Vec<FarHit>,
    shots: Vec<FarShot>,
}

impl Run {
    // Ship 1 (faction 0) at the origin with a turret on its top facing up; target ship 2 (faction 1) 2 km off along -z.
    fn duel(spec: GunSpec, target: (f64, u8, u32)) -> Run {
        let rows = rows_of(&[
            (1, v(0.0, 0.0, 0.0), 200.0, KIND_CAPITAL, 0, FLAG_TIER),
            (2, v(0.0, 0.0, -2000.0), target.0, target.1, 1, FLAG_TIER | target.2),
        ]);
        let mount = Mount::new(1, 1, v(0.0, 10.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 100f64.to_radians(), false, 5.0, spec);
        Run {
            rows,
            mounts: vec![mount],
            owners: vec![Owner { body: 1, bodies: vec![1], ..Owner::default() }, Owner { body: 2, bodies: vec![2], ..Owner::default() }],
            owner_of: vec![0],
            owner_rows: vec![0, 1],
            relations: table(),
            far: Far::default(),
            tick: 0,
            hits: Vec::new(),
            shots: Vec::new(),
        }
    }

    fn tick(&mut self, seed: u64) {
        let rows = &self.rows;
        let hull_rows: Vec<u32> = (0..rows.body_ids.len() as u32).collect();
        let world = GunWorld {
            rows,
            hull_rows: &hull_rows,
            owner_rows: &self.owner_rows,
            relations: &self.relations,
            row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
            rest: Vector3::ZERO,
            tier_targets: true,
        };
        let clock = Clock { now_s: self.tick as f64 / TPS as f64, tick: self.tick, ticks_per_s: TPS, seed };
        let (mut scratch, mut tally) = (Scratch::default(), Tally::default());
        step(
            &mut self.far,
            &mut self.mounts,
            &mut self.owners,
            &self.owner_of,
            &world,
            &clock,
            &[0.0, 20.0, 100.0],
            &mut scratch,
            &mut tally,
            &mut self.hits,
            &mut self.shots,
        );
        self.tick += 1;
    }

    fn run(&mut self, seconds: i64, seed: u64) {
        for _ in 0..seconds * TPS {
            self.tick(seed);
        }
    }
}

#[test]
fn a_line_at_a_big_hull_meets_its_surface_and_names_the_volume() {
    let rows = rows_of(&[(2, v(0.0, 0.0, -2000.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER)]);
    let clock = Clock { now_s: 0.0, tick: 0, ticks_per_s: TPS, seed: 7 };
    let Struck { point, local, volume, body, .. } = line_hit(&rows, 0, &[], Vector3::ZERO, v(0.0, 0.0, -2000.0), 0.0, 0.0, &clock, 1, 0).expect("on the line");
    assert_eq!(body, 2);
    assert_eq!(volume, 0);
    assert!((point.z + 1800.0).abs() < 0.1, "the near end of the box (z {})", point.z);
    assert!((local.z - 200.0).abs() < 0.1, "in its own frame");
    // Aimed 100 m wide of a 40 m-wide box, it misses.
    assert!(line_hit(&rows, 0, &[], Vector3::ZERO, v(100.0, 0.0, -2000.0), 0.0, 0.0, &clock, 1, 0).is_none());
}

#[test]
fn a_line_meets_a_rotating_piece_standing_before_the_hull() {
    // Row 1 is the hull's drum: a body of its own 300 m nearer, whose surface goes by the hull's name.
    let mut rows = rows_of(&[
        (2, v(0.0, 0.0, -2000.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER),
        (3, v(0.0, 0.0, -1700.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER),
    ]);
    let mut map = HashMap::new();
    map.insert(2, Arc::new(hull()));
    let mut drum = hull();
    drum.named_by = 2;
    map.insert(3, Arc::new(drum));
    rows.surfaces = Some(Arc::new(map));
    let world = GunWorld {
        rows: &rows,
        hull_rows: &[],
        owner_rows: &[],
        relations: &Relations::default(),
        row_of: |body: i64| rows.body_ids.iter().position(|&b| b == body),
        rest: Vector3::ZERO,
        tier_targets: true,
    };
    let pieces = pieces_of(&world, 0);
    assert_eq!(pieces.iter().map(|p| p.body).collect::<Vec<_>>(), vec![3], "the drum is the hull's piece");
    assert!(pieces_of(&world, 1).is_empty(), "and has none of its own");
    let clock = Clock { now_s: 0.0, tick: 0, ticks_per_s: TPS, seed: 7 };
    let Struck { point, local, body, hull, .. } = line_hit(&rows, 0, &pieces, Vector3::ZERO, v(0.0, 0.0, -2000.0), 0.0, 0.0, &clock, 1, 0).expect("on the line");
    assert_eq!((body, hull), (3, rows.hull_ids[1]), "the drum before the hull takes the shot");
    assert!((point.z + 1500.0).abs() < 0.1, "the near end of the drum (z {})", point.z);
    assert!((local.z - 200.0).abs() < 0.1, "in the drum's own frame");
    // Without its pieces the line reaches the hull.
    assert_eq!(line_hit(&rows, 0, &[], Vector3::ZERO, v(0.0, 0.0, -2000.0), 0.0, 0.0, &clock, 1, 0).expect("on the line").body, 2);
}

#[test]
fn a_line_meets_the_drum_of_a_far_hull_that_has_no_row() {
    let mut rows = rows_of(&[(2, v(0.0, 0.0, -2000.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER)]);
    let mut drum = hull();
    drum.named_by = 2;
    rows.surfaces = Some(Arc::new(HashMap::from_iter([(2, Arc::new(hull())), (3, Arc::new(drum))])));
    rows.far_parts.push(crate::rows::FarPart { body: 3, hull: -30, basis: Basis::IDENTITY, origin: v(0.0, 0.0, -1700.0), velocity: Vector3::ZERO });
    let world = GunWorld {
        rows: &rows,
        hull_rows: &[],
        owner_rows: &[],
        relations: &Relations::default(),
        row_of: |body: i64| rows.body_ids.iter().position(|&b| b == body),
        rest: Vector3::ZERO,
        tier_targets: true,
    };
    let clock = Clock { now_s: 0.0, tick: 0, ticks_per_s: TPS, seed: 7 };
    let struck = line_hit(&rows, 0, &pieces_of(&world, 0), Vector3::ZERO, v(0.0, 0.0, -2000.0), 0.0, 0.0, &clock, 1, 0).expect("on the line");
    assert_eq!((struck.body, struck.hull), (3, -30), "the drum before the hull takes the shot");
    assert!((struck.point.z + 1500.0).abs() < 0.1, "the near end of the drum (z {})", struck.point.z);
    let aim = far_aim(&rows, 0, &pieces_of(&world, 0), Vector3::ZERO, Vector3::ZERO);
    assert!((aim.z + 1500.0).abs() < 0.1, "a gun with no point of its own aims at the drum in its way (z {})", aim.z);
}

#[test]
fn a_line_at_a_fighter_meets_its_sphere() {
    let rows = rows_of(&[(2, v(0.0, 0.0, -1000.0), 10.0, KIND_SHIP, 1, FLAG_TIER)]);
    let clock = Clock { now_s: 0.0, tick: 0, ticks_per_s: TPS, seed: 7 };
    let Struck { point, volume, .. } = line_hit(&rows, 0, &[], Vector3::ZERO, v(0.0, 0.0, -1000.0), 0.0, 0.0, &clock, 1, 0).expect("on the line");
    assert_eq!(volume, -1);
    assert!((point.z + 995.0).abs() < 0.01, "on half its radius");
}

// What a gun of `spread_deg` and `speed_mps` hits a fighter with a raider's bounding radius with, 2 km away, over many shots.
fn fighter_hit_rate(spread_deg: f64, speed_mps: f64, fixed: bool) -> f64 {
    let spec = GunSpec { burst_shots: 1, cycle_s: 1.0, speed_mps, spread_rad: spread_deg.to_radians(), ..gun(ROLE_DUAL) };
    let mut run = Run::duel(spec, (18.3, KIND_SHIP, 0));
    if fixed {
        run.mounts = vec![Mount::new(1, 1, v(0.0, 10.0, -205.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 5f64.to_radians(), true, 0.0, spec)];
    }
    run.run(3000, 7);
    run.hits.len() as f64 / run.mounts[0].shots as f64
}

#[test]
fn a_far_bolt_hits_a_fighter_about_as_often_as_a_near_one_whatever_its_spread() {
    // Near, a Hyperion's guns hit raiders from 1.6 to 3 km off with 74 of 355 pulses and 16 of 241 plasma bolts.
    let (pulse, plasma) = (fighter_hit_rate(0.3, 1500.0, false), fighter_hit_rate(1.5, 1800.0, false));
    assert!((0.15..=0.30).contains(&pulse), "a narrow gun hits with {pulse:.3}");
    assert!((0.02..=0.07).contains(&plasma), "a wide gun hits with {plasma:.3}");
    // A gun fixed to the bow fires once its line touches the fighter's bounding sphere: 8 of 40 near.
    let bow = fighter_hit_rate(0.1, 2000.0, true);
    assert!((0.12..=0.28).contains(&bow), "a bow gun hits with {bow:.3}");
}

#[test]
fn a_far_turret_fires_its_cycle_and_its_bolts_land_on_the_hull() {
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    run.owner_rows[1] = -1; // only the shooter rolls
    run.run(30, 7);
    // Bursts of 3 every 3 s (the first roll comes a second after it went far): 9 or 10 cycles.
    let shots = run.mounts[0].shots;
    assert!((27..=30).contains(&shots), "{shots} shots in 30 s");
    assert!(run.hits.len() as i64 >= shots * 6 / 10, "{} hits of {shots} on a 40 x 20 m end", run.hits.len());
    assert!(run.hits.iter().all(|h| h.volume == 0 && h.body == 2 && h.hull == 1002 && h.damage == 30.0));
    assert_eq!(run.far.tally.rolls, 29, "a roll a second once far");
}

#[test]
fn a_ship_just_gone_far_neither_bursts_nor_waits() {
    // Its near mount fired a moment ago: the far rolls wait out its cycle.
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    run.mounts[0].ready_at = 2.5;
    run.mounts[0].target = 2;
    run.run(2, 7);
    assert_eq!(run.mounts[0].shots, 0, "nothing before it is ready");
    run.run(2, 7);
    assert_eq!(run.mounts[0].shots, 2, "its burst from when it is ready (2.5 s and 3 s)");
    // One idle a long time fires one burst's worth from when it went far, not the cycles it missed.
    let mut idle = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    idle.mounts[0].ready_at = -100.0;
    idle.run(2, 7);
    assert!(idle.mounts[0].shots <= 3, "{} shots", idle.mounts[0].shots);
}

#[test]
fn the_rolls_are_seeded() {
    let mut a = Run::duel(gun(ROLE_DUAL), (12.0, KIND_SHIP, 0));
    let mut b = Run::duel(gun(ROLE_DUAL), (12.0, KIND_SHIP, 0));
    a.run(20, 7);
    b.run(20, 7);
    assert_eq!(a.hits, b.hits);
    assert!(!a.hits.is_empty() && a.hits.len() < a.mounts[0].shots as usize, "a fighter dodges some ({} of {})", a.hits.len(), a.mounts[0].shots);
}

#[test]
fn a_disguised_hostile_is_passed_by() {
    // Ship 2 broadcasts faction 2 (friendly to everyone): ship 1's turret never takes it.
    let disguise = (2 + 1) << FLAG_DISGUISE_SHIFT;
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, disguise));
    run.run(10, 7);
    assert_eq!(run.mounts[0].shots, 0);
    assert!(run.hits.is_empty());
}

#[test]
fn a_ship_out_of_the_far_rows_rolls_nothing() {
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    run.owner_rows = vec![-1, -1]; // in play, a hulk or disabled: the shell names no far row
    run.run(10, 7);
    assert_eq!(run.mounts[0].shots, 0);
    assert_eq!(run.far.tally.rolls, 0);
}

#[test]
fn the_brains_order_takes_the_heavy_weapons() {
    // Two hostile capitals; the order names the farther one.
    let rows = rows_of(&[
        (1, v(0.0, 0.0, 0.0), 200.0, KIND_CAPITAL, 0, FLAG_TIER),
        (2, v(0.0, 0.0, -1500.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER),
        (3, v(0.0, 0.0, 3000.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER),
    ]);
    let mut run = Run::duel(gun(ROLE_AC), (200.0, KIND_CAPITAL, 0));
    run.rows = rows;
    run.owners[0].order = 3;
    run.owner_rows = vec![0, 1];
    run.run(5, 7);
    assert!(!run.hits.is_empty());
    assert!(run.hits.iter().all(|h| h.body == 3), "on its order, not the nearer ship");
}

#[test]
fn the_targets_batteries_take_their_share() {
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    // On its bow, where nothing of its own hull hides the shots.
    let mut pd = Mount::new(2, 9, v(0.0, 10.0, 205.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 100f64.to_radians(), false, 1.0, GunSpec { cycle_s: 0.25, range_m: 1500.0, ..gun(ROLE_PD) });
    pd.works = true;
    run.mounts.push(pd);
    run.owner_of.push(1);
    run.run(600, 7);
    let landed = run.hits.len() as f64;
    let down = run.far.tally.bolts_down as f64;
    assert!(landed < 0.05 * (down + landed), "a bolt a second is no load for four pulses a second: {down} of {} taken", down + landed);
    // With its battery lost, nothing is taken.
    run.mounts[1].works = false;
    let before = run.far.tally.bolts_down;
    run.run(30, 7);
    assert_eq!(run.far.tally.bolts_down, before);
}

#[test]
fn a_far_round_arrives_after_its_flight_with_its_warhead() {
    let spec = GunSpec {
        launcher: true,
        burst_shots: 1,
        speed_mps: 350.0,
        range_m: 6000.0,
        lifetime_s: 20.0,
        cycle_s: 12.0,
        damage: 40.0,
        warhead: WARHEAD_MISSILE,
        ..gun(ROLE_DUAL)
    };
    let mut run = Run::duel(spec, (200.0, KIND_CAPITAL, 0));
    run.run(2, 7);
    assert_eq!(run.far.rounds.len(), 1, "a round in flight");
    assert!(run.hits.is_empty(), "not yet: 1 800 m at 350 m/s");
    run.run(5, 7);
    assert_eq!(run.hits.len(), 1);
    assert_eq!(run.hits[0].damage, 60.0, "its hit and its warhead's blast");
    assert_eq!(run.hits[0].volume, 0);
}

#[test]
fn a_round_whose_target_is_gone_is_lost() {
    let spec = GunSpec { launcher: true, burst_shots: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, cycle_s: 12.0, warhead: WARHEAD_MISSILE, ..gun(ROLE_DUAL) };
    let mut run = Run::duel(spec, (200.0, KIND_CAPITAL, 0));
    run.run(2, 7);
    run.rows.body_ids[1] = 99; // its target left the rows
    run.run(6, 7);
    assert!(run.hits.is_empty());
    assert_eq!(run.far.tally.rounds_lost, 1);
}

// Far, a pair locked ahead fires only down lines that meet the target, and lands both sides' bolts on it.
#[test]
fn a_round_does_not_wait_for_the_next_pilot_of_a_pooled_ship() {
    let spec = GunSpec { launcher: true, burst_shots: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, cycle_s: 12.0, warhead: WARHEAD_MISSILE, ..gun(ROLE_DUAL) };
    let mut run = Run::duel(spec, (200.0, KIND_CAPITAL, 0));
    run.run(2, 7);
    let target = run.rows.body_ids[1];
    run.far.lose_rounds_at(99);
    assert_eq!(run.far.rounds.len(), 1, "another body's round flies on");
    run.far.lose_rounds_at(target); // back to its pool, and out again as somebody new on the same row
    assert!(run.far.rounds.is_empty());
    run.run(6, 7);
    assert!(run.hits.is_empty());
    assert_eq!(run.far.tally.rounds_lost, 1);
}

#[test]
fn far_guns_that_cross_ahead_fire_only_when_their_lines_meet_the_target() {
    let mut run = Run::duel(GunSpec { spread_rad: 0.0, ..gun(ROLE_DUAL) }, (200.0, KIND_CAPITAL, 0));
    run.mounts = [150.0, -150.0]
        .iter()
        .map(|&x| {
            let at = v(x, 0.0, 0.0);
            let mut m = Mount::new(1, 1, at, v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 0.0, true, 5.0, run.mounts[0].spec).with_pick_cone(25f64.to_radians());
            m.set_crossing(500.0, 0.0);
            m
        })
        .collect();
    run.owner_of = vec![0; 2];
    let mut high = run.rows.positions[1];
    for _ in 0..10 * TPS {
        run.tick(7);
    }
    let sides: Vec<usize> = [0, 1].iter().map(|&k| run.hits.iter().filter(|h| h.mount == k).count()).collect();
    assert!(sides[0] >= 6 && sides[1] >= 6, "both sides land: {sides:?}");
    run.hits.clear();
    run.shots.clear();
    high.y = 60.0;
    run.rows.positions[1] = high;
    for _ in 0..10 * TPS {
        run.tick(7);
    }
    assert!(run.shots.is_empty(), "a hull above the lines is not fired at");
}

#[test]
fn a_far_ship_under_a_cease_fire_ends_its_burst_and_fires_no_more() {
    let mut run = Run::duel(gun(ROLE_DUAL), (200.0, KIND_CAPITAL, 0));
    run.run(5, 7);
    let fired = run.mounts[0].shots;
    assert!(fired > 0);
    run.owners[0].fire.cease = true;
    run.run(20, 7);
    assert!(run.mounts[0].shots - fired < 3, "the rest of a burst at most");
    assert_eq!((run.mounts[0].burst_fired, run.mounts[0].target), (0, 2), "still laid on its target");
}

// Flies the target round ship 1's turret at 1 km, `rate` rad/s, for `seconds`.
fn orbit(run: &mut Run, rate: f64, seconds: i64) {
    for k in 0..seconds * TPS {
        let (s, c) = (rate * k as f64 / TPS as f64).sin_cos();
        run.rows.positions[1] = v((1000.0 * s) as f32, 10.0, (-1000.0 * c) as f32);
        run.rows.velocities[1] = v((1000.0 * rate * c) as f32, 0.0, (1000.0 * rate * s) as f32);
        run.tick(7);
    }
}

#[test]
fn a_far_turret_too_slow_for_a_crossing_fighter_does_not_fire_at_it() {
    let mut slow = Run::duel(GunSpec { traverse_rad_s: 0.1, ..gun(ROLE_DUAL) }, (12.0, KIND_SHIP, 0));
    orbit(&mut slow, 0.2, 25);
    assert_eq!(slow.mounts[0].shots, 0, "it trails behind the fighter as it would near");
    let mut quick = Run::duel(gun(ROLE_DUAL), (12.0, KIND_SHIP, 0));
    orbit(&mut quick, 0.2, 25);
    assert!((21..=27).contains(&quick.mounts[0].shots), "one that keeps up fires its full cycles ({})", quick.mounts[0].shots);
}

#[test]
fn a_far_turret_turns_to_a_new_target_before_it_fires() {
    let mut run = Run::duel(GunSpec { traverse_rad_s: 0.2, ..gun(ROLE_DUAL) }, (200.0, KIND_CAPITAL, 0));
    run.rows.positions[1] = v(2000.0, 0.0, 0.0); // a quarter turn away: 7.9 s
    run.run(7, 7);
    assert_eq!(run.mounts[0].shots, 0, "still turning");
    assert!(run.mounts[0].azimuth.abs() > 1.0, "and on its way");
    run.run(4, 7);
    assert!((1..=4).contains(&run.mounts[0].shots), "{} shots once laid", run.mounts[0].shots);
}

#[test]
fn only_batteries_that_bear_on_the_shot_take_it() {
    let battery = |axis: Vector3, zero: Vector3| {
        let mut pd = Mount::new(2, 9, v(0.0, 0.0, 0.0), axis, zero, 80f64.to_radians(), false, 1.0, GunSpec { cycle_s: 0.25, range_m: 1500.0, ..gun(ROLE_PD) });
        pd.works = true;
        pd
    };
    let run_with = |batteries: Vec<Mount>| {
        // Sixteen barrels a shot: more than one battery takes.
        let mut run = Run::duel(GunSpec { barrels: 16, ..gun(ROLE_DUAL) }, (200.0, KIND_CAPITAL, 0));
        for (k, m) in batteries.into_iter().enumerate() {
            run.mounts.push(Mount { id: 9 + k as i64, ..m });
            run.owner_of.push(1);
        }
        run.run(120, 7);
        run.far.tally.bolts_down
    };
    // The shots come from +z: a battery that looks at -z never sees them.
    let away = || battery(v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0));
    let toward = || battery(v(0.0, 0.0, 1.0), v(0.0, 1.0, 0.0));
    assert_eq!(run_with(vec![away(), away()]), 0, "none bears");
    let one = run_with(vec![toward()]);
    let both = run_with(vec![toward(), toward()]);
    assert!(one > 0 && both > one, "{one} by one, {both} by two");
}

#[test]
fn a_far_ships_tubes_launch_in_turn_reload_by_themselves_and_run_dry() {
    use crate::capital_gun_kernels::one_by_one::{Magazine, Tubes};
    let missile = GunSpec { launcher: true, warhead: 1, burst_shots: 1, cycle_s: 12.0, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, ..gun(ROLE_AC) };
    let mut run = Run::duel(missile, (300.0, KIND_CAPITAL, 0));
    let mut second = run.mounts[0].clone();
    second.id = 2;
    run.mounts.push(second);
    run.owner_of.push(0);
    for m in &mut run.mounts {
        (m.apart_s, m.tubes) = (1.0, Some(Tubes::new(2, 0)));
    }
    run.owners[0].magazines = vec![Magazine { left: 10, full: 10 }];
    let left = |run: &Run| run.owners[0].magazines[0].left;
    run.run(10, 7);
    assert_eq!((left(&run), run.far.tally.rounds), (6, 4), "its four tubes once in 10 s");
    run.run(7, 7);
    assert_eq!(left(&run), 2, "and once more when they are loaded");
    run.run(60, 7);
    assert_eq!((left(&run), run.far.tally.rounds, run.owners[0].ran_dry), (0, 10, true), "then what is left, and no more");
}

#[test]
fn a_far_captain_keeps_its_rounds_for_a_capital_in_the_fight() {
    let spec = GunSpec { launcher: true, burst_shots: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, cycle_s: 12.0, warhead: WARHEAD_MISSILE, ..gun(ROLE_AF) };
    let mut run = Run::duel(spec, (8.0, KIND_SHIP, 0));
    run.run(5, 7);
    assert_eq!(run.shots.len(), 1, "a fighter alone gets one");
    let mut run = Run::duel(spec, (8.0, KIND_SHIP, 0));
    run.rows = rows_of(&[
        (1, Vector3::ZERO, 200.0, KIND_CAPITAL, 0, FLAG_TIER),
        (2, v(0.0, 0.0, -2000.0), 8.0, KIND_SHIP, 1, FLAG_TIER),
        (3, v(0.0, 300.0, -9000.0), 200.0, KIND_CAPITAL, 1, FLAG_TIER),
    ]);
    run.run(30, 7);
    assert!(run.shots.is_empty(), "none while a warship is about");
}

#[test]
fn a_rebase_with_a_far_round_in_flight_changes_nothing_of_its_landing() {
    let spec = GunSpec { launcher: true, burst_shots: 1, speed_mps: 350.0, range_m: 6000.0, lifetime_s: 20.0, cycle_s: 12.0, warhead: WARHEAD_MISSILE, ..gun(ROLE_DUAL) };
    let landed = |moved: Vector3| {
        let mut run = Run::duel(spec.clone(), (200.0, KIND_CAPITAL, 0));
        run.run(2, 7);
        for at in run.rows.positions.iter_mut() {
            *at = add(*at, moved);
        }
        run.far.shift(moved);
        run.run(5, 7);
        assert_eq!(run.hits.len(), 1);
        run.hits[0].local
    };
    let (still, after) = (landed(Vector3::ZERO), landed(v(-9000.0, 0.0, -16000.0)));
    assert!(length(sub(after, still)) < 0.1, "the same place on its hull: {still:?}, {after:?}");
}

#[test]
fn a_far_warship_leaves_an_enemys_freighter_without_guns_alone() {
    let spec = GunSpec { lifetime_s: 5.0, ..gun(ROLE_DUAL) };
    let beside_one = |hunters: Vec<bool>| {
        let mut run = Run::duel(spec, (60.0, KIND_SHIP, 0));
        run.rows.prey.harmless = std::sync::Arc::new([run.rows.body_ids[1]].into());
        run.rows.prey.hunters = hunters;
        run.run(20, 7);
        run.shots.len() + run.hits.len()
    };
    assert_eq!(beside_one(vec![]), 0);
    assert!(beside_one(vec![true]) > 0, "raiders go after it");
}

#[test]
fn far_guns_that_take_turns_keep_their_spacing_and_their_rate() {
    let spec = GunSpec { burst_shots: 1, cycle_s: 5.0, ..gun(ROLE_DUAL) };
    let mut run = Run::duel(spec, (200.0, KIND_CAPITAL, 0));
    run.owner_rows[1] = -1;
    run.mounts.truncate(1);
    run.owner_of.truncate(1);
    run.mounts[0].takes_turns = true;
    for k in 2..5 {
        let mut m = run.mounts[0].clone();
        m.id = k;
        run.mounts.push(m);
        run.owner_of.push(0);
    }
    let mut left = Vec::new();
    for _ in 0..60 * TPS {
        run.tick(7);
        if let Some(t) = run.owners[0].turn.last_at
            && left.last() != Some(&t)
        {
            left.push(t);
        }
    }
    let shots: Vec<i64> = run.mounts.iter().map(|m| m.shots).collect();
    assert!(shots.iter().all(|&n| (10..=12).contains(&n)), "each keeps its own rate: {shots:?}");
    assert_eq!(left.len() as i64, shots.iter().sum::<i64>(), "one at a time: {left:?}");
    assert!(left.windows(2).all(|w| w[1] - w[0] >= 1.25 - 1e-6), "a quarter of the cycle apart at least: {left:?}");
}

#[test]
fn a_far_gun_that_aims_in_a_cone_fires_inside_it_only_and_never_through_its_own_hull() {
    let own = |x: f32| v(x, 0.0, 190.0);
    // A gun beside the hull's stern: 20 degrees outward free, 20 inward its own hull, 40 outward past its cone.
    for (off, lands) in [(0.0f64, true), (20.0, true), (-20.0, false), (40.0, false)] {
        let mut run = Run::duel(GunSpec { spread_rad: 0.0, ..gun(ROLE_DUAL) }, (200.0, KIND_CAPITAL, 0));
        let mut m = Mount::new(1, 1, own(60.0), v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), 30f64.to_radians(), false, 0.0, run.mounts[0].spec);
        m.set_crossing(500.0, 10.0);
        run.mounts = vec![m];
        let a = off.to_radians();
        run.rows.positions[1] = add(own(60.0), v((2000.0 * a.sin()) as f32, 0.0, (-2000.0 * a.cos()) as f32));
        run.run(10, 7);
        assert_eq!(!run.shots.is_empty(), lands, "{off} deg off the bow");
        assert_eq!(!run.hits.is_empty(), lands);
    }
}
