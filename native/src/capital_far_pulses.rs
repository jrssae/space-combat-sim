// A far ship's interceptor batteries share their pulses among the rounds that come at it (`capital_far_fire`). Near, a battery
// fires one pulse a cycle, at the round that lands soonest and is not yet covered (`intercept_kernels`), so a salvo saturates it.
// Far, each battery keeps a book of the cycles it has spent. The rounds are settled as they land, so in the order near batteries
// take them, each with the earliest cycles left free while it was under fire: a pulse for every hit it needs, and one more for
// each that misses, once that is seen, and none that would come too late. Bolts are settled a second's worth at a time with the
// cycles the rounds in flight will want left to them (`hold`), as near batteries take rounds first. Nothing is stepped while they fly.
// No randomness but the draws it is given, plain numbers in and out, no engine type (test_sim_core reads this file).
use std::collections::HashMap;

use crate::intercept_kernels::{COVER_SLACK_S, INTERCEPT_HORIZON_S, MAX_TOUGHNESS};

/// The places on a round's last way to the hull a battery is tried at.
pub const WATCH_STEPS: usize = 8;
/// Cycles a book holds, and how far back it is kept, s: longer than a round is under fire.
const BOOK_CYCLES: i64 = 128;
const LONGEST_S: f64 = 12.0;
/// Pulses fired within this of each other are of one tick, s.
const SAME_S: f64 = 1.0 / 120.0;

/// A working battery against one round: whose book, its cycle, its pulse's speed, spread and radius, and how far each step of the
/// round's way is from it (NaN: it cannot fire there), the hull's end first.
#[derive(Clone, Copy, Debug)]
pub struct Battery {
    pub mount: i64,
    pub cycle_s: f64,
    pub pulse_mps: f64,
    pub spread_rad: f64,
    pub pulse_radius_m: f64,
    pub away_m: [f64; WATCH_STEPS],
}

/// A round or bolt that lands at `at_s`: the pulses it takes, how fast it flew, its radius, the length of a step of its last way, and
/// how long before it lands it enters the hull's bounding sphere: the batteries look `INTERCEPT_HORIZON_S` ahead of that.
#[derive(Clone, Copy, Debug)]
pub struct Threat {
    pub at_s: f64,
    pub hits: u8,
    pub speed_mps: f64,
    pub radius_m: f64,
    pub step_m: f64,
    pub close_s: f64,
}

// A pulse fired at the round being settled: when it gets there, and whether it meets it.
#[derive(Clone, Copy, Debug)]
struct Pulse {
    meet_s: f64,
    meets: bool,
}

// One battery's spent cycles: bit `k` is cycle `first + k`, a cycle being `cycle_s` long and counted from `from_s`.
#[derive(Clone, Copy, Debug)]
struct Book {
    cycle_s: f64,
    from_s: f64,
    first: i64,
    spent: u128,
}

impl Book {
    // Moves on to `from_s`, letting go of the cycles before it; a battery that now fires at another rate starts anew.
    fn turn_to(&mut self, cycle_s: f64, from_s: f64) {
        if cycle_s != self.cycle_s {
            *self = Book { cycle_s, from_s: 0.0, first: (from_s / cycle_s).floor() as i64, spent: 0 };
            return;
        }
        let first = ((from_s - self.from_s) / cycle_s).floor() as i64;
        let on = first - self.first;
        if on > 0 {
            self.spent = if on < BOOK_CYCLES { self.spent >> on } else { 0 };
            self.first = first;
        }
    }

    // Counts its cycles as `other` does, so that a cycle of the one is that of the other.
    fn keep_time_with(&mut self, other: &Book) {
        let on = other.first.saturating_sub(self.first);
        let kept = self.cycle_s == other.cycle_s && (0..BOOK_CYCLES).contains(&on);
        *self = Book { spent: if kept { self.spent >> on } else { 0 }, ..*other };
    }

    // A battery that has been idle for a cycle at `at_s` fires there and then, so its cycles are counted from that moment.
    fn wake(&mut self, at_s: f64) {
        let next = ((at_s - self.from_s) / self.cycle_s - 1e-9).ceil() as i64;
        let idle = next - 1 - self.first;
        if (0..BOOK_CYCLES).contains(&idle) && self.spent >> idle == 0 {
            self.from_s = at_s - next as f64 * self.cycle_s;
        }
    }

    // The first cycle not spent that starts at `from_s` or later.
    fn free_from(&self, from_s: f64) -> Option<i64> {
        let skip = (((from_s - self.from_s) / self.cycle_s - 1e-9).ceil() as i64 - self.first).max(0);
        if skip >= BOOK_CYCLES {
            return None;
        }
        let taken = i64::from((self.spent >> skip).trailing_ones());
        (skip + taken < BOOK_CYCLES).then_some(self.first + skip + taken)
    }

    fn start_of(&self, cycle: i64) -> f64 {
        self.from_s + cycle as f64 * self.cycle_s
    }

    fn spend(&mut self, cycle: i64) {
        self.spent |= 1 << (cycle - self.first);
    }
}

/// The books of every battery, by its mount's id.
#[derive(Clone, Debug, Default)]
pub struct Pulses {
    books: Books,
    // The books with the cycles that rounds in flight will want spent too, for the bolts (`hold`).
    held: Books,
    flown: Vec<Pulse>,
}

type Books = HashMap<i64, Book>;

impl Pulses {
    /// Keeps the books of the batteries `lives` accepts only.
    pub fn keep<F: Fn(i64) -> bool>(&mut self, lives: F) {
        self.books.retain(|&mount, _| lives(mount));
    }

