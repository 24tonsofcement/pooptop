extends RigidBody3D

# Physical tabletop item. The data dictionary contains only JSON-compatible values.
static var dice_data: Dictionary = {}
const D6_FACES = [
	preload("res://assets/user_d6/face_1.png"),
	preload("res://assets/user_d6/face_2.png"),
	preload("res://assets/user_d6/face_3.png"),
	preload("res://assets/user_d6/face_4.png"),
	preload("res://assets/user_d6/face_5.png"),
	preload("res://assets/user_d6/face_6.png")
]
var item_id: int = 0
var kind: String = "token"
var title: String = ""
var tint: Color = Color.WHITE
var data: Dictionary = {}
var locked: bool = false
var group_id: int = 0
var hand_seat: int = -1
var held_by: int = 0
var private_face_hidden: bool = false
var assets: Dictionary = {}
var face_normals: Array[Vector3] = []
var dimensions: Vector3 = Vector3.ONE
var visual: Node3D
var selection_ring: MeshInstance3D
var bag_count_label: Label3D
var last_visual_key: String = ""
var client_interpolating = false
var client_target = Vector3.ZERO
var client_orientation = Quaternion.IDENTITY

static func vector(a) -> Vector3:
	if a is Array and a.size() == 3:
		for value in a:
			if not (value is int or value is float) or not is_finite(float(value)):
				return Vector3.ZERO
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO

