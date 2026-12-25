//! A capital's guns, beams and launchers hold a shot that would meet a friend: the pilots' rule (`FireLane`: any ship its side
//! does not hold hostile, by its bounding sphere and `CLEARANCE_M`; a big hull, such as a capital or a station, by its real
//! surface, rotating sections included), led over the bolt's flight, a craft given room to swerve meanwhile. A friend past the
//! target counts only as far as `PAST_M`, where a miss would soon reach it. The firing ship's own hull is not this check's
//! business. Off with friendly fire off: nothing is looked at then. The friends of a side are listed once a tick, on the first
//! shot about to leave that asks.
//! Engine-free (test_sim_core reads this file).

use godot::builtin::Vector3;

use crate::kernels::pilot::CLEARANCE_M;
use crate::rows::{FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Rows};
use crate::surface::{enters_from_outside, into_body, sweep};
use crate::v3::{add, dot, scale, sub};

/// The core's entity kinds held for by their size alone; anything else only with a surface (a station, a hull's turning parts).
const KIND_SHIP: u8 = 0;
const KIND_CAPITAL: u8 = 1;
/// How far past a small target a miss still counts, m.
pub const PAST_M: f64 = 300.0;
/// How hard a craft may swerve from its led way while the bolt flies, m/s2.
const SWERVE_MPS2: f64 = 30.0;
/// The flight of a line that is met at once: nothing moves meanwhile.
const AT_ONCE_S: f64 = 1e-6;
/// How long a mount that held a shot passes over targets with a friend in the line, ticks: about one gun's cycle, so it does
/// not turn back to a target it has just left.
pub const WARY_TICKS: u32 = 180;

/// Whether the line from `from` to `to` (World frame) enters body `body`, at its row `row`, from outside its volumes; false for a body
/// with no surface. How a mount that swings past its own ship tells its line crosses it.
pub fn enters_body(rows: &Rows, body: i64, row: Option<usize>, from: Vector3, to: Vector3) -> bool {
    rows.piece(body, row).is_some_and(|p| enters_from_outside(p.surface, into_body(p.basis, p.origin, from), into_body(p.basis, p.origin, to)))
}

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

/// Who asks: a ship's faction, its own bodies, and the row it fires at (none: at nothing), neither of which ever counts.
#[derive(Clone, Copy)]
pub struct Asker<'a> {
    pub faction: u32,
    pub own: &'a [i64],
    pub target: Option<usize>,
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

// The friends one side must not hit this tick, each with its velocity.
#[derive(Clone, Debug, Default)]
struct Side {
    faction: u32,
    friends: Vec<(u32, Vector3)>,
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

    /// Whether a bolt leaving `from` at World velocity `bolt` for `flight_s` would meet a friend of `by`, each flown on at its own
    /// velocity; `grow_m` is the bolt's radius.
    pub fn meets(&mut self, s: &Sides<'_>, by: &Asker<'_>, from: Vector3, bolt: Vector3, flight_s: f64, grow_m: f64) -> bool {
        if !self.on {
            return false;
        }
        let k = self.side_of(s, by.faction);
        let rows = s.rows;
        self.sides[k].friends.iter().any(|&(j, own)| {
            let j = j as usize;
            if Some(j) == by.target {
                return false;
            }
            // The bolt's way as the craft sees it, so the craft stands still.
            let way = scale(sub(bolt, own), flight_s as f32);
            let rel = sub(rows.positions[j], from);
            let along = f64::from(dot(rel, way));
            let whole = f64::from(dot(way, way));
            let share = (along / whole.max(1e-6)).clamp(0.0, 1.0);
            if rows.surface(j).is_some() {
                // A big hull does not swerve. Only a line through its bounding sphere can meet its parts.
                let wide = CLEARANCE_M + grow_m;
                let near = sub(rel, scale(way, share as f32));
                let reach = rows.radii[j] + wide;
                return f64::from(dot(near, near)) <= reach * reach && !by.own.contains(&rows.body_ids[j]) && enters(rows, j, from, add(from, way), wide);
            }
            let after_s = flight_s * share;
            let wide = CLEARANCE_M + grow_m + 0.5 * SWERVE_MPS2 * after_s * after_s;
            if along <= 0.0 || along >= whole || by.own.contains(&rows.body_ids[j]) {
                return false; // behind the muzzle, or past the bolt's end
            }
            let off = sub(rel, scale(way, (along / whole) as f32));
            let width = rows.radii[j] + wide;
            f64::from(dot(off, off)) < width * width
        })
    }

    /// Whether a friend of `by`, where each is now, stands within `grow_m` and the clearance of the line from `from` to `to`.
    pub fn crosses(&mut self, s: &Sides<'_>, by: &Asker<'_>, from: Vector3, to: Vector3, grow_m: f64) -> bool {
        self.meets(s, by, from, scale(sub(to, from), (1.0 / AT_ONCE_S) as f32), AT_ONCE_S, grow_m)
    }

    // The list of the friends a ship of faction `observer` must not hit, made on its side's first question of the tick.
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
        side.friends.clear();
        side.friends.extend(s.hull_rows.iter().filter(|&&h| spared(s, observer, h as usize)).map(|&h| {
            let j = h as usize;
            (h, if s.rows.rigid[j] { s.rows.velocities[j] } else { s.rest })
        }));
        // A turning part of a hull has no velocity of its own: it flies with its ship.
        for i in 0..side.friends.len() {
            let ship = s.rows.surface(side.friends[i].0 as usize).map_or(0, |surface| surface.named_by);
            if ship != 0
                && let Some(&(_, own)) = side.friends.iter().find(|&&(h, _)| s.rows.body_ids[h as usize] == ship)
            {
                side.friends[i].1 = own;
            }
        }
        k
    }
}

/// Whether the line from `a` to `b` enters row `j`'s surface grown by `wide`, or, when it starts that close to it already (a gun
/// beside a friend's hull, a ship at a station's dock), touches the surface itself.
pub(crate) fn enters(rows: &Rows, j: usize, a: Vector3, b: Vector3, wide: f64) -> bool {
    let Some(surface) = rows.surface(j) else {
        return false;
    };
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let (a, b) = (into_body(basis, origin, a), into_body(basis, origin, b));
    match sweep(surface, a, b, wide) {
        Some((share, _)) if share > 0.0 => true,
        Some(_) => sweep(surface, a, b, 0.0).is_some(),
        None => false,
    }
}

// Whether row `j` is a craft or a hull in play that a ship of faction `observer`, by what it perceives, must not hit.
fn spared(s: &Sides<'_>, observer: u32, j: usize) -> bool {
    let rows = s.rows;
    if j >= rows.positions.len() || rows.is_mine[j] || rows.is_static[j] {
        return false;
    }
    if rows.flags[j] & FLAG_HULL_ACTIVE == 0 || rows.flags[j] & (FLAG_TIER | FLAG_SHELTERED | FLAG_HULK) != 0 {
        return false;
    }
    // Without a surface: a ship with a target marker of its own (a row without one is a small piece of a hull).
    if rows.surface(j).is_none() && (rows.ids[j] == rows.body_ids[j] || !matches!(rows.kinds[j], KIND_SHIP | KIND_CAPITAL)) {
        return false;
    }
    let (a, b) = (observer as usize, rows.seen_ix(j, observer) as usize);
    !(a < s.factions && b < s.factions && s.hostile[a * s.factions + b])
}

#[cfg(test)]
mod tests;
