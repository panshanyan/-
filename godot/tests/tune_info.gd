# 性能估算和 JSBSim 實際試飛比對：最高速、靜推力、滾轉率、失速速度；以及單位換算來回一致
extends SceneTree
const DT := 1.0 / 120.0
func _init() -> void:
	var bad := 0 if OS.get_environment("RCGD_PLANES") != "" else 1       # 沒指定機型＝空跑，不算通過
	for k in OS.get_environment("RCGD_PLANES").split(",", false):
		for tn in [{}, {"mass": 130.0, "drag": 150.0, "power": 120.0}]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % k))
			var t0 := Time.get_ticks_usec(); var I := TuneInfo.new(d, tn); var t1 := Time.get_ticks_usec(); I.refresh(tn); var t2 := Time.get_ticks_usec()
			var m := JsbModel.new(d, tn)
			# 靜推力
			var th := 0.0
			if not I.jet:
				m.jsb.hold(400, PackedFloat64Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0]), 1.0)
				for i in I.ne: th += m.jsb.getp("propulsion/engine[%d]/thrust-lbs" % i) * 453.592
			else: th = I.st.thrust
			# 全油門定高平飛 25 秒（油門固定，用升降舵保持高度）
			_air(m, I.st.vmax * 0.9)
			for i in 25 * 120:
				var e := clampf((150.0 - m.pos.y) * 0.04 - m.vel.y * 0.08, -0.5, 0.5)
				m.step(DT, {"thr": 1.0, "ail": 0.0, "ele": e, "rud": 0.0, "stab": true, "rate": 1.0, "assistCoord": true})
			var vm := m.airspeed
			_air(m, I.st.vr)
			var roll := 0.0
			for i in 110:
				m.step(DT, {"thr": m.trim.thr, "ail": clampf(1.0 - m.trim.ail, -1, 1), "ele": 0.0, "rud": 0.0, "stab": false}); roll = maxf(roll, rad_to_deg(absf(m.w.z)))
			# 失速：收油門、定高慢慢拉，記錄還撐得住自己重量的最低速度
			# 失速速度：虛擬風洞，固定 12 m/s 掃攻角，讀 JSBSim 的升力與俯仰（升降舵拉到能平衡為止）
			var best := 0.0
			for ad in range(4, 27):
				var a := deg_to_rad(ad); var L := []; var Q := []
				for el in [0.0, 1.0]:
					var qq := Quaternion(Vector3(1, 0, 0), a)
					m.jsb.setp("rc/ail", 0); m.jsb.setp("rc/rud", 0); m.jsb.setp("rc/ele", el); m.jsb.setp("rc/n", 0); m.jsb.setp("rc/ge", 1)
					var h: PackedFloat64Array = m.jsb.hold(260, PackedFloat64Array([0, 0, 0, 0, 0, -12.0, qq.x, qq.y, qq.z, qq.w, 0, 0, 0]), 0.0)
					L.append((h[0] * sin(a) - h[2] * cos(a) + 9.79) * m.spec.mass); Q.append(h[4])
				if Q[0] < 0 and Q[1] < 0: continue
				best = maxf(best, lerpf(L[0], L[1], clampf(Q[0] / (Q[0] - Q[1]), 0.0, 1.0) if Q[0] < 0 else 0.0))
			var vs := 12.0 * sqrt(m.spec.mass * 9.79 / maxf(best, 0.01))
			var er := [I.st.thrust / th, I.st.vmax / vm, I.st.roll / roll, I.st.vs / vs]
			var ok: bool = absf(er[0] - 1) < 0.06 and absf(er[1] - 1) < 0.08 and absf(er[2] - 1) < 0.25 and absf(er[3] - 1) < 0.08 and not m.crashed
			if not ok: bad += 1
			print("%s%s %s 推力 %.0f/%.0fg 最高 %.0f/%.0fkm/h 滾轉 %.0f/%.0f 失速 %.0f/%.0fkm/h | 重心%.0f 中性點%.0f 壓降%.2fV %.0fA 彈%.1fm/s | 建立%dms 更新%dms" % [k, "*" if tn.size() else "", "✓" if ok else "✗", I.st.thrust, th, I.st.vmax * 3.6, vm * 3.6, I.st.roll, roll, I.st.vs * 3.6, vs * 3.6, I.st.cg, I.st.np, I.st.sag, I.st.amps, I.st.hop, (t1 - t0) / 1000, (t2 - t1) / 1000])
			if tn.is_empty():
				for t in JsbBuilder.TUNE:
					if I.hidden(t[0]): continue
					for f in [0.2, 0.8]:
						var p: float = lerpf(t[3], t[4], f)
						if absf(I.pct(t[0], I.unit(t[0], p), t[3], t[4]) - p) > 0.05: bad += 1; print("  換算不一致 ", t[0], " ", p)
	print("RESULT bad=", bad); quit(bad)

func _air(fm: FlightModel, v: float) -> void:
	fm.reset(0, 0, 0); fm.pos = Vector3(0, 150, 0); fm.vel = Vector3(0, 0, -v); fm.q = Quaternion(Vector3(1, 0, 0), fm.trim.pitch); fm.gust = 0; fm.wind = Vector3.ZERO
	for i in fm.eng_om.size(): fm.eng_om[i] = 900.0 if fm.spec.get("edf") else 650.0
	fm.on_ground = false; fm.air_time = 5.0; fm.gear_k = 0.0 if fm.spec.get("retract", false) else 1.0
