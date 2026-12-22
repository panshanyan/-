# Jolt 用的地面：跟著飛機移動的高度場（128 公尺見方，4 公尺一格），高度和畫面地形同一個公式
class_name GroundBody
extends StaticBody3D

const CELL := 4.0
const NC := 33
var _c := Vector2(1e9, 1e9)
var _shape := HeightMapShape3D.new()
var _wait := 0

func _init() -> void:
	name = "GroundBody"; collision_layer = PlaneBody.L_GROUND; collision_mask = 0
	var pm := PhysicsMaterial.new(); pm.friction = 0.8; pm.bounce = 0.0; physics_material_override = pm
	_shape.map_width = NC; _shape.map_depth = NC
	var cs := CollisionShape3D.new(); cs.shape = _shape; cs.scale = Vector3.ONE * CELL; add_child(cs)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

func ready_at(p: Vector3) -> bool: return _wait <= 0 and absf(p.x - _c.x) < 60.0 and absf(p.z - _c.y) < 60.0

func follow(p: Vector3) -> void:
	if _wait > 0: _wait -= 1
	if absf(p.x - _c.x) < 26.0 and absf(p.z - _c.y) < 26.0: return
	_c = Vector2(roundf(p.x / CELL) * CELL, roundf(p.z / CELL) * CELL)
	var a := PackedFloat32Array(); a.resize(NC * NC)
	var h := (NC - 1) / 2.0
	for z in NC:
		for x in NC: a[z * NC + x] = Terrain.height(_c.x + (x - h) * CELL, _c.y + (z - h) * CELL) / CELL
	_shape.map_data = a
	position = Vector3(_c.x, 0, _c.y); _wait = 2                 # 物理空間下一格才會更新
