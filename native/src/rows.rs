// The core's row tables (M4-T15, docs/architecture.md 17.13): plain data, the only thing the kernels import from the
// crate. Nothing here can reach the engine: the columns are value types and the methods clear them.
use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

/// Row flags: a rigid body in Jolt (the flight step's and the ram phase's), an active hull (`Damageable.is_active()`: the
/// sweep and the rams see it), a hull at all, a row added after the tick's first sync (a ship back from the pool), a
/// low-attention tier row with no body and no node (M4-T21: integrated by the tier, skipped by the kernels that write to
/// a body or fire from one), a hulk (a tier row that drifts with no brain and no force), and a ship sheltered inside a
/// station (M7-T62: in the docking bay's black void; it flies its own row, but nothing outside sees, targets or hits it), and
/// a near ship disabled (M10-T14: its `CapitalDamage.is_disabled`, the one source; guns engage it last).
pub const FLAG_RIGID: u32 = 1;
pub const FLAG_HULL: u32 = 2;
pub const FLAG_HULL_ACTIVE: u32 = 4;
pub const FLAG_LATE: u32 = 8;
pub const FLAG_TIER: u32 = 16;
pub const FLAG_HULK: u32 = 32;
pub const FLAG_SHELTERED: u32 = 64;
pub const FLAG_DISABLED: u32 = 128;
/// The transponder disguise (M10-T02): from this bit up a row's flags hold the index of the faction it broadcasts plus one
/// (0 for no disguise). Ships of other factions see the row as that faction until it is revealed; its own side sees it as it is.
pub const FLAG_DISGUISE_SHIFT: u32 = 8;

/// The faction index an `observer` of faction index `observer` perceives for a row with `flags` and true faction
/// `true_ix`: the broadcast faction while disguised, the true one for the row's own side or when nothing is disguised.
pub fn seen_ix(flags: u32, true_ix: u32, observer: u32) -> u32 {
    let broadcast = flags >> FLAG_DISGUISE_SHIFT;
    if broadcast != 0 && true_ix != observer {
        broadcast - 1
    } else {
        true_ix
    }
}

/// A row's role (M5-T16, Q24): what the ship is for, beside its faction and kind. A civilian is a big non-combat hull (a
/// freighter up to 260 m) that the brains, the raiders' picks, the turrets, avoidance and the tier treat by its size.
pub const ROLE_COMBAT: u8 = 0;
pub const ROLE_CIVILIAN: u8 = 1;
/// A big hull with a surface of its own (M7-T06: the station's frame and drum): the hit sweep, the rams, avoidance, the
/// fire lane and the brains' ranges read its volumes (`Rows::surface`) instead of its bounding sphere.
pub const ROLE_SURFACE: u8 = 2;
/// A navigation marker with no body of its own (M7-T27: a station bay's mouth): the player targets it, but it is a place,
/// not a thing, so avoidance flies through it.
pub const ROLE_NAV: u8 = 3;

/// One box or capsule of a big hull in its body's frame, in 64 bits: the volume's own x, y and z axes (unit, as columns),
/// its centre, and its size (a box's half extents; a capsule along its own y: half segment, radius, 0). `reach` bounds it
/// from its centre.
#[derive(Clone, Copy, Debug)]
pub struct SurfaceVolume {
    pub capsule: bool,
    pub axes: [[f64; 3]; 3],
    pub centre: [f64; 3],
    pub half: [f64; 3],
    pub reach: f64,
    /// What the volume sweeps as its hull turns about its own +z (M7-T10): the ring from `[0]` to `[1]` m off the axis,
    /// between `[2]` and `[3]` along it. Avoidance keeps off this, so a ship never waits where an arm comes round.
    pub swept: [f64; 4],
}

/// A big hull's volumes and its spin (rad/s about its body's own +z; the turning drum, 0 for the frame). A volume fitted to a
/// convex hull also has that hull's face planes (`hulls`, by volume: each `[nx, ny, nz, d]` in the body frame, a point inside
/// where `n . p <= d`; empty for a plain box or capsule), so a bolt stops on the shape Jolt collides with, not its box.
#[derive(Clone, Debug, Default)]
pub struct Surface {
    pub volumes: Vec<SurfaceVolume>,
    pub hulls: Vec<Vec<[f64; 4]>>,
    pub spin_rad_s: f64,
    /// How far from its own +z axis the hull reaches (M7-T10): a ship flying round it keeps outside this.
    pub girth: f64,
    /// How far its volumes reach from its body's origin, m: a path that passes further off cannot meet it.
    pub reach: f64,
    /// A neutral port (M7-T55): it shelters a fleeing civilian of any people, not only its own (Babylon 5).
    pub port: bool,
    /// The body whose row names this hull (M7-T55: the drum is Babylon 5's), 0 for its own row's name.
    pub named_by: i64,
    /// A piece that goes round its own z on a moving ship: its row's pose has the turn already, so `spin_rad_s` stays 0.
    pub turns: bool,
    /// The middle of the part whose loss ends the fight (a station's command section), in its body's frame: what a ship sent at
    /// this hull aims at. None: whatever lies nearest.
    pub vital: Option<Vector3>,
}

