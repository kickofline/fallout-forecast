class_name CombatFX
extends Node3D
## Pooled combat VFX: 4 MultiMesh pools (ADD, SMOKE, DECALS, CHUNK), shared desktop
## OmniLight3D ring, Leaf Blower gust cones, Pressure Washer water jets, corpse dissolves.

const ATLAS := preload("res://fx/fx_atlas.png")
const ADD_SHADER := preload("res://fx/fx_add.gdshader")
const DITHER_SHADER := preload("res://fx/fx_dither.gdshader")
const CHUNK_SHADER := preload("res://fx/fx_chunk.gdshader")
const DISSOLVE_SHADER := preload("res://fx/acid_dissolve.gdshader")
const DOME_SHADER := preload("res://fx/shield_dome.gdshader")
const GUST_SHADER := preload("res://fx/gust_cone.gdshader")
const JET_SHADER := preload("res://fx/water_jet.gdshader")

const F_FIRE := 0
const F_SMOKE := 8
const F_STAR := 16
const F_FLAME := 20
const F_SOFT := 24
const F_STREAK := 25
const F_GLINT := 26
const F_DOT := 27
const F_RING := 28
const F_HOLE := 29
const F_DROP := 30
const F_SPLAT := 32
const F_SCORCH := 36
const F_DUST := 38
const F_SPRAY := 40
const F_SPLASH := 44
const F_ARC := 48
const F_STEAM := 52

const BILLBOARD := 0.0
const STREAK := 1.0
const DECAL := 2.0
const RING := 3.0
const NO_FLOOR := -10000.0
enum { ADD, SMOKE, DECALS, CHUNK }

const CAPACITY: Array[int] = [768, 512, 112, 320]
const CAPACITY_WEB: Array[int] = [256, 192, 40, 96]
const HUGE_AABB := AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))
const SPLASH := Color(0.82, 0.97, 1.0, 0.85)
const LEAVES: Array[Color] = [Color(1.5, 0.66, 0.2), Color(1.25, 0.36, 0.12), Color(1.55, 1.05, 0.3), Color(0.8, 0.5, 0.2)]
const ICHOR := {
	"acid": [Color(0.68, 1.0, 0.24), Color(0.28, 0.56, 0.14), Color(0.05, 0.12, 0.04)],
	"ice": [Color(0.62, 0.95, 1.0), Color(0.42, 0.66, 0.78), Color(0.08, 0.13, 0.18)],
	"static": [Color(1.0, 0.92, 0.3), Color(0.7, 0.62, 0.16), Color(0.12, 0.1, 0.03)],
	"smog": [Color(0.78, 0.55, 1.0), Color(0.42, 0.36, 0.46), Color(0.08, 0.06, 0.1)],
	"tide": [Color(0.3, 1.0, 0.78), Color(0.14, 0.52, 0.48), Color(0.03, 0.1, 0.1)],
}
const ICHOR_NAMES: Dictionary[String, String] = {
	"sleet": "ice", "hailstone": "ice", "static": "static", "thunderhead": "static", "smog": "smog", "undertow": "tide",
}
const MUZZLE_SCALES: Dictionary[String, float] = {"shotgun": 1.45, "heavy": 1.25, "nail": 0.6}
const SURFACE_TABLE := {
	"concrete": ["stone", "rock", "grave", "wall", "building", "chapel", "outcrop", "brick", "concrete", "curb", "road", "street"],
	"dirt": ["grass", "lawn", "park", "dirt", "field", "yard", "cemetery", "garden", "trail", "meadow", "campground", "forest", "pumpkin", "hay", "bush", "hedge"],
	"metal": ["metal", "container", "vehicle", "railing", "sedan", "van", "suv", "truck", "car", "freight", "crane", "boat", "grate", "pipe", "lamp", "mailbox", "sign", "barrier", "pump", "tank", "vending", "station", "drum"],
	"wood": ["wood", "fence", "porch", "crate", "pallet", "log", "cabin", "bench", "stall", "tree", "maple", "pine", "gazebo", "shed", "pier", "deck", "dock", "boardwalk", "lean", "barn", "post", "awning", "plank"],
}
const IMPACT_COLORS := {
	"concrete": [Color(0.68, 0.64, 0.58, 0.85), Color(0.46, 0.44, 0.41, 0.0), Color(0.55, 0.52, 0.5)],
	"wood": [Color(0.62, 0.5, 0.36, 0.75), Color(0.55, 0.38, 0.22, 0.0), Color(0.45, 0.33, 0.22)],
	"dirt": [Color(0.42, 0.34, 0.26, 0.85), Color(0.25, 0.2, 0.15, 0.0), Color(0.3, 0.25, 0.2)],
}
const IMPACT_STATS: Dictionary[String, Vector3] = {
	"concrete": Vector3(1.0, 3.0, 2.0), "wood": Vector3(4.0, 4.0, 0.0), "dirt": Vector3(1.0, 4.0, 0.0),
}
const RUBBLE_COLORS: Array[Color] = [
	Color(0.42, 0.4, 0.38, 0.0), Color(0.3, 0.26, 0.22, 0.0), Color(0.55, 0.52, 0.48, 0.0), Color(1.0, 0.5, 0.18, 1.8),
]

class MeshPool:
	var nodes: Array[MeshInstance3D] = []
	var mats: Array[ShaderMaterial] = []
	var ages := PackedFloat32Array()
	var life := 0.3
	var cursor := 0

	func build(parent: Node3D, prefix: String, count: int, mesh: Mesh, shader: Shader, max_life: float, speed := 0.0) -> void:
		life = max_life
		for i: int in count:
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("life", life)
			if speed > 0.0: mat.set_shader_parameter("speed", speed)
			var mi := MeshInstance3D.new()
			mi.name = "%s%d" % [prefix, i]
			mi.mesh = mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mi.extra_cull_margin = 0.5
			mi.visible = false
			parent.add_child(mi)
			nodes.append(mi)
			mats.append(mat)
			ages.append(life)

	func claim(xf: Transform3D, params: Dictionary[String, Variant]) -> void:
		var i := cursor
		cursor = (i + 1) % nodes.size()
		nodes[i].transform = xf
		nodes[i].visible = true
		ages[i] = 0.0
		mats[i].set_shader_parameter("age", 0.0)
		for k: String in params: mats[i].set_shader_parameter(k, params[k])

	func tick(delta: float) -> void:
		for i: int in nodes.size():
			if ages[i] >= life: continue
			ages[i] += delta
			nodes[i].visible = ages[i] < life
			mats[i].set_shader_parameter("age", ages[i])

class DissolveEntry:
	var model: Node3D
	var mat: ShaderMaterial
	var age := 0.0
	var duration := 1.0
	var next_steam := 0.2
	var glow: Color
	func _init(m: Node3D, sm: ShaderMaterial, d: float, g: Color) -> void:
		model = m
		mat = sm
		duration = d
		glow = g

class RayHit:
	var pos := Vector3.ZERO
	var normal := Vector3.UP
	var collider: Object = null
	var ok := false

static var _sys: CombatFX
static var _web := OS.has_feature("web")

var clock := 0.0
var _mm: Array[MultiMesh] = []
var _next := PackedInt32Array()
var _mats: Array[ShaderMaterial] = []
var _lights: Array[OmniLight3D] = []
var _light_left := PackedFloat32Array()
var _light_life := PackedFloat32Array()
var _light_energy := PackedFloat32Array()
var _cones := MeshPool.new()
var _jets := MeshPool.new()
var _dissolves: Array[DissolveEntry] = []
var _surface_cache: Dictionary[int, String] = {}
var _pressure := 0.0
var _forest := -1
var _snap := -1.0

static func system() -> CombatFX:
	if Net.dedicated: return null
	if is_instance_valid(_sys) and not _sys.is_queued_for_deletion(): return _sys
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return null
	var host: Node = [tree.root, tree.current_scene][int(tree.current_scene != null)]
	_sys = CombatFX.new()
	_sys.name = "CombatFX"
	if host.is_node_ready(): host.add_child(_sys)
	else: host.add_child.call_deferred(_sys)
	return _sys

