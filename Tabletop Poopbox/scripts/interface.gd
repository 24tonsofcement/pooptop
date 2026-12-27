extends CanvasLayer

class SpawnButton extends Button:
	var kind: String
	func _get_drag_data(_position: Vector2):
		var preview = Label.new()
		preview.text = text
		preview.add_theme_color_override("font_color",Color("#f3d09a"))
		set_drag_preview(preview)
		return {"spawn":kind}

class DropArea extends Control:
	var game
	func _can_drop_data(_position: Vector2, data) -> bool:
		return data is Dictionary and data.has("spawn")
	func _drop_data(_position: Vector2, data) -> void:
		game.spawn_from_ui(str(data["spawn"]),get_global_mouse_position())

var game
var root: Control
var theme_main: Theme
var status: Label
var connection: Label
var item_count: Label
var selected_summary: Label
var item_details: Label
var title_edit: LineEdit
var color_edit: ColorPickerButton
var mass_edit: SpinBox
var rule_panel: VBoxContainer
var rule_label: LineEdit
var rule_text: TextEdit
var inspector: VBoxContainer
var inspector_scroll: ScrollContainer
var last_selection = ""
var context_popup: PopupMenu
var context_actions: Array = []
var file_dialog: FileDialog
var file_action = ""
var settings_dialog: AcceptDialog
var session_dialog: AcceptDialog
var welcome: AcceptDialog
var address_edit: LineEdit
var port_edit: SpinBox
var name_edit: LineEdit
var spectator_check: CheckBox
var roster_list: ItemList
var lobby_list: ItemList
var edit_check: CheckBox
var chat_panel: PanelContainer
var chat_log: RichTextLabel
var chat_entry: LineEdit
var chat_counter = 0
var file_menu: MenuButton
var chat_button: Button
var current_bind_fields: Dictionary = {}
var library_panel: PanelContainer
var selection_panel: PanelContainer
var library_sections: Dictionary = {}
var section_headers: Dictionary = {}
var actions_menu: MenuButton
var action_ids: Array = []
var action_signature: String = ""
var property_content: VBoxContainer
var start_art: TextureButton
var settings_art: TextureButton
var return_to_main_after_settings = false
const BEGIN_ART = preload("res://assets/menu/begin.png")
const SETTINGS_ART = preload("res://assets/menu/settings.png")
var apply_button: Button
var graphics_select: OptionButton
var volume_slider: HSlider
var autosave_check: CheckBox
var lobby_timer = 0.0

func _ready() -> void:
	theme_main = make_theme()
	root = Control.new()
	root.name = "HUD"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme_main
	add_child(root)
	var drop = DropArea.new()
	drop.game = game
	drop.mouse_filter = Control.MOUSE_FILTER_PASS
	drop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(drop)
	build_top()
	build_library()
	build_inspector()
	build_status()
	build_chat()
	build_dialogs()
	context_popup = PopupMenu.new()
	context_popup.theme = theme_main
	context_popup.id_pressed.connect(context_selected)
	root.add_child(context_popup)

func make_theme() -> Theme:
	var t = Theme.new()
	t.default_font_size = 15
	t.set_color("font_color","Label",Color("#e6e9e9"))
	for type in ["Button","MenuButton","OptionButton"]:
		t.set_color("font_color",type,Color("#edf0f0"))
		t.set_color("font_hover_color",type,Color.WHITE)
		t.set_stylebox("normal",type,style(Color("#30383d"),Color("#4a5358"),4,8))
		t.set_stylebox("hover",type,style(Color("#3d484d"),Color("#72817f"),4,8))
		t.set_stylebox("pressed",type,style(Color("#47534e"),Color("#91ab96"),4,8))
		t.set_stylebox("disabled",type,style(Color("#293034"),Color("#383f43"),4,8))
		t.set_stylebox("focus",type,style(Color(0,0,0,0),Color("#c1b087"),4,5))
	t.set_stylebox("panel","PanelContainer",style(Color("#222a2e"),Color("#3b4549"),3,10))
	t.set_stylebox("panel","PopupMenu",style(Color("#252c30"),Color("#505b60"),3,5))
	t.set_stylebox("panel","AcceptDialog",style(Color("#222a2e"),Color("#53605f"),4,12))
	for type in ["LineEdit","TextEdit","SpinBox","ItemList"]:
		t.set_color("font_color",type,Color("#e6e9e9"))
		t.set_stylebox("normal",type,style(Color("#161c1f"),Color("#465154"),3,7))
	t.set_color("font_color","RichTextLabel",Color("#e1e6e4"))
	t.set_constant("separation","VBoxContainer",7)
	t.set_constant("separation","HBoxContainer",6)
	return t

