class_name MissileRack
extends MultiMeshInstance3D
## The missiles under a fighter's wings (the Thunderbolt's six): drawn at the hull's `missile_stations` while they hang there, one gone
## with each launch, all back once it docks (`docked`) and in a new ship. For the pilot they are one more choice of the weapon switch after the guns'
## own (`take` reads the same `CombatCommand` the guns do): each press of the trigger launches one at the selected target. A brain's
## ship launches its own by a seeded choice in the native rows (`MissileRacks`), where every round is launched, guided and landed.
##
## Console, for the player's ship: provider and command `missiles`.

const NODE_NAME: StringName = &"MissileRack"
const MODEL_FILE: String = "missile.obj"
## What the weapon switch calls them.
const MODE_NAME: String = "missiles"
## Too thin to see from further away, m.
const SEEN_TO_M: float = 500.0
## The least time between two launches, s (the rows' own, `racks.rs`).
const RELOAD_S: float = 2.0
const ACTIONS: Array[StringName] = [&"info", &"refill"]

## A round left from `at` (World); `left` still hang.
signal launched(at: Vector3, left: int)

var ship: Ship = null
var weapon: WeaponSpec = null
## The stations in the ship's frame, in the order they are fired from.
var stations := PackedVector3Array()
var left: int = 0
## The bolt id of the last round that left, set before `launched`.
var latest_round: int = 0
## The pilot's weapon switch is on them.
var selected: bool = false

var _racks: MissileRacks = null
# The trigger that launched the last round is still held: the guns stay quiet until it is let go.
var _wait_release: bool = false


## The rack of a ready `p_ship` whose spec has a `missile_weapon` and whose hull has stations for it, on the ship and in its world's
## native rows; null for any other. `by_itself`: its brain launches.
static func build_for(p_ship: Ship, by_itself: bool) -> MissileRack:
	var spec: WeaponSpec = p_ship.spec.missile_weapon if p_ship.spec != null else null
	var hardpoints: Hardpoints = p_ship.get_hardpoints()
	if spec == null or hardpoints == null or hardpoints.raw.get("missile_stations", []).is_empty():
		return null
	var rack := MissileRack.new()
	rack.name = NODE_NAME
	rack.ship = p_ship
	rack.weapon = spec
	for at: Array in hardpoints.raw["missile_stations"]:
		rack.stations.append(Vector3(float(at[0]), float(at[1]), float(at[2])))
	rack._hang()
	p_ship.add_child(rack)
	if p_ship.world != null and is_instance_valid(p_ship.world):
		rack._racks = CapitalGuns.attach(p_ship.world).racks
		if not rack._racks.join(rack, by_itself):
			rack._racks = null
	if p_ship.console_owner:
		rack._register_console()
	return rack


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _racks != null and ship != null:
		_racks.leave(ship.get_instance_id())
		_racks = null


## `craft` is docked, at a station or on or in a ship: it has all its missiles again. The one rule for every dock; nothing for a craft that
## carries none, and a capital ship's tubes have no part in it.
static func docked(craft: Ship) -> void:
	var rack := craft.get_node_or_null(NodePath(NODE_NAME)) as MissileRack if is_instance_valid(craft) else null
	if rack != null and rack.left < rack.stations.size():
		rack.refill()


## Every station full again.
func refill() -> void:
	left = stations.size()
	selected = false
	multimesh.visible_instance_count = left
	if _racks != null:
		_racks.refill(ship.get_instance_id())


## This tick's command, read before the guns': the weapon switch goes on to the missiles after the guns' last mode and back to the
## guns after them, passing them by once the racks are empty; while they are chosen the trigger is theirs. Returns what is left of the
## command for `guns`.
func take(cmd: CombatCommand, guns: PulseCannon) -> CombatCommand:
	if cmd == null:
		return cmd
	if cmd.hands_off:
		_wait_release = false
		return cmd
	if cmd.weapon_next:
		if selected:
			selected = false
			_wait_release = false
			return cmd  # the guns take the switch on to their first mode
		if left > 0 and (guns.mode() == PulseCannonGate.Mode.LINKED or not guns.gate.has_modes()):
			selected = true
			return CombatCommand.new()
	_wait_release = _wait_release and cmd.fire
	if not selected:
		return CombatCommand.new() if _wait_release else cmd
	if cmd.fire_pressed and _racks != null:
		_racks.pull(ship.get_instance_id(), _selected_body())
	return CombatCommand.new()


## A round left (`MissileRacks.take`). With the last one the trigger goes back to the guns.
func on_launched(at: Vector3, still_left: int) -> void:
	left = still_left
	multimesh.visible_instance_count = left
	if selected and left == 0:
		selected = false
		_wait_release = true
	launched.emit(at, left)


## How ready the next round is, 0 to 1.
func readiness() -> float:
	if left == 0 or _racks == null:
		return 0.0
	return FlownWeapons.share_ready(_racks.ready_at(ship.get_instance_id()), RELOAD_S)


# The body the pilot has selected, null for none.
func _selected_body() -> Node3D:
	var id: int = ship.targeting.selected_id()
	var marker := instance_from_id(id) as Targetable if id > 0 and is_instance_id_valid(id) else null
	return marker.get_parent() as Node3D if marker != null else null


# The rounds as drawn: the last to be fired first, so the count drawn is the count left.
func _hang() -> void:
	left = stations.size()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _model(ship.spec.asset_id)
	multimesh.instance_count = left
	for k: int in left:
		MultiMeshUpload.set_instance_transform(multimesh, left - 1 - k, Transform3D(Basis.IDENTITY, stations[k]))
	multimesh.visible_instance_count = left
	visibility_range_end = SEEN_TO_M
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


# The hull's own missile model; null before it is generated, and nothing hangs there.
static func _model(asset_id: String) -> Mesh:
	var path: String = ShipSpec.ASSET_ROOT.path_join(asset_id).path_join(MODEL_FILE)
	if not ResourceLoader.exists(path):
		return null
	var mesh := load(path) as Mesh
	MeshMaterials.matte(mesh)
	return mesh


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"missiles", ConsoleVars.new({
		&"left": {"get": func() -> int: return left, "type": TYPE_INT, "doc": "Missiles still under the player's wings"},
		&"selected": {"get": func() -> bool: return selected, "set": func(v: Variant) -> void: selected = bool(v) and left > 0, "type": TYPE_BOOL,
				"doc": "The weapon switch is on the missiles"},
		&"ready": {"get": readiness, "type": TYPE_FLOAT, "doc": "How ready the next one is, 0 to 1"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"missiles",
			"The missiles under the player's wings: info (how many are left), refill (as docking does)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info")]), _cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"action"]) == &"refill":
		refill()
	return ConsoleResult.line("%d of %d missiles%s" % [left, stations.size(), ", selected" if selected else ""])
