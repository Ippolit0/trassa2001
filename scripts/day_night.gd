class_name DayNight
extends Node
## Цикл дня и ночи. Игровые часы живут в GameState (day_hours, 0..24).
## CanvasModulate красит весь мир, но не HUD — HUD живёт в CanvasLayer со
## своим canvas, что даёт читаемый интерфейс даже ночью.

var _modulate: CanvasModulate

func _ready() -> void:
	_modulate = CanvasModulate.new()
	add_child(_modulate)
	_apply(8.0)

func _process(_delta: float) -> void:
	_apply(GameState.day_hours)

func _apply(h: float) -> void:
	# Ключевые точки светового дня. Лерп между ними — «дёшево и сердито»,
	# но для верхнего вида этого более чем достаточно.
	var keyframes := [
		[0.0, Color(0.42, 0.45, 0.62)],   # глубокая ночь
		[5.0, Color(0.62, 0.52, 0.48)],   # рассвет
		[8.0, Color(1.0, 1.0, 1.0)],      # день
		[18.5, Color(0.98, 0.92, 0.8)],   # закат
		[21.0, Color(0.55, 0.48, 0.55)],  # сумерки
		[23.0, Color(0.42, 0.45, 0.62)],  # ночь
		[24.0, Color(0.42, 0.45, 0.62)],
	]
	for i in range(1, keyframes.size()):
		if h <= float(keyframes[i][0]):
			var a: Dictionary = keyframes[i - 1]
			var b: Dictionary = keyframes[i]
			var t := (h - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001)
			_modulate.color = (a[1] as Color).lerp(b[1] as Color, t)
			return
	_modulate.color = Color(0.42, 0.45, 0.62)
