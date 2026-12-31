# 介面元件：照網頁版 index.html 的樣式（座標、字級都用網頁的 CSS 像素；畫面基準 780×360 ＝ 手機橫放）
class_name K

static var font_b: Font
static var font_r: Font
static var font_n: Font               # 數字（Barlow Semi Condensed）
static var phone := false            # 手機版：最小字級、按鈕高度與滑桿都放大
static var taps: Array = []          # 可點的元件（觸控自己判斷，見 main.gd 的 _input）
static var scrolls: Array = []       # 可拖曳捲動的容器

const ORANGE := Color("f2762a")            # 竹田跑道的橘線
const INK := Color(0.063, 0.082, 0.106)
const GLASS := Color(0.047, 0.063, 0.086, 0.62)
const WHITE := Color(1, 1, 1)
const DIM := Color(1, 1, 1, 0.7)

const RECT_SHADER := """
shader_type canvas_item;
uniform vec4 c0 : source_color = vec4(1.0);
uniform vec4 c1 : source_color = vec4(1.0);
uniform float angle = 135.0;
uniform float radius = 10.0;
uniform vec4 border : source_color = vec4(0.0);
uniform float bw = 0.0;
uniform vec2 size = vec2(100.0);
uniform float glow = 0.0;
void fragment() {
	vec2 p = UV * size;
	vec2 h = size * 0.5;
	vec2 q = abs(p - h) - (h - vec2(radius));
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float a = radians(angle);
	vec2 dir = vec2(sin(a), -cos(a));
	float L = abs(size.x * sin(a)) + abs(size.y * cos(a));
	float t = clamp(dot(p - h, dir) / L + 0.5, 0.0, 1.0);
	vec4 c = mix(c0, c1, t);
	float aa = 1.0 - smoothstep(-0.75, 0.75, d);
	float bd = smoothstep(-bw - 0.75, -bw + 0.75, d);
	c = mix(c, vec4(border.rgb, border.a), bd * step(0.01, bw));
	COLOR = vec4(c.rgb, c.a * aa);
}
"""
static var _shader: Shader

static func init_fonts() -> void:
	font_b = load("res://fonts/ui.otf")
	font_r = load("res://fonts/ui_r.otf")
	font_n = load("res://fonts/num.ttf"); font_n.fallbacks = [font_b]
	var fb := [load("res://fonts/emoji.ttf"), load("res://fonts/sym.ttf")]
	for f in [font_b, font_r]: f.fallbacks = fb
	_shader = Shader.new(); _shader.code = RECT_SHADER

static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font_r; t.default_font_size = 14
	t.set_color("font_color", "Label", WHITE)
	t.set_font("normal_font", "RichTextLabel", font_r); t.set_font("bold_font", "RichTextLabel", font_b)
	t.set_font_size("normal_font_size", "RichTextLabel", 15); t.set_font_size("bold_font_size", "RichTextLabel", 15)
	t.set_constant("line_separation", "RichTextLabel", 4)
	var e := StyleBoxEmpty.new()
	for n in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]: t.set_stylebox(n, "Button", e)
	t.set_stylebox("panel", "PanelContainer", e)
	t.set_stylebox("panel", "ScrollContainer", e)
	# 捲軸：細、半透明
	var gr := StyleBoxFlat.new(); gr.bg_color = Color(1, 1, 1, 0.3); gr.set_corner_radius_all(3); gr.content_margin_left = 3; gr.content_margin_right = 3
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("grabber", sb, gr); t.set_stylebox("grabber_highlight", sb, gr); t.set_stylebox("grabber_pressed", sb, gr)
		t.set_stylebox("scroll", sb, StyleBoxEmpty.new())
	return t

