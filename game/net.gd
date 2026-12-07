extends Node
## Autoload "Net": the session and the lobby roster. Offline counts as host, so
## solo runs the same code path as a hosted game. Transport is
## WebSocketMultiplayerPeer everywhere (browser builds can play). Multiplayer is
## Cloud Play only: the dedicated server listens on PORT behind TLS at CLOUD_URL.
## Clients only talk to the host, so client-to-client state goes
## client -> host -> clients (see the _push_* / _apply_* pairs on Player).
signal roster_changed
signal peer_joined(peer_id: int)
signal run_started
signal connection_failed
signal server_closed
signal joined_server
## Anyone may start the run early; the dedicated server listens for this.
signal force_start_requested(by: String)
signal chat_received(sender: String, text: String)
## Every peer: a peer's run scene is loaded and its RPC nodes exist.
signal run_peer_loaded(peer_id: int)
const FullPeer := preload("res://game/open_protocol/full_peer.gd")
## Desktop and web both join this with join_cloud(); keep it stable.
const CLOUD_URL := "wss://fallout.drew.place/"
## Bump whenever an rpc or the scene layout changes: mismatched builds are
## turned away with a message instead of desyncing.
const PROTOCOL := 24
const CONNECT_TIMEOUT := 8.0
const PORT := 7777
const MAX_PLAYERS := 4
const PING_INTERVAL := 1.0
const CHAT_MAX := 100
const CHAT_HISTORY := 30
enum Mode { OFFLINE, HOST, CLIENT }
var mode: Mode = Mode.OFFLINE
var local_name: String = ""
## peer id -> {"name": String, "ready": bool, "color": int, "skin": int}. Wire format.
var roster := {}
var lobby_map_id: String = Maps.DEFAULT_ID
var run_map_id: String = Maps.DEFAULT_ID
var lobby_votes_enabled: bool = false
var lobby_vote_counts := {}
var lobby_my_vote: String = ""
## True between the lobby's START and the results screen.
var run_active: bool = false
## Headless dedicated server (`-- --server`): peer 1 is never in the roster.
var dedicated: bool = false
var thin_server: ThinServer
## Host only: the Open Protocol adapter wrapping the dedicated server's peer.
var full_peer: FullPeer
var last_error: String = ""
## Host-measured smoothed RTT (ms) per client peer id; client: last reported RTT.
var peer_rtt_ms: Dictionary[int, float] = {}
var local_rtt_ms: float = 0.0
var chat_log: Array[PackedStringArray] = []
## Host: peers whose run scene is loaded. High-rate relays go only to these.
var run_peers: Dictionary[int, bool] = {}
var _map_votes: Dictionary[int, String] = {}
var _chat_last_ms: Dictionary[int, int] = {}
var _connect_left: float = 0.0
var _ping_timer: float = 0.0
var _ping_seq: int = 0
var _ping_seq_by_peer: Dictionary[int, int] = {}
var _ping_ms_by_peer: Dictionary[int, int] = {}
var _pending_run_peers: Dictionary[int, bool] = {}
var _host_run_ready: bool = false
var _server_confirmed_run: bool = false
func _ready() -> void:
	# Never relay peer-disconnect packets to a socket that's already closing.
	(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.peer_connected.connect(_guard_thin_identity)
	multiplayer.peer_disconnected.connect(func(id: int) -> void: if not is_thin_peer(id): remove_roster_peer(id))
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	if "--server" in OS.get_cmdline_user_args():
		dedicated = true
		var server: Node = (load("res://game/dedicated_server.gd") as GDScript).new()
		server.name = "DedicatedServer"
		add_child(server)
func _process(delta: float) -> void:
	if _connect_left > 0.0:
		_connect_left -= delta
		if _connect_left <= 0.0 and mode == Mode.CLIENT:
			last_error = "NO ANSWER"; _on_connection_failed()
	if mode == Mode.HOST and is_online():
		_ping_timer -= delta
		if _ping_timer <= 0.0:
			_ping_timer = PING_INTERVAL; _send_rtt_pings()

# ------------------------------------------------------------------ session
func is_host() -> bool: return mode != Mode.CLIENT
func is_online() -> bool: return mode != Mode.OFFLINE and multiplayer.has_multiplayer_peer()
func is_offline() -> bool: return mode == Mode.OFFLINE
func local_id() -> int: return multiplayer.get_unique_id()
func peer_count() -> int: return maxi(roster.size(), 1)
## Open a session (browsers can't listen). as_player = false is the dedicated server.
func host(port: int = PORT, as_player: bool = true, default_map: String = Maps.DEFAULT_ID) -> Error:
	leave()
	if OS.has_feature("web"): return ERR_UNAVAILABLE
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK: return err
	full_peer = FullPeer.new(peer) if dedicated else null
	multiplayer.multiplayer_peer = full_peer if full_peer else peer
	mode = Mode.HOST
	lobby_map_id = Maps.fallback(default_map)
	lobby_votes_enabled = not as_player
	var custom := clean_name(Settings.player_name)
	local_name = (custom if custom != "" else "HOST") if as_player else "CLOUD SERVER"
	roster.clear()
	if as_player:
		roster[1] = {"name": local_name, "ready": false}
		_assign_cosmetic(1, Settings.suit_color, Settings.suit_skin)
	roster_changed.emit()
	return OK
## Join Settings' custom server, or the public one. Same path on desktop and web.
func join_cloud() -> Error:
	var custom := Settings.server_url.strip_edges()
	return join(to_url(custom) if custom != "" else CLOUD_URL)
## "192.168.1.20", "host:9000", "ws://..." or "wss://..." -> a WebSocket URL.
func to_url(address: String, port: int = PORT) -> String:
	var target := address.strip_edges()
	if target.begins_with("ws://") or target.begins_with("wss://"): return target
	return "ws://%s/" % target if target.rfind(":") > 0 and target.count(":") == 1 else "ws://%s:%d/" % [target, port]
## connection_failed / joined_server arrive later, by signal.
func join(address: String, port: int = PORT) -> Error:
	leave()
	last_error = ""
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(to_url(address, port))
	if err != OK:
		last_error = "BAD ADDRESS"
		return err
	mode = Mode.CLIENT  # Before the peer, so the handshake's callbacks see CLIENT.
	roster.clear()
	multiplayer.multiplayer_peer = peer
	_connect_left = CONNECT_TIMEOUT
	return OK
## Drop the session. Safe to call when there isn't one.
func leave() -> void:
	chat_log.clear()
	mode = Mode.OFFLINE  # The disconnects this triggers are ignored.
	run_active = false
	lobby_map_id = Maps.DEFAULT_ID; run_map_id = Maps.DEFAULT_ID
	lobby_votes_enabled = false; lobby_vote_counts.clear(); lobby_my_vote = ""
	_map_votes.clear(); run_peers.clear(); _reset_run_readiness()
	_connect_left = 0.0
	roster.clear(); peer_rtt_ms.clear(); _ping_seq_by_peer.clear(); _ping_ms_by_peer.clear(); local_rtt_ms = 0.0
	# Godot's offline peer, not null: with no peer every rpc() in solo play errors.
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		if full_peer:
			full_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	full_peer = null
	roster_changed.emit()
func force_start() -> void:
	if is_host():
		_start_or_request(local_name)
	elif is_online():
		_request_force_start.rpc_id(1)
@rpc("any_peer", "call_remote", "reliable") func _request_force_start() -> void:
	if is_host(): force_start_for_peer(multiplayer.get_remote_sender_id())
func force_start_for_peer(peer: int) -> void:
	if is_host() and not run_active and roster.has(peer):
		_start_or_request(str(roster[peer].get("name", "PLAYER")))
func _start_or_request(who: String) -> void:
	if dedicated: force_start_requested.emit(who)
	else: request_start()
func set_ready(value: bool) -> void:
	if is_host():
		if roster.has(1): roster[1]["ready"] = value
		_roster_changed()
	elif is_online():
		_request_ready.rpc_id(1, value)
func set_lobby_map(id: String) -> void:
	if is_host() and is_online() and not run_active and not lobby_votes_enabled and Maps.is_available(id):
		lobby_map_id = id; _roster_changed()
func vote_for_map(id: String) -> void:
	if not is_host() and is_online() and lobby_votes_enabled and not run_active:
		_request_map_vote.rpc_id(1, id)
@rpc("any_peer", "call_remote", "reliable") func _request_map_vote(id: String) -> void:
	if is_host(): set_vote_for_peer(multiplayer.get_remote_sender_id(), id)
func set_vote_for_peer(peer: int, id: String) -> void:
	if is_host() and not run_active and lobby_votes_enabled and roster.has(peer) and Maps.is_available(id):
		_map_votes[peer] = id; _roster_changed()
## The host may hand back a different colour if it's taken; the roster says what we got.
func set_cosmetic(color: int, skin: int) -> void:
	if not is_online() or run_active: return
	if not is_host():
		_request_cosmetic.rpc_id(1, color, skin)
	elif roster.has(1):
		_assign_cosmetic(1, color, skin); _roster_changed()
func set_display_name(new_name: String) -> void:
	var clean := clean_name(new_name)
	if clean == "": return
	local_name = clean
	if is_online() and not is_host():
		_request_name.rpc_id(1, clean)
	elif is_online() and roster.has(1):
		roster[1]["name"] = clean; _roster_changed()

# ------------------------------------------------------------------ lobby chat
## Goes through the host, which cleans and rate-limits it.
func send_chat(text: String) -> void:
	var clean := _clean_chat(text)
	if clean == "" or not is_online(): return
	if is_host(): _accept_chat(1, local_name, clean)
	else: _request_chat.rpc_id(1, clean)
@rpc("any_peer", "call_remote", "reliable") func _request_chat(text: String) -> void:
	if is_host(): send_chat_for_peer(multiplayer.get_remote_sender_id(), text)
func send_chat_for_peer(peer: int, text: String) -> void:
	if is_host() and roster.has(peer):
		_accept_chat(peer, str(roster[peer].get("name", "PLAYER")), _clean_chat(text))
func _accept_chat(peer: int, sender: String, text: String) -> void:
	var now := Time.get_ticks_msec()
	if text == "" or now - _chat_last_ms.get(peer, -10000) < 700: return
	_chat_last_ms[peer] = now
	if dedicated: print("[chat] %s: %s" % [sender, text])
	rpc_to_all(_chat_rpc, [sender, text])
	_store_chat(sender, text)
@rpc("authority", "call_remote", "reliable") func _chat_rpc(sender: String, text: String) -> void: _store_chat(sender, _clean_chat(text))
func _store_chat(sender: String, text: String) -> void:
	chat_log.append(PackedStringArray([sender, text]))
	if chat_log.size() > CHAT_HISTORY: chat_log.pop_front()
	chat_received.emit(sender, text)
func _clean_chat(text: String) -> String: return _clean_text(text).left(CHAT_MAX)
## Display-safe text for chat and callsigns: no C0/C1 controls or bidi overrides
## (JSON.stringify leaves raw controls unescaped for Open Protocol clients), no BBCode.
func _clean_text(text: String) -> String:
	var out := ""
	for ch: String in text.strip_edges():
		var code := ch.unicode_at(0)
		if not (code < 32 or (code >= 127 and code <= 159) or (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069)):
			out += ch
	return out.replace("[", "(").replace("]", ")")
## A callsign as the host stores it. Empty means "no usable name".
func clean_name(value: Variant, limit: int = 18) -> String:
	return _clean_text(value).strip_edges().left(limit) if value is String else ""
## Host: store a peer's look, nudging the colour to the next free one.
func _assign_cosmetic(peer_id: int, color: int, skin: int) -> void:
	var taken: Array[int] = []
	for other: int in roster:
		if other != peer_id: taken.append(int(roster[other].get("color", -1)))
	roster[peer_id]["color"] = Cosmetics.free_color(color, taken)
	roster[peer_id]["skin"] = Cosmetics.wrap_skin(skin)

# ------------------------------------------------------------------ run start / end
## Host: send everyone into the run.
func request_start() -> void:
	if not is_host() or run_active or roster.is_empty(): return
	run_map_id = _resolve_lobby_map()
	run_active = true
	for peer: int in roster:
		if _is_peer_open(peer): _start_run.rpc_id(peer, run_map_id)
	run_started.emit()
func _resolve_lobby_map() -> String:
	var leaders: Array[String] = []
	var most := 0
	for id: String in lobby_vote_counts if lobby_votes_enabled else {}:
		var count: int = lobby_vote_counts[id]
		if count > most: most = count; leaders.clear()
		if count == most: leaders.append(id)
	return Maps.fallback(leaders.pick_random() if not leaders.is_empty() else lobby_map_id)
## The run is over (results screen): late joiners go to the lobby.
func end_run() -> void:
	var was_active := run_active
	run_active = false
	run_peers.clear(); _reset_run_readiness()
	if was_active and is_host() and lobby_votes_enabled:
		_map_votes.clear(); _broadcast_roster()
@rpc("authority", "call_remote", "reliable") func _start_run(map_id: String) -> void:
	if not Maps.is_available(map_id):
		_reject("UPDATE REQUIRED (%s)" % Maps.display_name(map_id))
		return
	run_map_id = map_id; run_active = true
	run_started.emit()

# ------------------------------------------------------------------ peers & relays
## True when `peer_id` is connected and its socket is still OPEN.
func _is_peer_open(peer_id: int) -> bool:
	if not is_online() or is_thin_peer(peer_id) or peer_id not in multiplayer.get_peers(): return false
	if full_peer: return full_peer.is_peer_open(peer_id)
	var ws := multiplayer.multiplayer_peer as WebSocketMultiplayerPeer
	return ws == null or (ws.get_peer(peer_id) != null and ws.get_peer(peer_id).get_ready_state() == WebSocketPeer.STATE_OPEN)
func _open_peers() -> Array[int]:
	var result: Array[int] = []
	if is_online():
		result.assign(Array(multiplayer.get_peers()).filter(_is_peer_open))
	return result
func _roster_changed() -> void: _broadcast_roster(); roster_changed.emit()
func _broadcast_roster(exclude_peer: int = 0) -> void:
	lobby_vote_counts.clear()
	for id: String in _map_votes.values():
		lobby_vote_counts[id] = int(lobby_vote_counts.get(id, 0)) + 1
	for peer: int in roster:
		if peer != exclude_peer and _is_peer_open(peer):
			_push_roster.rpc_id(peer, roster, lobby_map_id, lobby_votes_enabled, lobby_vote_counts, _map_votes.get(peer, ""))
## Host: send `method` to every connected peer whose socket is OPEN.
func rpc_to_all(method: Callable, args: Array = []) -> void:
	for peer: int in _open_peers(): Callable.create(method, "rpc_id").callv([peer] + args)
## Host: send `method` to every peer whose run scene is loaded.
func rpc_to_run(method: Callable, args: Array) -> void:
	for peer: int in run_peers.keys():
		if _is_peer_open(peer): Callable.create(method, "rpc_id").callv([peer] + args)
## Every peer: call when the run scene is ready (true) or being left (false).
func report_in_run(value: bool) -> void:
	if not value: _server_confirmed_run = false
	if not is_host() and _is_peer_open(1): _report_in_run.rpc_id(1, value)
func can_send_run_rpc() -> bool: return is_host() or (_server_confirmed_run and _is_peer_open(1))
## Host: call after the map and every player's RPC nodes exist.
func accept_run_peers() -> void:
	_host_run_ready = true
	for peer: int in _pending_run_peers: _accept_run_peer(peer)
	_pending_run_peers.clear()
func _reset_run_readiness() -> void:
	_pending_run_peers.clear(); _host_run_ready = false; _server_confirmed_run = false
func _accept_run_peer(peer: int) -> void:
	if _is_peer_open(peer):
		run_peers[peer] = true; run_peer_loaded.emit(peer); _confirm_run_ready.rpc_id(peer)
@rpc("authority", "call_remote", "reliable") func _confirm_run_ready() -> void: _server_confirmed_run = run_active
@rpc("any_peer", "call_remote", "reliable") func _report_in_run(value: bool) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not is_host(): return
	if not value:
		_pending_run_peers.erase(peer); run_peers.erase(peer)
	elif run_active and roster.has(peer) and not run_peers.has(peer):
		if _host_run_ready: _accept_run_peer(peer)
		else: _pending_run_peers[peer] = true
## A native transport must never act with a server-owned (thin) roster identity.
func _guard_thin_identity(peer_id: int) -> void:
	if is_thin_peer(peer_id): multiplayer.multiplayer_peer.disconnect_peer(peer_id)
func remove_roster_peer(peer_id: int) -> void:
	run_peers.erase(peer_id); _pending_run_peers.erase(peer_id); peer_rtt_ms.erase(peer_id); _ping_seq_by_peer.erase(peer_id); _ping_ms_by_peer.erase(peer_id)
	if is_host():
		roster.erase(peer_id); _map_votes.erase(peer_id); _chat_last_ms.erase(peer_id)
		_broadcast_roster(peer_id); roster_changed.emit()
## Thin identities live in the roster only, never in the native transport.
func is_thin_peer(peer: int) -> bool: return thin_server != null and thin_server.input_for(peer) != null
func add_thin_player(peer: int, callsign: String) -> void:
	roster[peer] = {"name": callsign, "ready": false}
	_assign_cosmetic(peer, 0, 0); _roster_changed(); peer_joined.emit(peer)

# ------------------------------------------------------------------ RTT (lag compensation)
func _send_rtt_pings() -> void:
	_ping_seq += 1
	var now: int = Time.get_ticks_msec()
	for peer: int in _open_peers():
		_ping_seq_by_peer[peer] = _ping_seq
		_ping_ms_by_peer[peer] = now
		_rtt_ping.rpc_id(peer, _ping_seq, peer_rtt_ms.get(peer, 0.0))
@rpc("authority", "call_remote", "unreliable") func _rtt_ping(seq: int, measured_rtt: float) -> void:
	local_rtt_ms = measured_rtt
	if mode == Mode.CLIENT and is_online(): _rtt_pong.rpc_id(1, seq)
@rpc("any_peer", "call_remote", "unreliable") func _rtt_pong(seq: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not is_host() or _ping_seq_by_peer.get(peer, -1) != seq: return
	var sample := clampf(float(Time.get_ticks_msec() - _ping_ms_by_peer[peer]), 0.0, 1000.0)
	peer_rtt_ms[peer] = lerpf(peer_rtt_ms[peer], sample, 0.3) if peer_rtt_ms.has(peer) else sample
func get_peer_rtt_ms(peer_id: int) -> float: return peer_rtt_ms.get(peer_id, 0.0)
## Rewind window (ms) for a client hitscan shot: half RTT + ~33 ms, capped.
func get_rewind_ms(peer_id: int) -> int:
	var rtt := get_peer_rtt_ms(peer_id)
	if peer_id <= 1: return 0
	return clampi(roundi(rtt * 0.5 + 33.0), 0, LagComp.MAX_REWIND_MS) if rtt > 0.0 else 50

# ------------------------------------------------------------------ handshake
func _on_connected() -> void:
	if mode != Mode.CLIENT: return
	var saved := Settings.player_name.strip_edges().left(18)
	if saved != "": local_name = saved
	elif local_name == "": local_name = "PLAYER %d" % multiplayer.get_unique_id()
	_connect_left = 0.0
	# Keep the hello RPC's argument types stable so older hosts can decline it.
	_hello.rpc_id(1, JSON.stringify({"name": local_name, "color": Settings.suit_color, "skin": Settings.suit_skin}), PROTOCOL)
	joined_server.emit()
func _on_connection_failed() -> void:
	if mode != Mode.OFFLINE: leave(); connection_failed.emit()
func _on_server_disconnected() -> void:
	if mode != Mode.OFFLINE: leave(); server_closed.emit()
@rpc("any_peer", "call_remote", "reliable") func _hello(hello: String, protocol: int = 0) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	if not is_host(): return
	if is_thin_peer(peer_id):
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)
		return
	var refusal := "UPDATE REQUIRED (v%d, YOU HAVE v%d)" % [PROTOCOL, protocol] if protocol != PROTOCOL \
		else ("SERVER FULL" if roster.size() >= MAX_PLAYERS else "")
	if refusal != "":
		if _is_peer_open(peer_id): _reject.rpc_id(peer_id, refusal)
		# Let the reliable message go out before the peer is dropped.
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			if mode == Mode.HOST and peer_id in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(peer_id))
		return
	var data: Variant = JSON.parse_string(hello)
	if not data is Dictionary: return
	var info: Dictionary = data
	var player_name := clean_name(info.get("name"), 32)
	var color: Variant = info.get("color")
	var skin: Variant = info.get("skin")
	roster[peer_id] = {"name": player_name if player_name != "" else "PLAYER", "ready": false}
	_assign_cosmetic(peer_id, int(color) if color is float else 0, int(skin) if skin is float else 0)
	_roster_changed()
	# A run already in progress: send them in, and let GameManager catch up.
	if run_active and _is_peer_open(peer_id): _start_run.rpc_id(peer_id, run_map_id)
	peer_joined.emit(peer_id)
