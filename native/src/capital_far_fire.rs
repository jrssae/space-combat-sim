// Far capitals fire (M10-T85): a real capital beyond the low-attention tier's radius is a tier row with no body, and its guns
// and launchers fire there as seeded rolls instead of bolts. Once a second (staggered by ship) each mount picks as it would
// near (its brain's order for the heavy weapons, the disguise, its arc, its own hull), counts the shots its own cycle gives
// since the last roll (bursts, its ship's rate of fire), and rolls each bolt's line against the target's hull: a big hull's
// surface, so a hit names its section, a fighter's share of its sphere. Missiles and torpedoes are rounds that arrive after
// their flight. A turret gets only the time since its last roll to turn. The target's interceptors share their pulses among the
// rounds and bolts that come at its hull (`capital_far_pulses`), rounds first. The hits land on the damage store in one
// batch (`capital_gun_rows`). The mounts' own timers carry over both ways, so a ship crossing the edge neither bursts nor
// pauses. Run on the main thread in mount order with no randomness but the seeded hash, so 1 and 6 threads roll alike.
// Engine-free (test_sim_core reads this file): rows in, plain numbers out, no statics.
use std::collections::HashMap;

use godot::builtin::{Basis, Vector3};

use crate::capital_far_pulses::{Battery, Pulses, Threat, WATCH_STEPS};
use crate::capital_gun_arcs as arcs;
use crate::capital_gun_kernels::{self as ck, GunBodies, GunWorld, Mount, Owner, ROLE_PD, Scratch, Tally, is_capital};
use crate::rows::{Piece, Rows, seen_ix};
use crate::station_target::span_m;
use crate::surface::{from_body, into_body, sweep};
use crate::tier_fire::roll;
use crate::turret_kernels as tk;
use crate::v3::{add, cross, dot, length, normalized, scale, sub, xform, xform_inv};

/// Rolls a ship's mounts are given apart by ship index, so a fleet's rolls spread over the second.
pub const STAGGER_TICKS: i64 = 7;
/// What a target's unforeseen manoeuvres add to a bolt's miss while it flies, m/s^2: a fighter's, a
/// capital's.
pub const FIGHTER_DODGE_MPS2: f64 = 10.0;
pub const CAPITAL_DODGE_MPS2: f64 = 0.5;
/// A fighter is hit on this share of its bounding sphere: as large a disc as its hit volumes show on average from all sides, the
/// bolt's own radius with them (wings and struts reach far beyond the hull).
pub const SPHERE_FACTOR: f64 = 0.5;
/// A round's chance on a fighter: proportional navigation catches one it can out-turn, a long chase lets it slip away.
pub const ROUND_FIGHTER_HIT: f64 = 0.8;
pub const ROUND_FIGHTER_FALLOFF_M: f64 = 12000.0;
/// Most shots a mount takes in one roll (a cycle shorter than a tick's share of the second never happens).
const MOST_SHOTS: u32 = 64;

/// A far shot that struck: its mount, the hull (`Damageable`) and body it struck, where (World), the point in the body's frame,
/// the surface volume (-1 for a sphere) and the hull points.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FarHit {
    pub mount: u32,
    pub shooter: i64,
    pub hull: i64,
    pub body: i64,
    pub point: Vector3,
    pub local: Vector3,
    pub volume: i32,
    pub damage: f64,
}

/// A mount that fired this roll, and what at (a disguised shooter that fires on its transponder's side gives itself away).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FarShot {
    pub mount: u32,
    pub target: i64,
}

/// A far missile or torpedo in flight: who fired it (its row's flags then, for what its target perceives), at what, from
/// where, when it arrives, and its warhead's hull points and toughness.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Round {
    pub mount: u32,
    pub shooter: i64,
    pub shooter_ix: u32,
    pub shooter_flags: u32,
    pub target: i64,
    pub from: Vector3,
    pub arrive_tick: i64,
    pub damage: f64,
    pub toughness: u8,
    pub speed_mps: f64,
    pub radius_m: f64,
    pub chance: f64,
    pub lane: i64,
}

/// Counts since the rows were made (readouts).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct FarTally {
    pub rolls: i64,
    pub bolts: i64,
    pub rounds: i64,
    pub hits: i64,
    pub rounds_down: i64,
    pub bolts_down: i64,
    pub rounds_lost: i64,
}

/// The tick: sim time, the sim clock's tick, its ticks a second, and the seed the rolls hash from.
#[derive(Clone, Copy, Debug)]
pub struct Clock {
    pub now_s: f64,
    pub tick: i64,
    pub ticks_per_s: i64,
    pub seed: u64,
}

/// An interceptor battery as the far fire reads it: its ship, where it stands on it, what it can turn to, and whether it works.
#[derive(Clone, Copy, Debug)]
struct Guard {
    mount: i64,
    owner: i64,
    body: GunBodies,
    local_at: Vector3,
    axis: Vector3,
    zero: Vector3,
    min_elevation: f64,
    arc: Option<arcs::Arc>,
    range_m: f64,
    pulses_per_s: f64,
    pulse_mps: f64,
    spread_rad: f64,
    pulse_radius_m: f64,
}

