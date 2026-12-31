//! One think of the brain: perception, context, selection, the behaviour in control, avoidance and re-seek.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd};
use crate::keep_out;
use crate::kernels::{bars, contact, pilot};
use crate::prey::Shooter;
use crate::relations;
use crate::rows::{Bolts, Rows};
use crate::stealth;
use crate::surface;
use crate::v3::{add, clampf, col_c, cross, distance, dot, length, neg, scale, sub, xform};

use super::formation::Gunner;
use super::idle;
use super::reach;
use super::steer::{Goal, Wish, detour_round, detour_run, first_named, keep, seek_velocity, strayed};
use super::tick::{Derived, Percept, Tick};
use super::way_out;
use super::{
    Brain, CLOSE_FIRE_M, Field, Inputs, KEEP_ATTACKER_S, KIND_ATTACK, KIND_EVADE, KIND_FOLLOW_PATH, KIND_FORMATION,
    KIND_GUARD, KIND_RALLY, KIND_RAM, KIND_RETREAT, ORDER_ATTACK_MY_TARGET, ORDER_HOLD_POSITION, Output, SENSOR_RANGE_M,
    SURFACE_SIGHT_M, SURFACE_SIGHT_MAX_M, Scratch, TARGET_NONE, URGENT_SEEK_HORIZON_S, holds_fire,
};

/// How far ahead a ship that flies off with no place to go to looks for big hulls in its way, s.
const LOOK_S: f32 = 8.0;
/// Going round a hull its nose is on the change of velocity until that is this small, then on its way, m/s.
const FACE_DV_MPS: f64 = 15.0;
/// The mains of a ship in a tight turn round a hull wait until its nose is this near the way they are to push (a cosine).
const HOLD_MAINS_COS: f64 = std::f64::consts::FRAC_1_SQRT_2;

