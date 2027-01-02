//! Everything a behaviour reads in one think: the own perception, the derived context and the rows' view.
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use crate::brain_maths::Pose;
use crate::capital_brain::{CapitalSpec, POINT_ENGINE};
use crate::capital_brain::runs::RunTuning;
use crate::civilian;
use crate::hull_ahead::turns_about;
use crate::kernels::pilot;
use crate::prey;
use crate::relations;
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_TIER, Rows};
use crate::surface;
use crate::v3::{add, col_b, col_c, cross, dist_sq, length, maxf, neg, normalized, sub};

use super::capital_run::KIND_CAPITAL;
use super::{Context, Field, SubPoint};

// A civilian vessel as a raider sees it: the parts it can shoot out, a small craft's or a liner's.
#[derive(Clone, Copy)]
pub(super) enum Prey<'a> {
    Craft(&'a prey::Craft),
    Capital(&'a CapitalSpec, f64),
}

impl Prey<'_> {
    // Its engine nearest `at` that still works, in its frame; none once it cannot move.
    pub(super) fn engine(&self, at: Vector3) -> Option<Vector3> {
        match self {
            Prey::Craft(c) => prey::nearest(c.engines.iter().copied(), at),
            Prey::Capital(s, _) => prey::nearest(s.points.iter().filter(|p| p.works && p.kind == POINT_ENGINE).map(|p| p.at), at),
        }
    }

    // Its gun that still works to shoot at from `at`.
    pub(super) fn gun(&self, at: Vector3) -> Option<Vector3> {
        match self {
            Prey::Craft(c) => prey::gun_from(c.guns.iter().copied(), at),
            Prey::Capital(s, _) => prey::gun_from(s.mounts.iter().filter(|m| m.works).map(|m| m.at), at),
        }
    }

    // Whether it had engines and has none left.
    pub(super) fn is_stopped(&self) -> bool {
        let told = match self {
            Prey::Craft(_) => true,
            Prey::Capital(s, _) => s.points.iter().any(|p| p.kind == POINT_ENGINE),
        };
        told && self.engine(Vector3::ZERO).is_none()
    }

    // How near a part a shot must land to hit it, m.
    pub(super) fn part_m(&self) -> f64 {
        match self {
            Prey::Craft(c) => c.reach_m,
            Prey::Capital(_, m) => *m,
        }
    }
}

// This tick's perception of the own ship, as `Perception` carries it.
#[derive(Clone, Copy)]
pub(super) struct Percept {
    pub(super) now_s: f64,
    pub(super) position: Vector3,
    pub(super) basis: Basis,
    pub(super) velocity: Vector3,
    pub(super) angular: Vector3,
    pub(super) forward: Vector3,
    pub(super) hull_fraction: f64,
    pub(super) muzzle_offset: Vector3,
    pub(super) incoming_fire: i64,
    pub(super) last_hit_s: f64,
    pub(super) last_bolt_hit_s: f64,
    pub(super) last_attacker_id: i64,
    pub(super) friendly_fire: bool,
    pub(super) origin: [f64; 3],
}

impl Percept {
    pub(super) fn pose(&self) -> Pose {
        Pose {
            now_s: self.now_s,
            position: self.position,
            basis: self.basis,
            velocity: self.velocity,
            angular: self.angular,
            origin: self.origin,
        }
    }

    pub(super) fn local_of(&self, point: [f64; 3]) -> Vector3 {
        self.pose().local_of(point)
    }
}

// This tick's derived context (`AiContext.refresh`): the leader, the objective and the guard post as rows.
#[derive(Clone, Copy, Default)]
pub(super) struct Derived {
    pub(super) leader: i32,
    pub(super) objective: i32,
    pub(super) objective_range_m: f64,
    pub(super) guarding: bool,
    pub(super) guard_point: Vector3,
    pub(super) guard_velocity: Vector3,
    pub(super) guarded: i32,
}

