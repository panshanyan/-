extends SceneTree
func _init():
	for f in ["boot","updater","world","ui","plane_model","hangar","synth","lessons","exam","assist","flight_model","main"]:
		var s = load("res://scripts/%s.gd" % f)
		print(f, " -> ", s != null and s.can_instantiate())
	quit()
