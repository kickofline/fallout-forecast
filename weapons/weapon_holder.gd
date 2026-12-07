class_name WeaponHolder
extends Node3D
## Host owns slots, reserves, reload, fire cadence and curse rolls; clients hold snapshots.

signal weapon_changed(data: WeaponData)
signal fired(data: WeaponData)
signal thrown(id: String)

const HIT_MASK := 1 | 4
const SLOT_COUNT := 5
const AMMO_PICKUP_CAP_SHARE := 0.15
const SPRINT_RAISE := 0.15
const THROW_COOLDOWN := 0.35
const SHOT_JITTER_S := 0.2
const SHOT_IN_FLIGHT_MS := 1000
const STARTING_FRAGS := 2
const STARTING_DOMES := 1
const POUCH_ORDER: Array[String] = ["frag", "shield_dome"]

var slots: Array[ItemInstance] = [null, null, null, null, null]
var reserves: Dictionary[String, int] = {}
var _seeded_ammo: Dictionary[String, bool] = {}
var scrap: int = 0
var grenades: int = 0
var domes: int = 0
var revision: int = 0
var equipped_id: String = ""
var equipped_tier: int = 0
var player: Player
var camera: Camera3D
var loot: RunLoot

var _sel: WeaponAction.Selection = WeaponAction.Selection.new()
var _state: WeaponAction = WeaponAction.new()
var _view: WeaponViewmodel = WeaponViewmodel.new()
var _public_revision: int = -1
var _private_revision: int = -1
var _cooldown: float = 0.0
var _throw_cooldown: float = 0.0
var _last_throw_at: float = -1000.0
var _pending_action: float = 0.0
var _fire_buffer: float = 0.0
var _raise_left: float = 0.0
var _heat: float = 0.0
var _spread_at: float = 0.0
var _shot_counter: int = 0
var _shot_credit: float = 0.0
var _shot_credit_ms: int = 0
var _pouch_fire_latched: bool = false
var _loadout_fire_blocked: bool = false
var _public_reloading: bool = false
var _in_flight_ms: PackedInt64Array = PackedInt64Array()
var _in_flight_serial: PackedInt32Array = PackedInt32Array()
var _effect_cooldowns: Dictionary[String, float] = {}

var current: int:
	get: return _sel.slot
	set(v): _sel.slot = v
var active_pouch: String:
	get: return _sel.pouch
	set(v): _sel.pouch = v
var _aim: float:
	get: return _view.aim
	set(v): _view.aim = v
var _reload_total: float:
	get: return _state.total if _state.is_kind(WeaponAction.Kind.RELOADING) else 1.0

func _ready() -> void:
	camera = get_parent() as Camera3D
	_view.fov.x = camera.fov
	player = camera.get_parent().get_parent() as Player
	set_physics_process(player.thin_input != null)
	process_physics_priority = 1 if player.thin_input != null else 0
	loot = RunLoot.find(get_tree())
	if Net.is_host() and loot != null:
		_refresh_equip()
		if loot.run_id > 0: send_state()

func selected() -> ItemInstance: return slots[_sel.slot]
func selected_serial() -> int: return selected().serial if selected() != null else 0
func active_count() -> int: return pouch_count(_sel.pouch) if _sel.is_pouch() else (selected().count if selected() != null else 0)
func selected_definition() -> ItemDefinition: return ItemCatalog.definition(_sel.pouch) if _sel.is_pouch() else (ItemCatalog.definition(selected().id) if selected() != null else null)
func selected_weapon() -> WeaponData: return selected_definition().weapon if selected_definition() != null else null
func selected_mag_size() -> int:
	var d: ItemDefinition = selected_definition()
	return ItemCatalog.effective_mag_for_weapon(d.weapon, selected().tier) if not _sel.is_pouch() and selected() != null and d != null and d.kind == ItemDefinition.Kind.GUN else 1
func selected_reserve() -> int:
	var d: ItemDefinition = selected_definition()
	return reserves[d.ammo_type] if not _sel.is_pouch() and d != null and not d.ammo_type.is_empty() and reserves.has(d.ammo_type) else 0
func reload_remaining() -> float: return _state.remaining if _state.is_kind(WeaponAction.Kind.RELOADING) else 0.0
func jammed() -> bool: return not _sel.is_pouch() and (_state.is_kind(WeaponAction.Kind.JAMMED) or (Net.is_host() and loot != null and selected() != null and selected().jam_until > loot.clock))
func is_charging() -> bool: return not _sel.is_pouch() and _state.is_kind(WeaponAction.Kind.CHARGING) and selected_weapon() != null and selected_weapon().charge_time > 0.0 and selected() != null and selected().count > 0
func charge_progress() -> float: return _state.progress(loot.clock if Net.is_host() and loot != null else Time.get_ticks_msec() * 0.001) if is_charging() else 0.0
func sighted() -> bool: return _view.sighted()
func consumable_progress() -> float: return _view.consumable_progress(selected_weapon(), can_act())
func can_act() -> bool: return loot != null and loot.run_id > 0 and player.state == "ok" and not GameManager.awaiting_tape_choice and not GameManager.is_voting() and not get_tree().paused
func pouch_count(id: String) -> int: return grenades if id == "frag" else (domes if id == "shield_dome" else 0)
func pouch_full(id: String) -> bool: return ItemCatalog.is_pouch(id) and pouch_count(id) >= ItemCatalog.pouch_cap(id)
func needs_swap(item: ItemInstance) -> bool: return not ItemCatalog.is_pouch(item.id) and not slots.has(null) and _stack_slot(item) == -1
func start_reload() -> void: _send_action("reload", selected_serial(), -1)
func cancel_touch_fire() -> void:
	_fire_buffer = 0.0
	if _state.is_kind(WeaponAction.Kind.CHARGING): _state.reset()
func _cancel_actions() -> void: _state.reset(); _fire_buffer = 0.0
func _effective_fire_interval(data: WeaponData, item: ItemInstance) -> float: return ItemCatalog.fire_interval_for(data, item.tier if item != null else 0) * GameManager.fire_rate_scale()
static func is_damageable(target: Object) -> bool: return WeaponCombat.is_damageable(target)

