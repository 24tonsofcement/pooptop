extends Node3D
const Piece = preload("res://scripts/piece.gd")
const Room = preload("res://scripts/table_room.gd")
const Orbit = preload("res://scripts/orbit_camera.gd")
const Network = preload("res://scripts/network.gd")
const UI = preload("res://scripts/interface.gd")
const TOP = 1.18
const MAX_OBJECTS = 300
const KINDS = ["card","deck","d4","d6","d8","d10","d12","d20","d100","token","pawn","miniature","counter","bag","board","button","custom_model"]
const COLORS = ["#d9b677","#a84f4d","#467f9a","#97a670","#655286","#e4e0ce"]
const RANKS = ["A","2","3","4","5","6","7","8","9","10","J","Q","K"]
const SUITS = ["♠","♥","♦","♣"]
var pieces: Dictionary = {}
var asset_bank: Dictionary = {}
var asset_revision = 0
var next_id = 1
var next_group = 1
var selection: Array[int] = []
var holds: Dictionary = {}
var undo: Array = []
var redo: Array = []
var annotations: Array = []
var annotation_node: Node3D
var objects_node: Node3D
var room
var camera
var network
var ui
var grid_snap = false
var current_tool = "select"
var draw_start = Vector3.ZERO
var drawing = false
var draw_points: Array = []
var preview_mesh: ImmediateMesh
var preview_material: StandardMaterial3D
var preview_label: Label3D
var drag_active = false
var drag_anchor = Vector3.ZERO
var drag_last = Vector3.ZERO
var drag_velocity = Vector3.ZERO
var last_drag_ms = 0
var orbiting = false
var panning = false
var autosave_time = 0.0
var status_time = 0.0
var dice_pending: Dictionary = {}
var sound: AudioStreamPlayer
var sounds = {"pick":preload("res://assets/pick.wav"),"drop":preload("res://assets/drop.wav"),"roll":preload("res://assets/roll.wav"),"notify":preload("res://assets/notify.wav")}
var keys = {"rotate_left":KEY_Q,"rotate_right":KEY_E,"flip":KEY_F,"roll":KEY_R,"lock":KEY_L,"top":KEY_T,"delete":KEY_DELETE}
var autosave_enabled = true
var settings_file = "user://settings.cfg"
var seat_dirty = false
var last_impact_ms = 0
var show_main_menu_on_ready = true

func _ready() -> void:
	randomize()
	room = Room.new()
	room.name = "TableRoom"
	add_child(room)
	objects_node = Node3D.new()
	objects_node.name = "Items"
	add_child(objects_node)
	annotation_node = Node3D.new()
	annotation_node.name = "Annotations"
	add_child(annotation_node)
	var preview_instance = MeshInstance3D.new()
	preview_mesh = ImmediateMesh.new()
	preview_instance.mesh = preview_mesh
	preview_material = StandardMaterial3D.new()
	preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	preview_material.albedo_color = Color("#f0ca85")
	preview_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(preview_instance)
	preview_label = Label3D.new()
	preview_label.font_size = 56
	preview_label.pixel_size = 0.003
	preview_label.outline_size = 6
	preview_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	preview_label.hide()
	add_child(preview_label)
	camera = Orbit.new()
	camera.name = "TableCamera"
	add_child(camera)
	sound = AudioStreamPlayer.new()
	sound.volume_db = -10
	add_child(sound)
	network = Network.new()
	network.name = "Session"
	network.game = self
	add_child(network)
	ui = UI.new()
	ui.name = "Interface"
	ui.game = self
	add_child(ui)
	load_settings()
	starter_table()
	network_changed()
	notice("Ready")
	if show_main_menu_on_ready:
		ui.call_deferred("open_main_menu")

func notice(message: String) -> void:
	if ui != null:
		ui.set_status(message)
	status_time = 5.0

func play_sound(key: String) -> void:
	if sounds.has(key) and sound != null:
		sound.stream = sounds[key]
		sound.play()

func add_chat(who: String, message: String) -> void:
	if ui != null:
		ui.append_chat(who,message)

func network_changed() -> void:
	if ui != null:
		room.update_seats(network.roster)
		ui.update_session()
		refresh_selection()

func register_piece(state: Dictionary, client: bool = false):
	if pieces.size() >= MAX_OBJECTS:
		return null
	var id = int(state.get("id",next_id))
	next_id = maxi(next_id,id+1)
	var piece = Piece.new()
	piece.name = "Item_" + str(id)
	piece.configure(state,asset_bank)
	objects_node.add_child(piece)
	piece.apply_record(state,client)
	pieces[id] = piece
	piece.body_entered.connect(piece_impact.bind(piece))
	return piece

func piece_impact(_body: Node, p) -> void:
	if network != null and network.authority() and p.linear_velocity.length()>0.8:
		var now = Time.get_ticks_msec()
		if now-last_impact_ms>150:
			last_impact_ms = now
			play_sound("drop")

func deck_cards() -> Array:
	var cards: Array = []
	for suit in SUITS:
		for rank in RANKS:
			cards.append({"rank":rank,"suit":suit,"face_down":true})
	cards.shuffle()
	return cards

func title_for(kind: String) -> String:
	if kind.begins_with("d") and kind.substr(1).is_valid_int():
		return kind.to_upper()
	match kind:
		"custom_model": return "Custom model"
		"deck": return "Deck"
		_: return kind.capitalize()

func new_state(kind: String, at: Vector3, color: String = "") -> Dictionary:
	var data: Dictionary = {}
	match kind:
		"deck": data = {"cards":deck_cards(),"count":52}
		"card": data = {"rank":"A","suit":"♠","face_down":false}
		"counter": data = {"value":1}
		"bag": data = {"contents":[],"count":0}
		"button": data = {"label":"ROLL","script":"roll"}
	var id = next_id
	next_id += 1
	return {"id":id,"kind":kind,"title":title_for(kind),"data":data,"color":color if not color.is_empty() else COLORS[id%COLORS.size()],
		"position":Piece.array(at),"rotation":[0,0,0],"velocity":[0,0,0],"angular":[0,0,0],"mass":0.3,"locked":kind=="board","group":0,"hand":-1,"held":0}

