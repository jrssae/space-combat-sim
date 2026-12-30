//! Capital guns locked ahead whose shots cross on the ship's middle line at the target's range (`crossing_kernels` holds the
//! line's maths): where they cross for a target, whether they would hit, and their fire. Every other mount's fire is in
//! `capital_gun_kernels.rs`.

use godot::builtin::{Basis, Vector3};

use super::{GunWorld, Mount, Owner, Shot, Tally, aim_point, friends::waits, is_capital, line_meets, own_hull_blocks, target_velocity};
use crate::brain_maths::solve;
use crate::crossing_kernels::Crossing;
use crate::friend_lane::FriendLane;
use crate::rows::Rows;
use crate::station_target::{place, span_m};
use crate::turret_kernels::{self as tk, Gun};
use crate::v3::{add, cross, dot, length, normalized, scale, sub, xform};

impl Mount {
    /// The mount's shots cross ahead, never nearer than `nearest_m` ahead of the ship's origin, its barrels `apart_m` from one
    /// another across the mount. One that aims itself in a cone has only its barrels stand apart: their shots meet at its target.
    pub fn set_crossing(&mut self, nearest_m: f64, apart_m: f64) {
        let apart = scale(cross(self.axis, self.zero), apart_m as f32);
        if !self.fixed {
            self.apart = Some(apart);
            self.meet_m = Some(1.0);
            return;
        }
        self.crossing = Some(Crossing { nearest_m: nearest_m.max(0.0), apart, to_point: false });
    }

    /// The mount's crossing shots turn up and down too, onto the bow's own line.
    pub fn cross_at_point(&mut self) {
        if let Some(c) = &mut self.crossing {
            c.to_point = true;
        }
    }

    /// Where barrel `k` of a gun whose barrels stand apart ends (World), its pivot at `pivot` on a ship turned `basis`; none: they
    /// share a muzzle.
    pub(crate) fn muzzle_apart(&self, basis: &Basis, pivot: Vector3, k: u32) -> Option<Vector3> {
        let apart = Crossing { apart: self.apart?, ..Crossing::default() };
        Some(add(pivot, xform(basis, sub(apart.muzzle(self.tip(), k, self.spec.barrels), self.local_at))))
    }

    /// The way (World, unit) a shot aimed along `way` leaves `muzzle`, so that the shots of a gun's barrels meet as far from its
    /// `pivot` as `at`, no nearer than its `meet_m`.
    pub(crate) fn meeting(&self, pivot: Vector3, way: Vector3, at: Vector3, muzzle: Vector3) -> Vector3 {
        let Some(nearest) = self.meet_m else {
            return way;
        };
        let far = f64::from(length(sub(at, pivot))).max(nearest);
        normalized(sub(add(pivot, scale(way, far as f32)), muzzle))
    }

    // Its barrels' muzzles' middle, in the ship's frame.
    pub(crate) fn tip(&self) -> Vector3 {
        add(self.local_at, scale(self.axis, self.barrel_m as f32))
    }

    /// The line barrel `k` of a crossing mount fires down from a ship at `origin` turned `basis` (`Crossing::line`).
    pub(crate) fn crossing_line(&self, c: &Crossing, basis: &Basis, origin: Vector3, crossing_m: Option<f64>, k: u32) -> (Vector3, Vector3) {
        c.line(basis, origin, c.muzzle(self.tip(), k, self.spec.barrels), crossing_m)
    }

    // The bolt of barrel `k` on tick `tick` of a ship at row `r`, where it leaves and how fast (World): thrown off that line by
    // the gun's spread, or straight down it for `tick` none.
    pub(super) fn crossing_bolt(&self, c: &Crossing, rows: &Rows, r: usize, crossing_m: Option<f64>, k: u32, tick: Option<i64>) -> (Vector3, Vector3) {
        let (start, way) = self.crossing_line(c, &rows.bases[r], rows.positions[r], crossing_m, k);
        let thrown = tick.map_or(way, |t| tk::spread(way, self.spec.spread_rad, self.lane_of(k), t));
        (start, add(rows.velocities[r], scale(thrown, self.spec.speed_mps as f32)))
    }
}

/// How far ahead the lines of crossing mount `m` on ship row `r` cross for its target, row `j`: the distance along the bow to
/// where its aim point will be when the shot arrives (where it is now when no shot can reach it).
pub(crate) fn crossing_range<F: Fn(i64) -> Option<usize>>(m: &Mount, c: &Crossing, world: &GunWorld<'_, F>, r: usize, j: usize) -> f64 {
    let rows = world.rows;
    let (basis, origin) = (&rows.bases[r], rows.positions[r]);
    // Led from beside the muzzle on the middle plane, or on the bow's line, so all the guns cross at one point.
    let from = add(origin, xform(basis, c.beside(m.tip())));
    let lead = solve(
        from,
        rows.velocities[r],
        aim_point(rows, j, m.aim_local),
        target_velocity(world, j),
        m.spec.speed_mps,
        m.spec.lifetime_s,
    );
    c.range_m(basis, origin, lead.lead_point)
}

