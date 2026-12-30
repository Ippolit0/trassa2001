class_name MapData
extends RefCounted
## Статические данные карты «Орловский тракт».
##
## Масштабная схема (важно!):
##  Мир — «сжатый», как в Euro Truck Simulator: физика движения считает метры,
##  а карта хранится в метрах и рисуется с масштабом PX_PER_M = 0.5.
##  Коэффициент сжатия времени COMPRESS = 12: на экране машина идёт в 12 раз
##  быстрее реальной, зато 60-километровый рейс занимает ~3 минуты, а не час.
##  Все километры считаются от пройденных пикселей через PX_PER_M — схема
##  самосогласована: UI показывает и скорость, и километраж без единого ручного
##  пересчёта, кроме констант ниже.

const PX_PER_M := 0.5        # 1 пиксель = 2 метра мира
const COMPRESS := 12.0       # сжатие времени в движении
const ROAD_HALF_WIDTH := 60.0  # визуальная полуширина дороги (px); арт шире физики

const NODES := {
	"orlov": {"name": "Орлов", "kind": "city", "pos": Vector2(0, 0)},
	"sartakovo": {"name": "Сартаково", "kind": "village", "pos": Vector2(16000, 2000)},
	"dubrava": {"name": "Дубрава", "kind": "village", "pos": Vector2(33000, -3000)},
	"koskino": {"name": "Кошкино", "kind": "village", "pos": Vector2(48000, 2000)},
	"zarechie": {"name": "Заречье", "kind": "city", "pos": Vector2(52000, 14000)},
	"mikhailovo": {"name": "Михайлово", "kind": "village", "pos": Vector2(30000, 21000)},
	"pristan": {"name": "Порт Пристань", "kind": "port", "pos": Vector2(72000, 6000)},
	"lugovaya": {"name": "Станция Луговая", "kind": "station", "pos": Vector2(9000, 18000)},
}

## Дороги: полилиния в метрах, класс (highway/old), лимит скорости, камеры.
## km вычисляется при загрузке из длины полилинии — ручной ввод исключён.
const ROADS := [
	{"id": "r1", "a": "orlov", "b": "sartakovo", "kind": "highway", "limit": 90,
		"mid": [Vector2(8000, 500)]},
	{"id": "r2", "a": "sartakovo", "b": "dubrava", "kind": "highway", "limit": 90,
		"mid": [Vector2(24000, -1200), Vector2(29000, -2400)]},
	{"id": "r3", "a": "dubrava", "b": "koskino", "kind": "highway", "limit": 90,
		"mid": [Vector2(42000, -1200)]},
	{"id": "r4", "a": "koskino", "b": "pristan", "kind": "highway", "limit": 90,
		"mid": [Vector2(60000, 1500)]},
	{"id": "r5", "a": "sartakovo", "b": "zarechie", "kind": "highway", "limit": 90,
		"mid": [Vector2(30000, 9000), Vector2(44000, 12000)]},
	{"id": "r6", "a": "orlov", "b": "lugovaya", "kind": "old", "limit": 60,
		"mid": [Vector2(3000, 8000), Vector2(5000, 13000)]},
	{"id": "r7", "a": "lugovaya", "b": "mikhailovo", "kind": "old", "limit": 60,
		"mid": [Vector2(16000, 20000)]},
	{"id": "r8", "a": "mikhailovo", "b": "zarechie", "kind": "old", "limit": 60,
		"mid": [Vector2(42000, 19000)]},
	{"id": "r9", "a": "dubrava", "b": "mikhailovo", "kind": "old", "limit": 60,
		"mid": [Vector2(27000, 6000)]},
	# Срезка: трасса напрямую, мимо поста ДПС — быстрее, но камера стоит.
	{"id": "cut1", "a": "orlov", "b": "koskino", "kind": "highway", "limit": 90,
		"mid": [Vector2(20000, -5200), Vector2(36000, -5600)]},
]

## Заправки: привязаны к узлам, цены дешевле в глубинке (см. GDD §3).
const FUEL := {
	"orlov": 32.0, "sartakovo": 29.0, "dubrava": 28.5, "koskino": 31.0,
	"zarechie": 30.0, "pristan": 33.0, "lugovaya": 28.0, "mikhailovo": 27.5,
}

static func node_pos(id: String) -> Vector2:
	return NODES[id]["pos"]

static func node_name(id: String) -> String:
	return NODES[id]["name"]

## Полилиния дороги в метрах: старт + промежуточные + финиш.
static func road_points(road: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(node_pos(road["a"]))
	for m in road.get("mid", []):
		pts.append(m)
	pts.append(node_pos(road["b"]))
	return pts

static func road_km(road: Dictionary) -> float:
	var pts := road_points(road)
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total / 1000.0

## Граф смежности: id узла -> массив id дорог.
static func roads_at(node_id: String) -> Array:
	var out: Array = []
	for r in ROADS:
		if r["a"] == node_id or r["b"] == node_id:
			out.append(r)
	return out
