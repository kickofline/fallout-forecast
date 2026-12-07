extends Node3D
## Boss_Cumulus (wave 5): storm cloud with 3 orbiting sacs and an armored core.
## State machine: ENTRANCE -> SHIELDED (3..1 sacs) -> EXPOSED (3-salvo cycle) -> DEAD.

signal defeated

enum Phase { ENTRANCE, SHIELDED, EXPOSED, DEAD }
enum Salvo { DOWNBURST, CROSSWIND, SQUALL }

const BossPart := preload("res://enemies/boss/boss_part.gd")
const StormArt := preload("res://enemies/boss/fx/storm_art.gd")
const StormColossus := preload("res://enemies/boss/fx/storm_colossus.gd")
const CORE_OFFSET := Vector3(0.0, -1.8, 0.0)
const BOSS_SCALE := 1.42
const STORM_STEPS: Array[float] = [0.8, 0.55, 0.35]
const PHASE_DRIFT_RATE: Array[float] = [0.35, 0.35, 0.85, 0.0]
const PHASE_RADIUS: Array[float] = [13.0, 13.0, 8.0, 8.0]
const PHASE_DESCENT: Array[float] = [10.0, 2.2, 2.2, 2.2]
const CORE_FLASH_COLOR := Color(1.0, 0.337, 0.537)

@export var sac_health := 540.0
@export var core_health := 1400.0
@export var heal_per_second := 18.0
@export var spore_interval := 1.9
@export var summon_interval := 10.5
@export var follow_speed := 8.2
@export var hover_offset := 5.0
@export var leash := 150.0
@export var drop_per_sac := 4.0

var phase: Phase = Phase.ENTRANCE
var part_health: Array[float] = [0.0, 0.0, 0.0, 0.0]
var part_max: Array[float] = [0.0, 0.0, 0.0, 0.0]
var sacs_left := 3
var preview_only := false
var dead: bool:
	get: return phase == Phase.DEAD

var _salvo: Salvo = Salvo.DOWNBURST
var _anchor := Vector3.ZERO
var _center := Vector3.ZERO
var _velocity := Vector3.ZERO
var _net_pos := Vector3.INF
var _t := 0.0
var _height := 0.0
var _orbit_radius := 0.0
var _drift_angle := 0.0
var _orbit_angle := 0.0
var _net_orbit := NAN
var _burn_left := 0.0
var _focus_left := 0.0
var _last_deflect_ms := 0
var _timers := Vector4(1.8, 0.0, 3.0, 8.0)  # x:entrance, y:net, z:spore, w:summon
var _focus: Player
var _parts: Array[Node] = []
var _shell: MeshInstance3D
var _body: Node3D
var _core_rings: Node3D
var _flight_shape: BoxShape3D
var _flight_query: PhysicsShapeQueryParameters3D

