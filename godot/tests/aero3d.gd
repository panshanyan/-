# 3D 機：懸停時各軸舵效、吊機（自動駕駛穩住 15 秒）、大攻角慢飛、刀鋒、滾轉率
extends SceneTree
const DT := 1.0 / 120.0
var bad := 0
func _init() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sport.json"))
	var m := JsbModel.new(d)
	if not m.ok: print("載入失敗 ", m.err); quit(1); return
	var I := TuneInfo.new(d, {})
	print("推力 %.0fg 推重比 %.2f 電流 %.0fA %.0frpm 失速 %.0fkm/h 最高 %.0fkm/h 重心餘裕 %.0fmm 配平 %s" % [I.st.thrust, I.st.tw, I.st.amps, I.st.rpm, I.st.vs * 3.6, I.st.vmax * 3.6, I.st.margin, m.trim])
	_need("推重比", I.st.tw, 2.0, 2.8)
	# 懸停：機頭朝天、速度 0，油門調到推力＝重量，各舵打滿看角加速度（°/s²）
	var up := Quaternion(Vector3(1, 0, 0), PI / 2)
	var th := 0.5; var lo := 0.0; var hi := 1.0
	for i in 14:
		th = (lo + hi) / 2; var a := _h(m, up, th, 0, 0, 0)
		if a[0] < 0: lo = th
		else: hi = th
	var z := _h(m, up, th, 0, 0, 0)
	var e := _h(m, up, th, 0, 1, 0); var r := _h(m, up, th, 0, 0, 1); var ar := _h(m, up, th, 1, 0, 0); var al := _h(m, up, th, -1, 0, 0)
	print("懸停油門 %.2f 螺旋槳誘導風速 %.1f m/s 角加速度°/s²：不打舵(俯%.0f 偏%.0f 滾%.0f) 升降滿 %.0f 方向滿 %.0f 副翼右滿 %.0f 左滿 %.0f" % [th, m.jsb.getp("rc/vi0"), rad_to_deg(z[4]), rad_to_deg(z[5]), rad_to_deg(z[3]), rad_to_deg(e[4]), rad_to_deg(r[5]), rad_to_deg(ar[3]), rad_to_deg(al[3])])
	_need("懸停升降舵效", rad_to_deg(e[4] - z[4]), 1500, 9000); _need("懸停方向舵效", rad_to_deg(absf(r[5] - z[5])), 1000, 9000); _need("懸停反扭力（往左）", rad_to_deg(z[3]), -900, -40); _need("懸停副翼舵效", rad_to_deg(ar[3] - z[3]), 200, 9000)
	# 滾轉率
	_air(m, 0.0, 15.0)
	var roll := 0.0
	for i in 100: m.step(DT, {"thr": 0.6, "ail": 1.0, "ele": 0.0, "rud": 0.0, "stab": false}); roll = maxf(roll, rad_to_deg(absf(m.w.z)))
	print("滿副翼滾轉 %.0f°/s（估算 %.0f）" % [roll, I.st.roll]); _need("滾轉率", roll, 400, 1100)
	# 吊機：簡單自動駕駛保持機頭朝天與高度
	_air(m, PI / 2, 0.5); m.eng_om[0] = 600.0
	var worst := 0.0; var hy := [999.0, 0.0]; var it := 0.0; var dr := 0.0
	for i in 15 * 120:
		var nose := m.q * Vector3(0, 0, -1)
		var want := (Vector3.UP - Vector3(m.vel.x, 0, m.vel.z) * 0.06 - Vector3(m.pos.x - 0.0, 0, m.pos.z) * 0.012).normalized()
		var err := m.q.inverse() * nose.cross(want)
		it = clampf(it + (150.0 - m.pos.y) * 0.05 * DT, -0.3, 0.3)
		m.step(DT, {"thr": clampf(th + it + (150.0 - m.pos.y) * 0.08 - m.vel.y * 0.12, 0.05, 1.0), "ele": clampf(err.x * 1.6 - m.w.x * 0.16, -1, 1), "rud": clampf(-err.y * 1.6 + m.w.y * 0.16, -1, 1), "ail": clampf(m.w.z * 0.15, -1, 1), "stab": false})
		if i % 60 == 0 and OS.get_environment("DBG") == "2": print("t%.1f 傾%.0f err(%.2f,%.2f) w(%.2f,%.2f,%.2f) 舵(%.2f,%.2f,%.2f) 速%s 高%.1f 油%.2f" % [i * DT, rad_to_deg(nose.angle_to(Vector3.UP)), err.x, err.y, m.w.x, m.w.y, m.w.z, m.surf.ele, m.surf.rud, m.surf.ail, m.vel, m.pos.y, m.esc])
		if i > 360: worst = maxf(worst, rad_to_deg(nose.angle_to(Vector3.UP))); hy = [minf(hy[0], m.pos.y), maxf(hy[1], m.pos.y)]; dr = maxf(dr, Vector2(m.pos.x, m.pos.z).length())
	print("吊機 15 秒：最大傾斜 %.0f° 高度 %.1f～%.1fm 漂移 %.1fm 自轉 %.0f°/s %s" % [worst, hy[0], hy[1], dr, rad_to_deg(m.w.z), m.crash_info]); _need("吊機傾斜", worst, 0, 25); _need("吊機高度差", hy[1] - hy[0], 0, 6)
	# Harrier：機頭抬 45° 慢飛
	_air(m, 0.75, 6.0); var va := 0.0; var aa := 0.0; var ha := [999.0, 0.0]; it = 0.0
	for i in 12 * 120:
		var eu := m.euler()
		it = clampf(it + (150.0 - m.pos.y) * 0.05 * DT, -0.3, 0.3)
		m.step(DT, {"thr": clampf(0.55 + it + (150.0 - m.pos.y) * 0.08 - m.vel.y * 0.12, 0.05, 1.0), "ele": clampf((0.78 - eu.x) * 2.0 - m.w.x * 0.2, -1, 1), "ail": clampf(eu.z * 1.2 + m.w.z * 0.15, -1, 1), "rud": clampf(m.w.y * 0.25 + m.beta * 0.5, -1, 1), "stab": false})
		if i > 600: va += m.airspeed / 840.0; aa += rad_to_deg(m.alpha) / 840.0; ha = [minf(ha[0], m.pos.y), maxf(ha[1], m.pos.y)]
	print("Harrier：空速 %.0f km/h 攻角 %.0f° 高度差 %.1fm 坡度 %.0f° 升降舵 %.2f" % [va * 3.6, aa, ha[1] - ha[0], rad_to_deg(m.euler().z), m.surf.ele]); _need("Harrier 攻角", aa, 25, 60); _need("Harrier 高度差", ha[1] - ha[0], 0, 8)
	# 刀鋒：坡度 90°，方向舵撐住
	_air(m, 0.0, 16.0); m.q = Quaternion(Vector3(0, 0, 1), -PI / 2); var h2 := [999.0, 0.0]; var rs := 0.0
	for i in 5 * 120:
		var right := m.q * Vector3(1, 0, 0); var nose := m.q * Vector3(0, 0, -1)
		var climb := clampf((150.0 - m.pos.y) * 0.05 - m.vel.y * 0.08 + 0.25, -0.2, 0.6)
		m.step(DT, {"thr": 0.9, "rud": clampf(-(climb - nose.y) * 2.5 + m.w.y * 0.2 if right.y < 0 else (climb - nose.y) * 2.5 + m.w.y * 0.2, -1, 1), "ail": clampf(((m.q * Vector3(0, 1, 0)).y) * (1.5 if right.y < 0 else -1.5) + m.w.z * 0.1, -1, 1), "ele": clampf(-m.w.x * 0.2, -1, 1), "stab": false})
		if i % 30 == 0 and OS.get_environment("DBG") != "": print("t%.1f 高%.1f vy%.1f 速%.1f 側滑%.0f 攻%.0f 坡%.0f 機頭%.0f° 舵(%.2f,%.2f,%.2f) w(%.1f,%.1f,%.1f)" % [i * DT, m.pos.y, m.vel.y, m.airspeed, rad_to_deg(m.beta), rad_to_deg(m.alpha), rad_to_deg(m.euler().z), rad_to_deg(asin(nose.y)), m.surf.ele, m.surf.rud, m.surf.ail, m.w.x, m.w.y, m.w.z])
		if i > 120: h2 = [minf(h2[0], m.pos.y), maxf(h2[1], m.pos.y)]; rs = maxf(rs, absf(m.surf.rud))
	print("刀鋒 5 秒：高度 %.1f～%.1f 側滑 %.0f° 方向舵最多 %.0f%%" % [h2[0], h2[1], rad_to_deg(m.beta), rs * 100]); _need("刀鋒掉高度", 150.0 - h2[0], -20, 8)
	print("RESULT bad=", bad); quit(bad)

func _need(n: String, v: float, a: float, b: float) -> void:
	if not (v >= a and v <= b): bad += 1; print("  ✗ ", n, " ", v, " 應在 ", a, "～", b)
func _h(m: JsbModel, q: Quaternion, thr: float, ail: float, ele: float, rud: float) -> PackedFloat64Array:
	m.jsb.setp("rc/ail", ail); m.jsb.setp("rc/ele", ele); m.jsb.setp("rc/rud", rud); m.jsb.setp("rc/ge", 1); m.jsb.setp("rc/tp", 0)
	return m.jsb.hold(300, PackedFloat64Array([0, 0, 0, 0, 0, 0, q.x, q.y, q.z, q.w, 0, 0, 0]), thr)
func _air(fm: FlightModel, pitch: float, v: float) -> void:
	fm.reset(0, 0, 0); fm.gust = 0; fm.wind = Vector3.ZERO
	fm.pos = Vector3(0, 150, 0); fm.vel = Vector3(0, 0, -v); fm.q = Quaternion(Vector3(1, 0, 0), pitch); fm.eng_om[0] = 650.0; fm.on_ground = false; fm.air_time = 5.0
