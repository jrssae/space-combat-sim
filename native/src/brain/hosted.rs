//! The hosted drivers: the pilots whose whole step runs here, what reaches them while the brains are away, and what
//! the frame's readers see of them meanwhile.

use godot::prelude::*;

use crate::brain_step::{DriverFrame, Hosted, Work};
use crate::keep_out;

use super::{HostedView, Pending, ScsBrains};

#[godot_api(secondary)]
impl ScsBrains {
    /// Steps the driver of the pilot in `slot` here from now on: its ship's body, its place
    /// in the think rate's stagger and the think rate's state and hits as the driver kept them.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn host_driver(
        &mut self,
        slot: i64,
        body_id: i64,
        ordinal: i64,
        steps: i64,
        since_think_s: f64,
        woken: bool,
        attacker_id: i64,
        hit_s: f64,
        bolt_hit_s: f64,
    ) {
        let Ok(slot) = usize::try_from(slot) else {
            return;
        };
        self.mutate(Pending::Host {
            slot,
            body_id,
            ordinal,
            steps,
            since_think_s,
            woken,
            attacker_id,
            hit_s,
            bolt_hit_s,
        });
    }

    /// Gives the driver its step back: `[steps, since_think_s, woken]` as the host left them (empty when not hosted).
    #[func]
    fn unhost_driver(&mut self, slot: i64) -> PackedFloat64Array {
        let Ok(slot) = usize::try_from(slot) else {
            return PackedFloat64Array::new();
        };
        let hosted = &mut self.work().hosted;
        let Some(at) = hosted.iter().position(|h| h.slot == slot) else {
            return PackedFloat64Array::new();
        };
        let h = hosted.remove(at);
        PackedFloat64Array::from(
            &[
                h.steps as f64,
                h.since_think_s,
                f64::from(u8::from(h.woken)),
            ][..],
        )
    }

    /// The driver's latest hits (`AiPilotDriver._on_hit_taken`): the attacker, the hit's time and the bolt hit's; a hit
    /// wakes the ship for the next tick. Queued while the brains are away.
    #[func]
    fn set_driver_hits(&mut self, slot: i64, attacker_id: i64, hit_s: f64, bolt_hit_s: f64) {
        self.mutate(Pending::Hits {
            slot,
            attacker_id,
            hit_s,
            bolt_hit_s,
        });
    }

    /// Whether the driver's node processes (a parked ship's does not step).
    #[func]
    fn set_driver_live(&mut self, slot: i64, live: bool) {
        self.mutate(Pending::Live { slot, live });
    }

    /// Whether the driver's ship flies as a low-attention tier row: its node is parked, yet the host thinks for
    /// it at the tier's brain rate.
    #[func]
    fn set_driver_tiered(&mut self, slot: i64, on: bool) {
        self.mutate(Pending::Tiered { slot, on });
    }

    /// The tick's frame for the hosted drivers: the tick length, the player (live, and where) and the think rate's
    /// settings (`ai_think_rate`, `ai_think_near_m` squared, the far period in ticks), and the tier brains' period in
    /// ticks (`tier_brain_hz`).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_driver_frame(
        &mut self,
        delta: f64,
        player_live: bool,
        player_at: Vector3,
        rate_on: bool,
        near_sq: f64,
        period: i64,
        tier_period: i64,
    ) {
        self.work().frame = DriverFrame {
            delta,
            player_live,
            player_at,
            rate_on,
            near_sq,
            period: period.max(1),
            tier_period: tier_period.max(1),
        };
    }

    /// The jump vortices' no-go volumes, as `VortexKeepOuts` sends them when one is announced, changes or folds:
    /// `keep_out::FLOATS` numbers a volume (mouth and base centres as universe positions, the frame's rest velocity, the
    /// radius, how many ships it leaves alone, 1 for one flat at the mouth) and those ships' body ids from `ids` in turn. Every launch after reads them.
    #[func]
    fn set_keep_outs(&mut self, floats: PackedFloat64Array, ids: PackedInt64Array) {
        self.keep_outs = keep_out::unpack(floats.as_slice(), ids.as_slice());
    }

    /// What the traffic control told its AI ships (M10-T115): `lane_run::ORDER_FLOATS` numbers an order (hold at a
    /// waiting point, or run a lane into a gate's mouth) and the ship's body id from `ids` in turn. The job flies each such
    /// ship by its order instead of its brain's wish, and thinks for it every tick. Every launch after reads them.
    #[func]
    fn set_lane_orders(&mut self, floats: PackedFloat64Array, ids: PackedInt64Array) {
        self.lanes = crate::lane_run::unpack(floats.as_slice(), ids.as_slice());
    }

    /// The stations whose alert is raised (M10-T160, Q178), as `StationAlert` sends them at every poll: each station's
    /// body id in `bodies` and its alert's radius, m, in `radii`. A civilian within one that has fled keeps running until
    /// its all clear. Every launch after reads them.
    #[func]
    fn set_station_alerts(&mut self, bodies: PackedInt64Array, radii: PackedFloat64Array) {
        self.station_alerts = bodies.as_slice().iter().copied().zip(radii.as_slice().iter().copied()).collect();
    }

    #[func]
    fn station_alert_count(&self) -> i64 {
        self.station_alerts.len() as i64
    }

    #[func]
    fn lane_order_count(&self) -> i64 {
        self.lanes.len() as i64
    }

    #[func]
    fn keep_out_count(&self) -> i64 {
        self.keep_outs.len() as i64
    }

    /// The relation matrix over the core's factions, a row per faction of `stride` entries (`Factions.Relation` values),
    /// what a hosted ship's think reads as its relation row.
    #[func]
    fn set_relation_matrix(&mut self, matrix: PackedByteArray, stride: i64) {
        let work = self.work();
        work.matrix = matrix.as_slice().to_vec();
        work.stride = usize::try_from(stride).unwrap_or(0);
    }

    #[func]
    fn hosted_count(&self) -> i64 {
        match &self.work {
            Some(w) if self.handed_over => w.hosted.len() as i64,
            _ => self.mirror.len() as i64,
        }
    }

    /// The slots of the hosted items the last handed-over rows batch thought, in the order they followed the queued ships.
    #[func]
    fn hosted_item_slots(&self) -> PackedInt64Array {
        PackedInt64Array::from(self.handed_slots.as_slice())
    }

    /// A hosted driver's last think: its output (`OUT_LEN` numbers, empty before the first), how many thinks the host
    /// ran for it, and the time its last think was given. While the brains are away these read the state the
    /// launch found.
    #[func]
    fn slot_output(&self, slot: i64) -> PackedFloat64Array {
        self.view(slot, |v| PackedFloat64Array::from(v.out.as_slice()))
            .unwrap_or_default()
    }

    #[func]
    fn slot_think_count(&self, slot: i64) -> i64 {
        self.view(slot, |v| v.thinks).unwrap_or(0)
    }

    #[func]
    fn driver_dt(&self, slot: i64) -> f64 {
        self.view(slot, |v| v.dt).unwrap_or(0.0)
    }

    /// The target of the hosted driver's last think that attacked (0 for none yet): what the pilot's context keeps as
    /// `attack_target_id` across thinks its mirror never read.
    #[func]
    fn slot_attack_target(&self, slot: i64) -> i64 {
        self.view(slot, |v| v.attack_target).unwrap_or(0)
    }

    /// A hosted driver's think rate state, `[steps, since_think_s, woken, near]` (the console and tests).
    #[func]
    fn driver_state(&self, slot: i64) -> PackedFloat64Array {
        self.view(slot, |v| {
            PackedFloat64Array::from(
                &[
                    v.steps as f64,
                    v.since_think_s,
                    f64::from(u8::from(v.woken)),
                    f64::from(u8::from(v.near)),
                ][..],
            )
        })
        .unwrap_or_default()
    }

    /// The last handed-over job's low-attention tier thinks, and their summed time in microseconds (the
    /// job's own clock: on the worker thread when `sim_step` is threaded, on the main thread when delayed).
    #[func]
    fn tier_thinks(&self) -> i64 {
        self.handed_tier.0
    }

    #[func]
    fn tier_think_us(&self) -> f64 {
        self.handed_tier.1 as f64 / 1000.0
    }

    /// The last handed-over rows batch's counts and events (`EVENTS_HEAD`, then pairs).
    #[func]
    fn rows_events(&self) -> PackedInt64Array {
        PackedInt64Array::from(self.handed_events.as_slice())
    }

    /// Batches a panic declined (each holding its brains and its ships' last commands).
    #[func]
    fn pass_failures(&self) -> i64 {
        self.pass_failures
    }

    /// Injects a bug for the determinism or the panic test (`FAULT_CARRY`, `FAULT_PANIC`), a slow job (`FAULT_SLOW`), or
    /// none (0).
    #[func]
    fn set_fault(&mut self, kind: i64) {
        self.work().fault = kind;
        if kind != 0 {
            self.warned = false; // each injected fault's panic is reported once
        }
    }
}

