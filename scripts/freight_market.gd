class_name FreightMarket
extends Node
## Биржа фрахта. Генерирует рейсы из текущего узла игрока, считает ставки
## «на спор» и соревнующихся ИИ-конкурентов.
##
## Баланс стартует с этих констант и проверяется автотестом (см. README):
## цель — за 30 симулированных рейсов ни банкротства в первые 3, ни «денег
## некуда девать» за 10.

const BASE_PER_KM := 42.0         # ₽/км базовая ставка
const CLASS_MULT := [1.0, 1.5, 2.3]  # лёгкий / средний / тяжёлый груз
const STAKE_SHARE := 0.2          # залог = 20% цены рейса

const CARGO := [
	{"name": "Капуста в сетках", "weight_t": 3.5, "cls": 0},
	{"name": "Мебель щитовая", "weight_t": 5.0, "cls": 0},
	{"name": "Шины камерные", "weight_t": 6.0, "cls": 0},
	{"name": "Пиломатериалы", "weight_t": 9.0, "cls": 1},
	{"name": "Бетонные кольца", "weight_t": 12.0, "cls": 1},
	{"name": "Реф: мясо в тушах", "weight_t": 10.0, "cls": 2},
	{"name": "Металл в чушках", "weight_t": 16.0, "cls": 2},
	{"name": "Гравий навалом", "weight_t": 18.0, "cls": 2},
]

var offers: Array = []
var _offer_seq := 0

## Рейсы «из» узла: до всех узлов, в которые есть путь <= 2 перегона.
func generate_for_node(node_id: String) -> Array:
	offers.clear()
	var dests := _reachable(node_id, 2)
	for d in dests:
		var km := _approx_km(node_id, d)
		if km < 5.0:
			continue
		var cargo: Dictionary = CARGO[randi() % CARGO.size()]
		var cls: int = cargo["cls"]
		var jitter := randf_range(0.9, 1.15)
		var price := int(BASE_PER_KM * km * float(CLASS_MULT[cls]) * (1.0 + GameState.reputation * 0.004) * jitter)
		var freight := {
			"id": _offer_seq,
			"from": node_id,
			"to": d,
			"cargo": cargo["name"],
			"weight_t": float(cargo["weight_t"]),
			"km": km,
			"price": price,
			"stake": int(price * STAKE_SHARE),
			"deadline_h": snappedf(km / 55.0 + 1.5, 0.1),
			"rival_kmh": randf_range(55.0, 92.0),
			"bet_ok": float(cargo["weight_t"]) >= 6.0 or randf() < 0.35,
		}
		_offer_seq += 1
		offers.append(freight)
	return offers

## Приём рейса. bet = ставка «на спор»: сразу списываем залог.
func accept(freight: Dictionary, bet: bool) -> bool:
	if GameState.active_freight.size() > 0:
		return false
	var f := freight.duplicate()
	f["bet"] = bet
	if bet:
		if not GameState.spend(int(f["stake"])):
			return false
		var eta := float(f["km"]) / float(f["rival_kmh"])
		f["rival_done_h"] = snappedf(GameState.day_hours + eta + randf_range(0.0, 0.8), 0.1)
	GameState.active_freight = f
	GameState.save_game()
	return true

## Финал рейса. Возвращает выплаченную сумму (для тоста в HUD).
func finish(arrival_hours: float) -> int:
	if GameState.active_freight.is_empty():
		return 0
	var f: Dictionary = GameState.active_freight
	var condition := 1.0
	var truck := _current_truck()
	if truck != null:
		condition = truck.cargo_condition
	# Груз битый — платят по состоянию; ниже 30% — «акт» и минус reputation.
	var payout := int(float(f["price"]) * (0.4 + 0.6 * condition))
	var earned := payout
	if bool(f.get("bet", false)):
		var stake := int(f["stake"])
		if arrival_hours <= float(f["rival_done_h"]):
			earned += stake + int(float(f["price"]) * 0.5)
			GameState.statistics["bets_won"] += 1
		else:
			GameState.statistics["bets_lost"] += 1
	GameState.earn(earned)
	GameState.statistics["freights_done"] += 1
	if condition < 0.3:
		GameState.add_reputation(-2)
	else:
		GameState.add_reputation(1)
	GameState.active_freight = {}
	GameState.save_game()
	return earned

func _current_truck() -> Truck:
	var nodes := get_tree().get_nodes_in_group("player_truck")
	return nodes[0] if nodes.size() > 0 else null

## Достижимые узлы: перегоны по графу дорог.
func _reachable(start: String, depth: int) -> Array:
	var seen := {}
	var frontier := [start]
	for _i in range(depth):
		var next: Array = []
		for n in frontier:
			for r in MapData.roads_at(n):
				var other: String = r["b"] if r["a"] == n else r["a"]
				if not seen.has(other) and other != start:
					seen[other] = true
					next.append(other)
		frontier = next
	seen.erase(start)
	return seen.keys()

## Приблизительный км по прямой с поправкой на извилистость дорог.
func _approx_km(a: String, b: String) -> float:
	var direct: float = MapData.node_pos(a).distance_to(MapData.node_pos(b)) / 1000.0
	return maxf(direct * 1.25, 5.0)