func current_spread_degrees() -> float:
	var data: WeaponData = selected_weapon()
	if data == null or data.kind != WeaponData.Kind.HITSCAN: return 0.0
	var aim_f: float = lerpf(1.0, 0.25 if GameManager.has_player_mutation("hyper_focus") else 0.45, _aim)
	var base: float = data.spread_degrees + data.burst_spread * maxf(_heat, _view.visual_heat) + _view.recoil * (1.8 if data.pellets > 1 else 1.1)
	var bloom: float = clampf(Vector2(player.velocity.x, player.velocity.z).length() / 7.2, 0.0, 1.0) * (0.55 if data.pellets > 1 else 0.40) + (0.0 if player.is_on_floor() else 0.85)
	match data.mechanic_kind():
		WeaponData.Mechanic.GUST: return 10.5
		WeaponData.Mechanic.WASH: return maxf(base * aim_f, 2.2)
		WeaponData.Mechanic.NONE, WeaponData.Mechanic.PIN, WeaponData.Mechanic.HUNT, WeaponData.Mechanic.SALT, WeaponData.Mechanic.ZAP, WeaponData.Mechanic.BURN, WeaponData.Mechanic.REEL, WeaponData.Mechanic.SUPPRESS, WeaponData.Mechanic.HEAL, WeaponData.Mechanic.PATCH, WeaponData.Mechanic.UMBRELLA, WeaponData.Mechanic.BLEACH_BOMB, WeaponData.Mechanic.BAIT_RADIO, WeaponData.Mechanic.SANDBAG, WeaponData.Mechanic.LIGHTNING_ROD:
			return maxf(0.0, (base + bloom * (1.0 - _aim * 0.72)) * aim_f)
	return 0.0

func notify_effect(text: String, color: Color, key: String = "", cooldown: float = 0.7) -> void:
	if Net.dedicated or not player.is_multiplayer_authority(): return
	var now: float = Time.get_ticks_msec() * 0.001
	var tag: String = key if not key.is_empty() else text
	if _effect_cooldowns.has(tag) and now < _effect_cooldowns[tag]: return
	_effect_cooldowns[tag] = now + cooldown
	Juice.popup(text, color)

func _process(delta: float) -> void:
	_cooldown = maxf(-0.1, _cooldown - delta)
	_throw_cooldown = maxf(0.0, _throw_cooldown - delta)
	_pending_action = maxf(0.0, _pending_action - delta)
	_sel.pouch_ack_left = maxf(0.0, _sel.pouch_ack_left - delta)
	var now_ms: int = Time.get_ticks_msec()
	while not _in_flight_ms.is_empty() and now_ms - _in_flight_ms[0] > SHOT_IN_FLIGHT_MS:
		var it: ItemInstance = _slot_with_serial(_in_flight_serial[0])
		_in_flight_ms.remove_at(0); _in_flight_serial.remove_at(0)
		if it != null: it.count += 1
	var done_serial: int = _state.serial
	var done_kind: WeaponAction.Kind = _state.tick(delta)
	if Net.is_host(): _tick_host(done_kind, done_serial)
	if not player.is_multiplayer_authority() or Net.dedicated:
		_view.tick_remote(delta, equipped_id, reload_remaining(), _reload_total); return
	_fire_buffer = maxf(0.0, _fire_buffer - delta)
	_raise_left = SPRINT_RAISE if player.is_sprinting else maxf(0.0, _raise_left - delta)
	_handle_input()
	var data: WeaponData = selected_weapon()
	player.weapon_name = data.display_name + (" (JAMMED)" if jammed() else (" (reloading)" if reload_remaining() > 0.0 else "")) if data != null else ""
	player.ammo = active_count() if data != null else 0
	player.max_ammo = selected_reserve() if data != null else 0
	_view.tick_local(self, delta, data, _raise_left / SPRINT_RAISE, _cooldown, _effective_fire_interval(data, selected()) if data != null else 0.1, reload_remaining(), _reload_total, charge_progress(), not Input.get_connected_joypads().is_empty())

func _tick_host(done_kind: WeaponAction.Kind, done_serial: int) -> void:
	match done_kind:
		WeaponAction.Kind.RELOADING: _finish_reload(done_serial)
		WeaponAction.Kind.USING: _finish_consumable(done_serial)
		WeaponAction.Kind.IDLE, WeaponAction.Kind.EQUIPPING, WeaponAction.Kind.CHARGING, WeaponAction.Kind.JAMMED: pass
	if not can_act():
		if _state.kind in [WeaponAction.Kind.RELOADING, WeaponAction.Kind.CHARGING, WeaponAction.Kind.USING]:
			_cancel_actions(); send_state(false)
	elif _state.is_kind(WeaponAction.Kind.USING) and (_sel.is_pouch() or selected_serial() != _state.serial):
		_cancel_actions()
	elif _cooldown <= 0.0 and _state.is_kind(WeaponAction.Kind.IDLE) and not _sel.is_pouch() and selected() != null and selected().count == 0 and selected_mag_size() == 1 and selected_reserve() > 0:
		_start_reload_host()

func _physics_process(delta: float) -> void:
	_view.tick_aim(self, delta, selected_weapon(), reload_remaining(), not Input.get_connected_joypads().is_empty())
	_fire_buffer = maxf(0.0, _fire_buffer - delta)
	_raise_left = SPRINT_RAISE if player.is_sprinting else maxf(0.0, _raise_left - delta)
	if can_act() and not _discrete_action(Callable(player, "action_just_pressed")): _handle_input()

func _handle_input() -> void:
	var blocked: bool = InventoryMenu.blocks_gameplay_actions()
	if blocked: _loadout_fire_blocked = player.action_pressed("fire") or player.action_just_released("fire")
	if not can_act() or blocked: cancel_touch_fire(); return
	var wheel: int = int(player.action_just_pressed("weapon_next")) - int(player.action_just_pressed("weapon_prev"))
	if wheel != 0: select_slot(_sel.slot if _sel.is_pouch() else posmod(_sel.slot + wheel, SLOT_COUNT)); return
	if not player.action_pressed("fire"): _pouch_fire_latched = false
	var fire_blocked: bool = _loadout_fire_blocked
	_loadout_fire_blocked = fire_blocked and player.action_pressed("fire")
	if _sel.pouch_ack_left > 0.0:
		if not fire_blocked and not _sel.pending_pouch.is_empty() and player.action_just_pressed("fire"): _fire_buffer = _sel.pouch_ack_left
		return
	var data: WeaponData = selected_weapon()
	if data == null: cancel_touch_fire(); return
	if player.action_just_pressed("reload") and not _sel.is_pouch(): start_reload()
	if fire_blocked or (player.thin_input == null and not TouchInput.combat_pointer_active() and Input.get_connected_joypads().is_empty()):
		if not fire_blocked: cancel_touch_fire()
		return
	_handle_fire_input(data)