func style(bg: Color, border: Color, radius: int = 4, padding: int = 6) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = padding
	s.content_margin_right = padding
	s.content_margin_top = padding
	s.content_margin_bottom = padding
	return s

func panel_at(left: float, top: float, right: float, bottom: float, x1: float, y1: float, x2: float, y2: float) -> PanelContainer:
	var p = PanelContainer.new()
	root.add_child(p)
	p.anchor_left = left
	p.anchor_top = top
	p.anchor_right = right
	p.anchor_bottom = bottom
	p.offset_left = x1
	p.offset_top = y1
	p.offset_right = x2
	p.offset_bottom = y2
	return p

func label(text: String, size: int = 15, muted: bool = false) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size",size)
	if muted:
		l.add_theme_color_override("font_color",Color("#aebbbd"))
	return l

func button(text: String, callback: Callable, parent: Node) -> Button:
	var b = Button.new()
	b.text = text
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func menu(parent: Node, title: String, entries: Array, callback: Callable) -> MenuButton:
	var b = MenuButton.new()
	b.text = title
	parent.add_child(b)
	var p = b.get_popup()
	for i in range(entries.size()):
		if entries[i] == "---":
			p.add_separator()
		else:
			p.add_item(str(entries[i]),i)
	p.id_pressed.connect(callback)
	return b

func fill(parent: Node) -> void:
	var c = Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(c)

func build_top() -> void:
	var p = panel_at(0,0,1,0,0,0,0,58)
	var row = HBoxContainer.new()
	p.add_child(row)
	var title = label("Tabletop Poopbox",19)
	title.custom_minimum_size.x = 174
	row.add_child(title)
	file_menu = menu(row,"File",["New table","Open…","Save as…","Quick save","Load autosave","---","Main menu","Quit"],file_menu_action)
	menu(row,"Edit",["Undo","Redo","Select all","Clear selection","Clear annotations"],edit_menu_action)
	menu(row,"View",["Reset camera","Top-down camera","Toggle grid","Show / hide objects","Show / hide properties","Settings…"],view_menu_action)
	var tools_menu = menu(row,"Tools",["Select","Ruler","Draw","Snap to grid"],tools_menu_action)
	var tools_popup = tools_menu.get_popup()
	for i in range(4):
		tools_popup.set_item_as_checkable(i,true)
	tools_popup.about_to_popup.connect(func():
		for i in range(3):
			tools_popup.set_item_checked(i,game.current_tool == ["select","ruler","draw"][i])
		tools_popup.set_item_checked(3,game.grid_snap))
	menu(row,"Session",["Host / join","Disconnect"],session_menu_action)
	fill(row)
	chat_button = button("Chat",toggle_chat,row)
	connection = label("Offline",14,true)
	row.add_child(connection)

func fold_section(parent: Node, name: String, initially_open: bool) -> VBoxContainer:
	var content = VBoxContainer.new()
	var header = Button.new()
	header.toggle_mode = true
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.button_pressed = initially_open
	header.text = ("−  " if initially_open else "+  ") + name
	parent.add_child(header)
	parent.add_child(content)
	content.visible = initially_open
	section_headers[name] = header
	library_sections[name] = content
	header.toggled.connect(func(on):
		content.visible = on
		header.text = ("−  " if on else "+  ") + name)
	return content

func build_library() -> void:
	library_panel = panel_at(0,0,0,1,10,68,212,-49)
	var v = VBoxContainer.new()
	library_panel.add_child(v)
	v.add_child(label("Objects",18))
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var entries = VBoxContainer.new()
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(entries)
	for category in [
		["Cards",["deck","card"]],
		["Dice",["d4","d6","d8","d10","d12","d20","d100"]],
		["Pieces",["token","pawn","miniature","counter"]],
		["Containers",["bag"]],
		["Other",["board","button"]]]:
		var section = fold_section(entries,category[0],category[0] in ["Cards","Dice"])
		var grid = GridContainer.new()
		grid.columns = 2 if category[0] == "Dice" else 1
		section.add_child(grid)
		for kind in category[1]:
			var b = SpawnButton.new()
			b.kind = kind
			b.text = game.title_for(kind)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size.y = 31
			b.pressed.connect(game.spawn_from_ui.bind(kind))
			grid.add_child(b)
	var imports = fold_section(entries,"Import",false)
	button("Card image…",func():open_file("card"),imports)
	button("Board image…",func():open_file("board"),imports)
	button("3D model (.glb)…",func():open_file("custom_model"),imports)
	item_count = label("0 objects",13,true)
	v.add_child(item_count)