impl Surface {
    /// Whether a ship keeps off the rings its volumes sweep, not off the volumes where they are this tick.
    pub fn sweeps(&self) -> bool {
        self.turns || self.spin_rad_s != 0.0
    }
}

/// The lock a side holds together on a big stealthy ship (`stealth.rs`): the ship's body, the faction index that has the lock, and
/// the body of the friend it comes from (0 once none is near enough and it only lasts out its time).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lock {
    pub target: i64,
    pub faction: u32,
    pub giver: i64,
}

/// What the rows hold of the ships' stealth (`stealth.rs`): each row's level (empty while no ship has any), how near a warship
/// and a fighter must come to lock a ship of level 1 and of level 2, m, and the shared locks, sorted by target and faction; how
/// near a round without a lock homes, m, and to what share of its lock distance a computer-flown capital closes.
#[derive(Debug, Default)]
pub struct Stealth {
    pub levels: Vec<u8>,
    pub ranges_m: [[f64; 2]; 2],
    pub locks: Vec<Lock>,
    pub home_m: f64,
    pub close_share: f64,
}

/// Who goes after harmless ships (`Rows::spares`): by faction index, whether its ships do (raiders, a people that hunts), and the
/// bodies of the civilians without a gun, freighters and liners.
#[derive(Clone, Debug, Default)]
pub struct Prey {
    pub hunters: Vec<bool>,
    pub harmless: Arc<HashSet<i64>>,
}

/// A rotating section of a capital in the low-attention tier, where it stands this tick: its body, that body's hull, its pose and
/// its ship's velocity. It is no contact and has no row of its own, only shots meet it: a far one's line (`Rows::piece`), and a
/// bolt, a beam or a blast in play, which know it by an index past the rows (`Rows::hull_at`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FarPart {
    pub body: i64,
    pub hull: i64,
    pub basis: Basis,
    pub origin: Vector3,
    pub velocity: Vector3,
}

/// A hull a shot can meet, whether a row or a `FarPart` says where it stands and how it moves; `radius` bounds it.
#[derive(Clone, Copy, Debug)]
pub struct HullAt<'a> {
    pub body: i64,
    pub hull: i64,
    pub basis: &'a Basis,
    pub origin: Vector3,
    pub velocity: Vector3,
    pub radius: f64,
}

/// A body with a surface as a line meets it, whether a row or a `FarPart` says where it stands.
#[derive(Clone, Copy)]
pub struct Piece<'a> {
    pub body: i64,
    pub hull: i64,
    pub basis: &'a Basis,
    pub origin: Vector3,
    pub surface: &'a Surface,
}

/// The big hulls by body id.
pub type Surfaces = HashMap<i64, Arc<Surface>>;

/// The scan's rows, column by column: the bodies in registry order (active markers, then active hulls with no active
/// marker), the static rows, then any row added after the tick's first sync. Read by the kernels through `bind()`, from
/// several threads at once (M4-T18): every column is plain data the threads may share; the display names, an engine
/// string, live beside the rows in the core.
#[derive(Default)]
pub struct Rows {
    pub body_ids: Vec<i64>,
    pub ids: Vec<i64>,
    pub faction_ix: Vec<u32>,
    pub positions: Vec<Vector3>,
    pub velocities: Vec<Vector3>,
    pub bases: Vec<Basis>,
    pub angular: Vec<Vector3>,
    pub radii: Vec<f64>,
    pub kinds: Vec<u8>,
    pub flags: Vec<u32>,
    pub hull_ids: Vec<i64>,
    pub handles: Vec<i64>,
    // Derived per row: a ship (the scan's `is_ship`: a rigid body, or a tier row that is a ship), a rock or mine, a mine
    // (what the contact field asks per candidate).
    pub rigid: Vec<bool>,
    pub is_static: Vec<bool>,
    pub is_mine: Vec<bool>,
    // What the brains read of a contact (M4-T17): the hull 0..1 (-1 without a hull), the selection (`Contact.target_id`,
    // -1 for none), the broadcast range, and the lowered name as an id of `names` (M5-T35; 0 for no name) for the brains'
    // name matching.
    pub hull_fraction: Vec<f64>,
    pub target_ids: Vec<i64>,
    pub reach: Vec<f64>,
    pub name_ids: Vec<u32>,
    // The lowered names the ids stand for, shared with whoever filled the rows; `clear` keeps it.
    pub names: Option<Arc<NameTable>>,
    // The row's role (M5-T16): fed when a body turns active or is touched, never gathered per tick; rows built without the
    // column (hand-made ones in tests) are combat rows (`role`).
    pub roles: Vec<u8>,
    // The big hulls' surfaces by body id (M7-T06), shared with the core that set them; `clear` keeps it. A row reads its
    // own only when its role is `ROLE_SURFACE`.
    pub surfaces: Option<Arc<Surfaces>>,
    // The ships' stealth and the locks on them, filled by body id once the rows are built, so a block of rows brings none.
    pub stealth: Stealth,
    // Which ships are harmless and who goes after them all the same; `clear` keeps it.
    pub prey: Prey,
    // The big hulls' pieces with a row of their own (a drum, a hold's gears) by row, each with the row of the ship that carries it.
    pub carried: Vec<(u32, u32)>,
    // The rows by marker id, sorted by id, rebuilt with the rows (M4-T17): a kernel finds a contact by its id in a binary
    // search instead of a scan.
    pub id_rows: Vec<(i64, u32)>,
    pub node_count: usize,
    // The low-attention tier's rows at the end (M4-T21): the scan GDScript holds stops before them.
    pub tier_rows: usize,
    /// The rotating sections of the tier's capitals, sorted by body (they are not rows).
    pub far_parts: Vec<FarPart>,
}

