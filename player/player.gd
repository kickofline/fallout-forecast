class_name Player
extends CharacterBody3D
## First-person hazmat exterminator: owner movement/look, host vitals and Life state machine.

signal sheltered_changed(is_sheltered: bool)
signal exposed_changed(is_exposed: bool)
signal damaged(amount: float)
signal hurt_from(position: Vector3)
signal state_changed(new_state: String)

enum Life { OK, DOWNED, TURNED, OUT }

const WORLD_LAYER := 1 << 0
const PLAYER_LAYER := 1 << 1
const ENEMY_LAYER := 1 << 2
const LIFE_NAMES: Array[String] = ["ok", "downed", "turned", "out"]
const ReviveSpot := preload("res://player/revive_spot.gd")
const Puddle := preload("res://weather/puddle.gd")
const DamageNumbers := preload("res://weapons/damage_number.gd")

@export var walk_speed := 5.0
@export var sprint_speed := 8.0
@export var crouch_speed := 2.5
@export var crawl_speed := 1.0
@export var turned_speed := 5.5
@export var ground_accel := 60.0
@export var air_accel := 12.0
@export var jump_velocity := 4.8
@export var coyote_time := 0.12
@export var jump_buffer := 0.12
@export var stand_height := 1.8
@export var crouch_height := 1.1
@export var downed_height := 0.7
@export var crouch_transition_speed := 8.0
@export var max_health := 100.0
@export var revive_health := 50.0
@export var bleed_out_time := 20.0
@export var coop_bleed_out_time := 30.0
@export var turned_health := 60.0
@export var melee_damage := 15.0
@export var melee_range := 2.2
@export var melee_cooldown := 0.9
@export var leaky_drain := 2.0
@export var mouse_sensitivity := 0.0025
@export var pad_look_speed := 3.0
@export var max_pitch_degrees := 88.0

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var is_crouching := false
var is_sprinting := false
var sheltered := false
var in_puddle := false
var exposed := true
var health := 100.0
var suit_integrity := 100.0
var static_charge := 0.0
var bleed_left := 0.0
var self_revives := 1
var display_name := "You"
var suit_color := Color(1.0, 0.85, 0.2)
var skin := 0
var holding_leaky := false
var aiming := false
var sprint_lock := 0.0
var invulnerable := false
var weapon_name: String = ""
var ammo: int = 0
var max_ammo: int = 0
var interact_prompt := ""
var interact_progress := 0.0
var look_locked := false
var thin_input: ThinClientInput
var _life: Life = Life.OK
var state: String:
	get: return LIFE_NAMES[_life]
	set(v):
		var idx := LIFE_NAMES.find(v)
		_life = (idx as Life) if idx >= 0 else Life.OK
		is_crouching = is_crouching and _life == Life.OK
		if is_inside_tree(): _apply_state_visuals()

var _grace := Vector2.ZERO  # x = hit i-frames, y = revive grace
var _hazards := Vector2(-1.0, 0.0)  # x = rain warning, y = acid blood cd
var _jump_timers := Vector2.ZERO  # x = coyote, y = jump buffer
var _sync_timers := Vector2.ZERO  # x = transform, y = vitals
var _feel := Vector3.ZERO  # x = step_dist, y = air_speed, z = melee_left
var _touch_assist := Vector3.ZERO  # x,y = last delta, z = linger
var _enemy_pull := Vector3.ZERO
var _applied_pull := Vector3.ZERO
var _run_spawn := Vector3.ZERO
var _net_pos := Vector3.INF
var _net_rot := Vector2.ZERO
var _net_age := 0.0
var _height := 1.8
var _hold := 0.0
var _last_headshot_ms := 0
var _fall_retry_ms := 0
var _exposure_dirty := true
var _hit_batch_depth := 0
var _hit_batch: Dictionary[int, Array] = {}
var _history: PosHistory = PosHistory.new()
var _point_query := PhysicsPointQueryParameters3D.new()
var _hold_target: Interactable
var _numbers: DamageNumbers

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collider: CollisionShape3D = $CollisionShape3D
@onready var roof_check: RayCast3D = $RoofCheck

func peer_id() -> int: return thin_input.id if thin_input else get_multiplayer_authority()
func action_pressed(action: StringName) -> bool: return thin_input.pressed(action) if thin_input else Input.is_action_pressed(action)
func action_just_pressed(action: StringName) -> bool: return thin_input.just_pressed(action) if thin_input else Input.is_action_just_pressed(action)
func action_just_released(action: StringName) -> bool: return thin_input.just_released(action) if thin_input else Input.is_action_just_released(action)
func is_exposed() -> bool: return exposed
func can_self_revive() -> bool: return _life == Life.DOWNED and GameManager.is_solo() and self_revives > 0
func current_bleed_out_time() -> float: return bleed_out_time if GameManager.is_solo() else coop_bleed_out_time
func sample_position(target_ms: int) -> Vector3: return _history.sample(target_ms, global_position)
func heal(amount: float) -> void: health = minf(health + amount, max_health) if (Net.is_host() and _life == Life.OK) else health
func begin_hit_batch() -> void: _hit_batch_depth += 1
func sync_transform_to_peer(peer: int) -> void: _relay_transform.rpc_id(peer, global_position, rotation.y, head.rotation.x, velocity, is_crouching)
func apply_max_health_bonus(bonus: float) -> void:
	if Net.is_host() and bonus > 0.0:
		max_health += bonus
		health = minf(max_health, health + bonus) if _life == Life.OK else health

