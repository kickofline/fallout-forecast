extends Node3D
## Boss_Cumulus (wave 5): a bloated spore cloud over the district that makes its
## own Acid Storm.
## - Three glowing sacs. Each one destroyed lowers storm_intensity a step
##   (1.0 -> 0.8 -> 0.55 -> 0.35). Cumulus descends as clearance allows.
## - With all sacs gone the core's shell breaks and it can be killed.
## - It heals while rain falls on it (faster the harder it rains), unless a
##   Flare Gun flare burned near it in the last few seconds.
## - Lobs spores and calls in Misters, Drips, and Gutters. The exposed core
##   backs off and cycles through faster, marked salvos.
## Host runs all of it; the parts are built the same way on every peer.

signal defeated

const BossPart := preload("res://enemies/boss/boss_part.gd")
const StormArt := preload("res://enemies/boss/fx/storm_art.gd")
const StormColossus := preload("res://enemies/boss/fx/storm_colossus.gd")
const CORE_OFFSET := Vector3(0.0, -1.8, 0.0)
const BOSS_SCALE := 1.42
const STORM_STEPS := [0.8, 0.55, 0.35]

@export var sac_health := 540.0
@export var core_health := 1400.0
@export var heal_per_second := 18.0
@export var spore_interval := 1.9
@export var summon_interval := 10.5
@export var drift_radius := 10.0
## Cumulus hunts: it drifts to hang roughly above a player (offset by
## HOVER_OFFSET so it isn't straight overhead). In co-op it moves on to the
## next player after hanging FOCUS_TIME s over the current one; travel time
## does not count. It eases up to FOLLOW_SPEED * CATCH_UP when far away, slows
## as it arrives, and never strays more than LEASH m from the boss_anchor.
@export var follow_speed := 8.2
@export var hover_offset := 5.0
@export var leash := 150.0
const FOCUS_TIME := 10.0
const CATCH_UP := 1.6
const ACCEL := 4.5
const ARRIVED := 8.0
const CORE_STANDOFF := 18.0
const CORE_DRIFT := 5.4
const CORE_ATTACK_INTERVAL := 1.35
const MIN_FLIGHT_HEIGHT := 12.5
const BODY_CLEARANCE := 6.5
const SHIELDED_RADIUS := 13.0
const EXPOSED_RADIUS := 8.0
const FLIGHT_LOOKAHEAD := 3.0
const CLIMB_SPEED := 12.0
@export var drop_per_sac := 4.0

var part_health: Array[float] = [0.0, 0.0, 0.0, 0.0]  # sacs 0-2, core 3
var part_max: Array[float] = [0.0, 0.0, 0.0, 0.0]
var sacs_left := 3
var dead := false
var preview_only := false

var _anchor := Vector3.ZERO
var _height := 0.0
var _orbit_radius := 0.0
var _drift_angle := 0.0
var _t := 0.0
## Sac orbit angle (radians). Integrated so it never jumps when a sac pops.
## The host's value rides _sync; clients ease toward it, so the sacs they
## shoot at sit where the host (and its lag compensation) has them.
var _orbit_angle := 0.0
## Client: the host's orbit angle from the last _sync, advanced locally.
var _net_orbit := NAN
var _burn_left := 0.0
var _net_left := 0.0
var _spore_timer := 3.0
var _core_pattern := 0
var _summon_timer := 8.0
var _parts: Array[Node] = []
var _sac_halos: Array[MeshInstance3D] = []
var _shell: MeshInstance3D
var _body: Node3D
var _cloud_material: StandardMaterial3D
var _sac_material: StandardMaterial3D
var _core_material: StandardMaterial3D
var _core_rings: Node3D
var _storm_crown_outer: MeshInstance3D
var _storm_crown_inner: MeshInstance3D
var _entrance_left := 1.8
var _center := Vector3.ZERO
var _focus: Node3D
var _focus_left := 0.0
var _velocity := Vector3.ZERO
var _net_pos := Vector3.INF
var _flight_shape: BoxShape3D
var _flight_query: PhysicsShapeQueryParameters3D
static var _cloud_mesh: ArrayMesh
static var _part_meshes: Dictionary[float, SphereMesh] = {}
static var _rings: Dictionary[float, TorusMesh] = {}


