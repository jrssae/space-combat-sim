extends GutTest
## The launch takes that film a Fury from its flank: placed and aimed in the Fury's own frame, a take whose move says "broadside"
## looks across the Fury, never along it (a camera that looks along it shows its tail or its nose, not its flank).

const POOLS: Array[String] = [LaunchProfile.DEFAULT_PATH, LaunchDirector.EXTERIOR_PATH, SquadronLaunch.DEFAULT_PATH]


func test_a_broadside_looks_across_the_fury() -> void:
	var found: int = 0
	for path: String in POOLS:
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		assert_true(data is Dictionary, "%s reads" % path)
		if not data is Dictionary:
			continue
		for phase: Dictionary in (data as Dictionary)["phases"]:
			for variant: Dictionary in phase["variants"]:
				if not String(variant.get("move", "")).contains("broadside"):
					continue
				found += 1
				for key: Dictionary in variant["keys"]:
					var at: Dictionary = key["position"]
					var aim: Dictionary = key["look_at"]
					assert_eq([at["actor"], aim["actor"]], ["fighter", "fighter"], "%s: placed and aimed on the Fury" % variant["id"])
					var look: Vector3 = (_v3(aim["offset"]) - _v3(at["offset"])).normalized()
					# The Fury's nose is its -z.
					assert_lt(absf(look.dot(Vector3.FORWARD)), 0.5, "%s at %.1f s: looks across the Fury, not along it" % [variant["id"],
							float(key["t"])])
					var up: Vector3 = _v3((key["up"] as Dictionary)["direction"]).normalized()
					# Its top up: a Fury seen side-on with its nose up in the picture reads as a tail view (its four arms make an X).
					assert_gt(up.dot(Vector3.UP), 0.5, "%s at %.1f s: the Fury's top is up in the picture" % [variant["id"], float(key["t"])])
	assert_gt(found, 0, "the pools have broadside takes")


func _v3(value: Variant) -> Vector3:
	var a: Array = value
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
