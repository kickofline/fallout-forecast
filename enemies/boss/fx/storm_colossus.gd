extends Node3D
## Cumulus presentation, driven by the live parts and phase on this peer.
## Shape, collision, orbit and attack scheduling are owned by the boss.

const Art := preload("res://enemies/boss/fx/storm_art.gd")
const CLOUD_PALETTES := [
	[Color("#20172e"), Color("#574664"), Color("#9e8bac")],
	[Color("#20172f"), Color("#514066"), Color("#8f779b")],
	[Color("#181527"), Color("#42334f"), Color("#806c98")],
]
const CLOUD_DRIFTS := [0.13, -0.16, 0.23]
const CORE_WARNING := preload("res://enemies/mister/boss_warning.gdshader")
const ACID := Color("#c6dc55")
const CORE := Color("#ff815c")
const ICE := Color("#c7a9eb")

static var _cloud_meshes: Array[ArrayMesh] = []
static var _arc_mesh: ArrayMesh
static var _sac_cage_mesh: ArrayMesh
static var _shell_mesh: ArrayMesh
static var _core_shards: ArrayMesh
static var _core_arcs: ArrayMesh
static var _shard_mesh: SphereMesh

var _boss: Node3D
var _parts: Array[Node]
var _clouds: Array[MeshInstance3D] = []
var _sacs: Array[MeshInstance3D] = []
var _drop_trails: Array[MeshInstance3D] = []
var _core: MeshInstance3D
var _core_coils: MeshInstance3D
var _core_discharge: MeshInstance3D
var _lightning: MeshInstance3D
var _entrance: Node3D
var _entrance_mat: ShaderMaterial
var _drip_mat: ShaderMaterial
var _wake_mat: ShaderMaterial
var _wake: MeshInstance3D
var _rain: Node3D
var _sac_material: ShaderMaterial
var _core_material: ShaderMaterial
var _shadow_material: ShaderMaterial
var _arc_material: ShaderMaterial
var _clock := 0.0
var _phase_left := 0.0
var _death_age := 0.0
var _ground_probe := 0.0
var _ground_point := Vector3.INF
var _lost_sacs := 0
var _synchronized := false
var _preview := false
var _reduced := false


func build(boss: Node3D, body: Node3D, parts: Array[Node], shell: Node3D, rings: Node3D, preview: bool) -> void:
	_boss = boss
	_parts = parts
	_preview = preview
	_reduced = Settings.reduced_flash
	_build_meshes()
	for i in _cloud_meshes.size():
		var palette: Array = CLOUD_PALETTES[i]
		var mat := Art.surface(0, palette[0], palette[1], palette[2])
		_clouds.append(Art.mount(body, _cloud_meshes[i], mat))
	_clouds[1].rotation.y = 0.5
	_lightning = Art.mount(body, _arc_mesh, Art.surface(3, Color.BLACK, Color("#ad88cf"), ICE))
	_arc_material = _lightning.material_override
	_shadow_material = Art.surface(0, Color("#211524"), Color("#58374e"), Color("#9c6585"))
	_sac_material = Art.surface(1, Color("#283517"), Color("#a0c62d"), Color("#efffa0"))
	var bulb := Art.blob(1.66)
	var drips := QuadMesh.new()
	drips.size = Vector2(1.18, 5.0)
	_drip_mat = Art.veil(Color("#d7df86"), 0.63, true)
	_drip_mat.set_shader_parameter("strands", 0.04)
	for i in 3:
		var part := _parts[i] as Node3D
		var tissue := Art.mount(part, bulb, _sac_material, Vector3(0.0, -0.07, 0.0))
		tissue.scale = Vector3(0.90, 1.03, 0.90)
		_sacs.append(tissue)
		Art.mount(part, _sac_cage_mesh, _shadow_material)
		var trail := Art.mount(part, drips, _drip_mat, Vector3(0.0, -3.25, 0.0))
		trail.rotation.y = i * TAU / 3.0
		_drop_trails.append(trail)
	_core_material = Art.surface(2, Color("#571c3b"), Color("#db466c"), Color("#ffd4a5"))
	_core = Art.mount(_parts[3], Art.blob(2.09, 10, 5), _core_material)
	_core.scale = Vector3(0.94, 1.02, 0.94)
	Art.mount(shell, _shell_mesh, _shadow_material)
	_core_coils = Art.mount(rings, _core_shards, _shadow_material)
	_core_discharge = Art.mount(_core_coils, _core_arcs, Art.surface(3, Color.BLACK, Color("#d05f81"), Color("#ffc295")))
	_build_atmosphere(body)
	if preview:
		_arc_material.set_shader_parameter("charge", 0.35)
		# This instance is drawn behind the existing tuning-in card.
		var cue := ShaderMaterial.new()
		cue.shader = CORE_WARNING
		var swatch := QuadMesh.new()
		swatch.size = Vector2(4.0, 4.0)
		Art.mount(self, swatch, cue, Vector3(7.0, -1.0, 0.0))
		set_process(false)
		set_physics_process(false)


