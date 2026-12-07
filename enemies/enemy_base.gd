class_name EnemyBase
extends CharacterBody3D
## Shared infected AI (host-only), Rank lookup, Act state machine, and client interpolation.

signal damaged(amount: float, health_left: float)
signal impact_reaction(direction: Vector3, critical: bool)
signal winding_up
signal staggered
signal molted
signal attacked(target: Node3D, amount: float)
signal died(enemy: EnemyBase)

enum Rank { NORMAL, SMALL, ELITE, MINIBOSS }
enum Act { CHASE, WINDUP, RECOVER, STAGGER, DEAD }

const RANK_STATS: Dictionary[Rank, Vector4] = {
	Rank.NORMAL: Vector4(1.0, 1.0, 1.0, 1.0), Rank.SMALL: Vector4(0.3, 0.6, 1.0, 1.0),
	Rank.ELITE: Vector4(2.2, 1.35, 1.12, 1.2), Rank.MINIBOSS: Vector4(6.5, 2.35, 1.18, 1.35),
}
const MINIBOSS_NAMES: Array[String] = ["ALPHA INFECTED", "THE DREDGE", "SEWER MATRIARCH", "CLOUDBURST", "VOLT GOLIATH"]
const MINIBOSS_HP: PackedFloat32Array = [6.5, 6.5, 6.2, 7.2, 8.0]
const MINIBOSS_SCALE: PackedFloat32Array = [2.35, 2.35, 2.3, 2.5, 2.6]
const BONUS_DROP_KINDS: Array[String] = ["ammo", "health", "suit"]
const InfectedModel := preload("res://enemies/infected_model.gd")

@export var data: EnemyData

var health := 0.0
var max_health := 1.0
var turn_rate := 0.0
var net_id := 0
var target: Node3D
var lane := randf_range(-1.0, 1.0)
var stride := randf_range(0.94, 1.06)
var flank_side := 0
var is_small := false
var is_elite := false
var miniboss_wave := 0
var miniboss_name := ""

var _act: Act = Act.CHASE
var _act_left := 0.0
var _windup_left: float:
	get: return _act_left if _act == Act.WINDUP else 0.0
	set(v): _set_act(Act.WINDUP, v)
var _recover_left: float:
	get: return _act_left if _act == Act.RECOVER else 0.0
	set(v): _set_act(Act.RECOVER, v)
var _stagger_left: float:
	get: return _act_left if _act == Act.STAGGER else 0.0
	set(v): _set_act(Act.STAGGER, v)
var _dead: bool:
	get: return _act == Act.DEAD
	set(v):
		if v: _act = Act.DEAD; _act_left = 0.0

var _status := Vector4.ZERO  # x=slow, y=weaken, z=molt_boost, w=suppressed
var _burn := Vector3.ZERO  # x=left, y=dps, z=tick
var _fx_timers := Vector2.ZERO  # x=hit, y=reveal
var _stuck := Vector2(0.9, 0.0)  # x=timer, y=strikes
var _bullet_critical := false
var _molted := false
var _burn_source: Node = null
var _attack_victim: Node3D
var _attack_amount := 0.0
var _status_frame := -1
var _last_hit_dir := Vector3.ZERO
var _last_hit_force := 0.0
var _last_bullet_point := Vector3.ZERO
var _blast_origin := Vector3.INF
var _push := Vector3.ZERO
var _last_hit_by: Node = null
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _retarget_timer := 0.0
var _attack_timer := 0.0
var _repath_timer := 0.0
var _last_target_pos := Vector3.INF
var _path := PackedVector3Array()
var _path_index := 0
var _steer_rate := randf_range(6.5, 13.0)
var _steer := Vector3.ZERO
var _separation := Vector3.ZERO
var _sep_tick := randi() % 3
var _stuck_from := Vector3.INF
var _hop := false
var _history: PosHistory = PosHistory.new()
var _net_pos := Vector3.INF
var _net_yaw := 0.0
var _net_vel := Vector3.ZERO
var _net_age := 0.0
var _net_last_ms := 0
var _growl_left := randf_range(2.0, 6.0)
var _attack_flash_left := 0.0
var _ability_timer := 4.0
var _model: Node3D

@onready var agent: NavigationAgent3D = $NavigationAgent3D