func _handle_fire_input(data: WeaponData) -> void:
	if _sel.is_pouch():
		if player.action_just_pressed("fire"): _fire_buffer = 0.25 + _raise_left
		if _fire_buffer > 0.0 and _cooldown <= 0.0 and _throw_cooldown <= 0.0 and _raise_left <= 0.0:
			_fire_buffer = 0.0
			if pouch_count(_sel.pouch) > 0: _throw_pouch(_sel.pouch)
			else: select_slot(_sel.slot)
		return
	if data.charge_time > 0.0:
		if player.action_just_pressed("fire") and reload_remaining() <= 0.0:
			if selected().count > 0 and _cooldown <= 0.0:
				_state = WeaponAction.make(WeaponAction.Kind.CHARGING, data.charge_time, selected_serial(), loot.clock if Net.is_host() and loot != null else Time.get_ticks_msec() * 0.001)
				_send_action("charge", selected_serial(), -1)
			elif selected_reserve() > 0: start_reload()
		elif _state.is_kind(WeaponAction.Kind.CHARGING) and not player.action_pressed("fire"):
			if not Net.is_host(): _state.reset()
			fire()
		return
	if player.action_just_pressed("fire"): _fire_buffer = 0.15 + _raise_left
	var wants: bool = not _pouch_fire_latched and (player.action_pressed("fire") if data.automatic else _fire_buffer > 0.0)
	if wants: player.sprint_lock = 0.35
	if wants and _cooldown <= 0.0 and _pending_action <= 0.0 and not jammed() and _raise_left <= 0.0:
		if selected().count > 0 and (reload_remaining() <= 0.0 or data.shell_reload): fire()
		elif selected_mag_size() != 1 and selected_reserve() > 0 and reload_remaining() <= 0.0: start_reload()

func _unhandled_input(event: InputEvent) -> void:
	if not Net.dedicated and player.is_multiplayer_authority() and can_act() and not InventoryMenu.blocks_gameplay_actions() and _discrete_action(event.is_action_pressed):
		get_viewport().set_input_as_handled()

func _discrete_action(pressed: Callable) -> bool:
	for id: String in ItemCatalog.POUCH_ACTIONS:
		if pressed.call(ItemCatalog.POUCH_ACTIONS[id]): select_pouch(id); return true
	if pressed.call("drop_item") and not _sel.is_pouch() and selected() != null:
		_send_action("drop", selected_serial(), -1); return true
	for slot: int in SLOT_COUNT:
		if pressed.call("weapon_%d" % (slot + 1)): select_slot(slot); return true
	return false

func select_pouch(id: String) -> void:
	if not ItemCatalog.is_pouch(id) or not can_act() or not Net.can_send_run_rpc(): return
	if pouch_count(id) <= 0:
		var def: ItemDefinition = ItemCatalog.definition(id)
		notify_effect("NO %s" % (def.display_name.to_upper() if def != null else id.to_upper()), BroadcastUI.AMBER, "empty_pouch_" + id, 0.5); return
	var target: String = "" if _sel.held_pouch() == id else id
	cancel_touch_fire()
	if not Net.is_host(): _sel.pending_pouch = target; _sel.pouch_ack_left = 0.75
	_send_action("select_pouch", 0, POUCH_ORDER.find(target))

func find_touch_look_target(base_cone_deg: float = 6.2) -> Dictionary[String, Variant]:
	return WeaponCombat.find_aim_assist_target(self, camera.global_position, -camera.global_basis.z, lerpf(base_cone_deg, base_cone_deg * 0.72, _aim), false) if camera != null and is_inside_tree() else {}

func _assist_shot_dir(origin: Vector3, dir: Vector3) -> Vector3:
	var fwd: Vector3 = dir.normalized(); var data: WeaponData = selected_weapon()
	if not (TouchInput.gameplay_active or TouchInput.enabled) or _sel.is_pouch() or data == null: return fwd
	var mech: WeaponData.Mechanic = data.mechanic_kind()
	var bend_deg: float = 4.2 if data.pellets > 1 or mech in [WeaponData.Mechanic.WASH, WeaponData.Mechanic.GUST] else (3.2 if (selected() != null and selected().id == "hunting_rifle") or (_aim > 0.5 and not data.automatic and data.pellets == 1) else 3.8)
	var assist: Dictionary[String, Variant] = WeaponCombat.find_aim_assist_target(self, origin, fwd, bend_deg + 1.5, mech == WeaponData.Mechanic.REEL)
	if assist.is_empty(): return fwd
	var want: Vector3 = ((assist["shot_point"] as Vector3) - origin).normalized()
	var theta: float = acos(clampf(fwd.dot(want), -1.0, 1.0)); var axis: Vector3 = fwd.cross(want)
	if theta <= 0.0001 or axis.length_squared() <= 0.00000001: return fwd
	var max_b: float = deg_to_rad(bend_deg * clampf((float(assist["distance"]) - 0.8) / 1.7, 0.4, 1.0))
	return fwd.rotated(axis.normalized(), minf(theta * 0.90, max_b if theta <= max_b else max_b * smoothstep(0.0, 1.0, float(assist["weight"])))).normalized()

