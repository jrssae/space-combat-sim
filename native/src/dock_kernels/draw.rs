// A rack that draws its warships in (`Row::draw`): beside the carrier the cradles pull at a ship on its way home with a force of their own, over
// what its engines push. So it comes in at speed, along one bent way from under the keel to its rack (`drawn_velocity`), is taken while it
// still moves (`at_hand`), and slows down inside the recess (`drawn_in`). Engine-free, as `dock_kernels`.
use godot::builtin::{Basis, Vector3};

use super::{Carrier, Row, approach_point, blend, docked_origin, far_axis};
use crate::v3::{add, col_c, cross, dot, length, normalized, scale, sub, xform, xform_inv};

/// The share of the push and the pull together a ship plans to slow down with.
pub const SHARE: f32 = 0.65;
/// The fastest it comes in, and how fast it still goes as the rack takes it, m/s.
pub const MOST_MPS: f32 = 220.0;
pub const TAKEN_MPS: f32 = 55.0;
/// Beside its rack's axis it stays this much lower for every meter it is off, from `NEAR_M` on and down to `DIP_M`: under the ships that
/// come up to the racks between.
pub const SLOPE: f32 = 1.2;
pub const NEAR_M: f32 = 15.0;
pub const DIP_M: f32 = 500.0;
/// It gets in line with its row of racks first, planning that with this share.
pub const ROW_SHARE: f32 = 0.3;
/// It closes the last of the way at this share of the distance a second.
pub const SETTLE_PER_S: f32 = 1.0;
/// A rack takes a ship this near its axis and its approach point, m, no faster than this, m/s.
pub const TAKE_M: f32 = 30.0;
pub const TAKE_MPS: f32 = 85.0;
/// Inside it is slowed no harder than this, m/s2, and hangs straight below its place after this share of the time.
pub const STOP_MPS2: f32 = 43.0;
pub const STRAIGHT_SHARE: f32 = 0.6;
/// Two of them leave so much of their own size free between them, and close on that no faster than this share of the push sheds, what they do about it
/// taking so long to tell, s. Nearer than that by so much they still pass each other, m; they part at so much of what is missing a second.
pub const ROOM_SHARE: f32 = 0.25;
pub const APART_SHARE: f32 = 0.2;
pub const LAG_S: f32 = 0.7;
pub const CLEAR_M: f32 = 9.0;
pub const PARTS_PER_S: f32 = 1.0;
/// One that comes up below another can stop with this share when that one does, which takes so long to tell, s.
pub const FOLLOW_SHARE: f32 = 0.4;
pub const FOLLOW_LAG_S: f32 = 0.4;
/// It takes up so much of the speed that is left to the one ahead of it, and slows down with so much of what is left to the one behind it.
pub const CLOSES_SHARE: f32 = 0.5;
pub const LEADS_SHARE: f32 = 0.7;
/// It asks for no more than it can push for in this, s, and looks at all the others so many times.
pub const REACH_S: f32 = 0.8;
pub const ROUNDS: usize = 12;
/// One that does not get out of the way at this speed is met, and passed under with this, m/s.
pub const MEETS_MPS: f32 = 5.0;
pub const UNDER_MPS: f32 = 25.0;
/// Going up it can still stop with this share below its approach point, or this far under the keel (m) while it is not cleared in, which takes so
/// long to tell, s; from above that it comes back no faster than this, and from above its way to the axis than this, m/s.
pub const CEILING_SHARE: f32 = 0.4;
pub const KEEL_ROOM_M: f32 = 40.0;
pub const LIFT_LAG_S: f32 = 0.3;
pub const BACK_MPS: f32 = 20.0;
pub const SINKS_MPS: f32 = 40.0;

/// What a rack pulls with, m/s2: all of it within `full_m` of the approach point and nothing from `none_m` on. `own_mps2` is what the ship pushes
/// sideways by itself, `size` its box, `velocity` how it moved against the carrier as it was taken.
#[derive(Clone, Copy, Debug)]
pub struct Draw {
    pub pull_mps2: f32,
    pub full_m: f32,
    pub none_m: f32,
    pub own_mps2: f32,
    pub size: Vector3,
    pub velocity: Vector3,
}

