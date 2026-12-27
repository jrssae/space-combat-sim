// What a dock sees coming: whether a big hull or a piece of a wreck will be met on a fighter's way out of its lane, or on its way in, as
// all of them fly on and turn. Engine-free, as `dock_kernels`. A launch waits while its way is met, and one that waits beside or under
// its lane stays there (`Row::barred`); past the mouth it is let go at once, so that its own pilot flies it clear.
use godot::builtin::{Basis, Vector3};

use crate::hull_ahead::{Hull, Turn};
use crate::rows::Rows;
use crate::v3::{add, dot, length, normalized, rotated, scale, sub, xform, xform_inv};

use super::{
    BAY_ENTRY_MPS, CREEP_MPS, Carrier, LIFT_S, PHASE_CLEAR, PHASE_LAUNCH, PHASE_LIFT, RETURN_MPS, RUN_OUT_MPS, Row, approach_point, docked_origin,
    launch_profile_over, on_lane, return_speed,
};

/// Room a way keeps from a hull beside the fighter's own radius, m.
pub const ROOM_M: f64 = 15.0;
/// A pilot let go needs this long to get out of the way of what lies ahead, s: the way goes straight on for so long past its end.
pub const PILOT_S: f64 = 3.0;
/// The slowest a fighter coming in is taken to fly to its approach point, m/s.
const COMING_MPS: f64 = 40.0;
/// Hulls farther off than this are not looked at, m.
const FAR_M: f64 = 15_000.0;

/// The hulls in `rows` and the pieces in `wrecks` that could lie in the way of the craft of carrier `own` at `about`, but its own. The
/// World's rest moves at `rest`, which the wrecks' speeds are against.
pub fn hulls_about<'a>(rows: &'a Rows, wrecks: &'a Rows, own: i64, about: Vector3, rest: Vector3) -> Vec<Hull<'a>> {
    let near = |rows: &Rows, j: usize| f64::from(length(sub(rows.positions[j], about))) - rows.radii[j] < FAR_M;
    let whole = (0..rows.roles.len())
        .filter(|&j| rows.surface(j).is_some() && rows.mover(j) == j && !rows.is_part_of(j, own) && near(rows, j))
        .map(|j| Hull::whole(rows, j, Turn::steady(rows.angular[j]), rest));
    let pieces = (0..wrecks.roles.len()).filter(|&j| wrecks.surface(j).is_some() && near(wrecks, j)).map(|j| Hull::piece(wrecks, j, rest));
    whole.chain(pieces).collect()
}

// Straight legs in the carrier's frame, each `(from, way, speed, for so long)`; the last goes on.
struct Legs {
    legs: Vec<(Vector3, Vector3, f64, f64)>,
}

impl Legs {
    fn new() -> Legs {
        Legs { legs: Vec::new() }
    }

    fn end(&self) -> Option<Vector3> {
        self.legs.last().map(|l| add(l.0, scale(l.1, (l.2 * l.3) as f32)))
    }

    // Goes on from where the last leg ends for `distance_m` along `way`.
    fn go(&mut self, start: Vector3, way: Vector3, mps: f64, distance_m: f64) {
        let from = self.end().unwrap_or(start);
        self.legs.push((from, way, mps, distance_m.max(0.0) / mps.max(1.0)));
    }

    fn total_s(&self) -> f64 {
        self.legs.iter().map(|l| l.3).sum()
    }

    fn at(&self, t: f64) -> Vector3 {
        let mut t = t;
        for (k, &(from, way, mps, for_s)) in self.legs.iter().enumerate() {
            if t <= for_s || k + 1 == self.legs.len() {
                return add(from, scale(way, (mps * t) as f32));
            }
            t -= for_s;
        }
        Vector3::ZERO
    }

    fn fastest(&self) -> f64 {
        self.legs.iter().map(|l| l.2).fold(0.0, f64::max)
    }
}

// The run out from `from` (the carrier's frame), `straight_m` of it still along the lane and `run_m` of it along the row's way out.
fn run_out(row: &Row, from: Vector3, straight_m: f64, run_m: f64) -> Legs {
    let mut legs = Legs::new();
    if row.run_out_m > 0.0 {
        legs.go(from, row.out_axis, RUN_OUT_MPS, straight_m);
        legs.go(from, row.run_out, RUN_OUT_MPS, run_m);
    } else {
        let (_, way, _) = on_lane(row, row.launch_m as f32);
        let (_, mps) = launch_profile_over(row.launch_s(), row.launch_m, row.launch_s());
        legs.go(from, way, mps, 0.0);
    }
    legs
}

