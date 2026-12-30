class_name GameHud
extends CanvasLayer
## Весь UI: HUD вождения, биржа фрахта, гараж, штрафы, настройки, тосты.
## Собирается целиком в коде — ни одного .tscn для UI. Так проще держать
## проект в git и править раскладку точечно.
##
## Сенсорное управление: большие кнопки по бокам. Чувствительность руля —
## слайдер в настройках (GDD §5). Кнопки не крадут фокус у камеры.

var truck: Truck
var market: FreightMarket
var radio: GameRadio

var money_label: Label
var clock_label: Label
var radio_label: Label
var speed_label: Label
var fuel_label: Label
var cargo_label: Label
var fatigue_label: Label
var freight_label: Label
var market_panel: PanelContainer
var garage_panel: PanelContainer
var settings_panel: PanelContainer
var pause_panel: PanelContainer
var fine_panel: PanelContainer
var fine_text: Label
var toast_label: Label
var _toast_tween: Tween
var exchange_btn: Button
var garage_btn: Button
var refuel_btn: Button

func setup(p_truck: Truck, p_market: FreightMarket, p_radio: GameRadio) -> void:
	truck = p_truck
	market = p_market
	radio = p_radio
	_build()
	GameState.money_changed.connect(func(_m: int): money_label.text = _fmt_money())
	GameState.truck_changed.connect(func(_id: String): _refresh_hud())
	truck.speed_changed.connect(func(_k: float): _refresh_hud())
	truck.fuel_changed.connect(func(_l: float): _refresh_hud())

# ============================ ПОСТРОЕНИЕ UI ===================================

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- Верхняя панель: деньги, время, радио, меню ---------------------------
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 12.0
	top.offset_right = -12.0
	top.offset_top = 8.0
	top.add_theme_constant_override("separation", 24)
	root.add_child(top)

	money_label = _label(_fmt_money(), 30)
	top.add_child(money_label)
	clock_label = _label("", 30)
	top.add_child(clock_label)
	radio_label = _label(radio.station_name(), 30)
	radio_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(radio_label)

	var radio_btn := _button("Радио", Vector2(120, 56))
	radio_btn.pressed.connect(_toggle_radio)
	top.add_child(radio_btn)
	var menu_btn := _button("Меню", Vector2(120, 56))
	menu_btn.pressed.connect(func(): pause_panel.visible = true)
	top.add_child(menu_btn)

	# --- Спидометр и состояние (низ по центру-слева) ---------------------------
	var dash := VBoxContainer.new()
	dash.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	dash.offset_left = -140.0
	dash.offset_top = -170.0
	dash.offset_bottom = -12.0
	root.add_child(dash)
	speed_label = _label("0 км/ч", 40)
	dash.add_child(speed_label)
	fuel_label = _label("", 24)
	dash.add_child(fuel_label)
	cargo_label = _label("", 24)
	dash.add_child(cargo_label)
	fatigue_label = _label("", 24)
	dash.add_child(fatigue_label)

	# --- Текущий рейс (верх слева под деньгами) --------------------------------
	freight_label = _label("", 24)
	freight_label.position = Vector2(12, 48)
	freight_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(freight_label)

	# --- Руль: слева ------------------------------------------------------------
	var steer_box := HBoxContainer.new()
	steer_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	steer_box.offset_left = 16.0
	steer_box.offset_bottom = -16.0
	steer_box.offset_top = -180.0
	steer_box.add_theme_constant_override("separation", 16)
	root.add_child(steer_box)
	var left_btn := _button("◀", Vector2(160, 160), 64)
	var right_btn := _button("▶", Vector2(160, 160), 64)
	steer_box.add_child(left_btn)
	steer_box.add_child(right_btn)
	left_btn.button_down.connect(func(): truck.steer_input = -1.0)
	left_btn.button_up.connect(func(): truck.steer_input = 0.0)
	right_btn.button_down.connect(func(): truck.steer_input = 1.0)
	right_btn.button_up.connect(func(): truck.steer_input = 0.0)

	# --- Педали: справа ---------------------------------------------------------
	var pedal_box := HBoxContainer.new()
	pedal_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	pedal_box.offset_right = -16.0
	pedal_box.offset_left = -352.0
	pedal_box.offset_bottom = -16.0
	pedal_box.offset_top = -180.0
	pedal_box.add_theme_constant_override("separation", 16)
	root.add_child(pedal_box)
	var brake_btn := _button("ТОРМОЗ", Vector2(160, 160), 30)
	var gas_btn := _button("ГАЗ", Vector2(160, 160), 34)
	pedal_box.add_child(brake_btn)
	pedal_box.add_child(gas_btn)
	brake_btn.button_down.connect(func(): truck.brake_input = 1.0)
	brake_btn.button_up.connect(func(): truck.brake_input = 0.0)
	gas_btn.button_down.connect(func(): truck.gas_input = 1.0)
	gas_btn.button_up.connect(func(): truck.gas_input = 0.0)

	# --- Фары -------------------------------------------------------------------
	var lights_btn := _button("ФАРЫ", Vector2(120, 56))
	lights_btn.position = Vector2(16, 48 + 40)
	lights_btn.pressed.connect(func():
		truck.set_lights(not truck.lights_on)
		lights_btn.text = "ФАРЫ ВКЛ" if truck.lights_on else "ФАРЫ")
	root.add_child(lights_btn)

	# --- Кнопки действий возле узла ---------------------------------------------
	var action_box := VBoxContainer.new()
	action_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	action_box.offset_left = 140.0
	action_box.offset_top = 10.0
	root.add_child(action_box)
	exchange_btn = _button("БИРЖА", Vector2(160, 56))
	exchange_btn.pressed.connect(func(): _open_market())
	action_box.add_child(exchange_btn)
	garage_btn = _button("ГАРАЖ", Vector2(160, 56))
	garage_btn.pressed.connect(func(): _open_garage())
	action_box.add_child(garage_btn)
	refuel_btn = _button("ЗАПРАВКА", Vector2(160, 56))
	refuel_btn.pressed.connect(func(): _do_refuel())
	action_box.add_child(refuel_btn)

	# --- Тосты -------------------------------------------------------------------
	toast_label = _label("", 30)
	toast_label.set_anchors_preset(Control.PRESET_CENTER)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate = Color(1, 1, 0.6)
	root.add_child(toast_label)
	toast_label.visible = false

	# --- Панели -------------------------------------------------------------------
	market_panel = _panel()
	garage_panel = _panel()
	settings_panel = _panel()
	pause_panel = _panel()
	fine_panel = _panel()
	_build_pause_panel()
	_build_fine_panel()

