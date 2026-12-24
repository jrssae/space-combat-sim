// Where a capital's heavy weapons and beams aim on their target (D12.10, Q17; the maintainer, 2026-11-25): a vital spot when
// one is available, else the nearest standing part of the hull. Vital, in order: the doctrine's aims (a withdrawing target's
// engines under a cripple doctrine; outgunned, its mounts bearing on the ship), then its reactor, magazine and bridge.
// Available: still standing, inside the cone of one of the ship's own heavy weapons, with a line its own hull does not cross
// and that first meets the target on that part. Worked out at each think (5 Hz), so a lost or hidden part gives way at once.
use godot::builtin::Vector3;

use crate::rows::Rows;
use crate::surface;
use crate::v3::{add, dot, length, normalized, scale, sub, xform, xform_inv};

use super::{
    BrainPoint, CapitalSpec, MOUNT_BEAM, MOUNT_LAUNCHER, PART_BAYS, PART_BEAMS, PART_BRIDGE, PART_ENGINES, PART_MISSILES,
    PART_REACTOR, PART_TURRETS, POINT_BAY, POINT_BRIDGE, POINT_ENGINE, POINT_MAGAZINE, POINT_REACTOR, POINT_SECTION, ROLE_AF,
    STATE_WITHDRAW,
};

// A mount as a part to aim at: this far round its place, m.
const MOUNT_PART_M: f32 = 10.0;
// The line may first meet the target this far outside the part's box and still count as meeting it, m.
const EXPOSED_MARGIN_M: f32 = 5.0;
// A weapon's line starts this far off its base along its axis (as the bearings do).
const LIFT_M: f32 = 2.0;
// At most this many of the ship's weapons are tried for a line to one part (the cost stays flat on a big ship).
const WEAPONS_TRIED: usize = 8;
// A part whose box is at least this thick every way, m, is one a gun without a swing can hold its line on.
const BULKY_M: f32 = 20.0;

/// The point (target `target`'s frame, rotating pieces at rest) that capital `spec` at row `r` aims at on row `j`; none when the
/// target has no parts to aim at (its centre then).
pub fn aim(
    spec: &CapitalSpec,
    target: &CapitalSpec,
    target_state: u8,
    rows: &Rows,
    r: usize,
    j: usize,
    ratio: f64,
) -> Option<Vector3> {
    let view = View { spec, rows, r, j };
    let own_local = xform_inv(&rows.bases[j], sub(rows.positions[r], rows.positions[j]));
    let by_distance = |a: &Part, b: &Part| box_distance(own_local, a.at, a.half).total_cmp(&box_distance(own_local, b.at, b.half));
    let part = Vector3::new(MOUNT_PART_M, MOUNT_PART_M, MOUNT_PART_M);
    // The doctrine's aims first: a withdrawing target's engines to cripple it.
    if spec.doctrine.cripple && target_state == STATE_WITHDRAW {
        let mut engines = parts(&target.points, &[POINT_ENGINE]);
        engines.sort_by(by_distance);
        if let Some(&Part { aim, .. }) = engines.iter().find(|p| view.available(p)) {
            return Some(aim);
        }
    }
    // Outgunned, the mounts that bear on it, the strongest first.
    if target.dps() > ratio * spec.dps().max(1.0) {
        let mut bearing: Vec<(f64, Part)> = target
            .mounts
            .iter()
            .filter(|m| m.fights() && dot(normalized(sub(own_local, m.at)), m.axis) >= m.cos_half)
            .map(|m| (m.dps, Part { at: m.at, half: part, aim: m.aim }))
            .collect();
        bearing.sort_by(|a, b| {
            b.0.total_cmp(&a.0).then(by_distance(&a.1, &b.1))
        });
        if let Some(&(_, Part { aim, .. })) = bearing.iter().find(|(_, p)| view.available(p)) {
            return Some(aim);
        }
    }
    // Then the vital sections, the nearest first.
    let mut vital = parts(&target.points, &[POINT_REACTOR, POINT_MAGAZINE, POINT_BRIDGE]);
    vital.sort_by(by_distance);
    if let Some(&Part { aim, .. }) = vital.iter().find(|p| view.available(p)) {
        return Some(aim);
    }
    // Else the nearest standing part of the hull.
    let mut standing = parts(&target.points, &[POINT_SECTION, POINT_REACTOR, POINT_MAGAZINE, POINT_BRIDGE]);
    standing.sort_by(by_distance);
    standing.first().map(|p| p.aim)
}

/// The point of `target` a ship lays its bow on for guns only the helm aims (its frame), none for its very middle: the most hull
/// lies round a line there. When that is open space, in the standing section nearest it that is thick every way (the nearest of
/// all on a hull of thin parts).
pub fn solid_middle(target: &CapitalSpec) -> Option<Vector3> {
    if target.solid {
        return None;
    }
    let standing = parts(&target.points, &[POINT_SECTION, POINT_REACTOR, POINT_MAGAZINE, POINT_BRIDGE]);
    let thin = |p: &Part| 2.0 * p.half.x.min(p.half.y).min(p.half.z) < BULKY_M;
    let nearer = |a: &&Part, b: &&Part| thin(a).cmp(&thin(b)).then(length(a.aim).total_cmp(&length(b.aim)));
    standing.iter().min_by(nearer).map(|p| p.aim)
}

