//! The station grid's interceptor batteries in the core's turret step: the big hulls they guard, the pulses they fire at
//! incoming missiles and bolts, the pulses that meet their targets, and the latch a landed hit sets.
use std::sync::Arc;

use godot::prelude::*;

use crate::grid_kernels::{self as gk, KIND_INTERCEPT, KIND_MISSILE, MOUNT_SHIP_BATTERY};
use crate::intercept_kernels as ik;
use crate::relations::HOSTILE;
use crate::sim_core::ScsSimCore;
use crate::turret_kernels::{self as tk, Mounts};
use crate::v3::dist_sq;

use super::Interceptions;

impl ScsSimCore {
    // The rows of every big hull (the station's frame and drum): what blocks a grid gun and what an interceptor guards.
    pub(super) fn grid_surface_rows(&mut self, out: &mut Vec<usize>) {
        let bodies = self.sorted_surface_bodies();
        out.clear();
        for &b in &bodies {
            if let Ok(r) = usize::try_from(self.row_for_kernel(b))
                && self.rows.surface(r).is_some()
            {
                out.push(r);
            }
        }
        self.turrets.surface_bodies = bodies;
    }

    // The big hulls' body ids in order, in the turrets' reused buffer (the caller hands it back): no allocation a tick.
    pub(super) fn sorted_surface_bodies(&mut self) -> Vec<i64> {
        let mut bodies = std::mem::take(&mut self.turrets.surface_bodies);
        bodies.clear();
        bodies.extend(self.surfaces.keys().copied());
        bodies.sort_unstable();
        bodies
    }