func spawn_kind(kind: String, at: Vector3, color: String = ""):
	if not kind in KINDS or pieces.size() >= MAX_OBJECTS:
		return null
	var state = new_state(kind,at,color)
	var obj = register_piece(state)
	if obj != null:
		obj.position.y = TOP + obj.dimensions.y/2 + 0.06
		if kind == "board":
			obj.position.y = TOP + obj.dimensions.y/2 + 0.005
	return obj

func starter_table() -> void:
	clear_table()
	spawn_kind("board",Vector3(-1.5,TOP,0),"#d5c7aa")
	var colors = ["#d3b080","#343b41"]
	for z in [-1,1]:
		for i in range(4):
			var pawn = spawn_kind("token",Vector3(-2.7 + i*0.8,TOP,z*0.8),colors[0 if z < 0 else 1])
			if pawn != null:
				pawn.position.y = TOP+0.15
	var deck = spawn_kind("deck",Vector3(2.4,TOP,-0.75),"#e5d8c0")
	for i in range(6):
		spawn_kind(["d4","d6","d8","d10","d12","d20"][i],Vector3(1.65+(i%3)*0.82,TOP,0.28+floorf(i/3.0)*0.82),COLORS[i])
	spawn_kind("counter",Vector3(4.15,TOP,-0.3),"#a2b9ba")
	spawn_kind("bag",Vector3(4.1,TOP,1.25),"#88714e")
	var card = spawn_kind("card",Vector3(0.65,TOP,-1.3),"#e5d8c0")
	if card != null:
		card.data = {"rank":"Q","suit":"♥","face_down":false}
		card.rebuild()
	undo.clear()
	redo.clear()
	camera.reset_view()
	refresh_selection()

func remove_piece(id: int) -> void:
	if pieces.has(id):
		var p = pieces[id]
		pieces.erase(id)
		selection.erase(id)
		objects_node.remove_child(p)
		p.queue_free()
		dice_pending.erase(id)

func clear_table() -> void:
	for id in pieces.keys():
		remove_piece(int(id))
	selection.clear()
	holds.clear()
	drag_active = false
	drawing = false
	clear_preview()
	annotations.clear()
	rebuild_annotations()
	next_id = 1
	next_group = 1
	refresh_selection()

func snapshot_for(seat: int = -2) -> Dictionary:
	var records: Array = []
	for p in pieces.values():
		var state = p.record()
		if seat != -2:
			if p.hand_seat >= 0 and p.hand_seat != seat and p.kind != "card":
				state["kind"] = "token"
				state["title"] = "Hidden object"
				state["color"] = "#68777b"
				state["data"] = {"hidden":true}
			elif p.kind == "card" and ((p.hand_seat >= 0 and p.hand_seat != seat) or bool(p.data.get("face_down",false))):
				state["title"] = "Hidden card"
				state["data"] = {"face_down":true,"hidden":true}
			elif p.kind == "deck":
				state["data"] = {"count":p.data.get("cards",[]).size()}
			elif p.kind == "bag":
				state["data"] = {"count":p.data.get("contents",[]).size()}
			elif p.kind == "button":
				state["data"] = {"label":p.data.get("label","RUN")}
			state["velocity"] = [0,0,0]
			state["angular"] = [0,0,0]
		records.append(state)
	return {"version":1,"objects":records,"annotations":annotations.duplicate(true),"next_id":next_id,"next_group":next_group}

func apply_snapshot(snap: Dictionary, client: bool = false) -> void:
	if not client and snap.has("assets") and snap["assets"] is Dictionary and asset_bank != snap["assets"]:
		set_assets(snap["assets"])
	var seen = {}
	var records = snap.get("objects",[])
	if not records is Array:
		return
	for state in records.slice(0,MAX_OBJECTS):
		if not state is Dictionary or not state.has("id") or not str(state.get("kind","")) in KINDS:
			continue
		var id = int(state["id"])
		if id <= 0 or seen.has(id):
			continue
		seen[id] = true
		if pieces.has(id) and pieces[id].kind == str(state.get("kind")):
			pieces[id].assets = asset_bank
			pieces[id].apply_record(state,client,client)
		else:
			if pieces.has(id):
				remove_piece(id)
			register_piece(state,client)
	for id in pieces.keys():
		if not seen.has(id):
			remove_piece(int(id))
	next_id = maxi(int(snap.get("next_id",next_id)),next_id)
	next_group = maxi(int(snap.get("next_group",1)),1)
	var new_annotations = snap.get("annotations",[])
	if annotations != new_annotations:
		annotations = new_annotations.duplicate(true)
		rebuild_annotations()
	refresh_selection()

func set_assets(new_assets: Dictionary) -> void:
	asset_bank = new_assets.duplicate(true)
	asset_revision += 1
	for p in pieces.values():
		p.assets = asset_bank
		if p.data.has("asset"):
			p.rebuild()

func full_snapshot() -> Dictionary:
	var snap = snapshot_for()
	snap["assets"] = asset_bank.duplicate(true)
	for record in snap["objects"]:
		record["held"] = 0
	return snap

func checkpoint() -> void:
	undo.append(full_snapshot())
	if undo.size() > 25:
		undo.pop_front()
	redo.clear()

func undo_action() -> void:
	if not network.authority() or undo.is_empty():
		notice("Nothing to undo")
		return
	release_all_holds()
	redo.append(full_snapshot())
	apply_snapshot(undo.pop_back())
	notice("Undone")

func redo_action() -> void:
	if not network.authority() or redo.is_empty():
		notice("Nothing to redo")
		return
	release_all_holds()
	undo.append(full_snapshot())
	apply_snapshot(redo.pop_back())
	notice("Redone")

