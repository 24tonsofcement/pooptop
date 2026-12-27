extends SceneTree
# Additional engine-based checks for existing requested mechanics.
var checks = 0
var failures: Array[String] = []

func check(condition: bool, description: String) -> void:
	checks += 1
	print(("PASS: " if condition else "FAIL: ")+description)
	if not condition:
		failures.append(description)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.ui.start_art.pressed.emit()
	game.clear_table()

	# Menu spawn action and conventional deck operations.
	var cards_panel = game.ui.library_sections["Cards"]
	check(cards_panel.visible,"Cards dropdown is initially available")
	var card_grid = cards_panel.get_child(0)
	var spawn_deck = card_grid.get_child(0)
	spawn_deck.pressed.emit()
	var deck = game.pieces[game.selection[0]]
	var deck_id = deck.item_id
	check(deck.kind=="deck" and deck.data["cards"].size()==52,"Spawn button creates 52-card deck")
	var original_order = str(deck.data["cards"])
	game.execute_action("shuffle",{"ids":[deck_id]},1,0)
	check(deck.data["cards"].size()==52 and str(deck.data["cards"])!=original_order,"Shuffle preserves count and changes order")
	game.execute_action("deal",{"ids":[deck_id],"count":3},1,0)
	var dealt: Array = []
	for p in game.pieces.values():
		if p.kind=="card" and p.hand_seat==0:
			dealt.append(p.item_id)
	check(dealt.size()==3 and deck.data["cards"].size()==49,"Deal puts cards into active seat")
	game.execute_action("reveal",{"ids":[dealt[0]]},1,0)
	var card = game.pieces[dealt[0]]
	check(card.hand_seat==-1 and not card.data["face_down"],"Reveal moves private card to public play")
	game.execute_action("flip",{"ids":[card.item_id]},1,0)
	check(card.data["face_down"],"Flip hides card face")
	game.execute_action("flip",{"ids":[card.item_id]},1,0)
	check(not card.data["face_down"],"Flip restores face")
	game.execute_action("reveal",{"ids":dealt},1,0)
	game.execute_action("stack",{"ids":dealt},1,0)
	var packed = game.pieces[game.selection[0]]
	check(packed.kind=="deck" and packed.data["cards"].size()==3,"Stack combines cards into a three-card deck")

	var token = game.spawn_kind("token",Vector3(-1,1.18,1))
	var token_id = token.item_id
	game.execute_action("grab",{"ids":[token_id],"anchor":game.Piece.array(Vector3(token.position.x,1.18,token.position.z))},1,0)
	game.execute_action("release",{"anchor":[0.72,1.18,0.62],"velocity":[2,0,0],"snap":true},1,0)
	check(is_equal_approx(token.position.x,0.5) and is_equal_approx(token.position.z,0.5),"Grid snapping aligns released item")
	check(token.linear_velocity.x>0.0,"Throw gives released item a physical velocity")

	var counter = game.spawn_kind("counter",Vector3(2,1.18,-1))
	var counter_id = counter.item_id
	game.execute_action("property",{"ids":[counter_id],"title":"Points","color":"#ff7700","mass":1.1},1,0)
	check(counter.title=="Points" and is_equal_approx(counter.mass,1.1),"Properties update title and physics mass")
	var rule = game.spawn_kind("button",Vector3(3,1.18,0))
	game.execute_action("property",{"ids":[rule.item_id],"title":"Score","label":"ADD","script":"counter "+str(counter_id)+" 2"},1,0)
	game.execute_action("run",{"ids":[rule.item_id]},1,0)
	check(counter.data["value"]==3,"Bounded custom rule increments counter")

	var old_yaw = game.camera.yaw
	game.camera.orbit(Vector2(50,5))
	check(not is_equal_approx(game.camera.yaw,old_yaw),"Camera orbit changes yaw")
	var old_target = game.camera.target
	game.camera.pan(Vector2(35,0))
	check(game.camera.target!=old_target,"Camera pan changes target")
	var old_distance = game.camera.distance
	game.camera.zoom(0.9)
	check(game.camera.distance<old_distance,"Camera zoom changes distance")
	game.camera.topdown()
	check(game.camera.elevation>89.0,"Top-down camera mode")
	game.camera.reset_view()

	game.import_asset("res://assets/menu/settings.png","board")
	var board = game.pieces[game.selection[0]]
	check(board.kind=="board" and board.data.has("asset") and board.locked,"Custom board image imports as locked board")
	# Generate a small self-contained GLB with Godot's own API, then test the importer.
	var model_root = Node3D.new()
	var model_mesh = MeshInstance3D.new()
	model_mesh.mesh = BoxMesh.new()
	model_root.add_child(model_mesh)
	var gltf = GLTFDocument.new()
	var state = GLTFState.new()
	var model_path = "user://test-model-"+str(Time.get_ticks_usec())+".glb"
	var result = gltf.append_from_scene(model_root,state)
	if result == OK:
		result = gltf.write_to_filesystem(state,model_path)
	model_root.free()
	check(result==OK,"Godot created a self-contained GLB fixture")
	if result==OK:
		game.import_asset(model_path,"custom_model")
		var obj = game.pieces[game.selection[0]]
		check(obj.kind=="custom_model" and obj.data.has("asset"),"GLB model imports into table")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(model_path))

	# Exercise one full physics roll, not merely a face-normal calculation.
	game.clear_table()
	var die = game.spawn_kind("d100",Vector3(0,1.18,0))
	game.execute_action("roll",{"ids":[die.item_id]},1,0)
	var deadline = Time.get_ticks_msec()+8500
	while game.dice_pending.has(die.item_id) and Time.get_ticks_msec()<deadline:
		await create_timer(0.10).timeout
	check(not game.dice_pending.has(die.item_id) and game.ui.chat_log.get_parsed_text().contains("D100:"),"D100 roll completes and reports a result")
	check(die.result()>=1 and die.result()<=100,"Completed D100 value is between one and 100")

	print("RESULT: %d / %d FEATURE checks passed" % [checks-failures.size(),checks])
	if not failures.is_empty():
		print("FAILED: ",failures)
	game.sound.stop()
	await create_timer(0.25).timeout
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if not failures.is_empty() else 0)
