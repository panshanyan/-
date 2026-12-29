# 自動更新：讀 GitHub 上的 rcsim-latest/manifest.json（和舊版 App 同一份）
#  - 內容更新：下載 patch（.pck，只含改過的檔案），下次開啟自動套用
#  - 外殼（Godot 引擎／APK）需要更新：提示下載安裝
class_name Updater
extends Node

const BASE := "https://github.com/panshanyan/-/releases/download/"
const MANIFEST := BASE + "rcsim-latest/manifest.json"
var built := {}
var cur := 0
var state := "idle"            # idle / downloading / ready / shell
var latest := 0
var size := 0
var url := ""
var http: HTTPRequest
var m := {}

func _ready() -> void:
	built = _json("res://data/build.json")
	cur = int(built.get("v", 0))
	if OS.has_feature("editor") or cur == 0: return
	http = HTTPRequest.new(); http.use_threads = true; http.timeout = 30; add_child(http)
	await get_tree().create_timer(3.0).timeout
	check()

func plat() -> String: return "windows" if OS.get_name() == "Windows" else "android"

func check() -> void:
	if http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED: return
	http.download_file = ""
	if http.request(MANIFEST + "?t=%d" % Time.get_unix_time_from_system()) != OK: return
	var r = await http.request_completed
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200: return
	var o = JSON.parse_string(r[3].get_string_from_utf8())
	if not o is Dictionary or not o.has("godot"): return
	m = o.godot
	latest = int(m.get("v", 0))
	var p: Dictionary = m.get(plat(), {})
	if int(m.get("shell", 0)) > int(built.get("shell", 0)):
		state = "shell"
		url = BASE + m.tag + "/" + p.get("app", "") if OS.get_name() == "Android" else "https://github.com/panshanyan/-/releases/tag/" + m.tag
		return
	if latest <= cur or not p.has("pck"): return
	var act := _json("user://update/active.json")
	if int(act.get("v", 0)) >= latest: state = "ready"; return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://update"))
	var tmp := "user://update/dl.pck"
	state = "downloading"; size = int(p.get("s", 0))
	http.download_file = tmp; http.timeout = 0          # 場景檔很大，下載不限時間（檢查版本時才限 30 秒）
	if http.request(BASE + m.tag + "/" + p.pck) != OK: state = "idle"; http.timeout = 30; return
	r = await http.request_completed
	http.download_file = ""; http.timeout = 30
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200 or _sha256(tmp) != p.get("h", ""):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp)); state = "idle"; return
	var dst := "user://update/p%d.pck" % latest
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(dst))
	var f := FileAccess.open("user://update/active.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": latest, "pck": dst, "shell": built.get("shell", 0)})); f.close()
	# 只留最新的一份
	for n in DirAccess.get_files_at("user://update"):
		if n.ends_with(".pck") and "user://update/" + n != dst and n != "p%d.pck" % _active_now(): DirAccess.remove_absolute(ProjectSettings.globalize_path("user://update/" + n))
	state = "ready"

func done_bytes() -> int: return http.get_downloaded_bytes() if http else 0

func _active_now() -> int:
	return int(_json("res://data/build.json").get("v", 0))

func _sha256(p: String) -> String:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null: return ""
	var h := HashingContext.new(); h.start(HashingContext.HASH_SHA256)
	while not f.eof_reached(): h.update(f.get_buffer(1 << 20))
	return h.finish().hex_encode()

static func _json(p: String) -> Dictionary:
	if not FileAccess.file_exists(p): return {}
	var o = JSON.parse_string(FileAccess.get_file_as_string(p))
	return o if o is Dictionary else {}

# 舊版（網頁版 App）的設定：WebView 的 localStorage（leveldb）裡 rcsim 這個鍵；再舊一點的存在 SharedPreferences
static func legacy_settings() -> String:
	if OS.get_name() != "Android": return ""
	return scan_legacy(OS.get_user_data_dir().get_base_dir())

static func scan_legacy(app: String) -> String:
	var best := ""
	var dir := app + "/app_webview/Default/Local Storage/leveldb"
	var files := Array(DirAccess.get_files_at(dir))
	files.sort_custom(func(a, b): return FileAccess.get_modified_time(dir + "/" + a) < FileAccess.get_modified_time(dir + "/" + b))
	var key := "_https://appassets.androidplatform.net".to_utf8_buffer()
	key.append(0); key.append(1); key.append_array("rcsim".to_utf8_buffer())
	for n in files:
		if not (n.ends_with(".log") or n.ends_with(".ldb")): continue
		var b := FileAccess.get_file_as_bytes(dir + "/" + n)
		var i := 0
		while true:
			i = _find(b, key, i)
			if i < 0: break
			i += key.size()
			var j := i
			while j < min(i + 12, b.size()) and b[j] != 123: j += 1          # 找到 '{'
			if j < b.size() and b[j] == 123:
				var depth := 0; var k := j
				while k < b.size():
					if b[k] == 123: depth += 1
					elif b[k] == 125:
						depth -= 1
						if depth == 0: break
					k += 1
				var s := b.slice(j, k + 1).get_string_from_ascii()
				if JSON.parse_string(s) is Dictionary: best = s
	if best != "": return best
	var xml := FileAccess.get_file_as_string(app + "/shared_prefs/rcsim.xml")
	var re := RegEx.new(); re.compile('<string name="legacy">(.*?)</string>')
	var mm := re.search(xml)
	if mm:
		var o = JSON.parse_string(mm.get_string(1).xml_unescape())
		if o is Dictionary and o.has("rcsim"): return str(o.rcsim)
	return ""

static func _find(b: PackedByteArray, k: PackedByteArray, from: int) -> int:
	var n := b.size() - k.size()
	var i := from
	while i <= n:
		i = b.find(k[0], i)
		if i < 0 or i > n: return -1
		var ok := true
		for t in range(1, k.size()):
			if b[i + t] != k[t]: ok = false; break
		if ok: return i
		i += 1
	return -1
