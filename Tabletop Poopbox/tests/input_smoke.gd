extends SceneTree
# Inject mouse events through the actual viewport input path.
var failures: Array[String] = []
var checks = 0

func check(condition: bool, description: String) -> void:
	checks += 1
	print(("PASS: " if condition else "FAIL: ")+description)
	if not condition:
		failures.append(description)

func _initialize() -> void:
	call_deferred("run")

func mouse_button(pos: Vector2, pressed: bool, index: int = MOUSE_BUTTON_LEFT) -> void:
	var event = InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = index
	event.pressed = pressed
	root.push_input(event,true)

func mouse_move(pos: Vector2, delta: Vector2) -> void:
	var event = InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	event.relative = delta
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event,true)

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.ui.start_art.pressed.emit()
	game.clear_table()
	var bag = game.spawn_kind("bag",Vector3(1.3,1.18,0))
	var token = game.spawn_kind("token",Vector3(-1.3,1.18,0))
	var token_id = token.item_id
	game.camera.topdown()
	await create_timer(0.30).timeout
	var start = game.camera.unproject_position(token.position)
	var finish = game.camera.unproject_position(bag.position)
	check(game.pick(start)==token,"Projected start point hits token")
	# Quick click and release without a timed motion sample; release must use new endpoint.
	mouse_button(start,true)
	check(game.drag_active and game.selection.has(token_id),"Mouse press selects and begins hold")
	mouse_move(finish,finish-start)
	mouse_button(finish,false)
	check(not game.pieces.has(token_id) and bag.data["count"]==1,"Mouse drag and release through viewport puts token in bag")
	# Wait for physics to register the rebuilt bag collision shape, as during normal play.
	await create_timer(0.10).timeout
	finish = game.camera.unproject_position(bag.position)
	mouse_button(finish,true,MOUSE_BUTTON_RIGHT)
	check(game.ui.context_actions.has("take"),"Right-clicking bag offers Take out")
	var take_index = game.ui.context_actions.find("take")
	if take_index>=0:
		game.ui.context_popup.id_pressed.emit(take_index)
	game.ui.context_popup.hide()
	await process_frame
	check(game.pieces.has(token_id) and bag.data["count"]==0,"Context menu retrieves the token")
	# Confirm draw tool uses actual mouse events.
	game.ui.tools_menu_action(1)
	var a = game.camera.unproject_position(Vector3(-0.5,1.18,-1.0))
	var b = game.camera.unproject_position(Vector3(0.5,1.18,-1.0))
	mouse_button(a,true)
	mouse_move(b,b-a)
	mouse_button(b,false)
	check(game.annotations.size()==1 and game.annotations[0]["kind"]=="measure","Ruler responds to mouse drag")
	game.ui.tools_menu_action(2)
	mouse_button(a,true)
	mouse_move(b,b-a)
	mouse_button(b,false)
	check(game.annotations.size()==2 and game.annotations[1]["kind"]=="annotate","Draw responds to mouse drag")
	print("RESULT: %d / %d INPUT checks passed" % [checks-failures.size(),checks])
	if not failures.is_empty():
		print("FAILED: ",failures)
	game.sound.stop()
	await create_timer(0.25).timeout
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if not failures.is_empty() else 0)