// A line the target's batteries watch: which of the tick's batteries (from, to), a step's length and how long before the hull a
// shot on it enters the bounding sphere.
#[derive(Clone, Copy, Debug)]
struct Watch {
    first: usize,
    last: usize,
    step_m: f64,
    close_m: f64,
}

// A bolt of this tick's rolls that is on the hull: what it does if it lands, and how the target's batteries see it (`watch`,
// none when none can take it). `at_s` is when its gun fired it: every bolt of a line flies as long, so their order holds.
#[derive(Clone, Copy, Debug)]
struct Bolt {
    hit: FarHit,
    target: i64,
    watch: Option<Watch>,
    at_s: f64,
    toughness: u8,
    speed_mps: f64,
    radius_m: f64,
    lane: i64,
    k: i64,
    lands: bool,
}

/// The far fire's state between ticks: when each ship (by owner) last rolled (NaN: not far), the rounds in flight, the
/// batteries' spent pulses, and every interceptor battery and every bolt on a hull this tick.
#[derive(Clone, Debug, Default)]
pub struct Far {
    pub since: Vec<f64>,
    pub rounds: Vec<Round>,
    pub tally: FarTally,
    pulses: Pulses,
    guards: Vec<Guard>,
    watching: Vec<Battery>,
    bolts: Vec<Bolt>,
    // How the batteries first saw each round in their reach, by its lane and arrival, for the holds until it lands.
    seen: HashMap<(i64, i64), (Watch, Vec<Battery>)>,
    due: Vec<Option<f64>>,
}

impl Far {
    /// Owner `o` leaves (`capital_gun_kernels::remove_owner`): the others keep their place.
    pub fn remove_owner(&mut self, o: usize) {
        if o < self.since.len() {
            self.since.remove(o);
        }
    }

    /// The World moved by `offset`: the places its rounds came from move with it.
    pub fn shift(&mut self, offset: Vector3) {
        for x in &mut self.rounds {
            x.from = add(x.from, offset);
        }
    }

    /// Body `target` went back to its pool: the rounds on their way to it are lost, so none lands on whoever flies it next.
    pub fn lose_rounds_at(&mut self, target: i64) {
        let before = self.rounds.len();
        self.rounds.retain(|x| x.target != target);
        self.tally.rounds_lost += (before - self.rounds.len()) as i64;
    }

    // How ship `target`'s working batteries, if it has any, watch a shot's way from `from` to `aim` on its row `j`.
    fn watch<F: Fn(i64) -> Option<usize>>(&mut self, owners: &[Owner], world: &GunWorld<'_, F>, target: i64, j: usize, from: Vector3, aim: Vector3) -> Option<Watch> {
        let first = self.watching.len();
        let mut step_m = 0.0;
        for g in self.guards.iter().filter(|g| g.owner == target && g.pulses_per_s > 0.0) {
            let owner = owners.iter().find(|o| o.body == target);
            let away_m;
            (step_m, away_m) = g.watch(world, owner, j, from, aim);
            if away_m.iter().all(|m| m.is_nan()) {
                continue;
            }
            self.watching.push(Battery {
                mount: g.mount,
                cycle_s: 1.0 / g.pulses_per_s,
                pulse_mps: g.pulse_mps,
                spread_rad: g.spread_rad,
                pulse_radius_m: g.pulse_radius_m,
                away_m,
            });
        }
        // How far before the hull it enters its bounding sphere.
        let (out, back) = (sub(aim, world.rows.positions[j]), normalized(sub(from, aim)));
        let (along, radius) = (f64::from(dot(out, back)), world.rows.radii[j]);
        let close_m = ((along * along - f64::from(dot(out, out)) + radius * radius).max(0.0).sqrt() - along).max(0.0);
        let last = self.watching.len();
        (last > first).then_some(Watch { first, last, step_m, close_m })
    }

    // Holds the pulses for the rounds in flight that are in reach of ship `target`'s batteries by now, in the order they land, before
    // its bolts are settled.
    fn hold_for_rounds<F: Fn(i64) -> Option<usize>>(&mut self, owners: &[Owner], world: &GunWorld<'_, F>, target: i64, clock: &Clock) {
        let reach_m = self.guards.iter().filter(|g| g.owner == target).fold(0.0, |far, g| g.range_m.max(far));
        let left_s = |x: &Round| (x.arrive_tick - clock.tick) as f64 / clock.ticks_per_s.max(1) as f64;
        let mut coming: Vec<Round> = self.rounds.iter().filter(|x| x.target == target && left_s(x) * x.speed_mps <= reach_m).copied().collect();
        coming.sort_by_key(|x| (x.arrive_tick, x.lane));
        let Some(j) = (world.row_of)(target).filter(|_| !coming.is_empty()) else {
            return;
        };
        let mut pieces = None;
        for x in coming.iter().filter(|x| round_is_hostile(world, j, x)) {
            let key = (x.lane, x.arrive_tick);
            if !self.seen.contains_key(&key) {
                let aim = round_aim(owners, world.rows, j, pieces.get_or_insert_with(|| pieces_of(world, j)), x);
                let first = self.watching.len();
                let none = Watch { first, last: first, step_m: 0.0, close_m: 0.0 };
                let watch = self.watch(owners, world, target, j, x.from, aim).unwrap_or(none);
                self.seen.insert(key, (watch, self.watching.split_off(first)));
            }
            let round = &key;
            let Some((watch, batteries)) = self.seen.get_mut(round) else {
                continue;
            };
            // Those that still work, at the rate they fire now.
            batteries.retain_mut(|b| {
                let rate = self.guards.iter().find(|g| g.mount == b.mount).map_or(0.0, |g| g.pulses_per_s);
                b.cycle_s = 1.0 / rate;
                rate > 0.0
            });
            let threat = watch.threat(clock.now_s + left_s(x), x.toughness, x.speed_mps, x.radius_m);
            self.pulses.hold(batteries, &threat, |n| roll(clock.seed, x.arrive_tick, x.lane, 2000 + n));
        }
    }

