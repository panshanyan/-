# 考照模式：依交通部民航局「無人飛機專業操作證術科測驗基準」（附錄 2）基本級程序模擬（和網頁版 exam.js 相同）
# A 飛行前檢查 → B 地面滑行及轉彎 → C 起飛航線 → D 高度保持五邊飛行（含水平 8 字）
# → E 降落航線及落地 → F 緊急程序處置（第二次起飛 + 怠速迫降）→ G 飛行後檢查
# 場地（I 級）：中線＝飛手正前方；起飛線距中線 30 m；主輪不得超出 4 m 寬範圍線
# 飛手站在跑道東側面向西，頂風方向為北（-Z），航線為左航線，位於飛手前方（西側）
class_name Exam

const D := 180.0 / PI
static var PRACTICE := false
const VIS := {"dist": 280.0, "alt": 120.0}
const BAND := [20.0, 40.0]                       # 航高保持範圍 (m)（基準未訂數值，模擬採 30±10 m）
const LANE := 2.0                                # 範圍線半寬
const ZT := 30.0                                 # 起飛線距中線
const PAT := {"xFar": -100.0, "zN": -160.0, "zS": 150.0}
const C8 := {"x": World.PILOT_X - 50.0, "z": World.PILOT_Z, "r": 40.0}
const ZC := World.PILOT_Z
const PRE_CHECK := ["載具類型與最大起飛總重", "重心位置", "螺旋槳規格與固定", "動力、電池規格與電量", "遙控設備與頻率", "各搖桿、開關功能正確", "控制面方向正確", "機體 360 度外觀檢查"]
const POST_CHECK := ["關閉動力、解除電源", "機體 360 度外觀檢查", "螺旋槳與控制面無損傷", "電池溫度與狀態"]

static func is_practice() -> bool: return PRACTICE
static func vis_out(c: Dictionary) -> bool: return c.alt > VIS.alt or _dp(c) > VIS.dist
static func _dp(c: Dictionary) -> float: return Vector2(c.fm.pos.x - World.PILOT_X, c.fm.pos.z - World.PILOT_Z).length()
static func phase_text(ph: Dictionary) -> String:
	if not PRACTICE: return ph.text
	var re := RegEx.new(); re.compile("[，並]?保持(航高|高度)")
	return re.sub(ph.text, "", true)
static func on_runway(p: Vector3) -> bool: return abs(p.x) < World.runway_w / 2 + 0.5 and abs(p.z) < 72
static func d8(p: Vector3) -> float: return Vector2(p.x - C8.x, p.z - C8.z).length()
static func wrap_deg(a: float) -> float:
	while a > 180: a -= 360
	while a < -180: a += 360
	return a

static func track_alt(c: Dictionary, S: Dictionary) -> void:
	if PRACTICE:
		if not c.fm.on_ground and vis_out(c): S.vis = S.get("vis", 0.0) + c.dt
		return
	if not S.get("tracking", false): return
	if c.alt < BAND[0] or c.alt > BAND[1]: S.out = S.get("out", 0.0) + c.dt
	S.minAlt = min(S.get("minAlt", 999.0), c.alt)
static func track_smooth(c: Dictionary, S: Dictionary) -> void:
	if abs(c.roll) > 65: S.bigRoll = true
	if abs(c.pitch) > 35: S.bigPitch = true
static func alt_hint(c: Dictionary, S: Dictionary) -> String:
	if PRACTICE: return "高度 %d m · 距離 %d m" % [roundi(c.alt), roundi(_dp(c))] + (" · ⚠️ 太遠了，飛回來！" if vis_out(c) else "")
	return "高度 %d m（保持 %d–%d）" % [roundi(c.alt), BAND[0], BAND[1]] + (" · 超出 %.1f 秒" % S.get("out", 0.0) if S.get("tracking", false) else "")
static func alt_deduct(S: Dictionary, n: Array) -> int:
	if PRACTICE:
		var v: float = S.get("vis", 0.0)
		if v > 1: n.append("飛出目視範圍 %.1f 秒" % v); return min(40, roundi(v * 5))
		return 0
	var p := 0
	var out: float = S.get("out", 0.0)
	if out > 0.5: p += min(50, roundi(out * 4)); n.append("航高超出範圍 %.1f 秒" % out)
	if S.get("minAlt", 99.0) < 10: p += 20; n.append("航高過低")
	return p
