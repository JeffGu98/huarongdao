extends Node

const SAMPLE_RATE := 44100

var sound_enabled := true
var haptics_enabled := true

var _slide_players: Array[AudioStreamPlayer] = []
var _slide_cursor := 0
var _multi_players: Array[AudioStreamPlayer] = []
var _multi_cursor := 0
var _fx_players: Array[AudioStreamPlayer] = []
var _fx_cursor := 0

var _wav_slide: AudioStreamWAV
var _wav_slide_multi: AudioStreamWAV
var _wav_lock: AudioStreamWAV
var _wav_row: AudioStreamWAV
var _wav_reject: AudioStreamWAV
var _wav_win: AudioStreamWAV


func _ready() -> void:
	_wav_slide = _build_wood_click(460.0, 0.042, 0.82)
	_wav_slide_multi = _build_wood_multi()
	_wav_lock = _build_marimba_ping(720.0, 0.09, 0.45)
	_wav_row = _build_chord([523.25, 659.25, 783.99], 0.22, 0.55)
	_wav_reject = _build_wood_click(175.0, 0.06, 0.62)
	_wav_win = _build_arpeggio([523.25, 659.25, 783.99, 1046.5], 0.48, 0.62)

	# Pre-bind dedicated players so play() never pays stream-rebind overhead
	for _i in range(4):
		var ps := AudioStreamPlayer.new()
		ps.stream = _wav_slide
		ps.volume_db = -3.0
		add_child(ps)
		_slide_players.append(ps)
	for _i in range(2):
		var pm := AudioStreamPlayer.new()
		pm.stream = _wav_slide_multi
		pm.volume_db = -3.0
		add_child(pm)
		_multi_players.append(pm)
	for _i in range(3):
		var pf := AudioStreamPlayer.new()
		pf.volume_db = -4.0
		add_child(pf)
		_fx_players.append(pf)


func play_slide(tile_count: int = 1) -> void:
	if sound_enabled:
		var pitch := randf_range(0.97, 1.04)
		if tile_count > 1 and not _multi_players.is_empty():
			var pm := _multi_players[_multi_cursor % _multi_players.size()]
			_multi_cursor += 1
			pm.pitch_scale = pitch
			pm.play(0.0)
		elif not _slide_players.is_empty():
			var ps := _slide_players[_slide_cursor % _slide_players.size()]
			_slide_cursor += 1
			ps.pitch_scale = pitch
			ps.play(0.0)
	_vibrate(8 if tile_count == 1 else 14)


func play_lock() -> void:
	if sound_enabled:
		_play_fx(_wav_lock, randf_range(0.98, 1.03), -8.0)


func play_row_clear() -> void:
	if sound_enabled:
		_play_fx(_wav_row, 1.0, -4.0)
	_vibrate(20)


func play_reject() -> void:
	if sound_enabled:
		_play_fx(_wav_reject, 0.95, -6.0)
	_vibrate(16)


func play_win() -> void:
	if sound_enabled:
		_play_fx(_wav_win, 1.0, -2.5)
	_vibrate(42)


func _play_fx(stream: AudioStreamWAV, pitch: float, volume_db: float) -> void:
	if stream == null or _fx_players.is_empty():
		return
	var p := _fx_players[_fx_cursor % _fx_players.size()]
	_fx_cursor += 1
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play(0.0)


func _vibrate(duration_ms: int) -> void:
	if not haptics_enabled:
		return
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		Input.vibrate_handheld(duration_ms)


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v := clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = bytes
	return wav


# Uses cosine-phase attack so sample 0 hits peak wood-knock immediately (zero soft fade-in)
func _build_wood_click(freq: float, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 10.0)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 78.0)
		var body := cos(TAU * freq * t) * 0.68 + cos(TAU * freq * 2.15 * t) * 0.24
		var knock := rng.randf_range(-1.0, 1.0) * exp(-t * 260.0) * 0.55
		samples[i] = clampf((body + knock) * env * gain, -1.0, 1.0)
	return _make_wav(samples)


func _build_wood_multi() -> AudioStreamWAV:
	var dur := 0.085
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var offsets := [0.0, 0.022]
	var freqs := [430.0, 520.0]
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var val := 0.0
		for k in range(offsets.size()):
			var dt := t - float(offsets[k])
			if dt < 0.0:
				continue
			var env := exp(-dt * 72.0)
			var body := cos(TAU * float(freqs[k]) * dt) * 0.62 + cos(TAU * float(freqs[k]) * 2.1 * dt) * 0.22
			var knock := rng.randf_range(-1.0, 1.0) * exp(-dt * 240.0) * 0.45
			val += (body + knock) * env * 0.56
		samples[i] = clampf(val, -1.0, 1.0)
	return _make_wav(samples)


func _build_marimba_ping(freq: float, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 30.0)
		var wave := sin(TAU * freq * t) * 0.8 + sin(TAU * freq * 3.0 * t) * 0.18 * exp(-t * 65.0)
		samples[i] = clampf(wave * env * gain, -1.0, 1.0)
	return _make_wav(samples)


func _build_chord(freqs: Array, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var val := 0.0
		for k in range(freqs.size()):
			var dt := t - float(k) * 0.028
			if dt < 0.0:
				continue
			var env := exp(-dt * 15.0)
			val += sin(TAU * float(freqs[k]) * dt) * env
		samples[i] = clampf(val / float(freqs.size()) * gain * 1.4, -1.0, 1.0)
	return _make_wav(samples)


func _build_arpeggio(freqs: Array, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var val := 0.0
		for k in range(freqs.size()):
			var dt := t - float(k) * 0.07
			if dt < 0.0:
				continue
			var env := exp(-dt * 10.0)
			var f := float(freqs[k])
			val += (sin(TAU * f * dt) * 0.78 + sin(TAU * f * 2.0 * dt) * 0.22) * env
		samples[i] = clampf(val * 0.42 * gain, -1.0, 1.0)
	return _make_wav(samples)
