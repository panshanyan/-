# 選飛機的機庫：真正的 3D 飛機放在停機坪上，可拖曳旋轉、左右切換，下方是每架的縮圖（和網頁版 hangar.js 相同）
class_name Hangar
extends Control

var app                                  # main.gd
var vp: SubViewport
var cam: Camera3D
var holder: Node3D
var model: PlaneModel
var key_l: DirectionalLight3D
var soft: MeshInstance3D
var cur := ""
var cat := "all"
var yaw := 0.7
var pitch := 0.2
var vel := 0.0
var idle := 99.0
var t := 0.0
var slide := 0.0
var dragging := false
var cb := {}
var ui := {}
var is_open := false

const HG_SKY := """
shader_type sky;
void sky() {
	float h = EYEDIR.y;
	vec3 c = mix(vec3(.93,.62,.36), vec3(.36,.50,.62), smoothstep(-.02,.16,h));
	c = mix(c, vec3(.05,.13,.27), smoothstep(.10,.55,h));
	c = mix(vec3(.20,.24,.28), c, smoothstep(-.03,.0,h));
	COLOR = pow(c, vec3(2.2)) * 1.25;
}
"""

func build(a) -> void:
	app = a
	K.full(self); mouse_filter = Control.MOUSE_FILTER_IGNORE; visible = false
	# 3D：獨立的小世界
	# 3D 畫面用螢幕真實像素來畫（不跟著 780×360 的版面基準放大），展示時固定用完整模型
	vp = SubViewport.new(); vp.own_world_3d = true; vp.msaa_3d = Viewport.MSAA_4X; vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = 0.0; vp.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var tr := TextureRect.new(); tr.texture = vp.get_texture(); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_SCALE
	K.full(tr); tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(tr)
	var env := Environment.new()
	var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = HG_SKY; sm.shader = sh
	var sky := Sky.new(); sky.sky_material = sm; sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.72, 0.74, 0.8); env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = 1.05; env.tonemap_white = 6.0
	env.fog_enabled = true; env.fog_mode = Environment.FOG_MODE_DEPTH; env.fog_light_color = Color("3d5670")
	env.fog_depth_begin = 7.0; env.fog_depth_end = 17.0; env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new(); we.environment = env; vp.add_child(we)
	# 水泥地：一格 1 m，細線切成 50 cm
	var im := Image.create(512, 512, false, Image.FORMAT_RGB8); im.fill(Color("747d85"))
	var rs := 3
	for i in 5000:
		rs = (rs * 16807) % 2147483647; var x := float(rs) / 2147483647.0 * 512
		rs = (rs * 16807) % 2147483647; var v := 95 + float(rs) / 2147483647.0 * 60
		rs = (rs * 16807) % 2147483647; var y := float(rs) / 2147483647.0 * 512
		var c := Color8(int(v), int(v) + 5, int(v) + 10).lerp(Color("747d85"), 0.65)
		im.fill_rect(Rect2i(int(x), int(y), 3, 2), c)
	var dark := Color("747d85").lerp(Color8(25, 32, 40), 0.75)
	im.fill_rect(Rect2i(0, 0, 512, 3), dark); im.fill_rect(Rect2i(0, 509, 512, 3), dark)
	im.fill_rect(Rect2i(0, 0, 3, 512), dark); im.fill_rect(Rect2i(509, 0, 3, 512), dark)
	var lite := Color("747d85").lerp(Color8(230, 236, 240), 0.22)
	im.fill_rect(Rect2i(255, 0, 2, 512), lite); im.fill_rect(Rect2i(0, 255, 512, 2), lite)
	im.generate_mipmaps()
	var fm := StandardMaterial3D.new(); fm.albedo_texture = ImageTexture.create_from_image(im); fm.roughness = 0.75; fm.metallic = 0.05
	fm.uv1_scale = Vector3(36, 36, 1); fm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var floor_m := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(36, 36); floor_m.mesh = pm; floor_m.material_override = fm
	vp.add_child(floor_m)
	key_l = DirectionalLight3D.new(); key_l.light_color = Color("ffd9b0"); key_l.light_energy = 1.7
	key_l.look_at_from_position(Vector3(-3, 3.4, -2.4), Vector3.ZERO, Vector3.UP)
	key_l.shadow_enabled = true; key_l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL; key_l.directional_shadow_max_distance = 12.0
	key_l.shadow_bias = 0.01; key_l.shadow_normal_bias = 0.6; key_l.shadow_blur = 1.2; key_l.directional_shadow_max_distance = 8.0
	vp.add_child(key_l)
	var fill := DirectionalLight3D.new(); fill.light_color = Color("9cc4ff"); fill.light_energy = 0.5
	fill.look_at_from_position(Vector3(3, 2, 2.5), Vector3.ZERO, Vector3.UP); vp.add_child(fill)
	# 低畫質沒有即時陰影時，用柔邊貼圖墊在機腹下
	var g := Gradient.new(); g.set_color(0, Color(0, 0, 0, 0.55)); g.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new(); gt.gradient = g; gt.fill = GradientTexture2D.FILL_RADIAL; gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1, 0.5)
	var sm2 := StandardMaterial3D.new(); sm2.albedo_texture = gt; sm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; sm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	soft = MeshInstance3D.new(); var qm := PlaneMesh.new(); qm.size = Vector2(1, 1); soft.mesh = qm; soft.material_override = sm2; soft.position.y = 0.003
	vp.add_child(soft)
	holder = Node3D.new(); vp.add_child(holder)
	cam = Camera3D.new(); cam.fov = 30; cam.near = 0.05; cam.far = 60; cam.projection = Camera3D.PROJECTION_FRUSTUM
	vp.add_child(cam)
	_build_ui()

