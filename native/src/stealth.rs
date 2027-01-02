//! The lock on stealthy ships: a hostile stealthy ship is seen as any other, but a ship has the lock on it (its aim, its
//! missiles, the target's name) only from close by, or through a friend that is close enough. The rows carry each ship's
//! level and the locks its enemies' sides hold together; this says who has one and keeps the shared ones. A warship without
//! stealth only keeps its transponder off for its enemies (`QUIET`): no lock is needed, but they have to come near to name it.
use godot::builtin::Vector3;

use crate::rows::{
    FLAG_DISABLED, FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_SHELTERED, FLAG_TIER, Lock, ROLE_NAV, ROLE_SURFACE, Rows,
};
use crate::relations::{FRIENDLY, HOSTILE, Relations};

/// A ship's stealth: none, a big ship's (one friend's lock serves its whole side), a small ship's (each for itself).
pub const NONE: u8 = 0;
pub const SHARED: u8 = 1;
pub const SMALL: u8 = 2;
/// No stealth, but a warship whose enemies hear no transponder of it.
pub const QUIET: u8 = 3;

/// Every this many ticks the shared locks are worked out again.
pub const PASS_TICKS: i64 = 15;
/// How far a hostile stealthy ship is heard once it is locked, m: enough to name it, never past the sensors.
pub const NAMED_M: f64 = 1.0;
/// How far a warship is heard by a people that is no friend of its own, m: as far as the sensors see.
pub const STRANGER_M: f64 = 25_000.0;
/// How near a ship must be to tell what a hostile warship is, m: half as far again as for a fighter.
pub const CAPITAL_IDENT_M: f64 = 7500.0;
/// A hull with a radius above this looks from a warship's distance, a smaller one from a fighter's, m.
const BIG_RADIUS_M: f64 = 50.0;
/// A friend this near a ship can use the lock on it, m: as near as counts for a fight (`CapitalComeback.FIGHT_M`).
const USED_M: f64 = 20_000.0;
const KIND_CAPITAL: u8 = 1;
const KIND_MISSILE: u8 = 3;

// Whether faction `side` takes row `j` for an enemy, by the faction the ship shows it.
fn is_foe(rows: &Rows, relations: &Relations, side: u32, j: usize) -> bool {
    relations.of(side, rows.seen_ix(j, side)) == HOSTILE
}

// Whether faction `side` takes row `j` for a friend's or its own, by the faction the ship shows it.
fn is_friend(rows: &Rows, relations: &Relations, side: u32, j: usize) -> bool {
    relations.of(side, rows.seen_ix(j, side)) == FRIENDLY
}

/// Row `j`'s stealth now: a disabled ship or a hulk has none left.
pub fn level(rows: &Rows, j: usize) -> u8 {
    match rows.stealth.levels.get(j) {
        None | Some(&NONE | &QUIET) => NONE,
        Some(_) if rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) != 0 => NONE,
        Some(&level) => level,
    }
}

// Whether row `j` is a warship that keeps its transponder off for its enemies, one that lost its stealth too.
fn is_quiet(rows: &Rows, j: usize) -> bool {
    matches!(rows.stealth.levels.get(j), Some(&QUIET | &SHARED)) && level(rows, j) == NONE && !rows.is_civilian(j)
}

/// Whether row `r` has the lock on row `j`: always on a ship without stealth; else from its own distance, or because its
/// side holds the shared one. Asked only of a target the caller already takes for an enemy.
pub fn locks(rows: &Rows, r: usize, j: usize) -> bool {
    match level(rows, j) {
        NONE => true,
        SHARED if held(rows, j, rows.faction_ix[r]).is_some() => true,
        level => within(rows, r, j, level),
    }
}

/// Whether row `r` is kept from aiming at row `j`: a stealthy ship hostile to it that it has no lock on. For who asks without having
/// tested for an enemy, such as a pilot who may select a friend.
pub fn hides(rows: &Rows, relations: &Relations, r: usize, j: usize) -> bool {
    level(rows, j) != NONE && is_foe(rows, relations, rows.faction_ix[r], j) && !locks(rows, r, j)
}