func _ready() -> void:
	if preview_only:
		phase = Phase.SHIELDED
		_build()
		if _core_rings: _core_rings.visible = true
		for part: Node in _parts:
			part.remove_from_group("boss_parts")
			(part as StaticBody3D).collision_layer = 0
		return
	add_to_group("boss")
	_anchor = global_position
	_center = Vector3(_anchor.x, 0.0, _anchor.z)
	_height = _anchor.y + 18.0
	_orbit_radius = hover_offset
	if Net.is_host():
		_flight_shape = BoxShape3D.new()
		_flight_query = PhysicsShapeQueryParameters3D.new()
		_flight_query.shape = _flight_shape
		_flight_query.collision_mask = 1
		_flight_query.margin = 0.1
		WeatherManager.strike_lightning()
	var s := GameManager.enemy_health_scale()
	part_max = [sac_health * s, sac_health * s, sac_health * s, core_health * s]
	part_health = part_max.duplicate()
	_build()
	scale = Vector3.ONE * 0.15
	create_tween().tween_property(self, "scale", Vector3.ONE * BOSS_SCALE, 1.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _build() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	for i: int in 3:
		var a := TAU * i / 3.0
		_parts.append(_make_part("Sac%d" % i, i, 1.7, Vector3(cos(a) * 5.0, -1.2, sin(a) * 5.0)))
	var core := _make_part("Core", 3, 2.2, CORE_OFFSET)
	_parts.append(core)
	if not StormArt.visible_client(): return
	_core_rings = Node3D.new()
	_core_rings.visible = false
	core.add_child(_core_rings)
	_shell = MeshInstance3D.new()
	_shell.position = CORE_OFFSET
	add_child(_shell)
	var fx := StormColossus.new()
	add_child(fx)
	fx.build(self, _body, _parts, _shell, _core_rings, preview_only)

func _make_part(part_name: String, i: int, radius: float, pos: Vector3) -> Node:
	var body := StaticBody3D.new()
	body.name = part_name
	body.set_script(BossPart)
	body.position = pos
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = radius
	cs.shape = sp
	body.add_child(cs)
	add_child(body)
	var part := body as BossPart
	part.boss = self
	part.index = i
	return body

func _process(delta: float) -> void:
	_t += delta
	_tick_orbit(delta)
	if not Net.is_host():
		if _net_pos != Vector3.INF and phase != Phase.DEAD:
			global_position = global_position.lerp(_net_pos, 1.0 - exp(-10.0 * delta))
		return
	var online := Net.is_online()
	if online:
		_timers.y -= delta
		if _timers.y <= 0.0:
			_timers.y = 0.1
			Net.rpc_to_run(_sync, [global_position, part_health, sacs_left, _burn_left, _orbit_angle])
	if int(phase != Phase.DEAD) * int(not preview_only) == 1: _tick_combat(delta, online)

func _tick_orbit(delta: float) -> void:
	var rate := 0.55 + 0.22 * (3 - sacs_left)
	_orbit_angle = fposmod(_orbit_angle + delta * rate, TAU)
	if not Net.is_host() and not is_nan(_net_orbit):
		_net_orbit = fposmod(_net_orbit + delta * rate, TAU)
		var err := wrapf(_net_orbit - _orbit_angle, -PI, PI)
		_orbit_angle += err * lerpf(minf(1.0, delta * 6.0), 1.0, float(absf(err) > 0.6))
	for i: int in 3:
		var sac := _parts[i] as Node3D
		if sac.visible:
			var a := TAU * i / 3.0 + _orbit_angle
			sac.position = Vector3(cos(a) * 5.0, -1.2, sin(a) * 5.0)

func _tick_combat(delta: float, online: bool) -> void:
	if online:
		for part: Node in _parts: (part as BossPart).record_position()
	_burn_left -= delta
	var heal := heal_per_second * WeatherManager.storm_intensity * delta * float(_burn_left <= 0.0)
	if heal > 0.0:
		for i: int in 4: part_health[i] = minf(part_health[i] + heal * float(part_health[i] > 0.0), part_max[i])
	_timers.z -= delta
	_timers.w -= delta
	if _timers.z <= 0.0:
		_timers.z = lerpf(maxf(1.35, spore_interval - 0.22 * (3 - sacs_left)), 1.35, float(phase == Phase.EXPOSED))
		_fire_at_player()
	if _timers.w <= 0.0:
		_timers.w = summon_interval
		_summon()

func _physics_process(delta: float) -> void:
	if _flight_query == null or phase == Phase.DEAD: return
	if phase == Phase.ENTRANCE:
		_timers.x -= delta
		_velocity = _velocity.move_toward(Vector3.ZERO, 4.5 * delta)
		_center += _velocity * delta
		if _timers.x <= 0.0: phase = Phase.SHIELDED
	else: _follow_focus(delta)
	_orbit_radius = move_toward(_orbit_radius, lerpf(hover_offset, 5.4, float(phase == Phase.EXPOSED)), delta * 3.0)
	_drift_angle = fposmod(_drift_angle + delta * PHASE_DRIFT_RATE[phase], TAU)
	var drift := Vector3(cos(_drift_angle), 0.0, sin(_drift_angle)) * _orbit_radius
	var dest := _center + drift
	var start := Vector3(global_position.x, 0.0, global_position.z)
	var bob := sin(_t * 0.8) * 0.6
	var clearance := _flight_floor(start, dest, PHASE_RADIUS[phase])
	var goal := maxf(maxf(_anchor.y - drop_per_sac * (3 - sacs_left), 12.5), clearance + 0.6)
	_height = move_toward(_height, goal, delta * lerpf(PHASE_DESCENT[phase], 12.0, float(goal > _height)))
	if _height + bob < clearance:
		dest = start
		_center = start - drift
	global_position = dest + Vector3.UP * (_height + bob)

func _flight_floor(start: Vector3, dest: Vector3, radius: float) -> float:
	var end := dest + (dest - start).normalized() * 3.0
	var span := end - start
	var mid := (start + end) * 0.5
	_flight_shape.size = Vector3(radius * 2.0 + absf(span.x), 0.2, radius * 2.0 + absf(span.z))
	var top := _anchor.y + 64.0
	_flight_query.transform.origin = Vector3(mid.x, top, mid.z)
	_flight_query.motion = Vector3.DOWN * (top + 12.0)
	return top + _flight_query.motion.y * get_world_3d().direct_space_state.cast_motion(_flight_query)[0] + 6.5

func burn(seconds: float) -> void: _burn_left = maxf(_burn_left, seconds)
func is_burning() -> bool: return _burn_left > 0.0
func core_exposed() -> bool: return sacs_left == 0
func total_fraction() -> float: return (part_health[0] + part_health[1] + part_health[2] + part_health[3]) / (part_max[0] + part_max[1] + part_max[2] + part_max[3])

func damage_part(i: int, amount: float, source: Node, point := Vector3.INF) -> void:
	if int(Net.is_host()) * int(phase != Phase.DEAD) * int(part_health[i] > 0.0) == 0: return
	var at: Vector3 = [point, (_parts[i] as Node3D).global_position][int(point == Vector3.INF)]
	var shooter := source as Player
	if i == 3 and not core_exposed():
		if shooter != null and Time.get_ticks_msec() - _last_deflect_ms > 90:
			_last_deflect_ms = Time.get_ticks_msec()
			ShotFX.sparks(get_parent(), at, (shooter.global_position - at).normalized(), 6)
			Sound.play_at("lever", at, -6.0, 1.8)
		return
	var before := part_health[i]
	part_health[i] = maxf(before - amount, 0.0)
	if shooter != null: shooter.notify_hit(part_health[i] <= 0.0, false, at, ceili(before - part_health[i]), 900000 + i)
	if part_health[i] > 0.0: return
	if i < 3: _pop_sac(i)
	else:
		GameManager.achievement_event("boss_core", source)
		_die()

func _flash(at: Vector3, color: Color, radius: float, life: float) -> void:
	if StormArt.visible_client() and not Settings.reduced_flash: ShotFX.flash(get_parent(), at, color, radius, life)

func _spawn_ring(start: Vector3, aim: Vector3, radius: float, angle0: float, flight: float, dps: float) -> void:
	for k: int in 3:
		var a := angle0 + TAU * k / 3.0
		GameManager.spawn_spore(start, aim + Vector3(cos(a) * radius, 0.0, sin(a) * radius), flight, dps, true, self)

func _pop_sac(i: int) -> void:
	Juice.shake(0.8)
	Juice.duck_music(-6.0, 1.0)
	sacs_left -= 1
	var part := _parts[i] as StaticBody3D
	Sound.play_at("explosion", part.global_position)
	Sound.play("spore_burst", -4.0, 0.6)
	Sound.play("reel_land", -8.0, 0.9 + 0.15 * (3 - sacs_left))
	_flash(part.global_position, Color(0.8, 1.0, 0.3), 8.0, 0.18)
	GameManager.spawn_cloud(part.global_position, 10.0, 4.0)
	Perf.mark("boss sac broken (%d left)" % sacs_left)
	part.visible = false
	part.collision_layer = 0
	WeatherManager.set_intensity_override(STORM_STEPS[2 - sacs_left])
	var alive := _living_players()
	if not alive.is_empty(): _spawn_ring(part.global_position, (alive.pick_random() as Player).global_position, 3.8, randf() * TAU, 1.35, 12.0)
	WeatherManager.strike_ambient_lightning()
	if sacs_left == 0:
		phase = Phase.EXPOSED
	_summon()
	if sacs_left > 0: return
	Perf.mark("boss core exposed")
	_timers.z = minf(_timers.z, 0.9)
	var at := to_global(CORE_OFFSET)
	Sound.play_at("explosion_big", at)
	_flash(at, CORE_FLASH_COLOR, 10.0, 0.25)
	if _shell:
		_shell.visible = false
		_core_rings.visible = true

func _die() -> void:
	phase = Phase.DEAD
	if Net.thin_server: Net.thin_server.record_boss_kill()
	Perf.mark("boss defeated")
	Juice.shake(1.0)
	Juice.duck_music(-12.0, 2.5)
	Juice.hit_stop(120.0)
	Sound.play_at("explosion_big", global_position)
	Sound.play("explosion_big", -2.0, 0.8)
	Sound.play("reel_land", -4.0, 1.3)
	for k: int in 6: GameManager.spawn_cloud(global_position + Vector3(randf_range(-5, 5), randf_range(-3, 1), randf_range(-5, 5)), 0.0, 3.5)
	defeated.emit()
	GameManager.boss_defeated()
	if Net.is_online(): Net.rpc_to_run(_died, [])
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 1.5)
	t.tween_callback(queue_free)

