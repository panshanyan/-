# 場景：竹田飛行場實景（空拍掃描的 3DGS、正射影像地面、360 度實拍天空）＋教學與考照用的標線
class_name World
extends Node3D

const SITE := "zhutian3d"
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

func build(site_key: String, hi: bool) -> void:
	site = site_key
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/world_%s.json" % site))
	Terrain.use_site(site); vox = Voxels.load_site(site)
	runway_w = info.get("runway_w", 15.0)
	var pe: Array = info.get("pilot", [PILOT_STD.x, PILOT_STD.y, PILOT_STD.z]); PILOT = Vector3(pe[0], pe[1], pe[2])
	start_z = info.get("start_z", 50.0); obst = info.get("obst", [])
	# 天空、環境光、霧
	var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = SKY_PANO; sm.shader = sh
	sm.set_shader_parameter("pano", load("res://data/ortho/sky.jpg"))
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
	sun.shadow_enabled = hi; sun.shadow_blur = 1.0; sun_near(false)
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	_build_splat()
	_build_marks()

# 選飛機頁只照顧眼前一架：單段陰影、短距離，機身上才不會有雜點
func sun_near(on: bool) -> void:
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if on else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 9.0 if on else 60.0
	sun.shadow_bias = 0.05 if on else 0.015; sun.shadow_normal_bias = 1.5 if on else 0.8

# 3DGS 場地：真實掃描的場景＋外圍用公式地形補滿
func _build_splat() -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR; env.tonemap_exposure = 1.0      # 照片顏色照原樣顯示
	splat = Splats.new(); add_child(splat)
	if not splat.setup(site, L_SPLAT): splat.queue_free(); splat = null
	splat_pip = Splats.new(); add_child(splat_pip)
	if not splat_pip.setup(site, L_SPLAT_PIP): splat_pip.queue_free(); splat_pip = null
	_splat_ground(); _ortho()
	_horizon()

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

func splat_tick(c: Camera3D, aspect: float, pc: Camera3D, pip_aspect: float) -> void:
	if splat: splat.tick(Splats.view_of(c, aspect))
	if splat_pip and pc: splat_pip.tick(Splats.view_of(pc, pip_aspect))

# 教學與考照的場地標線（掃描的跑道上沒有）：中線、兩端起飛線（距中線 30 m）、4 m 寬主輪範圍線、8 字交叉點角錐、風向袋
var marks: Node3D
func _build_marks() -> void:
	marks = Node3D.new(); marks.visible = false; add_child(marks)
	var mat := func(c: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new(); m.albedo_color = c; m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.disable_fog = true; m.cull_mode = BaseMaterial3D.CULL_DISABLED; return m
	var flat := func(w: float, l: float, m: Material, x: float, z: float) -> void:
		var pm := PlaneMesh.new(); pm.size = Vector2(w, l)
		var mi := MeshInstance3D.new(); mi.mesh = pm; mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(x, Terrain.height(x, z) + 0.05, z); marks.add_child(mi)
	var white: Material = mat.call(Color("f4f4f4")); var yel: Material = mat.call(Color("ffc928"))
	flat.call(runway_w, 0.35, mat.call(Color("ff4d3a")), 0.0, PILOT_Z)
	for s in [-1.0, 1.0]:
		flat.call(runway_w, 0.3, white, 0.0, PILOT_Z + s * 30.0)
		for z in range(-68, 68, 6): flat.call(0.12, 3.0, yel, s * 2.0, z + 1.5)
	var add := func(m: Mesh, c: Color, p: Vector3, par: Node3D) -> MeshInstance3D:
		var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = mat.call(c); mi.position = p; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; par.add_child(mi); return mi
	var cone := CylinderMesh.new(); cone.top_radius = 0.0; cone.bottom_radius = 0.35; cone.height = 0.8
	add.call(cone, Color("ff6d00"), Vector3(PILOT_X - 50.0, Terrain.height(PILOT_X - 50.0, PILOT_Z) + 0.4, PILOT_Z), marks)
	var sx := -14.0; var sz := -30.0; var sy := Terrain.height(sx, sz)
	var pole := CylinderMesh.new(); pole.top_radius = 0.05; pole.bottom_radius = 0.07; pole.height = 6.0
	add.call(pole, Color("d0d0d0"), Vector3(sx, sy + 3.0, sz), marks)
	sock = Node3D.new(); sock.position = Vector3(sx, sy + 5.9, sz); marks.add_child(sock)
	for i in 5:                                             # 橘白相間，沿 +Z 往外變細
		var c := CylinderMesh.new(); c.bottom_radius = 0.32 - i * 0.035; c.top_radius = 0.32 - (i + 1) * 0.035; c.height = 0.44
		var mi: MeshInstance3D = add.call(c, Color("ff5a12") if i % 2 == 0 else Color("f7f7f7"), Vector3(0, 0, 0.22 + i * 0.44), sock)
		mi.rotation.x = PI / 2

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
var solids: Array = []         # 額外加上的建物、桿子：{inv, box, c, r, name}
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
