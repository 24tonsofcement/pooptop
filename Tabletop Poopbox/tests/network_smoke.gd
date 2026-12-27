extends SceneTree
# Loopback ENet integration test. Runs two independent game instances in one process.
# Requires localhost UDP binding and connection rights.
var failures: Array[String] = []
var checks = 0

func check(condition: bool, description: String) -> void:
	checks += 1
	print(("PASS: " if condition else "FAIL: ")+description)
	if not condition:
		failures.append(description)

func _initialize() -> void:
	call_deferred("run")

func wait_until(predicate: Callable, seconds: float = 4.0) -> bool:
	var deadline = Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<deadline:
		if predicate.call():
			return true
		await create_timer(0.06).timeout
	return false

func create_game(name: String):
	var game = load("res://main.tscn").instantiate()
	game.name = name
	game.show_main_menu_on_ready = false
	set_multiplayer(MultiplayerAPI.create_default_interface(),NodePath("/root/"+name))
	root.add_child(game)
	return game

func run() -> void:
	var host = create_game("HostGame")
	var guest = create_game("GuestGame")
	await process_frame
	await process_frame
	host.ui.welcome.hide()
	guest.ui.welcome.hide()
	host.clear_table()
	guest.clear_table()
	var deck = host.spawn_kind("deck",Vector3(-1,2,-1))
	var bag = host.spawn_kind("bag",Vector3(1,2,1))
	var counter = host.spawn_kind("counter",Vector3(0,2,0))
	var deck_id = deck.item_id
	var bag_id = bag.item_id
	var counter_id = counter.item_id
	var port = 18910
	var args = OS.get_cmdline_user_args()
	if not args.is_empty() and args[0].is_valid_int():
		port = int(args[0])
	host.network.start_host("Host",port)
	if host.network.mode != "host":
		print("SKIP: UDP host binding unavailable in this environment")
		quit(2)
		return
	check(host.network.mode=="host","ENet server starts")
	guest.network.token = "0123456789abcdef0123456789abcdef"
	guest.network.join_host("127.0.0.1",port,"Guest",false)
	var joined = await wait_until(func():return guest.network.mode=="client" and guest.network.local_seat()>=1 and guest.pieces.has(deck_id),5.0)
	check(joined,"Client receives registered seat and table snapshot")
	if not joined:
		print("Networking could not complete a loopback connection.")
		quit(1)
		return

	var seat = guest.network.local_seat()
	guest.select_only([deck_id])
	guest.send_action("draw_hand")
	var received = await wait_until(func():
		for p in guest.pieces.values():
			if p.kind=="card" and p.hand_seat==seat and p.data.has("rank"):
				return true
		return false)
	check(received,"Guest draw to hand reaches host and returns private card")
	check(host.pieces[deck_id].data["cards"].size()==51,"Host deck decreases by one")
	var card_id = -1
	for p in host.pieces.values():
		if p.kind=="card":
			card_id = p.item_id
			check(p.hand_seat==seat,"Host assigns card to guest seat")
	if card_id < 0:
		quit(1)
		return
	for p in host.snapshot_for(0)["objects"]:
		if p["id"]==card_id:
			check(not p["data"].has("rank"),"Other-seat snapshot conceals private guest card")

	guest.select_only([bag_id,counter_id])
	guest.send_action("store")
	check(await wait_until(func():return not guest.pieces.has(counter_id) and guest.pieces[bag_id].data.get("count",0)==1),"Guest stores item in host bag")
	check(host.pieces[bag_id].data["contents"].size()==1,"Host owns bag contents")
	guest.select_only([bag_id])
	guest.send_action("take")
	check(await wait_until(func():return guest.pieces.has(counter_id) and guest.pieces[bag_id].data.get("count",-1)==0),"Guest retrieves item from synchronized bag")

	host.network.set_guest_edits(false)
	check(await wait_until(func():return not guest.network.guest_edits),"Host permission reaches guest")
	guest.select_only([counter_id])
	guest.send_action("increment")
	await create_timer(0.35).timeout
	check(host.pieces[counter_id].data["value"]==1,"Read-only guest cannot modify counter")
	host.network.set_guest_edits(true)

	guest.network.post_chat("hello from guest")
	check(await wait_until(func():return host.ui.chat_log.get_parsed_text().contains("hello from guest")),"Guest chat reaches host")
	guest.network.disconnect_session()
	check(await wait_until(func():return host.network.roster.size()==1),"Host sees disconnect")
	guest.network.join_host("127.0.0.1",port,"Guest",false)
	check(await wait_until(func():return guest.network.mode=="client" and guest.network.local_seat()==seat and guest.pieces.has(card_id),5.0),"Reconnect restores reserved seat and hand")

	guest.network.disconnect_session()
	host.network.disconnect_session()
	print("RESULT: %d / %d NETWORK checks passed" % [checks-failures.size(),checks])
	if not failures.is_empty():
		print("FAILED: ",failures)
	host.sound.stop()
	guest.sound.stop()
	await create_timer(0.25).timeout
	host.queue_free()
	guest.queue_free()
	await process_frame
	await process_frame
	quit(1 if not failures.is_empty() else 0)
