extends GutTest
## Every flyable hull's plumes clear its own nozzles (M10-T108): a Saturn's mains and retros drew the Starfury's small plumes
## inside their big bells and showed nothing. For each ship in `FreeFlightShips`, with its generated hardpoints, as the player
## (nodes) and as an AI ship (instanced): every pod plume is at least as wide as its nozzle and pokes well out of it, every
## sized RCS port's plume is its size, and mains, retros and RCS (in a pitch and a yaw) show when fired. How they look is (H).

const DT: float = 1.0 / 60.0
const SETTLE_S: float = 1.0
## A plume this wide against its nozzle fills the bell: the Starfury's own main plume is 0.93 of its nozzle.
const MIN_RADIUS_PER_NOZZLE: float = 0.9
## A plume at least this many nozzle radii long reaches well past the bell's lip.
const MIN_LENGTH_PER_NOZZLE: float = 3.0
## Hulls that move without a jet of any kind.
const JETLESS: Array[StringName] = [&"vorlon_fighter", &"shadow_fighter"]

var output: FlightOutput = null


# The free-flight ships with a ship's own plumes: a capital draws its engines' (`CapitalPlumes`).
func _pooled_types() -> Array[StringName]:
	return FreeFlightShips.types().filter(func(type: StringName) -> bool: return not ShipCatalog.is_capital(type))


func _source() -> FlightOutput:
	return output


# The hull's plumes as `ShipAssembly` sets them up for it.
func _visuals(spec: ShipSpec, layout: ThrusterLayout, as_instanced: bool) -> ThrusterVisuals:
	var made := ThrusterVisuals.new()
	made.instanced = as_instanced
	made.take_spec(spec)
	add_child_autofree(made)
	made.setup(layout, _source)
	return made


func _layout(type: StringName) -> ThrusterLayout:
	var spec: ShipSpec = ShipCatalog.spec_for(type)
	assert_not_null(spec, "%s has a spec" % type)
	if spec == null:
		return null
	var layout: ThrusterLayout = Hardpoints.load_file(spec.hardpoints_path()).thruster_layout()
	assert_true(layout.valid, "%s: %s" % [type, layout.error])
	return layout if layout.valid else null


func test_no_hulls_plume_is_smaller_than_its_nozzle() -> void:
	for type: StringName in _pooled_types():
		var layout: ThrusterLayout = _layout(type)
		if layout == null:
			continue
		var visuals: ThrusterVisuals = _visuals(ShipCatalog.spec_for(type), layout, false)
		for i: int in layout.nozzle_count():
			var nozzle: float = layout.nozzle_radii[i]
			var label: String = "%s %s (nozzle %.2f m)" % [type, layout.nozzle_names[i], nozzle]
			assert_gte(visuals.plume_radius(i), MIN_RADIUS_PER_NOZZLE * nozzle, "%s: plume radius %.2f m" % [label, visuals.plume_radius(i)])
			assert_gte(visuals.plume_length(i), MIN_LENGTH_PER_NOZZLE * nozzle, "%s: plume length %.2f m" % [label, visuals.plume_length(i)])
		for j: int in layout.rcs_nozzles.size():
			var port: float = layout.rcs_nozzles[j]["radius"]
			var index: int = layout.nozzle_count() + j
			assert_gte(visuals.plume_radius(index), MIN_RADIUS_PER_NOZZLE * port,
					"%s rcs %s (port %.2f m)" % [type, layout.rcs_nozzles[j]["name"], port])


func test_every_hull_shows_mains_retros_and_rcs_when_fired_player_and_ai() -> void:
	for type: StringName in _pooled_types():
		var layout: ThrusterLayout = _layout(type)
		if layout == null:
			continue
		var spec: ShipSpec = ShipCatalog.spec_for(type)
		for as_instanced: bool in [false, true]:
			var who: String = "%s (%s)" % [type, "AI" if as_instanced else "player"]
			var visuals: ThrusterVisuals = _visuals(spec, layout, as_instanced)
			var mains: bool = _fire(visuals, layout, 1.0, 0.0, Vector3.ZERO, true)
			assert_true(mains or not visuals.main_plumes, "%s: a main plume shows at full thrust" % who)
			if JETLESS.has(type):
				assert_false(_fire(visuals, layout, 1.0, 1.0, Vector3.ONE, false), "%s: no jet of any kind shows" % who)
				continue
			assert_true(_fire(visuals, layout, 0.0, 1.0, Vector3.ZERO, false), "%s: a retro plume shows when braking" % who)
			# Pitch and yaw only: the Saturns' and the Minbari Flyer's ports carry no roll tag (reported in M10-T108).
			for turn: Vector3 in [Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0)]:
				assert_true(_fire(visuals, layout, 0.0, 0.0, turn, false), "%s: an RCS plume shows turning %s" % [who, turn])


# Fires the asked nozzles until settled and says whether any plume of that kind shows (pod mains, or any other plume).
func _fire(visuals: ThrusterVisuals, layout: ThrusterLayout, main: float, retro: float, torque: Vector3, mains_only: bool) -> bool:
	output = FlightOutput.new()
	output.main_levels.resize(layout.pod_count())
	output.main_levels.fill(main)
	output.retro_levels.resize(layout.pod_count())
	output.retro_levels.fill(retro)
	output.rcs_torque_level = torque
	for step: int in roundi(SETTLE_S / DT):
		visuals.advance(DT)
	var shown: bool = false
	for i: int in visuals.glow_count():
		var is_main: bool = i < layout.nozzle_count() and ThrusterLayout.is_main_group(layout.nozzle_groups[i])
		if is_main == mains_only and visuals.glow_shown(i):
			shown = true
	output = null
	for step: int in roundi(SETTLE_S / DT):
		visuals.advance(DT)
	return shown