    // Settles this tick's bolts with the pulses left for them, in the order they were fired; appends those that land, in roll order.
    fn land_bolts<F: Fn(i64) -> Option<usize>>(&mut self, owners: &[Owner], world: &GunWorld<'_, F>, clock: &Clock, hits: &mut Vec<FarHit>) {
        let mut bolts = std::mem::take(&mut self.bolts);
        let mut order: Vec<usize> = (0..bolts.len()).filter(|&i| bolts[i].watch.is_some()).collect();
        order.sort_by(|&a, &b| {
            let (a, b) = (&bolts[a], &bolts[b]);
            a.at_s.total_cmp(&b.at_s).then(a.lane.cmp(&b.lane)).then(a.k.cmp(&b.k))
        });
        if !order.is_empty() {
            self.pulses.hold_none();
            let mut held: Vec<i64> = Vec::new();
            for &i in &order {
                if !held.contains(&bolts[i].target) {
                    held.push(bolts[i].target);
                    self.hold_for_rounds(owners, world, bolts[i].target, clock);
                }
            }
        }
        for i in order {
            let b = bolts[i];
            let Some(watch) = b.watch else {
                continue;
            };
            let threat = watch.threat(b.at_s, b.toughness, b.speed_mps, b.radius_m);
            let down = self.pulses.take_bolt(&self.watching[watch.first..watch.last], &threat, |n| roll(clock.seed, clock.tick, b.lane, 10_000 + b.k * 256 + n));
            bolts[i].lands = !down;
        }
        for b in &bolts {
            if b.lands {
                self.tally.hits += 1;
                hits.push(b.hit);
            } else {
                self.tally.bolts_down += 1;
            }
        }
        bolts.clear();
        self.bolts = bolts;
    }

    // Whether its target's batteries shoot round `x` down on its way to `aim` on row `j`, with the pulses the rounds before it left.
    fn shoots_down<F: Fn(i64) -> Option<usize>>(&mut self, owners: &[Owner], world: &GunWorld<'_, F>, j: usize, x: &Round, aim: Vector3, clock: &Clock) -> bool {
        let Some(watch) = self.watch(owners, world, x.target, j, x.from, aim) else {
            return false;
        };
        let threat = watch.threat(clock.now_s, x.toughness, x.speed_mps, x.radius_m);
        self.pulses.take(&self.watching[watch.first..watch.last], &threat, |n| roll(clock.seed, clock.tick, x.lane, 2000 + n))
    }
}

impl Watch {
    fn threat(&self, at_s: f64, hits: u8, speed_mps: f64, radius_m: f64) -> Threat {
        Threat { at_s, hits, speed_mps, radius_m, step_m: self.step_m, close_s: self.close_m / speed_mps.max(1.0) }
    }
}

// Whether ship row `j` perceives the shooter of round `x` as hostile.
fn round_is_hostile<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, j: usize, x: &Round) -> bool {
    let target_ix = world.rows.faction_ix[j];
    world.relations.hostile(target_ix, seen_ix(x.shooter_flags, x.shooter_ix, target_ix))
}

