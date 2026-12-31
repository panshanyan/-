# RC 飛行模擬（Godot 正式版）：介面與功能照網頁版 main.js／index.html
extends Node

const CAMS := ["第三人稱", "地面目視", "第一人稱"]
const PIPS := ["關", "第三人稱", "第一人稱"]
const FN := {"thr": "油門", "ele": "升降舵", "ail": "副翼", "rud": "方向舵"}
const STEP := 1.0 / 120.0
const L_WORLD := 1
const L_PLANE := 2
const L_GUIDE := 4

var DEF := {"ctrl": "stick", "assistLvl": 70, "assist": true, "as": {"route": true, "stall": true, "coord": true, "roll": true, "reverse": false, "marker": true},
	"paint": "yellow", "plane": "trainer", "mode": 2, "rate": 80, "expo": 30, "wind": 2, "gust": 30, "qual": 1, "vol": 50, "cam": 1, "pip": 1,
	"wdir": 0, "wx": "live", "wxh": 10.0, "wxk": "partly", "padScreen": false, "fps": 0, "autoq": true, "perf1": false, "showFps": false, "stickSz": 100, "stickA": 100,
	"pad": false, "map": {"ail": [0, false], "ele": [1, true], "thr": [2, true], "rud": [3, false], "mode": [-1, false]}, "fmode": "stab", "done": {}, "practice": {}, "tune": {}, "sport3d": false}
var cfg := {}
var planes: Array = []
var cats: Array = []
var paints: Array = []
var _specs := {}
var LESSONS: Array = []
var ITEMS: Array = []

var world: World
var weather: Weather
var nav: Node3D                     # 夜航燈
var fm: FlightModel
var mdl: PlaneModel
var cam: Camera3D
var pip_vp: SubViewport
var pip_cam: Camera3D
var hangar: Hangar
var synth: EngineSynth
var ground: GroundBody
var tutor
var examiner
var guides := {}
var debris: Array = []
var desktop := false

var game := {"mode": null, "lesson": null, "single": null}
var paused := true
var input := {"thr": 0.0, "ail": 0.0, "ele": 0.0, "rud": 0.0, "thrHold": 0.0, "stab": true, "rate": 0.8, "assistLvl": 0.7, "assistStall": true, "assistCoord": true}
var sticks := {"L": {"x": 0.0, "y": 0.0, "id": -1}, "R": {"x": 0.0, "y": 0.0, "id": -1}}
var BTN := {"L": {"up": 0, "down": 0, "left": 0, "right": 0}, "R": {"up": 0, "down": 0, "left": 0, "right": 0}}
var kbS := {"ail": 0.0, "ele": 0.0, "rud": 0.0}
var kbView := {"L": [0.0, 0.0], "R": [0.0, 0.0]}
var rev_on := false
var RA := {"active": false, "corner": false, "altHold": null, "bi": null}
var cam_st := {}
var pip_st := {}
var crash_timer := 0.0
var toast_timer := 0.0
var last_vel := Vector3.ZERO
var pad_axes = null
var pad_seen := -1e9
var pad_name := ""
var exam_modes := {}
var trail: Array = []
var mini_t := 0.0
var guide_t := 0.0
var now_t := 0.0

var ui := {}
var root: Control
var safe := Vector2.ZERO             # 左、右要讓開的寬度（手機挖孔鏡頭、圓角）
var touches := {}

# ================= 啟動 =================
func _ready() -> void:
	K.init_fonts()
	desktop = OS.has_feature("pc") and OS.get_environment("RCGD_PHONE") == ""      # RCGD_PHONE=1：在電腦上測手機版面
	K.phone = not desktop
	var pl: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/planes.json"))
	planes = pl.planes; cats = pl.cats; paints = pl.paints
	if OS.get_environment("RCGD_SHOT") != "": DirAccess.remove_absolute(ProjectSettings.globalize_path("user://rcsim.json"))
	_load_cfg()
	LESSONS = Lessons.list()
	world = World.new(); add_child(world); world.build(World.SITE, cfg.qual > 0)
	cam = Camera3D.new(); cam.near = 0.1; cam.far = 9000; cam.fov = 60; add_child(cam); cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	weather = Weather.new(); add_child(weather); weather.setup(self); weather.changed.connect(_on_weather)
	synth = EngineSynth.new(); add_child(synth)
	ground = GroundBody.new(); add_child(ground)
	_apply_quality()
	_build_guides()
	_build_ui()
	_apply_quality()
	tutor = Lessons.Tutor.new({"step": _tut_step, "hint": func(t): ui.tutH.text = t, "good": _tut_good, "complete": _tut_complete, "fail": _tut_fail})
	examiner = Exam.Examiner.new({"setup": _ex_setup, "phase": _ex_phase, "hint": func(t): ui.tutH.text = t, "toast": func(a, b): toast(a, b, 3),
		"itemDone": _ex_item_done, "report": _ex_report})
	ITEMS = examiner.ITEMS
	load_plane(cfg.plane)
	build_menu(); build_buttons(); go_home(); set_cam(int(cfg.cam))
	get_tree().root.size_changed.connect(_layout)
	_layout()
	var shot := OS.get_environment("RCGD_SHOT")
	if shot != "": _autotest.call_deferred(shot)

func _load_cfg() -> void:
	cfg = DEF.duplicate(true)
	var txt := FileAccess.get_file_as_string("user://rcsim.json")
	if txt == "": txt = Updater.legacy_settings()          # 第一次開：搬舊版 App 的設定與成績
	if txt != "":
		var o = JSON.parse_string(txt)
		if o is Dictionary: for k in o: cfg[k] = o[k]
	for k in ["as", "map"]:
		var d: Dictionary = DEF[k].duplicate(true); d.merge(cfg[k], true); cfg[k] = d
	if not FileAccess.file_exists("res://data/%s.json" % cfg.plane): cfg.plane = "trainer"
	cfg.erase("site")                                      # 場地只剩竹田實景，舊設定不再使用
	if not cfg.perf1:                                       # 手機第一次用新版：改成較順的預設（120 Hz 全速會發燙降速）
		cfg.perf1 = true
		if not desktop:
			if int(cfg.fps) == 0: cfg.fps = 60
			if int(cfg.qual) == 1: cfg.qual = 2
	if not cfg.sport3d: cfg.tune.erase("sport"); cfg.sport3d = true      # 特技機改成 3D 機，舊的微調倍率不再適用

func save() -> void:
	var f := FileAccess.open("user://rcsim.json", FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(cfg))

func info(k: String) -> Dictionary:
	for p in planes:
		if p.key == k: return p
	return planes[0]

func spec_of(k: String) -> Dictionary:
	if not _specs.has(k): _specs[k] = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % k))
	return _specs[k].spec

func paint_hex() -> String:
	for p in paints:
		if p.key == cfg.paint: return p.c
	return paints[0].c

func _apply_quality() -> void:
	# qual：0 省電、2 平衡、1 高
	var hi: bool = cfg.qual > 0; var mid: bool = int(cfg.qual) == 2
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if not hi else (Viewport.MSAA_2X if mid or not desktop else Viewport.MSAA_4X)
	get_viewport().mesh_lod_threshold = 2.0 if not hi else (1.0 if mid else 0.5)              # 高畫質：遠一點才換簡化模型
	get_viewport().anisotropic_filtering_level = Viewport.ANISOTROPY_4X if not hi else (Viewport.ANISOTROPY_8X if mid else Viewport.ANISOTROPY_16X)
	RenderingServer.directional_shadow_atlas_set_size(2048 if not hi or mid else 4096, true)
	world.sun.shadow_enabled = hi
	Engine.max_fps = int(cfg.fps)
	if pip_vp:
		pip_vp.mesh_lod_threshold = 1.0 if hi and not mid else 2.0
		pip_vp.msaa_3d = Viewport.MSAA_4X if hi and not mid and desktop else Viewport.MSAA_2X
	if perf.q != int(cfg.qual): perf = {"q": int(cfg.qual), "lv": 0, "best": 0, "t": 0.0, "n": 0, "slow": 0, "fast": 0, "up": 99}
	_apply_perf()

# ---------- 自動維持順暢：幀率不夠就逐級降低 3D 解析度與場景密度，穩定一陣子再試著調回 ----------
const PERF_RES := [1.0, 0.92, 0.84, 0.76, 0.68, 0.6]
const PERF_PX := [1.0, 1.2, 1.5, 1.9, 2.4, 3.0]
var perf := {"q": -1, "lv": 0}

func _apply_perf() -> void:
	var lv: int = perf.lv if cfg.autoq else 0
	var q := int(cfg.qual)
	var rs: float = {0: 0.75, 2: 0.85, 1: 1.0}[q] * PERF_RES[lv]
	if not is_equal_approx(get_viewport().scaling_3d_scale, rs): get_viewport().scaling_3d_scale = rs
	if hangar: hangar.vp.scaling_3d_scale = rs
	var cap: int = ({0: 250000, 2: 500000, 1: 900000} if desktop else {0: 140000, 2: 230000, 1: 400000})[q]
	var px: float = ({0: 1.2, 2: 0.9, 1: 0.7} if desktop else {0: 1.8, 2: 1.2, 1: 0.9})[q] * PERF_PX[lv]
	if world.splat: world.splat.set_detail(cap, px)
	if world.splat_pip: world.splat_pip.set_detail(cap / 3, px * 2.2)          # 小窗只有四分之一大

func perf_tick(dt: float) -> void:
	if not cfg.autoq or dt > 0.5: return                    # 載入時的停頓不算
	perf.t += dt; perf.n += 1
	if perf.t < 1.0: return
	var fps: float = perf.n / perf.t; perf.t = 0.0; perf.n = 0
	var hz := DisplayServer.screen_get_refresh_rate()
	var want: float = minf(60.0, hz if hz > 0.0 else 60.0)
	if int(cfg.fps) > 0: want = minf(want, cfg.fps)
	perf_step(fps / want)

func perf_step(r: float) -> void:
	perf.up += 1
	perf.slow = perf.slow + 1 if r < 0.9 else 0
	perf.fast = perf.fast + 1 if r > 0.96 else 0
	if perf.slow >= 2 and perf.lv < PERF_RES.size() - 1:
		if perf.up < 15: perf.best = perf.lv + 1            # 剛調回就又卡：以後不再試這一級
		perf.lv += 1; perf.slow = 0; perf.fast = 0; _apply_perf()
	elif perf.fast >= 20 and perf.lv > perf.best:
		perf.lv -= 1; perf.fast = 0; perf.up = 0; _apply_perf()

# 設定整批改變（還原預設值）後，全部重新套用
func apply_settings() -> void:
	_apply_quality(); apply_wind(); _layout(); build_buttons(); set_throttle_stick(input.thr); update_assist_btn(); update_mode_btn(); _layout.call_deferred()

# ================= 飛機 =================
func load_plane(key: String) -> void:
	if mdl: mdl.queue_free()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % key))
	_specs[key] = data
	_make_fm(data, tune_of(key) if game.mode in [null, "free"] else {})
	mdl = PlaneModel.make(key, paint_hex()); mdl.set_layer(L_PLANE); add_child(mdl); nav = null; _nav_update()
	apply_wind()
	reset_plane(false)

# 飛行模型：有 JSBSim 擴充就用 JSBSim＋Jolt，載入失敗才退回內建模型
func _make_fm(data: Dictionary, tn: Dictionary) -> void:
	if fm is JsbModel: fm.detach()
	fm = null
	if JsbModel.available() and OS.get_environment("RCGD_OLD") == "":
		var j := JsbModel.new(data, tn)
		if j.ok: fm = j; j.attach(self); j.body.ground = ground
	if fm == null: fm = FlightModel.new(data)

func tune_of(k: String) -> Dictionary: return cfg.tune.get(k, {})

# 教學與考照一律用練習機的預設參數
func exam_plane() -> void:
	if fm == null or mdl.key != "trainer" or (fm is JsbModel and fm.tune.size() > 0): load_plane("trainer")

# 微調後換上新參數，飛機的位置、速度、姿態都接續原本的
func apply_tune() -> void:
	if game.mode != "free" or fm == null or not fm is JsbModel: return
	var o: FlightModel = fm
	if o.crashed: load_plane(cfg.plane); return
	_make_fm(_specs[cfg.plane], tune_of(cfg.plane)); apply_wind()
	fm.pos = o.pos; fm.vel = o.vel; fm.q = o.q; fm.w = o.w; fm.gear_k = o.gear_k; fm.sweep = o.sweep; fm.esc = o.esc
	fm.on_ground = o.on_ground; fm.air_time = o.air_time; fm.airspeed = o.airspeed; fm.turb = o.turb
	for i in fm.eng_om.size(): fm.eng_om[i] = o.eng_om[i]

func apply_wind() -> void:
	# 自由模式選「跟著竹田現在」且有資料時，用現場的真實風
	var lw = weather.live_wind() if game.mode in [null, "free"] else null
	if lw: fm.wind = lw.v; fm.gust = lw.gust; return
	# 0 逆風（從北方吹來、往 +Z）、1 左側風、2 右側風、3 順風；教學與考照固定逆風
	var a: float = [PI / 2, 0.0, PI, -PI / 2][clampi(int(cfg.wdir), 0, 3) if game.mode in [null, "free"] else 0]
	fm.wind = Vector3(cos(a) * cfg.wind, 0, sin(a) * cfg.wind)
	fm.gust = cfg.gust / 100.0

func _on_weather() -> void:
	_nav_update()
	if hangar and hangar.is_open: hangar._ui()
	_wx_strip()

func _nav_update() -> void:
	var on: bool = weather.night and mdl != null
	if on and nav == null: nav = Weather.nav_lights(mdl, L_PLANE)
	elif not on and nav != null:
		if is_instance_valid(nav): nav.queue_free()
		nav = null

func set_omega(v: float) -> void:
	for i in fm.eng_om.size(): fm.eng_om[i] = v

func omega() -> float:
	if fm.eng_om.is_empty(): return 0.0
	var s := 0.0
	for o in fm.eng_om: s += o
	return s / fm.eng_om.size()

# 起飛方向：逆風起飛
func reset_plane(air: bool, o := {}) -> void:
	clear_debris()
	var heading: float = o.get("heading", 0.0)
	fm.reset(o.get("x", 0.0), o.get("z", world.start_z), heading)
	if air:
		fm.pos = Vector3(o.get("x", 0.0), o.get("y", 45.0), o.get("z", 60.0))
		fm.vel = (fm.q * Vector3(0, 0, -1)) * fm.spec.vref * 1.05
		fm.q = fm.q * Quaternion(Vector3(1, 0, 0), fm.trim.pitch)        # 以配平姿態開始
		set_omega(900.0 if fm.spec.get("edf") else 600.0)
		if fm.spec.get("retract", false): fm.gear_k = 0.0
		fm.on_ground = false; fm.air_time = 5.0
		var th: float = o.get("thr", 0.5)
		set_throttle_stick(fm.trim.thr if th >= 0.5 else th)          # 平飛油門用配平值
	else:
		set_throttle_stick(0.0)
	mdl.visible = true
	toast_timer = 0.0; ui.toast.modulate.a = 0.0
	cam_st.init = false; pip_st.init = false
	_place_model()
	mdl.reset_physics_interpolation()

func vis_scale() -> float: return 1.5 if game.mode == "exam" else 1.0

func _place_model() -> void:
	var vs := vis_scale()
	mdl.scale = Vector3.ONE * vs
	mdl.transform = Transform3D(Basis(fm.q).scaled(Vector3.ONE * vs), fm.pos + fm.q * Vector3(0, (vs - 1) * fm.gear_h, 0))

# ---------- 墜機碎片 ----------
func explode() -> void:
	# 大零件各自變成 Jolt 剛體（會翻滾、彈跳、滑行），小零件跟著最近的大零件
	var list := []
	for mi in mdl.meshes:
		if mi.is_visible_in_tree(): list.append([mi, (mi.global_transform * mi.get_aabb())])
	list.sort_custom(func(a, b): return a[1].size.length() > b[1].size.length())
	var parts := []
	for it in list:
		var mi: MeshInstance3D = it[0]; var bb: AABB = it[1]
		var d := MeshInstance3D.new(); d.mesh = mi.mesh
		for i in mi.get_surface_override_material_count():
			if mi.get_surface_override_material(i): d.set_surface_override_material(i, mi.get_surface_override_material(i))
		var host: RigidBody3D = null
		if parts.size() < 14 and bb.size.length() > 0.04:
			host = RigidBody3D.new(); host.collision_layer = PlaneBody.L_DEBRIS; host.collision_mask = PlaneBody.L_GROUND
			host.mass = clamp(bb.size.length() * 0.3, 0.02, 1.0)
			var pm := PhysicsMaterial.new(); pm.friction = 0.6; pm.bounce = 0.25; host.physics_material_override = pm
			var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = (mi.global_transform.basis.get_scale().abs() * mi.get_aabb().size).max(Vector3.ONE * 0.025); bx.margin = 0.004
			cs.shape = bx; host.add_child(cs); add_child(host)
			host.global_transform = Transform3D(mi.global_transform.basis.orthonormalized(), bb.get_center())
			var gy := Terrain.height(bb.get_center().x, bb.get_center().z) + 0.05
			if host.position.y < gy: host.position.y = gy
			host.linear_velocity = last_vel * randf_range(0.35, 0.75) + Vector3((randf() - 0.5) * 5, randf() * 4 + 1, (randf() - 0.5) * 5)
			host.angular_velocity = Vector3(randf() * 16 - 8, randf() * 16 - 8, randf() * 16 - 8)
			host.angular_damp = 0.6; host.linear_damp = 0.15
			parts.append(host); debris.append({"n": host, "body": true})
		else:
			var best := 1e9
			for h in parts:
				var dd: float = h.global_position.distance_to(bb.get_center())
				if dd < best: best = dd; host = h
		if host == null: d.free(); continue
		host.add_child(d); d.global_transform = mi.global_transform
	mdl.visible = false
	for i in 18:
		var p := MeshInstance3D.new(); var sm := SphereMesh.new(); var r := 0.08 + randf() * 0.12
		sm.radius = r; sm.height = r * 2; sm.radial_segments = 6; sm.rings = 4; p.mesh = sm
		var m := StandardMaterial3D.new(); m.albedo_color = Color(0.553, 0.482, 0.384, 0.6); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		p.material_override = m; p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(p); p.global_position = fm.pos
		debris.append({"n": p, "v": Vector3((randf() - 0.5) * 5, randf() * 4, (randf() - 0.5) * 5), "w": Vector3.ZERO, "dust": true, "m": m})

func clear_debris() -> void:
	for d in debris: d.n.queue_free()
	debris.clear()

func update_debris(dt: float) -> void:
	for d in debris:
		if d.get("body", false): continue
		var n: Node3D = d.n
		if d.dust:
			d.v *= exp(-2 * dt); d.v.y -= 0.5 * dt; n.scale *= 1 + dt * 0.8; d.m.albedo_color.a = max(0.0, d.m.albedo_color.a - dt * 0.25)
		else: d.v.y -= 9.81 * dt
		n.position += d.v * dt
		var gh := Terrain.height(n.position.x, n.position.z) + 0.03
		if n.position.y < gh:
			n.position.y = gh; d.v.y *= -0.3; d.v.x *= 0.6; d.v.z *= 0.6; d.w *= 0.5
		n.rotation += d.w * dt

