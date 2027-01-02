//! Launchers that fire one after the other: a round of one keeps every other such launcher of its ship back for a while, so a ship
//! with many of them never lets go a salvo. A launcher has one tube or more, each reloading by itself from the moment it fired, and
//! the tubes of a ship's weapon load from one magazine, which only empties. On the pilot's trigger one press is one round.

use godot::builtin::Vector3;

use super::{Mount, Owner, Shot};

/// How much longer than the others the launcher that just fired holds back, s: over a tick, so that two with loaded tubes alternate.
const AFTER_YOU_S: f64 = 0.02;

/// One launcher's tubes: when each is loaded again, when the last of them fired, and which magazine of its ship they load from.
#[derive(Clone, Debug, PartialEq)]
pub struct Tubes {
    loaded_at: Vec<f64>,
    pub fired_at: f64,
    pub magazine: usize,
    /// Where each tube's mouth lies from the launcher's place, in its ship's frame; none: they all fire from there.
    pub mouths: Vec<Vector3>,
}

impl Tubes {
    pub fn new(count: usize, magazine: usize) -> Tubes {
        Tubes { loaded_at: vec![f64::NEG_INFINITY; count.max(1)], fired_at: f64::NEG_INFINITY, magazine, mouths: Vec::new() }
    }

    /// How many are loaded at `now_s`, and how many there are.
    pub fn count(&self, now_s: f64) -> (usize, usize) {
        (self.loaded_at.iter().filter(|&&t| t <= now_s + 1e-6).count(), self.loaded_at.len())
    }

    /// When the next of them is loaded.
    pub fn next(&self) -> f64 {
        self.loaded_at.iter().copied().fold(f64::INFINITY, f64::min)
    }

    // The one loaded longest, the first of those alike: it fires next.
    fn first(&self) -> usize {
        (0..self.loaded_at.len()).min_by(|&a, &b| self.loaded_at[a].total_cmp(&self.loaded_at[b])).unwrap_or(0)
    }

    // That one fires at `at_s` and is loaded again `reload_s` later.
    fn fire(&mut self, at_s: f64, reload_s: f64) {
        self.fired_at = at_s;
        let tube = self.first();
        self.loaded_at[tube] = at_s + reload_s;
    }

    /// The mouth of the tube that fires next, from the launcher's place (ship's frame); zero without any.
    pub fn mouth(&self) -> Vector3 {
        self.mouths.get(self.first()).copied().unwrap_or(Vector3::ZERO)
    }

    /// Which of them are loaded at `now_s`, a bit each from the lowest: no more than the `at_most` that fire first.
    pub fn loaded(&self, now_s: f64, at_most: usize) -> u64 {
        let mut order: Vec<usize> = (0..self.loaded_at.len()).filter(|&k| self.loaded_at[k] <= now_s + 1e-6).collect();
        order.sort_by(|&a, &b| self.loaded_at[a].total_cmp(&self.loaded_at[b]));
        order.iter().take(at_most).fold(0, |bits, &k| bits | 1 << k)
    }
}

/// The rounds a ship carries for one weapon.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Magazine {
    pub left: u32,
    pub full: u32,
}

impl Owner {
    /// Whether mount `m` is a launcher whose magazine is empty.
    pub fn is_dry(&self, m: &Mount) -> bool {
        m.tubes.as_ref().is_some_and(|t| self.magazines.get(t.magazine).is_none_or(|g| g.left == 0))
    }

    /// Mount `m` fired `rounds` out of its magazine, if it has one.
    pub fn spend(&mut self, m: &Mount, rounds: usize) {
        let Some(magazine) = m.tubes.as_ref().and_then(|t| self.magazines.get_mut(t.magazine)) else {
            return;
        };
        let had = magazine.left;
        magazine.left = had.saturating_sub(rounds as u32);
        self.ran_dry |= had > 0 && magazine.left == 0;
    }

    /// Every magazine as full as it was built.
    pub fn refill(&mut self) {
        for magazine in &mut self.magazines {
            magazine.left = magazine.full;
        }
    }
}

impl Mount {
    /// A launcher with tubes fires at `at_s`: when it may fire again. False for a mount without any.
    pub fn fire_tube(&mut self, at_s: f64) -> bool {
        let Some(tubes) = self.tubes.as_mut() else {
            return false;
        };
        tubes.fire(at_s, self.spec.cycle_s / self.rate);
        self.ready_at = tubes.next().max(at_s + (self.apart_s + AFTER_YOU_S) / self.rate);
        true
    }

    /// Whether the pilot's trigger asks this launcher for a round now. Each press counts, one that comes during the pause between two
    /// rounds too; one that finds no tube loaded lasts for as long as it is held.
    pub(super) fn asked(&mut self, now_s: f64) -> bool {
        let loaded = self.tubes.as_ref().map_or(self.ready_at - self.apart_s / self.rate, Tubes::next) <= now_s + 1e-6;
        let takes_turns = self.apart_s > 0.0;
        self.trigger.as_mut().is_some_and(|t| {
            if !t.held && !loaded {
                t.presses = 0;
            }
            if takes_turns { t.presses > 0 } else { t.held }
        })
    }

    /// It cannot fire: it holds no target, begins no burst and forgets the presses it had.
    pub(super) fn rest(&mut self) {
        self.target = 0;
        self.burst_fired = 0;
        self.burst = Default::default();
        if let Some(t) = self.trigger.as_mut() {
            t.presses = 0;
        }
    }

    /// Ready at once, every tube loaded.
    pub fn load(&mut self) {
        self.ready_at = f64::NEG_INFINITY;
        if let Some(tubes) = self.tubes.as_mut() {
            tubes.loaded_at.fill(f64::NEG_INFINITY);
        }
    }
}

/// Launcher `i` let a round go at `at_s`: the other launchers of its ship that take turns wait their `apart_s`, and the press that fired
/// it is answered for all of them. Nothing for a mount that takes no turns.
pub fn take_turns(mounts: &mut [Mount], i: usize, at_s: f64) {
    let (owner, apart_s) = (mounts[i].owner, mounts[i].apart_s);
    if apart_s <= 0.0 {
        return;
    }
    let next = at_s + apart_s / mounts[i].rate;
    for m in mounts.iter_mut().filter(|m| m.owner == owner && m.apart_s > 0.0) {
        m.ready_at = m.ready_at.max(next);
        if let Some(t) = m.trigger.as_mut() {
            t.presses = t.presses.saturating_sub(1);
        }
    }
}

/// After mount `i`'s own tick at `now_s`: if the last of the tick's `shots` are its, its `owner` has as many rounds less and its turn is taken.
pub(super) fn note(mounts: &mut [Mount], owner: &mut Owner, i: usize, shots: &[Shot], now_s: f64) {
    let fired = shots.iter().rev().take_while(|s| s.mount as usize == i).count();
    if fired > 0 {
        owner.spend(&mounts[i], fired);
        take_turns(mounts, i, now_s);
    }
}