/// A round in flight that is still speeding up: its bolt, what its velocity gains a second (World), and for how much longer.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Thrust {
    pub bolt: i64,
    pub accel: Vector3,
    pub left_s: f64,
}

/// The bolts in flight, column by column: first the rows the core owns (M4-T35, stepped by `bolt_kernels`, in launch
/// order), then the projectiles still read from nodes, in `projectiles` group order.
#[derive(Default)]
pub struct Bolts {
    pub ids: Vec<i64>,
    pub positions: Vec<Vector3>,
    pub velocities: Vec<Vector3>,
    pub last_steps: Vec<Vector3>,
    pub faction_ix: Vec<u32>,
    pub shooters: Vec<i64>,
    pub kinds: Vec<u8>,
    pub radii: Vec<f64>,
    // What a hit lands with and what the renderer draws (M4-T35): the damage, the flash tint, the look it is drawn with
    // (`LOOK_NONE` for a projectile a node draws), when it expires, the tick it was launched (no step on that tick),
    // and whether a hit spent it (gone at the tick's end).
    pub damage: Vec<f64>,
    pub colors: Vec<[f32; 4]>,
    pub looks: Vec<u8>,
    pub expires_at: Vec<f64>,
    pub launched: Vec<i64>,
    pub spent: Vec<bool>,
    // How far each bolt has flown since it was fired (M7-T52): its drawn tail is never longer, so it never reaches back
    // behind its muzzle.
    pub flown: Vec<f32>,
    // Interceptor pulses each shot still takes before it is shot down (M10-T13, Q81: its weapon's toughness); a node's row 1.
    pub hits_left: Vec<u8>,
    /// The rounds still speeding up, as the capitals' launchers last told (`round_pace`); no entry for any other bolt.
    pub thrusts: Vec<Thrust>,
    /// How many rows at the front the core owns.
    pub owned: usize,
    // The multimesh instance each owned bolt is drawn in (-1 for none): a bolt keeps its slot for life, so instance k
    // follows the same bolt tick to tick (T38's motion vectors pair a slot's two frames), and a freed slot is reused.
    pub draw_slots: Vec<i32>,
    // Per look, which slots are taken; a look's slot count is its instance count.
    slots_used: Vec<Vec<bool>>,
    // The step's keep flags, kept between ticks so a step allocates nothing.
    pub(crate) keep_scratch: Vec<bool>,
}

/// Lowered display names as small ids (M5-T35), so a row carries a number instead of its own copy of the string and a
/// name is matched by comparing numbers. Id 0 is the empty name, which no wanted name matches.
#[derive(Default, Clone, Debug)]
pub struct NameTable {
    count: u32,
    ids: HashMap<Arc<str>, u32>,
}

impl NameTable {
    /// The id of `key`, or 0 when it is empty or no row was ever given it.
    pub fn id_of(&self, key: &str) -> u32 {
        if key.is_empty() || self.is_empty() {
            return 0;
        }
        self.ids.get(key).copied().unwrap_or(0)
    }

    /// The id of `key`, given one on first sight (0 for the empty name).
    pub fn intern(&mut self, key: &str) -> u32 {
        if key.is_empty() {
            return 0;
        }
        if let Some(&id) = self.ids.get(key) {
            return id;
        }
        self.count += 1;
        self.ids.insert(Arc::from(key), self.count);
        self.count
    }

    /// How many names have an id.
    pub fn len(&self) -> usize {
        self.count as usize
    }

    pub fn is_empty(&self) -> bool {
        self.count == 0
    }
}

// Copies into the columns a copy already holds, so a job's snapshot reuses its memory tick after tick. The pattern names
// every field: a new column that is not copied does not compile.
impl Clone for Rows {
    fn clone(&self) -> Self {
        let mut out = Self::default();
        out.clone_from(self);
        out
    }

