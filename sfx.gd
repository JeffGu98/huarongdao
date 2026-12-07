extends Node

const SAMPLE_RATE := 22050

var sound_enabled := true
var haptics_enabled := true

var _players: Array[AudioStreamPlayer] = []
var _player_cursor := 0
var _wav_slide: AudioStreamWAV
var _wav_slide_multi: AudioStreamWAV
var _wav_lock: AudioStreamWAV
var _wav_row: AudioStreamWAV
var _wav_reject: AudioStreamWAV
var _wav_win: AudioStreamWAV


func _ready() -> void:
	for _i in range(6):
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.0
		add_child(p)
		_players.append(p)
	_wav_slide = _build_wood_click(420.0, 0.055, 0.72)
	_wav_slide_multi = _build_wood_multi()
	_wav_lock = _build_marimba_ping(660.0, 0.11, 0.50)
	_wav_row = _build_chord([523.25, 659.25, 783.99], 0.24, 0.55)
	_wav_reject = _build_wood_click(175.0, 0.075, 0.60)
	_wav_win = _build_arpeggio([523.25, 659.25, 783.99, 1046.5], 0.52, 0.62)


func play_slide(tile_count: int = 1) -> void:
	if sound_enabled:
		var wav := _wav_slide_multi if tile_count > 1 else _wav_slide
		var pitch := randf_range(0.96, 1.05)
		_play(wav, pitch, -3.5)
	_vibrate(10 if tile_count == 1 else 16)


func play_lock() -> void:
	if sound_enabled:
		_play(_wav_lock, randf_range(0.98, 1.03), -7.0)


func play_row_clear() -> void:
	if sound_enabled:
		_play(_wav_row, 1.0, -4.0)
	_vibrate(22)


func play_reject() -> void:
	if sound_enabled:
		_play(_wav_reject, 0.95, -6.0)
	_vibrate(18)


func play_win() -> void:
	if sound_enabled:
		_play(_wav_win, 1.0, -2.5)
	_vibrate(45)


func _play(stream: AudioStreamWAV, pitch: float, volume_db: float) -> void:
	if stream == null or _players.is_empty():
		return
	var p := _players[_player_cursor % _players.size()]
	_player_cursor += 1
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()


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


func _build_wood_click(freq: float, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq * 10.0)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 62.0)
		var body := sin(TAU * freq * t) * 0.65 + sin(TAU * freq * 2.15 * t) * 0.25
		var knock := rng.randf_range(-1.0, 1.0) * exp(-t * 190.0) * 0.45
		samples[i] = clampf((body + knock) * env * gain, -1.0, 1.0)
	return _make_wav(samples)


func _build_wood_multi() -> AudioStreamWAV:
	var dur := 0.11
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var offsets := [0.0, 0.028]
	var freqs := [390.0, 470.0]
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var val := 0.0
		for k in range(offsets.size()):
			var dt := t - float(offsets[k])
			if dt < 0.0:
				continue
			var env := exp(-dt * 58.0)
			var body := sin(TAU * float(freqs[k]) * dt) * 0.6 + sin(TAU * float(freqs[k]) * 2.1 * dt) * 0.22
			var knock := rng.randf_range(-1.0, 1.0) * exp(-dt * 180.0) * 0.35
			val += (body + knock) * env * 0.52
		samples[i] = clampf(val, -1.0, 1.0)
	return _make_wav(samples)


func _build_marimba_ping(freq: float, dur: float, gain: float) -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * dur)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 26.0)
		var wave := sin(TAU * freq * t) * 0.8 + sin(TAU * freq * 3.0 * t) * 0.18 * exp(-t * 60.0)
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
			var dt := t - float(k) * 0.032
			if dt < 0.0:
				continue
			var env := exp(-dt * 14.0)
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
			var dt := t - float(k) * 0.075
			if dt < 0.0:
				continue
			var env := exp(-dt * 9.5)
			var f := float(freqs[k])
			val += (sin(TAU * f * dt) * 0.78 + sin(TAU * f * 2.0 * dt) * 0.22) * env
		samples[i] = clampf(val * 0.42 * gain, -1.0, 1.0)
	return _make_wav(samples)
