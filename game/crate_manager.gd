extends Node
## Weather Service vending and airdrop inventory.

const STATION_TABLE := preload("res://crates/loot_table.tres")
const NORMAL_GUN_BAY := 0
const SPECIAL_GUN_BAY := 1
const VENDING_POOLS := [
	["pump_shotgun", "spray_rifle", "nail_driver", "rock_salt", "hunting_rifle", "pressure_washer"],
	["harpoon", "leaf_blower", "flare_launcher", "battery_zapper",
		"boombox_launcher", "leaky_nailgun", "lucky_penny_revolver"],
	["frag", "shield_dome", "umbrella", "bleach_bomb", "bait_radio", "lightning_rod"],
	["med_tin", "suit_patch"],
]
const VENDING_PRICES := [11, 18, 6, 6]
## Two regular scrap pickups buy a Tuned primary during the first intermission.
const WAVE_TWO_PRIMARY_PRICE := 10
const VENDING_LEGENDARY_CHANCE := 0.05
## Seconds into Calm before the between-wave drop launches (after the wave-clear call).
const DROP_LAUNCH_DELAY := 2.0
const EARLY_VENDING_POOLS := [
	["pump_shotgun", "spray_rifle", "nail_driver", "rock_salt", "hunting_rifle", "pressure_washer"],
	["harpoon", "leaf_blower", "battery_zapper"],
	["frag", "shield_dome", "umbrella", "lightning_rod"],
	["med_tin", "suit_patch"],
]

var loot: LootTable = STATION_TABLE
var stations: Dictionary = {}
var airdrop: SupplyStation
var last_drop_position := Vector3.INF
var _holds: Dictionary = {}
var _offer_serial := 0
var _vending_rng := RandomNumberGenerator.new()
var _run := 0
var _drop_wave := 0
var _launched_wave := 0
var _pending_drop := false
var _retry_drop_at := 0.0
## Wave whose between-wave drop launches at _launch_drop_at (0 = none queued).
var _launch_wave := 0
var _launch_drop_at := 0.0
var _clock := 0.0

func begin_run() -> void:
	var registry := RunLoot.find(get_tree())
	_run = registry.run_id
	_stations_from_markers(registry)
	_holds.clear()
	_offer_serial = 0
	_drop_wave = 0
	_launched_wave = 0
	last_drop_position = Vector3.INF
	_pending_drop = false
	_retry_drop_at = 0.0
	_launch_wave = 0
	_launch_drop_at = 0.0
	_clock = 0.0
	if is_instance_valid(airdrop):
		airdrop.queue_free()
	airdrop = null

func _stations_from_markers(registry: RunLoot) -> void:
	for key: String in stations.keys():
		var old: Variant = stations[key]
		if is_instance_valid(old):
			(old as Node).queue_free()
	stations.clear()
	for marker: Marker3D in get_tree().get_nodes_in_group("crate_station"):
		var station := SupplyStation.new()
		station.key = str(marker.name)
		station.name = marker.name
		registry.add_child(station)
		station.global_transform = marker.global_transform
		stations[station.key] = station

func _physics_process(delta: float) -> void:
	if not Net.is_host() or not GameManager.run_active or GameManager.finished:
		return
	_clock += delta
	if _launch_wave == WeatherManager.wave and _clock >= _launch_drop_at:
		_launch_drop()
	# Drops land during Calm; Drizzle is a fallback if the navmesh wasn't ready.
	if _pending_drop and _clock >= _retry_drop_at and WeatherManager.phase in [WeatherManager.Phase.CALM,
			WeatherManager.Phase.MUTATION_ROLL, WeatherManager.Phase.DRIZZLE]:
		_try_spawn_airdrop()
	for key: int in _holds.keys():
		var hold: Dictionary = _holds[key]
		if _clock - hold.start > 2.5 or not _valid(GameManager.player_for_peer(key), hold.station, hold.mode):
			_holds.erase(key)

