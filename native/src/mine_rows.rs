// The core's shell around the mines (M10-T15, Q20, D12.9): one `ScsMineRows` for each minefield, holding its mines as rows with
// no node, stepped once a tick from `SimCore.step_now` after the capital guns and before
// the bolts move. GDScript lays the placed mines, draws them and answers what the step names; the mines
// set off wait here for the field's landing, which the native blast batch runs with their blasts (M10-T76, `blast_batch.rs`).
// The core decides who goes off and which mines the battle's layers lay. The maths is `mine_kernels` and `mine_layers`, engine-free.
// gdext's `init` derive writes `base: base`, which clippy flags on the struct's `base` field.
#![allow(clippy::redundant_field_names)]
use godot::prelude::*;

use crate::mine_kernels::{self as mk, KINDS, Mines, SPEC_LEN, Spec, StepOut, World};
use crate::mine_layers::{self as ml, Lay, Layer};
use crate::on_trigger::OnTrigger;
use crate::sim_core::ScsSimCore;

/// A layer takes `LAYER_LEN` numbers: nearest and farthest target (m), cycle (s), mines a drop, most in play, cone half angle
/// (deg), the speed a dropped mine leaves at (m/s), how far in front of the mount it appears (m) and how long before a warship passes it
/// may be dropped (s).
const LAYER_LEN: usize = 9;

/// One field's mines, its layers and the step's scratch.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct ScsMineRows {
    base: Base<RefCounted>,
    core: Option<Gd<ScsSimCore>>,
    mines: Mines,
    specs: Option<[Spec; KINDS]>,
    out: StepOut,
    layers: Vec<Layer>,
    lays: Vec<Lay>,
    owner_rows: Vec<i32>,
    detonations: i64,
    last_us: f64,
    picture: Vec<f32>,
    // The mines set off and waiting for the field's next landing (M10-T76): in the order they were set off, with why, and
    // which slots are among them; a blast landed in that loop adds more, so it runs the chain out.
    queued: Vec<bool>,
    going: Vec<(u32, u8)>,
    going_at: usize,
}

impl ScsMineRows {
    fn specs_or_none(&self) -> [Spec; KINDS] {
        self.specs.unwrap_or([Spec::NONE; KINDS])
    }

    /// The mines in play a blast of `radius_m` at `centre` reaches, the field's node at `origin` (ascending slots).
    pub(crate) fn reached(&self, origin: Vector3, centre: Vector3, radius_m: f64, out: &mut Vec<u32>) {
        mk::in_blast(&self.mines, &self.specs_or_none(), origin, centre, radius_m, out);
    }

    /// Mine `slot` goes off in the field's next landing, for `cause`; false when it is out of range or already set off.
    pub(crate) fn queue_slot(&mut self, slot: i64, cause: u8) -> bool {
        match usize::try_from(slot).ok().filter(|&i| i < self.queued.len() && !self.queued[i]) {
            Some(i) => {
                self.queued[i] = true;
                self.going.push((i as u32, cause));
                true
            }
            None => false,
        }
    }

    /// How many mines wait for the field's next landing.
    pub(crate) fn waiting(&self) -> usize {
        self.going.len() - self.going_at
    }

    /// The next mine of the landing in progress and why it goes off; None when the chain has run out (the list is emptied).
    pub(crate) fn next_going(&mut self) -> Option<(usize, u8)> {
        if self.going_at >= self.going.len() {
            self.going.clear();
            self.going_at = 0;
            return None;
        }
        let (slot, cause) = self.going[self.going_at];
        self.going_at += 1;
        let i = slot as usize;
        self.queued[i] = false;
        Some((i, cause))
    }

    /// Mine `slot` goes off now: its kind, faction index, owner, offset from the node and blast scale, or None when it was not in play.
    pub(crate) fn go_off(&mut self, slot: usize) -> Option<(u8, u32, i64, Vector3, f64)> {
        let m = &self.mines;
        if slot >= m.len() || !m.alive[slot] {
            return None;
        }
        let info = (m.kind[slot], m.faction_ix[slot], m.owner[slot], m.local[slot], m.blast_scale[slot]);
        self.detonate(slot as i64).then_some(info)
    }
}

