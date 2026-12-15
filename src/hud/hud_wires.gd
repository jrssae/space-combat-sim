class_name HudWires
extends Node
## The HUD's damage wireframes: the hull the player flies (the YOU panel) and the target's (the target
## box), each a fixed `WirePreview` (the target menu's lines, `FeatureEdges`, held still from in front and above), its lines
## coloured by zone (`WireDamage`). A capital, Babylon 5 and the raider strike carrier are drawn from their far meshes, every
## rotating section's too, every other ship from its own hull mesh (with its mounted pods). The edges are found a slice a frame and kept for the session, shared with the
## target menu. The HUD's feed calls `follow` every frame; a viewport draws a frame only when its hull or a colour changes.
## `HudPainter` draws the textures into the YOU and target rects on every canvas, the cockpit's screens too.
##
## Console: provider `hud_wires`.

## The viewports' size, pixels (4:3, about twice the HUD's panels at 1 080 lines).
const VIEW_PX := Vector2i(320, 240)
## Capitals drawn from their full pieces instead: the Asimov's far meshes are heavier than its full ones and draw about five
## times the lines.
const FULL_MESH_TYPES: Array[StringName] = [&"ea_asimov"]

var own: WirePreview = null
var target: WirePreview = null

# Per wire: the body and hull it shows ("<body id>|<hull key>"), and that hull's zones.
var _shown: Dictionary = {}
var _damage: Dictionary = {}