    // The interceptor batteries' tick (D75, on the battery model the capitals share). First the pulses in flight meet what
    // their last move touched. Then each battery looks at the hostile missiles and pulse bolts within its reach whose path meets
    // the hull (any such shot sets the grid weapons free against its side: it was fired at the station), and when its next
    // barrel is ready fires a pulse at one it can reach (`intercept_kernels::fire_battery`): a missile first, then the one that
    // hits soonest, inside its arc, not behind the hull and not already covered by enough pulses for its toughness.
    pub(super) fn step_interceptors(
        &mut self,
        m: &mut Mounts,
        surface_rows: &[usize],
        now_s: f64,
        delta: f64,
        tick: i64,
    ) -> Interceptions {
        let mut out = Interceptions::default();
        if !m.kind.iter().any(|&k| gk::is_battery(k)) {
            return out;
        }
        if self.bolts.ids.is_empty() {
            drop_charges(m);
            return out;
        }
        self.meet_pulses(&mut out);
        if surface_rows.is_empty() && !m.kind.contains(&MOUNT_SHIP_BATTERY) {
            drop_charges(m);
            return out;
        }
        self.turrets.book.refresh(&self.bolts, now_s);
        let mut incoming = std::mem::take(&mut self.turrets.incoming);
        let mut taken = std::mem::take(&mut self.turrets.taken);
        taken.clear();
        taken.resize(self.bolts.ids.len(), 0);
        let mut hull_times = std::mem::take(&mut self.turrets.hull_times);
        hull_times.clear();
        hull_times.resize(self.bolts.ids.len(), ik::NOT_SWEPT);
        let relations = Arc::clone(&self.turrets.relations);
        let mut book = std::mem::take(&mut self.turrets.book);
        // New pulses join the rows after the loop: adding a row moves the rows the loop indexes.
        let mut fired: Vec<(usize, ik::Fired)> = Vec::new();
        // The hulls the batteries guard, by the people they fire for (one, but for a second side's station).
        let (mut guarded, mut guarded_for) = (Vec::new(), None);
        for s in 0..m.taken.len() {
            if !m.taken[s] || !m.live[s] || m.out[s] || !gk::is_battery(m.kind[s]) {
                continue;
            }
            // A charge lasts only while there is a shot to take: dropped here, taken up again at the trigger.
            let charge_from = m.rig[s].as_mut().map_or(f64::NAN, |r| std::mem::replace(&mut r.charge_from, f64::NAN));
            // A ship's own battery guards that ship alone and heeds no grid's latch.
            let of_ship = m.kind[s] == MOUNT_SHIP_BATTERY;
            // A battery told its one shooter fires at that shooter's projectiles alone, whatever the latch says.
            let only = m.only[s];
            if !m.ready(s) || only < 0 || (only == 0 && !of_ship && self.turrets.latch.is_off(m.faction_ix[s])) {
                continue;
            }
            let Some(own) = gk::firing_row(&self.rows, self.row_for_kernel(m.body[s])) else {
                continue;
            };
            let f = tk::frame(&self.rows.bases[own], self.rows.positions[own], m.local[s], m.up[s], m.forward[s]);
            let g = m.faction_ix[s];
            let own_hull = self.turrets.hulls.of(m.body[s]);
            if of_ship {
                tk::hunt::incoming(&self.rows, own, own_hull, &self.bolts, g, &relations, f.pivot, m.gun[s].range_m, now_s, &mut incoming);
            } else {
                if guarded_for != Some(g) {
                    guarded_for = Some(g);
                    gk::guarded_rows(&self.rows, surface_rows, g, &relations, &mut guarded);
                    hull_times.fill(ik::NOT_SWEPT);
                }
                gk::incoming(
                    &self.rows,
                    &guarded,
                    &self.bolts,
                    g,
                    &relations,
                    f.pivot,
                    m.gun[s].range_m,
                    now_s,
                    &mut hull_times,
                    &mut incoming,
                );
            }
            if only > 0 {
                incoming.retain(|c| self.bolts.shooters[c.bolt as usize] == only);
            } else if !of_ship {
                for c in &incoming {
                    self.turrets.latch.set(g, self.bolts.faction_ix[c.bolt as usize]);
                }
            }
            let Some(mut battery) = self.turrets.batteries.get(s).copied().flatten() else {
                continue;
            };
            let charges = m.rig[s].is_some_and(|r| r.charge_s > 0.0);
            if !charges && (now_s + 1e-6 < m.ready_at[s] || !battery.barrel_ready(now_s)) {
                continue;
            }
            let ready_at = m.ready_at[s].max(battery.ready_at[battery.next]);
            let volley = m.rig[s].map_or(1, |r| r.volley).clamp(1, battery.count);
            let gun = m.gun[s];
            let rows = &self.rows;
            let mut at = ik::BatteryAt {
                velocity: gk::mount_velocity(rows, own, f.pivot),
                frame: f,
                min_elevation: m.min_elevation[s],
                azimuth: m.azimuth[s],
                elevation: m.elevation[s],
                battery: &mut battery,
                gun: &gun,
                lane: m.id[s].wrapping_mul(1 << 20).wrapping_add(m.shots[s]),
            };
            let line_clear = |from, to| {
                !(if of_ship {
                    tk::own_hull::line_blocked(&rows.bases[own], rows.positions[own], from, to, own_hull)
                } else {
                    gk::line_blocked(rows, surface_rows, 0, from, to)
                })
            };
            let shot = if charges {
                // A battery that charges does so for a shot it will take: the charge begins with one in hand that will still
                // be coming when the charge is full, and one with nothing left to take is dropped. It fires once charged and
                // ready.
                let pick = ik::pick_battery(&at, &self.bolts, &incoming, &book.cover, &taken, |_| 0, line_clear, now_s, delta);
                let (Some(pick), Some(r)) = (pick, m.rig[s].as_mut()) else {
                    continue;
                };
                if charge_from.is_nan() && pick.hit_in_s < r.charge_s + 2.0 * delta {
                    continue;
                }
                r.charge_from = charge_from;
                if !r.pull(ready_at, now_s) {
                    continue;
                }
                ik::fire_battery_at(&mut at, &self.bolts, pick.bolt as usize, &mut book.cover, &mut taken, now_s, delta, tick)
            } else {
                let fired = ik::fire_battery(&mut at, &self.bolts, &incoming, &mut book.cover, &mut taken, |_| 0, line_clear, now_s, delta, tick);
                let Some(fired) = fired else {
                    continue;
                };
                fired
            };
            fired.push((s, shot));
            m.shots[s] += 1;
            // The rest of a volley follows the first barrel onto the same shot, each pulse from its own muzzle.
            for _ in 1..volley {
                at.lane = at.lane.wrapping_add(1);
                at.azimuth = shot.azimuth;
                at.elevation = shot.elevation;
                let more = ik::fire_battery_at(&mut at, &self.bolts, shot.target_row, &mut book.cover, &mut taken, now_s, delta, tick);
                fired.push((s, more));
                m.shots[s] += 1;
            }
            self.turrets.batteries[s] = Some(battery);
            m.ready_at[s] = now_s + gun.interval_s;
            m.azimuth[s] = shot.azimuth;
            m.elevation[s] = shot.elevation;
        }
        for (s, shot) in fired {
            let gun = m.gun[s];
            let id = self.add_owned_bolt(
                shot.muzzle,
                shot.velocity,
                m.faction_ix[s],
                m.body[s],
                KIND_INTERCEPT,
                gun.hit_radius,
                0.0,
                gun.color,
                gun.look,
                now_s + gun.lifetime_s,
            );
            book.pulses.insert(id, ik::Pulse { battery: s as i64, target: shot.target, meet_at: shot.meet_at });
            self.turrets.grid_pulses += 1;
            out.shot_slots.push(s as i32);
            out.shot_starts.push(shot.muzzle);
            out.shot_ids.push(id);
            out.shot_barrels.push(shot.barrel as i32);
        }
        self.turrets.book = book;
        self.turrets.incoming = incoming;
        self.turrets.taken = taken;
        self.turrets.hull_times = hull_times;
        out
    }

