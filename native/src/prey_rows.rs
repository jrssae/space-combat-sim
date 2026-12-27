// The core's calls for what raiders prey on (`prey.rs`): GDScript's `CraftParts` tells which parts of a small civilian craft
// still work, whenever that changes; and for the harmless ships that warships spare (`Rows::spares`).
use std::sync::Arc;

use godot::prelude::*;

use crate::prey::Craft;
use crate::sim_core::ScsSimCore;

/// How long the far tier's shots at a body are remembered, s: longer than any raider answers one.
const SHOTS_KEPT_S: f64 = 30.0;

impl ScsSimCore {
    /// `shooter` shot at `target` from the far tier at `now_s`, a hit or not.
    pub(crate) fn note_shot_at(&mut self, target: i64, shooter: i64, now_s: f64) {
        if self.shots_at.len() > self.rows.body_ids.len() {
            self.shots_at.retain(|_, &mut (_, at_s)| now_s - at_s <= SHOTS_KEPT_S);
        }
        self.shots_at.insert(target, (shooter, now_s));
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// Civilian craft `body_id`'s engines and guns that still work, in its frame, and how near one a shot must land to hit it,
    /// m. With no engine left it is adrift.
    #[func]
    fn craft_set_parts(&mut self, body_id: i64, engines: PackedVector3Array, guns: PackedVector3Array, reach_m: f64) {
        let craft = Craft { engines: engines.to_vec(), guns: guns.to_vec(), reach_m };
        if let Some(i) = self.tier.index_of(body_id) {
            self.tier.adrift[i] = craft.engines.is_empty();
            self.tier.accel[i] = Vector3::ZERO;
        }
        Arc::make_mut(&mut self.crafts).insert(body_id, craft);
    }

    /// Craft `body_id` is out of the game.
    #[func]
    fn craft_forget(&mut self, body_id: i64) {
        if self.crafts.contains_key(&body_id) {
            Arc::make_mut(&mut self.crafts).remove(&body_id);
        }
    }

    /// Craft `body_id`'s live engines and guns, as `[engines, guns]` counts; empty for a body that is none.
    #[func]
    fn craft_parts(&self, body_id: i64) -> PackedInt64Array {
        self.crafts
            .get(&body_id)
            .map_or_else(PackedInt64Array::new, |c| PackedInt64Array::from(&[c.engines.len() as i64, c.guns.len() as i64]))
    }

    /// Ship `body_id` is a civilian without a gun (or not): warships leave it alone.
    #[func]
    fn set_harmless(&mut self, body_id: i64, on: bool) {
        let harmless = Arc::make_mut(&mut self.rows.prey.harmless);
        if on {
            harmless.insert(body_id);
        } else {
            harmless.remove(&body_id);
        }
    }

    /// Which factions' warships go after harmless ships, a byte each in the core's order.
    #[func]
    fn set_civilian_hunters(&mut self, hunters: PackedByteArray) {
        self.rows.prey.hunters = hunters.as_slice().iter().map(|&b| b != 0).collect();
    }
}
