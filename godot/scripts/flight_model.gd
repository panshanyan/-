# 固定翼 RC 飛機物理（與手機網頁版 web/physics.js 同一套模型的 GDScript 版本）
# 飛機參數、氣動分段、配平值由 tools/export_spec.mjs 從網頁版匯出成 data/<機型>.json，兩邊算的是同一架飛機
# 座標與網頁版相同（也和 Godot 相同）：前方 -Z、上方 +Y、右方 +X
# 角速度 w：x=俯仰（抬頭+）、y=偏航（左+）、z=滾轉（左+）；pos 是模型原點，重心在 spec.cg
class_name FlightModel
extends RefCounted

const RHO := 1.225
const G := 9.81
const D2R := PI / 180.0
const NU := 1.48e-5
const SUB := 2          # 物理每秒 120 次 × 2 小步＝每秒 240 步（和網頁版 60 幀 × 4 相同）

class Strip:
	var kind: int; var side: float; var S: float; var ch: float
	var c: Vector3; var n: Vector3; var s: Vector3; var r: Vector3
	var AR: float; var kInd: float; var a0: float; var cm0: float; var stall: float; var cd0: float
	var tau: float; var em: float; var mov: bool
	var sep := 1.0; var al := 0.0
	var swing := false; var r0 := Vector3.ZERO

var spec: Dictionary
var strips: Array[Strip] = []
var wheels: Array = []
var hard: Array = []
var eng_r: Array[Vector3] = []
var eng_om: Array[float] = []
var eng_ok: Array[bool] = []           # 考照緊急程序可讓某具動力失效
var eng_vi: Array[float] = []           # 滑流誘導速度
var eng_sw: Array[float] = []           # 滑流旋轉
var eng_I: Array[float] = []            # 馬達電流
var p_axis := Vector3(0, 0, -1)
var pA := 0.0
var J0 := 1.0
var ar0 := 1.0
var sweep := 0.0
var amps := 0.0
var trim: Dictionary
var rest_pitch: float
var rest_y: float
var gear_h: float
var cg: Vector3
var inertia: Vector3

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var q := Quaternion.IDENTITY
var w := Vector3.ZERO
var cgp := Vector3.ZERO
var wind := Vector3.ZERO     # 10 m 高的平均風
var gust := 0.0              # 亂流強度 0~1
var air := Vector3.ZERO
var turb := [0.0, 0.0, 0.0, 0.0]
var surf := {"ail": 0.0, "ele": 0.0, "rud": 0.0}
var F := Vector3.ZERO
var M := Vector3.ZERO
var agl := 50.0
var airspeed := 0.0
var alpha := 0.0
var beta := 0.0
var CL := 0.0
var sep_w := 0.0
var eps_cl := 0.0
var esc := 0.0
var thrust := 0.0
var gear_k := 1.0
var on_ground := true
var touch := false
var crashed := false
var crash_info := ""
var air_time := 0.0
var event = null                       # {type: crash/landing, text, score, vy}
var td_vy := 0.0
var stalled := false
var stab_active := false
var iP := 0.0
var iR := 0.0
var rng := RandomNumberGenerator.new()
var fixed_rng := -1.0        # 比對測試用：固定亂數

static func v3(a) -> Vector3: return Vector3(a[0], a[1], a[2])

