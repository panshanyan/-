# 場景：網頁版匯出的場地（竹田飛行場／標準練習場）＋天空、光、霧、雲
class_name World
extends Node3D

const PILOT_X := 16.0
const PILOT_Z := 0.0
const PILOT_STD := Vector3(16, 1.7, 0)
static var PILOT := PILOT_STD          # 飛手眼睛位置；3DGS 場地可在 world_*.json 另外指定
const SUN_DIR := Vector3(-0.45, 0.72, 0.53)
static var runway_w := 15.0

var trees: Array = []          # [x, z, y, h, s]（碰撞用）
var grid := {}                 # 20 m 方格 → 樹
var sock: Node3D
var sun: DirectionalLight3D
var env: Environment
var site := ""
var obst: Array = []           # 3DGS 場地的碰撞體：{name, x, z, r | hx, hz, y0, y1}
var vox: Voxels                # 3DGS 場地的掃描碰撞
var start_z := 50.0            # 地面起飛點
var splat: Splats              # 3DGS 大窗
var splat_pip: Splats          # 3DGS 小窗（鏡頭不同，要各自排序）
const L_SPLAT := 8
const L_SPLAT_PIP := 16

static func is_splat(k: String) -> bool: return FileAccess.file_exists("res://data/splat_%s.bin" % k)

# 3DGS 場地：360 度實拍天空（欄 0 = -Z，往 +X 增加；仰角 90 到 -1 度）
const SKY_PANO := """
shader_type sky;
uniform sampler2D pano : source_color, filter_linear_mipmap, repeat_enable;
void sky() {
	float az = atan(EYEDIR.x, -EYEDIR.z) / TAU;
	float el = degrees(asin(clamp(EYEDIR.y, -1.0, 1.0)));
	vec2 uv = vec2(az, clamp((90.0 - el) / 91.0, 0.0005, 0.9985));
	COLOR = textureLod(pano, uv, 0.0).rgb;
}
"""

const SKY_SHADER := """
shader_type sky;
uniform vec3 top : source_color = vec3(0.184, 0.435, 0.784);
uniform vec3 hor : source_color = vec3(0.839, 0.902, 0.949);
uniform vec3 below : source_color = vec3(0.78, 0.84, 0.88);
uniform vec3 sun_dir = vec3(-0.45, 0.72, 0.53);
uniform float gam = 2.2;
uniform float gain = 1.0;
void sky() {
	vec3 vp = EYEDIR;
	float h = max(vp.y, 0.0);
	vec3 c = mix(hor, top, pow(h, 0.5));
	c = mix(c, below, smoothstep(0.0, -0.08, vp.y));
	float s = max(dot(vp, normalize(sun_dir)), 0.0);
	c += vec3(1.0, 0.9, 0.7) * (pow(s, 600.0) * 4.0 + pow(s, 12.0) * 0.25 + pow(s, 3.0) * 0.06);
	COLOR = pow(c, vec3(gam)) * gain;
}
"""

