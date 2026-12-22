# 每架飛機的 JSBSim 設定檔能載入並配平：godot --headless --path godot -s tests/jsb_trim.gd
extends SceneTree
func _init() -> void:
	var keys := OS.get_environment("RCGD_PLANES").split(",", false)
	if keys.is_empty(): keys = ["trainer"]
	var bad := 0
	for k in keys:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % k))
		var t0 := Time.get_ticks_msec()
		var m := JsbModel.new(d)
		if not m.ok: print(k, " 載入失敗 ", m.err.left(900)); bad += 1; continue
		var t1 := Time.get_ticks_msec()
		var old: Dictionary = m.trim.duplicate()
		m.trim = d.trim.duplicate()
		var e := m.solve_trim(); var t2 := Time.get_ticks_msec()
		print("%s 塊數%d 載入+配平 %dms 配平 %dms 殘差%.3f 攻角%.2f° 升%.2f 油%.2f 副%.2f 方%.2f 轉速%.0f 電流%.1f" % [k, m._pan.size(), t1 - t0, t2 - t1, e, rad_to_deg(m.trim.pitch), m.trim.ele, m.trim.thr, m.trim.ail, m.trim.rud, m.jsb.getp("propulsion/engine[0]/propeller-rpm"), 0.0])
		if e > 0.5: bad += 1
	print("RESULT bad=", bad)
	quit(bad)
