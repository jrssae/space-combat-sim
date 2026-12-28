//! The station's defense grid (M7-T07, D75): its guns and interceptor batteries as kinds of the turret rows
//! (`turret_kernels`), with no engine type in this file (`test_sim_core` reads it and fails on one).
//!
//! - **Never first.** The guns hold fire until a hostile fires on the station or on a friendly near it; from then on the grid
//!   is weapons free against that side (`Latch`, written on the main thread in the hit sweep's order and by the interceptors'
//!   look at incoming fire). The pick reads a frozen copy in the AI job.
//! - **The pick** (in the AI job, one tick behind) looks up hostiles near each gun through the brains' broad phase, not the
//!   attacker memory: light pulse turrets take fighters first, heavy cannons capitals first, each the other class only when
//!   none of its own is in reach, a disabled hull or a hulk only when nothing live is; inside the arc before outside it, nearest
//!   first. A knocked-out mount neither picks nor fires.
//! - **Sub-points.** Each grid mount's place and whether it still works (`mount_points`), for the AI to aim at (T10).
//! - **Interceptors** (main thread: a shot down projectile is gone the same tick) take hostile missiles and pulse bolts whose
//!   path meets the station's hull, on the battery model the capitals share (`intercept_kernels`, M10-T13): missiles first,
//!   then the bolt that hits soonest, one per battery per interval, inside its arc and not behind the station's hull; a pulse
//!   flies, can miss, and a tough shot takes several (Q81). The grid reads true factions (Q55) and guards every big hull.
//! - **Line of fire.** Every big hull's surface (the station's frame and drum, any capital between) blocks a grid gun's line, but
//!   for the target's own (`line_blocked`).
//! - **Capitals.** A real capital carries a surface of its own, as the station does; what tells them apart is that it flies (a
//!   rigid body, or a far row of the low-attention tier, `target_row`). It is aimed at on its hull (`aim_on`).
#![allow(clippy::too_many_arguments)]

// The grid's tests read the builtins through this module.
#[cfg_attr(not(test), allow(unused_imports))]
use godot::builtin::{Basis, Vector3};

use crate::capital_far_fire::far_aim;
use crate::capital_gun_kernels::aim_allowance;
use crate::intercept_kernels::{self as ik, Incoming};
#[cfg(test)]
use crate::intercept_kernels::{
    Barrel, Battery, BatteryShot, NOT_SWEPT, PulseHit, PulseScratch, battery_shot, first_touch, lay_on, muzzle_point,
    time_to_hull,
};
use crate::kernels::contact::{self, Grid, Query, View};
use crate::relations::{FRIENDLY, HOSTILE, Relations};
use crate::rows::{Bolts, FLAG_DISABLED, FLAG_HULK, FLAG_TIER, Piece, Rows};
use crate::stealth;
use crate::surface;
use crate::turret_kernels::{self as tk, PickMount};
use crate::v3::{add, dist_sq, dot, normalized, scale, sub, xform};
#[cfg(test)]
use crate::v3::length;

/// A mount's kind: a ship's defensive turret (M5-T21's remembered-attacker pick) or one of the grid's three.
pub const MOUNT_TURRET: u8 = 0;
pub const MOUNT_LIGHT: u8 = 1;
pub const MOUNT_HEAVY: u8 = 2;
pub const MOUNT_INTERCEPTOR: u8 = 3;
/// A rapid-fire gun: a fast, light gun that takes fighters first, as the light pulse turrets do.
pub const MOUNT_RAPID: u8 = 4;
/// A ship's own interceptor battery: it guards the hull it stands on and heeds no grid.
pub const MOUNT_SHIP_BATTERY: u8 = 5;

/// Whether a mount of `kind` is one of a station grid's, under its latch.
pub fn is_grid(kind: u8) -> bool {
    kind != MOUNT_TURRET && kind != MOUNT_SHIP_BATTERY
}

/// Whether a mount of `kind` is an interceptor battery, a grid's or a ship's.
pub fn is_battery(kind: u8) -> bool {
    kind == MOUNT_INTERCEPTOR || kind == MOUNT_SHIP_BATTERY
}

