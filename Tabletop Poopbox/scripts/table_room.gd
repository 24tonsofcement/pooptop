extends Node3D
const TOP = 1.18
const SEAT_COLORS = ["#e6bb76","#db7774","#74b6d2","#9cc77d","#bba0d6","#e79c6f","#68c2b5","#d8d27d","#c0c8ce","#db9cba"]
var grid_node: Node3D
var seats_node: Node3D
var environment: WorldEnvironment
var table_root: Node3D
var floor_root: Node3D
var seat_labels: Array = []

static func seat_center(index: int) -> Vector3:
	var side = 1.0 if index < 5 else -1.0
	return Vector3((index%5 - 2)*2.02, TOP+0.013, side*3.12)

func _ready() -> void:
	environment = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#171d21")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e6e5d7")
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment = env
	add_child(environment)
	var key = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58,-38,0)
	key.light_color = Color("#ffecd4")
	key.light_energy = 1.25
	key.shadow_enabled = true
	add_child(key)
	var fill = OmniLight3D.new()
	fill.position = Vector3(-4,5,4)
	fill.omni_range = 15
	fill.light_color = Color("#adc8ec")
	fill.light_energy = 1.2
	add_child(fill)
	var fill2 = OmniLight3D.new()
	fill2.position = Vector3(5,5,-4)
	fill2.omni_range = 15
	fill2.light_color = Color("#ffd7af")
	fill2.light_energy = 0.7
	add_child(fill2)
	floor_root = Node3D.new()
	add_child(floor_root)
	table_root = Node3D.new()
	add_child(table_root)
	build_room()
	build_table()
	build_grid()
	build_seats()

func material(color: Color, tex: Texture2D = null, roughness: float = 0.7) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = tex
	m.roughness = roughness
	return m

func make_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, solid: bool = false) -> MeshInstance3D:
	var mesh = BoxMesh.new()
	mesh.size = size
	var inst = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	parent.add_child(inst)
	if solid:
		var body = StaticBody3D.new()
		body.position = pos
		body.collision_layer = 1
		body.collision_mask = 2
		parent.add_child(body)
		var shape = CollisionShape3D.new()
		var box_shape = BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		body.add_child(shape)
	return inst

func empty(parent: Node3D) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func build_room() -> void:
	empty(floor_root)
	var floor_color = Color("#31393b")
	make_box(floor_root,Vector3(60,0.2,60),Vector3(0,-0.10,0),material(floor_color),true)
	environment.environment.background_color = Color("#171d21")

func build_table() -> void:
	empty(table_root)
	var wood_tex = preload("res://assets/walnut.jpg")
	var felt_tex = preload("res://assets/felt.jpg")
	var wood = material(Color.WHITE,wood_tex,0.4)
	var felt = material(Color.WHITE, felt_tex,0.92)
	make_box(table_root,Vector3(11.9,0.30,7.8),Vector3(0,0.98,0),wood,true)
	make_box(table_root,Vector3(11.15,0.05,7.05),Vector3(0,TOP-0.025,0),felt,true)
	for z in [-3.68,3.68]:
		make_box(table_root,Vector3(11.9,0.13,0.42),Vector3(0,TOP+0.015,z),wood,true)
	for x in [-5.74,5.74]:
		make_box(table_root,Vector3(0.42,0.13,7.0),Vector3(x,TOP+0.015,0),wood,true)
	for x in [-5.1,5.1]:
		for z in [-3.12,3.12]:
			make_box(table_root,Vector3(0.38,0.92,0.38),Vector3(x,0.46,z),wood,true)
	for z in [-3.12,3.12]:
		make_box(table_root,Vector3(10.2,0.22,0.22),Vector3(0,0.35,z),wood)

func build_grid() -> void:
	grid_node = Node3D.new()
	add_child(grid_node)
	var m = material(Color("#78968b"))
	for x in range(-10,11):
		make_box(grid_node,Vector3(0.009,0.004,6.0),Vector3(x*0.5,TOP+0.002,0),m)
	for z in range(-6,7):
		make_box(grid_node,Vector3(10.0,0.004,0.009),Vector3(0,TOP+0.002,z*0.5),m)
	grid_node.visible = false

func build_seats() -> void:
	seats_node = Node3D.new()
	add_child(seats_node)
	for i in range(10):
		var center = seat_center(i)
		var color = Color.from_string(SEAT_COLORS[i],Color.WHITE)
		var mat = material(color.darkened(0.40))
		make_box(seats_node,Vector3(1.86,0.009,0.75),center,mat)
		var label = Label3D.new()
		label.text = "Seat " + str(i+1)
		label.font_size = 60
		label.pixel_size = 0.0022
		label.modulate = color.lightened(0.28)
		label.outline_size = 0
		label.position = center + Vector3(0,0.012,0.30 if i < 5 else -0.30)
		label.rotation_degrees = Vector3(-90,0 if i < 5 else 180,0)
		seats_node.add_child(label)
		seat_labels.append(label)

func update_seats(roster: Dictionary) -> void:
	for i in range(10):
		seat_labels[i].text = "Seat " + str(i+1)
	for player in roster.values():
		var seat = int(player.get("seat",-1))
		if seat >= 0 and seat < 10:
			seat_labels[seat].text = str(player.get("name","Player")).substr(0,16)

func zone_at(pos: Vector3) -> int:
	for i in range(10):
		var c = seat_center(i)
		if absf(pos.x-c.x) < 0.93 and absf(pos.z-c.z) < 0.375:
			return i
	return -1
