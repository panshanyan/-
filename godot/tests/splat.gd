# 3DGS 測試場地：載入、排序由遠到近、碰撞體、換回一般場地時飛手位置還原
extends SceneTree
var bad := 0
func ok(n: String, v: bool) -> void:
	print(n, " ", "OK" if v else "不對"); if not v: bad += 1
func _init() -> void:
	var w := World.new(); root.add_child(w); w.build("tower", true)
	ok("載入", w.splat != null and w.splat.n > 100000 and w.splat_pip != null)
	ok("水塔碰撞", w.hit(Vector3(25, 15, 55)) == "水塔")
	ok("天橋碰撞", w.hit(Vector3(0, 7, 34)) == "天橋")
	ok("可從橋下通過", w.hit(Vector3(0, 2.5, 34)) == "")
	ok("起飛點淨空", w.hit(Vector3(0, 0.2, w.start_z)) == "")
	ok("飛手位置", World.PILOT.y > 5.0)
	if w.splat:
		var c := Vector3(10, 12, 30); w.splat._sort(c)
		var o := w.splat._out.to_float32_array(); var last := 1e9; var g := true; var seen := {}
		for i in w.splat.n:
			var d := c.distance_to(w.splat.pos[int(o[i])])
			if d > last + 0.05: g = false
			last = d; seen[int(o[i])] = true
		ok("排序由遠到近、沒有重複", g and seen.size() == w.splat.n)
	w.free()
	w = World.new(); root.add_child(w); w.build("zhutian", true)
	ok("換回竹田", w.splat == null and World.PILOT == World.PILOT_STD and w.start_z == 50.0 and w.trees.size() > 0)
	print("RESULT bad=%d" % bad); quit()
