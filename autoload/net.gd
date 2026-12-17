extends Node
## Co-op online play over ENet (LAN or internet with a forwarded port).
##
## The host's world is the shared world: a guest who joins receives the host's seed and the
## cells dug so far, and from then on every broken cell and every plug is broadcast to all.
## Progress (yuzu, upgrades, story, finds) stays personal: each player brings their own save
## and keeps what they earn. Player positions are streamed 15 times a second.

signal peers_changed
signal chat_received(from_name: String, text: String, col: Color)
signal joined(snapshot: Dictionary)
signal join_failed(reason: String)
signal session_ended(reason: String)

const PORT := 24680
const MAX_PLAYERS := 4
const PROTOCOL := 3
const SEND_HZ := 15.0
const COLORS: Array[Color] = [Color("f2c14e"), Color("5fc7c2"), Color("ee7f63"), Color("b394ff"), Color("9bd27a")]

var mode := ""                    # "", "host", "client"
var players: Dictionary = {}      # peer id -> {"name", "col", "depth", "yuzu", "season"}
var world: Node = null            # the running world registers itself here
var port := PORT
var _send_t := 0.0
var _stat_t := 0.0
var _join_timer := 0.0
var _queued: Array = []           # [kind, sender, cell] that arrived before the world existed


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)


func online() -> bool:
	return mode != ""


func is_host() -> bool:
	return mode == "host"


func is_guest() -> bool:
	return mode == "client"


func my_id() -> int:
	return multiplayer.get_unique_id() if online() else 1


func color_of(id: int) -> Color:
	var p: Dictionary = players.get(id, {})
	return COLORS[int(p.get("col", 0)) % COLORS.size()]


func name_of(id: int) -> String:
	return str(players.get(id, {}).get("name", "?"))


func player_count() -> int:
	return players.size() if online() else 1


# ---------------- session ----------------