/// Hulls up to this radius are fighters to the grid; anything larger (and every capital) is a capital, m.
pub const FIGHTER_RADIUS_MAX_M: f64 = 50.0;
/// `BodyKind` values and projectile kinds as the core packs them (`sim_core::KIND_NAMES`); the shots and pulses are the shared
/// battery model's (`intercept_kernels`).
pub const KIND_CAPITAL: u8 = 1;
pub const KIND_MISSILE: u8 = ik::KIND_MISSILE;
#[cfg(test)]
pub const KIND_BOLT: u8 = ik::KIND_BOLT;
pub const KIND_INTERCEPT: u8 = ik::KIND_INTERCEPT;
// Score offsets that rank the pick's classes ahead of distance: out of the arc, then the heavy cannon's fighters.
const ARC_PENALTY: f64 = 4.0;
const CLASS_PENALTY: f64 = 16.0;
// What taking its lead's target costs a split twin's second gun: less than leaving its arc, so it still shares a target it
// alone can reach rather than turn to one outside its arc.
const SHARE_PENALTY: f64 = 2.0;
// A disabled hull or a hulk ranks behind everything live, whatever its class and wherever it lies.
const DISABLED_PENALTY: f64 = 32.0;
// Under covering fire, every hostile outside the covered ship's radius ranks behind every one inside it.
const COVER_PENALTY: f64 = 64.0;

/// Which grid people are weapons free against which side: `(grid faction, enemy faction)` pairs in the order they were set.
/// Beside it the station's own orders (M8-T34): grids switched off, and covering fire asked for round a ship.
#[derive(Default, Clone, Debug, PartialEq)]
pub struct Latch {
    pub pairs: Vec<(u32, u32)>,
    /// Grid people whose grid is off: no gun or interceptor of theirs fires.
    pub off: Vec<u32>,
    /// Covering fire: each grid's guns take hostiles near the ship that asked first, latched or not.
    pub cover: Vec<Cover>,
}

/// A covering-fire order (M8-T34): the guns of grid people `grid` engage hostiles within `radius_m` of body `body`, the one
/// nearest that body first, whether or not the grid is weapons free against their side.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Cover {
    pub grid: u32,
    pub body: i64,
    pub radius_m: f64,
}

impl Latch {
    /// Sets the grid of `grid` weapons free against `enemy`; true when it was not already.
    pub fn set(&mut self, grid: u32, enemy: u32) -> bool {
        if self.is_free(grid, enemy) {
            return false;
        }
        self.pairs.push((grid, enemy));
        true
    }

    pub fn is_free(&self, grid: u32, enemy: u32) -> bool {
        self.pairs.iter().any(|&p| p == (grid, enemy))
    }

    pub fn free_any(&self, grid: u32) -> bool {
        self.pairs.iter().any(|&(g, _)| g == grid)
    }

    /// The sides `grid` people are weapons free against, whether their grid is switched on or not: that switch is one station's own
    /// (it stands down with no threat near it), and their other stations fight on without it.
    pub fn sides_free(&self, grid: u32) -> Vec<u32> {
        self.pairs.iter().filter(|&&(g, _)| g == grid).map(|&(_, enemy)| enemy).collect()
    }

    /// Holds fire against `enemy` again (all sides for `None`).
    pub fn hold(&mut self, grid: u32, enemy: Option<u32>) {
        self.pairs.retain(|&(g, e)| g != grid || enemy.is_some_and(|x| x != e));
    }

    /// Switches grid `grid` off (no fire at all) or on again; true when that changed it.
    pub fn set_off(&mut self, grid: u32, off: bool) -> bool {
        let was = self.is_off(grid);
        self.off.retain(|&g| g != grid);
        if off {
            self.off.push(grid);
        }
        was != off
    }

    pub fn is_off(&self, grid: u32) -> bool {
        self.off.contains(&grid)
    }