func _ready() -> void:
	own = _make("Own")
	target = _make("Target")
	DebugConsole.registry.register_provider(&"hud_wires", ConsoleVars.new({
		&"own": {"get": func() -> String: return _describe(own), "doc": "The YOU panel's hull: its key, lines, zones, frames drawn"},
		&"target": {"get": func() -> String: return _describe(target), "doc": "The target box's hull: its key, lines, zones, frames drawn"},
		&"cache": {"get": func() -> int: return WirePreview.cache_size(), "doc": "Meshes whose edges are kept for the session"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Shows `own_body` in the YOU panel and `target_body` in the target box (null: none), coloured by their damage now.
func follow(own_body: Node, target_body: Node) -> void:
	_follow(own, own_body)
	_follow(target, target_body)


## The YOU panel's drawing, or null while it shows no hull.
func own_texture() -> Texture2D:
	return own.get_texture() if own != null and own.has_hull() else null


## The target box's drawing, or null while it shows no hull.
func target_texture() -> Texture2D:
	return target.get_texture() if target != null and target.has_hull() else null


## A body's wireframe parts (`WirePreview.show_hull`): its render pieces' meshes (`RenderPiece.wire_mesh`: the far meshes of a
## capital's or Babylon 5's pieces, the rotating ones posed as they turn; the whole pieces of a `FULL_MESH_TYPES` capital),
## else the far mesh its asset names (the strike
## carrier's), else a ship's hull mesh and its mounted pods, else a capital's drawn mesh; empty for anything else.
static func parts_of(body: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var body_3d := body as Node3D
	if body_3d == null:
		return out
	var inverse: Transform3D = body_3d.global_transform.affine_inverse()
	var full: bool = body is CapitalShip and FULL_MESH_TYPES.has((body as CapitalShip).type_id)
	for node: Node in body_3d.find_children("*", "RenderPiece", true, false):
		var piece := node as RenderPiece
		var mesh: Mesh = piece.whole_mesh() if full else piece.wire_mesh()
		if mesh != null:
			var at: Transform3D = piece.far_node.global_transform if piece.far_node != null and not full else piece.global_transform
			out.append({"mesh": mesh, "transform": inverse * at})
	if not out.is_empty():
		return out
	var far: Mesh = far_mesh_of(body)
	if far != null:
		out.append({"mesh": far, "transform": Transform3D.IDENTITY})
		return out
	var ship := body as Ship
	if out.is_empty() and ship != null and ship.hull_mesh() != null:
		out.append({"mesh": ship.hull_mesh(), "transform": Transform3D.IDENTITY})
		var pods: CargoPods = CargoPods.of(ship)
		if pods != null:
			out.append_array(pods.mounted_parts())
	var capital := body as CapitalBody
	if out.is_empty() and capital != null and capital.drawn_mesh() != null:
		out.append({"mesh": capital.drawn_mesh(), "transform": Transform3D.IDENTITY})
	return out


## The far mesh a body's asset lists for its one hull mesh (`mesh.lods[0]`, the strike carrier's), or null.
static func far_mesh_of(body: Node) -> Mesh:
	var spec: ShipSpec = (body as Ship).spec if body is Ship else ((body as CapitalBody).spec if body is CapitalBody else null)
	if spec == null or spec.asset_id.is_empty():
		return null
	var lod: Dictionary = FarMeshRange.lod_of(MeshAssets.read_manifest(spec.asset_id).get("mesh", {}))
	return MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(spec.asset_id), lod) if not lod.is_empty() else null


## What names a body's hull: its asset (with its pod count), a capital's type, the station's name.
static func hull_key_of(body: Node) -> String:
	var ship := body as Ship
	if ship != null and ship.spec != null:
		var pods: CargoPods = CargoPods.of(ship)
		var count: int = pods.count if pods != null else 0
		return ship.spec.asset_id if count == 0 else "%s+%d pods" % [ship.spec.asset_id, count]
	if body is CapitalShip:
		return String((body as CapitalShip).type_id)
	if body is CapitalBody and (body as CapitalBody).spec != null:
		return (body as CapitalBody).spec.asset_id
	return String(body.name) if body != null else ""


## How a body's lines are split: a capital's sections and weapon kinds, the station's sections, else its zones.
static func damage_of(body: Node) -> WireDamage:
	if body is CapitalShip and (body as CapitalShip).damage != null:
		return WireDamage.for_capital((body as CapitalShip).damage)
	if body is Station:
		return WireDamage.for_sections((body as Station).section_boxes)
	var hull: Damageable = Damageable.of(body)
	return WireDamage.for_layout(hull.zones.layout) if hull != null else WireDamage.whole()


## A body's damage now, one severity a zone of `damage_of`.
static func severities_of(body: Node) -> PackedFloat32Array:
	if body is CapitalShip and (body as CapitalShip).damage != null:
		return WireDamage.capital_severities((body as CapitalShip).damage)
	var hull: Damageable = Damageable.of(body)
	if hull == null:
		return PackedFloat32Array([0.0])
	if hull.zones.totals.is_empty():
		return PackedFloat32Array([1.0 - hull.hull.fraction()])
	return hull.zone_severities()


func _make(wire_name: String) -> WirePreview:
	var wire := WirePreview.new()
	wire.name = wire_name
	wire.fixed = true
	wire.size = VIEW_PX
	add_child(wire)
	return wire


func _follow(wire: WirePreview, body: Node) -> void:
	if body != null and not is_instance_valid(body):
		body = null
	var key: String = "" if body == null else "%d|%s" % [body.get_instance_id(), hull_key_of(body)]
	if key != String(_shown.get(wire, "")):
		_shown[wire] = key
		var parts: Array[Dictionary] = []
		if body != null:
			parts = parts_of(body)
		if parts.is_empty():
			wire.clear()
			wire.set_live(false)
			_damage.erase(wire)
			return
		var damage: WireDamage = damage_of(body)
		_damage[wire] = damage
		wire.show_hull(hull_key_of(body), parts, damage)
		wire.set_live(true)
	if wire.has_hull() and body != null:
		wire.set_zone_colors(WireDamage.colors(severities_of(body)))


func _describe(wire: WirePreview) -> String:
	if wire == null or not wire.has_hull():
		return "none"
	var damage: WireDamage = _damage.get(wire)
	return "%s, %d lines%s, %d zones, %d frames" % [wire.hull_key, wire.edge_count, " (building)" if wire.building else "",
			damage.zone_count if damage != null else 1, wire.renders]