# ---------- 基本元件 ----------
static func sbox(bg: Color, r := 10.0, border := Color(0, 0, 0, 0), bw := 0, pad := Vector4(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = bg; s.set_corner_radius_all(mini(int(r), 2)); s.anti_aliasing = true
	if bw > 0: s.border_color = border; s.set_border_width_all(bw)
	s.content_margin_top = pad.x; s.content_margin_right = pad.y; s.content_margin_bottom = pad.z; s.content_margin_left = pad.w
	return s

static func lbl(parent: Node, text: String, size := 14, bold := false, col := WHITE) -> Label:
	var l := Label.new(); l.text = text
	if phone: size = maxi(size, 13)
	l.add_theme_font_override("font", font_b if bold else font_r); l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col); l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent: parent.add_child(l)
	return l

static func num(parent: Node, text: String, size := 20, col := WHITE) -> Label:
	var l := lbl(parent, text, size, true, col); l.add_theme_font_override("font", font_n); return l

static func wrap(l: Label, w := 0.0) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if w > 0: l.custom_minimum_size.x = w
	return l

static func shadow(l: Label, a := 0.55) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, a * 0.6)); l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_offset_x", 0); l.add_theme_constant_override("shadow_outline_size", 3)
	return l

static func rich(parent: Node, bb: String, size := 15) -> RichTextLabel:
	var r := RichTextLabel.new(); r.bbcode_enabled = true; r.fit_content = true; r.scroll_active = false
	r.add_theme_font_size_override("normal_font_size", size); r.add_theme_font_size_override("bold_font_size", size)
	r.add_theme_color_override("default_color", Color(1, 1, 1, 0.92)); r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.text = bb
	if parent: parent.add_child(r)
	return r

static func vbox(parent: Node, sep := 0) -> VBoxContainer:
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", sep); v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent: parent.add_child(v)
	return v

static func hbox(parent: Node, sep := 0) -> HBoxContainer:
	var v := HBoxContainer.new(); v.add_theme_constant_override("separation", sep); v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent: parent.add_child(v)
	return v

static func margin(parent: Node, t := 0, r := 0, b := 0, l := 0) -> MarginContainer:
	var m := MarginContainer.new(); m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_top", t); m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b); m.add_theme_constant_override("margin_left", l)
	if parent: parent.add_child(m)
	return m

static func panel(parent: Node, sb: StyleBox) -> PanelContainer:
	var p := PanelContainer.new(); p.add_theme_stylebox_override("panel", sb); p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent: parent.add_child(p)
	return p

# 圓角漸層底（mode 卡片、主要按鈕、色票）
static func grad(c0: Color, c1: Color, angle := 135.0, r := 18.0, border := Color(0, 0, 0, 0), bw := 0.0) -> ColorRect:
	var cr := ColorRect.new(); cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new(); m.shader = _shader
	m.set_shader_parameter("c0", c0); m.set_shader_parameter("c1", c1); m.set_shader_parameter("angle", angle)
	m.set_shader_parameter("radius", r); m.set_shader_parameter("border", border); m.set_shader_parameter("bw", bw)
	cr.material = m
	cr.resized.connect(func(): m.set_shader_parameter("size", cr.size))
	return cr

static func set_grad(cr: ColorRect, c0: Color, c1: Color, border := Color(0, 0, 0, 0), bw := 0.0) -> void:
	var m: ShaderMaterial = cr.material
	m.set_shader_parameter("c0", c0); m.set_shader_parameter("c1", c1); m.set_shader_parameter("border", border); m.set_shader_parameter("bw", bw)

# 卡片：底（ColorRect 或 StyleBox）＋內距＋內容，整塊可點
static func card(parent: Node, bg, pad := Vector4(0, 0, 0, 0)) -> Array:
	var root := PanelContainer.new(); root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bg is StyleBox: root.add_theme_stylebox_override("panel", bg)
	elif bg is ColorRect: root.add_child(bg)
	var m := margin(root, int(pad.x), int(pad.y), int(pad.z), int(pad.w))
	if parent: parent.add_child(root)
	return [root, m]

# 登記可點的元件：放開時觸發 cb；按著時稍微變暗
static func tap(c: Control, cb: Callable) -> Control:
	c.set_meta("tap", cb); taps.append(c)
	c.tree_exited.connect(func(): taps.erase(c))
	return c

# 一般按鈕（.btn）
static func btn(parent: Node, text: String, cb: Callable, size := 14, h := 40.0) -> Button:
	if phone: size = maxi(size, 15); h = maxf(h, 44.0)
	var b := Button.new(); b.text = text; b.focus_mode = Control.FOCUS_NONE; b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_font_override("font", font_b); b.add_theme_font_size_override("font_size", size)
	for n in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]: b.add_theme_color_override(n, WHITE)
	set_btn_on(b, false)
	b.custom_minimum_size = Vector2(44, h)
	if parent: parent.add_child(b)
	return tap(b, cb)

