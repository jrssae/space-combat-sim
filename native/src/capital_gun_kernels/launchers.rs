//! Missile and torpedo launchers: an AI's launch at its target, a pilot's launch on the trigger, and the guidance of every round
//! in flight. A pilot's launcher fires whatever lies ahead and wherever its target is: the round leaves clear of its own hull, turns
//! onto its target (none: along the bow) and only then flies as every other round does.

use godot::builtin::{Basis, Vector3};

use super::{CELL_CLEAR_M, GunWorld, Mount, NO_BODY, Owner, Shot, enemy, friends::launch_waits, live_hull, own_hull_blocks, target_velocity};
use super::Missile;
use crate::brain_maths::solve;
use crate::friend_lane::FriendLane;
use crate::rows::{Bolts, FLAG_SHELTERED, Rows};
use crate::turret_kernels as tk;
use crate::v3::{add, cross, dot, length, normalized, scale, sub, xform};
use crate::weapon_kernels::{angle_to, steer, turned_toward};

/// A pilot's round leaves within this of its cell's axis, rad: always out from the hull.
const LEAVE_MAX_RAD: f64 = std::f64::consts::FRAC_PI_4;

/// How far ahead in time a round coming about works out its lead, s.
const COME_ABOUT_LEAD_S: f64 = 40.0;
/// The least share of a way that must run past the hull for the round to go that side.
const ASIDE_MIN: f64 = 0.1;

/// A pilot's round that has not yet turned onto its way: the bow at its launch (World) and the ship's velocity then, against the
/// anchor. It turns at its own speed as seen from there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Leaving {
    pub bow: Vector3,
    pub base: Vector3,
}

/// How a round just fired by launcher `m` of the ship at row `r` leaves: `None` for one that is not on a pilot's trigger.
pub fn leaving(m: &Mount, rows: &Rows, r: usize, rest: Vector3) -> Option<Leaving> {
    m.trigger.map(|_| Leaving { bow: bow_of(&rows.bases[r]), base: sub(rows.velocities[r], rest) })
}

fn bow_of(basis: &Basis) -> Vector3 {
    normalized(xform(basis, Vector3::new(0.0, 0.0, -1.0)))
}

// A launcher's tick at its target (row `j`): when ready and no friend stands in the way, a salvo of its barrels' missiles.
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
    shots: &mut Vec<Shot>,
    lane: &mut FriendLane,
) {
    if now_s + 1e-6 < m.ready_at {
        return;
    }
    let rows = world.rows;
    if f64::from(length(sub(rows.positions[j], pivot))) - rows.radii[j] > m.spec.reach_m() {
        return; // held from a little further out, launched once in range
    }
    if launch_waits(m, lane, owner, world, r, basis, pivot, j) {
        m.hold_for_friend();
        return;
    }
    m.wait.fired();
    let out = way_out(m, world, r, basis, pivot, j);
    release(m, i, pivot, rows.velocities[r], normalized(xform(basis, m.axis)), out, rows.body_ids[j], now_s, shots);
}

/// The way (World, unit) a round of launcher `m` at `pivot` leaves for row `j`: between its cell's own axis and the target's lead,
/// so its guidance has a line to turn on.
pub(super) fn way_out<F: Fn(i64) -> Option<usize>>(m: &Mount, world: &GunWorld<'_, F>, r: usize, basis: &Basis, pivot: Vector3, j: usize) -> Vector3 {
    let rows = world.rows;
    let lead = solve(
        pivot,
        rows.velocities[r],
        rows.positions[j],
        target_velocity(world, j),
        m.spec.speed_mps,
        m.spec.lifetime_s,
    );
    let toward = if lead.ok {
        lead.aim_dir
    } else {
        normalized(sub(rows.positions[j], pivot))
    };
    let cell = normalized(xform(basis, m.axis));
    let mut out = add(cell, toward);
    if f64::from(dot(out, out)) < 1e-6 {
        out = cell;
    }
    normalized(out)
}

// Fires launcher `m` along `out` (World, unit; its cell's own axis is `cell`) at body `target`, 0 none.
#[allow(clippy::too_many_arguments)]
fn release(
    m: &mut Mount,
    i: usize,
    pivot: Vector3,
    ship_velocity: Vector3,
    cell: Vector3,
    out: Vector3,
    target: i64,
    now_s: f64,
    shots: &mut Vec<Shot>,
) {
    let next = tk::next_ready(
        m.spec.cycle_s,
        m.spec.burst_shots,
        m.spec.burst_spacing_s,
        &mut m.burst_fired,
        &mut m.burst_started_s,
        now_s,
    );
    m.ready_at = now_s + (next - now_s) / m.rate;
    m.shots += 1;
    let side = normalized(cross(cell, out));
    for barrel in 0..m.spec.barrels.max(1) {
        // A salvo's rounds leave side by side across the launcher, a cell apart.
        let offset = (f64::from(barrel) - 0.5 * f64::from(m.spec.barrels.max(1) - 1)) * CELL_CLEAR_M;
        let start = add(
            add(pivot, scale(out, (CELL_CLEAR_M + m.barrel_m) as f32)),
            scale(side, offset as f32),
        );
        shots.push(Shot {
            mount: i as u32,
            start,
            velocity: add(ship_velocity, scale(out, m.spec.speed_mps as f32)),
            target,
        });
    }
}