## Host -> one client: you can't join, and why. The join screen shows it.
@rpc("authority", "call_remote", "reliable") func _reject(reason: String) -> void:
	if mode == Mode.CLIENT: leave(); last_error = reason; connection_failed.emit()
@rpc("authority", "call_remote", "reliable") func _push_roster(new_roster: Dictionary, map_id: String, voting: bool, counts: Dictionary, my_vote: String) -> void:
	roster = new_roster; lobby_map_id = map_id; lobby_votes_enabled = voting
	lobby_vote_counts = counts; lobby_my_vote = my_vote
	roster_changed.emit()
@rpc("any_peer", "call_remote", "reliable") func _request_ready(value: bool) -> void:
	if is_host(): set_ready_for_peer(multiplayer.get_remote_sender_id(), value)
func set_ready_for_peer(peer: int, value: bool) -> void:
	if is_host() and roster.has(peer): roster[peer]["ready"] = value; _roster_changed()
@rpc("any_peer", "call_remote", "reliable") func _request_cosmetic(color: int, skin: int) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	if is_host() and not run_active and roster.has(peer_id):
		_assign_cosmetic(peer_id, color, skin); _roster_changed()
@rpc("any_peer", "call_remote", "reliable") func _request_name(new_name: String) -> void:
	var peer_id := multiplayer.get_remote_sender_id()
	var clean := clean_name(new_name)
	if is_host() and not run_active and clean != "" and roster.has(peer_id):
		roster[peer_id]["name"] = clean; _roster_changed()