func host_game(p_port: int = PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(p_port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	mode = "host"
	port = p_port
	players = {1: _me(0)}
	peers_changed.emit()
	return OK


func join_game(ip: String, p_port: int = PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), p_port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	mode = "client"
	port = p_port
	_join_timer = 10.0
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	var was := mode
	if world and is_instance_valid(world):
		for id: int in players.keys():
			if id != multiplayer.get_unique_id():
				world.call("remote_left", id)
	mode = ""
	players.clear()
	_queued.clear()
	_join_timer = 0.0
	if was != "":
		peers_changed.emit()


## Addresses other players can use to reach this computer on the local network.
static func local_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254"):
			continue
		out.append(a)
	return out


func _me(col: int) -> Dictionary:
	return {"name": Settings.player_name, "col": col, "depth": 0, "yuzu": GameState.yuzu, "season": GameState.season}


func _process(delta: float) -> void:
	if _join_timer > 0.0:
		_join_timer -= delta
		if _join_timer <= 0.0 and is_guest() and players.is_empty():
			leave()
			join_failed.emit("NET_ERR_TIMEOUT")
	if not online() or world == null or not is_instance_valid(world) or players.size() < 2:
		return
	_send_t += delta
	if _send_t >= 1.0 / SEND_HZ:
		_send_t = 0.0
		var pl: Node3D = world.get("player")
		if pl:
			var flags := 0
			if pl.get("walking"): flags |= 1
			if float(pl.get("dig_anim")) > 0.0: flags |= 2
			if pl.get("in_water"): flags |= 4
			if pl.get("climbing"): flags |= 8
			if pl.get("sprinting"): flags |= 16
			_state.rpc(pl.position, pl.rotation.y, float(pl.get("pitch")), flags)
	_stat_t += delta
	if _stat_t >= 2.0:
		_stat_t = 0.0
		_stats.rpc(GameState.depth_record, GameState.yuzu, GameState.season)


# ---------------- connection events ----------------

func _on_peer_connected(_id: int) -> void:
	pass   # the guest introduces itself with _hello


func _on_peer_disconnected(id: int) -> void:
	if not players.has(id):
		return
	var nm := name_of(id)
	players.erase(id)
	if world and is_instance_valid(world):
		world.call("remote_left", id)
	Events.toast.emit(tr("NET_LEFT") % nm, 0)
	if is_host():
		_roster.rpc(players)
	peers_changed.emit()


func _on_connected() -> void:
	_hello.rpc_id(1, Settings.player_name, PROTOCOL, GameState.season)


func _on_connect_failed() -> void:
	leave()
	join_failed.emit("NET_ERR_CONNECT")


func _on_server_gone() -> void:
	leave()
	session_ended.emit("NET_ERR_HOST_LEFT")


# ---------------- messages ----------------

@rpc("any_peer", "reliable")
func _hello(p_name: String, protocol: int, season: int) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if protocol != PROTOCOL:
		_refuse.rpc_id(id, "NET_ERR_VERSION")
		return
	if players.size() >= MAX_PLAYERS:
		_refuse.rpc_id(id, "NET_ERR_FULL")
		return
	var used: Array = []
	for p: Dictionary in players.values():
		used.append(int(p["col"]))
	var col := 0
	while used.has(col):
		col += 1
	var clean := p_name.strip_edges().left(16)
	if clean == "":
		clean = "Capi"
	players[id] = {"name": clean, "col": col, "depth": 0, "yuzu": 0, "season": season}
	var snap: Dictionary = world.call("snapshot") if world and is_instance_valid(world) else {}
	_welcome.rpc_id(id, snap, players)
	_roster.rpc(players)
	Events.toast.emit(tr("NET_JOINED") % clean, 2)
	peers_changed.emit()


@rpc("authority", "reliable")
func _refuse(reason: String) -> void:
	leave()
	join_failed.emit(reason)


@rpc("authority", "reliable")
func _welcome(snap: Dictionary, roster: Dictionary) -> void:
	players = roster
	_join_timer = 0.0
	peers_changed.emit()
	joined.emit(snap)


@rpc("authority", "reliable")
func _roster(roster: Dictionary) -> void:
	players = roster
	peers_changed.emit()


@rpc("any_peer", "unreliable_ordered")
func _state(pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if world and is_instance_valid(world) and players.has(id):
		world.call("remote_state", id, pos, yaw, pitch, flags)


@rpc("any_peer", "unreliable")
func _stats(depth: int, yuzu: int, season: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		players[id]["depth"] = depth
		players[id]["yuzu"] = yuzu
		players[id]["season"] = season


func send_break(c: Vector3i) -> void:
	if online() and players.size() > 1:
		_break.rpc(c)


func send_hit(c: Vector3i) -> void:
	if online() and players.size() > 1:
		_hit.rpc(c)


func send_plug(c: Vector3i) -> void:
	if online() and players.size() > 1:
		_plug.rpc(c)


@rpc("any_peer", "reliable")
func _break(c: Vector3i) -> void:
	_deliver("break", multiplayer.get_remote_sender_id(), c)


@rpc("any_peer", "unreliable")
func _hit(c: Vector3i) -> void:
	if world and is_instance_valid(world):
		world.call("remote_hit", multiplayer.get_remote_sender_id(), c)


@rpc("any_peer", "reliable")
func _plug(c: Vector3i) -> void:
	_deliver("plug", multiplayer.get_remote_sender_id(), c)


func _deliver(kind: String, sender: int, c: Vector3i) -> void:
	if world and is_instance_valid(world) and world.get("grid") != null:
		world.call("remote_" + kind, sender, c)
	else:
		_queued.append([kind, sender, c])


## Called by the world once it is built: replays what arrived during loading.
func flush_queue() -> void:
	var q := _queued.duplicate()
	_queued.clear()
	for e: Array in q:
		_deliver(e[0], e[1], e[2])


func send_chat(text: String) -> void:
	var t := text.strip_edges().left(120)
	if t == "" or not online():
		return
	_chat.rpc(t)


@rpc("any_peer", "reliable", "call_local")
func _chat(text: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = my_id()
	chat_received.emit(name_of(id), text.left(120), color_of(id))
	Audio.play("ui", 1.4, -12.0)
