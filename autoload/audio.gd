extends Node
## Sound effects and music, all synthesised at runtime (no audio files).

const RATE := 22050
const MUSIC_RATE := 11025

var _sfx: Dictionary = {}           # name -> AudioStreamWAV
var _music_cache: Dictionary = {}   # layer index (-1 surface, 7 ending) -> AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _current_track := -999
var _tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
	_build_sfx()
	apply_volumes()


func _ensure_bus(n: String) -> void:
	if AudioServer.get_bus_index(n) == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, n)
		AudioServer.set_bus_send(i, "Master")


func apply_volumes() -> void:
	_set_bus("Master", Settings.master)
	_set_bus("Music", Settings.music)
	_set_bus("SFX", Settings.sfx)


func _set_bus(n: String, v: float) -> void:
	var i := AudioServer.get_bus_index(n)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


func play(sfx_name: String, pitch: float = 1.0, vol_db: float = 0.0) -> void:
	if not _sfx.has(sfx_name):
		return
	for p in _players:
		if not p.playing:
			p.stream = _sfx[sfx_name]
			p.pitch_scale = pitch
			p.volume_db = vol_db
			p.play()
			return


## track: -1 = surface, 0..6 = layers, 7 = ending
func play_music(track: int) -> void:
	if track == _current_track:
		return
	_current_track = track
	var stream := _music_for(track)
	var incoming := _music_b if _music_a.playing and _music_a.volume_db > -40.0 else _music_a
	var outgoing := _music_a if incoming == _music_b else _music_b
	incoming.stream = stream
	incoming.volume_db = -40.0
	incoming.play()
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(incoming, "volume_db", -6.0, 2.0)
	_tween.tween_property(outgoing, "volume_db", -80.0, 2.0)
	_tween.chain().tween_callback(outgoing.stop)


func stop_music() -> void:
	_current_track = -999
	if _tween:
		_tween.kill()
	_music_a.stop()
	_music_b.stop()


# ---------------- synthesis ----------------

