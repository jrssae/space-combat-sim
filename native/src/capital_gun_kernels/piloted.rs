//! Capital guns and launchers on their pilot's trigger (`on_trigger`): they fire when it is held, whatever is ahead, a friend too. A gun locked
//! ahead crosses its shots as far ahead as the selected target will be away when they arrive, or fires parallel with none; one with a small swing, or on a hinge, leads
//! that target within it; a gun that turns lays itself on the target, or the part picked there, while the shot's way lies inside its cone, and
//! fires straight ahead otherwise; a launcher's round is guided at a selected enemy wherever it lies, or flies ahead (`launchers`). At a hostile
//! stealthy ship without a lock the pilot shoots by eye: no barrel is laid on it.

use godot::builtin::{Basis, Vector3};

use super::{Aimed, Flown, GunWorld, Mount, Owner, Rows, Shot, aim_point, hostile, launchers::launch_piloted, target_velocity};
use crate::on_trigger::OnTrigger;
use crate::stealth;
use crate::turret_kernels as tk;
use crate::v3::{cross, dot, normalized, sub, xform};

impl Mount {
    /// Whether it is a gun that turns onto what its pilot has selected, by itself: not one locked ahead, on a hinge, or a launcher.
    pub fn aims_on_trigger(&self) -> bool {
        self.trigger.is_some() && !self.fixed && !self.spec.launcher && self.crossing.is_none()
    }
}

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
    m.aim_local = if m.aims_on_trigger() { Vector3::new(t.part[0], t.part[1], t.part[2]) } else { Vector3::ZERO };
    if m.spec.launcher {
        if t.held {
            launch_piloted(m, i, owner, world, r, basis, pivot, selected, now_s, shots);
        }
        return;
    }
    let selected = selected.filter(|&j| stealth::locks(rows, r, j) || !hostile(world, r, j));
    let axis = laid(m, world, r, basis, pivot, selected, dt);
    let range_m = m.crossing.and_then(|c| {
        let aimed = selected.filter(|&j| ahead(rows, r, j)).map(|j| Aimed {
            body: t.target,
            to: sub(rows.positions[j], rows.positions[r]),
            velocity: sub(target_velocity(world, j), rows.velocities[r]),
        });
        let flown = Flown { speed_mps: m.spec.speed_mps, lifetime_s: m.spec.lifetime_s, from_m: -f64::from(m.tip().z) };
        m.pilots.step(c.nearest_m, aimed, Some(flown), dt)
    });
    // A burst once begun fires out, the trigger held or not.
    if !(t.held || m.burst_fired > 0) || now_s + 1e-6 < m.ready_at {
        return;
    }
    let barrels = m.volley();
    m.fired(now_s);
    for barrel in barrels {
        let (start, velocity) = match &m.crossing {
            Some(c) => m.crossing_bolt(c, rows, r, range_m, barrel, Some(tick)),
            None if m.hinged() => {
                let way = tk::spread(axis, m.spec.spread_rad, m.lane_of(barrel), tick);
                let start = m.battery.muzzle_at(&frame_of(m, basis, pivot), m.azimuth, m.elevation, barrel);
                (start, tk::shot(pivot, axis, way, m.barrel_m, rows.velocities[r], m.spec.speed_mps).1)
            }
            None => tk::shot(pivot, axis, tk::spread(axis, m.spec.spread_rad, m.lane_of(barrel), tick), m.barrel_m, rows.velocities[r], m.spec.speed_mps),
        };
        shots.push(Shot { mount: i as u32, start, velocity, target: m.target });
    }
}

// Whether row `j` lies ahead of ship row `r`: lines cross only on what is in front.
fn ahead(rows: &Rows, r: usize, j: usize) -> bool {
    let bow = xform(&rows.bases[r], Vector3::new(0.0, 0.0, -1.0));
    dot(sub(rows.positions[j], rows.positions[r]), bow) > 0.0
}

// The way the barrel points this tick (World, unit): laid on the selected target's lead within its swing, else at rest ahead. A gun
// that turns rests ahead too while that lead is outside its cone; one with a small swing stays at the edge of it.
fn laid<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    selected: Option<usize>,
    dt: f64,
) -> Vector3 {
    let frame = frame_of(m, basis, pivot);
    let target = selected.filter(|&j| m.crossing.is_none() && ahead(world.rows, r, j));
    if m.hinged() {
        let at = target.map(|j| (aim_point(world.rows, j, m.aim_local), target_velocity(world, j)));
        return m.lay_hinge(&frame, world.rows.velocities[r], at, dt);
    }
    if let Some(t) = m.trigger.as_mut() {
        t.bears = false;
    }
    let Some(j) = target else {
        m.elevation = std::f64::consts::FRAC_PI_2;
        return frame.up;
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
    if m.aims_on_trigger() {
        if !a.in_arc {
            m.elevation = std::f64::consts::FRAC_PI_2;
            return frame.up;
        }
        if let Some(t) = m.trigger.as_mut() {
            t.bears = true;
        }
    }
    m.azimuth = a.azimuth;
    m.elevation = a.elevation;
    a.axis
}

// Where mount `m` stands in World: its pivot, its axis and azimuth 0.
fn frame_of(m: &Mount, basis: &Basis, pivot: Vector3) -> tk::Frame {
    tk::Frame {
        pivot,
        up: normalized(xform(basis, m.axis)),
        forward: normalized(xform(basis, m.zero)),
        side: normalized(xform(basis, cross(m.axis, m.zero))),
    }
}