func build(site_key: String, hi: bool) -> void:
	site = site_key
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/world_%s.json" % site))
	Terrain.use_site(site); vox = Voxels.load_site(site)
	runway_w = info.get("runway_w", 15.0 if site == "zhutian" else 12.0)
	var pe: Array = info.get("pilot", [PILOT_STD.x, PILOT_STD.y, PILOT_STD.z]); PILOT = Vector3(pe[0], pe[1], pe[2])
	start_z = info.get("start_z", 50.0); obst = info.get("obst", [])
	# 天空、環境光、霧（和網頁版顏色一致）
	var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = SKY_SHADER; sm.shader = sh
	if site == "zhutian3d" and ResourceLoader.exists("res://data/ortho/sky.jpg"): sh.code = SKY_PANO; sm.set_shader_parameter("pano", load("res://data/ortho/sky.jpg"))
	sm.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	sm.set_shader_parameter("gam", _ev("GAM", 2.2)); sm.set_shader_parameter("gain", _ev("GAIN", 1.0))
	var sky := Sky.new(); sky.sky_material = sm; sky.radiance_size = Sky.RADIANCE_SIZE_128
	env = Environment.new()
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.9, 0.95); env.ambient_light_energy = _ev("AMB", 0.5)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if _ev("NOREF", 0) > 0 else Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = int(_ev("TM", 3)) as Environment.ToneMapper; env.tonemap_exposure = _ev("EXPO", 1.05); env.tonemap_white = _ev("WHITE", 6.0)
	env.fog_enabled = true; env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color("c9dcea"); env.fog_depth_begin = 400.0; env.fog_depth_end = 3400.0; env.fog_depth_curve = 1.0
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new(); we.environment = env; add_child(we)
	sun = DirectionalLight3D.new(); sun.name = "Sun"
	sun.light_color = Color("fff1d6"); sun.light_energy = _ev("SUN", 1.05)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized(), Vector3.UP)
	sun.shadow_enabled = hi; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0; sun.shadow_bias = 0.015; sun.shadow_normal_bias = 0.8; sun.shadow_blur = 1.0
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	if is_splat(site): _build_splat(hi)
	else: _build_glb(hi)
	_build_clouds(info, hi)

# 一般場地：網頁版匯出的 GLB
func _build_glb(hi: bool) -> void:
	var scene: PackedScene = load("res://models/world_%s.glb" % site)
	var root := scene.instantiate(); add_child(root)
	var stack: Array = [root]
	var biggest: MeshInstance3D = null
	var bigsz := 0.0
	while stack.size():
		var n: Node = stack.pop_back(); stack.append_array(n.get_children())
		if n.name == "sock": sock = n
		if n is MeshInstance3D:
			var mi: MeshInstance3D = n
			var ex: Dictionary = mi.get_meta("extras") if mi.has_meta("extras") else {}
			if ex.has("mm"): _multimesh(mi, ex); continue
			var sz := mi.get_aabb().size.length()
			if sz > bigsz: bigsz = sz; biggest = mi
			for si in mi.mesh.get_surface_count():
				var sm2 = mi.mesh.surface_get_material(si)
				if sm2 is BaseMaterial3D: sm2.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if ex.has("lift"): mi.position.y *= 3.0          # 貼地鋪面：比網頁版多墊高一點，避免閃爍
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if hi else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_solids(root, biggest)
	# 地形：用頂點色染色，往下沉一點讓鋪面不閃
	if biggest:
		biggest.position.y -= 0.04
		for i in biggest.mesh.get_surface_count():
			var m = biggest.mesh.surface_get_material(i)
			if m is BaseMaterial3D:
				m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = false
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		biggest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _build_clouds(info: Dictionary, hi: bool) -> void:
	trees = info.trees
	for t in trees:
		var k := Vector2i(floori(t[0] / 20.0), floori(t[1] / 20.0))
		if not grid.has(k): grid[k] = []
		grid[k].append(t)
	var ctex: Texture2D = load("res://textures/cloud.png")
	var cmat := StandardMaterial3D.new()
	cmat.albedo_texture = ctex; cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; cmat.billboard_keep_scale = true; cmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if splat: cmat.render_priority = -20          # 雲在 3DGS 後面
	var cq := QuadMesh.new(); cq.size = Vector2(1, 1)
	var n_cl: int = info.clouds.size() if hi else 22
	if site == "zhutian3d" and ResourceLoader.exists("res://data/ortho/sky.jpg"): n_cl = 0          # 實拍天空已經有雲
	for i in n_cl:
		var c: Array = info.clouds[i]
		var mi := MeshInstance3D.new(); mi.mesh = cq; mi.material_override = cmat
		mi.position = Vector3(c[0], c[1], c[2]); mi.scale = Vector3(c[3], c[4], 1)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

