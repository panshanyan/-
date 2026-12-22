# 產生 JSBSim 飛機設定檔（XML）：把機翼、尾翼、垂尾分成幾塊，每塊各自查「攻角 × 舵角 × 失速程度」係數表
# 預設參數來自 data/<機型>.json，再乘上「飛行參數微調」的倍率
class_name JsbBuilder

const D2R := PI / 180.0
const FT := 0.3048
const LBF := 0.2248089431
const LBFT := 0.7375621493
const NU := 1.48e-5

# 微調項目：[鍵, 分類, 名稱, 最小, 最大, 每格, 預設, 單位, 說明]
const TUNE := [
	["mass", "機體", "重量", 60, 180, 5, 100, "%", "越重越穩、失速速度越快、慣性越大"],
	["cg", "機體", "重心位置", -15, 15, 1, 0, "% 弦長", "數字越小重心越前面（頭重、穩定），越大越靈敏、越容易失控"],
	["inertia", "機體", "轉動慣量", 50, 200, 5, 100, "%", "越大動作起停越慢、越有份量"],
	["lift", "氣動力", "升力", 70, 130, 2, 100, "%", "影響起降速度與轉彎能力"],
	["drag", "氣動力", "阻力", 50, 250, 5, 100, "%", "越大收油門後掉速越快，降落比較不會飄"],
	["stall", "氣動力", "失速角度", -5, 5, 0.5, 0, "°", "攻角超過這個角度就開始失速，越大越晚失速"],
	["sharp", "氣動力", "失速過程", 40, 250, 10, 100, "%", "從開始失速到完全失速跨越的角度，越小掉翼越突然"],
	["dih", "氣動力", "上反角", 0, 250, 10, 100, "%", "越大側滑時越會自己改平，打方向舵也會帶滾轉"],
	["pstab", "氣動力", "水平尾翼面積", 50, 200, 5, 100, "%", "越大抬頭低頭越穩"],
	["ystab", "氣動力", "垂直尾翼面積", 50, 200, 5, 100, "%", "越大機尾越不會甩"],
	["ail", "舵面", "副翼舵角", 40, 200, 5, 100, "%", "越大滾轉越快"],
	["ele", "舵面", "升降舵角", 40, 200, 5, 100, "%", "越大拉桿反應越強"],
	["rud", "舵面", "方向舵角", 40, 200, 5, 100, "%", "越大方向舵反應越強"],
	["servo", "舵面", "伺服機時間", 30, 200, 10, 100, "%", "轉 60° 要花的時間，越長舵面反應越慢"],
	["power", "動力", "推力", 50, 180, 5, 100, "%", "馬達與螺旋槳（或噴射）推力"],
	["sag", "動力", "電池壓降", 0, 300, 10, 100, "%", "越大全油門時越沒力，0 是理想電池"],
	["wash", "動力", "螺旋槳滑流", 0, 200, 10, 100, "%", "槳風吹過尾翼的強度，影響低速舵效"],
	["swirl", "動力", "左偏趨勢", 0, 250, 10, 100, "%", "大油門、慢速時往左偏的程度"],
	["gk", "起落架", "彈簧硬度", 40, 300, 10, 100, "%", "越硬越顛、壓縮越少"],
	["gc", "起落架", "落地緩衝", 20, 300, 10, 100, "%", "壓縮時吸收的力道"],
	["bounce", "起落架", "反彈程度", 0, 200, 10, 100, "%", "越大落地彈跳越明顯"],
	["tire", "起落架", "輪胎抓地力", 30, 150, 5, 100, "%", "越低越容易側滑"],
	["tough", "起落架", "機身耐撞", 50, 400, 10, 100, "%", "越大越能承受重落地和擦撞"],
]

static func defaults() -> Dictionary:
	var d := {}
	for t in TUNE: d[t[0]] = float(t[6])
	return d

static func merged(tune: Dictionary) -> Dictionary:
	var d := defaults()
	for t in TUNE:
		if tune.has(t[0]): d[t[0]] = clamp(float(tune[t[0]]), t[3], t[4])
	return d