/// Whether a launching fighter of `radius` meets one of `hulls` on its way out: from where `row` has it, or once it runs out from `at`
/// (World), to where its pilot has had time to turn away.
pub fn met_out(row: &Row, carrier: &Carrier, at: Vector3, radius: f64, hulls: &[Hull]) -> bool {
    if hulls.is_empty() {
        return false;
    }
    // Up or over into the lane first, then down it, then out.
    let lift_s = if row.phase == PHASE_LIFT { (LIFT_S - row.age_s).max(0.0) } else { 0.0 };
    let age_s = if row.phase == PHASE_LAUNCH { row.age_s } else { 0.0 };
    let (push_s, legs) = if row.phase == PHASE_CLEAR {
        let from = xform_inv(&carrier.basis, sub(at, carrier.position));
        let gone = sub(from, on_lane(row, row.launch_m as f32).0);
        let straight = if row.straight_m > 0.0 { row.straight_m - f64::from(dot(gone, row.out_axis)) } else { 0.0 };
        let run = f64::from(dot(sub(gone, scale(row.out_axis, row.straight_m as f32)), row.run_out)).max(0.0);
        (0.0, run_out(row, from, straight, row.run_out_m - run))
    } else {
        let mouth = on_lane(row, row.launch_m as f32).0;
        (row.launch_s() - age_s, run_out(row, mouth, row.straight_m, row.run_out_m))
    };
    let mouth_s = lift_s + push_s;
    let local = |t: f64| {
        if t >= mouth_s {
            return legs.at(t - mouth_s);
        }
        let (out_m, _) = launch_profile_over(age_s + (t - lift_s).max(0.0), row.launch_m, row.launch_s());
        on_lane(row, out_m as f32).0
    };
    let (mps, far_s) = (legs.fastest().max(2.0 * row.launch_m / row.launch_s()), mouth_s + legs.total_s() + PILOT_S);
    // A carrier that turns may end its turn any moment: its lane is to be clear either way.
    let stops = Carrier { spin: Vector3::ZERO, ..*carrier };
    met(&local, mps, far_s, carrier, radius, hulls) || (carrier.spin != Vector3::ZERO && met(&local, mps, far_s, &stops, radius, hulls))
}

/// Whether a fighter of `radius` coming in from `at` (World), cleared, meets one of `hulls` on its way to its approach point and in
/// through the mouth.
pub fn met_in(row: &Row, carrier: &Carrier, at: Vector3, brake_mps2: f64, radius: f64, hulls: &[Hull]) -> bool {
    if hulls.is_empty() {
        return false;
    }
    let from = xform_inv(&carrier.basis, sub(at, carrier.position));
    let mouth = approach_point(row);
    let way = sub(mouth, from);
    let off_m = f64::from(length(way));
    let mut legs = Legs::new();
    // It slows all the way: about half its speed now, on the whole.
    legs.go(from, normalized(way), (0.5 * return_speed(off_m, brake_mps2)).clamp(COMING_MPS, RETURN_MPS), off_m);
    let hall = sub(docked_origin(row, 0.0), mouth);
    let hall_m = f64::from(length(hall));
    legs.go(from, normalized(hall), 0.5 * BAY_ENTRY_MPS, hall_m);
    met(&|t| legs.at(t), legs.fastest(), legs.total_s(), carrier, radius, hulls)
}

/// How long a fighter at `at` that is to hold `wanted` against its carrier flies on until it is at `aim`, s.
pub fn there_in_s(aim: Vector3, at: Vector3, wanted: Vector3) -> f64 {
    f64::from(length(sub(aim, at))) / f64::from(length(wanted)).max(CREEP_MPS)
}

/// Whether a fighter of `radius` at `at` that keeps to `velocity` (World) meets one of `hulls` in the next `far_s` s.
pub fn met_straight(at: Vector3, velocity: Vector3, far_s: f64, radius: f64, hulls: &[Hull]) -> bool {
    let free = Carrier { position: at, velocity, basis: Basis::IDENTITY, spin: Vector3::ZERO, swinging: false, thrust: Vector3::ZERO };
    met(&|_| Vector3::ZERO, 0.0, far_s, &free, radius, hulls)
}

// Whether the way `local` (the carrier's frame), no faster than `mps`, comes near one of `hulls` in the next `far_s` s.
fn met(local: &dyn Fn(f64) -> Vector3, mps: f64, far_s: f64, carrier: &Carrier, radius: f64, hulls: &[Hull]) -> bool {
    let spin = f64::from(length(carrier.spin));
    let axis = normalized(carrier.spin);
    let reach = radius + ROOM_M;
    hulls.iter().any(|h| {
        let own = sub(carrier.position, h.rows.positions[h.row]);
        let v = sub(carrier.velocity, h.velocity);
        let at = |t: f64| {
            let arm = xform(&carrier.basis, local(t));
            let arm = if spin > 1e-4 { rotated(arm, axis, (spin * t) as f32) } else { arm };
            add(add(own, scale(v, t as f32)), arm)
        };
        let speed = |t: f64| f64::from(length(v)) + mps + spin * f64::from(length(local(t)));
        h.follow(at, speed, reach, far_s, f64::NEG_INFINITY, true).1.is_some()
    })
}

#[cfg(test)]
mod tests;