func safe_point(value) -> Vector3:
	var p = Piece.vector(value)
	if not p.is_finite():
		return Vector3(0,TOP,0)
	return Vector3(clampf(p.x,-5.35,5.35),clampf(p.y,TOP,TOP+2.5),clampf(p.z,-3.35,3.35))

func allowed_piece(p, peer: int, seat: int) -> bool:
	return (p.hand_seat < 0 or p.hand_seat == seat or peer == 1) and (p.held_by == 0 or p.held_by == peer)

func selected_ids(payload: Dictionary, peer: int, seat: int) -> Array:
	var ids: Array = []
	var raw = payload.get("ids",[])
	if not raw is Array:
		return ids
	for value in raw.slice(0,MAX_OBJECTS):
		if not (value is int or value is float):
			continue
		var id = int(value)
		if pieces.has(id) and not ids.has(id) and allowed_piece(pieces[id],peer,seat):
			ids.append(id)
	return ids

func send_action(action: String, extra: Dictionary = {}) -> void:
	var payload = extra.duplicate(true)
	if not payload.has("ids"):
		payload["ids"] = selection.duplicate()
	network.send_action(action,payload)

func execute_action(action: String, payload: Dictionary, peer: int, seat: int) -> void:
	var ids = selected_ids(payload,peer,seat)
	match action:
		"spawn":
			var kind = str(payload.get("kind",""))
			if kind not in KINDS or kind == "custom_model":
				return
			checkpoint()
			var obj = spawn_kind(kind,safe_point(payload.get("position",[0,TOP,0])))
			if obj != null and peer == network.local_id():
				select_only([obj.item_id])
		"grab":
			if holds.has(peer):
				finish_hold(peer,Vector3.ZERO)
			var offsets = {}
			var anchor = safe_point(payload.get("anchor",[0,TOP,0]))
			for id in ids:
				var p = pieces[id]
				if p.locked or (p.hand_seat >= 0 and p.hand_seat != seat):
					continue
				offsets[id] = p.position-anchor
			if offsets.is_empty():
				return
			var before = full_snapshot()
			holds[peer] = {"offsets":offsets,"seat":seat,"start":anchor,"moved":false,"before":before}
			for id in offsets:
				var p = pieces[id]
				p.held_by = peer
				p.freeze = true
				p.linear_velocity = Vector3.ZERO
				p.angular_velocity = Vector3.ZERO
			play_sound("pick")
		"drag":
			move_holds(peer,safe_point(payload.get("anchor",[0,TOP,0])))
			return
		"release":
			if payload.has("anchor"):
				move_holds(peer,safe_point(payload["anchor"]))
			var velocity = Piece.vector(payload.get("velocity",[0,0,0]))
			if not velocity.is_finite():
				velocity = Vector3.ZERO
			finish_hold(peer,velocity.limit_length(9.0),bool(payload.get("snap",false)))
		"rotate":
			if ids.is_empty():
				return
			if not holds.has(peer):
				checkpoint()
			elif not holds[peer].get("moved",false) and not holds[peer].get("undo_recorded",false):
				undo.append(holds[peer]["before"])
				if undo.size() > 25:
					undo.pop_front()
				redo.clear()
				holds[peer]["undo_recorded"] = true
			var radians = deg_to_rad(clampf(float(payload.get("degrees",45)), -90.0,90.0))
			for id in ids:
				var p = pieces[id]
				if not p.locked:
					p.rotate_y(radians)
		"flip":
			if ids.is_empty():
				return
			checkpoint()
			for id in ids:
				var p = pieces[id]
				if p.kind == "card":
					p.data["face_down"] = not bool(p.data.get("face_down",false))
					p.rebuild()
				elif not p.locked:
					p.rotate_x(PI)
		"lock":
			checkpoint()
			for id in ids:
				var p = pieces[id]
				p.locked = not p.locked
				p.freeze = p.locked or p.held_by != 0 or p.hand_seat >= 0
		"delete":
			if ids.is_empty():
				return
			checkpoint()
			for id in ids:
				remove_piece(id)
		"duplicate":
			if ids.is_empty():
				return
			checkpoint()
			var made: Array = []
			for id in ids:
				var record = pieces[id].record()
				record["id"] = next_id
				next_id += 1
				record["position"] = Piece.array(pieces[id].position+Vector3(0.65,0.25,0))
				record["hand"] = -1
				record["held"] = 0
				record["group"] = 0
				var obj = register_piece(record)
				if obj != null:
					made.append(obj.item_id)
			if peer == network.local_id():
				select_only(made)
		"roll":
			if ids.is_empty():
				return
			checkpoint()
			for id in ids:
				var p = pieces[id]
				if p.face_normals.is_empty() or p.locked or p.held_by != 0:
					continue
				p.freeze = false
				p.sleeping = false
				p.position.y = TOP+0.9
				p.rotation = Vector3(randf()*TAU,randf()*TAU,randf()*TAU)
				p.linear_velocity = Vector3(randf_range(-1.1,1.1),2.1,randf_range(-1.1,1.1))
				p.angular_velocity = Vector3(randf_range(-13,13),randf_range(-13,13),randf_range(-13,13))
				dice_pending[id] = Time.get_ticks_msec()
			play_sound("roll")
		"shuffle":
			checkpoint()
			for id in ids:
				var p = pieces[id]
				if p.kind == "deck":
					p.data["cards"].shuffle()
			notice("Deck shuffled")
		"draw","draw_hand":
			if action == "draw_hand" and seat < 0:
				notice("You need a player seat to draw into a hand.")
				return
			var decks: Array = []
			for id in ids:
				if pieces[id].kind == "deck" and not pieces[id].data.get("cards",[]).is_empty():
					decks.append(id)
			if decks.is_empty():
				notice("Select a deck that contains cards.")
				return
			checkpoint()
			var count = clampi(int(payload.get("count",1)),1,10) if action == "draw_hand" else 1
			var drawn = 0
			for id in decks:
				for n in range(count):
					if draw_card(pieces[id],seat if action == "draw_hand" else -1):
						drawn += 1
			if drawn > 0:
				notice("Drew %d card(s)%s." % [drawn, " to your hand" if action == "draw_hand" else ""])
		"deal":
			checkpoint()
			for id in ids:
				if pieces.has(id) and pieces[id].kind == "deck":
					var seats = []
					for player in network.roster.values():
						var s = int(player.get("seat",-1))
						if s >= 0:
							seats.append(s)
					seats.sort()
					var count = clampi(int(payload.get("count",1)),1,10)
					for n in range(count):
						for s in seats:
							if pieces.has(id):
								draw_card(pieces[id],s)
		"hand":
			if seat < 0:
				return
			checkpoint()
			for id in ids:
				if not pieces[id].locked:
					place_in_hand(pieces[id],seat)
		"reveal":
			checkpoint()
			for id in ids:
				var p = pieces[id]
				if p.kind == "card" or p.hand_seat >= 0:
					p.hand_seat = -1
					if p.kind == "card":
						p.data["face_down"] = false
					p.freeze = p.locked
					p.position = Vector3(p.position.x,TOP+p.dimensions.y/2+0.08,p.position.z*0.62)
					p.rebuild()
		"increment":
			checkpoint()
			for id in ids:
				var p = pieces[id]
				if p.kind == "counter":
					p.data["value"] = clampi(int(p.data.get("value",0))+clampi(int(payload.get("amount",1)),-10,10),-9999,9999)
					p.rebuild()
		"group":
			if ids.size() < 2:
				return
			checkpoint()
			for id in ids:
				pieces[id].group_id = next_group
			next_group += 1
		"ungroup":
			checkpoint()
			for id in ids:
				pieces[id].group_id = 0
		"stack":
			stack_items(ids)
		"store":
			store_items(ids,peer,seat)
		"take":
			take_from_bags(ids,peer,seat)
		"annotate","measure":
			var points = payload.get("points",[])
			if not points is Array or points.size() < 2 or points.size() > 64 or annotations.size() >= 100:
				return
			var clean: Array = []
			for point in points:
				var pt = safe_point(point)
				pt.y = TOP+0.018
				clean.append(Piece.array(pt))
			checkpoint()
			annotations.append({"kind":action,"points":clean,"color":Room.SEAT_COLORS[clampi(seat,0,9)]})
			rebuild_annotations()
		"clear_annotations":
			if peer == 1:
				checkpoint()
				annotations.clear()
				rebuild_annotations()
		"property":
			if peer != 1 or ids.is_empty():
				return
			checkpoint()
			for id in ids:
				var p = pieces[id]
				p.title = str(payload.get("title",p.title)).left(48)
				p.tint = Color.from_string(str(payload.get("color",p.tint.to_html())),p.tint)
				p.mass = clampf(float(payload.get("mass",p.mass)),0.05,10)
				if p.kind == "button":
					p.data["label"] = str(payload.get("label",p.data.get("label","RUN"))).left(12)
					p.data["script"] = str(payload.get("script",p.data.get("script","roll"))).left(500)
				p.rebuild()
		"run":
			for id in ids:
				if pieces[id].kind == "button":
					run_rule(str(pieces[id].data.get("script","")),peer,seat)
		_:
			return
	refresh_selection()

