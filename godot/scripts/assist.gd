# 航線轉彎輔助：在五邊轉彎點／8 字圓周自動壓副翼並補升降舵，直線段只做輕微修正（和網頁版 assist.js 相同）
# 玩家搖桿打越多，輔助越淡出
class_name Assist

static func route(fm: FlightModel, input: Dictionary, pts: PackedVector2Array, length: float, opt: Dictionary, RA: Dictionary) -> void:
	var N := pts.size()
	var best := 0
	var bd := 1e18
	var p2 := Vector2(fm.pos.x, fm.pos.z)
	for i in N:
		var d := pts[i].distance_squared_to(p2)
		if d < bd: bd = d; best = i
	# 8 字交叉點：優先沿用上一刻附近的航段，避免在 P5 認錯圈
	if opt.eight and RA.get("bi") != null:
		var b2: int = RA.bi
		var d2 := 1e18
		for k in range(-45, 46):
			var i := posmod(RA.bi + k, N)
			var d := pts[i].distance_squared_to(p2)
			if d < d2: d2 = d; b2 = i
		if d2 < 900 and d2 < bd + 600: best = b2
	RA.bi = best if opt.eight else null
	var e := fm.euler()
	var hx := -sin(e.y); var hz := -cos(e.y)
	var at := func(k: int) -> Vector2: return pts[posmod(best + k, N)]
	var n3: Vector2 = at.call(3)
	var nx := n3.x - pts[best].x; var nz := n3.y - pts[best].y
	var dir := 1
	if opt.eight: dir = 1 if hx * nx + hz * nz >= 0 else -1
	elif hx * nx + hz * nz < -0.3 * Vector2(nx, nz).length(): return   # 逆向飛行時不介入
	var step := length / N
	var ahead := roundi((max(14.0, fm.airspeed * 1.25) if opt.eight else max(22.0, fm.airspeed * 1.8)) / step)
	var tp: Vector2 = at.call(dir * ahead)
	var t0: Vector2 = at.call(dir * 2)
	var t1: Vector2 = at.call(dir * roundi(ahead * 1.6))
	var a0 := atan2(t0.x - pts[best].x, t0.y - pts[best].y)
	var a1 := atan2(t1.x - tp.x, t1.y - tp.y)
	var turn: float = abs(atan2(sin(a1 - a0), cos(a1 - a0)))
	RA.corner = turn > 0.25 or opt.eight
	var lvl: float = input.get("assistLvl", 1.0)
	# 強度：轉彎時 60% 以上即可完整帶過彎，較低強度則只幫一部分、需要自己補
	var w: float = min(1.0, lvl * 1.6) if RA.corner else 0.35 * lvl
	# 期望航向 → 期望坡度（左轉為正，與 euler.z 同號）
	var want := atan2(-(tp.x - fm.pos.x), -(tp.y - fm.pos.z))
	var err := atan2(sin(want - e.y), cos(want - e.y))
	var maxB := deg_to_rad(45.0 if opt.eight else 35.0)
	var dB: float = clamp(err * 1.4 * (0.5 + 0.5 * lvl), -maxB, maxB)
	var rate: float = input.get("rate", 1.0)
	var ailA: float = (-dB / deg_to_rad(50.0) * rate) if input.stab else clamp((e.z - dB) * 2.2, -1.0, 1.0) * rate
	if RA.corner and RA.get("altHold") == null: RA.altHold = fm.pos.y
	if not RA.corner: RA.altHold = null
	var eleA := 0.0
	if RA.corner:
		var bank_comp: float = min(0.6, abs(e.z)) * (0.0 if input.stab else 0.35)
		var hold: float = 0.0 if opt.descending or RA.altHold == null else clamp((RA.altHold - fm.pos.y) * 0.08 - fm.vel.y * 0.12, -0.25, 0.25)
		eleA = (bank_comp + hold) * rate * lvl
	# 玩家搖桿越大，輔助越淡出（0～30% 之間平滑過渡），不會突然斷開
	var fadeA: float = clamp(1.0 - abs(input.ail) / (0.3 * rate), 0.0, 1.0)
	var fadeE: float = clamp(1.0 - abs(input.ele) / (0.3 * rate), 0.0, 1.0)
	input.ail += (ailA - input.ail) * w * fadeA
	if RA.corner: input.ele += eleA * fadeE
	RA.active = true