/// Whether the line of any barrel of crossing mount `m` on ship row `r`, crossing `range_m` ahead, meets row `j`; and whether
/// the ship's own hull stands in the way of one.
pub(crate) fn crossing_open<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    c: &Crossing,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    j: usize,
    gun: &Gun,
    range_m: f64,
) -> (bool, bool) {
    let rows = world.rows;
    let (basis, origin) = (&rows.bases[r], rows.positions[r]);
    let line = |k: u32| m.crossing_line(c, basis, origin, Some(range_m), k);
    let barrels = 0..m.spec.barrels.max(1);
    let far = r >= rows.body_ids.len() - rows.tier_rows;
    let meets = barrels.clone().any(|k| {
        let (from, way) = line(k);
        line_meets(world, j, gun, from, way, rows.velocities[r], far)
    });
    let blocked = meets
        && barrels.clone().any(|k| {
            let (from, way) = line(k);
            own_hull_blocks(world, owner, m.body, from, add(from, scale(way, gun.range_m as f32)))
        });
    (meets, blocked)
}

// The tick of a gun whose shots cross ahead at its target (row `j`): each barrel's line turned to the target's range, fired
// when one of them really meets the target.
#[allow(clippy::too_many_arguments)]
pub(super) fn fire_crossing<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    c: &Crossing,
    i: usize,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    j: usize,
    now_s: f64,
    tick: i64,
    shots: &mut Vec<Shot>,
    lane: &mut FriendLane,
    tally: &mut Tally,
) {
    if now_s + 1e-6 < m.due_at() {
        return;
    }
    let rows = world.rows;
    let (basis, origin) = (&rows.bases[r], rows.positions[r]);
    let mut gun = m.spec.gun();
    if is_capital(rows, j) {
        gun.range_m += span_m(rows, j);
    }
    let pivot = add(origin, xform(basis, m.local_at));
    if f64::from(length(sub(aim_point(rows, j, m.aim_local), pivot))) > gun.range_m {
        return;
    }
    let range_m = crossing_range(m, c, world, r, j);
    let (meets, blocked) = crossing_open(m, c, owner, world, r, j, &gun, range_m);
    if !meets {
        return;
    }
    if blocked {
        tally.blocked += 1;
        m.target = 0;
        return;
    }
    if owner.holds_fire(m) {
        return;
    }
    let bolt = |m: &Mount, k: u32, tick: Option<i64>| m.crossing_bolt(c, rows, r, Some(range_m), k, tick);
    let barrels = m.volley();
    let lines = barrels.clone().flat_map(|k| [bolt(m, k, None), bolt(m, k, Some(tick))]);
    if waits(m, lane, owner, world, r, j, f64::from(length(sub(place(rows, j, Some(m.aim_local)), pivot))), lines) {
        m.hold_for_friend();
        return;
    }
    m.wait.fired();
    m.fired(now_s);
    for barrel in barrels {
        let (start, velocity) = bolt(m, barrel, Some(tick));
        shots.push(Shot { mount: i as u32, start, velocity, target: m.target });
    }
}

// Whether the ship's own hull hides the World point `at` from mount `m`, whose line of fire starts at `from`: a crossing mount
// is judged by the lines it would fire for a target there.
pub(super) fn hidden<F: Fn(i64) -> Option<usize>>(m: &Mount, world: &GunWorld<'_, F>, owner: &Owner, basis: &Basis, from: Vector3, at: Vector3) -> bool {
    let Some(c) = &m.crossing else {
        return own_hull_blocks(world, owner, m.body, from, at);
    };
    let origin = sub(from, xform(basis, m.tip()));
    let range_m = c.range_m(basis, origin, at);
    (0..m.spec.barrels.max(1)).any(|k| {
        let (start, way) = m.crossing_line(c, basis, origin, Some(range_m), k);
        own_hull_blocks(world, owner, m.body, start, add(start, scale(way, m.spec.reach_m() as f32)))
    })
}

// The distance from `p` to the segment `a`-`b`.
pub(super) fn segment_distance(a: Vector3, b: Vector3, p: Vector3) -> f64 {
    let ab = sub(b, a);
    let len_sq = f64::from(dot(ab, ab));
    let t = if len_sq < 1e-12 {
        0.0
    } else {
        (f64::from(dot(sub(p, a), ab)) / len_sq).clamp(0.0, 1.0)
    };
    f64::from(length(sub(p, add(a, scale(ab, t as f32)))))
}