# ================= 輸入 =================
func assist_on() -> bool: return cfg.assist and not (game.mode == "exam" and game.single == null)
func throttle_stick() -> String: return "L" if int(cfg.mode) == 2 else "R"
func set_throttle_stick(t: float) -> void:
	sticks.L.y = 0.0; sticks.R.y = 0.0; sticks[throttle_stick()].y = t * 2 - 1; input.thrHold = t
func stick_of(f: String) -> String:
	return ({"thr": "L", "rud": "L", "ele": "R", "ail": "R"} if int(cfg.mode) == 2 else {"ele": "L", "rud": "L", "thr": "R", "ail": "R"})[f]
func expo(v: float) -> float:
	var e: float = cfg.expo / 100.0
	return (1 - e) * v + e * v * v * v

func update_buttons(dt: float) -> void:
	for side in ["L", "R"]:
		var s: Dictionary = sticks[side]; var b: Dictionary = BTN[side]
		var ease := func(v: float, t: float, k: float) -> float: return v + (t - v) * min(1.0, dt * k)
		s.x = ease.call(s.x, b.right - b.left, 6.0 if (b.right or b.left) else 12.0)    # 左右：按住約 0.25 秒到滿舵，放開回中
		if stick_of("thr") == side: s.y = clamp(s.y + (b.up - b.down) * dt * 1.0, -1.0, 1.0)   # 油門每秒約 50%
		else: s.y = ease.call(s.y, b.up - b.down, 6.0 if (b.up or b.down) else 12.0)

func _key(k: Key) -> bool: return Input.is_physical_key_pressed(k)

func poll_pad() -> void:
	var js := Input.get_connected_joypads()
	if js.is_empty(): return
	var a := []
	for i in 12: a.append(Input.get_joy_axis(js[0], i) if i < JOY_AXIS_MAX else 0.0)
	pad_axes = a; pad_seen = now_t; pad_name = Input.get_joy_name(js[0])

func read_input(dt: float) -> void:
	if cfg.ctrl == "buttons": update_buttons(dt)
	var L: Dictionary = sticks.L; var R: Dictionary = sticks.R
	var thr: float; var ail: float; var ele: float; var rud: float
	if int(cfg.mode) == 2: thr = (L.y + 1) / 2; rud = L.x; ele = -R.y; ail = R.x
	else: thr = (R.y + 1) / 2; rud = L.x; ele = -L.y; ail = R.x
	var ts: Dictionary = sticks[throttle_stick()]
	# 鍵盤
	var kd: float = min(0.05, dt)
	var kw := _key(KEY_W); var ks := _key(KEY_S)
	if kw or ks:
		input.thrHold = clamp((ts.y + 1) / 2 + ((1 if kw else 0) - (1 if ks else 0)) * kd * 0.8, 0.0, 1.0)
		ts.y = input.thrHold * 2 - 1; thr = input.thrHold
	var kb := (1 if _key(KEY_RIGHT) else 0) - (1 if _key(KEY_LEFT) else 0)
	var kp := (1 if _key(KEY_DOWN) else 0) - (1 if _key(KEY_UP) else 0)
	var kr := (1 if _key(KEY_D) else 0) - (1 if _key(KEY_A) else 0)
	# 鍵盤打舵漸進：約 0.25 秒到底、放開回中，輕點就是小舵量
	var kz := func(k: String, v: int) -> float:
		var r := (4.0 if v else 8.0) * kd
		kbS[k] += clamp(v - kbS[k], -r, r); return kbS[k]
	var ka: float = kz.call("ail", kb); var ke: float = kz.call("ele", kp); var kr2: float = kz.call("rud", kr)
	if kb or ka: ail = ka
	if kp or ke: ele = ke
	if kr or kr2: rud = kr2
	kbView.L = [kr2, 0.0] if int(cfg.mode) == 2 else [kr2, -ke]; kbView.R = [ka, -ke] if int(cfg.mode) == 2 else [ka, 0.0]
	# 遙控器
	poll_pad()
	var pad_on: bool = cfg.pad and pad_axes != null and now_t - pad_seen < 3.0
	if pad_on:
		var g := func(f: String) -> float:
			var mp: Array = cfg.map[f]; var v: float = pad_axes[int(mp[0])] if int(mp[0]) >= 0 else 0.0
			return -v if mp[1] else v
		ail = g.call("ail"); ele = g.call("ele"); rud = g.call("rud"); thr = clamp((g.call("thr") + 1) / 2, 0.0, 1.0)
		var tL := [rud, thr * 2 - 1] if int(cfg.mode) == 2 else [rud, -ele]
		var tR := [ail, -ele] if int(cfg.mode) == 2 else [ail, thr * 2 - 1]
		L.x = tL[0]; L.y = tL[1]; R.x = tR[0]; R.y = tR[1]
	var rate: float = cfg.rate / 100.0
	input.thr = clamp(thr, 0.0, 1.0)
	# 飛行模式：遙控器開關（若有設定）優先，否則用畫面上的選擇
	var st: bool = cfg.fmode == "stab"
	if pad_on and int(cfg.map.mode[0]) >= 0:
		var v: float = pad_axes[int(cfg.map.mode[0])]
		st = (-v if cfg.map.mode[1] else v) > 0
	if st != input.stab or ui.bMode.text == "自穩" and not ui.get("mode_init", false): input.stab = st; update_mode_btn(); ui.mode_init = true
	# 3D 機在手動模式一律全舵量（要減少舵角用「微調」），防失速與協調轉彎輔助也不介入
	var free3d: bool = fm != null and fm.spec.get("aero3d", false) and not input.stab
	if free3d: rate = 1.0
	input.rate = rate
	input.ail = expo(clamp(ail, -1.0, 1.0)) * rate
	input.ele = expo(clamp(ele, -1.0, 1.0)) * rate
	input.rud = expo(clamp(rud, -1.0, 1.0)) * rate
	# ---- 輔助模式 ----
	var A := assist_on()
	input.assistStall = A and cfg.as.stall and not free3d
	input.assistCoord = A and cfg.as.coord and not free3d
	input.assistLvl = cfg.assistLvl / 100.0
	if fm and A:
		var e := fm.euler()
		# 滑跑時自動保持跑道方向與中心線（沒有主動打方向舵時）
		if cfg.as.roll and fm.on_ground and input.thr > 0.2 and abs(input.rud) < 0.15 and abs(fm.pos.x) < 20 and abs(fm.pos.z) < 75:
			var wrap := func(a: float) -> float: return atan2(sin(a), cos(a))
			var north: bool = abs(wrap.call(e.y)) < PI / 2
			var axis := 0.0 if north else PI
			if abs(wrap.call(e.y - axis)) < 0.7:
				var des: float = axis + clamp((1 if north else -1) * fm.pos.x * 0.06, -0.25, 0.25)
				input.rud = clamp(wrap.call(e.y - des) * 3, -1.0, 1.0) * input.assistLvl
		# 飛機朝自己飛來時，副翼／方向舵左右自動反向（地面目視）
		if cfg.as.reverse and int(cfg.cam) == 1 and not fm.on_ground:
			var f := Vector3(-sin(e.y), 0, -cos(e.y))
			var to_p := Vector3(World.PILOT.x - fm.pos.x, 0, World.PILOT.z - fm.pos.z).normalized()
			var d := f.dot(to_p)
			if d > 0.35: rev_on = true
			elif d < 0.15: rev_on = false
		else: rev_on = false
		if rev_on: input.ail = -input.ail; input.rud = -input.rud
	else: rev_on = false
	route_assist(A)

# ================= 主迴圈 =================
func _physics_process(dt: float) -> void:
	if hangar.is_open or paused or game.mode == null: return
	if not fm.crashed: last_vel = fm.vel; ground.follow(fm.pos)
	fm.step(dt, input)
	if not fm.crashed:
		var hn := world.hit_plane(fm.cgp, fm.q, fm.hard, fm.vel.length() * dt)
		if hn != "": fm.crash("撞到%s了" % hn)
	if fm.pos.length_squared() > 2900 * 2900 and not fm.crashed: fm.crash("飛出邊界")
	if ((game.mode == "tut" and game.lesson.get("groundOnly", false)) or (game.mode == "exam" and examiner.ground_only())) and not fm.crashed:
		var gy := Terrain.height(fm.pos.x, fm.pos.z) + fm.gear_h + 0.02          # 留給起落架伸縮的空間
		if fm.pos.y > gy and not fm.on_ground:
			fm.pos.y = gy
			if fm.vel.y > 0: fm.vel.y = 0
	if game.mode == "tut" and fm.event: tutor.event(fm, fm.event)
	if game.mode == "tut": tutor.update(dt, fm, input)
	if game.mode == "exam" and fm.event: examiner.event(fm, fm.event)
	if game.mode == "exam":
		examiner.update(dt, fm, input)
		if examiner.active and not fm.on_ground: exam_modes[input.stab] = true
	if fm.event:
		var ev: Dictionary = fm.event; fm.event = null
		if ev.type == "crash":
			explode(); Input.vibrate_handheld(120)
			if game.mode == "tut": toast("💥 墜機", ev.text, 2); crash_timer = 1.8
			elif game.mode == "exam": toast("💥 墜機", ev.text, 2); crash_timer = 0.0
			else: toast("💥 墜機", "%s　·　離你 %d m、撞擊時 %d km/h" % [ev.text, roundi(Vector2(fm.pos.x - World.PILOT.x, fm.pos.z - World.PILOT.z).length()), roundi(last_vel.length() * 3.6)], 3.8); crash_timer = 4.0
		else: toast(("🛬 " + ev.text) if ev.text == "完美降落！" else ev.text, "接地速度 %d km/h" % roundi(ev.score * 3.6), 2.5)
	if fm.crashed and crash_timer > 0:
		crash_timer -= dt
		if crash_timer <= 0:
			if game.mode == "tut": tutor.fail("墜機了（" + fm.crash_info + "）")
			else: reset_plane(false)
	_place_model()

func _process(dt: float) -> void:
	now_t += dt
	menu_tick(dt)
	upd_tick(dt)
	_fling_tick(dt)
	weather.tick(dt)
	if hangar.is_open: perf_tick(dt); return
	if paused or game.mode == null:
		synth.g = 0.0
		return
	perf_tick(dt)
	read_input(min(dt, 0.05))
	if game.mode == "exam": draw_mini(dt)
	# 舵面與螺旋槳顯示真實狀態（含伺服機延遲、自穩修正），不是搖桿位置
	mdl.update({"ail": fm.surf.ail - fm.trim.ail, "ele": fm.surf.ele - fm.trim.ele, "rud": fm.surf.rud - fm.trim.rud, "gear": fm.gear_k, "sweep": fm.sweep}, 0.0 if fm.crashed else omega(), dt)
	# 地面圓影（低畫質）與陰影跟著飛機
	var gh := Terrain.height(fm.pos.x, fm.pos.z)
	var h_above := fm.pos.y - gh
	ui.blob.visible = not fm.crashed and h_above < 60 and (cfg.qual == 0 or world.splat != null)
	if ui.blob.visible:
		ui.blob.position = Vector3(fm.pos.x, gh + 0.006, fm.pos.z)
		var sc: float = fm.spec.span * 0.45 * (1 + h_above * 0.02)
		ui.blob.scale = Vector3(sc, 1, sc * 0.7); ui.blob.rotation.y = fm.euler().y
		ui.blob_m.albedo_color.a = 0.38 * lerpf(0.35, 1.0, weather.shade()) * clamp(1 - h_above / 60, 0.0, 1.0)
	# 風向袋
	if world.sock:
		world.sock.rotation = Vector3.ZERO
		if fm.wind.length() > 0.1: world.sock.look_at(world.sock.global_position + fm.wind, Vector3.UP); world.sock.rotate_y(PI)
		world.sock.rotate_object_local(Vector3(1, 0, 0), clamp(1.45 - fm.wind.length() * 0.18, 0.05, 1.45) + sin(now_t * 1000 / 280) * 0.04)
	update_debris(dt)
	update_camera(dt)
	update_hud(dt)
	update_marker()
	draw_sticks()
	update_audio(cam.global_position.distance_to(fm.pos))

# ================= 相機 =================
func _cam_pos() -> Vector3: return mdl.get_global_transform_interpolated().origin - (Basis(fm.q) * Vector3(0, (vis_scale() - 1) * fm.gear_h, 0))

func chase_cam(c: Camera3D, st: Dictionary, dt: float, pip: bool) -> void:
	var p := _cam_pos()
	var f: Vector3 = fm.q * Vector3(0, 0, -1)
	if fm.vel.length() > 3: f = f.lerp(fm.vel.normalized(), 0.5).normalized()
	if not st.get("init", false): st.fwd = f
	st.fwd = st.fwd.lerp(f, 1 - exp(-2.5 * dt)).normalized()
	var hz := Vector3(st.fwd.x, 0, st.fwd.z)
	if hz.length_squared() < 0.01: hz = Vector3(0, 0, -1)
	hz = hz.normalized()
	var dist: float = maxf(fm.spec.span, fm.spec.length) * vis_scale() * 1.15 if pip else (2.4 + 1.4 * max(fm.spec.span, fm.spec.length * 0.8)) * vis_scale()
	var target: Vector3 = p - st.fwd * dist * 0.75 - hz * dist * 0.35
	target.y += dist * 0.28 if pip else 1.0 + fm.spec.span * 0.3
	if not st.get("init", false) or pip: st.pos = target      # 小窗：緊貼機尾，不延遲
	else: st.pos = (st.pos + fm.vel * dt * 0.8).lerp(target, 1 - exp(-6 * dt))   # 補償速度造成的落後
	var gh := Terrain.height(st.pos.x, st.pos.z) + 0.5
	if st.pos.y < gh: st.pos.y = gh
	c.global_position = st.pos
	c.look_at(p + Vector3(0, 0.25, 0), Vector3.UP)
	c.fov = 62

func ground_cam(c: Camera3D, st: Dictionary, dt: float) -> void:
	var p := _cam_pos()
	c.global_position = World.PILOT
	if not st.get("init", false): st.look = p
	st.look = st.look.lerp(p, 1 - exp(-14 * dt))
	if st.look.distance_to(World.PILOT) > 0.05: c.look_at(st.look, Vector3.UP)
	var d := World.PILOT.distance_to(p)
	c.fov = clamp(rad_to_deg(2 * atan(4.5 / d)), 10.0, 60.0)

func fpv_cam(c: Camera3D) -> void:
	var e = fm.spec.get("eye")
	var off: Vector3 = Vector3(e[0], e[1], e[2]) if e else Vector3(0, 0.09, -fm.spec.length * 0.3)
	var t := mdl.get_global_transform_interpolated()
	c.global_transform = Transform3D(t.basis.orthonormalized() * Basis(Vector3(1, 0, 0), 0.12), t.origin + t.basis.orthonormalized() * off)
	c.fov = 95

# 地面目視小窗：鏡頭永遠水平、朝操作者正前方（面向跑道），角度固定不動，只平移跟著飛機
func locked_cam(c: Camera3D, aspect: float) -> void:
	c.fov = 40
	var half := atan(tan(deg_to_rad(c.fov) / 2) * aspect)
	var d: float = (maxf(fm.spec.span, fm.spec.length) * vis_scale() / 2) / tan(half) * 1.25
	var p := _cam_pos()
	c.global_position = p + Vector3(d, 0, 0)
	c.look_at(p, Vector3.UP)

func run_cam(m: int, c: Camera3D, st: Dictionary, dt: float, aspect := 1.6) -> void:
	if fm.crashed and m != 1:
		if c.global_position.distance_to(fm.pos) > 0.1: c.look_at(fm.pos, Vector3.UP)
	elif m == 3: locked_cam(c, aspect)
	elif m == 0: chase_cam(c, st, dt, c == pip_cam)
	elif m == 1: ground_cam(c, st, dt)
	else: fpv_cam(c)
	st.init = true

func pip_active() -> bool: return int(cfg.cam) == 1 and int(cfg.pip) > 0

func update_camera(dt: float) -> void:
	var show_plane := not fm.crashed
	mdl.visible = show_plane
	run_cam(int(cfg.cam), cam, cam_st, dt)
	cam.cull_mask = L_WORLD | World.L_SPLAT | (0 if int(cfg.cam) == 2 else L_PLANE)
	if pip_active():
		var r := pip_rect()
		# 考照模式的第三人稱小窗改用機身後方追尾視角（搭配航線指示）
		run_cam((0 if game.mode == "exam" else 3) if int(cfg.pip) == 1 else 2, pip_cam, pip_st, dt, r.size.x / r.size.y)
		pip_cam.cull_mask = L_WORLD | World.L_SPLAT_PIP | L_GUIDE | (0 if int(cfg.pip) == 2 else L_PLANE)
		ui.pipL.text = "機尾視角 · 航線指示" if game.mode == "exam" and int(cfg.pip) == 1 else PIPS[int(cfg.pip)] + "視角"
	var pr := pip_rect().size
	world.splat_tick(cam, root.size.x / maxf(root.size.y, 1.0), pip_cam if pip_active() else null, pr.x / pr.y)
	if game.mode == "exam": update_guides(dt)

func bar_h() -> float: return 30.0 if K.phone else 26.0

func pip_rect() -> Rect2:
	var W := root.size.x; var H := root.size.y
	var k := 0.7 if game.mode == "exam" else 1.0          # 考照模式：小視窗縮為 70%
	var w := roundf(min(W * 0.34, 340.0, H * 0.55) * k); var h := roundf(w * 0.62)
	return Rect2(roundf((W - w) / 2), H - bar_h() - 1.0 - h, w, h)

func layout_pip() -> void:
	var on := pip_active() and game.mode != null
	ui.pip.visible = on
	pip_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if not on: return
	var r := pip_rect()
	ui.pip.position = r.position; ui.pip.size = r.size
	var s := get_viewport().get_visible_rect().size
	var k: float = get_window().size.y / s.y if s.y > 0 else 1.0
	pip_vp.size = Vector2i(int(r.size.x * k), int(r.size.y * k))

func set_cam(m: int) -> void:
	cfg.cam = m; save()
	ui.bCam.text = CAMS[m] + ("" if K.phone else " C")
	ui.bPip.visible = m == 1
	ui.bPip.text = "小窗 V"
	_layout.call_deferred()
	cam_st.init = false; pip_st.init = false
	layout_pip()

