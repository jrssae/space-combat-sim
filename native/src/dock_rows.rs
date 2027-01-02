// A carrier's docking rows for GDScript (M10-T19): the fighters one carrier is launching, calling back or drawing in, each
// keyed by its body. The maths is `dock_kernels`; GDScript (`CarrierDock`) owns the ships and applies what a step returns.
// M10-T17: a capital's hangar steps its rows with `step_bodies` instead, on the main thread: the rows read their bodies and
// the carrier from the physics server and place the bodies they hold themselves, so GDScript only hears events and steers
// the craft flying home.
// gdext's class derive writes `base: base` in the code it generates for this module.
#![allow(clippy::redundant_field_names)]
use godot::classes::PhysicsServer3D;
use godot::classes::physics_server_3d::BodyState;
use godot::prelude::*;

use crate::dock_kernels::draw::{self, Draw};
use crate::dock_kernels::lane::Bend;
use crate::dock_kernels::{self as dk, Carrier, Row};
use crate::dock_watch::Lookout;
use crate::off_hull::{self, Hull};
use crate::v3::{add, col_c, dot, length, neg, normalized, scale, sub, xform, xform_inv};

/// The time a carrier's gain in turning is evened out over, s, and the share of its side thrust a warship is trusted with beside it.
const GAIN_SMOOTH_S: f64 = 0.2;
const PUSH_SHARE: f32 = 0.8;
/// Two warships whose noses point as nearly the carrier's way as this lie side by side.
const ABREAST_COS: f32 = 0.97;

/// The docking rows of one carrier.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsDockRows {
    base: Base<RefCounted>,
    pub(crate) keys: Vec<i64>,
    pub(crate) rows: Vec<Row>,
    // Per row, the body `step_bodies` reads and places (invalid: none given) and what it brakes with, m/s2.
    pub(crate) bodies: Vec<(Rid, f32)>,
    // Per row, what the watch for big hulls keeps (`dock_watch`), and that watch's own clock, s.
    pub(crate) lookouts: Vec<Lookout>,
    pub(crate) clock_s: f64,
    // The carrier's craft out, by key: the ones its rows fly keep clear of all of them.
    out: Vec<(i64, Rid)>,
    // Whether the carrier turns too fast to be followed now.
    pub(crate) swinging: bool,
    // What the carrier gains by its engines, World frame, m/s2.
    thrust: Vector3,
    // The carrier's hull its warships keep off, the fastest it turns, rad/s, and what its spin gains, rad/s2, from the spin it had last.
    hull: Option<(Hull, f32)>,
    spin: Vector3,
    gain: Vector3,
}

impl ScsDockRows {
    // Released and docked rows leave the table.
    fn drop_finished(&mut self, events: &[i32]) {
        for i in (0..events.len()).rev() {
            if events[i] == dk::EVENT_RELEASED || events[i] == dk::EVENT_DOCKED {
                self.keys.remove(i);
                self.rows.remove(i);
                self.bodies.remove(i);
                self.lookouts.remove(i);
            }
        }
    }
}

#[godot_api]
impl ScsDockRows {
    /// Puts the fighter `key` under the dock's control in `phase` (0 launch, 1 return) on a cradle given in the carrier's
    /// frame; `rest` is the point of the fighter that meets the pad. A key already there is replaced.
    #[func]
    fn add(&mut self, key: i64, phase: i32, cradle_position: Vector3, cradle_basis: Basis, approach_m: f32, rest: Vector3) {
        self.remove(key);
        self.keys.push(key);
        self.rows.push(Row::new(phase, cradle_position, cradle_basis, approach_m, rest));
        self.bodies.push((Rid::Invalid, 0.0));
        self.lookouts.push(Lookout::default());
    }