static var _attack_tokens: Dictionary[int, Dictionary] = {}
static var _grid: Dictionary[Vector2i, Array] = {}
static var _grid_frame := -1
static var _growl_budget_ms := 0
static var _vis_mat: ShaderMaterial
static var _reveal_mat: ShaderMaterial
static var _hit_mat: StandardMaterial3D
static var _attack_mat: StandardMaterial3D
static var _web := OS.has_feature("web")

func _set_act(a: Act, t: float) -> void:
	if _act == Act.DEAD: return
	if t > 0.0: _act = a; _act_left = t
	elif _act == a: _act = Act.CHASE; _act_left = 0.0

func _rank() -> Rank: return Rank.SMALL if is_small else (Rank.MINIBOSS if miniboss_wave > 0 else (Rank.ELITE if is_elite else Rank.NORMAL))
func model_script() -> Script: return preload("res://enemies/infected_model.gd")
func sample_position(target_ms: int) -> Vector3: return _history.sample(target_ms, global_position)
func choose_target() -> Node3D: return _nearest(targetable_players())
func in_range_move(_to_target: Vector3, _buff: float) -> Vector3: return Vector3.ZERO
func enemy_mutation(id: String) -> bool: return _status.w <= 0.0 and GameManager.has_mutation(id)
func suppress_mutations(duration: float) -> void: _status.w = maxf(_status.w, duration)
func blocks_impact(_origin: Vector3) -> bool: return false
func weaken(duration: float) -> void: _status.y = maxf(_status.y, duration)
func chase_direction(destination: Vector3) -> Vector3: return _path_direction(destination)
func _flat_distance(point: Vector3) -> float: return Vector2(point.x - global_position.x, point.z - global_position.z).length()
static func _flat_of(v: Vector3) -> Vector3: return Vector3(v.x, 0.0, v.z)
func speed_multiplier() -> float:
	var m := WeatherManager.enemy_buff() * RANK_STATS[_rank()].z * ((GameManager.enemy_speed_scale() * (1.45 if _status.z > 0.0 else 1.0)) if _status.w <= 0.0 else 1.0)
	return m * (0.5 if _status.x > 0.0 else 1.0) * (0.65 if _status.y > 0.0 else 1.0)
func damage_multiplier() -> float: return WeatherManager.enemy_buff() * RANK_STATS[_rank()].w * (0.65 if _status.y > 0.0 else 1.0)

func _ready() -> void:
	add_to_group("enemies")
	if has_node("Model"): $Model.queue_free()
	if not Net.dedicated:
		_model = Node3D.new(); _model.set_script(model_script()); add_child(_model)
	if _model and not _web:
		if _vis_mat == null:
			_vis_mat = ShaderMaterial.new(); _vis_mat.shader = preload("res://enemies/visibility.gdshader")
		_refresh_overlay.call_deferred()
	var r := _rank()
	var mb := clampi(miniboss_wave, 0, MINIBOSS_NAMES.size() - 1)
	max_health = data.max_health * GameManager.enemy_health_scale() * (MINIBOSS_HP[mb] if r == Rank.MINIBOSS else RANK_STATS[r].x)
	health = max_health
	scale = Vector3.ONE * (MINIBOSS_SCALE[mb] if r == Rank.MINIBOSS else RANK_STATS[r].y)
	if r == Rank.MINIBOSS:
		add_to_group("miniboss"); miniboss_name = MINIBOSS_NAMES[mb]
	if Net.is_host(): _record_position()
	else: set_physics_process(false)

func _physics_process(delta: float) -> void:
	if _act == Act.DEAD: return
	_tick_status(delta)
	_attack_timer -= delta
	if miniboss_wave > 0 and miniboss_wave != 3: _tick_miniboss_ability(delta)
	match _act:
		Act.DEAD: return
		Act.WINDUP:
			_act_left = maxf(0.0, _act_left - delta)
			if _act_left <= 0.0:
				if is_instance_valid(_attack_victim) and _can_attack(_attack_victim): attack(_attack_victim, _attack_amount)
				_act = Act.RECOVER; _act_left = 0.5
		Act.RECOVER, Act.STAGGER:
			_act_left = maxf(0.0, _act_left - delta)
			_act = Act.CHASE if _act_left <= 0.0 else _act
		Act.CHASE:
			_step_chase(delta); return
	velocity = Vector3(_push.x, velocity.y - _gravity * delta, _push.z)
	_push = _push.move_toward(Vector3.ZERO, 25.0 * delta)
	move_and_slide(); _record_position()

