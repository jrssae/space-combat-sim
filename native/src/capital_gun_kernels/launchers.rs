//! Missile and torpedo launchers: an AI's launch at its target, a pilot's launch on the trigger, and the guidance of every round
//! in flight. A pilot's launcher fires whatever lies ahead and wherever its target is: the round leaves clear of its own hull, turns
//! onto its target (none: along the bow) and only then flies as every other round does. So does any round that speeds up: it comes
//! straight out of its tube, along the tube's own axis, clears the hull, and then uses its sharp turn while it is slow. A round at a stealthy ship flies straight on while its side has no lock, and homes again with
//! one, or once it is near (`stealth::guides`).

use godot::builtin::{Basis, Vector3};

use super::{CELL_CLEAR_M, GunWorld, Mount, NO_BODY, Owner, Shot, aim_point, enemy, friends::launch_waits, own_hull_blocks, target_velocity};
use super::Missile;
use crate::capital_targets::live_hull;
use crate::friend_lane::FriendLane;
use crate::round_pace::Pace;
use crate::rows::{Bolts, FLAG_SHELTERED, Rows, Thrust};
use crate::station_target::{is_station, place, skin, span_m};
use crate::stealth;
use crate::turret_kernels as tk;
use crate::v3::{add, cross, dot, length, normalized, scale, sub, xform};
use crate::weapon_kernels::{angle_to, steer, turned_toward};

/// A pilot's round leaves within this of its cell's axis, rad: always out from the hull.
const LEAVE_MAX_RAD: f64 = std::f64::consts::FRAC_PI_4;

/// How far ahead in time a round coming about works out its lead, s.
const COME_ABOUT_LEAD_S: f64 = 45.0;
/// The least share of a way that must run past the hull for the round to go that side.
const ASIDE_MIN: f64 = 0.1;
// A course within 60 degrees of the way to its mark leads roughly there.
const COURSE_HELD_COS: f64 = 0.5;

/// A round that has not yet turned onto its way: the bow at its launch (World) when a pilot fired it, where it flies with no
/// target, and the ship's velocity then, against the anchor. It turns at its own speed as seen from there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Leaving {
    pub bow: Option<Vector3>,
    pub base: Vector3,
    /// How far it still flies straight out of its tube, m.
    pub straight_m: f64,
}

/// A round still speeding up, `age_s` after its launch: its speed is its own on top of `base`, the ship's velocity at launch
/// against the anchor.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Speeding {
    pub pace: Pace,
    pub age_s: f64,
    pub base: Vector3,
}

/// How a round just fired by launcher `m` of the ship at row `r` at row `target` leaves: whether it comes about first, and whether it
/// speeds up.
pub fn leaving(m: &Mount, rows: &Rows, r: usize, rest: Vector3, target: Option<usize>) -> (Option<Leaving>, Option<Speeding>) {
    let base = sub(rows.velocities[r], rest);
    let pace = m.spec.pace();
    let bow = m.trigger.map(|_| bow_of(&rows.bases[r]));
    let straight_m = m.spec.straight_m(target.map(|j| f64::from(length(sub(rows.positions[j], rows.positions[r])))));
    (
        (bow.is_some() || pace.speeds_up()).then_some(Leaving { bow, base, straight_m }),
        pace.speeds_up().then_some(Speeding { pace, age_s: 0.0, base }),
    )
}

fn bow_of(basis: &Basis) -> Vector3 {
    normalized(xform(basis, Vector3::new(0.0, 0.0, -1.0)))
}

