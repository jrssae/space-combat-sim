extends GutTest
## Every bay's comings and goings go through its traffic control (Q142): no bay keeps a queue of its own, and each place
## has a control.

## The scripts that run a bay: Babylon 5's cargo bay and docking bay, a capital's collars and visitors' berths, its hangar's
## bays, a raider carrier's pads.
const BAY_SCRIPTS: Array[String] = [
	"res://src/world/cargo_bay_host.gd", "res://src/world/traffic_cargo.gd", "res://src/world/station_traffic.gd",
	"res://src/world/docking_director.gd", "res://src/capital/ship_dock.gd", "res://src/capital/hangar_bays.gd",
	"res://src/capital/capital_hangar.gd", "res://src/capital/carrier_dock.gd",
]
## The script that owns each place's control, and the member that holds it.
const OWNERS: Dictionary = {
	"res://src/world/station_traffic.gd": "cargo_traffic",
	"res://src/world/docking_director.gd": "bay_traffic",
	"res://src/capital/ship_dock.gd": "traffic",
	"res://src/capital/carrier_dock.gd": "traffic",
}


func test_no_bay_keeps_a_queue_of_its_own() -> void:
	var member := RegEx.create_from_string("(?m)^(?:static\\s+)?var\\s+(\\w*queue\\w*)\\s*[:=]")
	var key := RegEx.create_from_string("[\\[{,]\\s*\"queue\"\\s*[\\]:]")
	for path: String in BAY_SCRIPTS:
		var text: String = FileAccess.get_file_as_string(path)
		assert_false(text.is_empty(), "%s is read" % path)
		var found: RegExMatch = member.search(text.to_lower())
		assert_null(found, "%s keeps a queue of its own (%s)" % [path, found.get_string(1) if found != null else ""])
		assert_null(key.search(text), "%s keeps a \"queue\" key" % path)
	assert_false(ResourceLoader.exists("res://src/world/cargo_queue.gd"), "the cargo bay's own queue is gone (CargoTraffic)")


func test_each_bay_has_a_traffic_control() -> void:
	for path: String in OWNERS:
		var script: GDScript = load(path)
		var names: Array[String] = []
		for property: Dictionary in script.get_script_property_list():
			names.append(str(property["name"]))
		assert_has(names, OWNERS[path], "%s holds its control" % path)
		assert_string_contains(FileAccess.get_file_as_string(path), "TrafficControl.new(", "%s makes it" % path)
	var dock := CarrierDock.new()
	assert_not_null(dock.traffic, "a carrier's pads and a hangar's bays have one")
	assert_true(dock.rules is HangarTraffic)
	assert_eq(dock.traffic.get_parent(), dock)
	dock.free()
