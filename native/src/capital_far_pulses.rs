// A far ship's interceptor batteries share their pulses among the rounds that come at it (`capital_far_fire`). Near, a battery
// fires one pulse a cycle, at the round that lands soonest and is not yet covered (`intercept_kernels`), so a salvo saturates it.
// Far, each battery keeps a book of the cycles it has spent. The rounds are settled as they land, so in the order near batteries
// take them, each with the earliest cycles left free while it was under fire: a pulse for every hit it needs, and one more for
// each that misses, once that is seen. Near the hull the near batteries fire on without counting the pulses already on their way,
// so these do too. Nothing is stepped while the rounds fly.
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

/// A round that lands at `at_s`: the pulses it takes, how fast it flew, its radius, the length of a step of its last way, and how
/// long before it lands it is inside the hull's bounding sphere, where no pulse on its way counts any more.
#[derive(Clone, Copy, Debug)]
pub struct Threat {
    pub at_s: f64,
    pub hits: u8,
    pub speed_mps: f64,
    pub radius_m: f64,
    pub step_m: f64,
    pub close_s: f64,
}

// A pulse fired at the round being settled: when, when it gets there, and whether it meets it.
#[derive(Clone, Copy, Debug)]
struct Pulse {
    fire_s: f64,
    meet_s: f64,
    meets: bool,
}

// One battery's spent cycles: bit `k` is cycle `first + k`, a cycle being `cycle_s` long and counted from the sim's start.
#[derive(Clone, Copy, Debug)]
struct Book {
    cycle_s: f64,
    first: i64,
    spent: u128,
}

impl Book {
    // Moves on to `from_s`, letting go of the cycles before it; a battery that now fires at another rate starts anew.
    fn turn_to(&mut self, cycle_s: f64, from_s: f64) {
        let first = (from_s / cycle_s).floor() as i64;
        if cycle_s != self.cycle_s {
            *self = Book { cycle_s, first, spent: 0 };
            return;
        }
        let on = first - self.first;
        if on > 0 {
            self.spent = if on < BOOK_CYCLES { self.spent >> on } else { 0 };
            self.first = first;
        }
    }

    // The first cycle not spent that starts at `from_s` or later.
    fn free_from(&self, from_s: f64) -> Option<i64> {
        let skip = ((from_s / self.cycle_s - 1e-9).ceil() as i64 - self.first).max(0);
        if skip >= BOOK_CYCLES {
            return None;
        }
        let taken = i64::from((self.spent >> skip).trailing_ones());
        (skip + taken < BOOK_CYCLES).then_some(self.first + skip + taken)
    }

    fn spend(&mut self, cycle: i64) {
        self.spent |= 1 << (cycle - self.first);
    }
}

/// The books of every battery, by its mount's id.
#[derive(Clone, Debug, Default)]
pub struct Pulses {
    books: HashMap<i64, Book>,
    flown: Vec<Pulse>,
}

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
        let speed = threat.speed_mps.max(1.0);
        let seen_s = (threat.step_m * WATCH_STEPS as f64 / speed).min(INTERCEPT_HORIZON_S + threat.close_s);
        for b in batteries {
            let new = Book { cycle_s: b.cycle_s, first: i64::MIN / 2, spent: 0 };
            self.books.entry(b.mount).or_insert(new).turn_to(b.cycle_s, threat.at_s - LONGEST_S);
        }
        let need = usize::from(threat.hits.max(1)).min(MAX_TOUGHNESS);
        let close_at = threat.at_s - threat.close_s;
        let mut at = threat.at_s - seen_s;
        let mut flown = std::mem::take(&mut self.flown);
        flown.clear();
        while let Some((battery, cycle, fire_s, away_m)) = self.earliest(batteries, threat, speed, at) {
            // The hits it still takes then, and the pulses on their way that count for some of them.
            let left = need.saturating_sub(flown.iter().filter(|p| p.meets && p.meet_s <= fire_s).count());
            if left == 0 {
                break;
            }
            let coming = |p: &&Pulse| p.meet_s <= close_at && fire_s <= p.meet_s + if p.meets { 0.0 } else { COVER_SLACK_S };
            if flown.iter().filter(coming).count() >= left {
                // Covered: nothing more until one of them is seen to have missed.
                let missed = flown.iter().filter(coming).filter(|p| !p.meets).map(|p| p.meet_s + COVER_SLACK_S).min_by(f64::total_cmp);
                let Some(seen) = missed else {
                    break;
                };
                at = seen + SAME_S;
                continue;
            }
            if flown.iter().filter(|p| (p.fire_s - fire_s).abs() < SAME_S).count() >= left {
                at = fire_s + SAME_S; // enough at once
                continue;
            }
            if let Some(book) = self.books.get_mut(&battery.mount) {
                book.spend(cycle);
            }
            let flight_s = away_m / (battery.pulse_mps + speed);
            let wide = battery.pulse_mps * flight_s * battery.spread_rad / (battery.pulse_radius_m + threat.radius_m).max(1e-3);
            let meets = fire_s + flight_s < threat.at_s && draw(flown.len() as i64) * wide * wide < 1.0;
            flown.push(Pulse { fire_s, meet_s: fire_s + flight_s, meets });
        }
        let down = flown.iter().filter(|p| p.meets).count() >= need;
        self.flown = flown;
        down
    }

    // The first free cycle from `from_s` in which any of `batteries` can fire at the round: the battery, the cycle, when it starts
    // and how far the round is then.
    fn earliest<'a>(&self, batteries: &'a [Battery], threat: &Threat, speed: f64, from_s: f64) -> Option<(&'a Battery, i64, f64, f64)> {
        let mut best: Option<(&Battery, i64, f64, f64)> = None;
        for b in batteries {
            let mount = &b.mount;
            let Some(book) = self.books.get(mount) else {
                continue;
            };
            let mut after = from_s;
            while let Some(cycle) = book.free_from(after) {
                let at = cycle as f64 * b.cycle_s;
                if at >= threat.at_s || best.is_some_and(|(_, _, first, _)| at >= first) {
                    break;
                }
                let step = (((threat.at_s - at) * speed / threat.step_m.max(1e-6)) as usize).min(WATCH_STEPS - 1);
                if !b.away_m[step].is_nan() {
                    best = Some((b, cycle, at, b.away_m[step]));
                    break;
                }
                after = at + 0.5 * b.cycle_s; // it cannot fire at it there: its next free cycle
            }
        }
        best
    }
}

#[cfg(test)]
mod tests;
