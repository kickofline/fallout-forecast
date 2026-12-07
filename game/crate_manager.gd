extends Node
## Weather Service vending cabinets and the between-wave airdrop (host-authoritative).
const STATION_TABLE := preload("res://crates/loot_table.tres")
enum { NORMAL_GUN_BAY, SPECIAL_GUN_BAY, GEAR_BAY }
const VENDING_POOLS: Array[Array] = [
	["pump_shotgun", "spray_rifle", "nail_driver", "rock_salt", "hunting_rifle", "pressure_washer"],
	["harpoon", "leaf_blower", "flare_launcher", "battery_zapper", "boombox_launcher", "leaky_nailgun", "lucky_penny_revolver"],
	["frag", "shield_dome", "umbrella", "bleach_bomb", "bait_radio", "lightning_rod"],
	["med_tin", "suit_patch"],
]
const EARLY_GEAR_POOL: Array[String] = ["frag", "shield_dome", "umbrella", "lightning_rod"]
const VENDING_PRICES: Array[int] = [11, 18, 6, 6]
## Two regular scrap pickups buy a Tuned primary during the first intermission.
const WAVE_TWO_PRIMARY_PRICE := 10
const VENDING_LEGENDARY_CHANCE := 0.05
## Seconds into Calm before the between-wave drop launches (after the wave-clear call).
const DROP_LAUNCH_DELAY := 2.0
const DROP_PHASES: Array[WeatherManager.Phase] = [WeatherManager.Phase.CALM, WeatherManager.Phase.MUTATION_ROLL, WeatherManager.Phase.DRIZZLE]
const DROP_BANNERS: Array[String] = ["SURPLUS", "TUNED", "OVERCLOCKED", "APEX"]
## Surplus is paper tinted 35% toward amber.
const DROP_COLORS: Array[Color] = [Color(0.941, 0.862, 0.682), BroadcastUI.CYAN, SupplyStation.AMBER, Color(1.0, 0.533, 0.302)]
var loot: LootTable = STATION_TABLE
var stations: Dictionary[String, SupplyStation] = {}
var airdrop: SupplyStation
var last_drop_position: Vector3 = Vector3.INF
var _holds: Dictionary[int, Dictionary] = {}  # peer -> {station, mode, start, offer_serial}
var _offer_serial: int = 0
var _vending_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _run: int = 0
var _drop_wave: int = 0
var _launched_wave: int = 0
var _pending_drop: bool = false
var _retry_drop_at: float = 0.0
## Wave whose between-wave drop launches at _launch_drop_at (0 = none queued).
var _launch_wave: int = 0
var _launch_drop_at: float = 0.0
var _clock: float = 0.0
func begin_run() -> void:
	var registry := RunLoot.find(get_tree())
	_run = registry.run_id; _stations_from_markers(registry); _holds.clear()
	_offer_serial = 0; _drop_wave = 0; _launched_wave = 0; _launch_wave = 0
	_pending_drop = false; _retry_drop_at = 0.0; _launch_drop_at = 0.0; _clock = 0.0
	if is_instance_valid(airdrop): airdrop.queue_free()
	airdrop = null; last_drop_position = Vector3.INF
func _stations_from_markers(registry: RunLoot) -> void:
	for station: SupplyStation in _live_stations(): station.queue_free()
	stations.clear()
	for marker: Marker3D in get_tree().get_nodes_in_group("crate_station"):
		var station := SupplyStation.new()
		station.key = str(marker.name); station.name = marker.name
		registry.add_child(station); station.global_transform = marker.global_transform; stations[station.key] = station
func _live_stations() -> Array[SupplyStation]:
	var out: Array[SupplyStation] = []
	out.assign(stations.values().filter(func(s: Variant) -> bool: return is_instance_valid(s)))
	return out