func _step_chase(delta: float) -> void:
	_retarget_timer -= delta
	if _retarget_timer <= 0.0 or not is_instance_valid(target):
		_retarget_timer = data.retarget_interval
		target = choose_target()
		var lure := _nearest(get_tree().get_nodes_in_group("enemy_lures"))
		var rad := float((lure as WeaponProjectile).data.effect_radius) if (lure is WeaponProjectile and (lure as WeaponProjectile).data and (lure as WeaponProjectile).data.effect_radius > 0.0) else 12.0
		target = lure if (lure and global_position.distance_to(lure.global_position) < rad) else target
	var buff := speed_multiplier()
	var move := Vector3.ZERO
	if is_instance_valid(target):
		var to_t := _flat_of(target.global_position - global_position)
		var is_lure := target.is_in_group("enemy_lures")
		var stop := 1.0 if is_lure else data.attack_range
		if global_position.distance_squared_to(target.global_position) <= stop * stop and (is_lure or _has_attack_los(target)):
			if _attack_timer <= 0.0 and not is_lure:
				if _take_attack_token(target): _attack_timer = data.attack_cooldown; _begin_attack(target, data.damage * damage_multiplier())
				else: _attack_timer = randf_range(0.2, 0.4)
			move = in_range_move(to_t, buff); _stuck_from = Vector3.INF
		else: move = _steer_move(target.global_position, delta, buff)
		_face(to_t)
	move += _push
	_push = _push.move_toward(Vector3.ZERO, 25.0 * delta)
	velocity = Vector3(move.x, 4.6 if (_hop and is_on_floor()) else (0.0 if is_on_floor() else velocity.y - _gravity * delta), move.z)
	_hop = false if is_on_floor() else _hop
	move_and_slide(); _record_position()

func _tick_status(delta: float) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _status_frame: return
	_status_frame = frame
	_status = Vector4(maxf(0.0, _status.x - delta), maxf(0.0, _status.y - delta), maxf(0.0, _status.z - delta), maxf(0.0, _status.w - delta))
	if _burn.x > 0.0 and Net.is_host() and health > 0.0:
		_burn.x = maxf(0.0, _burn.x - delta); _burn.z -= delta
		if _burn.z <= 0.0:
			_burn.z = 0.25
			take_damage(_burn.y * 0.25, _burn_source if is_instance_valid(_burn_source) else null)

func _record_position() -> void:
	if global_position.y < -5.5:
		var map := get_world_3d().navigation_map
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			Perf.mark("recover infected below floor")
			global_position = NavigationServer3D.map_get_closest_point(map, global_position) + Vector3.UP * 0.15
			velocity = Vector3.ZERO; _push = Vector3.ZERO; _repath_timer = 0.0
	if Net.is_online(): _history.record(global_position)

func set_net_state(pos: Vector3, yaw: float) -> void:
	var now := Time.get_ticks_msec()
	var step_v := (pos - _net_pos) / clampf(float(now - _net_last_ms) * 0.001, 0.02, 0.25) if (_net_pos != Vector3.INF and _net_last_ms > 0) else Vector3.ZERO
	_net_vel = _net_vel.lerp(step_v, 0.55) if (step_v != Vector3.ZERO and step_v.length() < 16.0) else Vector3.ZERO
	_net_last_ms = now
	if _net_pos == Vector3.INF or global_position.distance_to(pos) > 4.0: global_position = pos; rotation.y = yaw
	_net_pos = pos; _net_yaw = yaw; _net_age = 0.0

func _has_attack_los(victim: Node3D) -> bool:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, victim.global_position + Vector3.UP, 1)).is_empty()