# ---------- XML 小工具 ----------
static func P(n: String) -> String: return "<p>" + n + "</p>"
static func V(v: float) -> String: return "<v>" + String.num(v, 9) + "</v>"
static func mul(a: Array) -> String: return "<product>" + "".join(a) + "</product>"
static func add(a: Array) -> String: return "<sum>" + "".join(a) + "</sum>"
static func fn(name: String, body: String) -> String: return "<function name=\"%s\">%s</function>\n" % [name, body]
static func kp(k: float, n: String) -> String: return mul([V(k), P(n)])
# 向量內積：常數 · 三個屬性
static func lin(c: Array, names: Array) -> String:
	var t := []
	for i in c.size(): if absf(c[i]) > 1e-9: t.append(kp(c[i], names[i]))
	if t.size() == 0: return V(0)
	return add(t) if t.size() > 1 else t[0]

# Godot (x,y,z) → JSBSim (-z, x, -y)
static func jv(v: Vector3) -> Vector3: return Vector3(-v.z, v.x, -v.y)
static func v3(a) -> Vector3: return Vector3(a[0], a[1], a[2])

static func _smooth(x: float, a: float, b: float) -> float:
	var t: float = clamp((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# ---------- 分塊 ----------
static func panels(data: Dictionary, T: Dictionary) -> Array:
	var sp: Dictionary = data.spec
	var R: float = sp.prop.D / 2.0
	var jet: bool = true if sp.get("edf") else false
	var wing_x: float = sp.span * 0.25
	var grp := {}
	for o in data.strips:
		var r := v3(o.r)
		# 滑流覆蓋率（以巡航狀態估算，誘導速度約等於 0.35 倍空速）
		var wt := 0.0; var kk := 0.0; var sx := 0.0; var sy := 0.0; var ei := 0
		if not jet:
			for i in data.eng.size():
				var er := v3(data.eng[i].r)
				var dz := r.z - er.z; var dy := r.y - er.y; var dx := r.x - er.x
				var k0 := 1.0 + dz / sqrt(dz * dz + R * R)
				var Rs := R * sqrt(1.35 / (1.0 + k0 * 0.35)) + 0.06 * dz
				var w0: float = 1.0 - _smooth(Vector2(dx, dy).length(), Rs * 0.75, Rs * 1.3)
				if w0 > wt: wt = w0; kk = k0 * w0 * 0.9; sx = -w0 * dy; sy = w0 * dx; ei = i
		var kind := int(o.kind)
		var side := int(signf(r.x)) if absf(r.x) > 0.004 else 0
		var key := "%d_%d_%d_%d_%d" % [kind, side, 1 if (o.tau > 0 or o.get("mov", false)) else 0, 1 if wt > 0.4 else 0, 1 if o.get("swing", false) else 0]
		if kind == 0 and o.tau <= 0 and absf(r.x) > wing_x: key += "o"
		if not grp.has(key): grp[key] = {"kind": kind, "S": 0.0, "ch": 0.0, "r": Vector3.ZERO, "c": Vector3.ZERO, "n": Vector3.ZERO, "s": Vector3.ZERO, "AR": 0.0, "kInd": 0.0, "a0": 0.0, "cm0": 0.0, "stall": 0.0, "cd0": 0.0, "tau": 0.0, "em": 0.0, "side": 0.0, "mov": o.get("mov", false), "swing": o.get("swing", false), "kk": 0.0, "sx": 0.0, "sy": 0.0, "eng": ei, "cf": float(({0: sp.ail, 1: sp.tail, 2: sp.fin}.get(kind, {})).get("cf", 0.0)) if o.tau > 0 else 0.0, "x2": 0.0, "r0": Vector3.ZERO}
		var g: Dictionary = grp[key]; var S: float = o.S
		g.S += S
		for f in ["ch", "AR", "kInd", "a0", "cm0", "stall", "cd0", "tau", "em", "side"]: g[f] += float(o.get(f, 0.0)) * S
		for f in ["r", "c", "n", "s"]: g[f] += v3(o[f]) * S
		if o.has("r0"): g.r0 += v3(o.r0) * S
		g.kk += kk * S; g.sx += sx * S; g.sy += sy * S; g.x2 += r.x * r.x * S
		if wt > 0.4: g.eng = ei
	var out := []
	for k in grp:
		var g: Dictionary = grp[k]
		for f in ["ch", "AR", "kInd", "a0", "cm0", "stall", "cd0", "tau", "em", "side", "kk", "sx", "sy", "r", "r0", "x2"]: g[f] /= g.S
		if g.kind == 0:
			var kd: float = T.dih / 100.0
			g.n.x *= kd; g.s.y *= kd
			if absf(g.r.x) > 0.01: g.r.x = signf(g.r.x) * sqrt(g.x2)      # 用均方根展距，滾轉阻尼才會跟細分時一樣
		g.c = g.c.normalized(); g.n = g.n.normalized(); g.s = g.s.normalized()
		out.append(g)
	return out

# 大舵角時舵面後方氣流分離，每一度的效果遞減（10° 約 88%、30° 約 63%、50° 約 47%）
static func eff(g: Dictionary, de: float) -> float:
	return g.tau * de * (1.0 if g.cf <= 0.0 else 1.0 / (1.0 + pow(absf(de) / (45.0 * D2R), 1.3)))

# 單一翼段的係數：al 攻角、de 舵角（弧度）、x 附著程度 1＝完全附著 0＝完全分離
static func coef(g: Dictionary, al: float, de: float, x: float, T: Dictionary, vref: float) -> Array:
	var reK: float = clamp(log(vref * g.ch / NU / 130000.0), -1.2, 0.8)
	var ind: float = g.kInd / (PI * 0.9 * g.AR)
	var a2 := 5.7
	var sl := a2 / (1.0 + a2 * ind)
	var near: float = sin(al) if absf(al) > 0.6 else al              # 大攻角時線性段不延伸
	var td := eff(g, de); var cf: float = g.cf
	var CLa: float = sl * (near - g.a0 + td)
	var ae: float = al - CLa * ind
	var L := limits(g, de, T, vref)
	var kf := (1.0 + sqrt(x)) / 2.0
	var lim: float = L[0] if ae >= 0 else L[1]
	var pl := _smooth(absf(ae), lim + 2.0 * D2R, lim + 14.0 * D2R)
	var sa := sin(al)
	var plate: float = 1.05 * sin(2.0 * al) + 0.5 * td * max(0.3, x)
	var cds: float = 0.03 + 1.8 * sa * sa
	var cda := 0.012 * absf(de)
	var cms := 0.0
	if cf > 0.0:
		# 大舵面：失速後前段和舵面各自當成平板，舵面仍以自己的角度受力，所以大攻角（吊機、harrier）還有舵效
		var aF := al + de; var sF := sin(aF); var sd := sin(de)
		plate = 1.05 * ((1.0 - cf) * sin(2.0 * al) + cf * sin(2.0 * aF))
		cds = 0.03 + 1.8 * ((1.0 - cf) * sa * sa + cf * sF * sF)
		cda = 1.3 * cf * sd * sd
		cms = -2.0 * ((1.0 - cf) * sa * (0.25 - cf * 0.5) + cf * sF * (0.75 - cf * 0.5) * cos(de))
	var cl: float = CLa * kf * kf * (1.0 - pl) + plate * pl
	var cdi := cl * cl * ind * (1.0 - pl)
	var cd: float = g.cd0 * exp(-0.35 * reK) + 0.008 * cl * cl + cdi + cda * (1.0 if cf <= 0.0 else x) + (1.0 - x) * cds
	var cn: float = cl * cos(al) + cd * sa
	var cm: float = (g.cm0 - 0.55 * td) * x * (1.0 - pl) + (1.0 - x) * (cms if cf > 0.0 else -0.2 * cn)
	# 失速判斷：到達極限攻角前後，附著程度由 1 降到 0
	var x0 := 1.0 / (1.0 + exp(clamp((absf(ae) - lim) / (1.5 * D2R / (T.sharp / 100.0)), -30.0, 30.0)))
	return [cl, cd, cm, x0]

static func limits(g: Dictionary, de: float, T: Dictionary, vref: float) -> Array:
	var reK: float = clamp(log(vref * g.ch / NU / 130000.0), -1.2, 0.8)
	var s: float = g.stall + (T.stall * D2R if g.kind == 0 else 0.0)
	var td := eff(g, de)
	return [s + 2.2 * D2R * reK - 0.25 * td, s + 1.2 * g.a0 + 2.2 * D2R * reK * 0.3 + 0.25 * td]

static func _table(g: Dictionary, idx: int, name: String, des: Array, xs: Array, T: Dictionary, vref: float, als: Array) -> String:
	var three := xs.size() > 1
	var s := "<table><independentVar lookup=\"row\">%s/al</independentVar>" % name
	if des.size() > 1: s += "<independentVar lookup=\"column\">%s/de</independentVar>" % name
	if three: s += "<independentVar lookup=\"%s\">%s/x</independentVar>" % ["table" if des.size() > 1 else "column", name]
	var rows := func(x: float) -> String:
		var o := ""
		if des.size() > 1:
			o += "\n"
			for d in des: o += " %.4f" % d
			for a in als:
				o += "\n%.1f" % a
				for d in des: o += " %.5f" % coef(g, a * D2R, d * D2R, x, T, vref)[idx]
		elif three:
			o += "\n"
			for xx in xs: o += " %.3f" % xx
			for a in als:
				o += "\n%.1f" % a
				for xx in xs: o += " %.5f" % coef(g, a * D2R, 0.0, xx, T, vref)[idx]
		else:
			for a in als: o += "\n%.1f %.5f" % [a, coef(g, a * D2R, 0.0, 1.0, T, vref)[idx]]
		return o + "\n"
	if three and des.size() > 1:
		for x in xs: s += "<tableData breakPoint=\"%.3f\">%s</tableData>" % [x, rows.call(x)]
	else: s += "<tableData>%s</tableData>" % rows.call(1.0)
	return s + "</table>"

# ---------- 整架飛機 ----------
# 回傳 {xml, engine, prop, lags, kv...}；檔案由 JsbModel 寫到 user://
static func build(data: Dictionary, T: Dictionary) -> Dictionary:
	var sp: Dictionary = data.spec
	var vref: float = sp.vref
	var jet = sp.edf if sp.get("edf") else null
	var pan := panels(data, T)
	var als := [-180, -160, -135, -110, -90, -70, -55, -45, -38, -32]
	for a in range(-28, 29, 2): als.append(a)
	als.append_array([32, 38, 45, 55, 70, 90, 110, 135, 160, 180])
	var als1 := [-180, -40]
	for a in range(-30, 31): als1.append(a)
	als1.append_array([40, 180])
	var f := ""                                    # 氣動函式
	var props := ["ail", "ele", "rud", "ge", "tp", "n", "eps", "gear", "thr", "agl"]
	var lags := []
	var U := ["rc/u", "rc/v", "rc/w"]
	f += fn("rc/u", kp(FT, "velocities/u-aero-fps")) + fn("rc/v", kp(FT, "velocities/v-aero-fps")) + fn("rc/w", kp(FT, "velocities/w-aero-fps"))
	f += fn("rc/V", "<sqrt>" + add([mul([P("rc/u"), P("rc/u")]), mul([P("rc/v"), P("rc/v")]), mul([P("rc/w"), P("rc/w")])]) + "</sqrt>")
	var om := ["velocities/p-aero-rad_sec", "velocities/q-aero-rad_sec", "velocities/r-aero-rad_sec"]
	f += fn("rc/hr", mul([V(515.378819 / 2.0), P("atmosphere/rho-slugs_ft3")]))      # ½ρ（kg/m³）
	var pD: float = sp.prop.D; var R := pD / 2.0
	var area := PI * R * R
	if not jet:
		for i in data.eng.size():
			f += fn("rc/vi%d" % i, mul([V(FT * T.wash / 100.0), "<max>" + V(0) + P("propulsion/engine[%d]/prop-induced-velocity_fps" % i) + "</max>"]))
			# 滑流旋轉 = 0.6·Q/(ρ·A·(V+vi)·R²)
			f += fn("rc/sw%d" % i, "<quotient>" + mul([V(0.3 * 1.3558179 / (area * R * R) * T.swirl / 100.0 * sp.get("swirl", 1.0)), "<max>" + V(0) + "<abs>" + P("propulsion/engine[%d]/propeller-torque-ftlb" % i) + "</abs>" + "</max>"]) + mul([P("rc/hr"), "<max>" + V(2) + add([P("rc/u"), P("rc/vi%d" % i)]) + "</max>"]) + "</quotient>")
			pass
	var S6 := [[], [], [], [], [], []]            # X Y Z L M N
	var wing_cl := []; var wing_S := 0.0; var sep := []
	var ail_max: float = sp.ail.max * T.ail / 100.0; var ail_diff: float = sp.ail.diff
	var tail_max: float = sp.tail.get("max", 0.0) * T.ele / 100.0; var tail_ail: float = sp.tail.get("ail", 0.0) * T.ail / 100.0
	var fin_max: float = sp.fin.max * T.rud / 100.0
	var can_max: float = (sp.canard.max if sp.get("canard") else 0.0) * T.ele / 100.0
	var i := 0
	for g in pan:
		var N := "rc/p%d" % i
		var r := jv(g.r); var c := jv(g.c); var n := jv(g.n); var s := jv(g.s)
		var gain := 1.0
		if g.kind == 1 or g.kind == 3: gain = T.pstab / 100.0
		elif g.kind == 2: gain = T.ystab / 100.0
		var lift: float = T.lift / 100.0 if g.kind == 0 else 1.0
		# 當地速度 = V + Ω×r（＋滑流、下洗、滾轉陣風）
		var xy: bool = g.swing
		var RX: String = P(N + "/rx") if xy else V(r.x)
		var RY: String = P(N + "/ry") if xy else V(r.y)
		if xy: props.append("p%d/rx" % i); props.append("p%d/ry" % i)
		var uX := [P("rc/u"), mul([P(om[1]), V(r.z)]), mul([V(-1), P(om[2]), RY])]
		var uY := [P("rc/v"), mul([P(om[2]), RX]), mul([V(-r.z), P(om[0])])]
		var uZ := [P("rc/w"), mul([P(om[0]), RY]), mul([V(-1), P(om[1]), RX])]
		if g.kk > 0.02 and not jet:
			uX.append(kp(g.kk, "rc/vi%d" % g.eng))
			if g.kind != 0 or absf(g.sy) > 0.0:
				uY.append(kp(g.sx, "rc/sw%d" % g.eng)); uZ.append(kp(-g.sy, "rc/sw%d" % g.eng))
		if g.kind == 0: uZ.append(mul([V(-1), P("rc/tp"), RY]))
		if g.kind == 1: uZ.append(mul([V(-1), P("rc/eps"), "<max>" + V(0) + P("rc/u") + "</max>"]))
		f += fn(N + "/ux", add(uX)) + fn(N + "/uy", add(uY)) + fn(N + "/uz", add(uZ))
		var uu := [N + "/ux", N + "/uy", N + "/uz"]
		f += fn(N + "/vc", lin([c.x, c.y, c.z], uu)) + fn(N + "/vn", lin([n.x, n.y, n.z], uu))
		f += fn(N + "/Vl", "<max>" + V(0.05) + "<sqrt>" + add([mul([P(N + "/vc"), P(N + "/vc")]), mul([P(N + "/vn"), P(N + "/vn")])]) + "</sqrt></max>")
		# 舵角（度）
		var de := ""; var dm := 0.0
		if g.kind == 0:
			var a := kp(-g.side, "rc/ail")
			var parts := []
			if g.tau > 0: parts.append(mul([V(ail_max), "<max>" + a + mul([V(ail_diff), a]) + "</max>" if ail_diff >= 1.0 else "<min>" + a + mul([V(ail_diff), a]) + "</min>"]))
			if g.em != 0: parts.append(kp(-g.em, "rc/ele"))
			if parts.size(): de = add(parts) if parts.size() > 1 else parts[0]
			dm = ail_max + absf(g.em)
		elif g.kind == 1: de = add([kp(-tail_max, "rc/ele"), kp(-g.side * tail_ail, "rc/ail")]); dm = tail_max + tail_ail
		elif g.kind == 2 and g.tau > 0: de = kp(-fin_max, "rc/rud"); dm = fin_max
		elif g.kind == 3: de = kp(can_max, "rc/ele"); dm = can_max
		var af := "<atan2>" + mul([V(-1), P(N + "/vn")]) + P(N + "/vc") + "</atan2>"
		var des := [0.0]
		if g.mov and de != "": f += fn(N + "/al", add([mul([V(1 / D2R), af]), de]))
		else:
			f += fn(N + "/al", mul([V(1 / D2R), af]))
			if de != "" and g.tau > 0:
				f += fn(N + "/de", de); des = [-dm * 1.15, -dm * 0.5, 0.0, dm * 0.5, dm * 1.15] if g.cf <= 0.0 else [-dm * 1.15, -dm * 0.75, -dm * 0.45, -dm * 0.2, 0.0, dm * 0.2, dm * 0.45, dm * 0.75, dm * 1.15]
		f += fn(N + "/x0", _table(g, 3, N, des, [1.0], T, vref, als1))
		lags.append([N + "/x0", N + "/x", N + "/Vl", 1.0 / (5.0 * g.ch)])
		props.append("p%d/x" % i)
		var xs := [0.0, 0.1, 0.35, 1.0]
		var ind: float = g.kInd / (PI * 0.9 * g.AR)
		var cl0 := _table(g, 0, N, des, xs, T, vref, als)
		if g.kind == 0:            # 地面效應：貼地時誘導攻角與誘導阻力變小
			f += fn(N + "/cl", mul([V((1.0 + 5.7 * ind) * lift), "<quotient>" + cl0 + add([V(1), kp(5.7 * ind, "rc/ge")]) + "</quotient>"]))
			f += fn(N + "/cd", mul([V(T.drag / 100.0), add([_table(g, 1, N, des, [0.0, 1.0], T, vref, als), mul([V(-ind), P(N + "/cl"), P(N + "/cl"), P(N + "/x"), add([V(1), kp(-1, "rc/ge")])])])]))
			wing_cl.append(kp(g.S, N + "/cl")); wing_S += g.S; sep.append(kp(-g.S, N + "/x"))
		else:
			f += fn(N + "/cl", cl0) + fn(N + "/cd", mul([V(T.drag / 100.0), _table(g, 1, N, des, [0.0, 1.0], T, vref, als)]))
		f += fn(N + "/cm", _table(g, 2, N, des, [0.0, 1.0], T, vref, als))
		# 力：q·S·(cl,cd) 轉到翼段座標。q/V 先算好，省一次除法
		var qv := mul([P("rc/hr"), P(N + "/Vl"), V(g.S * gain)])
		f += fn(N + "/qv", qv)
		f += fn(N + "/fn", mul([P(N + "/qv"), add([mul([P(N + "/cl"), P(N + "/vc")]), mul([V(-1), P(N + "/cd"), P(N + "/vn")])])]))
		f += fn(N + "/fc", mul([P(N + "/qv"), add([mul([V(-1), P(N + "/cl"), P(N + "/vn")]), mul([V(-1), P(N + "/cd"), P(N + "/vc")])])]))
		var nf := [N + "/fn", N + "/fc"]
		f += fn(N + "/fX", lin([n.x, c.x], nf)) + fn(N + "/fY", lin([n.y, c.y], nf)) + fn(N + "/fZ", lin([n.z, c.z], nf))
		f += fn(N + "/m", mul([P(N + "/qv"), P(N + "/Vl"), P(N + "/cm"), V(g.ch)]))
		S6[0].append(P(N + "/fX")); S6[1].append(P(N + "/fY")); S6[2].append(P(N + "/fZ"))
		S6[3].append_array([mul([RY, P(N + "/fZ")]), kp(-r.z, N + "/fY"), kp(s.x, N + "/m")])
		S6[4].append_array([kp(r.z, N + "/fX"), mul([V(-1), RX, P(N + "/fZ")]), kp(s.y, N + "/m")])
		S6[5].append_array([mul([RX, P(N + "/fY")]), mul([V(-1), RY, P(N + "/fX")]), kp(s.z, N + "/m")])
		i += 1
	# 下洗與平均升力係數、失速比例
	f += fn("rc/clw", mul([V(1.0 / wing_S), add(wing_cl)]))
	f += fn("rc/sep", add([V(1), mul([V(1.0 / wing_S), add(sep)])]))
	var ARw: float = sp.span * sp.span / sp.S
	f += fn("rc/eps0", mul([V(1.75 / (PI * ARw)), P("rc/clw"), P("rc/ge")]))
	lags.append(["rc/eps0", "rc/eps", "rc/V", 1.0 / max(0.2, sp.tail.z - sp.wing.z)])
	# 機身：正面阻力、側向橫流、Munk 不穩定力矩
	f += fn("rc/qb", mul([V(-T.drag / 100.0), P("rc/hr"), P("rc/V"), add([V(sp.fus.cda), kp(0.0022 if sp.get("retract", false) else 0.0, "rc/gear")])]))
	S6[0].append(mul([P("rc/qb"), P("rc/u")])); S6[1].append(mul([P("rc/qb"), P("rc/v")])); S6[2].append(mul([P("rc/qb"), P("rc/w")]))
	var cg := v3(sp.cg)
	var j := 0
	for sd in sp.fus.side:
		var X: float = -(sd[0] - cg.z); var Z: float = -(sd[1] - cg.y); var F := "rc/f%d" % j
		f += fn(F + "y", add([P("rc/v"), kp(X, om[2]), kp(-Z, om[0])])) + fn(F + "z", add([P("rc/w"), kp(-X, om[1])]))
		f += fn(F + "Y", mul([V(-sd[2]), P("rc/hr"), P(F + "y"), add([mul([V(0.9), "<abs>" + P(F + "y") + "</abs>"]), kp(0.25, "rc/V")])]))
		f += fn(F + "Z", mul([V(-0.8 * sd[2]), P("rc/hr"), P(F + "z"), add([mul([V(0.9), "<abs>" + P(F + "z") + "</abs>"]), kp(0.2, "rc/V")])]))
		S6[1].append(P(F + "Y")); S6[2].append(P(F + "Z"))
		S6[3].append(kp(-Z, F + "Y")); S6[4].append(kp(-X, F + "Z")); S6[5].append(kp(X, F + "Y"))
		j += 1
	f += fn("rc/mk", mul([V(2.0 * sp.fus.vol * 0.7), P("rc/hr"), P("rc/u")]))
	S6[4].append(mul([P("rc/mk"), P("rc/w")])); S6[5].append(mul([V(-1), P("rc/mk"), P("rc/v")]))
	# ---------- 組成檔案 ----------
	var I: Dictionary = {"m": sp.mass * T.mass / 100.0}
	var ik: float = T.inertia / 100.0 * T.mass / 100.0
	var pd := ""
	for p in props: pd += "<property value=\"%s\">rc/%s</property>\n" % ["1" if p == "ge" or p.ends_with("/x") or p == "gear" else "0", p]
	var ax := ""
	for k in 6: ax += "<axis name=\"%s\">%s</axis>\n" % [["X", "Y", "Z", "ROLL", "PITCH", "YAW"][k], fn("aero/rc%d" % k, mul([V(LBF if k < 3 else LBFT), add(S6[k])]))]
	var x := "<?xml version=\"1.0\"?>\n<fdm_config name=\"rc\" version=\"2.0\" release=\"BETA\">\n"
	x += "<fileheader><author>RC Flight Sim</author><description>auto generated</description></fileheader>\n"
	x += "<metrics><wingarea unit=\"M2\">%s</wingarea><wingspan unit=\"M\">%s</wingspan><chord unit=\"M\">%s</chord><htailarea unit=\"M2\">0</htailarea><htailarm unit=\"M\">0</htailarm><vtailarea unit=\"M2\">0</vtailarea><vtailarm unit=\"M\">0</vtailarm>" % [sp.S, sp.span, sp.S / sp.span]
	x += "<location name=\"AERORP\" unit=\"M\"><x>0</x><y>0</y><z>0</z></location><location name=\"EYEPOINT\" unit=\"M\"><x>0</x><y>0</y><z>0</z></location><location name=\"VRP\" unit=\"M\"><x>0</x><y>0</y><z>0</z></location></metrics>\n"
	x += "<mass_balance><ixx unit=\"KG*M2\">%.8f</ixx><iyy unit=\"KG*M2\">%.8f</iyy><izz unit=\"KG*M2\">%.8f</izz><emptywt unit=\"KG\">%.5f</emptywt><location name=\"CG\" unit=\"M\"><x>0</x><y>0</y><z>0</z></location></mass_balance>\n" % [sp.inertia[2] * ik, sp.inertia[0] * ik, sp.inertia[1] * ik, I.m]
	x += "<ground_reactions/>\n"
	var ext := ""
	for k in 3: ext += "<force name=\"%s\" frame=\"BODY\"><location unit=\"M\"><x>0</x><y>0</y><z>0</z></location><direction><x>%d</x><y>%d</y><z>%d</z></direction></force>\n" % [["gx", "gy", "gz"][k], int(k == 0), int(k == 1), int(k == 2)]
	if jet:
		for k in data.eng.size():
			var e := -Vector3(jv(v3(data.eng[k].r))); var nn: String = P("rc/n")
			# 噴射（涵道風扇）：推力 = T0·(n² − n·V/Ve)
			ext += "<force name=\"jet%d\" frame=\"BODY\">%s<location unit=\"M\"><x>%.5f</x><y>%.5f</y><z>%.5f</z></location><direction><x>1</x><y>0</y><z>0</z></direction></force>\n" % [k,
				fn("rc/jt%d" % k, mul([V(jet.T0 * LBF * T.power / 100.0), nn, add([nn, mul([V(-FT / jet.Ve), "<max>" + V(0) + P("velocities/u-aero-fps") + "</max>"])])])), e.x, -e.y, e.z]
	for k in 3: ext += "<moment name=\"%s\" frame=\"BODY\"><direction><x>%d</x><y>%d</y><z>%d</z></direction></moment>\n" % [["ml", "mm", "mn"][k], int(k == 0), int(k == 1), int(k == 2)]
	var eng := ""; var prop := ""; var prx := ""
	var mo: Dictionary = {}
	if not jet:
		var pa := jv(v3(data.pAxis)).normalized()
		prx = "<propulsion>\n"
		for k in data.eng.size():
			var e := jv(v3(data.eng[k].r))
			var loc := "<location unit=\"M\"><x>%.5f</x><y>%.5f</y><z>%.5f</z></location>" % [-e.x, e.y, -e.z]
			prx += "<engine file=\"rc_motor\">%s<orient unit=\"DEG\"><roll>0</roll><pitch>0</pitch><yaw>0</yaw></orient><feed>0</feed><thruster file=\"rc_prop\">%s<orient unit=\"RAD\"><roll>0</roll><pitch>%.6f</pitch><yaw>%.6f</yaw></orient><sense>1</sense><p_factor>%.4f</p_factor></thruster></engine>\n" % [loc, loc, -asin(pa.z), atan2(pa.y, pa.x), 0.175 * pD / 0.0254 * T.swirl / 100.0]
		prx += "<tank type=\"FUEL\"><location unit=\"M\"><x>0</x><y>0</y><z>0</z></location><capacity unit=\"KG\">0</capacity><contents unit=\"KG\">0</contents></tank></propulsion>\n"
		mo = sp.motor
		eng = "<?xml version=\"1.0\"?>\n<brushless_dc_motor name=\"rc_motor\"><velocityconstant>%s</velocityconstant><coilresistance>%s</coilresistance><noloadcurrent>%s</noloadcurrent><maxvolts>%s</maxvolts></brushless_dc_motor>\n" % [mo.kv, mo.R, mo.I0, mo.volt]
		var ct := ""; var cp := ""; var kq: float = sp.prop.get("k", 1.0)
		for k in 26:
			var vv := k * 0.08 if k < 20 else 1.6 + (k - 20) * 0.6
			var a := 1.0 - 0.35 * vv - 0.65 * vv * vv; var b := 1.0 + 0.2 * vv - 0.95 * vv * vv
			if a < 0: a *= 0.03 if sp.prop.get("fold", false) else 0.18
			if b < 0: b *= 0.05 if sp.prop.get("fold", false) else 0.3
			ct += "%.4f %.6f\n" % [vv * data.J0, kq * 0.105 * a]; cp += "%.4f %.6f\n" % [vv * data.J0, kq * 0.043 * b]
		prop = "<?xml version=\"1.0\"?>\n<propeller name=\"rc_prop\"><ixx unit=\"KG*M2\">%.9f</ixx><diameter unit=\"M\">%s</diameter><numblades>2</numblades><gearratio>1</gearratio><ct_factor>%.4f</ct_factor><cp_factor>%.4f</cp_factor><table name=\"C_THRUST\" type=\"internal\"><tableData>\n%s</tableData></table><table name=\"C_POWER\" type=\"internal\"><tableData>\n%s</tableData></table></propeller>\n" % [mo.J, pD, T.power / 100.0, pow(T.power / 100.0, 0.5), ct, cp]
	x += prx if prx != "" else ""
	x += "<flight_control name=\"rc\">\n" + pd + "</flight_control>\n"
	x += "<aerodynamics>\n" + f + ax + "</aerodynamics>\n<external_reactions>\n" + ext + "</external_reactions>\n</fdm_config>\n"
	return {"xml": x, "engine": eng, "prop": prop, "lags": lags, "panels": pan, "mass": I.m, "motor": mo, "jet": jet != null}
