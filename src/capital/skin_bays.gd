class_name SkinBays
extends RefCounted
## The ways out of a hull whose fighters pass through its skin (the battlecrab's): no bay, door or light, only the places its asset
## marks (`fighter_exit` in `hardpoints.json`). To the hangar each is a bay with one berth, its craft hidden in the body, nose to the
## skin; nothing can shoot one off, it is lost with its section. Which craft uses them, how deep it lies and how many there are
## in all, shared out among the ways, are `skin_craft`, `skin_run_m` and `skin_stock` of the hangar's options. Static.

const ROLE: String = "fighter_exit"


## `hardpoints`' bays, then its ways through the skin, for the hangar `options` (`HangarRules.options`).
static func with_bays(hardpoints: Dictionary, options: Dictionary) -> Array:
	var out: Array = (hardpoints["bays"] as Array).duplicate() if hardpoints.get("bays") is Array else []
	var craft: String = str(options.get("skin_craft", ""))
	if craft.is_empty():
		return out
	var marks: Array = _exits(hardpoints)
	var each: int = maxi(ceili(float(options.get("skin_stock", 1)) / float(maxi(marks.size(), 1))), 1)
	for mark: Dictionary in marks:
		out.append({"name": mark["name"], "kind": "bay", "section": mark.get("section", ""), "exit": mark["position"], "forward": mark["normal"], "up": mark["up"],
				"mouth_m": [0.0, 0.0], "capacity": each, "craft": craft, "berth_across_m": [0.0], "berth_craft": [craft],
				"berth_run_m": [options.get("skin_run_m", 0.0)]})
	return out


## The section each way out lies in, by its name.
static func sections_of(hardpoints: Dictionary) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for mark: Dictionary in _exits(hardpoints):
		out[str(mark["name"])] = str(mark.get("section", ""))
	return out


static func _exits(hardpoints: Dictionary) -> Array:
	var marks: Variant = hardpoints.get("marks")
	return (marks as Array).filter(func(m: Variant) -> bool: return m is Dictionary and str((m as Dictionary).get("role", "")) == ROLE) \
			if marks is Array else []