    fn clone_from(&mut self, source: &Self) {
        let Rows {
            body_ids,
            ids,
            faction_ix,
            positions,
            velocities,
            bases,
            angular,
            radii,
            kinds,
            flags,
            hull_ids,
            handles,
            rigid,
            is_static,
            is_mine,
            hull_fraction,
            target_ids,
            reach,
            name_ids,
            names,
            roles,
            surfaces,
            stealth,
            prey,
            carried,
            id_rows,
            node_count,
            tier_rows,
            far_parts,
        } = source;
        self.body_ids.clone_from(body_ids);
        self.ids.clone_from(ids);
        self.faction_ix.clone_from(faction_ix);
        self.positions.clone_from(positions);
        self.velocities.clone_from(velocities);
        self.bases.clone_from(bases);
        self.angular.clone_from(angular);
        self.radii.clone_from(radii);
        self.kinds.clone_from(kinds);
        self.flags.clone_from(flags);
        self.hull_ids.clone_from(hull_ids);
        self.handles.clone_from(handles);
        self.rigid.clone_from(rigid);
        self.is_static.clone_from(is_static);
        self.is_mine.clone_from(is_mine);
        self.hull_fraction.clone_from(hull_fraction);
        self.target_ids.clone_from(target_ids);
        self.reach.clone_from(reach);
        self.name_ids.clone_from(name_ids);
        self.names.clone_from(names);
        self.roles.clone_from(roles);
        self.surfaces.clone_from(surfaces);
        self.stealth.clone_from(stealth);
        self.prey.clone_from(prey);
        self.carried.clone_from(carried);
        self.id_rows.clone_from(id_rows);
        self.node_count = *node_count;
        self.tier_rows = *tier_rows;
        self.far_parts.clone_from(far_parts);
    }
}

impl Clone for Stealth {
    fn clone(&self) -> Self {
        let mut out = Self::default();
        out.clone_from(self);
        out
    }

    fn clone_from(&mut self, source: &Self) {
        let Stealth { levels, ranges_m, locks, home_m, close_share } = source;
        self.levels.clone_from(levels);
        self.ranges_m = *ranges_m;
        self.locks.clone_from(locks);
        (self.home_m, self.close_share) = (*home_m, *close_share);
    }
}

impl Clone for Bolts {
    fn clone(&self) -> Self {
        let mut out = Self::default();
        out.clone_from(self);
        out
    }

    fn clone_from(&mut self, source: &Self) {
        let Bolts {
            ids,
            positions,
            velocities,
            last_steps,
            faction_ix,
            shooters,
            kinds,
            radii,
            damage,
            colors,
            looks,
            expires_at,
            launched,
            spent,
            flown,
            hits_left,
            thrusts,
            owned,
            draw_slots,
            slots_used,
            keep_scratch: _,
        } = source;
        self.ids.clone_from(ids);
        self.positions.clone_from(positions);
        self.velocities.clone_from(velocities);
        self.last_steps.clone_from(last_steps);
        self.faction_ix.clone_from(faction_ix);
        self.shooters.clone_from(shooters);
        self.kinds.clone_from(kinds);
        self.radii.clone_from(radii);
        self.damage.clone_from(damage);
        self.colors.clone_from(colors);
        self.looks.clone_from(looks);
        self.expires_at.clone_from(expires_at);
        self.launched.clone_from(launched);
        self.spent.clone_from(spent);
        self.flown.clone_from(flown);
        self.hits_left.clone_from(hits_left);
        self.thrusts.clone_from(thrusts);
        self.owned = *owned;
        self.draw_slots.clone_from(draw_slots);
        self.slots_used.clone_from(slots_used);
    }
}

/// A bolt row no multimesh draws (a node draws it, or nothing does).
pub const LOOK_NONE: u8 = 255;

impl Rows {
    pub fn clear(&mut self) {
        self.body_ids.clear();
        self.ids.clear();
        self.faction_ix.clear();
        self.positions.clear();
        self.velocities.clear();
        self.bases.clear();
        self.angular.clear();
        self.radii.clear();
        self.kinds.clear();
        self.flags.clear();
        self.hull_ids.clear();
        self.handles.clear();
        self.rigid.clear();
        self.is_static.clear();
        self.is_mine.clear();
        self.hull_fraction.clear();
        self.target_ids.clear();
        self.reach.clear();
        self.name_ids.clear();
        self.roles.clear();
        self.stealth.levels.clear();
        self.stealth.locks.clear();
        self.carried.clear();
        self.id_rows.clear();
        self.node_count = 0;
        self.tier_rows = 0;
        self.far_parts.clear();
    }

