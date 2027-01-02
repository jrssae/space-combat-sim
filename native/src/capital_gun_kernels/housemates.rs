//! Two guns in one housing that turns (the Omega's forward houses: heavy plasma and pulse guns). The housing is the leading gun's: it is laid
//! on what that one holds, and with nothing for it to fire at on what the other holds. The other takes the leader's target while it has one,
//! and fires only once the housing points near enough to its own line, as the two lead a target a little differently.
//! Engine-free (test_sim_core reads this file).

use super::arcs::between;
use super::Mount;

/// How far off the housing's barrels the other gun's line may lie for it to fire, rad.
const ALONG_RAD: f64 = 0.14;

/// Mount `i`'s part of a housing it shares (`Arc::mate`), before its tick; nothing for a gun in a housing of its own.
pub(super) fn share(mounts: &mut [Mount], i: usize) {
    let Some((mate, leads)) = mounts[i].arc.and_then(|a| a.mate) else {
        return;
    };
    let Some(other) = mounts.get(mate) else {
        return;
    };
    let held = if other.works && other.rate > 0.0 { other.target } else { 0 };
    let (pose, aim_local) = ((other.azimuth, other.elevation), other.aim_local);
    let m = &mut mounts[i];
    let idle = m.target == 0 || !m.works;
    let apart = between((m.azimuth, m.elevation), pose) > ALONG_RAD;
    if let Some(arc) = m.arc.as_mut() {
        arc.want = (leads && idle && held != 0).then_some(pose);
        arc.waits = !leads && apart;
    }
    if !leads && held != 0 {
        (m.target, m.aim_local, m.pick_wait) = (held, aim_local, 1);
    }
}