    /// Covering fire for grid `grid` round body `body` within `radius_m`, or none (`body` 0).
    pub fn set_cover(&mut self, grid: u32, body: i64, radius_m: f64) {
        self.cover.retain(|c| c.grid != grid);
        if body != 0 && radius_m > 0.0 {
            self.cover.push(Cover { grid, body, radius_m });
        }
    }

    pub fn cover_of(&self, grid: u32) -> Option<Cover> {
        self.cover.iter().copied().find(|c| c.grid == grid)
    }
}

/// Whether row `r` is a capital to the grid: a capital or any hull bigger than a fighter.
pub fn is_capital(rows: &Rows, r: usize) -> bool {
    rows.kinds.get(r).copied() == Some(KIND_CAPITAL) || rows.radii[r] > FIGHTER_RADIUS_MAX_M
}

/// Whether the World line from `from` to `to` enters a big hull among `surface_rows` (rows with a surface) that `from` is not
/// already inside: the station's own frame and drum blocking a grid gun. The hull and turning sections of `target` (a body id,
/// 0 for none) are what the shot is for, so they block nothing.
pub fn line_blocked(rows: &Rows, surface_rows: &[usize], target: i64, from: Vector3, to: Vector3) -> bool {
    surface_rows.iter().filter(|&&j| target == 0 || !rows.is_part_of(j, target)).any(|&j| {
        rows.surface(j).is_some_and(|s| {
            let (basis, origin) = (&rows.bases[j], rows.positions[j]);
            surface::enters_from_outside(s, surface::into_body(basis, origin, from), surface::into_body(basis, origin, to))
        })
    })
}

/// The rows with a surface, by body id in `bodies`' order (`row_of` gives a body's row or -1).
pub fn surface_rows_of<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, bodies: &[i64], out: &mut Vec<usize>) {
    out.clear();
    for &b in bodies {
        if let Ok(r) = usize::try_from(row_of(b))
            && r < rows.flags.len()
            && rows.surface(r).is_some()
        {
            out.push(r);
        }
    }
}

/// The row a grid mount fires from: a live hull (a big hull has no rigid body), not a tier row.
pub fn firing_row(rows: &Rows, row: i64) -> Option<usize> {
    tk::usable_row(rows, row)
}

/// The row of a ship a grid gun may shoot at: a live one that flies (a rigid body: not a station, not a capital's turning
/// section), or a capital far from the player, a row of the low-attention tier.
pub fn target_row(rows: &Rows, row: i64) -> Option<usize> {
    let far_capital = || {
        let r = usize::try_from(row).ok().filter(|&r| r < rows.flags.len())?;
        (rows.flags[r] & FLAG_TIER != 0 && is_capital(rows, r)).then_some(r)
    };
    tk::usable_row(rows, row).or_else(far_capital).filter(|&r| rows.rigid[r])
}

/// Where a grid gun at `from` aims on row `j` and how far off it a shot may pass, m: a fighter's place and radius; on a hull with
/// a surface the point its skin shows on the way to its middle, or its largest part when its middle is open space, as the
/// capitals' guns do (`far_aim`, `aim_allowance`), so its range is its near side's.
pub fn aim_on(rows: &Rows, surface_rows: &[usize], j: usize, from: Vector3) -> (Vector3, f64) {
    if rows.surface(j).is_none() {
        return (rows.positions[j], rows.radii[j]);
    }
    let body = rows.body_ids[j];
    let near = surface_rows.iter().filter(|&&k| k != j && rows.is_part_of(k, body));
    let mut pieces: Vec<Piece<'_>> = near.filter_map(|&k| rows.piece(rows.body_ids[k], Some(k))).collect();
    pieces.extend(rows.far_pieces().map(|(_, p)| p).filter(|p| p.hull == body));
    (far_aim(rows, j, &pieces, Vector3::ZERO, from), aim_allowance(rows, j))
}

