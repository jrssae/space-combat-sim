// The bolt kernels (M4-T35, docs/architecture.md 17.13): the core's own bolts stepped as `Projectile._physics_process`
// stepped a node, the pulse cannon's gate and capacitor as `PulseCannonGate` and `WeaponCapacitor` decide them, a shot's
// start and velocity as `PulseCannon.step` computes them, and the multimesh transforms the renderer draws. Engine-free:
// plain data in and out, under test_sim_core's guard.
use godot::builtin::{Basis, Vector3};

use crate::rows::Bolts;
use crate::v3::{add, col_a, col_b, col_c, cross, dot, length, maxf, minf, neg, normalized, scale, sub};

/// `PulseCannonGate.TIME_EPSILON_S`: a clock summed from ticks reaches an interval a few ulps short.
pub const TIME_EPSILON_S: f64 = 1e-6;
/// `WeaponCapacitor.CHARGE_EPSILON`.
pub const CHARGE_EPSILON: f64 = 1e-9;
/// Floats per multimesh instance: three rows of a basis with the origin in the fourth column.
pub const INSTANCE_FLOATS: usize = 12;

/// `BoltSlotQuarantine.MAX_STEP_M`: the furthest a bolt flies between two drawn frames.
pub const QUARANTINE_MAX_STEP_M: f64 = 250.0;
/// `BoltSlotQuarantine.SIDE_SLACK_M`: how far off its line of flight a kept bolt may be drawn.
pub const QUARANTINE_SIDE_SLACK_M: f64 = 0.05;
/// `BoltSlotQuarantine.SIDE_SLACK_SHARE`: the share of its move added to that slack.
pub const QUARANTINE_SIDE_SLACK_SHARE: f64 = 0.01;
/// `Projectile.MIN_TAIL_SHARE`: the shortest a bolt's tail is drawn, as a share of its full length (M7-T52): a bolt at
/// its muzzle is a thin disc, never a degenerate transform.
pub const MIN_TAIL_SHARE: f64 = 1e-3;

/// `BoltSlotQuarantine.filter`: `buffer` (12 floats a slot) with every slot whose occupant is new since `last` collapsed
/// to a point at its place, so the renderer never pairs a new bolt with another's last frame. `forward` is the bolts' flight
/// direction in an instance's own frame, one of its axes (the bolt meshes are built along one). Written into `out`;
/// returns how many slots were collapsed. Arithmetic in 64 bits over the 32-bit floats.
///
/// The same bolt keeps its basis's two side axes: only its length along the flight changes while its tail grows (M7-T52).
pub fn quarantine(buffer: &[f32], last: &[f32], forward: [f32; 3], out: &mut Vec<f32>) -> usize {
    out.clear();
    out.extend_from_slice(buffer);
    let [fx, fy, fz] = forward.map(f64::from);
    let sides = side_axes(forward);
    let g = |v: &[f32], i: usize| f64::from(v[i]);
    let same_column = |b: usize, c: usize| {
        buffer[b + c] == last[b + c] && buffer[b + 4 + c] == last[b + 4 + c] && buffer[b + 8 + c] == last[b + 8 + c]
    };
    let mut count = 0;
    let mut b = 0;
    while b + INSTANCE_FLOATS <= buffer.len() {
        let (r0x, r0y, r0z) = (g(buffer, b), g(buffer, b + 1), g(buffer, b + 2));
        if r0x != 0.0 || r0y != 0.0 || r0z != 0.0 {
            let mut kept = b + INSTANCE_FLOATS <= last.len()
                && same_column(b, sides[0])
                && same_column(b, sides[1]);
            if kept {
                let wx = r0x * fx + r0y * fy + r0z * fz;
                let wy = g(buffer, b + 4) * fx + g(buffer, b + 5) * fy + g(buffer, b + 6) * fz;
                let wz = g(buffer, b + 8) * fx + g(buffer, b + 9) * fy + g(buffer, b + 10) * fz;
                let dx = g(buffer, b + 3) - g(last, b + 3);
                let dy = g(buffer, b + 7) - g(last, b + 7);
                let dz = g(buffer, b + 11) - g(last, b + 11);
                let w2 = wx * wx + wy * wy + wz * wz;
                let d2 = dx * dx + dy * dy + dz * dz;
                let along = dx * wx + dy * wy + dz * wz;
                let side2 = d2 - along * along / maxf(w2, 1e-12);
                let slack = QUARANTINE_SIDE_SLACK_M + QUARANTINE_SIDE_SLACK_SHARE * d2.sqrt();
                kept = along >= 0.0
                    && d2 <= QUARANTINE_MAX_STEP_M * QUARANTINE_MAX_STEP_M
                    && side2 <= slack * slack;
            }
            if !kept {
                count += 1;
                for k in [0, 1, 2, 4, 5, 6, 8, 9, 10] {
                    out[b + k] = 0.0;
                }
            }
        }
        b += INSTANCE_FLOATS;
    }
    count
}