static func _build_meshes() -> void:
	if not _cloud_meshes.is_empty():
		return
	# Each tier is merged into one surface. The wider anvil breaks into a
	# sloped wall and a ring of smaller underslung billows.
	var rng := RandomNumberGenerator.new()
	rng.seed = 91273
	var sphere := Art.blob(1.0)
	for tier in 3:
		var cloud := SurfaceTool.new()
		var count: int = [10, 10, 7][tier]
		for i in count:
			var angle := TAU * i / count + rng.randf_range(-0.18, 0.18)
			var spread := rng.randf_range(2.25, 4.3)
			var point := Vector3(cos(angle) * spread, [3.5, 1.35, -0.22][tier], sin(angle) * spread * 0.83)
			point.y += rng.randf_range(-0.60, 0.62) + sin(angle) * 0.50
			var radius := rng.randf_range(2.25, 3.3) - tier * 0.23
			var shape := Vector3(radius * (1.52 - tier * 0.11), radius * (0.59 + tier * 0.14), radius * 1.07)
			cloud.append_from(sphere, 0, Transform3D(Basis.from_scale(shape).rotated(Vector3.UP, -angle), point))
		if tier == 0:
			cloud.append_from(sphere, 0, Transform3D(Basis.from_scale(Vector3(3.8, 2.8, 3.5)), Vector3(0.0, 4.5, 0.4)))
		_cloud_meshes.append(cloud.commit())

	var arcs := SurfaceTool.new()
	arcs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var angle := i * TAU / 5.0
		var radial := Vector3(cos(angle), 0, sin(angle))
		var tangent := radial.cross(Vector3.UP)
		var branch := PackedVector3Array()
		branch.append(radial * 4.1 + Vector3.UP * 1.1)
		branch.append(radial * 6.4 + tangent * 0.7 + Vector3.UP * 0.8)
		branch.append(radial * 5.65 - tangent * 0.25 + Vector3.DOWN * 0.23)
		branch.append(radial * 7.1 - tangent * 0.65 + Vector3.DOWN * 0.74)
		branch.append(radial * 6.5 - tangent * 1.55 + Vector3.DOWN * 1.44)
		Art.add_arc(arcs, branch, 0.105)
		Art.add_arc(arcs, PackedVector3Array([branch[2], branch[2] - tangent * 1.4, branch[3] - tangent * 2.2]), 0.065)
	_arc_mesh = arcs.commit()

	var cage := SurfaceTool.new()
	for i in 5:
		var angle := i * TAU / 5.0
		var bumper := Vector3(cos(angle), 0.0, sin(angle))
		var ridge := Basis.from_scale(Vector3(0.40, 0.89, 0.44)).rotated(bumper.cross(Vector3.UP), -0.43)
		cage.append_from(sphere, 0, Transform3D(ridge, bumper * 1.18 + Vector3.UP * 0.95))
	_sac_cage_mesh = cage.commit()
	var shell := SurfaceTool.new()
	var coils := SurfaceTool.new()
	var rock := Art.blob(1.0, 7, 3)
	for i in 9:
		var angle := i * TAU / 9.0
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var at := radial * 2.19 + Vector3.UP * (0.1 + sin(angle * 2.0) * 0.56)
		var plate := Basis.from_scale(Vector3(0.96, 1.65, 0.59)).rotated(Vector3.UP, -angle - PI / 2.0)
		shell.append_from(rock, 0, Transform3D(plate, at))
		var splinter := Basis.from_scale(Vector3(0.75 + rng.randf() * 0.32, 0.28, 0.46)).rotated(Vector3.UP, -angle - PI / 2.0)
		var height := sin(angle + 0.6) * 1.75 + 0.1
		coils.append_from(rock, 0, Transform3D(splinter, radial * (3.7 + i % 2 * 0.37) + Vector3.UP * height))
	shell.append_from(rock, 0, Transform3D(Basis.from_scale(Vector3(2.05, 0.80, 2.05)), Vector3.DOWN * 1.52))
	_shell_mesh = shell.commit()
	_core_shards = coils.commit()
	var discharge := SurfaceTool.new()
	discharge.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var angle := i * TAU / 4.0 + 0.31
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var sideways := outward.cross(Vector3.UP)
		Art.add_arc(discharge, PackedVector3Array([
			outward * 1.85 - Vector3.UP * 0.43,
			outward * 2.38 + sideways * 0.31,
			outward * 2.58 - sideways * 0.12 + Vector3.UP * 0.34,
			outward * 3.53 + sideways * 0.45 + Vector3.UP * 0.49,
		]), 0.058)
	_core_arcs = discharge.commit()
	_shard_mesh = Art.blob(1.0, 5, 2)