func _physics_process(delta: float) -> void:
	if not Net.is_host() or not GameManager.run_active or GameManager.finished: return
	_clock += delta
	if _launch_wave == WeatherManager.wave and _clock >= _launch_drop_at: _launch_drop()
	# Drops land during Calm; Drizzle is a fallback if the navmesh wasn't ready.
	if _pending_drop and _clock >= _retry_drop_at and WeatherManager.phase in DROP_PHASES: _try_spawn_airdrop()
	for peer: int in _holds.keys():
		var hold: Dictionary = _holds[peer]
		if _clock - hold.start > 2.5 or not _valid(GameManager.player_for_peer(peer), hold.station, hold.mode): _holds.erase(peer)
# ------------------------------------------------------------------ airdrop
## Restock every cabinet; from wave 2 a drop launches a beat into Calm (off the wave-clear line).
func start_calm() -> void:
	if not Net.is_host() or _drop_wave == WeatherManager.wave: return
	_drop_wave = WeatherManager.wave; last_drop_position = Vector3.INF
	for station: SupplyStation in _live_stations(): _restock(station)
	if WeatherManager.wave >= 2 and _launched_wave != WeatherManager.wave:
		_launch_wave = WeatherManager.wave; _launch_drop_at = _clock + DROP_LAUNCH_DELAY
## The drop stays through the wave if unopened; this only retries a Calm launch.
func start_drizzle() -> void:
	if not Net.is_host(): return
	if _launch_wave == WeatherManager.wave: _launch_drop()
	elif _pending_drop and _launched_wave != WeatherManager.wave: _try_spawn_airdrop()
func end_wave() -> void:
	_pending_drop = false; _launch_wave = 0; _discard_unopened_drop()
func _discard_unopened_drop() -> void:
	if is_instance_valid(airdrop) and not airdrop.opened: _remove_drop(_run, false); Net.rpc_to_run(_remove_drop, [_run, false])
func _launch_drop() -> void:
	_launch_wave = 0
	if _launched_wave == WeatherManager.wave or WeatherManager.phase not in DROP_PHASES: return
	_discard_unopened_drop()
	var grade := mini(LootTable.airdrop_grade(WeatherManager.wave), 3)
	GameManager.show_banner("%s SUPPLY DROP INBOUND" % DROP_BANNERS[grade], DROP_COLORS[grade], 3.2)
	_airdrop_cue(); Net.rpc_to_run(_announce_drop, [_run])
	_pending_drop = true; _try_spawn_airdrop()
func _try_spawn_airdrop() -> void:
	_retry_drop_at = _clock + 0.5
	var at := _drop_point()
	if at == Vector3.INF: return
	_pending_drop = false; _launched_wave = WeatherManager.wave; last_drop_position = at
	Perf.mark("crates spawn wave %d" % WeatherManager.wave); _make_airdrop(at, SupplyStation.DESCENT)
	Net.rpc_to_run(_airdrop_spawn, [_run, at, SupplyStation.DESCENT])