func build_inspector() -> void:
	selection_panel = panel_at(1,0,1,1,-250,68,-10,-49)
	var v = VBoxContainer.new()
	selection_panel.add_child(v)
	v.add_child(label("Selection",18))
	selected_summary = label("No selection",14,true)
	selected_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(selected_summary)
	item_details = label("",13,true)
	item_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(item_details)
	inspector_scroll = ScrollContainer.new()
	inspector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(inspector_scroll)
	inspector = VBoxContainer.new()
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(inspector)
	actions_menu = MenuButton.new()
	actions_menu.text = "Actions"
	actions_menu.get_popup().id_pressed.connect(selection_action)
	inspector.add_child(actions_menu)
	var props = fold_section(inspector,"Properties",false)
	property_content = props
	props.add_child(label("Name",13,true))
	title_edit = LineEdit.new()
	props.add_child(title_edit)
	props.add_child(label("Color",13,true))
	color_edit = ColorPickerButton.new()
	color_edit.custom_minimum_size.y = 28
	props.add_child(color_edit)
	props.add_child(label("Mass (kg)",13,true))
	mass_edit = SpinBox.new()
	mass_edit.min_value = 0.05
	mass_edit.max_value = 10.0
	mass_edit.step = 0.05
	props.add_child(mass_edit)
	rule_panel = VBoxContainer.new()
	props.add_child(rule_panel)
	rule_panel.add_child(label("Button label",13,true))
	rule_label = LineEdit.new()
	rule_panel.add_child(rule_label)
	rule_panel.add_child(label("Rule commands",13,true))
	rule_text = TextEdit.new()
	rule_text.custom_minimum_size.y = 105
	rule_panel.add_child(rule_text)
	apply_button = button("Apply properties",apply_properties,props)
	inspector.visible = false
	v.add_child(label("Right-click an item for actions.",12,true))

func available_actions() -> Array:
	var ids = game.selection
	var kinds = []
	var grouped = false
	var in_hand = false
	for id in ids:
		if game.pieces.has(id):
			var p = game.pieces[id]
			kinds.append(p.kind)
			grouped = grouped or p.group_id > 0
			in_hand = in_hand or p.hand_seat >= 0
	if kinds.is_empty():
		return []
	# Put the actions specific to an object at the top, then general editing.
	var entries = []
	if "deck" in kinds:
		entries.append_array([["Draw to hand","draw_hand"],["Draw to table","draw"],["Draw five to hand","draw_hand_five"],
			["Shuffle deck","shuffle"],["Deal one each","deal"],["Deal five each","deal_five"]])
	if "bag" in kinds:
		entries.append(["Take out of bag","take"])
		if ids.size() > 1:
			entries.append(["Put selected items in bag","store"])
	for kind in kinds:
		if kind.begins_with("d") and kind.substr(1).is_valid_int():
			entries.append(["Roll dice","roll"])
			break
	if "counter" in kinds:
		entries.append_array([["Increase counter","increment"],["Decrease counter","decrement"]])
	if "button" in kinds:
		entries.append(["Run rule","run"])
	if "card" in kinds or in_hand:
		entries.append(["Reveal","reveal"])
	entries.append(["Move to hand","hand"])
	if ids.size() > 1:
		entries.append_array([["Stack","stack"],["Group","group"]])
	if grouped:
		entries.append(["Ungroup","ungroup"])
	entries.append_array([["Rotate −45°","left"],["Rotate +45°","right"],["Flip","flip"],
		["Lock / unlock","lock"],["Duplicate","duplicate"],["Delete","delete"]])
	return entries

func update_action_menu() -> void:
	var entries = available_actions()
	var signature = str(entries)
	if signature == action_signature:
		return
	action_signature = signature
	var popup = actions_menu.get_popup()
	popup.clear()
	action_ids.clear()
	for entry in entries:
		popup.add_item(entry[0])
		action_ids.append(entry[1])