func fire() -> void:
	if not Net.can_send_run_rpc() or not can_act() or _sel.pouch_ack_left > 0.0: return
	if _sel.is_pouch(): _throw_pouch(_sel.pouch); return
	var item: ItemInstance = selected()
	if item == null: return
	_fire_buffer = 0.0
	var dir: Vector3 = _assist_shot_dir(camera.global_position, -camera.global_basis.z)
	Telemetry.run_count("shots_sent")
	if Net.is_host(): _host_shot(loot.run_id, item.serial, camera.global_position, dir, _aim > 0.5, 0); return
	var data: WeaponData = selected_weapon()
	if data.kind == WeaponData.Kind.USE:
		if WeaponCombat.can_use(self, item.id, dir):
			_view.start_gesture(equipped_id, item.id); _cooldown = data.fire_interval
			_request_shot.rpc_id(1, loot.run_id, item.serial, camera.global_position, dir, false, false)
		return
	var predict: bool = data.kind == WeaponData.Kind.HITSCAN and data.charge_time <= 0.0 and data.jam_chance == 0.0 and not player.is_sprinting and _cooldown <= 0.0 and not jammed() and item.count > 0 and (reload_remaining() <= 0.0 or data.shell_reload)
	var ads: bool = _aim > 0.5; var interval: float = _effective_fire_interval(data, item)
	if not predict: _pending_action = 0.14
	_cooldown = interval - clampf(-_cooldown, 0.0, maxf(get_process_delta_time(), get_physics_process_delta_time()))
	if item.count > 0: _in_flight_ms.append(Time.get_ticks_msec()); _in_flight_serial.append(item.serial); item.count -= 1
	if predict:
		_view.start_gesture(equipped_id, item.id)
		WeaponCombat.play_fx(loot, item.id, _view.muzzle_position(self, item.id, data), [], true)
		_view.on_shot_motion(self, item.id, data, ads, interval)
		if _state.is_kind(WeaponAction.Kind.CHARGING): _state.reset()
	_request_shot.rpc_id(1, loot.run_id, item.serial, camera.global_position, dir, ads, predict)

func _take_shot_credit(interval: float, spend: bool) -> bool:
	var now: int = Time.get_ticks_msec()
	_shot_credit = minf(interval + SHOT_JITTER_S, _shot_credit + (now - _shot_credit_ms) * 0.001)
	_shot_credit_ms = now
	if _shot_credit < interval - 0.001: return false
	if spend: _shot_credit -= interval
	return true

func _slot_with_serial(serial: int) -> ItemInstance:
	for item: ItemInstance in slots:
		if item != null and item.serial == serial: return item
	return null

func _throw_pouch(id: String) -> void:
	if id != _sel.pouch or not Net.can_send_run_rpc() or not can_act() or _throw_cooldown > 0.0 or pouch_count(id) <= 0 or InventoryMenu.is_open(): return
	if player.thin_input == null and not TouchInput.combat_pointer_active() and Input.get_connected_joypads().is_empty(): return
	_pouch_fire_latched = player.action_pressed("fire"); _throw_cooldown = THROW_COOLDOWN
	var origin: Vector3 = camera.global_position; var dir: Vector3 = -camera.global_basis.z
	if Net.is_host(): _host_throw(loot.run_id, id, origin, dir, false)
	else: _play_throw(id, origin, dir); _request_throw.rpc_id(1, loot.run_id, id, origin, dir)

@rpc("any_peer", "call_remote", "reliable")
func _request_throw(run: int, id: String, origin: Vector3, dir: Vector3) -> void:
	if _valid_sender(): _host_throw(run, id, origin, dir, true)

func _host_throw(run: int, id: String, origin: Vector3, dir: Vector3, predicted: bool) -> bool:
	if not Net.is_host() or not can_act() or run != loot.run_id or not ItemCatalog.is_pouch(id) or id != _sel.pouch or pouch_count(id) <= 0 or loot.clock - _last_throw_at < THROW_COOLDOWN * 0.6 or not _valid_origin(origin, dir): return false
	dir = dir.normalized(); _last_throw_at = loot.clock
	_set_pouch(id, pouch_count(id) - 1)
	loot.launch(id, WeaponCombat.throw_origin(get_world_3d(), origin, dir), dir, ItemCatalog.STANDARD, player)
	_play_throw(id, origin, dir)
	Net.rpc_to_run(_throw_fx, [loot.run_id, id, origin, dir, predicted])
	var emptied: bool = _sel.pouch == id and pouch_count(id) <= 0
	if emptied: _sel.pouch = ""
	send_state(emptied); return true

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _throw_fx(run: int, id: String, origin: Vector3, dir: Vector3, predicted: bool) -> void:
	if multiplayer.get_remote_sender_id() == 1 and run == loot.run_id and not (predicted and player.is_multiplayer_authority()):
		_play_throw(id, origin, dir)

func _play_throw(id: String, origin: Vector3, dir: Vector3) -> void:
	if Net.dedicated or not ItemCatalog.is_pouch(id): return
	var local: bool = player.is_multiplayer_authority()
	_view.start_gesture(equipped_id, id)
	WeaponCombat.play_fx(loot, id, origin + dir * 0.45, [], local)
	if local:
		_view.kick = maxf(_view.kick, 0.45); _view.cam_kick.x = minf(_view.cam_kick.x + deg_to_rad(0.8), deg_to_rad(5.0)); thrown.emit(id)

func add_pouch(id: String, amount: int) -> int:
	if not ItemCatalog.is_pouch(id) or amount <= 0: return maxi(amount, 0)
	var fit: int = clampi(ItemCatalog.pouch_cap(id) - pouch_count(id), 0, amount)
	_set_pouch(id, pouch_count(id) + fit); return amount - fit

func _set_pouch(id: String, value: int) -> void:
	var v: int = clampi(value, 0, ItemCatalog.pouch_cap(id))
	if id == "frag": grenades = v
	elif id == "shield_dome": domes = v

func notify_pouch_full(id: String) -> void:
	if not Net.is_host(): return
	var peer: int = player.get_multiplayer_authority()
	if peer == 1 and not Net.dedicated:
		var def: ItemDefinition = ItemCatalog.definition(id)
		if def != null: Juice.popup("%s POUCH FULL" % def.display_name.to_upper(), BroadcastUI.AMBER)
	elif peer != 1 and Net.run_peers.has(peer): _pouch_full_feedback.rpc_id(peer, loot.run_id, id)

@rpc("any_peer", "call_remote", "reliable")
func _pouch_full_feedback(run: int, id: String) -> void:
	var def: ItemDefinition = ItemCatalog.definition(id)
	if multiplayer.get_remote_sender_id() == 1 and run == loot.run_id and def != null:
		Juice.popup("%s POUCH FULL" % def.display_name.to_upper(), BroadcastUI.AMBER)

func select_slot(slot: int) -> void:
	if _sel.pouch_ack_left > 0.0: _sel.pending_pouch = ""; _fire_buffer = 0.0
	_send_action("select", selected_serial(), slot)

func swap_slots(from_slot: int, to_slot: int) -> void:
	if from_slot >= 0 and from_slot < SLOT_COUNT and to_slot >= 0 and to_slot < SLOT_COUNT and from_slot != to_slot and slots[from_slot] != null:
		_send_action("swap", slots[from_slot].serial, from_slot * SLOT_COUNT + to_slot)