/// The same for guided rounds, which turn in flight, so their axes say nothing: a slot's occupant is new when its id in `ids`
/// is not the one in `last_ids` (0: an empty slot).
pub fn quarantine_guided(buffer: &[f32], ids: &[i64], last_ids: &[i64], out: &mut Vec<f32>) -> usize {
    out.clear();
    out.extend_from_slice(buffer);
    let mut count = 0;
    for (slot, &id) in ids.iter().enumerate().take(buffer.len() / INSTANCE_FLOATS) {
        if id != 0 && last_ids.get(slot) != Some(&id) {
            count += 1;
            for k in [0, 1, 2, 4, 5, 6, 8, 9, 10] {
                out[slot * INSTANCE_FLOATS + k] = 0.0;
            }
        }
    }
    count
}

/// The id of the owned bolt drawn in each slot of `look`, as `instance_transforms` fills them; 0 for an empty one.
pub fn instance_ids(bolts: &Bolts, look: u8) -> Vec<i64> {
    let mut out = vec![0; bolts.slot_count(look)];
    for i in 0..bolts.owned {
        if bolts.looks[i] == look && !bolts.spent[i] {
            if let Some(held) = usize::try_from(bolts.draw_slots[i]).ok().and_then(|slot| out.get_mut(slot)) {
                *held = bolts.ids[i];
            }
        }
    }
    out
}

// The two instance axes across the flight: those other than `forward`'s largest component.
fn side_axes(forward: [f32; 3]) -> [usize; 2] {
    let a = forward.map(f32::abs);
    if a[0] >= a[1] && a[0] >= a[2] {
        [1, 2]
    } else if a[1] >= a[2] {
        [0, 2]
    } else {
        [0, 1]
    }
}

/// Expires the owned bolts whose time is up, as `Projectile._physics_process` does for a node: the expiry test comes
/// first, so an expired bolt is gone before it moves. Returns how many expired.
pub fn expire(bolts: &mut Bolts, now_s: f64) -> usize {
    let owned = bolts.owned;
    let mut keep = std::mem::take(&mut bolts.keep_scratch);
    keep.clear();
    let mut expired = 0;
    for i in 0..owned {
        let alive = now_s < bolts.expires_at[i];
        keep.push(alive);
        if !alive {
            expired += 1;
        }
    }
    if expired > 0 {
        bolts.retain_owned(&keep);
    }
    bolts.keep_scratch = keep;
    expired
}

/// Moves the owned bolts one tick, as `Projectile._physics_process` moves a node: `last_step = velocity * delta` with the
/// delta rounded to 32 bits and `position += last_step`. `pull` is what each owned bolt feels from gravity this tick (D66),
/// taken into its velocity before the move; empty where nothing pulls, which leaves today's bits. A bolt launched this tick
/// does not move yet (§15.3: its launch tick sweeps only its muzzle).
pub fn advance(bolts: &mut Bolts, delta: f64, tick: i64, pull: &[Vector3]) {
    let dt = delta as f32;
    for i in 0..bolts.owned {
        if bolts.launched[i] >= tick {
            continue;
        }
        if let Some(&g) = pull.get(i) {
            bolts.velocities[i] = add(bolts.velocities[i], scale(g, dt));
        }
        let step = scale(bolts.velocities[i], dt);
        bolts.last_steps[i] = step;
        bolts.positions[i] = add(bolts.positions[i], step);
        bolts.flown[i] += length(step);
    }
}

/// Drops the owned bolts a hit spent (a spent node is freed at the end of its frame, gone by the next tick's sync).
/// Returns how many went.
pub fn drop_spent(bolts: &mut Bolts) -> usize {
    let owned = bolts.owned;
    let mut keep = std::mem::take(&mut bolts.keep_scratch);
    keep.clear();
    keep.extend(bolts.spent[..owned].iter().map(|&spent| !spent));
    let gone = keep.iter().filter(|&&k| !k).count();
    if gone > 0 {
        bolts.retain_owned(&keep);
    }
    bolts.keep_scratch = keep;
    gone
}