func selection_action(id: int) -> void:
	if id >= 0 and id < action_ids.size():
		dispatch_action(action_ids[id])

func dispatch_action(action: String) -> void:
	match action:
		"top": game.camera.topdown()
		"reset": game.camera.reset_view()
		"left": game.send_action("rotate",{"degrees":-45})
		"right": game.send_action("rotate",{"degrees":45})
		"decrement": game.send_action("increment",{"amount":-1})
		"deal_five": game.send_action("deal",{"count":5})
		"draw_hand_five": game.send_action("draw_hand",{"count":5})
		_: game.send_action(action)

func apply_properties() -> void:
	game.send_action("property",{"title":title_edit.text,"color":color_edit.color.to_html(),"mass":mass_edit.value,"label":rule_label.text,"script":rule_text.text})
	last_selection = ""
	update_selection()

func update_selection() -> void:
	if item_count == null:
		return
	item_count.text = "%d / %d objects" % [game.pieces.size(),300]
	var ids = game.selection
	inspector.visible = not ids.is_empty()
	if ids.is_empty():
		selected_summary.text = "No selection"
		item_details.text = ""
		last_selection = ""
		return
	var first = game.pieces.get(ids[0])
	if first == null:
		return
	selected_summary.text = first.title if ids.size() == 1 else "%d objects selected" % ids.size()
	var details = first.kind.capitalize()
	if first.locked:
		details += " · Locked"
	if first.group_id > 0:
		details += " · Group "+str(first.group_id)
	if first.hand_seat >= 0:
		details += " · Seat "+str(first.hand_seat+1)
	if first.kind == "counter":
		details += " · "+str(first.data.get("value",1))
	if first.kind in ["deck","bag"]:
		details += " · "+str(first.data.get("count",0))+" items"
	item_details.text = details
	var host_edit = game.network.authority()
	title_edit.editable = host_edit
	color_edit.disabled = not host_edit
	mass_edit.editable = host_edit
	apply_button.disabled = not host_edit
	update_action_menu()
	var signature = str(ids)
	if signature != last_selection:
		last_selection = signature
		title_edit.text = first.title
		color_edit.color = first.tint
		mass_edit.value = first.mass
		rule_panel.visible = first.kind == "button"
		rule_label.text = str(first.data.get("label",""))
		rule_text.text = str(first.data.get("script",""))

func build_status() -> void:
	var p = panel_at(0,1,1,1,0,-39,0,0)
	var row = HBoxContainer.new()
	p.add_child(row)
	status = label("Ready",14)
	status.custom_minimum_size.x = 230
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(status)
	row.add_child(label("LMB: move   Shift+click: select   MMB: orbit   Shift+MMB: pan   Scroll: zoom   Q/E: rotate",12,true))

func set_status(text: String) -> void:
	if status != null:
		status.text = text
		status.tooltip_text = text

func build_chat() -> void:
	chat_panel = panel_at(0,1,0,1,224,-303,594,-49)
	var v = VBoxContainer.new()
	chat_panel.add_child(v)
	var row = HBoxContainer.new()
	v.add_child(row)
	row.add_child(label("Chat",17))
	fill(row)
	button("Close",toggle_chat,row)
	chat_log = RichTextLabel.new()
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.scroll_following = true
	chat_log.selection_enabled = true
	v.add_child(chat_log)
	chat_entry = LineEdit.new()
	chat_entry.placeholder_text = "Message"
	chat_entry.max_length = 400
	chat_entry.text_submitted.connect(func(value):
		game.network.post_chat(value)
		chat_entry.clear())
	v.add_child(chat_entry)
	chat_panel.hide()

func append_chat(who: String, text: String) -> void:
	if chat_log == null:
		return
	chat_log.add_text(who+": "+text+"\n")
	chat_counter += 1
	if not chat_panel.visible:
		chat_button.text = "Chat ("+str(chat_counter)+")"

func toggle_chat() -> void:
	chat_panel.visible = not chat_panel.visible
	if chat_panel.visible:
		chat_counter = 0
		chat_button.text = "Chat"
		chat_entry.grab_focus()

func show_context(pos: Vector2) -> void:
	context_popup.clear()
	context_actions.clear()
	if game.selection.is_empty():
		context_actions = ["top","reset","clear_annotations"]
		for title in ["Top-down view","Reset camera","Clear annotations"]:
			context_popup.add_item(title)
	else:
		for entry in available_actions():
			context_popup.add_item(entry[0])
			context_actions.append(entry[1])
	context_popup.position = Vector2i(pos)
	context_popup.popup()