impl Brain {
    /// One think (`AiPilotDriver.step` from the perception to the command): the lists picked from the rows as the driver
    /// picks them, `AiContext.refresh`, the selection, the behaviour in control, the avoidance filter and the re-seek.
    /// None when the ship has no row this tick.
    #[allow(clippy::too_many_arguments)]
    pub fn think(
        &mut self,
        rows: &Rows,
        bolts: &Bolts,
        work: &mut contact::Work<'_>,
        field: &Field,
        own_row: usize,
        scratch: &mut Scratch,
        keep_scratch: &mut Vec<i64>,
        inputs: &Inputs,
    ) -> Output {
        // The perception of the own row.
        let basis = rows.bases[own_row];
        let p = Percept {
            now_s: inputs.now_s,
            position: rows.positions[own_row],
            basis,
            velocity: rows.velocities[own_row],
            angular: rows.angular[own_row],
            forward: neg(col_c(&basis)),
            hull_fraction: inputs.hull_fraction,
            muzzle_offset: xform(&basis, self.ship.muzzle_local),
            incoming_fire: 0,
            last_hit_s: inputs.last_hit_s,
            last_bolt_hit_s: inputs.last_bolt_hit_s,
            last_attacker_id: inputs.last_attacker_id,
            friendly_fire: inputs.friendly_fire,
            origin: inputs.origin,
        };
        // The lists, as `ContactScan` picks them: the nearest k (the nearest hostile and the keeps when the cut left any
        // out), the nearest statics, the incoming fire and the broadcasts.
        let view = contact::View {
            body_ids: &rows.body_ids,
            positions: &rows.positions,
            body_faction: &rows.faction_ix,
            body_flags: &rows.flags,
            observer: rows.faction_ix[own_row],
            is_ship: &rows.rigid,
            reach: &rows.reach,
            is_static: &rows.is_static,
            is_mine: &rows.is_mine,
            radii: &rows.radii,
            bolt_positions: &bolts.positions,
            bolt_velocities: &bolts.velocities,
            bolt_faction: &bolts.faction_ix,
            bolt_shooters: &bolts.shooters,
            spared: rows.spared_by(own_row),
        };
        scratch.hostile_row.clear();
        scratch.friendly_row.clear();
        for &r in inputs.relations {
            scratch.hostile_row.push(r == relations::HOSTILE);
            scratch.friendly_row.push(r == relations::FRIENDLY);
        }
        contact::nearest_among(
            &view,
            work.query,
            &field.ship_rows,
            Some(&scratch.hostile_row),
            inputs.own_body_id,
            p.position,
            inputs.nearest_k,
            SENSOR_RANGE_M,
            &mut scratch.contacts,
        );
        if scratch.contacts.last() == Some(&-1) {
            scratch.contacts.pop();
            self.keep_ids(keep_scratch);
            if inputs.selected_id != 0 {
                keep_scratch.push(inputs.selected_id);
            }
            if inputs.last_attacker_id != 0 && inputs.now_s - inputs.last_hit_s <= KEEP_ATTACKER_S {
                keep_scratch.push(inputs.last_attacker_id);
            }
            let range_sq = SENSOR_RANGE_M * SENSOR_RANGE_M;
            for &id in keep_scratch.iter() {
                if id > 0 {
                    keep(
                        rows,
                        &mut scratch.contacts,
                        rows.row_of_id(id),
                        inputs.own_body_id,
                        p.position,
                        range_sq,
                    );
                }
            }
            // Every row with the objective's or the guarded ship's name, as `ContactScan._keep_named` keeps them: from the
            // tick's name index, or matched now for a name pushed since it was built.
            for key in [&self.ctx.objective_key, &self.ctx.guard_key] {
                if key.is_empty() {
                    continue;
                }
                scratch.named.clear();
                match field.named.iter().find(|(k, _)| k == key) {
                    Some((_, list)) => scratch.named.extend_from_slice(list),
                    None => {
                        let wanted = rows.name_id(key);
                        if wanted != 0 {
                            scratch.named.extend(
                                rows.name_ids
                                    .iter()
                                    .enumerate()
                                    .filter(|(_, n)| **n == wanted)
                                    .map(|(r, _)| r as u32),
                            );
                        }
                    }
                }
                for i in 0..scratch.named.len() {
                    keep(
                        rows,
                        &mut scratch.contacts,
                        scratch.named[i] as i32,
                        inputs.own_body_id,
                        p.position,
                        range_sq,
                    );
                }
            }
            scratch.contacts.sort_unstable();
        }
        // A big hull near enough to matter is a contact however crowded the cut was: its skin always reaches
        // avoidance, the fire lane and the attack.
        // One a fast ship sees from farther off is for its way out alone (`far_hulls`).
        let way_out_m = f64::from(length(p.velocity)) * way_out::ahead_s(&self.ship.capability);
        let sight_m = clampf(way_out_m, SURFACE_SIGHT_M, SURFACE_SIGHT_MAX_M);
        scratch.far_hulls.clear();
        for &r in &field.surface_rows {
            let (j, i) = (r as usize, r as i32);
            if rows.body_ids[j] == inputs.own_body_id || scratch.contacts.contains(&i) {
                continue;
            }
            if f64::from(distance(rows.positions[j], p.position)) - rows.radii[j] > sight_m {
                continue;
            }
            match surface::nearest_of_row(rows, j, p.position) {
                Some((_, d)) if d <= SURFACE_SIGHT_M => {
                    let at = scratch.contacts.partition_point(|&x| x < i);
                    scratch.contacts.insert(at, i);
                }
                Some((_, d)) if d <= sight_m => scratch.far_hulls.push(i),
                _ => {}
            }
        }
        contact::see_whole_hulls(&rows.carried, &mut scratch.contacts);
        if inputs.lean {
            scratch.statics.clear();
        } else {
            contact::statics_into(
                &view,
                work,
                &scratch.friendly_row,
                inputs.own_body_id,
                p.position,
                inputs.static_k,
                SENSOR_RANGE_M,
                &mut scratch.statics,
            );
        }
        let mut p = p;
        // No bolt can be incoming from farther than the fastest bolt and the ship's own speed carry in the horizon, plus
        // the miss distance: the grid gives the same count as the loop over every bolt.
        let reach_max = (field.max_bolt_speed + f64::from(length(p.velocity))) * 2.0 + 15.0 + 1.0;
        p.incoming_fire = if inputs.lean {
            0
        } else {
            contact::incoming_near(
                &view,
                &scratch.hostile_row,
                inputs.own_body_id,
                p.position,
                p.velocity,
                &field.bolt_cells,
                work.grid.cell_m,
                reach_max,
                &mut scratch.bolt_candidates,
            )
        };
        // A raider remembers who shoots at it, a miss that comes close as well as a hit; far out no bolt is seen coming, and the
        // rolled shots say it.
        let shot_at_by = if field.raiders_ix == Some(view.observer) {
            let memory_s = field.raiders.shot_at_s;
            let hit_s = self.answers_hit_s(rows, inputs);
            if inputs.now_s - hit_s <= memory_s {
                self.shooter.note(inputs.last_attacker_id, hit_s, memory_s);
            }
            let (body, at_s) = if inputs.lean {
                let me = &inputs.own_body_id;
                field.shots_at.get(me).copied().unwrap_or((0, f64::NEG_INFINITY))
            } else if p.incoming_fire > 0 {
                (contact::incoming_from(&view, &scratch.hostile_row, inputs.own_body_id, p.position, p.velocity, &scratch.bolt_candidates), inputs.now_s)
            } else {
                (0, f64::NEG_INFINITY)
            };
            if inputs.now_s - at_s <= memory_s
                && let Some(j) = rows.body_ids.iter().position(|&b| b == body && b != 0)
            {
                self.shooter.note(rows.ids[j], at_s, memory_s);
            }
            if self.shooter.id != 0 && rows.row_of_id(self.shooter.id) < 0 {
                self.shooter = Shooter::default();
            }
            if self.current_kind() == i32::from(KIND_EVADE) {
                self.shooter.wait(inputs.now_s, memory_s);
            }
            self.shooter.live(inputs.now_s, memory_s)
        } else {
            0
        };
        contact::broadcasts_among(
            &view,
            &field.broadcasters,
            inputs.own_body_id,
            p.position,
            SENSOR_RANGE_M,
            &mut scratch.broadcasts,
        );
        // A hostile stealthy ship is silent to this one.
        if !rows.stealth.levels.is_empty() {
            let hostile_row = &scratch.hostile_row;
            scratch.broadcasts.retain(|&i| {
                let j = i as usize;
                let shown = rows.seen_ix(j, view.observer) as usize;
                stealth::level(rows, j) == stealth::NONE || hostile_row.get(shown) != Some(&true)
            });
        }
        self.contacts_seen = scratch.contacts.len() as i64;
        // A civilian is frightened by any ship's fire that comes close to its hull, and when that ship had it
        // selected the fire was meant: its turrets may answer (the job hands the pair to the turrets' memory).
        self.provoked_by = 0;
        if !inputs.lean && rows.is_civilian(own_row) {
            let shooter = contact::close_fire_from(
                &view,
                inputs.own_body_id,
                p.position,
                p.velocity,
                self.ship.radius + CLOSE_FIRE_M,
                &field.bolt_cells,
                work.grid.cell_m,
                reach_max + self.ship.radius,
                &mut scratch.bolt_candidates,
            );
            if let Some(&r) = scratch.contacts.iter().find(|&&r| rows.body_ids[r as usize] == shooter && shooter != 0) {
                let j = r as usize;
                let relation = inputs.relations.get(rows.seen_ix(j, rows.faction_ix[own_row]) as usize).copied().unwrap_or(relations::NEUTRAL);
                // A hostile's fire is M5's business (the threat list); this is for everyone else's. A big hull's (the
                // station's grid) is aimed past its traffic, not at it.
                if relation != relations::HOSTILE && rows.surface(j).is_none() {
                    self.retreat.scare(shooter, p.now_s);
                    if rows.target_ids[j] == rows.ids[own_row] {
                        self.provoked_by = shooter;
                    }
                }
            }
        }
        // `AiContext.refresh`.
        pilot::context_lists(
            rows,
            inputs.relations,
            rows.faction_ix[own_row],
            &scratch.contacts,
            p.position,
            inputs.self_id,
            self.ctx.leader_id,
            |j| rows.spares(own_row, j) && !self.ctx.is_sent_at(rows, j),
            &mut scratch.lists,
        );
        scratch.wreck_pieces.clear();
        let pieces = inputs.wrecks.ids.len();
        if !inputs.lean {
            scratch.wreck_pieces.extend((0..pieces).filter_map(|j| {
                let off_m = f64::from(distance(inputs.wrecks.positions[j], p.position)) - inputs.wrecks.radii[j];
                (off_m <= SURFACE_SIGHT_M).then_some(j as i32)
            }));
        }
        let mut tick = Tick::new(
            rows,
            field,
            own_row,
            inputs.relations,
            &scratch.contacts,
            (inputs.wrecks, &scratch.wreck_pieces),
            &scratch.broadcasts,
            &scratch.lists,
            p,
            Derived {
                leader: -1,
                objective: -1,
                objective_range_m: f64::INFINITY,
                guarding: false,
                guard_point: Vector3::ZERO,
                guard_velocity: Vector3::ZERO,
                guarded: -1,
            },
            &self.ctx,
        );
        // With no hauler about, raiders pick among those they fight as every pilot does; but one sent at something breaks off for
        // whoever shoots at it, and a warship that shoots is not left alone.
        self.at_prey = (0..tick.lists.hostiles.len()).any(|h| tick.prey(tick.hostile_row(h)).is_some());
        let by_warship = usize::try_from(rows.row_of_id(shot_at_by)).is_ok_and(|j| tick.raider_shuns(j));
        if self.at_prey || by_warship || self.ctx.is_on_its_own_errand() {
            tick.shot_at_by = shot_at_by;
        }
        let mut d = tick.d;
        if scratch.lists.leader >= 0 {
            d.leader = scratch.contacts[scratch.lists.leader as usize];
        } else if self.ctx.carrier_wing {
            d.leader = tick.far_row(self.ctx.leader_id);
        }
        if !self.ctx.guard_key.is_empty() {
            let guarded = first_named(rows, &scratch.contacts, &self.ctx.guard_key);
            self.ctx.guard_id = if guarded >= 0 {
                rows.ids[guarded as usize]
            } else {
                0
            };
            if guarded >= 0 {
                let g = guarded as usize;
                let forward = tick.forward_of(g);
                let up = tick.up_of(g);
                let right = cross(forward, up);
                let o = self.ctx.guard_offset;
                d.guard_point = sub(
                    add(add(rows.positions[g], scale(right, o.x)), scale(up, o.y)),
                    scale(forward, o.z),
                );
                d.guard_velocity = rows.velocities[g];
                d.guarding = true;
                d.guarded = guarded;
            }
        } else if let Some(post) = self.ctx.guard_post {
            d.guard_point = p.local_of(post);
            d.guard_velocity = Vector3::ZERO;
            d.guarding = true;
        }
        if !self.ctx.objective_key.is_empty() {
            let mut objective = first_named(rows, &scratch.contacts, &self.ctx.objective_key);
            if objective < 0 {
                objective = first_named(rows, &scratch.broadcasts, &self.ctx.objective_key);
            }
            // A raid knows where the ship is it was sent at, one that keeps silent too.
            if objective < 0 && tick.is_raider() {
                objective = tick.far_named(&self.ctx.objective_key);
            }
            self.ctx.objective_id = if objective >= 0 {
                rows.ids[objective as usize]
            } else {
                0
            };
            if objective >= 0 {
                d.objective = objective;
                d.objective_range_m =
                    f64::from(distance(rows.positions[objective as usize], p.position));
            }
        }
        // A carrier's wing sent at a target flies to it from any range, as a pilot does to its objective.
        if self.ctx.carrier_wing && self.ctx.order == ORDER_ATTACK_MY_TARGET && d.objective < 0 {
            let sent_at = tick.far_row(self.ctx.leader_target_id);
            if sent_at >= 0 && tick.relation(sent_at as usize) == relations::HOSTILE {
                d.objective = sent_at;
                d.objective_range_m = f64::from(distance(rows.positions[sent_at as usize], p.position));
            }
        }
        tick.d = d;
        self.circles = tick.prize().is_some();
        self.ctx.strayed = strayed(&tick, &self.ctx);
        reach::keep(&mut tick, &mut self.ctx);
        // `AiPilot.think`.
        self.select(&tick, inputs.dt);
        let mut out = Output::default();
        let mut detouring = false;
        self.has_desired_velocity = false;
        self.desired_all_axes = false;
        if self.current < 0 {
            self.wanted_target_id = TARGET_NONE;
        } else {
            let kind = self.behaviours[self.current as usize];
            let mut cmd = FlightCmd::default();
            let mut fire = false;
            let mut wish = Wish { side: self.side, ..Wish::default() };
            match kind {
                KIND_RAM => self.ram.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_RETREAT => self.retreat.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_EVADE => self
                    .evade
                    .think(&tick, &self.ship, inputs.dt, &mut cmd, &mut wish),
                KIND_ATTACK => {
                    fire = self
                        .attack
                        .think(&tick, &self.ship, inputs.dt, &mut cmd, &mut wish)
                }
                KIND_GUARD => self.guard.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_FORMATION => {
                    // A ship in its slot shoots at what comes into its guns' reach unless the order holds its fire;
                    // only a pilot that attacks at all, and never a passive one.
                    let gunner = (!holds_fire(self.ctx.order)
                        && !self.attack.passive
                        && self.index_of(KIND_ATTACK) >= 0)
                        .then(|| Gunner {
                            tactics: self.profile.tactics,
                            aim: self.attack.aim_offset_at(tick.p.now_s),
                        });
                    fire = self.formation.think(
                        &tick,
                        &self.ship,
                        inputs.dt,
                        self.ctx.order == ORDER_HOLD_POSITION,
                        gunner,
                        &mut cmd,
                        &mut wish,
                    )
                }
                KIND_RALLY => self.rally.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_FOLLOW_PATH => self.path.think(
                    &tick,
                    &self.ship,
                    &self.ctx.route,
                    inputs.dt,
                    &mut cmd,
                    &mut wish,
                ),
                _ => idle::think(&tick, &self.ctx, &self.ship, self.profile.idle_hold, &mut cmd, &mut wish),
            }
            // One whose straight way lies through a big hull flies round the hull instead.
            if let Some(round) = self.round_hulls(&tick, kind, inputs.lean, &mut wish) {
                let dv = sub(round, tick.p.velocity);
                let nose = if f64::from(length(dv)) > FACE_DV_MPS { dv } else { round };
                cmd = FlightCmd::default();
                cmd.rot = brain_maths::face(&tick.p.basis, nose, self.ship.capability.rate_max, brain_maths::K_FACE);
                let tight = wish.side.tight(p.now_s);
                seek_velocity(&mut cmd, &tick.p, &self.ship.capability, round, tight, &mut wish);
                fire = false;
                detouring = true;
                self.coming_back = true;
            } else if self.coming_back {
                let dv = sub(wish.velocity, tick.p.velocity);
                self.coming_back = wish.goal.is_some() && f64::from(length(dv)) > FACE_DV_MPS;
                if self.coming_back {
                    cmd.rot = brain_maths::face(&tick.p.basis, dv, self.ship.capability.rate_max, brain_maths::K_FACE);
                }
            }
            self.side = wish.side;
            self.desired_velocity = wish.velocity;
            self.has_desired_velocity = wish.has;
            self.desired_all_axes = wish.all_axes;
            self.wanted_target_id = match kind {
                KIND_ATTACK => self.attack.target_id(),
                KIND_RAM => self.ram.target_id(),
                KIND_FOLLOW_PATH => self.path.target_id(&self.ctx.route),
                KIND_FORMATION => self.formation.target_id(),
                _ => TARGET_NONE,
            };
            self.ctx.current_target_id = self.wanted_target_id.max(0);
            if kind == KIND_ATTACK && self.wanted_target_id > 0 {
                self.ctx.attack_target_id = self.wanted_target_id;
            }
            self.avoid_exempt_id = if kind == KIND_RAM && self.ram.committed {
                self.ram.target_id_value
            } else {
                0
            };
            if !self.profile.fires || (fire && self.is_out_of_lock(rows, own_row, inputs.relations)) {
                fire = false;
            }
            out.flight = cmd;
            out.fire = fire;
        }
        self.ram.remember_pick(&tick, &self.ctx);
        // With its main engines shot out a crew does nothing but stop, whatever it was about; a dock's or gate's lane still leads it.
        let brakes = tick.is_adrift()
            && !(self.current_kind() == i32::from(KIND_FOLLOW_PATH) && self.ctx.route.as_ref().is_some_and(|r| r.precise));
        if brakes {
            out.flight = FlightCmd::default();
            self.has_desired_velocity = false;
        }
        // `AiPilotDriver._avoid`: the brain's wish through the avoidance filter, re-sought when it changed.
        // Flying round a hull is avoiding it, whether or not the filter below changes anything more.
        self.avoiding = detouring;
        self.avoiding_urgent = false;
        let mut steered: Option<Vector3> = None;
        let mut pulls_out = false;
        // A docking lane leads through a big hull's openings (a tunnel, a bay's mouth): the lane is trusted against
        // the hulls, and only ships and rocks are dodged on it. Not the way back to it after a flee.
        let on_lane = self.current_kind() == i32::from(KIND_FOLLOW_PATH)
            && self.ctx.route.as_ref().is_some_and(|r| r.precise && !self.path.rejoins(&tick, r));
        // One clear of its carrier's turn has reckoned with the hull as it swings; avoidance sees it as if it stood still.
        let past_hulls = on_lane || (self.current_kind() == i32::from(KIND_FORMATION) && self.formation.sweep.on);
        // A raider that holds its range off its prey has reckoned with that hull, its drum and doors included: neither avoidance nor the
        // way out below sees them.
        let held_off = if !inputs.lean && self.current_kind() == i32::from(KIND_ATTACK) && self.attack.holds_off() {
            usize::try_from(rows.row_of_id(self.wanted_target_id)).ok().map(|j| rows.body_ids[j])
        } else {
            None
        };
        if let Some(prey) = held_off {
            scratch.lane_contacts.clear();
            scratch.lane_contacts.extend(scratch.contacts.iter().copied().filter(|&r| !rows.is_part_of(r as usize, prey)));
        }
        // Far from a gate one distance is all its arms cost a think.
        scratch.near_gates.clear();
        if !inputs.lean {
            let gates = inputs.gates;
            scratch.near_gates.extend((0..gates.ids.len()).filter(|&j| {
                f64::from(distance(gates.positions[j], p.position)) - gates.radii[j] <= SURFACE_SIGHT_M
            }).map(|j| j as i32));
        }
        if !inputs.lean
            && !out.flight.brake
            && !(scratch.contacts.is_empty()
                && scratch.statics.is_empty()
                && inputs.wrecks.ids.is_empty()
                && scratch.near_gates.is_empty())
        {
            let wish = if self.has_desired_velocity {
                self.desired_velocity
            } else {
                p.velocity
            };
            let cap = &self.ship.capability;
            if past_hulls {
                scratch.lane_contacts.clear();
                scratch.lane_contacts.extend(
                    scratch.contacts.iter().copied().filter(|&r| rows.surface(r as usize).is_none()),
                );
            }
            // A wingman forming up keeps off its friends whatever the dodges ask, and one of a carrier's many at all times.
            scratch.friend_rows.clear();
            if self.current_kind() == i32::from(KIND_FORMATION) || self.ctx.carrier_wing {
                let relation = |j: usize| inputs.relations.get(rows.seen_ix(j, rows.faction_ix[own_row]) as usize).copied();
                scratch.friend_rows.extend(scratch.contacts.iter().copied().filter(|&r| {
                    let j = r as usize;
                    j != own_row
                        && rows.rigid[j]
                        && rows.surface(j).is_none()
                        && relation(j) == Some(relations::FRIENDLY)
                }));
            }
            let ship = pilot::Ship {
                position: p.position,
                velocity: p.velocity,
                radius: self.ship.radius,
                a_retro: cap.a_retro,
                rate_max_x: f64::from(cap.rate_max.x),
                rate_max_y: f64::from(cap.rate_max.y),
                a_rcs_x: cap.a_rcs_x,
                a_rcs_y: cap.a_rcs_y,
                tie_hash: self.ship.tie_hash,
            };
            // The pieces of a wreck and the arms of a gate first: the living hulls have the last word.
            let mut past = pilot::avoid(inputs.wrecks, &ship, &scratch.wreck_pieces, &[], 0, wish);
            if !scratch.near_gates.is_empty() {
                let round = bars::avoid_bars(inputs.gates, &ship, &scratch.near_gates, past.v_des);
                past = pilot::Avoided {
                    v_des: round.v_des,
                    urgent: past.urgent || round.urgent,
                    pull_out: past.pull_out || round.pull_out,
                };
            }
            let mut avoided = pilot::avoid_on_course(
                rows,
                &ship,
                if past_hulls || held_off.is_some() { &scratch.lane_contacts } else { &scratch.contacts },
                &scratch.statics,
                self.avoid_exempt_id,
                &scratch.friend_rows,
                past.v_des,
                self.side.going(p.now_s).then_some(wish),
            );
            avoided.urgent |= past.urgent;
            avoided.pull_out |= past.pull_out;
            pulls_out = avoided.pull_out;
            if avoided.v_des != wish || avoided.pull_out {
                self.avoiding = true;
                self.avoiding_urgent = avoided.urgent;
                let horizon = if avoided.urgent {
                    URGENT_SEEK_HORIZON_S
                } else {
                    brain_maths::HORIZON_S
                };
                brain_maths::apply_seek(
                    &mut out.flight,
                    &brain_maths::seek(
                        p.velocity,
                        avoided.v_des,
                        &p.basis,
                        cap,
                        horizon,
                        (self.has_desired_velocity && self.desired_all_axes) || avoided.pull_out,
                    ),
                );
                // Falling at a big hull: the nose goes where the burn must, and the guns wait.
                if avoided.pull_out {
                    let dv = sub(avoided.v_des, p.velocity);
                    if f64::from(length(dv)) > brain_maths::COAST_BELOW_MPS {
                        out.flight.rot = brain_maths::face(&p.basis, dv, cap.rate_max, brain_maths::K_FACE);
                    }
                    out.fire = false;
                }
                steered = Some(avoided.v_des);
            }
        }
        // One that hardly gets round a hull keeps its mains for when its nose is on the burn: before that they push it at the hull.
        if self.side.tight(p.now_s) && !pulls_out {
            let dv = sub(steered.unwrap_or(self.desired_velocity), p.velocity);
            if f64::from(-dot(col_c(&p.basis), dv)) < HOLD_MAINS_COS * f64::from(length(dv)) {
                (out.flight.main_left, out.flight.main_right) = (0.0, 0.0);
            }
        }
        // What avoidance cannot end by itself: a hull that swings round at the ship, or one it cannot stop short of.
        if !inputs.lean {
            if past_hulls {
                scratch.far_hulls.clear();
            } else {
                scratch.far_hulls.extend(if held_off.is_some() { &scratch.lane_contacts } else { &scratch.contacts });
                scratch.far_hulls.sort_unstable();
            }
            let hulls: &[i32] = &scratch.far_hulls;
            let holds = out.flight.brake;
            let wish = way_out::Wish {
                velocity: steered.unwrap_or(match (holds, self.has_desired_velocity) {
                    (true, _) => Vector3::ZERO,
                    (false, true) => self.desired_velocity,
                    (false, false) => p.velocity,
                }),
                all_out: pulls_out || holds,
                goes_round: self.side.tight(p.now_s),
                alone: false,
                home: None,
            };
            let around = way_out::Around {
                rows,
                own_row,
                hulls,
                craft: &scratch.contacts,
                others: &[inputs.wrecks, inputs.gates],
                exempt_id: self.avoid_exempt_id,
            };
            let body = way_out::Body { now_s: p.now_s, position: p.position, basis: p.basis, velocity: p.velocity };
            if let Some(out_v) = self.way_out.steer(&around, &body, &self.ship, &wish) {
                let cap = &self.ship.capability;
                self.avoiding = true;
                self.avoiding_urgent = true;
                out.flight.brake = false;
                out.flight.rot = brain_maths::face(&p.basis, sub(out_v, p.velocity), cap.rate_max, brain_maths::K_FACE);
                brain_maths::apply_seek(
                    &mut out.flight,
                    &brain_maths::seek(p.velocity, out_v, &p.basis, cap, URGENT_SEEK_HORIZON_S, true),
                );
                out.fire = false;
                steered = Some(out_v);
            }
        }
        // A jump vortex announced or open kills what it forms or closes on: every wish keeps out of its volume.
        if !inputs.keep_outs.is_empty() {
            let cap = &self.ship.capability;
            let wish = steered.unwrap_or(if self.has_desired_velocity && !out.flight.brake {
                self.desired_velocity
            } else {
                p.velocity
            });
            let ship = keep_out::Ship {
                position: p.position,
                velocity: p.velocity,
                radius: self.ship.radius,
                a_brake: cap.a_retro.max(cap.a_main * 0.5),
                body_id: inputs.own_body_id,
                tie_hash: self.ship.tie_hash,
            };
            if let Some((v_des, urgent)) = keep_out::steer(inputs.keep_outs, inputs.origin, &ship, wish) {
                self.avoiding = true;
                self.avoiding_urgent |= urgent;
                steered = Some(v_des);
                out.flight.brake = false;
                let horizon = if urgent { URGENT_SEEK_HORIZON_S } else { brain_maths::HORIZON_S };
                brain_maths::apply_seek(&mut out.flight, &brain_maths::seek(p.velocity, v_des, &p.basis, cap, horizon, true));
                if urgent {
                    let dv = sub(v_des, p.velocity);
                    if f64::from(length(dv)) > brain_maths::COAST_BELOW_MPS {
                        out.flight.rot = brain_maths::face(&p.basis, dv, cap.rate_max, brain_maths::K_FACE);
                    }
                }
            }
        }
        if brakes {
            let aside = steered.map_or(Vector3::ZERO, |v| sub(v, p.velocity));
            out.flight = idle::brake_on_thrusters(&p, &self.ship, aside);
        }
        out
    }

