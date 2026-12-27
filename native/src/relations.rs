//! How the core's factions regard each other: one table on the core, by its faction indices, which every kernel reads. GDScript builds it
//! from `Factions` (`SimCore.refresh_relations`). A kernel's owner keeps the table its step began with, so a relation that changes in
//! the middle of a tick counts for it from its next step on.

/// `Factions.Relation`, as the table holds it.
pub const FRIENDLY: u8 = 0;
pub const NEUTRAL: u8 = 1;
pub const HOSTILE: u8 = 2;

/// The relations of `count` factions; `Relations::default()` knows none.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Relations {
    count: usize,
    table: Vec<u8>,
    hostile: Vec<bool>,
}

impl Relations {
    /// From `table[a * count + b]`, how faction `a` regards `b`; none when it is not `count` square.
    pub fn new(count: usize, table: &[u8]) -> Option<Self> {
        (table.len() == count * count).then(|| Self { count, table: table.to_vec(), hostile: table.iter().map(|&r| r == HOSTILE).collect() })
    }

    /// How faction `a` regards faction `b`; neutral when the table does not know one of them, but for a faction and itself.
    pub fn of(&self, a: u32, b: u32) -> u8 {
        let (a, b) = (a as usize, b as usize);
        if a >= self.count || b >= self.count {
            return if a == b { FRIENDLY } else { NEUTRAL };
        }
        self.table[a * self.count + b]
    }

    /// How many factions it knows.
    pub fn count(&self) -> usize {
        self.count
    }

    /// The whole table, a row for each faction.
    pub fn table(&self) -> &[u8] {
        &self.table
    }

    /// Whether each pair is hostile, laid out as the table: what the capital weapons' and the mines' kernels index.
    pub fn hostile(&self) -> &[bool] {
        &self.hostile
    }
}

#[cfg(test)]
mod tests;