/// What the rack of `row` pulls with at a ship at `p` (the carrier's frame), m/s2.
pub fn pull_at(row: &Row, p: Vector3) -> f32 {
    row.draw.map_or(0.0, |d| {
        let far = length(sub(p, approach_point(row)));
        d.pull_mps2 * ((d.none_m - far) / (d.none_m - d.full_m).max(1.0)).clamp(0.0, 1.0)
    })
}

/// Whether a ship at `p` (the carrier's frame) flies straight to the rack of `row`: cleared in, or well under the keel.
pub fn comes_in(row: &Row, p: Vector3) -> bool {
    row.draw.is_some() && (row.hold.is_none() || dot(p, far_axis(row)) >= row.keel_m)
}

// How fast a ship goes up as the rack takes it, `beside` its axis, m/s.
fn taken_mps(beside: f32) -> f32 {
    TAKEN_MPS * ((TAKE_M - beside) / (TAKE_M - NEAR_M)).clamp(0.0, 1.0)
}

/// The velocity against the carrier, in its frame, of a ship at `p` on its way in with `push_mps2` to slow down with.
pub fn drawn_velocity(row: &Row, p: Vector3, push_mps2: f32) -> Vector3 {
    let axis = far_axis(row);
    let rel = sub(p, approach_point(row));
    let along = dot(rel, axis);
    let off = sub(rel, scale(axis, along));
    let beside = length(off);
    // On the bent part it slows down both ways at once.
    let bent_m = NEAR_M + DIP_M / SLOPE;
    let both = SHARE / (1.0 + SLOPE * SLOPE).sqrt();
    let stops = |m: f32, share: f32| 2.0 * share * push_mps2.max(0.1) * m;
    let nose = col_c(&row.cradle_basis);
    let row_way = normalized(sub(nose, scale(axis, dot(nose, axis))));
    let (in_row, across) = (dot(off, row_way), sub(off, scale(row_way, dot(off, row_way))));
    let far = length(across);
    let inward = (stops(far.min(bent_m), both) + stops((far - bent_m).max(0.0), SHARE)).sqrt().min(SETTLE_PER_S * far).min(MOST_MPS);
    let to_row = stops(in_row.abs(), ROW_SHARE).sqrt().min(SETTLE_PER_S * in_row.abs());
    let sideways = sub(scale(normalized(across), -inward), scale(row_way, in_row.signum() * to_row));
    let below = (SLOPE * (beside - NEAR_M)).clamp(0.0, DIP_M);
    let with_it = if below > 0.0 && below < DIP_M { -SLOPE * dot(sideways, normalized(off)) } else { 0.0 };
    let gap = along - below;
    let closes = stops(gap.abs(), SHARE).sqrt().min(SETTLE_PER_S * gap.abs());
    let taken = taken_mps(beside);
    let up = with_it + if gap > 0.0 { (closes * closes + taken * taken).sqrt() } else { taken - closes.min(SINKS_MPS) };
    let wanted = sub(sideways, scale(axis, up));
    let speed = length(wanted);
    if speed > MOST_MPS { scale(wanted, MOST_MPS / speed) } else { wanted }
}

// A way a ship may go no faster than `mps`; `ahead`: it is going that way, so that it is the one to slow down.
struct Bound {
    to: Vector3,
    mps: f32,
    ahead: bool,
}

