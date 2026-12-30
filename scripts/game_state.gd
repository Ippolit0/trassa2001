extends Node
## GameState — единственный autoload-синглтон.
## Хранит всё состояние экономики и прогресса, владеет сейвом (JSON в user://).
##
## Архитектурные решения:
##  - Никакой бизнес-логики в сценах: экраны (HUD, биржа, гараж) только читают
##    GameState и вызывают его методы. Это позволяет заменить UI хоть на телевизор.
##  - Сейв — плоский JSON: совместим с будущими облачными сохранениями через
##    GitHub Gist (этап 5), просто сериализуем/десериализуем.
##  - Все суммы — целые рубли (int), чтобы не плодить float-хвосты в UI.

signal money_changed(amount: int)
signal truck_changed(truck_id: String)
signal freight_accepted(freight: Dictionary)
signal freight_finished(freight: Dictionary, earned: int)
signal fines_changed

const SAVE_PATH := "user://save.json"

# --- Классы техники. Названия вымышленные, отсылки читаются сами.
const TRUCKS := {
	"gazon_3307": {
		"name": "ГАЗон 3307 (б/у)",
		"price": 0,
		"max_speed_kmh": 85.0,
		"power": 0.85,          # разгон, доля от «эталонной» тяги
		"fuel_100km": 19.0,     # литров на 100 км
		"fuel_tank": 90.0,
		"payload_t": 4.5,
		"wear_resist": 1.3,     # б/у изнашивается быстрее (меньше = лучше)
		"has_trailer": false,
		"sprite": "truck_gazon",
	},
	"kamtrak_5320": {
		"name": "КамТрак 5320 + полуприцеп",
		"price": 60000,
		"max_speed_kmh": 95.0,
		"power": 1.0,
		"fuel_100km": 27.0,
		"fuel_tank": 250.0,
		"payload_t": 12.0,
		"wear_resist": 1.0,
		"has_trailer": true,
		"sprite": "truck_kamtrak5320",
	},
	"kamtrak_6460": {
		"name": "КамТрак 6460 (новый)",
		"price": 150000,
		"max_speed_kmh": 105.0,
		"power": 1.25,
		"fuel_100km": 33.0,
		"fuel_tank": 350.0,
		"payload_t": 20.0,
		"wear_resist": 0.8,
		"has_trailer": true,
		"sprite": "truck_kamtrak6460",
	},
}

# --- Текущее состояние (всё, что уходит в сейв) -------------------------------
var money: int = 15000
var owned_trucks: Array[String] = ["gazon_3307"]
var current_truck_id: String = "gazon_3307"

# Износ по узлам: 0 = новый, 1 = умер. Влияют на разгон, расход, шанс поломки.
var wear: Dictionary = {"engine": 0.15, "tires": 0.05, "brakes": 0.05, "body": 0.1}

var fuel_liters: float = 90.0
var fuel_price: float = 30.0            # текущая цена на ближайшей заправке, ₽/л

# Репутация (0..100) — растёт за вовремя сданные рейсы, открывает дорогие грузы.
# incognito — «антирейтинг» после разговоров с ДПС: чем выше, тем чаще пробивают
# документы и тем дороже выходят разговоры.
var reputation: int = 0
var incognito: int = 0

var fatigue: float = 0.0                # 0..1, растёт за рулём, сбрасывается сном
var active_freight: Dictionary = {}     # {} — рейса нет
var day_hours: float = 8.0              # игровые часы (0..24)
var statistics: Dictionary = {
	"freights_done": 0,
	"fines_paid": 0,
	"bets_won": 0,
	"bets_lost": 0,
	"km_driven": 0.0,
}

var player_node_km: Dictionary = {}     # id узла -> «запомнено, что игрок здесь»

func _ready() -> void:
	load_game()

# --- Деньги -------------------------------------------------------------------
func can_afford(amount: int) -> bool:
	return money >= amount

func spend(amount: int) -> bool:
	if not can_afford(amount):
		return false
	money -= amount
	money_changed.emit(money)
	return true

func earn(amount: int) -> void:
	money += amount
	money_changed.emit(money)

