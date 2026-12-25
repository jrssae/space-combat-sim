// How the low-attention tier's rows are drawn (docs/architecture/performance/low-attention-tier.md, "Capitals"): every mesh of
// every far hull is an instance in a batch it shares with all others of that mesh, so no far ship has a node of its own.
// Engine-free: plain columns in, MultiMesh buffers out; the shell (tier_draw_rows.rs) takes the looks and hands the buffers over.
use godot::builtin::{Basis, Vector3};

use crate::rotors::{Pose, Rotors, compose, place};
use crate::tier::TierRows;
use crate::v3::{add, length, sub};

/// Floats an instance: a 3x4 transform, then four of custom data.
pub const STRIDE: usize = 16;
/// The batches after a far mesh's own that draw it part faded, from the faintest: a batch has one opacity for all it draws.
pub const FADE_STEPS: usize = 6;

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

/// A lighter stand-in for a piece, which fades in between `from_m` and `to_m` over whatever is drawn nearer. `middle` is what the
/// distance is measured to.
pub struct Level {
    pub middle: Vector3,
    pub from_m: f64,
    pub to_m: f64,
    pub parts: Vec<Part>,
}

/// One piece's change from its full meshes (`near`) to its far levels, the nearest first.
pub struct Swap {
    pub section: Option<usize>,
    pub near: Vec<Part>,
    pub levels: Vec<Level>,
}

/// What ships of one kind are drawn with.
#[derive(Default)]
pub struct Look {
    /// Its rotating sections: each one's place among the ship's turning pieces (`Rotors::of`).
    pub sections: Vec<usize>,
    pub swaps: Vec<Swap>,
    pub loose: Vec<Part>,
}

/// What one ship has of its own: its coloring, the poses its guns are held in, and its marks (its name's letters), each with the
/// swap that hides it, if one does.
#[derive(Default)]
pub struct Own {
    pub tint: f32,
    pub held: Vec<Pose>,
    pub marks: Vec<(Option<usize>, Part)>,
}

/// What the rows are drawn for: a camera at `eye` (the rows' frame) with `zoom` (its projection's height scale), which moves every
/// swap out `swap_scale` times, and what is added to each row's place.
pub struct View {
    pub eye: Vector3,
    pub zoom: f64,
    pub swap_scale: f64,
    pub offset: Vector3,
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

/// Writes every row that is drawn as a hull into `out`, its sections turned as `rotors` has them, as `view` sees it. Returns how
/// many rows it drew.
pub fn fill(t: &TierRows, rotors: &Rotors, looks: &[Look], view: &View, out: &mut Batches) -> usize {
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
        let pieces = rotors.of(t.body_ids[i]);
        turned.extend(look.sections.iter().map(|&k| pieces.get(k).map_or(hull, |r| r.drawn(&hull))));
        let ship = Ship { hull, turned: &turned, own, view };
        for (k, swap) in look.swaps.iter().enumerate() {
            // From the farthest level in, until one hides all that is nearer.
            let hidden = swap.levels.iter().rev().any(|level| {
                let middle = place(ship.frame(swap.section), level.middle);
                let alpha = far_alpha(distance(middle, view.eye), level.from_m * view.swap_scale, level.to_m * view.swap_scale);
                if alpha > 0.0 {
                    let step = if alpha < 1.0 { fade_batch(alpha) } else { 0 };
                    level.parts.iter().for_each(|p| ship.draw(p, step, out));
                }
                alpha >= 1.0
            });
            if !hidden {
                swap.near.iter().for_each(|p| ship.draw(p, 0, out));
                own.marks.iter().filter(|(of, _)| *of == Some(k)).for_each(|(_, p)| ship.draw(p, 0, out));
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
    view: &'a View,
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
        let end_m = if part.end_m < 0.0 { -part.end_m * self.view.zoom } else { part.end_m };
        if end_m > 0.0 && distance(place(&pose, part.middle), self.view.eye) >= end_m {
            return;
        }
        let custom = if part.tinted { [self.own.tint, 0.0, 0.0, 0.0] } else { part.custom };
        out.push(part.batch + step, &pose.0, add(pose.1, self.view.offset), part.reach, &custom);
    }
}

fn distance(a: Vector3, b: Vector3) -> f64 {
    f64::from(length(sub(a, b)))
}

#[cfg(test)]
mod tests;
