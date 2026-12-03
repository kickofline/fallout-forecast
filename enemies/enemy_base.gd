class_name EnemyBase
extends CharacterBody3D
## Shared enemy logic: health, NavigationAgent3D chasing, melee attacks.
## AI runs on the host only (the design doc's authority table); clients just
## show the synced position. Drip, Gutter, Mister and Boss_Cumulus inherit
## enemy_base.tscn and override choose_target() / attack().
##
## Speed and damage both scale with WeatherManager.enemy_buff(), but status
## effects split them: Runners and leg-shot slow only change speed, while
## flare weaken lowers both. See speed_multiplier() and damage_multiplier().

signal damaged(amount: float, health_left: float)
signal impact_reaction(direction: Vector3, critical: bool)
signal winding_up
signal staggered
signal molted
signal attacked(target: Node3D, amount: float)
signal died(enemy: EnemyBase)

@export var data: EnemyData

var health := 0.0
## Max turn speed in radians per second while chasing. 0 = turn instantly.
## Heavy infected (Hailstone) turn slowly, so flanking their plates works.
var turn_rate := 0.0
## Host-assigned, used by the spawner to match this enemy across peers.
var net_id := 0
var _bullet_critical := false
var target: Node3D
var _stagger_left := 0.0
var _slow_left := 0.0
var _weaken_left := 0.0
var _molt_boost_left := 0.0
var _molted := false
var _windup_left := 0.0
var _recover_left := 0.0
var _attack_victim: Node3D
var _attack_amount := 0.0
var _dead := false
var _status_frame := -1
var _last_hit_dir := Vector3.ZERO
var _last_hit_force := 0.0

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _retarget_timer := 0.0
var _attack_timer := 0.0
var _last_target_position := Vector3.INF
var _path := PackedVector3Array()
var _path_index := 0

const WAYPOINT_REACHED := 0.4
## Co-op: most infected allowed to swing at one player at once. The rest hold
## at range and retry, so one cornered player isn't deleted by the whole horde.
const ATTACK_TOKENS_PER_PLAYER := 3
## How long one swing holds its token (windup 0.45 s + recovery 0.5 s).
const ATTACK_TOKEN_MS := 1000
## victim instance id -> {enemy instance id: token expiry ticks_msec}. Host only.
static var _attack_tokens: Dictionary = {}
const REPATH_INTERVAL := 1.5
const POS_HISTORY_LIMIT := 24

var _repath_timer := 0.0

## Anti-conga steering (host only). Every infected keeps its own lane across
## the navmesh path instead of filing down the shortest-path centreline.
## Metres of sideways offset at |lane| = 1.
const LANE_WIDTH := 1.3
## Path corners: swing this far outside the inside edge (scaled by sharpness).
const CORNER_SWING := 0.95
## Long straight legs get a lane point every LANE_STEP metres.
const LANE_STEP := 5.0
## Only the next LANE_HORIZON metres of path are laned; repaths refresh the rest.
const LANE_HORIZON := 16.0
## The offset fades over the last metres to the goal so attacks still connect.
const LANE_TAPER := 4.5
const SEPARATION_RADIUS := 1.6
const SEPARATION_GAIN := 0.6
const SEPARATION_CELL := 2.0
const STUCK_CHECK := 0.8
## Still stuck on the raw path (a bank or lip the navmesh walks but the capsule
## can't climb): hop about a metre.
const STUCK_HOP_SPEED := 4.6
## Flank routing: part of a pack detours via a point beside the target.
const FLANK_OFFSET := 9.0
const FLANK_MIN_DISTANCE := 16.0
const FLANK_RELEASE_DISTANCE := 9.0
const FLANK_TIME := 12.0
## -1..1 sideways lane; the spawner spreads these evenly across each pack.
var lane := randf_range(-1.0, 1.0)
## Per-infected stride and steering response (mean speed is unchanged).
var stride := randf_range(0.94, 1.06)
## -1 or 1 routes this infected around the target's flank first; 0 = direct.
var flank_side := 0
var _steer_rate := randf_range(6.5, 13.0)
var _steer := Vector3.ZERO
var _separation := Vector3.ZERO
var _separation_tick := randi() % 3
var _lane_off_left := 0.0
var _stuck_left := STUCK_CHECK
var _stuck_from := Vector3.INF
var _stuck_strikes := 0
var _hop := false
var _flank_point := Vector3.INF
var _flank_anchor := Vector3.ZERO
var _flank_left := 0.0
## Physics-frame bucket grid shared by every infected for separation.
static var _grid: Dictionary = {}
static var _grid_frame := -1
## Host-recorded recent positions for hitscan lag compensation.
var _pos_history: Array[Dictionary] = []
## Client-side interpolation target from _sync_enemies.
var _net_target_pos := Vector3.ZERO
var _net_target_yaw := 0.0
var _net_has_target := false

@onready var agent: NavigationAgent3D = $NavigationAgent3D

static var _last_headshot_ms := 0
static var _visibility_material: ShaderMaterial
static var _reveal_material: ShaderMaterial
static var _hit_material: StandardMaterial3D
static var _attack_material: StandardMaterial3D
var _reveal_left := 0.0
var _hit_left := 0.0
var _attack_flash_left := 0.0
var _last_bullet_point := Vector3.ZERO
var _push := Vector3.ZERO
var _last_hit_by: Node = null
## Splitters mutation: the small copies don't split again.
var is_small := false
## False Clearing mutation: heavy elite spawn.
var is_elite := false
## Wave 1-4 Mini-Boss tier (0 = regular enemy).
var miniboss_wave := 0
## Active ground pickups before regular infected stop dropping scrap.
const SCRAP_DROP_CAP := 48
const BONUS_DROP_CHANCE := 0.05
const BONUS_DROP_KINDS := ["ammo", "health", "suit"]
var miniboss_name := ""
var max_health := 1.0
var _miniboss_ability_timer := 4.0
var _model: Node3D
static var _web := OS.has_feature("web")

