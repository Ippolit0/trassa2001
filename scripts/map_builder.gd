class_name MapBuilder
extends Node2D
## Строит мир «Орловского тракта» из MapData: дороги, узлы, заправки, камеры.
## Держит индекс полилиний для двух запросов:
##  - is_on_road(pos) — обочина или дорога (влияет на износ и тягу);
##  - road_polylines() — путь для спавна ИИ-трафика.

const ASPHALT := Color(0.28, 0.28, 0.3)
const ASPHALT_OLD := Color(0.35, 0.33, 0.29)
const GRASS := Color(0.36, 0.46, 0.3)

var _polylines: Array = []   # [{points: PackedVector2Array(px), half: float, road: Dictionary}]
var _posts: Array[PolicePost] = []

func build() -> void:
	_draw_ground()
	for road in MapData.ROADS:
		_draw_road(road)
		_index_road(road)
		_place_cameras(road)
	for id in MapData.NODES:
		_draw_node(id)
	_draw_world_bounds()

func _draw_ground() -> void:
	var ground := Polygon2D.new()
	var w := 46000.0 * MapData.PX_PER_M   # мир ~92 x 46 км в метрах -> px
	var h := 32000.0 * MapData.PX_PER_M
	ground.polygon = PackedVector2Array([
		Vector2(-8000, -6000), Vector2(w, -6000), Vector2(w, h), Vector2(-8000, h),
	])
	ground.color = GRASS
	ground.z_index = -10
	add_child(ground)

func _px(points_m: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points_m:
		out.append(p * MapData.PX_PER_M)
	return out

func _draw_road(road: Dictionary) -> void:
	var pts := _px(MapData.road_points(road))
	var line := Line2D.new()
	line.points = pts
	line.width = MapData.ROAD_HALF_WIDTH * 2.0
	line.default_color = ASPHALT_OLD if road["kind"] == "old" else ASPHALT
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.z_index = -5
	add_child(line)
	# Прерывистая разметка: короткие белые полоски вдоль дороги.
	if road["kind"] == "highway":
		_draw_dashes(pts)

func _draw_dashes(pts: PackedVector2Array) -> void:
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var dir := (b - a).normalized()
		var step := 140.0
		var d := 40.0
		var t := 0.0
		while t < a.distance_to(b):
			var start := a + dir * t
			var dash := Line2D.new()
			dash.points = PackedVector2Array([start, start + dir * d])
			dash.width = 6.0
			dash.default_color = Color(0.9, 0.9, 0.85, 0.8)
			dash.z_index = -4
			add_child(dash)
			t += step

func _draw_node(id: String) -> void:
	var data: Dictionary = MapData.NODES[id]
	var pos: Vector2 = data["pos"] * MapData.PX_PER_M
	var sq := Polygon2D.new()
	sq.polygon = PackedVector2Array([
		Vector2(-260, -200), Vector2(260, -200), Vector2(260, 200), Vector2(-260, 200),
	])
	sq.color = Color(0.5, 0.45, 0.4) if data["kind"] == "city" else Color(0.52, 0.42, 0.36)
	sq.position = pos
	sq.z_index = -3
	add_child(sq)
	var label := Label.new()
	label.text = data["name"]
	label.position = pos + Vector2(-120, -260)
	label.add_theme_font_size_override("font_size", 34)
	add_child(label)
	# Заправка с ценой из MapData.FUEL
	var fuel_label := Label.new()
	fuel_label.text = "АЗС: %.1f ₽/л" % MapData.FUEL[id]
	fuel_label.position = pos + Vector2(-120, -220)
	fuel_label.add_theme_font_size_override("font_size", 22)
	fuel_label.modulate = Color(0.9, 0.85, 0.5)
	add_child(fuel_label)

func _draw_world_bounds() -> void:
	# Стен нет (открытая карта), но за границей поля травы нет — игрок сам
	# вернётся: обочина замедляет и жрёт резину.
	pass

func _index_road(road: Dictionary) -> void:
	_polylines.append({
		"points": _px(MapData.road_points(road)),
		"half": MapData.ROAD_HALF_WIDTH,
		"road": road,
	})

func _place_cameras(road: Dictionary) -> void:
	# Камеры — на средних точках трасс; на срезке cut1 — пост ДПС (риск срезки).
	var mids: Array = road.get("mid", [])
	var road_id: String = road["id"]
	if road["kind"] == "highway" and road_id != "cut1":
		for m in mids:
			_spawn_post(m, "camera", int(road["limit"]))
	elif road_id == "cut1":
		if mids.size() > 0:
			_spawn_post(mids[0], "post", int(road["limit"]))

func _spawn_post(pos_m: Vector2, kind: String, limit: int) -> void:
	var post := PolicePost.new()
	post.setup(kind, limit)
	post.position = pos_m * MapData.PX_PER_M
	post.z_index = 2
	add_child(post)
	_posts.append(post)

func road_polylines() -> Array:
	return _polylines

## На дороге ли точка? Ищем ближайший сегмент каждой полилинии.
func is_on_road(global_p: Vector2) -> bool:
	for pl in _polylines:
		var pts: PackedVector2Array = pl["points"]
		for i in range(1, pts.size()):
			var a: Vector2 = pts[i - 1]
			var b: Vector2 = pts[i]
			var ab := b - a
			var t := clampf((global_p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var closest := a + ab * t
			if global_p.distance_to(closest) <= float(pl["half"]):
				return true
	return false

func get_posts() -> Array[PolicePost]:
	return _posts