## Wide open ground with a short walk from the squad: curated crate_spawn markers
## plus rings around the squad, scored by route length, spread and clearance.
func _drop_point() -> Vector3:
	var registry := RunLoot.find(get_tree())
	var map := registry.get_world_3d().navigation_map
	var alive: Array[Node] = GameManager.players().filter(func(p: Player) -> bool: return p.state == "ok")
	if NavigationServer3D.map_get_iteration_id(map) == 0 or alive.is_empty(): return Vector3.INF
	var origins := PackedVector3Array(); var centroid := Vector3.ZERO
	for player: Player in alive: origins.append(player.global_position); centroid += player.global_position
	centroid /= float(alive.size())
	var candidates := PackedVector3Array()
	for marker: Node3D in get_tree().get_nodes_in_group("crate_spawn"): candidates.append(marker.global_position)
	var curated := candidates.size()
	for anchor: Vector3 in [centroid] + Array(origins).filter(func(at: Vector3) -> bool: return at.distance_to(centroid) > 6.0):
		for radius: float in [9.0, 13.0, 17.0, 22.0]:
			for step: int in 12:
				var angle := float(step) * TAU / 12.0 + 0.25 * radius
				candidates.append(anchor + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
	var space := registry.get_world_3d().direct_space_state
	var best: Array[Vector3] = [Vector3.INF, Vector3.INF]; var best_score: Array[float] = [INF, INF]  # open (>= 3 m clear), fallback
	for index: int in candidates.size():
		var at := NavigationServer3D.map_get_closest_point(map, candidates[index])
		if at.distance_to(candidates[index]) > (2.5 if index < curated else 3.5) or _crowded(at, origins): continue
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at - Vector3.UP * 2.0, 1))
		if floor_hit.is_empty() or (floor_hit.normal as Vector3).y < 0.88: continue
		var ground: Vector3 = floor_hit.position
		if not _open_sky_footprint(space, ground, 2.0): continue
		var clearance := _horizontal_clearance(space, ground, 5.0)
		if clearance < 1.8: continue
		var route := _nearest_route(map, origins, at)
		if not is_finite(route): continue
		# Strongly prefer wide-open ground well away from buildings, awnings, cars and props.
		var score := absf(route - 13.0) * 0.8 + maxf(0.0, at.distance_to(centroid) - 18.0) * 0.35 - minf(clearance, 5.0) * 2.2 \
			- (1.5 if index < curated and route <= 22.0 else 0.0)
		var slot := 0 if clearance >= 3.0 else 1
		if score < best_score[slot]: best_score[slot] = score; best[slot] = ground
	return best[0] if best[0] != Vector3.INF else best[1]
## Too close to a player, a cabinet or a decon shower.
func _crowded(at: Vector3, origins: PackedVector3Array) -> bool:
	for origin: Vector3 in origins:
		if Vector2(at.x - origin.x, at.z - origin.z).length_squared() < 5.5 * 5.5: return true
	for station: SupplyStation in _live_stations():
		if at.distance_to(station.global_position) < 4.8: return true
	for shower: Node3D in get_tree().get_nodes_in_group("decon_shower"):
		if is_instance_valid(shower) and at.distance_to(shower.global_position) < 4.2: return true
	return false
## Shortest navmesh walk from any player to `at` (INF when none reaches it).
func _nearest_route(map: RID, origins: PackedVector3Array, at: Vector3) -> float:
	var nearest := INF
	for origin: Vector3 in origins:
		var route := NavigationServer3D.map_get_path(map, NavigationServer3D.map_get_closest_point(map, origin), at, true)
		if route.is_empty() or route[-1].distance_to(at) > 0.9: continue
		var length := origin.distance_to(route[0])
		for i: int in range(1, route.size()): length += route[i - 1].distance_to(route[i])
		nearest = minf(nearest, length)
	return nearest
## Centre and perimeter ring have open sky and sit outside every shelter Area3D.
func _open_sky_footprint(space: PhysicsDirectSpaceState3D, ground: Vector3, ring_r: float) -> bool:
	var shelter := PhysicsPointQueryParameters3D.new()
	shelter.collision_mask = 1 << 3; shelter.collide_with_bodies = false; shelter.collide_with_areas = true
	for step: int in 7:
		var p := ground + (Vector3.ZERO if step == 0 else Vector3(cos(step * TAU / 6.0), 0.0, sin(step * TAU / 6.0)) * ring_r)
		shelter.position = p + Vector3.UP * 1.5
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.UP * 45.0, 1)).is_empty() \
				or not space.intersect_point(shelter, 1).is_empty():
			return false
	return true
## Minimum horizontal distance to layer-1 world geometry over 12 bearings and 3 heights.
func _horizontal_clearance(space: PhysicsDirectSpaceState3D, ground: Vector3, max_dist: float) -> float:
	var min_d := max_dist
	for y_off: float in [0.45, 1.25, 2.3]:
		var origin := ground + Vector3.UP * y_off
		for step: int in 12:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + Vector3(cos(step * TAU / 12.0), 0.0, sin(step * TAU / 12.0)) * max_dist, 1))
			min_d = minf(min_d, origin.distance_to(hit.position as Vector3)) if not hit.is_empty() else min_d
			if min_d < 1.8: return min_d
	return min_d
