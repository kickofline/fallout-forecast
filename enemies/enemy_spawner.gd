class_name EnemySpawner
extends Node3D
## Host-authoritative burst-wave enemy director with weighted anchor selection and RPC replication.

signal group_incoming(at: Vector3)

const WavePlan := preload("res://enemies/wave_plan.gd")
const Kind := WavePlan.Kind
const Puddle := preload("res://weather/puddle.gd")
const Undertow := preload("res://enemies/undertow/undertow.gd")
const Cumulus := preload("res://enemies/boss/boss_cumulus.gd")
const WEATHER_SCENES: Array[PackedScene] = [
	preload("res://enemies/sleet/sleet.tscn"), preload("res://enemies/hailstone/hailstone.tscn"),
	preload("res://enemies/undertow/undertow.tscn"), preload("res://enemies/static/static.tscn"),
	preload("res://enemies/smog/smog.tscn"), preload("res://enemies/thunderhead/thunderhead.tscn"),
]
const FLANKERS: Array[int] = [Kind.DRIP, Kind.GUTTER, Kind.SLEET, Kind.THUNDERHEAD]
const SAFE_SPAWN_DISTANCE := 7.5  # never place an enemy closer than this to a living player
const ELITE_ROSTER: Array[int] = [Kind.SLEET, Kind.HAILSTONE, Kind.UNDERTOW, Kind.STATIC, Kind.SMOG, Kind.THUNDERHEAD]

class Lane extends RefCounted:
	var point: Vector3
	var key: int
	var spread: float = 1.8
	var count: int = 0
	var seed: float = 0.0
	var bearing: float = 0.0
	var score: float = 0.0
	var drain: bool = false
	var hidden: bool = false

@export var drip_scene: PackedScene = preload("res://enemies/drip/drip.tscn")
@export var gutter_scene: PackedScene = preload("res://enemies/gutter/gutter.tscn")
@export var mister_scene: PackedScene = preload("res://enemies/mister/mister.tscn")
@export var drizzle_breather := 7.5
@export var downpour_breather := 5.0
@export var max_alive := 26

var _timer := 0.0
var _next_net_id := 1
var _enemies_by_id: Dictionary[int, EnemyBase] = {}
var _seen_types: Dictionary[String, bool] = {}
var _sync_timers := Vector2.ZERO  # x = 20 Hz pos, y = 0.28 s progress
var _wave := 0
var _phase := -1
var _budget := 0
var _spawned := 0
var _extras := 0
var _pending_copies := 0
var _group: Array[int] = []
var _group_lanes: Array[int] = []
var _lanes: Array[Lane] = []
var _group_size := 0
var _group_warned := false
var _recent_anchors: Array[int] = []
var _reach_cache: Dictionary[int, int] = {}
var _last_bearing := INF
var _opening_group := true
var _remote := Vector4.ZERO  # x=wave, y=remaining, z=total, w=recovery
var _reveal_timer := 0.0
var _supplies_pending := false
var _beat_done := false
var _false_clearing_done := false
var _false_clearing_left := 0.0
var _clear_beat_left := 1.4
var _straggler_idle := 0.0
var _straggler_sig := Vector2(-1.0, 0.0)  # x=count, y=hp_sum
var _miniboss_spawned := false

func alive_count() -> int: return get_tree().get_nodes_in_group("enemies").size()
func alive_cap() -> int: return mini(60, roundi(max_alive * GameManager.enemy_alive_scale()))
func can_finish_wave() -> bool: return _spawns_complete() and alive_count() == 0 and _clear_beat_left <= 0.0
func _spawns_complete() -> bool: return _spawned >= _budget and _pending_copies == 0 and not _awaiting_miniboss()
func _awaiting_miniboss() -> bool: return _wave == 3 and not _miniboss_spawned
func _wave_budget(wave: int, scale: float) -> int: return roundi((18 + 8 * mini(wave, WeatherManager.FINAL_WAVE) + clampi(wave - WeatherManager.FINAL_WAVE, 0, 6) * 6) * scale)
func _find_net(net_id: int) -> EnemyBase: return _enemies_by_id.get(net_id)
func remaining() -> int: return (int(_remote.y) if int(_remote.x) == _wave else 0) if not Net.is_host() else (0 if GameManager.victory_locked else maxi(0, _budget - _spawned) + alive_count() + int(_awaiting_miniboss()))
func wave_total() -> int: return (int(_remote.z) if int(_remote.x) == _wave else 0) if not Net.is_host() else _budget + _extras + int(_awaiting_miniboss())
func recovery_time() -> float:
	if not Net.is_host(): return _remote.w if int(_remote.x) == _wave else 0.0
	var lim := _budget if _phase == WeatherManager.Phase.DOWNPOUR else ceili(_budget * 0.35)
	return maxf(0.0, _timer) if (_spawned < lim and _group.is_empty()) else 0.0

