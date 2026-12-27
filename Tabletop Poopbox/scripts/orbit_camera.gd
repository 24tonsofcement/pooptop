extends Camera3D
var yaw = 0.0
var elevation = 53.0
var distance = 12.6
var target = Vector3(0,1.10,0)
var sensitivity = 0.28

func _ready() -> void:
	current = true
	fov = 48
	near = 0.06
	far = 140
	update_pose()

func update_pose() -> void:
	var y = deg_to_rad(yaw)
	var p = deg_to_rad(elevation)
	global_position = target + Vector3(sin(y)*cos(p),sin(p),cos(y)*cos(p))*distance
	look_at(target,Vector3.UP)

func orbit(delta: Vector2) -> void:
	yaw -= delta.x*sensitivity
	elevation = clampf(elevation+delta.y*sensitivity,8,89.5)
	update_pose()

func pan(delta: Vector2) -> void:
	var right = global_basis.x
	var toward = Vector3(-global_basis.z.x,0,-global_basis.z.z).normalized()
	target += (-right*delta.x+toward*delta.y)*distance*0.0015
	target.x = clampf(target.x,-10,10)
	target.z = clampf(target.z,-8,8)
	update_pose()

func zoom(factor: float) -> void:
	distance = clampf(distance*factor,2.4,32.0)
	update_pose()

func topdown() -> void:
	elevation = 89.5
	update_pose()

func reset_view() -> void:
	yaw = 0
	elevation = 53
	distance = 12.6
	target = Vector3(0,1.10,0)
	update_pose()

func plane_point(screen: Vector2, height: float) -> Vector3:
	var origin = project_ray_origin(screen)
	var direction = project_ray_normal(screen)
	if absf(direction.y) < 0.0001:
		return Vector3(origin.x,height,origin.z)
	var t = (height-origin.y)/direction.y
	return origin + direction*maxf(t,0.0)
