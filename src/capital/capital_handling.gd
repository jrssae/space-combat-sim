class_name CapitalHandling
extends RefCounted
## How each capital handles, from one table: `handling` in `capitals.json`. A hull listed there turns and slides so much better or worse
## than the baseline hull (`turning`, a share of its turn rate, its turn acceleration and its side thrust alike) and pushes ahead at
## `ahead_mps2`; both hold whatever it weighs. Its own spec's thrust and turning are replaced as it is loaded (`spec_of`). A hull the
## table leaves out flies its spec's numbers.
##
## How a hull brakes stays its own: a gravitic one pushes back as hard as it slides (`ShipSpec.gravitic_fraction`), a reaction one
## keeps its retros.

static var _mains: Dictionary[StringName, int] = {}


## The spec of the capital `type` as it flies; null for a type with none.
static func spec_of(type: StringName) -> ShipSpec:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var spec: ShipSpec = load(catalog.spec_path(type)) as ShipSpec if catalog.has(type) else null
	var row: Dictionary = row_of(type)
	if spec == null or row.is_empty():
		return spec
	var like: ShipSpec = load(catalog.spec_path(baseline())) as ShipSpec
	if like == null:
		push_warning("CapitalHandling: no baseline hull '%s'; %s flies its spec's numbers" % [baseline(), type])
		return spec
	# Into the shared spec itself, not a copy: sounds and the catalog know a hull by its spec's path. Doing it again changes nothing.
	fit(spec, like, float(row["turning"]), float(row["ahead_mps2"]), _mains_of(type, spec))
	return spec


## Gives `spec` the thrust and turning of a hull with `turning` times `like`'s and `ahead_mps2` on its `mains` main nozzles.
static func fit(spec: ShipSpec, like: ShipSpec, turning: float, ahead_mps2: float, mains: int) -> void:
	spec.rate_max = like.rate_max * turning
	spec.rcs_torque_max = like.rcs_torque_max / like.inertia * spec.inertia * turning
	spec.rcs_force_max = like.rcs_force_max / like.mass * spec.mass * turning
	spec.pod_main_thrust = ahead_mps2 * spec.mass / float(maxi(mains, 1))
	if CapitalPropulsion.is_gravitic(spec):
		spec.gravitic_fraction = clampf(like.rcs_force_max.x / like.mass * turning / ahead_mps2, 0.0, 1.0)
		spec.pod_retro_thrust = spec.pod_main_thrust * spec.gravitic_fraction


## The hull every row is measured against.
static func baseline() -> StringName:
	return StringName(String(CapitalData.table("handling").get("baseline", "")))


## `type`'s row, `{turning, ahead_mps2}`; empty for a hull the table leaves out.
static func row_of(type: StringName) -> Dictionary:
	var hulls: Variant = CapitalData.table("handling").get("hulls")
	var row: Variant = (hulls as Dictionary).get(String(type)) if hulls is Dictionary else null
	return row if row is Dictionary and (row as Dictionary).has_all(["turning", "ahead_mps2"]) else {}


# How many main nozzles the hull's drive has: its forward thrust is shared among them.
static func _mains_of(type: StringName, spec: ShipSpec) -> int:
	if not _mains.has(type):
		var text: String = FileAccess.get_file_as_string(spec.hardpoints_path())
		var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
		var layout: ThrusterLayout = CapitalPropulsion.layout(parsed if parsed is Dictionary else {}, false, CapitalPropulsion.is_gravitic(spec))
		_mains[type] = CapitalPropulsion.main_count(layout) if layout.valid else 2
	return _mains[type]
