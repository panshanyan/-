# Godot 版小樣品：F-104、同一套飛行物理與地形，用來和網頁版比較順暢度
extends Node3D

const PILOT := Vector3(16, 1.7, 0)            # 地面操作者位置（和網頁版相同）
const SUN_DIR := Vector3(-0.45, 0.72, 0.53)

var fm: FlightModel
var plane: Node3D
var pivots := []                               # [節點, 轉軸, 類型, 左右]
var gear: Node3D
var cam: Camera3D
var cam_mode := 0                              # 0 追機、1 地面操作者
var chase_pos := Vector3.ZERO
var stab := true
var thr := 0.0
var crash_t := 0.0
var ui: Dictionary = {}
var sticks: Array = []
var keys := {"thr": 0.0}

func _ready() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/f104.json"))
	fm = FlightModel.new(data)
	_env(); _terrain(); _runway(); _trees(); _plane(); _camera(); _ui()
	_start_ground()
	var shot := OS.get_environment("RCGD_SHOT")
	if shot != "": _autotest(shot)

# 本機測試：起飛截圖、空中兩種視角截圖，印出狀態後結束（設定環境變數 RCGD_SHOT=輸出資料夾）
func _autotest(dir: String) -> void:
	await get_tree().create_timer(1.0).timeout
	var box := AABB(); var first := true; var stack: Array = [plane]
	while stack.size():
		var c = stack.pop_back(); stack.append_array(c.get_children())
		if c is MeshInstance3D:
			var b: AABB = c.global_transform * c.get_aabb(); box = b if first else box.merge(b); first = false
	print("plane AABB ", box, " plane pos ", plane.global_position)
	thr = 1.0; sticks_reset(1.0)
	await get_tree().create_timer(5.0).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/takeoff.png")
	print("takeoff ", fm.airspeed, " ", fm.agl, " ", fm.crash_info)
	_start_air()
	await get_tree().create_timer(3.0).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/air_chase.png")
	cam_mode = 1
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/air_ground.png")
	print("air ", fm.airspeed, " ", fm.agl, " ", fm.crash_info, " | ", _shown)
	get_tree().quit()

# ---------- 天空、光、霧 ----------
func _env() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.30, 0.52, 0.86); sky_mat.sky_horizon_color = Color(0.74, 0.84, 0.94)
	sky_mat.ground_horizon_color = Color(0.70, 0.78, 0.84); sky_mat.ground_bottom_color = Color(0.35, 0.40, 0.36)
	sky_mat.sun_angle_max = 20.0
	var sky := Sky.new(); sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_exposure = 1.0
	env.fog_enabled = true; env.fog_light_color = Color(0.74, 0.82, 0.90); env.fog_density = 0.0006; env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	var sun := DirectionalLight3D.new()
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized(), Vector3.UP)
	sun.light_energy = 1.25; sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 140.0; sun.shadow_bias = 0.03
	sun.name = "Sun"; add_child(sun)

# ---------- 地形：中央細、外圍粗的格網，頂點色做草地深淺與山色 ----------
func _terrain() -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xs := []                                         # 不等距格線：中央 6 m，外圍放大到約 60 m
	var x := 0.0; var step := 6.0
	while x < 2600.0:
		xs.append(x); x += step; step = min(60.0, step * (1.03 if x > 300.0 else 1.0))
	var line := []
	for i in range(xs.size() - 1, 0, -1): line.append(-xs[i])
	line.append_array(xs)
	var noise := FastNoiseLite.new(); noise.frequency = 0.012; noise.seed = 7
	var N := line.size()
	for j in N:
		for i in N:
			var px: float = line[i]; var pz: float = line[j]
			var h := Terrain.height(px, pz)
			var nv := noise.get_noise_2d(px, pz) * 0.5 + 0.5
			var grass := Color(0.20, 0.36, 0.11).lerp(Color(0.33, 0.45, 0.15), nv)
			var rock := Color(0.42, 0.42, 0.36).lerp(Color(0.52, 0.5, 0.44), nv)
			var col := grass.lerp(rock, clamp((h - 70.0) / 120.0, 0.0, 1.0))
			st.set_color(col); st.set_uv(Vector2(px, pz) / 8.0); st.add_vertex(Vector3(px, h, pz))
	for j in N - 1:
		for i in N - 1:
			var a := j * N + i
			st.add_index(a); st.add_index(a + 1); st.add_index(a + N)
			st.add_index(a + 1); st.add_index(a + N + 1); st.add_index(a + N)
	st.generate_normals()
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true; mat.vertex_color_is_srgb = true; mat.roughness = 1.0
	var tex := NoiseTexture2D.new(); var tn := FastNoiseLite.new(); tn.frequency = 0.08
	tex.noise = tn; tex.seamless = true; tex.width = 256; tex.height = 256
	tex.color_ramp = Gradient.new(); tex.color_ramp.set_color(0, Color(0.78, 0.82, 0.74)); tex.color_ramp.set_color(1, Color(1.0, 1.0, 0.95))
	mat.albedo_texture = tex
	mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# ---------- 跑道（程式畫貼圖）＋操作者位置 ----------
