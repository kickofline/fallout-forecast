extends Node
## First-run training: teaches the core loop (acid rain drains the suit while
## you are exposed; cover and decon showers fix it) without tutorial text.
## main.gd adds this as "Onboarding" on every peer that has a local player.
##
## Each beat runs locally on this client until Settings marks it learned
## (Settings.onboarding_learned, cleared by Settings > REPLAY TRAINING):
## - storm:  the first time the local player stands in the rain during wave 1
##           (from the first Drizzle on), an emergency-broadcast siren plays
##           over ducked music, then Dispatch "seek_cover" fires and the compass
##           pulses the nearest reachable cover until the player is under it,
##           then Dispatch "cover_ok". Learned on reaching cover.
## - decon:  the first time the suit drops below 50% in a run, a hiss plays,
##           Dispatch "decon_hint" fires and the compass pulses the nearest
##           reachable decon shower. Learned when the player uses a shower.
## - puddle: the first time the player stands in an acid puddle while it
##           rains, Dispatch "puddle_hint" fires. Learned at once.
##
## Weather and balance stay host-authoritative. The only balance change is
## offline solo for a player who hasn't learned the storm beat: wave 1 drains
## the suit at GameManager.GENTLE_FIRST_STORM_DRAIN. Online runs (co-op or a
## dedicated server) are never changed, and nothing here crosses the network.
##
## Run measures for Telemetry's run_end live in `stats` (see game/telemetry.gd).

const SIREN := "eas_siren"
const SIREN_SECONDS := 3.0
const HISS := "decon_hiss"
## Roof-cover search: a grid around the player snapped to the navmesh.
const SCAN_RADIUS := 32.0
const SCAN_STEP := 2.5
## Path-check at most this many of the straight-line-nearest candidates.
const PATH_CHECKS := 10
const RETARGET_SECONDS := 2.0
const RETARGET_MOVE := 3.0
const SHELTER_LAYER := 1 << 3
const PUDDLE_LAYER := 1 << 4
const DECON_REACH := 5.0
## A suit refill and a decon charge spent this close together = a shower used.
const DECON_MATCH_MS := 2500

## Some beat was still unlearned when the run began.
var first_run := false
var stats := {}
## Current compass targets (Vector3.INF = none).
var shelter_target := Vector3.INF
var decon_target := Vector3.INF
var storm_stage := ""
var decon_stage := ""

var _shelter_marker: Node3D
var _decon_marker: Node3D
var _siren_left := 0.0
var _siren_ms := 0
var _retarget_left := 0.0
var _decon_retarget_left := 0.0
var _retarget_from := Vector3.INF
var _last_suit := -1.0
var _below_25 := false
var _refill_ms := -100000
var _charge_drop_ms := -100000
var _decon_seen := false
var _last_charges := -1


func _ready() -> void:
	if Net.dedicated:
		queue_free()
		return
	first_run = not Settings.onboarding_done
	stats = {
		"first_run": first_run,
		"siren": false,
		"drizzle1_exposed_s": 0.0,
		"wave1_suit_lost": 0.0,
		"siren_to_shelter_s": -1.0,
		"decon_used": false,
		"decon_before_25": false,
	}
	Telemetry.set_onboarding(stats)
	GameManager.gentle_first_storm = not Net.is_online() and not Settings.has_learned("storm")
	_shelter_marker = _marker("ShelterBlip", "shelter", BroadcastUI.HELMET_ACID)
	_decon_marker = _marker("DeconBlip", "shower", Color("#66dfda"))
	WeatherManager.phase_changed.connect(_on_phase_changed)
	GameManager.decon_changed.connect(_on_decon_changed)
	_last_charges = GameManager.decon_charges


func _exit_tree() -> void:
	GameManager.gentle_first_storm = false


func _marker(marker_name: String, icon: String, color: Color) -> Node3D:
	var marker := Node3D.new()
	marker.name = marker_name
	marker.set_meta("compass_icon", icon)
	marker.set_meta("compass_color", color)
	marker.set_meta("compass_pulse", true)
	add_child(marker)
	return marker


func _show(marker: Node3D, at: Vector3) -> void:
	if at == Vector3.INF:
		_hide(marker)
		return
	marker.global_position = at + Vector3.UP
	if not marker.is_in_group("compass_marker"):
		marker.add_to_group("compass_marker")


func _hide(marker: Node3D) -> void:
	if marker.is_in_group("compass_marker"):
		marker.remove_from_group("compass_marker")