# 3DGS 場地：真實掃描的場景＋外圍用公式地形補滿
func _build_splat(hi: bool) -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR; env.tonemap_exposure = 1.0      # 照片顏色照原樣顯示
	splat = Splats.new(); add_child(splat)
	if not splat.setup(site, 1.0 if hi else 0.45, L_SPLAT): splat.queue_free(); splat = null
	splat_pip = Splats.new(); add_child(splat_pip)
	if not splat_pip.setup(site, 0.4 if hi else 0.25, L_SPLAT_PIP): splat_pip.queue_free(); splat_pip = null
	if Terrain.hf_n > 0: _splat_ground(); _ortho()
	if site == "zhutian3d" and ResourceLoader.exists("res://data/ortho/far.jpg"): _horizon(); return
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hole := (Terrain.hf_n - 1) * 0.5 * Terrain.hf_cell - 8.0 if Terrain.hf_n > 0 else 0.0        # 中間改用實測地面
	var ring := [0.0, 40.0, 80.0, 120.0, 160.0, 200.0, 260.0, 330.0, 420.0, 540.0, 700.0, 900.0, 1200.0, 1600.0, 2200.0, 3200.0]
	var seg := 72
	for r in ring:
		for a in seg:
			var x: float = cos(a * TAU / seg) * r; var z: float = sin(a * TAU / seg) * r
			var g := 0.5 + 0.5 * sin(x * 0.021 + 2.0 * cos(z * 0.017))
			st.set_color(Color(0.16, 0.2, 0.1).lerp(Color(0.1, 0.17, 0.08), g).lerp(Color(0.2, 0.2, 0.17), clampf(1.0 - r / 130.0, 0.0, 1.0)))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(x, Terrain.height(x, z) - (30.0 if r * 1.05 < hole else (1.2 if r < 250.0 or hole > 0.0 and r < hole * 1.5 else 0.0)), z))
	for i in ring.size() - 1:
		for a in seg:
			var b := (a + 1) % seg; var u := i * seg; var v := (i + 1) * seg
			for k in [u + a, v + a, v + b, u + a, v + b, u + b]: st.add_index(k)
	var gm := StandardMaterial3D.new(); gm.vertex_color_use_as_albedo = true; gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = gm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)

# 掃描沒拍清楚的地方會有洞：在下面墊一層實測地面（顏色也取自掃描）
func _splat_ground() -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := Terrain.hf_n; var h := (n - 1) * 0.5
	for j in n:
		for i in n:
			var k := j * n + i
			st.set_color(Color8(Terrain.hf_col[k * 3], Terrain.hf_col[k * 3 + 1], Terrain.hf_col[k * 3 + 2]).srgb_to_linear())
			st.set_normal(Vector3.UP); st.set_uv(Vector2(i, j) * Terrain.hf_cell / 25.6)
			st.add_vertex(Vector3((i - h) * Terrain.hf_cell, Terrain.hf[k] - 0.25, (j - h) * Terrain.hf_cell))
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			for q in [a, a + 1, a + n, a + 1, a + n + 1, a + n]: st.add_index(q)
	var gm := StandardMaterial3D.new(); gm.vertex_color_use_as_albedo = true; gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	if site == "zhutian3d" and ResourceLoader.exists("res://data/ortho/grass.jpg"):
		gm.albedo_texture = load("res://data/ortho/grass.jpg"); gm.albedo_color = Color(1.75, 1.75, 1.75)      # 草紋（乘回大部分亮度）
		gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = gm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)

