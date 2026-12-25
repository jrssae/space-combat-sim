extends GutTest
## Minefields on the HUD: the own side's fields have a mark, a hostile field only warns, and only of mines the radar shows.


func _view() -> HudInput:
	var input := HudInput.new()
	input.viewport_size = Vector2(1920, 1080)
	input.camera_transform = Transform3D.IDENTITY
	input.projection = Projection.create_perspective(70.0, 16.0 / 9.0, 0.1, 100000.0)
	input.faction = &"earth_alliance"
	return input


func _contacts(rows: Array) -> RadarContacts:
	var out := RadarContacts.new()
	for row: Array in rows:
		if out.faction_names.find(row[1]) < 0:
			out.faction_names.append(row[1])
		out.ids.append(row[0])
		out.faction_ix.append(out.faction_names.find(row[1]))
		out.positions.append(row[2])
	return out


func test_an_own_field_is_marked_where_it_lies() -> void:
	var input: HudInput = _view()
	input.minefields = [{"position": Vector3(0, 0, -4000)}, {"position": Vector3(0, 0, 4000)}] as Array[Dictionary]
	var f: HudFrame = HudLayout.compute(input)
	assert_eq(f.capital_marks.size(), 2)
	assert_true(f.items.has(HudSurface.CAPITALS))
	assert_eq(f.capital_marks[0]["label"], MineMarks.LABEL)
	assert_true(f.capital_marks[0]["on_screen"])
	assert_almost_eq(f.capital_marks[0]["pos"] as Vector2, Vector2(960, 540), Vector2.ONE)
	assert_almost_eq(float(f.capital_marks[0]["range_m"]), 4000.0, 0.1)
	assert_false(f.capital_marks[1]["on_screen"], "behind: an arrow at the border")


func test_only_hostile_mines_on_the_radar_warn() -> void:
	var mine: int = MineField.RADAR_ID_BASE - 5
	assert_eq(MineMarks.warning(null, &"earth_alliance", Vector3.ZERO), "")
	assert_eq(MineMarks.warning(_contacts([[7, &"raiders", Vector3(0, 0, -300)]]), &"earth_alliance", Vector3.ZERO), "", "a ship is no mine")
	assert_eq(MineMarks.warning(_contacts([[mine, &"earth_alliance", Vector3(0, 0, -300)]]), &"earth_alliance", Vector3.ZERO), "", "its own")
	assert_eq(MineMarks.warning(_contacts([[7, &"raiders", Vector3(0, 0, -100)], [mine, &"renegades", Vector3(0, 0, -800)],
			[mine - 1, &"renegades", Vector3(0, 0, -640)]]), &"earth_alliance", Vector3.ZERO), "MINEFIELD 640 m")
