# 真實時間與天氣
#  - 時間：用台灣時間算竹田的太陽位置，天空、實景亮度、陽光方向跟著變；也可以自己選時段
#  - 天氣：讀 Open-Meteo（免金鑰，非商業使用，須標示出處）的竹田即時資料；沒有網路就用上次的，再沒有就當晴時多雲
#  - 天空只在變化時算一次、畫進貼圖，飛行中不增加負擔
class_name Weather
extends Node

const LAT := 22.585
const LON := 120.545
const URL := "https://api.open-meteo.com/v1/forecast?latitude=22.585&longitude=120.545&current=temperature_2m,weather_code,cloud_cover,precipitation,wind_speed_10m,wind_direction_10m,wind_gusts_10m&wind_speed_unit=ms&timezone=Asia%2FTaipei"
const CREDIT := "天氣資料：Open-Meteo.com"
const FILE := "user://weather.json"
const EVERY := 900.0            # 每 15 分鐘更新一次
const STALE := 10800.0          # 超過 3 小時的資料不再當成「現在」
const MAX_WIND := 10.0

const HOURS := [["清晨", 7.0], ["上午", 10.0], ["下午", 15.0], ["黃昏", 17.3], ["夜晚", 20.0]]
# 自己選的天氣：代號 → [名稱, 雲量, 雨, 霧]
const KINDS := {"clear": ["晴", 0.18, 0.0, 0.0], "partly": ["晴時多雲", 0.5, 0.0, 0.0], "cloudy": ["陰", 1.0, 0.0, 0.1], "fog": ["有霧", 0.8, 0.0, 0.6], "rain": ["下雨", 1.0, 0.65, 0.1], "storm": ["大雨", 1.0, 1.0, 0.2]}

