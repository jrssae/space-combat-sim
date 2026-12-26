// The hulls that lay mines in battle (M10-T15, Q20): a layer is a mount on a ship that drops mines for what it
// perceives as an enemy. Every mine is dropped: it leaves the ship slowly along its mount's forward, astern, and lies there. The
// Vorchan drops guided mines while a hostile is on its tail; the G'Quan drops energy mines before a warship that chases it, or
// whose way leads past the mine. Engine-free (`test_sim_core` reads this file); the decision is a pure function of the rows and the
// layer's own state, so every thread count lays the same mines.
// Hostility here is what the ship PERCEIVES (a disguise fools it, Q55), unlike the mines' own triggers, which read true factions.
#![allow(clippy::too_many_arguments)]

use godot::builtin::Vector3;

use crate::capital_gun_kernels::is_capital;
use crate::mine_kernels::{self as mk, KINDS, Mines, Spec};
use crate::on_trigger::OnTrigger;
use crate::rows::{FLAG_DISABLED, FLAG_HULL_ACTIVE, FLAG_TIER, Rows};
use crate::v3::{add, col_a, dot, length, normalized, scale, sub, xform};

/// A target is looked for this often at most, s: a mount with nothing to shoot at does not search every tick.
pub const SEARCH_EVERY_S: f64 = 0.5;
/// Mines of one drop sit this far apart, m, and leave the ship this much slower each, m/s.
const DROP_SPACING_M: f32 = 25.0;
const DROP_STAGGER_MPS: f32 = 1.5;

/// One mount that lays mines: where it sits on its ship, the way a mine leaves, and its numbers.
#[derive(Clone, Debug)]
pub struct Layer {
    pub owner: i64,
    pub local: Vector3,
    pub forward: Vector3,
    pub kind: u8,
    /// False once its section is lost or the ship is disabled by the caller.
    pub works: bool,
    pub range_min_m: f64,
    pub range_m: f64,
    pub cycle_s: f64,
    /// Mines a drop lays.
    pub count: u32,
    /// Mines of this kind this ship may have in play at once.
    pub max_in_play: u32,
    /// The cone a target must lie in about `forward`, as the cosine of its half angle.
    pub cone_cos: f64,
    /// Its mines are for warships, dropped before one that comes near the mine within this long, s; 0: for any hostile astern.
    pub path_s: f64,
    /// The speed a dropped mine leaves the ship at, along `forward`, m/s.
    pub drop_mps: f64,
    /// How far in front of the mount the mine appears, m (clear of its own hull).
    pub clearance_m: f64,
    /// What its mines' blast damage is multiplied by (a hull whose mines hit harder than their kind's; 1 for the others).
    pub blast_scale: f64,
    /// On its pilot's trigger (`on_trigger`): it lays while that is held, with nobody astern too. None: by itself.
    pub trigger: Option<OnTrigger>,
    pub next_at: f64,
    pub search_at: f64,
}

/// One mine a layer lays this tick, positions in the World frame and velocities against the anchor's rest.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lay {
    pub layer: u32,
    pub kind: u8,
    pub owner: i64,
    pub faction_ix: u32,
    pub from: Vector3,
    pub vel: Vector3,
}

/// What the decision reads of the world.
pub struct View<'a> {
    pub rows: &'a Rows,
    pub hull_rows: &'a [u32],
    /// Each layer's owner's row (-1: gone from the rows).
    pub owner_rows: &'a [i32],
    pub hostile: &'a [bool],
    pub factions: usize,
    pub frame_velocity: Vector3,
    pub now_s: f64,
}

fn hostile(v: &View, a: u32, b: u32) -> bool {
    let (a, b) = (a as usize, b as usize);
    a < v.factions && b < v.factions && v.hostile[a * v.factions + b]
}

/// Whether row `j` is a ship that can lay: a hull in play, with its brain and power.
fn can_lay(rows: &Rows, j: usize) -> bool {
    let f = rows.flags[j];
    f & FLAG_HULL_ACTIVE != 0 && f & FLAG_TIER == 0 && f & FLAG_DISABLED == 0
}

