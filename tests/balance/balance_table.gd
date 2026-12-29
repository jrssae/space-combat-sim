class_name BalanceTable
extends RefCounted
## The results of the balance fights as a table: judged against their bars, and written to a file. Static.

const VITAL: Array[StringName] = [&"bridge", &"reactor", &"fuel", &"magazine"]


## The stored results in the files `from`: one CSV line a fight and seed, and one printed line a fight with its verdict.
static func write(rows: Array[Dictionary], from: PackedStringArray, to: String) -> void:
	var by_id: Dictionary = {}
	for path: String in from:
		for text: String in FileAccess.get_file_as_string(path).split("\n", false):
			var one: Dictionary = JSON.parse_string(text)
			(by_id.get_or_add(one["id"], {}) as Dictionary)[int(one["seed"])] = one  # a later file's run of a seed stands
	var columns: PackedStringArray = ["id", "title", "seed", "winner"]
	for key: StringName in BalanceFights.MEASURES:
		columns.append(key)
	columns.append("ships")
	var csv: FileAccess = FileAccess.open(to, FileAccess.WRITE) if not to.is_empty() else null
	if csv != null:
		csv.store_csv_line(columns)
	for row_of: Dictionary in rows:
		if row_of.has("waits"):
			print("%s | %s | waits for %s" % [row_of["id"], row_of["title"], row_of["waits"]])
			continue
		var seeds: Dictionary = by_id.get(row_of["id"], {})
		var keys: Array = seeds.keys()
		keys.sort()
		var results: Array[Dictionary] = []
		for key: int in keys:
			var one: Dictionary = seeds[key]
			results.append(one)
			if csv != null:
				csv.store_csv_line(columns_of(one, row_of, columns))
		var verdict: Dictionary = BalanceFights.judge(row_of.get("bar", {}), results)
		print("%s | %s | %s | %s" % [row_of["id"], row_of["title"], "not flown" if results.is_empty() else "no bar" if (row_of.get("bar", {}) as Dictionary).is_empty()
				else "pass" if verdict["met"] else "MISS", "" if results.is_empty() else "; ".join(verdict["checks"])])


static func columns_of(one: Dictionary, row_of: Dictionary, columns: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = []
	for column: String in columns:
		match column:
			"title":
				out.append(row_of["title"])
			"ships":
				out.append("; ".join((one["ships"] as Array).map(func(s: Dictionary) -> String:
					return "%s %s %s, %d %% hull, at %s s" % [s["side"], s["type"], s["how"], roundi(100.0 * float(s["hull"])), s["out_s"]])))
			_:
				out.append(str(one[column]))
	return out


## What the sections a warship cannot do without have left, by name.
static func vital(cap: CapitalShip) -> Dictionary:
	var out: Dictionary = {}
	for section: CapitalSection in cap.damage.sections.values():
		if section.kind in VITAL:
			out[section.name] = snappedf(section.fraction(), 0.01)
	return out