/// `WeaponCapacitor`: the energy store the shots are paid from.
#[derive(Clone, Copy, Debug)]
pub struct Capacitor {
    pub capacity: f64,
    pub cost_per_shot: f64,
    pub recharge_per_s: f64,
    charge: f64,
    // Sim time at which `charge` was exact; NaN until the first advance or spend.
    stamp_s: f64,
}

impl Capacitor {
    pub fn new(capacity: f64, cost_per_shot: f64, recharge_per_s: f64) -> Self {
        let capacity = maxf(0.0, capacity);
        Self {
            capacity,
            cost_per_shot: maxf(0.0, cost_per_shot),
            recharge_per_s: maxf(0.0, recharge_per_s),
            charge: capacity,
            stamp_s: f64::NAN,
        }
    }

    /// Energy units in the store at `now_s`.
    pub fn charge_at(&self, now_s: f64) -> f64 {
        let elapsed = if self.stamp_s.is_nan() {
            0.0
        } else {
            maxf(0.0, now_s - self.stamp_s)
        };
        minf(self.capacity, self.charge + self.recharge_per_s * elapsed)
    }

    /// 0..1 at `now_s`; 0 for a capacitor without capacity.
    pub fn fraction_at(&self, now_s: f64) -> f64 {
        if self.capacity > 0.0 {
            (self.charge_at(now_s) / self.capacity).clamp(0.0, 1.0)
        } else {
            0.0
        }
    }

    /// Folds the time up to `now_s` into the charge.
    pub fn advance(&mut self, now_s: f64) {
        self.charge = self.charge_at(now_s);
        self.stamp_s = now_s;
    }

    /// Pays for `shots` projectiles at `now_s`; false and nothing taken when the store cannot cover them.
    pub fn spend(&mut self, shots: i64, now_s: f64) -> bool {
        self.advance(now_s);
        let need = shots as f64 * self.cost_per_shot;
        if self.charge + CHARGE_EPSILON < need {
            return false;
        }
        self.charge = maxf(0.0, self.charge - need);
        true
    }

    pub fn refill(&mut self) {
        self.charge = self.capacity;
    }

    /// Sets the charge to `fraction` of the capacity as of `now_s`; a NaN changes nothing.
    pub fn set_fraction(&mut self, fraction: f64, now_s: f64) {
        if fraction.is_nan() {
            return;
        }
        self.advance(now_s);
        self.charge = fraction.clamp(0.0, 1.0) * self.capacity;
    }
}

/// `PulseCannonGate`: which muzzles fire on a tick. `linked` is the mode (false: alternating).
#[derive(Clone, Copy, Debug)]
pub struct Gate {
    pub linked: bool,
    pub muzzle_count: usize,
    pub interval_s: f64,
    pub capacitor: Option<Capacitor>,
    ready_at_s: f64,
    next_alternating: usize,
}

impl Gate {
    pub fn new(muzzle_count: usize, interval_s: f64, capacitor: Option<Capacitor>) -> Self {
        let mut gate = Self {
            linked: false,
            muzzle_count: 1,
            interval_s: 0.25,
            capacitor,
            ready_at_s: f64::NEG_INFINITY,
            next_alternating: 0,
        };
        gate.configure(muzzle_count, interval_s);
        gate
    }

    /// Sets the muzzle count (at least 1) and the interval (above zero), keeping the cooldown and mode.
    pub fn configure(&mut self, muzzle_count: usize, interval_s: f64) {
        self.muzzle_count = muzzle_count.max(1);
        self.interval_s = if interval_s > 0.0 { interval_s } else { 0.25 };
        self.next_alternating %= self.muzzle_count;
    }

    pub fn linked_interval_s(&self) -> f64 {
        self.interval_s * self.muzzle_count as f64
    }

    /// The other mode; a single muzzle has none to change to.
    pub fn cycle_mode(&mut self) {
        if self.muzzle_count > 1 {
            self.linked = !self.linked;
        }
    }