func start_calm() -> void:
	if not Net.is_host() or _drop_wave == WeatherManager.wave:
		return
	_drop_wave = WeatherManager.wave
	last_drop_position = Vector3.INF
	for key: String in stations.keys():
		var station: Variant = stations[key]
		if is_instance_valid(station):
			_restock(station as SupplyStation)
	# Wave 1 Calm is starter-pick time; every later Calm gets a between-wave drop.
	# It launches a beat into Calm so its call never lands on the wave-clear line.
	if WeatherManager.wave < 2 or _launched_wave == WeatherManager.wave:
		return
	_launch_wave = WeatherManager.wave
	_launch_drop_at = _clock + DROP_LAUNCH_DELAY

func _launch_drop() -> void:
	_launch_wave = 0
	if _launched_wave == WeatherManager.wave or WeatherManager.phase not in [WeatherManager.Phase.CALM,
			WeatherManager.Phase.MUTATION_ROLL, WeatherManager.Phase.DRIZZLE]:
		return
	if is_instance_valid(airdrop) and not airdrop.opened:
		_remove_drop(_run, false)
		Net.rpc_to_run(_remove_drop, [_run, false])
	var banner: Array = _drop_banner(WeatherManager.wave)
	GameManager.show_banner(banner[0], banner[1], 3.2)
	_airdrop_cue()
	Net.rpc_to_run(_announce_drop, [_run])
	_pending_drop = true
	_try_spawn_airdrop()

func _drop_banner(wave: int) -> Array:
	match LootTable.airdrop_grade(wave):
		0:
			return ["SURPLUS SUPPLY DROP INBOUND", BroadcastUI.PAPER.lerp(Color("#ffc365"), 0.35)]
		1:
			return ["TUNED SUPPLY DROP INBOUND", BroadcastUI.CYAN]
		2:
			return ["OVERCLOCKED SUPPLY DROP INBOUND", Color("#ffc365")]
		_:
			return ["APEX SUPPLY DROP INBOUND", Color("#ff884d")]

## The between-wave drop stays through the wave if unopened; this only
## retries a Calm launch that couldn't find a landing spot yet.
func start_drizzle() -> void:
	if not Net.is_host():
		return
	if _launch_wave == WeatherManager.wave:
		_launch_drop()
	elif _pending_drop and _launched_wave != WeatherManager.wave:
		_try_spawn_airdrop()

func _try_spawn_airdrop() -> void:
	_retry_drop_at = _clock + 0.5
	var at := _drop_point()
	if at == Vector3.INF:
		return
	_pending_drop = false
	_launched_wave = WeatherManager.wave
	last_drop_position = at
	Perf.mark("crates spawn wave %d" % WeatherManager.wave)
	_make_airdrop(at, SupplyStation.DESCENT)
	Net.rpc_to_run(_airdrop_spawn, [_run, at, SupplyStation.DESCENT])

func end_wave() -> void:
	_pending_drop = false
	_launch_wave = 0
	if is_instance_valid(airdrop) and not airdrop.opened:
		_remove_drop(_run, false)
		Net.rpc_to_run(_remove_drop, [_run, false])

