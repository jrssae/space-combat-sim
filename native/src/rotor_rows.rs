// The core's shell around the capitals' turning pieces (`rotors.rs`): GDScript hands a ship's pieces over once, when its surfaces
// join, has all of them in play worked out in one call a tick and puts the bodies where the answer says, on the main thread.
use godot::prelude::*;

use crate::rotors::{Motion, Placed, Rotor, Stand, Swing};
use crate::sim_core::ScsSimCore;

/// Numbers a piece packs into for `capital_set_rotors`: pivot (3), axis (3), spin (rad/s), reach (m), turn (rad), then 1 or 0 for
/// near the player and for folded. The axis is a unit vector.
const ROTOR_LEN: usize = 11;
/// Vectors a hull's motion packs into for `capital_turn_rotors`: its axes (3), its place, its velocity and its spin.
const MOTION_LEN: usize = 6;

#[godot_api(secondary)]
impl ScsSimCore {
    /// The turning pieces of capital `ship`, in the ship's order: their bodies, those bodies' `Damageable`s and `ROTOR_LEN` numbers
    /// each. Replaces what it had. False, and nothing taken, when the arrays do not match.
    #[func]
    fn capital_set_rotors(&mut self, ship: i64, bodies: PackedInt64Array, hulls: PackedInt64Array, numbers: PackedFloat64Array) -> bool {
        let n = bodies.len();
        if hulls.len() != n || numbers.len() != n * ROTOR_LEN || numbers.as_slice().iter().any(|x| !x.is_finite()) {
            godot_error!("ScsSimCore.capital_set_rotors: {n} bodies, {} hulls and {} numbers ({ROTOR_LEN} a piece, all finite)", hulls.len(), numbers.len());
            return false;
        }
        let vector = |v: &[f64]| Vector3::new(v[0] as f32, v[1] as f32, v[2] as f32);
        let made = bodies.as_slice().iter().zip(hulls.as_slice()).zip(numbers.as_slice().chunks_exact(ROTOR_LEN));
        self.rotors.set(
            ship,
            made.map(|((&body, &hull), v)| Rotor {
                body,
                hull,
                pivot: vector(v),
                axis: vector(&v[3..]),
                spin: v[6],
                reach_m: v[7],
                turn: v[8],
                near: v[9] != 0.0,
                folded: v[10] != 0.0,
                stand: None,
                axle: None,
                swing: None,
            })
            .collect(),
        );
        self.mark_turning(ship);
        true
    }

