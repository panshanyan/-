# 15 架在陣風中滑跑加速再收油門，不應該翻覆；再測極端微調值不會算壞
extends SceneTree
func _init() -> void:
	var bad := 0 if OS.get_environment("RCGD_PLANES") != "" else 1       # 沒指定機型＝空跑，不算通過
	for k in OS.get_environment("RCGD_PLANES").split(",", false):
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % k))
		var out := ""
		for wd in [[0, 0], [5, 0], [0, 4]]:
			var m := JsbModel.new(d); m.wind = Vector3(wd[1], 0, wd[0]); m.gust = 0.5; m.rng.seed = 7
			var fail := ""
			var fast: float = m.spec.vref * 0.5
			var cut := false
			for i in 10 * 120:
				if m.airspeed - Vector2(wd[0], wd[1]).length() > fast: cut = true
				m.step(1 / 120.0, {"thr": 0.0 if cut else 0.8, "ail": 0.0, "ele": 0.0, "rud": 0.0, "stab": false})
				if absf(m.euler().z) > 0.6: fail = "翻覆"; break
				if m.crashed: fail = m.crash_info; break
			out += " 風(%d,%d)%s" % [wd[0], wd[1], "✓" if fail == "" else "✗" + fail]
			if fail != "" and wd[1] == 0: bad += 1
		print(k, out)
	var D: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/trainer.json"))
	for t in JsbBuilder.TUNE:
		var o := ""
		for v in [t[3], t[4]]:
			var m := JsbModel.new(D, {t[0]: v})
			if not m.ok: bad += 1; o += " 載入失敗"; continue
			for i in 12 * 120: m.step(1 / 120.0, {"thr": 1.0, "ail": 0.4 if i > 1000 and i < 1200 else 0.0, "ele": 0.5 if i > 360 and i < 600 else 0.0, "rud": 0.0, "stab": true, "assistCoord": true, "assistStall": true})
			var fin := is_finite(m.pos.length() + m.vel.length() + m.w.length())
			if not fin or m.crash_info.contains("異常"): bad += 1
			o += "  %s→ 速%.1f 高%.0f 配平升%.2f 油%.2f%s" % [v, m.airspeed, m.pos.y, m.trim.ele, m.trim.thr, " 墜:" + m.crash_info if m.crashed else ""]
		print(t[2], o)
	print("RESULT bad=", bad); quit(bad)
