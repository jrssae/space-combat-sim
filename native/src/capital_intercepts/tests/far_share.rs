// The far fire's share of rounds shot down against these batteries' real pulses, over the same loads (`capital_far_fire`).
use super::*;
use crate::capital_far_fire::{self as far, Clock, Far, Round};
use crate::capital_gun_kernels::{Scratch, Tally};
use crate::v3::{length, sub};

const TICKS_PER_S: i64 = 60;
const SPREAD_DEG: f64 = 0.22;
const HIGH_M: f32 = 4000.0;

// `waves` waves of `each` rounds that need `hits` pulses, `apart_s` between them, at our deck from straight above, with `batteries` along it. `long`: at a
// long hull's middle from ships abreast, a salvo of four waves every 20 s, the batteries at its stern.
#[derive(Clone, Copy, Debug)]
struct Load {
    batteries: usize,
    each: usize,
    hits: u8,
    apart_s: f64,
    waves: usize,
    speed_mps: f64,
    radius_m: f64,
    long: bool,
}

// A warship 1.7 km long: its batteries stand far from where the rounds land, well inside its bounding sphere.
const LONG_M: f64 = 860.0;
const STERN_M: f32 = 780.0;

impl Load {
    fn rounds(&self) -> usize {
        self.each * self.waves
    }

    fn arrive_tick(&self, wave: usize) -> i64 {
        let salvos_s = if self.long { (wave / 4) as f64 * (20.0 - 4.0 * self.apart_s) } else { 0.0 };
        ((20.0 + wave as f64 * self.apart_s + salvos_s) * TICKS_PER_S as f64).round() as i64
    }

    // Where round `k` of a wave comes down on the deck: apart, as rounds of several launchers are.
    fn place(&self, k: usize) -> Vector3 {
        if self.long {
            return v(0.0, 10.0, 0.0);
        }
        v((k % 3) as f32 * 12.0 - 12.0, 10.0, k as f32 * 260.0 / self.each as f32 - 130.0)
    }

    // Where round `k` comes from.
    fn from(&self, k: usize) -> Vector3 {
        let at = self.place(k);
        let abreast = if self.long { (k as f32 - (self.each - 1) as f32 * 0.5) * 900.0 } else { 0.0 };
        v(at.x, HIGH_M, at.z + abreast)
    }