static func smooth_deduct(S: Dictionary, n: Array) -> int:
	var p := 0
	if S.get("bigRoll", false): p += 10; n.append("滾轉角變化劇烈")
	if S.get("bigPitch", false): p += 10; n.append("俯仰角變化劇烈")
	return p
static func lane_track(c: Dictionary, S: Dictionary) -> void:
	if c.fm.on_ground: S.lane = max(S.get("lane", 0.0), abs(c.fm.pos.x))
static func lane_hint(c: Dictionary, _S = null, _st = null) -> String:
	return "偏離中心線 %.1f m（範圍 ±%d m）· 地速 %d km/h" % [abs(c.fm.pos.x), int(LANE), roundi(c.spd * 3.6)]
static func lane_deduct(S: Dictionary, n: Array) -> int:
	var x: float = S.get("lane", 0.0)
	if x > LANE:
		n.append("主輪超出 4 m 範圍線（偏 %.1f m）" % x)
		return 40 if x > LANE * 2 else 25
	return 0
static func td_deduct(S: Dictionary, n: Array) -> int:
	if S.td.vy > 3: n.append("接地過重（%.1f m/s）" % S.td.vy); return 25
	if S.td.vy > 1.6: n.append("接地稍重（%.1f m/s）" % S.td.vy); return 10
	n.append("接地輕柔"); return 0