/// Whether a round of side `side` at `at` homes on row `j`: while the ship that fired it (`shooter`, if it still flies) or its
/// side has the lock, and without one once it is near the hull.
pub fn guides(rows: &Rows, shooter: Option<usize>, side: u32, at: Vector3, j: usize) -> bool {
    let level = level(rows, j);
    if level == NONE || level == SHARED && held(rows, j, side).is_some() || shooter.is_some_and(|r| locks(rows, r, j)) {
        return true;
    }
    let near = rows.stealth.home_m + rows.radii[j];
    distance_sq(wide(at), wide(rows.positions[j])) <= near * near
}

/// How far from row `j` the warship of row `r` may stand off at most, m. Endless where its weapons need no lock of its own: no
/// stealth, or a friend that gives it one. Else within its own lock distance: the ship its side has the lock from stays near, and
/// without one every ship comes. (Were all with a lock to go back to their guns' range, they would lose it and return, over and over.)
pub fn stand_off_m(rows: &Rows, r: usize, j: usize) -> f64 {
    let level = level(rows, j);
    let lent = |lock: &Lock| lock.giver != 0 && lock.giver != rows.body_ids[r];
    if level == NONE || level == SHARED && held(rows, j, rows.faction_ix[r]).is_some_and(lent) {
        return f64::INFINITY;
    }
    rows.stealth.close_share * range_m(rows, r, level)
}

/// How near row `r` must be to tell what a silent hostile warship is, m.
pub fn sight_m(rows: &Rows, r: usize) -> f64 {
    let own = rows.stealth.sights.iter().find(|&&(body, _)| body == rows.body_ids[r]);
    own.map_or(CAPITAL_IDENT_M, |&(_, sight)| sight)
}

/// How far row `j`'s broadcast reaches the ship of row `r` (none for an observer without a row), m: a hostile stealthy ship is
/// silent, and only named once it is locked; any other hostile warship once it is within `sight_m`. A warship that is
/// neither a friend's nor hostile is heard no farther than `STRANGER_M`.
pub fn reach_to(rows: &Rows, relations: &Relations, r: Option<usize>, j: usize) -> f64 {
    match r {
        Some(r) if is_quiet(rows, j) && is_foe(rows, relations, rows.faction_ix[r], j) => {
            let sight = sight_m(rows, r);
            let near = distance_sq(wide(rows.positions[r]), wide(rows.positions[j])) <= sight * sight;
            if near { NAMED_M } else { 0.0 }
        }
        Some(r) if level(rows, j) != NONE && is_foe(rows, relations, rows.faction_ix[r], j) => {
            if locks(rows, r, j) { NAMED_M } else { 0.0 }
        }
        Some(r) if (is_quiet(rows, j) || level(rows, j) != NONE) && !is_friend(rows, relations, rows.faction_ix[r], j) => {
            rows.reach[j].min(STRANGER_M)
        }
        _ => rows.reach[j],
    }
}

/// What a ship's pilot is told of a target: whether it takes a lock at all, whether the ship has it, the body of the ship it
/// comes from (its own, a friend's, or 0 while a lock no one has any more lasts out its time), and whether a friend has it only
/// through this ship.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct LockState {
    pub needed: bool,
    pub locked: bool,
    pub giver: i64,
    pub i_give: bool,
}

/// The lock of row `r` on row `j` (`LockState`); a friend's or a neutral's ship takes none.
pub fn state(rows: &Rows, relations: &Relations, r: usize, j: usize) -> LockState {
    let level = level(rows, j);
    if level == NONE || !is_foe(rows, relations, rows.faction_ix[r], j) {
        return LockState { needed: false, locked: true, giver: 0, i_give: false };
    }
    let own = rows.body_ids[r];
    let mine = within(rows, r, j, level);
    let shared = held(rows, j, rows.faction_ix[r]);
    LockState {
        needed: true,
        locked: mine || shared.is_some(),
        giver: if mine { own } else { shared.map_or(0, |lock| lock.giver) },
        i_give: rows.stealth.locks.iter().any(|lock| {
            lock.target == rows.body_ids[j] && lock.giver == own && (0..rows.body_ids.len()).any(|a| uses(rows, a, own, j, lock.faction))
        }),
    }
}