/// `wanted`, the velocity a ship at `p`, moving with `v`, is to hold on its way in (World), without what would bring it nearer to one of its
/// `fellows` (place, velocity), who sit as it does, than both can still stop, or up into the hull. Seen from the carrier they are boxes, and
/// pass each other in neighboring rows. Of two in each other's way the lower one goes under the other.
pub fn box_apart(row: &Row, carrier: &Carrier, p: Vector3, v: Vector3, wanted: Vector3, fellows: &[(Vector3, Vector3)]) -> Vector3 {
    let Some(draw) = &row.draw else { return wanted };
    // Places and velocities as the carrier sees them, which may turn.
    let round = |at: Vector3| add(carrier.velocity, cross(carrier.spin, sub(at, carrier.position)));
    let seen = |at: Vector3, moves: Vector3| xform_inv(&carrier.basis, sub(moves, round(at)));
    let room = scale(draw.size, 1.0 + ROOM_SHARE);
    let axis = far_axis(row);
    let (mut own, now) = (seen(p, wanted), seen(p, v));
    let rel = sub(xform_inv(&carrier.basis, sub(p, carrier.position)), approach_point(row));
    let mut under = false;
    let mut bounds: Vec<Bound> = Vec::with_capacity(fellows.len() + 1);
    for &(q, w) in fellows {
        let (r, its) = (xform_inv(&carrier.basis, sub(q, p)), seen(q, w));
        let free = sub(r.abs(), room);
        let sides = [(free.x, Vector3::new(r.x.signum(), 0.0, 0.0)), (free.y, Vector3::new(0.0, r.y.signum(), 0.0)), (free.z, Vector3::new(0.0, 0.0, r.z.signum()))];
        let widest = free.x.max(free.y).max(free.z);
        // They stay apart along the one way in which they can best as they move now, which is the same one for both; those that are too near
        // already, along the one in which they are the farthest.
        let mut best: Option<(f32, f32, Vector3)> = None;
        for (gap, to) in sides {
            let (mine, yours) = (dot(now, to), dot(its, to));
            let most = (2.0 * APART_SHARE * row.side_mps2 * (gap - LAG_S * (mine - yours).max(0.0)).max(0.0)).sqrt() + (gap * PARTS_PER_S).min(0.0);
            let eased = most - (mine - yours);
            let mut spare = eased;
            // Of two on one way the one behind can still stop when the one ahead does.
            if mine * yours > 0.0 && dot(to, axis).abs() > 0.5 {
                let (behind, ahead) = if mine > 0.0 { (mine, yours) } else { (-yours, -mine) };
                spare = spare.min((ahead * ahead + 2.0 * FOLLOW_SHARE * row.side_mps2 * (gap - FOLLOW_LAG_S * (behind - ahead).max(0.0)).max(0.0)).sqrt() - behind);
            }
            if (gap > -CLEAR_M || gap == widest) && best.is_none_or(|b| spare > b.0) {
                best = Some((spare, eased, to));
            }
        }
        if let Some((spare, eased, to)) = best {
            let mps = dot(now, to) + if spare > 0.0 { CLOSES_SHARE * spare } else { spare };
            if dot(own, to) > mps {
                let higher = -dot(r, axis);
                let meets = dot(its, to) < MEETS_MPS && (spare < 0.0 || dot(add(rel, r), to) < dot(room, to.abs())) && dot(to, axis).abs() < 0.5;
                under |= meets && (higher > 1.0 || higher > -1.0 && dot(r, Vector3::new(1.0, 1.0, 1.0)) > 0.0);
            }
            // One that has another behind it slows down a little more than that one could follow: it is the other that keeps its distance.
            if dot(now, to) > 0.0 {
                bounds.push(Bound { to, mps, ahead: true });
            } else {
                bounds.push(Bound { to, mps: dot(now, to) + if eased > 0.0 { LEADS_SHARE * eased } else { eased }, ahead: false });
            }
        }
    }
    if under {
        own = add(own, scale(axis, (UNDER_MPS - dot(own, axis)).max(0.0)));
    }
    // One that the others keep from its axis comes up no higher than the point its rack takes it at, and not past the keel before it is cleared in.
    let keel = if row.hold.is_some() { (row.keel_m + KEEL_ROOM_M - dot(approach_point(row), axis)).max(0.0) } else { 0.0 };
    let along = dot(rel, axis) - keel;
    let last = taken_mps(length(sub(rel, scale(axis, dot(rel, axis)))));
    let stops_m = along + LIFT_LAG_S * dot(now, axis).min(0.0);
    let most = (2.0 * CEILING_SHARE * row.side_mps2 * stops_m.max(0.0) + last * last).sqrt() + along.clamp(-BACK_MPS, 0.0);
    bounds.push(Bound { to: scale(axis, -1.0), mps: most, ahead: true });
    // It asks for no more than it can push for now, so that keeping off the others comes before getting on.
    let change = sub(own, now);
    own = add(now, scale(change, (row.side_mps2 * REACH_S / length(change).max(1e-3)).min(1.0)));
    // What keeps it off one may bring it nearer to the next, so it looks at them in turn. One between two others gives way to the one it is
    // going toward: the one behind it slows down by itself.
    for turn in 0..ROUNDS {
        let mut held = true;
        for bound in &bounds {
            let over = dot(own, bound.to) - bound.mps;
            if over > 0.01 && (bound.ahead || turn < ROUNDS / 2) {
                own = sub(own, scale(bound.to, over));
                held = false;
            }
        }
        if held {
            break;
        }
    }
    add(round(p), xform(&carrier.basis, own))
}