    /// Puts the fighter `key` under a bay's control (M10-T17): it rests at `position` (the bay's floor point, the carrier's
    /// frame) with attitude `basis`, launches along `out_axis` for `launch_m` and returns to `approach_m` out along it; with
    /// `lift_m` over 0 a lift brings it up from that far below the floor first, and takes it down after a capture.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn add_bay(&mut self, key: i64, phase: i32, position: Vector3, basis: Basis, out_axis: Vector3, approach_m: f32, launch_m: f64,
            lift_m: f32, rest: Vector3) {
        self.remove(key);
        self.keys.push(key);
        self.rows.push(Row::bay(phase, position, basis, out_axis, approach_m, launch_m, lift_m, rest));
        self.bodies.push((Rid::Invalid, 0.0));
        self.lookouts.push(Lookout::default());
    }

    /// The body (a physics server RID) of the craft `key`, which `step_bodies` reads and places, and what it brakes with
    /// on its way home and pushes sideways with, m/s2.
    #[func]
    fn set_body(&mut self, key: i64, body: Rid, brake_mps2: f32, side_mps2: f32) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.bodies[i] = (body, brake_mps2);
            self.rows[i].side_mps2 = side_mps2;
        }
    }

    /// The craft `key` is a warship of a carrier whose keel lies `keel_m` out along its way out: it keeps `room_m` from the others, and off the hull (`set_hull`) on its way to its hold place.
    #[func]
    fn set_room(&mut self, key: i64, room_m: f32, keel_m: f32) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            let row = &mut self.rows[i];
            row.room_m = room_m;
            row.keel_m = keel_m + off_hull::ROOM_M;
        }
    }

    /// The rack of the warship `key` pulls it in with `pull_mps2`: all of it within `full_m` of its approach point, nothing from `none_m` on.
    /// `size` is the ship's box. After `set_body`; whoever flies the ship gives it that much more push.
    #[func]
    fn set_pull(&mut self, key: i64, pull_mps2: f32, full_m: f32, none_m: f32, size: Vector3) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            let row = &mut self.rows[i];
            row.draw = Some(Draw { pull_mps2, full_m, none_m, own_mps2: row.side_mps2, size, velocity: Vector3::ZERO });
        }
    }

    /// The carrier's hull: the middle of its box in its own frame, half the box, and the fastest it turns, rad/s.
    #[func]
    fn set_hull(&mut self, middle: Vector3, half: Vector3, most_rad: f32) {
        self.hull = Some((Hull::new(middle, half), most_rad));
    }

    /// The carrier's hull reaches `prow_m` out past the approach point of `key`, beside its lane.
    #[func]
    fn set_prow(&mut self, key: i64, prow_m: f32) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].prow_m = prow_m;
        }
    }

    /// The lane of `key` turns `corner_m` out from its place and goes on along `way` (the carrier's frame), the corner rounded with `round_m`.
    #[func]
    fn set_bend(&mut self, key: i64, corner_m: f64, way: Vector3, round_m: f64) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].bend = Bend::new(self.rows[i].out_axis, corner_m, way, round_m);
        }
    }

    /// The craft of `key` stands `offset` from its place in the lane (the carrier's frame): it comes over from there, or goes back there.
    #[func]
    fn set_stand(&mut self, key: i64, offset: Vector3) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].set_stand(offset);
        }
    }

    /// The place `along_m` out on a lane that leaves along `out` and bends as `set_bend`'s, against where it starts, and the turn of the way it
    /// runs there from `out`. A `corner_m` of 0: a straight lane.
    #[func]
    fn lane_at(out: Vector3, corner_m: f64, way: Vector3, round_m: f64, along_m: f32) -> Transform3D {
        let out = normalized(out);
        let (origin, basis) = Bend::new(out, corner_m, way, round_m).map_or((out * along_m, Basis::IDENTITY), |b| b.at(out, along_m));
        Transform3D::new(basis, origin)
    }

    /// How far out along such a lane the place nearest to `rel` lies, `rel` against where the lane starts.
    #[func]
    fn lane_along(out: Vector3, corner_m: f64, way: Vector3, round_m: f64, rel: Vector3) -> f64 {
        let out = normalized(out);
        Bend::new(out, corner_m, way, round_m).map_or_else(|| f64::from(rel.dot(out)), |b| b.along(out, rel))
    }

    /// The launch of `key` flies straight on for `straight_m` past its push, then along `way` (the carrier's frame) for `distance_m`,
    /// before it is let go.
    #[func]
    fn set_run_out(&mut self, key: i64, way: Vector3, distance_m: f64, straight_m: f64) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].set_run_out(way, distance_m, straight_m);
        }
    }

    /// The returning fighter `key` flies to `point` (the carrier's frame) and waits there until `clear_in`; its way round the
    /// carrier lies `further_m` further out than the nearest one.
    #[func]
    fn hold_at(&mut self, key: i64, point: Vector3, further_m: f32) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].hold = Some(point);
            self.rows[i].further_m = further_m;
        }
    }

    /// The way of the returning fighter `key` round the carrier lies `further_m` further out than the nearest one.
    #[func]
    fn set_further(&mut self, key: i64, further_m: f32) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].further_m = further_m;
        }
    }

    /// How the carrier flies: whether it turns too fast for its craft to follow (those coming home stand off outside its hull
    /// meanwhile), and what it gains by its engines, World frame, m/s2.
    #[func]
    fn set_motion(&mut self, swinging: bool, thrust: Vector3) {
        self.swinging = swinging;
        self.thrust = thrust;
    }

    /// The fighter `key` comes in from its hold place.
    #[func]
    fn clear_in(&mut self, key: i64) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].hold = None;
        }
    }

    /// The craft `key` is out from the carrier: every fighter the rows fly keeps clear of its body until `forget_out`.
    #[func]
    fn keep_clear_of(&mut self, key: i64, body: Rid) {
        self.forget_out(key);
        self.out.push((key, body));
    }

    #[func]
    fn forget_out(&mut self, key: i64) {
        self.out.retain(|&(k, _)| k != key);
    }

    /// Lets the fighter `key` go; false when it was not there.
    #[func]
    fn remove(&mut self, key: i64) -> bool {
        match self.keys.iter().position(|&k| k == key) {
            Some(i) => {
                self.keys.remove(i);
                self.rows.remove(i);
                self.bodies.remove(i);
                self.lookouts.remove(i);
                true
            }
            None => false,
        }
    }

    /// The cradle takes a returning fighter from where it is (the carrier's frame).
    #[func]
    fn begin_capture(&mut self, key: i64, position: Vector3, basis: Basis) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].begin_capture(position, basis);
        }
    }

    /// The rack takes the warship it pulls in from where it is, moving with `velocity` (the carrier's frame).
    #[func]
    fn begin_draw(&mut self, key: i64, position: Vector3, basis: Basis, velocity: Vector3) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].begin_draw(position, basis, velocity);
        }
    }

    /// The lift takes the fighter `key`, waiting on a bay's floor, down to the hangar deck (M10-T17).
    #[func]
    fn begin_lower(&mut self, key: i64) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            self.rows[i].begin_lower();
        }
    }

    #[func]
    fn clear(&mut self) {
        self.keys.clear();
        self.rows.clear();
        self.bodies.clear();
        self.lookouts.clear();
    }

    #[func]
    fn count(&self) -> i64 {
        self.rows.len() as i64
    }

    /// The fighters in row order: the order `step` answers in.
    #[func]
    fn keys(&self) -> PackedInt64Array {
        PackedInt64Array::from(self.keys.as_slice())
    }

    /// The phase of `key` (0 launch, 1 return, 2 capture, 3 lift, 4 lower, 5 waiting on a bay's floor, 6 running out), -1 when it is not there.
    #[func]
    fn phase_of(&self, key: i64) -> i32 {
        self.keys.iter().position(|&k| k == key).map_or(-1, |i| self.rows[i].phase)
    }

    /// One tick of every row. The carrier's pose, velocity and spin and each fighter's `positions`, `velocities` and
    /// braking (`brakes`, m/s2) are World-frame, in row order. Returns `[events, positions, velocities, x, y, z]`: per
    /// row its event (0 none, 1 released, 2 at its approach point, 3 docked, 4 lifted to the bay's floor, 5 in a bay waiting for its lift, 6 past the mouth on its run out), the pose to set (launch, capture) or the
    /// point flown to (return), the velocity to set or to hold, and the attitude's three axes. Released and docked rows
    /// are gone after the step. A fighter flying home keeps clear of the other rows' as a hangar's does.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn step(
        &mut self,
        delta: f64,
        carrier_position: Vector3,
        carrier_basis: Basis,
        carrier_velocity: Vector3,
        carrier_spin: Vector3,
        shell_m: f32,
        positions: PackedVector3Array,
        velocities: PackedVector3Array,
        brakes: PackedFloat32Array,
    ) -> VarArray {
        let n = self.rows.len();
        let mut out = VarArray::new();
        if positions.len() != n || velocities.len() != n || brakes.len() != n {
            godot_error!("ScsDockRows.step: {} rows but {} positions, {} velocities, {} brakes; nothing stepped", n, positions.len(),
                velocities.len(), brakes.len());
            return out;
        }
        let carrier = Carrier { position: carrier_position, basis: carrier_basis, velocity: carrier_velocity, spin: carrier_spin, swinging: self.swinging, thrust: self.thrust };
        let (p, v, b) = (positions.as_slice(), velocities.as_slice(), brakes.as_slice());
        let mut events = Vec::with_capacity(n);
        let mut at = Vec::with_capacity(n);
        let mut vel = Vec::with_capacity(n);
        let (mut xs, mut ys, mut zs) = (Vec::with_capacity(n), Vec::with_capacity(n), Vec::with_capacity(n));
        let mut others: Vec<(Vector3, Vector3)> = Vec::with_capacity(n);
        for i in 0..n {
            let flying = self.rows[i].phase == dk::PHASE_RETURN;
            let o = dk::step_row(&mut self.rows[i], &carrier, p[i], v[i], b[i], shell_m, delta);
            self.lookouts[i].aim = o.position;
            events.push(o.event);
            at.push(o.position);
            vel.push(if flying {
                others.clear();
                others.extend((0..n).filter(|&k| k != i).map(|k| (p[k], v[k])));
                dk::keep_off(&self.rows[i], &carrier, p[i], v[i], o.velocity, &others)
            } else {
                o.velocity
            });
            xs.push(o.basis.col_a());
            ys.push(o.basis.col_b());
            zs.push(o.basis.col_c());
        }
        self.drop_finished(&events);
        out.push(&PackedInt32Array::from(events.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(at.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(vel.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(xs.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(ys.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(zs.as_slice()).to_variant());
        out
    }

    /// One tick of every row whose body was given (`set_body`), the bodies read from and written to the physics server: the
    /// carrier's pose, velocity and spin from `carrier`, a returning craft's place and velocity from its own body; a craft the
    /// rows place (launching, lifted, drawn in, waiting, lowered) is set there with the carrier's spin. Returns `[events, fly_keys, fly_velocities, fly_noses]`: `events` the non-zero
    /// events as key, event pairs in row order (as `step`'s); for every craft flying home or running out its key, the velocity to hold
    /// and the way to face near it (World). Released and docked rows are gone after the step. A row without a body, or with
    /// no carrier, is not stepped.
    #[func]
    fn step_bodies(&mut self, delta: f64, carrier: Rid, shell_m: f32) -> VarArray {
        let mut out = VarArray::new();
        let mut server = PhysicsServer3D::singleton();
        let Some(c) = carrier.is_valid().then(|| server.body_get_direct_state(carrier)).flatten() else {
            return out;
        };
        let t = c.get_transform();
        let carrier = Carrier {
            position: t.origin,
            basis: t.basis.orthonormalized(),
            velocity: c.get_linear_velocity(),
            spin: c.get_angular_velocity(),
            swinging: self.swinging,
            thrust: self.thrust,
        };
        let share = (delta / GAIN_SMOOTH_S).min(1.0) as f32;
        let gained = scale(sub(carrier.spin, self.spin), (1.0 / delta.max(1e-6)) as f32);
        self.gain = add(self.gain, scale(sub(gained, self.gain), share));
        self.spin = carrier.spin;
        let motion = off_hull::Motion {
            at: carrier.position,
            basis: carrier.basis,
            velocity: carrier.velocity,
            spin: carrier.spin,
            gain: self.gain,
            most: self.hull.map_or(0.0, |h| h.1),
        };
        let n = self.rows.len();
        // Where the craft out are, read once: the fighters flown below keep clear of them.
        let mut near: Vec<(i64, Vector3, Vector3)> = Vec::with_capacity(self.out.len());
        // Those among them on their way in to racks that pull, who sit as the carrier does.
        let mut coming: Vec<i64> = Vec::new();
        for &(key, rid) in &self.out {
            if let Some(body) = server.body_get_direct_state(rid) {
                let its = body.get_transform();
                near.push((key, its.origin, body.get_linear_velocity()));
                let row = self.keys.iter().position(|&k| k == key).map(|i| &self.rows[i]);
                if row.is_some_and(|r| r.draw.is_some() && dot(its.basis.col_c(), carrier.basis.col_c()) > ABREAST_COS) {
                    coming.push(key);
                }
            }
        }
        let mut others: Vec<(Vector3, Vector3)> = Vec::with_capacity(near.len());
        let mut events = vec![dk::EVENT_NONE; n];
        let mut pairs = PackedInt64Array::new();
        let mut fly_keys = PackedInt64Array::new();
        let mut fly_v = PackedVector3Array::new();
        let mut fly_nose = PackedVector3Array::new();
        for (i, event) in events.iter_mut().enumerate() {
            let (rid, mut brake_mps2) = self.bodies[i];
            if !rid.is_valid() {
                continue;
            }
            // Only a craft on its own engines is read: the rows place every other one wherever its body was.
            let flying = matches!(self.rows[i].phase, dk::PHASE_RETURN | dk::PHASE_CLEAR);
            let (at, v) = if flying {
                match server.body_get_direct_state(rid) {
                    Some(body) => (body.get_transform().origin, body.get_linear_velocity()),
                    None => continue,
                }
            } else {
                (Vector3::ZERO, Vector3::ZERO)
            };
            if let Some(own) = self.rows[i].draw.filter(|_| flying).map(|d| d.own_mps2) {
                let pull = draw::pull_at(&self.rows[i], xform_inv(&carrier.basis, sub(at, carrier.position)));
                self.rows[i].side_mps2 = own + pull;
                brake_mps2 += pull;
            }
            let o = dk::step_row(&mut self.rows[i], &carrier, at, v, brake_mps2, shell_m, delta);
            self.lookouts[i].aim = o.position;
            *event = o.event;
            if flying {
                let key = self.keys[i];
                others.clear();
                others.extend(near.iter().filter(|c| c.0 != key).map(|c| (c.1, c.2)));
                fly_keys.push(key);
                let row = &self.rows[i];
                let drawn = coming.contains(&key) && draw::comes_in(row, xform_inv(&carrier.basis, sub(at, carrier.position)));
                let fellows: Vec<(Vector3, Vector3)> = near.iter().filter(|c| drawn && c.0 != key && coming.contains(&c.0)).map(|c| (c.1, c.2)).collect();
                if drawn {
                    others.clear();
                    others.extend(near.iter().filter(|c| c.0 != key && !coming.contains(&c.0)).map(|c| (c.1, c.2)));
                }
                let wanted = dk::in_line(row, &carrier, at, o.velocity, o.position, brake_mps2, &others);
                let wanted = dk::keep_off(row, &carrier, at, v, wanted, &others);
                let wanted = match &self.hull {
                    Some((hull, _)) if row.room_m > 0.0 && row.hold.is_some() => {
                        // One sent round the hull first does not fly straight to its place.
                        let straight = row.hold.filter(|&h| length(sub(o.position, add(carrier.position, xform(&carrier.basis, h)))) < 1.0);
                        let clear = off_hull::guard(hull, &motion, at, v, wanted, PUSH_SHARE * row.side_mps2, straight);
                        // On another way it keeps clear of the others all the same.
                        if clear == wanted { wanted } else { dk::keep_off(row, &carrier, at, v, clear, &others) }
                    }
                    _ => wanted,
                };
                let wanted = if row.room_m > 0.0 { dk::hold_apart(row, &carrier, at, wanted, &others) } else { wanted };
                fly_v.push(if drawn { draw::box_apart(row, &carrier, at, v, wanted, &fellows) } else { wanted });
                fly_nose.push(neg(col_c(&o.basis)));
            } else {
                server.body_set_state(rid, BodyState::TRANSFORM, &Transform3D::new(o.basis, o.position).to_variant());
                server.body_set_state(rid, BodyState::LINEAR_VELOCITY, &o.velocity.to_variant());
                server.body_set_state(rid, BodyState::ANGULAR_VELOCITY, &carrier.spin.to_variant());
            }
            if o.event != dk::EVENT_NONE {
                pairs.push(self.keys[i]);
                pairs.push(i64::from(o.event));
            }
        }
        self.drop_finished(&events);
        out.push(&pairs.to_variant());
        out.push(&fly_keys.to_variant());
        out.push(&fly_v.to_variant());
        out.push(&fly_nose.to_variant());
        out
    }

    /// The kernel's numbers, for the tests and the console: launch and capture times (s), release height, capture
    /// radius (m), capture speed (m/s), a lift's time (s) and a bay's entry speed (m/s).
    #[func]
    fn constants(&self) -> PackedFloat64Array {
        PackedFloat64Array::from(
            [dk::LAUNCH_S, dk::CAPTURE_S, dk::RELEASE_M, dk::CAPTURE_RADIUS_M, dk::CAPTURE_MPS, dk::LIFT_S, dk::BAY_ENTRY_MPS].as_slice(),
        )
    }
}
