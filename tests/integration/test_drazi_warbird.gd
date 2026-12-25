extends "res://tests/integration/test_drazi_sunhawk.gd"
## The Drazi Warbird in the real main scene, held to all the Sunhawk is (its hull but for the stern): its class, its loadout's hull points,
## the beam from three barrels, a drive with no plume, the pods' jets, and a brain that brings its bow and every weapon to bear. Its shots
## take four fifths of what the Sunhawk's do.

const SHARE: float = 0.8


func type() -> StringName:
	return &"drazi_warbird"


func test_its_weapons_do_four_fifths_of_the_sunhawks_damage() -> void:
	for weapon: String in CapitalData.hull_entry(String(type()))["weapons"]:
		assert_almost_eq(CapitalData.weapon_damage_ratio(String(type()), weapon), SHARE * CapitalData.weapon_damage_ratio("drazi_sunhawk", weapon), 1e-4, weapon)
