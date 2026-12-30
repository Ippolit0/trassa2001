class_name PolicePost
extends Area2D
## Пост ГИБДД / камера контроля скорости. Центральная колоритная механика.
##
## Поведение:
##  - фиксирует превышение лимита + 10 км/ч (запас на «спидометр» игры);
##  - вероятность поимки растёт с «инкогнито» (рейтинг от разговоров с ДПС);
##  - ночью без включённых фар — отдельный повод для остановки;
##  - срабатывает один раз за проезд (кулдаун), чтобы не штрафовать за
##    стояние у камеры.

signal caught(kind: String, speed_kmh: float, limit_kmh: int, extra: Dictionary)

const COOLDOWN := 8.0
var limit_kmh := 90
var kind := "camera"        # camera | post
var _cd := 0.0

func setup(post_kind: String, limit: int) -> void:
	kind = post_kind
	limit_kmh = limit

func _ready() -> void:
	monitoring = true
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(360, MapData.ROAD_HALF_WIDTH * 2.0)
	shape.shape = rect
	add_child(shape)
	rotation = 0.0
	body_entered.connect(_on_body_entered)
	_build_visual()

func _process(delta: float) -> void:
	if _cd > 0.0:
		_cd -= delta

func _build_visual() -> void:
	var tex: Texture2D = load("res://assets/sprites/police_%s.svg" % kind)
	if tex != null:
		var s := Sprite2D.new()
		s.texture = tex
		s.scale = Vector2(4, 4)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		var label := Label.new()
		label.text = "фотофиксация" if kind == "camera" else "ДПС"
		label.position = Vector2(-40, -140)
		label.add_theme_font_size_override("font_size", 20)
		add_child(label)
		return
	var pole := Polygon2D.new()
	pole.polygon = PackedVector2Array([
		Vector2(-6, -80), Vector2(6, -80), Vector2(6, 40), Vector2(-6, 40),
	])
	pole.color = Color(0.45, 0.47, 0.5)
	add_child(pole)
	var box := Polygon2D.new()
	box.polygon = PackedVector2Array([
		Vector2(-18, -96), Vector2(18, -96), Vector2(18, -72), Vector2(-18, -72),
	])
	box.color = Color(0.85, 0.82, 0.3) if kind == "camera" else Color(0.2, 0.35, 0.6)
	add_child(box)
	var label := Label.new()
	label.text = "фотофиксация" if kind == "camera" else "ДПС"
	label.position = Vector2(-40, -120)
	label.add_theme_font_size_override("font_size", 20)
	add_child(label)

func _on_body_entered(body: Node) -> void:
	if _cd > 0.0:
		return
	if not (body is Truck):
		return
	_cd = COOLDOWN
	var truck := body as Truck
	var kmh := absf(truck.linear_velocity.length() / Truck.MAX_PX_PER_KMH)
	var night: bool = GameState.is_night()
	var lights_off: bool = night and not truck.lights_on
	if kmh > limit_kmh + 10.0:
		var p := 0.5 + float(GameState.incognito) / 200.0
		if randf() < p:
			caught.emit("speed", kmh, limit_kmh, {"lights_off": lights_off})
	elif lights_off and randf() < 0.4:
		caught.emit("lights", kmh, limit_kmh, {"lights_off": true})