// Where round `x` comes down on row `j`: on a station where its ship attacks it.
fn round_aim(owners: &[Owner], rows: &Rows, j: usize, pieces: &[Piece<'_>], x: &Round) -> Vector3 {
    let told = owners.iter().find(|o| o.body == x.shooter && o.attacks_station(rows, j)).and_then(|o| o.order_aim);
    far_aim(rows, j, pieces, told.unwrap_or(Vector3::ZERO), x.from)
}

impl Guard {
    // The last way from `from` to `aim` (on its ship's row `j`) in steps, the hull's end first: a step's length, and how far each is
    // from it, m, NaN where it cannot fire: outside its range or arc, or its own hull between.
    fn watch<F: Fn(i64) -> Option<usize>>(&self, world: &GunWorld<'_, F>, owner: Option<&Owner>, j: usize, from: Vector3, aim: Vector3) -> (f64, [f64; WATCH_STEPS]) {
        let frame = tk::frame(&world.rows.bases[j], world.rows.positions[j], self.local_at, self.axis, self.zero);
        let eye = tk::own_hull::line_start(&frame);
        let way = sub(from, aim);
        let step_m = f64::from(length(way)).min(self.range_m) / WATCH_STEPS as f64;
        let back = normalized(way);
        let away = |k: usize| {
            let at = add(aim, scale(back, ((k as f64 + 0.5) * step_m) as f32));
            let rel = sub(at, frame.pivot);
            let away_m = f64::from(length(rel));
            if away_m > self.range_m {
                return f64::NAN;
            }
            let toward = normalized(rel);
            let turns = match self.arc {
                Some(arc) => arc.bears(&frame, toward, self.min_elevation, arcs::LAID_RAD),
                None => tk::angles_of(&frame, toward).1 >= self.min_elevation,
            };
            if turns && !owner.is_some_and(|o| ck::own_hull_blocks(world, o, self.body, eye, at)) { away_m } else { f64::NAN }
        };
        (step_m, std::array::from_fn(away))
    }
}

/// One tick of the far fire. `world.owner_rows` names each owner's row only while it is a live far row (-1 otherwise). The
/// rounds due land first, then every ship whose roll falls on this tick fires the shots its mounts' cycles gave since its
/// last. Appends the hits and the mounts that fired.
#[allow(clippy::too_many_arguments)]
pub fn step<F: Fn(i64) -> Option<usize>>(
    far: &mut Far,
    mounts: &mut [Mount],
    owners: &mut [Owner],
    owner_of: &[u32],
    world: &GunWorld<'_, F>,
    clock: &Clock,
    warheads: &[f64; 3],
    scratch: &mut Scratch,
    tally: &mut Tally,
    hits: &mut Vec<FarHit>,
    shots: &mut Vec<FarShot>,
) {
    let per_s = clock.ticks_per_s.max(1);
    far.since.resize(owners.len(), f64::NAN);
    far.due.clear();
    let mut any = false;
    for (o, since) in far.since.iter_mut().enumerate() {
        let far_now = world.owner_rows.get(o).is_some_and(|&r| r >= 0);
        if !far_now {
            *since = f64::NAN;
            far.due.push(None);
            continue;
        }
        if since.is_nan() {
            *since = clock.now_s; // just gone far: its mounts' timers stand where the near step left them
            far.due.push(None);
            continue;
        }
        if (clock.tick + o as i64 * STAGGER_TICKS).rem_euclid(per_s) != 0 {
            far.due.push(None);
            continue;
        }
        far.due.push(Some(*since));
        *since = clock.now_s;
        far.tally.rolls += 1;
        any = true;
    }
    if !any && far.rounds.iter().all(|x| x.arrive_tick > clock.tick) {
        return;
    }
    far.watching.clear();
    far.guards.clear();
    far.guards.extend(mounts.iter().filter(|m| m.spec.role == ROLE_PD).map(|m| Guard {
        mount: m.id,
        owner: m.owner,
        body: m.body,
        local_at: m.local_at,
        axis: m.axis,
        zero: m.zero,
        min_elevation: m.min_elevation,
        arc: m.arc,
        range_m: m.spec.range_m,
        pulses_per_s: if m.works { m.rate.max(0.0) / m.spec.cycle_s.max(1e-3) } else { 0.0 },
        pulse_mps: m.spec.speed_mps,
        spread_rad: m.spec.spread_rad,
        pulse_radius_m: m.spec.hit_radius_m,
    }));
    if far.pulses.count() > far.guards.len() {
        let guards = &far.guards;
        far.pulses.keep(|mount| guards.iter().any(|g| g.mount == mount));
    }
    land_rounds(far, owners, world, clock, hits);
    if !any {
        return;
    }
    let mut pieces = Vec::new();
    ck::turns::gate(mounts, owners, owner_of);
    ck::turns::order(mounts, &mut scratch.turn_order);
    for k in 0..mounts.len() {
        let i = scratch.turn_order[k];
        if mounts[i].spec.role == ROLE_PD || mounts[i].house.is_some() {
            continue;
        }
        ck::note_taken(mounts, owner_of, i, scratch);
        if far.due.get(owner_of[i] as usize).copied().flatten().is_some() {
            mounts[i].pick_wait = 0; // every roll is a pick
            ck::note_saved(mounts, owners, owner_of, world, i, clock.now_s, scratch);
        }
        arcs::refresh(mounts, i);
        let m = &mut mounts[i];
        let o = owner_of[i] as usize;
        let (true, Some(Some(from_s))) = (o < owners.len(), far.due.get(o).copied()) else {
            continue;
        };
        let Some(r) = usize::try_from(world.owner_rows[o]).ok() else {
            continue;
        };
        roll_mount(far, m, i, owners, o, world, r, from_s, clock, warheads, scratch, tally, &mut pieces, shots);
        if shots.last().is_some_and(|s| s.mount as usize == i) {
            let left_s = mounts[i].tubes.as_ref().map_or(mounts[i].ready_at - mounts[i].spec.cycle_s / mounts[i].rate, |t| t.fired_at);
            ck::one_by_one::take_turns(mounts, i, left_s);
            ck::turns::fired(mounts, &mut owners[o], i, left_s);
        }
    }
    far.land_bolts(owners, world, clock, hits);
}

// One mount's roll on ship row `r`: its target kept or picked, the shots its cycle gave from `from_s` to now, each bolt's line
// rolled (or each round launched). `pieces` keeps the rotating pieces of the targets (rows) this tick's rolls have met.
#[allow(clippy::too_many_arguments)]
fn roll_mount<'a, F: Fn(i64) -> Option<usize>>(
    far: &mut Far,
    m: &mut Mount,
    i: usize,
    owners: &mut [Owner],
    o: usize,
    world: &GunWorld<'a, F>,
    r: usize,
    from_s: f64,
    clock: &Clock,
    warheads: &[f64; 3],
    scratch: &mut Scratch,
    tally: &mut Tally,
    pieces: &mut Vec<(usize, Vec<Piece<'a>>)>,
    shots: &mut Vec<FarShot>,
) {
    let now_s = clock.now_s;
    let owner = &owners[o];
    if !m.works || m.rate <= 0.0 || owner.is_dry(m) {
        m.target = 0;
        m.burst_fired = 0;
        return;
    }
    let rows = world.rows;
    let basis = rows.bases[r];
    let origin = rows.positions[r];
    let pivot = add(origin, xform(&basis, m.local_at));
    let held = m.target;
    if m.target != 0 && !ck::bears(m, owner, world, r, &basis, pivot, m.target, ck::PICK_REACH) {
        m.target = 0;
    }
    if let Some((target, aim_local)) = ck::aim_again::pick(m, owner, world, r, &basis, pivot, scratch, tally) {
        m.target = target;
        m.aim_local = aim_local;
        tally.picks += 1;
    }
    let Some(j) = (m.target != 0).then(|| (world.row_of)(m.target)).flatten() else {
        ck::end_stalled_burst(m, now_s);
        return;
    };
    let known = pieces.iter().position(|p| p.0 == j).unwrap_or_else(|| {
        pieces.push((j, pieces_of(world, j)));
        pieces.len() - 1
    });
    let pieces = &pieces[known].1;
    let aim = far_aim(rows, j, pieces, m.aim_local, pivot);
    let d = f64::from(length(sub(aim, pivot)));
    let capital = is_capital(rows, j);
    let reach = if m.spec.launcher { m.spec.reach_m() } else { m.spec.range_m };
    let in_reach = d - if capital || m.spec.launcher { span_m(rows, j) } else { 0.0 } <= reach;
    // A fixed gun fires only once its helm has the target on its line (its own cone, not the wider one it holds in).
    // One whose shots cross ahead, once a barrel's own line meets it, as near.
    let crossing = m.crossing.map(|c| {
        let mut gun = m.spec.gun();
        gun.range_m += if capital { span_m(rows, j) } else { 0.0 };
        let range_m = ck::crossing_range(m, &c, world, r, j);
        (c, range_m, ck::crossing_open(m, &c, owner, world, r, j, &gun, range_m))
    });
    let on_line = match &crossing {
        Some((_, _, (meets, _))) => *meets,
        None if m.hinged() => m.arc.is_some_and(|arc| {
            let frame = tk::frame(&basis, Vector3::ZERO, Vector3::ZERO, m.axis, m.zero);
            d < 1e-6 || arc.bears(&frame, scale(sub(aim, pivot), (1.0 / d) as f32), m.min_elevation, ck::aim_allowance(rows, j) / d)
        }),
        None => !m.fixed || in_aim_cone(m, &basis, sub(aim, pivot), d),
    };
    let from = ck::line_from(m, pivot, normalized(xform(&basis, m.axis)));
    let own_hull = || match &crossing {
        Some((_, _, (_, blocked))) => *blocked,
        None => ck::own_hull_blocks(world, owner, m.body, from, aim),
    };
    if !m.spec.launcher && in_reach && on_line && own_hull() {
        tally.blocked += 1;
        m.target = 0;
        return;
    }
    if !in_reach || !on_line {
        ck::end_stalled_burst(m, now_s);
        return;
    }
    // A turret turns to its lead in the time since the last roll, and fires once it is laid, through the same gate as near.
    let mut laid_s = from_s;
    if (!m.fixed || m.hinged()) && !m.spec.launcher {
        let frame = tk::Frame {
            pivot,
            up: normalized(xform(&basis, m.axis)),
            forward: normalized(xform(&basis, m.zero)),
            side: normalized(xform(&basis, cross(m.axis, m.zero))),
        };
        let mut gun = m.spec.gun();
        gun.range_m += if capital { span_m(rows, j) } else { 0.0 };
        let (velocity, target_velocity, turn_s) = (rows.velocities[r], ck::target_velocity(world, j), now_s - from_s);
        let mut laid = match m.arc {
            Some(arc) => arcs::aim(&arc, m, &frame, velocity, &gun, aim, target_velocity, turn_s),
            None => tk::aim(&frame, velocity, m.azimuth, m.elevation, m.min_elevation, &gun, aim, target_velocity, turn_s),
        };
        let turned = arcs::wrap(laid.azimuth - m.azimuth).abs() / gun.traverse_rad_s.max(1e-6);
        let lifted = (laid.elevation - m.elevation).abs() / gun.elevation_rad_s.max(1e-6);
        m.azimuth = laid.azimuth;
        m.elevation = laid.elevation;
        laid.in_arc |= m.hinged(); // its own line was tested above
        if !tk::gate(&laid, &gun, ck::aim_allowance(rows, j), f64::NEG_INFINITY, now_s) {
            ck::end_stalled_burst(m, now_s);
            return;
        }
        // One that was already on its target, its next shot not yet due, followed it all along.
        if m.target != held || m.ready_at < from_s {
            laid_s += turned.max(lifted).min(turn_s);
        }
    }
    // A launcher that turns brings its tubes round in that time too.
    if m.spec.launcher && m.arc.is_some() && !m.turn_tubes(&basis, normalized(sub(aim, pivot)), now_s - from_s) {
        return;
    }
    // The shots its cycle gives since the last roll: none it was already owed before, so a long wait fires no burst.
    let mut fired_at = [0.0; MOST_SHOTS as usize];
    let mut t = if m.ready_at.is_finite() { m.ready_at.max(laid_s) } else { laid_s }.max(m.turn_at);
    let mut n: u32 = 0;
    while t <= now_s + 1e-9 && n < MOST_SHOTS && !owners[o].holds_fire(m) && !owners[o].is_dry(m) {
        fired_at[n as usize] = t;
        n += 1;
        owners[o].spend(m, m.spec.barrels.max(1) as usize);
        if m.fire_tube(t) {
            t = m.ready_at;
            continue;
        }
        let next = tk::next_ready(
            m.spec.cycle_s,
            m.spec.burst_shots,
            m.spec.burst_spacing_s,
            &mut m.burst_fired,
            &mut m.burst_started_s,
            t,
        );
        m.ready_at = t + (next - t) / m.rate;
        t = m.ready_at;
    }
    if n == 0 {
        return;
    }
    m.shots += i64::from(n);
    shots.push(FarShot { mount: i as u32, target: m.target });
    let barrels = m.spec.barrels.max(1);
    let target_body = rows.body_ids[j];
    if m.spec.launcher {
        let flight_s = m.spec.pace().time_for((d - span_m(rows, j)).max(0.0), 0.0);
        let arrive = clock.tick + ((flight_s * clock.ticks_per_s as f64).ceil() as i64).max(1);
        let chance = if capital { 1.0 } else { round_fighter_chance(d) };
        let damage = m.spec.damage + warheads.get(usize::from(m.spec.warhead)).copied().unwrap_or(0.0);
        for k in 0..n * barrels {
            far.rounds.push(Round {
                mount: i as u32,
                shooter: m.owner,
                shooter_ix: rows.faction_ix[r],
                shooter_flags: rows.flags[r],
                target: target_body,
                from: pivot,
                arrive_tick: arrive,
                damage,
                toughness: m.spec.toughness,
                speed_mps: m.spec.speed_mps,
                radius_m: m.spec.hit_radius_m,
                chance,
                lane: m.id.wrapping_mul(64).wrapping_add(i64::from(k)),
            });
            far.tally.rounds += 1;
        }
        return;
    }
    // A bolt misses by its spread (a cone), by the gate's allowance off the lead, and by the target's manoeuvres in its flight.
    let flight_s = d / m.spec.speed_mps.max(1.0);
    let accel = if capital { CAPITAL_DODGE_MPS2 } else { FIGHTER_DODGE_MPS2 };
    let dodge = 0.5 * accel * flight_s * flight_s;
    let allowance = ck::aim_allowance(rows, j);
    // A crossing gun fires only down a line that meets the target: nothing of its aim is left to chance. At a fighter a turret is laid
    // closer than its gate asks, within half the disc that can be hit, and a gun fixed to the hull fires as soon as its line comes
    // within the allowance, anywhere in it.
    let (gate, loose) = match (&crossing, capital) {
        (Some(_), _) => (0.0, 0.0),
        (None, true) => (0.5 * allowance, 0.0),
        (None, false) if m.fixed => (0.0, allowance),
        (None, false) => (0.5 * SPHERE_FACTOR * allowance, 0.0),
    };
    let sigma = (dodge * dodge + gate * gate).sqrt();
    let cone = d * m.spec.spread_rad.max(0.0) + loose;
    let target_ix = rows.faction_ix[j];
    let seen = rows.seen_ix(r, target_ix);
    // How the target's batteries watch this gun's line, judged once, where its first bolt strikes.
    let mut watch = (!world.relations.hostile(target_ix, seen)).then_some(None);
    for k in 0..n {
        for b in 0..barrels {
            far.tally.bolts += 1;
            let lane = m.id.wrapping_mul(8).wrapping_add(i64::from(b));
            let (from, aim) = match &crossing {
                // The bolt's way against the target's motion, so it is met where the target stands now.
                Some((c, range_m, _)) => {
                    let (start, way) = m.crossing_line(c, &basis, origin, Some(*range_m), b);
                    let bolt = add(rows.velocities[r], scale(way, m.spec.speed_mps as f32));
                    let relative = normalized(sub(bolt, ck::target_velocity(world, j)));
                    (start, add(start, scale(relative, d as f32)))
                }
                None => (from, aim),
            };
            let Some(struck) = line_hit(rows, j, pieces, from, aim, cone, sigma, clock, lane, i64::from(k)) else {
                continue;
            };
            let watch = *watch.get_or_insert_with(|| far.watch(owners, world, target_body, j, from, struck.point));
            let hit = FarHit {
                mount: i as u32,
                shooter: m.owner,
                hull: struck.hull,
                body: struck.body,
                point: struck.point,
                local: struck.local,
                volume: struck.volume,
                damage: m.spec.damage,
            };
            far.bolts.push(Bolt {
                hit,
                target: target_body,
                watch,
                at_s: fired_at[k as usize],
                toughness: m.spec.toughness,
                speed_mps: m.spec.speed_mps,
                radius_m: m.spec.hit_radius_m,
                lane,
                k: i64::from(k),
                lands: true,
            });
        }
    }
}

// The rounds that arrive this tick: lost with their target, taken by its interceptors, else struck where they meet its hull.
fn land_rounds<F: Fn(i64) -> Option<usize>>(
    far: &mut Far,
    owners: &[Owner],
    world: &GunWorld<'_, F>,
    clock: &Clock,
    hits: &mut Vec<FarHit>,
) {
    far.seen.retain(|&(_, arrive_tick), _| arrive_tick > clock.tick);
    let (mut landing, mut kept): (Vec<Round>, Vec<Round>) = std::mem::take(&mut far.rounds).into_iter().partition(|x| x.arrive_tick <= clock.tick);
    if landing.is_empty() {
        far.rounds = kept;
        return;
    }
    // The batteries take them in the order they land, whatever the order they were fired in.
    landing.sort_by_key(|x| (x.arrive_tick, x.lane));
    let rows = world.rows;
    for x in landing {
        let Some(j) = (world.row_of)(x.target) else {
            far.tally.rounds_lost += 1;
            continue;
        };
        if x.chance < 1.0 && roll(clock.seed, clock.tick, x.lane, 102) >= x.chance {
            far.tally.rounds_lost += 1;
            continue;
        }
        let pieces = pieces_of(world, j);
        let aim = round_aim(owners, rows, j, &pieces, &x);
        if round_is_hostile(world, j, &x) && far.shoots_down(owners, world, j, &x, aim, clock) {
            far.tally.rounds_down += 1;
            continue;
        }
        let Some(struck) = line_hit(rows, j, &pieces, x.from, aim, 0.0, 0.0, clock, x.lane, 0) else {
            far.tally.rounds_lost += 1;
            continue;
        };
        far.tally.hits += 1;
        hits.push(FarHit {
            mount: x.mount,
            shooter: x.shooter,
            hull: struck.hull,
            body: struck.body,
            point: struck.point,
            local: struck.local,
            volume: struck.volume,
            damage: x.damage,
        });
    }
    // Rounds launched while landing these (none) would follow the kept ones.
    kept.append(&mut far.rounds);
    far.rounds = kept;
}

/// Where a far shot from `from` aims on row `j`: the point its brain names (`aim_local`, its frame); else for a big hull where
/// the line to its centre meets its surface or a rotating piece's (an Omega's centre lies in its drum), or, when that line finds
/// open space, the centre of its largest volume; else its centre.
pub fn far_aim(rows: &Rows, j: usize, pieces: &[Piece<'_>], aim_local: Vector3, from: Vector3) -> Vector3 {
    if aim_local != Vector3::ZERO {
        return ck::aim_point(rows, j, aim_local);
    }
    let origin = rows.positions[j];
    let Some(own) = rows.piece(rows.body_ids[j], Some(j)) else {
        return origin;
    };
    let beyond = add(origin, scale(normalized(sub(origin, from)), (2.0 * rows.radii[j]) as f32));
    if let Some((_, piece, _, at)) = first_met(&own, pieces, from, beyond) {
        return from_body(piece.basis, piece.origin, at);
    }
    own.surface
        .volumes
        .iter()
        .max_by(|x, y| x.reach.total_cmp(&y.reach))
        .map_or(origin, |v| from_body(own.basis, origin, v.centre))
}

/// What the World segment meets first, a hull (`own`, which wins a tie) or one of its rotating `pieces`: how far along it, the
/// piece, its volume and where in the piece's frame.
pub fn first_met<'p, 'a>(own: &'p Piece<'a>, pieces: &'p [Piece<'a>], from: Vector3, to: Vector3) -> Option<(f64, &'p Piece<'a>, usize, [f64; 3])> {
    // The same segment in each body's frame, so the fractions along it compare.
    let mut best: Option<(f64, &Piece<'a>, usize, [f64; 3])> = None;
    for piece in std::iter::once(own).chain(pieces) {
        let a = into_body(piece.basis, piece.origin, from);
        let b = into_body(piece.basis, piece.origin, to);
        if let Some((t, volume)) = sweep(piece.surface, a, b, 0.0)
            && best.is_none_or(|(bt, ..)| t < bt)
        {
            best = Some((t, piece, volume, [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]));
        }
    }
    best
}

/// The chance a far round reaches a fighter `range_m` away.
pub fn round_fighter_chance(range_m: f64) -> f64 {
    (ROUND_FIGHTER_HIT * (1.0 - range_m / ROUND_FIGHTER_FALLOFF_M)).clamp(0.1, ROUND_FIGHTER_HIT)
}

// Whether a World offset `rel` (length `d`) lies inside the cone the mount aims in.
fn in_aim_cone(m: &Mount, basis: &Basis, rel: Vector3, d: f64) -> bool {
    if d < 1e-6 {
        return true;
    }
    let along = f64::from(dot(xform_inv(basis, rel), m.axis)) / d;
    libm::asin(along.clamp(-1.0, 1.0)) >= m.min_elevation
}

/// Row `j`'s rotating pieces (an Omega's drum: bodies of their own whose surfaces go by its name), by body: rows of their own near
/// the player, the parts the tier keeps for a far capital.
pub fn pieces_of<'a, F: Fn(i64) -> Option<usize>>(world: &GunWorld<'a, F>, j: usize) -> Vec<Piece<'a>> {
    let rows = world.rows;
    let hull = rows.body_ids[j];
    let mut out: Vec<Piece<'a>> = rows.surfaces.as_ref().map_or_else(Vec::new, |all| {
        all.iter()
            .filter(|&(&body, surface)| surface.named_by == hull && body != hull)
            .filter_map(|(&body, _)| rows.piece(body, (world.row_of)(body)))
            .collect()
    });
    out.sort_unstable_by_key(|p| p.body);
    out
}