static func set_btn_on(b: Button, on: bool) -> void:
	var pad := 10.0
	if b.has_theme_stylebox_override("normal"): pad = b.get_theme_stylebox("normal").content_margin_left
	var s := sbox(ORANGE if on else GLASS, 0, Color(0, 0, 0, 0), 0, Vector4(0, pad, 0, pad))
	for n in ["normal", "hover", "pressed", "hover_pressed"]: b.add_theme_stylebox_override(n, s)

# 主要動作按鈕（.go：橘紅漸層）
static func go_btn(parent: Node, text: String, cb: Callable, h := 52.0, size := 19) -> Array:
	var cd := card(parent, sbox(WHITE, 0))
	cd[0].custom_minimum_size = Vector2(0, h)
	var l := lbl(cd[1], text, size, true, INK); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tap(cd[0], cb)
	return [cd[0], l]

# 滑桿（label.sl）：名稱、滑軌、數值
static func slider(parent: Node, name: String, mn: float, mx: float, step: float, val: float, fmt: Callable, cb: Callable) -> HSlider:
	var row := hbox(parent, 10); row.custom_minimum_size.y = 30
	var n := lbl(row, name, 14); n.custom_minimum_size.x = 92; n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var s := HSlider.new(); s.min_value = mn; s.max_value = mx; s.step = step; s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL; s.size_flags_vertical = Control.SIZE_SHRINK_CENTER; s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := sbox(Color(1, 1, 1, 0.22), 3, Color(0, 0, 0, 0), 0, Vector4(2, 0, 2, 0))
	var fill := sbox(ORANGE, 3, Color(0, 0, 0, 0), 0, Vector4(2, 0, 2, 0))
	s.add_theme_stylebox_override("slider", tr); s.add_theme_stylebox_override("grabber_area", fill); s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _knob()); s.add_theme_icon_override("grabber_highlight", _knob())
	if phone: s.custom_minimum_size.y = 46          # 整條高度都能按
	row.add_child(s)
	var o := lbl(row, fmt.call(val), 14); o.custom_minimum_size.x = 44; o.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; o.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	s.value_changed.connect(func(v): o.text = fmt.call(v); cb.call(v))
	s.set_meta("slider", true); taps.append(s)
	s.tree_exited.connect(func(): taps.erase(s))
	return s

static func knob_w() -> float: return 28.0 if phone else 18.0
static var _knob_tex: Texture2D
static func _knob() -> Texture2D:
	if _knob_tex: return _knob_tex
	var n := int(knob_w()); var c := n / 2.0 - 0.5
	var im := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x - c, y - c).length()
			im.set_pixel(x, y, Color(1, 1, 1, clamp(c - d, 0.0, 1.0)) if d > c * 0.7 else Color(ORANGE, clamp(c - d, 0.0, 1.0)))
	_knob_tex = ImageTexture.create_from_image(im)
	return _knob_tex

# 可捲動區
static func scroll(parent: Node, horizontal := false) -> ScrollContainer:
	var s := ScrollContainer.new(); s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if horizontal else ScrollContainer.SCROLL_MODE_AUTO
	s.set_meta("h", horizontal); scrolls.append(s)
	s.tree_exited.connect(func(): scrolls.erase(s))
	if parent: parent.add_child(s)
	return s

static func full(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT); c.offset_left = 0; c.offset_top = 0; c.offset_right = 0; c.offset_bottom = 0
	return c

static func clear(n: Node) -> void:
	for c in n.get_children(): n.remove_child(c); c.queue_free()

# 依錨點擺放（anchor 0..1）再加上像素位移；w/h 為 0 時用最小尺寸
static func place(c: Control, anchor: Vector2, off: Vector2, sz := Vector2.ZERO) -> Control:
	c.anchor_left = anchor.x; c.anchor_right = anchor.x; c.anchor_top = anchor.y; c.anchor_bottom = anchor.y
	var s := sz if sz != Vector2.ZERO else c.get_combined_minimum_size()
	c.offset_left = off.x; c.offset_top = off.y; c.offset_right = off.x + s.x; c.offset_bottom = off.y + s.y
	return c

static func col(hex: String, a := 1.0) -> Color:
	var c := Color(hex); c.a = a; return c