const SKY := """
shader_type canvas_item;
uniform sampler2D pano : filter_linear, repeat_enable;
uniform vec3 zen; uniform vec3 hor; uniform vec3 glow; uniform vec3 cl_lit; uniform vec3 cl_dark; uniform vec3 pt = vec3(1.0);
uniform vec3 sund; uniform float cover = 0.5; uniform float stars = 0.0; uniform float photo = 0.0; uniform float haze = 0.0; uniform vec2 drift; uniform float disc = 1.0;
uniform vec3 moond; uniform float moon = 0.0;
float h(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0); return mix(mix(h(i), h(i + vec2(1.0, 0.0)), f.x), mix(h(i + vec2(0.0, 1.0)), h(i + vec2(1.0, 1.0)), f.x), f.y); }
float fbm(vec2 p) { float s = 0.0; float a = 0.5; for (int i = 0; i < 6; i++) { s += a * n2(p); p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 7.3; a *= 0.5; } return s; }
void fragment() {
	float az = UV.x * TAU; float el = radians(90.0 - UV.y * 91.0);
	vec3 dir = vec3(sin(az) * cos(el), sin(el), -cos(az) * cos(el));
	float up = clamp(dir.y, 0.0, 1.0);
	vec3 c = mix(hor, zen, pow(up, 0.55));
	float sd = max(dot(dir, sund), 0.0);
	c += glow * (pow(sd, 6.0) * 0.10 + pow(sd, 45.0) * 0.55) * (1.0 - 0.6 * cover);
	if (stars > 0.0) {
		vec2 g = vec2(UV.x * 520.0, UV.y * 130.0); vec2 id = floor(g); float r = h(id); vec2 o = vec2(h(id + 3.1), h(id + 8.7)) * 0.7 + 0.15;
		vec2 dd = (fract(g) - o) * vec2(max(cos(el), 0.15), 1.0) * vec2(TAU / 520.0, 1.588 / 130.0) * 90.0; float d = length(dd);
		c += vec3(0.9, 0.95, 1.0) * stars * step(0.90, r) * smoothstep(0.13, 0.0, d) * (r - 0.88) * 9.0 * smoothstep(0.03, 0.3, up);
	}
	float md = dot(dir, moond); c += vec3(0.95, 0.93, 0.85) * moon * (smoothstep(0.99985, 0.99992, md) + pow(max(md, 0.0), 900.0) * 0.18);
	c += glow * 3.0 * disc * smoothstep(0.99990, 0.99996, dot(dir, sund));
	vec2 q = dir.xz / (up + 0.13) * 0.9 + drift;
	float f = fbm(q); float f2 = fbm(q + sund.xz * 0.12);
	float k = smoothstep(1.0 - cover - 0.18, 1.0 - cover + 0.32, f + 0.12);
	vec3 cc = mix(cl_dark, cl_lit, clamp(0.5 + (f - f2) * 4.0 + (0.5 - f) * 0.7, 0.0, 1.0));
	c = mix(c, cc, k * smoothstep(-0.01, 0.10, up) * 0.95);
	c = mix(c, hor, haze * exp(-up * 7.0));
	c = pow(clamp(c, 0.0, 1.0), vec3(0.40));
	if (photo > 0.0) c = mix(c, texture(pano, vec2(UV.x, clamp(UV.y, 0.0005, 0.9985))).rgb * pt, photo);
	COLOR = vec4(c + (h(FRAGCOORD.xy) - 0.5) / 255.0, 1.0);
}
"""
const SKY_VIEW := """
shader_type sky;
uniform sampler2D tex : filter_linear, repeat_enable; uniform float n = 0.0;
void sky() {
	float el = degrees(asin(clamp(EYEDIR.y, -1.0, 1.0)));
	vec3 c = textureLod(tex, vec2(atan(EYEDIR.x, -EYEDIR.z) / TAU, clamp((90.0 - el) / 91.0, 0.001, 0.9985)), 0.0).rgb;
	COLOR = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)) + n * 0.0;
}
"""
const RAIN := """
shader_type canvas_item;
uniform float amt = 0.0; uniform float slant = 0.12; uniform vec3 col = vec3(0.8); uniform float asp = 2.0; uniform int layers = 4;
float h(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
void fragment() {
	float a = 0.0; float t = mod(TIME, 600.0);
	for (int i = 0; i < layers; i++) {
		float s = 26.0 + float(i) * 24.0; vec2 p = vec2(UV.x * asp + UV.y * slant, UV.y) * vec2(s, s * 0.17);
		p.x += float(i) * 3.7; float cx = floor(p.x); float ph = h(vec2(cx, float(i) * 7.0));
		p.y = p.y * (0.75 + 0.7 * ph) - t * (9.0 + 3.0 * ph + 3.0 * float(i)) - ph * 9.0;
		vec2 id = vec2(cx, floor(p.y)); vec2 f = fract(p); float r = h(mod(id, 997.0) + float(i) * 13.0);
		float w = 0.03 + 0.012 * float(i); float x = abs(f.x - 0.2 - 0.6 * h(mod(id, 991.0) + 5.0));
		a += step(r, amt * 0.8) * smoothstep(w, 0.0, x) * smoothstep(0.0, 0.5, f.y) * smoothstep(1.0, 0.8, f.y) * (0.30 - 0.05 * float(i));
	}
	COLOR = vec4(col, clamp(a, 0.0, 0.6));
}
"""
# 地平線照片：天空部分留給上面的天空，只保留樹林、鐵塔的暗部
const HZ := """
// 不用 blend_mul：手機的 Mobile 算圖器輸出會先除以 2，乘上去天空會變暗一半
shader_type spatial; render_mode unshaded, blend_mix, cull_disabled, fog_disabled, depth_draw_never;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable; uniform float fog = 0.0; uniform vec3 tint = vec3(1.0);
void fragment() {
	vec4 c = texture(tex, UV); float l = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	ALBEDO = c.rgb * tint; ALPHA = c.a * (1.0 - smoothstep(0.26, 0.55, l)) * (1.0 - fog);
}
"""
const GROUND := """
shader_type spatial; render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint = vec3(1.0); uniform float wet = 0.0; uniform vec3 refl; uniform vec3 fogc; uniform float fog = 0.0;
varying vec3 wp;
float h(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float n2(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h(i), h(i + vec2(1.0, 0.0)), f.x), mix(h(i + vec2(0.0, 1.0)), h(i + vec2(1.0, 1.0)), f.x), f.y); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = texture(tex, UV).rgb;
	vec3 v = wp - CAMERA_POSITION_WORLD; float d = length(v);
	if (wet > 0.0) {
		float mn = min(c.r, min(c.g, c.b)); float mx = max(c.r, max(c.g, c.b));
		float hard = smoothstep(0.45, 0.15, (mx - mn) / max(mx, 0.01)) * smoothstep(0.06, 0.2, mx);
		float pud = smoothstep(0.42, 0.62, n2(wp.xz * 0.22) * 0.6 + n2(wp.xz * 0.9) * 0.4);
		c *= mix(1.0, 0.62, wet * hard);
		c = mix(c * tint, refl, wet * hard * (0.08 + 0.92 * pow(1.0 - clamp(-v.y / d, 0.0, 1.0), 4.0)) * mix(0.30, 0.95, pud));
	} else { c *= tint; }
	ALBEDO = mix(c, fogc, fog * (1.0 - exp(-d / 160.0)));
}
"""