const MINIBOSS_NAMES := {
	1: "THE DREDGE",
	2: "SEWER MATRIARCH",
	3: "CLOUDBURST",
	4: "VOLT GOLIATH",
}
const MINIBOSS_HP_MULT := {1: 6.5, 2: 6.2, 3: 7.2, 4: 8.0}
const MINIBOSS_SCALES := {1: 2.35, 2: 2.3, 3: 2.5, 4: 2.6}


func _ready() -> void:
	add_to_group("enemies")
	if has_node("Model"):
		$Model.queue_free()
	if not Net.dedicated:
		_model = Node3D.new()
		_model.set_script(model_script())
		add_child(_model)
	if _model and not _web:
		if _visibility_material == null:
			_visibility_material = ShaderMaterial.new()
			_visibility_material.shader = preload("res://enemies/visibility.gdshader")
		_refresh_overlay.call_deferred()
	var mult := 0.3 if is_small else (float(MINIBOSS_HP_MULT.get(miniboss_wave, 6.5)) if miniboss_wave > 0 else (2.2 if is_elite else 1.0))
	max_health = data.max_health * GameManager.enemy_health_scale() * mult
	health = max_health
	if miniboss_wave > 0:
		add_to_group("miniboss")
		miniboss_name = str(MINIBOSS_NAMES.get(miniboss_wave, "ALPHA INFECTED"))
		scale = Vector3.ONE * float(MINIBOSS_SCALES.get(miniboss_wave, 2.35))
		_miniboss_ability_timer = 4.0
	elif is_small:
		scale = Vector3.ONE * 0.6
	elif is_elite:
		scale = Vector3.ONE * 1.35
	if Net.is_host():
		_record_position()
	else:
		set_physics_process(false)


func model_script() -> Script:
	return preload("res://enemies/infected_model.gd")


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_tick_status(delta)
	_attack_timer -= delta
	# Cloudburst uses Mister's standard attack windup for its patterns.
	if miniboss_wave > 0 and miniboss_wave != 3:
		_tick_miniboss_ability(delta)
	if _stagger_left > 0.0 or _recover_left > 0.0 or _windup_left > 0.0:
		_stagger_left = maxf(0.0, _stagger_left - delta)
		_recover_left = maxf(0.0, _recover_left - delta)
		if _windup_left > 0.0:
			_windup_left = maxf(0.0, _windup_left - delta)
			if _windup_left <= 0.0:
				if is_instance_valid(_attack_victim) and _can_attack(_attack_victim):
					attack(_attack_victim, _attack_amount)
				_recover_left = 0.5
		velocity = Vector3(_push.x, velocity.y - _gravity * delta, _push.z)
		_push = _push.move_toward(Vector3.ZERO, 25.0 * delta)
		move_and_slide()
		_record_position()
		return
	_retarget_timer -= delta
	if _retarget_timer <= 0.0 or not is_instance_valid(target):
		_retarget_timer = data.retarget_interval
		target = choose_target()
		var lure := _nearest(get_tree().get_nodes_in_group("enemy_lures"))
		if lure:
			var lure_radius: float = float(lure.data.effect_radius) if lure is WeaponProjectile and lure.data and lure.data.effect_radius > 0.0 else 12.0
			if global_position.distance_to(lure.global_position) < lure_radius:
				target = lure

	var buff := speed_multiplier()
	var move := Vector3.ZERO
	if is_instance_valid(target):
		var to_target := target.global_position - global_position
		to_target.y = 0.0
		var is_lure := target.is_in_group("enemy_lures")
		var stop_range := 1.0 if is_lure else data.attack_range
		# In range but walled off: keep pathing around the cover instead of
		# winding up swings that can never land.
		var in_range := global_position.distance_squared_to(target.global_position) <= stop_range * stop_range \
				and (is_lure or _has_attack_los(target))
		if in_range:
			if _attack_timer <= 0.0 and not is_lure:
				if _take_attack_token(target):
					_attack_timer = data.attack_cooldown
					_begin_attack(target, data.damage * damage_multiplier())
				else:
					_attack_timer = randf_range(0.2, 0.4)
			move = in_range_move(to_target, buff)
			_stuck_from = Vector3.INF
		else:
			var goal := _chase_goal(is_lure, delta)
			# Re-path when the target has moved, or every REPATH_INTERVAL in case
			# this enemy was pushed off its path. Not every frame.
			_repath_timer -= delta
			if _repath_timer <= 0.0 or (_repath_timer < REPATH_INTERVAL - 0.3 and _last_target_position.distance_to(goal) > 1.25):
				_repath_timer = REPATH_INTERVAL
				_last_target_position = goal
				_repath(_last_target_position)
			move = _steer_toward(chase_direction(goal), delta) * data.move_speed * buff * stride
			_check_stuck(delta, buff)
		_face(to_target)

	move += _push
	_push = _push.move_toward(Vector3.ZERO, 25.0 * delta)
	velocity.x = move.x
	velocity.z = move.z
	if _hop and is_on_floor():
		velocity.y = STUCK_HOP_SPEED
		_hop = false
	elif is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()
	_record_position()


## Movement multiplier: storm, Runners mutation, Molting burst, leg-shot slow, flare weaken.
func speed_multiplier() -> float:
	var m := WeatherManager.enemy_buff() * (GameManager.enemy_speed_scale() if _suppressed_left <= 0.0 else 1.0)
	if is_elite:
		m *= 1.12
	if miniboss_wave > 0:
		m *= 1.18
	if _molt_boost_left > 0.0 and _suppressed_left <= 0.0:
		m *= 1.45
	if _slow_left > 0.0:
		m *= 0.5
	if _weaken_left > 0.0:
		m *= 0.65
	return m


## Attack damage multiplier: storm and flare weaken only.
func damage_multiplier() -> float:
	var m := WeatherManager.enemy_buff() * (0.65 if _weaken_left > 0.0 else 1.0)
	if is_elite:
		m *= 1.2
	if miniboss_wave > 0:
		m *= 1.35
	return m