func _make_airdrop(at: Vector3, descent: float) -> void:
	if is_instance_valid(airdrop): airdrop.queue_free()
	var registry := RunLoot.find(get_tree()); airdrop = SupplyStation.new()
	airdrop.name = "Airdrop"; airdrop.key = "Airdrop"; airdrop.is_drop = true; airdrop.descent_left = descent; airdrop.position = registry.to_local(at)
	registry.add_child(airdrop)
@rpc("authority", "call_remote", "reliable") func _airdrop_spawn(run: int, at: Vector3, descent: float) -> void:
	if run == _run: _make_airdrop(at, descent)
func _airdrop_cue() -> void:
	if not Net.dedicated: Sound.play("gun_supply_drop", -8.0)
@rpc("authority", "call_remote", "reliable") func _announce_drop(run: int) -> void:
	if run == _run: _airdrop_cue()
@rpc("authority", "call_remote", "reliable") func _remove_drop(run: int, opened: bool) -> void:
	if run != _run or not is_instance_valid(airdrop): return
	if opened: Sound.play_at("crate_open", airdrop.global_position, 0.0)
	airdrop.hide(); airdrop.queue_free(); airdrop = null
func _open_airdrop() -> void:
	var registry := RunLoot.find(get_tree())
	var wave := WeatherManager.wave
	var weapons := GameManager.player_count() + loot.airdrop_bonus_weapons(wave)
	var supplies := loot.airdrop_supplies(wave)
	for i: int in GameManager.player_count() - supplies.count("ammo_box"): supplies.append("ammo_box")  # One per player.
	var tier := loot.airdrop_tier(wave); var count := weapons + supplies.size(); var space := registry.get_world_3d().direct_space_state
	for i: int in count:
		var at := _safe_drop_spot(space, airdrop.global_position, Vector3(2.25, 0.0, 0.0).rotated(Vector3.UP, i * TAU / count))
		if i < weapons: registry.spawn_pickup(_make_graded_item(registry, loot.roll_airdrop_weapon(wave), tier), at)
		elif supplies[i - weapons] == "ammo_box": registry.spawn_pickup(null, at, "ammo_box")
		else: registry.spawn_item(supplies[i - weapons], at)
	_remove_drop(_run, true); Net.rpc_to_run(_remove_drop, [_run, true])
func _safe_drop_spot(space: PhysicsDirectSpaceState3D, center: Vector3, offset: Vector3) -> Vector3:
	var eye := center + Vector3.UP * 0.7
	for distance: float in [1.0, 0.65]:
		var start := eye + offset * distance
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, start, 1)).is_empty(): continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, start - Vector3.UP * 5.0, 1))
		if not hit.is_empty(): return (hit.position as Vector3) + Vector3.UP * 0.06
	return center + Vector3.UP * 0.06
# ------------------------------------------------------------------ hold-to-use pads
func request_hold(key: String, mode: String, step: String, player: Node, offer_serial: int = 0) -> void:
	if Net.is_host(): _handle_hold(_run, key, mode, step, player as Player, offer_serial)
	else: _hold_request.rpc_id(1, _run, key, mode, step, offer_serial)
