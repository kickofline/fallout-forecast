extends Node
## Autoload "Telemetry": sends anonymous performance and run data from every
## client to the Fallout Forecast telemetry server, so real web/desktop hitches
## show up without anyone exporting a report. Settings > SEND TELEMETRY turns
## it off (Settings.telemetry_enabled); the dedicated server never sends.
##
## What is sent (JSON, one event per POST):
## - session: platform, web or not, renderer, GPU adapter, window size,
##   protocol, a random install id (Settings.install_id) and session id.
## - perf (every INTERVAL s while playing): frame-time histogram delta, average
##   and worst frame, and the new >= 100 ms spikes with the events before them
##   (Perf marks: scene, phase, first sound, spawn...).
## - run_start / run_end: map, players, online or solo, waves, result, time.
##   run_end also carries this player's combat counters: shots sent vs shots
##   the host confirmed, downs, Turned, damage dealt to each Cumulus part, the
##   peak squad size and this client's round-trip time (avg / max).
##   run_end also carries first-run training measures (game/onboarding.gd):
##   first_run, and onboarding {first_run, siren, drizzle1_exposed_s,
##   wave1_suit_lost, siren_to_shelter_s (-1 = never), decon_used,
##   decon_before_25, wave_reached}. Older servers can ignore the new keys.
## No names, chat, IPs in the payload or input data. The server sees the IP
## as any web server does and does not store it.

const URL := "https://fallout-telemetry.drew.place/v1/events"
const INTERVAL := 60.0
## For local testing: FALLOUT_TELEMETRY_URL overrides URL and
## FALLOUT_TELEMETRY_FORCE=1 sends from headless runs too.
const MAX_QUEUE := 24
const MAX_SPIKES_PER_SEND := 40

var _session := ""
var _http: HTTPRequest
var _queue: Array[String] = []
var _busy := false
var _clock := 0.0
var _last_snap := {}
var _last_spike := 0
var _seq := 0
## Per-run counters for run_end (see run_count / boss_damage).
var _run := {}
var _sample_left := 0.0
var _last_state := "ok"
## This run's training measures, filled live by game/onboarding.gd.
var _onboarding := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session = Crypto.new().generate_random_bytes(8).hex_encode()
	_http = HTTPRequest.new()
	_http.timeout = 45.0
	_http.request_completed.connect(_on_done)
	add_child(_http)
	GameManager.run_finished.connect(_on_run_finished)
	_send_session.call_deferred()


func _active() -> bool:
	if Net.thin_server:
		return false
	if OS.get_environment("FALLOUT_TELEMETRY_FORCE") == "1":
		return Settings.telemetry_enabled
	return Settings.telemetry_enabled and not Net.dedicated and DisplayServer.get_name() != "headless"


func _send_session() -> void:
	if not _active():
		return
	_last_snap = Perf.snapshot()
	_last_spike = Perf.spike_seq
	_enqueue("session", {
		"os": OS.get_name(),
		"web": OS.has_feature("web"),
		"renderer": RenderingServer.get_current_rendering_method(),
		"adapter": "%s %s" % [RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_name()],
		"window": [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)],
		"screen": [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y],
		"cores": OS.get_processor_count(),
		"locale": OS.get_locale_language(),
		"engine": Engine.get_version_info().string,
	})


func _process(delta: float) -> void:
	_sample_run(delta)
	_clock += delta / maxf(Engine.time_scale, 0.0001)
	if _clock < INTERVAL:
		return
	_clock = 0.0
	if _active():
		_send_perf()


## Frame data since the last send. Skipped when nothing new happened.
func _send_perf() -> void:
	var now: Dictionary = Perf.snapshot()
	var frames := int(now.frames) - int(_last_snap.get("frames", 0))
	if frames <= 0:
		return
	var hist: Array = []
	var old_hist: Array = _last_snap.get("hist", [])
	for i in (now.hist as Array).size():
		hist.append(int(now.hist[i]) - (int(old_hist[i]) if i < old_hist.size() else 0))
	var spikes: Array = []
	for s in Perf.spikes_since(_last_spike):
		spikes.append({"t": snappedf(float(s.t), 0.1), "ms": roundi(float(s.ms)), "scene": s.scene,
			"nodes": s.nodes, "draws": s.draws, "before": s.before})
	if spikes.size() > MAX_SPIKES_PER_SEND:
		spikes = spikes.slice(spikes.size() - MAX_SPIKES_PER_SEND)
	_last_spike = Perf.spike_seq
	var total := float(now.total_ms) - float(_last_snap.get("total_ms", 0.0))
	_enqueue("perf", {
		"frames": frames,
		"avg_ms": snappedf(total / frames, 0.1),
		"worst_ms": roundi(float(now.worst_ms)),
		"hist": hist,
		"spikes": spikes,
		"scene": now.scene,
		"nodes": now.nodes,
		"draws": now.draws,
		"mem_mb": now.mem_mb,
		"map": GameManager.map_id if GameManager.run_active else "",
		"wave": WeatherManager.wave if GameManager.run_active else 0,
		"players": GameManager.player_count() if GameManager.run_active else 0,
		"online": Net.is_online(),
		"rtt_ms": roundi(Net.local_rtt_ms) if Net.is_online() and not Net.is_host() else 0,
		"alive": get_tree().get_nodes_in_group("enemies").size() if GameManager.run_active else 0,
	})
	_last_snap = now


