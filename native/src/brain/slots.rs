//! The brain slots: one per pilot, created, bound to its ship and given its wing, route, objective and settings.

use godot::prelude::*;

use crate::brain_behaviours::{Brain, Context, KINDS, Profile, Reach, Route, Ship, Tactics};
use crate::brain_maths::{self, Temperament};

use super::{PROFILE_LEN, ScsBrains, TACTICS_LEN};
use super::parity::capability_of;

#[godot_api(secondary)]
impl ScsBrains {
    /// A brain for an `AiPilot`: its seed, its base profile and tactics (`PROFILE_LEN`, `TACTICS_LEN` numbers), the
    /// behaviours it has (kinds in tie order) and its temperament. Returns the slot, or -1 after logging why.
    #[func]
    fn create(
        &mut self,
        seed: i64,
        profile: PackedFloat64Array,
        tactics: PackedFloat64Array,
        kinds: PackedByteArray,
        skill: f64,
        aggression: f64,
    ) -> i64 {
        let Some(base) = profile_of(&profile, &tactics) else {
            godot_error!(
                "ScsBrains.create: a profile of {} and tactics of {} numbers do not line up; no slot",
                profile.len(),
                tactics.len()
            );
            return -1;
        };
        let brain = Brain::new(
            base,
            Temperament::new(skill, aggression),
            seed,
            kinds.as_slice(),
        );
        let slots = &mut self.work().slots;
        if let Some(free) = slots.iter().position(Option::is_none) {
            slots[free] = Some(brain);
            free as i64
        } else {
            slots.push(Some(brain));
            (slots.len() - 1) as i64
        }
    }

    /// Forgets a brain; its slot number may be reused.
    #[func]
    fn free_slot(&mut self, slot: i64) {
        if let Some(entry) = usize::try_from(slot)
            .ok()
            .and_then(|i| self.work().slots.get_mut(i))
        {
            *entry = None;
        }
    }

    /// Brains held now.
    #[func]
    fn count(&mut self) -> i64 {
        self.work().slots.iter().filter(|s| s.is_some()).count() as i64
    }

    /// `AiPilot.reset`.
    #[func]
    fn reset(&mut self, slot: i64) {
        if let Some(b) = self.brain_mut(slot) {
            b.reset();
        }
    }

    /// `AiPilot.set_temperament`.
    #[func]
    fn set_temperament(&mut self, slot: i64, skill: f64, aggression: f64) {
        if let Some(b) = self.brain_mut(slot) {
            b.set_temperament(Temperament::new(skill, aggression));
        }
    }

    /// `AiPilot.add_behaviour` by kind (`KIND_NAMES` index); false for an unknown kind or one it has.
    #[func]
    fn add_behaviour(&mut self, slot: i64, kind: i64) -> bool {
        let Some(b) = self.brain_mut(slot) else {
            return false;
        };
        u8::try_from(kind).is_ok_and(|k| b.add_behaviour(k))
    }