var app
var world
var http: HTTPRequest
var data := {}                 # 上次讀到的即時資料：{t, temp, code, cloud, rain, wind, dir, gust}
var state := "idle"            # idle / loading / ok / offline
var now := {}                  # 目前畫面用的條件：{hour, kind, cover, wet, fog, live, base}
var el := 40.0                 # 太陽仰角
var night := false
var online := true             # 自動測試時不連網
var clock = null               # 測試用：固定「現在」的 unix 秒
var _t := 0.0
var _next := 0.0
var _key := ""
var vp: SubViewport
var sm: ShaderMaterial         # 畫進貼圖的天空
var sv: ShaderMaterial         # 場景用的天空
var mats := []
var grounds := []
var hzs := []
var hzc := []
var rains := []
var _bump := 0.0
var _flash := 0.0
var _bolt := 8.0

signal changed

func setup(a) -> void:
	app = a; world = a.world
	online = OS.get_environment("RCGD_SHOT") == "" or OS.get_environment("RCGD_WX") == "live"
	vp = SubViewport.new(); vp.disable_3d = true; vp.size = Vector2i(4096, 1024) if a.desktop else Vector2i(3072, 768); vp.render_target_update_mode = SubViewport.UPDATE_DISABLED; add_child(vp)
	var r := ColorRect.new(); r.size = vp.size; r.mouse_filter = Control.MOUSE_FILTER_IGNORE; vp.add_child(r)
	sm = _mat(SKY); sm.set_shader_parameter("pano", load("res://data/ortho/sky.jpg")); r.material = sm
	sv = _mat(SKY_VIEW); sv.set_shader_parameter("tex", vp.get_texture()); world.env.sky.sky_material = sv
	for c in world.get_children():
		if not c is MeshInstance3D or not c.material_override is StandardMaterial3D: continue
		var m: StandardMaterial3D = c.material_override; var p := m.albedo_texture.resource_path if m.albedo_texture else ""
		if p.contains("/hz_") or p.contains("/g_"):
			var n := _mat(HZ if p.contains("/hz_") else GROUND); n.set_shader_parameter("tex", m.albedo_texture); n.render_priority = m.render_priority; c.material_override = n
			if p.contains("/hz_"): hzc.append([c, n])
			(hzs if p.contains("/hz_") else grounds).append(n)
		elif m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED: mats.append([m, m.albedo_color])
	http = HTTPRequest.new(); http.use_threads = true; http.timeout = 15; add_child(http)
	var o = JSON.parse_string(FileAccess.get_file_as_string(FILE)) if online and FileAccess.file_exists(FILE) else null
	if o is Dictionary and o.has("t"): data = o
	refresh(true)
	if online: fetch()

static func _mat(code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new(); var s := Shader.new(); s.code = code; m.shader = s; return m

func unix() -> float: return clock if clock != null else Time.get_unix_time_from_system()
func fresh() -> bool: return data.has("t") and unix() - data.t < STALE and unix() - data.t > -600.0
func tw_hour() -> float: return fposmod(unix() + 28800.0, 86400.0) / 3600.0
func live() -> bool: return app.cfg.wx == "live"

# ---------- 讀即時天氣 ----------
func fetch() -> void:
	if state == "loading": return
	state = "loading"; _next = unix() + EVERY
	if http.request(URL) != OK: state = "offline"; _next = unix() + 60.0; return
	var r = await http.request_completed
	var o := parse(r[3].get_string_from_utf8()) if r[0] == HTTPRequest.RESULT_SUCCESS and r[1] == 200 else {}
	if o.is_empty(): state = "offline"; _next = unix() + 60.0; changed.emit(); return
	o.t = unix(); data = o; state = "ok"
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(data)); f.close()
	refresh(); app.apply_wind(); changed.emit()