# --- Грузовики ----------------------------------------------------------------
func truck_spec(id: String) -> Dictionary:
	return TRUCKS.get(id, TRUCKS["gazon_3307"])

func buy_truck(id: String) -> bool:
	if owned_trucks.has(id):
		return false
	var spec: Dictionary = truck_spec(id)
	if not spend(int(spec["price"])):
		return false
	owned_trucks.append(id)
	current_truck_id = id
	_reset_wear()
	truck_changed.emit(id)
	save_game()
	return true

func switch_truck(id: String) -> void:
	if owned_trucks.has(id):
		current_truck_id = id
		_reset_wear()
		truck_changed.emit(id)
		save_game()

func _reset_wear() -> void:
	wear = {"engine": 0.1, "tires": 0.05, "brakes": 0.05, "body": 0.05}
	fuel_liters = truck_spec(current_truck_id)["fuel_tank"]

func average_wear() -> float:
	var s := 0.0
	for k in wear:
		s += float(wear[k])
	return s / float(wear.size())

# --- Репутация / инкогнито -----------------------------------------------------
func add_reputation(delta: int) -> void:
	reputation = clampi(reputation + delta, 0, 100)
	fines_changed.emit()

func add_incognito(delta: int) -> void:
	incognito = clampi(incognito + delta, 0, 100)
	fines_changed.emit()

# --- Часы. Игровое время идёт из движения (см. комментарии в truck.gd) --------
func advance_hours_by_km(km: float, kmh: float) -> void:
	if kmh <= 1.0:
		return
	day_hours = fmod(day_hours + km / kmh, 24.0)

func advance_hours_idle(seconds: float) -> void:
	# На стоянке 1 реальная секунда = 1 игровая минута.
	day_hours = fmod(day_hours + seconds / 60.0, 24.0)

func is_night() -> bool:
	return day_hours < 5.0 or day_hours > 21.5

# --- Сейв ---------------------------------------------------------------------
func to_dict() -> Dictionary:
	return {
		"money": money,
		"owned_trucks": owned_trucks,
		"current_truck_id": current_truck_id,
		"wear": wear,
		"fuel_liters": fuel_liters,
		"fuel_price": fuel_price,
		"reputation": reputation,
		"incognito": incognito,
		"fatigue": fatigue,
		"active_freight": active_freight,
		"day_hours": day_hours,
		"statistics": statistics,
		"version": 1,
	}

func apply_dict(d: Dictionary) -> void:
	money = int(d.get("money", 15000))
	var trucks: Array = d.get("owned_trucks", ["gazon_3307"])
	owned_trucks.clear()
	for t in trucks:
		owned_trucks.append(String(t))
	current_truck_id = String(d.get("current_truck_id", "gazon_3307"))
	wear = d.get("wear", {"engine": 0.15, "tires": 0.05, "brakes": 0.05, "body": 0.1})
	fuel_liters = float(d.get("fuel_liters", 90.0))
	fuel_price = float(d.get("fuel_price", 30.0))
	reputation = int(d.get("reputation", 0))
	incognito = int(d.get("incognito", 0))
	fatigue = float(d.get("fatigue", 0.0))
	active_freight = d.get("active_freight", {})
	day_hours = float(d.get("day_hours", 8.0))
	statistics = d.get("statistics", statistics)
	money_changed.emit(money)

func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Не удалось открыть сейв на запись")
		return
	f.store_string(JSON.stringify(to_dict()))

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		apply_dict(data)

## Микро-сон на обочине: вырубило за рулём — проснулся утром выспавшимся.
func crash_sleep() -> void:
	day_hours = 8.0
	fatigue = 0.0

func reset() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	money = 15000
	owned_trucks.clear()
	owned_trucks.append("gazon_3307")
	current_truck_id = "gazon_3307"
	reputation = 0
	incognito = 0
	fatigue = 0.0
	active_freight = {}
	day_hours = 8.0
	statistics = {"freights_done": 0, "fines_paid": 0, "bets_won": 0, "bets_lost": 0, "km_driven": 0.0}
	_reset_wear()
	money_changed.emit(money)