    /// The ship this brain flies: its capability (as `test_brain_parity` packs it), where the bolts leave (ship frame), the
    /// weapon's muzzle speed and lifetime, the hull's bounding radius, the avoidance tie-break seed as the driver gives
    /// `AvoidanceMath.filter_seen` (`hash(display_name)`; the kernel takes its hash, made here), the body's instance id
    /// and the marker's (`Perception.self_id`).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn bind_ship(
        &mut self,
        slot: i64,
        cap: PackedFloat64Array,
        muzzle_local: Vector3,
        muzzle_speed_mps: f64,
        weapon_lifetime_s: f64,
        radius: f64,
        tie_hash: i64,
        own_body_id: i64,
        self_id: i64,
    ) {
        let capability = capability_of(&cap);
        if let Some(b) = self.brain_mut(slot) {
            b.ship = Ship {
                capability,
                muzzle_local,
                muzzle_speed_mps,
                weapon_lifetime_s,
                radius,
                tie_hash: brain_maths::hash_int(tie_hash),
                own_body_id,
                self_id,
            };
        }
    }

    /// What the bound ship can do from now on: its load changed. What the brain has in mind stays.
    #[func]
    fn set_capability(&mut self, slot: i64, cap: PackedFloat64Array) {
        let capability = capability_of(&cap);
        if let Some(b) = self.brain_mut(slot) {
            b.ship.capability = capability;
        }
    }

    /// The wing's view (`WingDirector.refresh` writes it every tick): the order, the leader and its target, the engage
    /// radius, the slot, the wingmates' ids, and the link to a leader out of sight (`link_valid` with its universe
    /// position in three doubles and its velocity).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_wing(
        &mut self,
        slot: i64,
        order: i64,
        leader_id: i64,
        leader_target_id: i64,
        engage_radius_m: f64,
        has_slot: bool,
        slot_offset: Vector3,
        wing_ids: PackedInt64Array,
        link_valid: bool,
        link_x: f64,
        link_y: f64,
        link_z: f64,
        link_velocity: Vector3,
    ) {
        if let Some(b) = self.brain_mut(slot) {
            let ctx: &mut Context = &mut b.ctx;
            ctx.order = u8::try_from(order).unwrap_or(0);
            ctx.leader_id = leader_id;
            ctx.leader_target_id = leader_target_id;
            ctx.engage_radius_m = engage_radius_m;
            ctx.has_slot = has_slot;
            ctx.slot_offset = slot_offset;
            ctx.wing_ids.clear();
            ctx.wing_ids.extend_from_slice(wing_ids.as_slice());
            ctx.link = if link_valid {
                Some([link_x, link_y, link_z])
            } else {
                None
            };
            ctx.link_velocity = link_velocity;
        }
    }

    /// A flight of three's rules for the pilot (`AiContext.cover`, `cohesion_m`, `rejoined_m`): cover its
    /// flight-mates, and as a wingman stay within `cohesion_m` of its lead (0: no limit).
    #[func]
    fn set_flight(&mut self, slot: i64, cover: bool, cohesion_m: f64, rejoined_m: f64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.cover = cover;
            b.ctx.cohesion_m = cohesion_m;
            b.ctx.rejoined_m = rejoined_m;
        }
    }

    /// The pilot's squadron lost half its ships on a capital (`AiContext.capital_abort`): its runs on a capital
    /// regroup off it and hold their fire.
    #[func]
    fn set_capital_abort(&mut self, slot: i64, abort: bool) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.capital_abort = abort;
        }
    }

    /// Whether the pilot flies in a carrier's wing (`AiContext.carrier_wing`).
    #[func]
    fn set_carrier_wing(&mut self, slot: i64, on: bool) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.carrier_wing = on;
        }
    }

    /// The carrier the pilot keeps near (`AiContext.reach_ship`, `reach_out_m`, `reach_back_m`, `reach_place`): at most
    /// `out_m` from its hull, back within `back_m`, waiting at `place` in its frame (id 0 or `out_m` 0: no limit).
    #[func]
    fn set_reach(&mut self, slot: i64, ship_id: i64, out_m: f64, back_m: f64, place: Vector3) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.reach = Reach { ship_id, out_m, back_m, place };
        }
    }

    /// A long rejoin's band for the pilot (`AiContext.catch_up_m`, `catch_up_mps`): in formation farther than
    /// `beyond_m` from its slot it closes at up to `fast_mps`, braking back to formation's own closing in time (0: none).
    #[func]
    fn set_catch_up(&mut self, slot: i64, beyond_m: f64, fast_mps: f64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.catch_up_m = beyond_m;
            b.ctx.catch_up_mps = fast_mps;
        }
    }

    /// Weapons free in formation for the pilot (`AiContext.form_engage_m`, `form_leash_m`, `form_off_slot_s`): under
    /// FORM ON ME it shoots at hostiles within `engage_m` of its leader from any bearing, its slot slipping at most `leash_m`
    /// for at most `off_slot_s` (0: only what crosses its leader's nose).
    #[func]
    fn set_form_fire(&mut self, slot: i64, engage_m: f64, leash_m: f64, off_slot_s: f64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.form_engage_m = engage_m;
            b.ctx.form_leash_m = leash_m;
            b.ctx.form_off_slot_s = off_slot_s;
        }
    }

    /// The evasion's leash for the pilot (`AiContext.leash_m`): evading farther than this from its lead it breaks
    /// toward the lead (0: none).
    #[func]
    fn set_leash(&mut self, slot: i64, leash_m: f64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.leash_m = leash_m;
        }
    }

    /// `AiContext.clear_wing`.
    #[func]
    fn clear_wing(&mut self, slot: i64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.clear_wing();
        }
    }

    /// `AiContext.objective_name` ("" for none; matched case-insensitively).
    #[func]
    fn set_objective(&mut self, slot: i64, name: GString) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.objective_key = name.to_string().to_lowercase();
            b.ctx.objective_id = 0;
        }
    }

    /// The guard post (`BehaviourGuard.attach`): a fixed universe point (`has_post`, three doubles) or a ship by name with
    /// an offset in its body frame, and the radius. An empty name and no post clear it.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_guard(
        &mut self,
        slot: i64,
        has_post: bool,
        post_x: f64,
        post_y: f64,
        post_z: f64,
        name: GString,
        offset: Vector3,
        radius_m: f64,
    ) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.guard_post = if has_post {
                Some([post_x, post_y, post_z])
            } else {
                None
            };
            b.ctx.guard_key = name.to_string().to_lowercase();
            b.ctx.guard_id = 0;
            b.ctx.guard_offset = offset;
            b.ctx.guard_radius_m = radius_m;
        }
    }

    /// The route the pilot leads (`BehaviourFollowPath.attach`): four numbers a waypoint (its universe position and its
    /// hold), each waypoint's demo (`Manoeuvres.NAMES` index plus one, 0 for none), the cruise speed, the pace ship's id,
    /// whether it loops and whether it yields to an attack.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_route(
        &mut self,
        slot: i64,
        points: PackedFloat64Array,
        demos: PackedByteArray,
        cruise_mps: f64,
        pace_id: i64,
        loops: bool,
        yield_to_attack: bool,
    ) -> bool {
        let p = points.as_slice();
        let d = demos.as_slice();
        if !p.len().is_multiple_of(4) || d.len() != p.len() / 4 {
            godot_error!(
                "ScsBrains.set_route: {} numbers and {} demos do not line up; no route",
                p.len(),
                d.len()
            );
            return false;
        }
        let Some(b) = self.brain_mut(slot) else {
            return false;
        };
        let mut route = Route {
            cruise_mps,
            pace_id,
            loops,
            yield_to_attack,
            ..Default::default()
        };
        for (i, w) in p.as_chunks::<4>().0.iter().enumerate() {
            route.points.push([w[0], w[1], w[2]]);
            route.holds.push(w[3]);
            route.demos.push(d[i]);
        }
        b.ctx.route = Some(route);
        true
    }

    /// Makes the pilot's route a docking lane (after `set_route`): six numbers a waypoint (the nose's direction and
    /// the turn rate to match on the way to it, World axes, zeros for none) and how near a waypoint counts as reached.
    #[func]
    fn set_route_lane(&mut self, slot: i64, attitudes: PackedFloat64Array, arrival_m: f64) -> bool {
        let a = attitudes.as_slice();
        let Some(b) = self.brain_mut(slot) else {
            return false;
        };
        let Some(route) = b.ctx.route.as_mut() else {
            return false;
        };
        if a.len() != route.points.len() * 7 {
            godot_error!(
                "ScsBrains.set_route_lane: {} numbers for {} waypoints; no lane",
                a.len(),
                route.points.len()
            );
            return false;
        }
        route.precise = true;
        route.arrival_m = arrival_m;
        route.faces.clear();
        route.spins.clear();
        route.rolls.clear();
        for w in a.as_chunks::<7>().0 {
            route.faces.push(Vector3::new(w[0] as f32, w[1] as f32, w[2] as f32));
            route.spins.push(Vector3::new(w[3] as f32, w[4] as f32, w[5] as f32));
            route.rolls.push(w[6] as f32);
        }
        true
    }

    /// Starts the pilot's route again from its first waypoint (a docking lane given after another route).
    #[func]
    fn restart_route(&mut self, slot: i64) {
        if let Some(b) = self.brain_mut(slot) {
            b.restart_route();
        }
    }

    #[func]
    fn clear_route(&mut self, slot: i64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ctx.route = None;
        }
    }

    /// `BehaviourRam.commit` from outside (the tests call it on the GDScript object; the facade mirrors it).
    #[func]
    fn ram_commit(&mut self, slot: i64, target_id: i64) {
        if let Some(b) = self.brain_mut(slot) {
            b.ram_commit(target_id);
        }
    }

    /// `BehaviourRam.commit` between thinks: the id committed to (the last think's attack target, else its nearest
    /// hostile), 0 when there was none.
    #[func]
    fn ram_commit_now(&mut self, slot: i64) -> i64 {
        self.brain_mut(slot).map_or(0, Brain::ram_commit_now)
    }
}

