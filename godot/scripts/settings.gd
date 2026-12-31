# 設定頁
#  電腦版：左邊分頁、右邊內容，標題列（回主畫面／完成）固定在上方
#  手機版：左手邊整排大分頁、中間內容用滿整個高度、右手邊是繼續飛行與還原，兩隻拇指都按得到
#  每頁只放同一類設定，說明只顯示目前選到的那一項；改了立刻生效並存檔
class_name SettingsPage
extends ColorRect

const TABS := [["fly", "飛行"], ["ctl", "操控"], ["as", "輔助"], ["env", "天氣"], ["gfx", "畫面聲音"], ["pad", "遙控器"], ["key", "鍵盤"]]
# 「還原本頁」會改回預設值的項目
const KEYS := {"ctl": ["ctrl", "mode", "rate", "expo", "stickSz", "stickA", "padScreen"], "as": ["assist", "assistLvl", "as"], "env": ["wx", "wxh", "wxk", "wind", "gust", "wdir"], "gfx": ["qual", "autoq", "fps", "showFps", "vol"], "pad": ["pad", "map"]}
const FEEL := [["柔和", 60, 45], ["標準", 80, 30], ["靈敏", 110, 15]]
const WIND := [["無風", 0, 0], ["微風", 2, 30], ["有風", 5, 40], ["強風", 8, 60]]
const AXN := ["X", "Y", "Z", "RX", "RY", "RZ", "軸7", "軸8", "軸9", "軸10", "軸11", "軸12"]
const CH := {"ail": "副翼", "ele": "升降", "thr": "油門", "rud": "方向", "mode": "自穩開關"}
# 遙控器快速設定：每一步都要求往「正方向」打到底，軸與反向一次判斷完
const WIZ := [["thr", "把油門推到最高"], ["ail", "把副翼往右打到底"], ["ele", "把升降舵往下拉到底（抬頭）"], ["rud", "把方向舵往右打到底"]]
const SIDE_W := 112.0

var app
var ph := false                     # 手機版面
var act: Control                    # 手機版右側按鈕欄
var b_reset: Button
var tw_ := 84.0                     # 每列左邊名稱的寬度
var tab := "fly"
var side: VBoxContainer
var pane: ScrollContainer
var v: VBoxContainer
var cw := 600.0
var msg: Label
var msg_t := 0.0
var bars := {}
var pad_l: Label
var curve: Control
var wiz := -1                       # 快速設定進行到第幾步（-1＝沒有在設定）
var wiz_base: Array = []
var wiz_hold := 0.0
var wiz_back := false               # 等搖桿放回原位
var wiz_l: Label

func build(a) -> void:
	app = a; ph = not a.desktop; tw_ = 72.0 if ph else 84.0; color = Color(0.024, 0.04, 0.063, 0.88); K.full(self); mouse_filter = Control.MOUSE_FILTER_IGNORE; visible = false
	if ph: _build_phone(); return
	var top := K.hbox(self, 8); top.anchor_right = 1; top.offset_left = 18; top.offset_right = -14; top.offset_top = 7; top.offset_bottom = 47
	K.lbl(top, "設定", 21, true).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	msg = K.lbl(top, "", 13, true, Color("ffd54f")); msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL; msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; msg.clip_text = true
	app.ui.bHome = K.btn(top, "回主畫面", app.go_home, 14, 38)
	var go := K.btn(top, "完成", app._menu_go, 15, 38); K.set_btn_on(go, true); go.custom_minimum_size.x = 104; app.ui.bGo_l = go
	side = K.vbox(self, 4)
	pane = K.scroll(self); app.ui.menuScroll = pane
	v = K.vbox(K.margin(pane, 0, 0, 18, 0), 0)
	visibility_changed.connect(func(): if visible: refresh())

