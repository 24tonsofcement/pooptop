extends SceneTree
# Real Godot runtime regression tests. No screenshots or manual clicks required.
var failures: Array[String] = []
var checks = 0

func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: "+description)
	else:
		print("PASS: "+description)

func _initialize() -> void:
	call_deferred("run")

func by_kind(game, kind: String) -> Array:
	var result: Array = []
	for p in game.pieces.values():
		if p.kind == kind:
			result.append(p)
	return result

func invoke_selection_action(game, id: String) -> bool:
	var index = game.ui.action_ids.find(id)
	if index < 0:
		return false
	game.ui.actions_menu.get_popup().id_pressed.emit(index)
	return true

func run() -> void:
	var scene = load("res://main.tscn")
	if scene == null:
		push_error("Main scene failed to load")
		quit(1)
		return
	var game = scene.instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	check(game.ui.welcome.visible,"Main menu opens")
	check(game.ui.start_art.texture_normal.resource_path.ends_with("begin.png"),"Start uses supplied image")
	check(game.ui.settings_art.texture_normal.resource_path.ends_with("settings.png"),"Settings uses supplied image")
	game.ui.settings_art.pressed.emit()
	check(game.ui.settings_dialog.visible,"Settings image opens settings")
	game.ui.settings_dialog.hide()
	await process_frame
	await process_frame
	check(game.ui.welcome.visible,"Closing main menu settings returns to main menu")
	game.ui.start_art.pressed.emit()
	check(not game.ui.welcome.visible,"Begin image starts the game")
	check(game.pieces.size() >= 15,"Starter pieces are instantiated")
	check(not game.has_method("capture_screenshot"),"Unrequested screenshot functionality removed")
	check(not game.room.has_method("set_style"),"Unrequested room color presets removed")

	# Toggle actual category buttons and panel actions.
	var dice_section = game.ui.library_sections["Dice"]
	var dice_header = game.ui.section_headers["Dice"]
	dice_header.button_pressed = false
	check(not dice_section.visible,"Dice category collapses")
	dice_header.button_pressed = true
	check(dice_section.visible,"Dice category expands")
	game.ui.view_menu_action(3)
	check(not game.ui.library_panel.visible,"Objects panel can be hidden")
	game.ui.view_menu_action(3)
	check(game.ui.library_panel.visible,"Objects panel can be restored")
	game.ui.view_menu_action(4)
	check(not game.ui.selection_panel.visible,"Selection panel can be hidden")
	game.ui.view_menu_action(4)
	check(game.ui.selection_panel.visible,"Selection panel can be restored")

	game.clear_table()
	for kind in ["d4","d6","d8","d10","d12","d20","d100"]:
		var die = game.spawn_kind(kind,Vector3(0,2,0))
		check(die != null and die.face_normals.size()==int(kind.substr(1)),"Physical face count "+kind)
		check(die.result()>=1 and die.result()<=int(kind.substr(1)),"Valid die value "+kind)
		if kind == "d6":
			var textures: Array = []
			for mesh in die.visual.get_children():
				if mesh is MeshInstance3D and mesh.material_override != null and mesh.material_override.albedo_texture != null:
					textures.append(mesh.material_override.albedo_texture.resource_path)
			check(textures.size()==6 and textures[0].ends_with("face_1.png") and textures[5].ends_with("face_6.png"),"All six supplied D6 textures are assigned")
			check(die.result()==6,"D6 center face is value six")
		if kind == "d100":
			game.select_only([die.item_id])
			check(invoke_selection_action(game,"roll"),"D100 roll available in selection dropdown")
			check(game.dice_pending.has(die.item_id) and die.linear_velocity.y>0.0,"D100 receives physical roll impulse")
	game.clear_table()
	var deck = game.spawn_kind("deck",Vector3(-1,2,-1))
	var bag = game.spawn_kind("bag",Vector3(2,2,1))
	var counter = game.spawn_kind("counter",Vector3(0,2,0))
	var bag_id = bag.item_id
	var counter_id = counter.item_id
	var deck_id = deck.item_id

	# Draw through the real selection menu signal, not just calling deck code.
	game.select_only([deck_id])
	check(invoke_selection_action(game,"draw_hand"),"Draw to hand is a deck dropdown action")
	check(deck.data["cards"].size()==51,"Draw to hand consumes one card")
	var cards = by_kind(game,"card")
	check(cards.size()==1 and cards[0].hand_seat==0 and cards[0].freeze,"Drawn card enters local private hand")
	var private_id = cards[0].item_id
	for state in game.snapshot_for(1)["objects"]:
		if state["id"] == private_id:
			check(not state["data"].has("rank") and state["data"].get("hidden",false),"Other players cannot see drawn card face")
	game.select_only([deck_id])
	check(invoke_selection_action(game,"draw_hand_five"),"Draw five to hand is available")
	check(deck.data["cards"].size()==46 and by_kind(game,"card").size()==6,"Draw five goes directly to hand")
	game.select_only([deck_id])
	check(invoke_selection_action(game,"draw"),"Draw to table is still available")
	var public = null
	for card in by_kind(game,"card"):
		if card.hand_seat<0:
			public = card
	check(public != null and deck.data["cards"].size()==45,"Normal draw produces a public card")
	if public == null:
		quit(1)
		return

	# Quick item-over-bag drag: the final release includes the final pointer anchor.
	var public_id = public.item_id
	var rank = public.data["rank"]
	var suit = public.data["suit"]
	var from = Vector3(public.position.x,1.18,public.position.z)
	var to = Vector3(bag.position.x,1.18,bag.position.z)
	game.execute_action("grab",{"ids":[public_id],"anchor":game.Piece.array(from)},1,0)
	check(game.holds.has(1) and public.freeze,"Grabbing freezes and holds a card")
	game.execute_action("release",{"anchor":game.Piece.array(to),"velocity":[0,0,0],"snap":true},1,0)
	check(not game.pieces.has(public_id) and bag.data["count"]==1,"Dropping a card directly onto a bag stores it")
	check(bag.data["contents"][0]["data"]["rank"]==rank,"Bag preserves card identity")
	game.select_only([bag_id])
	check(invoke_selection_action(game,"take"),"Take out of bag works through dropdown")
	check(bag.data["count"]==0 and game.pieces.has(public_id),"Retrieval restores original item")
	check(game.pieces[public_id].data["suit"]==suit and game.pieces[public_id].data["rank"]==rank,"Restored card matches stored card")
	check(game.pieces[public_id].position.distance_to(bag.position)>0.7,"Retrieved item appears beside bag")

	# Explicit store and retrieve, empty case, lock, group, rotation, stack.
	game.select_only([bag_id,counter_id])
	check(invoke_selection_action(game,"store"),"Multi-selection exposes explicit Put in bag")
	check(bag.data["count"]==1 and not game.pieces.has(counter_id),"Explicit store works")
	game.undo_action()
	bag = game.pieces[bag_id]
	check(bag.data["count"]==0 and game.pieces.has(counter_id),"Undo restores stored item")
	game.redo_action()
	bag = game.pieces[bag_id]
	check(bag.data["count"]==1 and not game.pieces.has(counter_id),"Redo stores item again")
	game.select_only([bag_id])
	invoke_selection_action(game,"take")
	counter = game.pieces[counter_id]
	check(counter.kind=="counter","Bag returns a non-card object")
	game.select_only([bag_id])
	invoke_selection_action(game,"take")
	check(bag.data["count"]==0,"Taking from an empty bag is safe")

	game.select_only([counter_id])
	check(invoke_selection_action(game,"increment"),"Counter action available")
	check(counter.data["value"]==2,"Counter changes")
	game.execute_action("lock",{"ids":[counter_id]},1,0)
	check(counter.locked and counter.freeze,"Lock prevents movement")
	game.execute_action("grab",{"ids":[counter_id],"anchor":[0,1.18,0]},1,0)
	check(not game.holds.has(1),"Locked object cannot be grabbed")
	game.execute_action("lock",{"ids":[counter_id]},1,0)
	var other = game.spawn_kind("token",Vector3(-2,2,1))
	var other_id = other.item_id
	game.select_only([counter_id,other_id])
	check(invoke_selection_action(game,"group"),"Group action available")
	check(counter.group_id>0 and counter.group_id==other.group_id,"Group IDs agree")
	game.execute_action("ungroup",{"ids":[counter_id,other_id]},1,0)
	check(counter.group_id==0 and other.group_id==0,"Ungroup clears group IDs")
	var old_rotation = counter.rotation.y
	game.execute_action("rotate",{"ids":[counter_id],"degrees":45},1,0)
	check(not is_equal_approx(counter.rotation.y,old_rotation),"Rotate changes object orientation")

	game.execute_action("annotate",{"points":[[0,1.18,0],[1,1.18,1]]},1,0)
	game.execute_action("measure",{"points":[[0,1.18,0],[2,1.18,0]]},1,0)
	check(game.annotations.size()==2,"Drawing and ruler generate annotations")
	game.execute_action("clear_annotations",{},1,0)
	check(game.annotations.is_empty(),"Clear annotations works")

	# One real physics step and camera projection / picking.
	counter.position = Vector3(0,1.85,0)
	counter.linear_velocity = Vector3.ZERO
	counter.angular_velocity = Vector3.ZERO
	counter.sleeping = false
	var y0 = counter.position.y
	await create_timer(0.55).timeout
	check(counter.position.y<y0 and counter.position.y>1.0,"Physics gravity and table collision run in Godot")
	game.camera.topdown()
	await physics_frame
	var screen = game.camera.unproject_position(counter.position)
	var picked = game.pick(screen)
	check(picked != null and picked.item_id==counter_id,"Camera ray picks the physical counter")
	game.camera.reset_view()

	# Imported card persists inside a bag and a save file.
	game.import_asset("res://assets/menu/begin.png","card")
	var custom_id = game.selection[0]
	check(game.pieces[custom_id].data.has("asset") and game.asset_bank.size()==1,"Custom card image loads")
	game.execute_action("store",{"ids":[bag_id,custom_id]},1,0)
	check(game.pieces[bag_id].data["count"]==1,"Imported card can be stored")
	var temp = "user://smoke-test-"+str(Time.get_ticks_usec())+".ppbox"
	var count = game.pieces.size()
	game.save_game(temp)
	game.clear_table()
	game.load_game(temp)
	check(game.pieces.size()==count and game.pieces[bag_id].data["count"]==1,"Save / load preserves bag contents")
	check(game.asset_bank.size()==1,"Save / load preserves imported image")
	game.execute_action("take",{"ids":[bag_id]},1,0)
	check(game.pieces.has(custom_id) and game.pieces[custom_id].data.has("asset"),"Imported card is restored from saved bag")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))

	print("RESULT: %d / %d checks passed" % [checks-failures.size(),checks])
	if not failures.is_empty():
		print("FAILED: ",failures)
	game.sound.stop()
	await create_timer(0.25).timeout
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if not failures.is_empty() else 0)
