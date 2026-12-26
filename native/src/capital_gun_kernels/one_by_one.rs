//! Launchers that fire one after the other: a round of one keeps every other such launcher of its ship back for a while, so a ship
//! with many of them never lets go a salvo. On the pilot's trigger one press is one round.

use super::{Mount, Shot};

/// Launcher `i` let a round go at `at_s`: the other launchers of its ship that take turns wait their `apart_s`, and the press that fired
/// it is spent for all of them. Nothing for a mount that takes no turns.
pub fn take_turns(mounts: &mut [Mount], i: usize, at_s: f64) {
    let (owner, apart_s) = (mounts[i].owner, mounts[i].apart_s);
    if apart_s <= 0.0 {
        return;
    }
    let next = at_s + apart_s / mounts[i].rate;
    for m in mounts.iter_mut().filter(|m| m.owner == owner && m.apart_s > 0.0) {
        m.ready_at = m.ready_at.max(next);
        if let Some(t) = m.trigger.as_mut() {
            t.spent = t.held;
        }
    }
}

/// After mount `i`'s own tick at `now_s`: its turn is taken if the last of the tick's `shots` is its.
pub(super) fn note(mounts: &mut [Mount], i: usize, shots: &[Shot], now_s: f64) {
    if shots.last().is_some_and(|s| s.mount as usize == i) {
        take_turns(mounts, i, now_s);
    }
}