func _ready() -> void:
	add_to_group("enemy_spawner")
	WeatherManager.phase_changed.connect(_on_phase)

func _on_phase(phase: int, wave: int) -> void:
	if wave == _wave and phase == _phase: return
	var fresh := wave != _wave or phase == WeatherManager.Phase.CALM
	_phase = phase; _wave = wave
	if not Net.is_host(): return
	_clear_beat_left = 1.4; _straggler_idle = 0.0; _straggler_sig = Vector2(-1.0, 0.0); _reveal_timer = 0.0
	if _false_clearing_left > 0.0 and get_tree().get_nodes_in_group("boss").is_empty() and not GameManager.victory_locked:
		WeatherManager.set_intensity_override(-1.0)
	_false_clearing_left = 0.0
	if fresh:
		_spawned = 0; _extras = 0; _supplies_pending = true; _beat_done = false; _false_clearing_done = false; _miniboss_spawned = false
	_budget = _wave_budget(wave, GameManager.enemy_spawn_scale()) if (phase == WeatherManager.Phase.DRIZZLE or fresh) else _budget
	_group.clear(); _group_lanes.clear(); _opening_group = true
	_timer = 1.25 if phase == WeatherManager.Phase.DRIZZLE else 2.1; _sync_timers.y = 0.0

func _physics_process(delta: float) -> void:
	if not Net.is_host() or not GameManager.run_active or GameManager.finished: return
	if _false_clearing_left > 0.0:
		_false_clearing_left -= delta
		if _false_clearing_left <= 0.0 and get_tree().get_nodes_in_group("boss").is_empty(): WeatherManager.set_intensity_override(-1.0)
	if Net.is_online():
		_sync_timers -= Vector2(delta, delta)
		if _sync_timers.x <= 0.0: _sync_timers.x = 0.05; _push_enemies()
		if _sync_timers.y <= 0.0: _sync_timers.y = 0.28; Net.rpc_to_run(_sync_progress, [_wave, remaining(), wave_total(), recovery_time(), GameManager.endless_score])
	if _supplies_pending:
		var loot := RunLoot.find(get_tree())
		if loot: loot.clear_supplies()
		_supplies_pending = false
	if GameManager.victory_locked or (_phase != WeatherManager.Phase.DRIZZLE and _phase != WeatherManager.Phase.DOWNPOUR): return
	var scale := GameManager.enemy_spawn_scale()
	_budget = maxi(_spawned, _wave_budget(_wave, scale)) if _group.is_empty() else _budget
	var downpour := _phase == WeatherManager.Phase.DOWNPOUR
	_budget = mini(_budget, maxi(_spawned, ceili(_wave_budget(_wave, scale) * 0.5))) if (not GameManager.is_solo() and boss_fight()) else _budget
	var limit := _budget if downpour else ceili(_budget * 0.35)
	_timer -= delta
	if _timer <= 0.0 and _spawned < limit and alive_count() < alive_cap(): _spawn_group_member(limit, downpour)
	_tick_wave_events(delta, downpour)
	if downpour: _update_wave_end(delta)