func _living_players() -> Array[Player]:
	var out: Array[Player] = []
	for p: Player in GameManager.players():
		if p.state == "ok": out.append(p)
	return out

func _follow_focus(delta: float) -> void:
	var valid := is_instance_valid(_focus) and _focus.state == "ok" and _focus_left > 0.0
	if not valid:
		_focus_left = 10.0
		var alive := _living_players()
		var n := maxi(1, alive.size())
		var idx: int = [randi() % n, (alive.find(_focus) + 1) % n][int(_focus in alive)]
		_focus = alive[idx] if not alive.is_empty() else null
	if _focus == null:
		_velocity = _velocity.move_toward(Vector3.ZERO, 4.5 * delta)
		_center += _velocity * delta
		return
	var ppos := Vector3(_focus.global_position.x, 0.0, _focus.global_position.z)
	var home := Vector3(_anchor.x, 0.0, _anchor.z)
	var want := _exposed_goal(ppos, home) if phase == Phase.EXPOSED else ppos
	var to_want := home + (want - home).limit_length(leash) - _center
	var dist := to_want.length()
	_focus_left -= delta * float(dist < 8.0)
	_velocity = _velocity.move_toward(to_want.normalized() * minf(follow_speed * 1.6, dist * 0.7) * float(dist > 0.01), 4.5 * delta)
	_center += _velocity * delta

