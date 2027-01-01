//! The attack: target selection and the hand-off between the gun run, the slash and a capital run.
use std::f64::consts::TAU;

use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd, Pcg, Temperament, hash_seed};
use crate::relations;
use crate::rows::Rows;
use crate::station_target::is_station;
use crate::surface;
use crate::v3::{
    add, clampf, deg_to_rad, dist_sq, distance, div_s, dot, length, maxf, normalized, scale, snappedf, sub, xform,
};

use super::attack_brain::{AttackBrainState, Darts, Weave};
use super::attack_slash::SlashState;
use super::capital_run::{CapitalRun, KIND_CAPITAL, LEG_INBOUND};
use super::steer::{Wish, may_attack, seek_velocity};
use super::tick::Tick;
use super::{
    Context, Describe, KEEP_ATTACKER_S, ORDER_ENGAGE_AT_WILL, Profile, SENSOR_RANGE_M, Ship, SubPoint, TARGET_NONE, stands_down,
};

const ATTACK_W_NEAR: f64 = 0.4;
const ATTACK_W_CLOSING: f64 = 0.2;
const ATTACK_W_ATTACKING_FRIEND: f64 = 0.3;
const ATTACK_W_DAMAGED: f64 = 0.1;
const ATTACK_KEEP_BONUS: f64 = 0.1;
/// At a hostile big hull, whoever fired at the ship last outranks every other target (the raid rule).
const ATTACK_W_ANSWER: f64 = 1.0;
/// In a flight whoever attacks a flight-mate outranks every other target, and a wingman otherwise goes for its
/// lead's target, so the three fight one enemy together.
const ATTACK_W_COVER: f64 = 1.0;
const ATTACK_W_GROUP: f64 = 0.5;
// A plain wing's wingman leaves its lead's target to the lead while it has another in reach: the wing spreads its fire.
const ATTACK_W_SPREAD: f64 = 0.5;
// What a raider goes for first, whatever else speaks for a target: who shoots at it, then a hauler that can still move, then the rest.
const RAIDER_FIRST: f64 = 200.0;
const RAIDER_PREY: f64 = 100.0;
const ATTACK_CLOSING_FULL_MPS: f64 = 200.0;
const ATTACK_SCORE_BASE: f64 = 0.3;
const ATTACK_SCORE_SPAN: f64 = 0.5;
const ATTACK_INV_SENSOR_RANGE: f64 = 1.0 / SENSOR_RANGE_M;
const ATTACK_OBJECTIVE_VALUE: f64 = 1.0;
/// A pilot circling a fighter rolls anew for a slashing pass after this many courses.
const RUN_COURSES: i64 = 4;
/// For this long after a station's guns hit the ship, its runs go for one of them that has it as its target, s.
const HIT_BY_GUNS_S: f64 = 30.0;
/// A ship that is no civilian and larger than this, m, is no fighter: its turrets are dodged.
const FIGHTER_RADIUS_M: f64 = 35.0;
const ATTACK_TRANSIT_MAX_MPS: f64 = 1000.0;
const ATTACK_TRANSIT_BRAKE_FRACTION: f64 = 0.5;

pub(super) struct AttackState {
    seed: i64,
    aim_error_rad: f64,
    target: i32,
    target_id: i64,
    target_is_objective: bool,
    engaged_id: i64,
    // The weapon mount a run on a big hull aims at (its slot), kept while it works; -1 for none. `aim_answers`: taken because it
    // fired at the ship.
    aim_slot: i64,
    aim_answers: bool,
    // The course around the target that mount was picked on.
    aim_course: i64,
    // Where this think's run is headed (the target, or the point of a big hull it aims at); none without a target.
    pub(super) goal: Option<Vector3>,
    // How far before `goal` a run on a hull breaks off, m; 0 for anything else.
    pub(super) goal_break_m: f64,
    time_s: f64,
    pub(super) transit: bool,
    pub(super) passive: bool,
    pub(super) uses_slash: bool,
    slash_chance: f64,
    close_pass_chance: f64,
    run_rng: Pcg,
    last_slash_state: u8,
    wander: [f64; 8],
    pub(super) brain: AttackBrainState,
    pub(super) slash: SlashState,
    // The runs on a capital ship, when that is the target.
    run: CapitalRun,
    on_capital: bool,
    // The part of its prey a raider aims at (the prey's frame) and how near it a shot must land.
    pub(super) part: Option<(Vector3, f64)>,
}