func _ready() -> void:
	if preview_only:
		_build()
		if _core_rings:
			_core_rings.visible = true
		for part: StaticBody3D in _parts:
			part.remove_from_group("boss_parts")
			part.collision_layer = 0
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
	var scale_hp := GameManager.enemy_health_scale() if GameManager.has_method("enemy_health_scale") else 1.0
	for i in 3:
		part_max[i] = sac_health * scale_hp
	part_max[3] = core_health * scale_hp
	part_health = part_max.duplicate()
	_build()
	scale = Vector3.ONE * 0.15
	create_tween().tween_property(self, "scale", Vector3.ONE * BOSS_SCALE, 1.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if Net.is_host():
		WeatherManager.strike_lightning()


func _build() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	var visible_client := StormArt.visible_client()
	var desktop := StormArt.desktop()
	if visible_client and not desktop:
		_build_compatibility_body()
	for i in 3:
		var a := TAU * i / 3.0
		_parts.append(_make_part("Sac%d" % i, i, 1.7, Vector3(cos(a) * 5.0, -1.2, sin(a) * 5.0), _sac_material))
	var core := _make_part("Core", 3, 2.2, CORE_OFFSET, _core_material)
	_parts.append(core)
	if not visible_client:
		return
	_core_rings = Node3D.new()
	_core_rings.visible = false
	core.add_child(_core_rings)
	_shell = MeshInstance3D.new()
	_shell.position = CORE_OFFSET
	add_child(_shell)
	if desktop:
		var fx := StormColossus.new()
		add_child(fx)
		fx.build(self, _body, _parts, _shell, _core_rings, preview_only)
	else:
		_build_compatibility_parts()


func _build_compatibility_body() -> void:
	_cloud_material = StandardMaterial3D.new()
	_cloud_material.albedo_color = Color(0.36, 0.48, 0.28)
	_cloud_material.roughness = 1.0
	_cloud_material.disable_fog = true
	_cloud_material.emission_enabled = true
	_cloud_material.emission = Color(0.16, 0.28, 0.1)
	_cloud_material.emission_energy_multiplier = 1.6
	if _cloud_mesh == null:
		_cloud_mesh = _build_cloud_mesh()
	var cloud := MeshInstance3D.new()
	cloud.mesh = _cloud_mesh
	cloud.material_override = _cloud_material
	_body.add_child(cloud)

	var outer_crown_mat := StandardMaterial3D.new()
	outer_crown_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outer_crown_mat.albedo_color = Color(1.0, 0.2, 0.36)
	outer_crown_mat.emission_enabled = true
	outer_crown_mat.emission = Color(1.0, 0.16, 0.34)
	outer_crown_mat.emission_energy_multiplier = 2.8
	_storm_crown_outer = MeshInstance3D.new()
	_storm_crown_outer.mesh = _ring_mesh(6.4, 6.95)
	_storm_crown_outer.position = Vector3(0.0, 0.9, 0.0)
	_storm_crown_outer.rotation = Vector3(0.22, 0.0, -0.18)
	_storm_crown_outer.material_override = outer_crown_mat
	_body.add_child(_storm_crown_outer)

	var inner_crown_mat := StandardMaterial3D.new()
	inner_crown_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inner_crown_mat.albedo_color = Color(0.78, 1.0, 0.24)
	inner_crown_mat.emission_enabled = true
	inner_crown_mat.emission = Color(0.7, 1.0, 0.18)
	inner_crown_mat.emission_energy_multiplier = 2.4
	_storm_crown_inner = MeshInstance3D.new()
	_storm_crown_inner.mesh = _ring_mesh(5.1, 5.55)
	_storm_crown_inner.position = Vector3(0.0, 1.15, 0.0)
	_storm_crown_inner.rotation = Vector3(-0.26, 0.35, 0.2)
	_storm_crown_inner.material_override = inner_crown_mat
	_body.add_child(_storm_crown_inner)

	_sac_material = StandardMaterial3D.new()
	_sac_material.albedo_color = Color(0.85, 1.0, 0.3)
	_sac_material.emission_enabled = true
	_sac_material.emission = Color(0.6, 1.0, 0.2)
	_sac_material.emission_energy_multiplier = 2.8
	_core_material = StandardMaterial3D.new()
	_core_material.albedo_color = Color(1.0, 0.3, 0.6)
	_core_material.emission_enabled = true
	_core_material.emission = Color(1.0, 0.2, 0.5)
	_core_material.emission_energy_multiplier = 2.2


func _build_compatibility_parts() -> void:
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.albedo_color = Color(0.82, 1.0, 0.32, 0.82)
	for i in 3:
		var halo := MeshInstance3D.new()
		halo.mesh = _ring_mesh(2.05, 2.32)
		halo.material_override = halo_mat
		_parts[i].add_child(halo)
		_sac_halos.append(halo)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color("#ff5689")
	ring_mat.emission_enabled = true
	ring_mat.emission = Color("#ff3868")
	ring_mat.emission_energy_multiplier = 2.8
	for ring_spec in [
		[2.75, 3.0, Vector3(0.4, 0, 0.2)],
		[2.75, 3.0, Vector3(-0.5, 0.3, 0.7)],
		[3.35, 3.68, Vector3(0.15, 0.6, -0.55)],
		[3.9, 4.22, Vector3(-0.35, -0.4, 0.25)],
	]:
		var rmesh := MeshInstance3D.new()
		rmesh.mesh = _ring_mesh(float(ring_spec[0]), float(ring_spec[1]))
		rmesh.rotation = ring_spec[2]
		rmesh.material_override = ring_mat
		_core_rings.add_child(rmesh)

	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Color(0.5, 0.7, 0.4, 0.58)
	shell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shell.mesh = _part_mesh(2.85)
	_shell.material_override = shell_mat


func _make_part(part_name: String, i: int, radius: float, pos: Vector3, material: Material) -> Node:
	var body := StaticBody3D.new()
	body.name = part_name
	body.set_script(BossPart)
	body.position = pos
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	cs.shape = sphere
	body.add_child(cs)
	if material:
		var m := MeshInstance3D.new()
		m.mesh = _part_mesh(radius)
		m.material_override = material
		body.add_child(m)
	add_child(body)
	body.boss = self
	body.index = i
	return body


static func _build_cloud_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var geometry := SurfaceTool.new()
	for i in 9:
		var sphere := SphereMesh.new()
		var radius := rng.randf_range(2.6, 4.2)
		sphere.radius = radius
		sphere.height = radius * 1.6
		sphere.radial_segments = 10
		sphere.rings = 6
		var point := Vector3(rng.randf_range(-4, 4), rng.randf_range(0.5, 2.5), rng.randf_range(-4, 4))
		geometry.append_from(sphere, 0, Transform3D(Basis.IDENTITY, point))
	return geometry.commit()


static func _part_mesh(radius: float) -> SphereMesh:
	if not _part_meshes.has(radius):
		var sphere := SphereMesh.new()
		sphere.radial_segments = 12
		sphere.rings = 6
		sphere.radius = radius
		sphere.height = radius * 2.0
		_part_meshes[radius] = sphere
	return _part_meshes[radius]


static func _ring_mesh(inner: float, outer: float) -> TorusMesh:
	if not _rings.has(outer):
		var ring := TorusMesh.new()
		ring.rings = 24
		ring.ring_segments = 6
		ring.inner_radius = inner
		ring.outer_radius = outer
		_rings[outer] = ring
	return _rings[outer]


func _process(delta: float) -> void:
	_t += delta
	var orbit_rate := 0.55 + 0.22 * (3 - sacs_left)
	_orbit_angle = fposmod(_orbit_angle + delta * orbit_rate, TAU)
	if not Net.is_host() and not is_nan(_net_orbit):
		_net_orbit = fposmod(_net_orbit + delta * orbit_rate, TAU)
		var orbit_error := wrapf(_net_orbit - _orbit_angle, -PI, PI)
		_orbit_angle += orbit_error if absf(orbit_error) > 0.6 else orbit_error * minf(1.0, delta * 6.0)
	var sac_orbit := _orbit_angle
	for i in mini(3, _parts.size()):
		var sac := _parts[i] as Node3D
		if is_instance_valid(sac) and sac.visible:
			var a := TAU * i / 3.0 + sac_orbit
			sac.position = Vector3(cos(a) * 5.0, -1.2, sin(a) * 5.0)
	if _cloud_material:
		_animate_compatibility(delta)
	# Clients only draw it: position, part health and the burn timer ride one
	# unreliable packet ten times a second, the kill is sent reliably below.
	if Net.is_host() and Net.is_online():
		_net_left -= delta
		if _net_left <= 0.0:
			_net_left = 0.1
			Net.rpc_to_run(_sync, [global_position, part_health, sacs_left, _burn_left, _orbit_angle])
	if not Net.is_host():
		# Ease toward the last synced position so the 10 Hz updates glide.
		if _net_pos != Vector3.INF and not dead:
			global_position = global_position.lerp(_net_pos, 1.0 - exp(-10.0 * delta))
		return
	if dead or preview_only:
		return
	if Net.is_online():
		for part in _parts:
			part.record_position()
	# Rain heals it, unless a flare is burning nearby.
	_burn_left -= delta
	if _burn_left <= 0.0:
		var heal := heal_per_second * WeatherManager.storm_intensity * delta
		for i in 4:
			if part_health[i] > 0.0:
				part_health[i] = minf(part_health[i] + heal, part_max[i])
	_spore_timer -= delta
	if _spore_timer <= 0.0:
		_spore_timer = CORE_ATTACK_INTERVAL if core_exposed() else maxf(1.35, spore_interval - 0.22 * (3 - sacs_left))
		_fire_at_player()
	_summon_timer -= delta
	if _summon_timer <= 0.0:
		_summon_timer = summon_interval
		_summon()


func _physics_process(delta: float) -> void:
	if _flight_query == null or dead:
		return
	_entrance_left = maxf(0.0, _entrance_left - delta)
	_follow_focus(delta)
	var exposed := core_exposed()
	_orbit_radius = move_toward(_orbit_radius, CORE_DRIFT if exposed else hover_offset, delta * 3.0)
	_drift_angle = fposmod(_drift_angle + delta * (0.85 if exposed else 0.35), TAU)
	var drift := Vector3(cos(_drift_angle), 0.0, sin(_drift_angle)) * _orbit_radius
	var destination := _center + drift
	var start := Vector3(global_position.x, 0.0, global_position.z)
	var bob := sin(_t * 0.8) * 0.6
	var clearance := _flight_floor(start, destination, EXPOSED_RADIUS if exposed else SHIELDED_RADIUS)
	var preferred := maxf(_anchor.y - drop_per_sac * (3 - sacs_left), MIN_FLIGHT_HEIGHT)
	var goal := maxf(preferred, clearance + 0.6)
	var descent := 10.0 if _entrance_left > 0.0 else 2.2
	_height = move_toward(_height, goal, delta * (CLIMB_SPEED if goal > _height else descent))
	if _height + bob < clearance:
		# Wait above the current footprint until the body can cross the roof.
		destination = start
		_center = start - drift
	global_position = destination + Vector3.UP * (_height + bob)


func _flight_floor(start: Vector3, destination: Vector3, radius: float) -> float:
	var motion := destination - start
	var end := destination + motion.normalized() * FLIGHT_LOOKAHEAD
	var span := end - start
	var middle := (start + end) * 0.5
	# Cast down over the whole movement corridor. This catches narrow walls,
	# roof edges and overhangs anywhere inside the cloud's footprint.
	_flight_shape.size = Vector3(radius * 2.0 + absf(span.x), 0.2, radius * 2.0 + absf(span.z))
	var top := _anchor.y + 64.0
	_flight_query.transform.origin = Vector3(middle.x, top, middle.z)
	_flight_query.motion = Vector3.DOWN * (top + 12.0)
	var hit := get_world_3d().direct_space_state.cast_motion(_flight_query)
	var roof := top + _flight_query.motion.y * hit[0]
	return roof + BODY_CLEARANCE


func _animate_compatibility(delta: float) -> void:
	_body.rotation.y += delta * 0.15
	if _storm_crown_outer:
		_storm_crown_outer.rotation.y -= delta * 1.15
		_storm_crown_outer.rotation.z = -0.18 + sin(_t * 1.4) * 0.1
	if _storm_crown_inner:
		_storm_crown_inner.rotation.y += delta * 1.55
		_storm_crown_inner.rotation.x = -0.26 + cos(_t * 1.7) * 0.1
	var pulse := 0.0 if Settings.reduced_flash else 1.0
	_sac_material.emission_energy_multiplier = 2.6 + sin(_t * 5.0) * 1.3 * pulse
	for i in _sac_halos.size():
		var halo := _sac_halos[i]
		if is_instance_valid(halo):
			halo.rotation.x += delta * 1.4
			halo.rotation.y += delta * 1.9
			var s := 1.0 + 0.12 * pulse * sin(_t * 5.0 + i * 2.1)
			halo.scale = Vector3.ONE * s
	if _core_rings and _core_rings.visible:
		_core_rings.rotation.y += delta * 2.2
		_core_rings.rotation.x += delta * 1.1
		_core_material.emission_energy_multiplier = 3.2 + sin(_t * 7.5) * 1.5 * pulse
	_cloud_material.emission = Color(0.75, 0.3, 0.1) if is_burning() else Color(0.16, 0.28, 0.1)


## A flare burning near the boss stops its healing for a moment.
func burn(seconds: float) -> void:
	_burn_left = maxf(_burn_left, seconds)


func is_burning() -> bool:
	return _burn_left > 0.0


func core_exposed() -> bool:
	return sacs_left == 0


var _last_deflect_ms := 0


func damage_part(i: int, amount: float, source: Node, point := Vector3.INF) -> void:
	if not Net.is_host() or dead or part_health[i] <= 0.0:
		return
	var at: Vector3 = point if point != Vector3.INF else (_parts[i] as Node3D).global_position
	var shooter := is_instance_valid(source) and source.is_in_group("players")
	if i == 3 and not core_exposed():
		# Shielded core: metallic deflect so players know to pop the sacs first.
		if shooter and Time.get_ticks_msec() - _last_deflect_ms > 90:
			_last_deflect_ms = Time.get_ticks_msec()
			var away := Vector3.UP
			if source is Node3D:
				away = ((source as Node3D).global_position - at).normalized()
			ShotFX.sparks(get_parent(), at, away, 6)
			Sound.play_at("lever", at, -6.0, 1.8)
		return
	var before := part_health[i]
	part_health[i] = maxf(part_health[i] - amount, 0.0)
	# Hit marker and stacked number on the shooter's screen, host or client
	# (Player.notify_hit). Ids from 900000 keep boss parts apart from enemies.
	if shooter and source.has_method("notify_hit"):
		source.notify_hit(part_health[i] <= 0.0, false, at, ceili(before - part_health[i]), 900000 + i)
	if part_health[i] <= 0.0:
		if i < 3:
			_pop_sac(i)
		else:
			GameManager.achievement_event("boss_core", source)
			_die()


func total_fraction() -> float:
	var now := 0.0
	var full := 0.0
	for i in 4:
		now += part_health[i]
		full += part_max[i]
	return now / full


func _pop_sac(i: int) -> void:
	Juice.shake(0.8)
	Juice.duck_music(-6.0, 1.0)
	sacs_left -= 1
	var part: Node3D = _parts[i]
	Sound.play_at("explosion", part.global_position)
	# Sac shatter: a wet low burst plus a rising reel tick per sac popped.
	Sound.play("spore_burst", -4.0, 0.6)
	Sound.play("reel_land", -8.0, 0.9 + 0.15 * (3 - sacs_left))
	if StormArt.visible_client() and not Settings.reduced_flash:
		ShotFX.flash(get_parent(), part.global_position, Color(0.8, 1.0, 0.3), 8.0, 0.18)
	GameManager.spawn_cloud(part.global_position, 10.0, 4.0)
	Perf.mark("boss sac broken (%d left)" % sacs_left)
	part.visible = false
	part.collision_layer = 0
	WeatherManager.set_intensity_override(STORM_STEPS[2 - sacs_left])
	# Retaliation burst: 3-glob acid ring, ambient lightning flash, and reinforcement summon.
	var players := get_tree().get_nodes_in_group("players").filter(func(p): return p.get("state") == "ok")
	if not players.is_empty():
		var target: Node3D = players.pick_random()
		var base_angle := randf() * TAU
		for k in 3:
			var a := base_angle + TAU * k / 3.0
			var aim := target.global_position + Vector3(cos(a) * 3.8, 0.0, sin(a) * 3.8)
			GameManager.spawn_spore(part.global_position, aim, 1.35, 12.0, true, self)
	if WeatherManager.has_method("strike_ambient_lightning"):
		WeatherManager.call("strike_ambient_lightning")
	else:
		WeatherManager.strike_lightning()
	_summon()
	if sacs_left == 0:
		_shatter_shell()


func _shatter_shell() -> void:
	Perf.mark("boss core exposed")
	_spore_timer = minf(_spore_timer, 0.9)
	var at := to_global(CORE_OFFSET)
	Sound.play_at("explosion_big", at)
	if StormArt.visible_client() and not Settings.reduced_flash:
		ShotFX.flash(get_parent(), at, Color("#ff5689"), 10.0, 0.25)
	if _shell:
		_shell.visible = false
	if _core_rings:
		_core_rings.visible = true



func _die() -> void:
	if Net.thin_server:
		Net.thin_server.record_boss_kill()
	Perf.mark("boss defeated")
	Juice.shake(1.0)
	Juice.duck_music(-12.0, 2.5)
	Juice.hit_stop(120.0)
	Sound.play_at("explosion_big", global_position)
	# Final kill punctuation: a full-mix boom and the jackpot sting.
	Sound.play("explosion_big", -2.0, 0.8)
	Sound.play("reel_land", -4.0, 1.3)
	dead = true
	for k in 6:
		GameManager.spawn_cloud(global_position + Vector3(randf_range(-5, 5), randf_range(-3, 1), randf_range(-5, 5)), 0.0, 3.5)
	defeated.emit()
	GameManager.boss_defeated()
	if Net.is_online():
		Net.rpc_to_run(_died, [])
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 1.5)
	t.tween_callback(queue_free)