func move_holds(peer: int, anchor: Vector3) -> void:
	if not holds.has(peer):
		return
	var hold = holds[peer]
	if not hold["moved"] and anchor.distance_to(hold["start"]) > 0.06:
		hold["moved"] = true
		if not hold.get("undo_recorded",false):
			undo.append(hold["before"])
			if undo.size() > 25:
				undo.pop_front()
			redo.clear()
		hold.erase("before")
		for id in hold["offsets"]:
			if pieces.has(id):
				pieces[id].hand_seat = -1
		refresh_selection()
	if not hold["moved"]:
		return
	var offsets = hold["offsets"]
	for id in offsets:
		if pieces.has(id):
			var p = pieces[id]
			var at = anchor + offsets[id]
			p.position = Vector3(clampf(at.x,-5.30,5.30),maxf(TOP+p.dimensions.y/2+0.42,at.y+0.38),clampf(at.z,-3.33,3.33))

func finish_hold(peer: int, velocity: Vector3, snap: bool = false, accept_container_drop: bool = true) -> void:
	if not holds.has(peer):
		return
	var hold = holds[peer]
	var seat = int(hold["seat"])
	var held_ids = hold["offsets"].keys()
	var stored_bags: Array = []
	var stored_count = 0
	for id in held_ids:
		if not pieces.has(id):
			continue
		var p = pieces[id]
		p.held_by = 0
		if not hold.get("moved",false):
			p.freeze = p.locked or p.hand_seat >= 0
			if not p.freeze:
				for record in hold.get("before",{}).get("objects",[]):
					if int(record["id"]) == id:
						p.linear_velocity = Piece.vector(record["velocity"])
						p.angular_velocity = Piece.vector(record["angular"])
						break
			continue
		# Dropping a movable object on the opening of a stationary bag stores it.
		# Use the unsnapped position so grid rounding does not interfere.
		if accept_container_drop and bool(hold.get("moved",false)) and p.kind != "bag":
			var bag = receiving_bag(p,held_ids,peer,seat)
			if bag != null and put_in_bag(bag,p):
				stored_count += 1
				if not bag.item_id in stored_bags:
					stored_bags.append(bag.item_id)
				continue
		if snap:
			p.position.x = snappedf(p.position.x,0.5)
			p.position.z = snappedf(p.position.z,0.5)
		var zone = room.zone_at(p.position)
		if zone == seat and zone >= 0 and not p.locked:
			place_in_hand(p,seat)
		else:
			p.freeze = p.locked
			p.sleeping = false
			p.linear_velocity = velocity
	if hold.get("moved",false):
		play_sound("drop")
	holds.erase(peer)
	if stored_count > 0:
		notice("Stored %d item(s) in bag." % stored_count)
		if peer == network.local_id():
			select_only(stored_bags)