/// The big hulls among `surface_rows` the batteries of grid people `grid` guard: all but those hostile to it, whose own shots
/// leave past their own hull.
pub fn guarded_rows(rows: &Rows, surface_rows: &[usize], grid: u32, relations: &Relations, out: &mut Vec<usize>) {
    out.clear();
    out.extend(surface_rows.iter().filter(|&&j| relations.of(grid, rows.faction_ix[j]) != HOSTILE));
}

/// A grid mount's velocity at `pivot`: its row's, plus a turning surface's skin speed there (the drum's mounts).
pub fn mount_velocity(rows: &Rows, r: usize, pivot: Vector3) -> Vector3 {
    let v = rows.velocities[r];
    match rows.surface(r) {
        Some(s) if s.spin_rad_s != 0.0 => add(
            v,
            surface::surface_velocity(&rows.bases[r], rows.positions[r], s.spin_rad_s, pivot),
        ),
        _ => v,
    }
}

/// What a grid gun's pick works with besides the rows: the relations, the latch, the big hulls that block it, the brains'
/// broad phase and the caller's scratch.
pub struct PickCtx<'a> {
    pub relations: &'a Relations,
    pub latch: &'a Latch,
    pub surface_rows: &'a [usize],
    pub grid: &'a Grid,
    pub query: &'a mut Query,
    pub found: &'a mut Vec<i32>,
}

/// The rows of the ships within `reach_m` of `pivot` but body `own`, through the brains' broad phase, in `found`.
pub fn find_near(rows: &Rows, grid: &Grid, query: &mut Query, own: i64, pivot: Vector3, reach_m: f64, found: &mut Vec<i32>) {
    let view = View {
        body_ids: &rows.body_ids,
        positions: &rows.positions,
        body_faction: &rows.faction_ix,
        body_flags: &[],
        observer: u32::MAX,
        is_ship: &rows.rigid,
        reach: &rows.reach,
        is_static: &rows.is_static,
        is_mine: &rows.is_mine,
        radii: &rows.radii,
        bolt_positions: &[],
        bolt_velocities: &[],
        bolt_faction: &[],
        bolt_shooters: &[],
        spared: None,
    };
    contact::contacts_into(&view, &mut contact::Work { grid, query }, own, pivot, reach_m, found);
}

