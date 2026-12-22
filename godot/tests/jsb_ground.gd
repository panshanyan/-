# Jolt 碰撞與起落架：godot --headless --fixed-fps 120 --path godot -s tests/jsb_ground.gd
extends SceneTree
var g: GroundBody
var cases := []
var ci := -1
var fm: JsbModel
var t := 0.0
var rec := {}
var bad := 0
var keys: Array

func _initialize() -> void:
	g = GroundBody.new(); root.add_child(g)
	keys = OS.get_environment("RCGD_PLANES").split(",", false)
	if keys.is_empty(): keys = ["trainer"]
	for k in keys:
		cases.append([k, "靜止", {}, {}])
		cases.append([k, "落地", {}, {}])
	for b in [0.0, 200.0]: cases.append(["trainer", "落地", {"bounce": b}, {}])
	cases.append(["trainer", "翼尖", {}, {}]); cases.append(["trainer", "翻覆", {}, {}]); cases.append(["trainer", "俯衝", {}, {}]); cases.append(["trainer", "重落地", {}, {}])
	_next()

func _next() -> void:
	ci += 1
	if fm: fm.detach()
	if ci >= cases.size(): print("RESULT bad=", bad); quit(bad); return
	var c: Array = cases[ci]
	fm = JsbModel.new(JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % c[0])), c[2])
	fm.attach(root); fm.body.ground = g; fm.gust = 0; fm.fixed_rng = 0.5; fm.reset(0, 30, 0)
	t = 0.0; rec = {"y0": fm.pos.y, "max": 0.0, "hit": 0, "low": 9.0, "p0": fm.pos, "air": 0}
	var vr: float = fm.spec.vref
	if c[1] != "靜止":
		fm.pos.y += 0.35; fm.on_ground = false; fm.air_time = 5.0
		fm.vel = Vector3(0, -1.6, -vr * 0.8); fm.q = Quaternion(Vector3(1, 0, 0), 0.05)
		if c[1] == "翼尖": fm.pos.y += 0.1; fm.vel = Vector3(0, -0.6, -4.5); fm.q = Quaternion(Vector3(0, 0, 1), 0.6)
		if c[1] == "翻覆": fm.pos.y += 0.1; fm.vel = Vector3(0, -0.6, -1.2); fm.q = Quaternion(Vector3(0, 0, 1), 2.9)
		if c[1] == "俯衝": fm.pos.y += 5; fm.q = Quaternion(Vector3(1, 0, 0), -0.9); fm.vel = fm.q * Vector3(0, 0, -14)
		if c[1] == "重落地": fm.vel = Vector3(0, -6.0, -9)
	g.follow(fm.pos)

func _physics_process(dt: float) -> bool:
	if ci >= cases.size() or Engine.get_physics_frames() < 4: return false
	var c: Array = cases[ci]
	g.follow(fm.pos)
	var v0 := fm.vel
	fm.step(dt, {"thr": 0.0, "ail": 0.0, "ele": 0.0, "rud": 0.0, "stab": false})
	if fm.body.get_contact_count() > 0: rec.hit += 1
	t += dt
	if t > 0.25 and rec.has("td"): rec.max = max(rec.max, fm.pos.y - rec.y0)
	if fm.touch and not rec.has("td"): rec.td = t
	rec.low = min(rec.low, fm.pos.y - rec.y0)
	if t > 6.0 or fm.crashed:
		var e := fm.euler(); var ok := true
		var drift: float = Vector2(fm.pos.x, fm.pos.z).distance_to(Vector2(rec.p0.x, rec.p0.z))
		match c[1]:
			"靜止": ok = not fm.crashed and drift < 0.3 and absf(fm.pos.y - rec.y0) < 0.06 and fm.vel.length() < 0.1
			"落地": ok = not fm.crashed and fm.pos.y - rec.y0 < 0.2
			"翼尖", "翻覆": ok = rec.hit > 0 and fm.pos.y > -0.05
			"俯衝", "重落地": ok = fm.crashed
		if not ok: bad += 1
		print("%s %-4s %s%s | 反彈 %d 次 最高 %.2fm 最低 %.3fm | 滑行 %.1fm 末速 %.2f 俯仰%.0f° 坡度%.0f° 碰撞格數 %d %s" % [c[0], c[1], c[2], " ✓" if ok else " ✗", fm.bounces, rec.max, rec.low, drift, fm.vel.length(), rad_to_deg(e.x), rad_to_deg(e.z), rec.hit, fm.crash_info])
		_next()
	return false
