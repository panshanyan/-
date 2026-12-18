# 啟動：若已下載比 App 內建新的內容更新（patch.pck），先載入再進主畫面
# （這個檔案本身不會被更新覆蓋，請保持簡單）
extends Node

func _ready() -> void:
	var built := _json("res://data/build.json")
	var a := _json("user://update/active.json")
	if a.has("pck") and int(a.get("v", 0)) > int(built.get("v", 0)) and int(a.get("shell", -1)) == int(built.get("shell", 0)) and FileAccess.file_exists(a.pck):
		if not ProjectSettings.load_resource_pack(a.pck, true):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://update/active.json"))
	get_tree().change_scene_to_file.call_deferred("res://main.tscn")

func _json(p: String) -> Dictionary:
	if not FileAccess.file_exists(p): return {}
	var o = JSON.parse_string(FileAccess.get_file_as_string(p))
	return o if o is Dictionary else {}
