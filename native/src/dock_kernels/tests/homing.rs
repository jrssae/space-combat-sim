// Fighters on their own engines flown home by the rows, as the dock steers them (`CarrierPads.steer`), from anywhere and at any speed: none
// may run into its own carrier.
use std::collections::HashMap;
use std::sync::Arc;

use super::super::*;
use crate::brain_behaviours::Ship;
use crate::brain_behaviours::way_out::{Around, Body, WayOut, Wish};
use crate::brain_maths::Capability;
use crate::rows::{ROLE_SURFACE, Rows};
use crate::surface::from_packed;
use crate::v3::rotated;

pub(super) const DT: f64 = 1.0 / 60.0;
// A Starfury: its mains and retros, its side thrusters, m/s2, and how fast it turns, rad/s.
pub(super) const MAIN: f32 = 30.0;
pub(super) const SIDE: f32 = 15.0;
const RATE: f32 = 1.05;

// An Omega: a long hull with a drum round its middle.
pub(super) fn hits_hull(p: Vector3) -> bool {
    let beside = (p.x * p.x + p.y * p.y).sqrt();
    (p.z > -590.0 && p.z < 929.0 && beside < 115.0) || ((p.z + 76.0).abs() < 110.0 && beside < 320.0)
}
pub(super) const SHELL_M: f32 = 933.0;

// The same as the core has it, two boxes.
pub(super) fn omega() -> Rows {
    let mut rows = Rows::default();
    let volume = |z: f64, half: [f64; 3]| [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, z, half[0], half[1], half[2]];
    let volumes = [volume(170.0, [115.0, 115.0, 760.0]), volume(-76.0, [320.0, 320.0, 110.0])].concat();
    rows.body_ids.push(1);
    rows.ids.push(1);
    rows.positions.push(Vector3::ZERO);
    rows.velocities.push(Vector3::ZERO);
    rows.bases.push(Basis::IDENTITY);
    rows.angular.push(Vector3::ZERO);
    rows.radii.push(1000.0);
    rows.roles.push(ROLE_SURFACE);
    rows.surfaces = Some(Arc::new(HashMap::from([(1, Arc::new(from_packed(&volumes, 0.0)))])));
    rows
}

pub(super) fn starfury() -> Ship {
    let (main, side) = (f64::from(MAIN), f64::from(SIDE));
    let turn = Vector3::new(RATE, RATE, 1.5);
    Ship { capability: Capability { a_main: main, a_retro: main, a_rcs_x: side, a_rcs_y: side, rate_max: turn, alpha_max: scale(turn, 3.0) }, radius: 10.0, ..Ship::default() }
}

fn omega_row(hold: bool) -> Row {
    let mut row = Row::bay(PHASE_RETURN, Vector3::new(0.0, -3.0, -484.0), Basis::IDENTITY, Vector3::new(0.0, 0.0, -1.0), 170.0, 150.0, 0.0, Vector3::ZERO);
    row.hold = hold.then_some(Vector3::new(0.0, 77.0, -694.0));
    row
}

pub(super) struct Craft {
    pub(super) at: Vector3,
    pub(super) v: Vector3,
    pub(super) basis: Basis,
}

impl Craft {
    // At `at` with `v`, its nose the way it goes.
    pub(super) fn bound(at: Vector3, v: Vector3) -> Craft {
        let back = scale(normalized(v), -1.0);
        let right = normalized(cross(Vector3::new(0.1, 1.0, 0.05), back));
        Craft { at, v, basis: Basis::from_cols(right, cross(back, right), back) }
    }

    // One tick of `CarrierPads.steer` to `wanted`, its nose on the change or on `course`; one that `dodges`, or is `lined` up on its lane with its nose
    // held, pushes with all it has. `lead` is what its carrier gains by its thrust in a second.
    pub(super) fn steer(&mut self, wanted: Vector3, course: Vector3, dodges: bool, lined: bool, lead: Vector3) {
        let turns = length(sub(wanted, self.v)) > 30.0;
        let change = sub(add(wanted, lead), self.v);
        let nose = normalized(if turns { change } else if length(lead) > 0.5 * SIDE { lead } else { course });
        let ahead = scale(col_c(&self.basis), -1.0);
        let axis = cross(ahead, nose);
        let angle = libm::atan2(f64::from(length(axis)), f64::from(dot(ahead, nose))) as f32;
        if length(axis) > 1e-4 {
            let turn = (2.5 * angle).min(RATE) * DT as f32;
            let axis = normalized(axis);
            self.basis = Basis::from_cols(rotated(self.basis.col_a(), axis, turn), rotated(self.basis.col_b(), axis, turn), rotated(self.basis.col_c(), axis, turn));
        }
        let own = xform_inv(&self.basis, change);
        let off = libm::atan2(f64::from((own.x * own.x + own.y * own.y).sqrt()), f64::from(-own.z)).to_degrees();
        let along = if dodges || (lined && !turns) || off < 12.0 || off > 150.0 { own.z.clamp(-MAIN, MAIN) } else { 0.0 };
        let push = Vector3::new(own.x.clamp(-SIDE, SIDE), own.y.clamp(-SIDE, SIDE), along);
        self.v = add(self.v, scale(xform(&self.basis, push), DT as f32));
        self.at = add(self.at, scale(self.v, DT as f32));
    }
}

