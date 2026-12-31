# 首頁與選飛機：飛機停在竹田飛行場實景裡（360 全景拍攝點的正下方），顯示現在的時間、天氣與風；「換一架」打開空拍機隊
class_name Hangar
extends Control

var app                                  # main.gd
var vp: SubViewport
var cam: Camera3D
var holder: Node3D
var model: PlaneModel
var soft: MeshInstance3D
var cur := ""
var yaw := YAW
var pitch := PITCH
var vel := 0.0
var idle := 99.0
var t := 0.0
var slide := 0.0
var dragging := false
var cb := {}
var ui := {}
var is_open := false

# 360 全景的拍攝點（照片 GPS 用 12/28 影片的逐格 GPS 與相機定位對到模擬器座標，誤差約 0.3 m；離地 2.9 m）
const PANO := Vector3(7.0, 3.1, -45.2)
const L_HANGAR := 32
const PITCH := 0.075                      # 預設低角度，飛機才有份量
const YAW := -0.62
const YEL := Color("f5c518")
const FLEET_Q := 1560.0 / 11.0            # 機隊圖：每公尺幾個像素（圖 1560×1080，中心是原點）
const SHADOW := """
shader_type spatial;
render_mode blend_mix, ambient_light_disabled, specular_disabled, fog_disabled, depth_draw_never;
uniform vec2 half_size = vec2(0.6, 0.5);
uniform float sunk = 1.0;
varying vec2 p;
void vertex() { p = VERTEX.xz; }
void fragment() { ALBEDO = vec3(0.0); ALPHA = 1.0; }
void light() {
	float r = length(p);
	float contact = 0.45 * smoothstep(1.0, 0.0, length(p / half_size));
	float sun = 0.6 * sunk * (1.0 - ATTENUATION) * smoothstep(4.0, 2.5, r);
	DIFFUSE_LIGHT = vec3(0.0); ALPHA = 1.0 - (1.0 - contact) * (1.0 - sun);
}
"""
var base := Vector3.ZERO                 # 飛機停放點：拍攝點正下方的地面
var marks_on := false
var home := false                        # 當首頁用：多顯示教學、考照、設定
var nav: Node3D                          # 夜航燈
var pos_ := {}                           # 機隊圖上每架的位置 [x, y, 翼展, 機長]

func build(a) -> void:
	app = a
	K.full(self); mouse_filter = Control.MOUSE_FILTER_IGNORE; visible = false
	# 3D：和飛行畫面共用同一個場景（不多佔記憶體），用螢幕真實像素來畫，飛機固定用完整模型
	vp = SubViewport.new(); vp.world_3d = app.get_viewport().world_3d; vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = 0.0; vp.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	vp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var tr := TextureRect.new(); tr.texture = vp.get_texture(); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_SCALE
	K.full(tr); tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(tr)
	base = Vector3(PANO.x, Terrain.height(PANO.x, PANO.z) + 0.01, PANO.z)
	# 實景地面不受光：另外鋪一片「相乘」的影子（太陽投影＋機腹下的柔影；低畫質只有柔影），邊緣淡出
	var hm := ShaderMaterial.new(); var hs := Shader.new(); hs.code = SHADOW; hm.shader = hs
	soft = MeshInstance3D.new(); var qm := PlaneMesh.new(); qm.size = Vector2(8, 8); soft.mesh = qm; soft.material_override = hm
	soft.position = base + Vector3(0, 0.004, 0); soft.layers = L_HANGAR; soft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; vp.add_child(soft)
	holder = Node3D.new(); holder.position = base; vp.add_child(holder)
	cam = Camera3D.new(); cam.fov = 42; cam.near = 0.05; cam.far = 9000; cam.cull_mask = 1 | World.L_SPLAT | L_HANGAR; cam.projection = Camera3D.PROJECTION_FRUSTUM
	vp.add_child(cam)
	_build_ui()