func _build_phone() -> void:
	color.a = 0.93
	side = K.vbox(self, 6)
	pane = K.scroll(self); app.ui.menuScroll = pane
	v = K.vbox(K.margin(pane, 0, 0, 14, 0), 0)
	act = Control.new(); act.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(act)
	app.ui.bHome = K.btn(act, "主畫面", app.go_home, 15, 50)
	b_reset = K.btn(act, "還原\n本頁", func(): pass, 15, 58); b_reset.set_meta("tap", _reset.bind(b_reset))
	msg = K.wrap(K.lbl(act, "", 14, true, Color("ffd54f"))); msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var go := K.btn(act, "完成", app._menu_go, 18, 100); K.set_btn_on(go, true); app.ui.bGo_l = go
	visibility_changed.connect(func(): if visible: refresh())

func _layout_phone(W: float, H: float) -> void:
	var L: float = app.safe.x + 10; var R: float = app.safe.y + 10
	side.position = Vector2(L, 8); side.size = Vector2(96, 0)
	pane.position = Vector2(L + 96 + 10, 8); pane.size = Vector2(W - pane.position.x - R - 88 - 6, H - 8)
	cw = pane.size.x - 8
	act.position = Vector2(W - R - 88, 0); act.size = Vector2(88, H)
	for it in [[app.ui.bHome, 8, 50], [b_reset, 66, 58], [msg, 130, H - 130 - 118], [app.ui.bGo_l, H - 112, 102]]:
		it[0].position = Vector2(0, it[1]); it[0].size = Vector2(88, it[2]); it[0].custom_minimum_size = Vector2(88, it[2])

func layout() -> void:
	var W: float = app.root.size.x; var H: float = app.root.size.y
	if ph: _layout_phone(W, H); return
	side.position = Vector2(12, 54); side.size = Vector2(SIDE_W, 0)
	pane.position = Vector2(12 + SIDE_W + 12, 54); pane.size = Vector2(W - pane.position.x - 10, H - 54)
	cw = pane.size.x - 10

func refresh() -> void:
	layout()
	app.ui.bGo_l.text = ("繼續\n飛行" if ph else "繼續飛行") if app.game.mode != null else "完成"
	app.ui.bHome.visible = app.game.mode != null
	K.clear(side)
	var n := TABS.size() - (0 if app.desktop else 1)
	var h: float = clampf((app.root.size.y - 62.0) / n - 4.0, 30.0, 42.0)
	var w := SIDE_W
	if ph: w = 96.0; h = clampf((app.root.size.y - 16.0 + 6.0) / n - 6.0, 44.0, 64.0)
	for i in n:
		var k: String = TABS[i][0]; var sel := k == tab
		var cd := K.card(side, K.sbox(Color(1, 0.48, 0.1, 0.9) if sel else Color(1, 1, 1, 0.06), 10, Color(0, 0, 0, 0), 0, Vector4(0, 6, 0, 12)))
		cd[0].custom_minimum_size = Vector2(w, h)
		var l := K.lbl(cd[1], TABS[i][1], 17 if ph else 15, sel, Color(1, 1, 1, 1.0 if sel else 0.8)); l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		K.tap(cd[0], open_tab.bind(k))
	var y := pane.scroll_vertical
	K.clear(v); bars = {}; pad_l = null; wiz_l = null; curve = null
	v.custom_minimum_size.x = cw
	call("_tab_" + tab)
	if ph: b_reset.visible = KEYS.has(tab); b_reset.text = "還原\n本頁"; b_reset.set_meta("sure", null)
	elif KEYS.has(tab): _reset_btn()
	pane.set_deferred("scroll_vertical", y)

func open_tab(k: String) -> void:
	wiz = -1; tab = k; pane.scroll_vertical = 0; refresh()

func say(t: String, sec := 3.0) -> void: msg.text = t; msg_t = sec

# ---------- 版面元件 ----------
func _group(title := "") -> VBoxContainer:
	if title != "":
		var t := K.lbl(v, title, 13, true, Color(1, 1, 1, 0.62)); t.custom_minimum_size.y = 24; t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var cd := K.card(v, K.sbox(Color(1, 1, 1, 0.065), 12, Color(0, 0, 0, 0), 0, Vector4(4, 12, 4, 12)))
	var g := K.vbox(cd[1], 0); g.custom_minimum_size.x = cw - 24
	var gap := Control.new(); gap.custom_minimum_size.y = 10; gap.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(gap)
	return g

