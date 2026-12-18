# 新手教學：四個操作桿＋降落要領（和網頁版 tutorial.js 相同）
# 每一課：setup（起始狀態）、intro（說明）、steps（逐步任務）
# hl：[操作, 方向]，方向 up/down/left/right 指的是「搖桿要往哪裡撥」
class_name Lessons

const D := 180.0 / PI

static func hold(c: Dictionary, cond: bool, sec: float) -> bool:
	c.st.h = (c.st.get("h", 0.0) + c.dt) if cond else 0.0
	return c.st.h >= sec

static func on_runway(p: Vector3) -> bool: return abs(p.x) < 8 and abs(p.z) < 72

static func list() -> Array:
	return [
		{
			"id": "thr", "name": "油門", "icon": "⚡", "desc": "控制馬達推力，學會加速、減速與微調",
			"setup": {"ground": true}, "groundOnly": true,
			"intro": "油門控制馬達轉速，也就是推力大小。它在 {thr}：往上推加速、往下拉減速。\n\n和其他三個舵不同，油門放手後會停在原位，不會自動回中。",
			"steps": [
				{"text": "把油門往上推到 80% 以上", "hl": [["thr", "up"]], "check": func(c): return c.inp.thr > 0.8},
				{"text": "飛機開始滑跑了！把油門拉到底（0%）", "hl": [["thr", "down"]], "check": func(c): return c.inp.thr < 0.05},
				{"text": "保持油門 0，等飛機完全停下來", "check": func(c): return hold(c, c.inp.thr < 0.05 and c.spd < 0.5, 0.5)},
				{"text": "練習微調：把油門停在 20–40% 之間，保持 2 秒", "hl": [["thr", "up"]], "check": func(c): return hold(c, c.inp.thr > 0.2 and c.inp.thr < 0.4, 2.0), "hint": func(c): return "目前 %d%%" % roundi(c.inp.thr * 100)},
				{"text": "收回油門，讓飛機停下", "hl": [["thr", "down"]], "check": func(c): return c.inp.thr < 0.05 and c.spd < 0.5},
			],
		},
		{
			"id": "rud", "name": "方向舵", "icon": "↔️", "desc": "控制機頭左右轉向，地面滑行轉彎",
			"setup": {"ground": true}, "groundOnly": true,
			"intro": "方向舵（Rudder）讓機頭左右轉向（偏航）。它在 {rud}。\n\n地面滑行時，方向舵會帶動前輪轉彎；在空中則用來修正機頭方向、讓轉彎更協調。",
			"steps": [
				{"text": "先給一點油門（20% 以上），讓飛機開始滑行", "hl": [["thr", "up"]], "check": func(c): return c.inp.thr > 0.18 and c.spd > 1.5},
				{"text": "往左打方向舵，讓機頭向左轉 45°", "hl": [["rud", "left"]], "enter": func(c): c.st.acc = 0.0, "check": func(c): return c.st.acc >= 40, "hint": func(c): return "已轉 %d° / 45°" % int(max(0.0, c.st.acc))},
				{"text": "往右打方向舵，讓機頭向右轉 90°", "hl": [["rud", "right"]], "enter": func(c): c.st.acc = 0.0, "check": func(c): return c.st.acc <= -80, "hint": func(c): return "已轉 %d° / 90°" % int(max(0.0, -c.st.acc))},
				{"text": "方向舵回中、油門收到 0，讓飛機停下", "hl": [["thr", "down"]], "check": func(c): return c.inp.thr < 0.05 and c.spd < 0.5},
			],
		},
		{
			"id": "ele", "name": "升降舵", "icon": "↕️", "desc": "控制機頭上下，爬升與下降",
			"setup": {"air": true, "x": 0.0, "y": 60.0, "z": 150.0, "heading": 0.0, "thr": 0.5},
			"intro": "升降舵（Elevator）控制機頭上下（俯仰）。它在 {ele}。\n\n⚠️ 跟直覺相反：往下拉是機頭抬起（爬升），往上推是機頭壓低（下降）。所有真實遙控器都是這樣。\n\n動作要輕，一點點就夠了。",
			"steps": [
				{"text": "輕輕往下拉升降舵，爬升 10 公尺", "hl": [["ele", "down"]], "enter": func(c): c.st.y0 = c.fm.pos.y, "check": func(c): return c.fm.pos.y >= c.st.y0 + 10, "hint": func(c): return "已爬升 %.1f m" % max(0.0, c.fm.pos.y - c.st.y0)},
				{"text": "輕輕往上推升降舵，下降 10 公尺", "hl": [["ele", "up"]], "enter": func(c): c.st.y0 = c.fm.pos.y, "check": func(c): return c.fm.pos.y <= c.st.y0 - 10, "hint": func(c): return "已下降 %.1f m" % max(0.0, c.st.y0 - c.fm.pos.y)},
				{"text": "升降舵回中，讓飛機保持平飛 3 秒", "check": func(c): return hold(c, abs(c.fm.vel.y) < 1.2 and abs(c.pitch) < 10, 3.0), "hint": func(c): return "垂直速度 %.1f m/s" % c.fm.vel.y},
			],
		},
		{
			"id": "ail", "name": "副翼", "icon": "🔄", "desc": "控制左右傾斜，壓坡度與轉彎",
			"setup": {"air": true, "x": 0.0, "y": 60.0, "z": 150.0, "heading": 0.0, "thr": 0.5},
			"intro": "副翼（Aileron）控制飛機左右傾斜（滾轉）。它在 {ail}。\n\n飛機傾斜後升力也跟著傾斜，就會轉彎。「水平自穩模式」下，搖桿壓多少就傾斜多少、放開會自動改平；「全手動模式」下放開會維持坡度，要主動往反方向壓回來改平。轉彎時要持續壓住副翼。右上角的「自穩／手動」按鈕可以切換。",
			"steps": [
				{"text": "往右壓副翼，讓飛機向右傾斜 30°", "hl": [["ail", "right"]], "check": func(c): return -c.roll >= 25, "hint": func(c): return "坡度 %d°" % int(abs(c.roll))},
				{"text": "往左壓一點，把機翼改平（10° 以內）並維持 1 秒", "hl": [["ail", "left"]], "check": func(c): return hold(c, abs(c.roll) < 10, 1.0), "hint": func(c): return "坡度 %d°" % int(abs(c.roll))},
				{"text": "往左壓副翼，讓飛機向左傾斜 30°", "hl": [["ail", "left"]], "check": func(c): return c.roll >= 25, "hint": func(c): return "坡度 %d°" % int(abs(c.roll))},
				{"text": "往右壓一點，把機翼改平並維持 1 秒", "hl": [["ail", "right"]], "check": func(c): return hold(c, abs(c.roll) < 10, 1.0), "hint": func(c): return "坡度 %d°" % int(abs(c.roll))},
				{"text": "轉彎 = 副翼壓坡度 + 輕拉升降舵。做一個 180° 迴轉飛回機場", "hl": [["ail", "left"], ["ele", "down"]], "enter": func(c): c.st.acc = 0.0, "check": func(c): return abs(c.st.acc) >= 170, "hint": func(c): return "已轉 %d° / 180°" % int(abs(c.st.acc))},
				{"text": "把機翼改平，維持 1 秒", "check": func(c): return hold(c, abs(c.roll) < 10, 1.0)},
			],
		},
		{
			"id": "land", "name": "降落", "icon": "🛬", "desc": "進場、下降、拉平、接地",
			"setup": {"air": true, "x": 0.0, "y": 20.0, "z": 230.0, "heading": 0.0, "thr": 0.25},
			"intro": "降落要領：\n① 對準跑道，用副翼保持機翼水平\n② 油門收小（0–10%），讓飛機緩慢下降\n③ 高度剩 2–3 公尺時油門收到 0，慢慢往下拉升降舵讓機頭微抬（拉平），減慢下降速度\n④ 輕輕接地後保持直線滑行停下\n\n飛機正逆風進場，跑道就在正前方。",
			"steps": [
				{"text": "把油門收到 0–10%，讓飛機開始下降", "hl": [["thr", "down"]], "check": func(c): return hold(c, c.inp.thr < 0.12, 0.5), "hint": func(c): return "油門 %d%%" % roundi(c.inp.thr * 100)},
				{"text": "保持機翼水平、對準跑道，持續下降", "hl": [["ail", "left"], ["ail", "right"]], "check": func(c): return c.fm.pos.z < 105, "hint": func(c): return "高度 %.1f m" % c.alt},
				{"text": "高度 2–3 公尺時油門收 0，慢慢往下拉升降舵拉平，輕輕接地", "hl": [["ele", "down"]], "check": func(c): return c.st.get("landed", false), "hint": func(c): return "高度 %.1f m · 下降率 %.1f m/s" % [c.alt, max(0.0, -c.fm.vel.y)]},
				{"text": "漂亮！油門保持 0，直線滑行到停止", "check": func(c): return c.spd < 0.8 and c.fm.on_ground},
			],
			"onEvent": func(c, ev):
				if ev.type != "landing": return null
				if not on_runway(c.fm.pos): return "沒有降落在跑道上"
				c.st.landed = true
				return null,
			"fail": func(c):
				if not c.fm.on_ground and c.fm.pos.z < -110: return "飛過頭了，重新進場"
				if c.fm.on_ground and not c.st.get("landed", false) and c.stepIdx < 2: return "太早接地了"
				return null,
		},
	]