func drop_slot(slot: int) -> void:
	if slot >= 0 and slot < SLOT_COUNT and slots[slot] != null: _send_action("drop_slot", slots[slot].serial, slot)

func _send_action(action: String, expected: int, slot: int) -> void:
	if not can_act(): return
	if Net.is_host(): _host_action(loot.run_id, action, expected, slot)
	else: _action.rpc_id(1, loot.run_id, action, expected, slot)

func _valid_sender() -> bool:
	var s: int = multiplayer.get_remote_sender_id()
	return Net.is_host() and s == player.get_multiplayer_authority() and Net.run_peers.has(s)

func _valid_origin(origin: Vector3, dir: Vector3) -> bool:
	return origin.is_finite() and dir.is_finite() and dir.length_squared() >= 0.5 and origin.distance_to(camera.global_position) <= 3.0 and WeaponCombat.clear_path(get_world_3d(), camera.global_position, origin)

@rpc("any_peer", "call_remote", "reliable")
func _action(run: int, action: String, expected: int, slot: int) -> void:
	if _valid_sender(): _host_action(run, action, expected, slot)

func _host_action(run: int, action: String, expected: int, slot: int) -> void:
	if not can_act() or run != loot.run_id: return
	match action:
		"select":
			if slot >= 0 and slot < SLOT_COUNT and (slot != _sel.slot or _sel.is_pouch()):
				_sel.pouch = ""; _sel.slot = slot; _begin_equip(0.22)
		"select_pouch":
			var id: String = POUCH_ORDER[slot] if slot >= 0 and slot < POUCH_ORDER.size() else ""
			if slot >= -1 and slot < POUCH_ORDER.size() and _sel.pouch != id and (id.is_empty() or pouch_count(id) > 0):
				_sel.pouch = id; _begin_equip(0.18)
		"swap": _host_swap(expected, slot)
		"drop_slot": _host_drop_slot(expected, slot)
		"reload", "drop", "charge":
			if not _sel.is_pouch() and expected != 0 and expected == selected_serial():
				if action == "reload": _start_reload_host()
				elif action == "drop": _host_drop_slot(expected, _sel.slot)
				else: _start_charge_host(expected)

func _start_charge_host(expected: int) -> void:
	var ready: bool = _cooldown <= (SHOT_JITTER_S if not player.is_multiplayer_authority() else 0.0)
	if selected_weapon().charge_time > 0.0 and ready and not _state.is_kind(WeaponAction.Kind.EQUIPPING) and not _state.is_kind(WeaponAction.Kind.RELOADING) and selected().count > 0 and (not _state.is_kind(WeaponAction.Kind.CHARGING) or player.is_multiplayer_authority()):
		_state = WeaponAction.make(WeaponAction.Kind.CHARGING, selected_weapon().charge_time, expected, loot.clock)
		_play_charge(loot.run_id, expected)
		if not player.is_multiplayer_authority(): _play_charge.rpc_id(player.get_multiplayer_authority(), loot.run_id, expected)

func _begin_equip(lock: float) -> void:
	_cancel_actions(); _cooldown = maxf(_cooldown, lock); _heat = 0.0
	_state = WeaponAction.make(WeaponAction.Kind.EQUIPPING, lock, selected_serial()); send_state()

func _host_swap(expected: int, packed: int) -> void:
	if packed < 0 or packed >= SLOT_COUNT * SLOT_COUNT: return
	@warning_ignore("integer_division")
	var from_s: int = packed / SLOT_COUNT; var to_s: int = packed % SLOT_COUNT; var moving: ItemInstance = slots[from_s]
	if from_s == to_s or moving == null or expected == 0 or moving.serial != expected: return
	var held: int = selected_serial(); var target: ItemInstance = slots[to_s]; var def: ItemDefinition = ItemCatalog.definition(moving.id); var merged: bool = false
	if target != null and def != null and def.kind != ItemDefinition.Kind.GUN and target.id == moving.id and target.tier == moving.tier:
		var room: int = mini(moving.count, def.stack_cap - target.count)
		if room > 0:
			target.count += room; moving.count -= room; merged = true
			if moving.count <= 0: slots[from_s] = null
	if not merged:
		slots[from_s] = target; slots[to_s] = moving
		_sel.slot = to_s if _sel.slot == from_s else (from_s if _sel.slot == to_s else _sel.slot)
	elif slots[from_s] == null and _sel.slot == from_s: _sel.slot = to_s
	if selected_serial() != held: _begin_equip(0.25)
	else: send_state(true)

func _host_drop_slot(expected: int, slot: int) -> void:
	if slot < 0 or slot >= SLOT_COUNT or slots[slot] == null or expected == 0 or slots[slot].serial != expected: return
	var at: Vector3 = loot.ground_at(player, -player.global_basis.z * 1.1)
	if at == Vector3.INF: at = loot.ground_at(player, Vector3.ZERO)
	if at.is_finite() and loot.spawn_pickup(slots[slot], at) != 0:
		slots[slot] = null
		if slot == _sel.slot: _cancel_actions()
		send_state(true)

@rpc("any_peer", "call_remote", "reliable")
func _play_charge(run: int, serial: int) -> void:
	var s: int = multiplayer.get_remote_sender_id()
	if (s == 1 or (s == 0 and Net.is_host())) and run == loot.run_id and selected_serial() == serial and player.is_multiplayer_authority():
		Sound.play("gun_disruptor_charge", -8.0)

func _start_reload_host() -> void:
	var def: ItemDefinition = selected_definition(); var item: ItemInstance = selected()
	if def == null or item == null or def.kind != ItemDefinition.Kind.GUN or _state.is_kind(WeaponAction.Kind.RELOADING) or item.count >= selected_mag_size() or selected_reserve() <= 0: return
	_state = WeaponAction.make(WeaponAction.Kind.RELOADING, ItemCatalog.reload_time_for(def.weapon, item.tier) * GameManager.reload_scale(), item.serial)
	send_state(false)
	if player.is_multiplayer_authority(): _reload_sound(def.weapon)