func _init() -> void:
	var caps: Array[int] = [CAPACITY, CAPACITY_WEB][int(_web)]
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var add_mat := _material(ADD_SHADER)
	var dither_mat := _material(DITHER_SHADER)
	var chunk_mat := ShaderMaterial.new()
	chunk_mat.shader = CHUNK_SHADER
	_mats = [add_mat, dither_mat, chunk_mat]
	var pool_mats: Array[ShaderMaterial] = [add_mat, dither_mat, dither_mat, chunk_mat]
	var names: Array[String] = ["FxAdd", "FxSmoke", "FxDecals", "FxChunks"]
	for i: int in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = [quad, box][int(i == CHUNK)]
		mm.instance_count = caps[i]
		mm.custom_aabb = HUGE_AABB
		_mm.append(mm)
		_next.append(0)
		var inst := MultiMeshInstance3D.new()
		inst.name = names[i]
		inst.multimesh = mm
		inst.material_override = pool_mats[i]
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		inst.custom_aabb = HUGE_AABB
		add_child(inst)
	for i: int in (4 * int(not _web)):
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.light_energy = 0.0
		l.visible = false
		l.omni_attenuation = 1.6
		add_child(l)
		_lights.append(l)
		_light_left.append(0.0)
		_light_life.append(1.0)
		_light_energy.append(0.0)
	_cones.build(self, "GustCone", [6, 4][int(_web)], _tube_mesh([18, 12][int(_web)], 8, [Vector4(0.012, 1.0, 1.15, 0.0)], 0.4), GUST_SHADER, 0.34)
	_jets.build(self, "WaterJet", [8, 5][int(_web)], _tube_mesh([10, 8][int(_web)], [12, 8][int(_web)], [Vector4(0.09, 0.26, 1.0, 0.0), Vector4(0.12, 1.0, 0.8, 1.0)], 0.0), JET_SHADER, 0.24, 110.0)

static func _tube_mesh(segments: int, rings: int, shells: Array[Vector4], normal_z: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for sh: Vector4 in shells:
		var base := verts.size()
		for r: int in rings + 1:
			var v := float(r) / rings
			var rad := lerpf(sh.x, sh.y, pow(v, sh.z))
			for s: int in segments + 1:
				var a := TAU * s / segments
				var radial := Vector3(cos(a), sin(a), 0.0)
				verts.append(radial * rad + Vector3(0, 0, -v))
				normals.append((radial + Vector3(0, 0, normal_z)).normalized())
				uvs.append(Vector2(float(s) / segments, v))
				colors.append(Color(sh.w, 0, 0))
		for r: int in rings:
			for s: int in segments:
				var i := base + r * (segments + 1) + s
				var j := i + segments + 1
				indices.append_array([i, j, i + 1, i + 1, j, j + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("atlas", ATLAS)
	return mat

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY

func _process(delta: float) -> void:
	clock += delta
	_pressure *= exp(-2.5 * delta)
	var snap := 120.0 * float(not _web) * float(not WebMaterials.emulate_web_look()) * float(Settings.retro_enabled)
	for mat: ShaderMaterial in _mats:
		mat.set_shader_parameter("now", clock)
		mat.set_shader_parameter("snap", snap)
	for i: int in _lights.size():
		if _light_left[i] <= 0.0: continue
		_light_left[i] -= delta
		var k := clampf(_light_left[i] / _light_life[i], 0.0, 1.0)
		_lights[i].light_energy = _light_energy[i] * k * k
		_lights[i].visible = _light_left[i] > 0.0
	_tick_dissolves(delta)
	_cones.tick(delta)
	_jets.tick(delta)

func _emit(pool: int, pos: Vector3, vel: Vector3, accel: float, drag: float, extra: float,
		life: float, size0: float, size1: float, frame: int, frames: int, mode: float,
		color: Color, spin := 0.0, heat := 0.0, delay := 0.0) -> void:
	var mm := _mm[pool]
	var i := _next[pool]
	_next[pool] = (i + 1) % mm.instance_count
	mm.set_instance_transform(i, Transform3D(Basis(vel, Vector3(accel, drag, extra), Vector3(clock + delay, life, size0)), pos))
	mm.set_instance_color(i, color)
	mm.set_instance_custom_data(i, Color(size1, frame * 16 + frames, mode + clampf(heat, 0.0, 0.95), spin))
	_pressure += 1.0

func _chunk(pos: Vector3, vel: Vector3, gravity: float, floor_y: float, life: float, size: float, color: Color, elongation := 1.0, delay := 0.0) -> void:
	var mm := _mm[CHUNK]
	var i := _next[CHUNK]
	_next[CHUNK] = (i + 1) % mm.instance_count
	mm.set_instance_transform(i, Transform3D(Basis(vel, Vector3(gravity, randf_range(8.0, 22.0), floor_y), Vector3(clock + delay, life, size)), pos))
	mm.set_instance_color(i, color)
	mm.set_instance_custom_data(i, Color(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1), elongation))
	_pressure += 1.0

func _burst_smoke(count: int, at: Vector3, jit: Vector3, dir: Vector3, spread: float, speed_r: Vector2, up_r: Vector2,
		accel: float, drag: float, floor_y: float, life_r: Vector2, s0: float, s1_r: Vector2,
		frame: int, rand_frames: int, anim: int, colors: Array[Color], spin := true, heat := 0.0, dstep := 0.0, djit := 0.0) -> void:
	for i: int in count:
		var off := Vector3(randf_range(-jit.x, jit.x), randf_range(-jit.y, jit.y), randf_range(-jit.z, jit.z))
		var v := _hemi(dir, spread) * randf_range(speed_r.x, speed_r.y) + Vector3.UP * randf_range(up_r.x, up_r.y)
		var f := frame + (randi() % rand_frames)
		_emit(SMOKE, at + off, v, accel, drag, floor_y, randf_range(life_r.x, life_r.y), s0, randf_range(s1_r.x, s1_r.y), f, anim, BILLBOARD, colors[i % colors.size()], randf() * TAU * float(spin), heat, i * dstep + randf() * djit)

func _burst_chunks(count: int, at: Vector3, pos_jit: float, dir: Vector3, spread: float, speed_r: Vector2,
		up_r: Vector2, push: Vector3, grav: float, floor_y: float, life_r: Vector2, size_r: Vector2,
		colors: Array[Color], elong := 1.0, alt_mod := 0, alt_elong := 1.0) -> void:
	for i: int in count:
		var v := _hemi(dir, spread) * randf_range(speed_r.x, speed_r.y) + Vector3.UP * randf_range(up_r.x, up_r.y) + push * randf_range(0.8, 1.6)
		var el := lerpf(elong, alt_elong, float(alt_mod > 0) * float(i % maxi(1, alt_mod) == 0))
		_chunk(at + _jitter(pos_jit), v, grav, floor_y, randf_range(life_r.x, life_r.y), randf_range(size_r.x, size_r.y), colors[i % colors.size()], el)

func _burst_streaks(count: int, at: Vector3, dir: Vector3, spread: float, speed_r: Vector2, grav: float, drag: float,
		life_r: Vector2, s0: float, s1: float, colors: Array[Color], delay_r := 0.0) -> void:
	for i: int in count:
		_emit(ADD, at, _hemi(dir, spread) * randf_range(speed_r.x, speed_r.y), grav, drag, 0.0, randf_range(life_r.x, life_r.y), s0, s1, F_STREAK, 1, STREAK, colors[i % colors.size()], 0.0, 0.0, randf() * delay_r)

func _burst_decals(count: int, base: Vector3, normal: Vector3, rad_r: Vector2, push: Vector3, life: float, s0: float, s1_r: Vector2, col: Color, d0: float, dstep: float) -> void:
	for i: int in count:
		var off := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(rad_r.x, rad_r.y) + Vector3(push.x, 0, push.z) * 0.4
		_emit(DECALS, base + off, normal, 0, 0, 0, life, s0, randf_range(s1_r.x, s1_r.y), F_SPLAT + randi() % 4, 1, DECAL, col, randf() * TAU, 0.0, d0 + i * dstep)

func _light(at: Vector3, color: Color, energy: float, light_range: float, life: float) -> void:
	if _lights.is_empty(): return
	energy *= Settings.flash_scale()
	var best := 0
	for i: int in _lights.size():
		if _light_left[i] < _light_left[best]: best = i
	var l := _lights[best]
	l.global_position = at
	l.light_color = color
	l.omni_range = light_range
	l.light_energy = energy
	l.visible = true
	_light_left[best] = life
	_light_life[best] = life
	_light_energy[best] = energy

func _density(at: Vector3) -> float:
	var k := 1.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam:
		var d := cam.global_position.distance_to(at)
		k = clampf(1.45 - d / 32.0, 0.3, 1.0) * lerpf(1.0, 0.35, float(d > 3.0) * float(cam.is_position_behind(at)))
	var soft := lerpf(320.0, 110.0, float(_web))
	var hard := lerpf(950.0, 320.0, float(_web))
	return k * clampf(1.0 - (_pressure - soft) / (hard - soft), 0.2, 1.0) * lerpf(1.0, 0.6, float(_web))

static func _n(count: int, k: float) -> int: return maxi(1, roundi(count * k)) * int(count > 0)
static func _jitter(s: float) -> Vector3: return Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * s
static func _norm(v: Vector3, fallback := Vector3.FORWARD) -> Vector3: return [fallback, v.normalized()][int(v.length_squared() > 0.0001)]
static func _hemi(normal: Vector3, spread := 1.0) -> Vector3: return _norm(_jitter(spread) + normal, normal)
static func _flash_alpha() -> float: return lerpf(1.0, 0.35, float(BroadcastUI.reduced_flash()))
static func _raining() -> float: return clampf(WeatherManager.storm_intensity, 0.0, 1.0)
static func _up_for(dir: Vector3) -> Vector3: return [Vector3.RIGHT, Vector3.UP][int(absf(dir.y) < 0.99)]

func _ray(from: Vector3, to: Vector3, mask: int, fallback_y := NO_FLOOR) -> RayHit:
	var out := RayHit.new()
	out.pos = Vector3(from.x, fallback_y, from.z)
	if not is_inside_tree(): return out
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, mask))
	if not hit.is_empty():
		out.ok = true
		out.pos = hit.position as Vector3
		out.normal = hit.normal as Vector3
		out.collider = hit.collider
	return out

