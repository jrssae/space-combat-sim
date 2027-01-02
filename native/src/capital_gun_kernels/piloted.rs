//! Capital guns and launchers on their pilot's trigger (`on_trigger`): they fire when it is held, whatever is ahead, a friend too, a gun of
//! bursts from its store (`charged`).
//! Every gun, one with a small swing or on a hinge too, sends its shots with no spread through the one point its ship's guns share
//! (`aim`), or parallel to the bow with no target. One whose own hull stands before the point stays parallel. But a gun that turns lays
//! itself on the target, or the part picked there, while the shot's way lies inside its cone, and fires straight ahead otherwise, with its spread. A
//! launcher's round is guided at a selected enemy wherever it lies, or flies ahead (`launchers`). At a hostile stealthy ship without a
//! lock the pilot shoots by eye: no barrel is laid on it.

use godot::builtin::{Basis, Vector3};

use super::{Aimed, Flown, GunWorld, Mount, Owner, Rows, Shot, aim_point, cross_k, launchers::launch_piloted, own_hull_blocks, target_velocity};
use crate::capital_targets::hostile;
use crate::on_trigger::OnTrigger;
use crate::stealth;
use crate::turret_kernels as tk;
use crate::v3::{add, cross, dot, normalized, scale, sub, xform, xform_inv};

/// Where the guns on each ship's trigger have their shots meet this tick (`Owner::pilots`): one point for all of them, led by their mean
/// shot. A ship's mounts stand together in the list.
pub(super) fn aim<F: Fn(i64) -> Option<usize>>(mounts: &[Mount], owners: &mut [Owner], owner_of: &[u32], world: &GunWorld<'_, F>, dt: f64) {
    for (mounts, of) in mounts.chunk_by(|a, b| a.owner == b.owner).scan(0, |at, ship| {
        let o = owner_of[*at] as usize;
        *at += ship.len();
        Some((ship, o))
    }) {
        let (mut guns, mut target) = (0.0, 0);
        let mut shot = Flown { speed_mps: 0.0, lifetime_s: 0.0, from_m: 0.0 };
        for (m, t) in mounts.iter().filter(|m| m.works && !m.spec.launcher && !m.aims_on_trigger()).filter_map(|m| m.trigger.map(|t| (m, t))) {
            guns += 1.0;
            target = t.target;
            shot.speed_mps += m.spec.speed_mps;
            shot.lifetime_s += m.spec.lifetime_s;
            shot.from_m -= f64::from(m.tip().z);
        }
        let Some(owner) = owners.get_mut(of).filter(|_| guns > 0.0) else {
            continue;
        };
        let Some(r) = usize::try_from(world.owner_rows[of]).ok() else {
            continue; // out of the rows this tick: it holds its state
        };
        let rows = world.rows;
        let aimed = selected(target, owner, world, r).filter(|&j| ahead(rows, r, j)).map(|j| Aimed {
            body: target,
            to: sub(rows.positions[j], rows.positions[r]),
            velocity: sub(target_velocity(world, j), rows.velocities[r]),
        });
        let shot = Flown { speed_mps: shot.speed_mps / guns, lifetime_s: shot.lifetime_s / guns, from_m: shot.from_m / guns };
        owner.pilots.step(aimed, Some(shot), dt);
    }
}

// The row of the body `target` its pilot has selected, if a barrel may be laid on it: never its own, nor a hostile one that hides.
fn selected<F: Fn(i64) -> Option<usize>>(target: i64, owner: &Owner, world: &GunWorld<'_, F>, r: usize) -> Option<usize> {
    let j = (target != 0 && !owner.bodies.contains(&target)).then(|| (world.row_of)(target)).flatten()?;
    (stealth::locks(world.rows, r, j) || !hostile(world.rows, world.relations, r, j)).then_some(j)
}