    // The velocity that takes the pilot round the big hulls in the way of what the behaviour of `kind` wished: to its goal, or for one
    // that only flies off, over the next seconds of its way. None while the way is clear, and for one that has reckoned with the hulls
    // itself: a wingman and a civilian that runs (they ask for the way round by themselves), a rammer, a ship on a docking lane.
    fn round_hulls(&self, tick: &Tick, kind: u8, lean: bool, wish: &mut Wish) -> Option<Vector3> {
        if kind == KIND_ATTACK
            && let Some(at) = self.attack.goal
        {
            let moves = usize::try_from(tick.rows.row_of_id(self.attack.target_id())).map_or(Vector3::ZERO, |j| tick.rows.moves_at(j));
            let goal = Goal { at, moves, speed: self.profile.tactics.closing_far_mps };
            return detour_run(tick, &self.ship, goal, self.attack.goal_break_m, &mut wish.side);
        }
        if lean || !wish.has {
            return None;
        }
        let goal = match (wish.goal, kind) {
            (Some(goal), _) => goal,
            (None, KIND_EVADE) | (None, KIND_ATTACK) if !(kind == KIND_ATTACK && self.attack.holds_off()) => {
                let at = add(tick.p.position, scale(wish.velocity, LOOK_S));
                Goal { at, moves: Vector3::ZERO, speed: f64::from(length(wish.velocity)) }
            }
            (None, KIND_RETREAT) if !tick.own_civilian() => {
                let at = add(tick.p.position, scale(wish.velocity, LOOK_S));
                Goal { at, moves: Vector3::ZERO, speed: f64::from(length(wish.velocity)) }
            }
            _ => return None,
        };
        detour_round(tick, &self.ship, goal, self.ship.radius, 0.0, &mut wish.side)
    }