    // The grid's pulses that met a shot along the bolts' last move: the pulse spent, the shot one hit fewer (spent at
    // none left), reported with the battery that fired the pulse, where they met, the shot's colour (its flash and spark)
    // and whether it went down. Only the grid's own pulses: a capital's meet in its own step (`capital_gun_rows`).
    fn meet_pulses(&mut self, out: &mut Interceptions) {
        let mut hits = std::mem::take(&mut self.turrets.pulse_hits);
        let mut scratch = std::mem::take(&mut self.turrets.pulse_scratch);
        {
            let (b, t) = (&self.bolts, &self.turrets);
            ik::pulse_hits_by(
                b,
                |p| t.book.owns(b.ids[p]),
                |p, q| t.relations.of(b.faction_ix[p], b.faction_ix[q]) == HOSTILE,
                &mut scratch,
                &mut hits,
            );
        }
        for h in &hits {
            let (p, q) = (h.pulse as usize, h.target as usize);
            let b = &self.bolts;
            let at = ik::meeting_point(b, h);
            let slot = self.turrets.book.pulses.get(&b.ids[p]).map_or(-1, |info| info.battery as i32);
            if h.downed {
                self.turrets.grid_intercepts += 1;
                self.turrets.grid_missile_intercepts += i64::from(b.kinds[q] == KIND_MISSILE);
            }
            let c = b.colors[q];
            out.kill_slots.push(slot);
            out.kill_ids.push(b.ids[q]);
            out.kill_points.push(at);
            out.kill_colors.push(Color::from_rgba(c[0], c[1], c[2], c[3]));
            out.kill_downed.push(u8::from(h.downed));
        }
        ik::apply_hits(&mut self.bolts, &hits);
        self.turrets.pulse_hits = hits;
        self.turrets.pulse_scratch = scratch;
    }

    // A landed hit sets the grid weapons free against the shooter's side when the victim is the station or a friendly
    // within a grid gun's range of its mount (D75).
    pub(super) fn latch_on_hit(&mut self, victim: i64, shooter: i64) {
        let t = &self.turrets;
        if t.posts.is_empty() && !t.mounts.kind.iter().zip(&t.mounts.taken).any(|(&k, &u)| u && gk::is_grid(k)) {
            return;
        }
        let (Ok(v), Ok(a)) = (
            usize::try_from(self.row_for_kernel(victim)),
            usize::try_from(self.row_for_kernel(shooter)),
        ) else {
            return;
        };
        let enemy = self.rows.faction_ix[a];
        let mut set: Vec<u32> = Vec::new();
        for s in 0..t.mounts.taken.len() {
            if !t.mounts.taken[s] || !gk::is_grid(t.mounts.kind[s]) {
                continue;
            }
            let g = t.mounts.faction_ix[s];
            if set.contains(&g) || t.latch.is_free(g, enemy) {
                continue;
            }
            let near = |p: Vector3| self.near_grid_gun(g, p);
            if gk::hit_frees(&self.rows, v, enemy, g, &t.relations, near) {
                set.push(g);
            }
        }
        for &(body, reach_m) in &t.posts {
            let Some(own) = gk::firing_row(&self.rows, self.row_for_kernel(body)) else {
                continue;
            };
            let g = self.rows.faction_ix[own];
            let near = |p: Vector3| f64::from(dist_sq(p, self.rows.positions[own])) <= reach_m * reach_m;
            if !set.contains(&g) && !t.latch.is_free(g, enemy) && gk::hit_frees(&self.rows, v, enemy, g, &t.relations, near) {
                set.push(g);
            }
        }
        for g in set {
            self.turrets.latch.set(g, enemy);
        }
    }

    // Whether World point `p` lies within any of grid people `g`'s guns' ranges of its mount.
    fn near_grid_gun(&self, g: u32, p: Vector3) -> bool {
        let m = &self.turrets.mounts;
        (0..m.taken.len()).any(|s| {
            if !m.taken[s] || !gk::is_grid(m.kind[s]) || m.faction_ix[s] != g {
                return false;
            }
            let Some(own) = gk::firing_row(&self.rows, self.row_for_kernel(m.body[s])) else {
                return false;
            };
            let pivot = crate::v3::add(crate::v3::xform(&self.rows.bases[own], m.local[s]), self.rows.positions[own]);
            let range = m.gun[s].range_m;
            f64::from(dist_sq(pivot, p)) <= range * range
        })
    }
}

// Ends every charging battery's charge under way: nothing is left for it to take.
fn drop_charges(m: &mut Mounts) {
    for s in 0..m.taken.len() {
        if gk::is_battery(m.kind[s]) && let Some(r) = m.rig[s].as_mut() {
            r.charge_from = f64::NAN;
        }
    }
}