func _tick_wave_events(delta: float, downpour: bool) -> void:
	if not _false_clearing_done and downpour and GameManager.has_mutation("false_clearing") and _spawned >= ceili(_budget * 0.35):
		_false_clearing_done = true
		if get_tree().get_nodes_in_group("boss").is_empty(): WeatherManager.set_intensity_override(0.05); _false_clearing_left = 6.5
		GameManager.show_banner("FALSE CLEARING", Color(0.549, 0.910, 1.0), 2.4)
		var at := _pick_single("enemy_spawn")
		var elite := _spawn_near(_scene_of(ELITE_ROSTER[clampi(_wave - 1, 0, 5)]), at, 0.0, true) if at != Vector3.INF else null
		if elite: _extras += 1; _warn_group(elite.global_position)
	var drop: SupplyStation = GameManager.crates.airdrop
	var drop_landed: bool = GameManager.crates.last_drop_position.is_finite() and (not is_instance_valid(drop) or drop.descent_left <= 0.0)
	if not _beat_done and ((_wave == 2 and drop_landed and _spawned >= 2) or (_wave != 2 and downpour and _spawned >= ceili(_budget * 0.5))):
		_beat_done = true; _run_beat(_wave)
	if downpour and _awaiting_miniboss() and _spawned >= ceili(_budget * 0.5):
		_miniboss_spawned = spawn_miniboss(_wave) != null
	_reveal_timer -= delta
	if _spawned >= _budget and alive_count() <= 5 and _reveal_timer <= 0.0:
		_reveal_timer = 1.0
		for node: Node in get_tree().get_nodes_in_group("enemies"):
			if node is Undertow: (node as Undertow).expose_for_cleanup()
			if node is EnemyBase: (node as EnemyBase).reveal(1.2)

func boss_fight() -> bool:
	for node: Node in get_tree().get_nodes_in_group("boss"):
		if node is Cumulus and not (node as Cumulus).dead: return true
	return false

func _spawn_group_member(limit: int, downpour: bool) -> void:
	if _group.is_empty() and not _plan_group(limit - _spawned, downpour):
		_timer = 1.0; return
	var kind: int = _group.pop_front()
	var lane_idx: int = _group_lanes.pop_front() if not _group_lanes.is_empty() else 0
	var puddle := _wet_puddle() if kind == Kind.UNDERTOW else null
	var enemy: EnemyBase = null
	if puddle:
		enemy = _spawn_near(_scene_of(kind), puddle.global_position, 0.0)
	elif lane_idx < _lanes.size():
		var lane := _refresh_lane(_lanes[lane_idx])
		if lane == null:
			_group.push_front(kind)
			_group_lanes.push_front(lane_idx)
			_timer = 1.0
			return
		enemy = _spawn_near(_scene_of(kind), lane.point, lane.spread)
		if enemy:
			enemy.lane = fposmod(lane.seed + lane.count * 0.618034, 1.0) * 2.0 - 1.0
			enemy.flank_side = (1 if lane.count % 2 == 0 else -1) if (kind in FLANKERS and _group_size >= 4 and randf() < 0.3) else 0
			lane.count += 1
	if enemy:
		_spawned += 1
		if not _group_warned: _group_warned = true; _warn_group(enemy.global_position)
		if puddle and enemy is Undertow: (enemy as Undertow).bind_puddle(puddle)
	_timer = 0.28 if not _group.is_empty() else ((maxf(2.7, downpour_breather - (_wave - 1) * 0.25) if downpour else drizzle_breather) + (1.6 if alive_count() > 7 else 0.0))

## Re-picks a lane whose origin became unfair. Null means a player is standing on it with no
## alternative, so the spawn waits a beat; occupied drains hand Gutters to the main walker lane.
func _refresh_lane(lane: Lane) -> Lane:
	var players := _living_players()
	if _origin_fair(lane.point, players, lane.hidden): return lane
	var repl := _pick_origins("drain_spawn" if lane.drain else "enemy_spawn", lane.drain, 1, PackedFloat32Array())
	if not repl.is_empty():
		lane.point = repl[0].point; lane.key = repl[0].key; lane.hidden = repl[0].hidden; lane.bearing = repl[0].bearing
		return lane
	if _distance_to_players(lane.point, players) >= SAFE_SPAWN_DISTANCE: return lane
	return _lanes[0] if (lane.drain and lane != _lanes[0]) else null

func _plan_group(slots: int, downpour: bool) -> bool:
	_group_warned = false; _group.clear(); _group_lanes.clear()
	var opener := _opening_group
	if opener:
		for k: int in WavePlan.opener(_wave, downpour):
			if _group.size() < slots: _group.append(k)
		_opening_group = false
	else:
		var squad := GameManager.player_count() - 1
		var size := mini(slots, clampi(4 + _wave + squad, 5, 12 + squad))
		var mix: Array[int] = []
		for w: Variant in WavePlan.weights(_wave, downpour): mix.append(int(w))
		var specials := 0
		while _group.size() < size:
			var kind := RNG.weighted_index(mix)
			_group.append(kind)
			if kind >= Kind.SLEET:
				specials += 1; mix[kind] = 0
				for s: int in (range(Kind.SLEET, mix.size()) if specials == 2 else []): mix[s] = 0
	_group_size = _group.size()
	if not _plan_lanes():
		_opening_group = _opening_group or opener; _group.clear(); return false
	return true

