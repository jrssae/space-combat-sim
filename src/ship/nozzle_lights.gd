class_name NozzleLights
extends RefCounted
## The plumes' nozzle lights (architecture §7.1, §7.3), one entry per plume of a `ThrusterVisuals`: each main pod nozzle owns
## a `LightEmitter`, `EmitterCurves.NOZZLE_OFFSET_M` out along the exhaust, so the plume lights its pod and strut; a bigger
## plume's light sits further out, reaches further and shines brighter. Its energy follows the smoothed level (0 at idle), its
## colour is the plume's, and it competes through the `LightRig`'s `LightPicker` for a slot. RCS and retro nozzles give no
## light (too many). The emitters are in the rig's candidates only while the ship is in play: a parked or freed ship takes
## them out, and the plumes pass puts them back when it is back. The player's own ship gives them the picker's top priority.

## One entry per plume: the nozzle's light, or null for retro and RCS nozzles.
var lights: Array[LightEmitter] = []
## Per plume: its light's size against the Starfury's main plume (0 for a plume with no light).
var light_scales: PackedFloat64Array = PackedFloat64Array()
var rig: LightRig = null
var in_rig: bool = false


## Adds the next plume's entry: a light named `plume_name` on `anchor` at `offset` when `lit`, else none.
func add(plume_name: String, anchor: Node3D, offset: Vector3, light_scale: float, lit: bool, own_ship: bool,
		glow_color: Color) -> void:
	var light: LightEmitter = null
	if lit:
		light = LightEmitter.new(plume_name, LightEmitter.PRIORITY_PLAYER_OWN if own_ship else LightEmitter.PRIORITY_NOZZLE,
				EmitterCurves.light_color(glow_color), 0.0, EmitterCurves.nozzle_range(light_scale))
		light.anchor = anchor
		light.offset = offset
	lights.append(light)
	light_scales.append(light_scale)


## Each light shines at its plume's level in `levels`.
func shine(levels: PackedFloat64Array) -> void:
	for i: int in lights.size():
		if lights[i] != null:
			lights[i].energy = EmitterCurves.nozzle_energy(levels[i], light_scales[i])


## Every light out at once.
func put_out() -> void:
	for light: LightEmitter in lights:
		if light != null:
			light.energy = 0.0


## Re-tints every light to the plumes' `glow_color`.
func recolor(glow_color: Color) -> void:
	for light: LightEmitter in lights:
		if light != null:
			light.color = EmitterCurves.light_color(glow_color)


## The light of the plume at `index`, or null when that nozzle gives none (only main pod nozzles do).
func light(index: int) -> LightEmitter:
	return lights[index]


## Number of nozzle lights.
func count() -> int:
	var n: int = 0
	for emitter: LightEmitter in lights:
		n += 1 if emitter != null else 0
	return n


## Puts the lights in the rig's competition (once, however often it is called), shining at their plumes' `levels`: leaving put
## them out, and a settled ship does not rewrite them. `node` is the visuals the rig is found from.
func enter(node: Node3D, levels: PackedFloat64Array) -> void:
	if in_rig:
		return
	rig = LightRig.of(node)
	if rig == null:
		return
	for i: int in lights.size():
		if lights[i] != null:
			lights[i].energy = EmitterCurves.nozzle_energy(levels[i], light_scales[i])
			rig.add_emitter(lights[i])
	in_rig = true


## Takes the lights out of the competition, dark.
func leave() -> void:
	for emitter: LightEmitter in lights:
		if emitter != null:
			emitter.energy = 0.0
			if rig != null and is_instance_valid(rig):
				rig.remove_emitter(emitter)
	in_rig = false


## A hidden instanced ship: its lights stop competing until it shows again.
func go_dark() -> void:
	if in_rig:
		leave()


## Takes the lights out and forgets every entry.
func clear() -> void:
	leave()
	lights.clear()
	light_scales.clear()
