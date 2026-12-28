extends "res://tests/integration/drazi_hawk_steps.gd"
## The Drazi Warbird in the real main scene, held to all a Drazi hawk is (`drazi_hawk_steps.gd`): its class, its loadout's hull points,
## the beam from three barrels, a drive with no plume, the pods' jets, and a brain that brings its bow and every weapon to bear.


func type() -> StringName:
	return &"drazi_warbird"


# Nose to nose with a Sunhawk it is the stronger ship: its beam and its plasma cannons take more, its missiles are lighter.
func test_its_guns_hit_harder_than_the_sunhawks_and_its_missiles_do_not() -> void:
	for weapon: StringName in [&"drazi_particle_beam", &"drazi_plasma_medium", &"drazi_missile"]:
		var spec: WeaponSpec = WeaponSpec.of_weapon(weapon)
		var more: float = BeamMounts.damage_scale(type(), spec) - BeamMounts.damage_scale(&"drazi_sunhawk", spec)
		assert_eq(more > 0.0, weapon != &"drazi_missile", "%s: %+.2f times" % [weapon, more])
