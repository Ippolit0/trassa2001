extends Node
## Главный оркестратор. Держит режимы: MENU -> BASE (на площадке, биржа/гараж)
## -> DRIVE (в дороге). Вся связка модулей живёт здесь — сцены не знают друг
## о друге, всё общение через сигналы и GameState.

enum Mode { MENU, DRIVE }

var mode: int = Mode.MENU
var world: Node2D
var map: MapBuilder
var truck: Truck
var trailer: Trailer
var hud: GameHud
var market: FreightMarket
var radio: GameRadio
var day_night: DayNight
var camera: Camera2D
var menu_root: Control
var _touch_steer := 0.0
var _honk_scan := 0.0

func _ready() -> void:
	_show_menu()

# ============================ МЕНЮ ============================================

func _show_menu() -> void:
	mode = Mode.MENU
	if world != null:
		world.queue_free()
		world = null
	menu_root = Control.new()
	menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(menu_root)

	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.add_theme_constant_override("separation", 20)
	menu_root.add_child(vb)
	var title := Label.new()
	title.text = "ТРАССА 2001"
	title.add_theme_font_size_override("font_size", 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "Дальнобой по-нашему: рейсы, ставки, посты ДПС"
	sub.add_theme_font_size_override("font_size", 24)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)

	var play := Button.new()
	play.text = "В РЕЙС"
	play.custom_minimum_size = Vector2(360, 90)
	play.add_theme_font_size_override("font_size", 40)
	play.pressed.connect(_start_game)
	vb.add_child(play)
	# Позиционируем VBox по центру после первого кадра.
	await get_tree().process_frame
	vb.position = Vector2(640, 360) - vb.size / 2.0

func _start_game() -> void:
	menu_root.get_parent().queue_free()
	menu_root = null
	mode = Mode.DRIVE
	_build_world()

# ============================ МИР =============================================

func _build_world() -> void:
	world = Node2D.new()
	add_child(world)

	map = MapBuilder.new()
	world.add_child(map)
	map.build()

	market = FreightMarket.new()
	add_child(market)
	radio = GameRadio.new()
	add_child(radio)
	day_night = DayNight.new()
	world.add_child(day_night)

	_spawn_player()
	_spawn_traffic()

	camera = Camera2D.new()
	world.add_child(camera)
	camera.make_current()

	hud = GameHud.new()
	add_child(hud)
	hud.setup(truck, market, radio)
	for post in map.get_posts():
		post.caught.connect(hud.show_fine)

	truck.fuel_empty.connect(func(): hud.toast("Бак пуст. Дальше — только пешком... или АЗС на базе."))
	truck.broke_down.connect(func(reason: String): hud.toast(reason))
	truck.took_hit.connect(func(force: float):
		if force > 120.0:
			hud.toast("Удар! Груз побит."))

func _spawn_player() -> void:
	truck = Truck.new()
	truck.setup(GameState.current_truck_id)
	truck.road_network = map
	truck.add_to_group("player_truck")
	truck.global_position = MapData.node_pos("orlov") * MapData.PX_PER_M + Vector2(300, 200)
	world.add_child(truck)
	if bool(GameState.truck_spec(GameState.current_truck_id).get("has_trailer", false)):
		trailer = Trailer.new()
		world.add_child(trailer)
		trailer.global_position = truck.global_position + Vector2(-200, 0)
		truck.attach_trailer(trailer)
	truck.speed_changed.connect(func(_k: float):
		radio.update_engine(
			absf(truck.linear_velocity.length() / Truck.MAX_PX_PER_KMH),
			float(GameState.truck_spec(GameState.current_truck_id)["max_speed_kmh"]),
			truck.gas_input))

func _spawn_traffic() -> void:
	for pl in map.road_polylines():
		var road: Dictionary = pl["road"]
		# TrafficCar.setup ждёт метры (умножает на PX_PER_M сам) — даём оригинал.
		var points_m := MapData.road_points(road)
		var km := MapData.road_km(road)
		var count := int(km / 6.0)
		for i in range(count):
			var car := TrafficCar.new()
			car.setup(points_m, float(road["limit"]))
			# Ставим машину на случайную позицию вдоль полилинии.
			var t := randf_range(0.0, 1.0)
			var idx := clampi(int(t * float(points_m.size() - 1)), 0, points_m.size() - 2)
			car.global_position = points_m[idx].lerp(points_m[idx + 1], randf()) * MapData.PX_PER_M
			car.seg = idx
			world.add_child(car)

# ============================ ИГРОВОЙ ЦИКЛ ====================================

func _process(delta: float) -> void:
	if mode == Mode.MENU or truck == null:
		return
	# Клавиатура для тестов; тач-кнопки HUD пишут прямо в truck.steer_input.
	var kb_steer := 0.0
	if Input.is_action_pressed("steer_left"):
		kb_steer -= 1.0
	if Input.is_action_pressed("steer_right"):
		kb_steer += 1.0
	truck.steer_input = kb_steer if kb_steer != 0.0 else truck.steer_input
	truck.gas_input = maxf(truck.gas_input, 1.0 if Input.is_action_pressed("gas") else 0.0)
	truck.brake_input = maxf(truck.brake_input, 1.0 if Input.is_action_pressed("brake") else 0.0)

	camera.global_position = truck.global_position

	# Часы на стоянке идут быстро (1 с = 1 игровая минута).
	var moving := truck.linear_velocity.length() > 20.0
	if not moving:
		GameState.advance_hours_idle(delta)

	_check_arrival()
	_refresh_action_buttons()

	# Клаксоны поблизости — слушаем с шагом 0.3 с, не каждый кадр.
	_honk_scan -= delta
	if _honk_scan <= 0.0:
		_honk_scan = 0.3
		_scan_honks()

	# 100% усталости: вырубает за рулём до утра — механика из GDD.
	if GameState.fatigue >= 1.0:
		GameState.crash_sleep()
		hud.toast("Вырубило за рулём... Очнулся на обочине утром, выспался.")

func _scan_honks() -> void:
	for c in get_tree().get_nodes_in_group("traffic_honking"):
		if c is Node2D and (c as Node2D).global_position.distance_to(truck.global_position) < 500.0:
			radio.play_horn()
			return

func _check_arrival() -> void:
	if GameState.active_freight.is_empty():
		return
	var f: Dictionary = GameState.active_freight
	var dest: Vector2 = MapData.node_pos(f["to"]) * MapData.PX_PER_M
	if truck.global_position.distance_to(dest) < 500.0:
		var earned := market.finish(GameState.day_hours)
		var msg := "Разгрузка! Получено %d ₽." % earned
		if bool(f.get("bet", false)):
			msg += " Ставка сыграла!"
		hud.toast(msg)

func _refresh_action_buttons() -> void:
	if hud == null:
		return
	var near := hud._nearest_node() != ""
	hud.exchange_btn.disabled = not near
	hud.garage_btn.disabled = not near
	hud.refuel_btn.disabled = not near
