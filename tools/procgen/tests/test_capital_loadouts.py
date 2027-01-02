"""Weapons and loadouts (M10-T03, Q53; ``data/capitals/loadouts.json``): the file the hull tasks build their weapon mounts to
and T12 to T16 read their numbers from stays whole. Light on purpose: each hull task adds its own manifest-against-loadout
check."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

from tools.procgen.core import loadout

ROOT = Path(__file__).resolve().parents[3]
LOADOUTS = ROOT / "data" / "capitals" / "loadouts.json"
CATALOGUE = ROOT / "data" / "ships" / "catalogue.json"
JUMPS = ("own", "gate", "shimmer", "none")
MINES = (None, "energy")  # only the G'Quan lays mines in battle


# The warships that carry warships: the Drakh carrier on its racks, and the exile warship, which comes apart into three.
WARSHIPS_ABOARD = {("drakh_carrier", "drakh_raider"), ("varn_exile", "varn_exile_corner"), ("varn_exile", "varn_exile_bridge")}


class LoadoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.data = json.loads(LOADOUTS.read_text())
        cls.weapons = cls.data["weapons"]
        cls.hulls = cls.data["hulls"]

    def test_every_weapon_has_a_declared_kind_and_trait(self) -> None:
        for wid, spec in self.weapons.items():
            self.assertIn(spec["kind"], self.data["kinds"], wid)
            self.assertIn(spec.get("trait"), [None, *self.data["traits"]], wid)
            if spec["kind"] != "mine_prox":  # a scenario mine is laid, not fired
                self.assertGreater(spec["cycle_s"], 0.0, wid)

    def test_every_hull_names_declared_weapons_and_a_class(self) -> None:
        for hid, hull in self.hulls.items():
            self.assertIn(hull["class"], self.data["classes"], hid)
            self.assertGreater(hull["hull"], 0, hid)
            self.assertIn(hull["jump"], JUMPS, hid)
            self.assertIn(hull["lays_mines"], MINES, hid)
            for group in ("weapons", "interceptors"):
                for wid, count in hull[group].items():
                    self.assertIn(wid, self.weapons, f"{hid}: {wid}")
                    self.assertGreater(count, 0, f"{hid}: {wid}")
            for wid in hull["interceptors"]:
                self.assertEqual(self.weapons[wid]["kind"], "interceptor", f"{hid}: {wid}")

    def test_launches_name_fighters_or_small_craft_with_entries(self) -> None:
        for hid, hull in self.hulls.items():
            for craft, count in hull["launches"].items():
                self.assertGreater(count, 0, hid)
                if craft == "starfury_ally":  # the catalogue's pooled Starfury, no loadout row of its own
                    continue
                self.assertIn(craft, self.hulls, f"{hid} launches {craft}")
                if (hid, craft) in WARSHIPS_ABOARD:
                    continue
                self.assertIn(self.hulls[craft]["class"], ("fighter", "small_craft"), f"{hid} launches {craft}")

    def test_a_hulls_own_weapon_damage_names_a_weapon_it_carries(self) -> None:
        for hid, hull in self.hulls.items():
            for wid, damage in hull.get("weapon_damage", {}).items():
                self.assertIn(wid, hull["weapons"], hid)
                self.assertGreater(damage, 0.0, f"{hid}: {wid}")
                self.assertGreater(self.weapons[wid]["damage"], 0.0, f"{hid}: {wid} has a damage to stand in for")

    def test_the_vorchans_guns_and_the_iis_every_weapon_at_one_point_eight(self) -> None:
        small, big = self.hulls["centauri_vorchan"], self.hulls["centauri_vorchan_ii"]
        self.assertEqual(small["weapons"], {"centauri_plasma_accelerator": 2, "centauri_light_particle": 6})
        self.assertEqual(big["weapons"], small["weapons"])
        self.assertNotIn("weapon_damage", small)
        self.assertEqual(self.weapons["centauri_plasma_accelerator"]["burst"], 4)
        self.assertEqual(set(big["weapon_damage"]), set(big["weapons"]))
        for wid, damage in big["weapon_damage"].items():
            self.assertAlmostEqual(damage, 1.8 * self.weapons[wid]["damage"], msg=wid)
        self.assertEqual((small["hull"], big["hull"]), (9000, 15400))
        self.assertEqual((small["jump"], big["jump"]), ("gate", "own"))

    def test_a_hulls_pick_lists_name_weapons_it_carries(self) -> None:
        for hid, hull in self.hulls.items():
            for key in ("spread_targets", "capitals_only", "held_beams", "on_trigger", "swinging_beams", "in_sequence"):
                for wid in hull.get(key, []):
                    self.assertIn(wid, hull["weapons"], f"{hid}: {key}")
        for hid in ("centauri_vorchan", "centauri_vorchan_ii"):
            self.assertEqual(self.hulls[hid]["spread_targets"], ["centauri_light_particle"], hid)
            self.assertEqual(self.hulls[hid]["capitals_only"], ["centauri_plasma_accelerator"], hid)

    def test_the_hulls_that_ask_to_fight_bow_on(self) -> None:
        asked = {hid: hull["fights_bow_on"] for hid, hull in self.hulls.items() if "fights_bow_on" in hull}
        self.assertEqual(asked, {"ea_omega": True, "centauri_primus": True, "centauri_primus_driver": True, "isa_whitestar": True, "isa_victory": True, "narn_gquan": True, "drakh_raider": True, "drazi_sunhawk": True,
                                 "drazi_stormfalcon": True, "drazi_warbird": True, "varn_exile": True, "varn_exile_corner": True, "varn_exile_bridge": True})

    def test_the_white_star_alone_holds_its_beam(self) -> None:
        held = {hid: hull["held_beams"] for hid, hull in self.hulls.items() if "held_beams" in hull}
        self.assertEqual(held, {"isa_whitestar": ["isa_neutron_laser"]})
        self.assertTrue(self.weapons["isa_neutron_laser"]["kind"].startswith("beam_"))

    def test_every_battlecrabs_and_the_big_vorlon_ships_beams_swing_to_the_target_their_pilot_selects(self) -> None:
        for hid, hull in self.hulls.items():
            if hid.startswith("shadow_battlecrab"):
                self.assertEqual(hull.get("swinging_beams"), ["ancient_slicer"], hid)
        self.assertEqual(self.hulls["vorlon_destroyer"].get("swinging_beams"), ["ancient_lance_small"])
        self.assertEqual(self.hulls["vorlon_heavy_cruiser"].get("swinging_beams"), ["ancient_lance"])
        for hid, hull in self.hulls.items():
            for wid in hull.get("swinging_beams", []):
                self.assertTrue(self.weapons[wid]["kind"].startswith("beam_"), f"{hid}: {wid}")

    def test_the_primus_has_its_eight_turrets_and_no_beam_each_with_a_target_of_its_own(self) -> None:
        primus = self.hulls["centauri_primus"]
        self.assertEqual(primus["weapons"], {"centauri_ion_cannon": 4, "centauri_light_particle": 4})
        self.assertEqual(primus["spread_targets"], list(primus["weapons"]))
        self.assertEqual([self.weapons[wid]["role"] for wid in primus["weapons"]], ["ac", "af"], "the big capitals first, the small fighters first")
        self.assertEqual((primus["hull"], primus["jump"], primus["interceptors"], primus["launches"]), (44000, "own", {}, {}))

    def test_the_primus_with_the_mass_driver_is_a_primus_less_two_small_turrets(self) -> None:
        plain, driver = self.hulls["centauri_primus"], self.hulls["centauri_primus_driver"]
        self.assertEqual(driver["weapons"], {"centauri_ion_cannon": 4, "centauri_light_particle": 2})
        self.assertEqual(driver["hull"], plain["hull"] + 3000, "the driver brings its own points")
        for key in ("jump", "interceptors", "launches", "spread_targets", "fights_bow_on"):
            self.assertEqual(driver[key], plain[key], key)

    def test_the_sharlin_has_beams_alone_big_ones_for_capitals_and_small_ones_for_fighters(self) -> None:
        sharlin = self.hulls["minbari_sharlin"]
        self.assertEqual(sharlin["weapons"], {"minbari_neutron_cannon": 6, "minbari_fusion_cannon": 13}, "12 small ones and the dish")
        big, small = (self.weapons[wid] for wid in sharlin["weapons"])
        self.assertEqual([(w["kind"], w["role"], w["range_m"]) for w in (big, small)], [("beam_pulsed", "ac", 9000), ("beam_pulsed", "af", 3000)])
        self.assertGreater(big["cycle_s"], small["cycle_s"], "the big ones recharge more slowly")
        self.assertNotIn("minbari_em_pulse", self.weapons)
        self.assertEqual((sharlin["interceptors"], sharlin["launches"], sharlin["jump"]), ({}, {"minbari_nial": 15}, "own"))

    def test_the_explorer_is_unarmed_and_has_two_dozen_starfuries(self) -> None:
        ship = self.hulls["ea_explorer"]
        self.assertEqual((ship["weapons"], ship["interceptors"], ship["launches"]), ({}, {}, {"starfury_ally": 24}))

    def test_the_gquan_has_its_ahead_weapons_and_racks_and_a_dozen_or_two_frazi(self) -> None:
        gquan = self.hulls["narn_gquan"]
        self.assertEqual(gquan["weapons"], {"narn_heavy_laser": 2, "narn_twin_particle": 2, "narn_energy_mine": 2}, "no turret of its own")
        self.assertEqual((gquan["launches"], gquan["chance_fighters"]), ({"narn_frazi": 24}, [12, 24]))
        for hid, hull in self.hulls.items():
            for count in hull.get("chance_fighters", []):
                self.assertLessEqual(count, sum(hull["launches"].values()), hid)

    def test_the_stormfalcon_has_its_models_guns_at_its_planned_strength(self) -> None:
        falcon = self.hulls["drazi_stormfalcon"]
        self.assertEqual(falcon["weapons"], {"drazi_solar_cannon": 1, "drazi_heavy_particle": 4, "drazi_plasma_medium": 4}, "the model's own guns")
        self.assertEqual((falcon["interceptors"], falcon["launches"], falcon["jump"]), ({"drazi_interceptor": 1}, {"drazi_sky_serpent": 13}, "own"))
        self.assertEqual((falcon["damage_scale"], falcon["weapon_damage"]), (2.0, {"drazi_heavy_particle": 13.125}))

    def test_the_warbird_has_the_sunhawks_guns_and_is_the_stronger_ship(self) -> None:
        hawk, bird = self.hulls["drazi_sunhawk"], self.hulls["drazi_warbird"]
        self.assertEqual((bird["weapons"], bird["class"], bird["jump"], bird["launches"]), (hawk["weapons"], hawk["class"], hawk["jump"], {}))
        for weapon in ("drazi_particle_beam", "drazi_plasma_medium"):
            hers = hawk.get("weapon_damage", {}).get(weapon, self.data["weapons"][weapon]["damage"]) * hawk.get("damage_scale", 1.0)
            self.assertGreater(bird["weapon_damage"][weapon] * bird.get("damage_scale", 1.0), hers, weapon)
        self.assertGreater(bird["hull"], hawk["hull"])

    def _of_one_beam(self, hid: str, wid: str) -> tuple[float, float]:
        """What one of a hull's beams does to a capital: hull points a shot, and a second with its recharge counted."""
        hull, weapon = self.hulls[hid], self.weapons[wid]
        own = hull.get("weapon_damage", {}).get(wid, weapon["damage"]) * weapon.get("barrels", 1)
        shot = hull["damage_scale"] * (own + weapon.get("beam_dps", 0.0) * weapon.get("beam_on_s", 0.0))
        return shot, shot / weapon["cycle_s"]

    def test_a_shot_of_each_victory_beam_is_stronger_than_a_white_stars_or_a_sharlins(self) -> None:
        self.assertEqual(self.hulls["isa_victory"]["weapons"]["isa_fusion_beam"], 8, "four ahead and four astern")
        shot, a_second = self._of_one_beam("isa_victory", "isa_fusion_beam")
        for hid, wid in (("isa_whitestar", "isa_neutron_laser"), ("minbari_sharlin", "minbari_neutron_cannon")):
            other = self._of_one_beam(hid, wid)
            self.assertGreater(shot, other[0], f"{hid}: a shot")
        # The White Star's one beam is its two joined, and recharges four times as fast: by the second it does more.
        self.assertGreater(a_second, self._of_one_beam("minbari_sharlin", "minbari_neutron_cannon")[1], "a second")

    def test_the_victorys_big_gun_destroys_every_hull_but_the_mightiest(self) -> None:
        gun = self.weapons["isa_main_gun"]
        self.assertEqual((self.hulls["isa_victory"]["weapons"]["isa_main_gun"], gun["blackout_s"], gun["hold_s"], gun["range_m"]), (1, 60.0, 0.6, 12000))
        ships = {hid: hull for hid, hull in self.hulls.items() if "moored" not in hull}  # a station is no ship: it outlasts one shot
        self.assertEqual({hid for hid, hull in ships.items() if hull["hull"] > gun["damage"]}, {"vorlon_heavy_cruiser"})
        self.assertEqual([wid for wid, weapon in self.weapons.items() if "blackout_s" in weapon], ["isa_main_gun"])

    def test_a_victory_turret_has_a_beam_and_two_interceptor_barrels(self) -> None:
        victory, beam = self.hulls["isa_victory"], self.weapons["isa_turret_beam"]
        self.assertEqual((victory["weapons"]["isa_turret_beam"], victory["interceptors"]), (15, {"isa_interceptor": 15}))
        self.assertEqual((beam["kind"], beam["role"], beam["range_m"]), ("beam_pulsed", "af", 3000))
        self.assertEqual(self.weapons["isa_interceptor"]["barrels"], 2)

    def test_the_warlock_carries_its_gun_plan_on_the_models_turrets(self) -> None:
        warlock = self.hulls["ea_warlock"]
        self.assertEqual(warlock["weapons"], {"ea_particle_cannon_heavy": 2, "ea_torpedo": 2, "ea_railgun": 6, "ea_plasma_medium": 6, "ea_particle_cannon_light": 12},
                         "two particle cannons, a torpedo pod a side, twelve big turrets and twelve small cannons")
        self.assertEqual((warlock["interceptors"], warlock["jump"], warlock["hull"]), ({"ea_interceptor": 12}, "own", 53000))
        self.assertEqual(warlock["launches"], {"starfury_ally": 12, "ea_shuttle": 2}, "twelve fighters from the bow bay and a shuttle a flank bay")
        light = self.weapons["ea_particle_cannon_light"]
        self.assertEqual((light["kind"], light["role"]), ("bolt_light", "af"), "the small cannons take fighters first")

    def test_every_catalogued_capital_has_an_entry(self) -> None:
        ships = json.loads(CATALOGUE.read_text())["ships"]
        for ship in ships:
            if ship.get("role") in ("capital", "station", "platform"):
                self.assertIn(ship["id"], self.hulls, ship["id"])

    def test_the_maintainers_answers_hold(self) -> None:
        h = self.hulls
        self.assertEqual(h["ea_omega"]["launches"]["starfury_ally"], 32)
        self.assertEqual(h["ea_nova"]["class"], "dreadnought")
        self.assertEqual(h["ea_nova"]["launches"]["starfury_ally"], 24)
        # Q71: no beams on the Nova; the 4 blocked midship pods as interceptors. The rebuilt hull: 4 fixed pulse cannon pairs ahead
        # and 10 turning ones (the hangar block's, the four fore and the four aft), at three quarters of a fixed one's damage.
        self.assertEqual(h["ea_nova"]["weapons"], {"ea_pulse_cannon_fixed": 4, "ea_pulse_cannon_swivel": 10})
        swivel, fixed = self.weapons["ea_pulse_cannon_swivel"], self.weapons["ea_pulse_cannon_fixed"]
        self.assertEqual(swivel["damage"], 0.75 * fixed["damage"])
        self.assertEqual({k: swivel[k] for k in ("role", "cycle_s", "barrels", "speed_mps", "range_m")},
                         {k: fixed[k] for k in ("role", "cycle_s", "barrels", "speed_mps", "range_m")})
        self.assertEqual(h["ea_nova"]["interceptors"], {"ea_interceptor_pod": 4})
        self.assertNotIn("ea_sweep_beam_nova", self.weapons)
        self.assertEqual(self.weapons["ea_pulse_cannon_fixed"]["kind"], "bolt_fixed")
        self.assertEqual(h["ea_panama"]["weapons"], {})
        self.assertEqual({k for k, v in h.items() if v["lays_mines"]}, {"narn_gquan"})
        self.assertNotIn("pierce", self.data["traits"])
        self.assertNotIn("trait", self.weapons["centauri_ion_cannon"])