func _plan_lanes() -> bool:
	var gutters := 0
	for k: int in _group: gutters += int(k == Kind.GUTTER)
	var count := 3 if _group.size() >= 8 else (2 if _group.size() >= 4 else 1)
	_lanes = _pick_origins("enemy_spawn", false, maxi(1, count - int(gutters > 0 and count > 1)), PackedFloat32Array())
	if _lanes.is_empty(): return false
	var drain_idx := -1
	if gutters > 0:
		var taken := PackedFloat32Array()
		for l: Lane in _lanes: taken.append(l.bearing)
		var drains := _pick_origins("drain_spawn", true, 1, taken)
		if not drains.is_empty():
			drains[0].drain = true; _lanes.append(drains[0]); drain_idx = _lanes.size() - 1
	for l: Lane in _lanes:
		l.seed = randf()
		l.spread = 1.0 if l.drain else (4.2 if _group.size() - gutters >= 3 and randf() < 0.35 else 1.8)
	_last_bearing = _lanes[0].bearing
	var walkers := maxi(1, _lanes.size() - int(drain_idx >= 0))
	var next := randi() % walkers
	for k: int in _group:
		_group_lanes.append(drain_idx if (k == Kind.GUTTER and drain_idx >= 0) else next)
		next = (next + int(k != Kind.GUTTER or drain_idx < 0)) % walkers
	return true

func _pick_origins(group: String, include_puddles: bool, count: int, taken: PackedFloat32Array) -> Array[Lane]:
	var players := _living_players()
	var picks: Array[Lane] = []
	if players.is_empty(): return picks
	var center := Vector3.ZERO
	for pl: Player in players: center += pl.global_position
	center /= float(players.size())
	var anchors: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(group):
		if node is Node3D: anchors.append(node as Node3D)
	for node: Node in (get_tree().get_nodes_in_group("puddles") if include_puddles else []):
		if node is Puddle and (node as Puddle).can_spawn_gutter(): anchors.append(node as Node3D)
	var scored: Array[Lane] = []
	var furthest: Lane = null; var furthest_d := -1.0
	for a: Node3D in anchors:
		var pt := a.global_position; var near := _distance_to_players(pt, players)
		var c := Lane.new(); c.point = pt; c.key = a.get_instance_id()
		c.bearing = atan2(pt.x - center.x, pt.z - center.z); c.hidden = _hidden_from_players(pt, players)
		var rec := _recent_anchors.find(c.key)
		var gap := absf(wrapf(c.bearing - _last_bearing, -PI, PI)) if (taken.is_empty() and _last_bearing != INF) else PI
		for b: float in taken: gap = minf(gap, absf(wrapf(c.bearing - b, -PI, PI)))
		c.score = (10.0 if c.hidden else 0.0) + (2.0 - absf(near - 26.0) / 14.0 if near <= 45.0 else -(near - 45.0) / 4.0) \
			- ((1.2 + 0.9 * float(rec + 1)) if rec >= 0 else 0.0) + 2.0 * gap / PI + randf() * 1.6
		furthest = c if near > furthest_d else furthest; furthest_d = maxf(near, furthest_d)
		if _origin_clear(pt, players) and (c.hidden or near >= 28.0): scored.append(c)
	scored.sort_custom(func(a: Lane, b: Lane) -> bool: return a.score > b.score)
	for c: Lane in scored:
		if picks.size() >= count: break
		if not _reaches_squad(c, players): continue
		_recent_anchors.erase(c.key); _recent_anchors.append(c.key)
		if _recent_anchors.size() > 6: _recent_anchors.pop_front()
		picks.append(c)
	if picks.is_empty() and furthest and furthest_d >= SAFE_SPAWN_DISTANCE: picks.append(furthest)
	return picks

