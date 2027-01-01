//! A warship off a carrier's racks keeps out of the ball its carrier's hull can sweep as it turns (`off_hull`), whatever its captain is
//! after. Last of all: the way it will fly, a detour round something else or not, is the one that is looked at. In its carrier's hands
//! (on its way home, or in formation below) the racks see to it instead.
//!
//! Engine-free (the guard in test_sim_core reads this file).
use godot::builtin::Vector3;

use super::{Answer, CapitalJob, Course, MODE_AUTO, goal_of};
use crate::brain_maths::hash_int;
use crate::off_hull::{self, Hull, Motion};
use crate::rows::Rows;
use crate::v3::{add, length, minf, normalized, sub};

/// The carrier a warship is off (its body, 0 for none), and that one's hull.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Own {
    pub body: i64,
    pub hull: Hull,
}

/// The share of its side thrust a warship plans with.
const PUSH_SHARE: f64 = 0.8;
/// A change of velocity larger than this is flown nose first, m/s.
const FACE_DV_MPS: f32 = 40.0;
/// How fast a carrier turns that has no helm in the job, rad/s.
const TURNS_RAD: f32 = 0.11;

/// Bends `answer` of capital `k` on row `r` round its own carrier, for as long as the carrier is in the rows.
#[allow(clippy::too_many_arguments)]
pub(super) fn keep_out<F: Fn(i64) -> i64>(job: &CapitalJob, k: usize, rows: &Rows, row_of: &F, r: usize, origin: [f64; 3], period: i64, answer: &mut Answer) {
    let e = &job.entries[k];
    let own = &e.status.carrier;
    if own.body == 0 || e.status.mode != MODE_AUTO {
        return;
    }
    let Some(c) = usize::try_from(row_of(own.body)).ok().filter(|&c| c < rows.positions.len()) else {
        return;
    };
    let told = answer.detour.or(answer.helm).unwrap_or(Course { heading: e.helm.heading, velocity: e.helm.velocity, up: e.helm.up, steady: e.helm.steady });
    let most = job.entry_of(own.body).map_or(TURNS_RAD, |c| {
        let rate = c.spec.helm.cap.rate_max;
        rate.x.max(rate.y).max(rate.z)
    });
    let motion = Motion { at: rows.positions[c], basis: rows.bases[c], velocity: rows.velocities[c], spin: rows.angular[c], gain: Vector3::ZERO, most };
    let cap = &e.spec.helm.cap;
    let push = (PUSH_SHARE * minf(cap.a_rcs_x, cap.a_rcs_y)) as f32;
    let goal = goal_of(job, e, rows, row_of, r, origin, &answer.memory).map(|g| g.at);
    let (at, v) = (rows.positions[r], rows.velocities[r]);
    let wish = sub(told.velocity, job.rest);
    let tie = hash_int(e.ordinal) as u32;
    if let Some(velocity) = off_hull::keep_out(&own.hull, &motion, at, v, wish, push, goal, tie) {
        let change = sub(velocity, v);
        let heading = if length(change) > FACE_DV_MPS { normalized(change) } else { told.heading };
        answer.detour = Some(Course::bow(heading, add(velocity, job.rest)));
        answer.detour_until = e.age + 2 * period;
    }
}
