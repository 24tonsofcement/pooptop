extends SceneTree
# Regression checks for interaction quality, privacy, and network interpolation.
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
	game.show_main_menu_on_ready = false
	root.add_child(game)
	await process_frame
	game.clear_table()
	var first = game.spawn_kind("token",Vector3(-1,1.18,0))
	var other = game.spawn_kind("token",Vector3(1,1.18,0))
	first.group_id = 1
	other.group_id = 1
	game.camera.topdown()
	await create_timer(0.25).timeout
	var screen = game.camera.unproject_position(first.position)
	game.choose_at(screen,false)
	check(game.selection.has(first.item_id) and game.selection.has(other.item_id),"Click selects an entire group")
	game.choose_at(screen,true)
	check(game.selection.is_empty(),"Shift-click deselects the entire group")
	var card = game.spawn_kind("card",Vector3(2,1.18,1))
	game.place_in_hand(card,0)
	var pos = card.position
	var history = game.undo.size()
	game.execute_action("grab",{"ids":[card.item_id],"anchor":game.Piece.array(pos)},1,0)
	check(card.hand_seat == 0,"Picking a private card without moving does not reveal it")
	game.execute_action("release",{"anchor":game.Piece.array(pos),"velocity":[0,0,0],"snap":true},1,0)
	check(card.hand_seat == 0 and card.position==pos and card.freeze,"Stationary click preserves private hand position")
	check(game.undo.size()==history,"Stationary click does not add a pointless undo step")
	var hidden = game.spawn_kind("card",Vector3(0,1.18,-1))
	game.place_in_hand(hidden,1)
	game.select_only(game.pieces.keys())
	check(not game.selection.has(hidden.item_id),"Select all excludes other players' private cards")
	game.set_tool("ruler")
	game.draw_start = Vector3(0,1.20,0)
	game.draw_points = [[0,1.20,0]]
	game.update_preview(Vector3(1,1.20,0))
	check(game.preview_mesh.get_surface_count()==1 and game.preview_label.visible,"Ruler has a live distance preview")
	game.set_tool("select")
	check(game.preview_mesh.get_surface_count()==0 and not game.preview_label.visible,"Switching tools clears the preview")
	var deck = game.spawn_kind("deck",Vector3(3,1.18,0))
	game.select_only([deck.item_id])
	check(game.ui.action_ids[0]=="draw_hand","Deck dropdown puts Draw to hand first")
	var visual = deck.visual
	var key = deck.visual_key()
	deck.data["cards"].reverse()
	check(deck.visual_key()==key and deck.visual==visual,"Deck order does not invalidate its visible geometry")
	var replica = game.spawn_kind("pawn",Vector3(0,1.18,0))
	var record = replica.record()
	var target = replica.position + Vector3(0.8,0,0)
	record["position"] = game.Piece.array(target)
	replica.apply_record(record,true,true)
	check(replica.position.distance_to(target)>0.1 and replica.client_interpolating,"Small remote position changes interpolate rather than jump")
	await create_timer(0.4).timeout
	check(replica.position.distance_to(target)<0.02,"Interpolation converges to host position")
	record["position"] = [5.0,2.0,2.0]
	replica.apply_record(record,true,true)
	check(replica.position.distance_to(Vector3(5,2,2))<0.001,"Large remote changes snap immediately")
	print("RESULT: %d / %d POLISH checks passed" % [checks-failures.size(),checks])
	if not failures.is_empty():
		print("FAILED: ",failures)
	game.sound.stop()
	game.queue_free()
	await process_frame
	await process_frame
	quit(1 if not failures.is_empty() else 0)