/// The trigger's launch: with an enemy selected (row `selected`) the round is guided at it, wherever it lies; otherwise it flies
/// ahead along the bow. It leaves half way from its cell to its way, or straight out where its own hull lies in between.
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
    let way = mark.map_or(bow_of(basis), |j| lead(world, j, pivot, ship_velocity, m.spec.speed_mps, m.spec.lifetime_s));
    let cell = normalized(xform(basis, m.axis));
    let mut out = turned_toward(cell, way, LEAVE_MAX_RAD.min(0.5 * f64::from(angle_to(cell, way))));
    let clear = add(pivot, scale(cell, CELL_CLEAR_M as f32));
    if own_hull_blocks(world, owner, NO_BODY, clear, add(clear, scale(out, 2.0 * rows.radii[r] as f32))) {
        out = cell;
    }
    release(m, i, pivot, ship_velocity, cell, out, mark.map_or(0, |j| rows.body_ids[j]), now_s, shots);
}

// The way (unit) a round of `speed_mps` thrown from `at` on a frame moving at `velocity` meets row `j`; at it where none does.
fn lead<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, j: usize, at: Vector3, velocity: Vector3, speed_mps: f64, life_s: f64) -> Vector3 {
    let to = world.rows.positions[j];
    let l = solve(at, velocity, to, target_velocity(world, j), speed_mps, life_s);
    if l.ok { l.aim_dir } else { normalized(sub(to, at)) }
}

// A guided round's target is still there to fly at.
fn in_play(rows: &Rows, j: usize) -> bool {
    j < rows.flags.len() && rows.flags[j] & FLAG_SHELTERED == 0 && live_hull(rows, j)
}

// A pilot's round turning onto its way at its turn rate, round its own hull where that lies in between: the lead on its target, or
// the bow. Once on it the round is any other: guided, or straight on. Its new velocity; `None` while its target cannot be read.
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
    let base = add(l.base, world.rest);
    let own = sub(bolts.velocities[i], base);
    let speed = f64::from(length(own));
    if speed < 1e-6 {
        missile.leaving = None;
        return None;
    }
    let at = bolts.positions[i];
    let wish = mark.map_or(l.bow, |j| lead(world, j, at, base, speed, COME_ABOUT_LEAD_S));
    let ship = owners.iter().find(|o| o.body == bolts.shooters[i]);
    let round = ship.and_then(|o| round_own_hull(o, world, at, wish, mark));
    let turned = turned_toward(scale(own, (1.0 / speed) as f32), round.unwrap_or(wish), missile.turn_rad_s * dt);
    if round.is_none() && turned == wish {
        missile.leaving = None;
    }
    Some(add(base, scale(turned, speed as f32)))
}

// Where the round's own ship lies on its way `wish` to its mark (or ahead): the way round it, square to the line from its middle.
fn round_own_hull<F: Fn(i64) -> Option<usize>>(
    ship: &Owner,
    world: &GunWorld<'_, F>,
    at: Vector3,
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
    let out = normalized(from_ship);
    let square = |v: Vector3| sub(v, scale(out, dot(v, out)));
    let along = square(wish);
    // Straight behind the ship there is no nearer side: over its top, or its bow when it lies above or below.
    let up = square(normalized(xform(&rows.bases[r], Vector3::new(0.0, 1.0, 0.0))));
    let ahead = square(bow_of(&rows.bases[r]));
    [along, up, ahead].into_iter().find(|v| f64::from(length(*v)) > ASIDE_MIN).map(normalized)
}

/// One tick of every missile's guidance, in launch order: each bolt still in the table turned toward its target by
/// proportional navigation (straight on without one), against the anchor's frame. Missiles whose bolt is gone (spent,
/// shot down, expired) leave the list; one a pilot fired comes about first (`come_about`). Appends `(bolt index, new velocity)` for the caller to write.
pub fn steer_missiles<F: Fn(i64) -> Option<usize>>(
    missiles: &mut Vec<Missile>,
    bolts: &Bolts,
    owners: &[Owner],
    world: &GunWorld<'_, F>,
    dt: f64,
    out: &mut Vec<(usize, Vector3)>,
) {
    let owned = &bolts.ids[..bolts.owned.min(bolts.ids.len())];
    missiles.retain_mut(|missile| {
        // Owned bolts are in launch order with falling ids, so a binary search finds one.
        let Ok(i) = owned.binary_search_by(|id| missile.bolt.cmp(id)) else {
            return false;
        };
        if bolts.spent[i] {
            return false;
        }
        if missile.leaving.is_some() {
            out.extend(come_about(missile, i, bolts, owners, world, dt).map(|v| (i, v)));
            return true;
        }
        if missile.target == 0 {
            return true;
        }
        let Some(j) = (world.row_of)(missile.target) else {
            return true; // not readable this tick (touched): straight on, still guided at it
        };
        let rows = world.rows;
        if !in_play(rows, j) {
            missile.target = 0;
            return true;
        }
        let rest = world.rest;
        let v = steer(
            bolts.positions[i],
            sub(bolts.velocities[i], rest),
            rows.positions[j],
            sub(target_velocity(world, j), rest),
            missile.nav_gain,
            missile.turn_rad_s,
            dt,
        );
        out.push((i, add(v, rest)));
        true
    });
}
