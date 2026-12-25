class_name PlumeTints
extends RefCounted
## The colors of one ship's plumes (`ThrusterVisuals`): its engines' own, and its braking jets' where those differ. Node plumes take
## copies of the two shared materials, or none (null) for the color baked into them; instanced plumes share one material and
## multiply it by a color of their own.

var _cone: Material = null
var _core: Material = null
var _jet_cone: Material = null
var _jet_core: Material = null
# A jet's color over the material that carries the engines'.
var _jet_over: Color = Color.WHITE


## For engines of `glow` and braking jets of `jets` (no alpha: the engines' color).
func _init(glow: Color = ThrusterVisuals.DEFAULT_GLOW_COLOR, jets: Color = Color(0.0, 0.0, 0.0, 0.0), instanced: bool = false) -> void:
	if not instanced and not glow.is_equal_approx(ThrusterVisuals.DEFAULT_GLOW_COLOR):
		_cone = PlumeMeshes.tinted(PlumeMeshes.PLUME_MATERIAL, glow)
		_core = PlumeMeshes.tinted(PlumeMeshes.CORE_MATERIAL, glow)
	_jet_cone = _cone
	_jet_core = _core
	if jets.a <= 0.0:
		return
	_jet_over = Color(jets.r / maxf(glow.r, 1e-3), jets.g / maxf(glow.g, 1e-3), jets.b / maxf(glow.b, 1e-3))
	if not instanced:
		_jet_cone = PlumeMeshes.tinted(PlumeMeshes.PLUME_MATERIAL, jets)
		_jet_core = PlumeMeshes.tinted(PlumeMeshes.CORE_MATERIAL, jets)


## The cone's material, null for the shared one; `jet`: a braking jet's.
func cone(jet: bool = false) -> Material:
	return _jet_cone if jet else _cone


## The core disc's, the same way.
func core(jet: bool = false) -> Material:
	return _jet_core if jet else _core


## An instance's color.
func instance(jet: bool) -> Color:
	return _jet_over if jet else Color.WHITE