func _build_ui() -> void:
	# 壓暗左側與下方，白字才清楚
	for e in [[Vector2(0, 0), Vector2(1, 0), Vector4(0, 0, 0.55, 1), 0.74], [Vector2(0, 1), Vector2(0, 0), Vector4(0, 0.70, 1, 1), 0.75]]:
		var gr := Gradient.new(); gr.set_color(0, Color(0.04, 0.05, 0.07, e[3])); gr.set_color(1, Color(0.04, 0.05, 0.07, 0))
		var gx := GradientTexture2D.new(); gx.gradient = gr; gx.fill_from = e[0]; gx.fill_to = e[1]
		var sc := TextureRect.new(); sc.texture = gx; sc.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; sc.stretch_mode = TextureRect.STRETCH_SCALE; sc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(sc); sc.anchor_left = e[2].x; sc.anchor_top = e[2].y; sc.anchor_right = e[2].z; sc.anchor_bottom = e[2].w
	var pg := Control.new(); K.full(pg); pg.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(pg); ui.page = pg
	ui.back = _flat(pg, "‹ 返回", func(): close(cb.get("onBack")))
	ui.place = K.lbl(pg, "", 14, true)
	ui.clock = K.num(pg, "", 96)
	ui.cond = K.lbl(pg, "", 23, true)
	ui.arrow = Control.new(); ui.arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE; ui.arrow.draw.connect(func(): draw_arrow(ui.arrow, app.weather.wind_now().dir)); pg.add_child(ui.arrow)
	ui.wind = K.lbl(pg, "", 17)
	ui.advice = K.lbl(pg, "", 14); ui.advice.modulate.a = 0.9
	# 自己選：時段與天氣
	ui.pick_h = K.hbox(pg, 3); ui.pick_w = K.hbox(pg, 3)
	ui.seg = K.hbox(pg, 0)
	ui.credit = K.lbl(pg, Weather.CREDIT, 11); ui.credit.add_theme_font_size_override("font_size", 11); ui.credit.modulate.a = 0.8
	# 右下：飛機、塗裝、開始
	ui.name = K.shadow(K.lbl(pg, "", 21, true)); ui.sub = K.shadow(K.lbl(pg, "", 13))
	ui.paint = K.hbox(pg, 5)
	ui.swap = _flat(pg, "換一架", open_fleet)
	var go = K.go_btn(pg, "", func(): app.cfg.plane = cur; app.save(); close(cb.get("onGo")), 44, 18); ui.goc = go[0]; ui.go = go[1]
	# 首頁才有：教學、考照、設定
	ui.menu = K.hbox(pg, 3)
	ui.mTut = _flat(ui.menu, "新手教學", func(): close(func(): app.show_screen("tutList")))
	ui.mExam = _flat(ui.menu, "考照練習", func(): close(func(): app.show_screen("examList")))
	ui.mSet = _flat(ui.menu, "設定", func(): close(app.open_settings))
	var bv := int(Updater._json("res://data/build.json").get("v", 0))
	ui.ver = K.lbl(pg, "by ynfly_fpv" + ("　v%d" % bv if bv else ""), 11); ui.ver.add_theme_font_size_override("font_size", 11); ui.ver.modulate.a = 0.8; ui.ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_build_fleet()
	resized.connect(_layout)

# 平塗按鈕；on＝白底（目前選到的）
func _flat(parent: Node, text: String, fn: Callable, on := false, size := 14, w := 0.0) -> PanelContainer:
	var cd := K.card(parent, K.sbox(K.WHITE if on else K.GLASS, 0, Color(0, 0, 0, 0), 0, Vector4(0, 11, 0, 11)))
	cd[0].custom_minimum_size = Vector2(w, 44 if K.phone else 34)
	var l := K.lbl(cd[1], text, size, true, K.INK if on else K.WHITE); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cd[0].set_meta("l", l); K.tap(cd[0], fn)
	return cd[0]

