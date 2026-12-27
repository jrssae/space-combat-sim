//! A station as a target: kilometers of hull that neither moves nor turns away. Whoever attacks one fights the point it aims at
//! there, not a middle deep inside the hull. That point is the outer end of the part whose loss ends the fight, when the station
//! names one: its attackers fly round to it. Else it is the skin nearest the attacker; once the station's guns have hit it, one of
//! the guns that hold it as their target, until that gun is out or hidden behind the station's own hull.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::Vector3;

use crate::rows::Rows;
use crate::surface::{into_body, nearest, nearest_skin, sweep};
use crate::turret_kernels::{AimPoint, Memory};
use crate::v3::{add, dist_sq, distance, dot, length, normalized, scale, sub, xform};

/// `BodyKind`'s ships and capitals: they fly, a station does not.
const KIND_CAPITAL: u8 = 1;
/// A gun shows while the station's own hull is met no further than this before it, m: its plinth and the deck round it.
const GUN_SHOWS_M: f64 = 60.0;
/// The point on the skin is kept until another lies this much nearer, m, so a drifting ship does not wander over the hull.
const KEEP_M: f64 = 300.0;

/// Whether row `j` is a station's own hull (not a turning section, which goes by its station's name).
pub fn is_station(rows: &Rows, j: usize) -> bool {
    rows.kinds.get(j).is_some_and(|&kind| kind > KIND_CAPITAL) && !rows.rigid[j] && !rows.is_static[j] && rows.surface(j).is_some_and(|s| s.named_by == 0)
}

/// How much nearer than the point aimed at row `j`'s hull may begin, m: its radius for a ship, nothing for a station, whose skin
/// is what is aimed at.
pub fn span_m(rows: &Rows, j: usize) -> f64 {
    if is_station(rows, j) { 0.0 } else { rows.radii[j] }
}

/// Where row `j` stands for a ship that attacks it (World): `aim` (its frame) on a station, a ship's own place.
pub fn place(rows: &Rows, j: usize, aim: Option<Vector3>) -> Vector3 {
    match aim.filter(|_| is_station(rows, j)) {
        Some(local) => add(rows.positions[j], xform(&rows.bases[j], local)),
        None => rows.positions[j],
    }
}

/// Whether row `j` is the station a ship is sent at by `order` (a body), with a point `aim` to hit there: its weapons fire at no
/// other, so a ship that merely flies by a station leaves it alone.
pub fn sent_at(rows: &Rows, j: usize, order: i64, aim: Option<Vector3>) -> bool {
    order != 0 && order == rows.body_ids[j] && aim.is_some() && is_station(rows, j)
}

/// The point of row `j`'s skin nearest World point `from`, in its frame, and how far off it is; none without a surface. It lies on
/// the hull itself: the corner of the box round a slanted piece can stand so far off it that every shot at it goes by.
pub fn skin(rows: &Rows, j: usize, from: Vector3) -> Option<(Vector3, f64)> {
    let (d, q) = nearest_skin(rows.surface(j)?, into_body(&rows.bases[j], rows.positions[j], from))?;
    Some((Vector3::new(q[0] as f32, q[1] as f32, q[2] as f32), d))
}

/// The outer end of the vital part of row `j`'s hull, on its skin (its frame): where a line from outside, parallel to the one from
/// the hull's middle through that part's, meets the hull. The line goes through the part's middle, or through the skin nearest it
/// when that misses the hull (a part's box is wider than its hull). None for a hull that names no such part.
pub fn vital(rows: &Rows, j: usize) -> Option<Vector3> {
    let surface = rows.surface(j)?;
    let middle = surface.vital?;
    let out = scale(normalized(middle), (2.0 * surface.reach) as f32);
    let wide = |p: Vector3| [f64::from(p.x), f64::from(p.y), f64::from(p.z)];
    let end = |through: Vector3| {
        let far = add(through, out);
        let (t, _) = sweep(surface, wide(far), wide(through), 0.0)?;
        Some(add(far, scale(out, -t as f32)))
    };
    end(middle).or_else(|| {
        let (_, q, _) = nearest(surface, wide(middle))?;
        let near = Vector3::new(q[0] as f32, q[1] as f32, q[2] as f32);
        Some(end(near).unwrap_or(near))
    })
}