func _process(delta: float) -> void:
	if not Net.is_host() and _net_pos != Vector3.INF:
		_net_age += delta
		var b := 1.0 - exp(-14.0 * delta)
		global_position = global_position.lerp(_net_pos + _net_vel * minf(_net_age, 0.12), b)
		rotation.y = lerp_angle(rotation.y, _net_yaw, b)
		velocity = velocity.lerp(_net_vel, 1.0 - exp(-10.0 * delta))
	_growl_left -= delta
	if _growl_left <= 0.0 and _act != Act.DEAD:
		_growl_left = randf_range(4.0, 8.0)
		var me := get_tree().get_first_node_in_group("local_player") as Node3D
		var now := Time.get_ticks_msec()
		if me and me.global_position.distance_to(global_position) <= 16.0 and now >= _growl_budget_ms:
			_growl_budget_ms = now + 700
			var k := str(data.display_name).to_lower()
			Sound.play_at("spore_burst" if k == "mister" else "turned", global_position + (Vector3.ZERO if k == "gutter" else Vector3.UP), -20.0 if k != "drip" else -24.0, 0.55 if k == "mister" else (1.35 if k == "gutter" else 0.8))
	var was_on := _fx_timers.x > 0.0 or _attack_flash_left > 0.0 or _fx_timers.y > 0.0
	_fx_timers = Vector2(maxf(0.0, _fx_timers.x - delta), maxf(0.0, _fx_timers.y - delta))
	_attack_flash_left = maxf(0.0, _attack_flash_left - delta)
	if was_on and (_fx_timers.x == 0.0 or _attack_flash_left == 0.0 or _fx_timers.y == 0.0): _refresh_overlay()

func _refresh_overlay() -> void:
	if not is_instance_valid(_model): return
	var mat: Material = _hit_mat if (_fx_timers.x > 0.0 and _hit_mat) else (_attack_mat if (_attack_flash_left > 0.0 and _attack_mat) else (_reveal_mat if (_fx_timers.y > 0.0 and _reveal_mat) else (null if _web else _vis_mat)))
	for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh and mesh.visible: mesh.material_overlay = mat

func _tick_miniboss_ability(delta: float) -> void:
	_ability_timer -= delta
	if _ability_timer > 0.0 or not is_instance_valid(target): return
	var dist := global_position.distance_to(target.global_position)
	match miniboss_wave:
		1:
			if dist > 7.5: _ability_timer = 0.6; return
			_ability_timer = 5.5; announce_tell("drip_windup", 0.35, -4.0)
			GameManager.broadcast_blast(global_position + Vector3.UP * 0.7, 2.2, Color(0.65, 1.0, 0.25, 0.9))
			GameManager.spawn_cloud(global_position + Vector3.UP * 0.3, 6.0, 3.0)
			for pl: Player in targetable_players():
				if pl.global_position.distance_to(global_position) <= 5.5: pl.take_damage(18.0, self)
		2:
			_ability_timer = 6.5
			var sp := get_parent() as EnemySpawner
			if sp and sp.alive_count() < 45:
				announce_tell("gutter_windup", 0.3, -4.0)
				GameManager.broadcast_blast(global_position + Vector3.UP * 0.8, 1.4, Color(1.0, 0.24, 0.48, 0.85))
				for _i: int in 2: sp.spawn_copy(self, global_position + Vector3(randf_range(-1.6, 1.6), 0.15, randf_range(-1.6, 1.6)), true)
		4:
			if dist > 26.0: _ability_timer = 0.8; return
			_ability_timer = 5.0; announce_tell("drip_windup", 0.4, -3.0)
			var strike := target.global_position + Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2))
			WeatherManager.strike_lightning(strike)
			GameManager.broadcast_arc([global_position + Vector3.UP * 2.8, strike + Vector3.UP], Color(0.45, 0.96, 1.0))
			for pl: Player in targetable_players():
				if pl.global_position.distance_to(strike) <= 4.2: pl.take_damage(16.0, self)

func knockback(impulse: Vector3) -> void:
	_push += impulse
	var mag := impulse.length()
	_last_hit_dir = impulse / mag if mag > 0.01 else _last_hit_dir
	_last_hit_force = maxf(_last_hit_force, mag)
	if mag >= 0.8: stagger(0.4)

func hit_flash() -> void:
	if _hit_mat == null: _hit_mat = _overlay_mat(Color(1.0, 0.97, 0.86, 0.72), 0.012)
	_hit_mat.albedo_color.a = 0.3 if Settings.reduced_flash else 0.72
	_fx_timers.x = 0.06; _refresh_overlay()

func attack_flash(duration: float) -> void:
	if _attack_mat == null: _attack_mat = _overlay_mat(Color(1.0, 0.32, 0.12, 0.42), 0.025)
	_attack_flash_left = maxf(_attack_flash_left, duration); _refresh_overlay()

