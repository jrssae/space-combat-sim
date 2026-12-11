class_name RamRocks
extends RefCounted
## The rocks as the ram sweep sees them (architecture §17.16), for the `RamResolver` that owns it: their grid, kept between
## ticks and built again only when a rock changes, and a stand-in hull for each rock a ship came near (row id -> Damageable,
## never in the tree, freed with this helper). A rock is a prop to the swept test: a sphere of its radius that nothing moves
## or breaks.

## The rocks' grid.
var grid: HitBroadPhase = HitBroadPhase.new()
## Ship and rock pairs the grid tested on the last `pairs` (a work count).
var visited: int = 0

var _solid: StaticRows.Solid = null
var _solid_moves: int = -1
var _rock_hulls: Dictionary = {}
# The radius each rock's hull was built for (row id -> metres): the hull's own radius is the shape's 32-bit one, which never
# equals the row's, so comparing with it would build the hull again at every meeting.
var _rock_radii: Dictionary = {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for hull: Variant in _rock_hulls.values():
			(hull as Damageable).free()
		_rock_hulls.clear()
		_rock_radii.clear()


## Takes `solid`'s rocks into the grid when they changed or moved since the last call.
func keep(solid: StaticRows.Solid) -> void:
	if solid != _solid or solid.moves != _solid_moves:
		_solid = solid
		_solid_moves = solid.moves  # shifted in place: the grid takes the new places
		grid.keep(solid.positions, solid.radii)


## The ship and rock pairs `core`'s rigid hulls could reach this tick, as `hull * rocks + rock`.
func pairs(core: Object, delta: float, margin_m: float) -> PackedInt64Array:
	var keys: PackedInt64Array = grid.kept_pairs_hulls_core(core, delta, margin_m)
	visited = grid.visited
	return keys


## Rock `s` as the swept test sees a hull: a sphere at rest against the World's anchor (`rest`, its velocity) that nothing
## moves or breaks. Like a prop it has moved already this tick.
func rock(solid: StaticRows.Solid, s: int, rest: Vector3, delta: float) -> Dictionary:
	var id: int = solid.ids[s]
	var radius: float = solid.radii[s]
	var hull: Damageable = _rock_hulls.get(id)
	if hull == null or _rock_radii.get(id) != radius or hull.faction != solid.factions[s]:
		if hull != null:
			hull.free()
		hull = Damageable.new()
		var sphere := CapsuleShape3D.new()
		sphere.radius = radius
		sphere.height = 2.0 * radius
		var collision: Array[Dictionary] = [{"name": "rock", "shape": sphere, "transform": Transform3D.IDENTITY}]
		hull.setup(collision, StaticRows.SOLID_HULL, solid.factions[s])
		hull.hit_by_anyone = true
		hull.invulnerable = true
		hull.ram_mass_kg = StaticRows.SOLID_MASS_KG
		_rock_hulls[id] = hull
		_rock_radii[id] = radius
	var at: Vector3 = solid.positions[s]
	return {
		"damageable": hull,
		"body": null,
		"id": id,
		"rigid": false,
		"basis": Basis.IDENTITY,
		"to_body": Basis.IDENTITY,
		"mass": StaticRows.SOLID_MASS_KG,
		"velocity": rest,
		"start": at - rest * delta,
		"end": at,
	}