/// The mines the layers lay this tick, appended to `out` in layer order. A layer that lays sets its next time; one that finds
/// nothing looks again after `SEARCH_EVERY_S`.
pub fn decide(layers: &mut [Layer], mines: &Mines, specs: &[Spec; KINDS], v: &View, out: &mut Vec<Lay>) {
    for (k, layer) in layers.iter_mut().enumerate() {
        let Some(row) = usize::try_from(v.owner_rows.get(k).copied().unwrap_or(-1)).ok() else {
            continue;
        };
        if !layer.works || !can_lay(v.rows, row) || v.now_s < layer.next_at || v.now_s < layer.search_at {
            continue;
        }
        if layer.trigger.is_some_and(|t| !t.held) {
            continue;
        }
        let spec = &specs[layer.kind as usize];
        let basis = &v.rows.bases[row];
        let axis = normalized(xform(basis, layer.forward));
        let from = add(add(v.rows.positions[row], xform(basis, layer.local)), scale(axis, layer.clearance_m as f32));
        let observer = v.rows.faction_ix[row];
        let rest = add(v.rows.velocities[row], v.frame_velocity);
        let before = out.len();
        drop_mines(layer, k as u32, spec, v, row, from, axis, observer, rest, mines, out);
        // A mount that laid waits out its cycle; one that found nothing looks again soon.
        if out.len() > before {
            layer.next_at = v.now_s + layer.cycle_s;
        } else {
            layer.search_at = v.now_s + SEARCH_EVERY_S;
        }
    }
}

// A mount's drop: while a pilot's trigger or something its ship perceives calls for it, up to `count` mines leave in a row, never
// past the ship's `max_in_play` of their kind.
fn drop_mines(
    layer: &Layer,
    k: u32,
    spec: &Spec,
    v: &View,
    row: usize,
    from: Vector3,
    axis: Vector3,
    observer: u32,
    rest: Vector3,
    mines: &Mines,
    out: &mut Vec<Lay>,
) {
    let laid = (0..mines.len()).filter(|&i| mines.alive[i] && mines.kind[i] == layer.kind && mines.owner[i] == layer.owner).count();
    // What the ship's other mounts dropped this tick counts too.
    let in_play = (laid + out.iter().filter(|l| l.kind == layer.kind && l.owner == layer.owner).count()) as u32;
    if in_play >= layer.max_in_play {
        return;
    }
    let leaves = add(rest, scale(axis, layer.drop_mps as f32));
    let called = layer.trigger.is_some()
        || v.hull_rows.iter().any(|&r| {
            let j = r as usize;
            j != row && mk::can_trigger(v.rows.flags[j]) && hostile(v, observer, v.rows.seen_ix(j, observer)) && calls(layer, spec, v, j, from, axis, leaves)
        });
    if !called {
        return;
    }
    let basis = &v.rows.bases[row];
    let side = normalized(col_a(basis));
    let n = layer.count.min(layer.max_in_play - in_play);
    for m in 0..n {
        let offset = (m as f32 - 0.5 * (n as f32 - 1.0)) * DROP_SPACING_M;
        let slower = m as f32 * DROP_STAGGER_MPS;
        out.push(Lay {
            layer: k,
            kind: layer.kind,
            owner: layer.owner,
            faction_ix: v.rows.faction_ix[row],
            from: add(from, scale(side, offset)),
            vel: add(rest, scale(axis, layer.drop_mps as f32 + slower)),
        });
    }
}

// Whether the hostile hull at row `j` calls for a mine that leaves `from` at `leaves` (against the anchor's rest): any hull in range in
// the cone astern, or, for mines meant for warships (`path_s`), a warship that will come by once the mine is live, and is astern now or
// passes within the mine's trigger before `path_s` is over.
fn calls(layer: &Layer, spec: &Spec, v: &View, j: usize, from: Vector3, axis: Vector3, leaves: Vector3) -> bool {
    let to = sub(v.rows.positions[j], from);
    let away_m = f64::from(length(to));
    if away_m < layer.range_min_m || away_m > layer.range_m {
        return false;
    }
    let astern = in_cone(layer, from, axis, v.rows.positions[j]);
    if layer.path_s <= 0.0 {
        return astern;
    }
    if !is_capital(v.rows, j) {
        return false;
    }
    let moves = sub(add(v.rows.velocities[j], v.frame_velocity), leaves);
    let closing = -f64::from(dot(to, moves));
    if closing <= 0.0 {
        return false;
    }
    let nearest_s = closing / f64::from(dot(moves, moves));
    let live_s = spec.arm_s.max(spec.clear_m / layer.drop_mps.max(1.0)); // its ship has to be clear of it too
    let passes_m = f64::from(length(add(to, scale(moves, nearest_s as f32)))) - v.rows.radii[j];
    nearest_s >= live_s && (astern || (nearest_s <= layer.path_s && passes_m <= spec.trigger_m))
}

fn in_cone(layer: &Layer, from: Vector3, axis: Vector3, at: Vector3) -> bool {
    let to = normalized(sub(at, from));
    f64::from(dot(to, axis)) >= layer.cone_cos
}

#[cfg(test)]
mod tests;
