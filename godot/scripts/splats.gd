# 3DGS（高斯潑濺）場景：手機也能跑的簡單做法
# - 每個 splat 是一片永遠面向鏡頭的橢圓，資料放在貼圖裡，頂點著色器算大小與方向
# - 由遠到近排序在背景執行緒做；用「到鏡頭的距離」排，所以原地轉頭（地面目視）不用重排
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

var pos: PackedVector3Array
var n := 0
var _mat: ShaderMaterial
var _tex: ImageTexture
var _task := -1
static var _busy := false      # 一次只排一個：大小窗同時排會佔滿背景執行緒
var _out: PackedByteArray
var _at := Vector3(1e9, 0, 0)
var _w := 1024
var _h := 0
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
	var fl := pb.to_float32_array(); var pv := PackedVector3Array(); pv.resize(c)
	for i in c: pv[i] = Vector3(fl[i * 4], fl[i * 4 + 1], fl[i * 4 + 2])
	d.pv = pv
	_cache.clear(); _cache[key] = d          # 只留目前場地
	return d

func setup(key: String, frac: float, layer: int) -> bool:
	var d := load_data(key)
	if d.is_empty(): return false
	n = int(d.n * frac); _w = d.w; _h = d.h
	pos = d.pv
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
	mm.instance_count = ceili(float(n) / BATCH)
	for i in mm.instance_count: mm.set_instance_transform(i, Transform3D.IDENTITY)
	mm.custom_aabb = AABB(Vector3(-600, -60, -600), Vector3(1200, 200, 1200))
	multimesh = mm; material_override = _mat; layers = layer
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return true

# 每格呼叫：鏡頭移動夠遠就在背景重排
func tick(c: Vector3) -> void:
	if _mat == null: return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
		_apply(); return                     # 讓另一個窗有機會排
	if _tex == null: _sort(c); _apply(); _at = c; return       # 第一次直接排好，避免閃一下
	if c.distance_to(_at) > 0.6 and not _busy:
		_at = c; _busy = true; _task = WorkerThreadPool.add_task(_sort.bind(c), false, "splat sort")

# 鏡頭跳到別的地方：馬上排好，不要閃一下亂的畫面
func jump(c: Vector3) -> void:
	if _mat == null or c.distance_to(_at) < 0.6: return
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
	_sort(c); _apply(); _at = c

func _apply() -> void:
	var im := Image.create_from_data(_w, _h, false, Image.FORMAT_RF, _out)
	if _tex == null: _tex = ImageTexture.create_from_image(im); _mat.set_shader_parameter("t_idx", _tex); _mat.set_shader_parameter("count", n)
	else: _tex.update(im)

# 子工作要用高優先：低優先名額很少（8 核只有 2 個），會被等待中的 _sort 自己佔滿而卡死
# 分塊並行算距離與寫回順序；中間的排序用內建（C++）
const CH := 6
var _keys: Array = []
var _all: PackedInt64Array
var _res: Array = []
func _key_part(q: int, c: Vector3) -> void:
	var a := n * q / CH; var b := n * (q + 1) / CH; var p := pos
	var k := PackedInt64Array(); k.resize(b - a)
	for i in range(a, b): k[i - a] = (int(4.0e8 - c.distance_squared_to(p[i]) * 256.0) << 22) | i
	_keys[q] = k

func _out_part(q: int) -> void:
	var a := n * q / CH; var b := n * (q + 1) / CH; var s := _all
	var o := PackedFloat32Array(); o.resize(b - a)
	for i in range(a, b): o[i - a] = s[i] & 0x3FFFFF
	_res[q] = o

func _sort(c: Vector3) -> void:
	var t0 := Time.get_ticks_usec()
	_keys = []; _keys.resize(CH); _res = []; _res.resize(CH)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_key_part.bind(c), CH, -1, true))
	_all = PackedInt64Array()
	for k in _keys: _all.append_array(k)
	_keys = []; _all.sort()
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_out_part, CH, -1, true))
	var o := PackedFloat32Array()
	for k in _res: o.append_array(k)
	_res = []; _all = PackedInt64Array(); o.resize(_w * _h)
	_out = o.to_byte_array()
	sort_ms = (Time.get_ticks_usec() - t0) / 1000.0

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _busy = false
