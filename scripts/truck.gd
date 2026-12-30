class_name Truck
extends RigidBody2D
## Тягач. Физика «карманных шин»: реальный wheel-модель не нужно.
##  - тяга: сила вдоль оси машины (global_transform.x);
##  - сцепление: боковая скорость гасится в _integrate_forces (трение пятна
##    контакта упрощённо) — этого достаточно для аркадного верхнего вида;
##  - руль: целевая угловая скорость, зависит от скорости (на скорости руль
##    «тяжелеет» — грузовик не должен вертеться как юла);
##  - прицеп: PinJoint2D в точке сцепки. У прицепа свой гашенный боковой
##    grip, раскачка получается естественно.
##
## Масштаб: 1 px мира = 2 м (MapData.PX_PER_M = 0.5). Сжатие времени COMPRESS=12
## зашито в пересчётах ниже — единственное место, где оно живёт (MapData).

signal speed_changed(kmh: float)
signal fuel_changed(liters: float)
signal fuel_empty
signal broke_down(reason: String)
signal took_hit(force: float)

const MAX_PX_PER_KMH := 1.6667   # 90 км/ч -> 150 px/s (см. шапку файла)

@export var steer_sensitivity := 1.0

var road_network: Node = null     # MapBuilder — нужен для проверки «съехал ли с дороги»
var spec: Dictionary = {}
var fuel_liters := 90.0
var km_driven := 0.0
var steer_input := 0.0
var gas_input := 0.0
var brake_input := 0.0
var lights_on := false
var engine_dead := false
var cargo_condition := 1.0        # состояние груза 0..1, бьётся при жёстких ударах

var _hitch: Marker2D
var trailer: RigidBody2D = null
var _light_cone: Node2D
var _offroad_time := 0.0
var _km_since_check := 0.0

func setup(truck_id: String) -> void:
	spec = GameState.truck_spec(truck_id)
	fuel_liters = GameState.fuel_liters
	cargo_condition = 1.0
	engine_dead = false
	_refresh_fuel_tank()

func _refresh_fuel_tank() -> void:
	GameState.fuel_liters = fuel_liters

func set_lights(on: bool) -> void:
	lights_on = on
	if _light_cone != null:
		_light_cone.visible = on

func _ready() -> void:
	mass = 2200.0
	linear_damp = 0.4
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	_light_cone = Node2D.new()
	_light_cone.visible = false
	add_child(_light_cone)
	# Конусы ближнего света: два треугольника от фар (y = ±14) вперёд.
	for pts in [
		PackedVector2Array([Vector2(66, -14), Vector2(360, -64), Vector2(360, 8)]),
		PackedVector2Array([Vector2(66, 14), Vector2(360, -8), Vector2(360, 64)]),
	]:
		var cone := Polygon2D.new()
		cone.polygon = pts
		cone.color = Color(1.0, 0.95, 0.55, 0.16)
		_light_cone.add_child(cone)
	_hitch = Marker2D.new()
	# Кабина смотрит в +x локально; сцепка — сзади.
	_hitch.position = Vector2(-40, 0)
	add_child(_hitch)
	_build_visual()

## Визуал: спрайт из res://assets/sprites/ (SVG, масштаб ×4).
## Если ассетов нет — цветная заглушка, чтобы проект всегда запускался.
func _build_visual() -> void:
	var sprite_name: String = str(spec.get("sprite", "truck_gazon"))
	var tex: Texture2D = load("res://assets/sprites/%s.svg" % sprite_name)
	if tex != null:
		var s := Sprite2D.new()
		s.texture = tex
		s.scale = Vector2(4, 4)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		return
	var body := Polygon2D.new()
	var w := 34.0
	var l := 78.0
	body.polygon = PackedVector2Array([
		Vector2(-l, -w), Vector2(l, -w), Vector2(l, w), Vector2(-l, w),
	])
	body.color = Color(0.79, 0.33, 0.18)
	add_child(body)
	var cab := Polygon2D.new()
	cab.polygon = PackedVector2Array([
		Vector2(20, -26), Vector2(64, -26), Vector2(64, 26), Vector2(20, 26),
	])
	cab.color = Color(0.55, 0.58, 0.62)
	add_child(cab)

func attach_trailer(trailer_body: RigidBody2D) -> void:
	if trailer != null:
		return
	trailer = trailer_body
	var joint := PinJoint2D.new()
	joint.global_position = _hitch.global_position
	get_parent().add_child(joint)
	joint.node_a = joint.get_path_to(self)
	joint.node_b = joint.get_path_to(trailer_body)
	# Свободное вращение вокруг пальца — стандартная кинематика седла.

