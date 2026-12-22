# 不靠畫面的試飛：和 compare.gd 同樣操作（滑跑、拉起、轉彎），再加上滾轉率、失速、收油門滑行、落地彈跳
extends SceneTree
const DT := 1.0 / 120.0
func _init() -> void:
	var keys := OS.get_environment("RCGD_PLANES").split(",", false)
	if keys.is_empty(): keys = ["trainer"]
	var bad := 0
	for k in keys: bad += _run(k)
	print("RESULT bad=", bad)
	quit(bad)

func _run(k: String) -> int:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % k))
	var out := []
	for M in [FlightModel, JsbModel]:
		var fm: FlightModel = M.new(d)
		fm.reset(0, 40, 0); fm.gust = 0.0; fm.fixed_rng = 0.5
		var lift := -1.0; var top := 0.0; var t0 := Time.get_ticks_usec(); var alt := 0.0; var vmax := 0.0
		for i in 14 * 120:
			var t := i * DT
			fm.step(DT, {"thr": 1.0, "ail": 0.5 if (t > 8 and t < 10) else 0.0, "ele": 0.6 if (t > 3 and t < 5) else 0.0, "rud": 0.0, "stab": true, "rate": 1.0, "assistLvl": 0.7, "assistStall": true, "assistCoord": true})
			if lift < 0 and not fm.on_ground: lift = t
			vmax = max(vmax, fm.airspeed)
		var us := (Time.get_ticks_usec() - t0) / (14.0 * 120.0)
		var s1 := "離地%.1fs 高%.0fm 速%.0f %s %.0fµs/格" % [lift, fm.pos.y, fm.airspeed, "墜機:" + fm.crash_info if fm.crashed else "OK", us]
		# 手動：滿副翼滾轉率、滑行掉速、失速速度
		_air(fm, d)
		for i in 72: fm.step(DT, _c(fm.trim.thr, 1.0, 0, 0))
		var roll := rad_to_deg(absf(fm.w.z))
		_air(fm, d)
		var crashed_free := 0.0
		for i in 600: fm.step(DT, _c(fm.trim.thr, 0, 0, 0))
		var e := fm.euler()
		var s2 := "滿副翼%.0f°/s 放手5秒 坡度%.0f° 俯仰%.0f° 速%.1f" % [roll, rad_to_deg(e.z), rad_to_deg(e.x), fm.airspeed]
		_air(fm, d)
		var vs := 99.0
		for i in 900:
			fm.step(DT, _c(0.0, 0, min(1.0, i / 480.0), 0))
			if fm.CL > 0.4: vs = min(vs, fm.airspeed)
			if fm.stalled: break
		var s3 := "失速%.1f" % vs
		out.append([s1, s2, s3, fm.crashed]); print(k, " ", "JSBSim" if fm is JsbModel else "舊版  ", " ", s1, " | ", s2, " | ", s3)
		if fm is JsbModel and (not fm.ok or s1.contains("墜機") or lift < 0): return 1
	return 0

func _air(fm: FlightModel, _d: Dictionary) -> void:
	fm.reset(0, 0, 0)
	fm.pos = Vector3(0, 150, 0); fm.vel = Vector3(0, 0, -fm.spec.vref)
	fm.q = Quaternion(Vector3(1, 0, 0), fm.trim.pitch)
	for i in fm.eng_om.size(): fm.eng_om[i] = 900.0 if fm.spec.get("edf") else 650.0
	fm.on_ground = false; fm.air_time = 5.0; fm.gear_k = 0.0 if fm.spec.get("retract", false) else 1.0
func _c(t: float, a: float, e: float, r: float) -> Dictionary: return {"thr": t, "ail": a, "ele": e, "rud": r, "stab": false}