// `AiProfile` and `RaiderTactics` from the facade's numbers.
fn profile_of(profile: &PackedFloat64Array, tactics: &PackedFloat64Array) -> Option<Profile> {
    let p = profile.as_slice();
    let t = tactics.as_slice();
    if p.len() != PROFILE_LEN || t.len() != TACTICS_LEN {
        return None;
    }
    let mut weights = [1.0; KINDS];
    weights.copy_from_slice(&p[..KINDS]);
    Some(Profile {
        weights,
        stickiness: p[KINDS],
        emergency_margin: p[KINDS + 1],
        min_dwell_s: p[KINDS + 2],
        retreat_below: p[KINDS + 3],
        retreat_within_m: p[KINDS + 4],
        cruise_mps: p[KINDS + 5],
        aim_error_deg: p[KINDS + 6],
        fires: p[KINDS + 7] != 0.0,
        slashing: p[KINDS + 8] != 0.0,
        idle_hold: p[KINDS + 9] != 0.0,
        fight_odds: p[KINDS + 10],
        tactics: Tactics {
            closing_far_mps: t[0],
            closing_near_mps: t[1],
            near_range_m: t[2],
            face_lead_delta_v_mps: t[3],
            fire_range_m: t[4],
            fire_cone_deg: t[5],
            fire_miss_m: t[6],
            break_range_m: t[7],
            max_time_on_target_s: t[8],
            break_speed_mps: t[9],
            break_duration_s: t[10],
            extend_min_s: t[11],
            extend_range_m: t[12],
            max_speed_mps: t[13],
        },
    })
}
