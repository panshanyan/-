# 微調頁的單位換算與性能估算：把內部倍率換成公克、公釐、度、km/h 等實際數值
# 公式和 jsb_builder.gd 相同，直接算穩定狀態，不必真的試飛（tests/tune_info.gd 會和 JSBSim 比對）
class_name TuneInfo

const G := 9.81
const RHO := 1.217                    # 和 JSBSim 設定的高度（約 30 公尺）一致
const D2R := PI / 180.0
var data: Dictionary
var sp: Dictionary
var T0: Dictionary                    # 預設倍率
var T: Dictionary                     # 目前倍率
var jet := false
var ne := 1
var base := {}
var st := {}                          # 性能估算結果
var _pan: Array = []
var _wm := 1.0

# 真機參考：FMS 1220mm Ranger 原廠規格
const REAL := {"trainer": {"mass": "真機 1000～1200 g", "cg": "原廠建議 50～60 mm"}}

func _init(d: Dictionary, tune: Dictionary) -> void:
	data = d; sp = d.spec; ne = d.eng.size(); jet = true if sp.get("edf") else false
	T0 = JsbBuilder.defaults(); T = JsbBuilder.merged(tune)
	var area := [0.0, 0.0, 0.0, 0.0]; var dh := 0.0; var sa := 0.0
	for o in d.strips:
		area[int(o.kind)] += o.S
		if int(o.kind) == 0: dh += rad_to_deg(atan2(absf(o.n[0]), o.n[1])) * o.S; sa += o.stall * o.S
	base.span = sp.span * 1000.0; base.len = sp.length * 1000.0; base.S = sp.S * 100.0; base.chord = sp.S / sp.span * 1000.0
	base.cg = (sp.cg[2] - sp.wing.z) * 1000.0
	base.dih = dh / area[0]
	base.htail = (area[1] + area[3]) * 100.0; base.fin = area[2] * 100.0
	base.ele = sp.tail.get("max", 0.0) if area[1] > 0 else (sp.canard.max if sp.get("canard") else 0.0)
	_use(T0)
	base.clmax = _clmax(T0); base.stall = _stall_deg(T0)
	base.drag = level(T0, sp.vref)[1] / G * 1000.0
	base.thrust = thrust(T0, 0.0)[0] / G * 1000.0
	refresh(tune)

func _use(t: Dictionary) -> void: _pan = JsbBuilder.panels(JsbModel.shifted(data, t), t)
func mass_of(t: Dictionary) -> float: return sp.mass * t.mass / 100.0
func rbat(t: Dictionary) -> float: return 0.0 if jet else 0.022 * sp.motor.volt / 11.4 / pow(sp.mass / ne, 0.7) * t.sag / 100.0

# ---------- 動力：全油門在空速 v 的 [總推力 N, 每具電流 A, 轉速 rpm, 電池壓降 V, 誘導速度 m/s] ----------
func thrust(t: Dictionary, v: float) -> Array:
	var k: float = t.power / 100.0
	if jet: return [maxf(0.0, sp.edf.T0 * k * ne * (1.0 - v / sp.edf.Ve)), 0.0, 0.0, 0.0, 0.0]
	var m: Dictionary = sp.motor; var Kt: float = 60.0 / (TAU * m.kv); var D: float = sp.prop.D; var kq: float = sp.prop.get("k", 1.0)
	var rb := rbat(t); var lo := 0.0; var hi: float = m.volt / Kt
	for i in 40:
		var w := (lo + hi) / 2.0; var n := maxf(w / TAU, 0.01)
		var j: float = v / (n * D) / data.J0
		var b := 1.0 + 0.2 * j - 0.95 * j * j
		if b < 0: b *= 0.3
		var Q: float = kq * 0.043 * sqrt(k) * RHO * pow(D, 5) / TAU * n * n * b
		if ((m.volt - w * Kt) / (m.R + rb * ne) - m.I0) * Kt > Q: lo = w
		else: hi = w
	var nn := lo / TAU; var jj: float = v / (maxf(nn, 0.01) * D) / data.J0
	var a := 1.0 - 0.35 * jj - 0.65 * jj * jj
	if a < 0: a *= 0.18
	var Tn: float = kq * 0.105 * k * RHO * pow(D, 4) * nn * nn * a
	var I: float = (m.volt - lo * Kt) / (m.R + rb * ne)
	return [Tn * ne, I, nn * 60.0, I * ne * rb, 0.5 * (-v + sqrt(maxf(0.0, v * v + 2.0 * Tn / (RHO * PI * D * D / 4.0))))]