## Wave 2 ambush: the two fair drains closest (by distance) to the landed airdrop that can path to it,
## so the Gutters close on the crate from two sides; falls back to squad-relative drains.
func _ambush_origins() -> Array[Lane]:
	var players := _living_players()
	var target: Vector3 = GameManager.crates.last_drop_position
	var map := get_world_3d().navigation_map
	var picks: Array[Lane] = []
	for node: Node in (get_tree().get_nodes_in_group("drain_spawn") if target.is_finite() else []):
		var at := (node as Node3D).global_position
		if not _origin_clear(at, players): continue
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			var end := NavigationServer3D.map_get_closest_point(map, target)
			var path := NavigationServer3D.map_get_path(map, NavigationServer3D.map_get_closest_point(map, at), end, true)
			if path.is_empty() or path[-1].distance_squared_to(end) >= 1.0: continue
		var c := Lane.new()
		c.point = at
		c.key = node.get_instance_id()
		c.score = at.distance_to(target)
		picks.append(c)
	picks.sort_custom(func(a: Lane, b: Lane) -> bool: return a.score < b.score)
	if picks.size() > 1 and (picks[1].point.distance_to(picks[0].point) < 6.0 or picks[1].score > picks[0].score * 1.7 + 6.0): picks.resize(1)
	picks.resize(mini(picks.size(), 2))
	return picks if not picks.is_empty() else _pick_origins("drain_spawn", true, 2, PackedFloat32Array())

func _reaches_squad(cand: Lane, players: Array[Player]) -> bool:
	var now := Time.get_ticks_msec()
	var cached: int = _reach_cache.get(cand.key, 0)
	if cached != 0 and now - absi(cached) < 6000: return cached > 0
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0: return true
	var nearest: Player = players[0]
	for pl: Player in players: nearest = pl if pl.global_position.distance_squared_to(cand.point) < nearest.global_position.distance_squared_to(cand.point) else nearest
	var end := NavigationServer3D.map_get_closest_point(map, nearest.global_position)
	var path := NavigationServer3D.map_get_path(map, NavigationServer3D.map_get_closest_point(map, cand.point), end, true)
	var ok := not path.is_empty() and path[-1].distance_squared_to(end) < 1.0
	_reach_cache[cand.key] = now if ok else -now
	return ok

func _origin_clear(point: Vector3, players: Array[Player]) -> bool:
	for pl: Player in players:
		var gap := pl.global_position.distance_to(point)
		var f := Vector3(-pl.head.global_basis.z.x, 0.0, -pl.head.global_basis.z.z)
		var t := Vector3(point.x - pl.global_position.x, 0.0, point.z - pl.global_position.z)
		if gap < 12.0 or (gap < 18.0 and f.length_squared() > 0.001 and t.length_squared() > 0.001 and f.normalized().dot(t.normalized()) < -0.35):
			return false
	return true

func _origin_fair(point: Vector3, players: Array[Player], strict := true) -> bool:
	return players.is_empty() or (_origin_clear(point, players) and ((not strict and _distance_to_players(point, players) >= 28.0) or _hidden_from_players(point, players)))

func _pick_single(group: String, include_puddles := false) -> Vector3:
	var picks := _pick_origins(group, include_puddles, 1, PackedFloat32Array())
	return Vector3.INF if picks.is_empty() else picks[0].point

func _run_beat(wave: int) -> void:
	if _living_players().is_empty(): return
	if wave == 2:
		var origins := _ambush_origins()
		if origins.is_empty(): return
		GameManager.show_banner("GUTTER AMBUSH", Color(1.0, 0.765, 0.396), 2.0); _warn_group(origins[0].point)
		for i: int in 3 + ceili((GameManager.player_count() - 1) * 0.5):
			_extras += int(_spawn_near(gutter_scene, origins[i % origins.size()].point, 2.0) != null)
	elif wave > WeatherManager.FINAL_WAVE and WavePlan.modifier(wave) == WavePlan.HEAVY_WEATHER:
		var origin := _pick_single("enemy_spawn")
		if origin != Vector3.INF and _spawn_near(_scene_of(Kind.THUNDERHEAD), origin, 0.0):
			_extras += 1; _warn_group(origin)

func _spawn_near(scene: PackedScene, center: Vector3, spread: float, elite := false, miniboss_wave := 0) -> EnemyBase:
	if not Net.is_host() or alive_count() >= 60: return null
	var point := center + Vector3(randf_range(-spread, spread), 0.0, randf_range(-spread, spread))
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		point = NavigationServer3D.map_get_closest_point(map, point)
		if spread > 0.0:
			var origin := NavigationServer3D.map_get_closest_point(map, center)
			var players := _living_players()
			if absf(point.y - origin.y) > 1.0 or _distance_to_players(point, players) < SAFE_SPAWN_DISTANCE or (_hidden_from_players(origin, players) and not _hidden_from_players(point, players)):
				point = origin
	var where := point + Vector3(0.0, 0.15, 0.0)
	var enemy := _make(scene, where, false, 0, elite, miniboss_wave)
	if Net.is_online():
		Net.rpc_to_run(_spawn_enemy, [enemy.net_id, _kind_of(scene), where, false, elite, miniboss_wave] if miniboss_wave > 0 else [enemy.net_id, _kind_of(scene), where, false, elite])
	return enemy