    // When its last attacker last shot at it: a civilian it only bumped into did not.
    fn answers_hit_s(&self, rows: &Rows, inputs: &Inputs) -> f64 {
        let bumped = usize::try_from(rows.row_of_id(inputs.last_attacker_id)).is_ok_and(|j| rows.is_civilian(j));
        if bumped { inputs.last_bolt_hit_s } else { inputs.last_hit_s }
    }

    /// The part of its target it aims at (the target's frame) and how near a shot must land to hit it: a raider's, on its prey.
    pub fn part_aimed_at(&self) -> (Vector3, f64) {
        if self.current_kind() == i32::from(KIND_ATTACK) { self.attack.part.unwrap_or_default() } else { Default::default() }
    }

    // Whether what it aims at is a hostile stealthy ship it has no lock on: it flies at it and holds its fire.
    fn is_out_of_lock(&self, rows: &Rows, own_row: usize, relations: &[u8]) -> bool {
        if rows.stealth.levels.is_empty() || self.wanted_target_id <= 0 {
            return false;
        }
        let shown = |j: usize| relations.get(rows.seen_ix(j, rows.faction_ix[own_row]) as usize);
        let target = usize::try_from(rows.row_of_id(self.wanted_target_id)).ok();
        target.is_some_and(|j| shown(j) == Some(&relations::HOSTILE) && !stealth::locks(rows, own_row, j))
    }
}