func _ready() -> void:
	add_to_group("players")
	_run_spawn = global_position
	collider.shape = collider.shape.duplicate()
	_height = stand_height
	_apply_height()
	head.position.y = _height - 0.15
	max_health = 100.0 + GameManager.bonus_max_health()
	health = max_health
	_point_query.collide_with_areas = true
	_point_query.collide_with_bodies = false
	var old := get_node_or_null("BodyModel")
	if old: remove_child(old); old.queue_free()
	var body := Node3D.new(); body.name = "BodyModel"; body.set_script(preload("res://player/player_model.gd")); add_child(body)
	var spot := ReviveSpot.new(); spot.name = "ReviveSpot"; add_child(spot)
	if DisplayServer.get_name() != "headless" and not Net.dedicated:
		var fx := Node3D.new(); fx.name = "ExposureFX"; fx.set_script(preload("res://player/exposure_fx.gd")); add_child(fx)
	_apply_state_visuals()
	camera.current = is_multiplayer_authority() and not thin_input
	if camera.current:
		add_to_group("local_player")
		if OS.has_feature("web"): camera.far = 95.0
		else: TouchInput.capture_pointer()

func _unhandled_input(event: InputEvent) -> void:
	if thin_input or not is_multiplayer_authority() or GameManager.awaiting_tape_choice or InventoryMenu.is_open(): return
	if event is InputEventMouse and (event as InputEventMouse).device == InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look((event as InputEventMouseMotion).relative * Settings.mouse_sensitivity)
	elif event.is_action_pressed("pause"): TouchInput.release_pointer()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		TouchInput.capture_pointer()

func touch_look(css_relative: Vector2) -> void:
	var d := TouchInput.look_delta(css_relative)
	if TouchInput.gameplay_active and _life == Life.OK and not look_locked:
		_touch_assist = Vector3(d.x, d.y, 0.10)
		var holder := get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder
		var assist := holder.find_touch_look_target(6.2) if holder else {}
		d *= 1.0 - (0.38 if aiming else 0.33) * smoothstep(0.0, 1.0, float(assist.get("weight", 0.0))) if not assist.is_empty() else 1.0
	_look(d)

func _process(delta: float) -> void:
	_net_step(delta)
	if _net_pos != Vector3.INF and not is_multiplayer_authority():
		_net_age += delta
		var b := 1.0 - exp(-14.0 * delta)
		global_position = global_position.lerp(_net_pos + velocity * minf(_net_age, 0.1), b)
		rotation.y = lerp_angle(rotation.y, _net_rot.x, b)
		head.rotation.x = lerpf(head.rotation.x, _net_rot.y, b)
	if Net.is_host(): _host_tick(delta)

func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority(): return
	if thin_input: thin_input.advance()
	if GameManager.awaiting_tape_choice or not Net.can_send_run_rpc(): return
	if _life == Life.OUT:
		velocity = Vector3.ZERO; interact_prompt = ""; return
	_step_look(delta)
	var blocked := InventoryMenu.blocks_gameplay_actions()
	if not _step_movement(delta, blocked): return
	_update_shelter()
	if thin_input and action_just_pressed("ping") and not GameManager.is_voting(): Net.thin_server.ping(self)
	_handle_interact(delta, blocked)
	match _life:
		Life.OK:
			if not blocked and action_just_pressed("ready_up") and not GameManager.is_voting():
				GameManager.ready_up(thin_input.id if thin_input else 0)
		Life.TURNED:
			_feel.z -= delta
			if action_just_pressed("fire") and _feel.z <= 0.0:
				_feel.z = melee_cooldown
				if Net.is_host(): _melee()
				else: _request_melee.rpc_id(1)
		Life.DOWNED, Life.OUT: pass

