# 地形高度：與網頁版 web/terrain.js 相同（機場周圍平坦，外圍丘陵與遠山）
class_name Terrain

# 3DGS 場地的實測地面：data/hf_<代號>.bin（"RCHF"、格數、格距、高度 float32、地面顏色 RGB8）；沒有就用公式地形
static var hf := PackedFloat32Array()
static var hf_col := PackedByteArray()
static var hf_n := 0
static var hf_cell := 4.0

static func use_site(key: String) -> void:
	hf_n = 0; hf = PackedFloat32Array(); hf_col = PackedByteArray()
	var f := FileAccess.open("res://data/hf_%s.bin" % key, FileAccess.READ) if FileAccess.file_exists("res://data/hf_%s.bin" % key) else null
	if f == null or f.get_buffer(4) != "RCHF".to_ascii_buffer(): return
	var n := f.get_32(); hf_cell = f.get_float()
	hf = f.get_buffer(n * n * 4).to_float32_array(); hf_col = f.get_buffer(n * n * 3); hf_n = n

# 實測地面：雙線性內插；超出範圍回傳 NAN
static func measured(x: float, z: float) -> float:
	var h := (hf_n - 1) * 0.5
	var u := x / hf_cell + h; var v := z / hf_cell + h
	if u < 0.0 or v < 0.0 or u >= hf_n - 1 or v >= hf_n - 1: return NAN
	var i := int(u); var j := int(v); var a := u - i; var b := v - j; var k := j * hf_n + i
	return lerpf(lerpf(hf[k], hf[k + 1], a), lerpf(hf[k + hf_n], hf[k + hf_n + 1], a), b)

static func height(x: float, z: float) -> float:
	if hf_n > 0:
		var m := measured(x, z)
		return 0.0 if is_nan(m) else m          # 實測範圍外是平地（屏東平原），遠景用照片
	var r := Vector2(x, z * 0.8).length()
	var flat := 260.0
	if r < flat: return 0.0
	var t: float = min(1.0, (r - flat) / 500.0)
	var k := t * t * (3.0 - 2.0 * t)
	var n := sin(x * 0.006 + 1.3) * cos(z * 0.005 - 0.7) * 28.0 + sin(x * 0.017 + z * 0.011) * 9.0 + cos(x * 0.031 - z * 0.027 + 2.0) * 4.0
	var mountain: float = max(0.0, r - 900.0) * 0.12
	return k * (n + 22.0) + mountain
