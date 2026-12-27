//! Reading a body from the engine: its pose and motion each sync, its attributes when it turns active or is touched.

use godot::classes::{Node, Object};
use godot::prelude::*;

use super::{
    Attrs, FLAG_HULL, FLAG_HULL_ACTIVE, FLAG_LATE, FLAG_RIGID, FLAG_SHELTERED, KIND_MINE, KIND_SHIP, Member, Names,
    Read, Rows, ScsSimCore, clamp01, is_static_kind, kind_of,
};

impl ScsSimCore {
    // Reads member `m`'s attributes again when it has just turned active or was touched, marks it active now, and gives it
    // a new generation when it turned active.
    pub(super) fn fresh_attrs(&mut self, m: &mut Member, now: u64) {
        let turned_active = m.active_at + 1 != now;
        if m.attrs.is_none() || turned_active || self.touched.contains(&m.body_id) {
            m.attrs = Some(self.read_attrs(m));
            self.attribute_reads += 1;
        }
        if turned_active {
            m.generation += 1;
            self.slot_of.insert(m.key, (m.slot, m.generation));
            self.slot_generation[m.slot as usize] = m.generation;
        }
        m.active_at = now;
    }

    // A member's row handle: its slot and generation, never 0.
    pub(super) fn handle(m: &Member) -> i64 {
        (i64::from(m.slot) + 1) << 32 | i64::from(m.generation)
    }

    // Reads member `m`'s body as the tree gather's `_add` reads it (its attributes already read): one transform read, the
    // velocities, and the flags.
    fn read_member(&mut self, m: &Member) -> Read {
        let attrs = m
            .attrs
            .as_ref()
            .expect("attributes are read before a row is made");
        // The pose and motion through the node's own getters, as the tree gather reads them.
        self.sync_reads += 1;
        let xf = m.body.get_global_transform();
        let (velocity, angular) = match (&m.rigid, &m.marker) {
            (Some(rigid), _) => {
                self.sync_reads += 2;
                (rigid.get_linear_velocity(), rigid.get_angular_velocity())
            }
            (None, Some(marker)) => {
                self.sync_reads += 1;
                (
                    marker
                        .get(&self.names.get_or_insert_with(Names::new).velocity)
                        .try_to::<Vector3>()
                        .unwrap_or(Vector3::ZERO),
                    Vector3::ZERO,
                )
            }
            (None, None) => (Vector3::ZERO, Vector3::ZERO),
        };
        // Every row's velocity is one in the local frame, as `Targetable.get_target_velocity` gives it: a thing tied to the
        // World's anchor moves with the anchor on top of its own motion.
        let velocity = if attrs.anchored { velocity + self.anchored_velocity() } else { velocity };
        let has_hull = m.hull.is_some();
        let mut flags = 0;
        if m.rigid.is_some() {
            flags |= FLAG_RIGID;
        }
        if has_hull {
            flags |= FLAG_HULL;
        }
        // A sheltered ship's hull is out of play: no sweep, ram, mine or turret sees it.
        if attrs.sheltered {
            flags |= FLAG_SHELTERED;
        } else if has_hull && !attrs.destroyed {
            flags |= FLAG_HULL_ACTIVE;
        }
        if attrs.disabled {
            flags |= crate::rows::FLAG_DISABLED;
        }
        flags |= attrs.disguise << crate::rows::FLAG_DISGUISE_SHIFT;
        // The brains' two live reads of a contact, `Damageable.hull.fraction()` and the ship's selection: the
        // values the events last gave, read live only with the attributes.
        Read {
            position: xf.origin,
            basis: xf.basis,
            velocity,
            angular,
            flags,
            hull_fraction: attrs.hull_fraction,
            target_id: attrs.target_id,
        }
    }