## Status timers decay once per physics frame, even when a subclass and the
## base class both run their physics step.
func _tick_status(delta: float) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _status_frame:
		return
	_status_frame = frame
	_suppressed_left = maxf(0.0, _suppressed_left - delta)
	_slow_left = maxf(0.0, _slow_left - delta)
	_weaken_left = maxf(0.0, _weaken_left - delta)
	_molt_boost_left = maxf(0.0, _molt_boost_left - delta)
	if _burn_left > 0.0 and Net.is_host() and health > 0.0:
		_burn_left = maxf(0.0, _burn_left - delta)
		_burn_tick -= delta
		if _burn_tick <= 0.0:
			_burn_tick = 0.25
			var burner: Node = _burn_source if is_instance_valid(_burn_source) else null
			take_damage(_burn_dps * 0.25, burner)


func _record_position() -> void:
	if global_position.y < -5.5:
		var map := get_world_3d().navigation_map
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			Perf.mark("recover infected below floor")
			global_position = NavigationServer3D.map_get_closest_point(map, global_position) + Vector3.UP * 0.15
			velocity = Vector3.ZERO
			_push = Vector3.ZERO
			_repath_timer = 0.0
	if not Net.is_online():
		return
	_pos_history.append({"ms": Time.get_ticks_msec(), "pos": global_position})
	if _pos_history.size() > POS_HISTORY_LIMIT:
		_pos_history.remove_at(0)


## Host lag compensation: interpolated position at `target_ms` (ticks_msec).
func sample_position(target_ms: int) -> Vector3:
	if _pos_history.is_empty():
		return global_position
	var last := _pos_history[_pos_history.size() - 1]
	if target_ms >= int(last.ms):
		return last.pos
	var first := _pos_history[0]
	if target_ms <= int(first.ms):
		return first.pos
	for i in range(_pos_history.size() - 1, 0, -1):
		var a := _pos_history[i - 1]
		var b := _pos_history[i]
		if target_ms >= int(a.ms) and target_ms <= int(b.ms):
			var span := float(int(b.ms) - int(a.ms))
			var frac := (float(target_ms - int(a.ms)) / span) if span > 0.0 else 0.0
			return (a.pos as Vector3).lerp(b.pos as Vector3, clampf(frac, 0.0, 1.0))
	return global_position


var _net_vel := Vector3.ZERO
var _net_age := 0.0
var _net_last_ms := 0


## Client: receive a host position/yaw snapshot and glide smoothly toward it.
func set_net_state(pos: Vector3, yaw: float) -> void:
	var now := Time.get_ticks_msec()
	if _net_has_target and _net_last_ms > 0:
		var dt := clampf(float(now - _net_last_ms) * 0.001, 0.02, 0.25)
		var step_v := (pos - _net_target_pos) / dt
		# Ignore teleports/respawns when estimating travel velocity.
		if step_v.length() < 16.0:
			_net_vel = _net_vel.lerp(step_v, 0.55)
		else:
			_net_vel = Vector3.ZERO
	else:
		_net_vel = Vector3.ZERO
	_net_last_ms = now
	_net_target_pos = pos
	_net_target_yaw = yaw
	_net_age = 0.0
	if not _net_has_target or global_position.distance_to(pos) > 4.0:
		global_position = pos
		rotation.y = yaw
	_net_has_target = true


func _has_attack_los(victim: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, victim.global_position + Vector3.UP, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Spatial warning audio: a periodic growl when near the local player, kept
## to a small budget so a horde doesn't drown the mix.
static var _growl_budget_ms := 0
var _growl_left := randf_range(2.0, 6.0)


func _growl(delta: float) -> void:
	_growl_left -= delta
	if _growl_left > 0.0 or _dead:
		return
	_growl_left = randf_range(4.0, 8.0)
	var me := get_tree().get_first_node_in_group("local_player") as Node3D
	if me == null or me.global_position.distance_to(global_position) > 16.0:
		return
	var now := Time.get_ticks_msec()
	if now < _growl_budget_ms:
		return
	_growl_budget_ms = now + 700
	var kind := str(data.display_name).to_lower()
	match kind:
		"mister":
			Sound.play_at("spore_burst", global_position + Vector3.UP, -20.0, 0.55)
		"gutter":
			Sound.play_at("turned", global_position, -20.0, 1.35)
		_:
			# Drips stay restrained: quiet, low.
			Sound.play_at("turned", global_position + Vector3.UP, -24.0, 0.8)


func _process(delta: float) -> void:
	if not Net.is_host() and _net_has_target:
		_net_age += delta
		var predicted := _net_target_pos + _net_vel * minf(_net_age, 0.12)
		var blend := 1.0 - exp(-14.0 * delta)
		global_position = global_position.lerp(predicted, blend)
		rotation.y = lerp_angle(rotation.y, _net_target_yaw, blend)
		velocity = velocity.lerp(_net_vel, 1.0 - exp(-10.0 * delta))
	_growl(delta)
	var changed := false
	if _hit_left > 0.0:
		_hit_left = maxf(0.0, _hit_left - delta)
		if _hit_left <= 0.0:
			changed = true
	if _attack_flash_left > 0.0:
		_attack_flash_left = maxf(0.0, _attack_flash_left - delta)
		if _attack_flash_left <= 0.0:
			changed = true
	if _reveal_left > 0.0:
		_reveal_left = maxf(0.0, _reveal_left - delta)
		if _reveal_left <= 0.0:
			changed = true
	if changed:
		_refresh_overlay()


func _refresh_overlay() -> void:
	if _hit_left > 0.0 and _hit_material:
		_set_overlay(_hit_material)
	elif _attack_flash_left > 0.0 and _attack_material:
		_set_overlay(_attack_material)
	elif _reveal_left > 0.0 and _reveal_material:
		_set_overlay(_reveal_material)
	else:
		_set_overlay(null if _web else _visibility_material)


## Host: Wave 1-4 Mini-Boss signature abilities.
func _tick_miniboss_ability(delta: float) -> void:
	_miniboss_ability_timer -= delta
	if _miniboss_ability_timer > 0.0 or target == null or not is_instance_valid(target):
		return
	var dist := global_position.distance_to(target.global_position)
	match miniboss_wave:
		1:
			# THE DREDGE: acid ground-slam shockwave when close.
			if dist > 7.5:
				_miniboss_ability_timer = 0.6
				return
			_miniboss_ability_timer = 5.5
			announce_tell("drip_windup", 0.35, -4.0)
			GameManager.broadcast_blast(global_position + Vector3.UP * 0.7, 2.2, Color(0.65, 1.0, 0.25, 0.9))
			GameManager.spawn_cloud(global_position + Vector3.UP * 0.3, 6.0, 3.0)
			for p in targetable_players():
				var pl := p as Node3D
				if pl and pl.global_position.distance_to(global_position) <= 5.5:
					if pl.has_method("take_damage"):
						pl.take_damage(18.0, self)
		2:
			# SEWER MATRIARCH: spawns 2 small Gutter hatchlings around herself.
			_miniboss_ability_timer = 6.5
			var spawner := get_parent()
			if spawner and spawner.has_method("alive_count") and spawner.alive_count() < 45 and spawner.has_method("spawn_copy"):
				announce_tell("gutter_windup", 0.3, -4.0)
				GameManager.broadcast_blast(global_position + Vector3.UP * 0.8, 1.4, Color(1.0, 0.24, 0.48, 0.85))
				for i in 2:
					spawner.spawn_copy(self, global_position + Vector3(randf_range(-1.6, 1.6), 0.15, randf_range(-1.6, 1.6)), true)
		4:
			# VOLT GOLIATH: telegraphed lightning strike + chain arc near target.
			if dist > 26.0:
				_miniboss_ability_timer = 0.8
				return
			_miniboss_ability_timer = 5.0
			announce_tell("drip_windup", 0.4, -3.0)
			var strike_at := target.global_position + Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2))
			WeatherManager.strike_lightning(strike_at)
			GameManager.broadcast_arc([global_position + Vector3.UP * 2.8, strike_at + Vector3.UP * 1.0], Color(0.45, 0.96, 1.0))
			for p in targetable_players():
				var pl := p as Node3D
				if pl and pl.global_position.distance_to(strike_at) <= 4.2 and pl.has_method("take_damage"):
					pl.take_damage(16.0, self)