// A launcher's tick at its target (row `j`): when ready and no friend stands in the way, a salvo of its barrels' missiles. One on an
// arc turns its tubes onto the target first.
#[allow(clippy::too_many_arguments)]
pub(super) fn launch<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    i: usize,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    j: usize,
    now_s: f64,
    dt: f64,
    shots: &mut Vec<Shot>,
    lane: &mut FriendLane,
) {
    let rows = world.rows;
    let laid = m.arc.is_none() || m.turn_tubes(basis, toward(m, owner, world, r, pivot, j), dt);
    if !laid || now_s + 1e-6 < m.ready_at {
        return;
    }
    if f64::from(length(sub(place(rows, j, owner.order_aim), pivot))) - span_m(rows, j) > m.spec.reach_m() {
        return; // held from a little further out, launched once in range
    }
    let (cell, out) = (m.cell_way(basis), way_out(m, owner, world, r, basis, pivot, j));
    if !m.on_rail(cell, out) {
        return; // its housing still turns onto the target
    }
    if launch_waits(m, lane, owner, world, r, basis, pivot, j) {
        m.hold_for_friend();
        return;
    }
    m.wait.fired();
    release(m, i, mouth(m, basis, pivot), rows.velocities[r], (cell, across(m, basis, cell)), out, rows.body_ids[j], now_s, shots);
}

/// The way (World, unit) a round of launcher `m` at `pivot` would meet row `j`.
fn toward<F: Fn(i64) -> Option<usize>>(m: &Mount, owner: &Owner, world: &GunWorld<'_, F>, r: usize, pivot: Vector3, j: usize) -> Vector3 {
    let rows = world.rows;
    // A housing is laid on the part of the ship it is sent at, so what flies straight from it goes there too.
    let part = owner.order_aim.filter(|_| m.perch.is_some() && rows.body_ids[j] == owner.order);
    let to = part.map_or_else(|| place(rows, j, owner.order_aim), |p| aim_point(rows, j, p));
    lead(world, (j, to), pivot, rows.velocities[r], &m.spec.pace(), 0.0, m.spec.lifetime_s)
}

/// Where the next round of launcher `m` at `pivot` starts from (World): the mouth of the tube whose turn it is, where its tubes or
/// its barrels have places of their own, else its pivot.
pub(super) fn mouth(m: &Mount, basis: &Basis, pivot: Vector3) -> Vector3 {
    if m.arc.is_none() {
        return m.tubes.as_ref().map_or(pivot, |t| add(pivot, xform(basis, t.mouth())));
    }
    let next = m.shots.rem_euclid(m.battery.count as i64) as u32;
    m.battery.muzzle_at(&m.frame_at(basis, pivot), m.azimuth, m.elevation, next)
}

/// The way (World, unit) a round of launcher `m` at `pivot` leaves for row `j`: one that speeds up straight out of its cell, any other between
/// the cell's own axis and the target's lead, so its guidance has a line to turn on.
#[allow(clippy::too_many_arguments)]
pub(super) fn way_out<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    j: usize,
) -> Vector3 {
    let cell = m.cell_way(basis);
    if m.spec.speed_up.is_some() {
        return cell;
    }
    let toward = toward(m, owner, world, r, pivot, j);
    if m.perch.is_some() {
        return m.off_perch(cell, toward);
    }
    let mut out = add(cell, toward);
    if f64::from(dot(out, out)) < 1e-6 {
        out = cell;
    }
    normalized(out)
}

// Fires launcher `m` from `from` along `out` (World, unit; its cell's own axis is `cell`, `across` a way across its cells) at body `target`,
// 0 none.
#[allow(clippy::too_many_arguments)]
fn release(
    m: &mut Mount,
    i: usize,
    from: Vector3,
    ship_velocity: Vector3,
    (cell, across): (Vector3, Vector3),
    out: Vector3,
    target: i64,
    now_s: f64,
    shots: &mut Vec<Shot>,
) {
    if !m.fire_tube(now_s) {
        let next = tk::next_ready(
            m.spec.cycle_s,
            m.spec.burst_shots,
            m.spec.burst_spacing_s,
            &mut m.burst_fired,
            &mut m.burst_started_s,
            now_s,
        );
        m.ready_at = now_s + (next - now_s) / m.rate;
    }
    m.shots += 1;
    let mut side = normalized(cross(cell, out));
    if f64::from(length(side)) < 0.5 {
        side = across;
    }
    for barrel in 0..m.spec.barrels.max(1) {
        // A salvo's rounds leave side by side across the launcher, a cell apart.
        let offset = (f64::from(barrel) - 0.5 * f64::from(m.spec.barrels.max(1) - 1)) * CELL_CLEAR_M;
        let start = add(
            add(from, scale(out, (CELL_CLEAR_M + m.barrel_m) as f32)),
            scale(side, offset as f32),
        );
        shots.push(Shot {
            mount: i as u32,
            start,
            velocity: add(ship_velocity, scale(out, m.spec.pace().launch_mps as f32)),
            target,
        });
    }
}