func _runway() -> void:
	var W := 15.0; var L := 140.0
	var img := Image.create(240, 2240, false, Image.FORMAT_RGB8)
	var rnd := RandomNumberGenerator.new(); rnd.seed = 3
	for y in img.get_height():
		for xx in img.get_width():
			var g := 0.30 + rnd.randf() * 0.05
			img.set_pixel(xx, y, Color(g, g, g * 1.02))
	var white := Color(0.92, 0.92, 0.9)
	img.fill_rect(Rect2i(6, 0, 6, 2240), white); img.fill_rect(Rect2i(228, 0, 6, 2240), white)
	for y in range(80, 2160, 120): img.fill_rect(Rect2i(116, y, 8, 64), white)
	for s in [0, 1]:
		var y0 := 30 if s == 0 else 2240 - 30 - 90
		for b in 8: img.fill_rect(Rect2i(24 + b * 25, y0, 14, 90), white)
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new(); mat.albedo_texture = ImageTexture.create_from_image(img); mat.roughness = 0.95
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var pm := PlaneMesh.new(); pm.size = Vector2(W, L)
	var mi := MeshInstance3D.new(); mi.mesh = pm; mi.material_override = mat; mi.position.y = 0.04
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	var red := StandardMaterial3D.new(); red.albedo_color = Color(1, 0.3, 0.22); red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var rl := MeshInstance3D.new(); var rp := PlaneMesh.new(); rp.size = Vector2(W, 0.35); rl.mesh = rp; rl.material_override = red; rl.position = Vector3(0, 0.05, PILOT.z); add_child(rl)
	var pad := MeshInstance3D.new(); var pp := PlaneMesh.new(); pp.size = Vector2(8, 8); pad.mesh = pp
	var pm2 := StandardMaterial3D.new(); pm2.albedo_color = Color(0.55, 0.55, 0.52); pad.material_override = pm2; pad.position = Vector3(PILOT.x + 1, 0.035, PILOT.z); add_child(pad)

# ---------- 樹：一次繪製（MultiMesh）----------
func _trees() -> void:
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.12; trunk.bottom_radius = 0.16; trunk.height = 1.0; trunk.radial_segments = 5; trunk.rings = 1
	var crown := ConeMesh(1.0, 2.6, 7)
	var rnd := RandomNumberGenerator.new(); rnd.seed = 11
	var list := []
	while list.size() < 2600:
		var a := rnd.randf() * TAU; var r := 45.0 + pow(rnd.randf(), 0.7) * 900.0
		var p := Vector3(cos(a) * r, 0, sin(a) * r * 1.2)
		if abs(p.x) < 30 and abs(p.z) < 110: continue
		if p.distance_to(PILOT) < 30: continue
		p.y = Terrain.height(p.x, p.z) - 0.1
		var s := 1.4 + rnd.randf() * 2.2
		var g := 0.8 + rnd.randf() * 0.45
		var b := Basis().rotated(Vector3.UP, rnd.randf() * TAU).scaled(Vector3(s, s * (0.85 + rnd.randf() * 0.4), s))
		list.append([b, p, Color(0.16 * g, 0.34 * g, 0.12 * g)])
	for part in [[trunk, Vector3(0, 0.5, 0), false], [crown, Vector3(0, 2.2, 0), true]]:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = part[0]
		mm.instance_count = list.size()
		for k in list.size():
			var it: Array = list[k]
			mm.set_instance_transform(k, Transform3D(it[0], it[1] + it[0] * part[1]))
			mm.set_instance_color(k, it[2] if part[2] else Color(0.33, 0.24, 0.16))
		var mat := StandardMaterial3D.new(); mat.vertex_color_use_as_albedo = true; mat.vertex_color_is_srgb = true; mat.roughness = 1.0
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.material_override = mat; add_child(mmi)