## Main calls this when a run begins on this peer. Player nodes don't exist yet,
## so online runs count the lobby roster instead.
func run_started(map_id: String) -> void:
	_run = {"shots_sent": 0, "shots_confirmed": 0, "downs": 0, "turned": 0,
		"boss_damage": [0, 0, 0, 0], "peak_players": 0, "rtt_sum": 0.0, "rtt_n": 0, "rtt_max": 0.0}
	_last_state = "ok"
	_onboarding = {}
	if _active():
		var players := Net.roster.size() if Net.is_online() and not Net.roster.is_empty() else GameManager.player_count()
		_enqueue("run_start", {"map": map_id, "online": Net.is_online(), "players": players})


## Onboarding hands over its live stats dictionary at the start of a run.
func set_onboarding(stats: Dictionary) -> void:
	_onboarding = stats


## Count a combat event for this run's run_end (e.g. "shots_sent").
func run_count(key: String, amount := 1) -> void:
	if _run.has(key):
		_run[key] = int(_run[key]) + amount


## Damage this player dealt to a Cumulus part (0-2 sacs, 3 core).
func boss_damage(part: int, amount: int) -> void:
	if _run.has("boss_damage") and part >= 0 and part < 4:
		_run.boss_damage[part] = int(_run.boss_damage[part]) + amount


## Twice a second while a run is live: squad size, local downs and RTT.
func _sample_run(delta: float) -> void:
	_sample_left -= delta
	if _sample_left > 0.0 or _run.is_empty() or not GameManager.run_active or Net.dedicated:
		return
	_sample_left = 0.5
	var players := GameManager.players()
	_run.peak_players = maxi(int(_run.peak_players), players.size())
	for p: Node in players:
		if not p.is_multiplayer_authority():
			continue
		var state := str(p.get("state"))
		if state != _last_state:
			if state == "downed":
				_run.downs = int(_run.downs) + 1
			elif state == "turned":
				_run.turned = int(_run.turned) + 1
			_last_state = state
		break
	if Net.is_online() and not Net.is_host() and Net.local_rtt_ms > 0.0:
		_run.rtt_sum = float(_run.rtt_sum) + Net.local_rtt_ms
		_run.rtt_n = int(_run.rtt_n) + 1
		_run.rtt_max = maxf(float(_run.rtt_max), Net.local_rtt_ms)


func _on_run_finished(won: bool, results: Dictionary) -> void:
	if not _active():
		return
	_send_perf()
	_enqueue("run_end", {
		"won": won,
		"map": str(results.get("map_id", "")),
		"waves": int(results.get("waves", 0)),
		"wave_reached": int(results.get("wave_reached", 0)),
		"endless": bool(results.get("endless", false)),
		"endless_score": int(results.get("endless_score", 0)),
		"seconds": int(results.get("seconds", 0)),
		# Peak squad size seen during the run; results.players also counts
		# rejoins under a new peer id, so it can read 5 in a 4-player run.
		"players": maxi(1, int(_run.get("peak_players", 1))),
		"online": Net.is_online(),
		"combat": {
			"shots_sent": int(_run.get("shots_sent", 0)),
			"shots_confirmed": int(_run.get("shots_confirmed", 0)),
			"downs": int(_run.get("downs", 0)),
			"turned": int(_run.get("turned", 0)),
			"boss_damage": _run.get("boss_damage", [0, 0, 0, 0]),
			"rtt_avg_ms": roundi(float(_run.get("rtt_sum", 0.0)) / maxi(1, int(_run.get("rtt_n", 0)))),
			"rtt_max_ms": roundi(float(_run.get("rtt_max", 0.0))),
		},
		"first_run": bool(_onboarding.get("first_run", false)),
		"onboarding": {
			"first_run": bool(_onboarding.get("first_run", false)),
			"siren": bool(_onboarding.get("siren", false)),
			"drizzle1_exposed_s": snappedf(float(_onboarding.get("drizzle1_exposed_s", 0.0)), 0.1),
			"wave1_suit_lost": snappedf(float(_onboarding.get("wave1_suit_lost", 0.0)), 0.1),
			"siren_to_shelter_s": snappedf(float(_onboarding.get("siren_to_shelter_s", -1.0)), 0.1),
			"decon_used": bool(_onboarding.get("decon_used", false)),
			"decon_before_25": bool(_onboarding.get("decon_before_25", false)),
			"wave_reached": int(results.get("wave_reached", 0)),
		},
	})


func _notification(what: int) -> void:
	# Best effort on desktop quit; browsers just close.
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _active():
		_send_perf()


func _enqueue(kind: String, data: Dictionary) -> void:
	_seq += 1
	var event := {
		"v": 1,
		"kind": kind,
		"install": Settings.install_id,
		"session": _session,
		"seq": _seq,
		"t": snappedf(Time.get_ticks_msec() / 1000.0, 0.1),
		"protocol": Net.PROTOCOL,
		"web": OS.has_feature("web"),
		"data": data,
	}
	_queue.append(JSON.stringify(event))
	while _queue.size() > MAX_QUEUE:
		_queue.pop_front()
	_pump()


func _pump() -> void:
	if _busy or _queue.is_empty() or not _active():
		return
	_busy = true
	# text/plain keeps the browser's fetch a "simple" CORS request (no preflight).
	var url := OS.get_environment("FALLOUT_TELEMETRY_URL") if OS.has_environment("FALLOUT_TELEMETRY_URL") else URL
	var err := _http.request(url, ["Content-Type: text/plain"], HTTPClient.METHOD_POST, _queue[0])
	if err != OK:
		_busy = false
		_queue.pop_front()


func _on_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_busy = false
	# Drop the event whether or not it landed: telemetry must never pile up or retry-storm.
	if not _queue.is_empty():
		_queue.pop_front()
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		Perf.mark("telemetry failed %d/%d" % [result, code])
	_pump()