func _wav(samples: PackedFloat32Array, rate: int, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		bytes.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


func _build_sfx() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# dig: short filtered noise thump
	_sfx["dig"] = _wav(_noise_burst(rng, 0.09, 0.25, 140.0), RATE)
	# break: crumble
	_sfx["break"] = _wav(_noise_burst(rng, 0.22, 0.45, 260.0), RATE)
	# clang: hard rock, metallic ping
	# critical hit: a bright metallic chime over a heavy thud
	_sfx["crit"] = _wav(_tone([660.0, 990.0, 1485.0], 0.22, 0.32, 14.0), RATE)
	_sfx["clang"] = _wav(_tone([880.0, 1320.0], 0.18, 0.35, 30.0), RATE)
	# pickup: rising blip
	_sfx["pickup"] = _wav(_sweep(520.0, 1040.0, 0.12, 0.3), RATE)
	# rare: arpeggio
	_sfx["rare"] = _wav(_arp([659.3, 784.0, 987.8, 1318.5], 0.09, 0.3), RATE)
	# sell: coin cascade
	_sfx["sell"] = _wav(_arp([987.8, 1318.5, 987.8, 1568.0], 0.06, 0.25), RATE)
	# buy: chime
	_sfx["buy"] = _wav(_arp([523.3, 659.3, 784.0], 0.1, 0.3), RATE)
	# no: low buzz
	_sfx["no"] = _wav(_tone([150.0, 155.0], 0.18, 0.3, 12.0), RATE)
	# splash
	_sfx["splash"] = _wav(_noise_burst(rng, 0.35, 0.35, 900.0), RATE)
	# hit (cave-in)
	_sfx["hit"] = _wav(_noise_burst(rng, 0.3, 0.6, 90.0), RATE)
	# ui tick
	_sfx["ui"] = _wav(_tone([1200.0], 0.03, 0.2, 80.0), RATE)
	# step
	_sfx["step"] = _wav(_noise_burst(rng, 0.03, 0.08, 300.0), RATE)
	# rope
	_sfx["rope"] = _wav(_sweep(300.0, 900.0, 0.5, 0.25), RATE)
	# plug
	_sfx["plug"] = _wav(_noise_burst(rng, 0.12, 0.35, 200.0), RATE)


func _noise_burst(rng: RandomNumberGenerator, dur: float, amp: float, cutoff: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := clampf(cutoff / RATE * 6.28, 0.0, 1.0)
	var y := 0.0
	for i in n:
		var env := pow(1.0 - float(i) / n, 2.0)
		y += a * (rng.randf_range(-1.0, 1.0) - y)
		out[i] = y * amp * 4.0 * env
	return out


func _tone(freqs: Array, dur: float, amp: float, decay: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for f: float in freqs:
			s += sin(TAU * f * t)
		out[i] = s / freqs.size() * amp * exp(-t * decay)
	return out


func _sweep(f0: float, f1: float, dur: float, amp: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var k := float(i) / n
		ph += TAU * lerpf(f0, f1, k) / RATE
		out[i] = (sin(ph) * 0.7 + sign(sin(ph)) * 0.15) * amp * (1.0 - k)
	return out


func _arp(freqs: Array, step: float, amp: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for f: float in freqs:
		out.append_array(_tone([f, f * 2.0], step * 1.6, amp, 14.0).slice(0, int(step * RATE)))
	out.append_array(_tone([float(freqs[-1]), float(freqs[-1]) * 2.0], 0.3, amp, 9.0))
	return out


# Music: a slow pad plus a soft pentatonic pluck pattern, one loop per layer.
func _music_for(track: int) -> AudioStreamWAV:
	if _music_cache.has(track):
		return _music_cache[track]
	var root := 0
	var mood := 0
	if track == -1:
		root = 5
		mood = -1
	elif track == 7:
		root = 7
		mood = -1
	else:
		root = int(Content.LAYERS[track]["root"])
		mood = int(Content.LAYERS[track]["mood"])
	var w := _wav(_compose(track, root, mood), MUSIC_RATE, true)
	_music_cache[track] = w
	return w


func _compose(track: int, root: int, mood: int) -> PackedFloat32Array:
	var bpm := 84.0 - mood * 8.0
	var beat := 60.0 / bpm
	var beats := 16
	var n := int(beat * beats * MUSIC_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var base := 220.0 * pow(2.0, (root - 12 * int(mood >= 2)) / 12.0)
	# major pentatonic when cheerful, minor pentatonic deeper down
	var scale: Array = [0, 2, 4, 7, 9, 12, 14, 16] if mood <= 0 else [0, 3, 5, 7, 10, 12, 15, 17]
	var chords: Array = [[0, 4, 7], [5, 9, 12], [7, 11, 14], [5, 9, 12]] if mood <= 0 else [[0, 3, 7], [-4, 0, 3], [-2, 2, 5], [-5, -2, 2]]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + track
	var notes := []
	for b in beats * 2:
		if rng.randf() < (0.55 if mood <= 1 else 0.35):
			notes.append([b * beat * 0.5, base * 2.0 * pow(2.0, float(scale[rng.randi_range(0, scale.size() - 1)]) / 12.0)])
	var pad_amp := 0.10
	var bar := beat * 4.0
	for i in n:
		var t := float(i) / MUSIC_RATE
		var ci := int(t / bar) % 4
		var chord: Array = chords[ci]
		var tb := fmod(t, bar)
		var env := minf(tb / 0.8, 1.0) * minf((bar - tb) / 0.4, 1.0)
		var s := 0.0
		for semi: int in chord:
			var f := base * pow(2.0, semi / 12.0)
			s += sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t + 0.5)
		s *= pad_amp / chord.size() * env * (0.8 + 0.2 * sin(TAU * 0.25 * t))
		out[i] = s
	for nt: Array in notes:
		var start := int(float(nt[0]) * MUSIC_RATE)
		var f: float = nt[1]
		var length := int(0.9 * MUSIC_RATE)
		for j in length:
			var idx := (start + j) % n
			var tt := float(j) / MUSIC_RATE
			out[idx] += (sin(TAU * f * tt) + 0.25 * sin(TAU * f * 3.0 * tt)) * 0.09 * exp(-tt * 5.0)
	return out