/// Where a ship at `from` that fights from `stand_m` off comes round to before it fights the vital part of row `j`'s hull: straight out
/// from that part's outer end (World). None for a hull without one, and once the ship lies out before it, within `off_rad` and no
/// nearer than `near_m`.
pub fn front(rows: &Rows, j: usize, from: Vector3, stand_m: f64, near_m: f64, off_rad: f64) -> Option<Vector3> {
    let end = add(rows.positions[j], xform(&rows.bases[j], vital(rows, j)?));
    let out = normalized(xform(&rows.bases[j], rows.surface(j)?.vital?));
    let way = sub(from, end);
    let there = f64::from(dot(normalized(way), out)) >= libm::cos(off_rad) && f64::from(length(way)) >= near_m;
    (!there).then(|| add(end, scale(out, stand_m as f32)))
}

/// Where the ship `me` at `from` aims on the station of row `j` (its frame): its `vital` part; without one, with `hit` (the station's guns hit it lately) one of
/// its working `guns` that holds the ship as its target, else the skin nearest the ship. `was`, what it aimed at before, is kept
/// while it serves.
pub fn aim(rows: &Rows, j: usize, from: Vector3, me: i64, was: Option<Vector3>, hit: bool, guns: &[AimPoint]) -> Option<Vector3> {
    if let Some(at) = vital(rows, j) {
        return Some(at);
    }
    let of_it = || guns.iter().filter(|g| hit && g.body == rows.body_ids[j]);
    if let Some(at) = was.filter(|&at| of_it().any(|g| g.local == at) && shows(rows, j, from, at)) {
        return Some(at);
    }
    let off = |local: Vector3| dist_sq(place(rows, j, Some(local)), from);
    let gun = of_it()
        .filter(|g| g.target == me && shows(rows, j, from, g.local))
        .min_by(|a, b| off(a.local).total_cmp(&off(b.local)).then(a.slot.cmp(&b.slot)));
    if let Some(gun) = gun {
        return Some(gun.local);
    }
    let (near, d) = skin(rows, j, from)?;
    let kept = was.filter(|&at| f64::from(distance(place(rows, j, Some(at)), from)) <= d + KEEP_M);
    Some(kept.unwrap_or(near))
}

/// Who was hit by whom lately, as (victim, attacker) bodies.
pub fn hits_at(memory: &Memory, now_s: f64) -> impl Iterator<Item = (i64, i64)> + '_ {
    (0..memory.len()).filter(move |&k| memory.until_s[k] >= now_s).map(|k| (memory.victim[k], memory.attacker[k]))
}

// Whether the gun at `local` on the station of row `j` shows from World point `from`, none of the station's hull in between.
fn shows(rows: &Rows, j: usize, from: Vector3, local: Vector3) -> bool {
    let Some(surface) = rows.surface(j) else {
        return true;
    };
    let to = [f64::from(local.x), f64::from(local.y), f64::from(local.z)];
    let range_m = f64::from(distance(place(rows, j, Some(local)), from));
    sweep(surface, into_body(&rows.bases[j], rows.positions[j], from), to, 0.0).is_none_or(|(t, _)| (1.0 - t) * range_m <= GUN_SHOWS_M)
}

/// Where a line of `reach_m` from `from` along unit `dir` (World) meets the hull of the station on row `j`: the place, or none.
pub fn line_meets(rows: &Rows, j: usize, from: Vector3, dir: Vector3, reach_m: f64) -> Option<Vector3> {
    let to = add(from, scale(dir, reach_m as f32));
    let (basis, origin) = (&rows.bases[j], rows.positions[j]);
    let (t, _) = sweep(rows.surface(j)?, into_body(basis, origin, from), into_body(basis, origin, to), 0.0)?;
    Some(add(from, scale(dir, (t * reach_m) as f32)))
}

#[cfg(test)]
mod tests;
