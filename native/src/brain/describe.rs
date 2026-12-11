//! What a brain says about itself for the debug readers: its last lists, its state as a dictionary, its route's progress.

use godot::prelude::*;

use crate::brain_behaviours::KIND_NAMES;
use crate::brain_maths;
use crate::rows::Rows;

use super::ScsBrains;
use super::parity::outcome_dict;

#[godot_api(secondary)]
impl ScsBrains {
    /// The rows the last think picked: `[contacts, statics, broadcasts]` (the tests compare them with the scan's).
    #[func]
    fn last_lists(&mut self) -> VarArray {
        let mut out = VarArray::new();
        let work = self.work();
        let Some(worker) = work.workers.first() else {
            return out;
        };
        let worker = worker
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        out.push(&PackedInt32Array::from(worker.scratch.contacts.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(worker.scratch.statics.as_slice()).to_variant());
        out.push(&PackedInt32Array::from(worker.scratch.broadcasts.as_slice()).to_variant());
        out
    }

    /// `AiPilot.describe` for the behaviour in control: `behaviour`, `state`, `for_s`, its own fields and the `scores`
    /// (weighted, by id). Names of contacts are looked up in the rows by id. While the brains are away a slot
    /// asked for since the last launch answers from the launch; one not asked for before joins the job first.
    #[func]
    fn describe(&mut self, slot: i64) -> VarDictionary {
        let Ok(at) = usize::try_from(slot) else {
            return VarDictionary::new();
        };
        self.asked.insert(at);
        if self.work.is_none() {
            if let Some(cached) = self.describe_cache.get(&at) {
                return cached.clone();
            }
            self.early_joins += 1;
            self.join();
        }
        let dict = self.describe_now(at);
        self.describe_cache.insert(at, dict.clone());
        dict
    }

    /// `BehaviourFollowPath.visited`: the waypoints reached, in order.
    #[func]
    fn path_visited(&mut self, slot: i64) -> PackedInt32Array {
        self.path(slot).0
    }

    /// `BehaviourFollowPath.results`: each finished demo's result with `demo` and `index`.
    #[func]
    fn path_results(&mut self, slot: i64) -> VarArray {
        self.path(slot).1
    }
}

impl ScsBrains {
    // `describe` from the brains here.
    pub(super) fn describe_now(&mut self, at: usize) -> VarDictionary {
        let mut dict = VarDictionary::new();
        let Some(brain) = self.work().slots.get(at).and_then(Option::as_ref) else {
            return dict;
        };
        let d = brain.describe();
        dict.set("behaviour", &GString::from(d.behaviour.as_str()));
        dict.set("state", &GString::from(d.state.as_str()));
        dict.set("for_s", d.for_s);
        for (key, value) in &d.numbers {
            dict.set(*key, *value);
        }
        for (key, value) in &d.flags {
            dict.set(*key, *value);
        }
        for (key, value) in &d.ints {
            dict.set(*key, *value);
        }
        for (key, value) in &d.texts {
            dict.set(*key, &GString::from(value.as_str()));
        }
        let mut scores = VarDictionary::new();
        for (i, kind) in brain.behaviours.iter().enumerate() {
            scores.set(
                KIND_NAMES[usize::from(*kind)],
                brain_maths::snapped(brain.weighted[i], 0.01),
            );
        }
        let names: Vec<(&str, i64)> = d.names.clone();
        let guard = self.core.as_ref().map(|c| c.bind());
        for (key, id) in names {
            let name = match &guard {
                Some(c) => c.name_of_marker(id),
                None => name_of(&self.own, &self.own_names, id),
            };
            if key == "state" {
                dict.set("state", &GString::from(format!("to {name}").as_str()));
            } else {
                dict.set(key, &GString::from(name.as_str()));
            }
        }
        dict.set("scores", &scores);
        dict
    }

    // `path_visited` and `path_results` together: cached from the launch while the brains are away.
    fn path(&mut self, slot: i64) -> (PackedInt32Array, VarArray) {
        let Ok(at) = usize::try_from(slot) else {
            return (PackedInt32Array::new(), VarArray::new());
        };
        self.asked.insert(at);
        if self.work.is_none() {
            if let Some(cached) = self.path_cache.get(&at) {
                return cached.clone();
            }
            self.early_joins += 1;
            self.join();
        }
        let path = self.path_now(at);
        self.path_cache.insert(at, path.clone());
        path
    }

    pub(super) fn path_now(&mut self, at: usize) -> (PackedInt32Array, VarArray) {
        let mut results = VarArray::new();
        let Some(brain) = self.work().slots.get(at).and_then(Option::as_ref) else {
            return (PackedInt32Array::new(), results);
        };
        let visited = PackedInt32Array::from(brain.path_visited());
        for r in brain.path_results() {
            let mut dict = outcome_dict(&r.outcome);
            dict.set(
                "demo",
                &GString::from(brain_maths::MANOEUVRE_NAMES[usize::from(r.demo)]),
            );
            dict.set("index", r.index);
            results.push(&dict.to_variant());
        }
        (visited, results)
    }
}

// The display name of the row whose marker id is `id`, "" when none.
fn name_of(rows: &Rows, names: &[GString], id: i64) -> String {
    if id == 0 {
        return String::new();
    }
    rows.ids
        .iter()
        .position(|&r| r == id)
        .and_then(|r| names.get(r))
        .map_or_else(String::new, ToString::to_string)
}
