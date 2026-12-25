extends SceneTree
func _init():
	for f in ["boot","updater","terrain","voxels","splats","world","ui","plane_model","hangar","synth","lessons","exam","assist","flight_model","jsb_builder","ground_body","plane_body","jsb_model","tune_info","main"]:
		var s = load("res://scripts/%s.gd" % f)
		print(f, " -> ", s != null and s.can_instantiate())
	quit()
