class_name FarMeshRange
extends RefCounted
## Where a capital piece's far mesh takes over from its full mesh (M10-T89, architecture §22.15). Godot's visibility ranges make
## the swap, per camera and with no script per frame: the far mesh fades in over `margin_m` either side of `from_m`, drawn over
## the full hull while that is still opaque; the full hull and what rides on it (its marks, doors and bay halls) are the far
## mesh's visibility dependents, so they stop drawing only once the far mesh is opaque and come back as soon as it starts to fade.
## A piece can have several levels, each the visibility parent of the one before it (`levels_of`).
## There is never a frame with neither, and the fade, a function of distance alone, cannot flap at the boundary. Pure.
##
## The distances are for a view of `VIEW_FOV_DEG`. A longer lens moves them out by `scale_of` its step, so a hull changes at the same
## size on screen through any lens; `FarSwaps` holds the step and sets the live nodes. Only the lens counts, not the
## window's height: on a taller screen a hull changes where it always did.

## How every capital's far mesh is used: by distance, never (the full hull at every range) or always (for comparisons).
enum Mode { AUTO, FULL, FAR }

## The mode the pieces built from now on take, and `FarSwaps.set_mode` gives the live ones.
static var mode: Mode = Mode.AUTO
## The level that `Mode.FAR` draws, 0 the nearest; past a piece's last, its last (the far mesh).
static var level: int = LAST_LEVEL

## What a piece's camera sees at a distance: the full mesh alone, both (the far one fading in) or the far mesh alone.
enum Shown { FULL, BOTH, FAR }

const LAST_LEVEL: int = 1000
## Below this a range is off in Godot; the far mesh drawn from here on counts as always.
const ALWAYS_M: float = 0.001
## How long the fade is, m, for a ship whose far mesh takes over as it goes into the low-attention tier (`in_tier`).
const TIER_FADE_M: float = 1000.0
## No far mesh takes over sooner than this in the tier, m, however near the ships go into it (a tier radius set by hand).
const TIER_SWAP_FROM_M: float = 10000.0
## The view the manifests' distances are for, degrees from top to bottom.
const VIEW_FOV_DEG: float = 70.0
## The scale's steps for each doubling of the zoom: 4.4 % each, so a zoom moves a fade on by a small part of its length at a time.
const STEPS_PER_DOUBLING: float = 16.0
## How far the zoom must fall under the step held before it is let go, in steps: a lens that trembles at a step's edge moves nothing.
const STEP_HELD: float = 1.5
## What keeps a view of exactly a step's zoom on that step, in steps.
const STEP_SLACK: float = 0.001


