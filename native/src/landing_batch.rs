//! A step's hits landed on the damage store in batches, for whoever found them (`ScsBeamRows`, `ScsCapitalGuns`' far fire), and the
//! answer GDScript reads of a batch (`BatchLanding`), a blast's too. The rules are in `damage_store::landing`.
use godot::prelude::*;

use crate::damage_rows::ScsDamageStore;
use crate::damage_store::landing::{self as dl, Ctx, LandHit, LandOut, Landed, Summary};
use crate::sim_core::ScsSimCore;

/// The hits a step found, on their way to the damage store.
#[derive(Default)]
pub(crate) struct LandingBatch {
    /// The hits from the one a batch starts on, as the store takes them.
    pub hits: Vec<LandHit>,
    pub log: HitLog,
    /// Wall-clock microseconds of the tick's landing so far (a readout).
    pub us: f64,
    out: LandOut,
}

impl LandingBatch {
    /// Lands `hits`, the step's from its hit `start` on, at sim time `now_s`: until the end, or a hit that raises an event GDScript must
    /// answer first. Returns `[next hit, coalesced writes (grouped by ledger), events (each six numbers: about, ledger, code, three
    /// values), summaries (`summary_columns`), the kill (`{hit, target, applied}`, empty for none), the hit GDScript must land itself
    /// (`{hit, target}`, likewise), shooters found out, hits landed, damage landed]`.
    pub fn land(&mut self, core: &mut Gd<ScsSimCore>, store: &mut Gd<ScsDamageStore>, start: usize, now_s: f64, ctx: &Ctx) -> VarArray {
        let next = {
            let mut guard = store.bind_mut();
            let s = &mut *guard;
            start + dl::land(&mut s.store, &s.targets, &self.hits, 0, ctx, &mut self.out)
        };
        let o = &self.out;
        if !o.attackers.is_empty() {
            core.bind_mut().note_attacker_pairs(&o.attackers, now_s);
        }
        self.log.take(&o.landed);
        let named = |k: usize| {
            let mut d = VarDictionary::new();
            d.set("hit", (start + k) as i64);
            d.set("target", self.hits[k].target);
            d
        };
        let mut kill = VarDictionary::new();
        if let Some((k, applied, _)) = o.kill {
            kill = named(k);
            kill.set("applied", applied);
        }
        let mut out = VarArray::new();
        out.push(&(next as i64).to_variant());
        push_changes(&mut out, o);
        out.push(&kill.to_variant());
        out.push(&o.deferred.map_or_else(VarDictionary::new, named).to_variant());
        out.push(&PackedInt64Array::from(o.reveals.as_slice()).to_variant());
        out.push(&i64::from(o.hits).to_variant());
        out.push(&o.damage.to_variant());
        out
    }
}

/// Appends what a batch did to the damage: its coalesced writes, its events, its summaries.
pub(crate) fn push_changes(out: &mut VarArray, o: &LandOut) {
    out.push(&PackedFloat64Array::from(o.sync.as_slice()).to_variant());
    out.push(&PackedFloat64Array::from(o.events.as_slice()).to_variant());
    out.push(&summary_columns(&o.summaries).to_variant());
}

/// The hits landed since it was switched on, for the tests.
#[derive(Default)]
pub(crate) struct HitLog {
    on: bool,
    hits: Vec<Landed>,
}

impl HitLog {
    /// Keeps every landed hit from now on (true), or stops and forgets them.
    pub fn switch(&mut self, on: bool) {
        self.on = on;
        self.hits.clear();
    }

    pub fn take(&mut self, landed: &[Landed]) {
        if self.on {
            self.hits.extend_from_slice(landed);
        }
    }

    pub fn len(&self) -> usize {
        self.hits.len()
    }

    /// `[summary targets (a rotor's: its capital's), bodies, shooters, damage, points removed, points]`.
    pub fn columns(&self) -> VarArray {
        let mut out = VarArray::new();
        out.push(&ints(&self.hits, |h| h.target));
        out.push(&ints(&self.hits, |h| h.body));
        out.push(&ints(&self.hits, |h| h.shooter));
        out.push(&floats(&self.hits, |h| h.damage));
        out.push(&floats(&self.hits, |h| h.applied));
        out.push(&points(&self.hits, |h| h.point));
        out
    }
}

fn ints<T>(list: &[T], f: impl Fn(&T) -> i64) -> Variant {
    PackedInt64Array::from(list.iter().map(f).collect::<Vec<_>>().as_slice()).to_variant()
}

fn floats<T>(list: &[T], f: impl Fn(&T) -> f64) -> Variant {
    PackedFloat64Array::from(list.iter().map(f).collect::<Vec<_>>().as_slice()).to_variant()
}

fn points<T>(list: &[T], f: impl Fn(&T) -> Vector3) -> Variant {
    PackedVector3Array::from(list.iter().map(f).collect::<Vec<_>>().as_slice()).to_variant()
}

/// The summaries as columns, one row a damaged ship: `[Damageables, bodies hit last, last shooters, hits, damage, points
/// removed, last points, attacker offsets, attackers, their faction indices (the core's), section offsets, sections, zone
/// offsets, zones, zone amounts]`; a ship's ragged lists run from its offset to the next.
fn summary_columns(list: &[Summary]) -> VarArray {
    let mut att_at = vec![0i32];
    let mut sec_at = vec![0i32];
    let mut zone_at = vec![0i32];
    let (mut att, mut facs, mut secs, mut zones, mut amounts) = (vec![], vec![], vec![], vec![], vec![]);
    for sm in list {
        att.extend_from_slice(&sm.attackers);
        facs.extend(sm.attacker_factions.iter().map(|&f| f as i32));
        secs.extend_from_slice(&sm.sections);
        zones.extend(sm.zones.iter().map(|z| z.0));
        amounts.extend(sm.zones.iter().map(|z| z.1));
        att_at.push(att.len() as i32);
        sec_at.push(secs.len() as i32);
        zone_at.push(zones.len() as i32);
    }
    let mut out = VarArray::new();
    out.push(&ints(list, |s| s.target));
    out.push(&ints(list, |s| s.body));
    out.push(&ints(list, |s| s.last_shooter));
    out.push(&PackedInt32Array::from(list.iter().map(|s| s.hits as i32).collect::<Vec<_>>().as_slice()).to_variant());
    out.push(&floats(list, |s| s.damage));
    out.push(&floats(list, |s| s.applied));
    out.push(&points(list, |s| s.point));
    out.push(&PackedInt32Array::from(att_at.as_slice()).to_variant());
    out.push(&PackedInt64Array::from(att.as_slice()).to_variant());
    out.push(&PackedInt32Array::from(facs.as_slice()).to_variant());
    out.push(&PackedInt32Array::from(sec_at.as_slice()).to_variant());
    out.push(&PackedInt32Array::from(secs.as_slice()).to_variant());
    out.push(&PackedInt32Array::from(zone_at.as_slice()).to_variant());
    out.push(&PackedInt32Array::from(zones.as_slice()).to_variant());
    out.push(&PackedFloat64Array::from(amounts.as_slice()).to_variant());
    out
}