func context_selected(id: int) -> void:
	if id >= 0 and id < context_actions.size():
		dispatch_action(context_actions[id])

func build_dialogs() -> void:
	file_dialog = FileDialog.new()
	file_dialog.title = "Open file"
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.min_size = Vector2i(640,420)
	file_dialog.file_selected.connect(file_selected)
	root.add_child(file_dialog)
	settings_dialog = AcceptDialog.new()
	settings_dialog.title = "Settings"
	settings_dialog.ok_button_text = "Close"
	settings_dialog.visibility_changed.connect(settings_visibility_changed)
	root.add_child(settings_dialog)
	session_dialog = AcceptDialog.new()
	session_dialog.title = "Session"
	session_dialog.ok_button_text = "Close"
	root.add_child(session_dialog)
	build_session_dialog()
	build_settings_dialog()
	build_main_menu()

func dialog_open() -> bool:
	return file_dialog.visible or session_dialog.visible or settings_dialog.visible or context_popup.visible or welcome.visible

func file_menu_action(id: int) -> void:
	match id:
		0:
			if game.network.authority():
				game.checkpoint()
				game.clear_table()
		1: open_file("open")
		2: open_file("save")
		3: game.save_game("user://table.ppbox")
		4: game.load_game("user://autosave.ppbox")
		6: open_main_menu()
		7: get_tree().quit()

func edit_menu_action(id: int) -> void:
	match id:
		0: game.undo_action()
		1: game.redo_action()
		2: game.select_only(game.pieces.keys())
		3: game.select_only([])
		4: game.send_action("clear_annotations")

func view_menu_action(id: int) -> void:
	match id:
		0: game.camera.reset_view()
		1: game.camera.topdown()
		2: game.room.grid_node.visible = not game.room.grid_node.visible
		3: library_panel.visible = not library_panel.visible
		4: selection_panel.visible = not selection_panel.visible
		5: open_settings()

func tools_menu_action(id: int) -> void:
	match id:
		0: game.set_tool("select")
		1: game.set_tool("ruler")
		2: game.set_tool("draw")
		3:
			game.grid_snap = not game.grid_snap
			game.room.grid_node.visible = game.grid_snap
			game.notice("Grid snapping " + ("on" if game.grid_snap else "off"))

func session_menu_action(id: int) -> void:
	match id:
		0: open_session()
		1: game.network.disconnect_session()

func open_file(action: String) -> void:
	if not game.network.authority():
		game.notice("Only the host can open, save, or import files.")
		return
	file_action = action
	file_dialog.clear_filters()
	if action == "save":
		file_dialog.title = "Save table package"
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.add_filter("*.ppbox","Poopbox table package")
		file_dialog.current_file = "table.ppbox"
	elif action == "open":
		file_dialog.title = "Open table package"
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.add_filter("*.ppbox","Poopbox table package")
	elif action == "custom_model":
		file_dialog.title = "Import a GLB model"
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.add_filter("*.glb","GLB model")
	else:
		file_dialog.title = "Import image"
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.add_filter("*.png,*.jpg,*.jpeg,*.webp","Image")
	file_dialog.popup_centered_ratio(0.7)

func file_selected(path: String) -> void:
	match file_action:
		"save":
			if not path.to_lower().ends_with(".ppbox"): path += ".ppbox"
			game.save_game(path)
		"open": game.load_game(path)
		_: game.import_asset(path,file_action)

func dialog_content(dialog: AcceptDialog) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.custom_minimum_size = Vector2(420,420)
	dialog.add_child(v)
	return v