// A way (World, unit) across the cells of launcher `m`, which point along `cell`.
fn across(m: &Mount, basis: &Basis, cell: Vector3) -> Vector3 {
    normalized(cross(cell, xform(basis, if m.arc.is_some() { m.axis } else { m.zero })))
}

/// The trigger's launch: with an enemy selected (row `selected`) the round is guided at it, wherever it lies; otherwise it flies
/// ahead along the bow. One that speeds up leaves straight out of its cell; any other half way from there to its way, or straight out where its
/// own hull lies in between.
#[allow(clippy::too_many_arguments)]
pub(super) fn launch_piloted<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    i: usize,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    selected: Option<usize>,
    now_s: f64,
    shots: &mut Vec<Shot>,
) {
    if now_s + 1e-6 < m.ready_at {
        return;
    }
    let rows = world.rows;
    let mark = selected.filter(|&j| enemy(owner, world, r, j));
    let ship_velocity = rows.velocities[r];
    let way = mark.filter(|&j| stealth::locks(rows, r, j)).map_or(bow_of(basis), |j| lead(world, (j, rows.positions[j]), pivot, ship_velocity, &m.spec.pace(), 0.0, m.spec.lifetime_s));
    let cell = m.cell_way(basis);
    let mut out = turned_toward(cell, way, LEAVE_MAX_RAD.min(0.5 * f64::from(angle_to(cell, way))));
    let from = mouth(m, basis, pivot);
    let clear = add(from, scale(cell, CELL_CLEAR_M as f32));
    if m.spec.speed_up.is_some() || own_hull_blocks(world, owner, NO_BODY, clear, add(clear, scale(out, 2.0 * rows.radii[r] as f32))) {
        out = cell;
    }
    release(m, i, from, ship_velocity, (cell, across(m, basis, cell)), out, mark.map_or(0, |j| rows.body_ids[j]), now_s, shots);
}

/// Where a round at `at`, fired by body `shooter`, flies for on row `j` (World): on a station where its ship attacks it, else the skin
/// nearest the round; a ship's middle, or the skin nearest that where the middle is open space (a Hyperion's truss), which a round would fly
/// through without touching her.
pub fn mark_on(rows: &Rows, j: usize, owners: &[Owner], shooter: i64, at: Vector3) -> Vector3 {
    if !is_station(rows, j) {
        let middle = rows.positions[j];
        return skin(rows, j, middle).filter(|&(_, off)| off > 0.0).map_or(middle, |(local, _)| add(middle, xform(&rows.bases[j], local)));
    }
    let told = owners.iter().find(|o| o.body == shooter && o.attacks_station(rows, j)).and_then(|o| o.order_aim);
    place(rows, j, told.or_else(|| skin(rows, j, at).map(|(local, _)| local)))
}

// The way (unit) a round `age_s` old at `at` on a frame moving at `velocity` meets row `j`, flown for at `to`; at it where none does.
fn lead<F: Fn(i64) -> Option<usize>>(
    world: &GunWorld<'_, F>,
    (j, to): (usize, Vector3),
    at: Vector3,
    velocity: Vector3,
    pace: &Pace,
    age_s: f64,
    life_s: f64,
) -> Vector3 {
    let l = pace.lead(at, velocity, to, target_velocity(world, j), age_s, life_s);
    if l.ok { l.aim_dir } else { normalized(sub(to, at)) }
}

// A guided round's target is still there to fly at.
fn in_play(rows: &Rows, j: usize) -> bool {
    j < rows.flags.len() && rows.flags[j] & FLAG_SHELTERED == 0 && live_hull(rows, j)
}

// Whether round `i` homes on row `j` now, which is in play.
fn guided<F: Fn(i64) -> Option<usize>>(i: usize, bolts: &Bolts, world: &GunWorld<'_, F>, j: usize) -> bool {
    world.rows.stealth.levels.is_empty()
        || stealth::guides(world.rows, (world.row_of)(bolts.shooters[i]), bolts.faction_ix[i], bolts.positions[i], j)
}