## Host only: shove the enemy (shotgun, Bug Bomb). Fades over a fraction of a second.
func knockback(impulse: Vector3) -> void:
	_push += impulse
	if impulse.length_squared() > 0.0001:
		_last_hit_dir = impulse.normalized()
		_last_hit_force = maxf(_last_hit_force, impulse.length())
	if impulse.length() >= 0.8:
		stagger(0.4)


## Local only: crisp hot-white hit confirmation flash when a shot lands
## (dimmer with Reduced Flash).
func hit_flash() -> void:
	if _hit_material == null:
		_hit_material = StandardMaterial3D.new()
		_hit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hit_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hit_material.grow = true
		_hit_material.grow_amount = 0.012
	_hit_material.albedo_color = Color(1.0, 0.97, 0.86, 0.3 if Settings.reduced_flash else 0.72)
	_hit_left = 0.06
	_refresh_overlay()


## Local only: distinct warm front-lit attack windup pulse (does not draw through walls).
func attack_flash(duration: float) -> void:
	if _attack_material == null:
		_attack_material = StandardMaterial3D.new()
		_attack_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_attack_material.albedo_color = Color(1.0, 0.32, 0.12, 0.42)
		_attack_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_attack_material.grow = true
		_attack_material.grow_amount = 0.025
	_attack_flash_left = maxf(_attack_flash_left, duration)
	_refresh_overlay()


func announce_tell(cue: String, duration: float, volume: float) -> void:
	play_tell(cue, duration, volume)
	if Net.is_online() and get_parent().has_method("notify_tell"):
		get_parent().notify_tell(net_id, cue, duration, volume)


func play_tell(cue: String, duration: float, volume: float) -> void:
	if duration > 0.0:
		attack_flash(duration)
		winding_up.emit()
	var height := 0.2 if str(data.display_name) == "Gutter" else 1.0
	Sound.play_at(cue, global_position + Vector3.UP * height, volume, randf_range(0.93, 1.07))


## Molting carapace burst (plays on host and via RPC on every client).
func play_molt() -> void:
	_molted = true
	molted.emit()
	if not Net.dedicated and get_parent():
		ShotFX.sparks(get_parent(), global_position + Vector3.UP * 1.1, Vector3.UP, 8)
		CombatFX.flesh_hit(global_position + Vector3.UP * 1.2, Vector3.UP, CombatFX.ichor_kind(str(data.display_name)), true)
		Sound.play_at("hit_flesh", global_position + Vector3.UP, -12.0, 1.4)


## Shared death burst: runs on the host and on every client from _despawn_enemy.
## Ichor spray, tumbling chunks, ground splats and lingering acid steam.
static func spawn_death_fragments(parent: Node, at: Vector3, throw_vec: Vector3, critical: bool) -> void:
	if Net.dedicated or parent == null:
		return
	# The dying infected still stands at `at` on every peer: borrow its ichor.
	var kind := "acid"
	if parent.is_inside_tree():
		for node in parent.get_tree().get_nodes_in_group("enemies"):
			var enemy := node as EnemyBase
			if enemy and enemy.data and enemy.global_position.distance_squared_to(at) < 0.09:
				kind = CombatFX.ichor_kind(str(enemy.data.display_name))
				break
	CombatFX.enemy_death(at, throw_vec, critical, kind)


## Local only: explicit through-wall reveal (lightning strikes, Flare Gun).
## A faint electric silhouette with brighter grazing edges, drawn through
## walls. (The old grown, front-culled hull with no depth test filled the whole
## body with flat cyan, which read as a blown-out glow.)
func reveal(duration: float) -> void:
	if _reveal_material == null:
		var shader := Shader.new()
		shader.code = """shader_type spatial;
render_mode unshaded, cull_back, depth_test_disabled, depth_draw_never, blend_add, fog_disabled;
uniform vec4 rim_color : source_color = vec4(0.55, 0.96, 1.0, 1.0);
void fragment() {
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	ALBEDO = rim_color.rgb;
	ALPHA = clamp(0.16 + rim * 0.85, 0.0, 1.0) * rim_color.a;
}"""
		_reveal_material = ShaderMaterial.new()
		_reveal_material.shader = shader
	_reveal_left = maxf(_reveal_left, duration)
	_refresh_overlay()