func _step_look(delta: float) -> void:
	if thin_input:
		if thin_input.has_look and not look_locked:
			rotation.y = thin_input.look.x
			var lim := deg_to_rad(max_pitch_degrees)
			head.rotation.x = clampf(thin_input.look.y, -lim, lim)
		return
	var pad := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if pad != Vector2.ZERO and not InventoryMenu.is_open(): _look(pad * pad_look_speed * delta)
	_touch_assist.z = maxf(0.0, _touch_assist.z - delta)
	var active := maxf(clampf(TouchInput.movement.length(), 0.0, 1.0) * 0.85, clampf(_touch_assist.z / 0.10, 0.0, 1.0))
	var holder := get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder if (TouchInput.gameplay_active and _life == Life.OK and not look_locked and not InventoryMenu.is_open() and not GameManager.is_voting() and active > 0.01) else null
	if holder == null: return
	var assist := holder.find_touch_look_target(5.5)
	if assist.is_empty(): return
	var v: Vector3 = (assist["shot_point"] as Vector3) - camera.global_position
	var flat_len := sqrt(v.x * v.x + v.z * v.z)
	var dyaw := wrapf(atan2(-v.x, -v.z) - rotation.y, -PI, PI)
	var ang := float(assist["angle"])
	if (flat_len < 0.01 and absf(v.y) < 0.01) or ang <= deg_to_rad(0.35) or (_touch_assist.z > 0.0 and absf(_touch_assist.x) > 0.008 and (-_touch_assist.x) * dyaw < 0.0): return
	var pull := active * smoothstep(0.0, 0.25, ang / maxf(float(assist["cone"]), 0.0001)) * smoothstep(0.0, 1.0, float(assist["weight"]))
	var wy := minf(deg_to_rad(18.0) * pull, 0.45 * absf(dyaw) / maxf(delta, 0.001))
	_look(Vector2(-move_toward(0.0, dyaw, wy * delta), -move_toward(0.0, atan2(v.y, maxf(flat_len, 0.001)) - head.rotation.x, deg_to_rad(7.5) * pull * delta)))

func _step_movement(delta: float, blocked: bool) -> bool:
	var floored := is_on_floor()
	_jump_timers = Vector2(coyote_time if floored else _jump_timers.x - delta, jump_buffer if (not blocked and action_just_pressed("jump")) else _jump_timers.y - delta)
	velocity.y -= 0.0 if floored else gravity * delta
	is_crouching = _life == Life.OK and ((not blocked and action_pressed("crouch")) or (is_crouching and test_move(global_transform, Vector3.UP * (stand_height - _height + 0.05))))
	_height = move_toward(_height, downed_height if _life == Life.DOWNED else (crouch_height if is_crouching else stand_height), crouch_transition_speed * delta)
	_apply_height()
	head.position.y = minf(lerpf(head.position.y, _height - 0.15, 1.0 - exp(-20.0 * delta)), _height - 0.06)
	var jumped := _jump_timers.x > 0.0 and _jump_timers.y > 0.0 and not is_crouching and _life != Life.DOWNED
	velocity.y = jump_velocity * GameManager.jump_scale() if jumped else velocity.y
	_jump_timers = Vector2.ZERO if jumped else _jump_timers
	var inp := thin_input.move if thin_input else (Input.get_vector("move_left", "move_right", "move_forward", "move_back") + TouchInput.movement).limit_length()
	sprint_lock = maxf(0.0, sprint_lock - delta)
	is_sprinting = _life == Life.OK and action_pressed("sprint") and not is_crouching and inp.y < -0.1 and not aiming and sprint_lock <= 0.0
	var ok_speed := (crouch_speed if is_crouching else (sprint_speed if is_sprinting else walk_speed)) * GameManager.player_speed_scale()
	var spd := crawl_speed if _life == Life.DOWNED else (turned_speed if _life == Life.TURNED else (minf(ok_speed, walk_speed * 0.7) if aiming else ok_speed))
	var dir := transform.basis * Vector3(inp.x, 0.0, inp.y)
	var own := velocity - _applied_pull
	var horiz := Vector2(own.x, own.z).move_toward(Vector2(dir.x, dir.z) * spd, (ground_accel if floored else air_accel) * delta)
	horiz += _puddle_pull(delta) if (_life == Life.OK and GameManager.has_mutation("undertow")) else Vector2.ZERO
	_enemy_pull = _enemy_pull.move_toward(Vector3.ZERO, 22.0 * delta)
	_applied_pull = _enemy_pull if _life == Life.OK else Vector3.ZERO
	velocity = Vector3(horiz.x, velocity.y, horiz.y) + _applied_pull
	var req := velocity
	move_and_slide()
	if global_position.y < -20.0:
		teleport(Transform3D(global_basis, _run_spawn))
		roof_check.force_raycast_update()
		_update_shelter()
		return false
	for i: int in (0 if velocity.is_equal_approx(req) else get_slide_collision_count()):
		_applied_pull = _applied_pull.slide(get_slide_collision(i).get_normal())
	_step_audio_feel()
	return true

func _puddle_pull(delta: float) -> Vector2:
	var pull := Vector2.ZERO
	var mul := 0.3 if GameManager.has_player_mutation("hydro_skin") else 1.0
	for node: Node in get_tree().get_nodes_in_group("puddles"):
		var p := node as Puddle
		var r := p.radius() if p else 0.0
		var flat := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z) if p else Vector2.ZERO
		var d := flat.length()
		pull += flat / d * (22.0 * (1.0 - clampf(d / (r + 1.8), 0.0, 1.0)) * mul * delta) if (r > 0.25 and d > 0.25 and d < r + 1.8) else Vector2.ZERO
	return pull