func _on_phase_changed(phase: int, wave: int) -> void:
	if phase == WeatherManager.Phase.DRIZZLE and wave == 1 and storm_stage == "" \
			and not Settings.has_learned("storm"):
		storm_stage = "armed"
	elif phase in [WeatherManager.Phase.CLEARING, WeatherManager.Phase.CALM] and storm_stage in ["armed", "siren", "seek"]:
		# Wave 1's storm is over without reaching cover: try again next run.
		storm_stage = "missed"
		shelter_target = Vector3.INF
		_hide(_shelter_marker)


func _on_decon_changed(charges: int) -> void:
	if _last_charges >= 0 and charges < _last_charges:
		_charge_drop_ms = Time.get_ticks_msec()
		_check_decon_used()
	_last_charges = charges


func _process(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("local_player") as Player
	if player == null or not GameManager.run_active:
		return
	var ok := player.state == "ok"
	var hazard := player.acid_hazard() if ok else ""
	var wave := WeatherManager.wave
	if wave == 1 and WeatherManager.phase == WeatherManager.Phase.DRIZZLE and hazard == "rain":
		stats.drizzle1_exposed_s = float(stats.drizzle1_exposed_s) + delta
	_track_suit(player, wave)
	_storm_beat(player, delta, hazard)
	_decon_beat(player, delta)
	if ok and player.in_puddle and WeatherManager.is_raining() and not Settings.has_learned("puddle"):
		Dispatch.cue(&"puddle_hint")
		Settings.learn("puddle")


func _track_suit(player: Player, wave: int) -> void:
	var suit := player.suit_integrity
	if _last_suit >= 0.0:
		if suit < _last_suit and wave == 1:
			stats.wave1_suit_lost = float(stats.wave1_suit_lost) + (_last_suit - suit)
		if suit >= 99.0 and _last_suit < 95.0 and _near_shower(player):
			_refill_ms = Time.get_ticks_msec()
			_check_decon_used()
	if suit < 25.0:
		_below_25 = true
	_last_suit = suit


func _near_shower(player: Player) -> bool:
	for shower in get_tree().get_nodes_in_group("decon_shower"):
		if shower is Node3D and (shower as Node3D).global_position.distance_to(player.global_position) <= DECON_REACH:
			return true
	return false


## The suit refilled by a shower and a shared decon charge went down together.
func _check_decon_used() -> void:
	if absi(_refill_ms - _charge_drop_ms) > DECON_MATCH_MS:
		return
	_refill_ms = -100000
	_charge_drop_ms = -100000
	if not _decon_seen:
		_decon_seen = true
		stats.decon_used = true
		stats.decon_before_25 = not _below_25
	if decon_stage == "hint":
		decon_stage = "done"
		decon_target = Vector3.INF
		_hide(_decon_marker)
		Settings.learn("decon")


# ------------------------------------------------------------------ storm beat
func _storm_beat(player: Player, delta: float, hazard: String) -> void:
	var covered := player.sheltered or hazard == "shelter"
	match storm_stage:
		"armed":
			if hazard == "rain" and WeatherManager.wave == 1:
				storm_stage = "siren"
				stats.siren = true
				_siren_ms = Time.get_ticks_msec()
				_siren_left = SIREN_SECONDS
				Sound.play(SIREN, -7.0)
				Juice.duck_music(-14.0, SIREN_SECONDS + 0.6)
				_retarget(player, true)
		"siren":
			_siren_left -= delta
			if covered:
				_cover_reached()
			elif _siren_left <= 0.0:
				storm_stage = "seek"
				_retarget(player, true)
				Dispatch.cue(&"seek_cover", {"target": shelter_target})
				_show(_shelter_marker, shelter_target)
		"seek":
			if covered:
				_cover_reached()
				return
			_retarget_left -= delta
			if _retarget_left <= 0.0:
				_retarget(player, false)
				_show(_shelter_marker, shelter_target)


func _cover_reached() -> void:
	storm_stage = "done"
	stats.siren_to_shelter_s = snappedf((Time.get_ticks_msec() - _siren_ms) / 1000.0, 0.1)
	shelter_target = Vector3.INF
	_hide(_shelter_marker)
	Dispatch.cue(&"cover_ok")
	Settings.learn("storm")


func _retarget(player: Player, force: bool) -> void:
	_retarget_left = RETARGET_SECONDS
	if not force and shelter_target != Vector3.INF and _retarget_from != Vector3.INF \
			and player.global_position.distance_to(_retarget_from) < RETARGET_MOVE:
		return
	_retarget_from = player.global_position
	var found := nearest_cover(player)
	if found != Vector3.INF or shelter_target == Vector3.INF:
		shelter_target = found


# ------------------------------------------------------------------ decon beat
func _decon_beat(player: Player, delta: float) -> void:
	match decon_stage:
		"":
			if player.state == "ok" and player.suit_integrity < 50.0 and not Settings.has_learned("decon"):
				decon_stage = "hint"
				decon_target = nearest_shower(player)
				Sound.play(HISS, -9.0)
				Dispatch.cue(&"decon_hint", {"target": decon_target})
				_show(_decon_marker, decon_target)
				_decon_retarget_left = RETARGET_SECONDS
		"hint":
			_decon_retarget_left -= delta
			if _decon_retarget_left <= 0.0:
				_decon_retarget_left = RETARGET_SECONDS
				var at := nearest_shower(player)
				if at != Vector3.INF:
					decon_target = at
			# Hidden while the suit is full anyway (e.g. a Suit Patch) or the
			# player is down; it comes back if the suit drains again.
			if player.state == "ok" and player.suit_integrity < 95.0:
				_show(_decon_marker, decon_target)
			else:
				_hide(_decon_marker)


# ------------------------------------------------------------------ search
## Nearest point the player can walk to and stand under cover: shelter-group
## areas and anything with a roof overhead (the same upward ray the player's
## RoofCheck casts), ranked by navmesh path length. Vector3.INF if none.
func nearest_cover(player: Player) -> Vector3:
	var map := player.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return Vector3.INF
	var space := player.get_world_3d().direct_space_state
	var origin := player.global_position
	var seen := {}
	var candidates: Array[Vector3] = []
	for node in get_tree().get_nodes_in_group("shelter"):
		if not node is Area3D:
			continue
		for shape in (node as Node).find_children("*", "CollisionShape3D", true, false):
			var at := NavigationServer3D.map_get_closest_point(map, (shape as Node3D).global_position)
			_add_candidate(space, at, seen, candidates)
	var steps := int(SCAN_RADIUS / SCAN_STEP)
	for ix in range(-steps, steps + 1):
		for iz in range(-steps, steps + 1):
			var offset := Vector3(ix * SCAN_STEP, 0.0, iz * SCAN_STEP)
			if offset.length() > SCAN_RADIUS:
				continue
			_add_candidate(space, NavigationServer3D.map_get_closest_point(map, origin + offset), seen, candidates)
	candidates.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(origin) < b.distance_squared_to(origin))
	var start := NavigationServer3D.map_get_closest_point(map, origin)
	var best := Vector3.INF
	var best_length := INF
	for i in mini(candidates.size(), PATH_CHECKS):
		var length := path_length(map, start, candidates[i])
		if length < best_length:
			best_length = length
			best = candidates[i]
	return best


