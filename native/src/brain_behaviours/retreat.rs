//! The retreat: a damaged or outmatched pilot runs from the fight, and a civilian flees to shelter.
use godot::builtin::Vector3;

use crate::brain_maths::{self, FlightCmd};
use crate::civilian;
use crate::v3::{add, div_s, length, length_squared, maxf, minf, normalized, scale, snappedf, sub};

use super::steer::{Wish, detour, may_retreat, seek_velocity, stop_short};
use super::tick::{Percept, Tick};
use super::{Context, Describe, Profile, Ship};

pub(super) struct RetreatState {
    retreat_below: f64,
    speed_mps: f64,
    pub(super) retreat_within_m: f64,
    from_id: i64,
    from_range_m: f64,
    // The civilian flight: whether the last think saw a threat (its alarm spreads), until when an alarm keeps it
    // running, the alarm the last score heard (a row, -1 none), and the ship it runs to and whether it shelters there.
    pub(super) threatened: bool,
    panic_until_s: f64,
    alarm_row: i32,
    goal_id: i64,
    shelter: bool,
    // Whether a run to a station's far side is under way, and whether it began outside the station's cover (council
    // round 2, N1): only such a run goes on under the guns.
    station_run: bool,
    ran_from_outside: bool,
    // Fire that came close: the body that fired it, of any side, and until when it keeps a civilian running.
    scare_body: i64,
    scare_until_s: f64,
    // Until when a civilian keeps running from hostiles in sight after one last came near or hit it, so an
    // attacker swinging out for its next pass never turns it back onto its route.
    threat_until_s: f64,
    // An armed civilian: how many pursuers it will take on (0: it only runs), since when a hostile has been
    // inside its flee range, and whether it has turned on them.
    pub(super) fight_odds: f64,
    chased_since_s: f64,
    pub(super) standing: bool,
    // The station's all clear (M10-T160, Q178): whether the civilian is running now, the last threat it ran from (a
    // universe point), and whether a station's raised alert is what keeps it running.
    running: bool,
    last_threat_u: Option<[f64; 3]>,
    held: bool,
}

impl RetreatState {
    const EXTRA_MPS: f64 = 50.0;
    const SCORE_MIN: f64 = 0.85;
    /// How long an armed civilian runs before it turns on pursuers it has not shaken: it flees first.
    const FLEE_FIRST_S: f64 = 8.0;
    /// The share of its flee range a pursuer is still within when the run has not shaken it.
    const PURSUED_SHARE: f64 = 0.5;
    /// The hull it needs left to think a fight winnable.
    const FIGHT_HULL: f64 = 0.5;
    /// A hostile this many times its own size is no fight for it.
    const FIGHT_SIZE: f64 = 3.0;
    /// Below this much velocity left to change, a civilian's nose goes where it is heading rather than where it burns.
    const BURN_FACE_MPS: f64 = 5.0;

    pub(super) fn new(profile: &Profile) -> Self {
        RetreatState {
            retreat_below: profile.retreat_below,
            speed_mps: profile.cruise_mps + Self::EXTRA_MPS,
            retreat_within_m: 0.0,
            from_id: 0,
            from_range_m: -1.0,
            threatened: false,
            panic_until_s: f64::NEG_INFINITY,
            alarm_row: -1,
            goal_id: 0,
            shelter: false,
            station_run: false,
            ran_from_outside: false,
            scare_body: 0,
            scare_until_s: f64::NEG_INFINITY,
            threat_until_s: f64::NEG_INFINITY,
            fight_odds: 0.0,
            chased_since_s: f64::INFINITY,
            standing: false,
            running: false,
            last_threat_u: None,
            held: false,
        }
    }

    pub(super) fn retune(&mut self, profile: &Profile) {
        self.retreat_below = profile.retreat_below;
        self.speed_mps = profile.cruise_mps + Self::EXTRA_MPS;
        self.retreat_within_m = profile.retreat_within_m;
        self.fight_odds = profile.fight_odds;
    }