func _drop_point() -> Vector3:
	var registry := RunLoot.find(get_tree())
	var map := registry.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return Vector3.INF
	var all_players := GameManager.players().filter(func(p): return p.state == "ok")
	if all_players.is_empty():
		return Vector3.INF
	var centroid := Vector3.ZERO
	var origins := PackedVector3Array()
	var nav_origins := PackedVector3Array()
	for player: Node3D in all_players:
		var at := player.global_position
		centroid += at
		origins.append(at)
		nav_origins.append(NavigationServer3D.map_get_closest_point(map, at))
	centroid /= float(all_players.size())
	var space := registry.get_world_3d().direct_space_state
	var shelter := PhysicsPointQueryParameters3D.new()
	shelter.collision_mask = 1 << 3
	shelter.collide_with_bodies = false
	shelter.collide_with_areas = true

	var best := Vector3.INF
	var best_score := INF
	var fallback := Vector3.INF
	var fallback_score := INF

	# Build candidates: curated crate_spawn markers plus open-sky rings around active players.
	var candidates := PackedVector3Array()
	for marker: Node3D in get_tree().get_nodes_in_group("crate_spawn"):
		candidates.append(marker.global_position)
	var curated_count := candidates.size()
	var anchors: Array[Vector3] = [centroid]
	for at: Vector3 in origins:
		if at.distance_to(centroid) > 6.0:
			anchors.append(at)
	for anchor: Vector3 in anchors:
		for radius: float in [9.0, 13.0, 17.0, 22.0]:
			for step in 12:
				var angle := float(step) * TAU / 12.0 + 0.25 * radius
				var probe := anchor + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
				candidates.append(probe)

	var showers := get_tree().get_nodes_in_group("decon_shower")

	for index in candidates.size():
		var raw := candidates[index]
		var curated := index < curated_count
		var at := NavigationServer3D.map_get_closest_point(map, raw)
		if at.distance_to(raw) > (2.5 if curated else 3.5):
			continue
		var too_close := false
		for origin: Vector3 in origins:
			if Vector2(at.x - origin.x, at.z - origin.z).length_squared() < 5.5 * 5.5:
				too_close = true
				break
		if too_close:
			continue
		var blocked_fixture := false
		for station: SupplyStation in stations.values():
			if is_instance_valid(station) and at.distance_to(station.global_position) < 4.8:
				blocked_fixture = true
				break
		if not blocked_fixture:
			for shower: Node3D in showers:
				if is_instance_valid(shower) and at.distance_to(shower.global_position) < 4.2:
					blocked_fixture = true
					break
		if blocked_fixture:
			continue
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at - Vector3.UP * 2.0, 1))
		if floor_hit.is_empty() or (floor_hit.normal as Vector3).y < 0.88:
			continue
		var ground: Vector3 = floor_hit.position
		if not _open_sky_footprint(space, shelter, ground, 2.0):
			continue
		var clearance := _horizontal_clearance(space, ground, 5.0)
		if clearance < 1.8:
			continue
		var nearest_route := INF
		for player_index in origins.size():
			var route := NavigationServer3D.map_get_path(map, nav_origins[player_index], at, true)
			if route.is_empty() or route[-1].distance_to(at) > 0.9:
				continue
			var length := origins[player_index].distance_to(route[0])
			for i in range(1, route.size()):
				length += route[i - 1].distance_to(route[i])
			nearest_route = minf(nearest_route, length)
		if not is_finite(nearest_route):
			continue
		# Strongly prefer wide-open ground (streets, intersections, plazas, clearings)
		# well away from buildings, awnings, cars, and props.
		var score := absf(nearest_route - 13.0) * 0.8 + maxf(0.0, at.distance_to(centroid) - 18.0) * 0.35 - minf(clearance, 5.0) * 2.2
		if curated and nearest_route <= 22.0:
			score -= 1.5
		if clearance >= 3.0:
			if score < best_score:
				best_score = score
				best = ground
		elif score < fallback_score:
			fallback_score = score
			fallback = ground
	return best if best != Vector3.INF else fallback


## Verify center and perimeter ring have completely open sky (no roofs/awnings/branches)
## and sit outside any shelter Area3D footprint.
func _open_sky_footprint(space: PhysicsDirectSpaceState3D, shelter: PhysicsPointQueryParameters3D, ground: Vector3, ring_r: float) -> bool:
	var probes: Array[Vector3] = [ground]
	for step in 6:
		var a := float(step) * TAU / 6.0
		probes.append(ground + Vector3(cos(a) * ring_r, 0.0, sin(a) * ring_r))
	for p: Vector3 in probes:
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.UP * 45.0, 1)).is_empty():
			return false
		shelter.position = p + Vector3.UP * 1.5
		if not space.intersect_point(shelter, 1).is_empty():
			return false
	return true


## Measure the minimum horizontal distance from `ground` to any static building, wall,
## vehicle, or world prop on layer 1 across 12 bearings and 3 heights.
func _horizontal_clearance(space: PhysicsDirectSpaceState3D, ground: Vector3, max_dist: float) -> float:
	var min_d := max_dist
	for y_off: float in [0.45, 1.25, 2.3]:
		var origin := ground + Vector3.UP * y_off
		for step in 12:
			var a := float(step) * TAU / 12.0
			var target := origin + Vector3(cos(a) * max_dist, 0.0, sin(a) * max_dist)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, target, 1))
			if not hit.is_empty():
				min_d = minf(min_d, origin.distance_to(hit.position as Vector3))
				if min_d < 1.8:
					return min_d
	return min_d

