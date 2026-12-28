// The player's radar sphere (M4-T23, docs/architecture.md 17.21): `RadarModel.plot`'s maths over packed contacts, in the
// same steps and precision as the GDScript it replaced, so the HUD's thousand-contact frame at `battle` 1 000 costs a native
// pass instead of a GDScript loop. Engine-free: plain columns in, plain columns out; `radar_plot.rs` is its shell.
use godot::builtin::{Basis, Color, Vector2, Vector3};

use crate::relations::{FRIENDLY, HOSTILE};
use crate::v3::{length_squared, xform_inv};

/// `RadarModel`'s constants.
pub const MAX_RANGE_M: f64 = 25000.0;
pub const LINEAR_RANGE_M: f64 = 5000.0;
pub const LINEAR_RADIUS: f64 = 0.6;
pub const TILT_RAD: f64 = 0.35;
pub const PERSPECTIVE: f64 = 0.18;
const INDEX_BITS: i64 = 20;
const INDEX_MASK: i64 = (1 << INDEX_BITS) - 1;
const RANGE_KEYS: i64 = 1 << 42;
const RANGE_CAP_M: f64 = 4.0e9;

/// A contact's category, numbered as `TargetCategories.Category`: it alone picks the mark's colour.
pub const CATEGORY_ENEMY: u8 = 0;
pub const CATEGORY_ALLY: u8 = 1;
pub const CATEGORY_CIVILIAN: u8 = 2;
pub const CATEGORY_UNKNOWN: u8 = 3;
pub const CATEGORY_NAVIGATION: u8 = 4;
pub const CATEGORY_MILITARY: u8 = 5;
/// Entries a palette needs: one colour per category above.
pub const CATEGORIES: usize = 6;

/// What a contact is beside its faction (`Targetable.RadarMark`): a ship (0), a civilian hull, a navigation target or a station.
pub const MARK_SHIP: u8 = 0;
pub const MARK_CIVILIAN: u8 = 1;
pub const MARK_NAVIGATION: u8 = 2;
pub const MARK_STATION: u8 = 3;

/// A mark's shape (`RadarMarks`), in the order the painter draws them, so a station's rectangle lies under the ships and an
/// enemy's diamond on top.
pub const SHAPE_STATION: u8 = 0;
pub const SHAPE_CROSS: u8 = 1;
pub const SHAPE_PLUS: u8 = 2;
pub const SHAPE_TRIANGLE: u8 = 3;
pub const SHAPE_CIRCLE: u8 = 4;
pub const SHAPE_DIAMOND: u8 = 5;
/// How many shapes there are: one multimesh each for the plain marks and one for the hollow ones.
pub const SHAPES: usize = 6;
/// The largest a station's rectangle grows, as its half-width's share of the radar's radius: with Babylon 5 alongside, the
/// rectangle spans half the display's width at most, so the ships around it still read.
pub const STATION_CAP: f32 = 0.25;

/// Beside `crate::relations`' three: a neutral that is one of the peoples (`TargetCategories.RADAR_NEUTRAL_PEOPLE`), whose ships
/// that are no civilians are its military.
pub const RELATION_PEOPLE: u8 = 3;

/// The extent of a station whose hull is drawn by itself (`radar_outline`).
pub const BY_HULL: f64 = -1.0;

/// A contact's category, in the target menu's order of tests (`TargetCategories._category_for`): too far to identify is
/// unknown, then a navigation target, a hostile, a neutral people's military ship, a civilian hull or another neutral, and a
/// friend.
pub fn category(unknown: bool, mark: u8, relation: u8) -> u8 {
    if unknown {
        CATEGORY_UNKNOWN
    } else if mark == MARK_NAVIGATION {
        CATEGORY_NAVIGATION
    } else if relation == HOSTILE {
        CATEGORY_ENEMY
    } else if mark == MARK_SHIP && relation == RELATION_PEOPLE {
        CATEGORY_MILITARY
    } else if mark == MARK_CIVILIAN || relation != FRIENDLY {
        CATEGORY_CIVILIAN
    } else {
        CATEGORY_ALLY
    }
}

/// The shape of a contact of `category`: its category's, but an identified station is a rectangle whatever its relation.
pub fn shape(category: u8, mark: u8) -> u8 {
    match category {
        CATEGORY_UNKNOWN => SHAPE_CROSS,
        CATEGORY_NAVIGATION => SHAPE_PLUS,
        _ if mark == MARK_STATION => SHAPE_STATION,
        CATEGORY_ENEMY => SHAPE_DIAMOND,
        CATEGORY_CIVILIAN | CATEGORY_MILITARY => SHAPE_TRIANGLE,
        _ => SHAPE_CIRCLE,
    }
}