/// Everything a behaviour reads this tick: the rows, the picked lists, the split and the own perception.
pub(super) struct Tick<'a> {
    pub(super) rows: &'a Rows,
    // The own row and the field's marks of fleeing civilians.
    pub(super) own_row: usize,
    fleeing: &'a [bool],
    pub(super) alarmed: &'a [bool],
    // The big hulls' rows, wherever they are: a civilian's shelter at a station of its people or a neutral port, and
    // what its runs stop short of.
    pub(super) hulls: &'a [u32],
    pub(super) points: &'a [SubPoint],
    alert_zones: &'a [(Vector3, f64)],
    capitals: &'a [(i64, Arc<CapitalSpec>)],
    pub(super) runs: RunTuning,
    raiders_ix: Option<u32>,
    crafts: &'a prey::Crafts,
    pub(super) raiders: prey::Tuning,
    // The ship that shoots at this raider, by its marker (0 none).
    pub(super) shot_at_by: i64,
    // The ships that shoot at any raider.
    raid_foes: &'a [i64],
    pub(super) relations: &'a [u8],
    pub(super) contacts: &'a [i32],
    // The pieces of wrecks and which of them are near.
    pub(super) wrecks: &'a Rows,
    pub(super) wreck_pieces: &'a [i32],
    pub(super) broadcasts: &'a [i32],
    pub(super) lists: &'a pilot::Lists,
    pub(super) p: Percept,
    pub(super) d: Derived,
    // The context's wing fields the behaviours read, copied so a behaviour needs no borrow of the brain.
    ctx_guard_radius_sq: f64,
    pub(super) ctx_slot_offset: Vector3,
    pub(super) ctx_link: Option<[f64; 3]>,
    pub(super) ctx_link_velocity: Vector3,
    pub(super) ctx_leash_m: f64,
    pub(super) ctx_catch_up: (f64, f64),
    pub(super) ctx_form_fire: (f64, f64, f64),
    pub(super) ctx_capital_abort: bool,
    // The row of the carrier the pilot keeps near (-1: no limit), and whether it flies to its place beside it (`reach`).
    pub(super) reach_row: i32,
    pub(super) homing: bool,
    pub(super) out_of_reach: bool,
}

