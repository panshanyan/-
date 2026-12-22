# 飛行模型（JSBSim 版）：介面和 FlightModel 相同，主程式、教學、考照都不用改
#  飛行＝JSBSim；機身碰撞、擦地、翻滾＝Jolt；起落架＝彈簧阻尼（地面高度由 Jolt 射線偵測）
class_name JsbModel
extends FlightModel

const N := 4                      # 每個物理格（1/120 秒）JSBSim 跑 4 小步＝每秒 480 步
var jsb: RefCounted
var data0: Dictionary
var tune := {}
var T := {}
var body: PlaneBody
var ok := false
var err := ""
var volts := 0.0
var g_load := 1.0
var bounces := 0
var _om_last := -1.0
var _gnd := PackedFloat64Array()
var _nw := 0
var _spool := 0.0
var _roll := 0.065

static func available() -> bool: return ClassDB.class_exists("JsbFlight")

# 重心微調：所有相對重心的座標一起平移
static func shifted(d: Dictionary, t: Dictionary) -> Dictionary:
	var o: Dictionary = d.duplicate(true)
	var dz: float = t.cg / 100.0 * d.spec.S / d.spec.span
	if absf(dz) < 1e-6: return o
	o.spec.cg[2] += dz
	for s in o.strips:
		s.r[2] -= dz
	for w in o.wheels: w.z -= dz
	for h in o.hard: h.z -= dz
	for e in o.eng: e.r[2] -= dz
	return o

func _init(data: Dictionary, tn := {}) -> void:
	data0 = data; tune = tn
	T = JsbBuilder.merged(tn)
	var d := shifted(data, T)
	d.spec.mass = data.spec.mass * T.mass / 100.0
	super(d)
	_build(data, d)
	if ok:
		var jt = data.get("jtrim")
		if jt and tn.is_empty(): trim = jt.duplicate()
		else: solve_trim()
		reset()

func _build(data: Dictionary, d: Dictionary) -> void:
	if not available(): err = "沒有 JSBSim 擴充"; return
	var src: Dictionary = d.duplicate(); src.spec = d.spec.duplicate(); src.spec.mass = data.spec.mass
	var B := JsbBuilder.build(src, T)
	var root := "user://jsb"
	for p in ["aircraft/rc", "engine", "systems"]: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root + "/" + p))
	_write(root + "/aircraft/rc/rc.xml", B.xml)
	if not B.jet: _write(root + "/engine/rc_motor.xml", B.engine); _write(root + "/engine/rc_prop.xml", B.prop)
	jsb = ClassDB.instantiate("JsbFlight")
	if not jsb.load_model(ProjectSettings.globalize_path(root), "rc", 1.0 / 120.0 / N): err = jsb.get_error(); push_error("JSBSim: " + err); return
	for l in B.lags: jsb.add_lag(l[0], l[1], l[2], l[3])
	if not B.jet:
		var mo: Dictionary = B.motor
		jsb.set_motor(eng_r.size(), mo.kv, mo.volt, mo.R, 0.022 * mo.volt / 11.4 / pow(data.spec.mass / eng_r.size(), 0.7) * T.sag / 100.0)
	# 起落架：彈簧與阻尼隨機重調整；反彈程度＝回彈時的阻尼變小
	var g: Dictionary = spec.gear
	var wa := PackedFloat64Array()
	for h in wheels: wa.append_array([-h.z, h.x, -h.y, h.steer * 26.0 * D2R])
	_nw = wheels.size(); _gnd.resize(_nw * 4)
	_roll = 0.09 if g.get("skid", false) else 0.065
	jsb.set_gear(wa, g.k * T.gk / 100.0, g.c * T.gc / 100.0, g.c * clamp(1.6 - T.bounce / 100.0 * 1.1, 0.0, 1.6), 145.0 * spec.mass, 0.7 * T.tire / 100.0, _roll)
	_pan = B.panels; ok = true
	if spec.get("swing"): _push_swing(_pan)