func _ground_hit(at: Vector3, reach := 6.0) -> RayHit:
	return _ray(at + Vector3.UP * 0.3, at + Vector3.DOWN * reach, 1)

func _in_puddle(at: Vector3) -> bool:
	if not is_inside_tree(): return false
	var pt := PhysicsPointQueryParameters3D.new()
	pt.position = at + Vector3.UP * 0.02
	pt.collide_with_areas = true
	pt.collide_with_bodies = false
	pt.collision_mask = 16
	return not get_world_3d().direct_space_state.intersect_point(pt, 1).is_empty()

# --- Public Static API -----------------------------------------------------
static func muzzle(at: Vector3, dir: Vector3, color: Color, style := "gun", local := false) -> void:
	var s := system()
	if s: s._muzzle(at, dir, color, style, local)
static func tracer(from: Vector3, to: Vector3, color: Color, heavy := false) -> void:
	var s := system()
	if s: s._tracer(from, to, color, heavy)
static func impact(at: Vector3, from: Vector3, code: int, small := false) -> void:
	var s := system()
	if s: s._impact(at, from, code, small)
static func flesh_hit(at: Vector3, dir: Vector3, kind := "acid", heavy := false) -> void:
	var s := system()
	if s: s._flesh(at, dir, kind, heavy)
static func enemy_death(at: Vector3, throw_vec: Vector3, critical: bool, kind := "acid") -> void:
	var s := system()
	if s: s._death(at, throw_vec, critical, kind)
static func dissolve(model: Node3D, duration: float, kind := "acid") -> void:
	var s := system()
	if s: s._start_dissolve(model, duration, kind)
static func explosion(at: Vector3, radius: float, style := "frag", color := Color(1, 0.6, 0.25)) -> void:
	var s := system()
	if s: s._explosion(at, radius, style, color)
static func sparks(at: Vector3, outward: Vector3, count: int, color := Color(1.0, 0.85, 0.45)) -> void:
	var s := system()
	if s: s._sparks(at, outward, count, color)
static func puff(at: Vector3, color: Color, size: float, life: float) -> void:
	var s := system()
	if s: s._puff(at, color, size, life)
static func gust(at: Vector3, dir: Vector3, reach: float, color: Color, local := false) -> void:
	var s := system()
	if s: s._gust(at, dir, reach, color, local)
static func gust_hit(at: Vector3, from: Vector3) -> void:
	var s := system()
	if s: s._gust_swirl(at, from.direction_to(at), 1.0)
static func wash(at: Vector3, dir: Vector3, reach: float, color: Color, local := false) -> void:
	var s := system()
	if s: s._wash(at, dir, reach, color, local)
static func wash_hit(at: Vector3, from: Vector3) -> void:
	var s := system()
	if s:
		var dir := from.direction_to(at)
		s._wash_splash(at, -dir, dir, 1.15)
static func light(at: Vector3, color: Color, energy: float, life: float, light_range := 6.0) -> void:
	var s := system()
	if s: s._light(at, color, energy, light_range, life)
static func zone_tick(id: String, at: Vector3, radius: float, color: Color) -> void:
	var s := system()
	if s: s._zone_tick(id, at, radius, color)
static func acid_burst(at: Vector3, radius := 2.5, corrosive := true, normal := Vector3.UP) -> void:
	var s := system()
	if s: s._acid_burst(at, radius, corrosive, normal)
static func acid_shield_splash(at: Vector3, outward := Vector3.UP, corrosive := true) -> void:
	var s := system()
	if s: s._acid_shield_splash(at, outward, corrosive)
static func ichor_kind(enemy_name: String) -> String: return ICHOR_NAMES.get(enemy_name.to_lower(), "acid")

static func dome_material(color: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = DOME_SHADER
	mat.set_shader_parameter("tint", Color(color, 1.0))
	mat.set_shader_parameter("rain", _raining())
	return mat

static func warm(holder: Node3D, at: Vector3, right: Vector3, up: Vector3) -> void:
	var s := system()
	if s == null: return
	s._muzzle(at - right * 0.8, right, Color(1, 0.8, 0.4), "shotgun", false)
	s._tracer(at - right * 1.2, at + right * 1.2, Color(1, 0.8, 0.5), false)
	s._impact_kind(at + up * 0.4, -up, "concrete", false)
	s._flesh(at + right * 0.6, right, "acid", false)
	s._chunk(at + up * 0.2, up, -1.0, NO_FLOOR, 0.6, 0.08, Color(0.6, 1.0, 0.2, 1.6))
	s._gust(at + up * 0.6 - right * 1.0, right, 2.4, Color(0.73, 0.96, 0.66), false)
	s._wash(at + up * 0.9 - right * 1.0, right, 2.4, Color(0.44, 0.91, 0.97), false)
	s._emit(DECALS, at - up * 0.3, -Vector3(0, 0, 1).rotated(Vector3.UP, 0.3), 0, 0, 0, 0.6, 0.3, 0.3, F_SPLAT, 1, DECAL, Color(0.3, 0.5, 0.1))
	var dome := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 0.5
	sp.is_hemisphere = true
	sp.radial_segments = 8
	sp.rings = 3
	dome.mesh = sp
	dome.material_override = dome_material(Color(0.4, 0.95, 1.0))
	dome.position = at + right * 1.6
	holder.add_child(dome)
	var body := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.3
	var ov := ShaderMaterial.new()
	ov.shader = DISSOLVE_SHADER
	ov.set_shader_parameter("progress", 0.5)
	body.mesh = cube
	body.material_overlay = ov
	body.position = at - right * 1.6
	holder.add_child(body)

# --- Effects ---------------------------------------------------------------
func _muzzle(at: Vector3, dir: Vector3, color: Color, style: String, local: bool) -> void:
	dir = _norm(dir)
	var k := lerpf(1.0, 0.3, float(local))
	var fa := _flash_alpha()
	var d := _density(at)
	if style == "water":
		var wet := color.lerp(Color(0.9, 1.0, 1.0), 0.55)
		_burst_smoke(_n(2, d), at + dir * 0.08 * k, Vector3.ZERO, dir, 0.22, Vector2(3.0, 5.5), Vector2.ZERO, -2.0, 4.0, NO_FLOOR, Vector2(0.2, 0.32), 0.04 * k, Vector2(0.26, 0.26) * k, F_SPRAY, 4, 1, [Color(wet, 0.5)])
		_emit(ADD, at + dir * 0.05 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.06, 0.1 * k, 0.16 * k, F_SOFT, 1, BILLBOARD, Color(wet, 0.3))
		if not local:
			_emit(ADD, at + dir * 0.06, dir, 0, 0, NO_FLOOR, 0.1, 0.03, 0.24, F_RING, 1, RING, Color(wet * 0.9, 0.55), randf() * TAU)
			_burst_streaks(_n(3, d), at, dir * 0.6, 0.7, Vector2(2.0, 4.0), -9.0, 1.0, Vector2(0.14, 0.24), 0.012, 0.03, [Color(wet * 1.2, 0.7)])
		return
	if style == "air":
		_burst_smoke(_n(3, d), at + dir * 0.15 * k, Vector3.ZERO, dir, 0.1, Vector2(5.0, 8.0), Vector2.ZERO, 0.0, 3.5, NO_FLOOR, Vector2(0.3, 0.45), 0.06 * k, Vector2(0.45, 0.45) * k, F_DUST, 2, 1, [Color(0.82, 0.92, 0.78, 0.4)])
		_emit(ADD, at + dir * 0.12 * k, dir, 0, 0, NO_FLOOR, 0.16, 0.05 * k, 0.5 * k, F_RING, 1, RING, Color(0.8, 1.0, 0.95, 0.45), randf() * TAU)
		_emit(ADD, at + dir * 0.1 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.09, 0.18 * k, 0.32 * k, F_SOFT, 1, BILLBOARD, Color(color.lerp(Color(0.85, 1.0, 1.0), 0.5), 0.22))
		return
	if style in ["zap", "emp"]:
		for i: int in 2: _emit(ADD, at + dir * 0.06 * k, dir * 0.4, 0, 0, NO_FLOOR, 0.06, 0.28 * k, 0.36 * k, F_ARC + randi() % 4, 1, BILLBOARD, Color(color * 1.4, fa), randf() * TAU)
		_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.22 * k, 0.3 * k, F_SOFT, 1, BILLBOARD, Color(color, 0.8 * fa))
		if not local: _light(at + dir * 0.2, color, 1.6, 4.0, 0.07)
		return
	var big: float = MUZZLE_SCALES.get(style, 1.0)
	var hot := color.lerp(Color(1.0, 0.95, 0.82), 0.6)
	var sg := style == "shotgun"
	_emit(ADD, at + dir * 0.05 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.055, 0.4 * k * big, 0.55 * k * big, F_STAR + randi() % 4, 1, BILLBOARD, Color(hot * 1.3, fa), randf() * TAU)
	for i: int in (1 + 2 * int(sg)):
		_emit(ADD, at, _hemi(dir, 0.22 * float(i > 0)) * (0.6 * k * big / 0.03), 0, 0, 0.03, 0.075, 0.24 * k * big, 0.03, F_FLAME + randi() % 4, 1, STREAK, Color(hot * 1.2, fa), 0.0, 0.0, -0.03)
	_emit(ADD, at + dir * 0.08 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.08, 0.5 * k * big, 0.8 * k * big, F_SOFT, 1, BILLBOARD, Color(color.lerp(Color(1, 0.6, 0.25), 0.4), 0.55 * fa))
	_burst_smoke(_n(2 + int(sg), d), at + dir * 0.12 * k, Vector3.ZERO, dir, 0.22, Vector2(0.8, 1.8), Vector2(0.15, 0.45), 0.45, 2.6, NO_FLOOR, Vector2(0.7, 1.1), 0.08 * k * big, Vector2(0.6, 0.6) * k * big, F_SMOKE, 1, 8, [Color(0.66, 0.65, 0.63, lerpf(0.65, 0.5, float(local)))], true, 0.0, 0.03)
	_burst_streaks(_n(4 * int(sg) * int(not local), d), at, dir, 0.3, Vector2(7.0, 12.0), -9.0, 1.0, Vector2(0.12, 0.22), 0.012, 0.02, [Color(1.5, 0.85, 0.35, 1.0)])
	_light(at + dir * 0.25, color.lerp(Color(1.0, 0.72, 0.38), 0.5), 2.2 * big, 5.0 + 2.0 * big, 0.06)