func _physics_process(delta: float) -> void:
	var forward := global_transform.x
	var v := linear_velocity
	var forward_speed := v.dot(forward)
	var kmh := forward_speed / MAX_PX_PER_KMH
	speed_changed.emit(kmh)

	if engine_dead:
		gas_input = 0.0

	# --- Тяга и тормоз -------------------------------------------------------
	var wear_mult: float = 1.0 - 0.5 * GameState.average_wear()
	if gas_input > 0.0 and fuel_liters > 0.0:
		var accel := 38.0 * float(spec["power"]) * wear_mult
		apply_central_force(forward * accel * mass * gas_input)
	elif brake_input > 0.0:
		apply_central_force(-forward * 95000.0 * brake_input)
	else:
		# Выбег: сопротивление воздуха и качение.
		apply_central_force(-forward * forward_speed * mass * 0.06)

	# --- Руль -----------------------------------------------------------------
	var steer := steer_input * steer_sensitivity
	# На скорости руль тяжелее; на месте почти не поворачивает.
	var steer_power := clampf(kmh / 40.0, 0.15, 1.0) * 2.4
	var target_ang := steer * steer_power
	angular_velocity = lerpf(angular_velocity, target_ang, 0.18)

	# --- Расход топлива, износ, усталость -------------------------------------
	var km_delta := absf(forward_speed) * delta / 500.0   # 1 px = 2 м -> 500 px = 1 км
	km_driven += km_delta
	_km_since_check += km_delta
	GameState.statistics["km_driven"] += km_delta
	if fuel_liters > 0.0:
		fuel_liters -= km_delta * float(spec["fuel_100km"]) / 100.0
		fuel_changed.emit(fuel_liters)
		if fuel_liters <= 0.0:
			fuel_liters = 0.0
			fuel_empty.emit()
		GameState.fuel_liters = fuel_liters

	GameState.advance_hours_by_km(km_delta, maxf(kmh, 1.0))
	GameState.fatigue = minf(GameState.fatigue + km_delta * 0.0025, 1.0)

	# --- Дорога / обочина -------------------------------------------------------
	if road_network != null and not road_network.is_on_road(global_position):
		_offroad_time += delta
		linear_velocity *= 0.985
		GameState.wear["tires"] = minf(float(GameState.wear["tires"]) + 0.004 * delta, 1.0)
	else:
		_offroad_time = 0.0

	# --- Поломки и профилактика -------------------------------------------------
	_maybe_breakdown(delta)

func _max_speed_px() -> float:
	return float(spec["max_speed_kmh"]) * MAX_PX_PER_KMH

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	var forward := global_transform.x
	var v := state.linear_velocity
	var fs := v.dot(forward)
	var lateral := v - forward * fs
	# Сцепление: 14% боковой скорости гасится каждый физический тик.
	state.linear_velocity = forward * fs + lateral * 0.86
	if fs > _max_speed_px():
		state.linear_velocity = forward * _max_speed_px()

func _maybe_breakdown(delta: float) -> void:
	# Проверяем раз в ~2 км, а не каждый тик — так проще балансировать.
	if _km_since_check < 2.0:
		return
	_km_since_check = 0.0
	var engine_wear := float(GameState.wear["engine"])
	if engine_wear >= 0.95 and randf() < 0.25:
		engine_dead = true
		broke_down.emit("Двигатель встал. Ремонт — на базе.")

func _on_body_entered(_body: Node) -> void:
	# Сила удара через скорость: быстрый таран бьёт и кузов, и груз.
	var impact := linear_velocity.length()
	if impact > 60.0:
		GameState.wear["body"] = minf(float(GameState.wear["body"]) + impact / 4000.0, 1.0)
		cargo_condition = maxf(cargo_condition - impact / 600.0, 0.0)
		took_hit.emit(impact)

func refill_fuel() -> void:
	fuel_liters = float(spec["fuel_tank"])
	_refresh_fuel_tank()
	fuel_changed.emit(fuel_liters)

func repair_part(part: String) -> void:
	GameState.wear[part] = 0.05

func full_repair() -> void:
	GameState.wear = {"engine": 0.05, "tires": 0.05, "brakes": 0.05, "body": 0.05}
	engine_dead = false
	cargo_condition = 1.0

func sleep_rest() -> void:
	GameState.fatigue = 0.0