var _pan: Array = []
func _push_swing(pan: Array) -> void:
	var sw: Dictionary = spec.swing
	var c := cos(sweep); var s2 := sin(sweep)
	var px: float = sw.px; var pz: float = sw.pz - cg.z
	for i in pan.size():
		var g: Dictionary = pan[i]
		if not g.swing: continue
		var x: float = absf(g.r.x) - px; var z: float = g.r.z - pz
		jsb.setp("rc/p%d/rx" % i, -(pz + (x * s2 + z * c)))
		jsb.setp("rc/p%d/ry" % i, g.side * (px + x * c - z * s2))

static func _write(p: String, s: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f: f.store_string(s); f.close()

func attach(parent: Node) -> void:
	body = PlaneBody.new(); body.setup(self); parent.add_child(body)

func detach() -> void:
	if body: body.queue_free(); body = null

func reset(x := 0.0, z := 40.0, heading := 0.0) -> void:
	super(x, z, heading)
	_om_last = -1.0; _spool = 0.0; bounces = 0; g_load = 1.0
	if jsb and ok:
		for i in _pan.size(): jsb.setp("rc/p%d/x" % i, 1.0)
		jsb.setp("rc/eps", 0.0); jsb.setp("rc/n", 0.0)
		if spec.get("swing"): _push_swing(_pan)
		# 停在地面的高度：最低的輪子剛好壓到平衡位置
		var lo := 1e9
		for h in wheels: lo = min(lo, (q * (cg + Vector3(h.x, h.y, h.z))).y)
		if lo < 1e8: pos.y = Terrain.height(pos.x, pos.z) - lo - spec.mass * G / (spec.gear.k * T.gk / 100.0 * max(2, _nw))
	if body: body.rearm()

# ---------- 配平：以 vref 平飛，解攻角、升降、油門、副翼、方向 ----------
func _hold(x: Array, n: int) -> Array:
	var qq := Quaternion(Vector3(1, 0, 0), x[0])
	jsb.setp("rc/ele", x[1]); jsb.setp("rc/ail", x[3]); jsb.setp("rc/rud", x[4])
	if spec.get("edf"): jsb.setp("rc/n", x[2])
	return Array(jsb.hold(n, PackedFloat64Array([0, 0, 0, 0, 0, -spec.vref, qq.x, qq.y, qq.z, qq.w, 0, 0, 0]), clamp(x[2], 0.0, 1.3)))

func solve_trim() -> float:
	jsb.setp("atmosphere/wind-north-fps", 0); jsb.setp("atmosphere/wind-east-fps", 0); jsb.setp("atmosphere/wind-down-fps", 0)
	jsb.setp("rc/tp", 0); jsb.setp("rc/ge", 1); jsb.setp("rc/gear", 0.0 if spec.get("retract", false) else 1.0)
	var x := [trim.pitch, trim.ele, clamp(trim.thr, 0.15, 0.9), 0.0, 0.0]
	if not spec.get("edf"): jsb.set_rpm(600.0 * 9.549)
	_hold(x, 240)
	var h := [0.01, 0.03, 0.04, 0.03, 0.03]
	var e := 1e9
	for it in 7:
		var r := _hold(x, 160)
		if r.size() < 6: return 1e9
		var rr := [r[0], r[2], r[3], r[4], r[5]]
		e = 0.0
		for v in rr: e += absf(v)
		if e < 0.02: break
		var J := []
		for k in 5:
			var y := x.duplicate(); y[k] += h[k]
			var q2 := _hold(y, 90)
			J.append([(q2[0] - r[0]) / h[k], (q2[2] - r[2]) / h[k], (q2[3] - r[3]) / h[k], (q2[4] - r[4]) / h[k], (q2[5] - r[5]) / h[k]])
		var dx := _solve(J, rr)
		var lim := [0.05, 0.3, 0.25, 0.3, 0.3]
		for k in 5: x[k] -= clamp(dx[k], -lim[k], lim[k])
		x[0] = clamp(x[0], -0.15, 0.25); x[2] = clamp(x[2], 0.02, 1.0)
		for k in [1, 3, 4]: x[k] = clamp(x[k], -0.9, 0.9)
	trim = {"pitch": x[0], "ele": x[1], "thr": x[2], "ail": x[3], "rud": x[4]}
	return e

# 解 J^T·dx = r（J[k] 是第 k 個未知數對各殘差的導數）
static func _solve(J: Array, r: Array) -> Array:
	var n := r.size(); var A := []
	for i in n:
		var row := []
		for k in n: row.append(J[k][i])
		row.append(r[i]); A.append(row)
	for c in n:
		var p := c
		for i in range(c, n): if absf(A[i][c]) > absf(A[p][c]): p = i
		var t = A[c]; A[c] = A[p]; A[p] = t
		if absf(A[c][c]) < 1e-9: A[c][c] = 1e-9
		for i in n:
			if i == c: continue
			var f: float = A[i][c] / A[c][c]
			for k in range(c, n + 1): A[i][k] -= f * A[c][k]
	var o := []
	for i in n: o.append(A[i][n] / A[i][i])
	return o

# ---------- 舵面：伺服機速度可調 ----------
func _mv(k: String, cmd: float, mx: float, dt: float) -> void:
	super(k, cmd, mx, dt * T.servo / 100.0)

# ---------- 每個物理格 ----------
func step(dt: float, ctrl: Dictionary) -> void:
	if crashed: return
	if not ok: super(dt, ctrl); return
	if body and body.armed: _from_jolt()
	if crashed: return
	cgp = pos + q * cg
	agl = pos.y - Terrain.height(pos.x, pos.z)
	update_wind(dt, agl, airspeed)
	if spec.get("retract", false):
		var dn: bool = agl < (4.0 if vel.y > 0.5 else 12.0) or on_ground
		gear_k = clamp(gear_k + (1.0 if dn else -1.0) * dt / 1.2, 0.0, 1.0)
	var was_air := not on_ground
	var air0 := air_time
	control(dt, ctrl)
	esc += (ctrl.thr - esc) * min(1.0, dt / 0.06)
	var jet = spec.get("edf")
	if jet and (_om_last < 0 or absf(eng_om[0] - _om_last) > 1.0): _spool = eng_om[0] / 1500.0
	elif not jet and (_om_last < 0 or absf(eng_om[0] - _om_last) > 1.0): jsb.set_rpm(eng_om[0] * 9.549297)
	if jet:
		var live := 0.0
		for b in eng_ok: live += 1.0 if b else 0.0
		_spool += (esc * sqrt(live / eng_ok.size()) - _spool) * min(1.0, dt / 0.45)
		jsb.setp("rc/n", _spool)
	if spec.get("swing"):
		var s0 := sweep
		var want: float = _smooth(airspeed / spec.vref, spec.swing.v0, spec.swing.v1) * spec.swing.max
		sweep += clamp(want - sweep, -0.5 * dt, 0.5 * dt)
		if absf(sweep - s0) > 1e-5: _push_swing(_pan)
	var hb: float = max(0.05, agl + spec.wing.y) / spec.span
	var g16: float = pow(16.0 * hb, 2)
	jsb.setp("rc/ge", g16 / (1.0 + g16)); jsb.setp("rc/gear", gear_k); jsb.setp("rc/tp", turb[3])
	jsb.setp("rc/ail", surf.ail); jsb.setp("rc/ele", surf.ele); jsb.setp("rc/rud", surf.rud)
	jsb.setp("atmosphere/wind-north-fps", -air.z / 0.3048); jsb.setp("atmosphere/wind-east-fps", air.x / 0.3048); jsb.setp("atmosphere/wind-down-fps", -air.y / 0.3048)
	_probe_ground()
	jsb.set_rolling(0.2 if jet and ctrl.thr < 0.03 else _roll)
	var fail := 0
	for i in eng_ok.size(): if not eng_ok[i]: fail |= 1 << i
	var v0 := vel
	var r: PackedFloat64Array = jsb.step(N, PackedFloat64Array([cgp.x, cgp.y, cgp.z, vel.x, vel.y, vel.z, q.x, q.y, q.z, q.w, w.x, w.y, w.z]), esc, fail, surf.rud - trim.rud)
	if r.size() < 20 or not is_finite(r[0] + r[3] + r[6] + r[10]):
		push_error("JSBSim: " + jsb.get_error()); crash("飛行計算異常，請還原微調參數"); return
	cgp = Vector3(r[0], r[1], r[2]); vel = Vector3(r[3], r[4], r[5])
	q = Quaternion(r[6], r[7], r[8], r[9]).normalized(); w = Vector3(r[10], r[11], r[12])
	pos = cgp - q * cg
	touch = r[13] > 0.5; amps = r[15]; volts = r[16]
	if jet:
		for i in eng_om.size(): eng_om[i] = _spool * 1500.0
	else:
		for i in eng_om.size(): eng_om[i] = r[17]
	_om_last = eng_om[0]
	var vb := q.inverse() * (vel - air)
	airspeed = vb.length()
	alpha = atan2(-vb.y, -vb.z) if airspeed > 0.5 else 0.0
	beta = atan2(vb.x, Vector2(vb.y, vb.z).length()) if airspeed > 0.5 else 0.0
	CL = jsb.getp("rc/clw"); sep_w = jsb.getp("rc/sep")
	g_load += (((q.inverse() * ((vel - v0) / dt + Vector3(0, G, 0))).y / G) - g_load) * min(1.0, dt / 0.05)
	if touch and was_air: td_vy = r[18]
	if touch and r[14] > 5.0 * T.tough / 100.0: crash("落地太重 (%.1f m/s)" % r[14]); return
	if touch:
		if was_air:
			if air0 > 3.0: event = {"type": "landing", "text": "完美降落！" if td_vy < 1.5 else "安全降落", "score": Vector2(vel.x, vel.z).length(), "vy": td_vy}
			elif air0 > 0.08: bounces += 1
		air_time = 0.0
	else: air_time += dt
	on_ground = touch
	stalled = sep_w > 0.28 and airspeed > 2.0 and not on_ground
	if body: body.drive(dt)

func _probe_ground() -> void:
	var up: bool = gear_k < 0.5
	var near: bool = agl < 4.0 + spec.span
	var sp: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state if body and body.is_inside_tree() and near and body.ground_ready() else null
	for i in _nw:
		var h: Dictionary = wheels[i]
		var y := -1e9; var n := Vector3.UP
		if near and not up:
			var p := cgp + q * Vector3(h.x, h.y, h.z)
			y = Terrain.height(p.x, p.z)
			if sp:
				var rq := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.6, 0), p - Vector3(0, 1.5, 0), PlaneBody.L_GROUND)
				var hit := sp.intersect_ray(rq)
				if hit: y = hit.position.y; n = hit.normal
		_gnd[i * 4] = y; _gnd[i * 4 + 1] = n.x; _gnd[i * 4 + 2] = n.y; _gnd[i * 4 + 3] = n.z
	jsb.set_ground(_gnd)

# Jolt 解完碰撞後，把被撞開的速度與位置交回 JSBSim
func _from_jolt() -> void:
	var c := body.take()
	if c.is_empty(): return
	for h in c.hits:
		var hd: Dictionary = hard[h.i]
		var k: float = T.tough / 100.0
		if h.vn > 3.5 * k or h.vt > max(4.0, hd.vmax) * k: crash(hd.why); return
	vel = c.v; q = c.q; cgp = c.p; pos = cgp - q * cg
	w = q.inverse() * c.w

func crash(why: String) -> void:
	super(why)
	if body: body.disarm()