func _gust(at: Vector3, dir: Vector3, reach: float, color: Color, local: bool) -> void:
	dir = _norm(dir)
	var wall := _ray(at, at + dir * reach, 1)
	var length := lerpf(reach, maxf(at.distance_to(wall.pos), 0.8), float(wall.ok))
	var radius := length * lerpf(0.42, 0.32, float(local))
	_cones.claim(Transform3D(Basis.looking_at(dir, _up_for(dir)).scaled_local(Vector3(radius, radius, length)), at), {
		"seed": randf() * 10.0, "reach_m": length, "blocked": float(wall.ok), "tint": color.lerp(Color(0.78, 1.0, 1.0), 0.3), "strength": lerpf(1.0, 0.8, float(local)),
	})
	var start := at + dir * lerpf(0.25, 0.55, float(local))
	var d := _density(start)
	var speed := clampf(length * 1.4, 5.0, 15.0)
	_burst_smoke(_n(3, d), start, Vector3.ONE * 0.08, dir, 0.16, Vector2(speed * 0.7, speed), Vector2.ZERO, 0.2, 2.4, NO_FLOOR, Vector2(0.42, 0.6), 0.12, Vector2(0.7, 1.1), F_DUST, 2, 1, [Color(0.8, 0.95, 0.9, 0.3)], true, 0.0, 0.03)
	_burst_streaks(_n(5, d), start, dir, 0.24, Vector2(speed, speed * 1.4), -6.0, 1.4, Vector2(0.24, 0.38), 0.014, 0.035, [Color(0.75, 0.95, 1.0, 0.6)], 0.05)
	_burst_smoke(_n(4, d), start, Vector3.ONE * 0.1, dir + Vector3.UP * 0.12, 0.3, Vector2(speed * 0.55, speed * 0.95), Vector2.ZERO, -3.0, 1.5, NO_FLOOR, Vector2(0.55, 0.85), 0.055, Vector2(0.06, 0.08), F_SPLAT, 2, 1, LEAVES, true, 0.0, 0.0, 0.06)
	if wall.ok: _gust_swirl(wall.pos, dir, 0.8, wall.normal)

func _gust_swirl(at: Vector3, dir: Vector3, k: float, normal := Vector3.ZERO) -> void:
	dir = _norm(dir)
	var back := [(-dir), normal][int(normal.length_squared() > 0.01)] as Vector3
	var spot := at + back * 0.08
	var d := _density(spot)
	var side := dir.cross(_up_for(dir)).normalized()
	var up := side.cross(dir).normalized()
	for i: int in _n(3, d):
		var a := TAU * (i / 3.0) + randf() * 0.8
		var tan_v := side * cos(a) + up * sin(a)
		_emit(SMOKE, spot + tan_v * 0.12, tan_v.cross(dir) * randf_range(1.6, 2.6) + tan_v * 0.8 + back * 0.6, 0.3, 3.0, NO_FLOOR, randf_range(0.4, 0.55), 0.12 * k, 0.55 * k, F_DUST + randi() % 2, 1, BILLBOARD, Color(0.82, 0.94, 0.88, 0.38), randf() * TAU)
	_emit(ADD, spot, back, 0, 0, NO_FLOOR, 0.26, 0.1 * k, 0.9 * k, F_RING, 1, RING, Color(0.8, 1.0, 0.95, 0.55), randf() * TAU)
	_burst_smoke(_n(2, d), spot, Vector3.ZERO, back + Vector3.UP * 0.5, 0.7, Vector2(1.5, 3.0), Vector2.ZERO, -3.5, 1.2, NO_FLOOR, Vector2(0.5, 0.7), 0.05, Vector2(0.06, 0.06), F_SPLAT, 2, 1, LEAVES)

func _wash(at: Vector3, dir: Vector3, reach: float, color: Color, local: bool) -> void:
	dir = _norm(dir)
	var hit := _ray(at, at + dir * reach, 7)
	var length := lerpf(reach, maxf(at.distance_to(hit.pos), 0.4), float(hit.ok))
	var wet := color.lerp(Color(0.92, 1.0, 1.0), 0.45)
	var rad := (0.2 + 0.013 * length) * lerpf(1.0, 0.8, float(local))
	var shape := Basis.looking_at(dir, _up_for(dir)).scaled_local(Vector3(rad, rad, length))
	_jets.claim(Transform3D(shape, at), {
		"seed": randf() * 10.0, "reach_m": length, "blocked": float(hit.ok), "tint": color,
		"strength": lerpf(1.0, 0.85, float(local)), "clear_center": float(local), "arc": shape.inverse() * Vector3.UP * (0.0016 * length * length),
	})
	var start := at + dir * lerpf(0.15, 0.4, float(local))
	var span := maxf(length - start.distance_to(at), 0.1)
	var d := _density(start + dir * span * 0.5)
	var side := dir.cross(_up_for(dir)).normalized()
	for i: int in _n(4, d):
		var v := _hemi(dir, 0.035) * randf_range(32.0, 46.0)
		var stop := span / v.length()
		_emit(ADD, start + _jitter(0.02), v, -6.0, 0.0, stop, stop + 0.05, 0.016, 0.05, F_STREAK, 1, STREAK, Color(wet * 1.25, 0.75), 0.0, 0.0, randf() * 0.04)
	for i: int in _n(3, d):
		var p := start + dir * span * randf_range(0.2, 0.9)
		var v := dir * randf_range(7.0, 13.0) + (side * randf_range(-1, 1) + Vector3.UP * randf_range(-0.3, 0.8)).normalized() * randf_range(1.5, 3.0)
		_emit(ADD, p, v, -11.0, 1.2, 0.0, randf_range(0.2, 0.32), 0.014, 0.03, F_STREAK, 1, STREAK, Color(wet * 1.15, 0.7), 0.0, 0.0, randf() * 0.05)
		_emit(SMOKE, p + _jitter(0.05), dir * randf_range(2.0, 4.0) + _jitter(0.5), 0.3, 3.0, NO_FLOOR, randf_range(0.3, 0.45), 0.08, randf_range(0.3, 0.5), F_SPRAY + randi() % 4, 1, BILLBOARD, Color(wet, 0.32), randf() * TAU, 0.0, randf() * 0.05)
		_emit(ADD, p + _jitter(0.04), dir * 6.0, 0, 0, NO_FLOOR, 0.07, 0.04, 0.09, F_GLINT, 1, BILLBOARD, Color(1.3, 1.4, 1.4, 0.8 * _flash_alpha()), randf() * TAU, 0.0, randf() * 0.08)
	if hit.ok and not WeaponCombat.is_damageable(hit.collider): _wash_splash(hit.pos, hit.normal, dir, 1.0)