static func _overlay_mat(col: Color, grow: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col; m.grow = true; m.grow_amount = grow
	return m

func announce_tell(cue: String, duration: float, volume: float) -> void:
	play_tell(cue, duration, volume)
	var sp := get_parent() as EnemySpawner
	if Net.is_online() and sp: sp.notify_tell(net_id, cue, duration, volume)

func play_tell(cue: String, duration: float, volume: float) -> void:
	if duration > 0.0: attack_flash(duration); winding_up.emit()
	Sound.play_at(cue, global_position + Vector3.UP * (0.2 if str(data.display_name) == "Gutter" else 1.0), volume, randf_range(0.93, 1.07))

func play_molt() -> void:
	_molted = true; molted.emit()
	if not Net.dedicated and get_parent():
		ShotFX.sparks(get_parent(), global_position + Vector3.UP * 1.1, Vector3.UP, 8)
		CombatFX.flesh_hit(global_position + Vector3.UP * 1.2, Vector3.UP, CombatFX.ichor_kind(str(data.display_name)), true)
		Sound.play_at("hit_flesh", global_position + Vector3.UP, -12.0, 1.4)

static func spawn_death_fragments(parent: Node, at: Vector3, throw_vec: Vector3, critical: bool) -> void:
	if Net.dedicated or parent == null: return
	var kind := "acid"
	for node: Node in (parent.get_tree().get_nodes_in_group("enemies") if parent.is_inside_tree() else []):
		var e := node as EnemyBase
		if e and e.data and e.global_position.distance_squared_to(at) < 0.09:
			kind = CombatFX.ichor_kind(str(e.data.display_name)); break
	CombatFX.enemy_death(at, throw_vec, critical, kind)

func reveal(duration: float) -> void:
	if _reveal_mat == null:
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, cull_back, depth_test_disabled, depth_draw_never, blend_add, fog_disabled;\nuniform vec4 rim_color : source_color = vec4(0.55, 0.96, 1.0, 1.0);\nvoid fragment() {\n\tALBEDO = rim_color.rgb;\n\tALPHA = clamp(0.16 + pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.0) * 0.85, 0.0, 1.0) * rim_color.a;\n}"
		_reveal_mat = ShaderMaterial.new(); _reveal_mat.shader = sh
	_fx_timers.y = maxf(_fx_timers.y, duration); _refresh_overlay()

func targetable_players() -> Array[Player]:
	var out: Array[Player] = []
	for node: Node in get_tree().get_nodes_in_group("players"):
		if node is Player and (node as Player).state == "ok": out.append(node as Player)
	return out

func attack(victim: Node3D, amount: float) -> void:
	if victim is Player: (victim as Player).take_damage(amount, self)
	attacked.emit(victim, amount)

func ignite(duration: float, dps: float, source: Node = null) -> void:
	if not Net.is_host() or health <= 0.0: return
	_burn.x = maxf(_burn.x, duration); _burn.y = maxf(_burn.y, dps)
	_burn_source = source if is_instance_valid(source) else _burn_source

func take_blast(amount: float, source: Node, origin: Vector3, impulse: Vector3) -> void:
	var prev := _blast_origin; _blast_origin = origin
	take_damage(amount, source); _blast_origin = prev
	if health > 0.0 and not impulse.is_zero_approx() and not blocks_impact(origin): knockback(impulse)

func take_damage(amount: float, _source: Node = null) -> void:
	if not Net.is_host() or health <= 0.0: return
	_last_hit_by = _source if (is_instance_valid(_source) and _source is Player) else _last_hit_by
	var sp := get_parent() as EnemySpawner
	if enemy_mutation("molting") and not _molted and amount > 0.0:
		_molted = true; _status.z = 3.5; amount *= 0.5; play_molt()
		if Net.is_online() and sp: sp.notify_molt(net_id)
	if enemy_mutation("armor") and (_blast_origin != Vector3.INF or (is_instance_valid(_source) and _source is Node3D)):
		var to_src := _flat_of(((_source as Node3D).global_position if _blast_origin == Vector3.INF else _blast_origin) - global_position)
		if to_src.length_squared() > 0.001 and (-global_basis.z).dot(to_src.normalized()) > 0.3:
			amount *= 0.5
			ShotFX.sparks(get_parent(), _last_bullet_point if _last_bullet_point != Vector3.ZERO else global_position + Vector3.UP * 1.1, to_src.normalized(), 4)
	health -= amount
	if miniboss_wave > 0 and Net.is_online() and sp: sp.notify_miniboss_hp(net_id, maxf(health, 0.0), max_health)
	if is_instance_valid(_source) and _source is Player:
		(_source as Player).notify_hit(health <= 0.0, _bullet_critical, _last_bullet_point if _last_bullet_point != Vector3.ZERO else global_position, ceili(amount), net_id)
	damaged.emit(amount, maxf(health, 0.0))
	if health <= 0.0: die()