func _set_overlay(material: Material) -> void:
	if not is_instance_valid(_model):
		return
	for mesh in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.visible:
			mesh.material_overlay = material


## Override to change who the enemy hunts. Default: the nearest player.
func choose_target() -> Node3D:
	return _nearest(targetable_players())


## Players who are up (not downed, Turned or out).
func targetable_players() -> Array:
	return get_tree().get_nodes_in_group("players").filter(func(p): return p.get("state") == null or p.get("state") == "ok")


## Override to move while in attack range (e.g. back away). Default: stand still.
func in_range_move(_to_target: Vector3, _buff: float) -> Vector3:
	return Vector3.ZERO


## Override for ranged or special attacks. Default: melee hit on the target.
## Damage lands only when the target has take_damage(amount, source).
func attack(victim: Node3D, amount: float) -> void:
	if victim.has_method("take_damage"):
		victim.take_damage(amount, self)
	attacked.emit(victim, amount)


## Host only. Shooting calls this after the host's raycast hits.
var _suppressed_left := 0.0
var _blast_origin := Vector3.INF
var _burn_left := 0.0
var _burn_dps := 0.0
var _burn_tick := 0.0
var _burn_source: Node = null


func ignite(duration: float, dps: float, source: Node = null) -> void:
	if not Net.is_host() or health <= 0.0:
		return
	_burn_left = maxf(_burn_left, duration)
	_burn_dps = maxf(_burn_dps, dps)
	if is_instance_valid(source):
		_burn_source = source


func enemy_mutation(id: String) -> bool:
	return _suppressed_left <= 0.0 and GameManager.has_mutation(id)


func suppress_mutations(duration: float) -> void:
	_suppressed_left = maxf(_suppressed_left, duration)


func take_blast(amount: float, source: Node, origin: Vector3, impulse: Vector3) -> void:
	var previous_origin := _blast_origin
	_blast_origin = origin
	take_damage(amount, source)
	_blast_origin = previous_origin
	if health > 0.0 and not impulse.is_zero_approx():
		if not has_method("blocks_impact") or not call("blocks_impact", origin):
			knockback(impulse)


func take_damage(amount: float, _source: Node = null) -> void:
	if not Net.is_host() or health <= 0.0:
		return
	if is_instance_valid(_source) and _source.is_in_group("players"):
		_last_hit_by = _source
	# Molting mutation: first hit sheds carapace for half damage + speed burst.
	if enemy_mutation("molting") and not _molted and amount > 0.0:
		_molted = true
		_molt_boost_left = 3.5
		amount *= 0.5
		play_molt()
		if Net.is_online() and get_parent() and get_parent().has_method("notify_molt"):
			get_parent().notify_molt(net_id)
	# Armor mutation: half damage from the front with visible deflection sparks.
	if enemy_mutation("armor") and (is_instance_valid(_source) and _source is Node3D or _blast_origin != Vector3.INF):
		var to_source: Vector3 = (_source.global_position if _blast_origin == Vector3.INF else _blast_origin) - global_position
		to_source.y = 0.0
		if to_source.length_squared() > 0.001 and (-global_basis.z).dot(to_source.normalized()) > 0.3:
			amount *= 0.5
			var hit_at := _last_bullet_point if _last_bullet_point != Vector3.ZERO else global_position + Vector3.UP * 1.1
			ShotFX.sparks(get_parent(), hit_at, to_source.normalized(), 4)
	health -= amount
	if miniboss_wave > 0 and Net.is_online() and get_parent() and get_parent().has_method("notify_miniboss_hp"):
		get_parent().notify_miniboss_hp(net_id, maxf(health, 0.0), max_health)
	# Hit feedback belongs to whoever fired, host or client, so the shooter's
	# Player node decides where it appears (see Player.notify_hit).
	if is_instance_valid(_source) and _source.has_method("notify_hit"):
		var where := _last_bullet_point if _last_bullet_point != Vector3.ZERO else global_position
		_source.notify_hit(health <= 0.0, _bullet_critical, where, ceili(amount), net_id)
	damaged.emit(amount, maxf(health, 0.0))
	if health <= 0.0:
		die()


func die() -> void:
	if _dead:
		return
	_dead = true
	# The spawner owns the drops and tells every peer to make them: a drop is
	# collected locally by whoever walks over it, so it has to exist everywhere.
	# Infected drop ground scrap and have a 5% chance to drop ammo, health, or suit.
	var drops: Array = []
	var room := get_tree().get_nodes_in_group("ammo_drops").size() < SCRAP_DROP_CAP
	if miniboss_wave > 0:
		# Minibosses always pay out, scattered around the corpse.
		for i in 3:
			var offset := Vector3(0.85, 0.0, 0.0).rotated(Vector3.UP, i * TAU / 3.0 + randf() * 0.6)
			drops.append([global_position + offset, "scrap_large"])
		GameManager.show_banner("%s DEFEATED" % miniboss_name, Color("ffd56a"), 2.4)
		Sound.play("reel_land", -6.0, 1.15)
	elif room and is_elite:
		drops.append([global_position, "scrap_large"])
	elif room and (not is_small or randf() < 0.35):
		drops.append([global_position, "scrap"])
	# Scaled so each player sees about as many bonus drops as in solo.
	var bonus_chance := BONUS_DROP_CHANCE * GameManager.player_count() / GameManager.enemy_count_scale()
	if room and randf() < bonus_chance:
		var bonus_kind: String = BONUS_DROP_KINDS[randi() % BONUS_DROP_KINDS.size()]
		var bonus_offset := Vector3(0.55, 0.0, 0.0).rotated(Vector3.UP, randf() * TAU)
		drops.append([global_position + bonus_offset, bonus_kind])
	if get_parent() and get_parent().has_method("spawn_drop"):
		for entry in drops:
			get_parent().spawn_drop(entry[0], str(entry[1]))
	# Debris carries the killing hit: shotgun blasts and headshots throw it
	# further along the shot direction, replicated to every client.
	var throw_vec := _last_hit_dir * clampf(0.6 + _last_hit_force * 0.12, 0.6, 2.6)
	spawn_death_fragments(get_parent(), global_position, throw_vec, _bullet_critical)
	make_corpse(throw_vec)
	if miniboss_wave > 0:
		spawn_death_fragments(get_parent(), global_position + Vector3.UP * 1.1, throw_vec * 1.3, true)
	Sound.play_at("enemy_death", global_position)
	if not GameManager.victory_locked:
		GameManager.record_kill(_last_hit_by, global_position, is_elite, miniboss_wave > 0)
	if not GameManager.victory_locked and enemy_mutation("spores"):
		GameManager.spawn_cloud(global_position + Vector3.UP * 0.5, 6.0, 2.5)
	if not GameManager.victory_locked and enemy_mutation("splitters") and not is_small and miniboss_wave == 0 and get_parent().has_method("spawn_copy"):
		for i in 2:
			get_parent().spawn_copy(self, global_position + Vector3(randf_range(-0.8, 0.8), 0.1, randf_range(-0.8, 0.8)), true)
	if get_parent() and get_parent().has_method("notify_despawn"):
		get_parent().notify_despawn(self, drops, throw_vec, _bullet_critical)
	died.emit(self)
	queue_free()