class ManifestCheckTests(unittest.TestCase):
    """``core/loadout.problems``: a built hull's mounts and bays against its row (each hull task's check, M10-T21 on)."""

    LOADOUTS = {
        "weapons": {"gun": {"kind": "bolt_medium"}, "beam": {"kind": "beam_sustained"}, "pd": {"kind": "interceptor"}},
        "hulls": {"ship": {"weapons": {"gun": 2, "beam": 1}, "interceptors": {"pd": 1}, "launches": {"starfury_ally": 4}}},
    }

    @staticmethod
    def built(**changes: object) -> dict:
        hp = {"weapons": [{"name": "g1", "kind": "turret", "weapon": "gun"}, {"name": "g2", "kind": "turret", "weapon": "gun"},
                          {"name": "b", "kind": "beam", "weapon": "beam"}, {"name": "p", "kind": "interceptor", "weapon": "pd"}],
              "bays": [{"name": "bay", "craft": "starfury_ally", "capacity": 4}]}
        hp.update(changes)
        return hp

    def test_a_hull_built_to_its_row_has_no_problems(self) -> None:
        self.assertEqual(loadout.problems(self.built(), self.LOADOUTS, "ship"), [])

    def test_each_kind_of_difference_is_named(self) -> None:
        self.assertEqual(loadout.problems(self.built(), self.LOADOUTS, "other"), ["other: no loadout row"])
        short = self.built(weapons=self.built()["weapons"][1:])
        self.assertIn("weapons built", loadout.problems(short, self.LOADOUTS, "ship")[0])
        wrong = self.built(weapons=[{**w, "kind": "turret"} for w in self.built()["weapons"]])
        self.assertTrue(any("needs a beam" in p for p in loadout.problems(wrong, self.LOADOUTS, "ship")))
        unnamed = self.built(weapons=[{"name": "x", "kind": "turret"}, *self.built()["weapons"]])
        self.assertIn("mount 'x' names no weapon", loadout.problems(unnamed, self.LOADOUTS, "ship"))
        small = self.built(bays=[{"name": "bay", "craft": "starfury_ally", "capacity": 2}])
        self.assertIn("bays launch", loadout.problems(small, self.LOADOUTS, "ship")[0])

    def test_fighters_on_cradles_count_and_a_visitors_bay_does_not(self) -> None:
        """The strike carrier: its fighters ride pads outside the hull, and its one bay holds no craft of its own."""
        pads = [{"name": f"pad_{k}", "craft": "starfury_ally"} for k in range(6)]
        visitors = {"name": "dock", "craft": "liner", "berth_craft": ["liner", "shuttle"], "capacity": 1, "visitors_only": True}
        built = self.built(bays=[visitors], cradles=pads)
        self.assertEqual(loadout.problems(built, self.LOADOUTS, "ship"), [], "four fighters on six pads: a hull may carry fewer than it has pads for")
        self.assertIn("bays launch", loadout.problems(self.built(bays=[visitors], cradles=pads[:3]), self.LOADOUTS, "ship")[0])
        own = {**visitors, "visitors_only": False}
        self.assertIn("bays launch", loadout.problems(self.built(bays=[own], cradles=pads), self.LOADOUTS, "ship")[0])

    def test_a_craft_only_the_berths_name_is_a_visitor(self) -> None:
        """The Sharlin's bays: they launch the ship's own fighters, and a shuttle berths there too."""
        shared = {"name": "bay", "craft": "starfury_ally", "capacity": 4, "berths": 1, "berth_craft": ["shuttle"], "visitors": True}
        self.assertEqual(loadout.problems(self.built(bays=[shared]), self.LOADOUTS, "ship"), [])

    def test_a_berth_that_names_no_craft_holds_none_of_the_hulls_own(self) -> None:
        """The Asimov's third berth: any visitor's."""
        bay = {"name": "bay", "craft": "starfury_ally", "capacity": 2, "berths": 3, "berth_craft": ["starfury_ally", "starfury_ally", ""], "visitors": True}
        self.assertEqual(loadout.problems(self.built(bays=[bay, {**bay, "name": "other"}]), self.LOADOUTS, "ship"), [])

    def test_a_lane_all_the_fighters_of_a_bay_leave_by_counts_them_all(self) -> None:
        """The G'Quan's halls: one lane out, for every fighter the hall holds."""
        hall = {"name": "bay", "craft": "starfury_ally", "capacity": 4, "berths": 1, "berth_craft": ["starfury_ally"]}
        self.assertEqual(loadout.problems(self.built(bays=[hall]), self.LOADOUTS, "ship"), [])
        self.assertIn("bays launch", loadout.problems(self.built(bays=[{**hall, "capacity": 3}]), self.LOADOUTS, "ship")[0])

    def test_a_fixed_gun_turns_no_further_than_its_arc(self) -> None:
        data = {"weapons": {"bow": {"kind": "bolt_fixed"}, "gimbal": {"kind": "bolt_fixed", "arc_deg": 16}},
                "hulls": {"ship": {"weapons": {"bow": 1, "gimbal": 1}, "interceptors": {}, "launches": {}}}}
        mounts = [{"name": "f", "kind": "turret", "weapon": "bow", "traverse_deg": 0.0}, {"name": "g", "kind": "turret", "weapon": "gimbal", "traverse_deg": 8.0}]
        self.assertEqual(loadout.problems({"weapons": mounts}, data, "ship"), [])
        turning = [{**mounts[0], "traverse_deg": 180.0}, mounts[1]]
        self.assertTrue(any("traverses 180.0 deg" in p for p in loadout.problems({"weapons": turning}, data, "ship")))

    def test_every_loadout_weapon_kind_has_a_mount(self) -> None:
        data = loadout.read()
        mounted = set(loadout.MOUNT_FOR_KIND)
        for wid, spec in data["weapons"].items():
            if spec["kind"] not in ("mine_prox", "fighter_gun"):  # a scenario mine and a fighter's gun stand on no capital mount
                self.assertIn(spec["kind"], mounted, wid)


if __name__ == "__main__":
    unittest.main()