#[godot_api]
impl ScsMineRows {
    /// The library's version, so a stale build is easy to spot.
    #[func]
    fn version() -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Reads the core's rows from now on.
    #[func]
    fn attach_core(&mut self, core: Gd<ScsSimCore>) -> bool {
        self.core = Some(core);
        true
    }

    /// Kind `kind`'s numbers (`mine_kernels::SPEC_LEN` of them: trigger, body, arm, fuse, capitals only, blast radius, radar
    /// range, how far its layer must be). False for a kind or numbers it refuses.
    #[func]
    fn set_spec(&mut self, kind: i64, numbers: PackedFloat64Array) -> bool {
        let Some(spec) = Spec::from_slice(numbers.as_slice()) else {
            godot_error!("ScsMineRows.set_spec: want {SPEC_LEN} finite numbers, got {}", numbers.len());
            return false;
        };
        let Some(k) = usize::try_from(kind).ok().filter(|&k| k < KINDS) else {
            return false;
        };
        let mut all = self.specs_or_none();
        all[k] = spec;
        self.specs = Some(all);
        true
    }

    /// Makes room for `slots` mines (the field's draw has that many instances).
    #[func]
    fn reserve(&mut self, slots: i64) {
        let n = usize::try_from(slots).unwrap_or(0);
        self.mines.reserve_slots(n);
        self.queued.resize(n, false);
    }

    /// Mine `slot` goes off at the field's next landing (M10-T76), for `cause` (`mine_kernels::CAUSE_*`); false when it is out
    /// of range or already set off.
    #[func]
    fn queue(&mut self, slot: i64, cause: i64) -> bool {
        self.queue_slot(slot, cause as u8)
    }

    /// Whether mine `slot` waits to go off at the next landing.
    #[func]
    fn is_queued(&self, slot: i64) -> bool {
        usize::try_from(slot).ok().and_then(|i| self.queued.get(i)).copied().unwrap_or(false)
    }

    /// Mine `slot` no longer counts as set off (it left play another way); a place it holds in the list is skipped.
    #[func]
    fn unqueue(&mut self, slot: i64) {
        if let Some(q) = usize::try_from(slot).ok().and_then(|i| self.queued.get_mut(i)) {
            *q = false;
        }
    }