## Ask the NavigationAgent3D for a path, then follow its points ourselves,
## advancing on horizontal distance (navmesh points sit above the floor).
func _repath(destination: Vector3) -> void:
	agent.target_position = destination
	agent.get_next_path_position()  # forces the path query
	_path = agent.get_current_navigation_path()
	_path_index = 0
	if miniboss_wave == 0 and _lane_off_left <= 0.0 and _path.size() >= 2:
		_path = _laned_path(_path)


## The shortest path hugs every corner and puts a whole pack on one line.
## Shift the next stretch of it sideways into this infected's lane, swing wide
## of corners, and clamp each shifted point back onto the navmesh (same floor,
## not through a wall). Runs once per repath, not per frame.
func _laned_path(path: PackedVector3Array) -> PackedVector3Array:
	var raw := _simplified(path)
	# Densify long legs so open streets get lanes too, not just corners.
	var dense := PackedVector3Array([raw[0]])
	var travelled := 0.0
	var cut := raw.size()
	for i in range(1, raw.size()):
		var leg := _flat_of(raw[i] - raw[i - 1]).length()
		var pieces := clampi(floori(leg / LANE_STEP), 1, 6)
		for k in range(1, pieces):
			dense.append(raw[i - 1].lerp(raw[i], float(k) / pieces))
		dense.append(raw[i])
		travelled += leg
		if travelled > LANE_HORIZON and i < raw.size() - 1:
			cut = i + 1
			break
	# Distance left to the goal at each point, for the taper.
	var total := 0.0
	for i in range(1, raw.size()):
		total += _flat_of(raw[i] - raw[i - 1]).length()
	var laned := dense.size()
	for i in range(cut, raw.size()):
		dense.append(raw[i])
	var map := get_world_3d().navigation_map
	var space := get_world_3d().direct_space_state
	var shift := lane * LANE_WIDTH
	var base := dense.duplicate()
	var walked := 0.0
	for i in range(1, mini(laned, dense.size() - 1)):
		walked += _flat_of(base[i] - base[i - 1]).length()
		var left := total - walked
		var fade := clampf(left / LANE_TAPER, 0.0, 1.0)
		if fade <= 0.0:
			continue
		var incoming := _flat_of(base[i] - base[i - 1]).normalized()
		var outgoing := _flat_of(base[i + 1] - base[i]).normalized()
		var heading := (incoming + outgoing)
		if heading.length_squared() < 0.01:
			heading = outgoing
		var offset := heading.normalized().cross(Vector3.UP) * shift
		# A real corner: everyone swings outside the inside edge, so the lanes
		# fan around it instead of half the pack clamping onto the vertex.
		var bend := incoming - outgoing
		if bend.length_squared() > 0.01:
			offset += bend.normalized() * CORNER_SWING * clampf(bend.length() / 1.2, 0.0, 1.0)
		offset *= fade
		if offset.length_squared() < 0.01:
			continue
		var want := dense[i] + offset
		var snapped := NavigationServer3D.map_get_closest_point(map, want)
		if absf(snapped.y - dense[i].y) > 0.6:
			continue
		var ray := PhysicsRayQueryParameters3D.create(dense[i] + Vector3.UP * 0.5, snapped + Vector3.UP * 0.5, 1)
		if not space.intersect_ray(ray).is_empty():
			continue
		dense[i] = snapped
	return dense


## Navmesh paths carry a point at every polygon edge they cross. Drop the
## ones that sit on the line between their neighbours, leaving real corners.
static func _simplified(path: PackedVector3Array) -> PackedVector3Array:
	if path.size() <= 2:
		return path
	var kept := PackedVector3Array([path[0]])
	for i in range(1, path.size() - 1):
		var a := kept[kept.size() - 1]
		var b := path[i]
		var c := path[i + 1]
		var line := _flat_of(c - a)
		var span := line.length()
		if span < 0.001:
			continue
		var t := clampf(_flat_of(b - a).dot(line) / (span * span), 0.0, 1.0)
		var off := _flat_of(b - a) - line * t
		if off.length() > 0.12 or absf(b.y - lerpf(a.y, c.y, t)) > 0.25:
			kept.append(b)
	kept.append(path[path.size() - 1])
	return kept