    /// Rebuilds `id_rows` from `ids`.
    pub fn index_ids(&mut self) {
        self.id_rows.clear();
        self.id_rows
            .extend(self.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)));
        self.id_rows.sort_unstable();
    }

    /// `index_ids` when the rows `first..first + sorted.len()` are a block whose `(id, place in the block)` pairs are
    /// already sorted (`sorted`, the rocks and mines: the same every tick): only the other rows are sorted, then the two
    /// lists are merged. `scratch` is the caller's, kept between ticks.
    pub fn index_ids_around(&mut self, first: usize, sorted: &[(i64, u32)], scratch: &mut Vec<(i64, u32)>) {
        let end = first + sorted.len();
        if sorted.is_empty() || end > self.ids.len() {
            self.index_ids();
            return;
        }
        scratch.clear();
        scratch.extend(
            self.ids
                .iter()
                .enumerate()
                .filter(|(r, _)| *r < first || *r >= end)
                .map(|(r, &id)| (id, r as u32)),
        );
        scratch.sort_unstable();
        self.id_rows.clear();
        self.id_rows.reserve(self.ids.len());
        let (mut a, mut b) = (0, 0);
        while a < scratch.len() && b < sorted.len() {
            let block = (sorted[b].0, sorted[b].1 + first as u32);
            if scratch[a] < block {
                self.id_rows.push(scratch[a]);
                a += 1;
            } else {
                self.id_rows.push(block);
                b += 1;
            }
        }
        self.id_rows.extend_from_slice(&scratch[a..]);
        self.id_rows
            .extend(sorted[b..].iter().map(|&(id, at)| (id, at + first as u32)));
    }

    /// Appends every row of `block` (its columns only: the lookups and counts are the caller's to rebuild).
    pub fn extend_from(&mut self, block: &Rows) {
        self.body_ids.extend_from_slice(&block.body_ids);
        self.ids.extend_from_slice(&block.ids);
        self.faction_ix.extend_from_slice(&block.faction_ix);
        self.positions.extend_from_slice(&block.positions);
        self.velocities.extend_from_slice(&block.velocities);
        self.bases.extend_from_slice(&block.bases);
        self.angular.extend_from_slice(&block.angular);
        self.radii.extend_from_slice(&block.radii);
        self.kinds.extend_from_slice(&block.kinds);
        self.flags.extend_from_slice(&block.flags);
        self.hull_ids.extend_from_slice(&block.hull_ids);
        self.handles.extend_from_slice(&block.handles);
        self.rigid.extend_from_slice(&block.rigid);
        self.is_static.extend_from_slice(&block.is_static);
        self.is_mine.extend_from_slice(&block.is_mine);
        self.hull_fraction.extend_from_slice(&block.hull_fraction);
        self.target_ids.extend_from_slice(&block.target_ids);
        self.reach.extend_from_slice(&block.reach);
        self.name_ids.extend_from_slice(&block.name_ids);
        self.roles.extend_from_slice(&block.roles);
    }

    /// The id of the lowered name `key` in these rows' table (0: empty, or no row was ever given it).
    pub fn name_id(&self, key: &str) -> u32 {
        self.names.as_ref().map_or(0, |table| table.id_of(key))
    }

    /// Row `r`'s role (`ROLE_COMBAT` for a row without one).
    pub fn role(&self, r: usize) -> u8 {
        self.roles.get(r).copied().unwrap_or(ROLE_COMBAT)
    }

    /// Whether row `r` is a civilian hull.
    pub fn is_civilian(&self, r: usize) -> bool {
        self.role(r) == ROLE_CIVILIAN
    }

    /// The bodies the ship or station on row `r` leaves alone when it looks for a target by itself: the harmless ships; none when its
    /// people go after those.
    pub fn spared_by(&self, r: usize) -> Option<&HashSet<i64>> {
        let hunts = self.prey.hunters.get(self.faction_ix[r] as usize).copied().unwrap_or(false);
        (!hunts).then_some(self.prey.harmless.as_ref())
    }

    /// Whether the ship or station on row `r` leaves row `j` alone when it looks for a target by itself (`spared_by`). An order counts
    /// all the same: that is the caller's to ask.
    pub fn spares(&self, r: usize, j: usize) -> bool {
        self.spared_by(r).is_some_and(|harmless| harmless.contains(&self.body_ids[j]))
    }

    /// Whether row `r` is a ship sheltered inside a station (M7-T62): out of every other ship's sight, aim and fire.
    pub fn is_sheltered(&self, r: usize) -> bool {
        self.flags.get(r).is_some_and(|f| f & FLAG_SHELTERED != 0)
    }

    /// The faction index a ship of faction index `observer` perceives row `r` to have (`seen_ix`).
    pub fn seen_ix(&self, r: usize, observer: u32) -> u32 {
        seen_ix(self.flags.get(r).copied().unwrap_or(0), self.faction_ix[r], observer)
    }

    /// Whether row `r` is a navigation marker (M7-T27).
    pub fn is_nav(&self, r: usize) -> bool {
        self.role(r) == ROLE_NAV
    }

    /// Row `r`'s surface when it is a big hull with one (M7-T06), else none.
    pub fn surface(&self, r: usize) -> Option<&Surface> {
        if self.role(r) != ROLE_SURFACE {
            return None;
        }
        let surfaces = self.surfaces.as_ref()?;
        surfaces.get(self.body_ids.get(r)?).map(|s| s.as_ref())
    }

    /// Body `body` as a line meets it: at its row `row`, or without one as a far capital's rotating section. None for a body with no
    /// surface.
    pub fn piece(&self, body: i64, row: Option<usize>) -> Option<Piece<'_>> {
        if let Some(r) = row {
            let surface = self.surface(r)?;
            return Some(Piece { body, hull: self.hull_ids[r], basis: &self.bases[r], origin: self.positions[r], surface });
        }
        self.part_piece(&self.far_parts[self.far_parts.binary_search_by_key(&body, |p| p.body).ok()?])
    }

    fn part_piece<'a>(&'a self, part: &'a FarPart) -> Option<Piece<'a>> {
        let surface = HashMap::get(self.surfaces.as_ref()?, &part.body)?;
        Some(Piece { body: part.body, hull: part.hull, basis: &part.basis, origin: part.origin, surface })
    }

    /// The rotating sections of the tier's capitals as a line meets them, each with its index (`hull_at`).
    pub fn far_pieces(&self) -> impl Iterator<Item = (u32, Piece<'_>)> {
        self.far_parts.iter().enumerate().filter_map(|(k, part)| Some((self.part_index(k), self.part_piece(part)?)))
    }

    /// The index of `far_parts[k]` among the hulls: they follow the rows.
    pub fn part_index(&self, k: usize) -> u32 {
        (self.body_ids.len() + k) as u32
    }

    /// Hull `index`: that row, or past the rows a far capital's rotating section (`part_index`).
    pub fn hull_at(&self, index: u32) -> HullAt<'_> {
        let j = index as usize;
        let Some(k) = j.checked_sub(self.body_ids.len()) else {
            return HullAt {
                body: self.body_ids[j],
                hull: self.hull_ids[j],
                basis: &self.bases[j],
                origin: self.positions[j],
                velocity: self.velocities[j],
                radius: self.radii[j],
            };
        };
        let part = &self.far_parts[k];
        let radius = self.part_piece(part).map_or(0.0, |p| p.surface.reach);
        HullAt { body: part.body, hull: part.hull, basis: &part.basis, origin: part.origin, velocity: part.velocity, radius }
    }

    /// Hull `index`'s surface (`hull_at`), when it has one.
    pub fn surface_at(&self, index: usize) -> Option<&Surface> {
        match index.checked_sub(self.body_ids.len()) {
            None => self.surface(index),
            Some(k) => self.part_piece(self.far_parts.get(k)?).map(|p| p.surface),
        }
    }

    /// Whether hull `index` (`hull_at`) is part of body `owner`: the body itself or a rotating section of its hull (a capital's
    /// drum, the station's), so a ship's own shots pass through its own pieces.
    pub fn is_part_of(&self, index: usize, owner: i64) -> bool {
        self.body_ids.get(index) == Some(&owner) || self.surface_at(index).is_some_and(|s| s.named_by != 0 && s.named_by == owner)
    }

    /// Finds the ship each big hull's piece rides on (`carried`), once the rows and surfaces stand; `row_of` gives a body's row.
    pub fn mark_carried(&mut self, row_of: impl Fn(i64) -> Option<u32>) {
        let mut carried = std::mem::take(&mut self.carried);
        carried.clear();
        for j in 0..self.roles.len() {
            let owner = self.surface(j).map_or(0, |s| s.named_by);
            if owner != 0
                && let Some(k) = row_of(owner)
            {
                carried.push((j as u32, k));
            }
        }
        self.carried = carried;
    }

    /// The row whose motion row `j` has: the ship a drum rides on, else its own.
    pub fn mover(&self, j: usize) -> usize {
        self.carried.binary_search_by_key(&(j as u32), |e| e.0).map_or(j, |k| self.carried[k].1 as usize)
    }

    /// How fast row `j` moves: a big hull's piece has no motion of its own and goes with its ship.
    pub fn moves_at(&self, j: usize) -> Vector3 {
        self.velocities[self.mover(j)]
    }

    /// Adds a row for a big thing at rest that nothing but steering reads: body `id` with a surface, as it lies, reaching `radius`.
    pub fn add_still(&mut self, id: i64, basis: Basis, at: Vector3, radius: f64) {
        self.body_ids.push(id);
        self.ids.push(id);
        self.positions.push(at);
        self.bases.push(basis);
        self.velocities.push(Vector3::ZERO);
        self.angular.push(Vector3::ZERO);
        self.radii.push(radius);
        self.rigid.push(false);
        self.is_static.push(false);
        self.roles.push(ROLE_SURFACE);
    }

    /// Adds every row again as the ball round it, a thing at rest or adrift with no surface: from outside its ball a piece of a wreck is
    /// gone round as a rock is, and only inside it its surface counts.
    pub fn add_balls(&mut self) {
        let n = self.ids.len();
        self.body_ids.extend_from_within(..);
        self.ids.extend_from_within(..);
        self.positions.extend_from_within(..);
        self.velocities.extend_from_within(..);
        self.bases.extend_from_within(..);
        self.angular.extend_from_within(..);
        self.radii.extend_from_within(..);
        self.is_static.resize(2 * n, true);
        self.roles.resize(2 * n, 0);
    }

    /// The row whose marker id is `id`, or -1.
    pub fn row_of_id(&self, id: i64) -> i32 {
        match self.id_rows.binary_search_by_key(&id, |e| e.0) {
            Ok(k) => self.id_rows[k].1 as i32,
            Err(_) => -1,
        }
    }
}