/// A grid gun's target (a body id, 0 for none): the nearest hostile of a side the grid is weapons free against within its
/// reach, looked up through the broad phase. A light pulse turret takes fighters first and a capital only when no fighter is
/// in reach; a heavy cannon the other way round.
/// Anything live comes before a disabled hull or a hulk, and inside the arc before outside it; a target the station's hull hides
/// is never picked, nor one without a gun (`Rows::spares`). A grid that is off picks nothing.
/// Under covering fire (M8-T34) any hostile within the covered ship's radius comes first, nearest that ship first, whatever
/// its class and whether or not the grid is weapons free against its side.
/// A mount told its one target (`PickMount::only`) takes that body alone, whatever its side and whatever the latch says (off,
/// holding or covering); one told to take nothing picks nothing.
pub fn pick<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, m: &PickMount, ctx: &mut PickCtx<'_>) -> i64 {
    let told = m.only > 0;
    if (m.kind != MOUNT_LIGHT && m.kind != MOUNT_HEAVY && m.kind != MOUNT_RAPID) || m.only < 0 {
        return 0;
    }
    if !told && ctx.latch.is_off(m.faction_ix) {
        return 0;
    }
    let cover = if told { None } else { ctx.latch.cover_of(m.faction_ix) }.and_then(|c| {
        tk::usable_row(rows, row_of(c.body)).map(|r| (rows.positions[r], c.radius_m * c.radius_m))
    });
    if !told && cover.is_none() && !ctx.latch.free_any(m.faction_ix) {
        return 0;
    }
    let Some(own) = firing_row(rows, row_of(m.body)) else {
        return 0;
    };
    let basis = &rows.bases[own];
    let pivot = add(xform(basis, m.local), rows.positions[own]);
    let up = normalized(xform(basis, m.up));
    let from = add(pivot, scale(up, m.line_lift_m as f32));
    // A mount that turns only so far: its rest direction in the World, to tell what it can lay its barrels on.
    let limits = m.limits.map(|l| (l, normalized(xform(basis, l.forward))));
    find_near(rows, ctx.grid, ctx.query, m.body, pivot, m.reach_m, ctx.found);
    let reach_sq = m.reach_m * m.reach_m;
    let mut best = 0;
    let mut best_score = f64::INFINITY;
    for &c in ctx.found.iter() {
        let Some(j) = target_row(rows, i64::from(c)) else {
            continue;
        };
        let side = rows.faction_ix[j];
        if told {
            if rows.body_ids[j] != m.only {
                continue;
            }
        } else if ctx.relations.of(m.faction_ix, side) != HOSTILE || rows.spares(own, j) || !stealth::locks(rows, own, j) {
            continue;
        }
        let covered = cover.map(|(at, _)| f64::from(dist_sq(rows.positions[j], at)));
        let near = cover.is_some_and(|(_, r_sq)| covered.is_some_and(|d| d <= r_sq));
        if !told && !near && !ctx.latch.is_free(m.faction_ix, side) {
            continue;
        }
        let capital = is_capital(rows, j);
        let d_sq = f64::from(dist_sq(rows.positions[j], pivot));
        if d_sq > reach_sq {
            continue;
        }
        let toward = normalized(sub(rows.positions[j], pivot));
        let elevation = libm::asin(f64::from(dot(toward, up)).clamp(-1.0, 1.0));
        let mut score = if near { covered.unwrap_or(d_sq) } else { d_sq };
        if elevation < m.min_elevation {
            score += ARC_PENALTY * reach_sq;
        } else if let Some((l, forward)) = &limits
            && !l.holds(up, *forward, toward)
        {
            score += ARC_PENALTY * reach_sq;
        }
        // The second gun of a split twin leaves its lead's target to it while another is there to take.
        if m.avoid != 0 && rows.body_ids[j] == m.avoid {
            score += SHARE_PENALTY * reach_sq;
        }
        if rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0 {
            score += DISABLED_PENALTY * reach_sq;
        }
        if !near {
            // Each gun's own class first: a light turret's fighters, a heavy cannon's capitals (maintainer, after T07).
            if (m.kind == MOUNT_HEAVY) != capital {
                score += CLASS_PENALTY * reach_sq;
            }
            if cover.is_some() {
                score += COVER_PENALTY * reach_sq;
            }
        }
        // The hull is tested only for a candidate that would win, off the common path.
        if score < best_score && !line_blocked(rows, ctx.surface_rows, rows.body_ids[j], from, rows.positions[j]) {
            best_score = score;
            best = rows.body_ids[j];
        }
    }
    best
}

/// Every grid mount's World place and whether it still works (not knocked out, its body's row usable), in slot order, with its
/// slot and kind: what an attacker can aim at (M7-T10). Ship turrets are left out.
pub fn mount_points<F: Fn(i64) -> i64>(rows: &Rows, row_of: &F, mounts: &tk::Mounts, out: &mut Vec<MountPoint>) {
    out.clear();
    for s in 0..mounts.taken.len() {
        if !mounts.taken[s] || !is_grid(mounts.kind[s]) || mounts.follows[s] {
            continue;
        }
        let row = firing_row(rows, row_of(mounts.body[s]));
        let at = row.map_or(Vector3::ZERO, |r| add(xform(&rows.bases[r], mounts.local[s]), rows.positions[r]));
        out.push(MountPoint {
            slot: s as u32,
            kind: mounts.kind[s],
            at,
            alive: row.is_some() && mounts.live[s] && !mounts.out[s],
        });
    }
}

/// One grid mount as an attacker sees it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct MountPoint {
    pub slot: u32,
    pub kind: u8,
    pub at: Vector3,
    pub alive: bool,
}

/// Whether bolt `p` is a shot an interceptor of faction `grid` may take: a missile or a pulse bolt (never a beam or a mine),
/// not spent, of a side hostile to it (the grid reads true factions, Q55).
pub fn interceptable(bolts: &Bolts, p: usize, grid: u32, relations: &Relations) -> bool {
    ik::is_shot(bolts, p) && relations.of(grid, bolts.faction_ix[p]) == HOSTILE
}