static func items() -> Array:
	return [
		{
			"id": "taxi", "code": "B", "name": "地面滑行及轉彎", "setup": {"z": ZC + 12, "heading": 0.0}, "groundOnly": true,
			"brief": "機頭朝頂風（北）。直線滑行通過起飛線後緩速向左 180° 掉頭，順風滑行到另一端，通過起飛線後緩速向右 180° 掉頭，停在起飛線前。主輪不得超出 4 m 範圍線。",
			"phases": [
				{"text": "口令「3、2、1、Go」→ 向頂風方向直線滑行，通過北端起飛線", "check": func(c, S, _st): lane_track(c, S); return c.fm.pos.z < ZC - ZT, "hint": lane_hint},
				{"text": "緩速向左做 180° 掉頭，對正跑道中心線", "enter": func(_c, st): st.acc = 0.0, "check": func(c, S, st):
					if c.spd > 4.5: S.fastTurn = true
					return st.acc >= 165, "hint": func(c, _S, st): return "已轉 %d° / 180°（向左）· 地速 %d km/h" % [int(max(0.0, st.acc)), roundi(c.spd * 3.6)]},
				{"text": "順風直線滑行至另一端，通過南端起飛線", "enter": func(_c, st): st.t = 0.0, "check": func(c, S, st):
					st.t += c.dt
					if st.t > 2.5: lane_track(c, S)
					return c.fm.pos.z > ZC + ZT, "hint": lane_hint},
				{"text": "緩速向右做 180° 掉頭", "enter": func(_c, st): st.acc = 0.0, "check": func(c, S, st):
					if c.spd > 4.5: S.fastTurn = true
					return st.acc <= -165, "hint": func(_c, _S, st): return "已轉 %d° / 180°（向右）" % int(max(0.0, -st.acc))},
				{"text": "停在起飛線之前（不得越線），口誦「結束」", "check": func(c, S, _st):
					if c.fm.pos.z < ZC + ZT: S.overLine = true
					return c.spd < 0.3 and c.inp.thr < 0.05},
			],
			"score": func(S):
				var n := []
				var s := 100 - lane_deduct(S, n)
				if S.get("fastTurn", false): s -= 15; n.append("掉頭速度過快")
				if S.get("overLine", false): s -= 25; n.append("停止時越過起飛線")
				if n.is_empty(): n.append("滑行穩定、對正中心線")
				return [s, n],
		},
		{
			"id": "takeoff", "code": "C", "name": "起飛航線", "setup": {"z": ZC + ZT + 4, "heading": 0.0},
			"brief": "油門加到大車（100%）直線滑跑，主輪不超出 4 m 範圍線，頂風緩慢離地，依左航線爬升，進入第三邊後結束。",
			"phases": [
				{"text": "口令 → 油門推到 100%（大車），沿中心線直線滑跑", "check": func(c, S, _st):
					lane_track(c, S)
					if c.fm.on_ground and c.spd > 3: S.thrMin = min(S.get("thrMin", 1.0), c.inp.thr)
					return not c.fm.on_ground and c.alt > 1, "hint": lane_hint},
				{"text": "緩慢離地爬升（第一邊），俯仰角不可劇烈變化", "check": func(c, S, _st): track_smooth(c, S); return c.fm.pos.z < PAT.zN + 20, "hint": func(c, _S, _st): return "高度 %d m · 俯仰 %d°" % [roundi(c.alt), roundi(c.pitch)]},
				{"text": "第二邊：左轉 90° 往前方（西）飛", "check": func(c, S, _st): track_smooth(c, S); return c.fm.pos.x < PAT.xFar + 20, "hint": func(c, _S, _st): return "高度 %d m" % roundi(c.alt)},
				{"text": "左轉進入第三邊（順風邊），口誦「結束」", "check": func(c, S, _st): track_smooth(c, S); return c.fm.vel.z > 4 and c.fm.pos.x < -60, "hint": func(c, _S, _st): return "高度 %d m" % roundi(c.alt)},
			],
			"score": func(S):
				var n := []
				var s := 100 - lane_deduct(S, n) - smooth_deduct(S, n)
				if S.get("thrMin", 1.0) < 0.9: s -= 10; n.append("滑跑時未維持大車油門")
				if n.is_empty(): n.append("頂風起飛、對正中心線、爬升平順")
				return [s, n],
		},
		{
			"id": "pattern", "code": "D", "name": "高度保持五邊飛行", "setup": null,
			"practice": {"air": true, "x": PAT.xFar, "y": 30.0, "z": -60.0, "heading": PI, "thr": 0.55},
			"brief": "接續起飛，維持穩定航高飛完整一圈五邊航線。轉向時準確操作副翼與升降舵，第一邊與第五邊須穩定準確通過跑道正前方。",
			"phases": [
				{"text": "第三邊：平行跑道往南飛，保持航高", "check": func(c, S, _st): S.tracking = true; track_smooth(c, S); return c.fm.pos.z > PAT.zS - 20},
				{"text": "第四邊：左轉 90° 飛向跑道延長線", "check": func(c, S, _st): track_smooth(c, S); return c.fm.pos.x > -30},
				{"text": "第五邊：左轉對正跑道，穩定通過飛手正前方", "check": func(c, S, _st):
					track_smooth(c, S)
					if abs(c.fm.pos.z - ZC) < 6: S.pass5 = abs(c.fm.pos.x)
					return c.fm.pos.z < ZC - 10},
				{"text": "第一邊：保持直線，飛過北端", "check": func(c, S, _st): track_smooth(c, S); return c.fm.pos.z < PAT.zN + 20},
				{"text": "第二邊：左轉 90° 往前方（西）飛", "check": func(c, S, _st): track_smooth(c, S); return c.fm.pos.x < PAT.xFar + 20},
				{"text": "左轉回到第三邊，完成一圈，口誦「結束」", "check": func(c, S, _st): track_smooth(c, S); return c.fm.vel.z > 4 and c.fm.pos.x < -60 and c.fm.pos.z > PAT.zN + 40},
			],
			"score": func(S):
				var n := []
				var s := 100 - alt_deduct(S, n) - smooth_deduct(S, n)
				if S.get("pass5", 99.0) > 15: s -= 15; n.append("第五邊未準確通過跑道正前方")
				if n.is_empty(): n.append("五邊完整、轉彎平順" if PRACTICE else "航高穩定、五邊完整")
				return [s, n],
		},
		{
			"id": "eight", "code": "D", "name": "水平 8 字", "setup": null,
			"practice": {"air": true, "x": World.PILOT_X - 25, "y": 30.0, "z": World.PILOT_Z, "heading": PI / 2, "thr": 0.55},
			"brief": "由 P1–P4 任一點進入，交叉點 P5 在飛手正前方約 50 m（地圖上的 ✚）。先轉一圈再反方向轉一圈，全程保持高度，不可通過飛手頭頂上方。",
			"phases": [
				{"text": "飛向交叉點 P5（飛手正前方 50 m），保持高度", "check": func(c, S, _st):
					if d8(c.fm.pos) < 22: S.tracking = true; return true
					return false},
				{"text": "第一個圓：轉一整圈（左右皆可），回到 P5",
					"enter": func(_c, st): st.merge({"acc": 0.0, "maxD": 0.0, "cx": 0.0, "cz": 0.0, "n": 0}, true),
					"check": func(c, S, st):
						var p: Vector3 = c.fm.pos
						st.maxD = max(st.maxD, d8(p)); st.cx += p.x; st.cz += p.z; st.n += 1
						if abs(st.acc) >= 290 and d8(p) < 40:
							S.dir = signf(st.acc); S.r1 = st.maxD / 2; S.c1 = [st.cx / st.n, st.cz / st.n]; return true
						return false,
					"hint": func(c, S, st): return "已轉 %d° / 360° · %s" % [int(abs(st.acc)), alt_hint(c, S)]},
				{"text": "第二個圓：反方向轉一整圈，回到 P5，口誦「結束」",
					"enter": func(_c, st): st.merge({"acc": 0.0, "maxD": 0.0, "cx": 0.0, "cz": 0.0, "n": 0}, true),
					"check": func(c, S, st):
						var p: Vector3 = c.fm.pos
						st.maxD = max(st.maxD, d8(p)); st.cx += p.x; st.cz += p.z; st.n += 1
						if st.acc * S.dir <= -290 and d8(p) < 40:
							S.r2 = st.maxD / 2; S.c2 = [st.cx / st.n, st.cz / st.n]; return true
						return false,
					"hint": func(c, S, st): return "反方向已轉 %d° / 360° · %s" % [int(max(0.0, -st.acc * S.dir)), alt_hint(c, S)]},
			],
			"fail": func(_c, S, i, st): return "第二圈要往反方向轉" if i == 2 and st.get("acc", 0.0) * S.get("dir", 1.0) > 200 else null,
			"score": func(S):
				var n := []
				var s := 100 - alt_deduct(S, n)
				for pair in [[S.r1, "第一圈"], [S.r2, "第二圈"]]:
					if pair[0] < 15: s -= 15; n.append("%s太小" % pair[1])
					if pair[0] > 90: s -= 15; n.append("%s太大" % pair[1])
				if abs(S.r1 - S.r2) / max(S.r1, S.r2) > 0.35: s -= 15; n.append("兩圈大小不對稱")
				if Vector2(S.c1[0] - S.c2[0], S.c1[1] - S.c2[1]).length() < 0.4 * (S.r1 + S.r2): s -= 20; n.append("兩圈重疊，未分在 P5 兩側")
				if n.is_empty(): n.append("兩圈對稱" if PRACTICE else "兩圈對稱、高度穩定")
				return [s, n],
		},
		{
			"id": "landing", "code": "E", "name": "降落航線及落地", "setup": null,
			"practice": {"air": true, "x": PAT.xFar, "y": 28.0, "z": -100.0, "heading": PI, "thr": 0.5},
			"brief": "維持五邊正常航線降落，等速飄降，降落點不得超越中線。無法順利進場可重飛一次（飛過中線北方即視為重飛）。落地後滑行掉頭停止。",
			"phases": [
				{"text": "口令 → 加入第三邊（順風邊），準備降落", "check": func(c, _S, _st): return c.fm.vel.z > 3 and c.fm.pos.x < -60 and c.fm.pos.z > PAT.zN + 40},
				{"text": "第四邊：左轉，收小油門開始下降", "check": func(c, _S, _st): return c.fm.pos.x > -35 and c.fm.pos.z > ZC + 40},
				{"text": "第五邊：對正跑道等速飄降，在中線之前接地", "check": func(_c, S, _st): return S.get("landed", false), "hint": func(c, _S, _st): return "高度 %.1f m · 下降率 %.1f m/s · 距中線 %d m" % [c.alt, max(0.0, -c.fm.vel.y), roundi(c.fm.pos.z - ZC)]},
				{"text": "落地後減速，滑行轉彎掉頭", "enter": func(_c, st): st.acc = 0.0, "check": func(_c, _S, st): return abs(st.acc) >= 150, "hint": func(_c, _S, st): return "已轉 %d° / 180°" % int(abs(st.acc))},
				{"text": "停止，口誦「結束」", "check": func(c, _S, _st): return c.spd < 0.3 and c.inp.thr < 0.05},
			],
			"onEvent": func(c, S, ev):
				if ev.type == "landing" and not S.get("landed", false):
					S.landed = true; S.td = {"vy": ev.vy, "x": c.fm.pos.x, "z": c.fm.pos.z, "on": on_runway(c.fm.pos)},
			"goAround": func(c, S, i):
				if i == 2 and not S.get("landed", false) and not c.fm.on_ground and c.fm.pos.z < ZC - 40:
					S.ga = S.get("ga", 0) + 1
					return "fail" if S.ga > 1 else "again"
				return null,
			"fail": func(c, _S, i, _st): return "未依五邊航線完成就接地" if c.fm.on_ground and i < 2 else null,
			"score": func(S):
				var n := []
				if not S.td.on: return [30, ["未降落在跑道上"]]
				var s := 100 - td_deduct(S, n)
				if S.td.z < ZC: s -= 35; n.append("降落點超越中線")
				if abs(S.td.x) > LANE: s -= 10; n.append("接地偏離中心線")
				if S.get("ga", 0): n.append("重飛 1 次")
				return [s, n],
		},
		{
			"id": "emergency", "code": "F", "name": "緊急程序處置", "setup": {"z": ZC + ZT + 4, "heading": 0.0},
			"brief": "第二次起飛後維持五邊航線。監評在空中任一位置下達指示時，口誦「開始迫降」並立即把油門收到怠速（15% 以下），自行判斷高度、距離與進場航線，安全返場降落於跑道上。",
			"phases": [
				{"text": "第二次起飛：沿中心線起飛，加入五邊航線並保持航高", "check": func(c, S, _st):
					lane_track(c, S)
					if not c.fm.on_ground and c.alt > (8.0 if PRACTICE else BAND[0]) and c.fm.pos.z < PAT.zN + 60:
						S.wait = 4 + randf() * 14; S.tracking = true; return true
					return false},
				{"text": "保持五邊航線，等待監評指示…", "check": func(c, S, _st): S.wait -= c.dt; return S.wait <= 0},
				{"text": "⚠️ 監評：「開始迫降」！立即把油門收到怠速（15% 以下）", "enter": func(_c, st): st.t = 0.0, "check": func(c, S, st):
					st.t += c.dt; S.tracking = false
					if c.inp.thr <= 0.15: S.react = st.t; S.idle = true; return true
					if st.t > 3: S.slow = true
					return false, "hint": func(c, _S, _st): return "油門 %d%%" % roundi(c.inp.thr * 100)},
				{"text": "怠速滑翔：判斷高度、距離與進場航線，返場降落於跑道上", "check": func(c, S, _st):
					if c.inp.thr > 0.2: S.addThr = true
					return S.get("landed", false), "hint": func(c, _S, _st): return "高度 %d m · 空速 %d km/h · 油門 %d%%" % [roundi(c.alt), roundi(c.fm.airspeed * 3.6), roundi(c.inp.thr * 100)]},
				{"text": "減速停止，口誦「結束」", "check": func(c, _S, _st): return c.spd < 0.3},
			],
			"onEvent": func(c, S, ev):
				if ev.type == "landing" and S.get("idle", false) and not S.get("landed", false):
					S.landed = true; S.td = {"vy": ev.vy, "on": on_runway(c.fm.pos)},
			"fail": func(c, S, i, _st):
				if i == 2 and S.get("slow", false): return "未立即將油門收至怠速"
				if c.fm.on_ground and i == 1: return "尚未下達迫降指示就接地"
				return null,
			"score": func(S):
				var n := []
				if not S.td.on: return [30, ["未返場降落於跑道上"]]
				var s := 100 - td_deduct(S, n)
				n.append("收油門反應 %.1f 秒" % S.react)
				if S.react > 1.5: s -= 10
				if S.get("addThr", false): s -= 30; n.append("迫降過程中加油門")
				return [s, n],
		},
	]


