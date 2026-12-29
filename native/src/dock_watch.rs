//! What a carrier's docking rows see round them: the big hulls of the core's rows and the pieces of wrecks. A launch asks whether its
//! way out is clear (`way_is_clear`), and every tick (`watch`) the launches under way hear of what comes across their lanes, the fighters
//! coming home are steered off what they would fly into, and those whose lane in is met are named. The maths is
//! `dock_kernels::ahead` and the pilots' own way out. Every speed here is the World frame's own: the rows' of ships and
//! still things alike, and so the pieces' too.
use godot::classes::PhysicsServer3D;
use godot::prelude::*;

use crate::brain::{ScsBrains, capability_of};
use crate::brain_behaviours::Ship;
use crate::brain_behaviours::way_out::{Around, Body, WayOut, Wish};
use crate::dock_kernels::{self as dk, Carrier, ahead};
use crate::dock_rows::ScsDockRows;
use crate::rows::Rows;
use crate::v3::{sub, xform_inv};

/// How often a fighter's lane is looked along, s.
const LOOK_S: f64 = 0.1;

/// What the watch keeps of a fighter: what it can do, its way out and when its lane is next looked along.
#[derive(Default)]
pub(crate) struct Lookout {
    /// Where the rows have it fly to now (World).
    pub(crate) aim: Vector3,
    ship: Ship,
    out: WayOut,
    next_s: f64,
    met: bool,
}

// Where the carrier `body` is and how it flies.
fn carrier_of(server: &mut Gd<PhysicsServer3D>, body: Rid) -> Option<Carrier> {
    let c = body.is_valid().then(|| server.body_get_direct_state(body)).flatten()?;
    let t = c.get_transform();
    Some(Carrier {
        position: t.origin,
        basis: t.basis.orthonormalized(),
        velocity: c.get_linear_velocity(),
        spin: c.get_angular_velocity(),
        swinging: false,
        thrust: Vector3::ZERO,
    })
}

/// The rows a craft on its way home is steered round.
#[derive(Default)]
struct Near {
    /// The big hulls, and those of them that are not the carrier's own.
    all: Vec<i32>,
    others: Vec<i32>,
    craft: Vec<i32>,
}

impl Near {
    fn of(rows: &Rows, own: i64) -> Near {
        let mut near = Near::default();
        for j in 0..rows.roles.len() {
            if rows.surface(j).is_some() {
                near.all.push(j as i32);
                if !rows.is_part_of(j, own) {
                    near.others.push(j as i32);
                }
            } else if rows.rigid[j] {
                near.craft.push(j as i32);
            }
        }
        near
    }
}

fn launches(phase: i32) -> bool {
    matches!(phase, dk::PHASE_LIFT | dk::PHASE_LAUNCH | dk::PHASE_CLEAR)
}

#[godot_api(secondary)]
impl ScsDockRows {
    /// What the craft `key` can do (`PilotWire.native_capability`) and its radius, m: it is steered off big hulls on its way home.
    #[func]
    fn set_pilot(&mut self, key: i64, capability: PackedFloat64Array, radius: f64) {
        if let Some(i) = self.keys.iter().position(|&k| k == key) {
            let ship = Ship { capability: capability_of(&capability), radius, tie_hash: i as i64, ..Ship::default() };
            self.lookouts[i] = Lookout { ship, ..Lookout::default() };
        }
    }

    /// Whether nothing big lies across the way out of the craft `key`, of `radius` m, launched now from the carrier `carrier` (body id
    /// `own`): no hull of `host`'s core but the carrier's own, no piece of a wreck. True without a core.
    #[func]
    fn way_is_clear(&self, key: i64, host: Option<Gd<ScsBrains>>, carrier: Rid, own: i64, radius: f64) -> bool {
        let mut server = PhysicsServer3D::singleton();
        let (Some(i), Some(host), Some(c)) = (self.keys.iter().position(|&k| k == key), host, carrier_of(&mut server, carrier)) else {
            return true;
        };
        let host = host.bind();
        let Some(core) = host.core.as_ref() else {
            return true;
        };
        let (core, wrecks) = (core.bind(), host.wreckage.rows(Vector3::ZERO));
        let hulls = ahead::hulls_about(&core.rows, &wrecks, own, c.position);
        !ahead::met_out(&self.rows[i], &c, c.position, radius, &hulls)
    }

