extends Node
## Sound (autoload "Sfx"). Plays named one-shots from res://assets/audio/sfx/<name>.(wav|ogg) through a small voice pool
## and cross-fades music tracks. Missing files are silently skipped so the game runs before audio exists.

const VOICES := 20
var _players: Array = []
var _next := 0
var _cache := {}
var _last := {}
var music_a: AudioStreamPlayer
var music_b: AudioStreamPlayer
var _music_name := ""
var _tw_in: Tween
var _tw_out: Tween
var sfx_volume := 1.0
var music_volume := 0.7
var muted := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var pl := AudioStreamPlayer.new()
		add_child(pl)
		_players.append(pl)
	music_a = AudioStreamPlayer.new(); add_child(music_a)
	music_b = AudioStreamPlayer.new(); add_child(music_b)

func _stream(name: String, dir: String) -> AudioStream:
	var key := dir + "/" + name
	if _cache.has(key):
		return _cache[key]
	var st: AudioStream = null
	for ext in ["ogg", "wav", "mp3"]:
		var path := "res://assets/audio/%s/%s.%s" % [dir, name, ext]
		if ResourceLoader.exists(path):
			st = load(path)
			break
	_cache[key] = st
	return st

func play(name: String, vol_db: float = 0.0, pitch: float = 1.0) -> void:
	if muted:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(name, -1000)) < 28:
		return
	_last[name] = now
	var st := _stream(name, "sfx")
	if st == null:
		return
	var pl: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % VOICES
	pl.stream = st
	pl.volume_db = vol_db + linear_to_db(maxf(0.0001, sfx_volume))
	pl.pitch_scale = pitch
	pl.play()

func music(name: String, fade: float = 1.5) -> void:
	if name == _music_name:
		return
	_music_name = name
	var st := _stream(name, "music") if name != "" else null
	if st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	elif st is AudioStreamWAV:
		(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(st as AudioStreamWAV).loop_end = int((st as AudioStreamWAV).get_length() * (st as AudioStreamWAV).mix_rate)
	var old := music_a
	music_a = music_b
	music_b = old
	if _tw_out != null and _tw_out.is_valid():
		_tw_out.kill()
	if _tw_in != null and _tw_in.is_valid():
		_tw_in.kill()
	music_a.stop()
	if old.playing:
		_tw_out = create_tween()
		_tw_out.tween_property(old, "volume_db", -60.0, maxf(0.05, fade))
		_tw_out.tween_callback(old.stop)
	if st:
		music_a.stream = st
		music_a.volume_db = -60.0
		music_a.play()
		_tw_in = create_tween()
		_tw_in.tween_property(music_a, "volume_db", linear_to_db(maxf(0.0001, music_volume)), maxf(0.05, fade)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func set_music_volume(v: float) -> void:
	music_volume = v
	if music_a.playing:
		music_a.volume_db = linear_to_db(maxf(0.0001, v))
