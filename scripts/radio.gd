class_name GameRadio
extends Node
## Радио и звук двигателя.
##
## Решение по двигателю: звук СИНТЕЗИРУЕТСЯ в рантайме (AudioStreamWAV из
## генератора) — проект остаётся рабочим даже без единого аудио-ассета,
## а тональность крутится от оборотов через pitch_scale.
## Музыка радиостанций — необязательный контент: если в res://assets/radio/
## нет файлов, радио честно сообщает «музыка не установлена» и продолжает
## работать только двигателем. Куда класть треки и какие лицензии брать —
## docs/assets-sources.md.

var engine_player: AudioStreamPlayer
var music_player: AudioStreamPlayer
var horn_player: AudioStreamPlayer
var stations: Array = []
var current_station := -1
var _horn_cd := 0.0

func _ready() -> void:
	engine_player = AudioStreamPlayer.new()
	engine_player.stream = _make_engine_stream()
	engine_player.volume_db = -14.0
	add_child(engine_player)
	engine_player.play()

	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -8.0
	add_child(music_player)
	music_player.finished.connect(_play_next_track)

	horn_player = AudioStreamPlayer.new()
	horn_player.stream = _make_horn_stream()
	horn_player.volume_db = -6.0
	add_child(horn_player)

	_scan_stations()

## Генератор «тракторного» гула: сумма гармоник с целым числом циклов за
## секунду — стык лупа бесшовный, без щелчка.
func _make_engine_stream() -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	for i in range(rate):
		var t := float(i) / float(rate)
		var v := 0.5 * sin(TAU * 55.0 * t)
		v += 0.28 * sin(TAU * 110.0 * t + 1.3)
		v += 0.14 * sin(TAU * 173.0 * t + 0.7)
		v += 0.09 * sin(TAU * 211.0 * t)
		var s := int(clampf(v, -1.0, 1.0) * 20000.0)
		data.append(s & 0xFF)
		data.append((s >> 8) & 0xFF)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = rate
	return wav

func update_engine(kmh: float, max_kmh: float, gas: float) -> void:
	var ratio := clampf(kmh / maxf(max_kmh, 1.0), 0.0, 1.0)
	engine_player.pitch_scale = 0.7 + ratio * 0.55 + gas * 0.1
	engine_player.volume_db = -18.0 + ratio * 10.0 + gas * 4.0

## Клаксон: синтезируем «двухтоновый сигнал» прямоугольниками, без ассетов.
func _make_horn_stream() -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.45
	var len := int(rate * dur)
	var data := PackedByteArray()
	for i in range(len):
		var t := float(i) / float(rate)
		var env := 1.0 - t / dur
		var v := 0.4 * signf(sin(TAU * 349.0 * t))
		v += 0.3 * signf(sin(TAU * 440.0 * t))
		v *= 0.55 * env
		var s := int(clampf(v, -1.0, 1.0) * 20000.0)
		data.append(s & 0xFF)
		data.append((s >> 8) & 0xFF)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

func play_horn() -> void:
	if _horn_cd > 0.0:
		return
	_horn_cd = 1.2
	horn_player.pitch_scale = randf_range(0.9, 1.1)
	horn_player.play()

func _process(delta: float) -> void:
	if _horn_cd > 0.0:
		_horn_cd -= delta

func _scan_stations() -> void:
	stations = [
		{"name": "Трасса FM", "tracks": _list_ogg("res://assets/radio/station_1/")},
		{"name": "Шансон Трак", "tracks": _list_ogg("res://assets/radio/station_2/")},
		{"name": "Ретро-волна", "tracks": _list_ogg("res://assets/radio/station_3/")},
	]

func _list_ogg(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".ogg"):
			out.append(dir_path + fname)
		fname = dir.get_next()
	return out

func station_name() -> String:
	if current_station < 0 or current_station >= stations.size():
		return "Радио выключено"
	return stations[current_station]["name"]

func toggle() -> void:
	if stations.is_empty():
		return
	current_station += 1
	if current_station >= stations.size():
		current_station = -1
		music_player.stop()
		return
	_play_next_track()

func _play_next_track() -> void:
	if current_station < 0 or current_station >= stations.size():
		return
	var tracks: Array = stations[current_station]["tracks"]
	if tracks.is_empty():
		music_player.stop()
		return
	var track: String = tracks[randi() % tracks.size()]
	var stream := load(track)
	if stream != null:
		music_player.stream = stream
		music_player.play()