impl ScsBrains {
    // A change to a hosted driver: applied now, or queued for the join while the brains are away.
    fn mutate(&mut self, change: Pending) {
        if self.work.is_some() || !self.step_pending() {
            let work = self.work();
            Self::apply(work, &change);
        } else {
            self.pending.push(change);
        }
    }

    fn hosted_of(work: &mut Work, slot: i64) -> Option<&mut Hosted> {
        let slot = usize::try_from(slot).ok()?;
        work.hosted.iter_mut().find(|h| h.slot == slot)
    }

    pub(super) fn apply(work: &mut Work, change: &Pending) {
        let find = Self::hosted_of;
        match *change {
            Pending::Host {
                slot,
                body_id,
                ordinal,
                steps,
                since_think_s,
                woken,
                attacker_id,
                hit_s,
                bolt_hit_s,
            } => {
                work.hosted.retain(|h| h.slot != slot);
                work.hosted.push(Hosted {
                    slot,
                    body_id,
                    ordinal,
                    steps,
                    since_think_s,
                    woken,
                    attacker_id,
                    hit_s,
                    bolt_hit_s,
                    live: true,
                    tiered: false,
                    tier_wake: false,
                    near: false,
                    thinks: 0,
                    dt: 0.0,
                    out: Vec::new(),
                    attack_target: 0,
                });
            }
            Pending::Hits {
                slot,
                attacker_id,
                hit_s,
                bolt_hit_s,
            } => {
                if let Some(h) = find(work, slot) {
                    h.attacker_id = attacker_id;
                    h.hit_s = hit_s;
                    h.bolt_hit_s = bolt_hit_s;
                    h.woken = true;
                }
            }
            Pending::Live { slot, live } => {
                if let Some(h) = find(work, slot) {
                    h.live = live;
                }
            }
            Pending::Tiered { slot, on } => {
                if let Some(h) = find(work, slot) {
                    h.tiered = on;
                    h.tier_wake = on; // its first tier think comes at once, not a beat later
                }
            }
        }
    }