func _exposed_goal(ppos: Vector3, home: Vector3) -> Vector3:
	var away := ppos.direction_to(_center)
	if away.is_zero_approx(): away = [Vector3.BACK, ppos.direction_to(home)][int(ppos != home)]
	var want := ppos + away * 18.0
	if int(want.distance_to(home) > leash) * int(ppos.distance_to(home) > leash - 18.0) == 1:
		var tangent := home.direction_to(ppos).cross(Vector3.UP)
		return ppos + tangent * (1.0 - 2.0 * float(tangent.dot(away) < 0.0)) * 18.0
	return want

@rpc("authority", "call_remote", "reliable")
func _sync(pos: Vector3, parts: Array, sacs: int, burn: float, orbit: float) -> void:
	if Net.is_host(): return
	_net_orbit = fposmod(orbit, TAU)
	if _net_pos == Vector3.INF or global_position.distance_to(pos) > 25.0: global_position = pos
	_net_pos = pos
	for i: int in mini(parts.size(), part_health.size()):
		part_health[i] = float(parts[i])
		if i < 3 and part_health[i] <= 0.0:
			var part := _parts[i] as StaticBody3D
			part.visible = false
			part.collision_layer = 0
	sacs_left = sacs
	_burn_left = burn
	if phase != Phase.DEAD: phase = [Phase.SHIELDED, Phase.EXPOSED][int(sacs == 0)]
	if _shell:
		_shell.visible = sacs > 0
		_core_rings.visible = sacs == 0