func _finish_reload(serial: int) -> void:
	var item: ItemInstance = selected()
	if not can_act() or item == null or serial != item.serial: _cancel_actions(); send_state(false); return
	var def: ItemDefinition = selected_definition()
	var mag: int = ItemCatalog.effective_mag_for_weapon(def.weapon, item.tier)
	var take: int = mini(1 if def.weapon.shell_reload else mag - item.count, selected_reserve())
	item.count += take; reserves[def.ammo_type] = selected_reserve() - take
	if def.weapon.shell_reload and item.count < mag and selected_reserve() > 0: _start_reload_host()
	else:
		send_state(false)
		if def.weapon.shell_reload and player.is_multiplayer_authority(): Sound.play("shotgun_pump", -8.0); _view.kick = 0.6

func _reload_sound(data: WeaponData) -> void:
	if data.mechanic_kind() == WeaponData.Mechanic.REEL: Sound.play("lever", -11.0, 0.83)
	else: Sound.play("reel_tick" if data.shell_reload else ("rifle_reload" if data.automatic else "reload"), -12.0 if data.shell_reload else -8.0)

@rpc("any_peer", "call_remote", "reliable")
func _request_shot(run: int, serial: int, origin: Vector3, dir: Vector3, is_aiming: bool, predicted: bool) -> void:
	if _valid_sender(): _host_shot(run, serial, origin, dir, is_aiming, Net.get_rewind_ms(multiplayer.get_remote_sender_id()), predicted)

func _host_shot(run: int, serial: int, origin: Vector3, dir: Vector3, is_aiming: bool, rewind_ms: int, predicted: bool = false) -> bool:
	var remote: bool = not player.is_multiplayer_authority()
	if not Net.is_host() or not can_act() or run != loot.run_id or serial == 0 or selected_serial() != serial or _sel.is_pouch() or player.is_sprinting or _state.kind in [WeaponAction.Kind.USING, WeaponAction.Kind.EQUIPPING] or (not remote and _cooldown > 0.0) or not _valid_origin(origin, dir): return false
	var item: ItemInstance = selected(); var def: ItemDefinition = selected_definition(); var data: WeaponData = def.weapon
	if item.count <= 0 or loot.clock < item.jam_until or (_state.is_kind(WeaponAction.Kind.RELOADING) and not data.shell_reload): return false
	if data.charge_time > 0.0:
		var ok: bool = _state.is_kind(WeaponAction.Kind.CHARGING) and _state.serial == serial and loot.clock - _state.started_at >= data.charge_time
		_state.reset()
		if not ok: return false
	var interval: float = _effective_fire_interval(data, item)
	dir = dir.normalized()
	if (remote and not _take_shot_credit(interval, false)) or not WeaponCombat.can_use(self, item.id, dir): return false
	if remote: _take_shot_credit(interval, true)
	_cancel_actions()
	if data.kind == WeaponData.Kind.USE:
		_state = WeaponAction.make(WeaponAction.Kind.USING, data.fire_interval, serial); _cooldown = data.fire_interval; player.sprint_lock = maxf(player.sprint_lock, data.fire_interval)
		_play_shot(item.id, origin, dir, [], false); Net.rpc_to_run(_shot_fx, [loot.run_id, item.id, origin, dir, [], false, false]); return true
	item.count -= 1
	_cooldown = interval if remote else interval - clampf(-_cooldown, 0.0, maxf(get_process_delta_time(), get_physics_process_delta_time()))
	if data.jam_chance > 0.0 and RNG.chance(data.jam_chance):
		item.jam_until = loot.clock + data.jam_time; _state = WeaponAction.make(WeaponAction.Kind.JAMMED, data.jam_time, serial)
		if player.is_multiplayer_authority() and not Net.dedicated: Sound.play("jam"); notify_effect("JAMMED! (2S)", BroadcastUI.PINK, "jam", 0.4)
		elif remote: _jam.rpc_id(player.get_multiplayer_authority(), loot.run_id)
		send_state(false); return true
	return _resolve_host_shot(item, def, data, origin, dir, is_aiming, rewind_ms, predicted)

func _resolve_host_shot(item: ItemInstance, def: ItemDefinition, data: WeaponData, origin: Vector3, dir: Vector3, is_aiming: bool, rewind_ms: int, predicted: bool) -> bool:
	_heat = move_toward(_heat, 0.0, maxf(0.0, loot.clock - _spread_at) * 1.6); _spread_at = loot.clock
	var spread: float = (data.spread_degrees + data.burst_spread * _heat) * ((0.25 if GameManager.has_player_mutation("hyper_focus") else 0.45) if is_aiming else 1.0)
	_heat = minf(1.0, _heat + 0.22); _shot_counter += 1
	player.begin_hit_batch()
	var traces: Array[Array] = WeaponCombat.resolve(self, item, origin, dir, RNG.rng.randi(), spread, is_aiming, data.lucky_kill_chance > 0.0 and RNG.chance(data.lucky_kill_chance), rewind_ms)
	player.end_hit_batch()
	if Net.thin_server != null: Net.thin_server.record_shot(player.peer_id(), item.id, origin, dir, traces)
	_play_shot(item.id, origin, dir, traces, is_aiming)
	Net.rpc_to_run(_shot_fx, [loot.run_id, item.id, origin, dir, traces, is_aiming, predicted])
	var emptied: bool = item.count == 0 and def.ammo_type.is_empty()
	if emptied: slots[_sel.slot] = null
	send_state(emptied); return true

func _finish_consumable(serial: int) -> void:
	var item: ItemInstance = selected(); var dir: Vector3 = -camera.global_basis.z
	if not can_act() or _sel.is_pouch() or item == null or item.serial != serial or not WeaponCombat.can_use(self, item.id, dir): return
	WeaponCombat.resolve(self, item, camera.global_position, dir, 0, 0.0, false, false, 0)
	if Net.thin_server != null: Net.thin_server.record_shot(player.peer_id(), item.id, camera.global_position, dir, [])
	item.count -= 1
	if item.count == 0: slots[_sel.slot] = null
	send_state(item.count == 0)

@rpc("any_peer", "call_remote", "reliable")
func _jam(run: int) -> void:
	if multiplayer.get_remote_sender_id() == 1 and run == loot.run_id and player.is_multiplayer_authority() and not Net.dedicated:
		Sound.play("jam"); notify_effect("JAMMED! (2S)", BroadcastUI.PINK, "jam", 0.4)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _shot_fx(run: int, id: String, origin: Vector3, dir: Vector3, traces: Array, ads: bool, predicted: bool) -> void:
	if multiplayer.get_remote_sender_id() != 1 or run != loot.run_id: return
	var typed: Array[Array] = []
	for e: Variant in traces:
		if e is Array: typed.append(e as Array)
	_play_shot(id, origin, dir, typed, ads, predicted)

