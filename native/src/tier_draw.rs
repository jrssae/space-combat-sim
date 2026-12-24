// How the low-attention tier's rows are drawn (docs/architecture/performance/low-attention-tier.md, "Capitals"): every mesh of
// every far hull is an instance in a batch it shares with all others of that mesh, so no far ship has a node of its own.
// Engine-free: plain columns in, MultiMesh buffers out; the shell (tier_draw_rows.rs) takes the looks and hands the buffers over.
use godot::builtin::{Basis, Vector3};

use crate::tier::{TierRows, rotate_basis};
use crate::v3::{add, length, scale, sub, xform};

/// Floats an instance: a 3x4 transform, then four of custom data.
pub const STRIDE: usize = 16;
/// The batches after a far mesh's own that draw it part faded, from the faintest: a batch has one opacity for all it draws.
pub const FADE_STEPS: usize = 6;

/// A part's place: a basis and an origin in the frame it hangs in.
pub type Pose = (Basis, Vector3);

/// One mesh of a look, or of one ship alone.
#[derive(Clone)]
pub struct Part {
    pub batch: usize,
    /// The look's section it turns with, and the ship's held pose it stands on (a gun as it was last aimed).
    pub section: Option<usize>,
    pub held: Option<usize>,
    pub at: Pose,
    /// The middle of the mesh's box, which its range is measured to, and how far the mesh reaches from its origin, m.
    pub middle: Vector3,
    pub reach: f32,
    /// Where it stops drawing, m; 0 for never. Below zero it is for a view of no zoom, and the view's zoom lengthens it.
    pub end_m: f64,
    pub custom: [f32; 4],
    /// Whether it takes the ship's own coloring (`Own::tint`) as its custom data.
    pub tinted: bool,
}

/// A rotating section: its place among the ship's turns, its pivot on the hull, its unit axis and its spin, rad/s.
pub struct Section {
    pub rotor: usize,
    pub pivot: Vector3,
    pub axis: Vector3,
    pub spin: f64,
}

/// One piece's change from its full meshes (`near`) to its far mesh, which fades in between `from_m` and `to_m` over them.
pub struct Swap {
    pub section: Option<usize>,
    pub middle: Vector3,
    pub from_m: f64,
    pub to_m: f64,
    pub near: Vec<Part>,
    pub far: Vec<Part>,
}

/// What ships of one kind are drawn with.
#[derive(Default)]
pub struct Look {
    pub sections: Vec<Section>,
    pub swaps: Vec<Swap>,
    pub loose: Vec<Part>,
}

/// What one ship has of its own: its coloring, its sections' turns when it came into the tier, the poses its guns are held in,
/// and its marks (its name's letters), each with the swap that hides it, if one does.
#[derive(Default)]
pub struct Own {
    pub tint: f32,
    pub turns: Vec<f64>,
    pub held: Vec<Pose>,
    pub marks: Vec<(Option<usize>, Part)>,
}

/// The instances of every batch, and the box round each batch's.
#[derive(Default)]
pub struct Batches {
    pub data: Vec<Vec<f32>>,
    pub boxes: Vec<(Vector3, Vector3)>,
}

impl Batches {
    fn clear(&mut self) {
        self.data.iter_mut().for_each(Vec::clear);
    }

    fn push(&mut self, batch: usize, basis: &Basis, p: Vector3, reach: f32, custom: &[f32; 4]) {
        if self.data.len() <= batch {
            self.data.resize_with(batch + 1, Vec::new);
            self.boxes.resize(batch + 1, (Vector3::ZERO, Vector3::ZERO));
        }
        let (lo, hi) = (
            Vector3::new(p.x - reach, p.y - reach, p.z - reach),
            Vector3::new(p.x + reach, p.y + reach, p.z + reach),
        );
        let out = &mut self.data[batch];
        let held = &mut self.boxes[batch];
        *held = if out.is_empty() {
            (lo, hi)
        } else {
            (
                Vector3::new(least(held.0.x, lo.x), least(held.0.y, lo.y), least(held.0.z, lo.z)),
                Vector3::new(most(held.1.x, hi.x), most(held.1.y, hi.y), most(held.1.z, hi.z)),
            )
        };
        let r = &basis.rows;
        out.extend_from_slice(&[
            r[0].x, r[0].y, r[0].z, p.x, r[1].x, r[1].y, r[1].z, p.y, r[2].x, r[2].y, r[2].z, p.z,
            custom[0], custom[1], custom[2], custom[3],
        ]);
    }
}

// One comparison each, where `f32::min` and `max` also look for a NaN: they run six times an instance.
fn least(a: f32, b: f32) -> f32 {
    if b < a { b } else { a }
}

fn most(a: f32, b: f32) -> f32 {
    if b > a { b } else { a }
}