# 風往哪裡吹（上方＝北）
static func draw_arrow(c: Control, dir: float, col := Color.WHITE) -> void:
	var s: float = minf(c.size.x, c.size.y); var tf := Transform2D(deg_to_rad(dir + 180.0), c.size / 2)
	c.draw_colored_polygon(PackedVector2Array([tf * Vector2(0, -s * 0.42), tf * Vector2(s * 0.28, s * 0.36), tf * Vector2(0, s * 0.18)]), col)
	c.draw_colored_polygon(PackedVector2Array([tf * Vector2(0, -s * 0.42), tf * Vector2(0, s * 0.18), tf * Vector2(-s * 0.28, s * 0.36)]), col)

func _layout() -> void:
	var W := size.x; var H := size.y
	if W <= 0: return
	var a: float = app.safe.x; var b: float = app.safe.y; var L: float = 20.0 + a; var R: float = W - 20.0 - b; var bh := 44.0 if K.phone else 36.0
	var Z := Vector2.ZERO; var by := H - 20 - bh
	ui.back.visible = not home
	K.place(ui.back, Z, Vector2(L, 8), Vector2(70, bh)); K.place(ui.place, Z, Vector2(L if home else L + 82.0, 12 if home else 19), Vector2(260, 22))
	var y := 24.0 if home else 46.0
	K.place(ui.clock, Z, Vector2(L - 3, y - (12.0 if home else 10.0)), Vector2(320, 96)); ui.clock.add_theme_font_size_override("font_size", 96 if home else 80)
	y += 100.0 if home else 84.0
	K.place(ui.cond, Z, Vector2(L, y), Vector2(320, 32)); K.place(ui.arrow, Z, Vector2(L, y + 34), Vector2(20, 20)); K.place(ui.wind, Z, Vector2(L + 26, y + 31), Vector2(280, 26))
	K.place(ui.advice, Z, Vector2(L, y + 60), Vector2(320, 22))
	var man: bool = not app.weather.live()
	ui.advice.visible = not man; ui.pick_h.visible = man; ui.pick_w.visible = man; ui.credit.visible = app.weather.live()
	var ph := 38.0 if K.phone else 28.0
	K.place(ui.pick_h, Z, Vector2(L, by - 2 * ph - 9), Vector2(0, ph)); K.place(ui.pick_w, Z, Vector2(L, by - ph - 6), Vector2(0, ph))
	K.place(ui.seg, Z, Vector2(L, by), Vector2(0, bh)); K.place(ui.credit, Z, Vector2(L, H - 18), Vector2(260, 16)); K.place(ui.ver, Z, Vector2(R - 200, H - 18), Vector2(200, 16))
	var gw := 150.0; var sw := 78.0
	K.place(ui.goc, Z, Vector2(R - gw, by + bh - 44.0), Vector2(gw, 44)); K.place(ui.swap, Z, Vector2(R - gw - sw - 4, by), Vector2(sw, bh))
	var x0 := R - gw - sw - 4; by += bh - 44.0
	K.place(ui.name, Z, Vector2(x0, by - 52), Vector2(240, 28)); K.place(ui.sub, Z, Vector2(x0, by - 25), Vector2(240, 20))
	K.place(ui.paint, Z, Vector2(R - 5 * 26.0 - 20, by - 52), Vector2(0, 26))
	var ms: Vector2 = ui.menu.get_combined_minimum_size(); K.place(ui.menu, Z, Vector2(R - ms.x, 8), ms); ui.menu.visible = home
	_layout_fleet()