/// A grid battery's incoming fire at `pivot` within `reach_m`: each hostile missile or bolt (`interceptable`) whose path meets
/// the station's hull, in bolt order (the shared `intercept_kernels::gather`, every big hull guarded). `hull_times` (one per
/// bolt, `NOT_SWEPT` at the tick's start, shared by the batteries) keeps each bolt's `time_to_hull` so it is swept once a
/// tick, not once per battery.
pub fn incoming(
    rows: &Rows,
    surface_rows: &[usize],
    bolts: &Bolts,
    grid: u32,
    relations: &Relations,
    pivot: Vector3,
    reach_m: f64,
    now_s: f64,
    hull_times: &mut [f64],
    out: &mut Vec<Incoming>,
) {
    ik::gather(
        bolts,
        0..bolts.ids.len(),
        pivot,
        reach_m,
        |p| interceptable(bolts, p, grid, relations),
        |p| {
            let when = &mut hull_times[p];
            if when.is_nan() {
                *when = ik::time_to_hull(rows, surface_rows, bolts, p, now_s).unwrap_or(f64::INFINITY);
            }
            *when
        },
        out,
    );
}

/// The battery's order among `candidates` not yet `taken` this tick, reach aside: a missile before any bolt, then the one that
/// hits the hull soonest; among equals the earlier bolt row. Play uses `intercept_kernels::fire_battery`.
#[cfg(test)]
pub fn choose(candidates: &[Incoming], taken: &[bool]) -> Option<Incoming> {
    ik::choose_by(candidates, |_| 0, |c| !taken.get(c.bolt as usize).copied().unwrap_or(false))
}

/// `choose` among the candidates a battery at `f` can shoot (M7-T40): inside its arc (`min_elevation` up) and with its line
/// clear of every big hull, as a grid gun's.
#[cfg(test)]
pub fn choose_in_reach(
    rows: &Rows,
    surface_rows: &[usize],
    bolts: &Bolts,
    f: &tk::Frame,
    min_elevation: f64,
    candidates: &[Incoming],
    taken: &[bool],
) -> Option<Incoming> {
    let from = tk::own_hull::line_start(f);
    ik::choose_by(candidates, |_| 0, |c| {
        let at = bolts.positions[c.bolt as usize];
        let (_, elevation) = tk::angles_of(f, normalized(sub(at, f.pivot)));
        !taken.get(c.bolt as usize).copied().unwrap_or(false)
            && elevation >= min_elevation
            && !line_blocked(rows, surface_rows, 0, from, at)
    })
}

/// Whether a hit on `victim` (a row) by a ship of `enemy` sets the grid of `grid` weapons free: the enemy is hostile to it,
/// and the victim is a big hull friendly to it (the station itself) or a friendly within `near(victim)` of a grid gun.
pub fn hit_frees<N: Fn(Vector3) -> bool>(
    rows: &Rows,
    victim: usize,
    enemy: u32,
    grid: u32,
    relations: &Relations,
    near: N,
) -> bool {
    if relations.of(grid, enemy) != HOSTILE {
        return false;
    }
    if relations.of(grid, rows.faction_ix[victim]) != FRIENDLY {
        return false;
    }
    rows.surface(victim).is_some() || near(rows.positions[victim])
}

#[cfg(test)]
/// This tick's hits of every pulse in flight (M7-T41): the shared sweep (`intercept_kernels::pulse_hits_by`) with the grid's
/// true-faction relations: a pulse takes only a side hostile to its own.
pub fn pulse_hits(bolts: &Bolts, relations: &Relations, scratch: &mut PulseScratch, out: &mut Vec<PulseHit>) {
    ik::pulse_hits_by(
        bolts,
        |_| true,
        |p, q| relations.of(bolts.faction_ix[p], bolts.faction_ix[q]) == HOSTILE,
        scratch,
        out,
    );
}

#[cfg(test)]
mod tests;