func _host_tick(delta: float) -> void:
	_grace = Vector2(maxf(0.0, _grace.x - delta), maxf(0.0, _grace.y - delta))
	invulnerable = _grace.x > 0.0 or _grace.y > 0.0
	_hazards.y = maxf(0.0, _hazards.y - delta)
	var hazard := acid_hazard()
	_hazards.x = -1.0 if not WeatherManager.is_storm_active() else (0.8 if (hazard == "rain" and _hazards.x < 0.0) else (maxf(0.0, _hazards.x - delta) if _hazards.x > 0.0 else _hazards.x))
	static_charge = clampf(static_charge + delta * (0.26 if Vector2(velocity.x, velocity.z).length() > 5.8 else -0.14), 0.0, 1.0) if (_life == Life.OK and GameManager.has_mutation("static_charge")) else 0.0
	match _life:
		Life.OK:
			if _grace.y > 0.0: return
			health = minf(health + 2.5 * delta, max_health) if (GameManager.has_player_mutation("hydro_skin") and hazard == "rain" and suit_integrity > 0.0) else health
			var drain := suit_drain_rate(hazard)
			if drain > 0.0:
				if suit_integrity > 0.0: suit_integrity = maxf(suit_integrity - drain * delta, 0.0)
				else: take_damage(drain * delta)
		Life.DOWNED:
			bleed_left -= delta * (2.0 if hazard == "rain" or hazard == "puddle" else 1.0)
			if bleed_left <= 0.0:
				health = turned_health if not GameManager.is_solo() else health
				if not GameManager.is_solo(): GameManager.record_turned(self)
				_set_life(Life.OUT if GameManager.is_solo() else Life.TURNED)
		Life.TURNED: _history.record(global_position)
		Life.OUT: pass

func _step_audio_feel() -> void:
	var floored := is_on_floor()
	var step := get_position_delta()
	_feel.x += Vector2(step.x, step.z).length() if (floored and (_life == Life.OK or _life == Life.TURNED)) else 0.0
	if _feel.x >= 1.9:
		_feel.x = 0.0
		_play_footstep()
	if not floored:
		_feel.y = minf(_feel.y, velocity.y)
		return
	if _feel.y < -4.5:
		var base_y := head.position.y
		var tw := head.create_tween()
		tw.tween_property(head, "position:y", base_y - clampf(-_feel.y * 0.012, 0.04, 0.12), 0.06)
		tw.tween_property(head, "position:y", base_y, 0.18)
		Sound.play("step_%d" % (randi() % 4), -12.0, 0.8)
		Juice.shake(0.12)
	_feel.y = 0.0

func _play_footstep() -> void:
	if in_puddle:
		Sound.play("splash_%d" % (randi() % 2), -14.0, randf_range(0.9, 1.1))
		if is_multiplayer_authority() and velocity.length() > 6.0:
			ShotFX.puff(get_parent(), global_position + Vector3.UP * 0.1, Color(0.6, 0.75, 0.85, 0.6), 0.18, 0.35)
		return
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3, global_position + Vector3.DOWN * 0.6, WORLD_LAYER, [get_rid()]))
	var path := str((hit.collider as Node).get_path()).to_lower() if (not hit.is_empty() and hit.collider) else ""
	for key: String in ["grass", "lawn", "park", "yard", "planter", "porch", "deck", "pavilion", "wood", "gazebo"]:
		if path.contains(key):
			var grass := key in ["grass", "lawn", "park", "yard", "planter"]
			Sound.play("step_%s_%d" % ["grass" if grass else "wood", randi() % 2], -16.0 if grass else -15.0, randf_range(0.9, 1.1))
			return
	Sound.play("step_%d" % (randi() % 4), -20.0)

func take_damage(amount: float, _source: Node = null, continuous := false) -> void:
	if not Net.is_host(): return
	match _life:
		Life.OK:
			if invulnerable: return
			health = maxf(health - amount, 0.0)
			damaged.emit(amount)
			if _source is Node3D and amount >= 1.0:
				var at := (_source as Node3D).global_position
				if is_multiplayer_authority(): hurt_from.emit(at)
				elif Net.is_online(): _receive_hurt_from.rpc_id(get_multiplayer_authority(), at)
			if not continuous:
				_grace.x = maxf(_grace.x, 0.65) if (health > 0.0 and (_source != null or amount >= 4.0)) else _grace.x
				invulnerable = _grace.x > 0.0 or _grace.y > 0.0
				_retaliate_mutations(amount, _source)
			if health <= 0.0:
				bleed_left = current_bleed_out_time()
				_set_life(Life.DOWNED)
		Life.TURNED:
			health = maxf(health - amount, 0.0)
			damaged.emit(amount)
			if health <= 0.0: _set_life(Life.OUT)
		Life.DOWNED, Life.OUT: pass

