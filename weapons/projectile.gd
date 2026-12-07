class_name WeaponProjectile
extends Node3D
## Host moves, deploys, and expires effects; replicas render host events.

const SporeCloudScript := preload("res://enemies/mister/spore_cloud.gd")
const PuddleScript := preload("res://weather/puddle.gd")
const BossPartScript := preload("res://enemies/boss/boss_part.gd")
const Kind := WeaponData.Kind
const Mech := WeaponData.Mechanic
enum DomeWarning { NONE, STEADY, PULSE }
enum Role { FRAG, ROCKET, DOME, UMBRELLA, FLARE, BLEACH, BAIT, SANDBAG, ROD, DISRUPTOR }
enum { F_BODY = 1, F_KEEP_VIS = 2, F_HEMI = 4, F_LIGHT = 8, F_FX = 16, F_ZONE = 32 }
const DOME_PULSE_PERIOD := 0.60
const DOME_WARNING_TIME := 1.80
const DOME_WARNING_COLOR := Color("ffc365")
const ROD_ARC_COLOR := Color(0.62, 0.95, 1.0)
const LIFT: Dictionary[Kind, float] = {Kind.GRENADE: 3.0, Kind.FLARE: 3.0}
const REPAIR_RATE: Dictionary[Role, float] = {Role.UMBRELLA: 0.625, Role.BLEACH: 2.6}
const ALL_GROUPS: PackedStringArray = ["active_flares", "dry_weapon_zones", "repair_weapon_zones", "enemy_lures", "sandbag_walls", "lightning_rods"]
const ROLE_GROUPS: Dictionary[Role, PackedStringArray] = {Role.DOME: ["active_flares"], Role.UMBRELLA: ["active_flares", "repair_weapon_zones"], Role.BLEACH: ["repair_weapon_zones"], Role.FLARE: ["dry_weapon_zones"], Role.SANDBAG: ["sandbag_walls"], Role.ROD: ["lightning_rods"]}
const ROLE_FLAGS: Dictionary[Role, int] = {Role.DOME: F_BODY | F_HEMI | F_LIGHT | F_ZONE, Role.UMBRELLA: F_BODY | F_ZONE, Role.SANDBAG: F_BODY, Role.FLARE: F_KEEP_VIS | F_LIGHT | F_FX | F_ZONE, Role.BLEACH: F_HEMI | F_FX | F_ZONE, Role.BAIT: F_KEEP_VIS, Role.ROD: F_KEEP_VIS, Role.DISRUPTOR: F_HEMI | F_ZONE}
const MECH_ROLES: Dictionary[Mech, Role] = {Mech.UMBRELLA: Role.UMBRELLA, Mech.BURN: Role.FLARE, Mech.BLEACH_BOMB: Role.BLEACH, Mech.BAIT_RADIO: Role.BAIT, Mech.SANDBAG: Role.SANDBAG, Mech.LIGHTNING_ROD: Role.ROD, Mech.SUPPRESS: Role.DISRUPTOR}
const KIND_ROLES: Dictionary[Kind, Role] = {Kind.ROCKET: Role.ROCKET, Kind.FLARE: Role.DOME}

var registry: RunLoot
var seq: int
var id: String
var data: WeaponData
var shooter: Node3D
var tier: int
var velocity: Vector3
var deployed := false
var left := 0.0
var yaw := 0.0
var age := 0.0
var _role := Role.FRAG
var _flags := 0
var _started_at: Vector3
var _replica_at: Vector3
var _exclude: Array[RID] = []
var _tick_left := 0.0
var _fx_tick_left := 0.0
var _body: Node3D
var _visual: Node3D
var _light: OmniLight3D
var _dome_rim: MeshInstance3D
var _dome_shell: MeshInstance3D
var _dome_replica_left := 0.0
var _dome_warning := DomeWarning.NONE
static var _ring: TorusMesh
static var _hemisphere: SphereMesh
static var _zone_mats: Dictionary[int, StandardMaterial3D] = {}

static func _resolve_role(w: WeaponData) -> Role:
	return MECH_ROLES.get(w.mechanic_kind(), KIND_ROLES.get(w.kind, Role.FRAG))