    // Appends member `m`'s body as a row.
    pub(super) fn push_member(&mut self, rows: &mut Rows, m: &Member) {
        let read = self.read_member(m);
        let attrs = m.attrs.as_ref().expect("read before the row is made");
        rows.body_ids.push(m.body_id);
        rows.ids
            .push(if m.marker.is_some() { m.key } else { m.body_id });
        rows.faction_ix.push(attrs.faction_ix);
        rows.positions.push(read.position);
        rows.velocities.push(read.velocity);
        rows.bases.push(read.basis);
        rows.angular.push(read.angular);
        rows.radii.push(attrs.radius);
        rows.kinds.push(attrs.kind);
        rows.flags.push(read.flags);
        self.row_name_ids.push(attrs.name_id);
        self.row_rids.push(m.rid);
        self.row_ranks.push(m.hull_rank);
        rows.hull_ids
            .push(m.hull.as_ref().map_or(0, |h| h.instance_id().to_i64()));
        rows.handles.push(Self::handle(m));
        rows.rigid.push(m.rigid.is_some());
        rows.is_static.push(is_static_kind(attrs.kind));
        rows.is_mine.push(attrs.kind == KIND_MINE);
        rows.hull_fraction.push(read.hull_fraction);
        rows.target_ids.push(read.target_id);
        rows.reach.push(attrs.reach);
        rows.name_ids.push(attrs.key_id);
        rows.roles.push(attrs.role);
    }

    // Reads member `m` again into its row `r` (the row keeps its place, handle and lateness).
    pub(super) fn refresh_member(&mut self, rows: &mut Rows, r: usize, m: &Member) {
        let read = self.read_member(m);
        let attrs = m.attrs.as_ref().expect("read before the row is made");
        rows.faction_ix[r] = attrs.faction_ix;
        rows.positions[r] = read.position;
        rows.velocities[r] = read.velocity;
        rows.bases[r] = read.basis;
        rows.angular[r] = read.angular;
        rows.radii[r] = attrs.radius;
        rows.kinds[r] = attrs.kind;
        rows.flags[r] = read.flags | (rows.flags[r] & FLAG_LATE);
        self.row_name_ids[r] = attrs.name_id;
        rows.is_static[r] = is_static_kind(attrs.kind);
        rows.is_mine[r] = attrs.kind == KIND_MINE;
        rows.hull_fraction[r] = read.hull_fraction;
        rows.target_ids[r] = read.target_id;
        rows.reach[r] = attrs.reach;
        rows.name_ids[r] = attrs.key_id;
        rows.roles[r] = attrs.role;
    }

