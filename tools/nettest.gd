extends Node
## Two-process online test (run one with --nettest=host, one with --nettest=join).
## Checks: the guest joins, gets the host's world, both see each other's digging,
## the avatars appear and chat travels. Prints NETTEST HOST OK / NETTEST GUEST OK.

const PORT := 24691
const HOST_CELL := Vector3i(3, 6, 4)
const GUEST_CELL := Vector3i(11, 7, 9)

var main: Node
var role := ""
var _chat_seen := false


func _ready() -> void:
	SaveManager.save_dir = "user://nettest_saves"
	Net.chat_received.connect(func(_n: String, t: String, _c: Color) -> void:
		if t == "hola desde " + ("join" if role == "host" else "host"):
			_chat_seen = true)
	await get_tree().process_frame
	if role == "host":
		await _host()
	else:
		await _join()
	await _wait(0.8)
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await _wait(0.1)
		t += 0.1
	return cond.call()


func _fail(msg: String) -> void:
	print("NETTEST FAIL (%s): %s" % [role, msg])


func _host() -> void:
	GameState.new_game(1, 777)
	main._start_world()
	if Net.host_game(PORT) != OK:
		_fail("cannot listen")
		return
	print("NETTEST host listening")
	if not await _until(func() -> bool: return Net.players.size() >= 2, 40.0):
		_fail("no guest joined")
		return
	var w: Node = main.world
	await _wait(1.0)
	w.grid.break_cell(HOST_CELL.x, HOST_CELL.y, HOST_CELL.z)
	Net.send_break(HOST_CELL)
	if not await _until(func() -> bool: return w.grid.get_tile(GUEST_CELL.x, GUEST_CELL.y, GUEST_CELL.z) == 0, 20.0):
		_fail("guest dig never arrived")
		return
	if not await _until(func() -> bool: return w.remotes.size() == 1, 10.0):
		_fail("no avatar for the guest")
		return
	Net.send_chat("hola desde host")
	if not await _until(func() -> bool: return _chat_seen, 10.0):
		_fail("no chat from guest")
		return
	print("NETTEST HOST OK players=%d avatar=%s" % [Net.players.size(), str(w.remotes.keys())])
	await _wait(2.0)


func _join() -> void:
	GameState.new_game(2, 1)
	await _wait(1.5)
	var ok := false
	for attempt in 10:
		if Net.join_game("127.0.0.1", PORT) == OK:
			if await _until(func() -> bool: return main.world != null, 6.0):
				ok = true
				break
		await _wait(1.0)
	if not ok:
		_fail("never joined")
		return
	if GameState.world_seed != 777:
		_fail("wrong world seed %d" % GameState.world_seed)
		return
	var w: Node = main.world
	if not await _until(func() -> bool: return w.grid.get_tile(HOST_CELL.x, HOST_CELL.y, HOST_CELL.z) == 0, 20.0):
		_fail("host dig never arrived")
		return
	w.grid.break_cell(GUEST_CELL.x, GUEST_CELL.y, GUEST_CELL.z)
	Net.send_break(GUEST_CELL)
	if not await _until(func() -> bool: return w.remotes.has(1), 10.0):
		_fail("no avatar for the host")
		return
	Net.send_chat("hola desde join")
	if not await _until(func() -> bool: return _chat_seen, 10.0):
		_fail("no chat from host")
		return
	if GameState.guest_home.is_empty() or int(GameState.to_dict()["seed"]) != 1:
		_fail("guest save would overwrite own world")
		return
	print("NETTEST GUEST OK seed=%d name=%s" % [GameState.world_seed, Net.name_of(1)])
	await _wait(1.0)