@rpc("authority", "call_remote", "reliable")
func _died() -> void:
	if Net.is_host(): return
	phase = Phase.DEAD
	Sound.play_at("explosion_big", global_position)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 1.5)
	t.tween_callback(queue_free)

func _fire_at_player() -> void:
	var alive := _living_players()
	if alive.is_empty(): return
	var exposed := alive.filter(func(p: Player) -> bool: return p.exposed)
	var target := ([alive, exposed][int(not exposed.is_empty())]).pick_random() as Player
	var start := global_position + Vector3.DOWN * 3.0
	var aim := target.global_position
	if phase != Phase.EXPOSED:
		for k: int in 1 + (3 - sacs_left):
			var sp := lerpf(1.8, 2.6, float(k > 0))
			GameManager.spawn_spore(start, aim + Vector3(randf_range(-sp, sp), 0.0, randf_range(-sp, sp)), 1.45, 11.0, true, self)
		return
	var toward := Vector3(aim.x - global_position.x, 0.0, aim.z - global_position.z)
	toward = [Vector3.FORWARD, toward.normalized()][int(toward.length_squared() > 0.01)]
	var across := toward.cross(Vector3.UP)
	var travel := Vector3(target.velocity.x, 0.0, target.velocity.z)
	var along: Vector3 = [toward, travel.normalized()][int(travel.length_squared() > 1.0)]
	var ang := atan2(toward.z, toward.x)
	var salvos: Array[Array] = [
		[Vector4(0, 0, 0, 1.15), Vector4(cos(ang) * 4.2, 0, sin(ang) * 4.2, 1.45), Vector4(cos(ang + TAU / 3.0) * 4.2, 0, sin(ang + TAU / 3.0) * 4.2, 1.45), Vector4(cos(ang + 2.0 * TAU / 3.0) * 4.2, 0, sin(ang + 2.0 * TAU / 3.0) * 4.2, 1.45)],
		[Vector4(across.x * -6.6, 0, across.z * -6.6, 1.05), Vector4(across.x * -2.2, 0, across.z * -2.2, 1.23), Vector4(across.x * 2.2, 0, across.z * 2.2, 1.41), Vector4(across.x * 6.6, 0, across.z * 6.6, 1.59)],
		[Vector4(0, 0, 0, 1.05), Vector4(along.x * 4.0, 0, along.z * 4.0, 1.3), Vector4(along.x * 7.5, 0, along.z * 7.5, 1.55)],
	]
	var pattern := salvos[_salvo]
	for idx: int in pattern.size():
		var s: Vector4 = pattern[idx]
		GameManager.spawn_spore(start, aim + Vector3(s.x, 0.0, s.z), s.w, 13.0, int(_salvo == Salvo.SQUALL) * int(idx == 0) == 0, self)
	_salvo = ((_salvo + 1) % 3) as Salvo

func _summon() -> void:
	var spawner := get_parent() as EnemySpawner
	if spawner == null or spawner.alive_count() > spawner.alive_cap() * 0.5: return
	var second := [spawner.drip_scene, spawner.mister_scene][int(phase == Phase.EXPOSED)] as PackedScene
	for scene: PackedScene in [spawner.mister_scene, second, spawner.gutter_scene]:
		if scene != null: spawner.spawn(scene)