@rpc("any_peer", "call_remote", "reliable") func _hold_request(run: int, key: String, mode: String, step: String, offer_serial: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if Net.is_host() and Net.run_peers.has(peer): _handle_hold(run, key, mode, step, GameManager.player_for_peer(peer), offer_serial)
func _station(key: String) -> SupplyStation: return airdrop if key == "Airdrop" else stations.get(key) as SupplyStation
## "begin" starts a hold; "finish" after >= 0.48 s performs the pad's action.
func _handle_hold(run: int, key: String, mode: String, step: String, player: Player, offer_serial: int = 0) -> bool:
	if not Net.is_host() or run != _run or not is_instance_valid(player): return false
	var peer := player.peer_id(); var hold: Dictionary = _holds.get(peer, {}); var station := _station(key)
	_holds.erase(peer)
	if step == "cancel" or not _valid(player, station, mode): return false
	var offer := station.offer_for(mode)
	if not offer.is_empty() and offer[3] != offer_serial: return false
	if step == "begin":
		if mode != "upgrade" or _can_upgrade_player(player, offer_serial):
			_holds[peer] = {"station": station, "mode": mode, "start": _clock, "offer_serial": offer_serial}
		return false
	if step != "finish" or hold.is_empty() or hold.station != station or hold.mode != mode or hold.offer_serial != offer_serial \
			or _clock - hold.start < 0.48:
		return false
	match mode:
		"airdrop": _open_airdrop(); return true
		"ammo": return _buy_ammo(station, player)
		"upgrade": return _upgrade_weapon(station, player, offer_serial)
		_: return _purchase(station, mode, offer, player)
func _valid(player: Player, target: SupplyStation, mode: String) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(target) or player.state != "ok" or not target.available(mode) \
			or not GameManager.run_active or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return false
	var pad := target.get_node_or_null(mode) as SupplyInteract
	return pad != null and pad.global_position.distance_to(player.global_position) <= pad.radius \
		and WeaponCombat.clear_path(target.get_world_3d(), RunLoot.holder(player).camera.global_position, pad.global_position)
# ------------------------------------------------------------------ vending
## Re-roll every bay (sold < 0) or just the sold one, never repeating the last offer.
func _restock(station: SupplyStation, sold: int = -1) -> void:
	var offers := station.offers.duplicate(); var wave := WeatherManager.wave
	if sold < 0: offers.resize(VENDING_POOLS.size())
	for i: int in VENDING_POOLS.size():
		if sold >= 0 and i != sold: continue
		var previous: String = station.offers[i][0] if i < station.offers.size() else ""
		var pool: Array = (EARLY_GEAR_POOL if i == GEAR_BAY and wave <= 2 else VENDING_POOLS[i]).filter(func(id: String) -> bool: return id != previous)
		var id: String = pool[_vending_rng.randi_range(0, pool.size() - 1)]
		if i == SPECIAL_GUN_BAY and previous != "disruptor" and _vending_rng.randf() < VENDING_LEGENDARY_CHANCE: id = "disruptor"
		_offer_serial += 1
		offers[i] = [id, _vending_tier(i, wave), WAVE_TWO_PRIMARY_PRICE if wave == 2 and i == NORMAL_GUN_BAY else VENDING_PRICES[i], _offer_serial]
	station.set_offers(offers); Net.rpc_to_run(_stock, [_run, station.key, offers])
func _vending_tier(bay: int, wave: int) -> int:
	if (bay == SPECIAL_GUN_BAY and wave >= 2) or (bay == NORMAL_GUN_BAY and wave >= 4): return ItemCatalog.OVERCLOCKED
	return ItemCatalog.TUNED if bay == SPECIAL_GUN_BAY or (bay == NORMAL_GUN_BAY and wave >= 2) else ItemCatalog.STANDARD
@rpc("authority", "call_remote", "reliable") func _stock(run: int, key: String, offers: Array) -> void:
	if run == _run and stations.has(key): stations[key].set_offers(offers)
## Vending and airdrop grades apply even when the weapon is cursed.
func _make_graded_item(registry: RunLoot, id: String, tier: int) -> ItemInstance:
	var item := registry.make_item(id, tier)
	if item:
		item.tier = ItemCatalog.clamp_tier(tier)
		var def := ItemCatalog.definition(id)
		if def.kind == ItemDefinition.Kind.GUN: item.count = ItemCatalog.effective_mag_for_weapon(def.weapon, item.tier)
	return item
func _purchase(station: SupplyStation, mode: String, offer: Array, player: Player) -> bool:
	var registry := RunLoot.find(get_tree()); var inventory := RunLoot.holder(player)
	if offer.is_empty() or not inventory.can_act() or inventory.scrap < int(offer[2]) or (ItemCatalog.is_pouch(offer[0]) and inventory.pouch_full(offer[0])):
		return false
	var item := _make_graded_item(registry, offer[0], offer[1])
	if item == null: return false
	# A full hotbar swaps: drop the displaced item on the pad's dry side, not behind the cabinet.
	var drop_at := Vector3.INF
	if inventory.needs_swap(item):
		drop_at = registry.ground_at(player, -station.global_basis.z * 0.85)
		drop_at = drop_at if drop_at.is_finite() else registry.ground_at(player, Vector3.ZERO)
		if not drop_at.is_finite(): return false
	var bundle_count := item.count; var displaced := inventory.accept_pickup(item, true)
	if displaced == item and item.count == bundle_count: return false
	if displaced:  # A pouch can take part of a bundle without swapping.
		drop_at = drop_at if drop_at.is_finite() else registry.ground_at(player, Vector3.ZERO)
		registry.spawn_pickup(displaced, drop_at if drop_at.is_finite() else player.global_position)
	inventory.scrap -= int(offer[2])
	var definition := ItemCatalog.definition(item.id)
	if definition.is_cursed(): GameManager.record_cursed(player, definition.display_name)
	inventory.send_state(); _display_roll(station, item.id, item.tier, "DISPENSED")
	_restock(station, SupplyStation.OFFER_PADS.find(mode))
	return true
## Ammo is always in stock: no bay is consumed or restocked.
func _buy_ammo(station: SupplyStation, player: Player) -> bool:
	var inventory := RunLoot.holder(player)
	if not inventory.can_act() or not inventory.can_collect_ammo() or inventory.scrap < SupplyStation.AMMO_PRICE or not inventory.collect_ammo(true):
		return false
	inventory.spend_scrap(SupplyStation.AMMO_PRICE); _display_roll(station, "ammo_box", 0, "AMMO REFILLED")
	return true
func _can_upgrade_player(player: Player, expected_serial: int) -> bool:
	var inventory := RunLoot.holder(player)
	var item: ItemInstance = inventory.selected() if inventory and inventory.can_act() and inventory.active_pouch.is_empty() else null
	if item == null or expected_serial == 0 or item.serial != expected_serial or not ItemCatalog.can_upgrade_item(item): return false
	var cost := ItemCatalog.upgrade_cost(item.tier)
	return cost >= 0 and inventory.scrap >= cost
## Authoritative weapon upgrade on any Supply Cabinet workbench.
func _upgrade_weapon(station: SupplyStation, player: Player, expected_serial: int) -> bool:
	if station == null or station.is_drop or not _can_upgrade_player(player, expected_serial): return false
	var inventory := RunLoot.holder(player); var item := inventory.selected()
	inventory.scrap -= ItemCatalog.upgrade_cost(item.tier); item.tier += 1; item.count = ItemCatalog.effective_mag_for_item(item)
	inventory._cancel_actions(); inventory.send_state(true); _display_roll(station, item.id, item.tier, "UPGRADED")
	return true
func _display_roll(station: SupplyStation, id: String, tier: int, title: String) -> void:
	station.reveal(id, tier, title); Net.rpc_to_run(_reveal, [_run, station.key, id, tier, title])
@rpc("authority", "call_remote", "reliable") func _reveal(run: int, key: String, id: String, tier: int, title: String) -> void:
	var station: SupplyStation = _station(key) if run == _run else null
	if is_instance_valid(station): station.reveal(id, tier, title)
# ------------------------------------------------------------------ late join
func sync_to_peer(peer: int) -> void:
	var cabinets := {}  # Wire: key -> offers.
	for station: SupplyStation in _live_stations(): cabinets[station.key] = station.offers
	_snapshot.rpc_id(peer, _run, cabinets, [airdrop.global_position, airdrop.descent_left] if is_instance_valid(airdrop) else [])
@rpc("authority", "call_remote", "reliable") func _snapshot(run: int, cabinets: Dictionary, drop: Array) -> void:
	var registry := RunLoot.find(get_tree())
	if run < _run: return
	_run = run
	if not registry: return
	_stations_from_markers(registry)
	for key: String in cabinets: _stock(run, key, cabinets[key])
	if not drop.is_empty(): _make_airdrop(drop[0], drop[1])