impl Tick<'_> {
    // The capital whose body is `body`, as its brain knows it.
    pub(super) fn capital_spec(&self, body: i64) -> Option<&CapitalSpec> {
        self.capitals
            .binary_search_by_key(&body, |e| e.0)
            .ok()
            .map(|k| self.capitals[k].1.as_ref())
    }

    // Whether the thinking ship is a raider.
    pub(super) fn is_raider(&self) -> bool {
        self.raiders_ix == Some(self.rows.faction_ix[self.own_row])
    }

    // Whether row `j` is a warship a raider leaves alone (D12.10): a capital ship with a brain, no civilian (a liner or a hauler
    // as big as one is prey), and not one that is shooting at it.
    pub(super) fn raider_shuns(&self, j: usize) -> bool {
        self.is_raider()
            && (self.shot_at_by == 0 || self.rows.ids[j] != self.shot_at_by)
            && self.rows.kinds.get(j).copied() == Some(KIND_CAPITAL)
            && !self.rows.is_civilian(j)
            && self.capital_spec(self.rows.body_ids[j]).is_some_and(|s| !s.civilian)
    }

    // Row `j` as a raider's prey: a civilian vessel whose parts are known. None for any other pilot, or any other ship.
    pub(super) fn prey(&self, j: usize) -> Option<Prey<'_>> {
        if !self.is_raider() {
            return None;
        }
        let body = self.rows.body_ids.get(j)?;
        match self.crafts.get(body) {
            Some(craft) => Some(Prey::Craft(craft)),
            None => self.capital_spec(*body).filter(|s| s.civilian).map(|s| Prey::Capital(s, self.raiders.part_m)),
        }
    }

    // Whether a raider leaves row `j` alone: prey that cannot move any more, unless it shoots at this raider, or at another with a
    // gun that still works. Whom a pilot's people spare is another matter (`Rows::spares`): those are not among its hostiles.
    pub(super) fn leaves_adrift(&self, j: usize) -> bool {
        self.prey(j).is_some_and(|p| {
            let shoots = |foes: &[i64]| foes.contains(&self.rows.ids[j]);
            p.is_stopped() && !shoots(&[self.shot_at_by]) && !(shoots(self.raid_foes) && p.gun(Vector3::ZERO).is_some())
        })
    }

    // The ship this raider was sent at, once it is stopped: the raid's prize.
    pub(super) fn prize(&self) -> Option<usize> {
        usize::try_from(self.d.objective).ok().filter(|&j| self.prey(j).is_some_and(|p| p.is_stopped()))
    }

    // Row of the ship called `key`, the nearest in play at any range; -1 for none.
    pub(super) fn far_named(&self, key: &str) -> i32 {
        let rows = self.rows;
        let wanted = rows.name_id(key);
        let off = |j: &usize| dist_sq(rows.positions[*j], self.p.position);
        (0..rows.name_ids.len())
            .filter(|&j| wanted != 0 && rows.name_ids[j] == wanted && rows.flags[j] & (FLAG_HULL_ACTIVE | FLAG_TIER) != 0 && !rows.is_sheltered(j))
            .min_by(|a, b| off(a).total_cmp(&off(b)))
            .map_or(-1, |j| j as i32)
    }

    // Whether the thinking ship is a small civilian craft with its main engines shot out.
    pub(super) fn is_adrift(&self) -> bool {
        self.rows.body_ids.get(self.own_row).is_some_and(|body| self.crafts.get(body).is_some_and(|c| c.engines.is_empty()))
    }

    // Contact `k`'s row.
    pub(super) fn row(&self, k: usize) -> usize {
        self.contacts[k] as usize
    }

    pub(super) fn relation(&self, row: usize) -> u8 {
        self.relations
            .get(self.rows.seen_ix(row, self.rows.faction_ix[self.own_row]) as usize)
            .copied()
            .unwrap_or(relations::NEUTRAL)
    }

    // `Contact.forward` and `up`: the nose and the top, unit, as the scan stamps them.
    pub(super) fn forward_of(&self, row: usize) -> Vector3 {
        neg(normalized(col_c(&self.rows.bases[row])))
    }

    pub(super) fn up_of(&self, row: usize) -> Vector3 {
        normalized(col_b(&self.rows.bases[row]))
    }

    // Whether the thinking ship is within a station's raised alert (M10-T160, Q178).
    pub(super) fn in_station_alert(&self) -> bool {
        self.alert_zones
            .iter()
            .any(|&(centre, radius_m)| f64::from(dist_sq(self.p.position, centre)) <= radius_m * radius_m)
    }

    // Whether the thinking ship is a civilian hull.
    pub(super) fn own_civilian(&self) -> bool {
        self.rows.is_civilian(self.own_row)
    }

    // The civilian flight's view of this think; `brake_mps2` 0 where nothing is flown from it.
    pub(super) fn civilian_view(&self, radius: f64, speed_mps: f64, brake_mps2: f64) -> civilian::View<'_> {
        civilian::View {
            rows: self.rows,
            contacts: self.contacts,
            own_row: self.own_row,
            radius,
            speed_mps,
            fleeing: self.fleeing,
            shun: -1,
            hulls: self.hulls,
            capitals: self.capitals,
            brake_mps2,
        }
    }

    // How far from its centre a target's surface lies: a civilian hull's radius, so an attack's ranges are
    // measured to a 260 m freighter's skin; 0 for any other target, whose ranges stay centre to centre.
    // A big hull with a surface (the station) lies as far off as its nearest volume: what is left of the centre
    // range once that is taken off.
    pub(super) fn surface_of(&self, target_id: i64) -> f64 {
        let r = self.rows.row_of_id(target_id);
        match usize::try_from(r) {
            Ok(j) if self.rows.is_civilian(j) => self.rows.radii[j],
            Ok(j) => self.big_hull_depth(j, self.p.position),
            _ => 0.0,
        }
    }

    // How much nearer than its centre row `j`'s surface lies from `at`; 0 for a row without one.
    pub(super) fn big_hull_depth(&self, j: usize, at: Vector3) -> f64 {
        match surface::nearest_of_row(self.rows, j, at) {
            Some((_, d)) => maxf(f64::from(length(sub(self.rows.positions[j], at))) - d, 0.0),
            None => 0.0,
        }
    }

    // The row of the ship called `id`, wherever it is; -1 for none, or one sheltered inside a station.
    pub(super) fn far_row(&self, id: i64) -> i32 {
        if id == 0 {
            return -1;
        }
        let row = self.rows.row_of_id(id);
        if row >= 0 && self.rows.is_sheltered(row as usize) { -1 } else { row }
    }

    // Whether row `j`'s skin lies within `reach` m of `at`: its center for a row without a surface. The skin is only
    // searched where the bounds do not settle it.
    pub(super) fn within_hull(&self, j: usize, at: Vector3, reach: f64) -> bool {
        let center_m = f64::from(length(sub(self.rows.positions[j], at)));
        if center_m <= reach {
            return true;
        }
        self.rows.surface(j).is_some()
            && center_m - self.rows.radii[j] <= reach
            && surface::nearest_of_row(self.rows, j, at).is_some_and(|(_, d)| d <= reach)
    }

    // Whether a hostile big hull is among the contacts: the ship is fighting at a station.
    pub(super) fn at_hostile_hull(&self) -> bool {
        self.contacts.iter().any(|&r| {
            let j = r as usize;
            self.rows.surface(j).is_some() && self.relation(j) == relations::HOSTILE
        })
    }

    // Row `j`'s velocity at World point `at`: a turning hull's skin moves under it.
    pub(super) fn velocity_at(&self, j: usize, at: Vector3) -> Vector3 {
        match self.rows.surface(j) {
            Some(s) if s.spin_rad_s != 0.0 => add(
                self.rows.velocities[j],
                surface::surface_velocity(&self.rows.bases[j], self.rows.positions[j], s.spin_rad_s, at),
            ),
            Some(_) => add(self.rows.moves_at(j), cross(self.rows.angular[j], sub(at, turns_about(self.rows, j)))),
            None => self.rows.moves_at(j),
        }
    }

    // Hostile `h` (a place in the hostile list) as a row.
    pub(super) fn hostile_row(&self, h: usize) -> usize {
        self.row(self.lists.hostiles[h] as usize)
    }

    // The ranges of the hostile ships the pilot may run from: whom it fights, and for a civilian those without a gun too.
    pub(super) fn feared_m(&self) -> impl Iterator<Item = f64> + '_ {
        let spared = self.own_civilian().then_some(&self.lists.spared).into_iter().flatten();
        let range_m = |&k: &i32| f64::from(length(sub(self.rows.positions[self.row(k as usize)], self.p.position)));
        self.lists.ranges.iter().copied().chain(spared.map(range_m))
    }

    // The rows of those ships.
    pub(super) fn feared(&self) -> impl Iterator<Item = usize> + '_ {
        let spared = self.own_civilian().then_some(&self.lists.spared).into_iter().flatten();
        self.lists.hostiles.iter().chain(spared).map(|&k| self.row(k as usize))
    }

    // `AiContext.in_guard_zone`.
    pub(super) fn in_guard_zone(&self, row: usize) -> bool {
        if self.d.guarded >= 0
            && self.rows.target_ids[row] == self.rows.ids[self.d.guarded as usize]
        {
            return true;
        }
        f64::from(dist_sq(self.rows.positions[row], self.d.guard_point)) <= self.ctx_guard_radius_sq
    }
}