func _wash_splash(at: Vector3, normal: Vector3, dir: Vector3, k: float) -> void:
	normal = _norm(normal, -dir)
	var spot := at + normal * 0.05
	var d := _density(spot)
	var fa := _flash_alpha()
	var bounce: Vector3 = [normal, dir.bounce(normal)][int(dir.length_squared() > 0.0001)]
	_burst_streaks(_n(9, d), spot, bounce * 0.6 + normal * 0.6, 0.75, Vector2(3.0, 7.0) * k, -13.0, 0.5, Vector2(0.22, 0.38), 0.02, 0.045, [Color(1.05, 1.25, 1.3, 0.85 * fa)])
	_burst_smoke(_n(4, d), spot, Vector3.ZERO, normal + Vector3.UP * 0.4, 0.9, Vector2(1.6, 3.2) * k, Vector2.ZERO, -11.0, 0.3, NO_FLOOR, Vector2(0.28, 0.42), 0.05, Vector2(0.03, 0.03), F_DROP, 1, 1, [SPLASH])
	_emit(SMOKE, spot + normal * 0.06, normal * 0.8, -1.5, 3.0, NO_FLOOR, 0.24, 0.18 * k, 0.7 * k, F_SPLASH, 4, BILLBOARD, Color(0.86, 0.98, 1.0, 0.8), randf() * TAU)
	_emit(ADD, spot, normal, 0, 0, NO_FLOOR, 0.22, 0.08 * k, 0.75 * k, F_RING, 1, RING, Color(0.75, 1.0, 1.05, 0.5 * fa), randf() * TAU)
	_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.12 * k, 0.22 * k, F_GLINT, 1, BILLBOARD, Color(1.2, 1.35, 1.4, 0.7 * fa), randf() * TAU)
	_burst_smoke(int(randf() < 0.5), spot + normal * 0.1, Vector3.ZERO, normal * 0.6 + Vector3.UP * 0.4, 0.0, Vector2(0.7, 0.7), Vector2.ZERO, 0.3, 2.2, NO_FLOOR, Vector2(0.5, 0.75), 0.15, Vector2(0.6, 0.6) * k, F_STEAM, 4, 1, [Color(0.8, 0.94, 1.0, 0.3)])
	if normal.y > 0.7 and _in_puddle(at):
		_emit(SMOKE, at + Vector3.UP * 0.1, Vector3.UP * 0.9, -2.5, 2.4, at.y + 0.02, 0.32, 0.2, 0.6, F_SPLASH, 4, BILLBOARD, Color(0.78, 0.94, 1.0, 0.85), 0.0, 0.0, 0.02)
		_emit(ADD, at + Vector3.UP * 0.02, Vector3.UP, 0, 0, NO_FLOOR, 0.4, 0.1, 0.9 * k, F_RING, 1, RING, Color(0.7, 0.95, 1.0, 0.45 * fa), randf() * TAU)
	elif randf() < 0.3: _emit(DECALS, at, normal, 0, 0, 0, 1.6, 0.14, 0.26, F_SPLAT + randi() % 4, 1, DECAL, Color(0.12, 0.16, 0.2, 0.55), randf() * TAU)

func _tracer(from: Vector3, to: Vector3, color: Color, heavy: bool) -> void:
	var length := from.distance_to(to)
	if length < 0.3: return
	var dir := (to - from) / length
	var speed := lerpf(300.0, 380.0, float(heavy))
	var stop := length / speed
	var trail := minf(2.6, length) / speed
	_emit(ADD, from, dir * speed, 0, 0, stop, stop + trail + 0.004, lerpf(0.045, 0.06, float(heavy)), trail, F_STREAK, 1, STREAK, Color(color.lerp(Color(1.0, 0.96, 0.85), 0.55) * 1.7, 1.0))
	if not _web: _emit(ADD, from, dir * speed, 0, 0, stop, stop + 0.12, 0.022, 0.1, F_STREAK, 1, STREAK, Color(color * 1.2, lerpf(0.35, 0.45, float(heavy))))

func _impact(at: Vector3, from: Vector3, code: int, small: bool) -> void:
	var dir := from.direction_to(at)
	if _in_puddle(at):
		_impact_water(at, _density(at) * lerpf(1.0, 0.55, float(small)))
		return
	var hit := _ray(at - dir * 0.3, at + dir * 0.3, 1)
	var normal: Vector3 = [-dir, hit.normal][int(hit.ok)]
	var kind := _cached_surface(hit.collider as Node) if hit.ok else "concrete"
	if int(kind == "concrete") * int(normal.y > 0.7) * int(_in_forest()) == 1: kind = "dirt"
	_impact_kind(at, normal, [kind, "metal"][int(code == 3)], small)

func _cached_surface(col: Node) -> String:
	if col == null: return "concrete"
	var key := col.get_instance_id()
	if not _surface_cache.has(key): _surface_cache[key] = _surface_of(col)
	return _surface_cache[key]

func _impact_water(at: Vector3, d: float) -> void:
	var t := clampf((_raining() - 0.7) / 0.3, 0.0, 1.0)
	var ut := float(GameManager.has_mutation("undertow"))
	var dark := Color(0.12, 0.30, 0.16, 0.94).lerp(Color(0.20, 0.48, 0.12, 0.96), t).lerp(Color(0.08, 0.34, 0.40, 0.94), ut)
	var hi := Color(0.52, 0.92, 0.32, 0.95).lerp(Color(0.72, 1.0, 0.24, 0.98), t).lerp(Color(0.32, 0.95, 1.0, 0.96), ut)
	var mist := Color(0.46, 0.66, 0.46, 0.44).lerp(Color(0.60, 0.88, 0.36, 0.56), t).lerp(Color(0.42, 0.78, 0.84, 0.48), ut)
	var fa := _flash_alpha()
	_emit(SMOKE, at + Vector3.UP * 0.12, Vector3.UP * 0.35, -1.8, 2.2, at.y + 0.04, 0.38, 0.30, 0.72, F_SPLASH, 4, BILLBOARD, dark)
	_emit(SMOKE, at + Vector3.UP * 0.10, Vector3.UP * 0.55, -2.4, 2.4, at.y + 0.04, 0.30, 0.22, 0.54, F_SPLASH, 4, BILLBOARD, Color(hi, 0.88), 0.0, 0.0, 0.018)
	_burst_streaks(_n(7, d), at + Vector3.UP * 0.05, Vector3.UP, 0.45, Vector2(3.0, 5.2), -14.0, 0.4, Vector2(0.26, 0.42), 0.032, 0.042, [Color(hi * 1.35, 0.88 * fa)])
	_burst_smoke(_n(5, d), at + Vector3.UP * 0.03, Vector3.ZERO, Vector3.UP, 0.45, Vector2(2.4, 4.0), Vector2.ZERO, -14.0, 0.15, at.y - 0.02, Vector2(0.32, 0.48), 0.055, Vector2(0.035, 0.035), F_DROP, 1, 1, [dark.lerp(hi, 0.35)], false)
	_burst_smoke(_n(2, d), at + Vector3.UP * 0.06, Vector3(0.18, 0.0, 0.18), Vector3.UP, 0.0, Vector2(0.55, 0.95), Vector2.ZERO, 0.25, 1.4, NO_FLOOR, Vector2(0.65, 1.05), 0.18, Vector2(0.50, 0.74), F_STEAM, 4, 1, [mist], false, 0.0, 0.04)
	_emit(ADD, at + Vector3.UP * 0.06, Vector3.ZERO, 0, 0, NO_FLOOR, 0.08, 0.18, 0.34, F_SOFT, 1, BILLBOARD, Color(hi, 0.48 * fa))
	_emit(DECALS, at + Vector3.UP * 0.02, Vector3.UP, 0, 0, 0, 0.65, 0.18, 0.78, F_SPLAT + randi() % 4, 1, DECAL, Color(dark.lerp(hi, 0.58), 0.78), randf() * TAU)
	_emit(ADD, at + Vector3.UP * 0.025, Vector3.UP, 0, 0, 0, 0.42, 0.12, 0.53, F_SPLAT + randi() % 4, 1, DECAL, Color(hi, 0.52 * fa), randf() * TAU)

