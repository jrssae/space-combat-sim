//! Guns that take turns (`Mount::takes_turns`): a ship's guns so marked fire one after the other, spread evenly over one gun's cycle,
//! so with n of them that work one shot leaves every cycle / n and each keeps its own rate. Linked by the ship's pilot, they fire all
//! together instead, once every one of them is ready. The turn is open to whichever is ready, the one that has waited longest first:
//! a gun with nothing to fire at holds nobody up. A ship's mounts stand together in the list.

use super::{Mount, Owner, Shot};

/// A ship's turn: whether its pilot has its guns linked, and when the last shot of them left (none yet).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Turn {
    pub linked: bool,
    pub last_at: Option<f64>,
}

/// Sets when each gun that takes turns may next fire by its ship's turn (`Mount::turn_at`), from the guns of its ship that work now.
pub fn gate(mounts: &mut [Mount], owners: &[Owner], owner_of: &[u32]) {
    let mut at = 0;
    for ship in mounts.chunk_by_mut(|a, b| a.owner == b.owner) {
        let o = owner_of[at] as usize;
        at += ship.len();
        if let Some(owner) = owners.get(o) {
            gate_ship(ship, owner.turn);
        }
    }
}

fn gate_ship(ship: &mut [Mount], turn: Turn) {
    let in_turn = |m: &&Mount| m.takes_turns && m.works && m.rate > 0.0;
    let count = ship.iter().filter(in_turn).count();
    if count == 0 {
        return;
    }
    let all_ready = ship.iter().filter(in_turn).map(|m| m.ready_at).fold(f64::NEG_INFINITY, f64::max);
    for m in ship.iter_mut().filter(|m| m.takes_turns && m.works && m.rate > 0.0) {
        m.turn_at = if turn.linked {
            all_ready
        } else {
            turn.last_at.map_or(f64::NEG_INFINITY, |t| t + m.spec.cycle_s / m.rate / count as f64)
        };
    }
}

/// The order the mounts are stepped in: as they stand, but each ship's guns that take turns by how long they have waited.
pub fn order(mounts: &[Mount], out: &mut Vec<usize>) {
    out.clear();
    out.extend(0..mounts.len());
    let mut at = 0;
    for ship in mounts.chunk_by(|a, b| a.owner == b.owner) {
        let places: Vec<usize> = (at..at + ship.len()).filter(|&i| mounts[i].takes_turns).collect();
        at += ship.len();
        if places.len() < 2 {
            continue;
        }
        let mut waited = places.clone();
        waited.sort_by(|&a, &b| mounts[a].ready_at.total_cmp(&mounts[b].ready_at).then(a.cmp(&b)));
        for (&place, &i) in places.iter().zip(&waited) {
            out[place] = i;
        }
    }
}

/// Mount `i` of ship `owner` fired at `at_s`: its ship's turn goes on. Nothing for a gun that takes none.
pub fn fired(mounts: &mut [Mount], owner: &mut Owner, i: usize, at_s: f64) {
    if !mounts[i].takes_turns {
        return;
    }
    owner.turn.last_at = Some(at_s);
    if !owner.turn.linked {
        let body = mounts[i].owner;
        let first = (0..i).rev().take_while(|&k| mounts[k].owner == body).last().unwrap_or(i);
        let len = mounts[first..].iter().take_while(|m| m.owner == body).count();
        gate_ship(&mut mounts[first..first + len], owner.turn);
    }
}

/// After mount `i`'s own tick at `now_s`: if the last of the tick's `shots` are its, its ship's turn goes on.
pub(super) fn note(mounts: &mut [Mount], owner: &mut Owner, i: usize, shots: &[Shot], now_s: f64) {
    if shots.last().is_some_and(|s| s.mount as usize == i) {
        fired(mounts, owner, i, now_s);
    }
}
