# 引擎聲音：鋸齒波＋方波（低八度）→ 低通濾波 → 音量（和網頁版 Web Audio 的做法相同）
class_name EngineSynth
extends AudioStreamPlayer

const RATE := 22050.0
var pb: AudioStreamGeneratorPlayback
var f := 100.0          # 目標音高
var fc := 900.0         # 低通截止頻率
var g := 0.0            # 目標音量
var _f := 100.0
var _fc := 900.0
var _g := 0.0
var ph1 := 0.0
var ph2 := 0.0
var lp1 := 0.0
var lp2 := 0.0

func _ready() -> void:
	var gen := AudioStreamGenerator.new(); gen.mix_rate = RATE; gen.buffer_length = 0.12
	stream = gen; play(); pb = get_stream_playback()

func _process(_dt: float) -> void:
	if pb == null: return
	var n := pb.get_frames_available()
	if n <= 0: return
	# 參數平滑（時間常數約 0.08–0.1 秒，和 setTargetAtTime 相同）
	var k1 := 1.0 - exp(-1.0 / (0.08 * RATE)); var k2 := 1.0 - exp(-1.0 / (0.1 * RATE))
	var buf := PackedVector2Array(); buf.resize(n)
	for i in n:
		_f += (f - _f) * k1; _fc += (fc - _fc) * k2; _g += (g - _g) * k2
		ph1 = fmod(ph1 + _f / RATE, 1.0); ph2 = fmod(ph2 + _f * 0.5 / RATE, 1.0)
		var x := (ph1 * 2.0 - 1.0) + (0.3 if ph2 < 0.5 else -0.3)
		var a := 1.0 - exp(-TAU * _fc / RATE)          # 兩級一階低通 ≈ 二階
		lp1 += (x - lp1) * a; lp2 += (lp1 - lp2) * a
		var s := lp2 * _g
		buf[i] = Vector2(s, s)
	pb.push_buffer(buf)
