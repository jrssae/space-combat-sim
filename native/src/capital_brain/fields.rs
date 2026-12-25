//! Asteroid fields as a whole (§22.22). Every capital flies into and through a field and steers round its rocks one by one (`rocks`;
//! by its cross-section, `bends`, where they lie close for its sphere). Only a field too dense for the hull it goes round whole, as it
//! goes round a station (`stations`, which takes such fields' boxes as hulls).
//!
//! - **Too dense** (`too_dense`): between two rocks in its way the hull's cross-section flies less far, on average, than the hull needs
//!   to bend from one line onto the next.
//! - **Bound for a place inside one** (the range it fights its enemy from, its post beside a charge): it goes to the field's edge
//!   nearest that place instead and stays there, its guns and fighters doing the rest.
//! - **Inside one already:** bound for a place in the same field it stays; bound elsewhere it takes a short way out first.
//! - **A way out of the fight that lies inside one** (a gate, a point): it goes in, slowly where the rocks leave no line.
//!
//! Engine-free (the guard in test_sim_core reads this file): plain rows and numbers in, plain numbers out. No randomness.
use godot::builtin::{Basis, Vector3};

use super::bends::stop_m;
use super::gaps;
use super::rocks::PAD_M;
use crate::capital_helm::HelmSpec;
use crate::rows::Rows;
use crate::surface::{box_entry, from_body, into_body};
use crate::v3::{add, col_a, col_b, col_c, dot, length, maxf, minf, normalized, scale, sub};

/// The free run a hull needs between two rocks: so many of its own radii, and so much of the way it flies before it has stopped from
/// `CRUISE_MPS`, on real retros and without.
const NEEDS_RADII: f64 = 1.2;
const NEEDS_STOPS: [f64; 2] = [0.3, 1.0];
const CRUISE_MPS: f64 = 60.0;
/// Rocks stand close to a sphere from this many times its width apart.
const CLOSE: f64 = 1.5;
/// Below this speed, m/s, it goes nowhere.
const MOVING_MPS: f64 = 3.0;
/// The room it keeps from the edge it waits at, as a share of the room it goes round with: past the line that counts as beside it.
const EDGE_ROOM: f64 = 1.2;
/// How much of the way to an edge counts against it, beside how far that edge lies from the place it is bound for.
const TRAVEL_SHARE: f64 = 0.5;
/// The ways out it weighs: its own way bent toward each face by 30, 60 and 90 degrees (cosine, sine).
const BENDS: [(f64, f64); 3] = [(0.866, 0.5), (0.5, 0.866), (0.0, 1.0)];
/// What a bend costs beside the way out's length, and what the way it already flies saves.
const BEND_COST: f64 = 0.5;
const KEPT_SHARE: f64 = 0.85;
const KEPT_COS: f32 = 0.97;

/// A field of rocks that stay where they are: a box round all of them, its middle told from one rock's place (whose row says where
/// the field is now), its axes and half sizes (World), the usual space between two rocks, m, and their size.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Field {
    pub rock: i64,
    pub middle: Vector3,
    pub basis: Basis,
    pub half: [f64; 3],
    pub spacing_m: f64,
    /// How big its rocks are: the root mean square of their radii, m.
    pub rock_m: f64,
}

/// A field where it lies at this think.
#[derive(Clone, Copy, Debug)]
pub struct Placed<'a> {
    pub field: &'a Field,
    at: Vector3,
}

/// Where a ship is bound: the place, how it moves (the rows' frame), and whether it has to go right there.
#[derive(Clone, Copy, Debug)]
pub struct Goal {
    pub at: Vector3,
    pub base: Vector3,
    pub must: bool,
}