    /// The muzzles that fire this tick, into `fired` (cleared first).
    pub fn update(&mut self, now_s: f64, trigger_held: bool, fired: &mut Vec<usize>) {
        fired.clear();
        self.ready_at_s = self.clamped_ready_at(now_s);
        if let Some(cap) = self.capacitor.as_mut() {
            cap.advance(now_s);
        }
        if !trigger_held || now_s + TIME_EPSILON_S < self.ready_at_s {
            return;
        }
        let projectiles = if self.linked { self.muzzle_count } else { 1 };
        if let Some(cap) = self.capacitor.as_mut()
            && !cap.spend(projectiles as i64, now_s)
        {
            return;
        }
        if self.linked {
            fired.extend(0..self.muzzle_count);
            self.ready_at_s = now_s + self.linked_interval_s();
        } else {
            fired.push(self.next_alternating);
            self.next_alternating = (self.next_alternating + 1) % self.muzzle_count;
            self.ready_at_s = now_s + self.interval_s;
        }
    }

    /// Seconds until the next shot is allowed, 0 when ready.
    pub fn cooldown_remaining(&self, now_s: f64) -> f64 {
        maxf(0.0, self.clamped_ready_at(now_s) - now_s)
    }

    /// Forgets the cooldown and the muzzle turn, and refills the capacitor.
    pub fn reset(&mut self) {
        self.ready_at_s = f64::NEG_INFINITY;
        self.next_alternating = 0;
        if let Some(cap) = self.capacitor.as_mut() {
            cap.refill();
        }
    }

    /// The gate's ready time, for carrying it over to or from the GDScript gate.
    pub fn ready_at(&self) -> f64 {
        self.ready_at_s
    }

    pub fn set_ready_at(&mut self, ready_at_s: f64, next_alternating: usize) {
        self.ready_at_s = ready_at_s;
        self.next_alternating = next_alternating % self.muzzle_count;
    }

    pub fn next_alternating(&self) -> usize {
        self.next_alternating
    }

    // The cooldown never exceeds the longest interval (a clock reset must not stick the cannon).
    fn clamped_ready_at(&self, now_s: f64) -> f64 {
        minf(self.ready_at_s, now_s + self.linked_interval_s())
    }
}

/// A muzzle's World position as the engine composes a child's transform: `basis.rows[i].dot(local) + origin`.
pub fn muzzle_world(basis: &Basis, origin: Vector3, local: Vector3) -> Vector3 {
    Vector3::new(
        dot(basis.rows[0], local) + origin.x,
        dot(basis.rows[1], local) + origin.y,
        dot(basis.rows[2], local) + origin.z,
    )
}

/// A shot's velocity as `PulseCannon.step` computes it: along the body's nose, or toward the convergence point ahead of
/// the body when the weapon has one, at `muzzle_speed` on top of the body's velocity.
pub fn shot_velocity(
    basis: &Basis,
    position: Vector3,
    body_velocity: Vector3,
    muzzle: Vector3,
    convergence_m: f64,
    muzzle_speed: f64,
) -> Vector3 {
    let forward = neg(col_c(basis));
    let mut direction = forward;
    if convergence_m > 0.0 {
        let converge_at = add(position, scale(forward, convergence_m as f32));
        direction = normalized(sub(converge_at, muzzle));
    }
    add(body_velocity, scale(direction, muzzle_speed as f32))
}

/// Where a lance from `muzzle` ends (M10-T58): `range_m` along the line a bolt from that muzzle would leave on.
pub fn lance_end(basis: &Basis, position: Vector3, muzzle: Vector3, convergence_m: f64, range_m: f64) -> Vector3 {
    let direction = shot_velocity(basis, position, Vector3::ZERO, muzzle, convergence_m, 1.0);
    add(muzzle, scale(direction, range_m as f32))
}