func _init(data: Dictionary) -> void:
	spec = data.spec
	cg = v3(spec.cg); inertia = v3(spec.inertia)
	trim = data.trim; rest_pitch = data.restPitch; rest_y = data.restY; gear_h = data.gearH
	for o in data.strips:
		var st := Strip.new()
		st.kind = o.kind; st.side = o.side; st.S = o.S; st.ch = o.ch
		st.c = v3(o.c); st.n = v3(o.n); st.s = v3(o.s); st.r = v3(o.r)
		st.AR = o.AR; st.kInd = o.kInd; st.a0 = o.a0; st.cm0 = o.cm0; st.stall = o.stall; st.cd0 = o.cd0
		st.tau = o.tau; st.em = o.get("em", 0.0); st.mov = o.get("mov", false)
		st.swing = o.get("swing", false); if st.swing: st.r0 = v3(o.r0)
		strips.append(st)
	wheels = data.wheels; hard = data.hard
	for e in data.eng:
		eng_r.append(v3(e.r)); eng_om.append(0.0); eng_ok.append(true); eng_vi.append(0.0); eng_sw.append(0.0); eng_I.append(0.0)
	p_axis = v3(data.pAxis); pA = data.pA; J0 = data.J0 if data.J0 != null else 1.0; ar0 = data.ar0
	rng.randomize()
	reset()

func reset(x := 0.0, z := 40.0, heading := 0.0) -> void:
	pos = Vector3(x, Terrain.height(x, z) + rest_y, z)
	vel = Vector3.ZERO; w = Vector3.ZERO
	q = Basis.from_euler(Vector3(rest_pitch, heading, 0), EULER_ORDER_YXZ).get_rotation_quaternion()
	on_ground = true; crashed = false; crash_info = ""; air_time = 0.0; event = null
	alpha = 0.0; beta = 0.0; airspeed = 0.0; stalled = false; sep_w = 0.0
	gear_k = 1.0; esc = 0.0; thrust = 0.0; eps_cl = 0.0; iP = 0.0; iR = 0.0; stab_active = false
	for i in eng_om.size(): eng_om[i] = 0.0; eng_ok[i] = true; eng_vi[i] = 0.0; eng_sw[i] = 0.0
	sweep = 0.0; amps = 0.0
	surf.ail = trim.ail; surf.ele = trim.ele; surf.rud = trim.rud
	for st in strips: st.sep = 1.0; st.al = 0.0
	turb = [0.0, 0.0, 0.0, 0.0]

func euler() -> Vector3: return Basis(q).get_euler(EULER_ORDER_YXZ)
func rpm() -> float:
	var a := 0.0
	for o in eng_om: a += o
	return a / max(1, eng_om.size())

# ---------- 風：地表風剪＋Dryden 低空亂流 ----------
func _rn() -> float:
	if fixed_rng >= 0.0: return (fixed_rng * 4.0 - 2.0) * 1.732
	var a := 0.0
	for i in 4: a += rng.randf()
	return (a - 2.0) * 1.732

func update_wind(dt: float, hgt: float, V: float) -> void:
	var W := Vector2(wind.x, wind.z).length()
	var z0 := 0.03
	var shear := log((clamp(hgt, 0.0, 120.0) + z0) / z0) / log((10.0 + z0) / z0)
	if W > 0.01 and gust > 0.0:
		var ft: float = clamp(hgt, 1.5, 300.0) * 3.281
		var k: float = 0.177 + 0.000823 * ft
		var sw: float = 0.22 * W * gust * min(1.0, 0.35 + hgt / 8.0)
		var su := sw / pow(k, 0.4)
		var Lw: float = clamp(hgt, 1.5, 300.0)
		var Lu := Lw / pow(k, 1.2)
		var Va: float = max(V, max(W, 2.0))
		var ou := func(x: float, s: float, L: float) -> float:
			var a := exp(-Va * dt / L)
			return x * a + s * sqrt(1.0 - a * a) * _rn()
		turb[0] = ou.call(turb[0], su, Lu); turb[1] = ou.call(turb[1], su, Lu); turb[2] = ou.call(turb[2], sw, Lw)
		var b: float = spec.span
		turb[3] = ou.call(turb[3], 0.95 * sw / pow(2.0 * Lw * b * b, 1.0 / 3.0), 4.0 * b / PI * 1.5)
	else:
		for i in 4: turb[i] *= 0.98
	var ux := wind.x / W if W > 0.01 else 0.0
	var uz := wind.z / W if W > 0.01 else 1.0
	var a2: float = W * shear + turb[0]
	air = Vector3(ux * a2 - uz * turb[1], turb[2], uz * a2 + ux * turb[1])