func build_session_dialog() -> void:
	var v = dialog_content(session_dialog)
	v.add_child(label("Host or join",18))
	v.add_child(label("Player name"))
	name_edit = LineEdit.new()
	name_edit.text = game.network.display_name
	name_edit.max_length = 24
	v.add_child(name_edit)
	var row = HBoxContainer.new()
	v.add_child(row)
	address_edit = LineEdit.new()
	address_edit.placeholder_text = "Host address"
	address_edit.text = "127.0.0.1"
	address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(address_edit)
	port_edit = SpinBox.new()
	port_edit.min_value = 1024
	port_edit.max_value = 65535
	port_edit.value = 8910
	row.add_child(port_edit)
	spectator_check = CheckBox.new()
	spectator_check.text = "Join as spectator"
	v.add_child(spectator_check)
	var buttons = HBoxContainer.new()
	v.add_child(buttons)
	button("Host",host_session,buttons)
	button("Join",join_session,buttons)
	button("Reconnect",reconnect_session,buttons)
	button("Disconnect",func():game.network.disconnect_session(),buttons)
	v.add_child(HSeparator.new())
	var discover_row = HBoxContainer.new()
	v.add_child(discover_row)
	discover_row.add_child(label("LAN lobbies",17))
	fill(discover_row)
	button("Refresh",scan_lobbies,discover_row)
	lobby_list = ItemList.new()
	lobby_list.custom_minimum_size.y = 85
	lobby_list.item_selected.connect(func(index):
		var meta = lobby_list.get_item_metadata(index)
		address_edit.text = meta["address"]
		port_edit.value = meta["port"])
	v.add_child(lobby_list)
	v.add_child(label("Players",17))
	roster_list = ItemList.new()
	roster_list.custom_minimum_size.y = 90
	v.add_child(roster_list)
	edit_check = CheckBox.new()
	edit_check.text = "Allow guests to edit table"
	edit_check.button_pressed = true
	edit_check.toggled.connect(func(value):game.network.set_guest_edits(value))
	v.add_child(edit_check)
	var moderation = HBoxContainer.new()
	v.add_child(moderation)
	button("Kick selected",kick_selected,moderation)
	button("Free reserved seats",func():game.network.clear_reservations(),moderation)

func open_session() -> void:
	update_session()
	game.network.scan_lan()
	refresh_lobbies()
	session_dialog.popup_centered(Vector2i(530,600))

func refresh_lobbies() -> void:
	if lobby_list == null:
		return
	lobby_list.clear()
	for key in game.network.discovered:
		var row = game.network.discovered[key]
		lobby_list.add_item("%s — %s (%d/10)" % [row["name"],key,row["players"]])
		lobby_list.set_item_metadata(lobby_list.item_count-1,row)

func update_session() -> void:
	if connection == null or roster_list == null:
		return
	var net = game.network
	var seat = net.local_seat()
	connection.text = net.mode.capitalize() + (" · Seat "+str(seat+1) if seat >= 0 and net.mode != "offline" else (" · Spectator" if seat < 0 else ""))
	roster_list.clear()
	for id in net.roster:
		var player = net.roster[id]
		var pos = int(player.get("seat",-1))
		roster_list.add_item(str(player["name"])+" — "+("Seat "+str(pos+1) if pos>=0 else "Spectator"))
		roster_list.set_item_metadata(roster_list.item_count-1,id)
	edit_check.set_pressed_no_signal(net.guest_edits)
	edit_check.disabled = net.mode != "host"

func build_settings_dialog() -> void:
	var v = dialog_content(settings_dialog)
	v.add_child(label("Graphics and audio",18))
	var aa = OptionButton.new()
	graphics_select = aa
	aa.add_item("Anti-aliasing: Off",0)
	aa.add_item("Anti-aliasing: 2× MSAA",1)
	aa.add_item("Anti-aliasing: 4× MSAA",2)
	aa.add_item("Anti-aliasing: 8× MSAA",3)
	aa.select(int(game.get_viewport().msaa_3d))
	aa.item_selected.connect(func(index):
		game.get_viewport().msaa_3d = index
		game.save_settings())
	v.add_child(aa)
	v.add_child(label("Sound volume"))
	var slider = HSlider.new()
	volume_slider = slider
	slider.min_value = -60
	slider.max_value = 0
	slider.value = -10
	slider.value_changed.connect(func(value):
		game.sound.volume_db = value
		game.save_settings())
	v.add_child(slider)
	var auto = CheckBox.new()
	autosave_check = auto
	auto.text = "Autosave every 90 seconds"
	auto.button_pressed = true
	auto.toggled.connect(func(on):
		game.autosave_enabled = on
		game.save_settings())
	v.add_child(auto)
	v.add_child(HSeparator.new())
	v.add_child(label("Keyboard shortcuts",18))
	v.add_child(label("Enter one letter or DELETE to change a shortcut.",13,true))
	for key in game.keys:
		var row = HBoxContainer.new()
		v.add_child(row)
		var heading = label(str(key).replace("_"," ").capitalize())
		heading.custom_minimum_size.x = 200
		row.add_child(heading)
		var field = LineEdit.new()
		field.text = OS.get_keycode_string(int(game.keys[key])).to_upper()
		field.max_length = 8
		field.custom_minimum_size.x = 90
		field.text_submitted.connect(rebind_key.bind(key,field))
		row.add_child(field)
		current_bind_fields[key] = field
	button("Save keyboard shortcuts",save_shortcuts,v)