## Host: pick a player to hang over (rotating in co-op) and glide the hover
## center toward them, leashed to the boss anchor.
func _follow_focus(delta: float) -> void:
	if _focus == null or not is_instance_valid(_focus) or str(_focus.get("state")) != "ok" or _focus_left <= 0.0:
		_focus_left = FOCUS_TIME
		var alive: Array = GameManager.players().filter(func(p): return p is Node3D and str(p.get("state")) == "ok")
		if alive.is_empty():
			_focus = null
		else:
			var index := (alive.find(_focus) + 1) % alive.size() if _focus in alive else randi() % alive.size()
			_focus = alive[index] as Node3D
	if _focus == null or _entrance_left > 0.0:
		_velocity = _velocity.move_toward(Vector3.ZERO, ACCEL * delta)
		_center += _velocity * delta
		return
	var player_pos := Vector3(_focus.global_position.x, 0.0, _focus.global_position.z)
	var want := player_pos
	var home := Vector3(_anchor.x, 0.0, _anchor.z)
	if core_exposed():
		var away := player_pos.direction_to(_center)
		if away.is_zero_approx():
			away = player_pos.direction_to(home) if player_pos != home else Vector3.BACK
		want += away * CORE_STANDOFF
		# Strafe along the leash when retreating straight back would pin Cumulus.
		if want.distance_to(home) > leash and player_pos.distance_to(home) > leash - CORE_STANDOFF:
			var tangent := home.direction_to(player_pos).cross(Vector3.UP)
			if tangent.dot(away) < 0.0:
				tangent = -tangent
			want = player_pos + tangent * CORE_STANDOFF
	want = home + (want - home).limit_length(leash)
	var to_want := want - _center
	var distance := to_want.length()
	# Count time spent in attack position toward switching focus.
	if distance < ARRIVED:
		_focus_left -= delta
	# Cruise fast when far, ease off over the last stretch so it settles in
	# instead of overshooting.
	var speed := minf(follow_speed * CATCH_UP, distance * 0.7)
	var desired := to_want / distance * speed if distance > 0.01 else Vector3.ZERO
	_velocity = _velocity.move_toward(desired, ACCEL * delta)
	_center += _velocity * delta