func receiving_bag(p, excluded_ids: Array, peer: int, seat: int):
	var closest = null
	var distance = 0.62
	for candidate in pieces.values():
		if candidate.kind != "bag" or candidate.item_id in excluded_ids or candidate.held_by != 0:
			continue
		if not allowed_piece(candidate,peer,seat):
			continue
		var d = Vector2(p.position.x-candidate.position.x,p.position.z-candidate.position.z).length()
		if d < distance and candidate.data.get("contents",[]).size() < MAX_OBJECTS:
			closest = candidate
			distance = d
	return closest

func release_peer(peer: int) -> void:
	finish_hold(peer,Vector3.ZERO,false,false)

func release_all_holds() -> void:
	for peer in holds.keys():
		finish_hold(int(peer),Vector3.ZERO,false,false)
	drag_active = false

func place_in_hand(p, seat: int) -> void:
	var count = 0
	for other in pieces.values():
		if other.hand_seat == seat and other != p:
			count += 1
	var center = room.seat_center(seat)
	p.hand_seat = seat
	p.held_by = 0
	if p.kind == "card":
		p.data["face_down"] = false
		p.rotation = Vector3(0,0 if seat < 5 else PI,0)
		p.position = center+Vector3(-0.67+fmod(count*0.28,1.40),0.05+floorf(count/5.0)*0.027,0)
	else:
		p.position = center+Vector3(-0.65+fmod(count*0.45,1.30),p.dimensions.y/2+0.025+floorf(count/3.0)*0.10,0)
	p.freeze = true
	p.rebuild()

func draw_card(deck, seat: int) -> bool:
	var cards = deck.data.get("cards",[])
	if cards.is_empty() or pieces.size() >= MAX_OBJECTS:
		return false
	var card_data = cards.pop_back()
	var state = new_state("card",deck.position+Vector3(0.75,0.12,0))
	state["data"] = card_data.duplicate(true)
	state["data"]["face_down"] = false
	var card = register_piece(state)
	if card == null:
		cards.append(card_data)
		return false
	if seat >= 0:
		place_in_hand(card,seat)
	deck.data["count"] = cards.size()
	deck.rebuild()
	return true

func stack_items(ids: Array) -> void:
	if ids.size() < 2:
		return
	checkpoint()
	var all_cards = true
	for id in ids:
		if pieces[id].kind not in ["card","deck"]:
			all_cards = false
	if all_cards:
		var base = pieces[ids[0]].position
		var packed: Array = []
		for id in ids:
			var p = pieces[id]
			if p.kind == "card":
				var data = p.data.duplicate(true)
				data["face_down"] = true
				packed.append(data)
			else:
				packed.append_array(p.data.get("cards",[]).duplicate(true))
			remove_piece(id)
		var state = new_state("deck",base)
		state["data"] = {"cards":packed,"count":packed.size()}
		var p = register_piece(state)
		if p != null:
			p.position.y = TOP+p.dimensions.y/2+0.02
			select_only([p.item_id])
	else:
		var base = pieces[ids[0]].position
		var height = TOP+0.02
		for id in ids:
			var p = pieces[id]
			p.position = Vector3(base.x,height+p.dimensions.y/2,base.z)
			p.rotation = Vector3.ZERO
			p.linear_velocity = Vector3.ZERO
			height += p.dimensions.y+0.01

func can_store(bag, item) -> bool:
	return bag != null and item != null and bag != item and bag.kind == "bag" and item.kind != "bag" and not item.locked and bag.data.get("contents",[]).size() < MAX_OBJECTS

func put_in_bag(bag, item) -> bool:
	if not can_store(bag,item):
		return false
	var record = item.record()
	record["held"] = 0
	record["hand"] = -1
	record["velocity"] = [0,0,0]
	record["angular"] = [0,0,0]
	var contents = bag.data.get("contents",[])
	contents.append(record)
	bag.data["contents"] = contents
	bag.data["count"] = contents.size()
	remove_piece(item.item_id)
	bag.update_bag_count()
	return true

func store_items(ids: Array, peer: int, seat: int) -> void:
	var bag = null
	for id in ids:
		if pieces.has(id) and pieces[id].kind == "bag":
			bag = pieces[id]
			break
	if bag == null:
		notice("Select a bag and the items to put in it, or drag an item onto a bag.")
		return
	var targets: Array = []
	for id in ids:
		if pieces.has(id) and can_store(bag,pieces[id]) and allowed_piece(pieces[id],peer,seat):
			targets.append(id)
	if targets.is_empty():
		notice("No storable items selected.")
		return
	checkpoint()
	var stored = 0
	for id in targets:
		if pieces.has(id) and put_in_bag(bag,pieces[id]):
			stored += 1
	if stored > 0:
		notice("Stored %d item(s) in bag." % stored)
		if peer == network.local_id():
			select_only([bag.item_id])