/// The multimesh transforms of the owned bolts drawn with `look`, drawn `fraction` of the way from their last tick's
/// place to this one (so a frame between ticks shows them where the interpolated node would be), the capsule pointed
/// along the velocity as `Projectile._face` points it, `child` the mesh's own basis under the node, `visual_scale` the
/// chase camera's enlargement. Spent bolts are left out. Returns the instances written. `frame_velocity` is the local
/// frame's own velocity against its anchor (M6-T05): a bolt points along its velocity against the anchor, so a velocity
/// rebase turns no bolt in flight.
///
/// `tail_m` is how far the look's mesh reaches behind the bolt's place at true size (M7-T52): a bolt is drawn shortened
/// along its flight until it has flown that far (enlarged), so its tail never reaches back behind its muzzle; 0 never
/// shortens it.
#[allow(clippy::too_many_arguments)]
pub fn instance_transforms(
    bolts: &Bolts,
    look: u8,
    fraction: f32,
    visual_scale: f32,
    tail_m: f32,
    child: &Basis,
    frame_velocity: Vector3,
    out: &mut Vec<f32>,
) -> usize {
    out.clear();
    let count = bolts.slot_count(look);
    out.resize(count * INSTANCE_FLOATS, 0.0); // an empty slot is an all-zero transform: nothing drawn
    let behind = 1.0 - fraction;
    for i in 0..bolts.owned {
        if bolts.looks[i] != look || bolts.spent[i] {
            continue;
        }
        let Ok(slot) = usize::try_from(bolts.draw_slots[i]) else {
            continue;
        };
        let origin = sub(bolts.positions[i], scale(bolts.last_steps[i], behind));
        let mut facing = if frame_velocity == Vector3::ZERO {
            looking_along(bolts.velocities[i])
        } else {
            looking_along(add(bolts.velocities[i], frame_velocity))
        };
        let share = tail_share(bolts.flown[i] - length(bolts.last_steps[i]) * behind, tail_m * visual_scale);
        if share < 1.0 {
            for row in &mut facing.rows {
                row.z *= share; // the node's +Z runs back along the flight
            }
        }
        let basis = mul(&facing, child);
        let base = slot * INSTANCE_FLOATS;
        for row in 0..3 {
            let r = basis.rows[row];
            out[base + row * 4] = r.x * visual_scale;
            out[base + row * 4 + 1] = r.y * visual_scale;
            out[base + row * 4 + 2] = r.z * visual_scale;
            out[base + row * 4 + 3] = match row {
                0 => origin.x,
                1 => origin.y,
                _ => origin.z,
            };
        }
    }
    count
}

/// How much of a drawn tail `full_m` long a bolt that has flown `flown_m` shows: all of it once it has flown that far.
pub fn tail_share(flown_m: f32, full_m: f32) -> f32 {
    if full_m <= 0.0 {
        return 1.0;
    }
    (flown_m / full_m).clamp(MIN_TAIL_SHARE as f32, 1.0)
}

/// The bolts in launch order for the hit resolver's sweep: the owned rows and the node rows are each in launch order
/// already, so this merges them by launch tick, an owned row first on a tie (the cannon kernel fires after the node
/// cannons of its tick but before them in the tree, as the node path had it). Without it the owned rows would always
/// land first and take every same-tick kill from the player's bolts.
pub fn launch_order(bolts: &Bolts) -> Vec<i32> {
    let n = bolts.ids.len();
    let mut out: Vec<i32> = Vec::with_capacity(n);
    let (mut a, mut b) = (0, bolts.owned);
    while a < bolts.owned || b < n {
        let take_owned = a < bolts.owned && (b >= n || bolts.launched[a] <= bolts.launched[b]);
        if take_owned {
            out.push(a as i32);
            a += 1;
        } else {
            out.push(b as i32);
            b += 1;
        }
    }
    out
}

// `Basis.looking_at(direction, up)` with `Projectile._face`'s up (UP, or RIGHT when the direction is near vertical); the
// identity for a near-zero direction, as the node leaves its orientation alone.
fn looking_along(direction: Vector3) -> Basis {
    let unit = normalized(direction);
    if dot(unit, unit) <= 1e-6 {
        return Basis::IDENTITY;
    }
    let up = if unit.y.abs() < 0.99 {
        Vector3::new(0.0, 1.0, 0.0)
    } else {
        Vector3::new(1.0, 0.0, 0.0)
    };
    let v_z = neg(unit);
    let v_x = normalized(cross(up, v_z));
    let v_y = cross(v_z, v_x);
    Basis {
        rows: [
            Vector3::new(v_x.x, v_y.x, v_z.x),
            Vector3::new(v_x.y, v_y.y, v_z.y),
            Vector3::new(v_x.z, v_y.z, v_z.z),
        ],
    }
}

// `Basis * Basis`, row by column.
fn mul(a: &Basis, b: &Basis) -> Basis {
    let (c0, c1, c2) = (col_a(b), col_b(b), col_c(b));
    Basis {
        rows: [
            Vector3::new(dot(a.rows[0], c0), dot(a.rows[0], c1), dot(a.rows[0], c2)),
            Vector3::new(dot(a.rows[1], c0), dot(a.rows[1], c1), dot(a.rows[1], c2)),
            Vector3::new(dot(a.rows[2], c0), dot(a.rows[2], c1), dot(a.rows[2], c2)),
        ],
    }
}

#[cfg(test)]
mod quarantine_tests {
    use super::*;

    // One slot: identity basis rows (x, y, z scales) and the origin at z.
    fn slot(z: f32) -> Vec<f32> {
        vec![1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, z]
    }