func configure(system: RunLoot, key: int, definition_id: String, at: Vector3, motion: Vector3, quality: int, source: Node3D) -> void:
	registry = system
	seq = key
	id = definition_id
	data = ItemCatalog.definition(id).weapon
	_role = _resolve_role(data)
	_flags = ROLE_FLAGS.get(_role, 0)
	shooter = source
	tier = quality
	_started_at = at
	_replica_at = at
	velocity = motion
	if source is CollisionObject3D: _exclude.append((source as CollisionObject3D).get_rid())
func _ready() -> void:
	global_position = _started_at
	set_process(false)
	if not Net.dedicated:
		_visual = ItemCatalog.projectile_model(id)
		add_child(_visual)
func _src() -> Player: return shooter as Player if is_instance_valid(shooter) else null
static func launch_velocity(weapon: WeaponData, dir: Vector3) -> Vector3: return dir * weapon.projectile_speed + Vector3.UP * LIFT.get(weapon.kind, 0.0)
static func gravity(weapon: WeaponData) -> float: return float(ProjectSettings.get_setting("physics/3d/default_gravity")) * weapon.projectile_gravity
static func flight_time(weapon: WeaponData) -> float: return [5.0, [weapon.effect_time, weapon.fuse][int(weapon.fuse > 0.0)]][int(weapon.kind == Kind.GRENADE)]
func snapshot() -> Array[Variant]: return [id, global_position, velocity, tier, deployed, left, yaw]
func sync_flight(at: Vector3, motion: Vector3) -> void:
	_replica_at = at
	velocity = motion
static func motion_hit(world: World3D, from: Vector3, to: Vector3, exclude: Array[RID]) -> Dictionary[String, Variant]:
	var hit: Dictionary[String, Variant] = {}
	hit.assign(world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, WeaponHolder.HIT_MASK, exclude)))
	return hit
static func bounce(weapon: WeaponData, hit: Dictionary[String, Variant], motion: Vector3, elapsed: float) -> Vector3:
	var n: Vector3 = hit["normal"]
	match weapon.kind:
		Kind.GRENADE: return motion.bounce(n) * 0.4
		Kind.FLARE:
			if int(n.y < 0.6) * int(elapsed < 3.0) * int(int(weapon.mechanic_kind() != Mech.BURN) + int(not WeaponCombat.is_damageable(hit["collider"])) > 0) == 1:
				return motion.bounce(n) * 0.35
		Kind.HITSCAN, Kind.ROCKET, Kind.PLACE, Kind.USE: pass
	return Vector3.ZERO

func _physics_process(delta: float) -> void:
	if not deployed:
		_step_flight(delta)
		return
	if not Net.is_host(): return
	if _role == Role.ROD:
		left -= delta
		if int(left <= 0.0) * int(not is_queued_for_deletion()) == 1:
			WeatherManager.strike_at(global_position)
			explode()
		return
	if _role == Role.DOME: _hold_out_enemies()
	if data.effect_time > 0.0:
		left -= delta
		if left <= 0.0:
			registry.effect_finished(seq, global_position, false)
			return
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = 0.25
		_tick_zone()
func _step_flight(delta: float) -> void:
	age += delta
	velocity.y -= gravity(data) * delta
	if not Net.is_host():
		_replica_at += velocity * delta
		global_position = global_position.lerp(_replica_at, clampf(delta * 18.0, 0.0, 1.0))
		return
	var next := global_position + velocity * delta
	var hit := motion_hit(get_world_3d(), global_position, next, _exclude)
	if hit.is_empty(): global_position = next
	elif _on_impact(hit): return
	if int(data.kind == Kind.GRENADE) * int(age >= flight_time(data)) == 1:
		if _role == Role.FRAG: explode()
		else:
			deploy(global_position, data.effect_time, yaw)
			registry.effect_deployed(seq, global_position, data.effect_time, yaw)
	elif age > 5.0: registry.effect_finished(seq, global_position, false)