func die() -> void:
	if _act == Act.DEAD: return
	_act = Act.DEAD
	var drops: Array = []
	var room := get_tree().get_nodes_in_group("ammo_drops").size() < 48
	if miniboss_wave > 0:
		for i: int in 3: drops.append([global_position + Vector3(0.85, 0.0, 0.0).rotated(Vector3.UP, i * TAU / 3.0 + randf() * 0.6), "scrap_large"])
		GameManager.show_banner("%s DEFEATED" % miniboss_name, Color(1.0, 0.835, 0.416), 2.4); Sound.play("reel_land", -6.0, 1.15)
	elif room and (is_elite or not is_small or randf() < 0.35):
		drops.append([global_position, "scrap_large" if is_elite else "scrap"])
	if room and randf() < 0.05 * GameManager.player_count() / GameManager.enemy_count_scale():
		drops.append([global_position + Vector3(0.55, 0.0, 0.0).rotated(Vector3.UP, randf() * TAU), BONUS_DROP_KINDS[randi() % 3]])
	var sp := get_parent() as EnemySpawner
	for entry: Variant in (drops if sp else []): sp.spawn_drop(entry[0] as Vector3, str(entry[1]))
	var throw_vec := _last_hit_dir * clampf(0.6 + _last_hit_force * 0.12, 0.6, 2.6)
	spawn_death_fragments(get_parent(), global_position, throw_vec, _bullet_critical)
	make_corpse(throw_vec)
	if miniboss_wave > 0: spawn_death_fragments(get_parent(), global_position + Vector3.UP * 1.1, throw_vec * 1.3, true)
	Sound.play_at("enemy_death", global_position)
	if not GameManager.victory_locked:
		GameManager.record_kill(_last_hit_by, global_position, is_elite, miniboss_wave > 0)
		if enemy_mutation("spores"): GameManager.spawn_cloud(global_position + Vector3.UP * 0.5, 6.0, 2.5)
		for _i: int in (2 if (enemy_mutation("splitters") and not is_small and miniboss_wave == 0 and sp) else 0):
			sp.spawn_copy(self, global_position + Vector3(randf_range(-0.8, 0.8), 0.1, randf_range(-0.8, 0.8)), true)
	if sp: sp.notify_despawn(self, drops, throw_vec, _bullet_critical)
	died.emit(self); queue_free()

func _repath(destination: Vector3) -> void:
	agent.target_position = destination; agent.get_next_path_position()
	_path = agent.get_current_navigation_path(); _path_index = 0

func _steer_move(goal: Vector3, delta: float, buff: float) -> Vector3:
	_repath_timer -= delta
	if _repath_timer <= 0.0 or (_repath_timer < 1.2 and _last_target_pos.distance_to(goal) > 1.25):
		_repath_timer = 1.5; _last_target_pos = goal; _repath(goal)
	var desired := chase_direction(goal)
	var dist := _flat_distance(goal)
	var bias := (lane * 0.35 + float(flank_side) * (0.45 if dist > 9.0 else 0.0)) * clampf((dist - 2.5) / 5.0, 0.0, 1.0)
	desired = (desired + desired.cross(Vector3.UP) * bias).normalized() if (miniboss_wave == 0 and desired.length_squared() > 0.0001 and dist > 2.5) else desired
	_steer = desired if _steer.length_squared() < 0.01 else _steer.lerp(desired, 1.0 - exp(-_steer_rate * delta)).normalized()
	_sep_tick -= int(miniboss_wave == 0)
	if miniboss_wave == 0 and _sep_tick <= 0: _sep_tick = 3; _separation = _separation_push(_steer)
	var move := (_steer + _separation * 0.6).limit_length(1.0) if miniboss_wave == 0 else _steer
	_stuck.x -= 0.0 if _stuck_from == Vector3.INF else delta
	_stuck_from = global_position if _stuck_from == Vector3.INF else _stuck_from
	if _stuck.x <= 0.0:
		var stuck := _flat_of(global_position - _stuck_from).length() < data.move_speed * buff * 0.225
		_stuck_from = global_position; _stuck.x = 0.9
		_stuck.y = (_stuck.y + 1.0) if stuck else 0.0
		_repath_timer = 0.0 if stuck else _repath_timer
		_hop = _hop or (_stuck.y >= 2.0 and dist > 6.0)
		_stuck.y = 0.0 if (_stuck.y >= 2.0 and dist > 6.0) else _stuck.y
	return move * data.move_speed * buff * stride