# ---------- 氣動：攻角 al、空速 v、滾轉率 p（右正）、副翼舵 -1..1 → [升力, 阻力, 滾轉力矩, 俯仰力矩] ----------
func air(t: Dictionary, al: float, v: float, p := 0.0, ail := 0.0, ele := 0.0) -> Array:
	var u := v * cos(al); var w := v * sin(al)
	var F := Vector3.ZERO; var M := Vector3.ZERO; var clw := 0.0; var Sw := 0.0
	var ARw: float = sp.span * sp.span / sp.S
	for ps in 2:                                   # 先算主翼得到下洗，再算尾翼
		var eps := 1.75 * (clw / Sw if Sw > 0 else 0.0) / (PI * ARw)
		for g in _pan:
			if (g.kind == 0) != (ps == 0): continue
			var r := JsbBuilder.jv(g.r); var c := JsbBuilder.jv(g.c); var n := JsbBuilder.jv(g.n); var s := JsbBuilder.jv(g.s)
			var V := Vector3(u, -r.z * p, w + p * r.y - (eps * u if g.kind == 1 else 0.0))
			var vc := V.dot(c); var vn := V.dot(n); var vl := maxf(0.05, sqrt(vc * vc + vn * vn))
			var a := atan2(-vn, vc); var de := 0.0
			if g.kind == 0 and g.tau > 0:
				var q0: float = -g.side * ail
				de = (q0 * (sp.ail.diff if q0 > 0 else 1.0) * sp.ail.max * t.ail / 100.0 - g.em * ele) * D2R
			elif g.kind == 1:
				var d1: float = (-ele * sp.tail.get("max", 0.0) * t.ele - g.side * ail * sp.tail.get("ail", 0.0) * t.ail) / 100.0 * D2R
				if g.mov: a += d1
				else: de = d1
			elif g.kind == 3 and g.mov: a += ele * sp.canard.max * t.ele / 100.0 * D2R
			var x: float = JsbBuilder.coef(g, a, de, 1.0, t, sp.vref)[3]
			var k := JsbBuilder.coef(g, a, de, x, t, sp.vref)
			var gain := 1.0
			if g.kind == 1 or g.kind == 3: gain = t.pstab / 100.0
			elif g.kind == 2: gain = t.ystab / 100.0
			var cl: float = k[0] * (t.lift / 100.0 if g.kind == 0 else 1.0); var cd: float = k[1] * t.drag / 100.0
			var q: float = 0.5 * RHO * vl * g.S * gain
			var f := n * (q * (cl * vc - cd * vn)) + c * (q * (-cl * vn - cd * vc))
			F += f; M += r.cross(f) + s * (q * vl * k[2] * g.ch)
			if g.kind == 0: clw += cl * g.S; Sw += g.S
	var fd: float = 0.5 * RHO * v * v * sp.fus.cda * t.drag / 100.0
	F += Vector3(-fd * cos(al), 0, -fd * sin(al))
	M.y += RHO * sp.fus.vol * 0.7 * u * w          # Munk 力矩
	return [F.x * sin(al) - F.z * cos(al), -F.x * cos(al) - F.z * sin(al), M.x, M.y]

# 最大升力係數：只算升降舵還拉得住（俯仰力矩能平衡）的攻角
func _clmax(t: Dictionary) -> float:
	var best := 0.0; var q: float = 0.5 * RHO * 100.0 * sp.S
	for a in range(4, 27):
		var A := air(t, a * D2R, 10.0)
		if A[0] / q < best: continue
		var B := air(t, a * D2R, 10.0, 0.0, 0.0, 1.0)
		if B[3] < 0.0 and A[3] < 0.0: continue
		var e: float = clampf(A[3] / (A[3] - B[3]), 0.0, 1.0) if A[3] < 0.0 else 0.0
		best = maxf(best, lerpf(A[0], B[0], e) / q)
	return best

# 平飛：[攻角, 阻力 N]
func level(t: Dictionary, v: float) -> Array:
	var lo := -6.0 * D2R; var hi := 13.0 * D2R; var W := mass_of(t) * G
	for i in 14:
		var m := (lo + hi) / 2.0
		if air(t, m, v)[0] < W: lo = m
		else: hi = m
	return [lo, air(t, lo, v)[1]]