func spawn_miniboss(wave: int) -> EnemyBase:
	var at := _pick_single("enemy_spawn") if Net.is_host() else Vector3.INF
	if at == Vector3.INF: return null
	var enemy := _spawn_near(gutter_scene if wave == 2 else (mister_scene if wave == 3 else drip_scene), at, 0.0, false, wave)
	if enemy:
		_extras += 1; _warn_group(enemy.global_position); Sound.play("storm_arrival", -6.0, 0.72)
		GameManager.show_banner(str(enemy.miniboss_name).to_upper(), Color(1.0, 0.337, 0.537), 3.2)
	return enemy

func _update_wave_end(delta: float) -> void:
	var enemies := get_tree().get_nodes_in_group("enemies")
	var players := _living_players()
	if not _spawns_complete() or enemies.is_empty() or enemies.size() > 2 or boss_fight() or players.is_empty():
		_clear_beat_left = maxf(0.0, _clear_beat_left - delta) if (_spawns_complete() and enemies.is_empty()) else 1.4
		_straggler_idle = 0.0; _straggler_sig = Vector2(-1.0, 0.0); return
	_clear_beat_left = 1.4
	var ids := PackedInt32Array(); var hp_sum := 0.0; var distant := true; var close := false
	for node: Node in enemies:
		var e := node as EnemyBase
		if e == null or e.is_elite or e.miniboss_wave > 0:
			_straggler_idle = 0.0; _straggler_sig = Vector2(-1.0, 0.0); return
		var d := _distance_to_players(e.global_position, players)
		distant = distant and d > 22.0; close = close or d <= 20.0; hp_sum += e.health; ids.append(e.net_id)
	var engaged := close or float(enemies.size()) != _straggler_sig.x or hp_sum < _straggler_sig.y - 0.01
	_straggler_sig = Vector2(float(enemies.size()), hp_sum)
	_straggler_idle = 0.0 if engaged else _straggler_idle + delta
	if distant and _straggler_idle >= 22.0:
		_straggler_idle = 0.0; _straggler_sig = Vector2(-1.0, 0.0)
		_retire_enemies(ids); Net.rpc_to_run(_retire_enemies, [ids])

func _unhandled_input(event: InputEvent) -> void:
	if not (OS.is_debug_build() and Net.is_host() and event is InputEventKey): return
	var key := event as InputEventKey
	if not key.pressed or key.echo: return
	if key.shift_pressed and key.keycode >= KEY_F3 and key.keycode <= KEY_F8:
		spawn(WEATHER_SCENES[key.keycode - KEY_F3]); get_viewport().set_input_as_handled(); return
	match key.keycode:
		KEY_F3: spawn(drip_scene)
		KEY_F4: spawn(gutter_scene)
		KEY_F5: spawn(mister_scene)

func spawn(scene: PackedScene) -> EnemyBase:
	if not Net.is_host() or GameManager.victory_locked: return null
	var kind := _kind_of(scene)
	var puddle := _wet_puddle() if kind == Kind.UNDERTOW else null
	var at := puddle.global_position if puddle else (_pick_single("drain_spawn", true) if kind == Kind.GUTTER else _pick_single("enemy_spawn"))
	at = _pick_single("enemy_spawn") if at == Vector3.INF else at
	if at == Vector3.INF: push_warning("No spawn point for %s" % scene.resource_path); return null
	for _i: int in (2 if kind == Kind.SLEET else 0): _spawn_near(scene, at, 2.4)
	var enemy := _spawn_near(scene, at, 0.0)
	if enemy and puddle and enemy is Undertow: (enemy as Undertow).bind_puddle(puddle)
	return enemy

func spawn_copy(enemy: EnemyBase, at: Vector3, small: bool) -> void:
	var scene := load(enemy.scene_file_path) as PackedScene if (Net.is_host() and alive_count() + _pending_copies < 60) else null
	if scene: _pending_copies += 1; _add_copy.call_deferred(scene, at, small)

