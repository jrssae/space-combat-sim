//! Long thin things in a pilot's way, as a jumpgate's arms. Avoidance takes a big box by its skin and brakes in front of its flat side; from
//! afar a pilot goes round a bar as it does round a rock, at the place where its way comes nearest to it.
use godot::builtin::Vector3;

use super::pilot::{Avoided, MARGIN_M, Ship, avoid, early_s, stops_and_sides, threat};
use crate::rows::{Rows, SurfaceVolume};
use crate::v3::{add, dot, length, scale, sub, xform};

fn wide(v: [f64; 3]) -> Vector3 {
    Vector3::new(v[0] as f32, v[1] as f32, v[2] as f32)
}

/// The wish turned aside for every volume of the rows `near`, each a bar along its longest side: round it while the ship is off it, then
/// along its skin as with any big hull (`avoid`).
pub fn avoid_bars(rows: &Rows, ship: &Ship, near: &[i32], v_des: Vector3) -> Avoided {
    let (mut wish, mut hurry) = (v_des, false);
    let (a_stop, a_side, urgent_s) = stops_and_sides(ship);
    for j in near.iter().map(|&r| r as usize) {
        let Some(surface) = rows.surface(j) else {
            continue;
        };
        for bar in &surface.volumes {
            let Some((at, radius)) = meets(rows, j, bar, ship, v_des) else {
                continue;
            };
            if f64::from(length(sub(ship.position, at))) < ship.radius + radius + MARGIN_M {
                continue;
            }
            // Its skin makes the ship brake once it falls at it (`avoid`), so it has to be flying round before that.
            let brakes_s = urgent_s + f64::from(length(sub(ship.velocity, rows.moves_at(j)))) / a_stop;
            let ahead_s = brakes_s + early_s(ship.radius + radius + MARGIN_M, a_side);
            if let Some((push, soon)) = threat(ship, at, rows.moves_at(j), radius, ahead_s, v_des, a_stop, urgent_s) {
                wish = add(wish, push);
                hurry |= soon;
            }
        }
    }
    let kept = avoid(rows, ship, near, &[], 0, wish);
    Avoided { urgent: kept.urgent || hurry, ..kept }
}

// Where the way `v_des` of the ship comes nearest to `bar` of row `j`: the place on the bar's near face, and how far the bar reaches
// from there toward that way, m; none for a ship that goes nowhere.
fn meets(rows: &Rows, j: usize, bar: &SurfaceVolume, ship: &Ship, v_des: Vector3) -> Option<(Vector3, f64)> {
    let w = sub(v_des, rows.moves_at(j));
    let speed_sq = f64::from(dot(w, w));
    if speed_sq < 1.0 {
        return None;
    }
    let long = (0..3).fold(0, |most, k| if bar.half[k] > bar.half[most] { k } else { most });
    let axes = bar.axes.map(|a| xform(&rows.bases[j], wide(a)));
    let middle = add(rows.positions[j], xform(&rows.bases[j], wide(bar.centre)));
    let (from, along) = (sub(ship.position, middle), axes[long]);
    let (b, d, e) = (f64::from(dot(w, along)), f64::from(dot(w, from)), f64::from(dot(along, from)));
    let across = speed_sq - b * b;
    // Along the bar every place is as near: then it is the one beside the ship.
    let nearest = if across > 1e-3 * speed_sq { (speed_sq * e - b * d) / across } else { e };
    let nearest = nearest.clamp(-bar.half[long], bar.half[long]);
    let passes_s = (b * nearest - d) / speed_sq;
    let nearest = if passes_s > 0.0 { nearest } else { e.clamp(-bar.half[long], bar.half[long]) };
    let at = add(middle, scale(along, nearest as f32));
    let miss = add(sub(ship.position, at), scale(w, passes_s.max(0.0) as f32));
    let miss_m = f64::from(length(miss));
    let sides = (0..3).filter(|&k| k != long);
    // Bound for its very middle it goes to any side: as far as a corner lies.
    let reach = if miss_m > 0.1 {
        sides.map(|k| f64::from(dot(miss, axes[k])).abs() / miss_m * bar.half[k]).sum()
    } else {
        sides.map(|k| bar.half[k] * bar.half[k]).sum::<f64>().sqrt()
    };
    // It has to be aside by the bar's near face, not only by its middle.
    let deep = (0..3).filter(|&k| k != long).map(|k| f64::from(dot(w, axes[k])).abs() * bar.half[k]).sum::<f64>() / speed_sq;
    Some((sub(at, scale(w, deep as f32)), reach))
}

#[cfg(test)]
mod tests;
