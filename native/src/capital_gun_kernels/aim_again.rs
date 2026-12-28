//! Where a gun aims on the target it holds. A gun whose own hull hides the middle of a big hull aims at a part that shows; both ships
//! turn, so on each pick beat it looks again: at the middle once that shows, else at another part once its own hull hides this one.

use super::*;

/// Mount `m`'s pick (`choose`), and while it keeps the target it holds, the spot to aim at there now.
#[allow(clippy::too_many_arguments)]
pub(crate) fn pick<F: Fn(i64) -> Option<usize>>(
    m: &mut Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    r: usize,
    basis: &Basis,
    pivot: Vector3,
    scratch: &mut Scratch,
    tally: &mut Tally,
) -> Option<(i64, Vector3)> {
    choose(m, owner, world, r, basis, pivot, scratch, tally).or_else(|| aim_again(m, owner, world, basis, pivot, scratch))
}

// The spot itself stays when its captain or pilot named it, or when it is the middle already.
fn aim_again<F: Fn(i64) -> Option<usize>>(
    m: &Mount,
    owner: &Owner,
    world: &GunWorld<'_, F>,
    basis: &Basis,
    pivot: Vector3,
    scratch: &mut Scratch,
) -> Option<(i64, Vector3)> {
    if m.target == 0 || m.aim_local == Vector3::ZERO || owner.order_aim == Some(m.aim_local) {
        return None;
    }
    let (rows, j) = (world.rows, (world.row_of)(m.target)?);
    if is_station(rows, j) {
        return None;
    }
    let from = line_from(m, pivot, normalized(xform(basis, m.axis)));
    if hidden(m, world, owner, basis, from, rows.positions[j]) && !hidden(m, world, owner, basis, from, aim_point(rows, j, m.aim_local)) {
        return None;
    }
    visible_point(m, world, owner, basis, from, j, &mut scratch.points).filter(|&at| at != m.aim_local).map(|at| (m.target, at))
}