static func array(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func configure(state: Dictionary, asset_bank: Dictionary) -> void:
	item_id = int(state.get("id", 0))
	kind = str(state.get("kind", "token"))
	title = str(state.get("title", kind.capitalize()))
	tint = Color.from_string(str(state.get("color", "#e7d8b8")), Color.WHITE)
	data = state.get("data", {}).duplicate(true)
	locked = bool(state.get("locked", false))
	group_id = int(state.get("group", 0))
	hand_seat = int(state.get("hand", -1))
	held_by = int(state.get("held", 0))
	assets = asset_bank
	mass = clampf(float(state.get("mass", 0.3)), 0.05, 10.0)
	collision_layer = 2
	collision_mask = 3
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	var physics_mat = PhysicsMaterial.new()
	physics_mat.friction = 0.75
	physics_mat.bounce = 0.18 if kind.begins_with("d") and kind != "deck" else 0.05
	physics_material_override = physics_mat
	rebuild()

func material(color: Color, roughness: float = 0.65, texture: Texture2D = null) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.albedo_texture = texture
	return m

func geometry(mesh: Mesh, m: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var inst = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = m
	inst.position = at
	visual.add_child(inst)
	return inst

func box(size: Vector3, color: Color, at: Vector3 = Vector3.ZERO, tex: Texture2D = null) -> MeshInstance3D:
	var mesh = BoxMesh.new()
	mesh.size = size
	return geometry(mesh, material(color, 0.7, tex), at)

func cylinder(radius: float, height: float, color: Color, at: Vector3 = Vector3.ZERO, top: float = -1.0) -> MeshInstance3D:
	var mesh = CylinderMesh.new()
	mesh.height = height
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top < 0 else top
	mesh.radial_segments = 40
	return geometry(mesh, material(color), at)

func sphere(radius: float, color: Color, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return geometry(mesh, material(color, 0.38), at)

func text_label(value: String, at: Vector3, normal: Vector3, size: int = 72, scale_px: float = 0.002, color: Color = Color.WHITE) -> Label3D:
	var label = Label3D.new()
	label.text = value
	label.font_size = size
	label.pixel_size = scale_px
	label.modulate = color
	label.outline_size = 0
	label.position = at
	var up = Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	var right = up.cross(normal).normalized()
	up = normal.cross(right).normalized()
	label.basis = Basis(right, up, normal)
	visual.add_child(label)
	return label

func asset_texture(asset_id: String) -> Texture2D:
	var asset = assets.get(asset_id, {})
	if asset.is_empty():
		return null
	var bytes = Marshalls.base64_to_raw(str(asset.get("bytes", "")))
	var img = Image.new()
	var result = ERR_FILE_UNRECOGNIZED
	match str(asset.get("ext", "")):
		"png": result = img.load_png_from_buffer(bytes)
		"jpg", "jpeg": result = img.load_jpg_from_buffer(bytes)
		"webp": result = img.load_webp_from_buffer(bytes)
	if result != OK:
		return null
	return ImageTexture.create_from_image(img)

func image_surface(tex: Texture2D, size: Vector2, height: float, color: Color = Color.WHITE) -> void:
	var plane = PlaneMesh.new()
	plane.size = size
	geometry(plane, material(color, 0.82, tex), Vector3(0, height, 0))

func collider(shape: Shape3D, at: Vector3 = Vector3.ZERO) -> void:
	var collision = CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	add_child(collision)

func box_collider(size: Vector3) -> void:
	var shape = BoxShape3D.new()
	shape.size = size
	collider(shape)

func cylinder_collider(radius: float, height: float) -> void:
	var shape = CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	collider(shape)

func rebuild() -> void:
	var was_selected = selection_ring != null and is_instance_valid(selection_ring) and selection_ring.visible
	bag_count_label = null
	for child in get_children():
		remove_child(child)
		child.queue_free()
	visual = Node3D.new()
	add_child(visual)
	face_normals.clear()
	var label_color = Color("#171d21") if tint.get_luminance() > 0.55 else Color("#f3f0e2")
	match kind:
		"card":
			dimensions = Vector3(0.65, 0.045, 0.96)
			box(dimensions, Color("#f1e7d3"))
			var back = private_face_hidden or bool(data.get("face_down", false)) or bool(data.get("hidden", false))
			var tex = asset_texture(str(data.get("asset", ""))) if not back else null
			if back:
				box(Vector3(0.60, 0.005, 0.90), Color("#273e56"), Vector3(0, 0.025, 0))
				text_label("◇", Vector3(0, 0.033, 0), Vector3.UP, 94, 0.003, Color("#d5be88"))
				text_label("◇", Vector3(0, 0.033, 0.27), Vector3.UP, 28, 0.003, Color("#d5be88"))
			elif tex != null:
				image_surface(tex, Vector2(0.62, 0.92), 0.026)
			else:
				var rank = str(data.get("rank", "?"))
				var suit = str(data.get("suit", "♠"))
				var ink = Color("#9c2c32") if suit in ["♥", "♦"] else Color("#171f28")
				text_label(rank + suit, Vector3(-0.15, 0.03, -0.30), Vector3.UP, 54, 0.0017, ink)
				text_label(suit, Vector3(0, 0.031, 0), Vector3.UP, 104, 0.0032, ink)
				text_label(rank + suit, Vector3(0.15, 0.03, 0.30), Vector3.UP, 54, 0.0017, ink)
			# The reverse is always a uniform back.
			var underside = box(Vector3(0.60, 0.004, 0.90), Color("#273e56"), Vector3(0, -0.025, 0))
			underside.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			box_collider(dimensions)
		"deck":
			var count = int(data.get("count", data.get("cards", []).size()))
			dimensions = Vector3(0.65, clampf(0.012 * count, 0.06, 0.64), 0.96)
			box(dimensions, Color("#d8d1c1"))
			for i in range(1, mini(count, 12)):
				box(Vector3(0.654, 0.005, 0.964), Color("#a8a391"), Vector3(0, -dimensions.y/2 + dimensions.y * i/12.0, 0))
			box(Vector3(0.60, 0.008, 0.9), Color("#273e56"), Vector3(0, dimensions.y/2 + 0.004, 0))
			text_label(str(count), Vector3(0, dimensions.y/2 + 0.016, 0), Vector3.UP, 88, 0.0028, Color("#e8d5a5"))
			box_collider(dimensions)
		"token", "counter":
			dimensions = Vector3(0.62, 0.14, 0.62)
			cylinder(0.31, 0.14, tint)
			cylinder(0.26, 0.012, tint.lightened(0.20), Vector3(0, 0.077, 0))
			text_label(str(data.get("value", 1)) if kind == "counter" else "•", Vector3(0, 0.087, 0), Vector3.UP, 84, 0.0025, label_color)
			cylinder_collider(0.31, 0.14)
		"pawn":
			dimensions = Vector3(0.52, 0.72, 0.52)
			cylinder(0.26, 0.12, tint, Vector3(0,-0.30,0))
			cylinder(0.21, 0.41, tint, Vector3(0,-0.03,0), 0.10)
			sphere(0.16, tint, Vector3(0,0.20,0))
			cylinder_collider(0.26, 0.72)
		"miniature":
			dimensions = Vector3(0.62, 1.0, 0.62)
			cylinder(0.31, 0.11, Color("#24282a"), Vector3(0,-0.445,0))
			box(Vector3(0.15,0.31,0.18), tint, Vector3(-0.11,-0.23,0))
			box(Vector3(0.15,0.31,0.18), tint, Vector3(0.11,-0.23,0))
			box(Vector3(0.32,0.34,0.20), tint, Vector3(0,0.07,0))
			sphere(0.13, tint.lightened(0.1), Vector3(0,0.34,0))
			box(Vector3(0.12,0.34,0.15), tint, Vector3(-0.23,0.06,0))
			box(Vector3(0.12,0.34,0.15), tint, Vector3(0.23,0.06,0))
			box_collider(dimensions)
		"bag":
			dimensions = Vector3(0.82, 0.86, 0.82)
			sphere(0.39, tint, Vector3(0,-0.04,0))
			cylinder(0.22,0.15,tint,Vector3(0,0.30,0),0.29)
			cylinder(0.24,0.045,Color("#d3af75"),Vector3(0,0.24,0))
			bag_count_label = text_label(str(int(data.get("count", data.get("contents", []).size()))),Vector3(0,0.39,0),Vector3.UP,72,0.0026,label_color)
			box_collider(dimensions)
		"board":
			dimensions = Vector3(3.2,0.07,3.2)
			box(dimensions, Color("#c6baa0"))
			var tex = asset_texture(str(data.get("asset", "")))
			if tex != null:
				image_surface(tex, Vector2(3.17,3.17), 0.037)
			else:
				for x in range(8):
					for z in range(8):
						box(Vector3(0.398,0.01,0.398), Color("#dbc8a7") if (x + z)%2 == 0 else Color("#5d6658"),Vector3((x-3.5)*0.4,0.039,(z-3.5)*0.4))
			box_collider(dimensions)
		"custom_model":
			dimensions = Vector3(0.8,0.8,0.8)
			var asset = assets.get(str(data.get("asset", "")), {})
			var document = GLTFDocument.new()
			var gltf_state = GLTFState.new()
			var ok = document.append_from_buffer(Marshalls.base64_to_raw(str(asset.get("bytes", ""))), "", gltf_state)
			if ok == OK:
				var node = document.generate_scene(gltf_state)
				if node is Node3D:
					visual.add_child(node)
					# Imported models are normalized using their mesh bounds.
					var bounds = bounds_of(node, Transform3D.IDENTITY)
					if bounds.size.length() > 0.001:
						var factor = 0.85 / maxf(maxf(bounds.size.x, bounds.size.y), bounds.size.z)
						node.scale = Vector3.ONE * factor
						node.position = -bounds.get_center() * factor
						dimensions = bounds.size * factor
			else:
				box(dimensions, tint)
			box_collider(Vector3(maxf(dimensions.x,0.04),maxf(dimensions.y,0.04),maxf(dimensions.z,0.04)))
		"button":
			dimensions = Vector3(0.9,0.18,0.6)
			box(dimensions, Color("#303737"))
			box(Vector3(0.8,0.09,0.5),tint,Vector3(0,0.09,0))
			text_label(str(data.get("label","RUN")).substr(0,12),Vector3(0,0.15,0),Vector3.UP,62,0.0018,label_color)
			box_collider(Vector3(0.9,0.26,0.6))
		_:
			if kind.begins_with("d") and kind.substr(1).is_valid_int():
				build_die(int(kind.substr(1)), label_color)
			else:
				dimensions = Vector3(0.6,0.6,0.6)
				box(dimensions,tint)
				box_collider(dimensions)
	var ring_mesh = TorusMesh.new()
	var radius = maxf(dimensions.x,dimensions.z) * 0.62
	ring_mesh.inner_radius = radius
	ring_mesh.outer_radius = radius + 0.026
	selection_ring = geometry(ring_mesh, material(Color("#efb96b")), Vector3(0,-dimensions.y/2 + 0.04,0))
	selection_ring.visible = was_selected
	visual.visible = not private_face_hidden or kind == "card"
	last_visual_key = visual_key()

func bounds_of(root: Node, parent_transform: Transform3D) -> AABB:
	var xform = parent_transform
	if root is Node3D:
		xform = parent_transform * root.transform
	var bounds = AABB()
	var found = false
	if root is MeshInstance3D and root.mesh != null:
		bounds = xform * root.get_aabb()
		found = true
	for child in root.get_children():
		var b = bounds_of(child, xform)
		if b.size.length() > 0.001:
			bounds = bounds.merge(b) if found else b
			found = true
	return bounds

func build_die(sides: int, ink: Color) -> void:
	if sides == 6:
		build_textured_d6()
		return
	if dice_data.is_empty():
		dice_data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/dice.json"))
	var geometry_data = dice_data.get(str(sides), dice_data["6"])
	var points = PackedVector3Array()
	for v in geometry_data["vertices"]:
		points.append(vector(v))
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var i = 0
	for face in geometry_data["faces"]:
		var normal = vector(face["normal"])
		var center = vector(face["center"])
		face_normals.append(normal)
		var indices = face["indices"]
		for j in range(1, indices.size()-1):
			for idx in [indices[0], indices[j+1], indices[j]]:
				st.set_normal(normal)
				st.add_vertex(points[int(idx)])
		i += 1
		var label_scale = 0.0010 if sides >= 100 else (0.0021 if sides <= 8 else 0.00145)
		text_label(str(i), center + normal*0.003, normal, 80,label_scale,ink)
	geometry(st.commit(), material(tint,0.42))
	var shape = ConvexPolygonShape3D.new()
	shape.points = points
	collider(shape)
	dimensions = Vector3.ONE * (1.02 if sides >= 100 else 0.72)

func build_textured_d6() -> void:
	# User's unfolded net: 5 above 6; 4 left; 3 right; 2 below; 1 at the bottom.
	# Each tuple defines the outward normal, image-right direction and image-up direction.
	var frames = [
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
		[Vector3.RIGHT, Vector3.DOWN, Vector3.FORWARD],
		[Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.FORWARD, Vector3.RIGHT, Vector3.DOWN],
		[Vector3.UP, Vector3.RIGHT, Vector3.FORWARD]
	]
	var half_edge = 0.27
	var uv = [Vector2(0,0), Vector2(1,0), Vector2(1,1), Vector2(0,1)]
	for i in range(6):
		var normal: Vector3 = frames[i][0]
		var right: Vector3 = frames[i][1]
		var up: Vector3 = frames[i][2]
		face_normals.append(normal)
		var center = normal * half_edge
		var corners = [
			center - right * half_edge + up * half_edge,
			center + right * half_edge + up * half_edge,
			center + right * half_edge - up * half_edge,
			center - right * half_edge - up * half_edge
		]
		var st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for index in [0,1,2,0,2,3]:
			st.set_normal(normal)
			st.set_uv(uv[index])
			st.add_vertex(corners[index])
		var face_material = material(Color.WHITE, 0.55, D6_FACES[i])
		var mesh = st.commit()
		geometry(mesh, face_material)
	dimensions = Vector3.ONE * half_edge * 2.0
	box_collider(dimensions)

func result() -> int:
	if face_normals.is_empty():
		return 0
	var best = -2.0
	var side = 0
	for i in range(face_normals.size()):
		# D4 is read by the face resting on the table.
		var dot = (global_basis * face_normals[i]).normalized().dot(Vector3.DOWN if kind == "d4" else Vector3.UP)
		if dot > best:
			best = dot
			side = i+1
	return side

func visual_key() -> String:
	# A shuffled deck's card order and a bag's contents do not affect its mesh.
	var appearance = data
	if kind == "deck" or kind == "bag":
		appearance = {"count":data.get("count",data.get("cards" if kind == "deck" else "contents",[]).size())}
	elif kind == "button":
		appearance = {"label":data.get("label","RUN")}
	return kind + title + tint.to_html() + JSON.stringify(appearance)

func update_bag_count() -> void:
	if not is_instance_valid(bag_count_label):
		rebuild()
		return
	bag_count_label.text = str(int(data.get("count",data.get("contents",[]).size())))
	last_visual_key = visual_key()

func set_private_hidden(on: bool) -> void:
	if private_face_hidden != on:
		private_face_hidden = on
		if kind == "card":
			rebuild()
		elif is_instance_valid(visual):
			visual.visible = not on

func set_selected(on: bool) -> void:
	if is_instance_valid(selection_ring):
		selection_ring.visible = on

func record() -> Dictionary:
	return {"id":item_id,"kind":kind,"title":title,"color":tint.to_html(),"data":data.duplicate(true),
		"position":array(position),"rotation":array(rotation),"velocity":array(linear_velocity),
		"angular":array(angular_velocity),"mass":mass,"locked":locked,"group":group_id,"hand":hand_seat,"held":held_by}

func apply_record(state: Dictionary, as_client: bool = false, smooth: bool = false) -> void:
	var old_title = title
	var old_tint = tint
	var old_hand = hand_seat
	var old_held = held_by
	title = str(state.get("title",title))
	tint = Color.from_string(str(state.get("color",tint.to_html())),tint)
	data = state.get("data",{}).duplicate(true)
	locked = bool(state.get("locked",false))
	group_id = int(state.get("group",0))
	hand_seat = int(state.get("hand",-1))
	held_by = int(state.get("held",0))
	mass = clampf(float(state.get("mass",mass)),0.05,10.0)
	if last_visual_key != visual_key():
		if kind == "bag" and title == old_title and tint == old_tint:
			update_bag_count()
		else:
			rebuild()
	freeze = as_client or locked or hand_seat >= 0 or held_by != 0
	client_target = vector(state.get("position",[0,2,0]))
	client_orientation = Quaternion.from_euler(vector(state.get("rotation",[0,0,0])))
	client_interpolating = as_client and smooth and old_hand == hand_seat and old_held == held_by and position.distance_to(client_target) < 1.8
	if not client_interpolating:
		position = client_target
		quaternion = client_orientation
	linear_velocity = vector(state.get("velocity",[0,0,0])) if not freeze else Vector3.ZERO
	angular_velocity = vector(state.get("angular",[0,0,0])) if not freeze else Vector3.ZERO


func _process(delta: float) -> void:
	if not client_interpolating:
		return
	var blend = 1.0-exp(-22.0*delta)
	position = position.lerp(client_target,blend)
	quaternion = quaternion.slerp(client_orientation,blend)
	if position.distance_squared_to(client_target) < 0.000001 and absf(quaternion.dot(client_orientation)) > 0.99999:
		position = client_target
		quaternion = client_orientation
		client_interpolating = false