func _retaliate_mutations(amount: float, source: Node) -> void:
	if GameManager.has_mutation("static_charge") and static_charge >= 0.25 and source is EnemyBase:
		var atk := source as EnemyBase
		var shock := lerpf(15.0, 45.0, static_charge)
		static_charge = 0.0
		atk.stagger(0.6)
		atk.take_damage(shock, self)
		atk.knockback(Vector3(atk.global_position.x - global_position.x, 0.0, atk.global_position.z - global_position.z).normalized() * 7.5)
		GameManager.broadcast_arc([global_position + Vector3.UP * 1.1, atk.global_position + Vector3.UP], Color(1.0, 0.92, 0.35))
	if not (GameManager.has_player_mutation("acid_blood") and amount >= 2.0 and _hazards.y <= 0.0): return
	_hazards.y = 1.5
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as EnemyBase
		if e and e.health > 0.0 and e.global_position.distance_to(global_position) <= 4.0:
			e.take_damage(28.0, self)
			e.knockback(Vector3(e.global_position.x - global_position.x, 0.0, e.global_position.z - global_position.z).normalized() * 5.0)
	GameManager.broadcast_blast(global_position + Vector3.UP * 0.9, 1.4, Color(0.62, 1.0, 0.25, 0.85))

func pull_from_enemy(impulse: Vector3) -> void:
	if not Net.is_host(): return
	var scaled := impulse * (0.3 if GameManager.has_player_mutation("hydro_skin") else 1.0)
	if is_multiplayer_authority(): _enemy_pull = scaled
	else: _receive_enemy_pull.rpc_id(get_multiplayer_authority(), scaled)

func revive(by: Node) -> void:
	if _life != Life.DOWNED: return
	health = revive_health
	_grace = Vector2(3.0, 3.0)
	invulnerable = true
	self_revives -= int(by == self)
	suit_integrity = maxf(suit_integrity, 30.0) if by == self else suit_integrity
	if by != self: GameManager.record_revive(by, self)
	_set_life(Life.OK)

## Host-only debug restore: back to OK without the downed-revive rules.
func force_ok() -> void:
	if Net.is_host() and _life != Life.OK: _set_life(Life.OK)

func grant_grace(seconds: float) -> void:
	_grace.x = maxf(_grace.x, seconds)
	invulnerable = true

func on_clearing() -> void:
	self_revives = 1
	if _life != Life.TURNED and _life != Life.OUT: return
	health = max_health
	suit_integrity = 50.0 if GameManager.is_solo() else 100.0
	_set_life(Life.OK)
	var spawns := get_tree().get_nodes_in_group("player_spawn")
	if not spawns.is_empty(): teleport((spawns.pick_random() as Node3D).global_transform)

func _set_life(next: Life) -> void:
	if next != _life and next != Life.OK:
		Perf.mark("player state " + LIFE_NAMES[next])
		if Net.thin_server and next == Life.DOWNED: Net.thin_server.record_down(peer_id())
	_life = next
	is_crouching = is_crouching and _life == Life.OK
	_apply_state_visuals()
	state_changed.emit(state)
	match _life:
		Life.DOWNED, Life.TURNED: Sound.play_at(state, global_position)
		Life.OK: Sound.play_at("revive", global_position)
		Life.OUT: pass

func _melee() -> void:
	var fwd := -global_basis.z
	for p: Player in GameManager.players():
		var to := p.global_position - global_position
		if p != self and p._life == Life.OK and to.length() <= melee_range and fwd.dot(to.normalized()) > 0.2:
			p.take_damage(melee_damage, self)

func teleport(xf: Transform3D) -> void:
	if is_multiplayer_authority(): _teleport(xf)
	else: _teleport.rpc_id(get_multiplayer_authority(), xf)

func grant(item: String) -> void:
	if not Net.is_host() or not item.begins_with("weapon:"): return
	var id := ItemCatalog.id_for_weapon_path(item.trim_prefix("weapon:"))
	if id != "" and id != "disruptor":
		var loot := RunLoot.find(get_tree())
		var at := loot.ground_at(self, -global_basis.z)
		loot.spawn_item(id, global_position if at == Vector3.INF else at)

func targeted_item_info() -> Dictionary:
	if not is_instance_valid(_hold_target): return {}
	if _hold_target is WorldPickup:
		var p := _hold_target as WorldPickup
		return {"id": p.item.id, "tier": p.item.tier, "count": p.item.count, "price": 0, "source": "pickup"} if p.item else {}
	var pad := _hold_target as SupplyInteract
	var station := pad.get_parent() as SupplyStation if pad else null
	if station == null: return {}
	if pad.mode == "upgrade":
		var holder := get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder
		var held := holder.selected() if holder and holder.active_pouch.is_empty() else null
		var def := ItemCatalog.definition(held.id) if held else null
		if def == null or def.kind != ItemDefinition.Kind.GUN: return {}
		var is_max := held.tier >= ItemCatalog.MAX_TIER
		return {"id": held.id, "tier": held.tier, "next_tier": mini(held.tier + 1, ItemCatalog.MAX_TIER),
				"max_tier": is_max, "count": held.count, "price": 0 if is_max else ItemCatalog.upgrade_cost(held.tier), "source": "upgrade"}
	var offer := station.offer_for(pad.mode)
	return {"id": str(offer[0]), "tier": int(offer[1]), "price": int(offer[2]), "source": "vending"} if not offer.is_empty() else ({"id": "ammo_box", "tier": 0, "price": 5, "source": "vending"} if pad.mode == "ammo" else {})