func _build_atmosphere(body: Node3D) -> void:
	var streak := BoxMesh.new()
	streak.size = Vector3(0.035, 0.63, 0.035)
	var rain_mat := StandardMaterial3D.new()
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.albedo_color = Color("#79894f")
	streak.material = rain_mat

	var web_rain := OS.has_feature("web") or WebMaterials.emulate_web_look() \
		or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if web_rain:
		var cpu := CPUParticles3D.new()
		cpu.amount = 48
		cpu.lifetime = 0.95
		cpu.preprocess = 0.45
		cpu.fixed_fps = 24
		cpu.local_coords = true
		cpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cpu.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cpu.emission_box_extents = Vector3(5.9, 0.8, 4.9)
		cpu.gravity = Vector3(1.25, -18.0, 0.4)
		cpu.direction = Vector3.DOWN
		cpu.spread = 7.0
		cpu.initial_velocity_min = 2.0
		cpu.initial_velocity_max = 6.0
		cpu.mesh = streak
		_rain = cpu
		body.add_child(cpu)
	else:
		var gpu := GPUParticles3D.new()
		gpu.amount = 84
		gpu.lifetime = 0.95
		gpu.preprocess = 0.45
		gpu.fixed_fps = 30
		gpu.local_coords = true
		gpu.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gpu.visibility_aabb = AABB(Vector3(-10, -23, -10), Vector3(20, 28, 20))
		var fall := ParticleProcessMaterial.new()
		fall.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		fall.emission_box_extents = Vector3(5.9, 0.8, 4.9)
		fall.gravity = Vector3(1.25, -18.0, 0.4)
		fall.direction = Vector3.DOWN
		fall.spread = 7.0
		fall.initial_velocity_min = 2.0
		fall.initial_velocity_max = 6.0
		gpu.process_material = fall
		gpu.draw_pass_1 = streak
		_rain = gpu
		body.add_child(gpu)

	var mist := QuadMesh.new()
	mist.size = Vector2(17.0, 4.5)
	_wake_mat = Art.veil(Color("#849568"), 0.27)
	_wake = Art.mount(self, mist, _wake_mat)
	if not _preview:
		_wake.top_level = true
		_wake.hide()

	_entrance = Node3D.new()
	body.add_child(_entrance)
	_entrance_mat = Art.veil(Color("#c0a3df"), 0.29, true)
	_entrance_mat.set_shader_parameter("strands", 0.30)
	var column := QuadMesh.new()
	column.size = Vector2(8.5, 15.0)
	for i in 2:
		var sheet := Art.mount(_entrance, column, _entrance_mat, Vector3(0, -8.4, 0))
		sheet.rotation.y = i * PI / 2.0


