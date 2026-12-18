# 地形高度：與網頁版 web/terrain.js 相同（機場周圍平坦，外圍丘陵與遠山）
class_name Terrain

static func height(x: float, z: float) -> float:
	var r := Vector2(x, z * 0.8).length()
	var flat := 260.0
	if r < flat: return 0.0
	var t: float = min(1.0, (r - flat) / 500.0)
	var k := t * t * (3.0 - 2.0 * t)
	var n := sin(x * 0.006 + 1.3) * cos(z * 0.005 - 0.7) * 28.0 + sin(x * 0.017 + z * 0.011) * 9.0 + cos(x * 0.031 - z * 0.027 + 2.0) * 4.0
	var mountain: float = max(0.0, r - 900.0) * 0.12
	return k * (n + 22.0) + mountain