# 時間、天氣、飛機名稱（天氣更新時也會呼叫）
func _ui() -> void:
	if cur == "": return
	var w: Weather = app.weather; var p := _info(cur)
	ui.place.text = "竹田飛行場　現在" if w.live() else "竹田飛行場　自己選的天氣"
	ui.clock.text = w.clock_text(); ui.cond.text = w.name_text() + ("　%d°C" % roundi(w.data.temp) if w.has_live() else "")
	ui.wind.text = w.wind_text(); ui.advice.text = w.advice(); ui.arrow.queue_redraw()
	ui.name.text = p.name; ui.sub.text = "翼展 %d cm　%.1f kg　極速 %d km/h" % [roundi(p.span * 100), p.mass, roundi(p.vmax * 3.6)]
	if K.phone: ui.sub.add_theme_font_size_override("font_size", 12)
	K.clear(ui.seg); K.clear(ui.pick_h); K.clear(ui.pick_w); K.clear(ui.paint)
	_flat(ui.seg, "跟著竹田現在", func(): _wx("wx", "live"), w.live())
	_flat(ui.seg, "自己選天氣", func(): _wx("wx", "manual"), not w.live())
	if not w.live():
		for h in Weather.HOURS: _small(ui.pick_h, h[0], func(): _wx("wxh", h[1]), is_equal_approx(app.cfg.wxh, h[1]))
		for k in Weather.KINDS: _small(ui.pick_w, Weather.KINDS[k][0], func(): _wx("wxk", k), app.cfg.wxk == k)
	if p.get("paints", false):
		for pp in app.paints:
			var pk: String = pp.key; var sel: bool = app.cfg.paint == pk
			var cd := K.card(ui.paint, K.sbox(Color(pp.c), 0, K.WHITE if sel else Color(1, 1, 1, 0.0), 3))
			cd[0].custom_minimum_size = Vector2(26, 26)
			K.tap(cd[0], func():
				app.cfg.paint = pk; app.save()
				if model: model.set_paint(pp.c)
				_ui())
	_lights(); _fleet_ui(); _layout.call_deferred()

func _small(parent: Node, t: String, fn: Callable, on: bool) -> void:
	var c := _flat(parent, t, fn, on, 13); c.custom_minimum_size.y = 38 if K.phone else 28
	var sb: StyleBoxFlat = c.get_theme_stylebox("panel"); var m: MarginContainer = c.get_child(0); m.add_theme_constant_override("margin_left", 0); m.add_theme_constant_override("margin_right", 0)
	sb.content_margin_left = 8; sb.content_margin_right = 8

func _wx(k: String, v) -> void:
	app.cfg[k] = v; app.save(); app.weather.refresh(); app.apply_wind()
	if app.weather.online and app.weather.live() and not app.weather.fresh(): app.weather.fetch()
	_ui()

func _lights() -> void:
	var on: bool = app.weather.night and is_open and model != null
	if on and nav == null: nav = Weather.nav_lights(model, L_HANGAR)
	elif not on and nav != null:
		if is_instance_valid(nav): nav.queue_free()
		nav = null

func _info(k: String) -> Dictionary: return app.info(k)

func _thumb(k: String) -> Texture2D:
	if k == "trainer":
		var i := 0
		for j in app.paints.size():
			if app.paints[j].key == app.cfg.paint: i = j
		return load("res://textures/thumbs/trainer_%d.png" % i)
	return load("res://textures/thumbs/%s.png" % k)