# 遠景：300 公尺外的田野平面＋一圈實拍地平線（影片畫面拼成）
func _horizon() -> void:
	var g := func(vs: PackedVector3Array, uv: PackedVector2Array, ix: PackedInt32Array, m: StandardMaterial3D) -> void:
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = ix
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.disable_fog = true
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC; m.texture_repeat = false
		var mi := MeshInstance3D.new(); mi.mesh = am; mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	var e := (Terrain.hf_n - 1) * 0.5 * Terrain.hf_cell; var s := 2600.0
	var vs := PackedVector3Array(); var uv := PackedVector2Array(); var ix := PackedInt32Array()
	for r in [[-s, -s, s, -e], [-s, e, s, s], [-s, -e, -e, e], [e, -e, s, e]]:
		var k := vs.size()
		for c in [[0, 1], [2, 1], [2, 3], [0, 3]]:
			var p := Vector3(r[c[0]], -0.25, r[c[1]]); vs.append(p); uv.append(Vector2(p.x, p.z) / (2.0 * s) + Vector2(0.5, 0.5))
		ix.append_array([k, k + 1, k + 2, k, k + 2, k + 3])
	var fm := StandardMaterial3D.new(); fm.albedo_texture = load("res://data/ortho/far.jpg"); g.call(vs, uv, ix, fm)
	var rad := 2500.0
	for h in 2:
		vs = PackedVector3Array(); uv = PackedVector2Array(); ix = PackedInt32Array()
		for a in 65:
			var t := (h + a / 64.0) * PI
			for q in 2:
				vs.append(Vector3(sin(t) * rad, 7.0 + rad * tan(deg_to_rad(6.0 if q == 0 else -2.0)), -cos(t) * rad)); uv.append(Vector2(a / 64.0, float(q)))
			if a < 64: ix.append_array([a * 2, a * 2 + 1, a * 2 + 2, a * 2 + 2, a * 2 + 1, a * 2 + 3])
		var m := StandardMaterial3D.new(); m.albedo_texture = load("res://data/ortho/hz_%d.png" % h); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED; m.render_priority = -15
		g.call(vs, uv, ix, m)

# 空拍正射影像地面：每塊 51.2 公尺，貼在實測高度上（近看也清楚，輪胎就壓在上面）
const ORTHO_T := 51.2
func _ortho() -> void:
	if not ResourceLoader.exists("res://data/ortho/g_0_0.jpg") or site != "zhutian3d": return
	var q := 32
	for j in 7:
		for i in 6:
			var tex: Texture2D = load("res://data/ortho/g_%d_%d.jpg" % [i, j])
			if tex == null: continue
			var x0 := -153.6 + i * ORTHO_T; var z0 := -204.8 + j * ORTHO_T
			var vs := PackedVector3Array(); var uv := PackedVector2Array(); var ix := PackedInt32Array(); var nm := PackedVector3Array()
			for b in q + 1:
				for a in q + 1:
					var x := x0 + ORTHO_T * a / q; var z := z0 + ORTHO_T * b / q
					vs.append(Vector3(x, Terrain.height(x, z), z)); uv.append(Vector2(float(a) / q, float(b) / q)); nm.append(Vector3.UP)
			for b in q:
				for a in q:
					var k := b * (q + 1) + a
					ix.append_array([k, k + 1, k + q + 1, k + 1, k + q + 2, k + q + 1])
			var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_NORMAL] = nm; arr[Mesh.ARRAY_INDEX] = ix
			var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var m := StandardMaterial3D.new(); m.albedo_texture = tex; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC; m.texture_repeat = false
			var mi := MeshInstance3D.new(); mi.mesh = am; mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)

func splat_tick(c: Vector3, pip: bool, pc: Vector3) -> void:
	if splat: splat.tick(c)
	if splat_pip and pip: splat_pip.tick(pc)

# 撞到樹或 3DGS 場地的建物：回傳名稱，沒撞到回傳空字串
func hit(p: Vector3) -> String:
	if tree_hit(p): return "樹"
	if vox:
		var vc := vox.at(p)
		if vc > 0: return Voxels.NAMES[vc]
	for o in obst:
		if p.y < o.y0 or p.y > o.y1: continue
		if o.has("r"):
			if Vector2(p.x - o.x, p.z - o.z).length() < o.r: return o.name
		elif absf(p.x - o.x) < o.hx and absf(p.z - o.z) < o.hz: return o.name
	return ""