# ============================ ХЕЛПЕРЫ UI ======================================

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l

func _button(text: String, size: Vector2, font := 26) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.add_theme_font_size_override("font_size", font)
	return b

func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.visible = false
	add_child(p)
	return p

func _close_all() -> void:
	for p in [market_panel, garage_panel, settings_panel, pause_panel, fine_panel]:
		p.visible = false

## Панели пересобираются при каждом открытии — не накапливаем детей.
func _clear_panel(p: PanelContainer) -> void:
	for c in p.get_children():
		c.queue_free()

func _toggle_radio() -> void:
	radio.toggle()
	radio_label.text = radio.station_name()

# ============================ РЕЖИМЫ ЭКРАНОВ ==================================

func _open_market() -> void:
	_close_all()
	_clear_panel(market_panel)
	var node_id := _nearest_node()
	if node_id == "":
		toast("Биржа работает только на площадках — подъезжай к узлу.")
		return
	market.generate_for_node(node_id)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.custom_minimum_size = Vector2(760, 0)
	market_panel.add_child(vb)
	var head := HBoxContainer.new()
	head.add_child(_label("Биржа фрахта — %s" % MapData.node_name(node_id), 32))
	var close := _button("×", Vector2(48, 48), 30)
	close.pressed.connect(func(): _close_all())
	head.add_child(close)
	vb.add_child(head)
	if GameState.active_freight.size() > 0:
		var f: Dictionary = GameState.active_freight
		vb.add_child(_label("В работе: %s → %s (%d км, %s)" % [MapData.node_name(f["from"]), MapData.node_name(f["to"]), int(f["km"]), f["cargo"]], 24))
	if market.offers.is_empty():
		vb.add_child(_label("Заказов нет. Заезжай позже или повышай репутацию.", 24))
	for f in market.offers:
		vb.add_child(_offer_row(f))
	market_panel.visible = true