func take_from_bags(ids: Array, peer: int, seat: int) -> void:
	var bags: Array = []
	for id in ids:
		if pieces.has(id) and pieces[id].kind == "bag" and not pieces[id].data.get("contents",[]).is_empty():
			bags.append(id)
	if bags.is_empty():
		notice("The selected bag is empty.")
		return
	if pieces.size() >= MAX_OBJECTS:
		notice("The table is full.")
		return
	checkpoint()
	var retrieved = 0
	var created: Array = []
	for id in bags:
		if pieces.size() >= MAX_OBJECTS:
			break
		var bag = pieces[id]
		var contents = bag.data.get("contents",[])
		var record = contents.back().duplicate(true)
		# Preserve the original object ID where possible; avoid collisions in copied bags.
		var old_id = int(record.get("id",0))
		record["id"] = old_id if old_id > 0 and not pieces.has(old_id) else next_id
		record["hand"] = -1
		record["held"] = 0
		record["velocity"] = [0,0,0]
		record["angular"] = [0,0,0]
		record["locked"] = false
		var direction = -1.0 if bag.position.x > 4.1 else 1.0
		var at = bag.position + Vector3(direction * 1.05,0.4,0)
		record["position"] = Piece.array(safe_point(Piece.array(at)))
		var obj = register_piece(record)
		if obj == null:
			continue
		# Place beside, rather than inside, the bag's collider.
		obj.position.y = TOP + obj.dimensions.y/2 + 0.08
		obj.sleeping = false
		if bag.hand_seat >= 0 and bag.hand_seat == seat:
			place_in_hand(obj,seat)
		contents.pop_back()
		bag.data["count"] = contents.size()
		bag.update_bag_count()
		retrieved += 1
		created.append(obj.item_id)
	if retrieved > 0:
		notice("Retrieved %d item(s) from bag." % retrieved)
		if peer == network.local_id():
			select_only(created)

func run_rule(script: String, peer: int, seat: int) -> void:
	# Bounded declarative command language: no GDScript evaluation, file or network access.
	for line in script.split("\n").slice(0,12):
		var args = line.strip_edges().split(" ",false)
		if args.is_empty() or args[0].begins_with("#"):
			continue
		match args[0].to_lower():
			"roll","shuffle","draw":
				var ids = []
				for id in pieces:
					var p = pieces[id]
					if allowed_piece(p,peer,seat) and ((args[0]=="roll" and not p.face_normals.is_empty()) or (args[0]!="roll" and p.kind=="deck")):
						ids.append(id)
				execute_action(args[0],{"ids":ids},peer,seat)
			"spawn":
				if args.size() == 2 and args[1] in KINDS and args[1] not in ["button","custom_model"]:
					execute_action("spawn",{"kind":args[1],"position":[randf_range(-2,2),TOP,randf_range(-1.5,1.5)]},peer,seat)
			"counter":
				if args.size() == 3 and args[1].is_valid_int() and args[2].is_valid_int():
					execute_action("increment",{"ids":[int(args[1])],"amount":int(args[2])},peer,seat)
			"message":
				network.send_chat_as_host("Rule",line.strip_edges().substr(8).left(120))
			_:
				notice("Unknown rule command: "+args[0])

func rebuild_annotations() -> void:
	for child in annotation_node.get_children():
		annotation_node.remove_child(child)
		child.queue_free()
	for annotation in annotations:
		var points = annotation.get("points",[])
		var color = Color.from_string(str(annotation.get("color","#e6bb76")),Color.WHITE)
		var length = 0.0
		for i in range(1,points.size()):
			var a = Piece.vector(points[i-1])
			var b = Piece.vector(points[i])
			length += a.distance_to(b)
			line_segment(a,b,color)
		if annotation.get("kind") == "measure" and points.size() >= 2:
			var label = Label3D.new()
			label.text = "%.2f units" % length
			label.font_size = 60
			label.pixel_size = 0.0028
			label.modulate = color
			label.outline_size = 6
			label.position = (Piece.vector(points[0])+Piece.vector(points[-1]))/2+Vector3(0,0.06,0)
			label.rotation_degrees = Vector3(-90,0,0)
			annotation_node.add_child(label)

func line_segment(a: Vector3,b: Vector3,color: Color) -> void:
	var length = a.distance_to(b)
	if length < 0.01:
		return
	var inst = MeshInstance3D.new()
	var mesh = BoxMesh.new()
	mesh.size = Vector3(0.026,0.018,length)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inst.mesh = mesh
	inst.material_override = mat
	annotation_node.add_child(inst)
	inst.position = (a+b)/2
	inst.look_at(b,Vector3.UP)

func can_select(p) -> bool:
	return p != null and (p.hand_seat < 0 or p.hand_seat == network.local_seat()) and (p.held_by == 0 or p.held_by == network.local_id())

func select_only(values: Array) -> void:
	selection.clear()
	for id in values:
		if pieces.has(int(id)) and can_select(pieces[int(id)]) and not selection.has(int(id)):
			selection.append(int(id))
	refresh_selection()

func refresh_selection() -> void:
	for id in selection.duplicate():
		if not pieces.has(id) or not can_select(pieces[id]):
			selection.erase(id)
	for p in pieces.values():
		p.set_private_hidden(p.hand_seat >= 0 and p.hand_seat != network.local_seat())
		p.set_selected(selection.has(p.item_id))
	if ui != null:
		ui.update_selection()

func pick(screen: Vector2):
	var origin = camera.project_ray_origin(screen)
	var direction = camera.project_ray_normal(screen)
	var query = PhysicsRayQueryParameters3D.create(origin,origin+direction*100,2)
	var excluded: Array[RID] = []
	for attempt in range(32):
		query.exclude = excluded
		var hit = get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return null
		var p = hit.get("collider")
		if is_instance_valid(p) and p.get_script() == Piece and can_select(p):
			return p
		excluded.append(hit["rid"])
	return null

func choose_at(screen: Vector2, toggle: bool) -> void:
	var p = pick(screen)
	if p == null:
		if not toggle:
			select_only([])
		return
	var group: Array[int] = [p.item_id]
	if p.group_id > 0:
		for other in pieces.values():
			if other.group_id == p.group_id and can_select(other) and not group.has(other.item_id):
				group.append(other.item_id)
	if toggle and selection.has(p.item_id):
		for id in group:
			selection.erase(id)
	else:
		if not toggle and not selection.has(p.item_id):
			selection.clear()
		for id in group:
			if not selection.has(id):
				selection.append(id)
	refresh_selection()

func clear_preview() -> void:
	if preview_mesh != null:
		preview_mesh.clear_surfaces()
	if preview_label != null:
		preview_label.hide()