// A round turning onto its way at its turn rate once it is clear of its tube, round its own hull where that lies in between: the lead on its target, or a pilot's
// bow. Once on it the round is any other: guided, or straight on. Its new velocity; `None` while its target cannot be read.
fn come_about<F: Fn(i64) -> Option<usize>>(
    missile: &mut Missile,
    i: usize,
    bolts: &Bolts,
    owners: &[Owner],
    world: &GunWorld<'_, F>,
    dt: f64,
) -> Option<Vector3> {
    let l = missile.leaving?;
    let mark = match missile.target {
        0 => None,
        body => Some((world.row_of)(body)?),
    }
    .filter(|&j| in_play(world.rows, j));
    if mark.is_none() {
        missile.target = 0;
    }
    let mark = mark.filter(|&j| guided(i, bolts, world, j));
    let base = add(l.base, world.rest);
    let own = sub(bolts.velocities[i], base);
    let speed = f64::from(length(own));
    if speed < 1e-6 {
        missile.leaving = None;
        return None;
    }
    if l.straight_m > 0.0 {
        missile.leaving = Some(Leaving { straight_m: l.straight_m - speed * dt, ..l });
        return None; // still coming out of its tube
    }
    let at = bolts.positions[i];
    let steady = Pace { launch_mps: speed, top_mps: speed, ..Pace::default() };
    let (pace, age_s) = missile.speeding.map_or((steady, 0.0), |s| (s.pace, s.age_s));
    let Some(wish) = mark.map(|j| lead(world, (j, mark_on(world.rows, j, owners, bolts.shooters[i], at)), at, base, &pace, age_s, COME_ABOUT_LEAD_S)).or(l.bow) else {
        missile.leaving = None; // no target, or no lock on it: straight on
        return None;
    };
    let ship = owners.iter().find(|o| o.body == bolts.shooters[i]);
    let course = scale(own, (1.0 / speed) as f32);
    let round = ship.and_then(|o| round_own_hull(o, world, at, course, wish, mark));
    let turned = turned_toward(course, round.unwrap_or(wish), turn_rad_s(missile) * dt);
    if round.is_none() && turned == wish {
        missile.leaving = None;
    }
    Some(add(base, scale(turned, speed as f32)))
}

// Where the round's own ship lies on its way `wish` to its mark (or ahead): the way round it, square to the line from its middle. A round whose
// `course` clears the hull and leads roughly there holds it until the hull is past: a detour costs a slow turner its mark.
fn round_own_hull<F: Fn(i64) -> Option<usize>>(
    ship: &Owner,
    world: &GunWorld<'_, F>,
    at: Vector3,
    course: Vector3,
    wish: Vector3,
    mark: Option<usize>,
) -> Option<Vector3> {
    let rows = world.rows;
    let r = (world.row_of)(ship.body)?;
    let from_ship = sub(at, rows.positions[r]);
    let past = 2.0 * rows.radii[r] + f64::from(length(from_ship));
    let far = mark.map_or(past, |j| past.min(f64::from(length(sub(rows.positions[j], at)))));
    if !own_hull_blocks(world, ship, NO_BODY, at, add(at, scale(wish, far as f32))) {
        return None;
    }
    if f64::from(dot(course, wish)) > COURSE_HELD_COS && !own_hull_blocks(world, ship, NO_BODY, at, add(at, scale(course, past as f32))) {
        return Some(course);
    }
    let out = normalized(from_ship);
    let square = |v: Vector3| sub(v, scale(out, dot(v, out)));
    let along = square(wish);
    // Straight behind the ship there is no nearer side: over its top, or its bow when it lies above or below.
    let up = square(normalized(xform(&rows.bases[r], Vector3::new(0.0, 1.0, 0.0))));
    let ahead = square(bow_of(&rows.bases[r]));
    [along, up, ahead].into_iter().find(|v| f64::from(length(*v)) > ASIDE_MIN).map(normalized)
}

// How fast a round may turn now.
fn turn_rad_s(missile: &Missile) -> f64 {
    missile.speeding.map_or(missile.turn_rad_s, |s| s.pace.turn_at(s.age_s))
}

