# 3DGS：載入、排序由遠到近、標線與天空
extends SceneTree
var bad := 0
func ok(n: String, v: bool) -> void:
	print(n, " ", "OK" if v else "不對"); if not v: bad += 1
func _init() -> void:
	var w := World.new(); root.add_child(w); w.build(World.SITE, true)
	ok("載入", w.splat != null and w.splat.total > 100000 and w.splat_pip != null)
	ok("飛手位置", World.PILOT == World.PILOT_STD)
	ok("標線與風向袋", w.marks != null and not w.marks.visible and w.marks.get_child_count() > 40 and w.sock != null)
	ok("實拍天空", w.env.sky.sky_material.get_shader_parameter("pano") != null)
	if w.splat:
		var cm := Camera3D.new(); root.add_child(cm); cm.fov = 60; cm.position = Vector3(16, 1.7, 0); cm.rotation.y = PI / 2
		var v := Splats.view_of(cm, 2.14); v.c = cm.position; v.f = Vector3(-1, 0, 0); var c: Vector3 = v.c
		for q in [[250000, 0.7], [900000, 0.35], [60000, 0.7]]:
			w.splat.set_detail(q[0], q[1]); w.splat.jump(v)
			var o := w.splat._out.to_float32_array(); var last := 1e9; var g := true; var seen := {}
			for i in w.splat.n:
				var e := w.splat.pos[int(o[i])]; var d := c.distance_to(Vector3(e.x, e.y, e.z))
				if d > last + 0.05: g = false
				last = d; seen[int(o[i])] = true
			ok("排序由遠到近、沒有重複、不超過上限（%d 顆，%.0f ms）" % [w.splat.n, w.splat.sort_ms], g and seen.size() == w.splat.n and w.splat.n <= q[0] and w.splat.n > 20000)
		# 背景排序：大小窗同時移動，都要排得完、不能互相卡住
		w.splat_pip.jump(v); var v2 := v.duplicate(); v2.c = Vector3(40, 12, 30)
		var t0 := Time.get_ticks_msec()
		while (w.splat._v.c != v2.c or w.splat_pip._v.c != v2.c or w.splat._task >= 0 or w.splat_pip._task >= 0) and Time.get_ticks_msec() - t0 < 30000:
			w.splat.tick(v2); w.splat_pip.tick(v2); OS.delay_msec(5)
		ok("背景排序不會卡死（%d ms）" % (Time.get_ticks_msec() - t0), Time.get_ticks_msec() - t0 < 30000)
	print("RESULT bad=%d" % bad); quit()