func update_preview(endpoint: Vector3) -> void:
	preview_mesh.clear_surfaces()
	preview_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP,preview_material)
	for point in draw_points:
		preview_mesh.surface_add_vertex(Piece.vector(point)+Vector3(0,0.025,0))
	preview_mesh.surface_add_vertex(endpoint+Vector3(0,0.025,0))
	preview_mesh.surface_end()
	if current_tool == "ruler":
		preview_label.text = "%.2f m" % draw_start.distance_to(endpoint)
		preview_label.position = (draw_start+endpoint)*0.5+Vector3(0,0.14,0)
		preview_label.show()

func input_key(code: int, ctrl: bool, shift: bool) -> bool:
	if ctrl and code == KEY_Z:
		if shift: redo_action()
		else: undo_action()
	elif ctrl and code == KEY_Y:
		redo_action()
	elif ctrl and code == KEY_S:
		save_game("user://table.ppbox")
	elif ctrl and code == KEY_A:
		select_only(pieces.keys())
	elif code == keys["rotate_left"]:
		send_action("rotate",{"degrees":-45})
	elif code == keys["rotate_right"]:
		send_action("rotate",{"degrees":45})
	elif code == keys["flip"]:
		send_action("flip")
	elif code == keys["roll"]:
		send_action("roll")
	elif code == keys["lock"]:
		send_action("lock")
	elif code == keys["top"]:
		camera.topdown()
	elif code == keys["delete"]:
		send_action("delete")
	elif code == KEY_ESCAPE:
		select_only([])
	else:
		return false
	return true