impl Bolts {
    pub fn clear(&mut self) {
        self.ids.clear();
        self.positions.clear();
        self.velocities.clear();
        self.last_steps.clear();
        self.faction_ix.clear();
        self.shooters.clear();
        self.kinds.clear();
        self.radii.clear();
        self.damage.clear();
        self.colors.clear();
        self.looks.clear();
        self.expires_at.clear();
        self.launched.clear();
        self.spent.clear();
        self.flown.clear();
        self.hits_left.clear();
        self.thrusts.clear();
        self.draw_slots.clear();
        self.slots_used.clear();
        self.keep_scratch.clear();
        self.owned = 0;
    }

    /// The instances a look's multimesh draws: its highest taken slot plus one.
    pub fn slot_count(&self, look: u8) -> usize {
        self.slots_used
            .get(usize::from(look))
            .map_or(0, |used| used.len())
    }

    // The lowest free slot of `look`, taken (none for a bolt no multimesh draws).
    fn take_slot(&mut self, look: u8) -> i32 {
        if look == LOOK_NONE {
            return -1;
        }
        let ix = usize::from(look);
        if self.slots_used.len() <= ix {
            self.slots_used.resize(ix + 1, Vec::new());
        }
        let used = &mut self.slots_used[ix];
        if let Some(slot) = used.iter().position(|&taken| !taken) {
            used[slot] = true;
            slot as i32
        } else {
            used.push(true);
            (used.len() - 1) as i32
        }
    }