func _note(g: Node, t: String) -> Label:
	var l := K.wrap(K.lbl(g, t, 13 if ph else 12, false, Color(1, 1, 1, 0.7 if ph else 0.62)), cw - 24); l.add_theme_constant_override("line_spacing", 2)
	var gap := Control.new(); gap.custom_minimum_size.y = 6; gap.mouse_filter = Control.MOUSE_FILTER_IGNORE; g.add_child(gap)
	return l

# 存檔讀回來的數字會變成小數（2.0），不能直接用文字比
static func _same(a, b) -> bool:
	if a is String or b is String: return str(a) == str(b)
	return is_equal_approx(float(a), float(b))

# 分段按鈕：opts＝[[值, 名稱, 說明?], ...]，說明只顯示選到的
func _seg(g: Node, title: String, opts: Array, cur, cb: Callable) -> void:
	var row := K.hbox(g, 10); row.custom_minimum_size.y = 60 if ph else 46
	var n := K.lbl(row, title, 16 if ph else 15); n.custom_minimum_size.x = tw_; n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var box := K.panel(row, K.sbox(Color(0, 0, 0, 0.32), 10, Color(0, 0, 0, 0), 0, Vector4(3, 3, 3, 3)))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL; box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := K.hbox(box, 3); var note := ""
	for o in opts:
		var sel := _same(o[0], cur)
		var cd := K.card(h, K.sbox(K.ORANGE if sel else Color(1, 1, 1, 0.05), 8))
		cd[0].custom_minimum_size = Vector2(0, 46 if ph else 34); cd[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL; cd[0].size_flags_stretch_ratio = maxf(2.0, str(o[1]).length())
		var l := K.lbl(cd[1], o[1], 16 if ph else 14, sel, Color(1, 1, 1, 1.0 if sel else 0.82)); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if sel and o.size() > 2: note = o[2]
		K.tap(cd[0], func():
			if not sel: cb.call(o[0]); app.save(); refresh())
	if note != "": _note(g, note)

# 開關：整列都可以點
func _switch(g: Node, title: String, desc: String, on: bool, cb: Callable, dim := false) -> void:
	var row := K.hbox(g, 10); row.custom_minimum_size.y = 58 if ph else 44
	var t := K.vbox(row, 0); t.size_flags_horizontal = Control.SIZE_EXPAND_FILL; t.alignment = BoxContainer.ALIGNMENT_CENTER
	K.lbl(t, title, 16 if ph else 15)
	if desc != "": K.wrap(K.lbl(t, desc, 12, false, Color(1, 1, 1, 0.62)), cw - 24 - (72 if ph else 60))
	var sw := Control.new(); sw.custom_minimum_size = Vector2(56, 32) if ph else Vector2(46, 26); sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sw.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(sw)
	sw.draw.connect(func():
		var sb := K.sbox(K.ORANGE if on else Color(1, 1, 1, 0.2)); sb.set_corner_radius_all(int(sw.size.y / 2)); sw.draw_style_box(sb, Rect2(Vector2.ZERO, sw.size))
		sw.draw_circle(Vector2(sw.size.x - sw.size.y / 2 if on else sw.size.y / 2, sw.size.y / 2), sw.size.y / 2 - 3, Color.WHITE, true, -1.0, true))
	if dim: row.modulate.a = 0.4
	K.tap(row, func():
		if dim: return
		cb.call(); app.save(); refresh())

func _slider(g: Node, title: String, mn: float, mx: float, step: float, val: float, fmt: Callable, cb: Callable) -> HSlider:
	var s := K.slider(g, title, mn, mx, step, val, fmt, func(x): cb.call(x); app.save())
	var row: HBoxContainer = s.get_parent(); row.custom_minimum_size.y = 58 if ph else 44
	var n: Label = row.get_child(0); n.custom_minimum_size.x = tw_; n.add_theme_font_size_override("font_size", 16 if ph else 15)
	var o: Label = row.get_child(2); o.custom_minimum_size.x = 60; o.add_theme_font_override("font", K.font_b); o.add_theme_font_size_override("font_size", 17 if ph else 15)
	var a := K.btn(row, "−", func(): s.value -= step, 18, 34); row.move_child(a, 1)
	var b := K.btn(row, "＋", func(): s.value += step, 18, 34); row.move_child(b, 3)
	for x in [a, b]: x.custom_minimum_size.x = 48 if ph else 44; x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return s

func _reset_btn() -> void:
	var row := K.hbox(v, 0)
	var b := K.btn(row, "還原本頁預設值", func(): pass, 13, 36)
	b.set_meta("tap", _reset.bind(b))

func _reset(b: Button) -> void:
	if not b.has_meta("sure"): b.set_meta("sure", true); b.text = "再按\n確認" if ph else "再按一次就還原"; return
	for k in KEYS[tab]: app.cfg[k] = app.DEF[k].duplicate(true) if app.DEF[k] is Dictionary else app.DEF[k]
	app.save(); app.apply_settings(); say("已還原預設值"); refresh()

func _put(k: String, after := Callable()) -> Callable:
	return func(x):
		app.cfg[k] = x
		if after.is_valid(): after.call()

# ---------- 飛行 ----------
func _tab_fly() -> void:
	var c: Dictionary = app.cfg; var lock: bool = app.game.mode in ["tut", "exam"]
	var g := _group()
	var row := K.hbox(g, 12); row.custom_minimum_size.y = 60 if ph else 52
	var tr := TextureRect.new(); tr.texture = app.hangar._thumb("trainer" if lock else c.plane); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.custom_minimum_size = Vector2(92, 46); tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER; tr.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(tr)
	var t := K.vbox(row, 0); t.alignment = BoxContainer.ALIGNMENT_CENTER; t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	K.lbl(t, app.info("trainer" if lock else c.plane).name, 17, true)
	var n: int = app.tune_of(c.plane).size()
	K.lbl(t, "教學與考照固定用練習機" if lock else ("微調過 %d 項" % n if n else "飛行參數為預設值"), 12, false, Color(1, 1, 1, 0.62))
	if not lock:
		var bs := [K.btn(row, "換飛機", func(): app.open_hangar("menu"), 14, 40)]
		if JsbModel.available(): bs.append(K.btn(row, "參數微調" if ph else "飛行參數微調", app.open_tune, 14, 40))
		for b in bs: b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g = _group()
	_seg(g, "飛行模式", [["stab", "水平自穩", "放開搖桿會自動改平，坡度最多 50°、俯仰最多 30°。"], ["manual", "全手動", "搖桿直接控制舵面，不會自動改平。練考照建議用這個。"]], c.fmode, _put("fmode"))
	_seg(g, "視角", [[1, "地面目視"], [0, "第三人稱"], [2, "第一人稱"]], c.cam, func(x): app.set_cam(x))
	if int(c.cam) == 1: _seg(g, "下方小窗", [[1, "第三人稱"], [2, "第一人稱"], [0, "關"]], c.pip, func(x): c.pip = x; app.set_cam(1))

# ---------- 操控 ----------
func _tab_ctl() -> void:
	var c: Dictionary = app.cfg
	var g := _group()
	_seg(g, "操作方式", [["stick", "虛擬搖桿"], ["buttons", "按鈕", "按住加舵、放開回中，油門按住增減。適合不習慣搖桿的人。"]], c.ctrl, func(x): c.ctrl = x; app.build_buttons(); app.set_throttle_stick(app.input.thr))
	_seg(g, "搖桿配置", [[2, "Mode 2 美國手" if ph else "Mode 2（美國手）", "左：油門／方向　　右：升降／副翼"], [1, "Mode 1 日本手" if ph else "Mode 1（日本手）", "左：升降／方向　　右：油門／副翼"]], c.mode, func(x): c.mode = x; app._layout(); app.set_throttle_stick(app.input.thr); app.build_buttons())
	g = _group("手感")
	var cur := ""
	for f in FEEL: if int(c.rate) == f[1] and int(c.expo) == f[2]: cur = f[0]
	_seg(g, "快速選擇", FEEL.map(func(f): return [f[0], f[0]]), cur, func(x):
		for f in FEEL: if f[0] == x: c.rate = f[1]; c.expo = f[2])
	var row := K.hbox(g, 14); var w0 := cw; cw -= 0.0 if ph else 104.0
	var sl := K.vbox(row, 0); sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider(sl, "舵量", 30, 130, 5, c.rate, func(x): return "%d%%" % x, func(x): c.rate = x; _redraw())
	_slider(sl, "Expo", 0, 80, 5, c.expo, func(x): return "%d%%" % x, func(x): c.expo = x; _redraw())
	cw = w0
	if not ph: _add_curve(row)
	_note(g, ("" if ph else "右邊的曲線是打舵量對應的實際舵量。") + "Expo 越高，搖桿中間越柔和，打到底的舵量不變。")
	g = _group("畫面上的搖桿")
	if not ph: _switch(g, "顯示搖桿", "用滑鼠拖；平常用鍵盤或遙控器就不需要", c.padScreen, func(): c.padScreen = not c.padScreen; app.apply_ctrl_mode())
	if not ph and not c.padScreen: return
	_slider(g, "大小", 70, 130, 5, c.stickSz, func(x): return "%d%%" % x, func(x): c.stickSz = x; app._layout_fly())
	_slider(g, "不透明度", 20, 100, 10, c.stickA, func(x): return "%d%%" % x, func(x): c.stickA = x; app._layout_fly())

func _redraw() -> void:
	if curve: curve.queue_redraw()

func _add_curve(row: Node) -> void:
	curve = Control.new(); curve.custom_minimum_size = Vector2(90, 84); curve.size_flags_vertical = Control.SIZE_SHRINK_CENTER; curve.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(curve)
	curve.draw.connect(_draw_curve)

func _draw_curve() -> void:
	var s := curve.size; var p := PackedVector2Array(); var r: float = app.cfg.rate / 100.0
	curve.draw_style_box(K.sbox(Color(0, 0, 0, 0.32), 8), Rect2(Vector2.ZERO, s))
	curve.draw_line(Vector2(0, s.y / 2), Vector2(s.x, s.y / 2), Color(1, 1, 1, 0.18)); curve.draw_line(Vector2(s.x / 2, 0), Vector2(s.x / 2, s.y), Color(1, 1, 1, 0.18))
	for i in 33:
		var x := i / 16.0 - 1.0
		p.append(Vector2((x + 1) * 0.5 * (s.x - 8) + 4, s.y / 2 - app.expo(x) * r / 1.3 * (s.y / 2 - 4)))
	curve.draw_polyline(p, K.ORANGE, 2.0, true)

# ---------- 輔助 ----------
func _tab_as() -> void:
	var c: Dictionary = app.cfg; var a: Dictionary = c["as"]; var off: bool = not c.assist
	var g := _group()
	_switch(g, "輔助模式", "正式測驗一律不提供輔助", c.assist, func(): c.assist = not c.assist; app.update_assist_btn())
	if off: return
	_slider(g, "輔助強度", 0, 100, 10, c.assistLvl, func(x): return "只提示" if x == 0 else "%d%%" % x, func(x): c.assistLvl = x)
	_note(g, "越高，自動修正的力道越大。慢慢調低就能逐步自己接手。")
	g = _group("要哪些輔助")
	var gr := GridContainer.new(); gr.columns = 1 if ph else 2; gr.add_theme_constant_override("h_separation", 26); gr.add_theme_constant_override("v_separation", 4); gr.mouse_filter = Control.MOUSE_FILTER_IGNORE; g.add_child(gr)
	var w0 := cw; cw = cw if ph else (cw - 24 - 26) / 2 + 24
	for o in [["route", "航線轉彎", "練習五邊／8 字時，到轉彎點自動壓坡度並補升降舵"], ["stall", "失速保護", "速度太慢、拉太多時自動壓機頭"], ["coord", "協調轉彎", "自動配合方向舵，轉彎不側滑"], ["roll", "滑跑保持直線", "起飛滑跑自動對正跑道中心線"], ["reverse", "迎面左右反向", "飛機朝你飛來時，左右操作自動反過來"], ["marker", "方向標記", "在飛機旁顯示機頭方向與高度"]]:
		var k: String = o[0]
		_switch(gr, o[1], o[2], a[k], func(): a[k] = not a[k])
	cw = w0

# ---------- 風 ----------
func _tab_env() -> void:
	var c: Dictionary = app.cfg
	var w: Weather = app.weather; var set_wx := func(k: String): return func(x): c[k] = x; w.refresh(); app.apply_wind()
	var g := _group("時間與天氣")
	var note := "%s，%s，%s。考照與教學固定用一般白天，條件才公平。" % [w.clock_text(), w.name_text(), w.wind_text()]
	_seg(g, "場景", [["live", "跟著竹田現在", note], ["manual", "自己選"]], c.wx, set_wx.call("wx"))
	if c.wx == "manual":
		_seg(g, "時段", Weather.HOURS.map(func(h): return [h[1], h[0]]), c.wxh, set_wx.call("wxh"))
		_seg(g, "天氣", Weather.KINDS.keys().map(func(k): return [k, Weather.KINDS[k][0]]), c.wxk, set_wx.call("wxk"))
	else: _note(g, Weather.CREDIT + "（每 15 分鐘更新）")
	g = _group("風" if w.live_wind() == null else "風（現在用竹田的真實風，下面是離線或自己選天氣時用的）"); var cur := ""
	for f in WIND: if int(c.wind) == f[1] and (int(c.gust) == f[2] or f[1] == 0): cur = f[0]
	_seg(g, "快速選擇", WIND.map(func(f): return [f[0], f[0]]), cur, func(x):
		for f in WIND: if f[0] == x: c.wind = f[1]; c.gust = f[2]
		app.apply_wind())
	_slider(g, "風速", 0, 10, 1, c.wind, func(x): return "%d m/s" % x, func(x): c.wind = x; app.apply_wind())
	_slider(g, "陣風", 0, 100, 10, c.gust, func(x): return "%d%%" % x, func(x): c.gust = x; app.apply_wind())
	_seg(g, "起飛風向", [[0, "逆風"], [1, "左側風", "風從左邊吹來。起飛和降落要用方向舵與副翼抵著，飛機才不會被推離跑道。"], [2, "右側風", "風從右邊吹來。起飛和降落要用方向舵與副翼抵著，飛機才不會被推離跑道。"], [3, "順風", "滑跑距離會變長，實際飛行要避免順風起降。"]], c.wdir, func(x): c.wdir = x; app.apply_wind())
	_note(v, "靠近地面風會變弱，越高越強。側風和順風只用在自由模式，教學與考照固定逆風起飛。")

# ---------- 畫面聲音 ----------
func _tab_gfx() -> void:
	var c: Dictionary = app.cfg
	var g := _group()
	_seg(g, "畫質", [[0, "省電", "關閉陰影、降低解析度，最順也最省電。"], [2, "平衡", "保留陰影，解析度略降。覺得卡或手機發燙時先試這個。"], [1, "高", "完整解析度、陰影與模型細節。"]], c.qual, func(x): c.qual = x; app._apply_quality())
	_seg(g, "幀率上限", [[0, "跟隨螢幕"], [60, "60"], [30, "30", "最省電，但快速滾轉會比較不連貫。"]], c.fps, func(x): c.fps = x; app._apply_quality())
	_switch(g, "自動維持順暢", "卡頓時自動降低解析度與場景密度，順了再調回來", c.autoq, func(): c.autoq = not c.autoq; app._apply_quality())
	_switch(g, "顯示幀率", "左上角顯示每秒畫面數、3D 解析度、實景顆數", c.showFps, func(): c.showFps = not c.showFps)
	g = _group()
	_slider(g, "引擎聲音", 0, 100, 10, c.vol, func(x): return "%d%%" % x, func(x): c.vol = x)

# ---------- 遙控器 ----------
func _tab_pad() -> void:
	var c: Dictionary = app.cfg
	var g := _group()
	_switch(g, "使用遙控器", "", c.pad, func(): c.pad = not c.pad)
	var row := K.hbox(g, 10); row.custom_minimum_size.y = 48
	pad_l = K.wrap(K.lbl(row, "", 13)); pad_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL; pad_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; pad_l.custom_minimum_size.x = cw - 190
	if wiz < 0:
		var b := K.btn(row, "快速設定", _wiz_start, 15, 40); K.set_btn_on(b, true); b.size_flags_vertical = Control.SIZE_SHRINK_CENTER; b.custom_minimum_size.x = 110
	else:
		var b := K.btn(row, "取消", func(): wiz = -1; refresh(), 14, 40); b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var p := K.panel(g, K.sbox(Color(1, 0.48, 0.1, 0.16), 10, K.ORANGE, 2, Vector4(12, 14, 12, 14)))
		wiz_l = K.wrap(K.lbl(p, "", 17, true), cw - 60); wiz_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var gap := Control.new(); gap.custom_minimum_size.y = 8; g.add_child(gap)
	g = _group("各通道（點軸名稱可以手動更換）")
	for f in CH:
		var mp: Array = c.map[f]
		var r := K.hbox(g, 8); r.custom_minimum_size.y = 52 if ph else 42
		var n := K.lbl(r, CH[f], 16 if ph else 15); n.custom_minimum_size.x = 72; n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var pv := func(d: int) -> void:
			var lo := -1 if f == "mode" else 0
			mp[0] = wrapi(int(mp[0]) + d, lo, AXN.size()); app.save(); refresh()
		var cs := [K.btn(r, "‹", pv.bind(-1), 18, 34)]
		var ax := K.btn(r, "不使用" if int(mp[0]) < 0 else AXN[int(mp[0])], pv.bind(1), 13, 34); ax.custom_minimum_size.x = 66; cs.append(ax)
		cs.append(K.btn(r, "›", pv.bind(1), 18, 34))
		var bar := Control.new(); bar.custom_minimum_size = Vector2(80, 10); bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER; bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; r.add_child(bar)
		bar.set_meta("v", 0.0); bar.draw.connect(_draw_bar.bind(bar, f == "thr")); bars[f] = bar
		var rv := K.btn(r, "反向", func(): mp[1] = not mp[1]; app.save(); refresh(), 13, 34); K.set_btn_on(rv, mp[1]); cs.append(rv)
		for x in cs: x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_note(g, "往右打、油門往上推、升降往下拉時，橘色要往右增加；相反就按「反向」。「自穩開關」可指定遙控器上的一個開關，正值是自穩、負值是手動。")

func _draw_bar(b: Control, from_left: bool) -> void:
	var s := b.size; var x: float = clampf(b.get_meta("v"), -1.0, 1.0)
	b.draw_style_box(K.sbox(Color(0, 0, 0, 0.45), 5), Rect2(Vector2.ZERO, s))
	var a := 0.0 if from_left else s.x / 2; var e := (x + 1) * 0.5 * s.x
	b.draw_style_box(K.sbox(K.ORANGE, 4), Rect2(minf(a, e), 0, absf(e - a), s.y))
	if not from_left: b.draw_rect(Rect2(s.x / 2 - 1, -2, 2, s.y + 4), Color(1, 1, 1, 0.5))

func pad_ok() -> bool: return app.pad_axes != null and app.now_t - app.pad_seen < 3.0

func _wiz_start() -> void:
	app.poll_pad()
	if not pad_ok(): say("還沒連上遙控器，請先接好 USB 線"); return
	wiz = 0; wiz_back = false; wiz_hold = -1.0; wiz_base = app.pad_axes.duplicate(); refresh()

func _wiz_tick(dt: float) -> void:
	if not pad_ok(): wiz = -1; say("遙控器斷線了"); refresh(); return
	var ax: Array = app.pad_axes
	if wiz_hold < 0:                       # 開始前先等搖桿靜止，記下原位
		wiz_l.text = "油門收到最低，其他搖桿放中間，不要動…"
		for i in ax.size(): if absf(ax[i] - wiz_base[i]) > 0.05: wiz_hold = -1.0; wiz_base = ax.duplicate()
		wiz_hold = minf(wiz_hold + dt * 0.6, 0.0)
		return
	if wiz_back:
		wiz_l.text = "很好，放回原位"
		if absf(ax[int(app.cfg.map[WIZ[wiz - 1][0]][0])] - wiz_base[int(app.cfg.map[WIZ[wiz - 1][0]][0])]) < 0.25: wiz_back = false; wiz_hold = 0.0
		return
	wiz_l.text = "%d／%d　%s" % [wiz + 1, WIZ.size(), WIZ[wiz][1]]
	var used := []
	for i in wiz: used.append(int(app.cfg.map[WIZ[i][0]][0]))
	var best := -1; var bd := 0.6
	for i in ax.size():
		var d := absf(ax[i] - wiz_base[i])
		if d > bd and not i in used: best = i; bd = d
	if best < 0: wiz_hold = 0.0; return
	wiz_hold += dt
	if wiz_hold < 0.35: return
	app.cfg.map[WIZ[wiz][0]] = [best, ax[best] < wiz_base[best]]
	app.save(); wiz += 1; wiz_back = true; wiz_hold = 0.0
	if wiz >= WIZ.size():
		wiz = -1; app.cfg.pad = true; app.save(); say("遙控器設定完成 ✓", 5.0); refresh()

func tick(dt: float) -> void:
	if msg_t > 0:
		msg_t -= dt
		if msg_t <= 0: msg.text = ""
	if tab != "pad" or pad_l == null: return
	app.poll_pad()
	var ok := pad_ok()
	pad_l.text = ("已連接：" + (app.pad_name if app.pad_name != "" else "USB 遙控器")) if ok else ("用 USB 線接上%s，遙控器選「搖桿 (Joystick)」模式" % ("電腦" if app.desktop else "手機（OTG）"))
	pad_l.add_theme_color_override("font_color", Color("7be0a8") if ok else Color(1, 1, 1, 0.7))
	for f in bars:
		var mp: Array = app.cfg.map[f]
		var x: float = app.pad_axes[int(mp[0])] if ok and int(mp[0]) >= 0 else (-1.0 if f == "thr" else 0.0)
		if ok and mp[1]: x = -x
		if absf(x - bars[f].get_meta("v")) > 0.004: bars[f].set_meta("v", x); bars[f].queue_redraw()
	if wiz >= 0 and wiz_l: _wiz_tick(dt)

# ---------- 鍵盤（電腦版）----------
func _tab_key() -> void:
	var g := _group()
	var gr := GridContainer.new(); gr.columns = 2; gr.add_theme_constant_override("h_separation", 24); gr.add_theme_constant_override("v_separation", 8); gr.mouse_filter = Control.MOUSE_FILTER_IGNORE; g.add_child(gr)
	for it in [[["W", "S"], "油門"], [["A", "D"], "方向舵"], [["←", "→"], "副翼"], [["↑", "↓"], "升降舵（↓ 抬頭）"], [["F"], "空中開始"], [["R"], "重置"], [["C"], "換視角"], [["V"], "換小窗"], [["M"], "自穩／手動"], [["Esc"], "設定"], [["F11"], "全螢幕"]]:
		var h := K.hbox(gr, 5); h.custom_minimum_size = Vector2((cw - 48) / 2, 32)
		for kk in it[0]:
			var kc := K.card(h, K.sbox(Color(1, 1, 1, 0.14), 6, Color(1, 1, 1, 0.25), 1, Vector4(2, 7, 2, 7)))
			var kl := K.lbl(kc[1], kk, 13, true); kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; kc[0].custom_minimum_size.x = 28; kc[0].size_flags_vertical = Control.SIZE_SHRINK_CENTER
		K.lbl(h, it[1], 14).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
