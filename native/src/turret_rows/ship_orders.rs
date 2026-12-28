//! What a ship's own turrets are told: to hold their fire, or to go for any hostile in reach instead of those that attacked it alone; and
//! the battery a ship carries to guard itself.
use std::collections::HashMap;

use godot::prelude::*;

use crate::grid_kernels::MOUNT_SHIP_BATTERY;
use crate::sim_core::ScsSimCore;

/// The ships under an order, by body: any other's turrets answer their attackers.
#[derive(Default)]
pub(super) struct ShipOrders {
    by_body: HashMap<i64, Order>,
}

#[derive(Clone, Copy, Default, PartialEq)]
struct Order {
    hold: bool,
    hunt: bool,
}

impl ShipOrders {
    /// Whether ship `body`'s turrets hold their fire: they still track.
    pub fn holds(&self, body: i64) -> bool {
        self.by_body.get(&body).is_some_and(|o| o.hold)
    }

    /// The ships whose turrets go for any hostile in reach, in order.
    pub fn hunting_into(&self, out: &mut Vec<i64>) {
        out.clear();
        out.extend(self.by_body.iter().filter(|(_, o)| o.hunt).map(|(&body, _)| body));
        out.sort_unstable();
    }
}

#[godot_api(secondary)]
impl ScsSimCore {
    /// Orders ship `body_id`'s turrets: `hold`, they track and do not fire (but at what its pilot points them at); `hunt`, they take any
    /// hostile in reach. Its interceptors heed neither. Both false: as any armed freighter's.
    #[func]
    fn set_ship_turret_orders(&mut self, body_id: i64, hold: bool, hunt: bool) {
        let orders = &mut self.turrets.orders.by_body;
        if hold || hunt {
            orders.insert(body_id, Order { hold, hunt });
        } else {
            orders.remove(&body_id);
        }
    }

    /// Ship `body_id`'s orders as set: 1 for `hold`, 2 for `hunt`, together 3.
    #[func]
    fn ship_turret_orders(&self, body_id: i64) -> i64 {
        self.turrets.orders.by_body.get(&body_id).map_or(0, |o| i64::from(o.hold) + 2 * i64::from(o.hunt))
    }

    /// Mounts an interceptor battery that guards ship `body_id` alone; the arguments as `add_turret`'s. Its own hull volumes are what it
    /// guards and what blocks its line. Returns its slot, or -1.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn add_ship_battery(
        &mut self,
        body_id: i64,
        local: Vector3,
        up: Vector3,
        arc_deg: f64,
        barrel_m: f64,
        faction: StringName,
        gun: PackedFloat64Array,
        color: Color,
        look: i64,
    ) -> i64 {
        self.mount_gun(body_id, local, up, arc_deg, barrel_m, faction, gun, color, look, MOUNT_SHIP_BATTERY)
    }
}
