class_name TrafficCar
extends RigidBody2D
## ИИ-трафик. Едет по полилинии дороги как «поездка на точках»: без сложного
## поведения, зато стабильно и дёшево — и не тормозит всё вокруг в пробку.
##
## Решения:
##  - физическое тело (RigidBody2D): столкновения с игроком честные, ИИ не
##    «телепортируется сквозь» фуру;
##  - тормозит перед препятствием впереди по ходу (проверка точек), а не
##    через лидар — экономит CPU на слабых телефонах;
##  - достигнув конца пути, разворачивается и едет обратно: трафик живёт
##    бесконечно без спавна/деспавна.

var path: PackedVector2Array = PackedVector2Array()
var seg := 0
var speed_kmh := 70.0
var _dir := 1.0            # 1.0 — от A к B, -1.0 — обратно
var _seg_t := 0.0
var _braking := false
var _honk_cd := 0.0

func setup(points_m: PackedVector2Array, limit_kmh: float) -> void:
	# Метры -> пиксели мира (1 px = 2 м).
	path = PackedVector2Array()
	for p in points_m:
		path.append(p * MapData.PX_PER_M)
	speed_kmh = limit_kmh * randf_range(0.55, 0.85)

func _ready() -> void:
	mass = 1300.0
	linear_damp = 0.6
	_build_visual()

## Спрайты: 3 цвета легковушек, рандом на спавне. Нет ассетов — заглушка.
func _build_visual() -> void:
	var variant := "car_traffic%d" % (randi_range(1, 3))
	var tex: Texture2D = load("res://assets/sprites/%s.svg" % variant)
	if tex != null:
		var s := Sprite2D.new()
		s.texture = tex
		s.scale = Vector2(4, 4)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		return
	var car := Polygon2D.new()
	car.polygon = PackedVector2Array([
		Vector2(-26, -12), Vector2(26, -12), Vector2(26, 12), Vector2(-26, 12),
	])
	car.color = Color(randf_range(0.3, 0.9), randf_range(0.3, 0.85), randf_range(0.25, 0.8))
	add_child(car)

func _physics_process(delta: float) -> void:
	if path.size() < 2:
		return
	var target := _waypoint()
	var to_target := target - global_position
	var dist := to_target.length()
	if dist < 40.0:
		_advance_segment()
		return
	var dir := to_target.normalized()
	var desired := dir * (speed_kmh * 1.6667)
	_braking = _player_ahead(dir)
	if _braking:
		desired *= 0.15
	rotation = lerp_angle(rotation, dir.angle(), 0.2)
	linear_velocity = linear_velocity.lerp(desired, 0.25)

func _waypoint() -> Vector2:
	if _dir > 0.0:
		return path[mini(seg + 1, path.size() - 1)]
	return path[maxi(seg - 1, 0)]

## Игрок впереди по ходу и близко — притормозим, а вплотную посигналим.
func _player_ahead(dir: Vector2) -> bool:
	var players := get_tree().get_nodes_in_group("player_truck")
	if players.is_empty():
		return false
	var player := players[0] as Node2D
	if player == null:
		return false
	var to_p := player.global_position - global_position
	if to_p.length() > 240.0 or to_p.dot(dir) < 0.0:
		return false
	if to_p.length() < 190.0:
		honk()
	return true

func _advance_segment() -> void:
	seg += int(_dir)
	if seg >= path.size() - 1:
		seg = path.size() - 1
		_dir = -1.0
	elif seg <= 0:
		seg = 0
		_dir = 1.0

## Препятствие впереди: игрок или другой ИИ в конусе по ходу движения.
func set_obstacle_ahead(ahead: bool) -> void:
	_braking = ahead

func honk() -> void:
	if _honk_cd > 0.0:
		return
	_honk_cd = 3.0
	# Звук клаксона подхватывает radio.gd через группу "traffic_honking".
	add_to_group("traffic_honking")
	get_tree().create_timer(0.35).timeout.connect(func(): remove_from_group("traffic_honking"))

func _process(delta: float) -> void:
	if _honk_cd > 0.0:
		_honk_cd -= delta