@rpc("authority", "call_remote", "reliable")
func _sync(pos: Vector3, parts: Array, sacs: int, burn: float, orbit: float) -> void:
	if Net.is_host():
		return
	_net_orbit = fposmod(orbit, TAU)
	if _net_pos == Vector3.INF or global_position.distance_to(pos) > 25.0:
		global_position = pos
	_net_pos = pos
	for i in mini(parts.size(), part_health.size()):
		part_health[i] = float(parts[i])
		if i < 3 and part_health[i] <= 0.0 and i < _parts.size():
			var part := _parts[i] as Node3D
			if part:
				part.visible = false
				part.collision_layer = 0
	sacs_left = sacs
	_burn_left = burn
	if _shell:
		_shell.visible = sacs > 0
	if _core_rings:
		_core_rings.visible = sacs == 0


@rpc("authority", "call_remote", "reliable")
func _died() -> void:
	if Net.is_host():
		return
	dead = true
	Sound.play_at("explosion_big", global_position)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 1.5)
	t.tween_callback(queue_free)


func _fire_at_player() -> void:
	var players := get_tree().get_nodes_in_group("players").filter(func(p): return p.get("state") == "ok")
	if players.is_empty():
		return
	var exposed := players.filter(func(p): return p.get("exposed") != false)
	var target: Node3D = (exposed if not exposed.is_empty() else players).pick_random()
	var start := global_position + Vector3.DOWN * 3.0
	var aim := target.global_position
	if not core_exposed():
		var count := 1 + (3 - sacs_left)
		for k in count:
			var spread := Vector3(randf_range(-2.6, 2.6), 0.0, randf_range(-2.6, 2.6)) if k > 0 else Vector3(randf_range(-1.8, 1.8), 0.0, randf_range(-1.8, 1.8))
			GameManager.spawn_spore(start, aim + spread, 1.45, 11.0, true, self)
		return
	var toward_player := aim - global_position
	toward_player.y = 0.0
	toward_player = toward_player.normalized() if toward_player.length_squared() > 0.01 else Vector3.FORWARD
	var across := toward_player.cross(Vector3.UP)
	match _core_pattern:
		0:
			# Downburst Ring: center acid glob + 3 surrounding triangle acid globs.
			GameManager.spawn_spore(start, aim, 1.15, 13.0, true, self)
			var base_angle := atan2(toward_player.z, toward_player.x)
			for k in 3:
				var a := base_angle + TAU * k / 3.0
				var offset := Vector3(cos(a) * 4.2, 0.0, sin(a) * 4.2)
				GameManager.spawn_spore(start, aim + offset, 1.45, 13.0, true, self)
		1:
			# Crosswind Barrage: 4 staggered globs across the firing lane.
			for step in 4:
				GameManager.spawn_spore(start, aim + across * ((step - 1.5) * 4.4), 1.05 + step * 0.18, 13.0, true, self)
		2:
			# Predictive Squall: direct glob + 2 predictive acid lead globs along target velocity.
			var travel := (target as CharacterBody3D).velocity if target is CharacterBody3D else Vector3.ZERO
			travel.y = 0.0
			var along := travel.normalized() if travel.length_squared() > 1.0 else toward_player
			GameManager.spawn_spore(start, aim, 1.05, 13.0, false, self)
			GameManager.spawn_spore(start, aim + along * 4.0, 1.3, 13.0, true, self)
			GameManager.spawn_spore(start, aim + along * 7.5, 1.55, 13.0, true, self)
	_core_pattern = (_core_pattern + 1) % 3


func _summon() -> void:
	var spawner := get_parent()
	if spawner == null or not spawner.has_method("spawn"):
		return
	# Already crowded: skip this call-in so the squad gets room to hit the sacs.
	if spawner.has_method("alive_cap") and spawner.alive_count() > spawner.alive_cap() * 0.5:
		return
	var scenes: Array[PackedScene] = [
		spawner.mister_scene,
		spawner.mister_scene if core_exposed() else spawner.drip_scene,
		spawner.gutter_scene,
	]
	for scene in scenes:
		if scene != null:
			spawner.spawn(scene)