func _build_ui() -> void:
	var L := 22.0
	var top := Control.new(); K.full(top); top.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(top)
	var back := K.lbl(null, "‹ 返回", 17 if K.phone else 15); back.modulate.a = 0.85; back.custom_minimum_size = Vector2(60, 40); back.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(back); K.place(back, Vector2(0, 0), Vector2(L, 8), Vector2(70, 40)); ui.back = back; K.tap(back, func(): close(cb.get("onBack")))
	var tip := K.lbl(top, "拖曳可以轉動飛機　地上每格 50 公分", 12); tip.modulate.a = 0.65
	tip.visible = not K.phone
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; K.place(tip, Vector2(1, 0), Vector2(-L - 300, 18), Vector2(300, 20))
	# 左側資訊
	var info := K.vbox(top, 0); ui.info = info
	ui.name = K.shadow(K.lbl(info, "", 30, true)); ui.name.add_theme_constant_override("line_spacing", -4)
	if K.phone:          # 名稱移到「返回」旁邊，左欄才放得下規格
		info.remove_child(ui.name); top.add_child(ui.name); ui.name.add_theme_font_size_override("font_size", 25)
	var gap := Control.new(); gap.custom_minimum_size.y = 6; info.add_child(gap)
	ui.desc = K.shadow(K.wrap(K.lbl(info, "", 14))); ui.desc.add_theme_constant_override("line_spacing", 5)
	var gap2 := Control.new(); gap2.custom_minimum_size.y = 8; info.add_child(gap2)
	ui.credit = K.wrap(K.lbl(info, "", 12)); ui.credit.modulate.a = 0.65
	if K.phone:
		info.remove_child(ui.credit); top.add_child(ui.credit); ui.credit.add_theme_font_size_override("font_size", 11); ui.credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; ui.credit.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM; K.shadow(ui.credit)
	var gap3 := Control.new(); gap3.custom_minimum_size.y = 8; info.add_child(gap3)
	ui.spec = GridContainer.new(); ui.spec.columns = 4 if K.phone else 2; ui.spec.add_theme_constant_override("h_separation", 12); ui.spec.add_theme_constant_override("v_separation", 3)
	ui.spec.mouse_filter = Control.MOUSE_FILTER_IGNORE; info.add_child(ui.spec)
	# 右側：能力條、塗裝、開始
	var side := K.vbox(top, 0); ui.side = side
	ui.bars = K.vbox(side, 9)
	ui.paint = HFlowContainer.new(); ui.paint.add_theme_constant_override("h_separation", 6); ui.paint.add_theme_constant_override("v_separation", 6); ui.paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if K.phone:
		var g5 := Control.new(); g5.custom_minimum_size.y = 8; side.add_child(g5)
	side.add_child(ui.paint)
	var g4 := Control.new(); g4.custom_minimum_size.y = 12; side.add_child(g4); ui.g4 = g4
	var go = K.go_btn(side, "開始飛行", func(): app.cfg.plane = cur; app.save(); close(cb.get("onGo")), 48, 18); ui.go = go[1]; ui.goc = go[0]
	# 左右箭頭
	ui.prev = K.lbl(top, "‹", 46); ui.prev.modulate.a = 0.75; K.shadow(ui.prev, 0.9); ui.prev.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.next = K.lbl(top, "›", 46); ui.next.modulate.a = 0.75; K.shadow(ui.next, 0.9); ui.next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	K.tap(ui.prev, func(): step(-1)); K.tap(ui.next, func(): step(1))
	# 分類與縮圖列
	ui.cats_s = K.scroll(top, true); ui.cats = K.hbox(ui.cats_s, 6); ui.cats.alignment = BoxContainer.ALIGNMENT_CENTER
	ui.strip_s = K.scroll(top, true); ui.strip = K.hbox(ui.strip_s, 8)
	resized.connect(_layout)