func ConeMesh(r: float, h: float, seg: int) -> Mesh:
	var c := CylinderMesh.new(); c.top_radius = 0.0; c.bottom_radius = r; c.height = h; c.radial_segments = seg; c.rings = 1
	return c

# ---------- 飛機：網頁版匯出的 F-104（含國軍塗裝與舵面轉軸）----------
func _plane() -> void:
	var scene: PackedScene = load("res://models/f104_rc.glb")
	plane = scene.instantiate(); add_child(plane)
	_find(plane)

func _find(n: Node) -> void:
	for c in n.get_children():
		var nm := String(c.name)
		if c.has_meta("extras") and c.get_meta("extras").has("axis"):
			var ex: Dictionary = c.get_meta("extras")
			pivots.append([c, Vector3(ex.axis[0], ex.axis[1], ex.axis[2]).normalized(), nm.substr(0, 3), ex.get("side", 1)])
		elif nm == "gear": gear = c
		_find(c)

func _update_plane() -> void:
	plane.global_transform = Transform3D(Basis(fm.q), fm.pos)
	var s := fm.surf
	for p in pivots:
		var ang := 0.0
		match p[2]:
			"ail": ang = -p[3] * s.ail * 20.0
			"sta": ang = -s.ele * 18.0
			"rud": ang = s.rud * 25.0
		p[0].quaternion = Quaternion(p[1], deg_to_rad(ang))
	if gear: gear.visible = fm.gear_k > 0.5

# ---------- 相機 ----------
func _camera() -> void:
	cam = Camera3D.new(); cam.fov = 55.0; cam.near = 0.05; cam.far = 4000.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # 相機每幀自己跟著插值後的飛機走
	add_child(cam)

func _process(dt: float) -> void:
	var t := plane.get_global_transform_interpolated()
	var p := t.origin
	if cam_mode == 0:
		var fwd := -t.basis.z; fwd.y = 0
		if fwd.length() < 0.1: fwd = Vector3(0, 0, -1)
		# 追機：固定距離跟在機尾，只有方向平滑轉動（不會越飛越落後）
		fwd = fwd.normalized()
		chase_pos = chase_pos.lerp(fwd, 1.0 - exp(-dt * 3.0)).normalized() if chase_pos != Vector3.ZERO else fwd
		cam.global_position = p - chase_pos * 4.2 + Vector3(0, 1.3, 0); cam.fov = 60.0
		cam.look_at(p + Vector3(0, 0.3, 0), Vector3.UP)
	else:
		cam.global_position = PILOT
		var d := PILOT.distance_to(p)
		cam.fov = clamp(rad_to_deg(2.0 * atan(6.0 / max(d, 1.0))) * 1.0, 18.0, 60.0)
		cam.look_at(p, Vector3.UP)
	_hud()

# ---------- 物理（每秒 120 次，畫面用插值補到螢幕更新率）----------
func _physics_process(dt: float) -> void:
	var L: Vector2 = sticks[0].value; var R: Vector2 = sticks[1].value
	var kb := Input.get_vector("ui_left", "ui_right", "ui_down", "ui_up")
	if Input.is_key_pressed(KEY_W): thr = min(1.0, thr + dt * 0.6)
	if Input.is_key_pressed(KEY_S): thr = max(0.0, thr - dt * 0.6)
	if sticks[0].active: thr = clamp(L.y * 0.5 + 0.5, 0.0, 1.0)
	var ctrl := {"thr": thr, "ail": clamp(R.x + kb.x, -1.0, 1.0), "ele": clamp(-R.y + kb.y, -1.0, 1.0), "rud": L.x, "stab": stab, "rate": 1.0, "assistLvl": 0.7, "assistStall": true, "assistCoord": true}
	fm.step(dt, ctrl)
	if fm.crashed:
		crash_t += dt
		if crash_t > 2.5: _start_ground()
	_update_plane()

func _start_ground() -> void:
	fm.reset(0, 40, 0); thr = 0.0; sticks_reset(0.0); crash_t = 0.0; chase_pos = Vector3.ZERO
	_update_plane(); plane.reset_physics_interpolation()

