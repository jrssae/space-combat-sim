class_name CutLog
extends RefCounted
## Every cut the camera rig makes, with the view either side (M10-T100, maintainer 2026-12-03: no same angle after a cut), so
## tests and captures can check each against `CutAngle`. `pilot` names the pilot's own camera (chase or cockpit).

## Cuts kept, oldest dropped first.
const MAX_CUTS: int = 128
const PILOT: String = "pilot"

## `{from, to (shot ids or PILOT), before, after (camera transforms), subject (what the new view aims at), new (CutAngle.is_new),
## text}`.
var entries: Array[Dictionary] = []
## Print each cut as it is made (console `set camera.cut_log true`).
var printing: bool = false

var _frames_saved: int = 0


func record(from_id: String, before: Transform3D, to_id: String, after: Transform3D, subject: Vector3) -> Dictionary:
	var entry: Dictionary = {"from": from_id, "to": to_id, "before": before, "after": after, "subject": subject,
			"new": CutAngle.is_new(before, after, subject),
			"text": "%s > %s: %s" % [from_id, to_id, CutAngle.describe(before, after, subject)]}
	entries.append(entry)
	if entries.size() > MAX_CUTS:
		entries.remove_at(0)
	if printing:
		print("CUT %s%s" % [entry["text"], "" if entry["new"] else "  SAME ANGLE"])
	return entry


## Saves the frame before the last cut (the last one drawn) and the first one after it in `folder`, numbered in order, for review
## sheets.
func save_frames(viewport: Viewport, folder: String) -> void:
	var cut: Dictionary = entries.back()
	_frames_saved += 1
	var stem: String = "%s/cut%03d_%s__%s" % [folder, _frames_saved, String(cut["from"]).validate_filename(),
			String(cut["to"]).validate_filename()]
	DirAccess.make_dir_recursive_absolute(folder)
	viewport.get_texture().get_image().save_png(stem + "_a.png")
	await RenderingServer.frame_post_draw
	if is_instance_valid(viewport):
		viewport.get_texture().get_image().save_png(stem + "_b.png")
		print("CUT FRAMES %s %s" % [stem, cut["text"]])


## The cuts from one shot straight to another (the pilot's camera on neither side).
func between_shots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in entries:
		if e["from"] != PILOT and e["to"] != PILOT:
			out.append(e)
	return out


## The cuts that land on nearly the same angle, as text.
static func same_angle(cuts: Array[Dictionary]) -> PackedStringArray:
	var out := PackedStringArray()
	for e: Dictionary in cuts:
		if not bool(e["new"]):
			out.append(String(e["text"]))
	return out


func clear() -> void:
	entries.clear()
