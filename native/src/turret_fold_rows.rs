// The folding turrets' side of the capital guns' shell (`capital_gun_rows`): a turret is told that it folds and where its beam
// leaves; each tick the beams' shell reads where the turrets hold their beams and hands back what those beams want.
// The maths is `turret_fold`.
use godot::prelude::*;

use crate::capital_gun_rows::ScsCapitalGuns;
use crate::turret_fold::Fold;

#[godot_api(secondary)]
impl ScsCapitalGuns {
    /// Mount `index`, on an arc, lies folded until its ship fights and takes `rise_s` to rise; its beam, if it has one, leaves at
    /// `beam` in the frame that tilts (`turret_fold`).
    #[func]
    fn set_mount_fold(&mut self, index: i64, rise_s: f64, beam: Vector3) {
        if let Some(m) = usize::try_from(index).ok().and_then(|i| self.mounts.get_mut(i)) {
            m.fold = Some(Fold::new(rise_s, beam));
        }
    }

    /// The bodies the beams on ship `body`'s folding turrets want, a turret each in mount order (0: none).
    #[func]
    fn lead_folds(&mut self, body: i64, targets: PackedInt64Array) {
        for (m, &lead) in self.mounts.iter_mut().filter(|m| m.owner == body).filter_map(|m| m.fold.as_mut()).zip(targets.as_slice()) {
            m.lead = lead;
        }
    }

    /// Each folding turret of ship `body` in mount order: `[how far up it is, where its beam leaves (3), the way it points (3), ...]`,
    /// in the ship's frame.
    #[func]
    fn fold_lines(&self, body: i64) -> PackedFloat64Array {
        let mut out = PackedFloat64Array::new();
        for (m, fold) in self.mounts.iter().filter(|m| m.owner == body).filter_map(|m| m.fold.map(|f| (m, f))) {
            let (at, way) = m.beam_line();
            out.extend([fold.up, at.x.into(), at.y.into(), at.z.into(), way.x.into(), way.y.into(), way.z.into()]);
        }
        out
    }
}