func _add_copy(scene: PackedScene, at: Vector3, small: bool) -> void:
	_pending_copies -= 1
	if GameManager.victory_locked or GameManager.finished: return
	var map := get_world_3d().navigation_map
	at = NavigationServer3D.map_get_closest_point(map, at) + Vector3.UP * 0.15 if NavigationServer3D.map_get_iteration_id(map) > 0 else at
	var copy := _make(scene, at, small); _extras += 1
	if Net.is_online(): Net.rpc_to_run(_spawn_enemy, [copy.net_id, _kind_of(scene), at, small, false])

func _make(scene: PackedScene, at: Vector3, small: bool, forced_id := 0, elite := false, miniboss_wave := 0) -> EnemyBase:
	var kind_name := scene.resource_path.get_file().get_basename()
	if not _seen_types.has(kind_name): _seen_types[kind_name] = true; Perf.mark("first spawn " + kind_name)
	elif miniboss_wave > 0 or elite: Perf.mark(("spawn miniboss " if miniboss_wave > 0 else "spawn elite ") + kind_name)
	var enemy := scene.instantiate() as EnemyBase
	enemy.is_small = small; enemy.is_elite = elite; enemy.miniboss_wave = miniboss_wave
	enemy.net_id = forced_id if forced_id > 0 else _next_net_id
	_next_net_id += int(forced_id <= 0)
	enemy.position = to_local(at); add_child(enemy, true)
	var id := enemy.net_id; _enemies_by_id[id] = enemy
	enemy.tree_exiting.connect(func() -> void: _enemies_by_id.erase(id))
	if elite or miniboss_wave > 0: enemy.reveal(10.0)
	return enemy

func _kind_of(scene: PackedScene) -> int:
	var p := scene.resource_path
	if p == gutter_scene.resource_path or p == mister_scene.resource_path: return Kind.GUTTER if p == gutter_scene.resource_path else Kind.MISTER
	for i: int in WEATHER_SCENES.size():
		if p == WEATHER_SCENES[i].resource_path: return i + Kind.SLEET
	return Kind.DRIP

func _scene_of(kind: int) -> PackedScene:
	return drip_scene if kind == Kind.DRIP else (gutter_scene if kind == Kind.GUTTER else (mister_scene if kind == Kind.MISTER else WEATHER_SCENES[kind - Kind.SLEET]))

func _wet_puddle() -> Node3D:
	var players := _living_players()
	if players.is_empty(): return null
	var claimed: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		if node is Undertow and is_instance_valid((node as Undertow)._puddle): claimed.append((node as Undertow)._puddle)
	var out: Array[Node3D] = []; var map := get_world_3d().navigation_map
	for node: Node in get_tree().get_nodes_in_group("puddles"):
		var p := node as Puddle
		var near := _distance_to_players(p.global_position, players) if p else 0.0
		if p and p.radius() > 0.25 and p not in claimed and near >= 6.5 and near <= 42.0 and NavigationServer3D.map_get_closest_point(map, p.global_position).distance_to(p.global_position) <= 1.05:
			out.append(p)
	return out.pick_random() if not out.is_empty() else null

func _living_players() -> Array[Player]:
	var out: Array[Player] = []
	for pl: Player in GameManager.players():
		if pl.state == "ok": out.append(pl)
	return out

func _distance_to_players(point: Vector3, players: Array[Player]) -> float:
	var best := INF
	for pl: Player in players: best = minf(best, pl.global_position.distance_to(point))
	return best

func _hidden_from_players(point: Vector3, players: Array[Player]) -> bool:
	var space := get_world_3d().direct_space_state
	for pl: Player in players:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(pl.head.global_position, point + Vector3.UP * 1.35, 1)).is_empty(): return false
	return true

func _warn_group(at: Vector3) -> void:
	group_incoming.emit(at)
	if Net.is_online(): Net.rpc_to_run(_receive_group_warning, [at])

@rpc("authority", "call_remote", "reliable")
func _receive_group_warning(at: Vector3) -> void: group_incoming.emit(at)

@rpc("authority", "call_remote", "reliable")
func _retire_enemies(ids: PackedInt32Array) -> void:
	for id: int in ids:
		var e := _find_net(id)
		if e and not e.is_queued_for_deletion():
			ShotFX.puff(self, e.global_position + Vector3.UP * 0.85, Color(0.43, 0.86, 0.46, 0.62), 0.42, 0.5)
			e.remove_from_group("enemies"); e.queue_free()