func rebind_key(value: String, key: String, field: LineEdit) -> void:
	var cleaned = value.strip_edges().to_upper()
	var code = KEY_NONE
	if cleaned == "DELETE":
		code = KEY_DELETE
	elif cleaned.length() == 1 and cleaned.unicode_at(0)>=65 and cleaned.unicode_at(0)<=90:
		code = cleaned.unicode_at(0)
	if code == KEY_NONE:
		game.notice("Use A–Z or DELETE.")
		return
	for other in game.keys:
		if other != key and int(game.keys[other]) == code:
			game.notice("That shortcut is already in use.")
			return
	game.keys[key] = code
	field.text = cleaned
	game.save_settings()
	game.notice("Shortcut saved")

func _process(delta: float) -> void:
	if session_dialog != null and session_dialog.visible:
		lobby_timer += delta
		if lobby_timer > 1.5:
			lobby_timer = 0
			refresh_lobbies()

func host_session() -> void:
	game.network.start_host(name_edit.text,int(port_edit.value))
	session_dialog.hide()

func join_session() -> void:
	game.network.join_host(address_edit.text,int(port_edit.value),name_edit.text,spectator_check.button_pressed)
	session_dialog.hide()

func reconnect_session() -> void:
	game.network.join_host(game.network.last_host,game.network.last_port,name_edit.text,spectator_check.button_pressed)
	session_dialog.hide()

func scan_lobbies() -> void:
	game.network.scan_lan()
	refresh_lobbies()

func kick_selected() -> void:
	var selected = roster_list.get_selected_items()
	if not selected.is_empty():
		game.network.kick(int(roster_list.get_item_metadata(selected[0])))

func save_shortcuts() -> void:
	for key in current_bind_fields:
		rebind_key(current_bind_fields[key].text,key,current_bind_fields[key])

func open_settings() -> void:
	graphics_select.select(int(game.get_viewport().msaa_3d))
	volume_slider.set_value_no_signal(game.sound.volume_db)
	autosave_check.set_pressed_no_signal(game.autosave_enabled)
	for key in current_bind_fields:
		current_bind_fields[key].text = OS.get_keycode_string(int(game.keys[key])).to_upper()
	settings_dialog.popup_centered(Vector2i(465,560))

func art_button(texture: Texture2D, caption: String, callback: Callable, parent: Node) -> TextureButton:
	var b = TextureButton.new()
	b.texture_normal = texture
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(158,158)
	b.tooltip_text = caption
	b.pressed.connect(callback)
	b.mouse_entered.connect(func(): b.modulate = Color(1.13,1.13,1.13))
	b.mouse_exited.connect(func(): b.modulate = Color.WHITE)
	parent.add_child(b)
	return b

func build_main_menu() -> void:
	welcome = AcceptDialog.new()
	welcome.title = "Tabletop Poopbox"
	welcome.ok_button_text = "Continue"
	root.add_child(welcome)
	welcome.get_ok_button().hide()
	var v = VBoxContainer.new()
	v.custom_minimum_size = Vector2(360,270)
	welcome.add_child(v)
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	start_art = art_button(BEGIN_ART,"Begin",begin_game,row)
	settings_art = art_button(SETTINGS_ART,"Settings",menu_settings,row)
	button("Open saved table…",menu_load,v)
	button("Host / join session…",menu_session,v)
	button("Quit",func():get_tree().quit(),v)

func begin_game() -> void:
	welcome.hide()

func open_main_menu() -> void:
	welcome.popup_centered(Vector2i(400,330))

func menu_new() -> void:
	welcome.hide()
	if game.network.authority():
		game.checkpoint()
		game.clear_table()

func menu_load() -> void:
	welcome.hide()
	open_file("open")

func menu_session() -> void:
	welcome.hide()
	open_session()

func menu_settings() -> void:
	return_to_main_after_settings = true
	welcome.hide()
	open_settings()

func settings_visibility_changed() -> void:
	if not settings_dialog.visible and return_to_main_after_settings:
		return_to_main_after_settings = false
		open_main_menu.call_deferred()