/// The way (ship's frame, unit) a shot of mount `m` on ship row `r` leaves its muzzle `local` (ship's frame): through the point its
/// ship's guns share, or parallel to the bow while there is none or the ship's own hull stands in that line.
pub(crate) fn way<F: Fn(i64) -> Option<usize>>(m: &Mount, owner: &Owner, world: &GunWorld<'_, F>, r: usize, local: Vector3) -> Vector3 {
    let ahead = cross_k::toward(local, None);
    let Some(point_m) = owner.pilots.crosses_m() else {
        return ahead;
    };
    let way = cross_k::toward(local, Some(point_m));
    let (basis, from) = (&world.rows.bases[r], add(world.rows.positions[r], xform(&world.rows.bases[r], local)));
    let to = add(from, scale(xform(basis, way), m.spec.reach_m() as f32));
    if own_hull_blocks(world, owner, m.body, from, to) { ahead } else { way }
}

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
    let chosen = (t.target != 0 && !owner.bodies.contains(&t.target)).then(|| (world.row_of)(t.target)).flatten();
    m.target = if chosen.is_some() { t.target } else { 0 };
    m.aim_local = if m.aims_on_trigger() { Vector3::new(t.part[0], t.part[1], t.part[2]) } else { Vector3::ZERO };
    if m.spec.launcher {
        if m.asked(now_s) {
            launch_piloted(m, i, owner, world, r, basis, pivot, chosen, now_s, shots);
        }
        return;
    }
    let frame = frame_of(m, basis, pivot);
    let own_aim = m.aims_on_trigger().then(|| {
        let target = selected(t.target, owner, world, r).filter(|&j| ahead(rows, r, j));
        laid(m, world, r, &frame, target, dt)
    });
    if own_aim.is_some() {
        // It is laid already.
    } else if m.hinged() {
        // It tilts to the point, which flies along with the ship.
        let point = owner.pilots.crosses_m().map(|p| add(rows.positions[r], xform(basis, Vector3::new(0.0, 0.0, -p as f32))));
        m.lay_hinge(&frame, rows.velocities[r], point.map(|p| (p, rows.velocities[r])), dt);
    } else {
        m.elevation = std::f64::consts::FRAC_PI_2;
    }
    if let Some(on) = m.trigger.as_mut() {
        on.presses = 0; // each is answered now or never
    }
    let barrels = m.volley();
    if m.charged() {
        // A burst once begun fires out, the trigger held or not.
        if !m.fires_from_store(t.held, t.presses > 0, now_s) {
            return;
        }
    } else if t.held && now_s + 1e-6 >= m.due_at() {
        m.fired(now_s);
    } else {
        return;
    }
    for barrel in barrels {
        if let Some(axis) = own_aim {
            let way = tk::spread(axis, m.spec.spread_rad, m.lane_of(barrel), tick);
            let muzzle = m.muzzle_apart(basis, pivot, barrel);
            let far = chosen.map_or_else(|| add(pivot, scale(axis, m.spec.range_m as f32)), |j| rows.positions[j]);
            let way = muzzle.map_or(way, |at| m.meeting(pivot, way, far, at));
            let (start, velocity) = tk::shot(pivot, axis, way, m.barrel_m, rows.velocities[r], m.spec.speed_mps);
            shots.push(Shot { mount: i as u32, start: muzzle.unwrap_or(start), velocity, target: m.target });
            continue;
        }
        let local = if m.hinged() {
            xform_inv(basis, sub(m.battery.muzzle_at(&frame, m.azimuth, m.elevation, barrel), rows.positions[r]))
        } else {
            m.crossing.unwrap_or_default().muzzle(m.tip(), barrel, m.spec.barrels)
        };
        let way = normalized(xform(basis, way(m, owner, world, r, local)));
        let velocity = add(rows.velocities[r], scale(way, m.spec.speed_mps as f32));
        shots.push(Shot { mount: i as u32, start: add(rows.positions[r], xform(basis, local)), velocity, target: m.target });
    }
}

// Whether row `j` lies ahead of ship row `r`: lines cross only on what is in front.
fn ahead(rows: &Rows, r: usize, j: usize) -> bool {
    let bow = xform(&rows.bases[r], Vector3::new(0.0, 0.0, -1.0));
    dot(sub(rows.positions[j], rows.positions[r]), bow) > 0.0
}

// The way a gun that turns by itself points this tick (World, unit): laid on the selected target's lead inside its cone, else at rest ahead.
fn laid<F: Fn(i64) -> Option<usize>>(m: &mut Mount, world: &GunWorld<'_, F>, r: usize, frame: &tk::Frame, target: Option<usize>, dt: f64) -> Vector3 {
    let aimed = target.map(|j| {
        tk::aim(
            frame,
            world.rows.velocities[r],
            m.azimuth,
            m.elevation,
            m.min_elevation,
            &m.spec.gun(),
            aim_point(world.rows, j, m.aim_local),
            target_velocity(world, j),
            dt,
        )
    });
    let on = aimed.filter(|a| a.in_arc);
    if let Some(t) = m.trigger.as_mut() {
        t.bears = on.is_some();
    }
    let Some(a) = on else {
        m.elevation = std::f64::consts::FRAC_PI_2;
        return frame.up;
    };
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
