# 3DGS：載入、排序由遠到近、標線與天空
extends SceneTree
var bad := 0
func ok(n: String, v: bool) -> void:
	print(n, " ", "OK" if v else "不對"); if not v: bad += 1
func _init() -> void:
	var w := World.new(); root.add_child(w); w.build(World.SITE, true)
	ok("載入", w.splat != null and w.splat.n > 100000 and w.splat_pip != null)
	ok("飛手位置", World.PILOT == World.PILOT_STD)
	ok("標線與風向袋", w.marks != null and not w.marks.visible and w.marks.get_child_count() > 40 and w.sock != null)
	ok("實拍天空", w.env.sky.sky_material.get_shader_parameter("pano") != null)
	if w.splat:
		var c := Vector3(10, 12, 30); w.splat._sort(c)
		var o := w.splat._out.to_float32_array(); var last := 1e9; var g := true; var seen := {}
		for i in w.splat.n:
			var d := c.distance_to(w.splat.pos[int(o[i])])
			if d > last + 0.05: g = false
			last = d; seen[int(o[i])] = true
		ok("排序由遠到近、沒有重複", g and seen.size() == w.splat.n)
		# 背景排序：大小窗同時移動，都要排得完、不能互相卡住
		w.splat.tick(c); w.splat_pip.tick(c); var a0: float = w.splat._at.x; var b0: float = w.splat_pip._at.x
		var t0 := Time.get_ticks_msec(); var k := 0
		while (is_equal_approx(w.splat._at.x, a0) or is_equal_approx(w.splat_pip._at.x, b0) or w.splat._task >= 0 or w.splat_pip._task >= 0) and Time.get_ticks_msec() - t0 < 30000:
			var p := Vector3(40, 12, 30); w.splat.tick(p); w.splat_pip.tick(p); OS.delay_msec(5); k += 1
		ok("背景排序不會卡死（%d ms）" % (Time.get_ticks_msec() - t0), Time.get_ticks_msec() - t0 < 30000)
	print("RESULT bad=%d" % bad); quit()
