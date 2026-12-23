//! A capital's guns and beams hold a shot that would meet a friendly craft: the pilots' rule (`FireLane`: any ship its side does
//! not hold hostile, by its bounding sphere and `CLEARANCE_M`, a big one by its surface), with the craft led over the bolt's
//! flight and given room to swerve meanwhile. A craft past the target counts only as far as `PAST_M`, where a miss would soon reach it. Off with friendly fire off:
//! nothing is looked at then. The craft of a side are listed once a tick, on the first shot about to leave that asks.
//! Engine-free (test_sim_core reads this file).

use godot::builtin::Vector3;

use crate::kernels::pilot::CLEARANCE_M;
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::surface::segment_enters;
use crate::v3::{add, dot, length, scale, sub};

/// The core's entity kind of a craft: capitals and stations are not held for.
const KIND_SHIP: u8 = 0;
/// How far past a small target a miss still counts, m.
pub const PAST_M: f64 = 300.0;
/// How hard a craft may swerve from its led way while the bolt flies, m/s2.
const SWERVE_MPS2: f64 = 30.0;
/// How long a mount that held a shot passes over targets with a friend in the line, ticks: about one gun's cycle, so it does
/// not turn back to a target it has just left.
pub const WARY_TICKS: u32 = 180;

/// The rows as the asking ship sees them (`GunWorld`, `BeamWorld`): the hull rows, and who is hostile to whom (`factions` square).
#[derive(Clone, Copy)]
pub struct Sides<'a> {
    pub rows: &'a Rows,
    pub hull_rows: &'a [u32],
    pub hostile: &'a [bool],
    pub factions: usize,
    /// The local frame's own velocity: that of a craft with no body of its own.
    pub rest: Vector3,
}

/// What a mount remembers of its held shots, and its counts for the readouts.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Wait {
    /// Ticks it still passes over targets with a friend in the line.
    pub wary: u32,
    /// Ticks held since its last shot, and the most there ever were.
    pub run: u32,
    pub longest: u32,
    /// Ticks held in all, of those it had a target.
    pub held: i64,
    pub engaged: i64,
}

impl Wait {
    /// A shot was held this tick; whether that is news, so the mount looks for another target at once.
    pub fn hold(&mut self) -> bool {
        let news = self.wary == 0;
        self.wary = WARY_TICKS;
        self.run += 1;
        self.longest = self.longest.max(self.run);
        self.held += 1;
        news
    }

    pub fn fired(&mut self) {
        self.run = 0;
    }

    /// A tick with a target.
    pub fn tick(&mut self) {
        self.engaged += 1;
        self.wary = self.wary.saturating_sub(1);
    }
}

/// `[ticks held, ticks with a target, the longest hold]` over `waits`.
pub fn sum<'a>(waits: impl Iterator<Item = &'a Wait>) -> [i64; 3] {
    waits.fold([0; 3], |s, w| [s[0] + w.held, s[1] + w.engaged, s[2].max(i64::from(w.longest))])
}

// The craft one side must not hit this tick.
#[derive(Clone, Debug, Default)]
struct Side {
    faction: u32,
    craft: Vec<u32>,
}

/// The check, with its lists' reused buffers. New ones are off.
#[derive(Clone, Debug, Default)]
pub struct FriendLane {
    on: bool,
    sides: Vec<Side>,
    used: usize,
}

impl FriendLane {
    /// A new tick: the lists are made again when asked for. `on`: friendly fire is.
    pub fn begin(&mut self, on: bool) {
        self.on = on;
        self.used = 0;
    }

    pub fn on(&self) -> bool {
        self.on
    }

    /// Whether a bolt leaving `from` at World velocity `bolt` for `flight_s` would meet a craft that a ship of faction
    /// `observer` must not hit, each flown on at its own velocity. `target` (a row) never counts; `grow_m` is the bolt's radius.
    #[allow(clippy::too_many_arguments)]
    pub fn meets(&mut self, s: &Sides<'_>, observer: u32, target: Option<usize>, from: Vector3, bolt: Vector3, flight_s: f64, grow_m: f64) -> bool {
        if !self.on {
            return false;
        }
        let k = self.side_of(s, observer);
        let rows = s.rows;
        self.sides[k].craft.iter().any(|&c| {
            let j = c as usize;
            if Some(j) == target {
                return false;
            }
            let own = if rows.rigid[j] { rows.velocities[j] } else { s.rest };
            // The bolt's way as the craft sees it, so the craft stands still.
            let way = scale(sub(bolt, own), flight_s as f32);
            let rel = sub(rows.positions[j], from);
            let along = f64::from(dot(rel, way));
            let whole = f64::from(dot(way, way));
            let after_s = flight_s * (along / whole.max(1e-6)).clamp(0.0, 1.0);
            let wide = CLEARANCE_M + grow_m + 0.5 * SWERVE_MPS2 * after_s * after_s;
            if rows.surface(j).is_some() {
                let reach = f64::from(length(way)) + rows.radii[j] + wide;
                return f64::from(dot(rel, rel)) <= reach * reach && segment_enters(rows, j, from, add(from, way), wide);
            }
            if along <= 0.0 || along >= whole {
                return false; // behind the muzzle, or past the bolt's end
            }
            let off = sub(rel, scale(way, (along / whole) as f32));
            let width = rows.radii[j] + wide;
            f64::from(dot(off, off)) < width * width
        })
    }

    // The list of the craft a ship of faction `observer` must not hit, made on its side's first question of the tick.
    fn side_of(&mut self, s: &Sides<'_>, observer: u32) -> usize {
        if let Some(k) = self.sides[..self.used].iter().position(|side| side.faction == observer) {
            return k;
        }
        if self.sides.len() == self.used {
            self.sides.push(Side::default());
        }
        let k = self.used;
        self.used += 1;
        let side = &mut self.sides[k];
        side.faction = observer;
        side.craft.clear();
        side.craft.extend(s.hull_rows.iter().copied().filter(|&h| spared(s, observer, h as usize)));
        k
    }
}

// Whether row `j` is a craft in play that a ship of faction `observer`, by what it perceives, must not hit.
fn spared(s: &Sides<'_>, observer: u32, j: usize) -> bool {
    let rows = s.rows;
    if j >= rows.positions.len() || rows.kinds[j] != KIND_SHIP || rows.is_mine[j] || rows.is_static[j] {
        return false;
    }
    // A row without a target marker of its own is a piece of a hull: a rotating section, a gun that turns.
    if rows.ids[j] == rows.body_ids[j] || rows.flags[j] & FLAG_HULL_ACTIVE == 0 || rows.flags[j] & (FLAG_TIER | FLAG_SHELTERED) != 0 {
        return false;
    }
    let (a, b) = (observer as usize, rows.seen_ix(j, observer) as usize);
    !(a < s.factions && b < s.factions && s.hostile[a * s.factions + b])
}

#[cfg(test)]
mod tests;