impl AttackState {
    pub(super) fn new(profile: &Profile, seed: i64) -> Self {
        let mut s = AttackState {
            seed,
            aim_error_rad: deg_to_rad(profile.aim_error_deg),
            target: -1,
            target_id: 0,
            target_is_objective: false,
            engaged_id: 0,
            aim_slot: -1,
            aim_answers: false,
            aim_course: 0,
            goal: None,
            goal_break_m: 0.0,
            time_s: 0.0,
            transit: false,
            passive: false,
            uses_slash: false,
            slash_chance: 0.0,
            close_pass_chance: 0.0,
            run_rng: Pcg::seeded(0),
            last_slash_state: 0,
            wander: [0.0; 8],
            brain: AttackBrainState::new(profile.tactics, hash_seed(seed, "attack brain")),
            slash: SlashState::new(profile.tactics),
            run: CapitalRun::new(seed),
            on_capital: false,
            part: None,
        };
        s.reset();
        s
    }

    pub(super) fn retune(&mut self, profile: &Profile, t: &Temperament) {
        self.brain.tactics = profile.tactics;
        self.aim_error_rad = deg_to_rad(profile.aim_error_deg);
        self.passive = t.never_starts();
        self.slash.tactics = profile.tactics;
        self.slash_chance = if profile.slashing {
            t.slash_chance()
        } else {
            0.0
        };
        self.close_pass_chance = t.close_pass_chance();
        self.brain.weave = Weave { spread_rad: deg_to_rad(t.reversal_spread_deg()), pace: t.jink_factor() };
        self.roll_run();
    }

    pub(super) fn reset(&mut self) {
        self.brain.reset();
        self.slash.reset();
        self.run_rng = Pcg::seeded(hash_seed(self.seed, "runs"));
        self.roll_run();
        self.target = -1;
        self.target_id = 0;
        self.target_is_objective = false;
        self.engaged_id = 0;
        self.aim_slot = -1;
        self.time_s = 0.0;
        self.transit = false;
        self.run.restart(0);
        self.on_capital = false;
        let mut rng = Pcg::seeded(hash_seed(self.seed, "aim"));
        for axis in 0..2 {
            let k = axis * 4;
            self.wander[k] = f64::from(rng.randf_range(0.05, 0.15));
            self.wander[k + 1] = f64::from(rng.randf_range(0.15, 0.35));
            self.wander[k + 2] = f64::from(rng.randf_range(0.0, std::f32::consts::TAU));
            self.wander[k + 3] = f64::from(rng.randf_range(0.0, std::f32::consts::TAU));
        }
    }

