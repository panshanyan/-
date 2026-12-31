# 3DGS（高斯潑濺）場景：手機也能跑的簡單做法
# - 每個 splat 是一片永遠面向鏡頭的橢圓，資料放在貼圖裡，頂點著色器算大小與方向
# - 挑選與由遠到近排序在背景執行緒做：只畫視野內、投影夠大的（180 萬顆通常只需 10～40 萬顆，細節幾乎不變）
# - 只讀深度不寫深度：飛機會擋住後面的場景，前面的樹也會擋住飛機
class_name Splats
extends MultiMeshInstance3D

const BATCH := 128           # 一個 instance 畫 128 片，手機比較有效率
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform highp sampler2D t_pos : filter_nearest, repeat_disable;
uniform highp sampler2D t_ca : filter_nearest, repeat_disable;
uniform highp sampler2D t_cb : filter_nearest, repeat_disable;
uniform sampler2D t_col : filter_nearest, repeat_disable;
uniform highp sampler2D t_idx : filter_nearest, repeat_disable;
uniform int count = 0;
uniform float min_s = 0.0;                // 每公尺深度的最小投影尺寸：抽樣留下的小顆放大到這個大小，補回省掉的面積
// 時間與天氣（weather.gd 設定；每顆算一次就好）
uniform vec3 tint = vec3(1.0);
uniform float wet = 0.0;
uniform vec3 refl = vec3(0.6);
uniform vec3 fogc = vec3(0.6);
uniform float fog = 0.0;
varying flat vec4 v_col;
varying vec2 v_q;
void vertex() {
	int k = INSTANCE_ID * 128 + int(VERTEX.z + 0.5);
	vec2 c = VERTEX.xy;
	VERTEX = vec3(0.0, 0.0, 10.0);          // 預設：放到鏡頭後面（不畫）
	v_col = vec4(0.0); v_q = vec2(0.0);
	if (k < count) {
		int i = int(texelFetch(t_idx, ivec2(k & 1023, k >> 10), 0).r + 0.5);
		ivec2 t = ivec2(i & 1023, i >> 10);
		highp vec4 p = texelFetch(t_pos, t, 0);
		highp vec3 v = (VIEW_MATRIX * vec4(p.xyz, 1.0)).xyz;
		float d = -v.z;
		if (d > 0.35) {
			highp vec4 a = texelFetch(t_ca, t, 0) * 0.01;
			highp vec2 b = texelFetch(t_cb, t, 0).rg * 0.01;
			mat3 V = mat3(VIEW_MATRIX);
			mat3 S = mat3(vec3(a.x, a.y, a.z), vec3(a.y, a.w, b.x), vec3(a.z, b.x, b.y));
			mat3 C = V * S * transpose(V);
			// 投影到「每公尺深度」的平面：u = x/d、v = y/d
			vec3 j0 = vec3(1.0, 0.0, v.x / d) / d;
			vec3 j1 = vec3(0.0, 1.0, v.y / d) / d;
			vec3 c0 = C * j0; vec3 c1 = C * j1;
			float px = 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
			float raw = max(dot(j0, c0), 1e-12) * max(dot(j1, c1), 1e-12);
			float aa = px * px * 0.3;
			float A = dot(j0, c0) + aa; float D = dot(j1, c1) + aa; float B = dot(j0, c1);
			float g = clamp(min_s * min_s / max((sqrt(raw) + aa) * p.a, 1e-14), 1.0, 16.0); A *= g; D *= g; B *= g;
			float m = 0.5 * (A + D);
			float r = sqrt(max(0.25 * (A - D) * (A - D) + B * B, 1e-14));
			float l1 = m + r; float l2 = max(m - r, aa * 0.5);
			vec2 e = abs(B) > 1e-12 ? normalize(vec2(B, l1 - A)) : (A >= D ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
			float s1 = min(sqrt(l1), 0.45); float s2 = min(sqrt(l2), 0.45);
			vec2 off = (e * c.x * s1 + vec2(-e.y, e.x) * c.y * s2) * 2.7;
			vec2 uv = v.xy / d;
			if (max(abs(uv.x), abs(uv.y)) < 4.0) {
				VERTEX = v + vec3(off * d, 0.0);
				vec4 col = texelFetch(t_col, t, 0);
				v_col = vec4(mix(col.rgb / 12.92, pow((col.rgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), col.rgb)), p.a);
				if (wet > 0.0) {
					float mx = max(v_col.r, max(v_col.g, v_col.b)); float mn = min(v_col.r, min(v_col.g, v_col.b));
					float hard = smoothstep(0.45, 0.15, (mx - mn) / max(mx, 0.01)) * smoothstep(0.06, 0.2, mx) * smoothstep(0.45, 0.15, p.y);
					float gz = clamp((CAMERA_POSITION_WORLD.y - p.y) / d, 0.0, 1.0);
					v_col.rgb = mix(v_col.rgb * mix(1.0, 0.62, wet * hard) * tint, refl, wet * hard * (0.08 + 0.92 * pow(1.0 - gz, 4.0)) * 0.55);
				} else { v_col.rgb *= tint; }
				v_col.rgb = mix(v_col.rgb, fogc, fog * (1.0 - exp(-d / 160.0)));
				v_col.a *= smoothstep(0.35, 1.2, d);
				v_q = c * 2.7;
			}
		}
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	float r2 = dot(v_q, v_q);
	if (r2 > 7.3) discard;
	ALBEDO = v_col.rgb;
	ALPHA = v_col.a * exp(-0.5 * r2);
}
"""

static var _cache := {}       # 場地代號 → 貼圖與位置（大窗、小窗共用）

const CAP := 900000
var pos: PackedVector4Array
var total := 0                 # 場景總顆數
var n := 0                     # 這次畫幾顆
var cap := 500000
var px := 1.2
var _ord: PackedInt32Array
var _sz: PackedByteArray
var _cl: Array
var _v := {}
var _dirty := false
var _on := 0
var _oh := 0
var _mins := 0.0
var _mat: ShaderMaterial
var _tex: ImageTexture
var _task := -1
static var _busy := false      # 一次只排一個：大小窗同時排會佔滿背景執行緒
var _out: PackedByteArray
var _w := 1024
var sort_ms := 0.0

static func load_data(key: String) -> Dictionary:
	if _cache.has(key): return _cache[key]
	var f := FileAccess.open("res://data/splat_%s.bin" % key, FileAccess.READ)
	if f == null or f.get_buffer(4) != "RCSP".to_ascii_buffer(): push_warning("讀不到 3DGS 場景 " + key); return {}
	f.get_32()
	var c := f.get_32(); var w := f.get_32(); var h := f.get_32(); var px := w * h
	var pb := f.get_buffer(px * 16)
	var d := {"n": c, "w": w, "h": h}
	d.pos = ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBAF, pb))
	d.ca = ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBAH, f.get_buffer(px * 8)))
	d.cb = ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBAH, f.get_buffer(px * 8)))
	d.col = ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, f.get_buffer(px * 4)))
	d.pv = pb.to_vector4_array()
	_cells(key, d)
	_cache.clear(); _cache[key] = d          # 只留目前場地
	return d

# 切成 20 公尺方格，格內由大到小排；挑選時每格只要取前面一段
const CELL := 20.0
const HALF := 30                             # 方格範圍 ±600 m
static func _cell_part(q: int, d: Dictionary, parts: Array) -> void:
	var c: int = d.n; var a := c * q / CH; var b := c * (q + 1) / CH; var pv: PackedVector4Array = d.pv; var sz: PackedByteArray = d.sz
	var k := PackedInt64Array(); k.resize(b - a)
	for i in range(a, b):
		var p := pv[i]
		k[i - a] = ((clampi(int(p.z / CELL + HALF), 0, 2 * HALF - 1) * 2 * HALF + clampi(int(p.x / CELL + HALF), 0, 2 * HALF - 1)) << 32) | ((255 - sz[i]) << 24) | i
	parts[q] = k

static func _cells(key: String, d: Dictionary) -> void:
	d.sz = FileAccess.get_file_as_bytes("res://data/lod_%s.bin" % key).slice(4)          # 每顆的挑選等級：0.005 × 2^(等級/21) 公尺，已含隨機抽樣（tools/splat_lod.py）
	var parts := []; parts.resize(CH)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_cell_part.bind(d, parts), CH, -1, true))
	var k := PackedInt64Array()
	for p in parts: k.append_array(p)
	k.sort()
	var ord := PackedInt32Array(); ord.resize(d.n); var cl := []; var last := -1
	for i in int(d.n):
		var v := k[i]; ord[i] = v & 0xFFFFFF
		var id := v >> 32
		if id != last:
			if last >= 0: cl[-1][1] = i
			cl.append([i, d.n, Vector3((id % (2 * HALF) - HALF + 0.5) * CELL, 3.0, (id / (2 * HALF) - HALF + 0.5) * CELL)]); last = id
	d.ord = ord; d.cl = cl

# cap：最多畫幾顆；px：投影小於幾個像素的就不畫（1080 線為準）
func setup(key: String, layer: int) -> bool:
	var d := load_data(key)
	if d.is_empty(): return false
	total = d.n; _w = d.w
	pos = d.pv; _ord = d.ord; _sz = d.sz; _cl = d.cl
	_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = SHADER; _mat.shader = sh
	_mat.render_priority = -10               # 先畫場景，再畫飛機的螺旋槳等半透明零件
	for k in [["t_pos", d.pos], ["t_ca", d.ca], ["t_cb", d.cb], ["t_col", d.col]]: _mat.set_shader_parameter(k[0], k[1])
	var am := ArrayMesh.new(); var vs := PackedVector3Array(); var ix := PackedInt32Array()
	for q in BATCH:
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]: vs.append(Vector3(c.x, c.y, q))
		for o in [0, 1, 2, 0, 2, 3]: ix.append(q * 4 + o)
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_INDEX] = ix
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = am
	mm.instance_count = ceili(float(CAP) / BATCH)
	for i in mm.instance_count: mm.set_instance_transform(i, Transform3D.IDENTITY)
	mm.custom_aabb = AABB(Vector3(-600, -60, -600), Vector3(1200, 200, 1200))
	multimesh = mm; material_override = _mat; layers = layer
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return true

func set_detail(max_n: int, min_px: float) -> void:
	max_n = mini(max_n, CAP)
	if max_n == cap and is_equal_approx(min_px, px): return
	cap = max_n; px = min_px; _dirty = true

# 視野：位置、方向、圓錐半角（多留邊，轉頭時才不會露空）、焦距（像素，1080 線為準）
static func view_of(c: Camera3D, aspect: float) -> Dictionary:
	var tv := tan(deg_to_rad(c.fov) / 2)
	return {"c": c.global_position, "f": -c.global_basis.z, "h": minf(atan(tv * sqrt(1.0 + aspect * aspect)) + 0.26, PI), "F": 540.0 / tv}

func _moved(v: Dictionary) -> bool:
	if _dirty or _v.is_empty(): return true
	var c: Vector3 = v.c
	return c.distance_to(_v.c) > clampf(0.6 + (c.y - 2.0) * 0.08, 0.6, 3.0) or v.f.angle_to(_v.f) > 0.1 or v.F > _v.F * 1.25 or v.F < _v.F * 0.6

# 每格呼叫：鏡頭移動或轉動夠多就在背景重新挑選、排序
func tick(v: Dictionary) -> void:
	if _mat == null: return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
		_apply(); return                     # 讓另一個窗有機會排
	if _tex == null: _v = v; _dirty = false; _sort(v); _apply(); return       # 第一次直接排好，避免閃一下
	if not _busy and _moved(v):
		_v = v; _dirty = false; _busy = true; _task = WorkerThreadPool.add_task(_sort.bind(v), false, "splat sort")

# 鏡頭跳到別的地方：馬上排好，不要閃一下亂的畫面
func jump(v: Dictionary) -> void:
	if _mat == null or not _moved(v): return
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
	_v = v; _dirty = false; _sort(v); _apply()

func _apply() -> void:
	var im := Image.create_from_data(_w, _oh, false, Image.FORMAT_RF, _out)
	if _tex == null or _tex.get_height() != _oh: _tex = ImageTexture.create_from_image(im); _mat.set_shader_parameter("t_idx", _tex)
	else: _tex.update(im)
	n = _on; _mat.set_shader_parameter("count", n); _mat.set_shader_parameter("min_s", _mins); multimesh.visible_instance_count = ceili(float(n) / BATCH)

# 挑選：每個方格依距離決定「多小的不畫」；視野外只留大顆的墊底。回傳 [起點, 顆數]
func _pick(v: Dictionary, p: float) -> Array:
	var out := []; var c: Vector3 = v.c; var f: Vector3 = v.f; var h: float = v.h; var tot := 0
	for q in _cl:
		var e: Vector3 = q[2] - c; var l := e.length()
		var lim: float = p * maxf(l - 12.0, 3.0) / v.F
		if l > 16.0 and f.angle_to(e) > h + asin(16.0 / l): lim = maxf(lim * 5.0, 0.5)
		var k := ceili(21.0 * log(maxf(lim, 0.005) / 0.005) / log(2.0))          # 至少要這個等級
		var a: int = q[0]; var b: int = q[1]
		while a < b:
			var m := (a + b) >> 1
			if _sz[_ord[m]] >= k: a = m + 1
			else: b = m
		if a > q[0]: out.append(Vector2i(q[0], a - q[0])); tot += a - q[0]
	_on = tot
	return out

# 子工作要用高優先：低優先名額很少（8 核只有 2 個），會被等待中的 _sort 自己佔滿而卡死
# 分塊並行算距離與寫回順序；中間的排序用內建（C++）
const CH := 6
var _keys: Array = []
var _all: PackedInt64Array
var _res: Array = []
var _seg: Array = []
func _key_part(q: int, c: Vector3) -> void:
	var p := pos; var od := _ord; var c4 := Vector4(c.x, c.y, c.z, 0)
	var k := PackedInt64Array(); var m := 0
	for s in range(q, _seg.size(), CH): m += _seg[s].y
	k.resize(m); m = 0
	for s in range(q, _seg.size(), CH):
		var g: Vector2i = _seg[s]
		for j in range(g.x, g.x + g.y):
			var i := od[j]; var e := p[i]; e.w = 0.0
			k[m] = (int(4.0e8 - c4.distance_squared_to(e) * 256.0) << 22) | i; m += 1
	_keys[q] = k

func _out_part(q: int) -> void:
	var a := _on * q / CH; var b := _on * (q + 1) / CH; var s := _all
	var o := PackedFloat32Array(); o.resize(b - a)
	for i in range(a, b): o[i - a] = s[i] & 0x3FFFFF
	_res[q] = o

func _sort(v: Dictionary) -> void:
	var t0 := Time.get_ticks_usec(); var mx := cap; var p := px
	_seg = _pick(v, p)
	for i in 6:
		if _on <= mx: break
		p *= maxf(sqrt(float(_on) / mx), 1.05); _seg = _pick(v, p)
	while _on > mx: _on -= _seg.pop_back().y
	_mins = p / v.F
	_keys = []; _keys.resize(CH); _res = []; _res.resize(CH)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_key_part.bind(v.c), CH, -1, true))
	_all = PackedInt64Array()
	for k in _keys: _all.append_array(k)
	_keys = []; _all.sort()
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_out_part, CH, -1, true))
	var o := PackedFloat32Array()
	for k in _res: o.append_array(k)
	_res = []; _all = PackedInt64Array(); _oh = ceili(float(mx) / _w); o.resize(_w * _oh)
	_out = o.to_byte_array()
	sort_ms = (Time.get_ticks_usec() - t0) / 1000.0

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