# ================= 空拍機隊：15 架照真實比例停在停機坪，點哪架就選哪架 =================
func _build_fleet() -> void:
	pos_ = JSON.parse_string(FileAccess.get_file_as_string("res://data/fleet.json"))
	var f := ColorRect.new(); f.color = Color("8a8b8d"); K.full(f); f.mouse_filter = Control.MOUSE_FILTER_IGNORE; f.visible = false; f.clip_contents = true; add_child(f); ui.fleet = f
	var im := TextureRect.new(); im.texture = load("res://textures/fleet.jpg"); im.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; im.stretch_mode = TextureRect.STRETCH_SCALE; im.mouse_filter = Control.MOUSE_FILTER_IGNORE; f.add_child(im); ui.fimg = im
	ui.fp = {}
	for k in pos_:
		var c := Control.new(); c.mouse_filter = Control.MOUSE_FILTER_IGNORE; f.add_child(c); K.tap(c, func(): pick(k))
		c.draw.connect(func():
			if cur != k: return
			var s := c.size; var n := 14.0
			for q in [[Vector2(0, 0), Vector2(1, 1)], [Vector2(s.x, 0), Vector2(-1, 1)], [Vector2(0, s.y), Vector2(1, -1)], [s, Vector2(-1, -1)]]:
				c.draw_polyline(PackedVector2Array([q[0] + Vector2(q[1].x * n, 0), q[0], q[0] + Vector2(0, q[1].y * n)]), YEL, 4.0))
		var t := K.card(f, K.sbox(K.INK, 0, Color(0, 0, 0, 0), 0, Vector4(0, 5, 0, 5))); var nm: String = _info(k).name
		var l := K.lbl(t[1], nm.split(" ")[0] if nm.unicode_at(0) < 128 and not nm.begins_with("3D") else nm, 12, true); l.add_theme_font_size_override("font_size", 12); t[0].set_meta("l", l)
		ui.fp[k] = [c, t[0]]
	var pn := ColorRect.new(); pn.color = YEL; pn.mouse_filter = Control.MOUSE_FILTER_IGNORE; f.add_child(pn); ui.fpn = pn
	ui.fback = K.lbl(pn, "‹ 返回", 15, true, K.INK); ui.fback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; K.tap(ui.fback, close_fleet)
	ui.fname = K.num(pn, "", 48, K.INK); ui.fdesc = K.wrap(K.lbl(pn, "", 13, true, K.INK)); ui.fdesc.add_theme_font_size_override("font_size", 12); ui.fdesc.add_theme_constant_override("line_spacing", 0)
	ui.fspec = K.vbox(pn, 0); ui.fcred = K.wrap(K.lbl(pn, "", 9, false, K.INK)); ui.fcred.add_theme_font_size_override("font_size", 9); ui.fcred.add_theme_constant_override("line_spacing", 0); ui.fcred.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	var b := K.card(pn, K.sbox(K.INK, 0)); var bl := K.lbl(b[1], "就這架", 18, true, YEL); bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; bl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	K.tap(b[0], close_fleet); ui.fgo = b[0]

func open_fleet() -> void:
	ui.fleet.visible = true; ui.page.visible = false; vp.render_target_update_mode = SubViewport.UPDATE_DISABLED; _fleet_ui()

func close_fleet() -> void:
	ui.fleet.visible = false; ui.page.visible = true
	if is_open: vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; _aim(); _ui()

func _layout_fleet() -> void:
	if not ui.fleet.visible: return
	var W := size.x; var H := size.y; var b: float = app.safe.y; var pw := 172.0; var x0: float = maxf(0.0, app.safe.x - 20.0)
	var s: float = minf((W - pw - b - x0) / 1206.0, H / 716.0)
	ui.fimg.size = Vector2(1560, 1080) * s; ui.fimg.position = Vector2(x0, (H - 1080 * s) / 2)
	var o: Vector2 = ui.fimg.position + Vector2(780, 540) * s; var q := FLEET_Q * s
	for k in ui.fp:
		var p: Array = pos_[k]; var r := Vector2(maxf(p[2], 0.72) + 0.10, p[3] + 0.08) * q
		var c: Control = ui.fp[k][0]; c.size = r; c.position = o + Vector2(p[0], -p[1]) * q - r / 2; c.queue_redraw()
		var t: Control = ui.fp[k][1]; t.reset_size(); t.position = Vector2(c.position.x + (r.x - t.size.x) / 2, minf(c.position.y + r.y - 3, H - t.size.y - 2))
	var x := W - pw - b; ui.fpn.position = Vector2(x, 0); ui.fpn.size = Vector2(pw + b, H); var iw := pw - 24
	K.place(ui.fback, Vector2.ZERO, Vector2(12, 4), Vector2(80, 36)); K.place(ui.fname, Vector2.ZERO, Vector2(11, 20 if ui.fname.get_theme_font_size("font_size") > 40 else 40), Vector2(iw, 46))
	var dh: float = ui.fdesc.get_theme_font("font").get_multiline_string_size(ui.fdesc.text, HORIZONTAL_ALIGNMENT_LEFT, iw, 12).y
	ui.fdesc.custom_minimum_size.x = iw; K.place(ui.fdesc, Vector2.ZERO, Vector2(12, 80), Vector2(iw, dh))
	ui.fspec.custom_minimum_size.x = iw; K.place(ui.fspec, Vector2.ZERO, Vector2(12, 82 + dh), Vector2(iw, 0))
	K.place(ui.fgo, Vector2.ZERO, Vector2(12, H - 54), Vector2(iw, 44)); ui.fcred.custom_minimum_size.x = iw; K.place(ui.fcred, Vector2.ZERO, Vector2(12, H - 54 - 28), Vector2(iw, 26))