    // A hosted driver as the readers see it: the state itself once the tick's job was handed over, else the launch's view.
    fn view<T>(&self, slot: i64, read: impl Fn(&HostedView) -> T) -> Option<T> {
        let slot = usize::try_from(slot).ok()?;
        match &self.work {
            Some(w) if self.handed_over => w.hosted.iter().find(|h| h.slot == slot).map(|h| {
                read(&HostedView {
                    slot: h.slot,
                    thinks: h.thinks,
                    dt: h.dt,
                    attack_target: h.attack_target,
                    out: h.out.clone(),
                    steps: h.steps,
                    since_think_s: h.since_think_s,
                    woken: h.woken,
                    near: h.near,
                })
            }),
            _ => self.mirror.iter().find(|v| v.slot == slot).map(read),
        }
    }

    // What the frame's readers see while the brains are away: every hosted driver's state, and the description and
    // path of every slot asked for since the last launch.
    pub(super) fn refresh_views(&mut self) {
        let asked: Vec<usize> = self.asked.drain().collect();
        self.describe_cache.clear();
        self.path_cache.clear();
        for at in asked {
            let dict = self.describe_now(at);
            self.describe_cache.insert(at, dict);
            let path = self.path_now(at);
            self.path_cache.insert(at, path);
        }
        let Some(work) = self.work.as_ref() else {
            return;
        };
        self.mirror
            .resize_with(work.hosted.len(), HostedView::default);
        for (v, h) in self.mirror.iter_mut().zip(work.hosted.iter()) {
            v.slot = h.slot;
            v.thinks = h.thinks;
            v.dt = h.dt;
            v.attack_target = h.attack_target;
            v.out.clear();
            v.out.extend_from_slice(&h.out);
            v.steps = h.steps;
            v.since_think_s = h.since_think_s;
            v.woken = h.woken;
            v.near = h.near;
        }
    }
}