    pub(super) fn reset(&mut self) {
        self.threatened = false;
        self.panic_until_s = f64::NEG_INFINITY;
        self.alarm_row = -1;
        self.goal_id = 0;
        self.shelter = false;
        self.station_run = false;
        self.ran_from_outside = false;
        self.scare_body = 0;
        self.scare_until_s = f64::NEG_INFINITY;
        self.threat_until_s = f64::NEG_INFINITY;
        self.chased_since_s = f64::INFINITY;
        self.standing = false;
        self.running = false;
        self.last_threat_u = None;
        self.held = false;
    }

    // Whether an armed civilian turns on its pursuers this think. It flees first: only after `FLEE_FIRST_S` with
    // an armed hostile inside its flee range, and that hostile still close or hitting it, is it pursued. The fight is
    // winnable against no more of them than its odds, none far bigger than itself, with its hull mostly whole.
    fn stands(&mut self, tick: &Tick) -> bool {
        if self.fight_odds <= 0.0 || self.retreat_within_m <= 0.0 {
            return false;
        }
        let p = &tick.p;
        let own_radius = tick.rows.radii[tick.own_row];
        let mut near = 0.0;
        let mut nearest = f64::INFINITY;
        let mut outmatched = false;
        for h in 0..tick.lists.hostiles.len() {
            let d = tick.lists.ranges[h];
            let row = tick.hostile_row(h);
            if d > self.retreat_within_m || tick.rows.is_civilian(row) {
                continue;
            }
            near += 1.0;
            nearest = minf(nearest, d);
            outmatched |= tick.rows.surface(row).is_some() || tick.rows.radii[row] > Self::FIGHT_SIZE * own_radius;
        }
        if near == 0.0 {
            // Shaken off: the next chase starts with a run again.
            self.chased_since_s = f64::INFINITY;
            self.standing = false;
            return false;
        }
        self.chased_since_s = minf(self.chased_since_s, p.now_s);
        let hit = p.now_s - p.last_bolt_hit_s <= brain_maths::PROVOKED_S;
        let pursued = p.now_s - self.chased_since_s >= Self::FLEE_FIRST_S
            && (self.standing || hit || nearest <= self.retreat_within_m * Self::PURSUED_SHARE);
        let winnable = !outmatched && near <= self.fight_odds && p.hull_fraction >= Self::FIGHT_HULL;
        self.standing = pursued && winnable;
        self.standing
    }