func _start_air() -> void:
	fm.reset(0, 60, 0)
	var tp: float = fm.trim.pitch
	fm.q = Basis.from_euler(Vector3(tp, 0, 0), EULER_ORDER_YXZ).get_rotation_quaternion()
	fm.pos.y = 40.0; fm.vel = Vector3(0, 0, -fm.spec.vref); fm.on_ground = false; fm.gear_k = 0.0
	thr = fm.trim.thr; fm.esc = thr
	for i in fm.eng_om.size(): fm.eng_om[i] = thr * 1500.0
	sticks_reset(thr); crash_t = 0.0; chase_pos = Vector3.ZERO
	_update_plane(); plane.reset_physics_interpolation()

func sticks_reset(t: float) -> void:
	if sticks.size(): sticks[0].set_throttle(t)

# ---------- 介面：搖桿、按鈕、效能顯示 ----------
func _ui() -> void:
	var layer := CanvasLayer.new(); add_child(layer)
	var root := Control.new(); root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(root)
	for side in [0, 1]:
		var s := TouchStick.new(); s.left = side == 0; s.throttle = side == 0
		s.set_anchors_preset(Control.PRESET_FULL_RECT); s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(s); sticks.append(s)
	var info := Label.new(); info.position = Vector2(16, 12); info.add_theme_font_size_override("font_size", 22)
	info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8)); info.add_theme_constant_override("outline_size", 6)
	root.add_child(info); ui.info = info
	var msg := Label.new(); msg.set_anchors_preset(Control.PRESET_CENTER_TOP); msg.position.y = 90; msg.add_theme_font_size_override("font_size", 34)
	msg.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8)); msg.add_theme_constant_override("outline_size", 8); root.add_child(msg); ui.msg = msg
	var bar := HBoxContainer.new(); bar.set_anchors_preset(Control.PRESET_TOP_RIGHT); bar.position = Vector2(-10, 10); bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bar.add_theme_constant_override("separation", 8); root.add_child(bar)
	var btn := func(t: String, f: Callable) -> Button:
		var b := Button.new(); b.text = t; b.add_theme_font_size_override("font_size", 22); b.custom_minimum_size = Vector2(0, 52); b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(f); bar.add_child(b); return b
	ui.res = btn.call("解析度 100%", _cycle_res)
	ui.sh = btn.call("陰影 開", _toggle_shadow)
	ui.fps = btn.call("幀率 自動", _cycle_fps)
	ui.cam = btn.call("視角 追機", func(): cam_mode = 1 - cam_mode; ui.cam.text = "視角 " + ("地面" if cam_mode == 1 else "追機"))
	ui.stab = btn.call("自穩 開", func(): stab = not stab; ui.stab.text = "自穩 " + ("開" if stab else "關"))
	btn.call("空中", _start_air)
	btn.call("重置", _start_ground)

var res_i := 0
func _cycle_res() -> void:
	res_i = (res_i + 1) % 3
	var sc: float = [1.0, 0.75, 0.5][res_i]
	get_viewport().scaling_3d_scale = sc
	ui.res.text = "解析度 %d%%" % int(sc * 100)

func _toggle_shadow() -> void:
	var sun: DirectionalLight3D = get_node("Sun"); sun.shadow_enabled = not sun.shadow_enabled
	ui.sh.text = "陰影 " + ("開" if sun.shadow_enabled else "關")

var fps_i := 0
func _cycle_fps() -> void:
	fps_i = (fps_i + 1) % 3
	Engine.max_fps = [0, 60, 30][fps_i]
	ui.fps.text = "幀率 " + ["自動", "60", "30"][fps_i]

var _acc := 0.0
var _frames := 0
var _worst := 0.0
var _shown := ""
func _hud() -> void:
	var dt := get_process_delta_time()
	_acc += dt; _frames += 1; _worst = max(_worst, dt)
	if _acc >= 0.5:
		var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_shown = "%d fps　最慢 %.1f ms　繪製 %d 次　GPU：%s" % [round(_frames / _acc), _worst * 1000.0, calls, RenderingServer.get_video_adapter_name()]
		_acc = 0.0; _frames = 0; _worst = 0.0
	ui.info.text = "%s\n空速 %d km/h　高度 %d m　油門 %d%%" % [_shown, round(fm.airspeed * 3.6), round(fm.agl), round(thr * 100)]
	ui.msg.text = ("墜機：" + fm.crash_info) if fm.crashed else ("失速！" if fm.stalled else "")