// Whether row `a` is a ship of `side` in play that fights near row `j` on the lock that the ship `giver` gives, having none itself.
fn uses(rows: &Rows, a: usize, giver: i64, j: usize, side: u32) -> bool {
    rows.faction_ix[a] == side
        && rows.body_ids[a] != giver
        && is_watching(rows, a)
        && !rows.is_civilian(a)
        && !within(rows, a, j, SHARED)
        && distance_sq(wide(rows.positions[a]), wide(rows.positions[j])) <= USED_M * USED_M
}

/// Whether row `j`'s stealth still hides it: 0 it has none, 1 hidden, 2 an enemy has the lock on it.
pub fn spotted(rows: &Rows, relations: &Relations, j: usize) -> i64 {
    let level = level(rows, j);
    if level == NONE {
        return 0;
    }
    let target = rows.body_ids[j];
    let seen = rows.stealth.locks.iter().any(|lock| lock.target == target)
        || (0..rows.body_ids.len()).any(|r| {
            within(rows, r, j, level) && is_watching(rows, r) && is_foe(rows, relations, rows.faction_ix[r], j)
        });
    if seen { 2 } else { 1 }
}

/// The locks the sides hold together, kept from tick to tick; the rows get this tick's.
#[derive(Default)]
pub struct Locks {
    held: Vec<Held>,
    // Scratch: the ships that can give a lock, the stealthy ships, those in range of one, and the nearest of each faction.
    watchers: Vec<Watcher>,
    targets: Vec<(i64, usize)>,
    near: Vec<(i64, u32)>,
    best: Vec<Option<(f64, i64)>>,
}

// A shared lock and the last tick someone had it.
#[derive(Clone, Copy)]
struct Held {
    lock: Lock,
    seen: i64,
}

struct Watcher {
    position: [f64; 3],
    range_sq: f64,
    body: i64,
    faction: u32,
}

impl Locks {
    /// One tick: a lock whose ship is gone, disabled or out of its time ends, every `PASS_TICKS` ticks each side's locks are
    /// worked out again, and the rows take what is held. A side keeps a lock no one of it has any more for `hold_ticks`.
    pub fn step(&mut self, rows: &mut Rows, relations: &Relations, tick: i64, hold_ticks: i64) {
        self.targets.clear();
        for j in 0..rows.stealth.levels.len() {
            if level(rows, j) == SHARED {
                self.targets.push((rows.body_ids[j], j));
            }
        }
        self.targets.sort_unstable();
        if tick.rem_euclid(PASS_TICKS) == 0 {
            self.share(rows, relations, tick);
        }
        let hold = hold_ticks.max(PASS_TICKS);
        let targets = &self.targets;
        self.held.retain(|h| {
            (0..=hold).contains(&(tick - h.seen)) && targets.binary_search_by_key(&h.lock.target, |t| t.0).is_ok()
        });
        rows.stealth.locks.clear();
        rows.stealth.locks.extend(self.held.iter().map(|h| h.lock));
    }

    // Finds who has each stealthy ship in range, and gives every side hostile to it the lock of the nearest of its own and its
    // friends' ships; the ship a side has it from stays the one while it still sees the target. Only a ship itself hostile to
    // the target gives anything.
    fn share(&mut self, rows: &Rows, relations: &Relations, tick: i64) {
        self.watchers.clear();
        if self.targets.is_empty() {
            return;
        }
        self.watchers.extend((0..rows.body_ids.len()).filter(|&r| is_watching(rows, r)).map(|r| {
            let range = range_m(rows, r, SHARED);
            Watcher {
                position: wide(rows.positions[r]),
                range_sq: range * range,
                body: rows.body_ids[r],
                faction: rows.faction_ix[r],
            }
        }));
        for t in 0..self.targets.len() {
            let (target, j) = self.targets[t];
            self.look_at(rows, relations, j);
            if self.near.is_empty() {
                for h in self.held.iter_mut().filter(|h| h.lock.target == target) {
                    h.lock.giver = 0;
                }
                continue;
            }
            for side in 0..relations.count() as u32 {
                if is_foe(rows, relations, side, j) {
                    self.give(relations, target, side, tick);
                }
            }
        }
    }

