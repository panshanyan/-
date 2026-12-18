# 觸控搖桿（模式 2）：左半邊＝油門（上下、放手不回中）＋方向舵（左右）；右半邊＝升降舵＋副翼（放手回中）
# 手指放在畫面左／右半邊任何位置，搖桿就以按下點為中心
class_name TouchStick
extends Control

var left := true
var throttle := false
var active := false
var value := Vector2.ZERO          # x 右+、y 上+（-1..1）
var _id := -1
var _center := Vector2.ZERO
var _knob := Vector2.ZERO
var _thr := -1.0                   # 油門目前位置（-1..1，對應 0..100%）
const R := 90.0

func set_throttle(t: float) -> void:
	_thr = t * 2.0 - 1.0; value = Vector2(0, _thr); active = false; queue_redraw()

func _home() -> Vector2:
	var s := get_viewport_rect().size
	return Vector2(s.x * (0.14 if left else 0.86), s.y * 0.68)

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree(): return          # 展示頁時不接手勢
	var s := get_viewport_rect().size
	if e is InputEventScreenTouch:
		var mine: bool = (e.position.x < s.x * 0.5) == left
		if e.pressed and _id == -1 and mine and e.position.y > s.y * 0.22:
			_id = e.index; active = true
			_center = e.position - (Vector2(0, -_thr * R) if throttle else Vector2.ZERO)
			_move(e.position)
		elif not e.pressed and e.index == _id:
			_id = -1
			if throttle: value.x = 0.0       # 方向舵回中、油門停在原位
			else: value = Vector2.ZERO
			queue_redraw()
	elif e is InputEventScreenDrag and e.index == _id:
		_move(e.position)

func _move(p: Vector2) -> void:
	var d := (p - _center) / R
	d = d.clamp(Vector2(-1, -1), Vector2(1, 1))
	value = Vector2(d.x, -d.y)
	if throttle: _thr = value.y
	queue_redraw()

func _process(_dt: float) -> void:
	if _id == -1 and not throttle and value != Vector2.ZERO: value = Vector2.ZERO

func _draw() -> void:
	var c := _center if _id != -1 else _home()
	draw_circle(c, R, Color(1, 1, 1, 0.10))
	draw_arc(c, R, 0, TAU, 48, Color(1, 1, 1, 0.35), 2.0)
	var k := c + Vector2(value.x, -value.y) * R
	if throttle and _id == -1: k = c + Vector2(0, -_thr * R)
	draw_circle(k, 30, Color(1, 1, 1, 0.55))
	draw_string(get_theme_default_font(), c + Vector2(-60, R + 30), "油門 / 方向" if left else "升降 / 副翼", HORIZONTAL_ALIGNMENT_CENTER, 120, 18, Color(1, 1, 1, 0.7))