/// Whether the rack takes a ship at `p` that moves `mps` against the carrier.
pub fn at_hand(row: &Row, p: Vector3, mps: f32) -> bool {
    let rel = sub(p, approach_point(row));
    let along = dot(rel, far_axis(row));
    along < NEAR_M && length(sub(rel, scale(far_axis(row), along))) < TAKE_M && mps < TAKE_MPS
}

/// How long it takes from a place `far_m` below its rack, coming up with `mps`, until it hangs there, slowing down with `STOP_MPS2` at the end, s.
pub fn draw_s(far_m: f32, mps: f32) -> f64 {
    let (far, v, a) = (f64::from(far_m), f64::from(mps), f64::from(STOP_MPS2));
    (((v * v + 6.0 * a * far).max(0.0).sqrt() - v) / a).max(1.0)
}

// The cubic from a place `from` off its end, moving with `v`, to rest there in `time_s`: what is left of the way `age_s` into it, and its velocity.
fn eased(from: Vector3, v: Vector3, age_s: f64, time_s: f64) -> (Vector3, Vector3) {
    let u = (age_s / time_s).clamp(0.0, 1.0);
    let left = 2.0 * u * u * u - 3.0 * u * u + 1.0;
    let drift = u * u * u - 2.0 * u * u + u;
    (
        add(scale(from, left as f32), scale(v, (drift * time_s) as f32)),
        add(scale(from, (6.0 * u * (u - 1.0) / time_s) as f32), scale(v, (3.0 * u * u - 4.0 * u + 1.0) as f32)),
    )
}

/// Where a ship its rack has taken is now (the carrier's frame), how it sits and its velocity: on from the place and the velocity it was taken with.
pub fn drawn_in(row: &Row) -> (Vector3, Basis, Vector3) {
    let v = row.draw.map_or(Vector3::ZERO, |d| d.velocity);
    let end = docked_origin(row, 0.0);
    let from = sub(row.start_position, end);
    let split = |a: Vector3| {
        let up = scale(row.out_axis, dot(a, row.out_axis));
        (up, sub(a, up))
    };
    let ((from_up, from_off), (v_up, v_off)) = (split(from), split(v));
    let straight_s = f64::from(STRAIGHT_SHARE) * row.capture_s;
    let (up, up_v) = eased(from_up, v_up, row.age_s, row.capture_s);
    let (off, off_v) = eased(from_off, v_off, row.age_s, straight_s);
    let t = (row.age_s / straight_s).clamp(0.0, 1.0);
    let turned = (t * t * (3.0 - 2.0 * t)) as f32;
    (add(end, add(up, off)), blend(&row.start_basis, &row.cradle_basis, turned), add(up_v, off_v))
}