func _stall_deg(t: Dictionary) -> float:
	var s := 0.0; var a := 0.0
	for g in _pan:
		if g.kind == 0: s += JsbBuilder.limits(g, 0.0, t, sp.vref)[0] * g.S; a += g.S
	return rad_to_deg(s / a)

# ---------- 性能 ----------
func refresh(tune: Dictionary) -> void:
	T = JsbBuilder.merged(tune); _use(T)
	var m := mass_of(T); var W := m * G
	st.mass = m * 1000.0; st.load = st.mass / base.S
	st.clmax = _clmax(T); st.vs = sqrt(2.0 * W / (RHO * sp.S * maxf(0.05, st.clmax)))
	var s0 := thrust(T, 0.0)
	st.thrust = s0[0] / G * 1000.0; st.amps = s0[1] * ne; st.rpm = s0[2]; st.sag = s0[3]; st.vi = s0[4]; st.tw = s0[0] / W
	# 最高平飛速度：推力＝阻力
	var lo: float = st.vs * 1.15; var hi := 80.0
	st.can_fly = thrust(T, lo)[0] > level(T, lo)[1]
	for i in 13:
		var v := (lo + hi) / 2.0
		if thrust(T, v)[0] > level(T, v)[1]: lo = v
		else: hi = v
	st.vmax = lo if st.can_fly else 0.0
	# 滾轉率：滿副翼、巡航速度
	var vr: float = maxf(sp.vref, st.vs * 1.2); st.vr = vr
	var al: float = level(T, vr)[0]
	var p0 := 0.0; var p1 := 20.0
	for i in 14:
		var p := (p0 + p1) / 2.0
		if air(T, al, vr, p, 1.0)[2] > 0: p0 = p
		else: p1 = p
	st.roll = rad_to_deg(p0)
	# 重心與中性點
	var A := air(T, al - 0.03, vr); var B := air(T, al + 0.03, vr)
	st.margin = -(B[3] - A[3]) / maxf(0.01, B[0] - A[0]) * 1000.0
	st.cg = base.cg + T.cg / 100.0 * base.chord; st.np = st.cg + st.margin
	# 接地：以 1.5 m/s 下沉、三輪同時著地，彈回的速度
	st.hop = _hop(T); st.squat = W / (3.0 * sp.gear.k * T.gk / 100.0) * 1000.0

func _hop(t: Dictionary) -> float:
	var m := mass_of(t); var k: float = sp.gear.k * t.gk / 100.0; var c0: float = sp.gear.c
	var c: float = c0 * t.gc / 100.0; var cr: float = c0 * clampf(1.6 - t.bounce / 100.0 * 1.1, 0.0, 1.6)
	var y := 0.0; var v := -1.5; var dt := 1.0 / 4000.0
	for i in 8000:
		var d := -y
		if d < 0: break
		v += (3.0 * clampf(k * d * (1 + 12 * d) - (c if v < 0 else cr) * v, 0.0, 145.0 * m) / m - G * 0.3) * dt
		y += v * dt
	return maxf(0.0, v) if y > 0 else 0.0

# ---------- 每個項目的實際單位 ----------
static func _nice(x: float) -> float:
	var e := pow(10.0, floorf(log(x) / log(10.0))); var f := x / e
	return (1.0 if f < 1.5 else (2.0 if f < 3.5 else (5.0 if f < 7.5 else 10.0))) * e

# 倍率 → 實際數值
func unit(k: String, p: float) -> float:
	var f := p / 100.0
	match k:
		"mass": return sp.mass * 1000.0 * f
		"cg": return base.cg + f * base.chord
		"inertia": return sp.inertia[2] * 1000.0 * f
		"lift": return base.clmax * f
		"drag": return base.drag * f
		"stall": return base.stall + p
		"sharp": return 6.59 / f
		"dih": return base.dih * f
		"pstab": return base.htail * f
		"ystab": return base.fin * f
		"ail": return sp.ail.max * f
		"ele": return base.ele * f
		"rud": return sp.fin.max * f
		"servo": return 60.0 / sp.get("servo", 460.0) / f
		"power", "sag", "wash":
			var t := T0.duplicate(); t[k] = p
			var r := thrust(t, 0.0)
			return r[0] / G * 1000.0 if k == "power" else (r[3] if k == "sag" else 2.0 * r[4] * f * 3.6)
		"gk": return sp.gear.k / 1000.0 * f
		"gc": return sp.gear.c * f
		"tire": return 0.7 * f
		"tough": return 5.0 * f
	return p