    // Gives a bolt's slot back; the look's count shrinks past the free slots at its top.
    fn free_slot(&mut self, look: u8, slot: i32) {
        let Ok(slot) = usize::try_from(slot) else {
            return;
        };
        if let Some(used) = self.slots_used.get_mut(usize::from(look)) {
            if slot < used.len() {
                used[slot] = false;
            }
            while used.last() == Some(&false) {
                used.pop();
            }
        }
    }

    /// Drops the rows read from nodes, keeping the core's own (a sync point reads the nodes again after it).
    pub fn truncate_to_owned(&mut self) {
        let n = self.owned;
        self.ids.truncate(n);
        self.positions.truncate(n);
        self.velocities.truncate(n);
        self.last_steps.truncate(n);
        self.faction_ix.truncate(n);
        self.shooters.truncate(n);
        self.kinds.truncate(n);
        self.radii.truncate(n);
        self.damage.truncate(n);
        self.colors.truncate(n);
        self.looks.truncate(n);
        self.expires_at.truncate(n);
        self.launched.truncate(n);
        self.spent.truncate(n);
        self.flown.truncate(n);
        self.hits_left.truncate(n);
        self.draw_slots.truncate(n);
    }

    /// Adds a bolt the core owns, after the owned rows and before the node rows, in launch order.
    #[allow(clippy::too_many_arguments)]
    pub fn insert_owned(
        &mut self,
        id: i64,
        position: Vector3,
        velocity: Vector3,
        faction_ix: u32,
        shooter: i64,
        kind: u8,
        radius: f64,
        damage: f64,
        color: [f32; 4],
        look: u8,
        expires_at: f64,
        launched: i64,
    ) -> usize {
        let at = self.owned;
        let slot = self.take_slot(look);
        self.draw_slots.insert(at, slot);
        self.ids.insert(at, id);
        self.positions.insert(at, position);
        self.velocities.insert(at, velocity);
        self.last_steps.insert(at, Vector3::ZERO);
        self.faction_ix.insert(at, faction_ix);
        self.shooters.insert(at, shooter);
        self.kinds.insert(at, kind);
        self.radii.insert(at, radius);
        self.damage.insert(at, damage);
        self.colors.insert(at, color);
        self.looks.insert(at, look);
        self.expires_at.insert(at, expires_at);
        self.launched.insert(at, launched);
        self.spent.insert(at, false);
        self.flown.insert(at, 0.0);
        self.hits_left.insert(at.min(self.hits_left.len()), 1);
        self.owned += 1;
        at
    }

