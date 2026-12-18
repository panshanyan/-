extends SceneTree
func _init() -> void:
	var s: PackedScene = load("res://models/f104_rc.glb")
	var n: Node3D = s.instantiate()
	root.add_child(n)
	var box := AABB(); var first := true
	var stack := [n]
	while stack.size():
		var c = stack.pop_back()
		stack.append_array(c.get_children())
		if c is MeshInstance3D:
			var b: AABB = c.global_transform * c.get_aabb()
			box = b if first else box.merge(b); first = false
	print("plane AABB ", box)
	quit()