/// One frame's plot: the contacts drawn (as indices into the input, far to near, the selected one last) and, per drawn
/// contact, its point on the sphere, its range, whether it sits on the rim, and its point and stalk foot on a unit radar.
#[derive(Default)]
pub struct Plot {
    pub order: Vec<u32>,
    pub points: Vec<Vector3>,
    pub ranges: Vec<f64>,
    pub rims: Vec<u8>,
    /// 1 for a contact too far to identify (M5-T25): beyond the identification range with no transponder.
    pub unknown: Vec<u8>,
    /// Each drawn contact's category (`category`) and its mark's shape (`shape`).
    pub categories: Vec<u8>,
    pub shapes: Vec<u8>,
    /// Each drawn station's half-size on a unit radar (`extent_on_radar`): 0 for every other mark and on the rim.
    pub extents: Vec<f32>,
    pub units: Vec<(f32, f32)>,
    pub feet: Vec<(f32, f32)>,
    pub selected: i32,
    // Scratch kept between plots (code review, M5-T47): every contact's point and range, and the sort keys.
    scratch_points: Vec<Vector3>,
    scratch_ranges: Vec<f64>,
    scratch_keys: Vec<i64>,
}

impl Plot {
    // Empties the plot for the next frame, keeping every buffer's capacity.
    fn clear(&mut self) {
        self.order.clear();
        self.points.clear();
        self.ranges.clear();
        self.rims.clear();
        self.unknown.clear();
        self.categories.clear();
        self.shapes.clear();
        self.extents.clear();
        self.units.clear();
        self.feet.clear();
        self.selected = -1;
    }
}

/// The sphere radius (0..1) for a range: linear to `LINEAR_RADIUS` at 5 km, logarithmic to 1 at 25 km, clamped beyond.
pub fn radius_for_range(range_m: f64) -> f64 {
    if range_m <= 0.0 {
        return 0.0;
    }
    if range_m <= LINEAR_RANGE_M {
        return LINEAR_RADIUS * range_m / LINEAR_RANGE_M;
    }
    let t = libm::log(range_m.min(MAX_RANGE_M) / LINEAR_RANGE_M) / libm::log(MAX_RANGE_M / LINEAR_RANGE_M);
    LINEAR_RADIUS + (1.0 - LINEAR_RADIUS) * t
}

// `radius_for_range` mirrored through the centre, so a span that reaches behind the viewer keeps the display's slope.
fn signed_radius(range_m: f64) -> f64 {
    if range_m < 0.0 {
        -radius_for_range(-range_m)
    } else {
        radius_for_range(range_m)
    }
}

/// The half-size on a unit radar of a body `extent_m` in radius at `range_m`: half the span the display maps its near and far
/// sides to. True scale within the linear 5 km, smaller on the logarithmic scale beyond, so it never shrinks as the range
/// falls; 0 for a body with no extent.
pub fn extent_on_radar(range_m: f64, extent_m: f64) -> f64 {
    if extent_m <= 0.0 {
        return 0.0;
    }
    0.5 * (signed_radius(range_m + extent_m) - signed_radius(range_m - extent_m))
}

/// The scale of a mark whose body spans `extent_unit` of a unit radar (`extent_on_radar`), on a radar of `radius_px`, for a
/// mark mesh `half_width` wide at scale 1: the body's real size on the display, never below `dot_radius` (every mark's size)
/// nor past `STATION_CAP` of the radius. One whose hull is drawn (`BY_HULL`) marks only the nearest point: no wider than a ship's.
pub fn mark_scale(extent_unit: f32, radius_px: f32, dot_radius: f32, half_width: f32) -> f32 {
    if extent_unit < 0.0 && half_width > 0.0 {
        return dot_radius / half_width;
    }
    if extent_unit <= 0.0 || half_width <= 0.0 {
        return dot_radius;
    }
    let grown = extent_unit * radius_px / half_width;
    grown.min(STATION_CAP * radius_px / half_width).max(dot_radius)
}

/// `RadarModel.to_screen` on a unit radar at the origin.
pub fn to_unit(point: Vector3) -> (f32, f32) {
    let (x, y, z) = (f64::from(point.x), f64::from(point.y), f64::from(point.z));
    let up = y * libm::cos(TILT_RAD) + z * libm::sin(TILT_RAD);
    let depth = z * libm::cos(TILT_RAD) - y * libm::sin(TILT_RAD);
    let scale = 1.0 + PERSPECTIVE * depth;
    ((x * scale) as f32, (-up * scale) as f32)
}

// `TargetingSystem.range_between`: 64-bit.
fn range_between(from: Vector3, to: Vector3) -> f64 {
    let dx = f64::from(to.x) - f64::from(from.x);
    let dy = f64::from(to.y) - f64::from(from.y);
    let dz = f64::from(to.z) - f64::from(from.z);
    (dx * dx + dy * dy + dz * dz).sqrt()
}