# 整架飛機（機翼一條線、機身一條線）有沒有碰到樹或建物；move＝這一格飛了多遠，避免高速時穿過細桿
var solids: Array = []         # 一般場地的建物、桿子：{inv, box, c, r, name}
var _near: Array = []
var _near_p := Vector3(1e9, 0, 0)
func hit_plane(c: Vector3, q: Quaternion, hard: Array, move: float) -> String:
	if c.distance_squared_to(_near_p) > 9.0:
		_near_p = c; _near = solids.filter(func(s): return c.distance_to(s.c) < s.r + 7.0)
	var a := Vector3.ZERO; var b := Vector3.ZERO; var n := Vector3.ZERO; var t := Vector3.ZERO
	for h in hard:
		if h.x > a.x: a = Vector3(h.x, h.y, h.z)
		if h.x < b.x: b = Vector3(h.x, h.y, h.z)
		if h.z < n.z: n = Vector3(h.x, h.y, h.z)
		if h.z > t.z: t = Vector3(h.x, h.y, h.z)
	a = c + q * a; b = c + q * b; n = c + q * n; t = c + q * t
	for p in [c, a, b, n, t]:
		var s := hit(p)
		if s != "": return s
	if vox:
		var vs := vox.line(a, b)
		if vs == "": vs = vox.line(n, t)
		if vs != "": return vs
	var g := clampf(move * 0.5, 0.02, 0.25)
	for s in _near:
		var bx: AABB = s.box.grow(g)
		if bx.intersects_segment(s.inv * a, s.inv * b) or bx.intersects_segment(s.inv * n, s.inv * t): return s.name
	return ""

func _add_solids(root: Node3D, terrain: Node) -> void:
	var stack: Array = [root]
	while stack.size():
		var n: Node = stack.pop_back()
		if n == sock: continue                              # 風向袋會轉，只算桿子
		stack.append_array(n.get_children())
		if not n is MeshInstance3D or n == terrain or n.is_queued_for_deletion() or n.mesh == null: continue
		var ex: Dictionary = n.get_meta("extras") if n.has_meta("extras") else {}
		if ex.has("lift") or ex.has("mm"): continue
		var tf := Transform3D.IDENTITY; var k: Node = n
		while k is Node3D and k != self: tf = k.transform * tf; k = k.get_parent()
		var box: AABB = n.get_aabb(); var wb := tf * box
		if wb.end.y < 0.9 or wb.size.x > 100.0: continue    # 角錐、矮樁、水面不算
		var nm := "桿子" if maxf(wb.size.x, wb.size.z) < 0.5 and wb.size.y > 1.5 else ("建築物" if wb.size.y > 1.9 or wb.size.x > 6.0 else "障礙物")
		if wb.size.y < 0.1: nm = "圍欄"
		solids.append({"inv": tf.affine_inverse(), "box": box, "c": wb.get_center(), "r": wb.size.length() * 0.5, "name": nm})

func _multimesh(mi: MeshInstance3D, ex: Dictionary) -> void:
	var mats: Array = ex.mm
	var cols: Array = ex.get("mc", [])
	var n := mats.size() / 16
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = cols.size() > 0
	mm.mesh = mi.mesh; mm.instance_count = n
	for i in n:
		var e := mats.slice(i * 16, i * 16 + 16)
		var b := Basis(Vector3(e[0], e[1], e[2]), Vector3(e[4], e[5], e[6]), Vector3(e[8], e[9], e[10]))
		mm.set_instance_transform(i, Transform3D(b, Vector3(e[12], e[13], e[14])))
		if mm.use_colors: mm.set_instance_color(i, Color(cols[i * 3], cols[i * 3 + 1], cols[i * 3 + 2]))
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
	mmi.transform = mi.transform
	if mm.use_colors:
		for i in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(i)
			if m is BaseMaterial3D: m.vertex_color_use_as_albedo = true
	mi.get_parent().add_child(mmi)
	mi.queue_free()

func tree_hit(p: Vector3) -> bool:
	var k := Vector2i(floori(p.x / 20.0), floori(p.z / 20.0))
	for gx in range(k.x - 1, k.x + 2):
		for gz in range(k.y - 1, k.y + 2):
			for t in grid.get(Vector2i(gx, gz), []):
				var dx: float = p.x - t[0]; var dz: float = p.z - t[1]
				if dx * dx + dz * dz < pow(1.6 * t[4], 2) and p.y < t[2] + t[3]: return true
	return false

static func _ev(k: String, d: float) -> float:
	var v := OS.get_environment("RCGD_" + k)
	return float(v) if v != "" else d