## Host: where the chase currently heads. Flankers detour via a point beside
## the target until they're close, it moves away, or the detour times out.
func _chase_goal(is_lure: bool, delta: float) -> Vector3:
	var goal := target.global_position
	if flank_side == 0 or is_lure:
		return goal
	if _flank_point == Vector3.INF:
		if _flat_distance(goal) < FLANK_MIN_DISTANCE:
			flank_side = 0
			return goal
		var toward := _flat_of(goal - global_position).normalized()
		var beside := toward.cross(Vector3.UP) * float(flank_side)
		var map := get_world_3d().navigation_map
		for reach in [FLANK_OFFSET, FLANK_OFFSET * 0.6]:
			var want: Vector3 = goal + beside * reach - toward * 2.0
			var snapped := NavigationServer3D.map_get_closest_point(map, want)
			if _flat_of(snapped - want).length() < 2.5 and absf(snapped.y - goal.y) < 1.5:
				_flank_point = snapped
				break
		if _flank_point == Vector3.INF:
			flank_side = 0
			return goal
		_flank_anchor = goal
		_flank_left = FLANK_TIME
		_repath_timer = 0.0
	_flank_left -= delta
	if _flank_left <= 0.0 or _flat_distance(_flank_point) < 2.5 or _flat_distance(goal) < FLANK_RELEASE_DISTANCE \
			or _flat_of(goal - _flank_anchor).length() > 8.0:
		flank_side = 0
		_flank_point = Vector3.INF
		_repath_timer = 0.0
		return goal
	return _flank_point


## Host: smooth the chase heading at this infected's own turn response and
## add a little push away from close neighbours.
func _steer_toward(desired: Vector3, delta: float) -> Vector3:
	if desired.length_squared() < 0.0001:
		_steer = Vector3.ZERO
		return Vector3.ZERO
	if _steer.length_squared() < 0.01:
		_steer = desired
	else:
		_steer = _steer.lerp(desired, 1.0 - exp(-_steer_rate * delta))
		if _steer.length_squared() > 0.0001:
			_steer = _steer.normalized()
	if miniboss_wave > 0:
		return _steer
	_separation_tick -= 1
	if _separation_tick <= 0:
		_separation_tick = 3
		_separation = _separation_push(_steer)
	var move := _steer + _separation * SEPARATION_GAIN
	return move.normalized() if move.length_squared() > 1.0 else move


## Sideways push away from other infected within SEPARATION_RADIUS, from a
## per-frame bucket grid (no all-pairs scan). Mostly lateral, so neighbours
## step out of line instead of queueing behind one another.
func _separation_push(forward: Vector3) -> Vector3:
	# Rebuilt every few frames: infected move well under a cell meanwhile.
	var frame := Engine.get_physics_frames()
	if frame - _grid_frame >= 3 or frame < _grid_frame:
		_grid_frame = frame
		_grid.clear()
		for node in get_tree().get_nodes_in_group("enemies"):
			var other := node as Node3D
			var key := Vector2i(floori(other.global_position.x / SEPARATION_CELL), floori(other.global_position.z / SEPARATION_CELL))
			var bucket: Array = _grid.get(key, [])
			if bucket.is_empty():
				_grid[key] = bucket
			bucket.append(other)
	var push := Vector3.ZERO
	var across := forward.cross(Vector3.UP)
	# Only the one to four cells the separation radius actually overlaps.
	var x0 := floori((global_position.x - SEPARATION_RADIUS) / SEPARATION_CELL)
	var x1 := floori((global_position.x + SEPARATION_RADIUS) / SEPARATION_CELL)
	var z0 := floori((global_position.z - SEPARATION_RADIUS) / SEPARATION_CELL)
	var z1 := floori((global_position.z + SEPARATION_RADIUS) / SEPARATION_CELL)
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			for node in _grid.get(Vector2i(cx, cz), []):
				if node == self or not is_instance_valid(node):
					continue
				var other := node as Node3D
				var away := _flat_of(global_position - other.global_position)
				var gap := away.length()
				if gap >= SEPARATION_RADIUS or absf(other.global_position.y - global_position.y) > 1.2:
					continue
				var weight := 1.0 - gap / SEPARATION_RADIUS
				var along := away.dot(forward)
				var side := away.dot(across)
				# Dead in line: break the tie toward this infected's own lane.
				if absf(side) < 0.15:
					side = 0.15 * (1.0 if lane >= 0.0 else -1.0)
				push += across * signf(side) * weight
				if along < 0.0:
					push += forward * along / maxf(gap, 0.1) * weight * 0.2
	return push.limit_length(1.0)


## Host: an infected that has barely moved while chasing drops its lane for a
## few seconds and re-paths on the raw shortest path. Stuck again after that,
## it hops.
func _check_stuck(delta: float, buff: float) -> void:
	_lane_off_left = maxf(0.0, _lane_off_left - delta)
	if _stuck_from == Vector3.INF:
		_stuck_from = global_position
		_stuck_left = STUCK_CHECK
		return
	_stuck_left -= delta
	if _stuck_left > 0.0:
		return
	var moved := _flat_of(global_position - _stuck_from).length()
	_stuck_from = global_position
	_stuck_left = STUCK_CHECK
	if moved >= data.move_speed * buff * STUCK_CHECK * 0.3:
		_stuck_strikes = 0
		return
	_stuck_strikes += 1
	if _lane_off_left <= 0.0:
		_lane_off_left = 3.0
		_repath_timer = 0.0
	elif _stuck_strikes >= 3 and is_instance_valid(target) and _flat_distance(target.global_position) > 6.0:
		# Crowded at the squad is not stuck; only hop out of terrain far away.
		_stuck_strikes = 0
		_hop = true