/// The columns of the contacts a plot reads: ids, World positions, broadcast reach, each one's faction as an index into
/// `faction_relations` (how the viewer regards that faction, `RELATION_*`), its mark (`MARK_*`) and its extent (a station's
/// bounding radius, m; 0 for none).
pub struct Contacts<'a> {
    pub ids: &'a [i64],
    pub positions: &'a [Vector3],
    pub reach: &'a [f64],
    pub faction_ix: &'a [i32],
    pub marks: &'a [u8],
    pub extents: &'a [f64],
    pub faction_relations: &'a [u8],
}

impl Contacts<'_> {
    // Every column as long as the ids, and every faction index inside the relations.
    fn lined_up(&self) -> bool {
        let n = self.ids.len();
        let factions = self.faction_relations.len() as i32;
        self.positions.len() == n
            && self.reach.len() == n
            && self.faction_ix.len() == n
            && self.marks.len() == n
            && self.extents.len() == n
            && self.faction_ix.iter().all(|&k| (0..factions).contains(&k))
    }
}

/// `RadarModel.plot` without the colours: every contact within `MAX_RANGE_M` of a ship at `own_position` with attitude
/// `own_basis`, or within its own reach (then on the rim), with its category, shape and a station's extent. A contact beyond `ident_range_m`
/// that does not broadcast is flagged unknown, except `known_id` (a selection the pilot has already identified). Returns
/// false, with an empty plot, when the contact columns differ in length or a faction index is outside the relations (code
/// review, M5-T47: a short column must not silently drop contacts).
#[allow(clippy::too_many_arguments)]
pub fn plot(
    contacts: &Contacts,
    own_position: Vector3,
    own_basis: &Basis,
    selected_id: i64,
    ident_range_m: f64,
    known_id: i64,
    out: &mut Plot,
) -> bool {
    out.clear();
    if !contacts.lined_up() {
        return false;
    }
    let (ids, positions, reach) = (contacts.ids, contacts.positions, contacts.reach);
    let n = ids.len();
    let mut points = std::mem::take(&mut out.scratch_points);
    let mut ranges = std::mem::take(&mut out.scratch_ranges);
    let mut keys = std::mem::take(&mut out.scratch_keys);
    points.clear();
    points.resize(n, Vector3::ZERO);
    ranges.clear();
    ranges.resize(n, 0.0);
    keys.clear();
    let mut selected_at: i64 = -1;
    for i in 0..n {
        let at = positions[i];
        let range_m = range_between(own_position, at);
        if range_m > MAX_RANGE_M && range_m > reach[i] {
            continue;
        }
        let rel = Vector3::new(
            at.x - own_position.x,
            at.y - own_position.y,
            at.z - own_position.z,
        );
        let body = xform_inv(own_basis, rel);
        let d = Vector3::new(body.x, -body.z, body.y);
        let d = if f64::from(length_squared(d)) > 1e-12 {
            let l = length_squared(d).sqrt();
            Vector3::new(d.x / l, d.y / l, d.z / l)
        } else {
            Vector3::ZERO
        };
        let radius = if range_m >= MAX_RANGE_M {
            1.0
        } else {
            radius_for_range(range_m)
        } as f32;
        points[i] = Vector3::new(d.x * radius, d.y * radius, d.z * radius);
        ranges[i] = range_m;
        if ids[i] == selected_id {
            selected_at = i as i64;
            continue;
        }
        // Farthest first: the key grows as the range shrinks; equal millimetres keep the contacts' order.
        let mm = (range_m.min(RANGE_CAP_M) * 1000.0) as i64;
        keys.push(((RANGE_KEYS - mm) << INDEX_BITS) | i as i64);
    }
    keys.sort_unstable();
    if selected_at >= 0 {
        keys.push(selected_at);
    }
    for &key in &keys {
        let i = (key & INDEX_MASK) as usize;
        let point = points[i];
        out.order.push(i as u32);
        out.points.push(point);
        out.ranges.push(ranges[i]);
        out.rims.push(u8::from(ranges[i] > MAX_RANGE_M));
        let unknown = ranges[i] > ident_range_m && reach[i] <= 0.0 && ids[i] != known_id;
        out.unknown.push(u8::from(unknown));
        let relation = contacts.faction_relations[contacts.faction_ix[i] as usize];
        let category = category(unknown, contacts.marks[i], relation);
        out.categories.push(category);
        let shape = shape(category, contacts.marks[i]);
        out.shapes.push(shape);
        // A station's rectangle grows with its real size on the display; on the rim it stays a mark.
        let extent = if shape == SHAPE_STATION && ranges[i] <= MAX_RANGE_M {
            if contacts.extents[i] < 0.0 { BY_HULL as f32 } else { extent_on_radar(ranges[i], contacts.extents[i]) as f32 }
        } else {
            0.0
        };
        out.extents.push(extent);
        out.units.push(to_unit(point));
        out.feet.push(to_unit(Vector3::new(point.x, point.y, 0.0)));
    }
    if selected_at >= 0 {
        out.selected = out.order.len() as i32 - 1;
    }
    out.scratch_points = points;
    out.scratch_ranges = ranges;
    out.scratch_keys = keys;
    true
}

