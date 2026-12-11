//! The display names: interned once into the core's name tables, kept per row as ids, compacted when too many go stale.

use godot::prelude::*;

use crate::rows::NameTable;

use super::ScsSimCore;

// How many names the tables may hold beyond twice the bodies before the unused ones are dropped.
const NAME_SLACK: usize = 256;

#[godot_api(secondary)]
impl ScsSimCore {
    #[func]
    fn row_name(&self, row: i64) -> GString {
        self.row_index(row)
            .map_or_else(GString::new, |r| self.display_name(self.row_name_ids[r]))
    }

    /// Display names and lowered names the core holds ids for (they are dropped once most belong to no body).
    #[func]
    fn name_count(&self) -> PackedInt64Array {
        PackedInt64Array::from(&[self.display_names.len() as i64, self.name_table.len() as i64][..])
    }
}

impl ScsSimCore {
    /// The display name with id `id` ("" for 0).
    pub fn display_name(&self, id: u32) -> GString {
        id.checked_sub(1)
            .and_then(|at| self.display_names.get(at as usize))
            .cloned()
            .unwrap_or_default()
    }

    /// The display name of the row whose marker id is `id` ("" for none), for the debug readouts. A big hull with no name
    /// of its own goes by its owner's (the drum is BABYLON 5).
    pub fn name_of_marker(&self, id: i64) -> String {
        if id == 0 {
            return String::new();
        }
        let Some(mut r) = self.rows.ids.iter().position(|&i| i == id) else {
            return String::new();
        };
        if self.row_name_ids.get(r).is_none_or(|&n| n == 0)
            && let Some(owner) = self.rows.surface(r).map(|s| s.named_by).filter(|&b| b != 0)
            && let Some(o) = self.rows.body_ids.iter().position(|&b| b == owner)
        {
            r = o;
        }
        self.row_name_ids
            .get(r)
            .map_or_else(String::new, |&name| self.display_name(name).to_string())
    }

    /// The ids of display name `name`: its own, and its lowered form's in the rows' table; given on first sight.
    pub(crate) fn intern_name(&mut self, name: &GString) -> (u32, u32) {
        let text = name.to_string();
        if text.is_empty() {
            return (0, 0);
        }
        if let Some(&id) = self.display_ids.get(&text) {
            return (id, self.display_keys[id as usize - 1]);
        }
        let known = self.name_table.len();
        let key = self.name_table.intern(&text.to_lowercase());
        self.names_stale |= self.name_table.len() != known;
        self.display_names.push(name.clone());
        self.display_keys.push(key);
        let id = self.display_names.len() as u32;
        self.display_ids.insert(text, id);
        (id, key)
    }

    // Drops the names no body carries any more once they are most of the tables (ships come and go under new names over a
    // world's life), giving the ones in use new ids. Only at a first sync, where the rows are made again from the members.
    pub(super) fn compact_names(&mut self) {
        let holders = self.markers.len() + self.hulls.len() + self.tier.len();
        if self.display_names.len() <= 2 * holders + NAME_SLACK {
            return;
        }
        let old = std::mem::take(&mut self.display_names);
        self.display_keys.clear();
        self.display_ids.clear();
        self.name_table = NameTable::default();
        self.names_stale = true;
        self.scan_cache.valid = false;
        let mut new_ids: Vec<u32> = vec![0; old.len() + 1];
        let mut markers = std::mem::take(&mut self.markers);
        let mut hulls = std::mem::take(&mut self.hulls);
        for m in markers.iter_mut().chain(hulls.iter_mut()) {
            if let Some(a) = m.attrs.as_mut() {
                (a.name_id, a.key_id) = self.renamed(&old, &mut new_ids, a.name_id);
            }
        }
        self.markers = markers;
        self.hulls = hulls;
        for i in 0..self.tier_name_ids.len() {
            let (name, key) = self.renamed(&old, &mut new_ids, self.tier_name_ids[i]);
            self.tier_name_ids[i] = name;
            self.tier.name_ids[i] = key;
        }
    }

    // The new ids of the name that had display id `id` before `compact_names` emptied the tables.
    fn renamed(&mut self, old: &[GString], new_ids: &mut [u32], id: u32) -> (u32, u32) {
        if id == 0 || id as usize > old.len() {
            return (0, 0);
        }
        if new_ids[id as usize] == 0 {
            new_ids[id as usize] = self.intern_name(&old[id as usize - 1]).0;
        }
        let now = new_ids[id as usize];
        (now, now.checked_sub(1).map_or(0, |at| self.display_keys[at as usize]))
    }
}

// The factions' names for a column of faction indices.
pub(super) fn faction_names(faction_ix: &[u32], factions: &[StringName]) -> Array<StringName> {
    faction_ix
        .iter()
        .map(|&f| factions[f as usize].clone())
        .collect()
}

// The display names for a column of name ids.
pub(super) fn names_of(name_ids: &[u32], display: &[GString]) -> PackedStringArray {
    name_ids
        .iter()
        .map(|&id| {
            id.checked_sub(1)
                .and_then(|at| display.get(at as usize))
                .cloned()
                .unwrap_or_default()
        })
        .collect()
}