    fn roll_run(&mut self) {
        self.uses_slash =
            self.slash_chance > 0.0 && f64::from(self.run_rng.randf()) < self.slash_chance;
        self.slash.pass_offset_m = if f64::from(self.run_rng.randf()) < self.close_pass_chance {
            SlashState::CLOSE_PASS_OFFSET_M
        } else {
            SlashState::PASS_OFFSET_M
        };
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let p = &tick.p;
        let keep_id = if self.target_id != 0 {
            self.target_id
        } else {
            self.engaged_id
        };
        self.target = -1;
        self.target_id = 0;
        self.target_is_objective = false;
        // `rank` picks the target; `best`, the pick's own value, is what the behaviour scores.
        let mut best = f64::NEG_INFINITY;
        let mut best_rank = f64::NEG_INFINITY;
        // Within reach of a carrier `may_attack` measures each hostile.
        let mut at_will =
            ctx.order == ORDER_ENGAGE_AT_WILL && !tick.d.guarding && !ctx.strayed && tick.reach_row < 0;
        let mut provoker: i64 = 0;
        let lead_target: i64 = if ctx.cover && ctx.cohesion_m > 0.0 && tick.d.leader >= 0 {
            tick.rows.target_ids[tick.d.leader as usize]
        } else {
            0
        };
        // In a plain wing under ENGAGE AT WILL a wingman goes for something else than its lead.
        let spread_from: i64 = if !ctx.cover && ctx.order == ORDER_ENGAGE_AT_WILL && tick.d.leader >= 0 {
            tick.rows.target_ids[tick.d.leader as usize]
        } else {
            0
        };
        if self.passive {
            at_will = false;
            if p.last_attacker_id != 0 && p.now_s - p.last_hit_s <= brain_maths::PROVOKED_S {
                provoker = p.last_attacker_id;
            }
        }
        // A raid at a station answers whoever is firing at it first, the station's fighters or the station itself.
        let answer: i64 = if p.last_attacker_id != 0
            && p.now_s - p.last_hit_s <= KEEP_ATTACKER_S
            && tick.at_hostile_hull()
        {
            p.last_attacker_id
        } else {
            0
        };
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let id = tick.rows.ids[row];
            if self.passive && id != provoker {
                continue;
            }
            if !at_will && !may_attack(tick, ctx, h) {
                continue;
            }
            if tick.raider_shuns(row) || tick.leaves_adrift(row) {
                continue;
            }
            let los = tick.lists.offsets[h];
            // A big civilian hull is as near as its skin: a raider picks a freighter by how close it really is.
            let d = if tick.rows.is_civilian(row) {
                maxf(tick.lists.ranges[h] - tick.rows.radii[row], 1e-3)
            } else if tick.rows.surface(row).is_some() {
                maxf(tick.lists.ranges[h] - tick.big_hull_depth(row, p.position), 1e-3)
            } else {
                tick.lists.ranges[h]
            };
            let mut value = ATTACK_W_NEAR * clampf(1.0 - d * ATTACK_INV_SENSOR_RANGE, 0.0, 1.0);
            if d > 1e-3 {
                let closing = f64::from(dot(sub(p.velocity, tick.rows.velocities[row]), los));
                value +=
                    ATTACK_W_CLOSING * clampf(closing / (d * ATTACK_CLOSING_FULL_MPS), 0.0, 1.0);
            }
            if tick.lists.friendly_ids.contains(&tick.rows.target_ids[row]) {
                value += ATTACK_W_ATTACKING_FRIEND;
            }
            let hull = tick.rows.hull_fraction[row];
            if hull >= 0.0 {
                value += ATTACK_W_DAMAGED * (1.0 - hull);
            }
            if id == keep_id {
                value += ATTACK_KEEP_BONUS;
            }
            if id == answer {
                value += ATTACK_W_ANSWER;
            }
            if ctx.cover {
                if ctx.wing_ids.contains(&tick.rows.target_ids[row]) {
                    value += ATTACK_W_COVER;
                }
                if lead_target > 0 && id == lead_target {
                    value += ATTACK_W_GROUP;
                }
            }
            let rank = raider_rank(tick, row)
                + if spread_from > 0 && id == spread_from {
                    value - ATTACK_W_SPREAD
                } else {
                    value
                };
            if rank > best_rank {
                best_rank = rank;
                best = value;
                self.target = row as i32;
                self.target_id = id;
            }
        }
        // The station's guns hit it last: the station is the answer (its mounts are aimed at in `think`).
        if answer != 0
            && at_will
            && let Ok(j) = usize::try_from(tick.rows.row_of_id(answer))
            && tick.rows.surface(j).is_some()
            && tick.relation(j) == relations::HOSTILE
            && !tick.raider_shuns(j)
            && tick.contacts.contains(&(j as i32))
        {
            let range = f64::from(distance(tick.rows.positions[j], p.position));
            let d = maxf(range - tick.big_hull_depth(j, p.position), 1e-3);
            let value = ATTACK_W_ANSWER
                + ATTACK_W_NEAR * clampf(1.0 - d * ATTACK_INV_SENSOR_RANGE, 0.0, 1.0)
                + if answer == keep_id { ATTACK_KEEP_BONUS } else { 0.0 };
            let rank = raider_rank(tick, j) + value;
            if rank > best_rank {
                best = value;
                self.target = j as i32;
                self.target_id = answer;
            }
        }
        if self.target < 0
            && at_will
            && tick.d.objective < 0
            && let Some((j, d)) = station_near(tick)
        {
            self.target = j as i32;
            self.target_id = tick.rows.ids[j];
            best = ATTACK_W_NEAR * clampf(1.0 - d * ATTACK_INV_SENSOR_RANGE, 0.0, 1.0);
        }
        if self.target < 0 {
            if tick.d.objective >= 0 && !tick.leaves_adrift(tick.d.objective as usize) && !stands_down(ctx.order) && !ctx.strayed && !self.passive {
                self.target = tick.d.objective;
                self.target_id = tick.rows.ids[tick.d.objective as usize];
                self.target_is_objective = true;
                return clampf(
                    ATTACK_SCORE_BASE + ATTACK_SCORE_SPAN * ATTACK_OBJECTIVE_VALUE,
                    0.0,
                    1.0,
                );
            }
            return 0.0;
        }
        // The same body as the objective is the objective's contact too (the GDScript compares the one object).
        self.target_is_objective = self.target == tick.d.objective;
        clampf(ATTACK_SCORE_BASE + ATTACK_SCORE_SPAN * best, 0.0, 1.0)
    }

    pub(super) fn enter(&mut self) {
        self.engaged_id = 0;
    }

    // Returns whether the trigger is held.
    pub(super) fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        self.transit = false;
        self.goal = None;
        self.on_capital = false;
        self.part = None;
        if self.target < 0 {
            self.brain.firing = false;
            return false;
        }
        // A big hull is flown at until its skin, not its centre 4 km inside it, is in sensor range.
        let on_hull = tick.rows.surface(self.target as usize).is_some();
        let far_m = if on_hull {
            tick.d.objective_range_m - tick.big_hull_depth(self.target as usize, tick.p.position)
        } else {
            tick.d.objective_range_m
        };
        if self.target_is_objective && far_m > SENSOR_RANGE_M {
            self.transit_to(tick, ship, tick.d.objective_range_m, cmd, wish);
            return false;
        }
        if self.target_id != self.engaged_id {
            self.engaged_id = self.target_id;
            self.aim_slot = -1;
            self.roll_run();
            self.slash.restart();
            self.brain.restart();
        } else if self.uses_slash
            && self.slash.state == SlashState::PASS
            && self.last_slash_state != SlashState::PASS
        {
            self.roll_run();
            if !self.uses_slash {
                self.brain.restart();
            }
        } else if !self.uses_slash
            && self.brain.courses >= RUN_COURSES
        {
            self.brain.courses = 1;
            self.roll_run();
            if self.uses_slash {
                self.slash.restart();
            }
        }
        self.last_slash_state = self.slash.state;
        self.time_s += dt;
        let aim = self.aim_offset_at(self.time_s);
        self.brain.aim_offset_rad = aim;
        self.slash.aim_offset_rad = aim;
        let t = self.target as usize;
        // A raider's prey, big or small, is stopped and not destroyed: runs at one of its engines, or at its guns while it shoots.
        if let Some(prey) = tick.prey(t) {
            self.uses_slash = false;
            self.on_capital = true;
            let guns = tick.shot_at_by == self.target_id || prey.is_stopped();
            let firing = self.run.stop(tick, ship, &mut self.brain, &prey, guns, t, self.target_id, dt, cmd, wish);
            self.brain.firing = firing;
            self.goal = Some(self.run.goal);
            self.part = self.run.aim_local.map(|at| (at, prey.part_m()));
            return firing;
        }
        // A capital ship is taken by attack runs on its subsystems, set up where its arcs cover least (D12.10).
        if on_hull
            && tick.rows.kinds[t] == KIND_CAPITAL
            && let Some(spec) = tick.capital_spec(tick.rows.body_ids[t])
        {
            self.uses_slash = false;
            self.on_capital = true;
            let runs = tick.runs;
            let firing = self.run.engage(
                tick,
                ship,
                &mut self.brain,
                spec,
                t,
                self.target_id,
                &runs,
                tick.ctx_capital_abort,
                dt,
                cmd,
                wish,
            );
            self.brain.firing = firing;
            self.goal = Some(self.run.goal).filter(|_| !self.brain.circles());
            self.goal_break_m = if self.run.leg == LEG_INBOUND { runs.fire_to_m } else { 0.0 };
            return firing;
        }
        // A run on a big hull goes for one of its weapon mounts, else its nearest skin: a point, flown as a gun run
        // (a slashing pass would carry on through the hull).
        let (target_position, target_velocity, surface_m) = if on_hull {
            if self.brain.courses != self.aim_course {
                // Round on another side, it goes for what is nearest there.
                self.aim_course = self.brain.courses;
                self.aim_slot = -1;
            }
            let at = self.hull_aim(tick, t);
            self.uses_slash = false;
            (at.0, tick.velocity_at(at.1, at.0), 0.0)
        } else {
            (
                tick.rows.positions[t],
                tick.rows.velocities[t],
                tick.surface_of(self.target_id),
            )
        };
        self.goal = Some(target_position);
        // A station or a base shoots back harder than a warship, an armed hauler less; a civilian gives no reason to dart.
        let darts = if tick.rows.is_civilian(t) {
            None
        } else if on_hull {
            Some(Darts::station(&tick.runs))
        } else if tick.rows.radii[t] > FIGHTER_RADIUS_M {
            self.uses_slash = false;
            Some(Darts::hauler(&tick.runs))
        } else {
            None
        };
        self.goal_break_m = if on_hull { self.brain.tactics.circle_near_m } else { 0.0 };
        if self.uses_slash {
            self.slash.engage(
                tick,
                ship,
                self.target_id,
                target_position,
                target_velocity,
                surface_m,
                dt,
                cmd,
                wish,
            )
        } else {
            self.brain.hull_row = on_hull.then_some(t);
            self.brain.darts = darts;
            let firing = self.brain.engage(
                tick,
                ship,
                self.target_id,
                target_position,
                target_velocity,
                surface_m,
                None,
                dt,
                cmd,
                wish,
            );
            self.brain.hull_row = None;
            self.brain.darts = None;
            if self.brain.circles() {
                self.goal = None;
            }
            firing
        }
    }

    pub(super) fn target_id(&self) -> i64 {
        if self.target >= 0 {
            self.target_id
        } else {
            TARGET_NONE
        }
    }

    // Where a run on big hull `t` aims and the row that point rides on: the mount it aimed at last while that
    // still works (once the hull's guns hit the ship, the nearest that has it as its target), else the nearest
    // working mount of that hull and its turning sections (the weapon systems first), else the hull's nearest
    // skin. Equal distances go to the lower slot.
    fn hull_aim(&mut self, tick: &Tick, t: usize) -> (Vector3, usize) {
        let from = tick.p.position;
        let hull = whole_hull(tick.rows, t);
        let ours = |sp: &&SubPoint| {
            let j = sp.row as usize;
            j < tick.rows.ids.len() && whole_hull(tick.rows, j) == hull && tick.relation(j) == relations::HOSTILE
        };
        let mut best: Option<(f32, Vector3, usize, u32)> = None;
        let fires_on_us = |sp: &SubPoint| sp.target != 0 && sp.target == tick.rows.body_ids[tick.own_row];
        let hit = tick.p.last_attacker_id == self.target_id && tick.p.now_s - tick.p.last_hit_s <= HIT_BY_GUNS_S;
        let turns = hit
            && !self.aim_answers
            && tick.points.iter().filter(ours).any(fires_on_us);
        for sp in tick.points.iter().filter(ours) {
            let j = sp.row as usize;
            if turns && !fires_on_us(sp) {
                continue;
            }
            let at = add(xform(&tick.rows.bases[j], sp.local), tick.rows.positions[j]);
            if i64::from(sp.slot) == self.aim_slot {
                self.aim_answers |= turns;
                return (at, j);
            }
            let d = dist_sq(at, from);
            if best.is_none_or(|(b, _, _, _)| d < b) {
                best = Some((d, at, j, sp.slot));
            }
        }
        self.aim_answers = turns;
        if let Some((_, at, j, slot)) = best {
            self.aim_slot = i64::from(slot);
            return (at, j);
        }
        self.aim_slot = -1;
        match surface::nearest_of_row(tick.rows, t, from) {
            Some((at, _)) => (at, t),
            None => (tick.rows.positions[t], t),
        }
    }

    // `BehaviourAttack._transit_to`: closes on a far objective as fast as the ship can still stop by the near scan's edge.
    fn transit_to(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        range_m: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) {
        self.transit = true;
        self.engaged_id = 0;
        self.brain.firing = false;
        let p = &tick.p;
        let t = self.target as usize;
        let los_dir = div_s(sub(tick.rows.positions[t], p.position), range_m as f32);
        let brake = ATTACK_TRANSIT_BRAKE_FRACTION * ship.capability.a_main;
        let arrive = (2.0 * brake * maxf(range_m - SENSOR_RANGE_M, 0.0)).sqrt();
        let v_des = add(
            tick.rows.velocities[t],
            scale(
                los_dir,
                clampf(
                    arrive,
                    self.brain.tactics.closing_far_mps,
                    ATTACK_TRANSIT_MAX_MPS,
                ) as f32,
            ),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 1.0 {
                normalized(dv)
            } else {
                los_dir
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    // `BehaviourAttack.aim_offset_at`: the slowly wandering lead offset, radians right and up, as a Vector2.
    pub(super) fn aim_offset_at(&self, t_s: f64) -> (f32, f32) {
        if self.aim_error_rad <= 0.0 {
            return (0.0, 0.0);
        }
        let mut out = [0.0f32; 2];
        for (axis, slot) in out.iter_mut().enumerate() {
            let k = axis * 4;
            let w = &self.wander;
            *slot = (self.aim_error_rad
                * (0.6 * libm::sin(TAU * w[k] * t_s + w[k + 2])
                    + 0.4 * libm::sin(TAU * w[k + 1] * t_s + w[k + 3]))) as f32;
        }
        (out[0], out[1])
    }

    // Whether it holds its range off a raider's prey (`CapitalRun::holds_off`).
    pub(super) fn holds_off(&self) -> bool {
        self.part.is_some() && self.run.holds_off
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        if self.target < 0 && self.target_id == 0 {
            d.state = "no target".to_string();
            return;
        }
        d.names.push(("target", self.target_id));
        if self.aim_slot >= 0 {
            d.numbers.push(("aim_mount", self.aim_slot as f64));
        }
        if self.transit {
            d.state = "transit".to_string();
            d.flags.push(("firing", false));
            return;
        }
        if self.on_capital {
            d.state = format!("capital {}", self.run.leg_name());
            d.numbers.push(("range_m", snappedf(self.run.last_range_m, 1.0)));
            d.numbers.push(("runs", self.run.runs as f64));
            d.flags.push(("firing", self.run.firing));
            return;
        }
        let (state, range_m, firing) = if self.uses_slash {
            (
                SlashState::STATE_NAMES[usize::from(self.slash.state)],
                self.slash.last_range_m,
                self.slash.firing,
            )
        } else {
            (
                AttackBrainState::STATE_NAMES[usize::from(self.brain.state)],
                self.brain.last_range_m,
                self.brain.firing,
            )
        };
        d.state = state.to_string();
        d.numbers.push((
            "range_m",
            if range_m < f64::INFINITY {
                snappedf(range_m, 1.0)
            } else {
                -1.0
            },
        ));
        d.flags.push(("firing", firing));
    }
}

// How far up row `j` stands in a raider's order; 0 for any other pilot.
fn raider_rank(tick: &Tick, j: usize) -> f64 {
    if tick.shot_at_by != 0 && tick.rows.ids[j] == tick.shot_at_by {
        RAIDER_FIRST
    } else if tick.prey(j).is_some_and(|p| !p.is_stopped()) {
        RAIDER_PREY
    } else {
        0.0
    }
}

// The body of the hull row `j` belongs to: its own, or for a turning section the one it goes by.
fn whole_hull(rows: &Rows, j: usize) -> i64 {
    match rows.surface(j) {
        Some(s) if s.named_by != 0 => s.named_by,
        _ => rows.body_ids[j],
    }
}

// The hostile station whose skin is nearest the ship within its sensors' reach, and how far off that is: what a pilot free to
// attack goes for with no ship to fight and nowhere it is sent.
fn station_near(tick: &Tick) -> Option<(usize, f64)> {
    let at = tick.p.position;
    let near = |&h: &u32| {
        let j = h as usize;
        let hostile = tick.relation(j) == relations::HOSTILE && is_station(tick.rows, j) && tick.rows.hull_fraction[j] != 0.0;
        if !hostile || f64::from(distance(tick.rows.positions[j], at)) - tick.rows.radii[j] > SENSOR_RANGE_M {
            return None;
        }
        surface::nearest_of_row(tick.rows, j, at).map(|(_, d)| (j, d)).filter(|&(_, d)| d <= SENSOR_RANGE_M)
    };
    tick.hulls.iter().filter_map(near).min_by(|a, b| a.1.total_cmp(&b.1).then(a.0.cmp(&b.0)))
}