## The piece's far levels of detail (its manifest's `mesh.lods`), the nearest first; each takes over from the one before.
static func levels_of(mesh_entry: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lods: Variant = mesh_entry.get("lods", [])
	for lod: Variant in lods if lods is Array else []:
		if lod is Dictionary and not String(lod.get("file", "")).is_empty() and float(lod.get("from_m", 0.0)) > 0.0:
			out.append(lod)
	return out


## The piece's far mesh: the last of its levels, or empty when it has none.
static func lod_of(mesh_entry: Dictionary) -> Dictionary:
	var levels: Array[Dictionary] = levels_of(mesh_entry)
	return levels.back() if not levels.is_empty() else {}


## How level `index` of a piece with `count` is used now. To draw one level alone, those before it count as taken over too, so what hangs on
## them stays hidden, and those after it never come in.
static func mode_of(index: int, count: int) -> Mode:
	return Mode.FULL if mode == Mode.FAR and index > mini(level, count - 1) else mode


## The far level as a ship in the low-attention tier uses it: a body goes in at `edge_m`, and one whose far mesh would only take
## over later has it fade in from there on, over `TIER_FADE_M`, so the full hull is drawn no farther than it must be. A body that has
## begun its fade by then goes on with it. Either way a ship looks the same on both sides of the edge.
static func in_tier(lod: Dictionary, edge_m: float) -> Dictionary:
	var from: float = begin_m(lod, Mode.AUTO)
	var starts: float = maxf(edge_m, TIER_SWAP_FROM_M)
	if lod.is_empty() or from - margin_m(lod, Mode.AUTO) <= starts or from <= starts + 0.5 * TIER_FADE_M:
		return lod
	var out: Dictionary = lod.duplicate()
	out["from_m"] = starts + 0.5 * TIER_FADE_M
	out["margin_m"] = 0.5 * TIER_FADE_M
	return out


## How much larger a lens of `fov_deg` draws a hull than one of `VIEW_FOV_DEG`; under 1 for a wider one.
static func zoom_of(fov_deg: float) -> float:
	return tan(deg_to_rad(VIEW_FOV_DEG) * 0.5) / tan(deg_to_rad(clampf(fov_deg, 0.01, 179.0)) * 0.5)


## The step of the scale for a view of `zoom` with step `held` now: up as soon as the zoom passes it, down only once the zoom is
## `STEP_HELD` under it. Always 0 at `VIEW_FOV_DEG` and wider, so there a hull swaps where its manifest says.
static func step_for(zoom: float, held: int = 0) -> int:
	var wanted: float = STEPS_PER_DOUBLING * log(maxf(zoom, 1.0)) / log(2.0)
	if held > 0 and wanted > STEP_SLACK and wanted <= held + STEP_SLACK and wanted > held - STEP_HELD:
		return held
	return maxi(0, ceili(wanted - STEP_SLACK))


## What step `step` multiplies the swap distances by.
static func scale_of(step: int) -> float:
	return pow(2.0, step / STEPS_PER_DOUBLING)


## Where the far mesh's fade is centered, m, at `scale` (`scale_of`), which leaves the modes that do not go by distance alone.
static func begin_m(lod: Dictionary, p_mode: Mode, scale: float = 1.0) -> float:
	return ALWAYS_M if p_mode == Mode.FAR else scale * float(lod.get("from_m", 0.0))


## The fade either side of `begin_m`, m (kept inside it, so the far mesh never reaches the camera).
static func margin_m(lod: Dictionary, p_mode: Mode, scale: float = 1.0) -> float:
	if p_mode == Mode.FAR:
		return 0.0
	var from: float = float(lod.get("from_m", 0.0))
	return scale * clampf(float(lod.get("margin_m", 0.0)), 0.0, 0.5 * from)


## The distances between which the far mesh fades in, m, as the tier's core takes them (`FarHullLook`): one beyond any ship for
## a mode that never shows it, both 0 for one that always does. Unscaled: the core takes the scale with each frame's view.
static func fade_m(lod: Dictionary, p_mode: Mode) -> Vector2:
	if p_mode == Mode.FULL:
		return Vector2.ONE * 1.0e9
	return Vector2.ZERO if p_mode == Mode.FAR else Vector2(begin_m(lod, p_mode) - margin_m(lod, p_mode), begin_m(lod, p_mode) + margin_m(lod, p_mode))


## Sets the far mesh node's range for `p_mode` at `scale`; in FULL it is hidden, which takes it out of the dependency tree (the full hull
## then draws at every range).
static func apply(node: GeometryInstance3D, lod: Dictionary, p_mode: Mode, scale: float = 1.0) -> void:
	node.visible = p_mode != Mode.FULL
	node.visibility_range_begin = begin_m(lod, p_mode, scale)
	node.visibility_range_begin_margin = margin_m(lod, p_mode, scale)
	node.visibility_range_end = 0.0
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED if p_mode == Mode.FAR \
			else GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## What a camera `distance_m` from the piece sees, as Godot's range check decides it for the far mesh and its dependents.
static func shown(distance_m: float, lod: Dictionary, p_mode: Mode, scale: float = 1.0) -> Shown:
	if lod.is_empty() or p_mode == Mode.FULL:
		return Shown.FULL
	var begin: float = begin_m(lod, p_mode, scale)
	var margin: float = margin_m(lod, p_mode, scale)
	if distance_m < begin - margin:
		return Shown.FULL
	return Shown.BOTH if distance_m < begin + margin else Shown.FAR


## The far mesh's opacity at `distance_m` (Godot's smoothstep across the fade), 0 to 1.
static func far_alpha(distance_m: float, lod: Dictionary, p_mode: Mode, scale: float = 1.0) -> float:
	match shown(distance_m, lod, p_mode, scale):
		Shown.FULL:
			return 0.0
		Shown.FAR:
			return 1.0
	var begin: float = begin_m(lod, p_mode, scale)
	var margin: float = margin_m(lod, p_mode, scale)
	return smoothstep(0.0, 1.0, (distance_m - (begin - margin)) / (2.0 * margin))


## The level a console's `text` names, 0 for its "1", or -1 for none.
static func level_named(text: String) -> int:
	return maxi(int(text) - 1, -1) if text.is_valid_int() else -1


## The mode named `text` (`auto`, `full`, `far`), or -1.
static func mode_named(text: String) -> int:
	return ["auto", "full", "far"].find(text.to_lower())


static func mode_name(p_mode: Mode) -> String:
	return ["auto", "full", "far"][p_mode]
