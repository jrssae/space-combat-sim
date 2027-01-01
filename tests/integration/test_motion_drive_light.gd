extends GutTest
## The nozzles of the craft that fly a set path, the maintenance bot and the cargo pod: dark while they coast, hold still or stand in the
## line-up, the stern's lit while they speed up and the bow's while they brake. How it looks is (H).

const TICK_S: float = 1.0 / 60.0
const TICKS: int = 30  # long enough for a light to come up in full


## Flies as told: a speed toward its nose, straight ahead.
class Mover:
	extends BotMover
	var nose_mps: float = 0.0

	func nose_speed_mps() -> float:
		return nose_mps


func test_a_bots_nozzles_light_only_while_it_speeds_up_or_brakes() -> void:
	var bot := MaintenanceBot.new()
	add_child_autofree(bot)
	var mover := Mover.new()
	bot.setup("Bot", "crew", StationHardpoints.FRAME, mover, MeshAssets.for_asset(MaintenanceBot.ASSET_ID))
	_fly_through(bot.advance, mover, bot.get_node(^"Body") as MeshInstance3D, bot._drive)


func test_a_cargo_pods_nozzles_light_only_while_it_speeds_up_or_brakes() -> void:
	var rig := CargoPodRig.new()
	add_child_autofree(rig)
	assert_true(rig.build(), "run scripts/gen_assets.sh, then import")
	var nodes: Array[MeshInstance3D] = []
	nodes.assign(rig.find_children("*", "MeshInstance3D", true, false))
	var light: MotionDriveLight = MotionDriveLight.on(nodes, JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join("cargo_pod_craft/hardpoints.json")))
	assert_not_null(light)
	if light == null:
		return
	var mover := Mover.new()
	_fly_through(func(delta: float, _alarm: bool) -> void: light.follow(mover.nose_mps, delta), mover, nodes[0], light)


func _fly_through(advance: Callable, mover: Mover, node: MeshInstance3D, light: MotionDriveLight) -> void:
	assert_eq(DriveLight.materials_of(node.mesh).size(), 1, "its nozzles' light is on a surface of its own")
	_assert_lit(node, light, 0.0, "at first")
	for leg: Array in [["speeding up", MotionDriveLight.FULL_MPS2, 1.0], ["coasting", 0.0, 0.0], ["braking", -MotionDriveLight.FULL_MPS2, -1.0], ["coasting on", 0.0, 0.0]]:
		for i: int in TICKS:
			mover.nose_mps += float(leg[1]) * TICK_S
			advance.call(TICK_S, false)
		_assert_lit(node, light, float(leg[2]), String(leg[0]))


# `push`: 1 with the stern's nozzles in full, -1 with the bow's, 0 with none.
func _assert_lit(node: MeshInstance3D, light: MotionDriveLight, push: float, what: String) -> void:
	assert_lte(light.exhausts.size(), DriveLight.MAX_ENGINES)
	for i: int in light.exhausts.size():
		assert_almost_eq(DriveLight.shown_on(node, i), maxf(light.exhausts[i].z * push, 0.0), 0.02, "%s: the nozzles that blow %s" % [what, light.exhausts[i]])


## A face follows the nearest of the light's places: in each craft that is a nozzle which blows the same way as its own.
func test_each_nozzle_follows_its_own_way() -> void:
	for asset: String in [MaintenanceBot.ASSET_ID, CargoPodRig.ASSET_ID]:
		var light := MotionDriveLight.new()
		var hardpoints: Dictionary = JsonFile.object_if_any(ShipSpec.ASSET_ROOT.path_join(asset).path_join("hardpoints.json"))
		var places: PackedVector3Array = light._read(hardpoints)
		assert_gt(places.size(), 1, asset)
		for nozzle: Dictionary in hardpoints["rcs"]:
			var at: Vector3 = JsonFile.vec3(nozzle["position"])
			var nearest: int = 0
			for i: int in places.size():
				if at.distance_to(places[i]) < at.distance_to(places[nearest]):
					nearest = i
			assert_almost_eq(light.exhausts[nearest], JsonFile.vec3(nozzle["exhaust"]), Vector3.ONE * 1e-3, "%s %s" % [asset, nozzle["name"]])


func test_a_model_nobody_flies_is_dark() -> void:
	for asset: String in DisplayModel.ASSETS:
		for material: ShaderMaterial in DriveLight.materials_of(MeshAssets.for_asset(asset)):
			assert_eq(float(material.get_shader_parameter(DriveLight.REST)), 0.0, asset)


func test_a_repair_crews_craft_blows_plumes_only_while_its_motion_changes() -> void:
	for tender: bool in [true, false]:
		var craft: RepairCraft = RepairCraft.make(0, tender, GameServices.new())
		add_child_autofree(craft)
		craft.show_at(Vector3.ZERO, Vector3.FORWARD)
		craft.fly(PackedVector3Array([Vector3.ZERO, Vector3(0.0, 0.0, -1200.0)]), 1.0, 60.0)
		var who: String = "the tender" if tender else "the bot"
		_steps(craft, 30)
		_assert_plumes(craft, 1.0, who + " speeding up")
		_steps(craft, 240)
		_assert_plumes(craft, 0.0, who + " coasting")
		while craft.speed_mps > 30.0:
			_steps(craft, 1)
		_assert_plumes(craft, -1.0, who + " braking")
		while not craft.is_there():
			_steps(craft, 1)
		for i: int in 60:
			craft._burn(craft.transform, TICK_S)
		_assert_plumes(craft, 0.0, who + " lying still")


func _steps(craft: RepairCraft, ticks: int) -> void:
	for i: int in ticks:
		craft.advance(TICK_S)


# 1 for the stern's nozzles alone, -1 for the bow's, 0 for none.
func _assert_plumes(craft: RepairCraft, want: float, text: String) -> void:
	var stern: float = 0.0
	var bow: float = 0.0
	if craft.is_tender:
		stern = craft._thrust.main_levels[0]
		bow = craft._thrust.retro_levels[0]
	else:
		var light: MotionDriveLight = craft._light
		assert_eq(light.plumes.visible, want != 0.0, text)
		for i: int in light.levels.size():
			if light.exhausts[i].z > 0.5:
				stern = light.levels[i]
			elif light.exhausts[i].z < -0.5:
				bow = light.levels[i]
	assert_almost_eq(stern, maxf(want, 0.0), 0.01, text + ": stern")
	assert_almost_eq(bow, maxf(-want, 0.0), 0.01, text + ": bow")
