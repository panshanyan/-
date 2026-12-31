# 天氣模組：解析、代碼、風向換算、太陽位置；WX_LIVE=1 時另外真的讀一次（只印出來，不影響結果）
extends SceneTree
var bad := 0
func ck(n: String, ok: bool) -> void:
	print(n, " -> ", "ok" if ok else "FAIL"); bad += 0 if ok else 1
func _init() -> void:
	var o := Weather.parse('{"current":{"time":"2026-12-31T13:15","interval":900,"temperature_2m":23.4,"weather_code":61,"cloud_cover":88,"precipitation":0.30,"wind_speed_10m":3.20,"wind_direction_10m":45,"wind_gusts_10m":7.10}}')
	ck("解析", o.temp == 23.4 and o.code == 61 and is_equal_approx(o.cloud, 0.88) and o.dir == 45.0 and o.gust == 7.1)
	ck("缺欄位、壞資料", Weather.parse("{}").is_empty() and Weather.parse("<html>").is_empty() and Weather.parse('{"current":{"temperature_2m":null}}').is_empty() and Weather.parse('{"current":[]}').is_empty())
	ck("沒有陣風也能用", Weather.parse('{"current":{"temperature_2m":20,"weather_code":0,"cloud_cover":0,"wind_speed_10m":2,"wind_direction_10m":360}}').get("gust", 0.0) == 2.0)
	ck("北風往南吹、東風往西吹", Weather.wind_vec(0, 3).is_equal_approx(Vector3(0, 0, 3)) and Weather.wind_vec(90, 3).is_equal_approx(Vector3(-3, 0, 0)))
	ck("風向名稱", Weather.wind_name(44) == "東北風" and Weather.wind_name(350) == "北風" and Weather.wind_name(300) == "西北風" and Weather.wind_name(225) == "西南風")
	for c in [0, 1, 2, 3, 45, 51, 61, 63, 65, 71, 80, 82, 95, 99]: if Weather.of_code(c).size() != 4: bad += 1
	# 屏東：冬至前後日出約 06:36、日落約 17:23；夏至正午太陽幾乎在頭頂（北回歸線附近）；早上在東、傍晚在西
	var el := func(mo: int, d: int, h: float) -> float: return rad_to_deg(asin(Weather.sun_dir(2026, mo, d, h).y))
	print("12/31 日出 06:37 仰角 %.2f，日落 17:26 仰角 %.2f，正午 %.1f；6/21 正午 %.1f" % [el.call(12, 31, 6.62), el.call(12, 31, 17.43), el.call(12, 31, 12.0), el.call(6, 21, 12.0)])
	ck("日出日落", absf(el.call(12, 31, 6.62) + 0.8) < 1.0 and absf(el.call(12, 31, 17.43) + 0.8) < 1.0)
	ck("正午高度", absf(el.call(12, 31, 12.0) - 44.3) < 0.6 and el.call(6, 21, 12.0) > 88.0)
	ck("東升西落", Weather.sun_dir(2026, 12, 31, 7.0).x > 0.8 and Weather.sun_dir(2026, 12, 31, 17.0).x < -0.8 and Weather.sun_dir(2026, 12, 31, 12.0).z > 0.5)
	if OS.get_environment("WX_LIVE") != "": await _live()
	print("RESULT bad=%d" % bad); quit(1 if bad else 0)
func _live() -> void:
	await process_frame
	var h := HTTPRequest.new(); h.timeout = 20; root.add_child(h); h.request(Weather.URL); var r = await h.request_completed
	print("LIVE http ", r[1], " ", r[3].get_string_from_utf8().left(600)); print("LIVE parse ", Weather.parse(r[3].get_string_from_utf8()))
