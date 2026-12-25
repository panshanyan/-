# 3DGS 場地的碰撞：把掃描到的東西切成小方塊（樹、圍牆、房屋、桿子、停著的車都算）
# data/vox_<代號>.bin："RCVX"、nx ny nz、格距、起點 x y z、每格 1 byte（0 空、1 樹木、2 障礙物）
class_name Voxels

const NAMES := ["", "樹", "障礙物"]
var d := PackedByteArray()
var nx := 0
var ny := 0
var nz := 0
var cell := 1.5
var o := Vector3.ZERO

static func load_site(key: String) -> Voxels:
	var p := "res://data/vox_%s.bin" % key
	if not FileAccess.file_exists(p): return null
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null or f.get_buffer(4) != "RCVX".to_ascii_buffer(): return null
	var v := Voxels.new()
	v.nx = f.get_32(); v.ny = f.get_32(); v.nz = f.get_32(); v.cell = f.get_float()
	v.o = Vector3(f.get_float(), f.get_float(), f.get_float())
	v.d = f.get_buffer(v.nx * v.ny * v.nz)
	return v

func at(p: Vector3) -> int:
	var q := (p - o) / cell
	if q.x < 0.0 or q.y < 0.0 or q.z < 0.0: return 0
	var i := int(q.x); var j := int(q.y); var k := int(q.z)
	if i >= nx or j >= ny or k >= nz: return 0
	return d[(j * nz + k) * nx + i]

# 一條線（機翼或機身）有沒有碰到
func line(a: Vector3, b: Vector3) -> String:
	var n := maxi(1, ceili(a.distance_to(b) / (cell * 0.45)))
	for i in n + 1:
		var c := at(a.lerp(b, float(i) / n))
		if c > 0: return NAMES[c]
	return ""