func _layout() -> void:
	var W := size.x; var H := size.y; var L := 22.0
	var iw: float = min(250.0, W * 0.28); var sw: float = min(200.0, W * 0.23)
	ui.desc.custom_minimum_size.x = iw; ui.credit.custom_minimum_size.x = iw
	K.place(ui.info, Vector2(0, 0), Vector2(L, 52), Vector2(iw, 0))
	K.place(ui.side, Vector2(1, 0), Vector2(-L - sw, 56), Vector2(sw, 0))
	if K.phone:
		var a: float = app.safe.x; var b: float = app.safe.y
		L = 14.0 + a
		K.place(ui.back, Vector2(0, 0), Vector2(L, 6), Vector2(76, 46))
		K.place(ui.name, Vector2(0, 0), Vector2(L + 82, 10), Vector2(320, 38))
		K.place(ui.info, Vector2(0, 0), Vector2(L, 54), Vector2(iw, 0))
		K.place(ui.side, Vector2(1, 0), Vector2(-14 - b - sw, 14), Vector2(sw, 0))
		ui.credit.custom_minimum_size = Vector2(W * 0.44, 0); K.place(ui.credit, Vector2(0.5, 0), Vector2(-W * 0.22, H - 144 - 34), Vector2(W * 0.44, 32))
	K.place(ui.prev, Vector2(0, 0), Vector2(L + iw, H * 0.44 - 32), Vector2(48, 64))
	K.place(ui.next, Vector2(1, 0), Vector2(-L - sw - 48, H * 0.44 - 32), Vector2(48, 64))
	ui.cats_s.position = Vector2(0, H - 10 - 96 - 34); ui.cats_s.size = Vector2(W, 34)
	ui.cats.custom_minimum_size.x = W
	ui.strip_s.position = Vector2(L, H - 10 - 88); ui.strip_s.size = Vector2(W - 2 * L, 88)
	var sw2: float = ui.strip.get_combined_minimum_size().x
	if sw2 < W - 2 * L: ui.strip_s.position.x = (W - sw2) / 2

func _list() -> Array:
	return app.planes.filter(func(p): return cat == "all" or p.cat == cat)

func _info(k: String) -> Dictionary: return app.info(k)

func _strip() -> void:
	K.clear(ui.cats)
	for c in app.cats:
		var k: String = c[0]
		var sel: bool = k == cat
		var cd := K.card(ui.cats, K.sbox(Color(1, 1, 1) if sel else Color(0.03, 0.055, 0.086, 0.5), 17, Color(0, 0, 0, 0), 0, Vector4(0, 13, 0, 13)))
		cd[0].custom_minimum_size.y = 34
		var l := K.lbl(cd[1], c[1], 13, true, Color("16202b") if sel else Color(1, 1, 1)); l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		K.tap(cd[0], func():
			cat = k; _strip()
			if not _list().any(func(p): return p.key == cur): pick(_list()[0].key)
			else: _ui())
	K.clear(ui.strip)
	for p in _list():
		var k: String = p.key
		var cd := K.card(ui.strip, K.sbox(Color(0.03, 0.055, 0.086, 0.6), 12, Color(1, 1, 1, 0.16), 2, Vector4(0, 0, 5, 0)))
		cd[0].custom_minimum_size = Vector2(132, 0); cd[0].set_meta("k", k); cd[0].clip_contents = true
		var v := K.vbox(cd[1], 0)
		var tr := TextureRect.new(); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(128, 62); tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; tr.texture = _thumb(k); v.add_child(tr)
		var l := K.lbl(v, p.name, 13, true); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.clip_text = true
		K.tap(cd[0], func(): pick(k))
	_layout.call_deferred()