impl<'a> Tick<'a> {
    #[allow(clippy::too_many_arguments)]
    pub(super) fn new(
        rows: &'a Rows,
        field: &'a Field,
        own_row: usize,
        relations: &'a [u8],
        contacts: &'a [i32],
        (wrecks, wreck_pieces): (&'a Rows, &'a [i32]),
        broadcasts: &'a [i32],
        lists: &'a pilot::Lists,
        p: Percept,
        d: Derived,
        ctx: &Context,
    ) -> Self {
        Tick {
            rows,
            own_row,
            fleeing: &field.fleeing,
            alarmed: &field.alarmed,
            hulls: &field.surface_rows,
            points: &field.sub_points,
            alert_zones: &field.alert_zones,
            capitals: &field.capitals,
            runs: field.runs,
            raiders_ix: field.raiders_ix,
            crafts: &field.crafts,
            raiders: field.raiders,
            shot_at_by: 0,
            raid_foes: &field.raid_foes,
            relations,
            contacts,
            wrecks,
            wreck_pieces,
            broadcasts,
            lists,
            p,
            d,
            ctx_guard_radius_sq: ctx.guard_radius_m * ctx.guard_radius_m,
            ctx_slot_offset: ctx.slot_offset,
            ctx_link: ctx.link,
            ctx_link_velocity: ctx.link_velocity,
            ctx_leash_m: ctx.leash_m,
            ctx_catch_up: (ctx.catch_up_m, ctx.catch_up_mps),
            ctx_form_fire: (ctx.form_engage_m, ctx.form_leash_m, ctx.form_off_slot_s),
            ctx_capital_abort: ctx.capital_abort,
            reach_row: -1,
            homing: false,
            out_of_reach: false,
        }
    }
}
