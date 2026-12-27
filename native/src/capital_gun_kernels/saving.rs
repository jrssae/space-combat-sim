//! A captain's missiles are for big ships: a launcher that fires by itself takes no fighter while a hostile capital is in the fight,
//! nor one that a gun of the same ship can take. An order its pilot gives on a fighter counts for the launchers too, and a launcher on
//! the pilot's trigger is never held back.

use godot::builtin::Basis;

use super::{GunWorld, Mount, Owner, PICK_REACH, ROLE_AC, ROLE_PD, Scratch, enemy, hidden, is_capital, line_from, takes};
use crate::rows::{FLAG_DISABLED, FLAG_HULK, Rows};
use crate::v3::{add, dist_sq, normalized, xform};

/// A hostile capital this near is in the fight, m: half as far again as the longest shot flies.
const FIGHT_M: f64 = 15_000.0;

/// What the mount about to pick leaves alone: every fighter, or those in these rows.
#[derive(Clone, Debug, Default)]
pub struct Saved {
    every_fighter: bool,
    rows: Vec<usize>,
}

impl Saved {
    pub(super) fn holds(&self, rows: &Rows, j: usize) -> bool {
        (self.every_fighter && !is_capital(rows, j)) || self.rows.contains(&j)
    }
}

/// Before mount `i` picks: the fighters it leaves alone (its ship's mounts stand together in the list). On the ticks between its picks
/// only the fighter it holds is looked at, and only once its round could go. Lets go of a fighter it leaves alone.
pub fn note_saved<F: Fn(i64) -> Option<usize>>(
    mounts: &mut [Mount],
    owners: &[Owner],
    owner_of: &[u32],
    world: &GunWorld<'_, F>,
    i: usize,
    now_s: f64,
    scratch: &mut Scratch,
) {
    let saved = &mut scratch.saved;
    saved.every_fighter = false;
    saved.rows.clear();
    let m = &mounts[i];
    let o = owner_of[i];
    let rows = world.rows;
    let picks = m.pick_wait == 0;
    if !m.spec.launcher || m.spec.role == ROLE_AC || m.trigger.is_some() || !(picks || m.target != 0 && now_s + 1e-6 >= m.ready_at) {
        return;
    }
    let (Some(owner), Some(r)) = (owners.get(o as usize), world.owner_rows.get(o as usize).and_then(|&r| usize::try_from(r).ok())) else {
        return;
    };
    if owner.order != 0 && (world.row_of)(owner.order).is_some_and(|j| !is_capital(rows, j)) {
        return;
    }
    let held = (m.target != 0).then(|| (world.row_of)(m.target)).flatten();
    if !picks && held.is_none_or(|j| is_capital(rows, j)) {
        return;
    }
    saved.every_fighter = world.hull_rows.iter().any(|&h| in_the_fight(owner, world, r, h as usize));
    if !saved.every_fighter {
        let basis = rows.bases[r];
        let first = (0..i).rev().take_while(|&k| owner_of[k] == o).last().unwrap_or(i);
        let guns = || mounts.iter().enumerate().skip(first).take_while(|&(k, _)| owner_of[k] == o).map(|(_, g)| g);
        let pivot = add(rows.positions[r], xform(&basis, m.local_at));
        let fighters = world.hull_rows.iter().map(|&h| h as usize).filter(|&j| if picks { !is_capital(rows, j) } else { held == Some(j) });
        saved.rows.extend(
            fighters
                .filter(|&j| takes(m, owner, world, r, &basis, pivot, j, PICK_REACH) && guns().any(|g| can_do_it(g, owner, world, r, &basis, j))),
        );
    }
    if held.is_some_and(|j| scratch.saved.holds(rows, j)) {
        mounts[i].target = 0;
    }
}

// Whether row `j` is a hostile capital that still fights, near enough to the ship at row `r`.
fn in_the_fight<F: Fn(i64) -> Option<usize>>(owner: &Owner, world: &GunWorld<'_, F>, r: usize, j: usize) -> bool {
    let rows = world.rows;
    is_capital(rows, j)
        && rows.flags[j] & (FLAG_DISABLED | FLAG_HULK) == 0
        && f64::from(dist_sq(rows.positions[j], rows.positions[r])) <= FIGHT_M * FIGHT_M
        && enemy(owner, world, r, j)
}

// Whether gun `g` of the ship at row `r` is meant for fighters and can fire at the one in row `j`: in reach, in its arc, and in its sight.
fn can_do_it<F: Fn(i64) -> Option<usize>>(g: &Mount, owner: &Owner, world: &GunWorld<'_, F>, r: usize, basis: &Basis, j: usize) -> bool {
    if g.spec.launcher || g.spec.role == ROLE_AC || g.spec.role == ROLE_PD || !g.works || g.rate <= 0.0 || (g.fixed && !g.hinged()) {
        return false;
    }
    let pivot = add(world.rows.positions[r], xform(basis, g.local_at));
    takes(g, owner, world, r, basis, pivot, j, 1.0)
        && !hidden(g, world, owner, basis, line_from(g, pivot, normalized(xform(basis, g.axis))), world.rows.positions[j])
}