func _make_airdrop(at: Vector3, descent: float) -> void:
	if is_instance_valid(airdrop):
		airdrop.queue_free()
		airdrop = null
	var registry := RunLoot.find(get_tree())
	var drop := SupplyStation.new()
	drop.name = "Airdrop"
	drop.key = "Airdrop"
	drop.is_drop = true
	drop.descent_left = descent
	drop.position = registry.to_local(at)
	registry.add_child(drop)
	airdrop = drop

@rpc("authority", "call_remote", "reliable")
func _airdrop_spawn(run: int, at: Vector3, descent: float) -> void:
	if run == _run:
		_make_airdrop(at, descent)

func _airdrop_cue() -> void:
	if not Net.dedicated:
		Sound.play("gun_supply_drop", -8.0)

@rpc("authority", "call_remote", "reliable")
func _announce_drop(run: int) -> void:
	if run == _run:
		_airdrop_cue()

@rpc("authority", "call_remote", "reliable")
func _remove_drop(run: int, opened: bool) -> void:
	if run == _run and is_instance_valid(airdrop):
		if opened:
			Sound.play_at("crate_open", airdrop.global_position, 0.0)
		airdrop.hide()
		airdrop.queue_free()
		airdrop = null

func request_hold(key: String, mode: String, step: String, player: Node, offer_serial := 0) -> void:
	if Net.is_host():
		_handle_hold(_run, key, mode, step, player, offer_serial)
	else:
		_hold_request.rpc_id(1, _run, key, mode, step, offer_serial)