    /// Whether a craft of `radius` m at `at` that moves with `velocity` (World) meets a big hull or a piece of a wreck in the next `far_s`
    /// s, but those of body `own`.
    #[func]
    fn way_is_open(host: Option<Gd<ScsBrains>>, own: i64, at: Vector3, velocity: Vector3, far_s: f64, radius: f64) -> bool {
        let Some(host) = host else {
            return true;
        };
        let host = host.bind();
        let Some(core) = host.core.as_ref() else {
            return true;
        };
        let (core, wrecks) = (core.bind(), host.wreckage.rows(Vector3::ZERO));
        !ahead::met_straight(at, velocity, far_s, radius, &ahead::hulls_about(&core.rows, &wrecks, own, at))
    }

    /// One tick's look round for the carrier `carrier` (body id `own`). A launch under way whose lane is met is held back or let go by its
    /// next step. `keys` are the craft flying home with the velocities they are to hold (`wanted`, World). Returns `[velocities, met, lined]`:
    /// those velocities, a craft's own way out in place of one that would take it into a hull, the keys of the craft whose way straight in
    /// is met, and of those cleared in to a bay and on its lane.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn watch(&mut self, host: Option<Gd<ScsBrains>>, carrier: Rid, own: i64, keys: PackedInt64Array, wanted: PackedVector3Array,
            delta: f64) -> VarArray {
        self.clock_s += delta;
        let now_s = self.clock_s;
        let mut out_v = wanted.clone();
        let mut met = PackedInt64Array::new();
        let mut lined = PackedInt64Array::new();
        let mut server = PhysicsServer3D::singleton();
        if let (Some(host), Some(c)) = (host, carrier_of(&mut server, carrier))
            && let host = host.bind()
            && let Some(core) = host.core.as_ref()
        {
            let core = core.bind();
            let rows = &core.rows;
            let swinging = self.swinging;
            // What is round the carrier is read only for a craft on its way: most ticks every one is out or on its place.
            let coming = self.rows.iter().any(|row| row.phase == dk::PHASE_RETURN);
            let looking = self
                .rows
                .iter()
                .zip(&self.lookouts)
                .any(|(row, look)| now_s >= look.next_s && (row.phase == dk::PHASE_RETURN || launches(row.phase)));
            let wrecks = if coming || looking { host.wreckage.rows(Vector3::ZERO) } else { Rows::default() };
            let about = if looking { ahead::hulls_about(rows, &wrecks, own, c.position) } else { Vec::new() };
            let near = if coming { Near::of(rows, own) } else { Near::default() };
            for i in 0..self.rows.len() {
                let (row, look) = (&mut self.rows[i], &mut self.lookouts[i]);
                let looks = now_s >= look.next_s;
                if looks {
                    look.next_s = now_s + LOOK_S;
                }
                let state = if row.phase == dk::PHASE_RETURN || row.phase == dk::PHASE_CLEAR {
                    server.body_get_direct_state(self.bodies[i].0)
                } else {
                    None
                };
                let at = state.as_ref().map_or(c.position, |s| s.get_transform().origin);
                if launches(row.phase) && looks {
                    row.barred = ahead::met_out(row, &c, at, look.ship.radius, &about);
                }
                let (Some(state), Some(k)) = (state, keys.as_slice().iter().position(|&k| k == self.keys[i])) else {
                    continue;
                };
                if row.phase != dk::PHASE_RETURN {
                    continue;
                }
                if looks {
                    look.met = ahead::met_in(row, &c, at, f64::from(self.bodies[i].1), look.ship.radius, &about);
                }
                if look.met {
                    met.push(self.keys[i]);
                }
                let body = Body { now_s, position: at, basis: state.get_transform().basis, velocity: state.get_linear_velocity() };
                // The rows fly it round its own carrier, and out of its sweep while it swings about: that is met only where the craft comes too
                // fast to stop short of where it is bound.
                let own_s = ahead::there_in_s(look.aim, at, sub(wanted[k], c.velocity));
                let wish = Wish { velocity: wanted[k], all_out: false, goes_round: false, alone: true, home: Some((own, own_s)) };
                let in_lane = dk::in_lane(row, xform_inv(&c.basis, sub(at, c.position)));
                if in_lane && row.bay {
                    lined.push(self.keys[i]);
                }
                let own_row = usize::try_from(core.row_of_id(self.keys[i])).unwrap_or(usize::MAX);
                let hulls = if in_lane || swinging { &near.others } else { &near.all };
                let around = Around { rows, own_row, hulls, craft: &near.craft, others: &[&wrecks], exempt_id: 0 };
                if let Some(v) = look.out.steer(&around, &body, &look.ship, &wish) {
                    out_v[k] = v;
                }
            }
        }
        let mut out = VarArray::new();
        out.push(&out_v.to_variant());
        out.push(&met.to_variant());
        out.push(&lined.to_variant());
        out
    }
}