    #[test]
    fn a_bolt_flying_on_in_its_slot_is_kept() {
        let mut out = Vec::new();
        let n = quarantine(&slot(-10.0), &slot(0.0), [0.0, 0.0, -1.0], &mut out);
        assert_eq!(n, 0);
        assert_eq!(out, slot(-10.0));
    }

    #[test]
    fn a_new_occupant_or_a_jump_is_collapsed_to_its_place() {
        let mut out = Vec::new();
        assert_eq!(quarantine(&slot(-10.0), &[], [0.0, 0.0, -1.0], &mut out), 1);
        assert_eq!(out[11], -10.0);
        assert_eq!(&out[0..3], &[0.0, 0.0, 0.0]);
        // Backwards and past the step limit both fail the test.
        assert_eq!(quarantine(&slot(10.0), &slot(0.0), [0.0, 0.0, -1.0], &mut out), 1);
        assert_eq!(quarantine(&slot(-500.0), &slot(0.0), [0.0, 0.0, -1.0], &mut out), 1);
    }

    #[test]
    fn an_empty_slot_is_left_alone() {
        let mut out = Vec::new();
        assert_eq!(quarantine(&[0.0; 12], &[0.0; 12], [0.0, 0.0, -1.0], &mut out), 0);
    }
}

#[cfg(test)]
mod pull_tests {
    use super::*;

    const DT: f64 = 1.0 / 60.0;

    fn three_bolts() -> Bolts {
        let mut bolts = Bolts::default();
        for i in 0..3 {
            let v = Vector3::new(1200.5 + i as f32, -3.25, -870.125);
            bolts.insert_owned(-1 - i, Vector3::new(10.0 * i as f32, 0.5, -3.0), v, 0, 5, 7, 0.1, 2.0, [1.0; 4], 0, 9.0, 0);
        }
        bolts
    }

    // The move as it was before gravity (M4-T35): `last_step = velocity * delta`, then `position += last_step`.
    fn moved_the_old_way(bolts: &Bolts, i: usize) -> (Vector3, Vector3) {
        let step = scale(bolts.velocities[i], DT as f32);
        (add(bolts.positions[i], step), step)
    }

    #[test]
    fn with_no_pull_a_bolt_moves_by_the_old_bits() {
        let mut bolts = three_bolts();
        for tick in 1..200 {
            let wanted: Vec<_> = (0..3).map(|i| moved_the_old_way(&bolts, i)).collect();
            let velocities = bolts.velocities.clone();
            advance(&mut bolts, DT, tick, &[]);
            for (i, (p, s)) in wanted.into_iter().enumerate() {
                assert_eq!(bolts.positions[i], p);
                assert_eq!(bolts.last_steps[i], s);
                assert_eq!(bolts.velocities[i], velocities[i], "no pull, no change of velocity");
            }
        }
    }

    #[test]
    fn a_pull_goes_into_the_velocity_before_the_move() {
        let mut bolts = three_bolts();
        let pull = [Vector3::new(0.0, -0.5, 0.0), Vector3::new(0.02, 0.0, -0.01), Vector3::ZERO];
        let (v0, p0) = (bolts.velocities.clone(), bolts.positions.clone());
        advance(&mut bolts, DT, 1, &pull);
        for i in 0..3 {
            let v = add(v0[i], scale(pull[i], DT as f32));
            assert_eq!(bolts.velocities[i], v);
            assert_eq!(bolts.positions[i], add(p0[i], scale(v, DT as f32)), "the move is from the new velocity");
        }
        // Ten seconds of a steady pull: the drop is g t^2 / 2, plus the half tick the kick-then-drift step adds.
        let mut falling = three_bolts();
        let start = falling.positions[0];
        let ticks = 600;
        for tick in 1..=ticks {
            advance(&mut falling, DT, tick, &pull);
        }
        let t = ticks as f64 * DT;
        let drop = f64::from(start.y - falling.positions[0].y) - f64::from(3.25_f32) * t;
        let expected = 0.5 * 0.5 * t * (t + DT);
        assert!((drop - expected).abs() < 0.01, "dropped {drop} m against {expected} m");
    }

    #[test]
    fn a_bolt_launched_this_tick_neither_moves_nor_falls() {
        let mut bolts = three_bolts();
        let (v0, p0) = (bolts.velocities.clone(), bolts.positions.clone());
        advance(&mut bolts, DT, 0, &[Vector3::new(0.0, -9.0, 0.0); 3]);
        assert_eq!(bolts.velocities, v0);
        assert_eq!(bolts.positions, p0);
    }