/// The point to aim at for an attack order on a kind of part (`PART_*`, M10-T77): its nearest standing part of that kind a heavy
/// weapon can reach, else its nearest standing one; none when none of the kind stands (the brain's own aim then, Q60).
pub fn aim_at_kind(spec: &CapitalSpec, target: &CapitalSpec, kind: u8, rows: &Rows, r: usize, j: usize) -> Option<Vector3> {
    let view = View { spec, rows, r, j };
    let own_local = xform_inv(&rows.bases[j], sub(rows.positions[r], rows.positions[j]));
    let point_kind = match kind {
        PART_BRIDGE => Some(POINT_BRIDGE),
        PART_REACTOR => Some(POINT_REACTOR),
        PART_ENGINES => Some(POINT_ENGINE),
        PART_BAYS => Some(POINT_BAY),
        _ => None,
    };
    let part = Vector3::new(MOUNT_PART_M, MOUNT_PART_M, MOUNT_PART_M);
    let mut found: Vec<Part> = match point_kind {
        Some(p) => parts(&target.points, &[p]),
        None => target
            .mounts
            .iter()
            .filter(|m| m.works && mount_part(m.kind) == kind)
            .map(|m| Part { at: m.at, half: part, aim: m.aim })
            .collect(),
    };
    found.sort_by(|a, b| box_distance(own_local, a.at, a.half).total_cmp(&box_distance(own_local, b.at, b.half)));
    found.iter().find(|p| view.available(p)).or(found.first()).map(|p| p.aim)
}

// The kind of part a mount counts as for an attack order: beams, launchers, and every other gun with the turrets.
fn mount_part(kind: u8) -> u8 {
    match kind {
        MOUNT_BEAM => PART_BEAMS,
        MOUNT_LAUNCHER => PART_MISSILES,
        _ => PART_TURRETS,
    }
}

// A part to aim at, in its hull's frame: its box (place and half extents), and the point inside its collision to aim at.
#[derive(Clone, Copy)]
struct Part {
    at: Vector3,
    half: Vector3,
    aim: Vector3,
}

// The standing parts of `kinds` among `points`.
fn parts(points: &[BrainPoint], kinds: &[u8]) -> Vec<Part> {
    points.iter().filter(|p| p.works && kinds.contains(&p.kind)).map(|p| Part { at: p.at, half: p.half, aim: p.aim }).collect()
}

// How far `p` is from the box round `at` with half extents `half`, 0 inside.
fn box_distance(p: Vector3, at: Vector3, half: Vector3) -> f32 {
    let d = sub(p, at);
    let out = Vector3::new((d.x.abs() - half.x).max(0.0), (d.y.abs() - half.y).max(0.0), (d.z.abs() - half.z).max(0.0));
    length(out)
}

// The shooter, its target and their rows, for the line checks.
struct View<'a> {
    spec: &'a CapitalSpec,
    rows: &'a Rows,
    r: usize,
    j: usize,
}

impl View<'_> {
    // Whether part `p` is in the cone of one of the ship's heavy weapons with
    // a line its own hull does not cross and that first meets the target on that part.
    fn available(&self, p: &Part) -> bool {
        let Part { at, half, aim } = *p;
        let rows = self.rows;
        let (own_basis, own_origin) = (&rows.bases[self.r], rows.positions[self.r]);
        let (basis, origin) = (&rows.bases[self.j], rows.positions[self.j]);
        let point = add(origin, xform(basis, aim));
        let mut tried = 0;
        for m in self.spec.mounts.iter().filter(|m| m.fights() && m.role != ROLE_AF) {
            let from = add(own_origin, xform(own_basis, add(m.at, scale(m.axis, LIFT_M))));
            if dot(xform_inv(own_basis, normalized(sub(point, from))), m.axis) < m.cos_half {
                continue;
            }
            tried += 1;
            if tried > WEAPONS_TRIED {
                return false;
            }
            if let Some(own) = rows.surface(self.r)
                && surface::enters_from_outside(
                    own,
                    surface::into_body(own_basis, own_origin, from),
                    surface::into_body(own_basis, own_origin, point),
                )
            {
                continue;
            }
            let Some(skin) = rows.surface(self.j) else {
                return true;
            };
            let a = surface::into_body(basis, origin, from);
            let b = [f64::from(aim.x), f64::from(aim.y), f64::from(aim.z)];
            match surface::sweep(skin, a, b, 0.0) {
                None => return true,
                Some((t, _)) => {
                    let entry = Vector3::new(
                        (a[0] + (b[0] - a[0]) * t) as f32,
                        (a[1] + (b[1] - a[1]) * t) as f32,
                        (a[2] + (b[2] - a[2]) * t) as f32,
                    );
                    if box_distance(entry, at, half) <= EXPOSED_MARGIN_M {
                        return true;
                    }
                }
            }
        }
        false
    }
}