func _pick_interactable() -> Interactable:
	var best: Interactable = null
	var best_score := INF
	var fwd := -camera.global_basis.z
	var space := get_world_3d().direct_space_state
	for node: Node in ([] if (_life == Life.TURNED or GameManager.is_voting()) else get_tree().get_nodes_in_group("interactables")):
		var it := node as Interactable
		if it == null or not it.is_visible_in_tree() or not it.can_interact(self): continue
		var dist := global_position.distance_to(it.global_position)
		var keep := it == _hold_target and _hold > 0.0
		var pos := (it as WorldPickup).interact_point() if it is WorldPickup else it.global_position
		var align := fwd.dot((pos - camera.global_position).normalized())
		if dist > it.radius + (0.6 if keep else 0.0): continue
		if not keep and not (it.get_parent() == self and _life == Life.DOWNED):
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(camera.global_position, pos, WORLD_LAYER, [get_rid()]))
			if align < lerpf(0.25, 0.65, clampf((dist - 0.6) / 1.4, 0.0, 1.0)) or (not hit.is_empty() and hit.collider != it.get_parent()): continue
		var score := dist * 0.2 - align + (1.0 - align) * 5.0 if (it is SupplyInteract and (it as SupplyInteract).mode != "airdrop") else dist - align
		best = it if score < best_score else best
		best_score = minf(score, best_score)
	return best

func _handle_interact(delta: float, blocked: bool) -> void:
	var pressed := not blocked and action_pressed("interact")
	var best := _pick_interactable()
	if best != _hold_target:
		if is_instance_valid(_hold_target):
			if _hold_target is SupplyInteract and _hold > 0.0: (_hold_target as SupplyInteract).action(self, "cancel")
			_hold_target.set_targeted(false)
		_hold_target = best; _hold = -1.0 if _hold < 0.0 else 0.0; interact_progress = 0.0
		if best: best.set_targeted(true)
	var holdable := best != null and best.can_hold(self)
	interact_prompt = "" if best == null else (("[%s] %s" % [BroadcastUI.input_hint("interact"), _interact_text(best)]) if holdable else _interact_text(best))
	if not holdable or not pressed:
		if best is SupplyInteract and _hold > 0.0: (best as SupplyInteract).action(self, "cancel")
		_hold = -1.0 if (_hold < 0.0 and pressed) else 0.0
		interact_progress = 0.0
		return
	if _hold < 0.0: return
	if _hold == 0.0 and best is SupplyInteract: (best as SupplyInteract).action(self, "begin")
	_hold += delta
	var need := maxf(best.get_hold_time(self), 0.001)
	interact_progress = clampf(_hold / need, 0.0, 1.0)
	if _hold >= need:
		_hold = -1.0
		if best is WorldPickup: (best as WorldPickup).request(self)
		elif best is SupplyInteract: (best as SupplyInteract).action(self, "finish")
		else: GameManager.interact(best, self)

func _interact_text(target: Interactable) -> String:
	var pickup := target as WorldPickup
	var holder := get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder if (pickup and pickup.item and ItemCatalog.is_pouch(pickup.item.id)) else null
	if holder == null: return target.get_prompt(self)
	var id := pickup.item.id
	var cap := ItemCatalog.pouch_cap(id)
	var label := ItemCatalog.definition(id).display_name
	return "%s pouch FULL (%d/%d)" % [label, cap, cap] if holder.pouch_full(id) else "Take %s (%d/%d)" % [label, holder.pouch_count(id), cap]

func _apply_state_visuals() -> void:
	var body := get_node_or_null("BodyModel") as Node3D
	if body: body.visible = _life != Life.OUT
	var holder := get_node_or_null("Head/Camera3D/WeaponHolder") as Node3D
	if holder: holder.visible = _life == Life.OK
	match _life:
		Life.OK, Life.DOWNED: collision_layer = PLAYER_LAYER
		Life.TURNED: collision_layer = ENEMY_LAYER
		Life.OUT: collision_layer = 0

func get_move_state() -> String:
	match _life:
		Life.OK: return "air" if not is_on_floor() else ("crouch" if is_crouching else ("idle" if Vector2(velocity.x, velocity.z).length() < 0.1 else ("sprint" if is_sprinting else "walk")))
		Life.DOWNED, Life.TURNED, Life.OUT: return state
	return state