func _play_shot(id: String, origin: Vector3, dir: Vector3, traces: Array[Array], ads: bool, predicted: bool = false) -> void:
	if Net.dedicated: return
	var local: bool = player.is_multiplayer_authority(); var data: WeaponData = ItemCatalog.definition(id).weapon
	var muzzle: Vector3 = _view.muzzle_position(self, id, data) if local and equipped_id == id else origin + dir * 0.55
	var m_model: Node3D = (_view.model if local else _view.remote_view) if data.mechanic_kind() == WeaponData.Mechanic.REEL and equipped_id == id else null
	if is_instance_valid(m_model) and m_model.is_inside_tree(): muzzle = m_model.to_global(ItemModels.muzzle(id))
	if not (local and (predicted or (data.kind == WeaponData.Kind.USE and _view.gesture.x > 0.0))): _view.start_gesture(equipped_id, id)
	WeaponCombat.play_fx(loot, id, muzzle, traces, local, not (local and predicted), m_model)
	if not local: return
	Telemetry.run_count("shots_confirmed"); _pending_action = 0.0
	if data.kind == WeaponData.Kind.USE: player.sprint_lock = maxf(player.sprint_lock, _view.gesture.x)
	elif not _in_flight_ms.is_empty(): _in_flight_ms.remove_at(0); _in_flight_serial.remove_at(0)
	if not predicted:
		_view.on_shot_motion(self, id, data, ads, _effective_fire_interval(data, selected()))
		if _state.is_kind(WeaponAction.Kind.CHARGING): _state.reset()
	elif data.mechanic_kind() == WeaponData.Mechanic.REEL and equipped_id == id: _view.harpoon_left = ShotFX.HARPOON_DURATION

func _stack_slot(item: ItemInstance) -> int:
	var def: ItemDefinition = ItemCatalog.definition(item.id)
	if def.kind != ItemDefinition.Kind.GUN:
		for i: int in SLOT_COUNT:
			var o: ItemInstance = slots[i]
			if o != null and o.id == item.id and o.tier == item.tier and o.count + item.count <= def.stack_cap: return i
	return -1

func accept_pickup(item: ItemInstance, return_overflow: bool = false) -> ItemInstance:
	if ItemCatalog.is_pouch(item.id):
		var left: int = add_pouch(item.id, item.count)
		if left <= 0: return null
		item.count = left
		if return_overflow: return item
		if Net.is_host() and loot != null: _drop_at(item, -player.global_basis.z * 1.1)
		return null
	var stack: int = _stack_slot(item)
	if stack >= 0: slots[stack].count += item.count; return null
	var idx: int = slots.find(null); idx = _sel.slot if idx < 0 else idx
	var replaced: ItemInstance = slots[idx]; slots[idx] = item
	var def: ItemDefinition = ItemCatalog.definition(item.id)
	if def != null and def.kind == ItemDefinition.Kind.GUN and not def.ammo_type.is_empty() and not _seeded_ammo.has(def.ammo_type):
		_seeded_ammo[def.ammo_type] = true
		var cap: int = int(ItemCatalog.CAPS[def.ammo_type])
		var starter: int = mini(cap, maxi(ItemCatalog.effective_mag_for_weapon(def.weapon, item.tier) * 2, int(cap * 0.5)))
		reserves[def.ammo_type] = mini(cap, maxi(reserves[def.ammo_type] if reserves.has(def.ammo_type) else 0, starter))
	if idx == _sel.slot: _cancel_actions()
	return replaced

func spill() -> void:
	if not Net.is_host() or loot == null: return
	_cancel_actions()
	for i: int in SLOT_COUNT:
		if slots[i] != null: _drop_at(slots[i], Vector3.FORWARD.rotated(Vector3.UP, i * TAU / SLOT_COUNT) * 0.9); slots[i] = null
	var spot: int = 0
	for id: String in ItemCatalog.POUCH_CAPS:
		var c: int = pouch_count(id)
		if c <= 0: continue
		_set_pouch(id, 0)
		var p: ItemInstance = loot.make_item(id)
		if p != null: p.count = c; _drop_at(p, Vector3.BACK.rotated(Vector3.UP, (spot + 0.5) * TAU / SLOT_COUNT) * 0.6); spot += 1

func _drop_at(item: ItemInstance, offset: Vector3) -> void:
	var at: Vector3 = loot.ground_at(player, offset)
	if at == Vector3.INF: at = loot.ground_at(player, Vector3.ZERO)
	loot.spawn_pickup(item, player.global_position if at == Vector3.INF else at)

func _carried_types() -> Dictionary[String, int]:
	var types: Dictionary[String, int] = {}
	for item: ItemInstance in slots:
		var def: ItemDefinition = ItemCatalog.definition(item.id) if item != null else null
		if def != null and not def.ammo_type.is_empty():
			types[def.ammo_type] = maxi(types[def.ammo_type] if types.has(def.ammo_type) else 0, ItemCatalog.effective_mag_for_weapon(def.weapon, item.tier))
	return types

func can_collect_ammo() -> bool:
	for t: String in _carried_types():
		if (reserves[t] if reserves.has(t) else 0) < int(ItemCatalog.CAPS[t]): return true
	return false

func collect_ammo(full: bool = false) -> bool: return _adjust_ammo(full, -1.0)
func top_up_ammo(fraction: float) -> bool: return _adjust_ammo(false, fraction)

func _adjust_ammo(full: bool, floor_frac: float) -> bool:
	if not Net.is_host(): return false
	var changed: bool = false; var types: Dictionary[String, int] = _carried_types(); var frac: float = GameManager.ammo_pickup_fraction()
	for t: String in types:
		var old: int = reserves[t] if reserves.has(t) else 0; var cap: int = int(ItemCatalog.CAPS[t])
		var target: int = roundi(cap * floor_frac) if floor_frac >= 0.0 else (cap if full else mini(old + maxi(1, maxi(roundi(types[t] * frac), roundi(cap * AMMO_PICKUP_CAP_SHARE * frac / 0.4))), cap))
		if target > old: reserves[t] = target; changed = true
	if changed: send_state(false)
	return changed

