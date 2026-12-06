extends SceneTree
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var w := int(a[0])
	for i in range(1, a.size(), 2):
		var img := Image.load_from_file(a[i])
		img.resize(w, int(w * img.get_height() / float(img.get_width())), Image.INTERPOLATE_LANCZOS)
		img.save_png(a[i + 1])
	quit()