func _physics_process(delta: float) -> void:
	_ground_probe -= delta
	if _ground_probe > 0.0 or _boss.dead:
		return
	_ground_probe = 0.24
	var root := _boss.global_position
	var query := PhysicsRayQueryParameters3D.create(root, root + Vector3.DOWN * 54.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_ground_point = hit.get("position", Vector3.INF)


func _process(delta: float) -> void:
	if _preview:
		return
	_clock += delta
	_phase_left = move_toward(_phase_left, 0.0, delta)
	var reduced := Settings.reduced_flash
	if reduced != _reduced:
		_reduced = reduced
		for veil in [_entrance_mat, _drip_mat, _wake_mat]:
			veil.set_shader_parameter("steady", reduced)
	var phase := _phase_left * _phase_left
	var exposed: bool = _boss.core_exposed()
	if not _synchronized and (Net.is_host() or _boss.get("_net_pos") != Vector3.INF):
		_lost_sacs = _broken_mask()
		_synchronized = true
	_check_phase(reduced)
	if _boss.dead:
		_death_age += delta

	var entrance := smoothstep(0.05, 0.53, _clock) * (1.0 - smoothstep(0.85, 1.75, _clock))
	var wave := 0.5 + 0.5 * sin(_clock * 1.7)
	var charge := 0.28 if reduced else 0.24 + wave * wave * 0.31 + phase * 0.24 + entrance * 0.2
	var death := smoothstep(0.04, 1.35, _death_age)
	for i in _clouds.size():
		var cloud := _clouds[i]
		cloud.rotation.y += CLOUD_DRIFTS[i] * (1.0 + phase * 1.3 + death * 8.0) * delta
		cloud.position.y = sin(_clock * 0.86 + i * 1.8) * 0.22 - death * (2.7 + i)
		var bulk := (0.56 if exposed else 1.0) + 0.025 * sin(_clock * 1.7 + i * 2.0)
		cloud.scale = Vector3(bulk * (1.0 - death * 0.64), 1.0 - death * 0.48, bulk * (1.0 - death * 0.64))
		var material := cloud.material_override as ShaderMaterial
		material.set_shader_parameter("charge", charge + (0.42 if _boss.is_burning() else 0.0))
		material.set_shader_parameter("phase", _clock)
	_lightning.rotation.y = _clock * -0.22
	_lightning.scale = Vector3.ONE * lerpf(1.0, 0.70, float(exposed))
	_arc_material.set_shader_parameter("charge", charge)
	_sac_material.set_shader_parameter("charge", 0.45 if reduced else 0.57 + wave * 0.33)
	_sac_material.set_shader_parameter("phase", 0.0 if reduced else _clock * 1.4)
	for i in _sacs.size():
		if _parts[i].visible:
			var pulse := 0.0 if reduced else sin(_clock * 2.7 + i * 2.1) * 0.076
			_sacs[i].scale = Vector3(0.90 + pulse, 1.03 - pulse * 0.7, 0.90 + pulse)
			_drop_trails[i].rotation.y += delta * 0.35
	_core.rotation.y += delta * (0.57 + death * 7.0)
	# Exposed core must read as the target: clouds pull back and it burns hot.
	_core_material.set_shader_parameter("charge", (0.75 if exposed else 0.42) if reduced else charge + (0.8 if exposed else 0.0))
	_core.scale = Vector3(0.94, 1.02, 0.94) * (1.08 if exposed and death == 0.0 else 1.0)
	_core_material.set_shader_parameter("phase", 0.0 if reduced else _clock * 1.6)
	_core_coils.rotation.y -= delta * (0.52 + death * 9.0)
	_core_coils.rotation.z = sin(_clock * 0.85) * 0.31
	_core_coils.scale = Vector3.ONE * (1.0 - death * 0.74)
	(_core_discharge.material_override as ShaderMaterial).set_shader_parameter("charge", charge)
	_entrance.visible = _clock < 1.75
	_entrance_mat.set_shader_parameter("opacity", entrance * (0.09 if reduced else 0.34))
	_rain.emitting = not exposed and not _boss.dead

	_wake.visible = _ground_point != Vector3.INF and not _boss.dead
	if _wake.visible:
		_wake.global_position = _ground_point + Vector3(0.0, 1.5, 0.0)
		var cam := get_viewport().get_camera_3d()
		if cam:
			var toward := cam.global_position - _wake.global_position
			_wake.rotation.y = atan2(toward.x, toward.z)


func _broken_mask() -> int:
	var mask := 0
	for i in 3:
		if float(_boss.part_health[i]) <= 0.0:
			mask |= 1 << i
	return mask


func _check_phase(reduced: bool) -> void:
	if not _synchronized:
		return
	var mask := _broken_mask()
	var changed := mask & ~_lost_sacs
	_lost_sacs = mask
	for i in 3:
		if changed & (1 << i):
			_phase_left = 0.95
			if not reduced:
				_break_apart((_parts[i] as Node3D).global_position, ACID, 9, 0.9)
	if changed and mask == 7 and not reduced:
		_break_apart(_core.global_position, CORE, 16, 1.12)
	if _boss.dead and _death_age == 0.0:
		_break_apart(_core.global_position, Color("#f4b28d"), 12 if reduced else 24, 1.35)
		_release_pressure(_core.global_position, reduced)


func _break_apart(at: Vector3, color: Color, count: int, seconds: float) -> void:
	var shards := MultiMesh.new()
	shards.transform_format = MultiMesh.TRANSFORM_3D
	shards.mesh = _shard_mesh
	shards.instance_count = count
	shards.custom_aabb = AABB(Vector3.ONE * -18.0, Vector3.ONE * 36.0)
	var burst := MultiMeshInstance3D.new()
	burst.top_level = true
	burst.multimesh = shards
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.material_override = Art.surface(3, Color.BLACK, color.darkened(0.38), color)
	add_child(burst)
	burst.global_position = at

	var vectors := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = roundi(_clock * 1000.0)
	for i in count:
		var angle := TAU * i / count
		vectors.append(Vector3(cos(angle), rng.randf_range(-0.4, 0.8), sin(angle)) * rng.randf_range(2.5, 7.0))
	var implodes: bool = _boss.dead
	var tween := burst.create_tween()
	tween.tween_method(func(t: float):
		var travel := sin(t * PI * 0.85) if implodes else 1.0 - pow(1.0 - t, 2.0)
		for i in count:
			var offset := vectors[i] * travel + Vector3.DOWN * t * t * 3.5
			var size := (0.22 + (i % 4) * 0.13) * (1.0 - t)
			var basis := Basis.from_scale(Vector3(1.0, 0.65, 1.65) * size).rotated(Vector3.UP, t * 5.0 + i)
			shards.set_instance_transform(i, Transform3D(basis, offset))
	, 0.0, 1.0, seconds)
	tween.tween_callback(burst.queue_free)


func _release_pressure(at: Vector3, reduced: bool) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(11.0, 11.0)
	var mat := Art.veil(Color("#cda9ac"), 0.0)
	mat.set_shader_parameter("pressure_wave", true)
	var wave := Art.mount(self, plane, mat)
	wave.top_level = true
	wave.global_position = at
	wave.global_rotation = Vector3(0.25, 0.0, -0.18)
	var tween := wave.create_tween()
	tween.tween_method(func(t: float):
		wave.scale = Vector3.ONE * lerpf(0.26, 2.5, 1.0 - pow(1.0 - t, 2.0))
		var fade := sin(t * PI) * (0.38 if reduced else 0.72)
		mat.set_shader_parameter("opacity", fade)
	, 0.0, 1.0, 1.1)
	tween.tween_callback(wave.queue_free)