/// Floats per instance of a 2D multimesh with colours: a 2x3 transform padded to 8, then the colour.
pub const DOT_STRIDE: usize = 12;

/// Instances in the mark multimeshes for one frame's plot: plain and hollow ones by shape, and the backings.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct DotCounts {
    pub plain: [usize; SHAPES],
    pub rim: [usize; SHAPES],
    pub backing: usize,
}

/// How many marks of each kind a plot of `shapes` and `rims` draws: a backing under every contact (when asked), and one
/// plain or hollow mark of its shape for every contact but the selected one, which the painter draws itself. A shape past
/// the last is not drawn.
pub fn dot_counts(shapes: &[u8], rims: &[u8], selected: i32, backings: bool) -> DotCounts {
    let n = shapes.len().min(rims.len());
    let mut out = DotCounts {
        backing: if backings { n } else { 0 },
        ..DotCounts::default()
    };
    for i in 0..n {
        let s = shapes[i] as usize;
        if i as i32 == selected || s >= SHAPES {
            continue;
        }
        if rims[i] == 1 {
            out.rim[s] += 1;
        } else {
            out.plain[s] += 1;
        }
    }
    out
}

/// The multimesh size for `count` dots when it holds `held` now: unchanged while it is big enough, else doubled or the count
/// (it grows rarely and never shrinks); nothing to hold for no dots.
pub fn grown_capacity(held: usize, count: usize) -> usize {
    if count == 0 {
        0
    } else if count <= held {
        held
    } else {
        count.max(held * 2)
    }
}

// One instance: a uniform scale of `radius` at `p`, in `colour`.
fn put_dot(out: &mut [f32], p: Vector2, radius: f32, colour: Color) {
    out[..DOT_STRIDE].copy_from_slice(&[
        radius, 0.0, 0.0, p.x, 0.0, radius, 0.0, p.y, colour.r, colour.g, colour.b, colour.a,
    ]);
}

/// Where `fill_dots` writes: the plain and hollow marks by shape and the backings, each `DOT_STRIDE` floats per instance,
/// sized by `dot_counts` or larger (the tail stays as it was).
pub struct DotBuffers<'a> {
    pub plain: Vec<&'a mut [f32]>,
    pub rim: Vec<&'a mut [f32]>,
    pub backing: &'a mut [f32],
}

/// The multimesh buffers of a plot's marks on a screen radar of `radius_px` at `centre`, as the painter draws them: every
/// contact's dark backing (when its buffer is sized), the plain marks in their colours and the hollow rim ones, each in its
/// shape's buffer, without the selected contact. `sizes` is the backing's radius, every mark's and a station mesh's
/// half-width; a station with an extent (`Plot::extents`, missing for none) takes `mark_scale`.
#[allow(clippy::too_many_arguments)]
pub fn fill_dots(
    units: &[Vector2],
    colours: &[Color],
    shapes: &[u8],
    rims: &[u8],
    extents: &[f32],
    selected: i32,
    centre: Vector2,
    radius_px: f32,
    sizes: (f32, f32, f32),
    backing_colour: Color,
    out: &mut DotBuffers,
) {
    let (backing_radius, radius, station_half_width) = sizes;
    let mut plain_at = [0_usize; SHAPES];
    let mut rim_at = [0_usize; SHAPES];
    let mut backing_at = 0;
    let n = units.len().min(colours.len()).min(shapes.len()).min(rims.len());
    for i in 0..n {
        let u = units[i];
        let p = Vector2::new(u.x * radius_px + centre.x, u.y * radius_px + centre.y);
        if backing_at + DOT_STRIDE <= out.backing.len() {
            put_dot(&mut out.backing[backing_at..], p, backing_radius, backing_colour);
            backing_at += DOT_STRIDE;
        }
        let s = shapes[i] as usize;
        if i as i32 == selected || s >= SHAPES {
            continue;
        }
        let (buffers, at) = if rims[i] == 1 {
            (&mut out.rim, &mut rim_at)
        } else {
            (&mut out.plain, &mut plain_at)
        };
        let from = at[s];
        if let Some(buffer) = buffers.get_mut(s).filter(|b| from + DOT_STRIDE <= b.len()) {
            let extent = extents.get(i).copied().unwrap_or(0.0);
            let scale = mark_scale(extent, radius_px, radius, station_half_width);
            put_dot(&mut buffer[from..], p, scale, colours[i]);
            at[s] += DOT_STRIDE;
        }
    }
}

#[cfg(test)]
mod tests;