@rpc("any_peer", "call_remote", "reliable")
func _hold_request(run: int, key: String, mode: String, step: String, offer_serial: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.is_host() and Net.run_peers.has(peer):
		_handle_hold(run, key, mode, step, GameManager.player_for_peer(peer), offer_serial)

func _handle_hold(run: int, key: String, mode: String, step: String, player: Node, offer_serial := 0) -> bool:
	if not Net.is_host() or run != _run or not is_instance_valid(player):
		return false
	var peer: int = player.peer_id()
	if step == "cancel":
		_holds.erase(peer)
		return false
	var station := airdrop if key == "Airdrop" else stations.get(key) as SupplyStation
	if not _valid(player, station, mode):
		_holds.erase(peer)
		return false
	var offer := station.offer_for(mode)
	if not offer.is_empty() and offer[3] != offer_serial:
		_holds.erase(peer)
		return false
	if step == "begin":
		if mode == "upgrade" and not _can_upgrade_player(player, offer_serial):
			_holds.erase(peer)
			return false
		_holds[peer] = {"station": station, "mode": mode, "start": _clock, "offer_serial": offer_serial}
		return false
	if step != "finish":
		return false
	var hold: Dictionary = _holds.get(peer, {})
	_holds.erase(peer)
	if hold.is_empty() or hold.station != station or hold.mode != mode or hold.offer_serial != offer_serial or _clock - hold.start < 0.48:
		return false
	match mode:
		"airdrop":
			_open_airdrop()
			return true
		"ammo":
			return _buy_ammo(station, player)
		"upgrade":
			return _upgrade_weapon(station, player, offer_serial)
		_:
			return _purchase(station, mode, offer, player)

func _valid(player: Node, target: SupplyStation, mode: String) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(target) or player.state != "ok" or not target.available(mode) \
			or not GameManager.run_active or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return false
	var pad := target.get_node_or_null(mode) as SupplyInteract
	if pad == null or pad.global_position.distance_to(player.global_position) > pad.radius:
		return false
	var eye := RunLoot.holder(player).camera.global_position
	return WeaponCombat.clear_path(target.get_world_3d(), eye, pad.global_position)

func _restock(station: SupplyStation, sold := -1) -> void:
	var offers := station.offers.duplicate()
	var wave := WeatherManager.wave
	var stock := EARLY_VENDING_POOLS if wave <= 2 else VENDING_POOLS
	if sold < 0:
		offers.resize(stock.size())
	for i in stock.size():
		if sold >= 0 and i != sold:
			continue
		var previous: String = station.offers[i][0] if i < station.offers.size() else ""
		var pool: Array = stock[i].filter(func(id: String): return id != previous)
		var id: String = pool[_vending_rng.randi_range(0, pool.size() - 1)]
		if i == SPECIAL_GUN_BAY and wave >= 4 and previous != "disruptor" and _vending_rng.randf() < VENDING_LEGENDARY_CHANCE:
			id = "disruptor"
		_offer_serial += 1
		var price := WAVE_TWO_PRIMARY_PRICE if wave == 2 and i == NORMAL_GUN_BAY else int(VENDING_PRICES[i])
		offers[i] = [id, _vending_tier(i, wave), price, _offer_serial]
	station.set_offers(offers)
	Net.rpc_to_run(_stock, [_run, station.key, offers])

func _vending_tier(bay: int, wave: int) -> int:
	if (bay == SPECIAL_GUN_BAY and wave >= 2) or (bay == NORMAL_GUN_BAY and wave >= 4):
		return ItemCatalog.OVERCLOCKED
	if bay == SPECIAL_GUN_BAY or (bay == NORMAL_GUN_BAY and wave >= 2):
		return ItemCatalog.TUNED
	return ItemCatalog.STANDARD

@rpc("authority", "call_remote", "reliable")
func _stock(run: int, key: String, offers: Array) -> void:
	if run == _run and stations.has(key):
		stations[key].set_offers(offers)

func _make_graded_item(registry: RunLoot, id: String, tier: int) -> ItemInstance:
	var item := registry.make_item(id, tier)
	if item:
		# Vending and airdrop upgrades apply even when the weapon is cursed.
		item.tier = ItemCatalog.clamp_tier(tier)
		var def := ItemCatalog.definition(id)
		if def and def.kind == ItemDefinition.Kind.GUN:
			item.count = ItemCatalog.effective_mag_for_weapon(def.weapon, item.tier)
	return item

func _purchase(station: SupplyStation, mode: String, offer: Array, player: Node3D) -> bool:
	var registry := RunLoot.find(get_tree())
	var inventory := RunLoot.holder(player)
	if offer.is_empty() or not inventory.can_act() or inventory.scrap < int(offer[2]):
		return false
	if ItemCatalog.is_pouch(offer[0]) and inventory.pouch_full(offer[0]):
		return false
	var item := _make_graded_item(registry, offer[0], offer[1])
	if item == null:
		return false
	var drop_at := Vector3.INF
	if inventory.needs_swap(item):
		# Use the aim pad's dry approach side, allowing a full inventory to
		# buy without putting the displaced item behind the cabinet.
		var offset := -station.global_basis.z * 0.85
		drop_at = registry.ground_at(player, offset)
		if not drop_at.is_finite():
			drop_at = registry.ground_at(player, Vector3.ZERO)
		if not drop_at.is_finite():
			return false
	var bundle_count := item.count
	var displaced := inventory.accept_pickup(item, true)
	if displaced == item and item.count == bundle_count:
		return false
	if displaced:
		# A pouch can accept part of a bundle without swapping a hotbar item.
		if not drop_at.is_finite():
			drop_at = registry.ground_at(player, Vector3.ZERO)
		registry.spawn_pickup(displaced, drop_at if drop_at.is_finite() else player.global_position)
	inventory.scrap -= int(offer[2])
	var definition := ItemCatalog.definition(item.id)
	if definition.is_cursed():
		GameManager.record_cursed(player, definition.display_name)
	inventory.send_state()
	_display_roll(station, item.id, item.tier, "DISPENSED")
	_restock(station, SupplyStation.OFFER_PADS.find(mode))
	return true

## Ammo is always in stock: no bay is consumed or restocked.
func _buy_ammo(station: SupplyStation, player: Node) -> bool:
	var inventory := RunLoot.holder(player)
	if not inventory.can_act() or not inventory.can_collect_ammo() or inventory.scrap < SupplyStation.AMMO_PRICE:
		return false
	if not inventory.collect_ammo(true):
		return false
	inventory.spend_scrap(SupplyStation.AMMO_PRICE)
	_display_roll(station, "ammo_box", 0, "AMMO REFILLED")
	return true

func _can_upgrade_player(player: Node, expected_serial: int) -> bool:
	var inventory := RunLoot.holder(player)
	if inventory == null or not inventory.can_act() or not inventory.active_pouch.is_empty():
		return false
	var item := inventory.selected()
	if item == null or expected_serial == 0 or item.serial != expected_serial:
		return false
	if not ItemCatalog.can_upgrade_item(item):
		return false
	var cost := ItemCatalog.upgrade_cost(item.tier)
	return cost >= 0 and inventory.scrap >= cost

## Authoritative weapon upgrade on any Supply Cabinet workbench.
func _upgrade_weapon(station: SupplyStation, player: Node, expected_serial: int) -> bool:
	if station == null or station.is_drop or not _can_upgrade_player(player, expected_serial):
		return false
	var inventory := RunLoot.holder(player)
	var item := inventory.selected()
	var cost := ItemCatalog.upgrade_cost(item.tier)
	inventory.scrap -= cost
	item.tier += 1
	item.count = ItemCatalog.effective_mag_for_item(item)
	inventory._cancel_actions()
	inventory.send_state(true)
	_display_roll(station, item.id, item.tier, "UPGRADED")
	return true

func _display_roll(station: SupplyStation, id: String, tier: int, title: String) -> void:
	station.reveal(id, tier, title)
	Net.rpc_to_run(_reveal, [_run, station.key, id, tier, title])

@rpc("authority", "call_remote", "reliable")
func _reveal(run: int, key: String, id: String, tier: int, title: String) -> void:
	if run != _run:
		return
	var station := airdrop if key == "Airdrop" else stations.get(key) as SupplyStation
	if is_instance_valid(station):
		station.reveal(id, tier, title)

func _open_airdrop() -> void:
	var registry := RunLoot.find(get_tree())
	var point := airdrop.global_position
	var wave := WeatherManager.wave
	var weapons := GameManager.player_count() + loot.airdrop_bonus_weapons(wave)
	var supplies := loot.airdrop_supplies(wave)
	# A full ammo box for every player in each airdrop.
	for i in GameManager.player_count() - supplies.count("ammo_box"):
		supplies.append("ammo_box")
	var tier := loot.airdrop_tier(wave)
	var reward_count := weapons + supplies.size()
	var space := registry.get_world_3d().direct_space_state
	for i in reward_count:
		var angle := i * TAU / reward_count
		var offset := Vector3(2.25, 0.0, 0.0).rotated(Vector3.UP, angle)
		var at := _safe_drop_spot(space, point, offset)
		if i < weapons:
			var weapon := _make_graded_item(registry, loot.roll_airdrop_weapon(wave), tier)
			registry.spawn_pickup(weapon, at)
		else:
			var id := supplies[i - weapons]
			if id == "ammo_box":
				registry.spawn_pickup(null, at, id)
			else:
				registry.spawn_item(id, at)
	_remove_drop(_run, true)
	Net.rpc_to_run(_remove_drop, [_run, true])

func _safe_drop_spot(space: PhysicsDirectSpaceState3D, center: Vector3, offset: Vector3) -> Vector3:
	var eye := center + Vector3.UP * 0.7
	for distance: float in [1.0, 0.65]:
		var start := eye + offset * distance
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, start, 1)).is_empty():
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, start - Vector3.UP * 5.0, 1))
		if not hit.is_empty():
			return (hit.position as Vector3) + Vector3.UP * 0.06
	return center + Vector3.UP * 0.06

func sync_to_peer(peer: int) -> void:
	var cabinets: Dictionary = {}
	for key: String in stations.keys():
		var station: Variant = stations[key]
		if is_instance_valid(station):
			var s := station as SupplyStation
			cabinets[s.key] = s.offers
	var drop: Array = [airdrop.global_position, airdrop.descent_left] if is_instance_valid(airdrop) else []
	_snapshot.rpc_id(peer, _run, cabinets, drop)

@rpc("authority", "call_remote", "reliable")
func _snapshot(run: int, cabinets: Dictionary, drop: Array) -> void:
	if run < _run:
		return
	_run = run
	var registry := RunLoot.find(get_tree())
	if not registry:
		return
	_stations_from_markers(registry)
	for key: String in cabinets:
		_stock(run, key, cabinets[key])
	if not drop.is_empty():
		_make_airdrop(drop[0], drop[1])
