extends Node
# Host-authoritative sessions. The host owns the physics simulation and full game state.
const DEFAULT_PORT = 8910
const DISCOVERY_PORT = 8911
const MAX_PLAYERS = 10
var game
var mode: String = "offline"
var roster: Dictionary = {}
var reservations: Dictionary = {}
var guest_edits = true
var host_port = DEFAULT_PORT
var last_host = "127.0.0.1"
var last_port = DEFAULT_PORT
var display_name = "Player"
var spectator = false
var token = ""
var last_send = 0.0
var announce_timer = 0.0
var discovery_rx: PacketPeerUDP
var discovery_tx: PacketPeerUDP
var discovered: Dictionary = {}
var asset_revision = -1
var last_commands: Dictionary = {}
var local_backup: Dictionary = {}

func _ready() -> void:
	multiplayer.peer_connected.connect(peer_connected)
	multiplayer.peer_disconnected.connect(peer_disconnected)
	multiplayer.connected_to_server.connect(connected)
	multiplayer.connection_failed.connect(connection_failed)
	multiplayer.server_disconnected.connect(server_disconnected)
	token = load_token()
	offline_roster()

func load_token() -> String:
	var p = "user://player-token.txt"
	if FileAccess.file_exists(p):
		var existing = FileAccess.get_file_as_string(p).strip_edges()
		if existing.length() == 32:
			return existing
	var random = Crypto.new().generate_random_bytes(16).hex_encode()
	var f = FileAccess.open(p,FileAccess.WRITE)
	if f != null:
		f.store_string(random)
	return random

func offline_roster() -> void:
	roster = {1:{"name":display_name,"seat":0,"spectator":false}}

func local_id() -> int:
	return multiplayer.get_unique_id() if mode != "offline" else 1

func local_seat() -> int:
	return int(roster.get(local_id(),{}).get("seat",-1))

func authority() -> bool:
	return mode != "client" and mode != "connecting"

func start_host(player_name: String, port: int) -> void:
	disconnect_session()
	display_name = clean_name(player_name)
	host_port = clampi(port,1024,65535)
	var peer = ENetMultiplayerPeer.new()
	var result = peer.create_server(host_port,MAX_PLAYERS-1)
	if result != OK:
		game.notice("Could not host: " + error_string(result))
		return
	multiplayer.multiplayer_peer = peer
	mode = "host"
	guest_edits = true
	roster = {1:{"name":display_name,"seat":0,"spectator":false}}
	reservations.clear()
	discovery_tx = PacketPeerUDP.new()
	discovery_tx.set_broadcast_enabled(true)
	discovery_tx.set_dest_address("255.255.255.255",DISCOVERY_PORT)
	game.notice("Hosting on UDP port " + str(host_port))
	game.network_changed()

func join_host(address: String, port: int, player_name: String, watch: bool = false) -> void:
	disconnect_session()
	last_host = address.strip_edges().substr(0,128)
	last_port = clampi(port,1024,65535)
	display_name = clean_name(player_name)
	spectator = watch
	local_backup = game.full_snapshot()
	var peer = ENetMultiplayerPeer.new()
	var result = peer.create_client(last_host,last_port)
	if result != OK:
		local_backup.clear()
		game.notice("Could not connect: " + error_string(result))
		return
	multiplayer.multiplayer_peer = peer
	mode = "connecting"
	game.notice("Connecting to " + last_host + "…")
	game.network_changed()

func disconnect_session() -> void:
	var restore_local = mode in ["client","connecting"] and not local_backup.is_empty()
	if mode != "offline":
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		if game != null:
			game.release_all_holds()
	mode = "offline"
	if restore_local and game != null:
		game.clear_table()
		game.apply_snapshot(local_backup)
	local_backup.clear()
	discovery_tx = null
	offline_roster()
	last_commands.clear()
	if game != null:
		game.network_changed()

func clean_name(value: String) -> String:
	var cleaned = value.strip_edges().replace("\n"," ").substr(0,24)
	return cleaned if not cleaned.is_empty() else "Player"

func connected() -> void:
	mode = "client"
	register_player.rpc_id(1,display_name,token,spectator)
	game.notice("Connected; receiving table…")
	game.network_changed()

func connection_failed() -> void:
	disconnect_session()
	game.notice("Connection failed. Check the address and UDP port.")

func server_disconnected() -> void:
	disconnect_session()
	game.notice("Host disconnected. Use Reconnect to rejoin.")

func peer_connected(id: int) -> void:
	if mode == "host":
		game.notice("Peer " + str(id) + " connected.")

func peer_disconnected(id: int) -> void:
	if mode == "host":
		roster.erase(id)
		last_commands.erase(id)
		game.release_peer(id)
		receive_roster.rpc(roster,guest_edits)
		game.network_changed()

func free_seat() -> int:
	var taken = [0]
	for row in roster.values():
		var seat = int(row.get("seat",-1))
		if seat >= 0:
			taken.append(seat)
	for seat in reservations.values():
		if seat >= 0:
			taken.append(seat)
	for i in range(1,MAX_PLAYERS):
		if not i in taken:
			return i
	return -1