func _look(amount: Vector2) -> void:
	if look_locked: return
	rotate_y(-amount.x)
	var lim := deg_to_rad(max_pitch_degrees)
	head.rotation.x = clampf(head.rotation.x - amount.y, -lim, lim)

func _apply_height() -> void:
	var cap := collider.shape as CapsuleShape3D
	cap.height = maxf(_height, cap.radius * 2.0)
	collider.position.y = cap.height * 0.5

func acid_hazard() -> String:
	return "" if not WeatherManager.is_raining() else ("shelter" if WeaponProjectile.protects(global_position + Vector3.UP, get_tree()) else ("puddle" if in_puddle else ("shelter" if sheltered else "rain")))

func suit_drain_rate(hazard := acid_hazard()) -> float:
	var wet := _grace.y <= 0.0 and (hazard == "puddle" or (hazard == "rain" and _hazards.x <= 0.0))
	var drain := WeatherManager.suit_loss_per_second() * GameManager.suit_drain_scale() if wet else 0.0
	drain *= 0.25 if (drain > 0.0 and WeaponProjectile.dries(global_position + Vector3.UP, get_tree())) else 1.0
	return 0.0 if _grace.y > 0.0 else (maxf(drain, leaky_drain) if holding_leaky else drain)

func _update_shelter() -> void:
	var space := get_world_3d().direct_space_state
	_point_query.collision_mask = 1 << 3; _point_query.position = head.global_position
	var s := roof_check.is_colliding() or not space.intersect_point(_point_query, 1).is_empty()
	_point_query.collision_mask = 1 << 4; _point_query.position = global_position + Vector3.UP * 0.05
	var p := not space.intersect_point(_point_query, 1).is_empty()
	if s != sheltered or p != in_puddle:
		_set_exposure(s, p); _exposure_dirty = true

func _set_exposure(is_sheltered: bool, is_in_puddle: bool) -> void:
	if is_in_puddle and not in_puddle and is_multiplayer_authority() and WeatherManager.is_raining(): Sound.play("splash_0", -11.0, 0.75)
	in_puddle = is_in_puddle
	if is_sheltered != sheltered: sheltered = is_sheltered; sheltered_changed.emit(sheltered)
	var now_exp := not sheltered or in_puddle
	if now_exp != exposed: exposed = now_exp; exposed_changed.emit(exposed)

func _net_step(delta: float) -> void:
	if not Net.is_online() or not Net.can_send_run_rpc(): return
	if not Net.is_host() and is_multiplayer_authority() and _exposure_dirty:
		_exposure_dirty = false; _report_exposure.rpc_id(1, sheltered, in_puddle)
	_sync_timers -= Vector2(delta, delta if Net.is_host() else 0.0)
	if _sync_timers.x <= 0.0:
		_sync_timers.x = 0.05
		if is_multiplayer_authority():
			if Net.is_host(): Net.rpc_to_run(_relay_transform, [global_position, rotation.y, head.rotation.x, velocity, is_crouching])
			else: _push_transform.rpc_id(1, global_position, rotation.y, head.rotation.x, velocity, is_crouching)
	if Net.is_host() and _sync_timers.y <= 0.0:
		_sync_timers.y = 0.2
		Net.rpc_to_run(_apply_vitals, [health, suit_integrity, state, bleed_left, max_health, static_charge, invulnerable])

@rpc("any_peer", "call_remote", "unreliable")
func _receive_hurt_from(at: Vector3) -> void:
	if multiplayer.get_remote_sender_id() == 1: hurt_from.emit(at)

@rpc("any_peer", "call_remote", "reliable")
func _receive_enemy_pull(impulse: Vector3) -> void:
	if multiplayer.get_remote_sender_id() == 1 and is_multiplayer_authority(): _enemy_pull = impulse

@rpc("any_peer", "call_remote", "reliable")
func _request_melee() -> void:
	if Net.is_host() and multiplayer.get_remote_sender_id() == get_multiplayer_authority() and _life == Life.TURNED: _melee()

@rpc("any_peer", "call_remote", "reliable")
func _teleport(xf: Transform3D) -> void:
	if multiplayer.get_remote_sender_id() not in [0, 1]: return
	global_transform = xf; velocity = Vector3.ZERO; _enemy_pull = Vector3.ZERO; _applied_pull = Vector3.ZERO
	_jump_timers = Vector2.ZERO; _feel.x = 0.0; _sync_timers.x = 0.0; _history.clear(); reset_physics_interpolation()