    #[test]
    fn expiry_comes_before_the_move() {
        let mut bolts = three_bolts();
        bolts.expires_at[1] = 1.0;
        assert_eq!(expire(&mut bolts, 1.0), 1);
        assert_eq!(bolts.owned, 2);
        assert_eq!(bolts.ids, vec![-1, -3]);
    }

    // M10-T58: a fighter's beam pulse is a row whose one tick of flight is its whole reach.
    #[test]
    fn a_lance_spans_its_reach_in_the_tick_it_is_laid_and_never_flies_on() {
        let mut bolts = three_bolts();
        let from = Vector3::new(1.0, 2.0, 3.0);
        let to = Vector3::new(1.0, 2.0, -1497.0);
        let at = bolts.insert_owned_lance(-9, from, to, 0, 77, 8, 0.25, 14.0, [0.8, 3.0, 0.45, 1.0], 0.05, 4);
        assert_eq!(at, 3, "after the owned rows, in launch order");
        assert_eq!((bolts.kinds[at], bolts.damage[at], bolts.shooters[at]), (8, 14.0, 77));
        assert_eq!(bolts.looks[at], 255, "no look (`LOOK_NONE`): no bolt is drawn for it");
        assert_eq!(expire(&mut bolts, 0.0), 0, "it outlives the bolt step of its own tick");
        advance(&mut bolts, DT, 4, &[]);
        assert_eq!(sub(bolts.positions[at], bolts.last_steps[at]), from, "the sweep starts at the muzzle");
        assert_eq!(bolts.positions[at], to, "and ends at full reach");
        assert_eq!(length(bolts.last_steps[at]), 1500.0);
        advance(&mut bolts, DT, 5, &[]);
        assert_eq!(bolts.positions[at], to);
        assert_eq!(bolts.last_steps[at], Vector3::ZERO, "a row no resolver retired sweeps nothing a tick later");
        assert_eq!(expire(&mut bolts, 0.05), 1, "and is gone when its short life is up");
    }

    #[test]
    fn a_lance_ends_its_range_along_the_line_a_bolt_would_leave_on() {
        let muzzle = Vector3::new(1.3, 0.0, -2.0);
        let straight = lance_end(&Basis::IDENTITY, Vector3::ZERO, muzzle, 0.0, 1500.0);
        assert_eq!(straight, Vector3::new(1.3, 0.0, -1502.0), "parallel guns: along the nose");
        let converged = lance_end(&Basis::IDENTITY, Vector3::ZERO, muzzle, 800.0, 1500.0);
        assert!((length(sub(converged, muzzle)) - 1500.0).abs() < 1e-2, "its full reach whatever the angle");
        let bolt = shot_velocity(&Basis::IDENTITY, Vector3::ZERO, Vector3::ZERO, muzzle, 800.0, 1000.0);
        let along = normalized(sub(converged, muzzle));
        assert!(length(sub(along, normalized(bolt))) < 1e-6, "the bolt's own line through the convergence point");
        assert!(converged.x < 0.0, "past the convergence point it has crossed the nose line");
    }
}

#[cfg(test)]
mod tail_tests {
    use super::*;

    const DT: f64 = 1.0 / 60.0;
    const TAIL_M: f32 = 20.0;

    // One bolt of look 0 fired from the origin down -Z at 600 m/s, on tick 0.
    fn one_bolt() -> Bolts {
        let mut bolts = Bolts::default();
        let v = Vector3::new(0.0, 0.0, -600.0);
        bolts.insert_owned(-1, Vector3::ZERO, v, 0, 5, 7, 0.1, 2.0, [1.0; 4], 0, 9.0, 0);
        bolts
    }

    // The drawn bolt's place and how far its tail reaches behind it, at `fraction` and `visual_scale`.
    fn drawn(bolts: &Bolts, fraction: f32, visual_scale: f32) -> (Vector3, Vector3, f32) {
        let mut out = Vec::new();
        instance_transforms(bolts, 0, fraction, visual_scale, TAIL_M, &Basis::IDENTITY, Vector3::ZERO, &mut out);
        let origin = Vector3::new(out[3], out[7], out[11]);
        let back = Vector3::new(out[2], out[6], out[10]); // the node's +Z, back along the flight
        let side = Vector3::new(out[0], out[4], out[8]);
        (origin, scale(back, TAIL_M), length(side))
    }