func _offer_row(f: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var info := _label("%s → %s | %s, %.1f т | %d км | %d ₽ | срок %.1f ч" %
		[MapData.node_name(f["from"]), MapData.node_name(f["to"]), f["cargo"],
		float(f["weight_t"]), int(f["km"]), int(f["price"]), float(f["deadline_h"])], 22)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var take := _button("Взять", Vector2(110, 48), 22)
	take.pressed.connect(func(): _accept(f, false))
	row.add_child(take)
	if bool(f["bet_ok"]):
		var bet := _button("На спор\n(%d ₽)" % int(f["stake"]), Vector2(130, 48), 20)
		bet.pressed.connect(func(): _accept(f, true))
		row.add_child(bet)
	return row

func _accept(f: Dictionary, bet: bool) -> void:
	var spec: Dictionary = GameState.truck_spec(GameState.current_truck_id)
	if float(f["weight_t"]) > float(spec["payload_t"]):
		toast("Не потянем: груз %.1f т, а везём максимум %.1f т." %
			[float(f["weight_t"]), float(spec["payload_t"])])
		return
	if market.accept(f, bet):
		_close_all()
		toast("Рейс принят%s!" % [" НА СПОР" if bet else ""])
		_refresh_hud()

func _open_garage() -> void:
	_close_all()
	_clear_panel(garage_panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(720, 0)
	vb.add_theme_constant_override("separation", 8)
	garage_panel.add_child(vb)
	var head := HBoxContainer.new()
	head.add_child(_label("Гараж и сервис", 32))
	var close := _button("×", Vector2(48, 48), 30)
	close.pressed.connect(func(): _close_all())
	head.add_child(close)
	vb.add_child(head)

	# Износ по узлам
	for part in GameState.wear:
		var wear := float(GameState.wear[part])
		var row := HBoxContainer.new()
		var names := {"engine": "Двигатель", "tires": "Шины", "brakes": "Тормоза", "body": "Кузов"}
		row.add_child(_label("%s: %d%%" % [names[part], int(wear * 100.0)], 24))
		var cost := int(wear * 3000.0)
		var btn := _button("Ремонт %d ₽" % cost, Vector2(180, 48), 20)
		btn.pressed.connect(func():
			if GameState.spend(cost):
				truck.repair_part(part)
				_open_garage())
		row.add_child(btn)
		vb.add_child(row)

	# Полный ремонт (поломка двигателя)
	var full := _button("Полный ремонт 5000 ₽", Vector2(260, 48))
	full.pressed.connect(func():
		if GameState.spend(5000):
			truck.full_repair()
			_open_garage())
	vb.add_child(full)

	# Сон: до 8:00 утра, усталость сбрасывается
	var sleep := _button("Ночлег (до 8:00)", Vector2(260, 48))
	sleep.pressed.connect(func():
		GameState.day_hours = ceilf(GameState.day_hours) + 8.0
		if GameState.day_hours >= 24.0:
			GameState.day_hours = 8.0
		truck.sleep_rest()
		_close_all())
	vb.add_child(sleep)

	# Покупка/смена грузовиков
	for id in GameState.TRUCKS:
		var spec: Dictionary = GameState.TRUCKS[id]
		var owned: bool = GameState.owned_trucks.has(id)
		var current: bool = id == GameState.current_truck_id
		var row := HBoxContainer.new()
		row.add_child(_label("%s — %d км/ч, %d т, бак %d л" %
			[spec["name"], int(spec["max_speed_kmh"]), int(spec["payload_t"]), int(spec["fuel_tank"])], 22))
		row.add_theme_constant_override("separation", 10)
		var info := _label("в гараже" if owned else ("%d ₽" % int(spec["price"])), 22)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(info)
		if current:
			row.add_child(_label("▸ сейчас", 22))
		elif owned:
			var sw := _button("Сесть", Vector2(100, 48), 20)
			sw.pressed.connect(func(): GameState.switch_truck(id); _open_garage())
			row.add_child(sw)
		else:
			var buy := _button("Купить", Vector2(120, 48), 20)
			buy.pressed.connect(func():
				if GameState.buy_truck(id):
					toast("Куплено: %s!" % spec["name"])
					_open_garage())
			row.add_child(buy)
		vb.add_child(row)

	var st := _button("Настройки", Vector2(180, 48))
	st.pressed.connect(func(): _open_settings())
	vb.add_child(st)
	garage_panel.visible = true

func _open_settings() -> void:
	_close_all()
	_clear_panel(settings_panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(560, 0)
	settings_panel.add_child(vb)
	vb.add_child(_label("Настройки", 32))
	vb.add_child(_label("Чувствительность руля", 24))
	var slider := HSlider.new()
	slider.min_value = 0.4
	slider.max_value = 2.0
	slider.step = 0.1
	slider.value = truck.steer_sensitivity
	slider.custom_minimum_size = Vector2(500, 40)
	slider.value_changed.connect(func(v: float): truck.steer_sensitivity = v)
	vb.add_child(slider)
	var done := _button("Готово", Vector2(180, 48))
	done.pressed.connect(func(): _close_all())
	vb.add_child(done)
	settings_panel.visible = true

func _build_pause_panel() -> void:
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(420, 0)
	vb.add_theme_constant_override("separation", 12)
	pause_panel.add_child(vb)
	vb.add_child(_label("Пауза", 32))
	var cont := _button("Продолжить", Vector2(320, 56))
	cont.pressed.connect(func(): _close_all())
	vb.add_child(cont)
	var st := _button("Настройки", Vector2(320, 56))
	st.pressed.connect(func(): _open_settings())
	vb.add_child(st)
	var reset := _button("Новая игра (сброс)", Vector2(320, 56))
	reset.pressed.connect(func():
		GameState.reset()
		truck.setup(GameState.current_truck_id)
		_close_all()
		toast("Новая игра. Удачи на трассе!"))
	vb.add_child(reset)

func _build_fine_panel() -> void:
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(620, 0)
	vb.add_theme_constant_override("separation", 10)
	fine_panel.add_child(vb)
	fine_text = _label("", 26)
	vb.add_child(fine_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var pay := _button("Оплатить", Vector2(220, 56))
	pay.pressed.connect(func(): _fine_choice(false))
	var talk := _button("Поговорить", Vector2(220, 56))
	talk.pressed.connect(func(): _fine_choice(true))
	row.add_child(pay)
	row.add_child(talk)
	vb.add_child(row)

func show_fine(kind: String, speed_kmh: float, limit: int, extra: Dictionary) -> void:
	_fine_amount = 1500 if kind == "speed" else 800
	_fine_lights = 800 if bool(extra.get("lights_off", false)) and kind == "speed" else 0
	var text := ""
	if kind == "speed":
		text = "Камера: %d в зоне %d. Штраф 1500 ₽." % [int(speed_kmh), limit]
	elif kind == "lights":
		text = "Ночью без фар. Штраф 800 ₽."
	if _fine_lights > 0:
		text += "\nИ без фар катаешься — добавят ещё 800 ₽."
	fine_text.text = text
	fine_panel.visible = true

var _fine_amount := 1500
var _fine_lights := 0

func _fine_choice(talk: bool) -> void:
	var total := _fine_amount + _fine_lights
	if talk:
		# Разговор: шанс успеха падает с ростом «инкогнито».
		var success := randf() < clampf(0.55 - float(GameState.incognito) / 250.0, 0.1, 0.9)
		if success:
			total = int(total * 0.3)
			toast("Договорились по-соседски: %d ₽." % total)
		else:
			total *= 2
			toast("Не вышло: протокол на %d ₽." % total)
		GameState.add_incognito(8)
	else:
		toast("Штраф %d ₽ оплачен." % total)
	GameState.spend(total)
	GameState.statistics["fines_paid"] += total
	_close_all()

# ============================ ОБНОВЛЕНИЕ HUD ==================================

func _refresh_hud() -> void:
	if truck == null:
		return
	money_label.text = _fmt_money()
	var kmh: float = absf(truck.linear_velocity.length() / Truck.MAX_PX_PER_KMH)
	speed_label.text = "%d км/ч" % int(kmh)
	fuel_label.text = "Топливо: %d/%d л" % [int(truck.fuel_liters), int(truck.spec.get("fuel_tank", 0))]
	cargo_label.text = "Груз: %d%%" % int(truck.cargo_condition * 100.0)
	var fat := int(GameState.fatigue * 100.0)
	fatigue_label.text = "Усталость: %d%%" % fat
	fatigue_label.modulate = Color(1, 0.4, 0.3) if fat > 75 else Color(1, 1, 1)
	clock_label.text = "%02d:%02d" % [int(GameState.day_hours), int(fmod(GameState.day_hours, 1.0) * 60.0)]
	if GameState.active_freight.size() > 0:
		var f: Dictionary = GameState.active_freight
		var bet_str := ""
		if bool(f.get("bet", false)):
			bet_str = " | НА СПОР: до %.1f ч" % float(f.get("rival_done_h", 0.0))
		freight_label.text = "Рейс: %s → %s (%d км)%s" % [MapData.node_name(f["from"]), MapData.node_name(f["to"]), int(f["km"]), bet_str]
	else:
		freight_label.text = ""

func _do_refuel() -> void:
	var node_id := _nearest_node()
	if node_id == "":
		toast("Заправки есть только у узлов.")
		return
	var price := float(MapData.FUEL[node_id])
	var need := float(GameState.truck_spec(GameState.current_truck_id)["fuel_tank"]) - truck.fuel_liters
	if need < 1.0:
		toast("Бак полон.")
		return
	var cost := int(ceilf(need * price))
	if GameState.spend(cost):
		truck.refill_fuel()
		toast("Залито %.0f л за %d ₽." % [need, cost])

func _toast_hide() -> void:
	toast_label.visible = false
	toast_label.modulate.a = 1.0

func toast(text: String) -> void:
	toast_label.text = text
	toast_label.visible = true
	toast_label.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.5)
	_toast_tween.tween_callback(_toast_hide)

func _fmt_money() -> String:
	return "%d ₽" % GameState.money

func _nearest_node() -> String:
	var best := ""
	var best_d := 700.0
	for id in MapData.NODES:
		var d: float = truck.global_position.distance_to(MapData.node_pos(id) * MapData.PX_PER_M)
		if d < best_d:
			best_d = d
			best = id
	return best