    // Lists the ships that have row `j` in range and are hostile to it, and the nearest of each faction.
    fn look_at(&mut self, rows: &Rows, relations: &Relations, j: usize) {
        let at = wide(rows.positions[j]);
        self.near.clear();
        self.best.clear();
        self.best.resize(relations.count(), None);
        for w in &self.watchers {
            let d = distance_sq(w.position, at);
            if d > w.range_sq || !is_foe(rows, relations, w.faction, j) {
                continue;
            }
            self.near.push((w.body, w.faction));
            if let Some(best) = self.best.get_mut(w.faction as usize) {
                *best = nearer(*best, Some((d, w.body)));
            }
        }
    }

    // Brings `side`'s lock on `target` up to date from the ships now in range.
    fn give(&mut self, relations: &Relations, target: i64, side: u32, tick: i64) {
        let helps = |faction: u32| faction == side || relations.of(side, faction) == FRIENDLY;
        let found = self.held.binary_search_by_key(&(target, side), |h| (h.lock.target, h.lock.faction));
        if let Ok(at) = found {
            let giver = self.held[at].lock.giver;
            if giver != 0 && self.near.iter().any(|&(body, faction)| body == giver && helps(faction)) {
                self.held[at].seen = tick;
                return;
            }
        }
        let nearest = (0..self.best.len())
            .filter(|&faction| helps(faction as u32))
            .fold(None, |best, faction| nearer(best, self.best[faction]));
        match (found, nearest) {
            (Ok(at), Some((_, giver))) => {
                self.held[at].lock.giver = giver;
                self.held[at].seen = tick;
            }
            (Ok(at), None) => self.held[at].lock.giver = 0,
            (Err(at), Some((_, giver))) => {
                let lock = Lock { target, faction: side, giver };
                self.held.insert(at, Held { lock, seen: tick });
            }
            (Err(_), None) => {}
        }
    }
}

// The nearer of two ships, ties to the lower body id.
fn nearer(a: Option<(f64, i64)>, b: Option<(f64, i64)>) -> Option<(f64, i64)> {
    match (a, b) {
        (Some(a), Some(b)) => Some(if b.0.total_cmp(&a.0).then(b.1.cmp(&a.1)).is_lt() { b } else { a }),
        (a, b) => a.or(b),
    }
}

// The lock faction `side` holds on row `j`, if any (the rows' list is sorted by target, then faction).
fn held(rows: &Rows, j: usize, side: u32) -> Option<&Lock> {
    let locks = &rows.stealth.locks;
    let key = (rows.body_ids[j], side);
    locks.binary_search_by_key(&key, |lock| (lock.target, lock.faction)).ok().map(|at| &locks[at])
}

// Whether row `r` is within its own lock distance of row `j`, center to center.
fn within(rows: &Rows, r: usize, j: usize, level: u8) -> bool {
    let range = range_m(rows, r, level);
    distance_sq(wide(rows.positions[r]), wide(rows.positions[j])) <= range * range
}

// How near row `r` has to come to a ship of stealth `level`: a warship, a station or any other big hull sees farther.
fn range_m(rows: &Rows, r: usize, level: u8) -> f64 {
    let big = rows.kinds[r] == KIND_CAPITAL || rows.role(r) == ROLE_SURFACE || rows.radii[r] > BIG_RADIUS_M;
    let ranges = rows.stealth.ranges_m[usize::from(level.clamp(SHARED, SMALL)) - 1];
    if big { ranges[0] } else { ranges[1] }
}

// Whether row `r` is a working ship or station (with a marker of its own, so not a hull's turning section) whose eyes count.
fn is_watching(rows: &Rows, r: usize) -> bool {
    rows.flags[r] & (FLAG_HULL_ACTIVE | FLAG_TIER) != 0
        && rows.flags[r] & (FLAG_HULK | FLAG_SHELTERED | FLAG_DISABLED) == 0
        && rows.ids[r] != rows.body_ids[r]
        && !rows.is_static[r]
        && rows.kinds[r] != KIND_MISSILE
        && rows.role(r) != ROLE_NAV
}

fn wide(p: Vector3) -> [f64; 3] {
    [f64::from(p.x), f64::from(p.y), f64::from(p.z)]
}

fn distance_sq(a: [f64; 3], b: [f64; 3]) -> f64 {
    let (x, y, z) = (a[0] - b[0], a[1] - b[1], a[2] - b[2]);
    x * x + y * y + z * z
}

#[cfg(test)]
mod tests;