    #[test]
    fn a_bolts_tail_grows_from_its_muzzle_to_its_full_length() {
        let mut bolts = one_bolt();
        let mut last_reach = 0.0;
        for tick in 0..6 {
            if tick > 0 {
                advance(&mut bolts, DT, tick, &[]);
            }
            for fraction in [0.0, 0.5, 1.0] {
                let (origin, tail, side) = drawn(&bolts, fraction, 1.0);
                let tip = add(origin, tail);
                let slack = MIN_TAIL_SHARE as f32 * TAIL_M + 1e-4; // the thin disc a bolt at its muzzle is drawn as
                assert!(tip.z <= slack, "tick {tick} at {fraction}: the tail reaches {} m behind the muzzle", tip.z);
                assert!((side - 1.0).abs() < 1e-6, "the head keeps its true size");
                let reach = length(tail);
                assert!(reach + 1e-4 >= last_reach, "the tail never shrinks");
                last_reach = reach;
            }
        }
        assert!((last_reach - TAIL_M).abs() < 1e-3, "full length once it has flown that far: {last_reach} m");
    }

    #[test]
    fn an_enlarged_bolts_tail_waits_for_its_enlarged_length() {
        let mut bolts = one_bolt();
        advance(&mut bolts, DT, 1, &[]); // 10 m flown
        let (origin, tail, side) = drawn(&bolts, 1.0, 4.5);
        assert!((side - 4.5).abs() < 1e-5, "enlarged across the flight");
        assert!((add(origin, tail).z).abs() < 1e-3, "the tail ends at the muzzle");
        assert!((length(tail) - 10.0).abs() < 1e-3, "10 of its 90 m");
    }

    #[test]
    fn a_look_without_a_tail_is_never_shortened() {
        let bolts = one_bolt();
        let mut out = Vec::new();
        instance_transforms(&bolts, 0, 1.0, 2.0, 0.0, &Basis::IDENTITY, Vector3::ZERO, &mut out);
        assert_eq!(out[10], 2.0);
        assert_eq!(tail_share(0.0, 0.0), 1.0);
        assert_eq!(tail_share(0.0, 5.0), MIN_TAIL_SHARE as f32);
        assert_eq!(tail_share(7.0, 5.0), 1.0);
    }

    #[test]
    fn a_guided_round_keeps_its_slot_by_its_id_however_it_turns() {
        let slot = |x: f32| [x, 0.0, 1.0, 5.0, 0.0, 1.0, 0.0, 6.0, -1.0, 0.0, x, 7.0];
        let buffer: Vec<f32> = [slot(0.3), slot(0.6), [0.0; 12]].concat();
        let mut out = Vec::new();
        assert_eq!(quarantine_guided(&buffer, &[-4, -9, 0], &[-4, -7], &mut out), 1);
        assert_eq!(out[..12], buffer[..12], "the same round");
        assert_eq!(out[12..24], [0.0, 0.0, 0.0, 5.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 7.0], "a new one, a point at its place");
        assert_eq!(quarantine_guided(&buffer, &[-4, -9, 0], &[], &mut out), 2, "no last frame: all are new");
    }

    #[test]
    fn a_growing_tail_keeps_its_slot_under_the_quarantine() {
        let mut bolts = one_bolt();
        let mut last = Vec::new();
        instance_transforms(&bolts, 0, 1.0, 1.0, 200.0, &Basis::IDENTITY, Vector3::ZERO, &mut last);
        for tick in 1..5 {
            advance(&mut bolts, DT, tick, &[]);
            let mut now = Vec::new();
            instance_transforms(&bolts, 0, 1.0, 1.0, 200.0, &Basis::IDENTITY, Vector3::ZERO, &mut now);
            assert_ne!(now[10], last[10], "the tail grew");
            let mut out = Vec::new();
            assert_eq!(quarantine(&now, &last, [0.0, 0.0, -1.0], &mut out), 0, "tick {tick}: still the same bolt");
            last = now;
        }
    }

    #[test]
    fn a_turned_bolt_is_still_a_new_one() {
        let mut out = Vec::new();
        let straight = vec![1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0];
        let turned = vec![0.0, 1.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, -5.0];
        assert_eq!(quarantine(&turned, &straight, [0.0, 0.0, -1.0], &mut out), 1);
        assert_eq!(side_axes([0.0, -1.0, 0.0]), [0, 2]);
        assert_eq!(side_axes([0.0, 0.0, -1.0]), [0, 1]);
    }
}