# 實際數值 → 倍率（都是單調函數，二分逼近）
func pct(k: String, u: float, lo: float, hi: float) -> float:
	var up := unit(k, hi) > unit(k, lo)
	var a := lo; var b := hi
	for i in 36:
		var m := (a + b) / 2.0
		if (unit(k, m) < u) == up: a = m
		else: b = m
	return (a + b) / 2.0

# 舵角上限 60°：大舵面的飛機不會被調到不合理的角度
func top(k: String, hi: float) -> float:
	var b: float = {"ail": sp.ail.max, "ele": base.ele, "rud": sp.fin.max}.get(k, 0.0)
	return minf(hi, 6000.0 / b) if b > 0.0 else hi

# [單位, 小數位數, 名稱補充]；空字串＝沒有實際單位，維持百分比
func meta(k: String) -> Array:
	return {"mass": ["g", 0, ""], "cg": ["mm", 0, "（離機翼前緣）"], "inertia": ["g·m²", 1, "（滾轉）"], "lift": ["", 2, "（最大升力係數）"],
		"drag": ["g", 0, "（%d km/h 平飛）" % roundi(sp.vref * 3.6)], "stall": ["°", 1, ""], "sharp": ["°", 1, ""], "dih": ["°", 1, ""],
		"pstab": ["dm²", 1, ""], "ystab": ["dm²", 1, ""], "ail": ["°", 0, ""], "ele": ["°", 0, ""], "rud": ["°", 0, ""], "servo": ["秒/60°", 2, ""],
		"power": ["g", 0, "（全油門靜止）"], "sag": ["V", 2, "（全油門）"], "wash": ["km/h", 0, "（全油門靜止）"], "gk": ["N/mm", 2, "（每輪）"], "gc": ["N·s/m", 0, "（每輪）"],
		"tire": ["", 2, "（摩擦係數）"], "tough": ["m/s", 1, "（可承受下沉速度）"]}.get(k, ["%", 0, ""])

func step_of(k: String, lo: float, hi: float) -> float:
	var s := _nice(absf(hi - lo) / 120.0)
	return maxf(s, pow(10.0, -meta(k)[1]))

func fmt(k: String, u: float) -> String:
	var m := meta(k)
	return ("%." + str(m[1]) + "f") % u + ("" if m[0] == "" else (m[0] if m[0] in ["°", "%"] else " " + m[0]))

func hidden(k: String) -> bool:
	if jet and k in ["sag", "wash", "swirl"]: return true
	return k == "dih" and base.dih < 0.2

# 隨目前設定變動的補充說明
func note(k: String) -> String:
	match k:
		"mass": return "翼載荷 %.0f g/dm²，失速速度 %.0f km/h" % [st.load, st.vs * 3.6]
		"cg": return "弦長 %.0f%%；中性點約 %.0f mm，%s" % [st.cg / base.chord * 100.0, st.np, "還有 %.0f mm 穩定餘裕" % st.margin if st.margin > 0 else "⚠ 重心已在中性點之後，會很難控制"]
		"lift", "stall": return "失速速度 %.0f km/h" % (st.vs * 3.6)
		"drag": return ("最高平飛 %.0f km/h" % (st.vmax * 3.6)) if st.can_fly else "⚠ 推力不夠，飛不起來"
		"ail": return "%.0f km/h 滿舵約 %.0f°/秒" % [st.vr * 3.6, st.roll]
		"power": return "推重比 %.2f，最高平飛 %.0f km/h" % [st.tw, st.vmax * 3.6] + ("" if jet else "，%.0f A、%.0f rpm" % [st.amps, st.rpm])
		"sag": return "滿電 %.1f V 會降到 %.1f V，總電流 %.0f A" % [sp.motor.volt, sp.motor.volt - st.sag, st.amps]
		"gk": return "停放時壓縮 %.1f mm" % st.squat
		"bounce": return "以 1.5 m/s 接地，約以 %.1f m/s 彈回" % st.hop
		"swirl": return "相對值，沒有對應的實際單位"
	return ""