static func _flat_of(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _path_direction(fallback: Vector3) -> Vector3:
	while _path_index < _path.size() and _flat_distance(_path[_path_index]) < WAYPOINT_REACHED:
		_path_index += 1
	var goal := _path[_path_index] if _path_index < _path.size() else fallback
	var step := goal - global_position
	step.y = 0.0
	return step.normalized() if step.length_squared() > 0.0001 else Vector3.ZERO


func chase_direction(destination: Vector3) -> Vector3:
	return _path_direction(destination)


func _flat_distance(point: Vector3) -> float:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length()


func _nearest(candidates: Array) -> Node3D:
	var best: Node3D = null
	var best_distance := INF
	for node in candidates:
		var n := node as Node3D
		var d := global_position.distance_squared_to(n.global_position)
		if d < best_distance:
			best_distance = d
			best = n
	return best


func _face(direction: Vector3, instant := false) -> void:
	if direction.length_squared() <= 0.01:
		return
	var want := atan2(-direction.x, -direction.z)
	if instant or turn_rate <= 0.0:
		rotation.y = want
		return
	var step := turn_rate * get_physics_process_delta_time()
	rotation.y += clampf(wrapf(want - rotation.y, -PI, PI), -step, step)


func take_bullet(amount: float, point: Vector3, source: Node, rewound_pos := Vector3.INF, critical_bonus := 1.0) -> bool:
	if health <= 0.0 or not Net.is_host():
		return false
	var height := (point.y - rewound_pos.y) / maxf(absf(scale.y), 0.01) if rewound_pos != Vector3.INF else to_local(point).y
	_bullet_critical = is_critical_hit(height, source)
	if source is Node3D:
		var shot_dir := point - (source as Node3D).global_position
		shot_dir.y = 0.0
		if shot_dir.length_squared() > 0.001:
			_last_hit_dir = shot_dir.normalized()
			_last_hit_force = amount * 0.1 * (2.0 if _bullet_critical else 1.0)
	if height < 0.65:
		_slow_left = 1.8
	if _bullet_critical:
		stagger(0.3)
	if enemy_mutation("pressure_front"):
		amount *= 0.72
	_last_bullet_point = point
	take_damage(amount * (GameManager.headshot_multiplier() * critical_bonus if _bullet_critical else 1.0), source)
	_last_bullet_point = Vector3.ZERO
	# The floating number is the shooter's business: take_damage routes it
	# through Player.notify_hit, so it stacks on their screen wherever the host
	# is. Drew's stacking moved to Player.local_hit for that reason.
	var critical := _bullet_critical
	_bullet_critical = false
	return critical


func is_critical_hit(height: float, _source: Node) -> bool:
	match data.display_name.to_lower():
		"gutter": return height >= 1.16
		"mister": return height >= 1.63
	return height >= 1.42


## Every peer: leave a body that topples along the killing hit, lies a moment
## and sinks away, instead of the model just vanishing. Heavy hits (shotgun
## blasts) also tear an arm loose.
func make_corpse(throw_vec: Vector3) -> void:
	var model := _model
	var world := get_parent()
	if model == null or world == null or OS.has_feature("web") and get_tree().get_nodes_in_group("corpses").size() > 6:
		return
	var xf := model.global_transform
	model.set_process(false)
	remove_child(model)
	world.add_child(model)
	model.global_transform = xf
	model.add_to_group("corpses")
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = null
	var dir := throw_vec
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		dir = model.global_basis.z
	dir = dir.normalized()
	var axis := Vector3.UP.cross(dir).normalized()
	var fallen := Basis(axis, deg_to_rad(84.0)) * model.global_basis
	if throw_vec.length() > 1.6 and model.get("limbs") is Array and not (model.get("limbs") as Array).is_empty():
		var arm: Node3D = (model.get("limbs") as Array)[0]
		var arm_xf := arm.global_transform
		arm.get_parent().remove_child(arm)
		world.add_child(arm)
		arm.global_transform = arm_xf
		var arm_tween := arm.create_tween().set_parallel(true)
		arm_tween.tween_property(arm, "global_position", arm_xf.origin + dir * 2.2 + Vector3.UP * 0.6, 0.35).set_ease(Tween.EASE_OUT)
		arm_tween.tween_property(arm, "rotation", arm.rotation + Vector3(randf() * 6, randf() * 6, 0), 0.6)
		arm_tween.chain().tween_property(arm, "global_position", arm_xf.origin + dir * 2.8 + Vector3.DOWN * 1.1, 0.3).set_ease(Tween.EASE_IN)
		arm_tween.chain().tween_interval(2.2)
		arm_tween.chain().tween_callback(arm.queue_free)
	var tween := model.create_tween()
	tween.tween_property(model, "global_basis", fallen, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(model, "global_position", xf.origin + dir * 0.6, 0.38)
	tween.tween_interval(2.4)
	tween.tween_property(model, "global_position", xf.origin + dir * 0.6 + Vector3.DOWN * 0.8, 1.2)
	tween.tween_callback(model.queue_free)
	# The acid eats the body while it lies there, steaming in the rain.
	CombatFX.dissolve(model, 3.9, CombatFX.ichor_kind(str(data.display_name)) if data else "acid")


func stagger(duration: float) -> void:
	if miniboss_wave > 0:
		duration *= 0.45
	if _stagger_left <= 0.0:
		Sound.play_at("turned", global_position + Vector3.UP, -12.0, randf_range(0.65, 0.8))
	_stagger_left = maxf(_stagger_left, duration)
	_windup_left = 0.0
	_attack_victim = null
	staggered.emit()


func weaken(duration: float) -> void:
	_weaken_left = maxf(_weaken_left, duration)


func _can_attack(victim: Node3D) -> bool:
	if victim.get("state") != "ok" or global_position.distance_to(victim.global_position) > data.attack_range + 0.25:
		return false
	var direction := victim.global_position - global_position
	direction.y = 0.0
	if data.attack_range < 3.0 and direction.length_squared() > 0.01 and (-global_basis.z).dot(direction.normalized()) < 0.3:
		return false
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, victim.global_position + Vector3.UP, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Co-op swing budget per player (ATTACK_TOKENS_PER_PLAYER). Solo, minibosses
## and Turned players are never limited.
func _take_attack_token(victim: Node3D) -> bool:
	if miniboss_wave > 0 or GameManager.is_solo() or not victim.is_in_group("players"):
		return true
	var now := Time.get_ticks_msec()
	var key := victim.get_instance_id()
	var holders: Dictionary = _attack_tokens.get(key, {})
	for id: int in holders.keys():
		if int(holders[id]) <= now or not is_instance_id_valid(id):
			holders.erase(id)
	var me := get_instance_id()
	if not holders.has(me) and holders.size() >= ATTACK_TOKENS_PER_PLAYER:
		_attack_tokens[key] = holders
		return false
	holders[me] = now + ATTACK_TOKEN_MS
	_attack_tokens[key] = holders
	return true


func _begin_attack(victim: Node3D, amount: float) -> void:
	_attack_victim = victim
	_attack_amount = amount
	_windup_left = 0.45
	# Audible windup tell so attacks from behind can still be dodged.
	var cue := "mister_windup" if data.display_name == "Mister" else "drip_windup"
	announce_tell(cue, _windup_left, -12.0)