# ================= 考照航線指示（只畫在小窗）=================
const FADE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform vec4 c : source_color;
uniform float op = 0.75;
varying float d;
void vertex() { d = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z; }
void fragment() { ALBEDO = c.rgb; ALPHA = op * smoothstep(12.0, 32.0, d) * (1.0 - smoothstep(350.0, 600.0, d)); }
"""

func _catmull(pts: Array, closed: bool, per: int) -> PackedVector3Array:
	# 向心 Catmull-Rom（和 three.js CatmullRomCurve3 'centripetal' 相同）
	var out := PackedVector3Array()
	var n := pts.size()
	var seg := n if closed else n - 1
	for i in seg:
		var p0: Vector3 = pts[posmod(i - 1, n)] if closed or i > 0 else pts[0] * 2 - pts[1]
		var p1: Vector3 = pts[i]; var p2: Vector3 = pts[(i + 1) % n]
		var p3: Vector3 = pts[(i + 2) % n] if closed or i + 2 < n else p2 * 2 - p1
		var dt0 := pow(p0.distance_squared_to(p1), 0.25); var dt1 := pow(p1.distance_squared_to(p2), 0.25); var dt2 := pow(p2.distance_squared_to(p3), 0.25)
		if dt1 < 1e-4: dt1 = 1.0
		if dt0 < 1e-4: dt0 = dt1
		if dt2 < 1e-4: dt2 = dt1
		var t1 := (p1 - p0) / dt0 - (p2 - p0) / (dt0 + dt1) + (p2 - p1) / dt1
		var t2 := (p2 - p1) / dt1 - (p3 - p1) / (dt1 + dt2) + (p3 - p2) / dt2
		t1 *= dt1; t2 *= dt1
		var c0 := p1; var c1 := t1; var c2 := -3 * p1 + 3 * p2 - 2 * t1 - t2; var c3 := 2 * p1 - 2 * p2 + t1 + t2
		for k in per:
			var t := float(k) / per
			out.append(c0 + c1 * t + c2 * t * t + c3 * t * t * t)
	if not closed: out.append(pts[n - 1])
	return out

func _path_group(pts2: Array, closed: bool) -> Node3D:
	var grp := Node3D.new()
	var ALT: float = guides.ALT
	var pts := pts2.map(func(p): return Vector3(p[0], ALT, p[1]))
	var dense := _catmull(pts, closed, 40)
	# 依弧長重新取樣
	var cum := [0.0]
	for i in range(1, dense.size()): cum.append(cum[i - 1] + dense[i].distance_to(dense[i - 1]))
	var total: float = cum[-1] + (dense[0].distance_to(dense[-1]) if closed else 0.0)
	var sample := func(s: float) -> Vector3:
		s = fposmod(s, total) if closed else clamp(s, 0.0, total)
		var lo := cum.bsearch(s) - 1
		lo = clamp(lo, 0, dense.size() - 1)
		var a := dense[lo]; var b := dense[(lo + 1) % dense.size()]
		var segl: float = (cum[lo + 1] if lo + 1 < cum.size() else total) - cum[lo]
		return a.lerp(b, (s - cum[lo]) / segl if segl > 0 else 0.0)
	# 管子
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var N := 400; var R := 0.7; var S := 8
	var rings := []
	for i in N + 1:
		var s := total * i / N
		var p: Vector3 = sample.call(s); var tg: Vector3 = (sample.call(s + 0.5) - sample.call(s - 0.5)).normalized()
		var nx := tg.cross(Vector3.UP).normalized(); var ny := nx.cross(tg)
		var ring := []
		for k in S:
			var a := TAU * k / S
			ring.append(p + (nx * cos(a) + ny * sin(a)) * R)
		rings.append(ring)
	for i in N:
		for k in S:
			var a: Vector3 = rings[i][k]; var b: Vector3 = rings[i][(k + 1) % S]; var c: Vector3 = rings[i + 1][k]; var d: Vector3 = rings[i + 1][(k + 1) % S]
			st.add_vertex(a); st.add_vertex(c); st.add_vertex(b); st.add_vertex(b); st.add_vertex(c); st.add_vertex(d)
	var tube := MeshInstance3D.new(); tube.mesh = st.commit(); tube.material_override = guides.tubeM; tube.layers = L_GUIDE
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; grp.add_child(tube)
	# 箭頭
	var n := int(total / 18)
	var cone := CylinderMesh.new(); cone.top_radius = 0.0; cone.bottom_radius = 1.6; cone.height = 3.4; cone.radial_segments = 3; cone.rings = 1
	for i in n:
		var s := total * i / n
		var p: Vector3 = sample.call(s); var d: Vector3 = (sample.call(s + 0.5) - sample.call(s - 0.5)).normalized()
		var a := MeshInstance3D.new(); a.mesh = cone; a.material_override = guides.arrowM; a.layers = L_GUIDE
		a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grp.add_child(a); a.position = p
		a.basis = Basis.looking_at(d, Vector3.UP) * Basis(Vector3(1, 0, 0), -PI / 2)
	grp.visible = false; guides.G.add_child(grp)
	# 航線取樣點（給航線轉彎輔助用）
	var pp := PackedVector2Array()
	for i in 600:
		var v: Vector3 = sample.call(total * i / 600.0)
		pp.append(Vector2(v.x, v.z))
	grp.set_meta("pts", pp); grp.set_meta("len", total)
	return grp

func _build_guides() -> void:
	guides.ALT = 30.0
	var G := Node3D.new(); add_child(G); guides.G = G
	var mk := func(color: Color, op: float) -> ShaderMaterial:
		var m := ShaderMaterial.new(); var s := Shader.new(); s.code = FADE_SHADER; m.shader = s
		m.set_shader_parameter("c", color); m.set_shader_parameter("op", op); return m
	guides.tubeM = mk.call(Color("3ff0ff"), 0.75); guides.arrowM = mk.call(Color(1, 1, 1), 0.9)
	# 左航線矩形（圓角）：第五邊→第一邊往北、第二邊往西、第三邊往南、第四邊往東
	var rc := 30.0; var X: float = Exam.PAT.xFar; var N: float = Exam.PAT.zN; var Sz: float = Exam.PAT.zS
	guides.pattern = _path_group([[0, Sz - rc], [0, 0], [0, N + rc], [-rc * 0.3, N + rc * 0.3], [-rc, N], [X + rc, N], [X + rc * 0.3, N + rc * 0.3], [X, N + rc], [X, Sz - rc], [X + rc * 0.3, Sz - rc * 0.3], [X + rc, Sz], [-rc, Sz], [-rc * 0.3, Sz - rc * 0.3]], true)
	# 水平 8 字：從 P5 往西進入，先左轉南圈再右轉北圈
	var e8 := []
	var C8: Dictionary = Exam.C8
	for i in 24:
		var a := i / 24.0 * TAU; e8.append([C8.x - C8.r * sin(a), C8.z + C8.r - C8.r * cos(a)])
	for i in 24:
		var a := i / 24.0 * TAU; e8.append([C8.x - C8.r * sin(a), C8.z - C8.r + C8.r * cos(a)])
	guides.eight = _path_group(e8, true)
	# 下一個目標點：黃色光圈
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 4.55; tm.outer_radius = 5.45; tm.rings = 40; tm.ring_segments = 8
	ring.mesh = tm; ring.layers = L_GUIDE; ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color(1, 0.835, 0.31, 0.9); rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; rm.disable_fog = true; rm.no_depth_test = false
	ring.material_override = rm; G.add_child(ring); guides.ring = ring; ring.visible = false

func guide_target():
	if not examiner.active: return null
	var it: Dictionary = ITEMS[examiner.item]
	var p: int = examiner.phase; var X: float = Exam.PAT.xFar; var N: float = Exam.PAT.zN; var Sz: float = Exam.PAT.zS; var A: float = guides.ALT
	var T := {
		"takeoff": [null, [0, A, N], [X, A, N], [X, A, 0]],
		"pattern": [[X, A, Sz], [0, A, Sz], [0, A, 0], [0, A, N], [X, A, N], [X, A, -40]],
		"eight": [[Exam.C8.x, A, Exam.C8.z], [Exam.C8.x, A, Exam.C8.z], [Exam.C8.x, A, Exam.C8.z]],
		"landing": [[X, A, -40], [0, A, Sz], [0, 2, 45]],
		"emergency": [[0, A, N], null, null, [0, 2, 45]],
	}
	if not T.has(it.id): return null
	var L: Array = T[it.id]
	return L[p] if p < L.size() else null

func update_guides(dt: float) -> void:
	guide_t += dt
	# 練習模式不指定高度：航線跟著飛機目前高度顯示
	var gy: float = max(5.0, fm.pos.y) - guides.ALT if Exam.is_practice() else 0.0
	guides.G.position.y += (gy - guides.G.position.y) * min(1.0, dt * 2)
	var id = ITEMS[examiner.item].id if examiner.active else null
	guides.pattern.visible = id in ["takeoff", "pattern", "landing", "emergency"]
	guides.eight.visible = id == "eight"
	var t = guide_target()
	guides.ring.visible = t != null
	if t:
		var rp := Vector3(t[0], t[1] - guides.G.position.y if t[1] < 5 else t[1], t[2])
		guides.ring.position = rp
		var d := Vector3(t[0], t[1], t[2]) - fm.pos; d.y = 0
		var gp: Vector3 = guides.ring.global_position
		if d.length_squared() > 1: guides.ring.look_at(gp + d, Vector3.UP); guides.ring.rotate_object_local(Vector3(1, 0, 0), PI / 2)
		guides.ring.scale = Vector3.ONE * (1 + 0.12 * sin(guide_t * 5))

# ---------- 輔助：航線轉彎輔助（五邊／8 字）----------
func route_assist(A: bool) -> void:
	RA.active = false; RA.corner = false
	if not A or not cfg.as.route or game.mode != "exam" or not examiner.active or fm == null or fm.on_ground or fm.crashed:
		RA.altHold = null; RA.bi = null; return
	var it: Dictionary = ITEMS[examiner.item]
	var p: int = examiner.phase
	var ok: bool = {"takeoff": p >= 1, "pattern": true, "eight": true, "landing": p <= 1, "emergency": p <= 1}.get(it.id, false)
	if not ok: RA.altHold = null; return
	var grp: Node3D = guides.eight if it.id == "eight" else guides.pattern
	var descending: bool = (it.id == "landing" and p >= 1) or (it.id == "emergency" and p >= 2)
	Assist.route(fm, input, grp.get_meta("pts"), grp.get_meta("len"), {"eight": it.id == "eight", "descending": descending}, RA)

# ================= 介面 =================
func _build_ui() -> void:
	var cl := CanvasLayer.new(); add_child(cl)
	root = Control.new(); K.full(root); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.theme = K.theme(); cl.add_child(root)
	# 地面圓影
	ui.blob = MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(2, 2); ui.blob.mesh = pm
	var g := Gradient.new(); g.set_color(0, Color(0, 0, 0, 1)); g.set_color(1, Color(0, 0, 0, 0)); g.set_offset(0, 0.95)
	var gt := GradientTexture2D.new(); gt.gradient = g; gt.fill = GradientTexture2D.FILL_RADIAL; gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1, 0.5)
	ui.blob_m = StandardMaterial3D.new(); ui.blob_m.albedo_texture = gt; ui.blob_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ui.blob_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; ui.blob_m.albedo_color = Color(0, 0, 0, 0.35); ui.blob.material_override = ui.blob_m
	ui.blob.visible = false; add_child(ui.blob)
	_build_fly()
	_build_screens()
	hangar = Hangar.new(); root.add_child(hangar); hangar.build(self)
	weather.add_rain(self, 0, 4 if desktop else 3); weather.add_rain(pip_vp, 1, 2); weather.add_rain(hangar.vp, 1, 3)
	_build_menu()
	_build_tune()
	_build_dlg()
	_build_upd()

# 下方數據列的一項：小字名稱、大數字、小字單位
func _stat(parent: Node, small: String, unit: String) -> Label:
	var h := K.hbox(parent, 4); var c := Color(0.80, 0.84, 0.87); var fs := 13 if K.phone else 11
	var a := K.lbl(h, small, fs, false, c); var b := K.num(h, "0", 21 if K.phone else 18); var u := K.lbl(h, unit, fs, false, c)
	b.custom_minimum_size.x = 26; b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for l in [a, b, u]: l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return b

# 左上角：竹田現在的時間、天氣與風
func _wx_strip() -> void:
	if not ui.has("wx"): return
	ui.wx.visible = game.mode == "free"
	if not ui.wx.visible: return
	ui.wxC.text = weather.clock_text(); ui.wxN.text = weather.name_text(); ui.wxW.text = weather.wind_text(); ui.wxA.queue_redraw()
	ui.wx.reset_size()

func _build_fly() -> void:
	var fly := Control.new(); K.full(fly); fly.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(fly); ui.fly = fly
	# 小窗
	pip_vp = SubViewport.new(); pip_vp.world_3d = get_viewport().world_3d; pip_vp.msaa_3d = Viewport.MSAA_2X; pip_vp.anisotropic_filtering_level = Viewport.ANISOTROPY_8X
	pip_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED; add_child(pip_vp)
	pip_cam = Camera3D.new(); pip_cam.near = 0.05; pip_cam.far = 9000; pip_cam.fov = 62; pip_vp.add_child(pip_cam)
	pip_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var pip := Control.new(); pip.mouse_filter = Control.MOUSE_FILTER_IGNORE; fly.add_child(pip); ui.pip = pip
	var tr := TextureRect.new(); tr.texture = pip_vp.get_texture(); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_SCALE
	K.full(tr); tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; pip.add_child(tr)
	var fr := Panel.new(); fr.add_theme_stylebox_override("panel", K.sbox(Color(0, 0, 0, 0), 0, Color(1, 1, 1), 2)); K.full(fr); fr.mouse_filter = Control.MOUSE_FILTER_IGNORE; pip.add_child(fr)
	ui.pipL = K.shadow(K.lbl(pip, "", 11, true), 0.9); ui.pipL.position = Vector2(8, 4); ui.pipL.modulate.a = 0.9
	# 方向標記
	var mark := Control.new(); mark.mouse_filter = Control.MOUSE_FILTER_IGNORE; mark.draw.connect(_draw_mark.bind(mark)); fly.add_child(mark); ui.mark = mark
	ui.markL = K.shadow(K.lbl(mark, "", 12, false, Color("ffe082")), 0.9); ui.markL.position = Vector2(36, -52)
	# 搖桿
	for k in ["L", "R"]:
		var base := Control.new(); base.mouse_filter = Control.MOUSE_FILTER_IGNORE; fly.add_child(base)
		base.draw.connect(_draw_base.bind(base, k)); sticks[k].el = base
		var l := K.lbl(base, "", 11); l.modulate.a = 0.65; l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; sticks[k].lbl = l
	# 按鈕式操作
	for side in ["L", "R"]:
		var pad := Control.new(); pad.mouse_filter = Control.MOUSE_FILTER_IGNORE; fly.add_child(pad); ui["pad" + side] = pad
		for d in ["up", "left", "right", "down"]:
			var cd := K.card(pad, K.sbox(Color(0.04, 0.063, 0.094, 0.45), 14, Color(1, 1, 1, 0.35), 2))
			var l := K.lbl(cd[1], "", 15, true); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.size_flags_vertical = Control.SIZE_EXPAND_FILL
			cd[0].set_meta("hold", _bpad_hold.bind(side, d, cd[0])); K.taps.append(cd[0]); cd[0].set_meta("dir", d)
			pad.set_meta(d, cd[0])
		var tv := K.shadow(K.lbl(pad, "", 14, true, Color("ffe082")), 0.9); tv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; tv.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pad.set_meta("thrv", tv)
	# 上方：數據與按鈕
	var bar := ColorRect.new(); bar.color = Color(0.047, 0.063, 0.086, 0.86); bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; fly.add_child(bar); ui.bar = bar
	var tele := K.hbox(bar, 34 if K.phone else 30); K.full(tele); tele.alignment = BoxContainer.ALIGNMENT_CENTER; ui.tele = tele
	ui.tSpd = _stat(tele, "空速", "km/h"); ui.tAlt = _stat(tele, "高度", "m"); ui.tThr = _stat(tele, "油門", "%"); ui.tDst = _stat(tele, "距離", "m")
	var wx := K.card(fly, K.sbox(K.GLASS, 0, Color(0, 0, 0, 0), 0, Vector4(0, 12, 0, 12))); ui.wx = wx[0]
	var wh := K.hbox(wx[1], 7); var ws := 14 if K.phone else 11
	ui.wxC = K.num(wh, "", ws + 4); ui.wxN = K.lbl(wh, "", ws, true); ui.wxA = Control.new(); ui.wxA.custom_minimum_size = Vector2(ws + 3, ws + 3); ui.wxA.size_flags_vertical = Control.SIZE_SHRINK_CENTER; ui.wxA.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.wxA.draw.connect(func(): Hangar.draw_arrow(ui.wxA, weather.wind_now().dir)); wh.add_child(ui.wxA); ui.wxW = K.lbl(wh, "", ws)
	for l in [ui.wxC, ui.wxN, ui.wxW]: l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 電腦版沒有搖桿：教學提示改用按鍵
	ui.keyhint = K.hbox(fly, 6); ui.keyhint.visible = false; ui.keyhint.alignment = BoxContainer.ALIGNMENT_CENTER
	var bt := K.hbox(fly, 6); ui.btns = bt
	bt.minimum_size_changed.connect(func(): _place_btns.call_deferred())
	ui.bCam = K.btn(bt, "視角", func(): set_cam((int(cfg.cam) + 1) % 3); build_menu())
	ui.bPip = K.btn(bt, "小窗", func(): cfg.pip = (int(cfg.pip) + 1) % 3; set_cam(int(cfg.cam)); build_menu())
	ui.bMode = K.btn(bt, "自穩", _on_mode_btn)
	ui.bAssist = K.btn(bt, "輔助", _on_assist_btn)
	ui.bAir = K.btn(bt, "空中" if K.phone else "空中 F", func(): reset_plane(true))
	ui.bReset = K.btn(bt, "重置", _on_reset)
	ui.bTune = K.btn(bt, "微調", open_tune); ui.bTune.visible = false
	ui.bMenu = K.btn(bt, "選單" if K.phone else "選單 Esc", open_menu)
	ui.fps = K.shadow(K.lbl(fly, "", 12, true, Color("9be7b8")), 1.0); ui.fps.visible = false
	# 失速、提示
	ui.warn = K.shadow(K.lbl(fly, "失速！", 20, true, Color("ff5252")), 1.0); ui.warn.modulate.a = 0.0; ui.warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tst := K.vbox(fly, 6); ui.toast = tst; tst.modulate.a = 0.0
	ui.toastT = K.shadow(K.lbl(tst, "", 34, true), 0.6); ui.toastT.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.toastP = K.shadow(K.lbl(tst, "", 15), 1.0); ui.toastP.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; ui.toastP.modulate.a = 0.9
	# 教學／考照指示
	var tut := K.card(fly, K.sbox(Color(0.04, 0.08, 0.12, 0.72), 14, Color(0.3, 0.85, 0.54, 0.45), 1, Vector4(8, 14, 8, 14)))
	ui.tut = tut[0]; ui.tut.visible = false
	var tv2 := K.vbox(tut[1], 2)
	var hd := K.hbox(tv2, 0)
	ui.tutL = K.lbl(hd, "", 12); ui.tutL.modulate.a = 0.75; ui.tutL.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ui.tutN = K.lbl(hd, "", 12); ui.tutN.modulate.a = 0.75
	ui.tutT = K.wrap(K.lbl(tv2, "", 17, true)); ui.tutT.add_theme_constant_override("line_spacing", 2)
	ui.tutH = K.wrap(K.lbl(tv2, "", 13, false, Color("ffd54f"))); ui.tutH.custom_minimum_size.y = 16
	# 小地圖
	var mini := Control.new(); mini.mouse_filter = Control.MOUSE_FILTER_IGNORE; mini.draw.connect(_draw_mini.bind(mini)); mini.visible = false; fly.add_child(mini); ui.mini = mini

# 上方按鈕列放不下時縮小字級與內距（手機橫放寬度有限）
func _fit_btns(W: float) -> void:
	var tw: float = ui.wx.get_combined_minimum_size().x if ui.wx.visible else 0.0
	for st in ([[16, 12, 3], [15, 10, 3]] if K.phone else []) + ([[14, 8, 4], [13, 7, 3], [12, 5, 3]] if K.phone else [[12, 9, 3], [11, 7, 3], [11, 5, 2], [10, 4, 2]]):
		ui.btns.add_theme_constant_override("separation", st[2])
		for b in ui.btns.get_children():
			b.add_theme_font_size_override("font_size", st[0])
			for n in ["normal", "hover", "pressed", "hover_pressed"]:
				var sb: StyleBoxFlat = b.get_theme_stylebox(n); sb.content_margin_left = st[1]; sb.content_margin_right = st[1]
			b.custom_minimum_size = Vector2(50 if K.phone else 30, 44 if K.phone else 28)
		if tw + ui.btns.get_combined_minimum_size().x + 30 + safe.x + safe.y <= W: return

func _place_btns() -> void:
	var bs: Vector2 = ui.btns.get_combined_minimum_size(); K.place(ui.btns, Vector2(1, 0), Vector2(-10 - safe.y - bs.x, 8), bs)

func _bpad_hold(on: bool, side: String, d: String, c: Control) -> void:
	BTN[side][d] = 1 if on else 0
	c.get_theme_stylebox("panel").bg_color = Color(1, 0.48, 0.1, 0.75) if on else Color(0.04, 0.063, 0.094, 0.45)
	c.get_theme_stylebox("panel").border_color = Color("ffb27a") if on else Color(1, 1, 1, 0.35)

func _calc_safe() -> void:
	safe = Vector2.ZERO
	if desktop: return
	var t := OS.get_environment("RCGD_INSET")
	if t != "": safe = Vector2(float(t), 0); return
	if not OS.has_feature("mobile"): return
	var win := DisplayServer.window_get_size(); var r := DisplayServer.get_display_safe_area(); var o := DisplayServer.window_get_position()
	if win.x <= 0 or r.size.x <= 0: return
	var k := root.size.x / win.x
	safe = Vector2(clampf((r.position.x - o.x) * k, 0.0, 60.0), clampf((o.x + win.x - r.end.x) * k, 0.0, 60.0))

func _layout() -> void:
	var W := root.size.x; var H := root.size.y
	if W <= 0: return
	_calc_safe()
	if K.phone:          # 手機上方只留飛行中常用的，其餘在 ☰ 裡
		for b in [ui.bPip, ui.bAssist, ui.bTune]: b.visible = false
	_wx_strip()
	_fit_btns(W)
	ui.bar.position = Vector2(0, H - bar_h()); ui.bar.size = Vector2(W, bar_h())
	K.place(ui.wx, Vector2.ZERO, Vector2(10 + safe.x, 8), Vector2(0, 36 if K.phone else 28))
	_place_btns()
	K.place(ui.warn, Vector2(0.5, 0), Vector2(-150, 64), Vector2(300, 30))
	K.place(ui.toast, Vector2(0.5, 0), Vector2(-300, H * 0.46 - 40), Vector2(600, 80))
	var tw: float = min(520.0, W * 0.54)
	ui.tutT.custom_minimum_size.x = tw - 28; ui.tutH.custom_minimum_size.x = tw - 28
	if ui.mini.visible: tw = minf(tw, W - safe.x - safe.y - 190 - 30); ui.tutT.custom_minimum_size.x = tw - 28; ui.tutH.custom_minimum_size.x = tw - 28
	ui.tut.position = Vector2(10 + safe.x if ui.mini.visible else (W - tw) / 2, 44 if desktop else 60); ui.tut.size = Vector2(tw, 0); ui.tut.custom_minimum_size.x = tw
	K.place(ui.mini, Vector2(1, 0), Vector2(-10 - safe.y - 190, 44 if desktop else 60), Vector2(190, 104))
	K.place(ui.fps, Vector2(0, 0), Vector2(14 + safe.x, 40 if desktop else 48), Vector2(180, 18))
	_layout_fly()
	layout_pip()
	var pr := pip_rect(); ui.keyhint.alignment = BoxContainer.ALIGNMENT_END if pip_active() else BoxContainer.ALIGNMENT_CENTER
	K.place(ui.keyhint, Vector2.ZERO, Vector2(pr.position.x - 410 if pip_active() else W / 2 - 200, H - bar_h() - 44), Vector2(400, 36))
	_layout_screens()

func _layout_fly() -> void:
	var W := root.size.x; var H := root.size.y
	# 搖桿
	var k0: float = cfg.stickSz / 100.0; var op: float = cfg.stickA / 100.0
	var sz: float = clamp(min(H * 0.38, W * 0.22), 110.0, 190.0) * k0
	for k in ["L", "R"]:
		var b: Control = sticks[k].el; sticks[k].size = sz
		b.size = Vector2(sz, sz); b.modulate.a = op
		b.position = Vector2(max(26.0, W * 0.06, safe.x + 14) if k == "L" else W - max(26.0, W * 0.06, safe.y + 14) - sz, H - bar_h() - 22.0 - sz)
		sticks[k].lbl.position = Vector2(0, sz + 3); sticks[k].lbl.size = Vector2(sz, 16)
	var lb := ["油門 / 方向", "升降 / 副翼"] if int(cfg.mode) == 2 else ["升降 / 方向", "油門 / 副翼"]
	sticks.L.lbl.text = lb[0]; sticks.R.lbl.text = lb[1]
	# 按鈕式
	var c: float = min(74.0, H * 0.16) * k0
	for side in ["L", "R"]:
		var pad: Control = ui["pad" + side]
		var w := c * 3 + 12
		pad.size = Vector2(w, w); pad.modulate.a = op
		pad.position = Vector2(max(22.0, W * 0.04, safe.x + 10) if side == "L" else W - max(22.0, W * 0.04, safe.y + 10) - w, H - bar_h() - 8.0 - w)
		var at := {"up": Vector2(1, 0), "left": Vector2(0, 1), "right": Vector2(2, 1), "down": Vector2(1, 2)}
		for d in at:
			var b: Control = pad.get_meta(d); b.position = at[d] * (c + 6); b.size = Vector2(c, c); b.custom_minimum_size = Vector2(c, c)
		var tv: Label = pad.get_meta("thrv"); tv.position = Vector2(c + 6, c + 6); tv.size = Vector2(c, c)

# ---------- 搖桿畫面 ----------
func _draw_base(b: Control, k: String) -> void:
	var s: float = sticks[k].size
	var hl: bool = sticks[k].get("hl", []).size() > 0
	b.draw_circle(Vector2(s / 2, s / 2), s * 0.46, Color(0.047, 0.063, 0.086, 0.42), true, -1.0, true)
	if hl: b.draw_arc(Vector2(s / 2, s / 2), s * 0.46, 0, TAU, 64, Color("ffd54f"), 3.0, true)
	b.draw_line(Vector2(s / 2, s * 0.12), Vector2(s / 2, s * 0.88), Color(1, 1, 1, 0.35), 1)
	b.draw_line(Vector2(s * 0.12, s / 2), Vector2(s * 0.88, s / 2), Color(1, 1, 1, 0.35), 1)
	var a: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(now_t * TAU))
	for h in sticks[k].get("hl", []):
		var D: Array = {"up": [0, -1, 0.0], "down": [0, 1, PI], "left": [-1, 0, -PI / 2], "right": [1, 0, PI / 2]}[h]
		var c := Vector2(s * (0.5 + D[0] * 0.34), s * (0.5 + D[1] * 0.34))
		var tf := Transform2D(D[2], c)
		b.draw_colored_polygon(PackedVector2Array([tf * Vector2(0, -11), tf * Vector2(14, 11), tf * Vector2(-14, 11)]), Color(1, 0.835, 0.31, a))
	var kx: float = kbView[k][0] if kbView[k][0] != 0.0 else sticks[k].x
	var ky: float = kbView[k][1] if kbView[k][1] != 0.0 else sticks[k].y
	var kc := Vector2(s * (0.5 + kx * 0.42), s * (0.5 - ky * 0.42))
	b.draw_circle(kc, 21, Color.WHITE, true, -1.0, true)

func draw_sticks() -> void:
	for k in ["L", "R"]: sticks[k].el.queue_redraw()
	if cfg.ctrl == "buttons":
		for side in ["L", "R"]:
			var tv: Label = ui["pad" + side].get_meta("thrv")
			tv.visible = stick_of("thr") == side
			tv.text = "%d%%" % roundi((sticks[side].y + 1) * 50)

func btn_label(side: String, d: String) -> String:
	var f: String
	if d == "up" or d == "down": f = "thr" if stick_of("thr") == side else "ele"
	else: f = "rud" if stick_of("rud") == side else "ail"
	return {"thr": {"up": "▲\n油門＋", "down": "▼\n油門－"}, "ele": {"up": "▲ 推\n低頭", "down": "▼ 拉\n抬頭"},
		"rud": {"left": "◀\n方向", "right": "▶\n方向"}, "ail": {"left": "◀\n副翼", "right": "▶\n副翼"}}[f][d]

func build_buttons() -> void:
	for side in ["L", "R"]:
		for d in ["up", "down", "left", "right"]:
			var c: Control = ui["pad" + side].get_meta(d)
			var l: Label = c.get_child(0).get_child(0)
			l.text = btn_label(side, d)
	apply_ctrl_mode()

# 電腦版用鍵盤或遙控器，畫面上不放搖桿（設定裡可以打開，用滑鼠拖）
func pads_on() -> bool: return not desktop or cfg.padScreen

func apply_ctrl_mode() -> void:
	var b: bool = cfg.ctrl == "buttons"
	for k in ["L", "R"]: sticks[k].el.visible = not b and pads_on(); ui["pad" + k].visible = b and pads_on()

# 教學提示：亮起搖桿／按鈕並畫箭頭
func set_hl(list) -> void:
	for k in ["L", "R"]: sticks[k].hl = []
	for side in ["L", "R"]:
		for d in ["up", "down", "left", "right"]: ui["pad" + side].get_meta(d).set_meta("hl", false)
	K.clear(ui.keyhint); ui.keyhint.visible = false
	if list == null: return
	if not pads_on():
		for it in list:
			var kk: String = {"thr": {"up": "W", "down": "S"}, "rud": {"left": "A", "right": "D"}, "ail": {"left": "←", "right": "→"}, "ele": {"up": "↑", "down": "↓"}}[it[0]].get(it[1], "")
			if kk == "": continue
			var kc := K.card(ui.keyhint, K.sbox(Color("ffd54f"), 2, Color(0, 0, 0, 0), 0, Vector4(0, 11, 0, 11))); kc[0].custom_minimum_size = Vector2(36, 32)
			var kl := K.lbl(kc[1], kk + "　" + FN[it[0]], 14, true, K.INK); kl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; kl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ui.keyhint.visible = ui.keyhint.get_child_count() > 0
		return
	for it in list:
		if cfg.ctrl == "buttons": ui["pad" + stick_of(it[0])].get_meta(it[1]).set_meta("hl", true)
		else: sticks[stick_of(it[0])].hl.append(it[1])

func _hl_pulse() -> void:
	var a: float = 0.35 + 0.65 * (0.5 + 0.5 * sin(now_t * TAU))
	for side in ["L", "R"]:
		for d in ["up", "down", "left", "right"]:
			var c: Control = ui["pad" + side].get_meta(d)
			if BTN[side][d]: continue
			var sb: StyleBoxFlat = c.get_theme_stylebox("panel")
			if c.get_meta("hl", false): sb.border_color = Color(1, 0.835, 0.31, a); sb.shadow_color = Color(1, 0.835, 0.31, 0.7 * a); sb.shadow_size = 8
			else: sb.border_color = Color(1, 1, 1, 0.35); sb.shadow_size = 0

# ---------- 方向標記 ----------
var _mark := {"show": false, "ang": 0.0}
func update_marker() -> void:
	var show: bool = assist_on() and cfg.as.marker and int(cfg.cam) != 2 and not fm.crashed and not paused
	var p := _cam_pos()
	if not show or cam.is_position_behind(p): ui.mark.visible = false; _mark.show = false
	else:
		var s := cam.unproject_position(p)
		var vs := get_viewport().get_visible_rect().size
		s *= root.size / vs
		var s2 := cam.unproject_position(p + fm.q * Vector3(0, 0, -3 * vis_scale())) * root.size / vs
		_mark.ang = atan2(s2.y - s.y, s2.x - s.x)
		ui.mark.visible = true; ui.mark.position = s
		var alt := fm.pos.y - Terrain.height(fm.pos.x, fm.pos.z) - fm.gear_h
		ui.markL.text = "%d m" % roundi(max(0.0, alt)) + (" · ↔反向" if rev_on else "") + (" · 自動轉彎" if RA.active and RA.corner else "")
		ui.mark.queue_redraw()
	ui.bAssist.text = "轉彎中" if RA.active and RA.corner else "輔助"
	_hl_pulse()

func _draw_mark(c: Control) -> void:
	c.draw_arc(Vector2.ZERO, 29, 0, TAU, 48, Color(1, 0.835, 0.31, 0.85), 2, true)
	var tf := Transform2D(_mark.ang, Vector2.ZERO)
	c.draw_colored_polygon(PackedVector2Array([tf * Vector2(36, 0), tf * Vector2(20, -9), tf * Vector2(20, 9)]), Color("ffd54f"))

# ---------- HUD ----------
func toast(t: String, p := "", sec := 2.5) -> void:
	ui.toastT.text = t; ui.toastP.text = p; ui.toast.modulate.a = 1.0; toast_timer = sec

var hud_t := 0.0
func update_hud(dt: float) -> void:
	hud_t += dt
	if hud_t > 0.1:
		hud_t = 0.0
		ui.tSpd.text = str(roundi(fm.airspeed * 3.6))
		ui.tAlt.text = str(roundi(max(0.0, fm.pos.y - Terrain.height(fm.pos.x, fm.pos.z) - fm.gear_h)))
		ui.tThr.text = str(roundi(input.thr * 100))
		ui.fps.visible = cfg.showFps
		if cfg.showFps: ui.fps.text = "%d fps · %d%% · %d 萬" % [Engine.get_frames_per_second(), roundi(get_viewport().scaling_3d_scale * 100), roundi((world.splat.n if world.splat else 0) / 10000.0)]
		ui.tDst.text = str(roundi(Vector2(fm.pos.x - World.PILOT.x, fm.pos.z - World.PILOT.z).length()))
	var wt := 1.0 if fm.stalled and not fm.on_ground and not fm.crashed else 0.0
	ui.warn.modulate.a = move_toward(ui.warn.modulate.a, wt, dt / 0.2)
	if toast_timer > 0:
		toast_timer -= dt
	ui.toast.modulate.a = move_toward(ui.toast.modulate.a, 1.0 if toast_timer > 0 else 0.0, dt / 0.3)

func update_audio(dist: float) -> void:
	var thr: float = 0.0 if fm.crashed else input.thr
	var glider: bool = fm.spec.get("glider", false)
	synth.f = (60.0 if glider else 40.0) + omega() * (0.5 if glider else 0.42) + fm.airspeed   # 音高跟著實際轉速，俯衝會變高
	synth.fc = 500 + thr * 2500
	var att: float = clamp(30 / max(dist, 1.0), 0.08, 1.0) if int(cfg.cam) == 1 else 1.0
	synth.g = (0.015 + thr * 0.13) * (cfg.vol / 100.0) * att * (1.0 if thr > 0.02 else 0.3) * 2.2

# ================= 主畫面、教學列表、考照列表 =================
func _screen_bg(parent: Control) -> Control:
	var s := Control.new(); K.full(s); s.mouse_filter = Control.MOUSE_FILTER_IGNORE; parent.add_child(s)
	var g := ColorRect.new(); g.color = K.INK; g.mouse_filter = Control.MOUSE_FILTER_IGNORE; K.full(g); s.add_child(g)
	return s

func _card_col(parent: Control) -> Array:
	var sc := K.scroll(parent); K.full(sc)
	var m := K.margin(sc, 16, 0, 18, 0); m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cc := CenterContainer.new(); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE; cc.size_flags_horizontal = Control.SIZE_EXPAND_FILL; m.add_child(cc)
	cc.use_top_left = false
	var v := K.vbox(cc, 0)
	return [sc, v]

func _mode_card(parent: Node, c0: String, c1: String, ic: String, title: String, desc: String, badge: String, cb: Callable, minh := 150.0) -> Dictionary:
	var cd := K.card(parent, K.sbox(Color(c0), 0), Vector4(18, 16, 16, 16))
	cd[0].custom_minimum_size.y = minh
	var v := K.vbox(cd[1], 0)
	if ic != "": K.lbl(v, ic, 34)
	var tl := K.lbl(v, title, 21, true); tl.custom_minimum_size.y = 32
	var d := K.wrap(K.lbl(v, desc, 13)); d.modulate.a = 0.85; d.add_theme_constant_override("line_spacing", 3)
	var bd = null
	if badge != "":
		var b := K.card(cd[0], K.sbox(Color(1, 1, 1, 0.2), 10, Color(0, 0, 0, 0), 0, Vector4(3, 8, 3, 8)))
		b[0].size_flags_horizontal = Control.SIZE_SHRINK_END; b[0].size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		bd = K.lbl(b[1], badge, 11, true)
		var off := K.margin(null, 12, 12, 0, 0); cd[0].remove_child(b[0]); off.add_child(b[0]); cd[0].add_child(off)
		off.size_flags_horizontal = Control.SIZE_SHRINK_END; off.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	K.tap(cd[0], cb)
	return {"root": cd[0], "desc": d, "badge": bd, "title": tl}

func _back(parent: Node, cb: Callable) -> void:
	var b := K.lbl(parent, "‹ 返回", 17 if K.phone else 15); b.modulate.a = 0.85; b.custom_minimum_size = Vector2(84, 40) if K.phone else Vector2(0, 30); b.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	K.tap(b, cb)

func _h1(parent: Node, t: String, size := 30) -> Label:
	var l := K.lbl(parent, t, size, true); l.custom_minimum_size.y = size * 1.25; return l

func _h3(parent: Node, t: String) -> Label:
	var gap := Control.new(); gap.custom_minimum_size.y = 18; parent.add_child(gap)
	var l := K.lbl(parent, t, 15, true); l.modulate.a = 0.85
	var gap2 := Control.new(); gap2.custom_minimum_size.y = 8; parent.add_child(gap2)
	return l

func _mini(parent: Node, t: String) -> Label:
	var l := K.wrap(K.lbl(parent, t, 12)); l.modulate.a = 0.65; l.add_theme_constant_override("line_spacing", 4); return l

func _build_screens() -> void:
	# 首頁就是「即時飛場」（hangar.gd），這裡只留一個狀態用的空頁
	var home := Control.new(); K.full(home); home.mouse_filter = Control.MOUSE_FILTER_IGNORE; home.visible = false; root.add_child(home); ui.home = home
	ui.cards = []
	# 新手教學
	var tl := _screen_bg(root); ui.tutList = tl
	var tc := _card_col(tl); ui.cards.append(tc[1])
	_back(tc[1], func(): show_screen("home"))
	_h1(tc[1], "新手教學")
	_mini(tc[1], "建議依序完成。教學使用練習機，建議先用「水平自穩模式」學，熟練後再切「全手動模式」（右上角按鈕）。")
	var g1 := Control.new(); g1.custom_minimum_size.y = 12; tc[1].add_child(g1)
	ui.lessons = GridContainer.new(); ui.lessons.add_theme_constant_override("h_separation", 10); ui.lessons.add_theme_constant_override("v_separation", 10); ui.lessons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc[1].add_child(ui.lessons)
	# 考照模式
	var el := _screen_bg(root); ui.examList = el
	var ec := _card_col(el); ui.cards.append(ec[1])
	_back(ec[1], func(): show_screen("home"))
	_h1(ec[1], "考照練習")
	_mini(ec[1], "依民航局「無人飛機專業操作證術科測驗基準」基本級程序。使用練習機，建議地面目視視角。")
	_h3(ec[1], "測驗模式")
	var mtest := _mode_card(ec[1], "1f4e79", "1f4e79", "", "完整術科測驗", "A 飛行前檢查 → B 滑行 → C 起飛 → D 五邊＋8 字 → E 降落 → F 迫降 → G 飛行後檢查，連續進行並評定合格", "尚未應考", open_test, 0)
	mtest.root.get_child(1).add_theme_constant_override("margin_top", 14); mtest.root.get_child(1).add_theme_constant_override("margin_bottom", 14)
	mtest.title.custom_minimum_size.y = 26
	ui.examBest = mtest.badge; ui.mtest = mtest
	_h3(ec[1], "練習模式（各科目分開練）")
	ui.practiceList = GridContainer.new(); ui.practiceList.add_theme_constant_override("h_separation", 10); ui.practiceList.add_theme_constant_override("v_separation", 10); ui.practiceList.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ec[1].add_child(ui.practiceList)

func _layout_screens() -> void:
	var W := root.size.x
	var cw: float = min(760.0, W - 44)
	for v in ui.cards: v.custom_minimum_size.x = cw
	ui.mtest.desc.custom_minimum_size.x = cw - 40
	var cols := int(max(1.0, floor((cw + 10) / 210.0)))
	ui.lessons.columns = cols; ui.practiceList.columns = cols
	for g in [ui.lessons, ui.practiceList]:
		for c in g.get_children(): c.custom_minimum_size.x = (cw - 10 * (cols - 1)) / cols
	if ui.has("menu") and ui.menu.visible: ui.menu.refresh()
	if ui.has("tune") and ui.tune.visible: build_tune()
	if ui.has("dlgBox"): _fit_dlg()

func show_screen(id: String) -> void:
	weather.refresh()
	for k in ["home", "tutList", "examList"]: ui[k].visible = k == id
	_layout.call_deferred()
	if id == "tutList": build_lessons()
	if id == "examList": build_exam_list()
	if id == "home":
		var n := 0
		for L in LESSONS: if cfg.done.get(L.id, false): n += 1
		hangar.ui.mTut.get_meta("l").text = "新手教學 %d/%d" % [n, LESSONS.size()]
		hangar.show_hangar({"home": true, "go": "現在就飛", "onGo": func(): start_free(), "onBack": func(): get_tree().quit()})
	elif hangar.is_open: hangar.close()
	ui.fly.visible = id == "" and not hangar.is_open and game.mode != null
	for k in ["tutList", "examList"]:
		if ui[k].visible: ui[k].get_child(1).scroll_vertical = 0

func _lsn_card(parent: Node, n: String, title: String, desc: String, ok: String, okc: Color, cb: Callable) -> void:
	var cd := K.card(parent, K.sbox(Color(1, 1, 1, 0.08), 14, Color(0, 0, 0, 0), 0, Vector4(12, 12, 12, 12)))
	var v := K.vbox(cd[1], 2)
	K.lbl(v, n, 12).modulate.a = 0.6
	K.lbl(v, title, 18, true)
	var d := K.wrap(K.lbl(v, desc, 12)); d.modulate.a = 0.75
	if ok != "":
		var o := K.lbl(null, ok, 13, true, okc); o.size_flags_horizontal = Control.SIZE_SHRINK_END; o.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		cd[1].add_child(o)
	K.tap(cd[0], cb)

func build_lessons() -> void:
	K.clear(ui.lessons)
	for i in LESSONS.size():
		var L: Dictionary = LESSONS[i]
		_lsn_card(ui.lessons, "第 %d 課" % (i + 1), L.name, L.desc, "✓ 完成" if cfg.done.get(L.id, false) else "", Color("4cd98a"), open_lesson.bind(L))
	_layout_screens()

func build_exam_list() -> void:
	K.clear(ui.practiceList)
	for i in ITEMS.size():
		var it: Dictionary = ITEMS[i]
		var best = cfg.practice.get(it.id)
		_lsn_card(ui.practiceList, "科目 " + it.code, it.name, it.brief.substr(0, 42) + "…", ("最佳 %d" % best) if best != null else "", Color("4cd98a") if best != null and best >= 70 else Color("ffb74d"), open_practice.bind(i))
	ui.examBest.text = ("✓ 已合格 · 最佳 %d 分" % cfg.examBest) if cfg.get("examPassed", false) else (("最佳 %d 分" % cfg.examBest) if cfg.get("examBest", 0) else "尚未應考")
	_layout_screens()

# ================= 對話框 =================
func _build_dlg() -> void:
	var d := ColorRect.new(); d.color = Color(0, 0, 0, 0.55); K.full(d); d.mouse_filter = Control.MOUSE_FILTER_IGNORE; d.visible = false; root.add_child(d); ui.dlg = d
	var box := K.card(d, K.sbox(K.INK, 0, Color(1, 1, 1, 0.12), 1, Vector4(18, 20, 18, 20)))
	ui.dlgBox = box[0]
	var sc := K.scroll(box[1]); ui.dlgScroll = sc
	var v := K.vbox(sc, 0); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ui.dlgV = v
	ui.dT = K.wrap(K.lbl(v, "", 24, true)); ui.dT.custom_minimum_size.y = 34
	ui.dP = K.vbox(v, 0)
	var gap := Control.new(); gap.custom_minimum_size.y = 14; v.add_child(gap)
	ui.dA = K.hbox(v, 10)

func _fit_dlg() -> void:
	var W := root.size.x; var H := root.size.y
	var bw: float = min(560.0, W - 32)
	ui.dlgV.custom_minimum_size.x = bw - 40
	ui.dT.custom_minimum_size.x = bw - 40
	for c in ui.dP.get_children():
		if c is Label or c is RichTextLabel: c.custom_minimum_size.x = bw - 40
	ui.dlgV.reset_size()
	var need: float = ui.dlgV.get_combined_minimum_size().y
	var h: float = min(need, H - 32 - 36)
	ui.dlgScroll.custom_minimum_size = Vector2(bw - 40, h)
	ui.dlgBox.custom_minimum_size.x = bw
	ui.dlgBox.size = ui.dlgBox.get_combined_minimum_size()
	ui.dlgBox.position = (Vector2(W, H) - ui.dlgBox.size) / 2

# acts：[[文字, Callable, 主要?], ...]；body：純文字或 BBCode（bb=true）或自訂 Control
func dlg(title: String, body, acts: Array, bb := false) -> void:
	ui.dT.text = title
	K.clear(ui.dP)
	if body is Control: ui.dP.add_child(body)
	elif bb: K.rich(ui.dP, body, 15)
	else:
		var l := K.wrap(K.lbl(ui.dP, body, 15)); l.modulate.a = 0.92; l.add_theme_constant_override("line_spacing", 7)
	K.clear(ui.dA)
	ui.dActs = []
	for a in acts:
		var pri: bool = a.size() > 2 and a[2]
		var bg = K.sbox(K.WHITE if pri else Color(1, 1, 1, 0.12), 0)
		var cd := K.card(ui.dA, bg); cd[0].custom_minimum_size.y = 46; cd[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l := K.lbl(cd[1], a[0], 16, true, K.INK if pri else K.WHITE); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var fn: Callable = a[1]
		K.tap(cd[0], func():
			if cd[0].modulate.a < 0.5: return
			ui.dlg.visible = false; fn.call())
		ui.dActs.append(cd[0])
	ui.dlg.visible = true
	ui.dlgScroll.scroll_vertical = 0
	_fit_dlg.call_deferred()
	get_tree().process_frame.connect(_fit_dlg, CONNECT_ONE_SHOT)

func checklist(title: String, items: Array, done: Callable) -> void:
	var st := []
	for i in items: st.append(false)
	var grid := GridContainer.new(); grid.columns = 2; grid.add_theme_constant_override("h_separation", 6); grid.add_theme_constant_override("v_separation", 6); grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dlg(title, grid, [["回主畫面", go_home], ["完成檢查", func(): pass, true]])
	var go: Control = ui.dActs[1]; go.modulate.a = 0.4
	K.tap(go, func():
		if st.all(func(x): return x): ui.dlg.visible = false; done.call())
	var bw: float = (min(560.0, root.size.x - 32) - 40 - 6) / 2
	for i in items.size():
		var cd := K.card(grid, K.sbox(Color(1, 1, 1, 0.08), 10, Color(1, 1, 1, 0.15), 1, Vector4(9, 10, 9, 10)))
		cd[0].custom_minimum_size.x = bw
		var l := K.wrap(K.lbl(cd[1], "☐ " + items[i], 14)); l.custom_minimum_size.x = bw - 22
		K.tap(cd[0], func():
			st[i] = not st[i]
			l.text = ("☑ " if st[i] else "☐ ") + items[i]
			cd[0].add_theme_stylebox_override("panel", K.sbox(Color(0.18, 0.62, 0.43, 0.35) if st[i] else Color(1, 1, 1, 0.08), 10, Color("4cd98a") if st[i] else Color(1, 1, 1, 0.15), 1, Vector4(9, 10, 9, 10)))
			go.modulate.a = 1.0 if st.all(func(x): return x) else 0.4)

# ================= 遊戲模式 =================
func pause() -> void: paused = true; synth.g = 0.0
func resume() -> void: paused = false

func go_home() -> void:
	pause(); game.mode = null; layout_pip(); tutor.stop()
	guides.pattern.visible = false; guides.eight.visible = false; guides.ring.visible = false
	examiner.stop(); ui.mini.visible = false
	ui.menu.visible = false; ui.dlg.visible = false; ui.tut.visible = false
	set_hl(null)
	ui.fly.visible = true
	show_screen("home")

func start_free() -> void:
	world.marks.visible = false
	game.mode = "free"; game.lesson = null; game.single = null
	load_plane(cfg.plane)
	ui.bAir.visible = true; ui.bReset.visible = true; ui.bReset.text = "重置" if K.phone else "重置 R"; ui.bTune.visible = fm is JsbModel
	_layout()
	show_screen(""); layout_pip(); resume()
	if fm.spec.get("aero3d", false) and cfg.fmode == "stab": toast("3D 特技機", "按上方「自穩」切到手動，才有全舵角與吊機、刀鋒等 3D 動作", 5.0)

func where(f: String) -> String:
	var v := f == "thr" or f == "ele"
	if cfg.ctrl == "buttons": return ("左邊" if stick_of(f) == "L" else "右邊") + "的「" + ("上／下" if v else "左／右") + "」按鈕"
	return ("左搖桿" if stick_of(f) == "L" else "右搖桿") + "的「" + ("上下" if v else "左右") + "」方向"

func fill(t: String) -> String:
	for f in ["thr", "ele", "ail", "rud"]: t = t.replace("{%s}" % f, "【" + where(f) + "】")
	return t

func open_lesson(L: Dictionary) -> void:
	var i := LESSONS.find(L)
	dlg("第 %d 課：%s %s" % [i + 1, L.icon, L.name], fill(L.intro), [["返回", func(): show_screen("tutList")], ["開始練習", start_lesson.bind(L), true]])

func start_lesson(L: Dictionary) -> void:
	world.marks.visible = true
	game.mode = "tut"; game.lesson = L; game.single = null
	exam_plane(); apply_wind()
	var s: Dictionary = L.setup
	reset_plane(s.get("air", false), s)
	ui.bAir.visible = false; ui.bTune.visible = false; ui.bReset.visible = true; ui.bReset.text = "重來"
	show_screen(""); layout_pip()
	ui.tut.visible = true
	tutor.start(L)
	resume()

func _tut_step(L: Dictionary, i: int, s: Dictionary) -> void:
	ui.tutL.text = "第 %d 課 · %s" % [LESSONS.find(L) + 1, L.name]
	ui.tutN.text = "步驟 %d / %d" % [i + 1, L.steps.size()]
	ui.tutT.text = fill(s.text); ui.tutH.text = ""
	set_hl(s.get("hl"))

func _tut_good() -> void:
	_flash_tut(0.7); Input.vibrate_handheld(40)

func _flash_tut(sec: float) -> void:
	var sb: StyleBoxFlat = ui.tut.get_theme_stylebox("panel")
	sb.border_color = Color("4cd98a"); sb.shadow_color = Color(0.3, 0.85, 0.54, 0.7); sb.shadow_size = 11
	get_tree().create_timer(sec).timeout.connect(func(): sb.border_color = Color(0.3, 0.85, 0.54, 0.45); sb.shadow_size = 0)

func _tut_complete(L: Dictionary) -> void:
	cfg.done[L.id] = true; save()
	set_hl(null)
	await get_tree().create_timer(0.9).timeout
	pause(); ui.tut.visible = false
	var i := LESSONS.find(L)
	var nxt = LESSONS[i + 1] if i + 1 < LESSONS.size() else null
	var acts := [["課程列表", func(): go_home(); show_screen("tutList")]]
	if nxt: acts.append(["下一課：" + nxt.name, open_lesson.bind(nxt), true])
	else: acts.append(["自由飛行", start_free, true])
	dlg("✅ 第 %d 課完成！" % (i + 1), ("你已經學會「%s」了。" % L.name) if nxt else "恭喜完成全部新手教學！四個操作桿和降落都學會了，去自由模式盡情飛吧。", acts)

func _tut_fail(msg: String) -> void:
	if OS.get_environment("RCGD_FLOW") != "": print("失敗：", msg, " 位置 ", fm.pos, " 速度 ", fm.vel, " 姿態 ", fm.euler())
	set_hl(null)
	await get_tree().create_timer(0.6).timeout
	pause(); ui.tut.visible = false
	dlg("再試一次", msg, [["課程列表", func(): go_home(); show_screen("tutList")], ["重來", func(): start_lesson(game.lesson), true]])

# ---------- 機庫 ----------
func open_settings() -> void: show_screen(""); build_menu(); ui.menu.visible = true

# 設定裡的「換飛機」
func open_hangar(_from: String) -> void:
	show_screen(""); ui.menu.visible = false; ui.fly.visible = false
	var back := func(): build_menu(); ui.menu.visible = true; ui.fly.visible = false
	hangar.show_hangar({"go": "換成這架", "onGo": func():
			if game.mode == "free": load_plane(cfg.plane)
			back.call(),
		"onBack": back})

# ---------- 考照 ----------
func open_test() -> void:
	var s := "[font_size=13][color=#ffffffbf]依民航局「無人飛機專業操作證術科測驗基準」程序連續進行：A 飛行前檢查 → B~F 術科 → G 飛行後檢查。[/color][/font_size]\n"
	for it in ITEMS: s += "[b]%s. %s[/b]\n[font_size=13][color=#ffffffbf]%s[/color][/font_size]\n" % [it.code, it.name, it.brief]
	s += "[font_size=13][color=#ffffffbf]定翼機術科建議使用「全手動模式」應考（成績單會記錄飛行模式）。重大違失（墜機、超越應考人後方、通過頭頂）立即不合格。各項 70 分以上為通過；航高 %d–%d m 等數值為模擬設定。[/color][/font_size]" % [Exam.BAND[0], Exam.BAND[1]]
	dlg("📋 測驗模式：完整術科（基本級）", s, [["返回", func(): show_screen("examList")], ["開始測驗", func(): start_exam(null), true]], true)

func open_practice(i: int) -> void:
	var it: Dictionary = ITEMS[i]
	var start := "（直接從空中航線開始）" if it.has("practice") else "（從跑道上開始）"
	dlg("🎯 練習：%s. %s" % [it.code, it.name], "%s\n[font_size=13][color=#ffffffb3]%s 練習結果不會計入測驗成績。[/color][/font_size]" % [it.brief, start],
		[["返回", func(): show_screen("examList")], ["開始練習", func(): start_exam(i), true]], true)

# single = null：測驗模式（全部科目連續）；single = 索引：練習模式（單一科目）
func start_exam(single = null) -> void:
	world.marks.visible = true
	game.mode = "exam"; game.lesson = null; game.single = single
	exam_plane(); apply_wind()
	reset_plane(false, {"z": ITEMS[0].setup.z})
	layout_pip()
	pause(); show_screen("")
	var go := func():
		ui.bAir.visible = false
		ui.bReset.visible = single != null; ui.bReset.text = "重來"
		ui.tut.visible = true; ui.mini.visible = true; _layout()
		trail.clear(); exam_modes.clear()
		examiner.start(single)
		resume()
	if single == null: checklist("A. 飛行前檢查", Exam.PRE_CHECK, go)
	else: go.call()

func _ex_setup(it: Dictionary, i: int, so) -> void:
	if so:
		reset_plane(so.get("air", false), so)
		if i > 0 and game.single == null: toast("飛機已就定位", "%s. %s" % [it.code, it.name], 2.5)
	set_hl(null)

func _ex_phase(_i: int, it: Dictionary, p: int) -> void:
	ui.tutL.text = "%s · %s. %s" % ["練習" if game.single != null else "測驗", it.code, it.name]
	ui.tutN.text = "%d / %d" % [p + 1, it.phases.size()]
	ui.tutT.text = Exam.phase_text(it.phases[p]); ui.tutH.text = ""
	if p > 0: _flash_tut(0.6)
	update_assist_btn()
	if it.phases[p].text.contains("開始迫降"):
		toast("⚠️ 監評：開始迫降！", "立即將油門收至怠速（15% 以下）", 3); Input.vibrate_handheld(100)

func _ex_item_done(_i: int, it: Dictionary, score: int, ok: bool, _notes: Array) -> void:
	toast(("✅" if ok else "❌") + " %s. %s" % [it.code, it.name], ("通過 · %d 分" if ok else "未通過 · %d 分") % score, 3)

func _ex_report(res: Array, fatal: bool, practice: bool) -> void:
	if practice:
		var r: Dictionary = res[0]; var i: int = game.single
		var nxt = ITEMS[i + 1] if i + 1 < ITEMS.size() else null
		cfg.practice[ITEMS[i].id] = max(cfg.practice.get(ITEMS[i].id, 0), r.score); save()
		await get_tree().create_timer(1.8 if fm.crashed else 0.7).timeout
		pause(); ui.tut.visible = false
		var acts := [["練習選單", func(): go_home(); show_screen("examList")], ["再練一次", func(): start_exam(i), true]]
		if nxt: acts.insert(1, ["下一科", open_practice.bind(i + 1)])
		var s := "[font_size=30][b]%d 分[/b][/font_size]\n" % r.score
		for n in r.notes: s += "• %s\n" % n
		s += "[font_size=13][color=#ffffff99]本科最佳 %d 分[/color][/font_size]" % cfg.practice[ITEMS[i].id]
		dlg("%s　%s. %s" % ["✅ 通過" if r.pass else "❌ 未通過", r.code, r.name], s, acts, true)
		return
	var finish := func():
		pause(); ui.tut.visible = false
		var ok: bool = res.all(func(r): return r.pass)
		var total := 0
		for r in res: total += r.score if r.score != null else 0
		cfg.examBest = max(cfg.get("examBest", 0), total)
		if ok: cfg.examPassed = true
		save()
		var v := K.vbox(null, 0)
		for r in res:
			var row := K.hbox(v, 4)
			var a := K.lbl(row, "%s. %s" % [r.code, r.name], 14); a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var sc := K.lbl(row, str(r.score) if r.score != null else "—", 14, true); sc.custom_minimum_size.x = 40; sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			K.lbl(row, "⏸" if r.score == null else ("✅" if r.pass else "❌"), 14).custom_minimum_size.x = 24
			var nt := K.wrap(K.lbl(v, "、".join(r.notes), 12)); nt.modulate.a = 0.65; nt.custom_minimum_size.x = min(560.0, root.size.x - 32) - 48
			var ln := ColorRect.new(); ln.color = Color(1, 1, 1, 0.08); ln.custom_minimum_size.y = 1; v.add_child(ln)
			var gp := Control.new(); gp.custom_minimum_size.y = 4; v.add_child(gp)
		var md := "混用" if exam_modes.size() > 1 else ("水平自穩" if exam_modes.has(true) else "全手動")
		K.rich(v, "總分 [b]%d[/b] / %d　·　最佳 %d　·　飛行模式：%s" % [total, ITEMS.size() * 100, cfg.examBest, md], 14)
		dlg("🎉 術科測驗合格！" if ok else "術科測驗不合格", v, [["考照選單", func(): go_home(); show_screen("examList")], ["再考一次", func(): start_exam(null), true]])
	await get_tree().create_timer(1.8 if fm.crashed else 0.9).timeout
	if fatal: finish.call()
	else: pause(); ui.tut.visible = false; checklist("G. 飛行後檢查", Exam.POST_CHECK, finish)

# 小地圖（從飛手視角：上方＝前方/西，右方＝北）
func draw_mini(dt: float) -> void:
	mini_t += dt
	if mini_t < 0.1: return
	mini_t = 0.0
	trail.append(Vector2(fm.pos.x, fm.pos.z))
	if trail.size() > 600: trail.pop_front()
	ui.mini.queue_redraw()

func _draw_mini(c: Control) -> void:
	if fm == null: return
	var W := 190.0; var H := 104.0
	var k: float = min(W / 470, H / 250); var cx := -55.0
	var P := func(x: float, z: float) -> Vector2: return Vector2(W / 2 - z * k, H / 2 + (x - cx) * k)
	c.draw_style_box(K.sbox(Color(0.275, 0.43, 0.196, 0.55), 10, Color(1, 1, 1, 0.35), 1), Rect2(0, 0, W, H))
	var a: Vector2 = P.call(-6, 70); var b: Vector2 = P.call(6, -70)
	c.draw_rect(Rect2(a, b - a), Color("555555"))
	var it = ITEMS[examiner.item] if examiner.active else null
	var lc := Color(1, 1, 1, 0.8)
	if it and it.id == "eight":
		for sg in [1, -1]:
			var ctr: Vector2 = P.call(Exam.C8.x, Exam.C8.z + sg * Exam.C8.r)
			var pts := PackedVector2Array()
			for i in 49: pts.append(ctr + Vector2(cos(i * TAU / 48), sin(i * TAU / 48)) * Exam.C8.r * k)
			_dashed(c, pts, lc)
		var p: Vector2 = P.call(Exam.C8.x, Exam.C8.z)
		c.draw_line(p - Vector2(5, 0), p + Vector2(5, 0), Color("ffd54f"), 2); c.draw_line(p - Vector2(0, 5), p + Vector2(0, 5), Color("ffd54f"), 2)
	elif it and it.id != "taxi":
		var pts := PackedVector2Array([P.call(0, Exam.PAT.zS), P.call(0, Exam.PAT.zN), P.call(Exam.PAT.xFar, Exam.PAT.zN), P.call(Exam.PAT.xFar, Exam.PAT.zS), P.call(0, Exam.PAT.zS)])
		_dashed(c, pts, lc)
	if trail.size() > 1:
		var tp := PackedVector2Array()
		for t in trail: tp.append(P.call(t.x, t.y))
		c.draw_polyline(tp, Color(1, 0.667, 0.235, 0.85), 1.5, true)
	c.draw_circle(P.call(World.PILOT.x, World.PILOT.z), 3.5, Color("29b6f6"))
	var pp: Vector2 = P.call(fm.pos.x, fm.pos.z); var yaw := fm.euler().y
	var tf := Transform2D(PI / 2 - yaw, pp)
	c.draw_colored_polygon(PackedVector2Array([tf * Vector2(0, -7), tf * Vector2(4.5, 5), tf * Vector2(-4.5, 5)]), Color("ff5252") if examiner.S.get("idle", false) else Color(1, 1, 1))

func _dashed(c: Control, pts: PackedVector2Array, col: Color) -> void:
	var on := true; var left := 4.0
	for i in pts.size() - 1:
		var a := pts[i]; var b := pts[i + 1]; var L := a.distance_to(b); var s := 0.0
		while s < L:
			var e: float = min(L, s + left)
			if on: c.draw_line(a.lerp(b, s / L), a.lerp(b, e / L), col, 1.2)
			left -= e - s; s = e
			if left <= 0: on = not on; left = 4.0 if on else 3.0

# ================= 設定選單 =================
func _build_menu() -> void:
	ui.menu = SettingsPage.new(); root.add_child(ui.menu); ui.menu.build(self)

func build_menu() -> void:
	if ui.has("menu") and ui.menu.visible: ui.menu.refresh()          # 沒打開就不用重畫，打開時會自己更新

# ================= 飛行參數微調（每架飛機各自記住）=================
var _tune_from_menu := false
func _build_tune() -> void:
	var m := ColorRect.new(); m.color = Color(0.024, 0.04, 0.063, 0.9); K.full(m); m.mouse_filter = Control.MOUSE_FILTER_IGNORE; m.visible = false; root.add_child(m); ui.tune = m
	if K.phone: _build_tune_phone(m); return
	var top := K.hbox(m, 8); ui.tuneTop = top
	top.anchor_right = 1; top.offset_left = 16; top.offset_right = -16; top.offset_top = 8; top.offset_bottom = 48
	ui.tuneT = K.lbl(top, "", 18, true); ui.tuneT.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ui.tuneT.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; ui.tuneT.clip_text = true
	ui.tuneCopy = K.btn(top, "複製參數", _tune_copy, 13, 38)
	K.btn(top, "全部還原", func(): cfg.tune.erase(cfg.plane); save(); build_tune(), 13, 38)
	var ok := K.btn(top, "套用並返回", close_tune, 14, 38); K.set_btn_on(ok, true)
	ui.tuneSt = K.lbl(m, "", 13, true, Color("ffd54f")); ui.tuneSt.anchor_right = 1; ui.tuneSt.offset_left = 16; ui.tuneSt.offset_right = -16; ui.tuneSt.offset_top = 52; ui.tuneSt.clip_text = true
	ui.tuneSide = K.vbox(m, 4)
	var sc := K.scroll(m); K.full(sc); sc.offset_top = 80; sc.offset_left = 136; sc.offset_right = -10; ui.tuneScroll = sc
	ui.tune_v = K.vbox(K.margin(sc, 0, 0, 24, 0), 0)

# 手機版：左邊分類、中間參數、右邊動作，跟設定頁同一套位置
func _build_tune_phone(m: Control) -> void:
	ui.tuneSide = K.vbox(m, 6)
	ui.tuneSt = K.lbl(m, "", 14, true, Color("ffd54f")); ui.tuneSt.clip_text = true
	var sc := K.scroll(m); ui.tuneScroll = sc
	ui.tune_v = K.vbox(K.margin(sc, 0, 0, 20, 0), 0)
	var act := Control.new(); act.mouse_filter = Control.MOUSE_FILTER_IGNORE; m.add_child(act); ui.tuneAct = act
	ui.tuneT = K.lbl(act, "", 15, true); ui.tuneT.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; ui.tuneT.clip_text = true
	ui.tuneCopy = K.btn(act, "複製參數", _tune_copy, 15, 50)
	ui.tuneRst = K.btn(act, "全部\n還原", func(): cfg.tune.erase(cfg.plane); save(); build_tune(), 15, 58)
	ui.tuneOk = K.btn(act, "套用\n返回", close_tune, 18, 100); K.set_btn_on(ui.tuneOk, true)

func _layout_tune_phone() -> float:
	var W := root.size.x; var H := root.size.y; var L := safe.x + 10; var R := safe.y + 10
	ui.tuneSide.position = Vector2(L, 8)
	var w := W - L - 106 - R - 94
	ui.tuneSt.position = Vector2(L + 106, 6); ui.tuneSt.size = Vector2(w, 22)
	ui.tuneScroll.position = Vector2(L + 106, 32); ui.tuneScroll.size = Vector2(w, H - 32)
	ui.tuneAct.position = Vector2(W - R - 88, 0)
	for it in [[ui.tuneT, 6, 22], [ui.tuneCopy, 34, 50], [ui.tuneRst, 92, 58], [ui.tuneOk, H - 112, 102]]:
		it[0].position = Vector2(0, it[1]); it[0].custom_minimum_size = Vector2(88, it[2]); it[0].size = Vector2(88, it[2])
	return w - 8

var tune_cat := "機體"
func _tune_tabs() -> void:
	K.clear(ui.tuneSide); var sw := 96.0 if K.phone else SettingsPage.SIDE_W
	if desktop: ui.tuneSide.position = Vector2(12, 80)
	ui.tuneSide.size = Vector2(sw, 0)
	var cats2 := []
	for t in JsbBuilder.TUNE: if not tinfo.hidden(t[0]) and not t[1] in cats2: cats2.append(t[1])
	if not tune_cat in cats2: tune_cat = cats2[0]
	for c in cats2:
		var n := 0; var sel: bool = c == tune_cat
		for t in JsbBuilder.TUNE: if t[1] == c and tune_of(cfg.plane).has(t[0]): n += 1
		var cd := K.card(ui.tuneSide, K.sbox(Color(1, 0.48, 0.1, 0.9) if sel else Color(1, 1, 1, 0.06), 10, Color(0, 0, 0, 0), 0, Vector4(0, 6, 0, 12)))
		cd[0].custom_minimum_size = Vector2(sw, 56 if K.phone else 42)
		var l := K.lbl(cd[1], c + (("·%d" if K.phone else "（%d）") % n if n else ""), 17 if K.phone else 15, sel); l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		K.tap(cd[0], func(): tune_cat = c; ui.tuneScroll.scroll_vertical = 0; build_tune())

var tinfo: TuneInfo
var _tune_notes := {}
var _tune_dirty := false
func build_tune() -> void:
	var v: VBoxContainer = ui.tune_v
	K.clear(v); _tune_notes = {}
	spec_of(cfg.plane); tinfo = TuneInfo.new(_specs[cfg.plane], tune_of(cfg.plane))
	_tune_tabs()
	var cw: float = _layout_tune_phone() if K.phone else root.size.x - 156.0; v.custom_minimum_size.x = cw
	ui.tuneT.text = info(cfg.plane).name
	var b: Dictionary = tinfo.base
	if tune_cat == "機體":
		K.wrap(K.lbl(v, "尺寸：翼展 %.0f mm　機長 %.0f mm　平均弦長 %.0f mm　翼面積 %.1f dm²" % [b.span, b.len, b.chord, b.S], 13)).custom_minimum_size.x = cw
		if cfg.plane == "trainer": _mini(v, "真機參考（FMS Ranger 1220）：翼展 1220 mm、機長 947 mm、翼面積 25.4 dm²、3S 電池、10×5 槳。").custom_minimum_size.x = cw
		_mini(v, "黃字是照目前設定估算的結果。只影響自由模式的這架飛機，教學與考照固定用預設值。").custom_minimum_size.x = cw
	for t in JsbBuilder.TUNE:
		var k: String = t[0]
		if tinfo.hidden(k) or t[1] != tune_cat: continue
		var I := tinfo
		var def := float(t[6]); var u0 := I.unit(k, def); var p1 := I.top(k, t[4])
		var ua := I.unit(k, t[3]); var ub := I.unit(k, p1); var lo := minf(ua, ub); var hi := maxf(ua, ub)
		var step := I.step_of(k, lo, hi)
		# 刻度對齊預設值，按 ＋／－ 時預設值一定選得到
		var o0 := snappedf(u0, pow(10.0, -I.meta(k)[1]))
		lo = o0 - floorf((o0 - lo) / step + 1e-4) * step; hi = o0 + floorf((hi - o0) / step + 1e-4) * step
		var cur := I.unit(k, float(tune_of(cfg.plane).get(k, def)))
		var s: HSlider = K.slider(v, t[2], lo, hi, step, cur, func(x): return I.fmt(k, x), func(x): _tune_set(k, def if absf(x - o0) < step * 0.5 else I.pct(k, x, t[3], p1), def))
		var row: HBoxContainer = s.get_parent(); row.custom_minimum_size.y = 36
		if K.phone: _tune_row_phone(v, row, s, t[2], step, o0)
		else: _tune_row(row, s, step, o0)
		var nl := K.wrap(K.lbl(v, "", 12, false, Color("ffd54f"))); nl.custom_minimum_size.x = cw
		_tune_notes[k] = nl
		var real: String = TuneInfo.REAL.get(cfg.plane, {}).get(k, "")
		var d := _mini(v, I.meta(k)[2] + "預設 " + I.fmt(k, u0) + ("；" + real if real != "" else "") + "。" + t[8]); d.custom_minimum_size.x = cw; d.modulate.a = 0.6
		var gp := Control.new(); gp.custom_minimum_size.y = 8; v.add_child(gp)
	_tune_show()

func _tune_row(row: HBoxContainer, s: HSlider, step: float, o0: float) -> void:
	row.get_child(0).custom_minimum_size.x = 104
	var val: Label = row.get_child(2); val.custom_minimum_size.x = 92; val.add_theme_font_override("font", K.font_b); val.add_theme_font_size_override("font_size", 15)
	var a := K.btn(row, "−", func(): s.value -= step, 16, 32); row.move_child(a, 1)
	var bb := K.btn(row, "＋", func(): s.value += step, 16, 32); row.move_child(bb, 3)
	var z := K.btn(row, "↺", func(): s.value = o0, 14, 32); z.custom_minimum_size.x = 36

# 手機：第一行名稱與數值，第二行 − 滑桿 ＋，滑桿才夠長
func _tune_row_phone(v: Node, row: HBoxContainer, s: HSlider, name: String, step: float, o0: float) -> void:
	var hd := K.hbox(v, 8); v.move_child(hd, row.get_index()); hd.custom_minimum_size.y = 28
	var n := K.lbl(hd, name, 17, true); n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.get_child(0).queue_free(); row.remove_child(row.get_child(0))
	var val: Label = row.get_child(1); row.remove_child(val); hd.add_child(val)
	val.add_theme_font_override("font", K.font_b); val.add_theme_font_size_override("font_size", 18); val.custom_minimum_size.x = 120
	var a := K.btn(row, "−", func(): s.value -= step, 20, 46); row.move_child(a, 0)
	var b := K.btn(row, "＋", func(): s.value += step, 20, 46)
	for x in [a, b]: x.custom_minimum_size.x = 54
	K.btn(row, "↺", func(): s.value = o0, 17, 46)

func _tune_show() -> void:
	var s: Dictionary = tinfo.st
	ui.tuneSt.text = "失速 %.0f km/h ｜ 最高 %s ｜ 推力 %.0f g（推重比 %.2f）｜ 滾轉 %.0f°/秒 ｜ 翼載荷 %.0f g/dm²" % [s.vs * 3.6, "%.0f km/h" % (s.vmax * 3.6) if s.can_fly else "飛不起來", s.thrust, s.tw, s.roll, s["load"]]
	if K.phone: ui.tuneSt.text = "失速 %.0f｜極速 %s km/h｜推重比 %.2f｜滾轉 %.0f°/秒｜翼載 %.0f" % [s.vs * 3.6, "%.0f" % (s.vmax * 3.6) if s.can_fly else "—", s.tw, s.roll, s["load"]]
	for k in _tune_notes:
		var t := tinfo.note(k); _tune_notes[k].text = t; _tune_notes[k].visible = t != ""

# 拖動滑桿時每 0.12 秒更新一次估算，避免卡頓
func _tune_refresh() -> void:
	if _tune_dirty: return
	_tune_dirty = true
	await get_tree().create_timer(0.12).timeout
	_tune_dirty = false
	if ui.tune.visible and tinfo: tinfo.refresh(tune_of(cfg.plane)); _tune_show(); _tune_tabs()

func _tune_set(k: String, x: float, def: float) -> void:
	var d: Dictionary = tune_of(cfg.plane).duplicate()
	if absf(x - def) < 1e-4: d.erase(k)
	else: d[k] = x
	if d.is_empty(): cfg.tune.erase(cfg.plane)
	else: cfg.tune[cfg.plane] = d
	save(); _tune_refresh()

func _tune_copy() -> void:
	var out := ["%s（%s）飛行參數" % [info(cfg.plane).name, cfg.plane]]
	for t in JsbBuilder.TUNE:
		var k: String = t[0]
		if tune_of(cfg.plane).has(k): out.append("%s：%s（預設 %s，倍率 %.1f）" % [t[2], tinfo.fmt(k, tinfo.unit(k, tune_of(cfg.plane)[k])), tinfo.fmt(k, tinfo.unit(k, t[6])), tune_of(cfg.plane)[k]])
	if out.size() == 1: out.append("全部是預設值")
	out.append(ui.tuneSt.text)
	DisplayServer.clipboard_set("\n".join(out)); ui.tuneCopy.text = "已複製 ✓"
	await get_tree().create_timer(1.5).timeout
	ui.tuneCopy.text = "複製參數"

func open_tune() -> void:
	_tune_from_menu = ui.menu.visible
	pause(); build_tune(); ui.tune.visible = true; ui.fly.visible = false; ui.menu.visible = false; ui.tuneScroll.scroll_vertical = 0

func close_tune() -> void:
	ui.tune.visible = false
	apply_tune()
	if _tune_from_menu: build_menu(); ui.menu.visible = true; return
	ui.fly.visible = game.mode != null; resume()

func menu_tick(dt: float) -> void:
	if ui.menu.visible: ui.menu.tick(dt)

func open_menu() -> void:
	pause(); build_menu(); ui.menu.visible = true; ui.fly.visible = false; ui.menuScroll.scroll_vertical = 0

func _menu_go() -> void:
	ui.menu.visible = false; ui.fly.visible = game.mode != null
	if game.mode == null: show_screen("home"); return
	resume()

func _on_reset() -> void:
	if game.mode == "tut": start_lesson(game.lesson)
	elif game.mode == "exam":
		if game.single != null: start_exam(game.single)
	else: reset_plane(false)

func update_mode_btn() -> void:
	ui.bMode.text = ("自穩" if input.stab else "手動") + ("" if K.phone else " M")
	K.set_btn_on(ui.bMode, input.stab)

func _on_mode_btn() -> void:
	cfg.fmode = "manual" if cfg.fmode == "stab" else "stab"; save(); build_menu()
	toast("水平自穩模式" if cfg.fmode == "stab" else "全手動模式", "放開副翼／升降搖桿會自動改平，坡度與俯仰角有上限" if cfg.fmode == "stab" else "搖桿直接控制舵面，飛機不會自己改平", 2.2)

func update_assist_btn() -> void: K.set_btn_on(ui.bAssist, assist_on())

func _on_assist_btn() -> void:
	if game.mode == "exam" and game.single == null: toast("測驗模式不提供輔助", "正式考試請自行操作"); return
	cfg.assist = not cfg.assist; save(); update_assist_btn(); build_menu()
	toast("輔助模式：開" if cfg.assist else "輔助模式：關", assist_desc() if cfg.assist else "所有輔助功能已關閉", 2.6)

func assist_desc() -> String:
	var n := {"route": "航線轉彎輔助", "stall": "失速保護", "coord": "自動協調轉彎", "roll": "滑跑保持直線", "reverse": "迎面左右反向", "marker": "飛機方向標記"}
	var out := []
	for k in n: if cfg.as[k]: out.append(n[k])
	return "、".join(out) if out.size() else "（未勾選任何項目）"

# ================= 觸控、滑鼠、鍵盤 =================
func _modal() -> Control:
	if ui.dlg.visible: return ui.dlg
	if ui.has("upd") and ui.upd.visible and ui.upd.get_global_rect().has_point(_last_down): return ui.upd
	if ui.tune.visible: return ui.tune
	if ui.menu.visible: return ui.menu
	if hangar.is_open: return hangar
	for k in ["home", "tutList", "examList"]: if ui[k].visible: return ui[k]
	return ui.fly

func _scroll_at(p: Vector2, modal: Control):
	for s in K.scrolls:
		if s.is_visible_in_tree() and (modal == s or modal.is_ancestor_of(s)) and s.get_global_rect().has_point(p): return s
	return null

func _tap_at(p: Vector2, modal: Control):
	for i in range(K.taps.size() - 1, -1, -1):
		var c: Control = K.taps[i]
		if not is_instance_valid(c) or not c.is_visible_in_tree() or not modal.is_ancestor_of(c): continue
		if not c.get_global_rect().has_point(p): continue
		var clip := c.get_parent()
		var ok := true
		while clip and clip != modal:
			if clip is ScrollContainer and not clip.get_global_rect().has_point(p): ok = false; break
			clip = clip.get_parent()
		if ok and c.modulate.a > 0.01: return c
	return null

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed: _down(e.index, e.position)
		else: _up(e.index, e.position)
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag:
		_move(e.index, e.position, e.relative)
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var s = _scroll_at(e.position, _modal())
		if s:
			var d := -40 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 40
			if s.get_meta("h"): s.scroll_horizontal += d
			else: s.scroll_vertical += d
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE: _back_pressed()
		elif e.keycode == KEY_F11 and desktop:
			var w := get_window(); w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		elif hangar.is_open:
			if e.keycode == KEY_LEFT: hangar.step(-1)
			elif e.keycode == KEY_RIGHT: hangar.step(1)
		elif game.mode != null and not paused and not ui.dlg.visible:
			var b = {KEY_R: ui.bReset, KEY_C: ui.bCam, KEY_V: ui.bPip, KEY_M: ui.bMode, KEY_F: ui.bAir}.get(e.keycode)
			if b and b.visible: b.get_meta("tap").call()

var _last_down := Vector2.ZERO
func _down(i: int, p: Vector2) -> void:
	_last_down = p; fling = {}
	var modal := _modal()
	var t = _tap_at(p, modal)
	var rec := {"start": p, "moved": false, "target": t, "scroll": _scroll_at(p, modal), "kind": ""}
	touches[i] = rec
	if t:
		if t.has_meta("slider"): rec.kind = "slider"; rec.on = false; rec.v0 = t.value        # 先看手指往哪個方向動：橫的才調數值，直的是捲動
		elif t.has_meta("hold"): rec.kind = "hold"; t.get_meta("hold").call(true)
		else: rec.kind = "tap"; t.modulate = Color(1, 1, 1, t.modulate.a) * Color(0.8, 0.8, 0.8)
		return
	if modal == hangar and rec.scroll == null: rec.kind = "hangar"; return
	if modal == ui.fly and game.mode != null and not paused and cfg.ctrl == "stick" and pads_on():
		var W := root.size.x; var H := root.size.y
		if p.y > H * 0.28:
			var k := "L" if p.x < W / 2 else "R"
			var s: Dictionary = sticks[k]
			if s.id >= 0: return
			s.id = i; s.ox = p.x; s.oy = p.y; s.sx = s.x; s.sy = s.y if throttle_stick() == k else 0.0
			rec.kind = "stick"; rec.stick = k

# 在滑軌上點一下：直接跳到那個位置
func _slide(s: HSlider, p: Vector2) -> void:
	var r := s.get_global_rect()
	s.value = s.min_value + clamp((p.x - r.position.x - K.knob_w() / 2) / (r.size.x - K.knob_w()), 0.0, 1.0) * (s.max_value - s.min_value)

func _scroll_to(rec: Dictionary, p: Vector2) -> void:
	var sc: ScrollContainer = rec.scroll
	if not is_instance_valid(sc): return
	# 從按下的位置算總位移；逐格取整數會把慢慢滑的小位移丟掉
	if not rec.has("s0"): rec.s0 = Vector2(sc.scroll_horizontal, sc.scroll_vertical) + p; rec.vel = Vector2.ZERO; rec.lp = p; rec.lt = Time.get_ticks_usec()
	if sc.get_meta("h"): sc.scroll_horizontal = roundi(rec.s0.x - p.x)
	else: sc.scroll_vertical = roundi(rec.s0.y - p.y)
	var now := Time.get_ticks_usec(); var dt: float = (now - rec.lt) / 1e6
	if dt > 0.004: rec.vel = rec.vel.lerp((rec.lp - p) / dt, 0.5); rec.lp = p; rec.lt = now

# 放手後的慣性捲動
var fling := {}
func _fling_tick(dt: float) -> void:
	if fling.is_empty(): return
	var sc = fling.s
	if not is_instance_valid(sc) or not sc.is_visible_in_tree() or fling.v.length() < 20: fling = {}; return
	fling.p += fling.v * dt; fling.v *= exp(-4.0 * dt)
	if sc.get_meta("h"): sc.scroll_horizontal = roundi(fling.p.x)
	else: sc.scroll_vertical = roundi(fling.p.y)

func _move(i: int, p: Vector2, rel: Vector2) -> void:
	if not touches.has(i): return
	var rec: Dictionary = touches[i]
	match rec.kind:
		"slider":
			if not is_instance_valid(rec.target): return
			if not rec.on:
				var d: Vector2 = p - rec.start
				if absf(d.x) > 6 and absf(d.x) > absf(d.y): rec.on = true; rec.start = p
				elif absf(d.y) > 8: rec.kind = "scroll"; rec.moved = true
				return
			var sl: HSlider = rec.target
			sl.value = rec.v0 + (p.x - rec.start.x) / maxf(1.0, sl.size.x - K.knob_w()) * (sl.max_value - sl.min_value); return
		"hold": return
		"hangar": hangar.drag(rel); return
		"stick":
			var s: Dictionary = sticks[rec.stick]; var r: float = s.size * 0.5
			s.x = clamp((p.x - s.ox) / r, -1.0, 1.0); s.y = clamp(s.sy - (p.y - s.oy) / r, -1.0, 1.0)
			return
	if not rec.moved and p.distance_to(rec.start) > 10:
		rec.moved = true
		if rec.target and is_instance_valid(rec.target): rec.target.modulate = Color(1, 1, 1, rec.target.modulate.a)
	if rec.moved and rec.scroll: _scroll_to(rec, p)
	elif rec.moved and rec.kind == "tap" and _modal() == hangar and rec.scroll == null:
		hangar.drag(rel)

func _up(i: int, p: Vector2) -> void:
	if not touches.has(i): return
	var rec: Dictionary = touches[i]; touches.erase(i)
	if rec.has("s0") and is_instance_valid(rec.scroll) and Time.get_ticks_usec() - rec.lt < 60000:
		fling = {"s": rec.scroll, "v": rec.vel.limit_length(3000), "p": Vector2(rec.scroll.scroll_horizontal, rec.scroll.scroll_vertical)}
	match rec.kind:
		"slider":
			if is_instance_valid(rec.target) and not rec.on: _slide(rec.target, p)
		"hold": rec.target.get_meta("hold").call(false)
		"hangar": hangar.release()
		"stick":
			var s: Dictionary = sticks[rec.stick]
			s.id = -1; s.x = 0.0
			if throttle_stick() != rec.stick: s.y = 0.0
		"tap":
			var t: Control = rec.target
			if is_instance_valid(t):
				t.modulate = Color(1, 1, 1, t.modulate.a)
				if not rec.moved and t.get_global_rect().has_point(p): t.get_meta("tap").call()
			hangar.release()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: _back_pressed()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if game.mode != null and not paused and ui.has("menu"): open_menu()

func _back_pressed() -> void:
	if ui.dlg.visible: return
	if hangar.is_open:
		if hangar.home and not hangar.ui.fleet.visible: get_tree().quit()
		else: hangar.back()
		return
	if ui.tutList.visible or ui.examList.visible: show_screen("home"); return
	if ui.tune.visible: close_tune(); return
	if ui.menu.visible: _menu_go(); return
	open_menu()

# ================= 本機測試（RCGD_SHOT=輸出資料夾）=================
func _shot(dir: String, n: String) -> void:
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, n])

func _tap_text(txt: String) -> void:
	for c in K.taps:
		if not c.is_visible_in_tree(): continue
		var s := ""
		if c is Button: s = c.text
		elif c is Label: s = c.text
		else:
			var st: Array = [c]
			while st.size():
				var n = st.pop_back(); st.append_array(n.get_children())
				if n is Label: s += n.text
		if s.contains(txt):
			var p: Vector2 = c.get_global_rect().get_center()
			p = get_viewport().get_final_transform() * p      # 模擬的觸控用視窗座標
			for pr in [true, false]:
				var ev := InputEventScreenTouch.new(); ev.index = 0; ev.position = p; ev.pressed = pr
				Input.parse_input_event(ev); await get_tree().process_frame
			return
	print("找不到按鈕：", txt)

func _drag(a: Vector2, b: Vector2, n := 12) -> void:
	var tf := get_viewport().get_final_transform(); var last := a
	for i in n + 2:
		var p := a.lerp(b, clampf(i / float(n), 0.0, 1.0))
		if i == 0 or i == n + 1:
			var ev := InputEventScreenTouch.new(); ev.index = 0; ev.position = tf * p; ev.pressed = i == 0; Input.parse_input_event(ev)
		else:
			var ev := InputEventScreenDrag.new(); ev.index = 0; ev.position = tf * p; ev.relative = tf.basis_xform(p - last); Input.parse_input_event(ev)
		last = p; await get_tree().process_frame

func _ck(n: String, ok: bool) -> void: print(("OK  " if ok else "NG  ") + n)

# 設定頁與障礙物自動檢查
func _settest(dir: String) -> void:
	var find_s := func() -> HSlider:
		for c in K.taps: if c is HSlider and c.is_visible_in_tree(): return c
		return null
	if dir == "-": get_window().size = Vector2i(1560, 728); await get_tree().process_frame
	start_free(); await get_tree().create_timer(1.0).timeout
	open_menu(); await get_tree().process_frame
	for i in ui.menu.side.get_child_count():
		var t: Array = SettingsPage.TABS[i]; var tc: Vector2 = ui.menu.side.get_child(i).get_global_rect().get_center()
		await _drag(tc, tc, 1); await get_tree().process_frame; _ck("分頁 " + t[1], ui.menu.tab == t[0])
		if dir != "-": await _shot(dir, "set_" + t[0])
		var over: float = ui.menu.v.get_combined_minimum_size().y - ui.menuScroll.size.y
		print("    高 %d／可視 %d　寬 %d／%d" % [ui.menu.v.size.y, ui.menuScroll.size.y, ui.menu.v.get_combined_minimum_size().x, ui.menuScroll.size.x])
		_ck("寬度沒有超出 " + t[1], ui.menu.v.get_combined_minimum_size().x <= ui.menuScroll.size.x)
	# 直向滑過滑桿：要捲動，數值不能變
	ui.menu.open_tab("ctl"); for i in 3: await get_tree().process_frame
	var s: HSlider = find_s.call(); var c := s.get_global_rect().get_center(); var v0 := s.value
	await _drag(c, c + Vector2(3, -120)); await get_tree().process_frame
	_ck("直滑不改數值", s.value == v0); _ck("直滑會捲動", ui.menuScroll.scroll_vertical >= 60)
	fling = {}; ui.menuScroll.scroll_vertical = 0; for i in 2: await get_tree().process_frame
	c = s.get_global_rect().get_center()
	await _drag(c, c + Vector2(60, 2)); _ck("橫滑會調數值 %s→%s" % [v0, s.value], s.value > v0 and cfg.rate == s.value)
	for x in (["還原本頁預設值", "再按一次就還原"] if desktop else ["還原\n本頁", "再按\n確認"]):
		ui.menuScroll.scroll_vertical = 9999; await get_tree().process_frame; await _tap_text(x)
	_ck("還原預設", int(cfg.rate) == 80 and cfg["as"].size() == 6); ui.menuScroll.scroll_vertical = 0; await get_tree().process_frame
	await _tap_text("靈敏"); _ck("手感快選", int(cfg.rate) == 110 and int(cfg.expo) == 15)
	await _tap_text("標準")
	# 存檔再讀回來，選項仍然要亮著（JSON 讀回來的數字是小數）
	save(); _load_cfg(); ui.menu.refresh(); for i in 2: await get_tree().process_frame
	var lit := 0
	for t in K.taps: if t is PanelContainer and t.is_visible_in_tree() and ui.menuScroll.is_ancestor_of(t):
		var sb = t.get_theme_stylebox("panel"); if sb is StyleBoxFlat and sb.bg_color == K.ORANGE: lit += 1
	_ck("重開後三組選項都亮著（%d）" % lit, lit == 3)
	# 風向
	for w in [[0, Vector3(0, 0, 1)], [1, Vector3(1, 0, 0)], [2, Vector3(-1, 0, 0)], [3, Vector3(0, 0, -1)]]:
		cfg.wdir = w[0]; cfg.wind = 5; apply_wind(); _ck("風向 %d" % w[0], fm.wind.normalized().distance_to(w[1]) < 0.01)
	cfg.wdir = 1; game.mode = "exam"; apply_wind(); _ck("考照固定逆風", fm.wind.z > 4.9); game.mode = "free"; cfg.wdir = 0; cfg.wind = 2; apply_wind()
	# 遙控器快速設定：假的軸值
	ui.menu.open_tab("pad"); pad_axes = [0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]; pad_name = "測試"
	ui.menu.wiz = 0; ui.menu.wiz_hold = -1.0; ui.menu.wiz_base = pad_axes.duplicate(); ui.menu.refresh()
	for st in [[-1, 0.0, 1.9], [2, -1.0, 0.7], [2, 1.0, 0.3], [0, 1.0, 0.7], [0, 0.0, 0.3], [1, -1.0, 0.7], [1, 0.0, 0.3], [3, 1.0, 0.7], [3, 0.0, 0.3]]:
		if st[0] >= 0: pad_axes[st[0]] = st[1]
		var t0 := now_t
		while now_t - t0 < st[2]: pad_seen = now_t; await get_tree().process_frame
		if st[0] == 0 and st[1] == 1.0 and dir != "-": await _shot(dir, "set_wiz"); pad_seen = now_t
	print("    對應 ", cfg.map); _ck("快速設定", str(cfg.map.thr) == str([2, true]) and str(cfg.map.ail) == str([0, false]) and str(cfg.map.ele) == str([1, true]) and str(cfg.map.rud) == str([3, false]) and cfg.pad)
	cfg.pad = false; pad_axes = null; save()
	# 障礙物
	_menu_go()
	paused = true; var q := Quaternion.IDENTITY
	_ck("跑道淨空", range(-70, 71, 2).all(func(z): return [-6.0, 0.0, 6.0].all(func(x): return world.hit_plane(Vector3(x, 0.25, z), q, fm.hard, 0.2) == "")))
	# 五邊航線（30 m）和進場下滑道都不能有東西擋住
	var way := []
	for z in range(-160, 151, 3): way.append(Vector3(0, 30, z)); way.append(Vector3(-100, 30, z))
	for x in range(-100, 1, 3): way.append(Vector3(x, 30, -160)); way.append(Vector3(x, 30, 150))
	for i in 24: way.append(Vector3(Exam.C8.x + 80.0 * cos(i * TAU / 24), 30, Exam.C8.z + 80.0 * sin(i * TAU / 24)))
	for z in range(45, 200, 3): way.append(Vector3(0, 1.0 + (z - 45) * 0.12, z))
	_ck("考照航線淨空", way.all(func(p): return world.hit_plane(p, q, fm.hard, 0.2) == ""))
	# 找一個掃描到的障礙物，真的飛過去撞
	var v: Voxels = world.vox; var tgt := Vector3.INF
	var lay := v.nx * v.nz                                     # 至少再往上兩格都有東西，飛機飄高一點也撞得到
	for i in v.d.size() - 2 * lay:
		if v.d[i] == 0 or v.d[i + lay] == 0 or v.d[i + 2 * lay] == 0: continue
		var hc := v.o + Vector3(i % v.nx + 0.5, i / (v.nx * v.nz) + 0.5, (i / v.nx) % v.nz + 0.5) * v.cell
		if hc.y > 3.0 and hc.y < 6.0 and absf(hc.x) < 120.0 and absf(hc.z) < 120.0 and range(3, 26).all(func(k): return world.hit_plane(hc + Vector3(0, 0, k), q, fm.hard, 0.2) == "" and Terrain.height(hc.x, hc.z + k) < hc.y - 1.5): tgt = hc; break
	_ck("找得到障礙物", tgt != Vector3.INF)
	paused = false; reset_plane(true, {"x": tgt.x, "y": tgt.y + 0.4, "z": tgt.z + 22.0}); cfg.cam = 0; set_cam(0)
	var t1 := now_t
	while not fm.crashed and now_t - t1 < 5.0: await get_tree().process_frame
	_ck("飛向障礙物會墜機（%s）" % fm.crash_info, fm.crash_info.contains("障礙物") or fm.crash_info.contains("樹"))
	if dir != "-": await _shot(dir, "set_crash")
	# 選飛機頁：用竹田實景，飛機在 360 拍攝點正下方，關閉後飛行畫面要恢復
	go_home(); for i in 3: await get_tree().process_frame
	_ck("選飛機頁在實景裡", hangar.vp.world_3d == get_viewport().world_3d and get_viewport().disable_3d and Vector2(hangar.holder.global_position.x - Hangar.PANO.x, hangar.holder.global_position.z - Hangar.PANO.z).length() < 0.01)
	var clear := true
	for pl in planes:
		hangar.pick(pl.key)
		for i in 24: hangar.yaw = i * TAU / 24; hangar._aim(); clear = clear and world.vox.at(hangar.cam.position) == 0 and hangar.cam.position.y > Terrain.height(hangar.cam.position.x, hangar.cam.position.z) + 0.1
	_ck("繞一圈鏡頭不會撞進東西", clear)
	# 空拍機隊：點 C-130 就換成那架
	hangar.open_fleet(); for i in 3: await get_tree().process_frame
	if dir != "-": await _shot(dir, "set_fleet")
	var inside: bool = hangar.ui.fp.keys().all(func(k): return Rect2(0, 0, hangar.ui.fpn.position.x + 1.0, root.size.y).encloses(hangar.ui.fp[k][1].get_rect()))
	_ck("機隊 15 架都在畫面內", hangar.ui.fp.size() == planes.size() and inside)
	var fc: Vector2 = hangar.ui.fp["c130"][0].get_global_rect().get_center(); await _drag(fc, fc, 1); await get_tree().process_frame
	_ck("點機隊會換飛機", hangar.cur == "c130"); await _tap_text("就這架"); _ck("回到首頁", hangar.ui.page.visible and hangar.ui.name.text.begins_with("C-130"))
	# 時間與天氣
	await _tap_text("自己選天氣"); await get_tree().process_frame; await _tap_text("夜晚"); await get_tree().process_frame; await _tap_text("大雨"); await get_tree().process_frame
	_ck("自己選夜晚大雨", cfg.wx == "manual" and weather.night and weather.now.wet == 1.0 and hangar.nav != null and weather.rains.all(func(r): return r.visible))
	if dir != "-": await _shot(dir, "set_night")
	weather.data = {"t": weather.unix(), "temp": 24.0, "code": 61, "cloud": 0.9, "rain": 0.4, "wind": 4.0, "dir": 90.0, "gust": 6.0}
	await _tap_text("跟著竹田現在"); await get_tree().process_frame
	_ck("現場天氣：小雨、東風", hangar.ui.cond.text.begins_with("小雨　24") and hangar.ui.wind.text == "東風 4.0 m/s" and weather.now.wet > 0.3)
	hangar.close(); start_free(); _ck("現場的風吹到飛機", fm.wind.distance_to(Vector3(-4, 0, 0)) < 0.01 and absf(fm.gust - 0.5) < 0.01 and ui.wx.visible)
	game.mode = "exam"; apply_wind(); weather.refresh(); _ck("考照不受天氣影響", fm.wind.z > 1.9 and weather.now.base and weather.now.wet == 0.0); game.mode = "free"
	weather.data = {}; weather.refresh(); apply_wind(); _ck("沒資料時用設定的風", fm.wind.z > 1.9 and weather.now.wet == 0.0)
	_ck("電腦版沒有搖桿", sticks.L.el.visible != desktop); go_home()
	hangar.close(); _ck("關閉後恢復", not get_viewport().disable_3d and not hangar.is_open); start_free()
	# 自動維持順暢：連續卡就降級，順了 20 秒調回，調回又卡就不再試
	cfg.autoq = true; cfg.qual = 2; perf.q = -1; _apply_quality(); var r0 := get_viewport().scaling_3d_scale
	for i in 6: perf_step(0.6)
	var lv: int = perf.lv; _ck("卡頓會降級", lv == 3 and get_viewport().scaling_3d_scale < r0 and world.splat.px > 1.2)
	for i in 20: perf_step(1.0)
	_ck("順了會調回", perf.lv == lv - 1)
	for i in 2: perf_step(0.6)
	for i in 60: perf_step(1.0)
	_ck("調回又卡就停在順的那級", perf.lv == lv)
	cfg.autoq = false; _apply_quality(); _ck("關閉後回到原設定", is_equal_approx(get_viewport().scaling_3d_scale, r0)); cfg.autoq = true
	var us := Time.get_ticks_usec()
	for i in 2000: world.hit_plane(Vector3(i * 0.2, 5, 10), Quaternion.IDENTITY, fm.hard, 0.2)
	print("    碰撞檢查 %.1f 微秒／次" % ((Time.get_ticks_usec() - us) / 2000.0))
	cfg.stickSz = 130; cfg.stickA = 60; cfg.showFps = true; cfg.qual = 2; apply_settings(); reset_plane(true); set_cam(1); await get_tree().create_timer(1.0).timeout
	if dir != "-": await _shot(dir, "set_hud")
	print("SETTEST END")

func _autotest(dir: String) -> void:
	if OS.get_environment("RCGD_FLOW") != "":
		# 教學第 1 課：照步驟推拉油門，應該完成並跳出完成對話框
		start_lesson(LESSONS[0])
		for t in [[0.9, 1.0], [0.0, 1.0], [0.0, 10.0], [0.3, 3.0], [0.0, 8.0]]:
			set_throttle_stick(t[0]); await get_tree().create_timer(t[1]).timeout
		await get_tree().create_timer(1.5).timeout
		print("第 1 課：", ui.dT.text if ui.dlg.visible else "沒有完成（%s）" % ui.tutT.text)
		if OS.get_environment("RCGD_FLOW") == "lesson": get_tree().quit(); return
		# 五邊練習：油門 55%、只靠航線轉彎輔助飛
		go_home(); start_exam(3 - 1)
		set_throttle_stick(0.55)
		var t0 := now_t
		while examiner.active and now_t - t0 < 150:
			await get_tree().create_timer(1.0).timeout
			if int(now_t - t0) % 10 == 0: print("  %ds %s 高 %d 位置 (%d, %d) %s" % [int(now_t - t0), ui.tutT.text, roundi(fm.pos.y), roundi(fm.pos.x), roundi(fm.pos.z), fm.crash_info])
		await get_tree().create_timer(1.0).timeout
		print("五邊練習：", ui.dT.text if ui.dlg.visible else "未結束", " ", examiner.results)
		# 測驗模式整套：飛行前檢查對話框
		go_home(); start_exam(null)
		print("測驗：", ui.dT.text)
		# 自由模式 15 架都載入、空中飛 2 秒
		go_home()
		for p in planes:
			cfg.plane = p.key; start_free(); reset_plane(true)
			await get_tree().create_timer(2.0).timeout
			print("  ", p.key, " 空速 %d km/h 高 %d %s" % [roundi(fm.airspeed * 3.6), roundi(fm.pos.y), fm.crash_info])
			go_home()
		get_tree().quit(); return
	if OS.get_environment("RCGD_HANGAR") != "":
		for k in ["f104", "trainer"]:
			cfg.plane = k; go_home(); await get_tree().create_timer(2.0).timeout; await _shot(dir, "h_" + k); hangar.close()
		start_free(); await get_tree().create_timer(1.5).timeout; await _shot(dir, "h_fly")
		get_tree().quit(); return
	if OS.get_environment("RCGD_LOOK") != "":          # 各種時間、天氣的截圖
		var base := Time.get_unix_time_from_datetime_string("2026-12-31T00:00:00") - 28800
		var J := {"dusk": [17.2, 1, 0.5, 0.0, 315.0, 3.2, 22], "noon": [11.5, 0, 0.1, 0.0, 45.0, 2.4, 25], "rain": [15.0, 63, 1.0, 1.0, 0.0, 5.6, 20], "night": [19.6, 0, 0.1, 0.0, 45.0, 1.8, 19], "cloud": [14.0, 3, 1.0, 0.0, 45.0, 4.0, 23], "partly": [10.0, 2, 0.5, 0.0, 45.0, 3.0, 23], "fog": [7.0, 45, 0.9, 0.0, 0.0, 1.0, 17]}
		for k in OS.get_environment("RCGD_LOOK").split(","):
			var j: Array = J[k]; weather.clock = base + j[0] * 3600.0
			weather.data = {"t": weather.clock, "code": j[1], "cloud": j[2], "rain": j[3], "dir": j[4], "wind": j[5], "gust": j[5] * 1.4, "temp": float(j[6])}
			go_home(); weather.refresh(true); for i in 3: await get_tree().process_frame
			await _shot(dir, "home_" + k)
			start_free(); set_cam(1); reset_plane(true, {"x": 0.0, "y": 3.5, "z": -20.0, "heading": 1.35}); for i in 2: await get_tree().process_frame
			await _shot(dir, "fly_" + k)
		cfg.wx = "manual"; go_home(); await _shot(dir, "home_manual"); hangar.pick("f104"); hangar.open_fleet(); await _shot(dir, "fleet"); hangar.close()
		cfg.plane = "f104"; start_free(); set_cam(1); reset_plane(true, {"x": 0.0, "y": 3.5, "z": -20.0, "heading": 1.35}); await _shot(dir, "fly_f104")
		open_menu(); ui.menu.open_tab("env"); await _shot(dir, "menu_env"); go_home(); show_screen("tutList"); await _shot(dir, "tut"); start_lesson(LESSONS[0]); await _shot(dir, "lesson"); go_home(); show_screen("examList"); await _shot(dir, "exam")
		get_tree().quit(); return
	if OS.get_environment("RCGD_TUNE") != "":
		start_free(); await get_tree().create_timer(1.5).timeout; await _shot(dir, "t_fly")
		if desktop: await _tap_text("微調")
		else: open_tune()
		await _shot(dir, "t_page"); await _tap_text("氣動力"); await _shot(dir, "t_page2"); await _tap_text("機體")
		ui.tuneScroll.scroll_vertical = 0; await get_tree().process_frame
		for i in 10: await _tap_text("＋")
		await get_tree().create_timer(0.5).timeout; ui.tuneScroll.scroll_vertical = 0; await _shot(dir, "t_changed"); await _tap_text("動力"); await _shot(dir, "t_page3"); print("調整 ", cfg.tune); _tune_copy(); await _tap_text("套用並返回" if desktop else "套用\n返回"); print("微調後質量 ", fm.spec.mass, " 引擎 ", fm is JsbModel)
		await _shot(dir, "t_after"); await _tap_text("選單"); await _shot(dir, "t_menu"); await _tap_text("微調" if desktop else "參數微調"); await _shot(dir, "t_from_menu"); await _tap_text("套用並返回" if desktop else "套用\n返回")
		_menu_go(); reset_plane(true, {"y": 12.0, "x": 0.0, "z": 20.0}); cfg.cam = 0; set_cam(0); cfg.fmode = "manual"
		fm.q = Quaternion(Vector3(1, 0, 0), -0.8); fm.vel = fm.q * Vector3(0, 0, -14)
		await get_tree().create_timer(1.6).timeout; await _shot(dir, "t_crash"); print("墜機 ", fm.crash_info, " 碎片 ", debris.size())
		for dd in debris: if dd.get("body", false): print("  碎片高度 %.2f 速度 %.2f" % [dd.n.position.y, dd.n.linear_velocity.length()])
		get_tree().quit(); return
	if OS.get_environment("RCGD_THUMBS") != "":
		# 重拍選飛機頁的縮圖（528×248，再縮小一半放進 textures/thumbs）
		cfg.qual = 1; _apply_quality(); go_home(); hangar.set_process(false); hangar.vp.size = Vector2i(528, 248); hangar.vp.scaling_3d_scale = 1.0
		var jobs := []
		for p in planes: if p.key != "trainer": jobs.append([p.key, p.key, 0])
		for i in paints.size(): jobs.append(["trainer", "trainer_%d" % i, i])
		for j in jobs:
			cfg.paint = paints[j[2]].key; hangar.cur = ""; hangar.pick(j[0]); hangar.slide = 0.0
			hangar._frame(spec_of(j[0]), 528.0 / 248.0, 0.08, 0.92, 0.12, 0.92); world.splat.jump(hangar._view())
			for k in 3: await get_tree().process_frame
			hangar.vp.get_texture().get_image().save_png("%s/%s.png" % [dir, j[1]]); print("thumb ", j[1])
		get_tree().quit(); return
	if OS.get_environment("RCGD_SPLAT") != "":
		cfg.wind = 0; apply_wind()
		start_free(); set_cam(1); print("3DGS：", world.splat.n if world.splat else 0, " 片，排序 ", world.splat.sort_ms if world.splat else 0.0, " ms")
		await get_tree().create_timer(1.0).timeout; paused = true; await _shot(dir, "s_ground")
		for v in [["s_air", {"x": 0.0, "y": 12.0, "z": 30.0}], ["s_high", {"x": 40.0, "y": 30.0, "z": 90.0, "heading": 0.6}], ["s_far", {"x": 60.0, "y": 25.0, "z": 60.0, "heading": 0.9}]]:
			paused = false; reset_plane(true, v[1]); set_cam(0); await get_tree().create_timer(0.7).timeout; paused = true; await _shot(dir, v[0])
			paused = false; set_cam(1); await get_tree().create_timer(0.2).timeout; paused = true; await _shot(dir, v[0] + "_gnd")
		if world.splat: print("排序 ", world.splat.sort_ms, " ms")
		paused = false; open_menu(); await _shot(dir, "s_menu")
		start_lesson(LESSONS[0]); await get_tree().create_timer(0.6).timeout; await _shot(dir, "s_lesson"); start_exam(0); await get_tree().create_timer(1.0).timeout; await _shot(dir, "s_exam"); start_exam(2); await get_tree().create_timer(3.0).timeout; await _shot(dir, "s_pattern"); print("標線 ", world.marks.visible)
		get_tree().quit(); return
	if OS.get_environment("RCGD_SET") != "": await _settest(dir); get_tree().quit(); return
	if OS.get_environment("RCGD_QUICK") != "":
		start_free(); await get_tree().create_timer(1.0).timeout; await _shot(dir, "q_ground")
		reset_plane(true, {"x": -100.0, "y": 30.0, "z": -60.0, "heading": PI}); await get_tree().create_timer(1.0).timeout; await _shot(dir, "q_air")
		get_tree().quit(); return
	await _shot(dir, "home")
	await _tap_text("自由模式"); await _shot(dir, "hangar")
	await _tap_text("開始飛行"); await get_tree().create_timer(1.5).timeout; await _shot(dir, "fly_ground")
	await _tap_text("選單"); await _shot(dir, "menu"); await _tap_text("主畫面"); await _tap_text("新手教學"); await _shot(dir, "tutlist")
	await _tap_text("控制馬達推力"); await _shot(dir, "dialog")
	await _tap_text("開始練習"); await get_tree().create_timer(1.5).timeout; await _shot(dir, "lesson")
	await _tap_text("選單"); await _tap_text("主畫面"); await _tap_text("考照練習"); await _shot(dir, "examlist")
	await _tap_text("完整術科測驗"); await _shot(dir, "examdlg")
	ui.dlgScroll.scroll_vertical = 99999; await get_tree().process_frame; await _tap_text("開始測驗"); await _shot(dir, "precheck")
	for t in Exam.PRE_CHECK: await _tap_text(t)
	await _tap_text("完成檢查"); await get_tree().create_timer(2.0).timeout; await _shot(dir, "exam")
	await _tap_text("選單"); await _tap_text("主畫面"); await _tap_text("考照練習"); await get_tree().process_frame; ui.examList.get_child(1).scroll_vertical = 9999; await get_tree().process_frame; await _tap_text("高度保持五邊飛行"); await _tap_text("開始練習")
	await get_tree().create_timer(3.0).timeout; await _shot(dir, "practice")
	cfg.cam = 0; set_cam(0); await get_tree().create_timer(1.0).timeout; await _shot(dir, "chase")
	print("practice: ", fm.airspeed, " ", fm.pos, " ", fm.crash_info, " RA ", RA)
	get_tree().quit()

# ================= 自動更新提示（只在主畫面或機庫顯示，飛行中不打擾）=================
var upd: Updater
var upd_hidden := ""
var upd_t := 0.0
func _build_upd() -> void:
	upd = Updater.new(); add_child(upd)
	var cd := K.card(root, K.sbox(Color(0.047, 0.07, 0.1, 0.92), 14, Color(1, 1, 1, 0.16), 1, Vector4(8, 10, 8, 16)))
	ui.upd = cd[0]; cd[0].visible = false
	var h := K.hbox(cd[1], 10)
	ui.updT = K.lbl(h, "", 14); ui.updT.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ui.updB = K.go_btn(h, "", func(): _upd_go(), 34, 14)
	ui.updB[0].custom_minimum_size.x = 84
	var x := K.lbl(h, "✕", 15, false, Color("aaaabb")); x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; x.custom_minimum_size = Vector2(24, 34)
	K.tap(x, func(): upd_hidden = upd.state + str(upd.latest); ui.upd.visible = false)

func _upd_go() -> void:
	if upd.state == "shell": OS.shell_open(upd.url)
	elif upd.state == "ready":
		if desktop: OS.set_restart_on_exit(true)
		get_tree().quit()

func upd_tick(dt: float) -> void:
	upd_t += dt
	if upd_t < 0.5: return
	upd_t = 0.0
	var idle: bool = ui.home.visible or hangar.is_open
	var t := ""; var b := ""
	match upd.state:
		"shell": t = "App 有新版，需要安裝一次"; b = "下載"
		"downloading": t = "正在下載新版 v%d… %d%%" % [upd.latest, roundi(100.0 * upd.done_bytes() / max(1, upd.size))]
		"ready": t = "新版 v%d 已下載，下次開啟自動套用" % upd.latest; b = "重新開啟"
	var show := t != "" and idle and upd_hidden != upd.state + str(upd.latest)
	ui.upd.visible = show
	if not show: return
	ui.updT.text = t; ui.updB[1].text = b; ui.updB[0].visible = b != ""
	var sz: Vector2 = ui.upd.get_combined_minimum_size()
	ui.upd.size = sz; ui.upd.position = Vector2(root.size.x - sz.x - 20 - safe.y, 62)