    fn rows(&self) -> Rows {
        let mut rows = world_rows(v(3000.0, 0.0, 0.0));
        if self.long {
            rows.radii[0] = LONG_M;
            let long = from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 10.0, 850.0], 0.0);
            Arc::make_mut(rows.surfaces.as_mut().unwrap()).insert(OURS, Arc::new(long));
        }
        rows
    }

    fn mounts(&self) -> Vec<Mount> {
        (0..self.batteries)
            .map(|b| {
                let z = (b as f32 - (self.batteries - 1) as f32 * 0.5) * 60.0 + if self.long { STERN_M } else { 0.0 };
                let spec = battery_spec(0.25, 4, SPREAD_DEG);
                Mount::new(OURS, 7 + b as i64, v(0.0, 10.0, z), v(0.0, 1.0, 0.0), v(0.0, 0.0, -1.0), 90f64.to_radians(), false, 3.0, spec)
            })
            .collect()
    }

    // The share the batteries' real pulses take.
    fn near(&self) -> f64 {
        let mut sim = Sim::with_rows(self.rows(), battery_spec(0.25, 4, SPREAD_DEG));
        sim.mounts = self.mounts();
        sim.owner_of = vec![0; self.batteries];
        for tick in 0..=self.arrive_tick(self.waves) {
            for wave in 0..self.waves {
                for k in 0..self.each {
                    let way = sub(self.place(k), self.from(k));
                    let flight = (f64::from(length(way)) / self.speed_mps * TICKS_PER_S as f64).round() as i64;
                    if self.arrive_tick(wave) - flight != tick {
                        continue;
                    }
                    let velocity = scale(way, (1.0 / (flight as f64 * DT)) as f32);
                    let gone = sim.now_s + flight as f64 * DT + 0.02;
                    let id = sim.add(ENEMY, 1, ik::KIND_MISSILE, self.from(k), velocity, self.radius_m, self.hits, gone);
                    sim.missiles.push(Missile { bolt: id, target: OURS, mount: 0, nav_gain: 0.0, turn_rad_s: 0.0, warhead: WARHEAD_TORPEDO, leaving: None, speeding: None });
                }
            }
            sim.tick();
        }
        sim.guards.tally.down.iter().sum::<i64>() as f64 / self.rounds() as f64
    }

    // The share the far fire's rolls take.
    fn far(&self, seed: u64) -> f64 {
        let rows = self.rows();
        let relations = relations();
        let hull_rows: Vec<u32> = (0..rows.body_ids.len() as u32).collect();
        let world = GunWorld {
            rows: &rows,
            hull_rows: &hull_rows,
            owner_rows: &[-1],
            relations: &relations,
            row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
            rest: Vector3::ZERO,
            tier_targets: true,
        };
        let (mut mounts, mut state) = (self.mounts(), Far::default());
        let mut owners = vec![Owner { body: OURS, bodies: vec![OURS], ..Owner::default() }];
        for wave in 0..self.waves {
            for k in 0..self.each {
                state.rounds.push(Round {
                    mount: 0,
                    shooter: ENEMY,
                    shooter_ix: 1,
                    shooter_flags: LIVE,
                    target: OURS,
                    from: self.from(k),
                    arrive_tick: self.arrive_tick(wave),
                    damage: 100.0,
                    toughness: self.hits,
                    speed_mps: self.speed_mps,
                    radius_m: self.radius_m,
                    chance: 1.0,
                    lane: (wave * 64 + k) as i64,
                });
            }
        }
        let owner_of = vec![0; self.batteries];
        let (mut hits, mut shots) = (Vec::new(), Vec::new());
        for tick in 0..=self.arrive_tick(self.waves) {
            let clock = Clock { now_s: tick as f64 * DT, tick, ticks_per_s: TICKS_PER_S, seed };
            far::step(&mut state, &mut mounts, &mut owners, &owner_of, &world, &clock, &[0.0; 3], &mut Scratch::default(), &mut Tally::default(), &mut hits, &mut shots);
        }
        assert_eq!(state.tally.rounds_down as usize + hits.len(), self.rounds(), "each is shot down or lands");
        state.tally.rounds_down as f64 / self.rounds() as f64
    }
}

// One torpedo at a time up to waves that no battery can hold, rounds that need one pulse and several, one battery and more.
#[test]
fn the_far_batteries_share_their_fire_as_the_near_ones_do() {
    let (mut count, mut off) = (0.0, 0.0);
    for (speed_mps, radius_m, hits) in [(250.0, 3.0, 3), (350.0, 2.0, 1), (350.0, 3.0, 3)] {
        for batteries in [1, 3] {
            for each in [1, 4, 8, 16] {
                for apart_s in [10.0, 2.0] {
                    let load = Load { batteries, each, hits, apart_s, waves: 12, speed_mps, radius_m, long: false };
                    let (near, far) = (load.near(), (1..=3).map(|seed| load.far(seed)).sum::<f64>() / 3.0);
                    println!("{load:?}: near {near:.2}, far {far:.2}");
                    assert!((near - far).abs() <= 0.15, "{load:?}: near {near:.2}, far {far:.2}");
                    count += 1.0;
                    off += (near - far).abs();
                }
            }
        }
    }
    assert!(off / count <= 0.03, "{:.3} apart on the mean", off / count);
}

#[test]
fn and_at_a_long_ship_whose_batteries_stand_far_from_where_the_rounds_land() {
    for batteries in [1, 2] {
        for each in [1, 2, 4, 6, 8] {
            let load = Load { batteries, each, hits: 3, apart_s: 2.0, waves: 16, speed_mps: 250.0, radius_m: 3.0, long: true };
            let (near, far) = (load.near(), (1..=3).map(|seed| load.far(seed)).sum::<f64>() / 3.0);
            println!("{load:?}: near {near:.2}, far {far:.2}");
            assert!((near - far).abs() <= 0.15, "{load:?}: near {near:.2}, far {far:.2}");
        }
    }
}