func _fleet_ui() -> void:
	if not ui.fleet.visible or cur == "": return
	var p := _info(cur); var nm: String = p.name; var cut := nm.find(" ") if nm.unicode_at(0) < 128 and not nm.begins_with("3D") else -1
	ui.fname.text = nm.substr(0, cut) if cut > 0 else nm; ui.fname.add_theme_font_size_override("font_size", 48 if cut > 0 else 30)
	ui.fdesc.text = (nm.substr(cut + 1) + "。" if cut > 0 else "") + p.desc; ui.fcred.text = p.get("credit", "")
	K.clear(ui.fspec)
	var lv: String = "入門" if p.easy >= 80 else ("中級" if p.easy >= 55 else ("進階" if p.easy >= 30 else "高手"))
	for r in [["難度", lv], ["翼展", "%d cm" % roundi(p.span * 100)], ["機長", "%d cm" % roundi(p.length * 100)], ["重量", "%.1f kg" % p.mass], ["極速", "%d km/h" % roundi(p.vmax * 3.6)]]:
		var ln := ColorRect.new(); ln.color = K.INK; ln.custom_minimum_size.y = 1; ln.mouse_filter = Control.MOUSE_FILTER_IGNORE; ui.fspec.add_child(ln)
		var h := K.hbox(ui.fspec, 0); h.custom_minimum_size.y = 18
		var a := K.lbl(h, r[0], 12, false, K.INK); a.add_theme_font_size_override("font_size", 12); a.size_flags_horizontal = Control.SIZE_EXPAND_FILL; a.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var v := K.num(h, r[1], 15, K.INK); v.add_theme_font_size_override("font_size", 15); v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for k in ui.fp:
		var on: bool = k == cur; var t: Control = ui.fp[k][1]
		t.get_theme_stylebox("panel").bg_color = YEL if on else K.INK; t.get_meta("l").add_theme_color_override("font_color", K.INK if on else K.WHITE); ui.fp[k][0].queue_redraw()
	_layout_fleet()

func _load(k: String) -> void:
	nav = null
	if model: model.queue_free()
	var paint := ""
	for pp in app.paints:
		if pp.key == app.cfg.paint: paint = pp.c
	model = PlaneModel.make(k, paint)
	var s: Dictionary = app.spec_of(k)
	var G: Dictionary = s.gear
	var gh: float = s.get("gearH", 0.14)
	var rp := 0.0
	if G.get("ty") != null: rp = atan2(G.ty + gh, G.nz - G.z)
	model.rotation.x = rp
	model.position.y = gh * cos(rp) - (G.z * sin(rp) if rp != 0.0 else 0.0)
	model.set_layer(L_HANGAR); holder.add_child(model)
	soft.material_override.set_shader_parameter("half_size", Vector2(s.span, s.length) * 0.55)

func pick(k: String, dir := 1) -> void:
	if k == cur: return
	cur = k; _load(k)
	slide = -signf(dir if dir != 0 else 1); yaw = YAW; pitch = PITCH; vel = 0.0; idle = 0.0
	_ui()

func step(d: int) -> void:
	var i := 0
	for j in app.planes.size():
		if app.planes[j].key == cur: i = j
	pick(app.planes[posmod(i + d, app.planes.size())].key, d)

