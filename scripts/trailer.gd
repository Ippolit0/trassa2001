class_name Trailer
extends RigidBody2D
## Полуприцеп. Едет как RigidBody2D на PinJoint2D от тягача.
## Собственное «сцепление шин» с меньшим grip'ом, чем у тягача: даёт естественную
## раскачку на сцепке. Если игрок перегружен — раскачка сильнее (см. cargo_weight).

var load_weight := 0.0     # тонн фактического груза (влияет на инерцию и снос)

func _ready() -> void:
	mass = 3500.0
	linear_damp = 0.35
	_build_visual()

func setup_load(weight_t: float) -> void:
	load_weight = weight_t
	# Перегруз на 20% добавляет массу — и раскачку на сцепке.
	mass = 3500.0 + weight_t * 60.0

func _build_visual() -> void:
	var tex: Texture2D = load("res://assets/sprites/trailer.svg")
	if tex != null:
		var s := Sprite2D.new()
		s.texture = tex
		s.scale = Vector2(4, 4)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		return
	var body := Polygon2D.new()
	var w := 34.0
	var l := 130.0
	body.polygon = PackedVector2Array([
		Vector2(-l, -w), Vector2(l, -w), Vector2(l, w), Vector2(-l, w),
	])
	body.color = Color(0.28, 0.42, 0.55)
	add_child(body)
	# Тент-визир: передний срез прицепа
	var front := Polygon2D.new()
	front.polygon = PackedVector2Array([
		Vector2(-l, -w), Vector2(-l + 18.0, -w), Vector2(-l + 18.0, w), Vector2(-l, w),
	])
	front.color = Color(0.18, 0.28, 0.38)
	add_child(front)

## «Сцепление шин» прицепа: убирает боковой снос, но слабее, чем у тягача.
func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	var forward := global_transform.x
	var v := state.linear_velocity
	var fs := v.dot(forward)
	var lateral := v - forward * fs
	# Чем тяжелее груз, тем сильнее снос — физика заноса «на бровке».
	var grip := 0.80 - minf(load_weight, 20.0) * 0.006
	state.linear_velocity = forward * fs + lateral * grip