func _impact_kind(at: Vector3, normal: Vector3, kind: String, small: bool) -> void:
	var d := _density(at) * lerpf(1.0, 0.55, float(small))
	var fa := _flash_alpha()
	var spot := at + normal * 0.04
	if kind == "metal":
		_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.32, 0.46, F_GLINT, 1, BILLBOARD, Color(1.6, 1.4, 1.0, fa), randf() * TAU)
		_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.06, 0.25, 0.4, F_SOFT, 1, BILLBOARD, Color(1.4, 0.95, 0.55, 0.8 * fa))
		_sparks(spot, normal, _n(7, d), Color(1.0, 0.8, 0.4))
		_emit(SMOKE, spot, normal * 0.5, 0.3, 2.5, NO_FLOOR, 0.6, 0.08, 0.4, F_SMOKE, 8, BILLBOARD, Color(0.5, 0.5, 0.52, 0.5), randf() * TAU)
		_emit(DECALS, at, normal, 0, 0, 0, 7.0, 0.055, 0.08, F_HOLE, 1, DECAL, Color(0.42, 0.42, 0.46), randf() * TAU)
		return
	var cols: Array[Color] = []
	cols.assign(IMPACT_COLORS.get(kind, IMPACT_COLORS["concrete"]))
	var stats: Vector3 = IMPACT_STATS.get(kind, IMPACT_STATS["concrete"])
	var floor_y := _ground_hit(at, 4.0).pos.y
	_burst_smoke(_n(3, d), spot, Vector3.ZERO, normal, 0.45, Vector2(0.6, 1.4), Vector2(0.2, 0.2), -0.5, 2.8, NO_FLOOR, Vector2(0.6, 0.95), 0.12, Vector2(0.6, 0.8), F_SMOKE, 1, 8, [cols[0]], true, 0.0, 0.02)
	_emit(SMOKE, spot, normal * 2.2, -3.0, 3.0, NO_FLOOR, 0.24, 0.1, 0.36, F_DUST + randi() % 2, 1, BILLBOARD, Color(cols[0], 1.0), randf() * TAU)
	_burst_chunks(_n(int(stats.y), d), spot, 0.0, normal, 0.75, Vector2(2.0, 4.0), Vector2(1.2, 1.2), Vector3.ZERO, -15.0, floor_y, Vector2(1.0, 1.6), Vector2(0.03, 0.055), [cols[1]], stats.x)
	_burst_streaks(_n(int(stats.z), d), spot, normal, 0.8, Vector2(4.0, 7.0), -9.0, 0.5, Vector2(0.1, 0.18), 0.02, 0.03, [Color(1.5, 1.0, 0.55, fa)])
	_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.05, 0.22, 0.34, F_SOFT, 1, BILLBOARD, Color(1.2, 0.95, 0.65, 0.7 * fa))
	_emit(DECALS, at, normal, 0, 0, 0, 8.0, 0.07, 0.1, F_HOLE, 1, DECAL, cols[2], randf() * TAU)

static func _surface_of(node: Node) -> String:
	var stop: Node = node.get_tree().current_scene if node.is_inside_tree() else null
	for _d: int in 6:
		if node == null or node == stop: break
		var label := str(node.name).to_lower()
		for kind: String in SURFACE_TABLE:
			for word: String in SURFACE_TABLE[kind]:
				if word in label: return kind
		node = node.get_parent()
	return "concrete"

func _in_forest() -> bool:
	if _forest < 0:
		var level := get_tree().current_scene.get_node_or_null("Level") if is_inside_tree() and get_tree().current_scene else null
		_forest = int(level != null) * int("maple" in (level.scene_file_path if level else ""))
	return _forest == 1

func _sparks(at: Vector3, outward: Vector3, count: int, color: Color) -> void:
	var fa := _flash_alpha()
	var c := Color(color * 1.6, fa)
	_burst_streaks(_n(count, _density(at)), at, _norm(outward, Vector3.UP), 0.85, Vector2(3.5, 8.0), -11.0, 0.6, Vector2(0.16, 0.32), 0.022, 0.03, [c, c, Color(0.8, 1.47, 1.6, fa)])

func _puff(at: Vector3, color: Color, size: float, life: float) -> void:
	var tint := Color(color, clampf(color.a * 1.15, 0.2, 1.0))
	_burst_smoke(_n(1 + int(size >= 0.12) + int(size >= 0.4), _density(at)), at, Vector3.ONE * size * 0.45, Vector3.UP, 0.5, Vector2(size * 0.5, size * 0.9), Vector2.ZERO, 0.2, 2.0, NO_FLOOR, Vector2(life * 1.2, life * 1.6), size * 0.9, Vector2(size * 2.6, size * 2.6), F_SMOKE, 1, 8, [tint], true, 0.0, 0.03)

func _ichor(kind: String) -> Array[Color]:
	var out: Array[Color] = []
	out.assign(ICHOR.get(kind, ICHOR["acid"]))
	return out

func _flesh(at: Vector3, dir: Vector3, kind: String, heavy: bool) -> void:
	var pal := _ichor(kind)
	var glow := pal[0]
	var body := pal[1]
	var dark := pal[2]
	var d := _density(at)
	var size := lerpf(1.0, 1.35, float(heavy))
	dir = _norm(dir)
	var floor_y := _ground_hit(at, 4.0).pos.y
	_emit(SMOKE, at, dir * 1.2 + Vector3.UP * 0.4, -5.0, 2.5, NO_FLOOR, 0.34, 0.26 * size, 0.8 * size, F_SPRAY, 4, BILLBOARD, Color(body, 1.0), randf() * TAU)
	_emit(SMOKE, at, -dir * 0.8 + Vector3.UP * 0.3, -5.0, 2.5, NO_FLOOR, 0.28, 0.16 * size, 0.5 * size, F_SPRAY, 4, BILLBOARD, Color(dark, 1.0), randf() * TAU)
	_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.3 * size, 0.45 * size, F_SOFT, 1, BILLBOARD, Color(glow * 1.3, 0.75 * _flash_alpha()))
	_burst_streaks(_n(5, d), at, dir + Vector3.UP * 0.35, 0.8, Vector2(2.8, 5.4), -13.0, 0.4, Vector2(0.25, 0.42), 0.03, 0.035, [Color(glow * 1.4, 0.9)])
	_burst_smoke(_n(3, d), at, Vector3.ZERO, dir, 0.9, Vector2(1.5, 3.5), Vector2(1.5, 1.5), -13.0, 0.2, floor_y + 0.02, Vector2(0.5, 0.8), 0.07, Vector2(0.03, 0.03), F_DROP, 1, 1, [Color(dark.lerp(body, 0.3), 1.0)], false)
	_burst_chunks(_n(1 + int(heavy), d), at, 0.0, dir, 0.9, Vector2(2.0, 3.5), Vector2(1.5, 1.5), Vector3.ZERO, -15.0, floor_y, Vector2(1.0, 1.6), Vector2(0.045, 0.07), [Color(body, 1.5)])
	var steam_n := int(int(_raining() > 0.15) + int(randf() < 0.5) + int(kind == "acid") > 0)
	_burst_smoke(steam_n, at + Vector3.UP * 0.05, Vector3.ZERO, Vector3.UP, 0.0, Vector2(0.65, 0.65), Vector2.ZERO, 0.4, 1.2, NO_FLOOR, Vector2(1.0, 1.0), 0.22, Vector2(0.64, 0.64), F_STEAM, 4, 1, [Color(0.62, 0.68, 0.6, 0.34).lerp(Color(0.56, 0.74, 0.46, 0.40), float(kind == "acid"))], false)
	if int(floor_y > NO_FLOOR) * int(int(heavy) + int(randf() < 0.45) > 0) * int(at.y - floor_y < 2.4) == 1:
		var spot := Vector3(at.x, floor_y, at.z) + Vector3(dir.x, 0, dir.z) * randf_range(0.2, 0.6)
		_emit(DECALS, spot, Vector3.UP, 0, 0, 0, 9.0, 0.08, randf_range(0.28, 0.42) * size, F_SPLAT + randi() % 4, 1, DECAL, Color(body.lerp(dark, 0.35), 1.0), randf() * TAU, 0.0, 0.12)
		if kind == "acid": _emit(DECALS, spot + Vector3.UP * 0.015, Vector3.UP, 0, 0, 0, 0.45, 0.08, 0.42 * size, F_RING, 1, RING, Color(glow.lerp(body, 0.45), 0.62), 0.0, 0.0, 0.10)