// A round's velocity after its turn this tick, at the speed it had; `None` to fly straight on.
fn turn<F: Fn(i64) -> Option<usize>>(
    missile: &mut Missile,
    i: usize,
    bolts: &Bolts,
    owners: &[Owner],
    world: &GunWorld<'_, F>,
    dt: f64,
) -> Option<Vector3> {
    if missile.leaving.is_some() {
        return come_about(missile, i, bolts, owners, world, dt);
    }
    if missile.target == 0 {
        return None;
    }
    let j = (world.row_of)(missile.target)?; // not readable this tick (touched): straight on, still guided at it
    let rows = world.rows;
    if !in_play(rows, j) {
        missile.target = 0;
        return None;
    }
    if !guided(i, bolts, world, j) {
        return None; // straight on, its target kept for when a lock is back
    }
    // One still speeding up holds its speed against the ship it left.
    let rest = missile.speeding.map_or(world.rest, |s| add(s.base, world.rest));
    let v = steer(
        bolts.positions[i],
        sub(bolts.velocities[i], rest),
        mark_on(rows, j, owners, bolts.shooters[i], bolts.positions[i]),
        sub(target_velocity(world, j), rest),
        missile.nav_gain,
        turn_rad_s(missile),
        dt,
    );
    Some(add(v, rest))
}

// A round's velocity `v` a tick of `dt` further on its way to its top speed; `None` once it is there.
fn rise(missile: &mut Missile, v: Vector3, rest: Vector3, dt: f64) -> Option<Vector3> {
    let s = missile.speeding.as_mut()?;
    s.age_s += dt;
    let base = add(s.base, rest);
    let risen = add(base, scale(normalized(sub(v, base)), s.pace.speed_at(s.age_s) as f32));
    if s.age_s + 1e-9 >= s.pace.over_s {
        missile.speeding = None;
    }
    Some(risen)
}

/// Tells the bolt rows which rounds are speeding up, and how: whoever aims at one (an interceptor) leads it by that.
pub fn publish_thrust(missiles: &[Missile], bolts: &mut Bolts, rest: Vector3) {
    bolts.thrusts.clear();
    for missile in missiles {
        let Some(s) = missile.speeding else {
            continue;
        };
        if let Some(i) = row_of_round(bolts, missile.bolt) {
            let own = sub(bolts.velocities[i], add(s.base, rest));
            let gain = (s.pace.top_mps - s.pace.launch_mps) / s.pace.over_s;
            bolts.thrusts.push(Thrust { bolt: missile.bolt, accel: scale(normalized(own), gain as f32), left_s: s.pace.over_s - s.age_s });
        }
    }
}

// Owned bolts are in launch order with falling ids, so a binary search finds one.
pub(super) fn row_of_round(bolts: &Bolts, bolt: i64) -> Option<usize> {
    bolts.ids[..bolts.owned.min(bolts.ids.len())].binary_search_by(|id| bolt.cmp(id)).ok()
}

/// One tick of every missile's guidance, in launch order: each bolt still in the table turned toward its target by
/// proportional navigation (straight on without one), against the anchor's frame. Missiles whose bolt is gone (spent,
/// shot down, expired) leave the list; one still leaving comes about first (`come_about`), one still slow speeds up. Appends
/// `(bolt index, new velocity)` for the caller to write.
pub fn steer_missiles<F: Fn(i64) -> Option<usize>>(
    missiles: &mut Vec<Missile>,
    bolts: &Bolts,
    owners: &[Owner],
    world: &GunWorld<'_, F>,
    dt: f64,
    out: &mut Vec<(usize, Vector3)>,
) {
    missiles.retain_mut(|missile| {
        let Some(i) = row_of_round(bolts, missile.bolt).filter(|&i| !bolts.spent[i]) else {
            return false;
        };
        let turned = turn(missile, i, bolts, owners, world, dt);
        let risen = rise(missile, turned.unwrap_or(bolts.velocities[i]), world.rest, dt);
        out.extend(risen.or(turned).map(|v| (i, v)));
        true
    });
}