/// The fields whose rocks usually lie closer than the sphere of the ship on row `r`, where they lie: each by its rock's row (a rock
/// is a row without a body, so it is looked up by its id).
pub fn close<'a>(fields: &'a [Field], rows: &Rows, r: usize) -> Vec<Placed<'a>> {
    let wide = CLOSE * 2.0 * (rows.radii[r] + PAD_M);
    let mut out = Vec::new();
    for field in fields.iter().filter(|f| wide > f.spacing_m) {
        if let Ok(k) = usize::try_from(rows.row_of_id(field.rock)) {
            out.push(Placed { field, at: add(rows.positions[k], field.middle) });
        }
    }
    out
}

/// Whether a field is too dense for the ship on row `r`, a hull of `spec`, to thread rock by rock: between two rocks in its way its
/// cross-section flies less far, on average, than it needs to bend from one line onto the next. The shares are measured (T154.md).
pub fn too_dense(spec: &HelmSpec, rows: &Rows, r: usize, field: &Field) -> bool {
    let needs_m = NEEDS_RADII * rows.radii[r] + NEEDS_STOPS[usize::from(!spec.retros)] * stop_m(spec, CRUISE_MPS);
    free_run_m(gaps::section(rows, r), field) < needs_m
}

// How far a hull reaching `wide` to its sides and `high` up and down flies through a field between two rocks in its way, m, on average.
fn free_run_m((wide, high): (f64, f64), field: &Field) -> f64 {
    let room = PAD_M + field.rock_m;
    field.spacing_m * field.spacing_m * field.spacing_m / (4.0 * (wide + room) * (high + room))
}

/// Whether a place lies in one of `fields`, or within `room` m of it.
pub fn stands_in(fields: &[Placed], at: Vector3, room: f64) -> bool {
    fields.iter().any(|f| f.outside_m(at) <= room)
}

/// The course (bow, velocity in the rows' frame, how far it goes) of the ship on row `r` told `heading` and `wish`
/// for `to_go` m, bound for `goal` if it has a place to go to: as told, but out of the `fields` it stands in and to the edge of
/// one its goal lies in. A field it has to enter leaves `fields`. It closes on an edge at `most_mps`, settling over `arrive_s`;
/// `previous` is the line it flies now.
pub fn course(
    rows: &Rows,
    r: usize,
    fields: &mut Vec<Placed>,
    goal: Option<Goal>,
    (heading, wish, to_go): (Vector3, Vector3, f64),
    (most_mps, arrive_s): (f64, f64),
    previous: Option<Vector3>,
) -> (Vector3, Vector3, f64) {
    let at = rows.positions[r];
    let room = EDGE_ROOM * (rows.radii[r] + PAD_M);
    if let Some(goal) = goal {
        if goal.must {
            fields.retain(|f| f.outside_m(goal.at) > room);
        } else if let Some(f) = fields.iter().find(|f| f.outside_m(goal.at) < room) {
            if f.outside_m(at) <= 0.0 {
                return (heading, wish, to_go);
            }
            let (edge, out) = f.edge(goal.at, at, room);
            let way = sub(edge, at);
            let left_m = f64::from(length(way));
            let mps = minf(left_m / maxf(arrive_s, 1.0), most_mps);
            // With what it follows along the edge, never into the field.
            let along = sub(goal.base, scale(out, dot(goal.base, out)));
            let bow = if mps > 0.5 * most_mps { normalized(way) } else { heading };
            return (bow, add(along, scale(normalized(way), mps as f32)), left_m);
        }
    }
    let mps = f64::from(length(wish));
    if mps > MOVING_MPS && let Some(f) = fields.iter().find(|f| f.outside_m(at) <= 0.0) {
        let way = normalized(wish);
        let out = f.way_out(at, way, previous);
        if out != way {
            return (out, scale(out, mps as f32), f64::INFINITY);
        }
    }
    (heading, wish, to_go)
}