# 教學進行器（ui 需要 step/hint/good/complete/fail 五個 Callable）
class Tutor:
	var ui: Dictionary
	var lesson = null
	var idx := 0
	var done := false
	var st := {}
	var ctx = null
	var pending_enter = null
	var prev_yaw = null

	func _init(u: Dictionary) -> void: ui = u

	func start(L: Dictionary) -> void:
		lesson = L; idx = 0; done = false; prev_yaw = null
		_enter()

	func _enter() -> void:
		st = {}
		var s: Dictionary = lesson.steps[idx]
		ctx = null
		pending_enter = s.get("enter")
		ui.step.call(lesson, idx, s)

	func update(dt: float, fm: FlightModel, inp: Dictionary) -> void:
		if lesson == null or done or fm.crashed: return
		var e := fm.euler()
		var yaw := e.y * D
		if prev_yaw == null: prev_yaw = yaw
		var dy: float = yaw - prev_yaw
		if dy > 180: dy -= 360
		if dy < -180: dy += 360
		prev_yaw = yaw
		var c := {"fm": fm, "inp": inp, "dt": dt, "st": st, "stepIdx": idx, "pitch": e.x * D, "roll": e.z * D, "yaw": yaw,
			"spd": Vector2(fm.vel.x, fm.vel.z).length(), "alt": fm.pos.y - Terrain.height(fm.pos.x, fm.pos.z) - fm.gear_h}
		if pending_enter: pending_enter.call(c); pending_enter = null
		if st.has("acc"): st.acc += dy
		ctx = c
		var L: Dictionary = lesson
		if L.has("fail"):
			var f = L.fail.call(c)
			if f: fail(f); return
		var s: Dictionary = L.steps[idx]
		if s.has("hint"): ui.hint.call(s.hint.call(c))
		if s.check.call(c):
			idx += 1
			if idx >= L.steps.size(): done = true; ui.complete.call(L)
			else: ui.good.call(); _enter()

	func event(_fm: FlightModel, ev: Dictionary) -> void:
		if lesson == null or done or not lesson.has("onEvent") or ctx == null: return
		var r = lesson.onEvent.call(ctx, ev)
		if r: fail(r)

	func fail(msg: String) -> void:
		if done: return
		done = true; ui.fail.call(msg)

	func stop() -> void: lesson = null