func _death(at: Vector3, throw_vec: Vector3, critical: bool, kind: String) -> void:
	var pal := _ichor(kind)
	var glow := pal[0]
	var body := pal[1]
	var dark := pal[2]
	var d := _density(at)
	var center := at + Vector3.UP * lerpf(1.0, 1.55, float(critical))
	var push := throw_vec.limit_length(3.0)
	var g := _ground_hit(at + Vector3.UP * 0.5, 4.0)
	_emit(ADD, center, Vector3.ZERO, 0, 0, NO_FLOOR, 0.14, 0.8, 1.6, F_SOFT, 1, BILLBOARD, Color(glow * 1.2, 0.8 * _flash_alpha()))
	_burst_smoke(3, center, Vector3.ONE * 0.06, Vector3.UP + push * 0.4, 1.2, Vector2(1.4, 1.8), Vector2.ZERO, -6.0, 2.2, NO_FLOOR, Vector2(0.36, 0.5), 0.45, Vector2(1.2, 1.6), F_SPRAY, 1, 4, [Color(body, 1.0), Color(dark, 1.0), Color(body, 1.0)], true, 0.0, 0.03)
	_burst_chunks(_n(9 + 3 * int(critical), d), center, 0.09, Vector3.UP, 1.1, Vector2(2.0, 4.5), Vector2(2.0, 2.0), push, -16.0, g.pos.y, Vector2(2.0, 3.2), Vector2(0.08, 0.15), [Color(body, 1.4), Color(dark, 0.0), Color(body.lerp(dark, 0.5), 0.0), Color(glow, 1.9)], 1.0, 3, 1.8)
	_burst_streaks(_n(12, d), center, Vector3.UP + push * 0.2, 1.3, Vector2(3.0, 6.5), -12.0, 0.6, Vector2(0.3, 0.6), 0.035, 0.04, [Color(glow * 1.5, 0.95)])
	if g.ok:
		_emit(DECALS, g.pos + Vector3(push.x, 0, push.z) * 0.25, g.normal, 0, 0, 0, 14.0, 0.2, randf_range(1.0, 1.35), F_SPLAT + randi() % 4, 1, DECAL, Color(dark.lerp(body, 0.45), 1.0), randf() * TAU, 0.0, 0.25)
		_burst_decals(2, g.pos, g.normal, Vector2(0.7, 1.3), push, 11.0, 0.05, Vector2(0.25, 0.4), Color(body.lerp(dark, 0.3), 1.0), 0.35, 0.1)
	_burst_smoke(_n(3 + roundi(_raining() * 3.0), d), at + Vector3.UP * 0.3, Vector3(0.4, 0, 0.4), Vector3.UP, 0.0, Vector2(0.5, 0.9), Vector2.ZERO, 0.25, 0.6, NO_FLOOR, Vector2(1.6, 2.4), 0.4, Vector2(1.1, 1.5), F_STEAM, 4, 1, [Color(0.6, 0.66, 0.58, 0.38)], false, 0.0, 0.25, 0.15)
	_burst_smoke(2 * int(critical), at + Vector3.UP * 1.65, Vector3.ZERO, Vector3.UP, 0.4, Vector2(2.2, 3.0), Vector2.ZERO, -8.0, 1.5, NO_FLOOR, Vector2(0.4, 0.4), 0.2, Vector2(0.7, 0.7), F_SPRAY, 1, 4, [Color(glow, 1.0)])

func _start_dissolve(model: Node3D, duration: float, kind: String) -> void:
	if not is_instance_valid(model): return
	var pal := _ichor(kind)
	var mat: ShaderMaterial = null
	if not _web:
		mat = ShaderMaterial.new()
		mat.shader = DISSOLVE_SHADER
		mat.set_shader_parameter("progress", 0.0)
		mat.set_shader_parameter("edge_color", pal[0])
		mat.set_shader_parameter("char_color", pal[2].darkened(0.4))
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false): mesh.material_overlay = mat
	_dissolves.append(DissolveEntry.new(model, mat, maxf(duration, 0.5), pal[0]))
	if _dissolves.size() > [14, 6][int(_web)]: _dissolves.pop_front()

func _tick_dissolves(delta: float) -> void:
	var rain := _raining()
	for i: int in range(_dissolves.size() - 1, -1, -1):
		var e := _dissolves[i]
		if not is_instance_valid(e.model) or e.model.is_queued_for_deletion():
			_dissolves.remove_at(i)
			continue
		e.age += delta
		var t := e.age / e.duration
		if e.mat: e.mat.set_shader_parameter("progress", smoothstep(0.12, 0.85, t) * 1.05)
		e.next_steam -= delta
		if e.next_steam <= 0.0 and t < 0.95:
			e.next_steam = lerpf(0.32, 0.16, rain)
			var at := e.model.global_position + Vector3(randf_range(-0.45, 0.45), randf_range(0.05, 0.35), randf_range(-0.45, 0.45))
			_emit(SMOKE, at, Vector3.UP * randf_range(0.5, 0.9), 0.3, 0.8, NO_FLOOR, randf_range(0.9, 1.4), 0.14, randf_range(0.45, 0.7), F_STEAM + randi() % 4, 1, BILLBOARD, Color(0.6, 0.66, 0.58, 0.32 + rain * 0.15))
			_emit(ADD, at, Vector3.UP * 0.4, 0.0, 1.0, NO_FLOOR, 0.35, 0.05, 0.1, F_SOFT, 1, BILLBOARD, Color(e.glow * 1.2, 0.8))
		if t >= 1.0: _dissolves.remove_at(i)

func _explosion(at: Vector3, radius: float, style: String, color: Color) -> void:
	var s := clampf(radius / 6.0, 0.6, 1.6)
	var d := clampf(_density(at) * 1.4, 0.4, 1.0)
	var fa := _flash_alpha()
	var g := _ground_hit(at + Vector3.UP * 0.5, 3.0)
	var floor_y := lerpf(at.y - 0.3, g.pos.y, float(g.ok))
	var base := Vector3(at.x, floor_y, at.z)
	var electric := style == "rod"
	var rocket := style == "rocket"
	var tint := Color.WHITE.lerp(Color(1.15, 0.62, 1.05), float(rocket))
	var lcol := Color(1.0, 0.62, 0.3).lerp(color.lerp(Color(1, 0.6, 0.8), 0.3), float(rocket)).lerp(Color(0.62, 0.95, 1.0), float(electric))
	_light(at + Vector3.UP, lcol, 9.0, radius * 2.4, 0.4)
	_emit(ADD, at + Vector3.UP * 0.5, Vector3.ZERO, 0, 0, NO_FLOOR, 0.09, 3.0 * s, 4.6 * s, F_STAR + randi() % 4, 1, BILLBOARD, Color(lcol.lerp(Color.WHITE, 0.6) * 1.4, fa), randf() * TAU)
	_emit(ADD, at + Vector3.UP * 0.6, Vector3.ZERO, 0, 0, NO_FLOOR, 0.25, 4.5 * s, 6.5 * s, F_SOFT, 1, BILLBOARD, Color(lcol, 0.55 * fa))
	_emit(ADD, base, g.normal, 0, 0, 0, 0.34, 0.6, radius * 1.5, F_RING, 1, RING, Color(lcol.lerp(Color.WHITE, 0.3) * 1.3, 0.85 * fa))
	if electric:
		for i: int in _n(8, d): _emit(ADD, at + Vector3.UP * randf_range(0.3, 1.6) + _jitter(0.8 * s), Vector3.ZERO, 0, 0, NO_FLOOR, randf_range(0.1, 0.22), 0.9 * s, 1.3 * s, F_ARC + randi() % 4, 1, BILLBOARD, Color(0.7, 1.1, 1.6, fa), randf() * TAU, 0.0, randf() * 0.12)
		_sparks(at + Vector3.UP * 0.3, Vector3.UP, 18, Color(0.6, 0.95, 1.0))
		_emit(DECALS, base, g.normal, 0, 0, 0, 3.0, radius * 0.25, radius * 0.6, F_RING, 1, RING, Color(0.5, 0.9, 1.0, 0.8))
	else:
		for i: int in _n(10, d):
			var off := _jitter(0.9 * s)
			off.y = absf(off.y) + 0.35
			_emit(ADD, at + off, off * 2.2 + Vector3.UP * randf_range(1.0, 2.4), 1.2, 1.6, NO_FLOOR, randf_range(0.5, 0.85), 1.3 * s, randf_range(2.8, 3.6) * s, F_FIRE, 8, BILLBOARD, Color(tint * 1.25, 1.0), randf() * TAU, 0.0, randf() * 0.09)
		_burst_streaks(_n(26, d), at + Vector3.UP * 0.3, Vector3.UP, 1.1, Vector2(6.0, 15.0) * s, -9.5, 0.7, Vector2(0.45, 1.05), 0.04, 0.05, [Color(Color(1.6, 0.85, 0.35) * tint, 1.0)])
	_burst_smoke(_n(10, d), base + Vector3.UP * 0.25, Vector3(0.4, 0, 0.4), Vector3.UP, 3.0, Vector2(5.0, 8.0) * s, Vector2(0.6, 0.6), 0.3, 3.0, floor_y + 0.15, Vector2(1.0, 1.6), 0.7 * s, Vector2(2.0, 2.8) * s, F_SMOKE, 1, 8, [Color(0.52, 0.48, 0.44, 0.85)])
	_burst_chunks(_n(18, d), at + Vector3.UP * 0.25, 0.0, Vector3.UP, 0.9, Vector2(4.0, 10.0) * s, Vector2(2.0, 2.0), Vector3.ZERO, -18.0, floor_y, Vector2(2.2, 3.4), Vector2(0.07, 0.16), RUBBLE_COLORS, 1.0, 4, 2.0)
	_burst_smoke(_n(14, d), at + Vector3.UP * 0.5, Vector3(0.8, 0.25, 0.8) * s, Vector3.UP, 0.55, Vector2(1.5, 3.0), Vector2.ZERO, 0.6, 0.8, NO_FLOOR, Vector2(3.4, 5.0), 1.4 * s, Vector2(3.8, 4.8) * s, F_SMOKE, 1, 8, [Color(0.22, 0.21, 0.22, 1.0).lerp(Color(0.4, 0.45, 0.5, 0.8), float(electric))], true, lerpf(0.9, 0.0, float(electric)), 0.0, 0.47)
	_emit(DECALS, base, g.normal, 0, 0, 0, 16.0, radius * 0.3, radius * 0.48, F_SCORCH + randi() % 2, 1, DECAL, Color(0.12, 0.1, 0.09).lerp(Color(0.16, 0.2, 0.24), float(electric)), randf() * TAU)