@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_progress(wave: int, left: int, total: int, recovery: float, score: int) -> void:
	_remote = Vector4(wave, left, total, recovery); GameManager.endless_score = score

func spawn_drop(at: Vector3, kind := "ammo", expires := 35.0) -> void:
	var loot := RunLoot.find(get_tree())
	if Net.is_host() and loot: loot.spawn_pickup(null, at, kind, maxf(expires, 45.0) if kind.begins_with("scrap") else expires)

@rpc("authority", "call_remote", "reliable")
func _spawn_enemy(net_id: int, kind: int, at: Vector3, small: bool, elite := false, miniboss_wave := 0) -> void:
	if _find_net(net_id) == null: _make(_scene_of(kind), at, small, net_id, elite, miniboss_wave)

func sync_to_peer(peer: int) -> void:
	if not Net.is_host(): return
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as EnemyBase
		if e == null or e.is_queued_for_deletion(): continue
		_spawn_enemy.rpc_id(peer, e.net_id, _kind_of(load(e.scene_file_path) as PackedScene), e.global_position, e.is_small, e.is_elite, e.miniboss_wave)
		if e is Undertow: (e as Undertow).sync_tells(peer)
	_sync_progress.rpc_id(peer, _wave, remaining(), wave_total(), recovery_time(), GameManager.endless_score)

func notify_impacts(rows: Array) -> void: Net.rpc_to_run(_enemy_impacts, [rows])
@rpc("authority", "call_remote", "unreliable")
func _enemy_impacts(rows: Array) -> void:
	for row: Variant in rows:
		var e := _find_net(int(row[0]))
		if e: e.impact_reaction.emit(row[1] as Vector3, bool(row[2]))

func notify_miniboss_hp(net_id: int, hp: float, max_hp: float) -> void: Net.rpc_to_run(_sync_miniboss_hp, [net_id, hp, max_hp])
@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_miniboss_hp(net_id: int, hp: float, max_hp: float) -> void:
	var e := _find_net(net_id)
	if e: e.health = hp; e.max_health = max_hp

func notify_tell(net_id: int, cue: String, duration: float, volume: float) -> void: Net.rpc_to_run(_play_enemy_tell, [net_id, cue, duration, volume])
@rpc("authority", "call_remote", "reliable")
func _play_enemy_tell(net_id: int, cue: String, duration: float, volume: float) -> void:
	var e := _find_net(net_id)
	if e: e.play_tell(cue, duration, volume)

func notify_molt(net_id: int) -> void: Net.rpc_to_run(_play_enemy_molt, [net_id])
@rpc("authority", "call_remote", "reliable")
func _play_enemy_molt(net_id: int) -> void:
	var e := _find_net(net_id)
	if e: e.play_molt()

func notify_despawn(enemy: EnemyBase, drops: Array, throw_vec := Vector3.ZERO, critical := false) -> void:
	if Net.thin_server: Net.thin_server.record_kill(enemy)
	if Net.is_host() and Net.is_online(): Net.rpc_to_run(_despawn_enemy, [enemy.net_id, drops, enemy.global_position, throw_vec, critical])

@rpc("authority", "call_remote", "reliable")
func _despawn_enemy(net_id: int, drops: Array, at: Vector3, throw_vec: Vector3, critical: bool) -> void:
	var e := _find_net(net_id)
	var pos := e.global_position if e else at
	EnemyBase.spawn_death_fragments(self, pos, throw_vec, critical); Sound.play_at("enemy_death", pos)
	if e: e.make_corpse(throw_vec); e.remove_from_group("enemies"); e.queue_free()

func _push_enemies() -> void:
	var ids := PackedInt32Array(); var places := PackedVector3Array(); var yaws := PackedFloat32Array()
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as EnemyBase
		if e and e.is_inside_tree(): ids.append(e.net_id); places.append(e.global_position); yaws.append(e.rotation.y)
	if not ids.is_empty(): Net.rpc_to_run(_sync_enemies, [ids, places, yaws])

@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_enemies(ids: PackedInt32Array, places: PackedVector3Array, yaws: PackedFloat32Array) -> void:
	for i: int in ids.size():
		var e := _find_net(ids[i])
		if e: e.set_net_state(places[i], yaws[i])
