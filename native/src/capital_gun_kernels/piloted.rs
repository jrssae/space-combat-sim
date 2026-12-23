//! Capital guns and launchers on their pilot's trigger (`on_trigger`): they fire when it is held, whatever is ahead. A gun locked
//! ahead crosses its shots at the selected target's range, or fires parallel with none; one with a small swing leads that target
//! within it; a launcher needs a selected enemy in its arc and range.

use godot::builtin::{Basis, Vector3};

use super::{GunWorld, Mount, Owner, Shot, aim_point, bears, crossing_range, launch, target_velocity};
use crate::on_trigger::OnTrigger;
use crate::turret_kernels as tk;
use crate::v3::{add, cross, dot, normalized, scale, sub, xform};

/// The tick of mount `m` (index `i`) on ship row `r` as its pilot holds it: `t`.
#[allow(clippy::too_many_arguments)]
pub(super) fn step<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    t: OnTrigger,
    i: usize,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    now_s: f64,
    dt: f64,
    tick: i64,
    shots: &mut Vec<Shot>,
) {
    let rows = world.rows;
    let selected = (t.target != 0 && !owner.bodies.contains(&t.target)).then(|| (world.row_of)(t.target)).flatten();
    m.target = if selected.is_some() { t.target } else { 0 };
    m.aim_local = Vector3::ZERO;
    if m.spec.launcher {
        if let Some(j) = selected
            && t.held
            && bears(m, owner, world, r, basis, pivot, t.target, 1.0)
        {
            launch(m, i, world, r, basis, pivot, j, now_s, shots);
        }
        return;
    }
    let axis = laid(m, world, r, basis, pivot, selected, dt);
    // A burst once begun fires out, the trigger held or not.
    if !(t.held || m.burst_fired > 0) || now_s + 1e-6 < m.ready_at {
        return;
    }
    let next = tk::next_ready(
        m.spec.cycle_s,
        m.spec.burst_shots,
        m.spec.burst_spacing_s,
        &mut m.burst_fired,
        &mut m.burst_started_s,
        now_s,
    );
    m.ready_at = now_s + (next - now_s) / m.rate;
    m.shots += 1;
    let (origin, ship_velocity) = (rows.positions[r], rows.velocities[r]);
    let range_m = m.crossing.zip(selected.filter(|&j| ahead(world, r, basis, j))).map(|(c, j)| crossing_range(m, &c, world, r, j));
    for barrel in 0..m.spec.barrels.max(1) {
        let lane = m.id.wrapping_mul(8).wrapping_add(i64::from(barrel));
        let (start, velocity) = match &m.crossing {
            Some(c) => {
                let (start, way) = m.crossing_line(c, basis, origin, range_m, barrel);
                let thrown = tk::spread(way, m.spec.spread_rad, lane, tick);
                (start, add(ship_velocity, scale(thrown, m.spec.speed_mps as f32)))
            }
            None => {
                let thrown = tk::spread(axis, m.spec.spread_rad, lane, tick);
                tk::shot(pivot, axis, thrown, m.barrel_m, ship_velocity, m.spec.speed_mps)
            }
        };
        shots.push(Shot { mount: i as u32, start, velocity, target: m.target });
    }
}

// Whether row `j` lies ahead of ship row `r`: lines cross only on what is in front.
fn ahead<F: Fn(i64) -> Option<usize>>(world: &GunWorld<'_, F>, r: usize, basis: &Basis, j: usize) -> bool {
    let bow = xform(basis, Vector3::new(0.0, 0.0, -1.0));
    dot(sub(world.rows.positions[j], world.rows.positions[r]), bow) > 0.0
}

// The way the barrel points this tick (World, unit): laid on the selected target's lead within its swing, else at rest ahead.
fn laid<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    selected: Option<usize>,
    dt: f64,
) -> Vector3 {
    let up = normalized(xform(basis, m.axis));
    let Some(j) = selected.filter(|&j| m.crossing.is_none() && ahead(world, r, basis, j)) else {
        m.elevation = std::f64::consts::FRAC_PI_2;
        return up;
    };
    let frame = tk::Frame {
        pivot,
        up,
        forward: normalized(xform(basis, m.zero)),
        side: normalized(xform(basis, cross(m.axis, m.zero))),
    };
    let a = tk::aim(
        &frame,
        world.rows.velocities[r],
        m.azimuth,
        m.elevation,
        m.min_elevation,
        &m.spec.gun(),
        aim_point(world.rows, j, m.aim_local),
        target_velocity(world, j),
        dt,
    );
    m.azimuth = a.azimuth;
    m.elevation = a.elevation;
    a.axis
}