func _zone_tick(id: String, at: Vector3, radius: float, color: Color) -> void:
	var d := _density(at)
	if id == "bleach_bomb":
		_burst_smoke(_n(2, d), at + Vector3.UP * 0.1, Vector3(radius * 0.7, 0, radius * 0.7), Vector3.UP, 0.0, Vector2(0.3, 0.7), Vector2.ZERO, 0.2, 1.0, NO_FLOOR, Vector2(1.0, 1.6), 0.25, Vector2(0.8, 1.2), F_STEAM, 4, 1, [Color(color.lerp(Color.WHITE, 0.55), 0.55)], false)
		var bub := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(0.1, radius * 0.6)
		_emit(SMOKE, at + bub + Vector3.UP * 0.08, Vector3.UP * 0.4, 0, 1.0, NO_FLOOR, 0.5, 0.06, 0.16, F_SMOKE, 8, BILLBOARD, Color(0.92, 1.0, 0.96, 0.95))
	elif id in ["flare_launcher", "flare_gun"]:
		var tip := at + Vector3.UP * 0.32
		_burst_streaks(_n(3, d), tip, Vector3.UP, 0.7, Vector2(1.5, 3.5), -6.0, 0.5, Vector2(0.2, 0.4), 0.016, 0.03, [Color(color * 1.6, 1.0)])
		_emit(SMOKE, tip, Vector3.UP * 0.8, 0.6, 0.6, NO_FLOOR, 1.6, 0.12, 0.7, F_SMOKE, 8, BILLBOARD, Color(0.62, 0.5, 0.48, 0.55), randf() * TAU, 0.6)

func _acid_burst(at: Vector3, radius: float, corrosive: bool, normal: Vector3) -> void:
	var s := clampf(radius / 2.5, 0.75, 1.45)
	var d := _density(at)
	var fa := _flash_alpha()
	var up := _norm(normal, Vector3.UP)
	var g := _ground_hit(at + Vector3.UP * 0.45, 3.0)
	var floor_y := lerpf(at.y - 0.02, g.pos.y, float(g.ok))
	var base := Vector3(at.x, floor_y, at.z)
	var gnorm: Vector3 = [up, g.normal][int(g.ok)]
	var glow := Color(0.52, 0.96, 0.32).lerp(Color(0.76, 1.0, 0.24), float(corrosive))
	var body := Color(0.20, 0.50, 0.16).lerp(Color(0.26, 0.54, 0.12), float(corrosive))
	var dark := Color(0.05, 0.13, 0.04)
	var mist := Color(0.44, 0.74, 0.36, 0.48).lerp(Color(0.56, 0.82, 0.32, 0.56), float(corrosive))
	_emit(ADD, base + up * 0.20, Vector3.ZERO, 0, 0, NO_FLOOR, 0.12, 0.55 * s, 1.15 * s, F_SOFT, 1, BILLBOARD, Color(glow * 1.2, 0.62 * fa))
	_light(base + up * 0.45, glow, lerpf(2.2, 3.2, float(corrosive)), radius * 2.1, 0.18)
	_emit(SMOKE, base + up * 0.34, up * 1.15, -3.0, 1.8, floor_y + 0.08, 0.48, 0.62 * s, 1.55 * s, F_SPLASH, 4, BILLBOARD, Color(dark.lerp(body, 0.55), 0.98))
	_emit(SMOKE, base + up * 0.28, up * 1.45, -3.5, 2.0, floor_y + 0.08, 0.38, 0.46 * s, 1.20 * s, F_SPLASH, 4, BILLBOARD, Color(glow.lerp(body, 0.25), 0.95), 0.0, 0.0, 0.02)
	_burst_smoke(_n(4, d), base + up * 0.24, Vector3.ONE * 0.20, up, 1.15, Vector2(2.0, 3.6) * s, Vector2(1.2, 1.2), -7.5, 1.8, floor_y + 0.06, Vector2(0.36, 0.52), 0.42 * s, Vector2(1.10, 1.55) * s, F_SPRAY, 1, 4, [Color(body, 0.98), Color(dark.lerp(body, 0.35), 0.98)], true, 0.0, 0.02)
	var arc_n := _n(10 + 4 * int(corrosive), d)
	for i: int in arc_n:
		var ang := (float(i) / maxf(float(arc_n), 1.0)) * TAU + randf_range(-0.24, 0.24)
		_emit(ADD, base + up * 0.14, Vector3(cos(ang), 0, sin(ang)) * randf_range(2.0, 5.4) * s + Vector3.UP * randf_range(3.6, 6.4) * s, -13.5, 0.35, 0.0, randf_range(0.34, 0.58), 0.048 * s, 0.055, F_STREAK, 1, STREAK, Color(glow * 1.5, 0.92 * fa))
	_burst_smoke(_n(8, d), base + up * 0.12, Vector3.ZERO, up, 1.25, Vector2(2.4, 4.8) * s, Vector2(2.0, 3.6), -14.0, 0.16, floor_y + 0.03, Vector2(0.45, 0.72), 0.11 * s, Vector2(0.055, 0.055), F_DROP, 1, 1, [Color(dark.lerp(body, 0.45), 1.0)], false)
	_burst_chunks(_n(4, d), base + up * 0.16, 0.0, up, 1.15, Vector2(2.2, 4.2) * s, Vector2(2.2, 3.8), Vector3.ZERO, -15.5, floor_y, Vector2(0.65, 1.15), Vector2(0.05, 0.085) * s, [Color(glow.lerp(body, 0.45), 1.6)], 1.5)
	_burst_smoke(_n(5, d), base + Vector3.UP * 0.16 * s, Vector3(0.75, 0, 0.75) * s, Vector3.UP, 0.25, Vector2(0.95, 1.65), Vector2.ZERO, 0.35, 1.0, NO_FLOOR, Vector2(1.05, 1.65), 0.40 * s, Vector2(1.15, 1.65) * s, F_STEAM, 4, 1, [mist], false, 0.0, 0.04, 0.03)
	_emit(DECALS, base + gnorm * 0.02, gnorm, 0, 0, 0, 0.72, 0.34 * s, radius * 0.80, F_SPLAT + randi() % 4, 1, DECAL, Color(body.lerp(glow, 0.55), 0.82), randf() * TAU)
	_emit(ADD, base + gnorm * 0.025, gnorm, 0, 0, 0, 0.45, 0.26 * s, radius * 0.64, F_SPLAT + randi() % 4, 1, DECAL, Color(glow, 0.58 * fa), randf() * TAU)
	_burst_decals(_n(3, d), base, gnorm, Vector2(0.25, radius * 0.58), Vector3.ZERO, 3.8, 0.12 * s, Vector2(0.38, 0.62) * s, Color(dark.lerp(body, 0.65), 0.92), 0.08, 0.05)

func _acid_shield_splash(at: Vector3, outward: Vector3, corrosive: bool) -> void:
	var dir := _norm(outward, Vector3.UP)
	var fa := _flash_alpha()
	var acid_col := Color(0.50, 0.96, 0.32).lerp(Color(0.72, 1.0, 0.24), float(corrosive))
	var shield_col := Color(0.45, 0.95, 1.0)
	_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.12, 0.32, 0.68, F_SOFT, 1, BILLBOARD, Color(shield_col * 1.2, 0.65 * fa))
	_emit(SMOKE, at, dir * 1.1, -4.5, 2.2, NO_FLOOR, 0.34, 0.22, 0.62, F_SPRAY, 4, BILLBOARD, Color(acid_col.lerp(shield_col, 0.35), 0.85), randf() * TAU)
	_burst_streaks(_n(6, _density(at)), at, dir, 0.95, Vector2(2.2, 4.8), -12.0, 0.5, Vector2(0.20, 0.36), 0.022, 0.032, [Color(acid_col * 1.3, 0.82 * fa), Color(shield_col * 1.3, 0.82 * fa)])
	_emit(SMOKE, at, Vector3.UP * 0.55 + dir * 0.3, 0.2, 1.4, NO_FLOOR, 0.65, 0.20, 0.58, F_STEAM + randi() % 4, 1, BILLBOARD, Color(shield_col.lerp(acid_col, 0.45), 0.45))