@rpc("any_peer","call_remote","reliable")
func register_player(player_name: String, reconnect_token: String, watch: bool) -> void:
	if mode != "host":
		return
	var sender = multiplayer.get_remote_sender_id()
	if roster.has(sender):
		return
	var valid_token = reconnect_token.left(32)
	var seat = -1
	if not watch:
		seat = int(reservations.get(valid_token,-1))
		for p in roster.values():
			if int(p.get("seat",-1)) == seat:
				seat = -1
		if seat < 0:
			seat = free_seat()
		if seat >= 0 and valid_token.length() == 32:
			reservations[valid_token] = seat
	roster[sender] = {"name":clean_name(player_name),"seat":seat,"spectator":seat < 0}
	receive_assets.rpc_id(sender,game.asset_bank)
	receive_roster.rpc(roster,guest_edits)
	receive_snapshot.rpc_id(sender,game.snapshot_for(seat))
	game.network_changed()
	send_chat_as_host("System",roster[sender]["name"] + " joined.")

@rpc("authority","call_remote","reliable")
func receive_roster(new_roster: Dictionary, permission: bool) -> void:
	roster = new_roster
	guest_edits = permission
	game.network_changed()

@rpc("authority","call_remote","reliable")
func receive_assets(new_assets: Dictionary) -> void:
	if mode == "client":
		game.set_assets(new_assets)

@rpc("authority","call_remote","reliable")
func receive_snapshot(snapshot: Dictionary) -> void:
	if mode == "client":
		game.apply_snapshot(snapshot,true)

func send_action(action: String, payload: Dictionary) -> void:
	if authority():
		game.execute_action(action,payload,1,local_seat())
	elif mode == "client" and local_seat() >= 0 and guest_edits:
		request_action.rpc_id(1,action,payload)
	else:
		game.notice("You are in view-only mode.")

@rpc("any_peer","call_remote","reliable")
func request_action(action: String, payload: Dictionary) -> void:
	if mode != "host" or not guest_edits:
		return
	var sender = multiplayer.get_remote_sender_id()
	if not roster.has(sender) or int(roster[sender]["seat"]) < 0:
		return
	# Restrict guest operations and excessive request rates.
	if not action in ["spawn","grab","drag","release","rotate","flip","roll","shuffle","draw","draw_hand","deal","hand","reveal","increment","stack","store","take","group","ungroup","delete","lock","measure","annotate","run","duplicate"]:
		return
	var now = Time.get_ticks_msec()
	if action == "drag" and now-int(last_commands.get(sender,0)) < 30:
		return
	last_commands[sender] = now
	if payload.size() > 12:
		return
	game.execute_action(action,payload,sender,int(roster[sender]["seat"]))

func post_chat(message: String) -> void:
	var msg = message.strip_edges().substr(0,400)
	if msg.is_empty():
		return
	if authority():
		send_chat_as_host(display_name,msg)
	elif mode == "client":
		request_chat.rpc_id(1,msg)

@rpc("any_peer","call_remote","reliable")
func request_chat(message: String) -> void:
	var sender = multiplayer.get_remote_sender_id()
	if mode == "host" and roster.has(sender):
		send_chat_as_host(str(roster[sender]["name"]),message.strip_edges().substr(0,400))

func send_chat_as_host(who: String, message: String) -> void:
	game.add_chat(who,message)
	if mode == "host":
		receive_chat.rpc(who,message)

@rpc("authority","call_remote","reliable")
func receive_chat(who: String, message: String) -> void:
	game.add_chat(who,message)

func set_guest_edits(allowed: bool) -> void:
	if mode == "host":
		guest_edits = allowed
		if not allowed:
			game.release_all_holds()
		receive_roster.rpc(roster,guest_edits)
		game.network_changed()

func kick(id: int) -> void:
	if mode == "host" and id != 1 and roster.has(id):
		multiplayer.multiplayer_peer.disconnect_peer(id)

func clear_reservations() -> void:
	if mode == "host":
		reservations.clear()

func scan_lan() -> void:
	if discovery_rx == null:
		discovery_rx = PacketPeerUDP.new()
		if discovery_rx.bind(DISCOVERY_PORT,"*") != OK:
			discovery_rx = null
			game.notice("LAN discovery port is busy. Enter a host address directly.")
			return
	update_discovery()

func update_discovery() -> void:
	if discovery_rx == null:
		return
	while discovery_rx.get_available_packet_count() > 0:
		var packet = discovery_rx.get_packet()
		if packet.size() > 2048:
			continue
		var row = JSON.parse_string(packet.get_string_from_utf8())
		if row is Dictionary and row.get("game","") == "poopbox-v1":
			var address = discovery_rx.get_packet_ip()
			var port = clampi(int(row.get("port",DEFAULT_PORT)),1024,65535)
			discovered[address+":"+str(port)] = {"address":address,"port":port,"name":str(row.get("name","Host")).left(24),"players":int(row.get("players",1)),"seen":Time.get_ticks_msec()}
	for key in discovered.keys():
		if Time.get_ticks_msec()-int(discovered[key]["seen"]) > 6000:
			discovered.erase(key)

func _process(delta: float) -> void:
	update_discovery()
	if mode != "host" or game == null:
		return
	last_send += delta
	announce_timer += delta
	if announce_timer > 1.4 and discovery_tx != null:
		announce_timer = 0
		var packet = {"game":"poopbox-v1","name":display_name,"port":host_port,"players":roster.size()}
		discovery_tx.put_packet(JSON.stringify(packet).to_utf8_buffer())
	if last_send >= 0.10:
		last_send = 0
		if asset_revision != game.asset_revision:
			asset_revision = game.asset_revision
			receive_assets.rpc(game.asset_bank)
		for id in roster.keys():
			if int(id) != 1:
				receive_snapshot.rpc_id(int(id),game.snapshot_for(int(roster[id]["seat"])))