func earn_scrap(amount: int) -> void:
	if not Net.is_host(): return
	scrap += amount; send_state(false)
	var peer: int = player.get_multiplayer_authority()
	if peer == 1 and not Net.dedicated: Juice.popup("+%d SCRAP" % amount, BroadcastUI.AMBER)
	elif peer != 1 and Net.run_peers.has(peer): _scrap_feedback.rpc_id(peer, loot.run_id, amount)

@rpc("any_peer", "call_remote", "reliable")
func _scrap_feedback(run: int, amount: int) -> void:
	if multiplayer.get_remote_sender_id() == 1 and run == loot.run_id: Juice.popup("+%d SCRAP" % amount, BroadcastUI.AMBER)

func spend_scrap(amount: int) -> bool:
	if not Net.is_host() or amount < 0 or scrap < amount: return false
	scrap -= amount; send_state(false); return true

func send_state(update_public: bool = true) -> void:
	if not Net.is_host() or loot == null: return
	revision += 1
	if update_public: _refresh_equip()
	var r_left: float = reload_remaining()
	if update_public or r_left > 0.0 or _public_reloading:
		_public_reloading = r_left > 0.0
		Net.rpc_to_run(_equip_state, [loot.run_id, revision, equipped_id, equipped_tier, r_left, _reload_total])
	var item: ItemInstance = selected()
	var jam_left: float = maxf(0.0, item.jam_until - loot.clock) if item != null and not _sel.is_pouch() else 0.0
	if jam_left > 0.0 and _state.is_kind(WeaponAction.Kind.IDLE): _state = WeaponAction.make(WeaponAction.Kind.JAMMED, jam_left, item.serial)
	var peer: int = player.get_multiplayer_authority()
	if peer != 1 and Net.run_peers.has(peer): sync_private_to(peer)

func sync_private_to(peer: int) -> void:
	var rows: Array[Array] = []
	for item: ItemInstance in slots: rows.append(item.encode() if item != null else [])
	var item: ItemInstance = selected()
	var jam_left: float = maxf(0.0, item.jam_until - loot.clock) if item != null and not _sel.is_pouch() else 0.0
	_private_state.rpc_id(peer, loot.run_id, revision, rows, reserves, _sel.slot, _sel.pouch, scrap, grenades, domes, reload_remaining(), _reload_total, jam_left, _state.remaining if _state.is_kind(WeaponAction.Kind.EQUIPPING) else 0.0)

func sync_equip_to(peer: int) -> void:
	_equip_state.rpc_id(peer, loot.run_id, revision, equipped_id, equipped_tier, reload_remaining(), _reload_total)

@rpc("any_peer", "call_remote", "reliable")
func _private_state(run: int, rev: int, rows: Array, stash: Dictionary, slot: int, pouch: String, new_scrap: int, frags: int, shield_domes: int, reload_left: float, reload_total: float, jam_left: float, cooldown: float) -> void:
	if multiplayer.get_remote_sender_id() != 1 or run != loot.run_id or rev <= _private_revision or not player.is_multiplayer_authority(): return
	_private_revision = rev; var old_serial: int = selected_serial(); var old_reload: float = reload_remaining()
	for i: int in SLOT_COUNT: slots[i] = ItemInstance.decode(rows[i] as Array)
	for i: int in _in_flight_serial.size():
		var held: ItemInstance = _slot_with_serial(_in_flight_serial[i])
		if held != null: held.count = maxi(0, held.count - 1)
	reserves.clear()
	for k: Variant in stash: reserves[str(k)] = int(stash[k])
	_sel.slot = slot; _sel.pouch = pouch; scrap = new_scrap; grenades = frags; domes = shield_domes; _cooldown = maxf(_cooldown, cooldown)
	if _sel.pouch_ack_left > 0.0 and _sel.pouch == _sel.pending_pouch:
		_sel.pouch_ack_left = 0.0; _fire_buffer = 0.25 + _raise_left if _fire_buffer > 0.0 else 0.0
	if reload_left > 0.0:
		_state = WeaponAction.make(WeaponAction.Kind.RELOADING, reload_left, selected_serial()); _state.total = maxf(reload_total, 0.01)
	elif jam_left > 0.0: _state = WeaponAction.make(WeaponAction.Kind.JAMMED, jam_left, selected_serial())
	elif cooldown > 0.0: _state = WeaponAction.make(WeaponAction.Kind.EQUIPPING, cooldown, selected_serial())
	elif not (_state.is_kind(WeaponAction.Kind.CHARGING) and old_serial == selected_serial() and not _sel.is_pouch()): _state.reset()
	_refresh_equip()
	if reload_left > 0.0 and (old_reload < reload_left or old_serial != selected_serial()): _reload_sound(selected_weapon())

@rpc("any_peer", "call_remote", "reliable")
func _equip_state(run: int, rev: int, id: String, tier: int, left: float, total: float) -> void:
	if multiplayer.get_remote_sender_id() != 1 or run != loot.run_id or rev <= _public_revision: return
	_public_revision = rev; _view.remote_reload = Vector2(left, total)
	if not player.is_multiplayer_authority(): _apply_equip(id, tier)

func _refresh_equip() -> void:
	if _sel.is_pouch() and pouch_count(_sel.pouch) <= 0: _sel.pouch = ""
	var id: String = _sel.pouch if _sel.is_pouch() else (selected().id if selected() != null else "")
	_apply_equip(id, 0 if _sel.is_pouch() else (selected().tier if selected() != null else 0))
	if player.is_multiplayer_authority():
		_view.mark_model_switch(-(POUCH_ORDER.find(_sel.pouch) + 10) if _sel.is_pouch() else selected_serial())

func _apply_equip(id: String, tier: int) -> void:
	var changed: bool = equipped_id != id or equipped_tier != tier
	var upgraded: bool = equipped_id == id and tier > equipped_tier and not id.is_empty()
	var prev: String = equipped_id; equipped_id = id; equipped_tier = tier
	var def: ItemDefinition = ItemCatalog.definition(id)
	player.holding_leaky = def != null and def.weapon.held_suit_drain > 0.0
	if player.holding_leaky: player.leaky_drain = def.weapon.held_suit_drain
	if not changed or Net.dedicated: return
	_view.apply_equip(self, prev, id, tier, upgraded)
	weapon_changed.emit(def.weapon if def != null else null)