func _on_impact(hit: Dictionary[String, Variant]) -> bool:
	global_position = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.07
	velocity = bounce(data, hit, velocity, age)
	if data.kind == Kind.ROCKET:
		explode()
		return true
	if int(data.kind != Kind.FLARE) + int(velocity != Vector3.ZERO) > 0: return false
	var target: Node = hit["collider"] as Node
	if int(data.mechanic_kind() == Mech.BURN) * int(WeaponCombat.is_damageable(target)) == 1:
		var src := _src()
		var sc := ItemCatalog.damage_scale(tier)
		_deal_damage(target, data.damage * sc, src)
		if target is EnemyBase: (target as EnemyBase).ignite(3.0, 18.0 * sc, src)
	deploy(global_position, data.effect_time, yaw)
	registry.effect_deployed(seq, global_position, data.effect_time, yaw)
	return true

func deploy(at: Vector3, duration: float, angle: float, announce := true) -> void:
	if deployed: return
	global_position = at
	deployed = true
	left = maxf(duration, maxf(data.effect_time, 0.1) * float(_role == Role.ROD))
	yaw = angle
	rotation.y = yaw
	if _visual: _visual.hide()
	for grp: String in ROLE_GROUPS.get(_role, PackedStringArray()): add_to_group(grp)
	if (_flags & F_BODY) != 0: _make_body()
	elif int(_role == Role.BAIT) * int(Net.is_host()) == 1: add_to_group("enemy_lures")
	if not Net.dedicated: _build_zone(announce)
func _process(delta: float) -> void:
	if _dome_shell:
		_dome_replica_left = [maxf(0.0, _dome_replica_left - delta), left][int(Net.is_host())]
		_update_dome_warning(_dome_replica_left)
		return
	_fx_tick_left -= delta
	if _fx_tick_left <= 0.0:
		_fx_tick_left = 0.3
		CombatFX.zone_tick(id, global_position, data.effect_radius, data.tracer_color)
func _update_dome_warning(remaining: float) -> void:
	if remaining > DOME_WARNING_TIME: return
	var p := int(not Settings.reduced_flash) * int(remaining > 0.0) * int(fposmod(DOME_WARNING_TIME - remaining, DOME_PULSE_PERIOD) < 0.20)
	var warning: DomeWarning = (1 + p) as DomeWarning
	if warning == _dome_warning: return
	_dome_warning = warning
	_dome_rim.material_override = _zone_material(DOME_WARNING_COLOR, [0.64, 0.96][p])
	var shell := _dome_shell.material_override as ShaderMaterial
	if shell:
		shell.set_shader_parameter("tint", DOME_WARNING_COLOR)
		shell.set_shader_parameter("strength", [1.0, 1.6][p])
	else: _dome_shell.material_override = _zone_material(DOME_WARNING_COLOR, [0.13, 0.29][p])

func _make_body() -> void:
	var col := CollisionShape3D.new()
	var body: CollisionObject3D
	if _role == Role.SANDBAG:
		body = StaticBody3D.new()
		body.collision_layer = 1
		var b := BoxShape3D.new()
		b.size = Vector3(1.8, 0.78, 0.72)
		col.shape = b
		col.position.y = 0.39
	else:
		var area := Area3D.new()
		area.collision_layer = 8
		area.monitoring = false
		area.add_to_group("shelter")
		body = area
		if _role == Role.UMBRELLA:
			var c := CylinderShape3D.new()
			c.radius = data.effect_radius
			c.height = 2.7
			col.shape = c
			col.position.y = 1.25
		else:
			var s := SphereShape3D.new()
			s.radius = data.effect_radius
			col.shape = s
	body.collision_mask = 0
	body.add_child(col)
	add_child(body)
	_body = body
