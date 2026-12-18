# 飛機外觀：網頁版匯出的 GLB；會動的零件（舵面、螺旋槳、起落架、後掠翼、火焰）寫在節點 extras.anim
class_name PlaneModel
extends Node3D

var key := ""
var anims: Array = []
var gear_hide: Array = []
var blades: Array = []
var discs: Array = []
var flames: Array = []
var paint_mats: Array = []
var spin := 0.0
var tris := 0
var meshes: Array[MeshInstance3D] = []

static func make(k: String, paint := "") -> PlaneModel:
	var m := PlaneModel.new(); m.key = k; m.name = "Plane"
	var scene: PackedScene = load("res://models/%s.glb" % k)
	var root := scene.instantiate(); m.add_child(root)
	var stack: Array = [root]
	while stack.size():
		var c = stack.pop_back(); stack.append_array(c.get_children())
		if c.has_meta("extras"): m._anim(c, c.get_meta("extras").get("anim", {}))
		if c is MeshInstance3D and c.mesh:
			m.meshes.append(c)
			for i in c.mesh.get_surface_count():
				if c.mesh is ArrayMesh:
					var n: int = c.mesh.surface_get_array_index_len(i)
					m.tris += (n if n > 0 else c.mesh.surface_get_array_len(i)) / 3
				var mt = c.mesh.surface_get_material(i)
				if mt is StandardMaterial3D:
					if mt.clearcoat_enabled: mt.clearcoat = 0.35       # 亮光漆：反光太強會把白漆映成天空的藍
					if mt.resource_name == "paint":
						mt = mt.duplicate(); c.set_surface_override_material(i, mt); m.paint_mats.append(mt)
					elif mt.metallic > 0.5 and mt.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
						mt.metallic = 0.3; mt.roughness = max(mt.roughness, 0.5)
	if paint != "": m.set_paint(paint)
	return m

func set_paint(hex: String) -> void:
	for mt in paint_mats: mt.albedo_color = Color(hex)

func set_layer(mask: int) -> void:
	for mi in meshes: mi.layers = mask

func _anim(n: Node3D, a: Dictionary) -> void:
	if a.is_empty(): return
	if a.has("axis"):
		var ax := Vector3(a.axis[0], a.axis[1], a.axis[2])
		if ax.length() > 0.5:
			anims.append({"n": n, "rest": n.basis, "axis": ax.normalized(), "ail": float(a.get("ail", 0)), "ele": float(a.get("ele", 0)), "rud": float(a.get("rud", 0)),
				"sweep": float(a.get("sweep", 0)), "gear": float(a.get("gear", 0)), "prop": float(a.get("prop", 0))})
	if a.get("gearHide", 0): gear_hide.append(n)
	if a.get("blades", 0): blades.append(n)
	if a.get("flame", 0): flames.append(n); n.visible = false
	if a.has("disc") and n is MeshInstance3D:
		for i in n.mesh.get_surface_count():
			var m = n.mesh.surface_get_material(i)
			if m is BaseMaterial3D:
				m = m.duplicate(); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.albedo_color.a = 0.0
				n.set_surface_override_material(i, m); discs.append([m, float(a.disc)])

# c：{ail, ele, rud, gear(1＝放下), sweep}；rpm：螺旋槳轉速（rad/s）
func update(c: Dictionary, rpm: float, dt: float) -> void:
	spin = fmod(spin + min(rpm, 40.0) * dt, TAU)              # 高轉速時改用模糊槳盤
	var g: float = c.get("gear", 1.0)
	for p in anims:
		var ang: float = p.ail * c.ail + p.ele * c.ele + p.rud * c.rud + p.sweep * c.get("sweep", 0.0) + p.gear * (1.0 - g) + p.prop * spin
		p.n.basis = p.rest * Basis(p.axis, ang)
	for n in gear_hide: n.visible = g > 0.04 if p_has_rot_gear() else g > 0.5
	for n in blades: n.visible = rpm < 45.0
	for d in discs: d[0].albedo_color.a = clamp((rpm - 20.0) / 60.0, 0.0, d[1])
	var f: float = max(0.0, (rpm / 1500.0 - 0.8) / 0.2)
	for n in flames: n.visible = f > 0.05

var _rot_gear = null
func p_has_rot_gear() -> bool:
	if _rot_gear == null:
		_rot_gear = false
		for p in anims:
			if p.gear != 0.0: _rot_gear = true
	return _rot_gear