// Flies one home for `seconds` to a carrier that yaws at `yaw` rad/s: where it hit the hull (the carrier's frame) and when, and how far
// from where it is bound it ended.
fn home(row: &mut Row, mut craft: Craft, yaw: f32, seconds: f64) -> (Option<(f64, Vector3, f32)>, f32) {
    let mut c = Carrier { spin: Vector3::new(0.0, yaw, 0.0), position: Vector3::ZERO, basis: Basis::IDENTITY, velocity: Vector3::ZERO, swinging: false, thrust: Vector3::ZERO };
    let (mut rows, wrecks, ship, mut out) = (omega(), Rows::default(), starfury(), WayOut::default());
    rows.angular[0] = c.spin;
    let mut t = 0.0;
    while t < seconds {
        let (s, k) = (libm::sinf(yaw * t as f32), libm::cosf(yaw * t as f32));
        c.basis = Basis::from_cols(Vector3::new(k, 0.0, -s), Vector3::new(0.0, 1.0, 0.0), Vector3::new(s, 0.0, k));
        let o = step_row(row, &c, craft.at, craft.v, MAIN, SHELL_M, DT);
        let far = ((length(craft.at) - 400.0) / 400.0).clamp(0.0, 1.0);
        let wanted = sub(o.velocity, scale(cross(c.spin, craft.at), far));
        rows.bases[0] = c.basis;
        let own_s = ahead::there_in_s(o.position, craft.at, wanted);
        let wish = Wish { velocity: wanted, all_out: false, goes_round: false, alone: true, home: Some((1, own_s)) };
        let body = Body { now_s: t, position: craft.at, basis: craft.basis, velocity: craft.v };
        let own: &[i32] = if in_lane(row, xform_inv(&c.basis, craft.at)) { &[] } else { &[0] };
        let dodge = out.steer(&Around::hulls(&rows, own, &[&wrecks]), &body, &ship, &wish);
        let wanted = dodge.unwrap_or(wanted);
        craft.steer(wanted, scale(col_c(&o.basis), -1.0), dodge.is_some(), own.is_empty(), Vector3::ZERO);
        let local = xform_inv(&c.basis, craft.at);
        if hits_hull(local) {
            return (Some((t, local, length(craft.v))), 0.0);
        }
        t += DT;
    }
    let bound = row.hold.unwrap_or_else(|| approach_point(row));
    (None, length(sub(xform_inv(&c.basis, craft.at), bound)))
}

// A spread of numbers 0 to 1, the same every run.
pub(super) fn some(seed: u32) -> f32 {
    let mut h = seed.wrapping_mul(0x9E37_79B9);
    h = (h ^ (h >> 15)).wrapping_mul(0x85EB_CA6B);
    h = (h ^ (h >> 13)).wrapping_mul(0xC2B2_AE35);
    ((h ^ (h >> 16)) % 100_000) as f32 / 100_000.0
}

fn way(seed: u32) -> Vector3 {
    let (z, a) = (2.0 * some(seed) - 1.0, std::f32::consts::TAU * some(seed + 1));
    let r = (1.0 - z * z).sqrt();
    Vector3::new(r * libm::cosf(a), r * libm::sinf(a), z)
}

// Flies `count` fighters home from all round, 1700 m to 4000 m off at up to 250 m/s, most of them toward the carrier, to a place to wait
// and straight in, the carrier still and turning; the ones that ran into it.
fn sweep(count: u32) -> Vec<String> {
    let mut met = Vec::new();
    for (hold, yaw) in [(true, 0.0), (true, 0.05), (true, 0.1), (false, 0.0), (false, 0.05), (false, 0.1)] {
        for k in 0..count {
            let seed = 10 * k;
            let from = way(seed);
            let to = normalized(add(scale(from, -1.0), scale(way(seed + 3), 0.6)));
            let (hit, off) = home(&mut omega_row(hold), Craft::bound(scale(from, 1700.0 + 2300.0 * some(seed + 2)), scale(to, 250.0 * some(seed + 5))), yaw, 90.0);
            if let Some((t, p, mps)) = hit {
                met.push(format!("{k} hold {hold} yaw {yaw}: met at {t:.1} s, {p:?}, {mps:.0} m/s"));
            }
            assert!(yaw > 0.0 || off < 30.0, "{k} hold {hold}: still {off:.0} m off after 90 s");
        }
    }
    met
}

#[test]
fn a_fighter_called_home_from_anywhere_never_runs_into_its_carrier() {
    assert_eq!(sweep(25), Vec::<String>::new());
}

#[test]
#[ignore = "a wide sweep, half a minute"]
fn hardly_one_of_many_does() {
    let met = sweep(500);
    assert!(met.len() <= 3, "of 3000: {met:?}");
}

#[test]
fn a_fighter_too_fast_to_stop_short_of_its_carrier_flies_past_it() {
    // Called home in the middle of a pass at the carrier's ends: planning to slow down alone would put all of these into it.
    for (at, v) in [
        (Vector3::new(341.0, -395.0, 1475.0), Vector3::new(-98.0, 124.0, -107.0)),
        (Vector3::new(486.0, -326.0, -1554.0), Vector3::new(-50.0, -20.0, 236.0)),
        (Vector3::new(60.0, 0.0, 1700.0), Vector3::new(0.0, 0.0, -230.0)),
    ] {
        for hold in [true, false] {
            let (hit, _) = home(&mut omega_row(hold), Craft::bound(at, v), 0.0, 60.0);
            assert!(hit.is_none(), "from {at:?} at {v:?}: {hit:?}");
        }
    }
}