func _separation_push(forward: Vector3) -> Vector3:
	var frame := Engine.get_physics_frames()
	if frame - _grid_frame >= 3 or frame < _grid_frame:
		_grid_frame = frame; _grid.clear()
		for node: Node in get_tree().get_nodes_in_group("enemies"):
			var o := node as Node3D
			if o == null or o.is_queued_for_deletion(): continue
			var k := Vector2i(floori(o.global_position.x * 0.5), floori(o.global_position.z * 0.5))
			var b: Array = _grid.get(k, [])
			if b.is_empty(): _grid[k] = b
			b.append(o)
	var push := Vector3.ZERO
	var across := forward.cross(Vector3.UP)
	var c := Vector2i(floori(global_position.x * 0.5), floori(global_position.z * 0.5))
	for ox: int in [-1, 0, 1]:
		for oz: int in [-1, 0, 1]:
			for raw: Variant in (_grid.get(Vector2i(c.x + ox, c.y + oz), []) as Array):
				if not is_instance_valid(raw) or raw == self: continue
				var o := raw as Node3D
				var away := _flat_of(global_position - o.global_position)
				var gap := away.length()
				if gap < 1.6 and absf(o.global_position.y - global_position.y) <= 1.2:
					var side := away.dot(across)
					push += across * (1.0 if (side > 0.15 or (absf(side) <= 0.15 and lane >= 0.0)) else -1.0) * (1.0 - gap / 1.6)
	return push.limit_length(1.0)

func _path_direction(fallback: Vector3) -> Vector3:
	while _path_index < _path.size() and _flat_distance(_path[_path_index]) < 0.4: _path_index += 1
	var step := _flat_of((_path[_path_index] if _path_index < _path.size() else fallback) - global_position)
	return step.normalized() if step.length_squared() > 0.0001 else Vector3.ZERO

func _nearest(candidates: Array) -> Node3D:
	var best: Node3D = null; var best_d := INF
	for node: Variant in candidates:
		var n := node as Node3D
		var d := global_position.distance_squared_to(n.global_position)
		best = n if d < best_d else best; best_d = minf(d, best_d)
	return best

func _face(direction: Vector3, instant := false) -> void:
	if direction.length_squared() <= 0.01: return
	var want := atan2(-direction.x, -direction.z)
	var step := turn_rate * get_physics_process_delta_time()
	rotation.y = want if (instant or turn_rate <= 0.0) else rotation.y + clampf(wrapf(want - rotation.y, -PI, PI), -step, step)

func take_bullet(amount: float, point: Vector3, source: Node, rewound_pos := Vector3.INF, critical_bonus := 1.0) -> bool:
	if health <= 0.0 or not Net.is_host(): return false
	var h := (point.y - rewound_pos.y) / maxf(absf(scale.y), 0.01) if rewound_pos != Vector3.INF else to_local(point).y
	_bullet_critical = is_critical_hit(h, source)
	var sd := _flat_of(point - (source as Node3D).global_position) if source is Node3D else Vector3.ZERO
	_last_hit_dir = sd.normalized() if sd.length_squared() > 0.001 else _last_hit_dir
	_last_hit_force = amount * 0.1 * (2.0 if _bullet_critical else 1.0) if sd.length_squared() > 0.001 else _last_hit_force
	_status.x = 1.8 if h < 0.65 else _status.x
	if _bullet_critical: stagger(0.3)
	amount *= 0.72 if enemy_mutation("pressure_front") else 1.0
	_last_bullet_point = point
	take_damage(amount * (GameManager.headshot_multiplier() * critical_bonus if _bullet_critical else 1.0), source)
	_last_bullet_point = Vector3.ZERO
	var crit := _bullet_critical; _bullet_critical = false
	return crit