static func parse(txt: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(txt) != OK or not j.data is Dictionary: return {}
	var c = j.data.get("current")
	if not c is Dictionary: return {}
	for k in ["temperature_2m", "weather_code", "cloud_cover", "wind_speed_10m", "wind_direction_10m"]:
		if not (c.get(k) is float or c.get(k) is int): return {}
	var g = c.get("wind_gusts_10m"); var p = c.get("precipitation")
	return {"temp": float(c.temperature_2m), "code": int(c.weather_code), "cloud": clampf(c.cloud_cover / 100.0, 0.0, 1.0), "rain": maxf(0.0, p if p != null else 0.0),
		"wind": maxf(0.0, c.wind_speed_10m), "dir": fposmod(c.wind_direction_10m, 360.0), "gust": maxf(0.0, g if g != null else c.wind_speed_10m)}

# WMO 天氣代碼 → [名稱, 雲量下限, 雨, 霧]
static func of_code(code: int) -> Array:
	if code == 0: return ["晴", 0.0, 0.0, 0.0]
	if code <= 2: return ["晴時多雲", 0.35, 0.0, 0.0]
	if code == 3: return ["陰", 0.95, 0.0, 0.05]
	if code in [45, 48]: return ["有霧", 0.8, 0.0, 0.6]
	if code in [51, 53, 55, 56, 57]: return ["毛毛雨", 1.0, 0.3, 0.1]
	if code in [61, 66, 80]: return ["小雨", 1.0, 0.45, 0.1]
	if code in [63, 81]: return ["下雨", 1.0, 0.7, 0.1]
	if code in [65, 67, 82]: return ["大雨", 1.0, 1.0, 0.2]
	if code >= 95: return ["雷雨", 1.0, 1.0, 0.15]
	return ["陰", 0.95, 0.0, 0.05]

# 風：吹來的方位角（0 北、90 東）→ 場景裡的風向量（x 東、z 南）
static func wind_vec(dir: float, sp: float) -> Vector3:
	var a := deg_to_rad(dir); return Vector3(-sin(a) * sp, 0.0, cos(a) * sp)
static func wind_name(dir: float) -> String: return ["北風", "東北風", "東風", "東南風", "南風", "西南風", "西風", "西北風"][int(roundf(fposmod(dir, 360.0) / 45.0)) % 8]

# 目前該用的風；沒有即時資料時傳 null（沿用設定裡的風）
func live_wind():
	if not live() or not fresh(): return null
	var sp: float = minf(data.wind, MAX_WIND)
	return {"v": wind_vec(data.dir, sp), "sp": sp, "dir": data.dir, "gust": clampf((data.gust - data.wind) / maxf(data.wind, 1.0), 0.0, 1.0)}

# ---------- 決定條件 ----------
# base：教學與考照固定用拍攝當天的白天，條件才公平
func want() -> Dictionary:
	if app.game.mode in ["tut", "exam"]: return {"hour": 10.0, "name": "", "cover": 0.5, "wet": 0.0, "fog": 0.0, "base": true, "live": false}
	if not live():
		var k: Array = KINDS.get(app.cfg.wxk, KINDS.partly)
		return {"hour": float(app.cfg.wxh), "name": k[0], "cover": k[1], "wet": k[2], "fog": k[3], "base": false, "live": false}
	if fresh():
		var k := of_code(data.code); var wet: float = maxf(k[2], clampf(data.rain / 3.0, 0.0, 1.0) if data.rain > 0.05 else 0.0)
		return {"hour": tw_hour(), "name": k[0], "cover": maxf(k[1], data.cloud) if k[1] >= 0.8 else clampf(data.cloud, 0.12, 0.72), "wet": wet, "fog": k[3], "base": false, "live": true}
	return {"hour": tw_hour(), "name": "", "cover": 0.5, "wet": 0.0, "fog": 0.0, "base": false, "live": true}

static func sun_dir(y: int, mo: int, d: int, hour: float) -> Vector3:       # 台灣時間 → 太陽方向（x 東、y 上、z 南）
	var n := float(Time.get_unix_time_from_datetime_dict({"year": y, "month": mo, "day": d, "hour": 0, "minute": 0, "second": 0})) / 86400.0 + 2440587.5 - 2451545.0 + (hour - 8.0) / 24.0
	var g := deg_to_rad(fposmod(357.529 + 0.98560028 * n, 360.0)); var L := fposmod(280.459 + 0.98564736 * n, 360.0)
	var lam := deg_to_rad(L + 1.915 * sin(g) + 0.02 * sin(2 * g)); var ep := deg_to_rad(23.439)
	var ra := atan2(cos(ep) * sin(lam), cos(lam)); var de := asin(sin(ep) * sin(lam))
	var ha := deg_to_rad(fposmod(280.46062 + 360.98564737 * n + LON, 360.0)) - ra; var la := deg_to_rad(LAT)
	return Vector3(-cos(de) * sin(ha), sin(la) * sin(de) + cos(la) * cos(de) * cos(ha), -(cos(la) * sin(de) - sin(la) * cos(de) * cos(ha)))

func tick(dt: float) -> void:
	_t += dt
	if now.get("name", "") in ["雷雨", "大雨"] and now.name == "雷雨": _thunder(dt)
	if _t < 1.0: return
	_t = 0.0
	if online and live() and unix() >= _next: fetch()
	refresh()

# 雷雨：偶爾閃一下
func _thunder(dt: float) -> void:
	_bolt -= dt; _flash = maxf(0.0, _flash - dt * 4.0)
	if _bolt < 0.0: _bolt = randf_range(7.0, 20.0); _flash = 1.0
	world.env.background_energy_multiplier = 1.0 + 0.8 * _flash

func refresh(force := false) -> void:
	var w := want()
	# 太陽每走約 0.6 度（白天約 2.5 分鐘）才重算一次天空
	var k := "%d|%s|%.2f|%.2f|%.2f|%s" % [roundi(w.hour * 24.0), w.name, w.cover, w.wet, w.fog, w.base]
	if k == _key and not force: return
	_key = k; now = w; _apply(); changed.emit()

static func _lin(h: String) -> Vector3: var c := Color(h).srgb_to_linear(); return Vector3(c.r, c.g, c.b)
static func _s(x: float) -> float: return Color(maxf(x, 0.0), 0, 0).linear_to_srgb().r

func _apply() -> void:
	var tw := Time.get_datetime_dict_from_unix_time(int(unix() + 28800.0))
	var s: Vector3 = World.SUN_DIR.normalized() if now.base else sun_dir(tw.year, tw.month, tw.day, now.hour)
	var e := rad_to_deg(asin(clampf(s.y, -1.0, 1.0))); el = e; night = e < -1.5
	# 太陽仰角 → 天頂、地平線、日暈、雲亮面、雲暗面、整體亮度
	var K := [[-14.0, "0a1024", "24304c", "000000", "2c3853", "101728", 0.17], [-5.0, "203263", "8a6a86", "8a4a40", "6d6284", "2b3055", 0.26], [0.5, "48659f", "f2ab78", "ff8a45", "f6ac84", "6f6c8c", 0.5],
		[7.0, "4a78b8", "efc79c", "ffb070", "ffe2c0", "8c8794", 0.72], [20.0, "3d7cc8", "bfd4e4", "ffe8c0", "ffffff", "a9b4c2", 0.95], [60.0, "2f74c8", "b9d6ec", "fff4dc", "ffffff", "b0bccb", 1.0]]
	var i := 0
	while i < K.size() - 2 and e > K[i + 1][0]: i += 1
	var f := clampf((e - K[i][0]) / (K[i + 1][0] - K[i][0]), 0.0, 1.0)
	var c := []
	for j in range(1, 6): c.append(_lin(K[i][j]).lerp(_lin(K[i + 1][j]), f))
	var cover: float = now.cover; var wet: float = now.wet; var fog: float = now.fog
	var lum: float = lerpf(K[i][6], K[i + 1][6], f); var ov := smoothstep(0.75, 1.0, cover)
	var warm := Vector3.ONE.lerp(Vector3(1.22, 0.86, 0.62), clampf(1.0 - absf(e - 2.0) / 9.0, 0.0, 1.0)).lerp(Vector3(0.62, 0.8, 1.35), clampf((-e - 1.0) / 6.0, 0.0, 1.0))
	var gray := Vector3(0.50, 0.54, 0.58) * lum * lerpf(1.0, 0.62, wet)
	var zen: Vector3 = c[0].lerp(gray * 0.8, ov); var hor: Vector3 = c[1].lerp(gray * 1.05, ov)
	var tint: Vector3 = (warm * lum).lerp(Vector3(0.86, 0.94, 1.0) * lum * lerpf(0.80, 0.55, wet), ov)
	if now.base: tint = Vector3.ONE
	var ps := Vector3(_s(tint.x), _s(tint.y), _s(tint.z)); var dark := clampf((-e - 6.0) / 6.0, 0.0, 1.0) * (1.0 - ov); var moon := Vector3(-0.25, 0.32, -0.9).normalized()
	var P := {"zen": zen, "hor": hor, "glow": c[2] * (1.0 - ov), "cl_lit": c[3].lerp(gray * 1.15, ov), "cl_dark": c[4].lerp(gray * 0.62, ov), "sund": s, "cover": cover, "stars": dark, "photo": 1.0 if now.base else 0.0, "pt": ps,
		"haze": maxf(fog, wet * 0.7), "disc": 1.0 - ov, "moond": moon, "moon": dark, "drift": Vector2(floorf(tw.hour) * 1.7 + tw.day * 5.3, tw.month * 3.1)}
	for k in P: sm.set_shader_parameter(k, P[k])
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_bump = 1.0 - _bump; sv.set_shader_parameter("n", _bump)                    # 參數變了，反射才會跟著重算
	var fa := clampf(fog + wet * 0.55, 0.0, 0.95)
	# 遠處要融進的顏色：和天空貼圖用同一條曲線
	var ec := func(x: float) -> float: return Color(pow(clampf(x, 0.0, 1.0), 0.40), 0, 0).srgb_to_linear().r
	var fc := Vector3(ec.call(hor.x), ec.call(hor.y), ec.call(hor.z))
	for m in mats: var q := tint.lerp(fc, fa * 0.5); m[0].albedo_color = Color(m[1].r * _s(q.x), m[1].g * _s(q.y), m[1].b * _s(q.z), m[1].a)
	for h in hzc: h[0].material_override = null if now.base else h[1]          # 教學、考照用實景天空，遠景照片也照原樣貼
	for m in hzs: m.set_shader_parameter("fog", minf(fa * 0.75, 0.9)); m.set_shader_parameter("tint", tint)
	var L: Array = grounds.duplicate()
	for q in [world.splat, world.splat_pip]: if q: L.append(q._mat)
	for m in L:
		m.set_shader_parameter("tint", tint); m.set_shader_parameter("wet", wet); m.set_shader_parameter("fogc", fc); m.set_shader_parameter("fog", fa); m.set_shader_parameter("refl", fc)
	for r in rains: r.visible = wet > 0.0; r.material.set_shader_parameter("amt", lerpf(0.25, 1.0, wet)); r.material.set_shader_parameter("col", Vector3(0.75, 0.8, 0.86) * lerpf(0.5, 1.0, lum))
	# 陽光（夜裡改成微弱的月光）
	var ld := s if e > -1.0 else Vector3(-0.25, 0.6, -0.6).normalized()
	ld.y = maxf(ld.y, 0.06); ld = ld.normalized()
	world.sun.look_at_from_position(Vector3.ZERO, -ld, Vector3.UP)
	world.sun.light_energy = (1.05 * clampf(e / 12.0, 0.25, 1.0) if e > -1.0 else 0.10) * lerpf(1.0, 0.12, ov)
	world.sun.light_color = Color("fff1d6").lerp(Color("ff9a55"), clampf(1.0 - e / 12.0, 0.0, 1.0)) if e > -1.0 else Color("9db4ff")
	if now.base: world.env.ambient_light_color = Color(0.85, 0.9, 0.95); world.env.ambient_light_energy = 0.5
	else:
		var am := zen.lerp(hor, 0.5); am /= maxf(am.x, maxf(am.y, am.z))
		world.env.ambient_light_color = Color(_s(am.x), _s(am.y), _s(am.z)); world.env.ambient_light_energy = 0.55 * maxf(lum, 0.13) * lerpf(1.0, 1.1, ov)
	world.env.fog_light_color = Color(_s(fc.x), _s(fc.y), _s(fc.z)); world.env.background_energy_multiplier = 1.0
	if app.get("hangar") and app.hangar and app.hangar.soft: app.hangar.soft.material_override.set_shader_parameter("sunk", shade())

# 影子深淺：陰天與夜裡變淡
func shade() -> float: return clampf(world.sun.light_energy / 0.8, 0.0, 1.0)

func add_rain(p: Node, layer: int, n: int) -> void:
	var cl := CanvasLayer.new(); cl.layer = layer; p.add_child(cl); var r := ColorRect.new(); K.full(r); r.mouse_filter = Control.MOUSE_FILTER_IGNORE; r.visible = false
	r.material = _mat(RAIN); r.material.set_shader_parameter("layers", n); r.resized.connect(func(): r.material.set_shader_parameter("asp", r.size.x / maxf(r.size.y, 1.0))); cl.add_child(r); rains.append(r)
	if not now.is_empty(): _apply()

# ---------- 介面文字 ----------
func clock_text() -> String: return "%02d:%02d" % [int(now.hour), int(fposmod(now.hour, 1.0) * 60.0)]
func has_live() -> bool: return live() and fresh()
func name_text() -> String:
	if now.name != "": return now.name
	return "讀取天氣中" if state == "loading" else "連不上天氣資料"
func wind_now() -> Dictionary:
	var w = live_wind()
	if w: return {"sp": data.wind, "dir": data.dir}
	return {"sp": float(app.cfg.wind), "dir": [0.0, 270.0, 90.0, 180.0][clampi(int(app.cfg.wdir), 0, 3)]}
func wind_text() -> String:
	var w := wind_now()
	return "無風" if w.sp < 0.3 else "%s %.1f m/s" % [wind_name(w.dir), w.sp]
func advice() -> String:
	var sp: float = wind_now().sp
	if live() and not fresh() and state != "loading": return "先用一般天氣，連上網路會自動更新。"
	if now.wet > 0.0: return "真飛別出門，模擬照飛。"
	if now.fog > 0.3: return "看不遠，別飛離跑道太遠。"
	if sp > MAX_WIND: return "風太大，模擬最多吹到 10 m/s。"
	if sp >= 6.0: return "風很強，起降要抵著舵。"
	if night: return "看燈認方向：左紅右綠。"
	if el < 8.0 and now.hour > 12.0: return "太陽快下山，把握最後幾趟。"
	if el < 8.0: return "太陽剛出來，逆光時看剪影。"
	if sp >= 3.5: return "有點風，注意側風。"
	if now.cover > 0.9: return "光線平，看姿態要專心。"
	return "風很穩，適合練起降。"

# ---------- 夜航燈：左紅、右綠、尾白 ----------
static var _nav = null
static func nav_lights(m: PlaneModel, layer: int) -> Node3D:
	if _nav == null: _nav = JSON.parse_string(FileAccess.get_file_as_string("res://data/nav.json"))
	var r := Node3D.new(); m.add_child(r); var P: Array = _nav.get(m.key, [[-0.5, 0, 0], [0.5, 0, 0], [0, 0.1, 0.4]]); var cs := [Color(1, 0.12, 0.08), Color(0.1, 1, 0.3), Color(1, 1, 1)]
	for i in 3:
		var c: Color = cs[i]; var g := GradientTexture2D.new(); g.width = 64; g.height = 64; g.fill = GradientTexture2D.FILL_RADIAL; g.fill_from = Vector2(0.5, 0.5); g.fill_to = Vector2(0.5, 0.0)
		var gr := Gradient.new(); gr.offsets = PackedFloat32Array([0, 0.12, 0.3, 1]); gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(c, 0.95), Color(c, 0.28), Color(c, 0)]); g.gradient = gr
		var t := StandardMaterial3D.new(); t.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; t.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; t.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED; t.albedo_texture = g; t.disable_fog = true
		var k := 0.30 if i < 2 else 0.22
		var q := QuadMesh.new(); q.size = Vector2(k, k); var mi := MeshInstance3D.new(); mi.mesh = q; mi.material_override = t; mi.position = Vector3(P[i][0], P[i][1], P[i][2]); mi.layers = layer; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; r.add_child(mi)
		var o := OmniLight3D.new(); o.light_color = c; o.light_energy = 0.16; o.omni_range = 0.9; o.light_cull_mask = layer; o.position = mi.position + Vector3(0, 0.12, 0); r.add_child(o)
	return r