    /// Piece `index` of capital `ship` is a turning gun (`rotors::Stand`), aimed at `aim` (azimuth and elevation, rad).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn capital_set_rotor_stand(
        &mut self,
        ship: i64,
        index: i64,
        at: Vector3,
        up: Vector3,
        zero: Vector3,
        trunnion: Vector3,
        unrest: Basis,
        turns_only: bool,
        aim: Vector2,
    ) {
        if let Some(r) = usize::try_from(index).ok().and_then(|i| self.rotors.of_mut(ship).get_mut(i)) {
            r.stand = Some((Stand { at, up, zero, trunnion, unrest, turns_only }, angles(aim)));
        }
    }

    /// Piece `index` of capital `ship`, which stands on a turning gun, goes round by itself about `at` on that gun, at its own spin.
    #[func]
    fn capital_set_rotor_axle(&mut self, ship: i64, index: i64, at: Vector3) {
        if let Some(r) = usize::try_from(index).ok().and_then(|i| self.rotors.of_mut(ship).get_mut(i)) {
            r.axle = Some(at);
        }
    }

    /// Piece `index` of capital `ship` opens and closes (`rotors::Swing`): it stands at `turn` now, `poses` are its turns open and
    /// closed (rad, or meters along its axis when it `slides`) and how wide it is drawn closed, as a share of open; `speed` is how
    /// fast it goes, bound for its closed pose while `shut`.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn capital_set_rotor_swing(&mut self, ship: i64, index: i64, poses: PackedFloat64Array, speed: f64, turn: f64, shut: bool, slides: bool) {
        let &[open, closed, width] = poses.as_slice() else {
            godot_error!("ScsSimCore.capital_set_rotor_swing: {} poses, 3 wanted", poses.len());
            return;
        };
        if let Some(r) = usize::try_from(index).ok().and_then(|i| self.rotors.of_mut(ship).get_mut(i)) {
            r.turn = turn;
            r.swing = Some(Swing { open, closed, speed, shut, slides, width });
        }
    }

    /// Every part of capital `ship` that opens and closes goes to its closed pose, or to its open one, near or in the tier.
    #[func]
    fn capital_close_parts(&mut self, ship: i64, shut: bool) {
        self.rotors.close(ship, shut);
    }

    /// Piece `index` of capital `ship` spins at `spin` rad/s from now on (0 stands still), near or in the tier.
    #[func]
    fn capital_set_rotor_spin(&mut self, ship: i64, index: i64, spin: f64) {
        if let (Ok(index), true) = (usize::try_from(index), spin.is_finite()) {
            self.rotors.spin(ship, index, spin);
            self.mark_turning(ship);
        }
    }

    // Says of each piece of `ship` whether it goes round (`Surface::turns`), so pilots keep off all of the ring it sweeps.
    fn mark_turning(&mut self, ship: i64) {
        for r in self.rotors.of(ship) {
            let turns = r.spin != 0.0 && r.stand.is_none() && r.swing.is_none() && r.axis.z.abs() > 0.999;
            if self.surfaces.get(&r.body).is_some_and(|held| held.turns != turns)
                && let Some(held) = std::sync::Arc::make_mut(&mut self.surfaces).get_mut(&r.body)
            {
                std::sync::Arc::make_mut(held).turns = turns;
            }
        }
    }

    /// The pieces of capital `ship` leave.
    #[func]
    fn capital_clear_rotors(&mut self, ship: i64) {
        self.rotors.remove(ship);
    }

    /// Piece `index` of capital `ship` is folded away while the ship is shrunk in a jump vortex, or out again.
    #[func]
    fn capital_fold_rotor(&mut self, ship: i64, index: i64, folded: bool) {
        if let Some(r) = usize::try_from(index).ok().and_then(|i| self.rotors.of_mut(ship).get_mut(i)) {
            r.folded = folded;
        }
    }

    /// The turn, radians, of every piece of capital `ship` now, near or in the tier.
    #[func]
    fn capital_rotor_turns(&self, ship: i64) -> PackedFloat64Array {
        self.rotors.of(ship).iter().map(|r| r.turn).collect()
    }

    /// One tick of the turning pieces of the capitals `ships` in play: `motions` holds `MOTION_LEN` vectors a ship, `aims` every
    /// turning gun's angles in order, `player` where the player is while `live`, `near_m` how near a piece's body moves in Jolt.
    /// Returns `[turns, near (bytes), poses (three axes and the place)]`, ship by ship, piece by piece.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn capital_turn_rotors(
        &mut self,
        ships: PackedInt64Array,
        motions: PackedVector3Array,
        aims: PackedVector2Array,
        live: bool,
        player: Vector3,
        near_m: f64,
        delta: f64,
    ) -> VarArray {
        let mut placed: Vec<Placed> = Vec::with_capacity(ships.len());
        let mut aims = aims.as_slice().iter().map(|&a| angles(a));
        for (&ship, m) in ships.as_slice().iter().zip(motions.as_slice().chunks_exact(MOTION_LEN)) {
            let hull = Motion { pose: (Basis::from_cols(m[0], m[1], m[2]), m[3]), velocity: m[4], angular: m[5] };
            self.rotors.step(ship, &hull, &mut aims, live.then_some(player), near_m, delta, &mut placed);
        }
        let turns: PackedFloat64Array = placed.iter().map(|p| p.turn).collect();
        let near: PackedByteArray = placed.iter().map(|p| u8::from(p.near)).collect();
        let poses: PackedVector3Array =
            placed.iter().flat_map(|p| [p.pose.0.col_a(), p.pose.0.col_b(), p.pose.0.col_c(), p.pose.1]).collect();
        let mut out = VarArray::new();
        out.push(&turns.to_variant());
        out.push(&near.to_variant());
        out.push(&poses.to_variant());
        out
    }

    /// Where body `body`, a body in the tier or the drum of one, flies as of the last sync, while its node stands where it was
    /// parked: what a shot meets. Null for any other body.
    #[func]
    fn far_pose(&self, body: i64) -> Variant {
        self.far_frame(body).map_or_else(Variant::nil, |(basis, origin)| Transform3D::new(basis, origin).to_variant())
    }
}

fn angles(aim: Vector2) -> [f64; 2] {
    [f64::from(aim.x), f64::from(aim.y)]
}