impl Placed<'_> {
    fn local(&self, p: Vector3) -> [f64; 3] {
        into_body(&self.field.basis, self.at, p)
    }

    /// How far outside the field's box a place lies, m, by the axis it is furthest out on (negative inside).
    pub fn outside_m(&self, p: Vector3) -> f64 {
        let q = self.local(p);
        (0..3).map(|k| q[k].abs() - self.field.half[k]).fold(f64::NEG_INFINITY, maxf)
    }

    /// How far a ship has to go aside at most to pass it, m: its thinnest side.
    pub fn girth(&self) -> f64 {
        self.field.half.into_iter().fold(f64::INFINITY, minf)
    }

    /// The share of the way from `a` to `b` at which it comes within `wide` of the box, or none.
    pub fn enters(&self, a: Vector3, b: Vector3, wide: f64) -> Option<f64> {
        box_entry(self.local(a), self.local(b), self.field.half.map(|h| h + wide))
    }

    /// The sides a ship at `from` bound along `way` can pass it on, the nearest edge first: each square to `way` (unit).
    pub fn sides(&self, from: Vector3, way: Vector3) -> Vec<Vector3> {
        let q = self.local(from);
        let mut out: Vec<(f64, Vector3)> = Vec::new();
        for (k, sign, face) in self.faces() {
            let square = sub(face, scale(way, dot(face, way)));
            let share = f64::from(length(square));
            if share > 0.5 {
                out.push(((self.field.half[k] - sign * q[k]) / share, normalized(square)));
            }
        }
        out.sort_by(|a, b| a.0.total_cmp(&b.0));
        out.into_iter().map(|(_, side)| side).collect()
    }

    // The place `room` off the face nearest `p` (and not the far one from a ship at `from`), and that face's way out.
    fn edge(&self, p: Vector3, from: Vector3, room: f64) -> (Vector3, Vector3) {
        let q = self.local(p);
        let mut best = (f64::INFINITY, p, Vector3::ZERO);
        for (k, sign, out) in self.faces() {
            let mut face = q;
            face[k] = sign * (self.field.half[k] + room);
            let place = from_body(&self.field.basis, self.at, face);
            let cost = (face[k] - q[k]).abs() + TRAVEL_SHARE * f64::from(length(sub(place, from)));
            if cost < best.0 {
                best = (cost, place, out);
            }
        }
        (best.1, best.2)
    }

    // The way out of the box for a ship at `p` bound along `way`: that way, or it bent toward a face where that is much shorter.
    fn way_out(&self, p: Vector3, way: Vector3, previous: Option<Vector3>) -> Vector3 {
        let kept = previous.map(normalized);
        let cost = |line: Vector3| {
            let bend = 1.0 + BEND_COST * (1.0 - f64::from(dot(line, way)));
            let kept = if kept.is_some_and(|k| dot(k, line) > KEPT_COS) { KEPT_SHARE } else { 1.0 };
            self.exit_m(p, line) * bend * kept
        };
        let mut best = (cost(way), way);
        for (_, _, out) in self.faces() {
            for (cos, sin) in BENDS {
                let line = normalized(add(scale(way, cos as f32), scale(out, sin as f32)));
                let c = cost(line);
                if c < best.0 {
                    best = (c, line);
                }
            }
        }
        best.1
    }

    // How far a ship inside at `p` flies along `line` before it is out, m.
    fn exit_m(&self, p: Vector3, line: Vector3) -> f64 {
        let (q, d) = (self.local(p), self.local(add(self.at, line)));
        (0..3)
            .filter(|&k| d[k].abs() > 1e-6)
            .map(|k| maxf((self.field.half[k] * d[k].signum() - q[k]) / d[k], 0.0))
            .fold(f64::INFINITY, minf)
    }

    // The box's faces: axis, side, and the way out of it.
    fn faces(&self) -> impl Iterator<Item = (usize, f64, Vector3)> {
        let axes = [col_a(&self.field.basis), col_b(&self.field.basis), col_c(&self.field.basis)];
        (0..6).map(move |i| {
            let sign = if i % 2 == 0 { 1.0 } else { -1.0 };
            (i / 2, sign, scale(axes[i / 2], sign as f32))
        })
    }
}

#[cfg(test)]
mod tests;