    /// Adds a lance the core owns (M10-T58): a shot of `kind` whose whole line from `from` to `to` is this tick's flight, so
    /// the tick's hit sweep lands it on the first hull along it. It is never drawn as a bolt.
    #[allow(clippy::too_many_arguments)]
    pub fn insert_owned_lance(
        &mut self,
        id: i64,
        from: Vector3,
        to: Vector3,
        faction_ix: u32,
        shooter: i64,
        kind: u8,
        radius: f64,
        damage: f64,
        color: [f32; 4],
        expires_at: f64,
        launched: i64,
    ) -> usize {
        let at = self.insert_owned(
            id, to, Vector3::ZERO, faction_ix, shooter, kind, radius, damage, color, LOOK_NONE, expires_at, launched,
        );
        self.last_steps[at] = Vector3::new(to.x - from.x, to.y - from.y, to.z - from.z);
        at
    }

    /// Removes the owned rows `keep` says to drop (one flag per owned row), keeping the order of the rest and the node rows.
    pub fn retain_owned(&mut self, keep: &[bool]) {
        let owned = self.owned;
        let kept = keep.iter().filter(|&&k| k).count();
        if kept == owned {
            return;
        }
        for (i, &kept) in keep.iter().enumerate().take(owned) {
            if !kept {
                let (look, slot) = (self.looks[i], self.draw_slots[i]);
                self.free_slot(look, slot);
            }
        }
        compact(&mut self.draw_slots, owned, keep);
        compact(&mut self.ids, owned, keep);
        compact(&mut self.positions, owned, keep);
        compact(&mut self.velocities, owned, keep);
        compact(&mut self.last_steps, owned, keep);
        compact(&mut self.faction_ix, owned, keep);
        compact(&mut self.shooters, owned, keep);
        compact(&mut self.kinds, owned, keep);
        compact(&mut self.radii, owned, keep);
        compact(&mut self.damage, owned, keep);
        compact(&mut self.colors, owned, keep);
        compact(&mut self.looks, owned, keep);
        compact(&mut self.expires_at, owned, keep);
        compact(&mut self.launched, owned, keep);
        compact(&mut self.spent, owned, keep);
        compact(&mut self.flown, owned, keep);
        if self.hits_left.len() >= owned {
            compact(&mut self.hits_left, owned, keep);
        }
        self.owned = kept;
    }
}

// Keeps the first `owned` entries `keep` marks and every entry after them, in order.
fn compact<T: Copy>(column: &mut Vec<T>, owned: usize, keep: &[bool]) {
    let mut w = 0;
    for i in 0..column.len() {
        if i >= owned || keep[i] {
            column[w] = column[i];
            w += 1;
        }
    }
    column.truncate(w);
}

impl Rows {
    /// A velocity rebase: every row with a body or a tier row behind it loses `dv`. A static row has no velocity to
    /// change: it is tied to the anchor.
    pub fn boost(&mut self, dv: Vector3) {
        for (v, &handle) in self.velocities.iter_mut().zip(&self.handles) {
            if handle != 0 {
                *v -= dv;
            }
        }
        for p in self.far_parts.iter_mut() {
            p.velocity -= dv;
        }
    }
}

impl Rows {
    /// Takes new positions for the same rows (M6-T06: the statics after a shift), every other column kept. False, with
    /// nothing changed, when the count differs.
    pub fn take_positions(&mut self, from: &[Vector3]) -> bool {
        if from.len() != self.positions.len() {
            return false;
        }
        self.positions.copy_from_slice(from);
        true
    }
}

impl Bolts {
    /// The interceptor pulses bolt `p` still takes (Q81), at least 1; a row with no entry (a test's) takes one.
    pub fn hits_left_of(&self, p: usize) -> u8 {
        self.hits_left.get(p).copied().unwrap_or(1).max(1)
    }

    /// Sets the pulses bolt `p` still takes (0: shot down).
    pub fn set_hits_left(&mut self, p: usize, n: u8) {
        if p >= self.hits_left.len() && p < self.ids.len() {
            self.hits_left.resize(self.ids.len(), 1);
        }
        if let Some(h) = self.hits_left.get_mut(p) {
            *h = n;
        }
    }

    /// The newest owned bolt (the one just added) takes `n` pulses to shoot down (its weapon's toughness).
    pub fn set_newest_owned_hits(&mut self, n: u8) {
        if self.owned > 0 {
            self.set_hits_left(self.owned - 1, n.max(1));
        }
    }

    /// A velocity rebase: every bolt loses `dv`. Its last step stays: that displacement was flown in the old frame.
    pub fn boost(&mut self, dv: Vector3) {
        for v in self.velocities.iter_mut() {
            *v -= dv;
        }
    }
}

#[cfg(test)]
mod tests;
