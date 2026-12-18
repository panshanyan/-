# 比對 GDScript 物理和網頁版：同樣的操作飛 14 秒，逐秒列出位置、速度、姿態差異
# 執行：godot --headless --path godot -s tests/compare.gd
extends SceneTree

func _init() -> void:
	var keys := OS.get_environment("RCGD_PLANES").split(",", false)
	if keys.is_empty(): keys = ["f104"]
	for k in keys: _run(k)
	quit()

func _run(key: String) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % key))
	var ref: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s_ref.json" % key))
	var fm := FlightModel.new(data)
	fm.reset(0, 40, 0); fm.gust = 0.0; fm.fixed_rng = 0.5
	var worst := 0.0
	var t0 := Time.get_ticks_usec()
	for i in range(0, 60 * 14 + 1):
		var t := i / 60.0
		var ctrl := {"thr": 1.0, "ail": 0.5 if (t > 8 and t < 10) else 0.0, "ele": 0.6 if (t > 3 and t < 5) else 0.0, "rud": 0.0, "stab": true, "rate": 1.0, "assistLvl": 0.7, "assistStall": true, "assistCoord": true}
		if i % 30 == 0:
			var e := fm.euler()
			var r: Array = ref[i / 30]
			var dp := Vector3(fm.pos.x - r[1], fm.pos.y - r[2], fm.pos.z - r[3]).length()
			worst = max(worst, dp)
			if i % 120 == 0 and keys_verbose():
				print("t=%4.1f  網頁版 (%.2f, %.2f, %.2f) %.1f m/s  Godot (%.2f, %.2f, %.2f) %.1f m/s  位置差 %.3f m  姿態差 %.2f°" % [t, r[1], r[2], r[3], r[10], fm.pos.x, fm.pos.y, fm.pos.z, fm.airspeed, dp, rad_to_deg(Vector3(e.x - r[7], e.y - r[8], e.z - r[9]).length())])
		fm.step(1.0 / 60.0, ctrl)
	print(key, "  最大位置差 %.3f m；14 秒物理計算耗時 %.1f ms；%s" % [worst, (Time.get_ticks_usec() - t0) / 1000.0, fm.crash_info if fm.crashed else "沒墜機"])

func keys_verbose() -> bool:
	return OS.get_environment("RCGD_V") != ""