/// Where a line struck: the point (World), the same in the struck body's frame, the surface volume (-1 for a sphere), the body and
/// its hull.
#[derive(Clone, Copy, Debug)]
pub struct Struck {
    pub point: Vector3,
    pub local: Vector3,
    pub volume: i32,
    pub body: i64,
    pub hull: i64,
}

/// Where one far bolt's line from `from` toward `aim` on row `j` meets its hull: the line thrown off by a uniform cone of
/// `cone_m` and a round Gaussian of `sigma_m` at the aim (seeded by `lane` and `k`), then met on the hull's surface or the
/// surface of one of its rotating `pieces`, whichever it reaches first, when it has one, else on a share of its sphere.
#[allow(clippy::too_many_arguments)]
pub fn line_hit(
    rows: &Rows,
    j: usize,
    pieces: &[Piece<'_>],
    from: Vector3,
    aim: Vector3,
    cone_m: f64,
    sigma_m: f64,
    clock: &Clock,
    lane: i64,
    k: i64,
) -> Option<Struck> {
    let line = sub(aim, from);
    let d = f64::from(length(line));
    if d < 1e-3 {
        return None;
    }
    let dir = normalized(line);
    let helper = if dir.x.abs() < 0.9 { Vector3::new(1.0, 0.0, 0.0) } else { Vector3::new(0.0, 1.0, 0.0) };
    let p = normalized(cross(dir, helper));
    let q = cross(dir, p);
    let draw = |n: i64| roll(clock.seed, clock.tick, lane, k * 4 + n);
    let (u1, u2, u3, u4) = (draw(0), draw(1), draw(2), draw(3));
    let tau = std::f64::consts::TAU;
    let disc = cone_m * u1.sqrt();
    let gauss = sigma_m * (-2.0 * libm::log(u3.max(1e-12))).sqrt();
    let x = disc * libm::cos(tau * u2) + gauss * libm::cos(tau * u4);
    let y = disc * libm::sin(tau * u2) + gauss * libm::sin(tau * u4);
    let at = add(aim, add(scale(p, x as f32), scale(q, y as f32)));
    let radius = rows.radii[j];
    let beyond = add(from, scale(normalized(sub(at, from)), (d + 2.0 * radius + 10.0) as f32));
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let single = |v: [f64; 3]| Vector3::new(v[0] as f32, v[1] as f32, v[2] as f32);
    if let Some(own) = rows.piece(rows.body_ids[j], Some(j)) {
        let (_, piece, volume, local) = first_met(&own, pieces, from, beyond)?;
        let point = from_body(piece.basis, piece.origin, local);
        return Some(Struck { point, local: single(local), volume: volume as i32, body: piece.body, hull: piece.hull });
    }
    // A fighter's sphere: where the line first enters it.
    let r = radius * SPHERE_FACTOR;
    let ray = normalized(sub(beyond, from));
    let to_c = sub(origin, from);
    let along = f64::from(dot(to_c, ray));
    let off_sq = f64::from(dot(to_c, to_c)) - along * along;
    if off_sq > r * r || along < 0.0 {
        return None;
    }
    let point = add(from, scale(ray, (along - (r * r - off_sq).sqrt()) as f32));
    let local = into_body(basis, origin, point);
    Some(Struck { point, local: single(local), volume: -1, body: rows.body_ids[j], hull: rows.hull_ids[j] })
}

#[cfg(test)]
mod tests;