func _thumb(k: String) -> Texture2D:
	if k == "trainer":
		var i := 0
		for j in app.paints.size():
			if app.paints[j].key == app.cfg.paint: i = j
		return load("res://textures/thumbs/trainer_%d.png" % i)
	return load("res://textures/thumbs/%s.png" % k)

func _ui() -> void:
	var p := _info(cur)
	var s: Dictionary = app.spec_of(cur)
	ui.name.text = p.name; ui.desc.text = p.desc; ui.credit.text = p.get("credit", "")
	ui.credit.visible = ui.credit.text != ""
	K.clear(ui.spec)
	var lv: String = "入門" if p.easy >= 80 else ("中級" if p.easy >= 55 else ("進階" if p.easy >= 30 else "高手"))
	for row in [["難度", lv], ["翼展", "%d cm" % roundi(p.span * 100)], ["機長", "%d cm" % roundi(p.length * 100)], ["重量", "%.1f kg" % p.mass], ["巡航", "%d km/h" % roundi(s.vref * 3.6)], ["極速", "%d km/h" % roundi(p.vmax * 3.6)]]:
		K.shadow(K.lbl(ui.spec, row[0], 13)).modulate.a = 0.7
		K.shadow(K.lbl(ui.spec, row[1], 13, true))
	var cmp := size.y < 420          # 手機橫放高度不夠：右欄縮緊，開始鈕才不會被縮圖列蓋住
	ui.bars.add_theme_constant_override("separation", 4 if cmp else 9)
	ui.g4.custom_minimum_size.y = 8 if cmp else 12; ui.goc.custom_minimum_size.y = (54 if K.phone else 40) if cmp else 48
	var swz: float = min(34.0, (min(200.0, size.x * 0.23) - 24) / 5)
	K.clear(ui.bars)
	for b in [["好上手", p.easy], ["速度", p.vmax / 42.0 * 100], ["靈活", p.agile]]:
		var v := K.vbox(ui.bars, 3 if cmp else 4)
		var bp: Node = v
		if K.phone: bp = K.hbox(v, 8)          # 名稱與能力條同一行，不會壓到下面的色票
		var bl := K.shadow(K.lbl(bp, b[0], 12 if cmp else 13))
		var bar := Control.new(); bar.custom_minimum_size.y = 6; bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; bp.add_child(bar)
		if K.phone: bl.custom_minimum_size.x = 42; bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bg := Panel.new(); bg.add_theme_stylebox_override("panel", K.sbox(Color(1, 1, 1, 0.2), 3)); K.full(bg); bg.mouse_filter = Control.MOUSE_FILTER_IGNORE; bar.add_child(bg)
		var fg := Panel.new(); fg.add_theme_stylebox_override("panel", K.sbox(Color("ff8a1f"), 3)); fg.mouse_filter = Control.MOUSE_FILTER_IGNORE; bar.add_child(fg)
		fg.anchor_bottom = 1; fg.anchor_right = clamp(b[1] / 100.0, 0.0, 1.0)
	K.clear(ui.paint)
	if p.get("paints", false):
		for pp in app.paints:
			var pk: String = pp.key
			var sel: bool = app.cfg.paint == pk
			var cd := K.card(ui.paint, K.sbox(Color(pp.c), 8, Color(1, 1, 1) if sel else Color(1, 1, 1, 0.25), 2))
			cd[0].custom_minimum_size = Vector2(swz, swz)
			var l := K.shadow(K.lbl(cd[1], pp.name, 13, true), 0.6); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.size_flags_vertical = Control.SIZE_EXPAND_FILL
			if sel:
				var ring := Panel.new(); ring.add_theme_stylebox_override("panel", K.sbox(Color(0, 0, 0, 0), 9, K.ORANGE, 2)); ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
				cd[0].add_child(ring); cd[0].move_child(ring, 0)
			K.tap(cd[0], func():
				app.cfg.paint = pk; app.save()
				if model: model.set_paint(pp.c)
				_strip(); _ui())
	for b in ui.strip.get_children():
		var sel: bool = b.get_meta("k") == cur
		b.add_theme_stylebox_override("panel", K.sbox(Color(1, 0.48, 0.1, 0.28) if sel else Color(0.03, 0.055, 0.086, 0.6), 12, Color("ff8a1f") if sel else Color(1, 1, 1, 0.16), 2, Vector4(0, 0, 5, 0)))
		if b.get_meta("k") == "trainer": b.get_child(0).get_child(0).get_child(0).texture = _thumb("trainer")
	_layout.call_deferred()