## Navmesh path length from `from` to `to`, or INF when the path can't get there.
static func path_length(map: RID, from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	if path.is_empty() or path[path.size() - 1].distance_to(to) > 0.8:
		return INF
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	return length


func _add_candidate(space: PhysicsDirectSpaceState3D, at: Vector3, seen: Dictionary, out: Array[Vector3]) -> void:
	var key := Vector3i(roundi(at.x), roundi(at.y), roundi(at.z))
	if seen.has(key):
		return
	seen[key] = true
	if is_covered(space, at):
		out.append(at)


## A player standing at `at` (feet) would count as sheltered and dry.
static func is_covered(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var point := PhysicsPointQueryParameters3D.new()
	point.collide_with_areas = true
	point.collide_with_bodies = false
	point.collision_mask = PUDDLE_LAYER
	point.position = at + Vector3.UP * 0.05
	if not space.intersect_point(point, 1).is_empty():
		return false
	point.collision_mask = SHELTER_LAYER
	point.position = at + Vector3.UP * 1.6
	if not space.intersect_point(point, 1).is_empty():
		return true
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.UP * 41.0, Player.WORLD_LAYER)
	return not space.intersect_ray(ray).is_empty()


## Nearest decon shower by walking distance (straight line if no navmesh).
func nearest_shower(player: Player) -> Vector3:
	var map := player.get_world_3d().navigation_map
	var navigable := NavigationServer3D.map_get_iteration_id(map) != 0
	var start := NavigationServer3D.map_get_closest_point(map, player.global_position) if navigable else player.global_position
	var best := Vector3.INF
	var best_length := INF
	for node in get_tree().get_nodes_in_group("decon_shower"):
		if not node is Node3D:
			continue
		var at := (node as Node3D).global_position
		var length := player.global_position.distance_to(at)
		if navigable:
			var stand := NavigationServer3D.map_get_closest_point(map, at)
			length = path_length(map, start, stand)
			if length == INF:
				continue
		if length < best_length:
			best_length = length
			best = at
	return best