/// How opaque a far mesh is at `d` metres: Godot's smoothstep over its fade.
pub fn far_alpha(d: f64, from_m: f64, to_m: f64) -> f64 {
    if d >= to_m {
        return 1.0;
    }
    if d <= from_m {
        return 0.0;
    }
    let x = (d - from_m) / (to_m - from_m);
    x * x * (3.0 - 2.0 * x)
}

/// The batch after a far mesh's own that draws it at `alpha`, part faded: the first is the faintest.
pub fn fade_batch(alpha: f64) -> usize {
    1 + ((alpha * FADE_STEPS as f64) as usize).min(FADE_STEPS - 1)
}

/// Writes every row that is drawn as a hull into `out` for a camera at `eye` (the rows' frame) with `zoom` (its projection's height
/// scale), at its pose plus `offset`.
/// Returns how many rows it drew.
pub fn fill(t: &TierRows, looks: &[Look], eye: Vector3, zoom: f64, offset: Vector3, out: &mut Batches) -> usize {
    out.clear();
    let mut shown = 0;
    let mut turned: Vec<Pose> = Vec::new();
    for i in 0..t.len() {
        if t.proxy[i] < 0 || t.dotted[i] {
            continue;
        }
        let Some(look) = looks.get(t.proxy[i] as usize) else {
            continue;
        };
        shown += 1;
        let own = &t.own[i];
        let hull: Pose = (t.bases[i], t.positions[i]);
        turned.clear();
        turned.extend(look.sections.iter().map(|s| section_pose(&hull, s, own, t.turned_s[i])));
        let ship = Ship { hull, turned: &turned, own, eye, zoom, offset };
        for (k, swap) in look.swaps.iter().enumerate() {
            let middle = place(ship.frame(swap.section), swap.middle);
            let alpha = far_alpha(distance(middle, eye), swap.from_m, swap.to_m);
            if alpha < 1.0 {
                swap.near.iter().for_each(|p| ship.draw(p, 0, out));
                own.marks.iter().filter(|(of, _)| *of == Some(k)).for_each(|(_, p)| ship.draw(p, 0, out));
            }
            if alpha > 0.0 {
                let step = if alpha < 1.0 { fade_batch(alpha) } else { 0 };
                swap.far.iter().for_each(|p| ship.draw(p, step, out));
            }
        }
        look.loose.iter().for_each(|p| ship.draw(p, 0, out));
        own.marks.iter().filter(|(of, _)| of.is_none()).for_each(|(_, p)| ship.draw(p, 0, out));
    }
    shown
}

// One row as its parts are placed.
struct Ship<'a> {
    hull: Pose,
    turned: &'a [Pose],
    own: &'a Own,
    eye: Vector3,
    zoom: f64,
    offset: Vector3,
}

impl Ship<'_> {
    fn frame(&self, section: Option<usize>) -> &Pose {
        section.and_then(|s| self.turned.get(s)).unwrap_or(&self.hull)
    }

    // `part` in its batch, or in the `step`th after it.
    fn draw(&self, part: &Part, step: usize, out: &mut Batches) {
        let mut pose = *self.frame(part.section);
        if let Some(k) = part.held {
            let Some(held) = self.own.held.get(k) else {
                return; // a gun this ship has not got
            };
            pose = compose(&pose, held);
        }
        if part.at != (Basis::IDENTITY, Vector3::ZERO) {
            pose = compose(&pose, &part.at);
        }
        let end_m = if part.end_m < 0.0 { -part.end_m * self.zoom } else { part.end_m };
        if end_m > 0.0 && distance(place(&pose, part.middle), self.eye) >= end_m {
            return;
        }
        let custom = if part.tinted { [self.own.tint, 0.0, 0.0, 0.0] } else { part.custom };
        out.push(part.batch + step, &pose.0, add(pose.1, self.offset), part.reach, &custom);
    }
}

// The rotating section `s` on a hull at `hull`, `seconds` after the ship came into the tier.
fn section_pose(hull: &Pose, s: &Section, own: &Own, seconds: f64) -> Pose {
    let start = own.turns.get(s.rotor).copied().unwrap_or(0.0);
    let turn = (start + s.spin * seconds).rem_euclid(std::f64::consts::TAU);
    // About its axis as the hull holds it: a turn of `turn` in one step.
    let basis = rotate_basis(&hull.0, scale(xform(&hull.0, s.axis), turn as f32), 1.0);
    (basis, place(hull, s.pivot))
}

fn place(pose: &Pose, at: Vector3) -> Vector3 {
    add(pose.1, xform(&pose.0, at))
}

fn compose(a: &Pose, b: &Pose) -> Pose {
    let r = &b.0.rows;
    let row = |k: usize| {
        let f = a.0.rows[k];
        add(add(scale(r[0], f.x), scale(r[1], f.y)), scale(r[2], f.z))
    };
    (Basis { rows: [row(0), row(1), row(2)] }, place(a, b.1))
}

fn distance(a: Vector3, b: Vector3) -> f64 {
    f64::from(length(sub(a, b)))
}

#[cfg(test)]
mod tests;