func _load(k: String) -> void:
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
	holder.add_child(model)
	soft.scale = Vector3(s.span * 1.05, 1, s.length * 1.1)

func pick(k: String, dir := 1) -> void:
	if k == cur: return
	cur = k; _load(k)
	slide = -signf(dir if dir != 0 else 1); yaw = 0.7; pitch = 0.2; vel = 0.0; idle = 99.0
	_ui()
	for b in ui.strip.get_children():
		if b.get_meta("k") == k:
			var sc: ScrollContainer = ui.strip_s
			sc.scroll_horizontal = int(b.position.x - sc.size.x / 2 + b.size.x / 2)

func step(d: int) -> void:
	var L := _list()
	var i := 0
	for j in L.size():
		if L[j].key == cur: i = j
	pick(L[posmod(i + d, L.size())].key, d)

func show_hangar(o: Dictionary) -> void:
	cb = o; ui.go.text = o.go; slide = 0.0; yaw = 0.7; pitch = 0.2; idle = 99.0
	var want: String = app.cfg.plane
	if cat != "all" and _info(want).cat != cat: cat = "all"
	cur = ""; _strip(); pick(want)
	visible = true; is_open = true
	key_l.shadow_enabled = app.cfg.qual > 0; soft.visible = app.cfg.qual == 0
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func close(fn) -> void:
	is_open = false; visible = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if model: model.queue_free(); model = null
	cur = ""
	if fn: fn.call()

func back() -> void: close(cb.get("onBack"))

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
	if not is_open or model == null: return
	_fit_vp()
	t += dt; idle += dt; slide *= exp(-9 * dt)
	if not dragging:
		if idle > 2.5: vel += (0.28 - vel) * min(1.0, dt * 1.5)
		else: vel *= exp(-3 * dt)
		yaw += vel * dt
	var s: Dictionary = app.spec_of(cur)
	var sw: float = s.swing.max if s.get("swing") else 0.0
	model.update({"ail": sin(t * 1.1) * 0.6, "ele": sin(t * 0.8) * 0.5, "rud": sin(t * 0.6) * 0.6, "sweep": (0.5 - 0.5 * cos(t * 0.5)) * sw}, 1.2, dt)   # 舵面緩慢動作、槳慢轉
	var W := size.x; var H := size.y
	_frame(s, W / H, 0.27, 0.77, 0.10, 0.76)

func _frame(s: Dictionary, aspect: float, x0: float, x1: float, y0: float, y1: float) -> void:
	var w: float = max(Vector2(s.span, s.length).length() * 0.86, s.length * 1.2)
	var tv := tan(deg_to_rad(cam.fov) / 2); var th := tv * aspect
	var d: float = max(w / (2 * th * (x1 - x0)), (s.length * 0.5 + 0.28) / (2 * tv * (y1 - y0)))
	cam.position = Vector3(sin(yaw) * cos(pitch) * d, sin(pitch) * d + 0.16, -cos(yaw) * cos(pitch) * d)
	cam.look_at(Vector3(0, s.span * 0.07, 0), Vector3.UP)
	var hn := 2.0 * cam.near * tv
	cam.size = hn
	var cx := (x0 + x1) / 2; var cy := (y0 + y1) / 2
	cam.frustum_offset = Vector2(((0.5 - cx) + slide * 0.3) * hn * aspect, -(0.5 - cy) * hn)
