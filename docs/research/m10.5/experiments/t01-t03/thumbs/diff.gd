extends SceneTree
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var x := Image.load_from_file(a[0]); var y := Image.load_from_file(a[1])
	var tot := 0.0; var big := 0; var n := 0
	for j in range(0, x.get_height(), 2):
		for i in range(0, x.get_width(), 2):
			var d := absf(x.get_pixel(i, j).get_luminance() - y.get_pixel(i, j).get_luminance())
			tot += d; n += 1
			if d > 0.1: big += 1
	print("DIFF mean_luma=%.4f px_over_0.1=%.2f%%" % [tot / n, 100.0 * big / n])
	quit()