func is_critical_hit(height: float, _source: Node) -> bool:
	match data.display_name.to_lower():
		"gutter": return height >= 1.16
		"mister": return height >= 1.63
		_: return height >= 1.42

func make_corpse(throw_vec: Vector3) -> void:
	var model := _model; var world := get_parent()
	if model == null or world == null or (_web and get_tree().get_nodes_in_group("corpses").size() > 6): return
	var xf := model.global_transform
	model.set_process(false); remove_child(model); world.add_child(model); model.global_transform = xf; model.add_to_group("corpses")
	for node: Node in model.find_children("*", "MeshInstance3D", true, false): (node as MeshInstance3D).material_overlay = null
	var dir := _flat_of(throw_vec)
	dir = (model.global_basis.z if dir.length_squared() < 0.01 else dir).normalized()
	if throw_vec.length() > 1.6 and model is InfectedModel and not (model as InfectedModel).limbs.is_empty():
		var arm: Node3D = (model as InfectedModel).limbs[0]; var axf := arm.global_transform
		arm.get_parent().remove_child(arm); world.add_child(arm); arm.global_transform = axf
		var at := arm.create_tween().set_parallel(true)
		at.tween_property(arm, "global_position", axf.origin + dir * 2.2 + Vector3.UP * 0.6, 0.35).set_ease(Tween.EASE_OUT)
		at.tween_property(arm, "rotation", arm.rotation + Vector3(randf() * 6.0, randf() * 6.0, 0.0), 0.6)
		at.chain().tween_property(arm, "global_position", axf.origin + dir * 2.8 + Vector3.DOWN * 1.1, 0.3).set_ease(Tween.EASE_IN)
		at.chain().tween_interval(2.2); at.chain().tween_callback(arm.queue_free)
	var tw := model.create_tween()
	tw.tween_property(model, "global_basis", Basis(Vector3.UP.cross(dir).normalized(), deg_to_rad(84.0)) * model.global_basis, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(model, "global_position", xf.origin + dir * 0.6, 0.38)
	tw.tween_interval(2.4); tw.tween_property(model, "global_position", xf.origin + dir * 0.6 + Vector3.DOWN * 0.8, 1.2); tw.tween_callback(model.queue_free)
	CombatFX.dissolve(model, 3.9, CombatFX.ichor_kind(str(data.display_name)) if data else "acid")

func stagger(duration: float) -> void:
	if _act == Act.DEAD: return
	if _act != Act.STAGGER: Sound.play_at("turned", global_position + Vector3.UP, -12.0, randf_range(0.65, 0.8))
	_act_left = maxf(_stagger_left, duration * (0.45 if miniboss_wave > 0 else 1.0))
	_act = Act.STAGGER; _attack_victim = null; staggered.emit()

func _can_attack(victim: Node3D) -> bool:
	var pl := victim as Player
	if pl == null or pl.state != "ok" or global_position.distance_to(victim.global_position) > data.attack_range + 0.25: return false
	var dir := _flat_of(victim.global_position - global_position)
	return (data.attack_range >= 3.0 or dir.length_squared() <= 0.01 or (-global_basis.z).dot(dir.normalized()) >= 0.3) and _has_attack_los(victim)

func _take_attack_token(victim: Node3D) -> bool:
	if miniboss_wave > 0 or GameManager.is_solo() or not (victim is Player): return true
	var now := Time.get_ticks_msec(); var key := victim.get_instance_id()
	var holders: Dictionary = _attack_tokens.get(key, {})
	for id: int in holders.keys():
		if int(holders[id]) <= now or not is_instance_id_valid(id): holders.erase(id)
	var me := get_instance_id()
	if not holders.has(me) and holders.size() >= 3:
		_attack_tokens[key] = holders; return false
	holders[me] = now + 1000; _attack_tokens[key] = holders
	return true

func _begin_attack(victim: Node3D, amount: float) -> void:
	_attack_victim = victim; _attack_amount = amount; _windup_left = 0.45
	announce_tell("mister_windup" if data.display_name == "Mister" else "drip_windup", _windup_left, -12.0)