func show_hangar(o: Dictionary) -> void:
	cb = o; home = o.get("home", false); ui.go.text = o.go; slide = 0.0; yaw = YAW; pitch = PITCH; idle = 0.0
	ui.fleet.visible = false; ui.page.visible = true
	if is_open: _ui(); return
	visible = true; is_open = true
	app.weather.refresh()
	cur = ""; pick(app.cfg.plane); slide = 0.0
	var mv: Viewport = app.get_viewport()
	vp.msaa_3d = mv.msaa_3d; vp.scaling_3d_scale = mv.scaling_3d_scale          # 和飛行時同樣的負擔
	marks_on = app.world.marks.visible; app.world.marks.visible = false
	app.world.sun_near(true)
	mv.disable_3d = true                                   # 後面的飛行畫面先不畫
	_fit_vp(); _aim()
	if app.world.splat: app.world.splat.jump(_view())
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func close(fn = null) -> void:
	if is_open:
		is_open = false; visible = false; nav = null
		app.world.sun_near(false)
		app.get_viewport().disable_3d = false; app.world.marks.visible = marks_on
		if app.world.splat: app.world.splat.jump(Splats.view_of(app.cam, size.x / maxf(size.y, 1.0)))
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if model: model.queue_free(); model = null
		cur = ""
	if fn: fn.call()

func back() -> void:
	if ui.fleet.visible: close_fleet(); return
	close(cb.get("onBack"))

# 拖曳旋轉（main.gd 把沒點到按鈕的觸控交給這裡）
func drag(rel: Vector2) -> void:
	yaw -= rel.x * 0.009; vel = -rel.x * 0.009 * 60; pitch = clamp(pitch + rel.y * 0.006, 0.03, 1.35); idle = 0.0; dragging = true

func release() -> void: dragging = false

func _fit_vp() -> void:
	var vs := get_viewport().get_visible_rect().size
	var k: float = float(get_window().size.y) / vs.y if vs.y > 0 else 1.0
	var want := Vector2i(int(size.x * k), int(size.y * k))
	if want.x > 0 and vp.size != want: vp.size = want

func _process(dt: float) -> void:
	if not is_open or model == null or ui.fleet.visible: return
	_fit_vp()
	t += dt; idle += dt; slide *= exp(-9 * dt)
	if not dragging:
		if idle > 6.0: vel += (0.28 - vel) * min(1.0, dt * 1.5)
		else: vel *= exp(-3 * dt)
		yaw += vel * dt
	var s: Dictionary = app.spec_of(cur)
	var sw: float = s.swing.max if s.get("swing") else 0.0
	model.update({"ail": sin(t * 1.1) * 0.6, "ele": sin(t * 0.8) * 0.5, "rud": sin(t * 0.6) * 0.6, "sweep": (0.5 - 0.5 * cos(t * 0.5)) * sw}, 1.2, dt)   # 舵面緩慢動作、槳慢轉
	_aim()
	if app.world.splat: app.world.splat.tick(_view())

func _view() -> Dictionary:
	var v := Splats.view_of(cam, size.x / maxf(size.y, 1.0)); v.h += 0.2          # 畫面中心有偏移，多留一點
	return v

func _aim() -> void: _frame(app.spec_of(cur), size.x / maxf(size.y, 1.0), 0.30, 1.03, 0.14, 0.70)

func _frame(s: Dictionary, aspect: float, x0: float, x1: float, y0: float, y1: float) -> void:
	var w: float = max(Vector2(s.span, s.length).length() * 0.86, s.length * 1.2)
	var tv := tan(deg_to_rad(cam.fov) / 2); var th := tv * aspect
	var d: float = max(w / (2 * th * (x1 - x0)), (s.length * 0.5 + 0.28) / (2 * tv * (y1 - y0)))
	cam.position = base + Vector3(sin(yaw) * cos(pitch) * d, sin(pitch) * d + 0.16, -cos(yaw) * cos(pitch) * d)
	cam.look_at(base + Vector3(0, s.span * 0.07, 0), Vector3.UP)
	var hn := 2.0 * cam.near * tv
	cam.size = hn
	var cx := (x0 + x1) / 2; var cy := (y0 + y1) / 2
	cam.frustum_offset = Vector2(((0.5 - cx) + slide * 0.3) * hn * aspect, -(0.5 - cy) * hn)
