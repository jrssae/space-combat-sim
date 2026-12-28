class_name CapitalPost
extends Node
## What makes a hull of the capital framework a platform that holds its place: one whose loadout says `post`. It is built, hit, pushed and shot
## from as any `CapitalShip`, a real body with a helm, but it has no crew and goes nowhere: a ram or a blast pushes it off, and its thrusters
## bring it back to where it was put, lying as it was put (`native/src/capital_helm/post.rs`). Its brain only picks its target and turns the
## whole hull onto it (`capital_brain/on_post.rs`); one whose guns turn all round by themselves only leans, for a target higher or lower
## than its loadout's `post_leans_past_deg`. It never closes, runs, jumps, makes room, joins a fleet or takes an order.
##
## Console: `platform` (`PlatformConsole`); the `capital` command and provider count it among the capitals.

const NODE_NAME: String = "Post"
## Every hull on a post in play.
const GROUP: StringName = &"capital_posts"

var ship: CapitalShip = null
## Its place, and how it lies there with nothing to fight; null until it is in play.
var place: UniversePos = null
var lies: Basis = Basis.IDENTITY


## Gives `p_ship` a post when its loadout says so; null for every other hull.
static func add_to(p_ship: CapitalShip) -> CapitalPost:
	if not bool(CapitalData.hull_entry(String(p_ship.type_id)).get("post", false)):
		return null
	var made := CapitalPost.new()
	made.name = NODE_NAME
	made.ship = p_ship
	p_ship.add_child(made)
	return made


func _enter_tree() -> void:
	add_to_group(GROUP)


## The place it has now is its post from here on, at rest with the World (its helm must have joined the core).
func take(world: WorldFrame) -> void:
	place = world.to_universe(ship.global_position)
	lies = ship.global_basis.orthonormalized()
	ship.cruise_velocity = world.rest_velocity()
	var core: Object = _core()
	if core != null:  # the core measures from the anchor itself, the World's places from where the scenario starts beside it
		var off: PackedFloat64Array = world.anchor_offset
		core.capital_set_post(ship.get_instance_id(), place.x + off[0], place.y + off[1], place.z + off[2], lies)
		core.capital_post_rolls(ship.get_instance_id(), CapitalGunArcs.launchers_turn_about(CapitalGunMounts.of_hardpoints(ship.hardpoints(), ship.type_id)))
		var row: Dictionary = CapitalData.hull_entry(String(ship.type_id))
		if row.has("post_leans_past_deg"):
			core.capital_set_post_lean(ship.get_instance_id(), float(row["post_leans_past_deg"]))


## How far it is from its place now, m; -1 out of play.
func off_m() -> float:
	var core: Object = _core()
	return float(core.capital_off_post_m(ship.get_instance_id())) if core != null else -1.0


func _core() -> Object:
	var core: Object = ship.surfaces.core
	return core if core != null and is_instance_valid(core) else null