# 考官（ui 需要 setup/phase/hint/toast/itemDone/report 六個 Callable）
class Examiner:
	var ui: Dictionary
	var ITEMS: Array
	var active := false
	var finished := false
	var single = null
	var results: Array = []
	var item := 0
	var phase := 0
	var S := {}
	var st := {}
	var t := 0.0
	var prev_yaw = null
	var pending := false
	var ctx = null

	func _init(u: Dictionary) -> void: ui = u; ITEMS = Exam.items()

	func ground_only() -> bool: return active and item < ITEMS.size() and ITEMS[item].get("groundOnly", false)

	func start(sg = null) -> void:
		single = sg; Exam.PRACTICE = sg != null; active = true; finished = false; results = []
		item = sg if sg != null else 0
		_begin_item()

	func _begin_item() -> void:
		var it: Dictionary = ITEMS[item]
		S = {}; phase = 0; t = 0.0; prev_yaw = null
		ui.setup.call(it, item, it.get("practice", it.setup) if single != null else it.setup)
		_enter_phase()

	func _enter_phase() -> void:
		st = {}; pending = true
		ui.phase.call(item, ITEMS[item], phase)

	func update(dt: float, fm: FlightModel, inp: Dictionary) -> void:
		if not active or finished or fm.crashed: return
		var it: Dictionary = ITEMS[item]
		var e := fm.euler()
		var yaw := e.y * D
		if prev_yaw == null: prev_yaw = yaw
		var dy := Exam.wrap_deg(yaw - prev_yaw)
		prev_yaw = yaw
		t += dt
		var c := {"fm": fm, "inp": inp, "dt": dt, "t": t, "pitch": e.x * D, "roll": e.z * D, "spd": Vector2(fm.vel.x, fm.vel.z).length(),
			"alt": fm.pos.y - Terrain.height(fm.pos.x, fm.pos.z) - fm.gear_h}
		ctx = c
		# 重大違失
		if not fm.on_ground and fm.pos.x > World.PILOT_X + 5: end_item(false, "重大違失：飛機超越應考人後方", true); return
		if not fm.on_ground and c.alt > 2 and Vector2(fm.pos.x - World.PILOT_X, fm.pos.z - World.PILOT_Z).length() < 12: end_item(false, "重大違失：通過應考人頭頂上方", true); return
		var ph: Dictionary = it.phases[phase]
		if pending:
			if ph.has("enter"): ph.enter.call(c, st)
			pending = false
		if st.has("acc"): st.acc += dy
		Exam.track_alt(c, S)
		if Exam.PRACTICE and S.get("vis", 0.0) > 10: end_item(false, "飛機超出目視範圍太久"); return
		if t > 360: end_item(false, "超過時間限制"); return
		if it.has("goAround"):
			var g = it.goAround.call(c, S, phase)
			if g == "fail": end_item(false, "重飛超過 1 次"); return
			if g == "again": ui.toast.call("重飛降落程序", "重新加入五邊航線（僅允許 1 次）"); phase = 0; _enter_phase(); return
		if it.has("fail"):
			var f = it.fail.call(c, S, phase, st)
			if f: end_item(false, f); return
		ui.hint.call(ph.hint.call(c, S, st) if ph.has("hint") else Exam.alt_hint(c, S))
		if ph.check.call(c, S, st):
			phase += 1
			if phase >= it.phases.size(): end_item(true)
			else: _enter_phase()

	func event(_fm: FlightModel, ev: Dictionary) -> void:
		if not active or finished or ctx == null: return
		if ev.type == "crash": end_item(false, "重大違失：墜機（" + ev.text + "）", true); return
		var it: Dictionary = ITEMS[item]
		if it.has("onEvent"): it.onEvent.call(ctx, S, ev)

	func end_item(ok: bool, reason := "", fatal := false) -> void:
		var it: Dictionary = ITEMS[item]
		var score := 0
		var notes: Array = [reason]
		if ok:
			var r: Array = it.score.call(S)
			score = max(0, roundi(r[0])); notes = r[1]
		var passed := ok and score >= 70
		results.append({"code": it.code, "name": it.name, "score": score, "pass": passed, "notes": notes})
		ui.itemDone.call(item, it, score, passed, notes)
		item += 1
		if single != null: finished = true; active = false; ui.report.call(results, fatal, true); return
		if fatal or item >= ITEMS.size():
			finished = true; active = false
			for i in range(item, ITEMS.size()): results.append({"code": ITEMS[i].code, "name": ITEMS[i].name, "score": null, "pass": false, "notes": ["未測驗"]})
			ui.report.call(results, fatal, false)
		else: _begin_item()

	func stop() -> void: active = false; finished = true
