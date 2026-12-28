//! What ends for a mount: a burst it cannot carry on, and its place in the rows when its ship leaves.

use super::{Missile, Mount, NO_MOUNT, Owner};

/// A burst its gun cannot carry on ends there and recharges from its start (Q76): its target lost, or its next shot held a
/// whole spacing past due (the target out of its arc or its line).
pub fn end_stalled_burst(m: &mut Mount, now_s: f64) {
    if m.burst_fired == 0 {
        return;
    }
    if m.target != 0 && now_s <= m.ready_at + m.spec.burst_spacing_s + 1e-6 {
        return;
    }
    m.burst_fired = 0;
    let next = m.burst_started_s + m.spec.cycle_s;
    m.ready_at = m.ready_at.max(now_s + (next - now_s).max(0.0) / m.rate.max(1e-6));
}

/// Ship `body` leaves: its mounts and its owner go, the rest keep their order. Its missiles in flight fly on, guided as before,
/// naming no mount (`NO_MOUNT`); every other missile keeps naming its own mount.
pub fn remove_owner(
    mounts: &mut Vec<Mount>,
    owners: &mut Vec<Owner>,
    owner_of: &mut Vec<u32>,
    missiles: &mut [Missile],
    body: i64,
) {
    let Some(o) = owners.iter().position(|w| w.body == body) else {
        return;
    };
    for missile in missiles.iter_mut() {
        let k = missile.mount as usize;
        if k >= mounts.len() {
            continue;
        }
        missile.mount = if mounts[k].owner == body {
            NO_MOUNT
        } else {
            (k - mounts[..k].iter().filter(|m| m.owner == body).count()) as u32
        };
    }
    mounts.retain(|m| m.owner != body);
    owners.remove(o);
    owner_of.clear();
    owner_of.extend(mounts.iter().map(|m| owners.iter().position(|w| w.body == m.owner).unwrap_or(0) as u32));
}