static func _smooth(x: float, a: float, b: float) -> float:
	var t: float = clamp((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func _add(f: Vector3, r: Vector3) -> void:
	F += f
	M += r.cross(f)

# ---------- 氣動力＋推力（機身座標，對重心）----------
func aero(dt: float, thr: float) -> void:
	F = Vector3.ZERO; M = Vector3.ZERO
	var sp := spec
	var vb := q.inverse() * (vel - air)
	var vx := vb.x; var vy := vb.y; var vz := vb.z
	var V := vb.length()
	airspeed = V
	alpha = atan2(-vy, -vz) if V > 0.5 else 0.0
	beta = atan2(vx, Vector2(vy, vz).length()) if V > 0.5 else 0.0
	var Va := vb.dot(p_axis)
	var Vf: float = max(0.0, Va)
	var R: float = sp.prop.D / 2.0
	var motor = sp.get("motor")
	var Jp: float = motor.J if motor else 0.0
	thrust = 0.0; amps = 0.0
	var jet = sp.get("edf")
	for i in eng_r.size():
		if jet:   # 噴射（涵道風扇）：推力＝質量流率×（噴流速度−空速），轉速有慣性，沒有滑流
			eng_om[i] += ((thr if eng_ok[i] else 0.0) * 1500.0 - eng_om[i]) * min(1.0, dt / 0.45)
			var nn := eng_om[i] / 1500.0
			var T: float = jet.T0 * (nn * nn - nn * Vf / jet.Ve)
			if T < 0: T *= 0.3
			thrust += T
			_add(Vector3(0, 0, -T), eng_r[i])
			var hz := -2.2e-5 * eng_om[i] * 3.0
			M.x -= w.y * hz; M.y += w.x * hz
			continue
		var TQ := prop_aero(eng_om[i] / 6.2832, Va)
		var Qm := motor_torque(thr, i)
		eng_om[i] = max(0.0, eng_om[i] + (Qm - TQ.y) / Jp * dt)
		var T2: float = TQ.x
		thrust += T2; amps += eng_I[i]
		_add(p_axis * T2, eng_r[i])
		M -= p_axis * Qm                                   # 反扭力
		M -= w.cross(p_axis * (Jp * eng_om[i]))             # 陀螺力矩
		if T2 > 0 and V > 1.0:                              # P 因子
			var kp: float = 0.35 * T2 * sp.prop.D / 2.0
			M.y += kp * clamp(alpha, -0.6, 0.6); M.x += kp * clamp(beta, -0.6, 0.6)
		eng_vi[i] = 0.5 * (-Vf + sqrt(Vf * Vf + 2.0 * T2 / (RHO * pA))) if T2 > 0 else 0.0
		eng_sw[i] = 0.3 * 2.0 * max(0.0, TQ.y) / (RHO * pA * max(2.0, Vf + eng_vi[i]) * R * R) if T2 > 0 else 0.0
	if sp.get("swing"): set_sweep(dt, V)
	# 地面效應、下洗
	var hb: float = max(0.05, agl + sp.wing.y) / sp.span
	var g16: float = pow(16.0 * hb, 2)
	var ge := g16 / (1.0 + g16)
	var ARw: float = sp.span * sp.span / sp.S
	var eps := 1.75 * eps_cl / (PI * ARw) * ge
	var tp: float = turb[3]
	var cl_sum := 0.0; var s_sum := 0.0; var sep_sum := 0.0
	var ail_max: float = sp.ail.max; var ail_diff: float = sp.ail.diff
	var tail_max: float = sp.tail.get("max", 0.0); var tail_ail: float = sp.tail.get("ail", 0.0)
	var fin_max: float = sp.fin.max
	var canard_max: float = sp.canard.max if sp.get("canard") else 0.0
	for st in strips:
		var r := st.r
		var ux := vx + w.y * r.z - w.z * r.y
		var uy := vy + w.z * r.x - w.x * r.z
		var uz := vz + w.x * r.y - w.y * r.x
		if st.kind == 0: uy += tp * r.x
		elif st.kind == 1: uy += eps * max(0.0, -vz)
		for e in eng_r.size():                               # 螺旋槳滑流吹過翼面
			var vi := eng_vi[e]
			if vi <= 0.05: continue
			var er := eng_r[e]
			var dz := r.z - er.z; var dy := r.y - er.y; var dx := r.x - er.x
			var rad := Vector2(dx, dy).length()
			var kk := 1.0 + dz / sqrt(dz * dz + R * R)
			var Rs := R * sqrt((Vf + vi) / (Vf + kk * vi)) + 0.06 * dz
			var wt := 1.0 - _smooth(rad, Rs * 0.75, Rs * 1.3)
			if wt > 0:
				uz -= kk * vi * wt * 0.9
				var swr := eng_sw[e] * wt
				ux -= swr * dy; uy += swr * dx
		var c := st.c; var n := st.n
		var vc := ux * c.x + uy * c.y + uz * c.z
		var vn := ux * n.x + uy * n.y + uz * n.z
		var V2 := vc * vc + vn * vn
		if V2 < 0.01: continue
		var Vs := sqrt(V2)
		var af := atan2(-vn, vc)
		var al := af
		var de := 0.0
		if st.kind == 0:
			var a: float = -st.side * surf.ail
			de = (a * (ail_diff if a > 0 else 1.0) * ail_max - st.em * surf.ele) * D2R
		elif st.kind == 1: de = (-surf.ele * tail_max - st.side * surf.ail * tail_ail) * D2R
		elif st.kind == 2: de = -surf.rud * fin_max * D2R
		else: de = surf.ele * canard_max * D2R
		if st.mov: al += de; de = 0.0
		var Re := Vs * st.ch / NU
		var reK: float = clamp(log(Re / 130000.0), -1.2, 0.8)
		var ind := st.kInd / (PI * 0.9 * st.AR) * (ge if st.kind == 0 else 1.0)
		var a2 := 5.7
		var sl := a2 / (1.0 + a2 * ind)
		var aa := al - st.a0 + st.tau * de
		var CLa := sl * aa
		var ae := al - CLa * ind
		var stl := st.stall + 2.2 * D2R * reK - 0.25 * st.tau * de * signf(al)
		var sn := st.stall + st.a0 + st.a0 * 0.2
		var tc: float = st.ch / max(3.0, Vs)
		var aD: float = ae - 2.5 * tc * clamp((al - st.al) / max(dt, 1e-4), -15.0, 15.0)
		var x0 := 1.0 / (1.0 + exp(((aD - stl) if aD >= 0 else (-aD - sn)) / (1.5 * D2R)))
		st.sep += (x0 - st.sep) * min(1.0, dt / (4.0 * tc))
		st.al = al
		var x := st.sep
		var kf := (1.0 + sqrt(x)) / 2.0
		var pl := _smooth(abs(ae), stl + 2.0 * D2R, stl + 14.0 * D2R)
		var sa := sin(al); var ca := cos(al); var sf := sin(af); var cf := cos(af)
		var eff: float = max(0.3, x)
		var cl := CLa * kf * kf * (1.0 - pl) + (1.05 * sin(2.0 * al) + 0.5 * st.tau * de * eff) * pl
		var cd: float = st.cd0 * exp(-0.35 * reK) + 0.008 * cl * cl + cl * cl * ind * (1.0 - pl) + 0.012 * abs(de) + (1.0 - x) * (0.03 + 1.8 * sa * sa)
		var cn: float = cl * ca + cd * sa
		var cm: float = (st.cm0 - 0.55 * st.tau * de) * x * (1.0 - pl) - (1.0 - x) * 0.2 * cn
		var qd := 0.5 * RHO * V2 * st.S
		var L: float = qd * cl; var Dg: float = qd * cd
		var fn: float = L * cf + Dg * sf; var fc: float = L * sf - Dg * cf
		_add(n * fn + c * fc, r)
		M += st.s * (qd * st.ch * cm)
		if st.kind == 0: cl_sum += cl * st.S; s_sum += st.S; sep_sum += (1.0 - x) * st.S
	var CLw := cl_sum / (s_sum if s_sum > 0 else 1.0)
	CL = CLw; sep_w = sep_sum / (s_sum if s_sum > 0 else 1.0)
	eps_cl += (CLw - eps_cl) * min(1.0, dt * max(2.0, V) / max(0.2, sp.tail.z - sp.wing.z))
	# 機身：正面阻力、側向橫流、Munk 不穩定力矩
	var qb := 0.5 * RHO * V
	var cda: float = sp.fus.cda + (0.0022 * gear_k if sp.get("retract", false) else 0.0)
	_add(Vector3(-qb * cda * vx, -qb * cda * vy, -qb * cda * vz), Vector3.ZERO)
	for sd in sp.fus.side:
		var r := Vector3(0, sd[1] - cg.y, sd[0] - cg.z)
		var ux := vx + w.y * r.z - w.z * r.y
		var uy := vy - w.x * r.z
		var k: float = 0.5 * RHO * sd[2]
		_add(Vector3(-k * ux * (0.9 * abs(ux) + 0.25 * V), -k * 0.8 * uy * (0.9 * abs(uy) + 0.2 * V), 0), r)
	var mk: float = RHO * sp.fus.vol * 0.7 * -vz
	M.y -= mk * vx; M.x -= mk * vy

# 螺旋槳：n=轉/秒、Va=軸向空速 → (推力, 吸收扭力)
func prop_aero(n: float, Va: float) -> Vector2:
	var p: Dictionary = spec.prop
	var D: float = p.D
	var v: float = max(0.0, Va) / (J0 * D)
	if p.get("fold", false) and n < 12.0: return Vector2.ZERO
	var k: float = p.get("k", 1.0)
	var T: float = k * 0.105 * RHO * pow(D, 4) * (n * n - 0.35 * n * v - 0.65 * v * v)
	var Q: float = k * 0.043 * RHO * pow(D, 5) / TAU * (n * n + 0.2 * n * v - 0.95 * v * v)
	if T < 0: T *= 0.18
	if Q < 0: Q *= 0.3
	return Vector2(T, Q)

# 無刷馬達：電流＝（油門電壓−反電動勢）／內阻，電調不回充
func motor_torque(thr: float, i: int) -> float:
	var m: Dictionary = spec.motor
	var Kt: float = 60.0 / (TAU * m.kv)
	var I: float = ((thr if eng_ok[i] else 0.0) * m.volt - eng_om[i] * Kt) / m.R
	if I < 0: I = 0.0
	eng_I[i] = I if thr > 0.01 else 0.0
	var fr: float = m.I0 * Kt if eng_om[i] > 1.0 else 0.0
	return I * Kt - fr

# F-14：依空速自動收放外翼，壓力中心跟著後移
func set_sweep(dt: float, V: float) -> void:
	var sw: Dictionary = spec.swing
	var want: float = _smooth(V / spec.vref, sw.v0, sw.v1) * sw.max
	sweep += clamp(want - sweep, -0.5 * dt, 0.5 * dt)
	var c := cos(sweep); var s2 := sin(sweep)
	var px: float = sw.px; var pz: float = sw.pz - cg.z
	for o in strips:
		if not o.swing: continue
		var x: float = abs(o.r0.x) - px; var z: float = o.r0.z - pz
		o.r.x = o.side * (px + x * c - z * s2); o.r.z = pz + (x * s2 + z * c)
		o.AR = ar0 * (0.45 + 0.55 * c)

# ---------- 自穩／輔助 → 舵面（-1..1，含微調）----------
func control(dt: float, ctrl: Dictionary) -> void:
	var s := spec
	var lvl: float = ctrl.get("assistLvl", 1.0)
	var ail: float = ctrl.ail; var ele: float = ctrl.ele; var rud: float = ctrl.rud
	var on: bool = ctrl.get("stab", false) and not on_ground
	var K: Array = s.ctl if s.get("ctl") else [1, 1, 1]
	if on and not stab_active: iP = 0.0; iR = 0.0
	stab_active = on
	if on:
		var e := euler()
		var rt: float = max(0.3, ctrl.get("rate", 1.0))
		var desB: float = clamp(-ctrl.ail / rt, -1.0, 1.0) * 50.0 * D2R
		var desP: float = trim.pitch + clamp(ctrl.ele / rt, -1.0, 1.0) * 28.0 * D2R
		var V: float = max(6.0, airspeed)
		var sc: float = clamp(pow(s.vref / V, 2), 0.4, 2.2)
		var psi := G * tan(clamp(e.z, -1.0, 1.0)) / V
		var wz: float = clamp((desB - e.z) * 4.5, -2.4, 2.4)
		var wx: float = clamp((desP - e.x) * 3.0, -1.4, 1.4) + psi * sin(e.z)
		var ez := wz - w.z; var ex := wx - w.x
		iR = clamp(iR + ez * dt * 0.5, -0.25, 0.25); iP = clamp(iP + ex * dt * 1.2, -0.6, 0.6)
		ail = clamp(-(ez * 0.28 + iR) * sc * K[2], -1.0, 1.0)
		ele = clamp((ex * 0.38 + iP) * sc * K[0], -1.0, 1.0)
		rud = clamp(ctrl.rud + (w.y - psi * cos(e.z)) * 0.18 * sc * K[1] + beta * 0.8 * K[1], -1.0, 1.0)
	if ctrl.get("assistStall", false) and not on_ground:
		var m: float = alpha - 0.78 * (s.wing.stall + 2.0 + (5.0 if s.get("edf") else 0.0)) * D2R
		if m > 0: ele -= clamp(m * 9.0, 0.0, 1.4) * lvl
	if ctrl.get("assistCoord", false) and not on_ground: rud += clamp(beta * 2.2, -0.6, 0.6) * lvl
	_mv("ail", ail + trim.ail, s.ail.max, dt); _mv("ele", ele + trim.ele, s.tail.get("max", 25.0), dt); _mv("rud", rud + trim.rud, s.fin.max, dt)

func _mv(k: String, cmd: float, mx: float, dt: float) -> void:   # 伺服機 60°/0.13 s
	var st: float = spec.get("servo", 460.0) / mx * dt
	var d: float = clamp(cmd, -1.15, 1.15) - surf[k]
	surf[k] += clamp(d, -st, st)

# ctrl: {thr 0..1, ail -1..1（右+）, ele -1..1（拉＝抬頭+）, rud -1..1（右+）, stab, ...}
func step(dt: float, ctrl: Dictionary) -> void:
	if crashed: return
	cgp = pos + q * cg
	agl = pos.y - Terrain.height(pos.x, pos.z)
	update_wind(dt, agl, airspeed)
	touch = false
	if spec.get("retract", false):
		var dn: bool = agl < (4.0 if vel.y > 0.5 else 12.0) or on_ground
		gear_k = clamp(gear_k + (1.0 if dn else -1.0) * dt / 1.2, 0.0, 1.0)
	var was_air := not on_ground
	var air0 := air_time
	var sub := dt / SUB
	for i in SUB:
		if crashed: break
		_sub(sub, ctrl)
	pos = cgp - q * cg
	if crashed: return
	if touch:
		if was_air and air0 > 3.0:
			event = {"type": "landing", "text": "完美降落！" if td_vy < 1.5 else "安全降落", "score": Vector2(vel.x, vel.z).length(), "vy": td_vy}
		air_time = 0.0
	else: air_time += dt
	on_ground = touch
	stalled = sep_w > 0.28 and airspeed > 2.0 and not on_ground

func _sub(dt: float, ctrl: Dictionary) -> void:
	var s := spec
	control(dt, ctrl)
	esc += (ctrl.thr - esc) * min(1.0, dt / 0.06)
	aero(dt, esc)
	var f := q * F
	var fx: float = f.x; var fy: float = f.y - s.mass * G; var fz: float = f.z
	var mx := M.x; var my := M.y; var mz := M.z
	if cgp.y - Terrain.height(cgp.x, cgp.z) < s.span:
		var iq := q.inverse()
		var ww := q * w
		var g: Dictionary = s.gear
		var spd := Vector2(vel.x, vel.z).length()
		for h in wheels:
			var r := q * Vector3(h.x, h.y, h.z)
			var d := Terrain.height(cgp.x + r.x, cgp.z + r.z) - (cgp.y + r.y)
			if d <= 0: continue
			var u := vel + ww.cross(r)
			if not touch and not on_ground: td_vy = max(0.0, -u.y)
			touch = true
			if u.y < -5.0: crash("落地太重 (%.1f m/s)" % -u.y); return
			var N: float = clamp(g.k * d * (1.0 + d * 12.0) - g.c * u.y, 0.0, 145.0 * s.mass)
			var stv: float = -h.steer * (surf.rud - trim.rud) * 26.0 * D2R / (1.0 + pow(spd / 4.0, 2)) if h.steer else 0.0
			var a := q * Vector3(-sin(stv), 0, -cos(stv)); a.y = 0; a = a.normalized()
			var vf := u.x * a.x + u.z * a.z
			var sx := -a.z; var sz := a.x
			var vs := u.x * sx + u.z * sz
			var Fs := -0.7 * N * tanh(vs / 0.25)
			var cr := 0.09 if g.get("skid", false) else (0.2 if s.get("edf") and ctrl.thr < 0.03 else 0.065)
			var Ff := -cr * N * tanh(vf / 0.08)
			var Fw := Vector3(Fs * sx + Ff * a.x, N, Fs * sz + Ff * a.z)
			fx += Fw.x; fy += Fw.y; fz += Fw.z
			var t := iq * r.cross(Fw)
			mx += t.x; my += t.y; mz += t.z
		for h in hard:
			var r := q * Vector3(h.x, h.y, h.z)
			var d := Terrain.height(cgp.x + r.x, cgp.z + r.z) - (cgp.y + r.y)
			if d <= 0: continue
			var u := vel + ww.cross(r)
			var vh := Vector2(u.x, u.z).length()
			if u.y < -2.5 or vh > h.vmax: crash(h.why); return
			touch = true
			var mk: float = s.mass / 1.1
			var N: float = clamp((900.0 * d - 14.0 * u.y) * mk, 0.0, 80.0 * mk)
			var k: float = -0.45 * N / max(vh, 0.3)
			var Fh := Vector3(k * u.x, N, k * u.z)
			fx += Fh.x; fy += Fh.y; fz += Fh.z
			var t := iq * r.cross(Fh)
			mx += t.x; my += t.y; mz += t.z
	# 六自由度積分（含慣性耦合）
	var I := inertia
	w.x += (mx - (I.z - I.y) * w.y * w.z) / I.x * dt
	w.y += (my - (I.x - I.z) * w.z * w.x) / I.y * dt
	w.z += (mz - (I.y - I.x) * w.x * w.y) / I.z * dt
	w = w.clamp(Vector3(-25, -25, -25), Vector3(25, 25, 25))
	vel += Vector3(fx, fy, fz) / s.mass * dt
	cgp += vel * dt
	var wl := w.length()
	if wl > 1e-6: q = (q * Quaternion(w / wl, wl * dt)).normalized()

func crash(why: String) -> void:
	crashed = true; crash_info = why
	event = {"type": "crash", "text": why}
	vel = Vector3.ZERO; w = Vector3.ZERO; airspeed = 0.0; stalled = false
	for i in eng_om.size(): eng_om[i] = 0.0