func _mesh_node(mesh: Mesh, mat: Material, scl: Vector3, y := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.scale = scl
	m.position.y = y
	add_child(m)
	return m
func _add_light(color: Color, energy: float, rng: float, y: float) -> OmniLight3D:
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = energy
	_light.omni_range = rng
	_light.shadow_enabled = false
	_light.position.y = y
	add_child(_light)
	return _light
static func _make_torus(inner: float, outer: float, segs: int) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 28
	t.ring_segments = segs
	return t
static func _zone_material(color: Color, alpha: float) -> StandardMaterial3D:
	var key := Color(color, alpha).to_rgba32()
	if not _zone_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(color, alpha)
		_zone_mats[key] = m
	return _zone_mats[key]

func _build_zone(announce: bool) -> void:
	var color := data.tracer_color
	if _role == Role.SANDBAG:
		var bag := ItemCatalog.prop_model("sandbag_wall")
		if bag == null:
			bag = ItemCatalog.placeholder(color)
			bag.scale = Vector3(1.8, 0.78, 0.72)
			bag.position.y = 0.39
		add_child(bag)
		return
	if (_flags & F_KEEP_VIS) != 0:
		_visual.show()
		if _role == Role.ROD:
			_visual.position = Vector3.ZERO
			_visual.rotation = Vector3.ZERO
			_rod_charge_fx()
		else: _visual.position.y = 0.25
	if _role == Role.BAIT:
		var a := AudioStreamPlayer3D.new()
		var t := (load("res://assets/audio/sfx/gun_bait_loop.wav") as AudioStreamWAV).duplicate() as AudioStreamWAV
		t.loop_mode = AudioStreamWAV.LOOP_FORWARD
		t.loop_end = int(t.get_length() * t.mix_rate)
		a.stream = t
		a.volume_db = -16.0
		a.max_distance = data.effect_radius
		add_child(a)
		a.play()
	if (_flags & F_FX) != 0: set_process(true)
	if announce:
		if _role == Role.BLEACH: CombatFX.puff(global_position + Vector3.UP * 0.3, Color(color.lerp(Color.WHITE, 0.4), 0.9), data.effect_radius * 0.22, 0.5)
		if not data.deploy_sound.is_empty(): Sound.play_at(data.deploy_sound, global_position, -10.0)
	if data.effect_radius > 0.0: _build_shell(color, announce)
func _build_shell(color: Color, announce: bool) -> void:
	if _ring == null: _ring = _make_torus(0.96, 1.0, 5)
	var rim := _mesh_node(_ring, _zone_material(color, 0.65), Vector3(data.effect_radius, 1.0, data.effect_radius), 0.055)
	var need_hemi := (_flags & F_HEMI) != 0
	if _role == Role.UMBRELLA:
		var umb := ItemCatalog.prop_model("umbrella_open")
		if umb: add_child(umb)
		else: need_hemi = true
	if need_hemi:
		if _hemisphere == null:
			_hemisphere = SphereMesh.new()
			_hemisphere.radius = 1.0
			_hemisphere.height = 1.0
			_hemisphere.is_hemisphere = true
			_hemisphere.radial_segments = 24
			_hemisphere.rings = 8
		var dome := _mesh_node(_hemisphere, _zone_material(color, 0.16), Vector3(data.effect_radius, [data.effect_radius, 2.4][int(_role == Role.UMBRELLA)], data.effect_radius))
		if _role == Role.DOME: _setup_dome(rim, dome, color, announce)
	if int(not OS.has_feature("web")) * int((_flags & F_LIGHT) != 0) == 1: _add_light(color, 1.8, data.effect_radius * 1.5, 0.6)
func _setup_dome(rim: MeshInstance3D, dome: MeshInstance3D, color: Color, announce: bool) -> void:
	dome.material_override = CombatFX.dome_material(color)
	_dome_rim = rim
	_dome_shell = dome
	_dome_replica_left = left
	_update_dome_warning(left)
	set_process(true)
	if not announce: return
	Perf.mark("shield dome deploy")
	if not Settings.reduced_flash:
		var ts := rim.scale
		rim.scale = Vector3(0.18, 1.0, 0.18) * ts
		rim.create_tween().tween_property(rim, "scale", ts, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		var sm := dome.material_override as ShaderMaterial
		sm.set_shader_parameter("pop", 0.6)
		dome.create_tween().tween_property(sm, "shader_parameter/pop", 0.0, 0.45).set_ease(Tween.EASE_OUT)
	CombatFX.sparks(global_position + Vector3.UP * 0.2, Vector3.UP, 10, color)
	CombatFX.light(global_position + Vector3.UP, color, 3.0, 0.3, data.effect_radius * 1.8)

func _tick_zone() -> void:
	if (_flags & F_ZONE) == 0: return
	var rate: float = REPAIR_RATE.get(_role, 0.0)
	if rate > 0.0:
		var los := _role == Role.BLEACH
		for p: Node3D in GameManager.players():
			if _covers(p.global_position + Vector3.UP * float(los), los): WeaponCombat.repair(p, rate)
		if not los: return
	var src := _src()
	var sc := ItemCatalog.damage_scale(tier)
	if src: src.begin_hit_batch()
	for enemy: EnemyBase in get_tree().get_nodes_in_group("enemies"):
		if _contains(enemy.global_position + Vector3.UP): _tick_enemy(enemy, sc, src)
	if src: src.end_hit_batch()
	if _role == Role.BLEACH: _clear_acid_clouds()
func _clear_acid_clouds() -> void:
	for node: Node in get_tree().get_nodes_in_group("spore_clouds"):
		var c := node as SporeCloudScript
		if c == null: continue
		if int(not c.acid) + int(c.is_queued_for_deletion()) > 0: continue
		for pos: Vector3 in c.lobe_world_positions():
			if _contains(pos + Vector3.UP * 0.25):
				GameManager.disperse_cloud(c)
				break
func _tick_enemy(enemy: EnemyBase, sc: float, src: Player) -> void:
	enemy.reveal(0.65)
	match data.mechanic_kind():
		Mech.SUPPRESS:
			enemy.suppress_mutations(0.6)
			enemy.weaken(0.6)
			enemy.take_damage(14.0 * sc * 0.25, src)
		Mech.BURN: enemy.ignite(2.5, 18.0 * sc, src)
		Mech.BLEACH_BOMB: enemy.take_damage(data.damage * 0.25, src)
		Mech.NONE:
			enemy.weaken(0.6)
			if not enemy.blocks_impact(global_position): enemy.knockback(Vector3(enemy.global_position.x - global_position.x, 0.0, enemy.global_position.z - global_position.z).normalized() * 3.5)
		Mech.PIN, Mech.HUNT, Mech.WASH, Mech.SALT, Mech.ZAP, Mech.REEL, Mech.GUST, Mech.HEAL, Mech.PATCH, Mech.UMBRELLA, Mech.BAIT_RADIO, Mech.SANDBAG, Mech.LIGHTNING_ROD: pass
func _contains(point: Vector3) -> bool: return global_position.distance_to(point) <= data.effect_radius and WeaponCombat.clear_path(get_world_3d(), global_position + Vector3.UP * 0.25, point)
func _covers(point: Vector3, los: bool) -> bool:
	if _role == Role.UMBRELLA:
		var o := point - global_position
		return int(Vector2(o.x, o.z).length() <= data.effect_radius) * int(absf(o.y) < 2.7) == 1
	return _contains(point) if los else global_position.distance_to(point) <= data.effect_radius

func _rod_charge_fx() -> void:
	var charge := maxf(left, 0.1)
	Sound.play_at("static_power", global_position + Vector3.UP * 0.95, -4.0, 0.85)
	var mat := _zone_material(ROD_ARC_COLOR, 0.35).duplicate() as StandardMaterial3D
	mat.disable_fog = true
	var r := maxf(data.effect_radius, 1.0)
	var sw := _mesh_node(_make_torus(0.9, 1.0, 4), mat, Vector3(r, 0.6, r), 0.08)
	var tw := sw.create_tween().set_parallel(true)
	tw.tween_property(sw, "scale", Vector3(0.25, 0.6, 0.25), charge).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(mat, "albedo_color:a", 0.95, charge)
	var st := create_tween()
	for i: int in 5:
		st.tween_interval(charge / 5.0 * (1.0 - i * 0.12))
		st.tween_callback(_rod_spark.bind(i))
	st.tween_callback(_rod_spark.bind(-1))
	if not OS.has_feature("web"): _add_light(ROD_ARC_COLOR, 0.2, 4.0, 0.95).create_tween().tween_property(_light, "light_energy", 2.6, charge).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
func _rod_spark(step: int) -> void:
	if not is_inside_tree(): return
	if step < 0: Sound.play_at("static_shock", global_position + Vector3.UP * 0.95, -14.0, 1.4)
	elif registry: ShotFX.sparks(registry, global_position + Vector3.UP * 0.95, Vector3.UP, 3 + step)
static func _deal_damage(target: Node, amount: float, src: Node) -> void:
	if target is EnemyBase: (target as EnemyBase).take_damage(amount, src)
	elif target is Player: (target as Player).take_damage(amount, src)
	elif target is BossPartScript: (target as BossPartScript).take_damage(amount, src)
func explode() -> void:
	if int(not Net.is_host()) + int(is_queued_for_deletion()) > 0: return
	Perf.mark("explosion " + data.display_name)
	var at := global_position
	var eye := at + Vector3.UP * 0.32
	var rod := _role == Role.ROD
	var radius := data.effect_radius * GameManager.explosive_radius_scale()
	var damage := data.damage * ItemCatalog.damage_scale(tier) * GameManager.explosive_damage_scale()
	var src := _src()
	if src: src.begin_hit_batch()
	var targets := get_tree().get_nodes_in_group("enemies")
	targets.append_array(get_tree().get_nodes_in_group("boss_parts"))
	if not rod: targets.append_array(GameManager.players())
	for node: Node in targets: _blast_target(node as Node3D, at, eye, radius, damage, src, rod)
	if src: src.end_hit_batch()
	var dry: Dictionary[NodePath, float] = {}
	for node: Node in get_tree().get_nodes_in_group("puddles"):
		var p := node as PuddleScript
		if p and p.global_position.distance_to(at) <= radius + p.radius() and WeaponCombat.clear_path(get_world_3d(), eye, p.global_position + Vector3.UP * 0.2):
			p.clear()
			dry[p.get_path()] = 0.0
	WeatherManager.replicate_puddle_growth(dry)
	registry.effect_finished(seq, at, true)
func _blast_target(target: Node3D, at: Vector3, eye: Vector3, radius: float, damage: float, src: Player, rod: bool) -> void:
	if target == null or not WeaponCombat.is_damageable(target): return
	var dist := target.global_position.distance_to(at)
	if dist > radius or not WeaponCombat.clear_path(get_world_3d(), eye, target.global_position + Vector3.UP * (0.9 * float(not target.is_in_group("boss_parts")))): return
	var falloff := 1.0 - 0.6 * dist / radius
	if target is EnemyBase:
		var e := target as EnemyBase
		var push := Vector3(e.global_position.x - at.x, 0.0, e.global_position.z - at.z)
		e.take_blast(damage * falloff, src, at, push.normalized() * data.knockback * falloff * GameManager.explosive_knockback_scale())
		if int(rod) * int(e.health > 0.0) == 1:
			e.stagger(1.1)
			e.reveal(3.0)
	else: _deal_damage(target, damage * falloff, src)
func finish(at: Vector3, blast: bool) -> void:
	hide()
	set_process(false)
	for grp: String in ALL_GROUPS: remove_from_group(grp)
	if not Net.dedicated:
		if blast:
			if _role == Role.ROD:
				Sound.play_at("static_shock", at + Vector3.UP * 0.5, -2.0, 0.8)
				CombatFX.explosion(at, data.effect_radius, "rod", ROD_ARC_COLOR)
			else:
				Juice.shake(0.7, at)
				Sound.play_at(data.blast_sound, at)
				CombatFX.explosion(at, data.effect_radius, ["frag", "rocket"][int(data.kind == Kind.ROCKET)], data.tracer_color)
		elif int(_role == Role.DOME) * int(deployed) == 1: Sound.play_at("dome_collapse", at, -10.0)
	queue_free()
func _hold_out_enemies() -> void:
	var wall := data.effect_radius + 0.35
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as CharacterBody3D
		if e == null: continue
		if int(e.is_in_group("boss")) + int(e.is_queued_for_deletion()) > 0: continue
		var off := Vector3(e.global_position.x - global_position.x, 0.0, e.global_position.z - global_position.z)
		var dist := off.length()
		if dist < wall:
			var hd := float(dist > 0.01)
			var out := (off / maxf(dist, 0.01)) * hd + Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * (1.0 - hd)
			e.global_position += out * (wall - dist)
			e.velocity += out * maxf(0.0, e.velocity.dot(-out))
static func _any_zone(group: String, pt: Vector3, tree: SceneTree, los: bool) -> bool:
	for z: WeaponProjectile in tree.get_nodes_in_group(group):
		if z._covers(pt, los): return true
	return false
static func protects(point: Vector3, tree: SceneTree) -> bool: return _any_zone("active_flares", point, tree, false)
static func dries(point: Vector3, tree: SceneTree) -> bool: return _any_zone("dry_weapon_zones", point, tree, true)
static func repairing(point: Vector3, tree: SceneTree) -> bool: return _any_zone("repair_weapon_zones", point, tree, true)