    /// Lays a mine of `kind` (0 proximity, 1 energy) and `faction`'s at `local` (an offset from the field's node),
    /// drifting at `vel` (against the anchor's rest), `armed` or not, at sim time `now_s`; `slot` -1 takes the first free one.
    /// Returns its slot, or -1 when the table is full.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn lay(&mut self, slot: i64, kind: i64, faction: StringName, local: Vector3, vel: Vector3, armed: bool, now_s: f64, owner: i64) -> i64 {
        let Some(core) = self.core.as_mut() else {
            return -1;
        };
        let faction_ix = core.bind_mut().faction_index(faction);
        let specs = self.specs.unwrap_or([Spec::NONE; KINDS]);
        let k = usize::try_from(kind).unwrap_or(0).min(KINDS - 1);
        let at = usize::try_from(slot).ok();
        let state = if armed { mk::ARMED } else { mk::DORMANT };
        self.mines
            .lay(at, k as u8, faction_ix, local, vel, state, now_s, &specs[k], owner)
            .map_or(-1, |s| s as i64)
    }

    /// Mine `slot` goes off (or is taken out): true when it was in play.
    #[func]
    fn detonate(&mut self, slot: i64) -> bool {
        let Ok(i) = usize::try_from(slot) else {
            return false;
        };
        if !self.mines.retire(i) {
            return false;
        }
        self.detonations += 1;
        true
    }

    /// Mine `slot` belongs to `faction`'s side from now on (a bench's own sides go when its run ends). False for a free slot.
    #[func]
    fn set_faction(&mut self, slot: i64, faction: StringName) -> bool {
        let Some(core) = self.core.as_mut() else {
            return false;
        };
        let ix = core.bind_mut().faction_index(faction);
        match usize::try_from(slot).ok().filter(|&i| i < self.mines.len() && self.mines.alive[i]) {
            Some(i) => {
                self.mines.faction_ix[i] = ix;
                true
            }
            None => false,
        }
    }

    /// Whether mine `slot` is in play.
    #[func]
    fn is_alive(&self, slot: i64) -> bool {
        usize::try_from(slot).ok().and_then(|i| self.mines.alive.get(i)).copied().unwrap_or(false)
    }

    /// How many mines are in play.
    #[func]
    fn alive_count(&self) -> i64 {
        self.mines.in_play() as i64
    }

    /// Mine `slot`'s `[kind, faction index, state, owner body, offset from the node, velocity, whether it is fixed, whether it is
    /// live, whether it was made safe]`, or an empty array for a free slot.
    #[func]
    fn info(&self, slot: i64) -> VarArray {
        let mut out = VarArray::new();
        let m = &self.mines;
        let Some(i) = usize::try_from(slot).ok().filter(|&i| i < m.len() && m.alive[i]) else {
            return out;
        };
        out.push(&i64::from(m.kind[i]).to_variant());
        out.push(&i64::from(m.faction_ix[i]).to_variant());
        out.push(&i64::from(m.state[i]).to_variant());
        out.push(&m.owner[i].to_variant());
        out.push(&m.local[i].to_variant());
        out.push(&m.vel[i].to_variant());
        out.push(&m.fixed[i].to_variant());
        out.push(&m.is_live(i).to_variant());
        out.push(&m.safe[i].to_variant());
        out
    }

    /// Mine `slot`'s offset from the node, in play or where it was when it left play.
    #[func]
    fn place(&self, slot: i64) -> Vector3 {
        usize::try_from(slot).ok().and_then(|i| self.mines.local.get(i)).copied().unwrap_or(Vector3::ZERO)
    }

    /// `place` of every slot.
    #[func]
    fn places(&self) -> PackedVector3Array {
        PackedVector3Array::from(self.mines.local.as_slice())
    }

    /// Mine `slot`'s velocity against the anchor's rest, in play or when it left play.
    #[func]
    fn velocity(&self, slot: i64) -> Vector3 {
        usize::try_from(slot).ok().and_then(|i| self.mines.vel.get(i)).copied().unwrap_or(Vector3::ZERO)
    }

    /// Whether mine `slot` is in play and lies still, not drifting.
    #[func]
    fn is_still(&self, slot: i64) -> bool {
        usize::try_from(slot).ok().and_then(|i| self.mines.fixed.get(i)).copied().unwrap_or(false)
    }

    /// The pictures to give the draws now, as `[kind, its MultiMesh buffer, ...]`: only the kinds with a mine moving, or one that
    /// came or went since the last call. `fraction` is how far the frame is from the last tick to this one, `tick_s` apart.
    #[func]
    fn pictures(&mut self, tick_s: f64, fraction: f64) -> VarArray {
        let mut out = VarArray::new();
        for kind in 0..KINDS as u8 {
            if self.mines.picture(kind, tick_s, fraction, &mut self.picture) {
                out.push(&i64::from(kind).to_variant());
                out.push(&PackedFloat32Array::from(self.picture.as_slice()).to_variant());
            }
        }
        out
    }

    /// One tick at tick `tick`, sim time `now_s`, the field's node at `origin`: `[the mines that go off (slots), why each
    /// (`mine_kernels::CAUSE_*`, bytes), the slots the layers laid this tick, the kind of each, the slots gone without a blast (out
    /// of play before any was laid, so one may be laid again)]`. A mine that goes off stays in play until the caller `detonate`s
    /// it (a blast may set off more first).
    #[func]
    fn step(&mut self, tick: i64, now_s: f64, delta: f64, origin: Vector3) -> VarArray {
        let started = std::time::Instant::now();
        let mut out = VarArray::new();
        let Some(core) = self.core.clone() else {
            return out;
        };
        let specs = self.specs_or_none();
        let live = delta.is_finite() && delta > 0.0;
        let mut dropped = Dropped::default();
        if !self.mines.is_empty() || !self.layers.is_empty() {
            let guard = core.bind();
            let world = World {
                rows: &guard.rows,
                hull_rows: &guard.sweep_rows,
                relations: &guard.relations,
                origin,
                frame_velocity: guard.frame_velocity(),
                tick,
                now_s,
                delta,
            };
            if live {
                mk::clear_of_layers(&mut self.mines, &specs, world.rows, origin, |body| guard.row_of_id(body));
                mk::step(&mut self.mines, &specs, &world, &mut self.out);
            } else {
                self.out.clear();
            }
            self.lays.clear();
            if !self.layers.is_empty() && live {
                self.owner_rows.clear();
                self.owner_rows.extend(self.layers.iter().map(|l| guard.row_for_kernel(l.owner) as i32));
                let view = ml::View {
                    rows: &guard.rows,
                    hull_rows: &guard.sweep_rows,
                    owner_rows: &self.owner_rows,
                    relations: &guard.relations,
                    frame_velocity: world.frame_velocity,
                    now_s,
                };
                ml::decide(&mut self.layers, &self.mines, &specs, &view, &mut self.lays);
            }
        } else {
            self.out.clear();
        }
        self.lay_dropped(&core, &specs, origin, now_s, &mut dropped);
        let dets: Vec<i32> = self.out.dets.iter().map(|d| d.0 as i32).collect();
        let causes: Vec<u8> = self.out.dets.iter().map(|d| d.1).collect();
        out.push(&PackedInt32Array::from(dets.as_slice()).to_variant());
        out.push(&PackedByteArray::from(causes.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(dropped.laid.as_slice()).to_variant());
        out.push(&PackedByteArray::from(dropped.laid_kinds.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(dropped.faded.as_slice()).to_variant());
        self.last_us = started.elapsed().as_secs_f64() * 1e6;
        out
    }

    /// The mines in play whose body a blast of `radius_m` at World point `centre` reaches (the field's node at `origin`),
    /// ascending.
    #[func]
    fn in_blast(&self, origin: Vector3, centre: Vector3, radius_m: f64) -> PackedInt32Array {
        let mut found: Vec<u32> = Vec::new();
        mk::in_blast(&self.mines, &self.specs_or_none(), origin, centre, radius_m, &mut found);
        let ids: Vec<i32> = found.iter().map(|&s| s as i32).collect();
        PackedInt32Array::from(ids.as_slice())
    }

    /// What a viewer of `faction` at `from` sees of the field on its radar within `range_m` (the field's node at `origin`):
    /// `[slots, their places in the World, each one's faction index]`. A mine hostile to it shows only within its kind's radar
    /// range, its own and its friends' always.
    #[func]
    fn radar(&self, origin: Vector3, from: Vector3, faction: StringName, range_m: f64) -> VarArray {
        let mut out = VarArray::new();
        let Some(core) = self.core.as_ref() else {
            return out;
        };
        let guard = core.bind();
        let viewer = guard.factions.iter().position(|f| *f == faction).map_or(u32::MAX, |k| k as u32);
        let world = World {
            rows: &guard.rows,
            hull_rows: &guard.sweep_rows,
            relations: &guard.relations,
            origin,
            frame_velocity: guard.frame_velocity(),
            tick: 0,
            now_s: 0.0,
            delta: 0.0,
        };
        let mut found: Vec<u32> = Vec::new();
        mk::radar(&self.mines, &self.specs_or_none(), &world, from, viewer, range_m, &mut found);
        let slots: Vec<i32> = found.iter().map(|&s| s as i32).collect();
        let places: Vec<Vector3> = found.iter().map(|&s| crate::v3::add(origin, self.mines.local[s as usize])).collect();
        let sides: Vec<i32> = found.iter().map(|&s| self.mines.faction_ix[s as usize] as i32).collect();
        out.push(&PackedInt32Array::from(slots.as_slice()).to_variant());
        out.push(&PackedVector3Array::from(places.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(sides.as_slice()).to_variant());
        out
    }

    /// One mount of ship `owner` (a body id) that lays mines of `kind`, `local` on the ship, mines leaving along `forward`:
    /// `numbers` are `LAYER_LEN`. Returns the layer's index, or -1 when refused.
    #[func]
    fn add_layer(&mut self, owner: i64, local: Vector3, forward: Vector3, kind: i64, numbers: PackedFloat64Array) -> i64 {
        let s = numbers.as_slice();
        let k = usize::try_from(kind).ok().filter(|&k| k == mk::ENERGY as usize);
        let Some(k) = k.filter(|_| s.len() == LAYER_LEN && s.iter().all(|x| x.is_finite())) else {
            godot_error!("ScsMineRows.add_layer: kind 1 and {LAYER_LEN} finite numbers, got kind {kind} and {}", s.len());
            return -1;
        };
        let layer = Layer {
            owner,
            local,
            forward: if forward.length() > 1e-6 { forward.normalized() } else { Vector3::new(0.0, 0.0, -1.0) },
            kind: k as u8,
            works: true,
            range_min_m: s[0].max(0.0),
            range_m: s[1].max(0.0),
            cycle_s: s[2].max(0.1),
            count: s[3].max(1.0) as u32,
            max_in_play: s[4].max(1.0) as u32,
            cone_cos: libm::cos(s[5].clamp(0.0, 180.0).to_radians()),
            drop_mps: s[6],
            clearance_m: s[7].max(0.0),
            path_s: s[8].max(0.0),
            blast_scale: 1.0,
            trigger: None,
            next_at: 0.0,
            search_at: 0.0,
        };
        // The place of a ship that is gone first, so the list does not grow with every ship that comes into play.
        match self.layers.iter().position(|l| l.owner == 0) {
            Some(free) => {
                self.layers[free] = layer;
                free as i64
            }
            None => {
                self.layers.push(layer);
                (self.layers.len() - 1) as i64
            }
        }
    }

    /// Layer `index` lays again (true), or stops (its section is lost). Layers keep their indices.
    #[func]
    fn set_layer_works(&mut self, index: i64, works: bool) {
        if let Some(l) = usize::try_from(index).ok().and_then(|i| self.layers.get_mut(i)) {
            l.works = works;
        }
    }

    /// Layer `index`'s mines do `scale` times their kind's blast damage from now on.
    #[func]
    fn set_layer_blast_scale(&mut self, index: i64, scale: f64) {
        if let Some(l) = usize::try_from(index).ok().and_then(|i| self.layers.get_mut(i)) {
            l.blast_scale = if scale.is_finite() { scale.max(0.0) } else { 1.0 };
        }
    }

    /// Layer `index` lays only on its ship's pilot's trigger, in weapon mode `mode`; 0: by itself.
    #[func]
    fn set_layer_trigger(&mut self, index: i64, mode: i64) {
        if let Some(l) = usize::try_from(index).ok().and_then(|i| self.layers.get_mut(i)) {
            l.trigger = OnTrigger::in_mode(mode);
        }
    }

    /// Ship `owner`'s pilot holds the trigger in weapon mode `mode` (0: lets go).
    #[func]
    fn pull_trigger(&mut self, owner: i64, mode: i64) {
        for t in self.layers.iter_mut().filter(|l| l.owner == owner).filter_map(|l| l.trigger.as_mut()) {
            t.pull(mode, 0, [0.0; 3]);
        }
    }

    /// Every mine ship `owner` laid here is `safe` (no trigger, no fuse) or live from now on, and those it lays later.
    #[func]
    fn make_safe(&mut self, owner: i64, safe: bool) {
        self.mines.make_safe(owner, safe);
    }

    /// Ship `owner` lays live mines again; those in play stay as they are.
    #[func]
    fn forget_safe(&mut self, owner: i64) {
        self.mines.forget_safe(owner);
    }

    /// Ship `owner`'s mines: `[live, not live yet, made safe, the most it may have in play, 1 when it lays them safe]`.
    #[func]
    fn standing(&self, owner: i64) -> PackedInt64Array {
        let (live, arming, safe) = self.mines.standing(owner);
        // A kind's mounts share its cap.
        let most: u32 = (0..KINDS as u8)
            .map(|k| self.layers.iter().filter(|l| l.owner == owner && l.kind == k).map(|l| l.max_in_play).max().unwrap_or(0))
            .sum();
        PackedInt64Array::from([live as i64, arming as i64, safe as i64, i64::from(most), i64::from(self.mines.lays_safe(owner))])
    }

    /// When layer `index` may lay again, sim seconds.
    #[func]
    fn layer_ready_at(&self, index: i64) -> f64 {
        usize::try_from(index).ok().and_then(|i| self.layers.get(i)).map_or(0.0, |l| l.next_at)
    }

    /// Ship `owner` is gone: its layers stop for good and their indices go to the next ships' (`add_layer`); its mines stay as they are.
    #[func]
    fn remove_owner(&mut self, owner: i64) {
        self.mines.forget_safe(owner);
        for l in self.layers.iter_mut().filter(|l| l.owner == owner) {
            l.works = false;
            l.owner = 0;
        }
    }

    /// How many layers there are.
    #[func]
    fn layer_count(&self) -> i64 {
        self.layers.len() as i64
    }

    /// Mines gone off through `detonate` since the rows were made.
    #[func]
    fn detonations(&self) -> i64 {
        self.detonations
    }

    /// The last step's cost, microseconds (wall clock; a readout).
    #[func]
    fn step_us(&self) -> f64 {
        self.last_us
    }

    /// A hash of every mine's state and place and every layer's clock, to compare runs byte for byte.
    #[func]
    fn digest(&self) -> i64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        let mut word = |w: u64| {
            for b in w.to_le_bytes() {
                h ^= u64::from(b);
                h = h.wrapping_mul(0x0000_0100_0000_01b3);
            }
        };
        let m = &self.mines;
        for i in 0..m.len() {
            word(u64::from(m.alive[i]));
            if !m.alive[i] {
                continue;
            }
            word(u64::from(m.kind[i]));
            word(u64::from(m.state[i]) | u64::from(m.clear[i]) << 8 | u64::from(m.safe[i]) << 9);
            for c in [m.local[i].x, m.local[i].y, m.local[i].z, m.vel[i].x, m.vel[i].y, m.vel[i].z] {
                word(u64::from(c.to_bits()));
            }
            word(m.fuse_at[i].to_bits());
        }
        for l in &self.layers {
            word(l.next_at.to_bits());
            word(l.search_at.to_bits());
        }
        h as i64
    }
}

// What `lay_dropped` leaves for the step's answer.
#[derive(Default)]
struct Dropped {
    laid: Vec<i32>,
    laid_kinds: Vec<u8>,
    faded: Vec<i32>,
}

impl ScsMineRows {
    // Lays what the layers dropped, dormant.
    fn lay_dropped(&mut self, core: &Gd<ScsSimCore>, specs: &[Spec; KINDS], origin: Vector3, now_s: f64, dropped: &mut Dropped) {
        if self.lays.is_empty() {
            return;
        }
        let c = core.bind();
        let mut laid_by = None;
        for lay in &self.lays {
            let spec = &specs[lay.kind as usize];
            let local = crate::v3::sub(lay.from, origin);
            if self.mines.is_full() {
                // A full field gives up its oldest mine that nobody is near.
                let going = |i: usize| self.out.goes_off(i) || self.queued.get(i).copied().unwrap_or(false);
                if let Some(old) = mk::oldest_alone(&self.mines, specs, &c.rows, &c.sweep_rows, origin, going) {
                    self.mines.retire(old);
                    dropped.faded.push(old as i32);
                }
            }
            let Some(slot) = self.mines.lay(None, lay.kind, lay.faction_ix, local, lay.vel, mk::DORMANT, now_s, spec, lay.owner) else {
                // No room at all: a layer that got nothing out keeps its turn and looks again soon.
                if laid_by != Some(lay.layer) && let Some(l) = self.layers.get_mut(lay.layer as usize) {
                    l.next_at = now_s;
                    l.search_at = now_s + ml::SEARCH_EVERY_S;
                }
                continue;
            };
            laid_by = Some(lay.layer);
            self.mines.blast_scale[slot] = self.layers.get(lay.layer as usize).map_or(1.0, |l| l.blast_scale);
            dropped.laid.push(slot as i32);
            dropped.laid_kinds.push(lay.kind);
        }
    }
}