    pub(super) fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let score = self.score_now(tick, ctx);
        // A retreat that scores nothing ends, and its shelter with it.
        if score <= 0.0 {
            self.shelter = false;
            self.station_run = false;
            self.ran_from_outside = false;
            self.running = false;
            self.last_threat_u = None;
            self.held = false;
        }
        score
    }

    fn score_now(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        // Past its carrier's reach the way out of a fight is home.
        if !may_retreat(ctx) || ctx.out_of_reach {
            return 0.0;
        }
        let civilian = tick.own_civilian();
        // A civilian runs on its people's alarm too, with no threat of its own in sight, and from whoever's fire
        // came close, hostile or not; and keeps running while its attackers are in sight.
        let panicked = civilian && (self.panicked(tick) | self.attacked(tick));
        let stands = civilian && self.stands(tick);
        let scared = civilian && self.scared_by(tick) >= 0;
        // Under the guns of a station that shelters it a civilian keeps its course against raiders: a docking lane
        // is no place to turn. A friend's fire close by still frightens it: the guns do not answer that. One that began its
        // run to the station's far side outside the cover keeps running: its way round the hull passes under the guns.
        if civilian && !self.ran_from_outside && civilian::under_cover(&tick.civilian_view(0.0, self.speed_mps, 0.0)) {
            return if scared { Self::SCORE_MIN } else { 0.0 };
        }
        // A civilian that fled within a station's raised alert waits for the station's all clear (Q178), not its own: it
        // keeps running or sheltering until the alert ends, whatever made it flee.
        self.held = civilian && self.running && tick.in_station_alert();
        let panicked = panicked || scared || self.held;
        if tick.lists.hostiles.is_empty() {
            return if panicked { Self::SCORE_MIN } else { 0.0 };
        }
        let hull = tick.p.hull_fraction;
        let mut low = 0.0;
        if self.retreat_below > 0.0 && hull < self.retreat_below {
            low = Self::SCORE_MIN + (1.0 - Self::SCORE_MIN) * (1.0 - hull / self.retreat_below);
        }
        if stands {
            return low;
        }
        if self.retreat_within_m > 0.0 && low < Self::SCORE_MIN {
            for &d in &tick.lists.ranges {
                if d <= self.retreat_within_m {
                    return Self::SCORE_MIN;
                }
            }
        }
        if panicked && low < Self::SCORE_MIN {
            return Self::SCORE_MIN;
        }
        low
    }

    // Whether a civilian is still running from an attack: a hostile within its flee range, or a hit, holds it
    // `PANIC_HOLD_S` on, as long as a hostile stays in sight.
    fn attacked(&mut self, tick: &Tick) -> bool {
        let p = &tick.p;
        let mut until = p.last_bolt_hit_s + civilian::PANIC_HOLD_S;
        if self.retreat_within_m > 0.0 && tick.lists.ranges.iter().any(|&d| d <= self.retreat_within_m) {
            until = maxf(until, p.now_s + civilian::PANIC_HOLD_S);
        }
        self.threat_until_s = maxf(self.threat_until_s, until);
        !tick.lists.hostiles.is_empty() && p.now_s < self.threat_until_s
    }

    // A civilian's burn toward `v_des`: its nose on the change of velocity, so the main engine does what a
    // freighter's weak thrusters cannot, every thruster helping while it turns.
    pub(super) fn burn(cmd: &mut FlightCmd, p: &Percept, ship: &Ship, v_des: Vector3, fallback: Vector3, wish: &mut Wish) {
        let dv = sub(v_des, p.velocity);
        let nose = if f64::from(length(dv)) > Self::BURN_FACE_MPS {
            dv
        } else if f64::from(length(v_des)) > 1.0 {
            v_des
        } else {
            fallback
        };
        cmd.rot = brain_maths::face(&p.basis, nose, ship.capability.rate_max, brain_maths::K_FACE);
        seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
    }

    // Notes fire that came close from `body` at `now_s`: the civilian runs from it for `PANIC_HOLD_S`.
    pub(super) fn scare(&mut self, body: i64, now_s: f64) {
        self.scare_body = body;
        self.scare_until_s = now_s + civilian::PANIC_HOLD_S;
    }

    // The row of the ship whose close fire still frightens this civilian, when it is among the contacts; else -1.
    fn scared_by(&self, tick: &Tick) -> i32 {
        if self.scare_body == 0 || tick.p.now_s >= self.scare_until_s {
            return -1;
        }
        tick.contacts
            .iter()
            .copied()
            .find(|&r| tick.rows.body_ids[r as usize] == self.scare_body)
            .unwrap_or(-1)
    }

    // Whether an alarm keeps this civilian running: one heard now (it holds `PANIC_HOLD_S` on), or one heard lately.
    fn panicked(&mut self, tick: &Tick) -> bool {
        self.alarm_row = civilian::nearest_alarm(&tick.civilian_view(0.0, self.speed_mps, 0.0), tick.alarmed);
        if self.alarm_row >= 0 {
            self.panic_until_s = tick.p.now_s + civilian::PANIC_HOLD_S;
        }
        tick.p.now_s < self.panic_until_s
    }

    pub(super) fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        self.running = true;
        let mut away = Vector3::ZERO;
        let mut threat: i32 = -1;
        self.from_id = 0;
        self.from_range_m = f64::INFINITY;
        self.goal_id = 0;
        self.shelter = false;
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let off = sub(p.position, tick.rows.positions[row]);
            let d = maxf(f64::from(length(off)), 1.0);
            away = add(away, div_s(off, (d * d) as f32));
            if d < self.from_range_m {
                self.from_range_m = d;
                self.from_id = tick.rows.ids[row];
                threat = row as i32;
            }
        }
        // No hostile in sight, but someone's fire came close: that ship is the threat.
        if threat < 0 && tick.own_civilian() {
            threat = self.scared_by(tick);
            if let Ok(t) = usize::try_from(threat) {
                let off = sub(p.position, tick.rows.positions[t]);
                self.from_range_m = maxf(f64::from(length(off)), 1.0);
                self.from_id = tick.rows.ids[t];
                away = off;
            }
        }
        self.threatened = threat >= 0;
        if let Ok(t) = usize::try_from(threat) {
            self.last_threat_u = Some(p.pose().universe_of(tick.rows.positions[t]));
        }
        // Held by a station's alert with no threat or alarm in sight: it runs as from the last threat it saw.
        let remembered = match (threat < 0 && self.held && self.alarm_row < 0, self.last_threat_u) {
            (true, Some(u)) => Some(p.local_of(u)),
            _ => None,
        };
        if let Some(at) = remembered {
            away = sub(p.position, at);
        }
        if f64::from(length_squared(away)) < 1e-18 {
            away = p.forward;
        }
        let dir = normalized(away);
        // A civilian runs to its people; every other ship, and a civilian with nobody to run to, straight away.
        let brake = ship.capability.a_retro;
        let flight = if !tick.own_civilian() {
            None
        } else if let Ok(t) = usize::try_from(threat) {
            let mut view = tick.civilian_view(ship.radius, self.speed_mps, brake);
            view.shun = threat; // never to the ship it runs from, were it of its own people
            civilian::flee_from(&view, dir, tick.rows.positions[t])
        } else if let Some(at) = remembered {
            civilian::flee_from(&tick.civilian_view(ship.radius, self.speed_mps, brake), dir, at)
        } else if self.held && self.alarm_row < 0 {
            None // nothing to run from or to: it holds where it is
        } else {
            Some(civilian::flee_alarm(
                &tick.civilian_view(ship.radius, self.speed_mps, brake),
                self.alarm_row,
            ))
        };
        let station_run = flight
            .as_ref()
            .is_some_and(|f| f.shelter && usize::try_from(f.goal).is_ok_and(|g| civilian::of_station(tick.rows, g)));
        if station_run && !self.station_run {
            self.ran_from_outside = !civilian::under_cover(&tick.civilian_view(0.0, self.speed_mps, 0.0));
        } else if !station_run {
            self.ran_from_outside = false;
        }
        self.station_run = station_run;
        let Some(flight) = flight else {
            if tick.own_civilian() {
                // Held with nobody to run to, it stops and waits for the all clear; otherwise it runs straight away.
                let speed = if self.held && threat < 0 { 0.0 } else { self.speed_mps as f32 };
                let v = stop_short(tick, ship, scale(dir, speed));
                Self::burn(cmd, p, ship, v, dir, wish);
                return;
            }
            cmd.rot =
                brain_maths::face(&p.basis, dir, ship.capability.rate_max, brain_maths::K_FACE);
            seek_velocity(
                cmd,
                p,
                &ship.capability,
                scale(dir, self.speed_mps as f32),
                false,
                wish,
            );
            return;
        };
        let mut velocity = flight.velocity;
        if let Ok(g) = usize::try_from(flight.goal) {
            self.goal_id = tick.rows.ids[g];
            self.shelter = flight.shelter;
            // A big hull's far side is reached round it, never through it.
            if flight.shelter
                && tick.rows.surface(g).is_some()
                && let Some(round) = detour(tick, ship, flight.point, self.speed_mps)
            {
                velocity = round;
            }
        }
        // However it runs, never faster at a big hull than it can stop from before the skin.
        let velocity = stop_short(tick, ship, velocity);
        Self::burn(cmd, p, ship, velocity, dir, wish);
    }

    pub(super) fn describe(&self, d: &mut Describe) {
        d.state = if self.shelter {
            "shelter".to_string()
        } else if self.goal_id != 0 {
            "to_kin".to_string()
        } else {
            "extend".to_string()
        };
        d.names.push(("from", self.from_id));
        if self.held {
            d.flags.push(("held", true));
        }
        if self.goal_id != 0 {
            d.names.push(("goal", self.goal_id));
        }
        d.numbers.push((
            "range_m",
            if self.from_range_m < f64::INFINITY && self.from_range_m >= 0.0 {
                snappedf(self.from_range_m, 1.0)
            } else {
                -1.0
            },
        ));
    }
}