    /// How many books it keeps.
    pub fn count(&self) -> usize {
        self.books.len()
    }

    /// Whether `batteries` shoot `threat` down before it lands. Rounds are asked in the order they land. `draw(n)` is the round's
    /// `n`th even draw in [0, 1): whether its `n`th pulse meets it.
    pub fn take<D: Fn(i64) -> f64>(&mut self, batteries: &[Battery], threat: &Threat, draw: D) -> bool {
        settle(&mut self.books, None, &mut self.flown, batteries, threat, draw)
    }

    /// Before bolts are settled: what `hold` holds for the rounds in flight is forgotten.
    pub fn hold_none(&mut self) {
        self.held.clone_from(&self.books);
    }

    /// Holds the cycles that `threat`, still in flight, will take; asked in the order they land.
    pub fn hold<D: Fn(i64) -> f64>(&mut self, batteries: &[Battery], threat: &Threat, draw: D) {
        settle(&mut self.held, None, &mut self.flown, batteries, threat, draw);
    }

    /// `take` for a bolt, with the cycles not held for a round.
    pub fn take_bolt<D: Fn(i64) -> f64>(&mut self, batteries: &[Battery], threat: &Threat, draw: D) -> bool {
        settle(&mut self.held, Some(&mut self.books), &mut self.flown, batteries, threat, draw)
    }
}

// Settles `threat` against the cycles left in `books`; what it takes is spent in `also` too.
fn settle<D: Fn(i64) -> f64>(
    books: &mut Books,
    mut also: Option<&mut Books>,
    flown: &mut Vec<Pulse>,
    batteries: &[Battery],
    threat: &Threat,
    draw: D,
) -> bool {
    let speed = threat.speed_mps.max(1.0);
    let seen_s = (threat.step_m * WATCH_STEPS as f64 / speed).min(INTERCEPT_HORIZON_S + threat.close_s);
    for b in batteries {
        // When the round comes under its fire.
        let bears = b.away_m.iter().rposition(|m| !m.is_nan()).map_or(0.0, |k| (k + 1) as f64 * threat.step_m / speed);
        let new = Book { cycle_s: b.cycle_s, from_s: 0.0, first: i64::MIN / 2, spent: 0 };
        let book = books.entry(b.mount).or_insert(new);
        book.turn_to(b.cycle_s, threat.at_s - LONGEST_S);
        book.wake(threat.at_s - bears.min(seen_s));
        if let Some(also) = also.as_deref_mut() {
            also.entry(b.mount).or_insert(new).keep_time_with(book);
        }
    }
    let need = usize::from(threat.hits.max(1)).min(MAX_TOUGHNESS);
    let mut at = threat.at_s - seen_s;
    flown.clear();
    while let Some(shot) = earliest(books, batteries, threat, speed, at) {
        let fire_s = shot.fire_s;
        // The hits it still takes then, and the pulses on their way that count for some of them.
        let left = need.saturating_sub(flown.iter().filter(|p| p.meets && p.meet_s <= fire_s).count());
        if left == 0 {
            break;
        }
        let coming = |p: &&Pulse| fire_s <= p.meet_s + if p.meets { 0.0 } else { COVER_SLACK_S };
        if flown.iter().filter(coming).count() >= left {
            // Covered: nothing more until one of them is seen to have missed.
            let missed = flown.iter().filter(coming).filter(|p| !p.meets).map(|p| p.meet_s + COVER_SLACK_S).min_by(f64::total_cmp);
            let Some(seen) = missed else {
                break;
            };
            at = seen + SAME_S;
            continue;
        }
        let mount = &shot.battery.mount;
        for books in [Some(&mut *books), also.as_deref_mut()].into_iter().flatten() {
            if let Some(book) = books.get_mut(mount) {
                book.spend(shot.cycle);
            }
        }
        let wide = shot.battery.pulse_mps * (shot.meet_s - fire_s) * shot.battery.spread_rad / (shot.battery.pulse_radius_m + threat.radius_m).max(1e-3);
        let meets = draw(flown.len() as i64) * wide * wide < 1.0;
        flown.push(Pulse { meet_s: shot.meet_s, meets });
    }
    flown.iter().filter(|p| p.meets).count() >= need
}

// A pulse a battery could fire at a round: in which of its cycles, when, and when it would get there.
struct Shot<'a> {
    battery: &'a Battery,
    cycle: i64,
    fire_s: f64,
    meet_s: f64,
}

// The first free cycle from `from_s` in which any of `batteries` can fire at the round and meet it before it lands.
fn earliest<'a>(books: &Books, batteries: &'a [Battery], threat: &Threat, speed: f64, from_s: f64) -> Option<Shot<'a>> {
    let mut best: Option<Shot> = None;
    for b in batteries {
        let mount = &b.mount;
        let Some(book) = books.get(mount) else {
            continue;
        };
        let mut after = from_s;
        while let Some(cycle) = book.free_from(after) {
            let fire_s = book.start_of(cycle);
            if fire_s >= threat.at_s || best.as_ref().is_some_and(|first| fire_s >= first.fire_s) {
                break;
            }
            let step = (((threat.at_s - fire_s) * speed / threat.step_m.max(1e-6)) as usize).min(WATCH_STEPS - 1);
            let meet_s = fire_s + b.away_m[step] / (b.pulse_mps + speed);
            if meet_s < threat.at_s {
                best = Some(Shot { battery: b, cycle, fire_s, meet_s });
                break;
            }
            after = fire_s + 0.5 * b.cycle_s; // it cannot fire at it there: its next free cycle
        }
    }
    best
}

#[cfg(test)]
mod tests;