    // Faction, name, kind, radius and the destroyed flag as the tree gather reads them: from the marker, or from the hull
    // when there is none.
    pub(super) fn read_attrs(&mut self, m: &Member) -> Attrs {
        // With a hull: its validity, then (when valid) the radius and the two reads of the destroyed flag; then the
        // marker's three reads, or the hull's one.
        let names = self.names.get_or_insert_with(Names::new);
        let hull = m.hull.as_ref().filter(|h| {
            self.sync_reads += 1;
            let valid = h.is_instance_valid();
            if valid {
                self.sync_reads += 3;
            }
            valid
        });
        self.sync_reads += if m.marker.is_some() {
            3
        } else {
            i64::from(hull.is_some())
        };
        let radius = hull.map_or(0.0, |h| {
            h.get(&names.bounding_radius).try_to::<f64>().unwrap_or(0.0)
        });
        let destroyed = hull.is_some_and(|h| destroyed(h, names));
        let (faction, name, kind) = match &m.marker {
            Some(marker) => (
                marker
                    .get(&names.faction)
                    .try_to::<StringName>()
                    .unwrap_or_default(),
                marker
                    .get(&names.display_name)
                    .try_to::<GString>()
                    .unwrap_or_default(),
                kind_of(&marker.get(&names.kind)),
            ),
            None => (
                hull.map(|h| {
                    h.get(&names.faction)
                        .try_to::<StringName>()
                        .unwrap_or_default()
                })
                .unwrap_or_default(),
                GString::new(),
                KIND_SHIP,
            ),
        };
        // The brains' handles: the hull's health object, the ship's targeting system and the marker's broadcast
        // range, read once here with the other attributes.
        let health = hull.and_then(|h| {
            self.sync_reads += 1;
            h.get(&names.hull).try_to::<Gd<Object>>().ok()
        });
        let targeting = {
            self.sync_reads += 1;
            m.body
                .get(&names.targeting)
                .try_to::<Gd<Object>>()
                .ok()
                .and_then(|t| {
                    self.sync_reads += 1;
                    t.get(&names.system).try_to::<Gd<Object>>().ok()
                })
        };
        let reach = match &m.marker {
            Some(marker) => {
                self.sync_reads += 1;
                match marker.get(&names.broadcast_range_m).try_to::<f64>() {
                    Ok(reach) => reach,
                    Err(_) => {
                        if self.column_read_failures == 0 {
                            godot_warn!(
                                "ScsSimCore: a marker's broadcast_range_m did not read; the brains hear no broadcast from \
                                 it (a renamed property?)"
                            );
                        }
                        self.column_read_failures += 1;
                        0.0
                    }
                }
            }
            None => 0.0,
        };
        let anchored = m.rigid.is_none() && {
            self.sync_reads += 1;
            self.nav_bodies.contains(&m.body_id) || m.body.is_in_group(&names.anchored_group)
        };
        // The event columns' starting values: the hull and the selection as they are now; the events keep them.
        let hull_fraction = match &health {
            Some(h) => {
                self.sync_reads += 2;
                let hp = h.get(&names.hp).try_to::<f64>();
                let max_hp = h.get(&names.max_hp).try_to::<f64>();
                match (hp, max_hp) {
                    (Ok(hp), Ok(max_hp)) => clamp01(hp / max_hp),
                    _ => -1.0,
                }
            }
            None => -1.0,
        };
        let target_id = match &targeting {
            Some(system) => {
                self.sync_reads += 1;
                match system.get(&names.selected_id).try_to::<i64>() {
                    Ok(selected) if selected != 0 => selected,
                    _ => -1,
                }
            }
            None => -1,
        };
        self.latest_target.insert(m.body_id, target_id);
        let role = if self.surfaces.contains_key(&m.body_id) {
            crate::rows::ROLE_SURFACE
        } else if self.turrets.civilians.contains(&m.body_id) {
            crate::rows::ROLE_CIVILIAN
        } else if self.nav_bodies.contains(&m.body_id) {
            crate::rows::ROLE_NAV
        } else {
            crate::rows::ROLE_COMBAT
        };
        let (name_id, key_id) = self.intern_name(&name);
        Attrs {
            role,
            sheltered: self.sheltered.contains(&m.body_id),
            disabled: self.disabled.contains(&m.body_id),
            anchored,
            disguise: self.disguised.get(&m.body_id).map_or(0, |&f| f + 1),
            faction_ix: self.faction_index(faction),
            name_id,
            key_id,
            kind,
            radius,
            destroyed,
            reach,
            health,
            targeting,
            hull_fraction,
            target_id,
        }
    }
}

// `Targetable.is_active()` for member `m`'s marker (in the tree, visible, its body processing), and both still exist.
pub(super) fn marker_active(m: &Member, calls: &mut i64) -> bool {
    let Some(marker) = m.marker.as_ref() else {
        return false;
    };
    // Each test is one engine call; the chain stops at the first false.
    let checks: [&dyn Fn() -> bool; 5] = [
        &|| marker.is_instance_valid(),
        &|| m.body.is_instance_valid(),
        &|| marker.is_inside_tree(),
        &|| marker.is_visible_in_tree(),
        &|| m.body.can_process(),
    ];
    for check in checks {
        *calls += 1;
        if !check() {
            return false;
        }
    }
    true
}

// `Damageable.is_active()` for a member with no active marker: the hull in the tree, the body visible and processing, the
// hull not destroyed (a script read, last).
pub(super) fn hull_only_active(m: &Member, names: &Names, calls: &mut i64) -> bool {
    *calls += 1;
    if !m.body.is_instance_valid() {
        return false;
    }
    let Some(hull) = m.hull.as_ref() else {
        return false;
    };
    let checks: [&dyn Fn() -> bool; 4] = [
        &|| hull.is_instance_valid(),
        &|| hull.is_inside_tree(),
        &|| m.body.is_visible_in_tree(),
        &|| m.body.can_process(),
    ];
    for check in checks {
        *calls += 1;
        if !check() {
            return false;
        }
    }
    *calls += 2;
    !destroyed(hull, names)
}

// Whether a `Damageable`'s hull is destroyed (`hull.destroyed`).
fn destroyed(hull: &Gd<Node>, names: &Names) -> bool {
    hull.get(&names.hull)
        .try_to::<Gd<Object>>()
        .is_ok_and(|h| h.get(&names.destroyed).try_to::<bool>().unwrap_or(false))
}