func _unhandled_input(event: InputEvent) -> void:
	if ui == null or ui.dialog_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if input_key(event.physical_keycode if event.physical_keycode != 0 else event.keycode,event.ctrl_pressed,event.shift_pressed):
			get_viewport().set_input_as_handled()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			camera.zoom(0.89)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			camera.zoom(1.12)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			orbiting = event.pressed and not event.shift_pressed
			panning = event.pressed and event.shift_pressed
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			choose_at(event.position,false)
			ui.show_context(event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if current_tool != "select":
					drawing = true
					draw_start = camera.plane_point(event.position,TOP+0.02)
					draw_points = [Piece.array(draw_start)]
					update_preview(draw_start)
				else:
					choose_at(event.position,event.shift_pressed)
					if not event.shift_pressed and not selection.is_empty():
						drag_anchor = camera.plane_point(event.position,TOP)
						drag_last = drag_anchor
						drag_velocity = Vector3.ZERO
						last_drag_ms = Time.get_ticks_msec()
						drag_active = true
						send_action("grab",{"anchor":Piece.array(drag_anchor)})
			else:
				if drawing:
					drawing = false
					clear_preview()
					draw_points.append(Piece.array(camera.plane_point(event.position,TOP+0.02)))
					send_action("annotate" if current_tool=="draw" else "measure",{"points":draw_points})
				if drag_active:
					drag_active = false
					if Time.get_ticks_msec()-last_drag_ms > 125:
						drag_velocity = Vector3.ZERO
					send_action("release",{"velocity":Piece.array(drag_velocity),"snap":grid_snap,"anchor":Piece.array(camera.plane_point(event.position,TOP))})
	if event is InputEventMouseMotion:
		if orbiting:
			camera.orbit(event.relative)
		elif panning:
			camera.pan(event.relative)
		elif drawing:
			var pt = safe_point(Piece.array(camera.plane_point(event.position,TOP+0.02)))
			if current_tool == "draw" and draw_points.size() < 63 and Piece.vector(draw_points[-1]).distance_to(pt) > 0.12:
				draw_points.append(Piece.array(pt))
			update_preview(pt)
		elif drag_active:
			var now = Time.get_ticks_msec()
			var pt = camera.plane_point(event.position,TOP)
			if network.authority() or now-last_drag_ms >= 35:
				var instant = (pt-drag_last)/maxf(0.016,(now-last_drag_ms)/1000.0)
				drag_velocity = drag_velocity.lerp(instant,0.65)
				drag_last = pt
				last_drag_ms = now
				send_action("drag",{"anchor":Piece.array(pt)})

func spawn_from_ui(kind: String, screen: Vector2 = Vector2(-1,-1)) -> void:
	var at = Vector3(randf_range(-0.8,0.8),TOP,randf_range(-1.8,-1.2))
	if screen.x >= 0:
		at = camera.plane_point(screen,TOP)
	send_action("spawn",{"kind":kind,"position":Piece.array(at)})

func set_tool(value: String) -> void:
	drawing = false
	clear_preview()
	current_tool = value
	notice("Tool: "+value.capitalize())

func _process(delta: float) -> void:
	if ui == null:
		return
	# Release even if the pointer moved into a GUI panel.
	if drag_active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		drag_active = false
		send_action("release",{"velocity":[0,0,0],"snap":grid_snap})
	if drawing and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		drawing = false
		clear_preview()
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		orbiting = false
		panning = false
	if network.authority():
		for id in pieces:
			var p = pieces[id]
			if p.position.y < 0.2 or absf(p.position.x) > 18 or absf(p.position.z) > 18:
				p.position = Vector3(randf_range(-1.0,1.0),TOP+1.0,0)
				p.linear_velocity = Vector3.ZERO
				p.angular_velocity = Vector3.ZERO
			if dice_pending.has(id) and Time.get_ticks_msec()-int(dice_pending[id])>800 and (p.sleeping or (p.linear_velocity.length()<0.12 and p.angular_velocity.length()<0.20) or Time.get_ticks_msec()-int(dice_pending[id])>7000):
				var message = p.title + ": " + str(p.result())
				dice_pending.erase(id)
				network.send_chat_as_host("Dice",message)
				notice(message)
		autosave_time += delta
		if autosave_enabled and autosave_time >= 90:
			autosave_time = 0
			save_game("user://autosave.ppbox",true)
	if status_time > 0:
		status_time -= delta
		if status_time <= 0:
			ui.set_status("Ready")

func save_game(path: String, quiet: bool = false) -> void:
	if not network.authority():
		notice("Only the host can save the full table.")
		return
	var file = FileAccess.open(path,FileAccess.WRITE)
	if file == null:
		notice("Could not save: "+error_string(FileAccess.get_open_error()))
		return
	var snap = snapshot_for()
	snap["assets"] = asset_bank
	for record in snap["objects"]:
		record["held"] = 0
	file.store_string(JSON.stringify(snap,"\t"))
	file.close()
	if not quiet:
		notice("Saved "+path.get_file())

func load_game(path: String) -> void:
	if not network.authority():
		notice("Only the host can load a table.")
		return
	var file = FileAccess.open(path,FileAccess.READ)
	if file == null:
		notice("Save not found.")
		return
	if file.get_length() > 40*1024*1024:
		notice("Save is too large.")
		return
	var doc = JSON.parse_string(file.get_as_text())
	if not validate_package(doc):
		notice("Invalid or unsupported table package.")
		return
	release_all_holds()
	checkpoint()
	var bank = doc.get("assets",{})
	if not bank is Dictionary:
		notice("Invalid asset bank.")
		return
	set_assets(bank)
	clear_table()
	apply_snapshot(doc)
	notice("Loaded "+path.get_file())

func validate_package(doc) -> bool:
	if not doc is Dictionary or doc.get("version",0) != 1 or not doc.get("objects",null) is Array or doc["objects"].size()>MAX_OBJECTS:
		return false
	var seen = {}
	for state in doc["objects"]:
		if not state is Dictionary:
			return false
		var raw_id = state.get("id",null)
		if not (raw_id is int or raw_id is float):
			return false
		var id = int(raw_id)
		if id <= 0 or seen.has(id) or not state.get("kind","") in KINDS or not state.get("data",{}) is Dictionary:
			return false
		seen[id] = true
		for property in ["position","rotation","velocity","angular"]:
			var v = state.get(property,[0,0,0])
			if not v is Array or v.size()!=3:
				return false
			for component in v:
				if not (component is float or component is int) or not is_finite(float(component)):
					return false
		var data = state.get("data",{})
		if state["kind"] == "deck":
			if not data.get("cards",null) is Array or data["cards"].size()>MAX_OBJECTS*52:
				return false
			for card in data["cards"]:
				if not card is Dictionary:
					return false
		if state["kind"] == "bag":
			if not data.get("contents",null) is Array or data["contents"].size()>MAX_OBJECTS:
				return false
			for item in data["contents"]:
				if not item is Dictionary or item.get("kind","") not in KINDS or item.get("kind","")=="bag" or not item.get("data",{}) is Dictionary:
					return false
	var bank = doc.get("assets",{})
	if not bank is Dictionary or bank.size()>12:
		return false
	for asset in bank.values():
		if not asset is Dictionary or str(asset.get("bytes","")).length()>2900000 or str(asset.get("ext","")) not in ["png","jpg","jpeg","webp","glb"]:
			return false
	var marks = doc.get("annotations",[])
	return marks is Array and marks.size()<=100

func import_asset(path: String, kind: String) -> void:
	if not network.authority():
		notice("Only the host can import assets.")
		return
	var file = FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length()>2*1024*1024:
		notice("Use a local file smaller than 2 MB.")
		return
	var bytes = file.get_buffer(file.get_length())
	var ext = path.get_extension().to_lower()
	if kind == "custom_model":
		if ext != "glb":
			notice("Choose a self-contained .glb model.")
			return
		var gltf = GLTFDocument.new()
		if gltf.append_from_buffer(bytes,"",GLTFState.new()) != OK:
			notice("Could not parse the GLB model.")
			return
	else:
		var img = Image.new()
		var result = ERR_FILE_UNRECOGNIZED
		match ext:
			"png": result = img.load_png_from_buffer(bytes)
			"jpg","jpeg": result = img.load_jpg_from_buffer(bytes)
			"webp": result = img.load_webp_from_buffer(bytes)
		if result != OK:
			notice("Could not read the image.")
			return
		if img.get_width()>2048 or img.get_height()>2048:
			var factor = 2048.0/maxf(img.get_width(),img.get_height())
			img.resize(maxi(1,int(img.get_width()*factor)),maxi(1,int(img.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
		bytes = img.save_png_to_buffer()
		ext = "png"
	if bytes.size()>2*1024*1024 or asset_bank.size()>=12:
		notice("Asset size or count limit reached.")
		return
	var asset_id = bytes.hex_encode().left(24)+"_"+str(Time.get_ticks_usec())
	asset_bank[asset_id] = {"ext":ext,"bytes":Marshalls.raw_to_base64(bytes)}
	asset_revision += 1
	checkpoint()
	var state = new_state(kind,Vector3(0,TOP+0.6,-1.0))
	state["title"] = path.get_file().get_basename().left(48)
	state["data"]["asset"] = asset_id
	var obj = register_piece(state)
	if obj != null:
		obj.position.y = TOP+obj.dimensions.y/2+0.025
		select_only([obj.item_id])
	notice("Imported "+path.get_file())

func save_settings() -> void:
	var cfg = ConfigFile.new()
	cfg.set_value("video","msaa",int(get_viewport().msaa_3d))
	cfg.set_value("audio","volume",sound.volume_db)
	cfg.set_value("general","autosave",autosave_enabled)
	for action in keys:
		cfg.set_value("keys",action,int(keys[action]))
	cfg.save(settings_file)

func load_settings() -> void:
	var cfg = ConfigFile.new()
	if cfg.load(settings_file)==OK:
		get_viewport().msaa_3d = int(cfg.get_value("video","msaa",2))
		sound.volume_db = float(cfg.get_value("audio","volume",-10))
		autosave_enabled = bool(cfg.get_value("general","autosave",true))
		for action in keys:
			keys[action] = int(cfg.get_value("keys",action,keys[action]))