@rpc("any_peer", "call_remote", "reliable")
func _report_exposure(is_sheltered: bool, is_in_puddle: bool) -> void:
	if Net.is_host() and multiplayer.get_remote_sender_id() == get_multiplayer_authority(): _set_exposure(is_sheltered, is_in_puddle)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _push_transform(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool) -> void:
	if not Net.is_host() or multiplayer.get_remote_sender_id() != get_multiplayer_authority(): return
	if pos.y < -20.0 and _life != Life.OUT:
		var now := Time.get_ticks_msec()
		if now >= _fall_retry_ms:
			_fall_retry_ms = now + 1000; _history.clear()
			teleport(Transform3D(Basis(Vector3.UP, yaw), _run_spawn))
			_apply_transform(_run_spawn, yaw, pitch, Vector3.ZERO, crouch)
			Net.rpc_to_run(_relay_transform, [_run_spawn, yaw, pitch, Vector3.ZERO, crouch])
		return
	_apply_transform(pos, yaw, pitch, vel, crouch)
	Net.rpc_to_run(_relay_transform, [pos, yaw, pitch, vel, is_crouching])

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _relay_transform(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool) -> void:
	if multiplayer.get_remote_sender_id() == 1: _apply_transform(pos, yaw, pitch, vel, crouch)

func _apply_transform(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool) -> void:
	if is_multiplayer_authority(): return
	if _net_pos == Vector3.INF or global_position.distance_to(pos) > 4.0:
		global_position = pos; rotation.y = yaw; head.rotation.x = pitch
	_net_pos = pos; _net_rot = Vector2(yaw, pitch); _net_age = 0.0; velocity = vel; is_crouching = crouch and _life == Life.OK

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _apply_vitals(hp: float, suit: float, new_state: String, bleed: float, max_hp := 100.0, charge := 0.0, invuln := false) -> void:
	if Net.is_host() or multiplayer.get_remote_sender_id() != 1: return
	var prev := _life
	max_health = max_hp; health = hp; suit_integrity = suit; static_charge = charge; invulnerable = invuln; bleed_left = bleed; state = new_state
	if _life != prev: state_changed.emit(state)

func end_hit_batch() -> void:
	_hit_batch_depth -= 1
	if _hit_batch_depth == 0 and not _hit_batch.is_empty():
		var hits := _hit_batch.values(); _hit_batch.clear(); _flush_hits(hits)

func notify_hit(killed: bool, critical: bool, point: Vector3, amount: int, enemy_id := 0) -> void:
	if not Net.is_host(): return
	if _hit_batch_depth == 0: _flush_hits([[killed, critical, point, amount, enemy_id]]); return
	var key := enemy_id if enemy_id != 0 else -1 - _hit_batch.size()
	if _hit_batch.has(key):
		var row: Array = _hit_batch[key]
		row[0] = row[0] or killed; row[1] = row[1] or critical; row[3] = int(row[3]) + amount
	else: _hit_batch[key] = [killed, critical, point, amount, enemy_id]

func _flush_hits(hits: Array) -> void:
	var peer := get_multiplayer_authority()
	if peer == 1: _apply_hits(hits)
	elif Net.run_peers.has(peer): _receive_hits.rpc_id(peer, RunLoot.find(get_tree()).run_id, hits)

@rpc("any_peer", "call_remote", "reliable")
func _receive_hits(run: int, hits: Array) -> void:
	var loot := RunLoot.find(get_tree())
	if multiplayer.get_remote_sender_id() == 1 and loot and run == loot.run_id: _apply_hits(hits)

func _apply_hits(hits: Array) -> void:
	var killed := false; var critical := false
	for row: Variant in hits:
		killed = killed or bool(row[0]); critical = critical or bool(row[1])
		var amt := int(row[3]); var eid := int(row[4])
		if amt > 0:
			show_damage(row[2] as Vector3, amt, bool(row[1]), eid)
			if eid >= 900000: Telemetry.boss_damage(eid - 900000, amt)
	local_hit(killed, critical, Vector3.ZERO, 0)

func local_hit(killed: bool, critical: bool, point: Vector3, amount: int, enemy_id := 0) -> void:
	GameManager.combat_hit.emit(killed, critical)
	if amount > 0: show_damage(point, amount, critical, enemy_id)
	if critical and Time.get_ticks_msec() - _last_headshot_ms > 60:
		_last_headshot_ms = Time.get_ticks_msec(); Sound.play("headshot", -10.0)

func show_damage(point: Vector3, amount: int, critical: bool, enemy_id := 0) -> void:
	if thin_input: Net.thin_server.record_hit(peer_id(), point, amount, critical); return
	if Net.dedicated or not is_inside_tree(): return
	if not is_instance_valid(_numbers):
		var parent := get_tree().current_scene if get_tree().current_scene else get_parent()
		_numbers = parent.get_node_or_null("DamageNumbers/Markers") as DamageNumbers
		if _numbers == null:
			if DisplayServer.get_name() == "headless": return
			var layer := CanvasLayer.new(); layer.name = "DamageNumbers"; layer.layer = 5
			_numbers = DamageNumbers.new(); _numbers.name = "Markers"
			layer.add_child(_numbers); parent.add_child(layer)
	_numbers.add_hit(point, amount, critical, enemy_id)
