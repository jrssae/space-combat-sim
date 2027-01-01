extends GutTest
## What the tests of the HUD's texts share: the fullest HUD there is, a canvas that paints one surface of it, and the check that nothing on
## it is drawn over anything else.

const VIEWS: Array[Vector2] = [Vector2(1920.0, 1080.0), Vector2(1280.0, 800.0), Vector2(2560.0, 1080.0), Vector2(960.0, 540.0)]
const SCREENS: Dictionary = {&"octagon": Vector2(560.0, 430.0), &"left": Vector2(500.0, 360.0), &"right": Vector2(500.0, 360.0)}
const ROSTER_TAGS: Array[String] = ["attack", "docking", "holding", "retreat"]


## A control that paints one surface and keeps what the painter drew.
class Canvas extends Control:
	var painter: HudPainter = null
	var frame: HudFrame = null
	var surface: HudSurface = null

	func _init() -> void:
		painter = HudPainter.new(self)
		painter.record_text = true

	func _draw() -> void:
		if frame != null:
			painter.paint(frame, surface)


func _hud_input(view: Vector2, cockpit: bool) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = view
	input.projection = Projection.create_perspective(75.0, view.x / view.y, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = SCREENS if cockpit else {}
	input.has_reference = true
	input.reference_name = "BABYLON 5 DOCKING BAY"
	input.reference_position = Vector3(0.0, 0.0, -412345.0)
	input.own_velocity = Vector3(120.0, -40.0, -13400.0)
	input.altitude_m = 412345.0
	input.altitude_body = "EPSILON III"
	input.damage_layout = DamageZones.Layout.X_FIGHTER
	input.damage_zones = PackedFloat32Array([0.0, 0.5, 0.0, 0.0, 1.0])
	input.own_damage = _own_damage()
	input.hull_fraction = 0.3
	input.hull_part = "magazine"
	input.fuel_unlimited = false
	input.fuel_fraction = 0.6
	input.fire_mode = "alternating"
	input.beams = "off"
	input.running_lights = false
	input.tracking = true
	input.status_line = "WAVE 12  TARGET PRACTICE  RAIDERS 14"
	input.ack_line = "WILCO, ATTACKING RAIDER 12"
	for i: int in ROSTER_TAGS.size():
		input.roster.append({"callsign": "ALPHA %d" % (i + 2), "hull": 0.8, "behaviour": ROSTER_TAGS[i], "target": "RAIDER STRIKE CARRIER 12"})
	input.objectives = [{"id": &"a", "text": "Escort the transport to the jumpgate", "primary": true, "state": &"active"},
			{"id": &"b", "text": "Bring every wingman home", "primary": false, "state": &"active"}]
	input.escorts = [{"name": "Mercy of Ceres", "hull": 0.42}, {"name": "Saturn 8 tanker", "hull": 1.0}]
	return input


# More damage than there is room for, the longest names among it.
func _own_damage() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for line: Array in [["LAUNCH BAYS", "LOST", 1.0], ["INTERCEPTORS", "10/12", 0.7], ["SPINES RIGHT", "LOST", 1.0], ["BEAM TURRETS", "2/10", 0.5], ["BRIDGE", "64%", 0.36],
			["OUTER POD RIGHT", "88%", 0.12], ["ENGINES", "91%", 0.09], ["TURRETS", "97%", 0.03], ["BOW", "98%", 0.02]]:
		out.append({"label": line[0], "state": line[1], "severity": line[2]})
	return out


func _target() -> TargetReadout:
	var target := TargetReadout.new()
	target.position = Vector3(30.0, -20.0, -3000.0)
	target.display_name = "RAIDER STRIKE CARRIER 12"
	target.range_m = 12345.0
	target.closing_mps = -1234.0
	target.hull_fraction = 0.5
	target.hull_part = "magazine"
	target.subsystem = {"key": "missiles", "label": "MISSILE BATTERIES", "part": "mount:launcher_12", "total": 12, "state": "damaged", "fraction": 0.5, "works": true}
	target.faction = Factions.RAIDERS
	target.damage_layout = DamageZones.Layout.DELTA
	target.damage_zones = PackedFloat32Array([0.0, 1.0, 0.0])
	return target


# What the painter drew on `surface`: every text's box, after one real paint.
func _painted(frame: HudFrame, surface: HudSurface) -> Array[Dictionary]:
	var canvas := Canvas.new()
	canvas.frame = frame
	canvas.surface = surface
	canvas.size = surface.size
	add_child_autofree(canvas)
	canvas.queue_redraw()
	await wait_process_frames(2)
	return canvas.painter.text_boxes


# The surface's gauges, by name.
func _gauges(surface: HudSurface) -> Dictionary:
	var out: Dictionary = {}
	var items: Array[StringName] = surface.items
	if items.has(HudSurface.HULL_BAR):
		out["hull bar"] = surface.hull_rect
	if items.has(HudSurface.FUEL_BAR):
		out["fuel bar"] = surface.fuel_rect
	if items.has(HudSurface.CHARGE_BAR):
		out["charge bar"] = surface.charge_rect
	if items.has(HudSurface.OWN_SILHOUETTE):
		out["own silhouette"] = surface.own_silhouette_rect
	if items.has(HudSurface.TARGET_SILHOUETTE) and surface.target_silhouette_rect.size != Vector2.ZERO:
		out["target silhouette"] = surface.target_silhouette_rect
	if items.has(HudSurface.TARGET_PANEL):
		out["target bar"] = surface.target_bar_rect
	if items.has(HudSurface.ROSTER):
		for i: int in surface.roster_rows.size():
			out["roster bar %d" % i] = surface.roster_rows[i].bar_rect
	return out


# Every pair of things drawn over each other on one surface, as "a | b".
func _clashes(boxes: Array[Dictionary], gauges: Dictionary, surface: HudSurface) -> PackedStringArray:
	var found := PackedStringArray()
	var whole := Rect2(Vector2.ZERO, surface.size)
	for i: int in boxes.size():
		var a: Rect2 = (boxes[i]["rect"] as Rect2).grow(-0.5)
		if not whole.encloses(a):
			found.append("%s | off the surface" % boxes[i]["text"])
		for j: int in range(i + 1, boxes.size()):
			if a.intersects((boxes[j]["rect"] as Rect2).grow(-0.5)):
				found.append("%s | %s" % [boxes[i]["text"], boxes[j]["text"]])
		for name: String in gauges:
			if name == "hull bar" and boxes[i]["text"] == "MAGAZINE" and (gauges[name] as Rect2).encloses(a):
				continue  # the part that sets the bar is named inside it
			if a.intersects((gauges[name] as Rect2).grow(-0.5)):
				found.append("%s | %s" % [boxes[i]["text"], name])
	return found


# A capital's rows at their fullest: its turrets and interceptors at their longest, four wings in the longest states a wing has, the
# mines, the jump point, the vortex collapser, and the longest line that confirms an order.
func _in_a_capital(view: Vector2) -> HudInput:
	var input: HudInput = _hud_input(view, false)
	input.roster = []
	input.ship_rows = CapitalStatus.rows([20, 20, 20, 20, 8, 8], TurretOrders.Order.MY_TARGET, false)
	var wings: Array[Dictionary] = []
	for wing: Array in [["Foxtrot", &"attack", "", false, 12], ["Delta", &"attack", "Sovereign of the Seas", true, 12], ["Echo", &"attack", "Sovereign of the Seas", false, 12],
			["Gamma", &"form", "", false, 12]]:
		wings.append({"callsign": wing[0], "order": wing[1], "target": wing[2], "waiting": wing[3], "left": 12, "out": wing[4], "launching": 0,
				"lost": 0, "full": 12, "formed": 11})
	wings[3][JumpLaunchStop.KEY] = true  # a launch the jump stopped
	input.ship_rows.append_array(CapitalStatus.wing_rows(wings))
	input.ship_rows.append({"label": "MINES 12", "share": 1.0, "bar": Factions.FRIENDLY_COLOR, "state": "12 LIVE, 12 ARMING",
			"state_color": HudLayout.LINE_COLOR, "down": false})
	input.ship_rows.append(CapitalStatus.jump_row({"open_s": 30.0, "hold_s": 30.0, "drive": 0.4, "going": false, "crew": Vector2i(48, 48), "docking": false, "near_edge": false}))
	input.ship_rows.append(CapitalStatus.collapser_row({"verdict": CollapserAim.Verdict.TOO_FAR, "left_s": 0.0, "level": 1.0, "away_m": 100000.0}))
	input.ack_line = "ALL LAUNCHED WINGS: ATTACKING SOVEREIGN OF THE SEAS"
	return input
