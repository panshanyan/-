# 竹田 3DGS：實測地面、掃描碰撞、跑道淨空
extends SceneTree
var bad := 0
func ok(n: String, v: bool) -> void:
	print(n, " ", "OK" if v else "不對"); if not v: bad += 1
func _init() -> void:
	var w := World.new(); root.add_child(w); w.build("zhutian3d", true)
	ok("載入", w.splat != null and w.vox != null and Terrain.hf_n > 0)
	var flat := true; var free := true
	for z in range(-138, 97, 3):
		for x in [-6.0, 0.0, 6.0]:
			if absf(Terrain.height(x, z)) > 0.06: flat = false
			for y in [0.2, 1.0, 3.0]:
				if w.hit(Vector3(x, y, z)) != "": free = false
	ok("跑道平整", flat); ok("跑道淨空", free)
	ok("飛手位置淨空", w.hit(World.PILOT) == "")
	var lo := 9.0; var hi := -9.0
	for z in range(-200, 201, 8):
		for x in range(-200, 201, 8): lo = minf(lo, Terrain.height(x, z)); hi = maxf(hi, Terrain.height(x, z))
	print("地面範圍 ", lo, " ~ ", hi); ok("有河道與堤防", lo < -3.0 and hi > 1.5)
	var trees := 0; var obs := 0
	for v in w.vox.d: if v == 1: trees += 1
	for v in w.vox.d: if v == 2: obs += 1
	print("樹 ", trees, "　障礙物 ", obs); ok("有樹和障礙物", trees > 300 and obs > 100)
	# 從一個障礙物方塊的兩側穿過去，要撞得到
	var i := w.vox.d.find(2); var c := w.vox.o + Vector3(i % w.vox.nx + 0.5, i / (w.vox.nx * w.vox.nz) + 0.5, (i / w.vox.nx) % w.vox.nz + 0.5) * w.vox.cell
	ok("機翼掃到障礙物", w.vox.line(c + Vector3(-4, 0, 0), c + Vector3(4, 0, 0)) != "")
	w.free()
	w = World.new(); root.add_child(w); w.build("std", true)
	ok("換回一般場地", w.vox == null and Terrain.hf_n == 0 and Terrain.height(0, 0) == 0.0)
	print("RESULT bad=%d" % bad); quit()
