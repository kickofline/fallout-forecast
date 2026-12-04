class_name CombatFX
extends Node3D
## Pooled combat VFX: muzzle flashes, tracers, material-aware impacts, ichor
## hits and deaths, explosions, corpse dissolves. Local and cosmetic only; it
## reads data every peer already has (traces, despawns, effect events) and
## never touches the network or gameplay state.
##
## Four MultiMesh pools draw everything in four draw calls:
##   ADD     additive sprites (flash, fire, tracers, sparks, glows)
##   SMOKE   screen-door dithered sprites (smoke, dust, steam, ichor)
##   DECAL   dithered surface quads that live longer (holes, splats, scorch)
##   CHUNK   lit PS1-snapped debris boxes
## Every particle is written once when it spawns (three server calls) and the
## shaders evaluate its whole life from the spawn data, so a busy wave costs
## no per-frame script time. Pools are ring buffers: the oldest particle is
## recycled first, which caps cost no matter how many players are firing.
## A decaying "pressure" counter thins effects further under heavy load and
## with distance. Up to four short-lived lights are shared (desktop only).
## Leaf Blower blasts add a small ring of pooled air-cone meshes
## (fx/gust_cone.gdshader), one draw each while live. Pressure Washer shots
## add pooled water-jet tubes (fx/water_jet.gdshader) the same way.
##
## The system node is made on first use under the current scene and no-ops on
## the dedicated server.

const ATLAS := preload("res://fx/fx_atlas.png")
const ADD_SHADER := preload("res://fx/fx_add.gdshader")
const DITHER_SHADER := preload("res://fx/fx_dither.gdshader")
const CHUNK_SHADER := preload("res://fx/fx_chunk.gdshader")
const DISSOLVE_SHADER := preload("res://fx/acid_dissolve.gdshader")
const DOME_SHADER := preload("res://fx/shield_dome.gdshader")
const GUST_SHADER := preload("res://fx/gust_cone.gdshader")
const JET_SHADER := preload("res://fx/water_jet.gdshader")

# Atlas cells (see fx/gen_fx_atlas.py).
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
const CAPACITY := [768, 512, 112, 320]
const CAPACITY_WEB := [256, 192, 40, 96]
const LIGHTS := 4
## Leaf Blower air cones: a small ring of pooled cone meshes (one draw each).
const GUST_CONES := 6
const GUST_CONES_WEB := 4
const GUST_LIFE := 0.34
## Open-end radius / length. Visual only, narrower than the hit cone so the
## sheet frames the crosshair instead of washing over the whole view; the
## shooter's own cone is narrower still.
const GUST_FLARE := 0.42
const GUST_FLARE_LOCAL := 0.32
## Autumn leaf flecks swept up by the blast.
## Pressure Washer jets: shots overlap (0.11 s apart, 0.24 s life) so a held
## trigger reads as one stream; enough for four players hosing at once.
const WATER_JETS := 8
const WATER_JETS_WEB := 5
const JET_LIFE := 0.24
const JET_SPEED := 110.0
## Wall, enemy and player bodies cut the jet short (layers 1, 2, 3).
const JET_MASK := 1 | 2 | 4
const SPLASH := Color(0.82, 0.97, 1.0, 0.85)
const LEAVES := [Color(1.5, 0.66, 0.2), Color(1.25, 0.36, 0.12), Color(1.55, 1.05, 0.3), Color(0.8, 0.5, 0.2)]

## Ichor per infected family: [bright glow, body, dark].
const ICHOR := {
	"acid": [Color(0.68, 1.0, 0.24), Color(0.28, 0.56, 0.14), Color(0.05, 0.12, 0.04)],
	"ice": [Color(0.62, 0.95, 1.0), Color(0.42, 0.66, 0.78), Color(0.08, 0.13, 0.18)],
	"static": [Color(1.0, 0.92, 0.3), Color(0.7, 0.62, 0.16), Color(0.12, 0.1, 0.03)],
	"smog": [Color(0.78, 0.55, 1.0), Color(0.42, 0.36, 0.46), Color(0.08, 0.06, 0.1)],
	"tide": [Color(0.3, 1.0, 0.78), Color(0.14, 0.52, 0.48), Color(0.03, 0.1, 0.1)],
}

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
var _cones: Array[MeshInstance3D] = []
var _cone_mats: Array[ShaderMaterial] = []
var _cone_age := PackedFloat32Array()
var _cone_next := 0
var _jets: Array[MeshInstance3D] = []
var _jet_mats: Array[ShaderMaterial] = []
var _jet_age := PackedFloat32Array()
var _jet_next := 0
var _dissolves: Array = []
var _surface_cache := {}
var _pressure := 0.0
var _forest := -1
var _snap := -1.0


# --- Access ----------------------------------------------------------------

static func system() -> CombatFX:
	if Net.dedicated:
		return null
	if is_instance_valid(_sys) and not _sys.is_queued_for_deletion():
		return _sys
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var host: Node = tree.current_scene if tree.current_scene else tree.root
	_sys = CombatFX.new()
	_sys.name = "CombatFX"
	if host.is_node_ready() and not host.is_queued_for_deletion():
		host.add_child(_sys)
	else:
		host.add_child.call_deferred(_sys)
	return _sys


func _init() -> void:
	var caps: Array = CAPACITY_WEB if _web else CAPACITY
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var add_mat := _material(ADD_SHADER)
	var dither_mat := _material(DITHER_SHADER)
	var chunk_mat := ShaderMaterial.new()
	chunk_mat.shader = CHUNK_SHADER
	_mats = [add_mat, dither_mat, chunk_mat]
	var pool_mats := [add_mat, dither_mat, dither_mat, chunk_mat]
	var names := ["FxAdd", "FxSmoke", "FxDecals", "FxChunks"]
	var huge := AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	for i in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = box if i == CHUNK else quad
		mm.instance_count = caps[i]
		mm.custom_aabb = huge
		_mm.append(mm)
		_next.append(0)
		var inst := MultiMeshInstance3D.new()
		inst.name = names[i]
		inst.multimesh = mm
		inst.material_override = pool_mats[i]
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		inst.custom_aabb = huge
		add_child(inst)
	if not _web:
		for i in LIGHTS:
			var light := OmniLight3D.new()
			light.shadow_enabled = false
			light.light_energy = 0.0
			light.visible = false
			light.omni_attenuation = 1.6
			add_child(light)
			_lights.append(light)
			_light_left.append(0.0)
			_light_life.append(1.0)
			_light_energy.append(0.0)
	var cone_mesh := _gust_cone_mesh(12 if _web else 18, 8)
	for i in (GUST_CONES_WEB if _web else GUST_CONES):
		var mat := ShaderMaterial.new()
		mat.shader = GUST_SHADER
		mat.set_shader_parameter("life", GUST_LIFE)
		var cone := MeshInstance3D.new()
		cone.name = "GustCone%d" % i
		cone.mesh = cone_mesh
		cone.material_override = mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		cone.extra_cull_margin = 0.5
		cone.visible = false
		add_child(cone)
		_cones.append(cone)
		_cone_mats.append(mat)
		_cone_age.append(GUST_LIFE)
	var jet_mesh := _water_jet_mesh(8 if _web else 10, 8 if _web else 12)
	for i in (WATER_JETS_WEB if _web else WATER_JETS):
		var mat := ShaderMaterial.new()
		mat.shader = JET_SHADER
		mat.set_shader_parameter("life", JET_LIFE)
		mat.set_shader_parameter("speed", JET_SPEED)
		var jet := MeshInstance3D.new()
		jet.name = "WaterJet%d" % i
		jet.mesh = jet_mesh
		jet.material_override = mat
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		jet.extra_cull_margin = 0.5
		jet.visible = false
		add_child(jet)
		_jets.append(jet)
		_jet_mats.append(mat)
		_jet_age.append(JET_LIFE)


## Open flared cone along -Z: unit length, unit open-end radius, a pinhole
## nozzle at the origin. UV.x wraps around once, UV.y runs nozzle -> open end.
static func _gust_cone_mesh(segments: int, rings: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in rings + 1:
		# A trumpet: it keeps opening up all the way, so seen from behind the
		# nozzle the sheet fans outward instead of closing into a bubble.
		var v := float(r) / rings
		var radius := lerpf(0.012, 1.0, pow(v, 1.15))
		for s in segments + 1:
			var a := TAU * s / segments
			var radial := Vector3(cos(a), sin(a), 0.0)
			verts.append(radial * radius + Vector3(0, 0, -v))
			normals.append((radial + Vector3(0, 0, 0.4)).normalized())
			uvs.append(Vector2(float(s) / segments, v))
	for r in rings:
		for s in segments:
			var i := r * (segments + 1) + s
			var j := i + segments + 1
			indices.append_array([i, j, i + 1, i + 1, j, j + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Two coaxial open tubes along -Z, unit length: a thin glassy core
## (COLOR.r = 0) inside a spray sheath (COLOR.r = 1) that opens to unit radius
## at the far end. UV.x wraps around once, UV.y runs nozzle -> far end.
static func _water_jet_mesh(segments: int, rings: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for shell in 2:
		var base := verts.size()
		for r in rings + 1:
			var v := float(r) / rings
			var radius := lerpf(0.09, 0.26, v) if shell == 0 else lerpf(0.12, 1.0, pow(v, 0.8))
			for s in segments + 1:
				var a := TAU * s / segments
				var radial := Vector3(cos(a), sin(a), 0.0)
				verts.append(radial * radius + Vector3(0, 0, -v))
				normals.append(radial)
				uvs.append(Vector2(float(s) / segments, v))
				colors.append(Color(shell, 0, 0))
		for r in rings:
			for s in segments:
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
	var snap := 0.0 if _web or WebMaterials.emulate_web_look() or not Settings.retro_enabled else 120.0
	for mat in _mats:
		mat.set_shader_parameter("now", clock)
		if snap != _snap:
			mat.set_shader_parameter("snap", snap)
	_snap = snap
	_pressure *= exp(-2.5 * delta)
	for i in _lights.size():
		if _light_left[i] <= 0.0:
			continue
		_light_left[i] -= delta
		var k := clampf(_light_left[i] / _light_life[i], 0.0, 1.0)
		_lights[i].light_energy = _light_energy[i] * k * k
		if _light_left[i] <= 0.0:
			_lights[i].visible = false
	if not _dissolves.is_empty():
		_tick_dissolves(delta)
	for i in _cones.size():
		if _cone_age[i] >= GUST_LIFE:
			continue
		_cone_age[i] += delta
		if _cone_age[i] >= GUST_LIFE:
			_cones[i].visible = false
		else:
			_cone_mats[i].set_shader_parameter("age", _cone_age[i])
	for i in _jets.size():
		if _jet_age[i] >= JET_LIFE:
			continue
		_jet_age[i] += delta
		if _jet_age[i] >= JET_LIFE:
			_jets[i].visible = false
		else:
			_jet_mats[i].set_shader_parameter("age", _jet_age[i])


# --- Emitters --------------------------------------------------------------

## One sprite. `extra`: floor y (billboards) or stop time (streaks).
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


func _chunk(pos: Vector3, vel: Vector3, gravity: float, floor_y: float, life: float, size: float,
		color: Color, elongation := 1.0, delay := 0.0) -> void:
	var mm := _mm[CHUNK]
	var i := _next[CHUNK]
	_next[CHUNK] = (i + 1) % mm.instance_count
	var spin := randf_range(8.0, 22.0)
	mm.set_instance_transform(i, Transform3D(Basis(vel, Vector3(gravity, spin, floor_y), Vector3(clock + delay, life, size)), pos))
	mm.set_instance_color(i, color)
	var axis := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1))
	mm.set_instance_custom_data(i, Color(axis.x, axis.y, axis.z, elongation))
	_pressure += 1.0


func _light(at: Vector3, color: Color, energy: float, light_range: float, life: float) -> void:
	if _lights.is_empty():
		return
	energy *= Settings.flash_scale()
	var best := 0
	for i in _lights.size():
		if _light_left[i] < _light_left[best]:
			best = i
	var light := _lights[best]
	light.global_position = at
	light.light_color = color
	light.omni_range = light_range
	light.light_energy = energy
	light.visible = true
	_light_left[best] = life
	_light_life[best] = life
	_light_energy[best] = energy


## Count multiplier from distance to the camera and current load.
func _density(at: Vector3) -> float:
	var k := 1.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam:
		var d := cam.global_position.distance_to(at)
		k = clampf(1.45 - d / 32.0, 0.3, 1.0)
		if d > 3.0 and cam.is_position_behind(at):
			k *= 0.35
	var soft := 110.0 if _web else 320.0
	var hard := 320.0 if _web else 950.0
	k *= clampf(1.0 - (_pressure - soft) / (hard - soft), 0.2, 1.0)
	return k * (0.6 if _web else 1.0)


static func _n(count: int, k: float) -> int:
	return 0 if count <= 0 else maxi(1, roundi(count * k))


static func _jitter(scale: float) -> Vector3:
	return Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * scale


static func _hemi(normal: Vector3, spread := 1.0) -> Vector3:
	var v := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread + normal
	return v.normalized() if v.length_squared() > 0.0001 else normal


func _floor_below(at: Vector3, reach := 6.0) -> float:
	if not is_inside_tree():
		return at.y - 1.0
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.25, at + Vector3.DOWN * reach, 1))
	return (hit.position as Vector3).y if not hit.is_empty() else NO_FLOOR


func _ground_hit(at: Vector3, reach := 6.0) -> Dictionary:
	if not is_inside_tree():
		return {}
	return get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.3, at + Vector3.DOWN * reach, 1))


static func _flash_alpha() -> float:
	return 0.35 if BroadcastUI.reduced_flash() else 1.0


static func _raining() -> float:
	return clampf(float(WeatherManager.get("storm_intensity")), 0.0, 1.0) if WeatherManager else 0.0


# --- Public API (static; all safe to call anywhere) -------------------------

## Muzzle blast. style: gun, shotgun, heavy, nail, water, air, zap, emp.
## `local` = the first-person view-model muzzle (~0.5 m from the eye).
static func muzzle(at: Vector3, dir: Vector3, color: Color, style := "gun", local := false) -> void:
	var s := system()
	if s:
		s._muzzle(at, dir, color, style, local)


static func tracer(from: Vector3, to: Vector3, color: Color, heavy := false) -> void:
	var s := system()
	if s:
		s._tracer(from, to, color, heavy)


## Bullet impact on the world. code: 1 surface, 3 metal (from the trace).
static func impact(at: Vector3, from: Vector3, code: int, small := false) -> void:
	var s := system()
	if s:
		s._impact(at, from, code, small)


## Bullet into an infected. `kind` picks the ichor (see ichor_kind).
static func flesh_hit(at: Vector3, dir: Vector3, kind := "acid", heavy := false) -> void:
	var s := system()
	if s:
		s._flesh(at, dir, kind, heavy)


static func enemy_death(at: Vector3, throw_vec: Vector3, critical: bool, kind := "acid") -> void:
	var s := system()
	if s:
		s._death(at, throw_vec, critical, kind)


## Corpse acid-dissolve and sizzle (the corpse model sinks on its own).
static func dissolve(model: Node3D, duration: float, kind := "acid") -> void:
	var s := system()
	if s:
		s._start_dissolve(model, duration, kind)


## style: frag, rocket, rod.
static func explosion(at: Vector3, radius: float, style := "frag", color := Color(1, 0.6, 0.25)) -> void:
	var s := system()
	if s:
		s._explosion(at, radius, style, color)


static func sparks(at: Vector3, outward: Vector3, count: int, color := Color(1.0, 0.85, 0.45)) -> void:
	var s := system()
	if s:
		s._sparks(at, outward, count, color)


static func puff(at: Vector3, color: Color, size: float, life: float) -> void:
	var s := system()
	if s:
		s._puff(at, color, size, life)


## Leaf Blower blast: an expanding cone of rushing air from `at` along `dir`,
## cut short by the first wall within `reach`, with mist, rain spray and
## swept-up leaves riding it. `local` = the shooter's own first-person view.
static func gust(at: Vector3, dir: Vector3, reach: float, color: Color, local := false) -> void:
	var s := system()
	if s:
		s._gust(at, dir, reach, color, local)


## Wind-swirl puff where a gust strikes something; `from` is the nozzle.
static func gust_hit(at: Vector3, from: Vector3) -> void:
	var s := system()
	if s:
		s._gust_swirl(at, from.direction_to(at), 1.0)


## Pressure Washer shot: a high-pressure water jet from `at` along `dir`, cut
## short by the first body within `reach`, with droplets and mist riding it
## and a splash where it lands on a wall or a teammate (infected splashes come
## from the confirmed traces via wash_hit). `local` = the shooter's own view.
static func wash(at: Vector3, dir: Vector3, reach: float, color: Color, local := false) -> void:
	var s := system()
	if s:
		s._wash(at, dir, reach, color, local)


## Water splash where a washer jet strikes an infected; `from` is the nozzle.
static func wash_hit(at: Vector3, from: Vector3) -> void:
	var s := system()
	if s:
		var dir := from.direction_to(at)
		s._wash_splash(at, -dir, dir, 1.15)


static func light(at: Vector3, color: Color, energy: float, life: float, light_range := 6.0) -> void:
	var s := system()
	if s:
		s._light(at, color, energy, light_range, life)


## Zone ambience ticks from deployed throwables (bleach fizz, flare sputter).
static func zone_tick(id: String, at: Vector3, radius: float, color: Color) -> void:
	var s := system()
	if s:
		s._zone_tick(id, at, radius, color)


## Corrosive acid/spore landing burst: splatter crown, arcing droplets, mist & bubbling residue.
static func acid_burst(at: Vector3, radius := 2.5, corrosive := true, normal := Vector3.UP) -> void:
	var s := system()
	if s:
		s._acid_burst(at, radius, corrosive, normal)


## Acid/spore glob splashing harmlessly off a Shield Dome shell.
static func acid_shield_splash(at: Vector3, outward := Vector3.UP, corrosive := true) -> void:
	var s := system()
	if s:
		s._acid_shield_splash(at, outward, corrosive)


static func ichor_kind(enemy_name: String) -> String:
	match enemy_name.to_lower():
		"sleet", "hailstone":
			return "ice"
		"static", "thunderhead":
			return "static"
		"smog":
			return "smog"
		"undertow":
			return "tide"
	return "acid"


## Shield Dome shell material (one per dome so it can pulse on its own).
static func dome_material(color: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = DOME_SHADER
	mat.set_shader_parameter("tint", Color(color, 1.0))
	mat.set_shader_parameter("rain", _raining())
	return mat


## Warm-up: draw every pool and the dome / dissolve shaders once.
static func warm(holder: Node3D, at: Vector3, right: Vector3, up: Vector3) -> void:
	var s := system()
	if s == null:
		return
	s._muzzle(at - right * 0.8, right, Color(1, 0.8, 0.4), "shotgun", false)
	s._tracer(at - right * 1.2, at + right * 1.2, Color(1, 0.8, 0.5), false)
	s._impact_kind(at + up * 0.4, -up, "concrete", false)
	s._flesh(at + right * 0.6, right, "acid", false)
	s._chunk(at + up * 0.2, up, -1.0, NO_FLOOR, 0.6, 0.08, Color(0.6, 1.0, 0.2, 1.6))
	s._gust(at + up * 0.6 - right * 1.0, right, 2.4, Color(0.73, 0.96, 0.66), false)
	s._wash(at + up * 0.9 - right * 1.0, right, 2.4, Color(0.44, 0.91, 0.97), false)
	s._emit(DECALS, at - up * 0.3, -Vector3(0, 0, 1).rotated(Vector3.UP, 0.3), 0, 0, 0, 0.6, 0.3, 0.3, F_SPLAT, 1, DECAL, Color(0.3, 0.5, 0.1))
	var dome := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 0.5
	sphere.is_hemisphere = true
	sphere.radial_segments = 8
	sphere.rings = 3
	dome.mesh = sphere
	dome.material_override = dome_material(Color(0.4, 0.95, 1.0))
	dome.position = at + right * 1.6
	holder.add_child(dome)
	var body := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.3
	body.mesh = cube
	var overlay := ShaderMaterial.new()
	overlay.shader = DISSOLVE_SHADER
	overlay.set_shader_parameter("progress", 0.5)
	body.material_overlay = overlay
	body.position = at - right * 1.6
	holder.add_child(body)


# --- Effects ---------------------------------------------------------------

func _muzzle(at: Vector3, dir: Vector3, color: Color, style: String, local: bool) -> void:
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var k := 0.3 if local else 1.0
	var fa := _flash_alpha()
	var hot := color.lerp(Color(1.0, 0.95, 0.82), 0.6)
	var d := _density(at)
	match style:
		"water":
			# Pressurised nozzle spray: a cold mist bloom and a tight pressure
			# ring (no fire, no light), with overspray beading off the tip.
			var wet := color.lerp(Color(0.9, 1.0, 1.0), 0.55)
			for i in _n(2, d):
				var v := (dir + _jitter(0.22)) * randf_range(3.0, 5.5)
				_emit(SMOKE, at + dir * 0.08 * k, v, -2.0, 4.0, NO_FLOOR, randf_range(0.2, 0.32), 0.04 * k, 0.26 * k,
						F_SPRAY + randi() % 4, 1, BILLBOARD, Color(wet, 0.5), randf() * TAU)
			if not local:
				_emit(ADD, at + dir * 0.06, dir, 0, 0, NO_FLOOR, 0.1, 0.03, 0.24, F_RING, 1, RING,
						Color(wet * 0.9, 0.55), randf() * TAU)
			_emit(ADD, at + dir * 0.05 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.06, 0.1 * k, 0.16 * k, F_SOFT, 1, BILLBOARD,
					Color(wet, 0.3))
			if not local:
				for i in _n(3, d):
					var v := (dir * 0.6 + _jitter(0.7)).normalized() * randf_range(2.0, 4.0)
					_emit(ADD, at, v, -9.0, 1.0, 0.0, randf_range(0.14, 0.24), 0.012, 0.03, F_STREAK, 1, STREAK,
							Color(wet * 1.2, 0.7))
			return
		"air":
			# Soft wispy puff and a pressure ring (no fire, no light).
			for i in _n(3, d):
				_emit(SMOKE, at + dir * 0.15 * k, dir * randf_range(5.0, 8.0) + _jitter(0.6), 0.0, 3.5, NO_FLOOR,
						randf_range(0.3, 0.45), 0.06 * k, 0.45 * k, F_DUST + randi() % 2, 1, BILLBOARD, Color(0.82, 0.92, 0.78, 0.4), randf() * TAU)
			_emit(ADD, at + dir * 0.12 * k, dir, 0, 0, NO_FLOOR, 0.16, 0.05 * k, 0.5 * k, F_RING, 1, RING,
					Color(0.8, 1.0, 0.95, 0.45), randf() * TAU)
			_emit(ADD, at + dir * 0.1 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.09, 0.18 * k, 0.32 * k, F_SOFT, 1, BILLBOARD,
					Color(color.lerp(Color(0.85, 1.0, 1.0), 0.5), 0.22))
			return
		"zap", "emp":
			var arc_color := Color(color, 1.0) * 1.4
			for i in 2:
				_emit(ADD, at + dir * 0.06 * k, dir * 0.4, 0, 0, NO_FLOOR, 0.06, 0.28 * k, 0.36 * k, F_ARC + randi() % 4, 1, BILLBOARD,
						Color(arc_color, fa), randf() * TAU)
			_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.22 * k, 0.3 * k, F_SOFT, 1, BILLBOARD, Color(color, 0.8 * fa))
			if not local:
				_light(at + dir * 0.2, color, 1.6, 4.0, 0.07)
			return
	var big := 1.0
	match style:
		"shotgun":
			big = 1.45
		"heavy":
			big = 1.25
		"nail":
			big = 0.6
	# Front-on star, side flame(s) and a hot core.
	_emit(ADD, at + dir * 0.05 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.055, 0.4 * k * big, 0.55 * k * big,
			F_STAR + randi() % 4, 1, BILLBOARD, Color(hot * 1.3, fa), randf() * TAU)
	var flames := 3 if style == "shotgun" else 1
	var length := 0.6 * k * big
	for i in flames:
		var fdir := dir if i == 0 else (dir + _jitter(0.22)).normalized()
		var speed := length / 0.03
		# Born 0.03 s ago so the flame is fully out on its first frame.
		_emit(ADD, at, fdir * speed, 0, 0, 0.03, 0.075, 0.24 * k * big, 0.03, F_FLAME + randi() % 4, 1, STREAK,
				Color(hot * 1.2, fa), 0.0, 0.0, -0.03)
	_emit(ADD, at + dir * 0.08 * k, Vector3.ZERO, 0, 0, NO_FLOOR, 0.08, 0.5 * k * big, 0.8 * k * big, F_SOFT, 1, BILLBOARD,
			Color(color.lerp(Color(1, 0.6, 0.25), 0.4), 0.55 * fa))
	# Gun smoke curling forward and up.
	var smoke := _n(3 if style == "shotgun" else 2, d)
	for i in smoke:
		var v := dir * randf_range(0.8, 1.8) + Vector3.UP * randf_range(0.15, 0.45) + _jitter(0.25)
		_emit(SMOKE, at + dir * 0.12 * k, v, 0.45, 2.6, NO_FLOOR, randf_range(0.7, 1.1), 0.08 * k * big, 0.6 * k * big,
				F_SMOKE, 8, BILLBOARD, Color(0.66, 0.65, 0.63, 0.5 if local else 0.65), randf() * TAU, 0.0, i * 0.03)
	if style == "shotgun" and not local:
		for i in _n(4, d):
			var v := (dir + _jitter(0.3)).normalized() * randf_range(7.0, 12.0)
			_emit(ADD, at, v, -9.0, 1.0, 0.0, randf_range(0.12, 0.22), 0.012, 0.02, F_STREAK, 1, STREAK, Color(1.5, 0.85, 0.35, 1.0))
	_light(at + dir * 0.25, color.lerp(Color(1.0, 0.72, 0.38), 0.5), 2.2 * big, 5.0 + 2.0 * big, 0.06)


func _gust(at: Vector3, dir: Vector3, reach: float, color: Color, local: bool) -> void:
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var length := reach
	var wall := {}
	if is_inside_tree():
		var query := PhysicsRayQueryParameters3D.create(at, at + dir * reach, 1)
		wall = get_world_3d().direct_space_state.intersect_ray(query)
		if not wall.is_empty():
			length = maxf(at.distance_to(wall.position), 0.8)
	if not _cones.is_empty():
		var i := _cone_next
		_cone_next = (i + 1) % _cones.size()
		var facing := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT)
		var radius := length * (GUST_FLARE_LOCAL if local else GUST_FLARE)
		_cones[i].transform = Transform3D(facing.scaled_local(Vector3(radius, radius, length)), at)
		var mat := _cone_mats[i]
		mat.set_shader_parameter("age", 0.0)
		mat.set_shader_parameter("seed", randf() * 10.0)
		mat.set_shader_parameter("reach_m", length)
		mat.set_shader_parameter("blocked", 0.0 if wall.is_empty() else 1.0)
		mat.set_shader_parameter("tint", color.lerp(Color(0.78, 1.0, 1.0), 0.3))
		mat.set_shader_parameter("strength", 0.8 if local else 1.0)
		_cones[i].visible = true
		_cone_age[i] = 0.0
	# Riders start a little way out so nothing smears across the shooter's lens.
	var start := at + dir * (0.55 if local else 0.25)
	var d := _density(start)
	var speed := clampf(length * 1.4, 5.0, 15.0)
	# Swept mist.
	for i in _n(3, d):
		var v := (dir + _jitter(0.16)).normalized() * speed * randf_range(0.7, 1.0)
		_emit(SMOKE, start + _jitter(0.08), v, 0.2, 2.4, NO_FLOOR, randf_range(0.42, 0.6), 0.12, randf_range(0.7, 1.1),
				F_DUST + randi() % 2, 1, BILLBOARD, Color(0.8, 0.95, 0.9, 0.3), randf() * TAU, 0.0, i * 0.03)
	# Rain spray blown along the cone.
	for i in _n(5, d):
		var v := (dir + _jitter(0.24)).normalized() * speed * randf_range(1.0, 1.4)
		_emit(ADD, start + _jitter(0.05), v, -6.0, 1.4, 0.0, randf_range(0.24, 0.38), 0.014, 0.035, F_STREAK, 1, STREAK,
				Color(0.75, 0.95, 1.0, 0.6), 0.0, 0.0, randf() * 0.05)
	# Tumbling autumn leaves.
	for i in _n(4, d):
		var v := (dir + _jitter(0.3) + Vector3.UP * 0.12).normalized() * speed * randf_range(0.55, 0.95)
		var size := randf_range(0.045, 0.07)
		_emit(SMOKE, start + _jitter(0.1), v, -3.0, 1.5, NO_FLOOR, randf_range(0.55, 0.85), size, size * 1.2,
				F_SPLAT + randi() % 2, 1, BILLBOARD, LEAVES[randi() % LEAVES.size()], randf() * TAU, 0.0, randf() * 0.06)
	if not wall.is_empty():
		_gust_swirl(wall.position, dir, 0.8, wall.normal)


## Wind swirl: dust curling around the blast axis, an expanding ring, a few
## leaves knocked loose. `dir` is the blast direction at the hit.
func _gust_swirl(at: Vector3, dir: Vector3, k: float, normal := Vector3.ZERO) -> void:
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	var back := normal if normal.length_squared() > 0.01 else -dir
	var spot := at + back * 0.08
	var d := _density(spot)
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT).normalized()
	var up := side.cross(dir).normalized()
	for i in _n(3, d):
		var a := TAU * (i / 3.0) + randf() * 0.8
		var tangent := (side * cos(a) + up * sin(a))
		var v := tangent.cross(dir) * randf_range(1.6, 2.6) + tangent * 0.8 + back * 0.6
		_emit(SMOKE, spot + tangent * 0.12, v, 0.3, 3.0, NO_FLOOR, randf_range(0.4, 0.55), 0.12 * k, 0.55 * k,
				F_DUST + randi() % 2, 1, BILLBOARD, Color(0.82, 0.94, 0.88, 0.38), randf() * TAU)
	_emit(ADD, spot, back, 0, 0, NO_FLOOR, 0.26, 0.1 * k, 0.9 * k, F_RING, 1, RING,
			Color(0.8, 1.0, 0.95, 0.55), randf() * TAU)
	for i in _n(2, d):
		var v := (back + _jitter(0.7) + Vector3.UP * 0.5).normalized() * randf_range(1.5, 3.0)
		_emit(SMOKE, spot, v, -3.5, 1.2, NO_FLOOR, randf_range(0.5, 0.7), 0.05, 0.06, F_SPLAT + randi() % 2, 1, BILLBOARD,
				LEAVES[randi() % LEAVES.size()], randf() * TAU)


func _wash(at: Vector3, dir: Vector3, reach: float, color: Color, local: bool) -> void:
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var length := reach
	var hit := {}
	if is_inside_tree():
		var query := PhysicsRayQueryParameters3D.create(at, at + dir * reach, JET_MASK)
		hit = get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			length = maxf(at.distance_to(hit.position), 0.4)
	var wet := color.lerp(Color(0.92, 1.0, 1.0), 0.45)
	if not _jets.is_empty():
		var i := _jet_next
		_jet_next = (i + 1) % _jets.size()
		var facing := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT)
		var radius := (0.2 + 0.013 * length) * (0.8 if local else 1.0)
		var shape := facing.scaled_local(Vector3(radius, radius, length))
		_jets[i].transform = Transform3D(shape, at)
		var mat := _jet_mats[i]
		mat.set_shader_parameter("age", 0.0)
		mat.set_shader_parameter("seed", randf() * 10.0)
		mat.set_shader_parameter("reach_m", length)
		mat.set_shader_parameter("blocked", 0.0 if hit.is_empty() else 1.0)
		mat.set_shader_parameter("tint", color)
		mat.set_shader_parameter("strength", 0.85 if local else 1.0)
		mat.set_shader_parameter("clear_center", 1.0 if local else 0.0)
		mat.set_shader_parameter("arc", shape.inverse() * Vector3.UP * (0.0016 * length * length))
		_jets[i].visible = true
		_jet_age[i] = 0.0
	# Riders start a little way out so nothing smears across the shooter's lens.
	var start := at + dir * (0.4 if local else 0.15)
	var span := maxf(length - start.distance_to(at), 0.1)
	var d := _density(start + dir * span * 0.5)
	# Beads of water flung along the jet, slowed and dropping as they go.
	for i in _n(4, d):
		var v := (dir + _jitter(0.035)).normalized() * randf_range(32.0, 46.0)
		var stop := span / v.length()
		_emit(ADD, start + _jitter(0.02), v, -6.0, 0.0, stop, stop + 0.05, 0.016, 0.05, F_STREAK, 1, STREAK,
				Color(wet * 1.25, 0.75), 0.0, 0.0, randf() * 0.04)
	# Spray shed off the sides of the stream, arcing down as it slows.
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT).normalized()
	for i in _n(3, d):
		var p := start + dir * span * randf_range(0.2, 0.9)
		var out := (side * randf_range(-1.0, 1.0) + Vector3.UP * randf_range(-0.3, 0.8)).normalized()
		var v := dir * randf_range(7.0, 13.0) + out * randf_range(1.5, 3.0)
		_emit(ADD, p, v, -11.0, 1.2, 0.0, randf_range(0.2, 0.32), 0.014, 0.03, F_STREAK, 1, STREAK,
				Color(wet * 1.15, 0.7), 0.0, 0.0, randf() * 0.05)
	# Mist puffs peeling off the stream and drifting.
	for i in _n(2, d):
		var p := start + dir * span * randf_range(0.25, 0.9)
		_emit(SMOKE, p + _jitter(0.05), dir * randf_range(2.0, 4.0) + _jitter(0.5), 0.3, 3.0, NO_FLOOR,
				randf_range(0.3, 0.45), 0.08, randf_range(0.3, 0.5), F_SPRAY + randi() % 4, 1, BILLBOARD,
				Color(wet, 0.32), randf() * TAU, 0.0, randf() * 0.05)
	# Glistening sparkles on the stream.
	for i in _n(2 if local else 3, d):
		var p := start + dir * span * randf_range(0.15, 0.95)
		_emit(ADD, p + _jitter(0.04), dir * 6.0, 0, 0, NO_FLOOR, 0.07, 0.04, 0.09, F_GLINT, 1, BILLBOARD,
				Color(1.3, 1.4, 1.4, 0.8 * _flash_alpha()), randf() * TAU, 0.0, randf() * 0.08)
	if not hit.is_empty() and not WeaponCombat.is_damageable(hit.collider):
		_wash_splash(hit.position, hit.normal, dir, 1.0)


## Pressure-wash splash: a frothy crown and ring off the surface, glistening
## droplets sprayed back out around the reflected jet, a drifting mist puff
## and, now and then, a wet patch. `normal` faces out of the surface.
func _wash_splash(at: Vector3, normal: Vector3, dir: Vector3, k: float) -> void:
	if normal.length_squared() < 0.01:
		normal = -dir
	normal = normal.normalized()
	var spot := at + normal * 0.05
	var d := _density(spot)
	var fa := _flash_alpha()
	var bounce := dir.bounce(normal) if dir.length_squared() > 0.0001 else normal
	var puddle := normal.y > 0.7 and _in_puddle(at)
	# Droplet spray: a cone around the deflected jet plus a radial fringe.
	for i in _n(9, d):
		var fan := (bounce * 0.6 + normal * 0.6 + _jitter(0.75)).normalized()
		var v := fan * randf_range(3.0, 7.0) * k
		_emit(ADD, spot, v, -13.0, 0.5, 0.0, randf_range(0.22, 0.38), 0.02, 0.045, F_STREAK, 1, STREAK,
				Color(1.05, 1.25, 1.3, 0.85 * fa))
	for i in _n(4, d):
		var v := (_hemi(normal, 0.9) + Vector3.UP * 0.4) * randf_range(1.6, 3.2) * k
		_emit(SMOKE, spot, v, -11.0, 0.3, NO_FLOOR, randf_range(0.28, 0.42), 0.05, 0.03, F_DROP, 1, BILLBOARD,
				SPLASH, randf() * TAU)
	# Frothy crown burst and a ring racing over the surface.
	_emit(SMOKE, spot + normal * 0.06, normal * 0.8, -1.5, 3.0, NO_FLOOR, 0.24, 0.18 * k, 0.7 * k, F_SPLASH, 4, BILLBOARD,
			Color(0.86, 0.98, 1.0, 0.8), randf() * TAU)
	_emit(ADD, spot, normal, 0, 0, NO_FLOOR, 0.22, 0.08 * k, 0.75 * k, F_RING, 1, RING,
			Color(0.75, 1.0, 1.05, 0.5 * fa), randf() * TAU)
	_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.12 * k, 0.22 * k, F_GLINT, 1, BILLBOARD,
			Color(1.2, 1.35, 1.4, 0.7 * fa), randf() * TAU)
	if randf() < 0.5:
		_emit(SMOKE, spot + normal * 0.1, normal * 0.6 + Vector3.UP * 0.4, 0.3, 2.2, NO_FLOOR, randf_range(0.5, 0.75),
				0.15, 0.6 * k, F_STEAM + randi() % 4, 1, BILLBOARD, Color(0.8, 0.94, 1.0, 0.3), randf() * TAU)
	if puddle:
		# Into standing water: a tall crown and a wide ripple.
		_emit(SMOKE, at + Vector3.UP * 0.1, Vector3.UP * 0.9, -2.5, 2.4, at.y + 0.02, 0.32, 0.2, 0.6, F_SPLASH, 4, BILLBOARD,
				Color(0.78, 0.94, 1.0, 0.85), 0.0, 0.0, 0.02)
		_emit(ADD, at + Vector3.UP * 0.02, Vector3.UP, 0, 0, NO_FLOOR, 0.4, 0.1, 0.9 * k, F_RING, 1, RING,
				Color(0.7, 0.95, 1.0, 0.45 * fa), randf() * TAU)
	elif randf() < 0.3:
		_emit(DECALS, at, normal, 0, 0, 0, 1.6, 0.14, 0.26, F_SPLAT + randi() % 4, 1, DECAL,
				Color(0.12, 0.16, 0.2, 0.55), randf() * TAU)


## A puddle (layer 5 area) at the surface point.
func _in_puddle(at: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var point := PhysicsPointQueryParameters3D.new()
	point.position = at + Vector3.UP * 0.02
	point.collide_with_areas = true
	point.collide_with_bodies = false
	point.collision_mask = 16
	return not get_world_3d().direct_space_state.intersect_point(point, 1).is_empty()


func _tracer(from: Vector3, to: Vector3, color: Color, heavy: bool) -> void:
	var length := from.distance_to(to)
	if length < 0.3:
		return
	var dir := (to - from) / length
	var speed := 380.0 if heavy else 300.0
	var stop := length / speed
	var hot := color.lerp(Color(1.0, 0.96, 0.85), 0.55)
	var trail := minf(2.6, length) / speed
	_emit(ADD, from, dir * speed, 0, 0, stop, stop + trail + 0.004, 0.06 if heavy else 0.045, trail, F_STREAK, 1, STREAK,
			Color(hot * 1.7, 1.0))
	if not _web:
		# Afterimage: a faint line that hangs for a beat and is reeled in.
		_emit(ADD, from, dir * speed, 0, 0, stop, stop + 0.12, 0.022, 0.1, F_STREAK, 1, STREAK,
				Color(color * 1.2, 0.45 if heavy else 0.35))


func _impact(at: Vector3, from: Vector3, code: int, small: bool) -> void:
	var dir := from.direction_to(at)
	var info := _classify(at, dir)
	var kind: String = info[0]
	if code == 3 and kind != "water":
		kind = "metal"
	_impact_kind(at, info[1], kind, small)


func _impact_kind(at: Vector3, normal: Vector3, kind: String, small: bool) -> void:
	var d := _density(at) * (0.55 if small else 1.0)
	var fa := _flash_alpha()
	var floor_y := _floor_below(at, 4.0)
	var spot := at + normal * 0.04
	match kind:
		"water":
			# Corrosive acid-puddle impact matching the dark oil-emerald & chartreuse puddle palette.
			var acid_t := clampf((_raining() - 0.7) / 0.3, 0.0, 1.0)
			var undertow := GameManager != null and GameManager.has_mutation("undertow")
			var dark_body := Color(0.12, 0.30, 0.16, 0.94).lerp(Color(0.20, 0.48, 0.12, 0.96), acid_t)
			var acid_hi := Color(0.52, 0.92, 0.32, 0.95).lerp(Color(0.72, 1.0, 0.24, 0.98), acid_t)
			var mist_col := Color(0.46, 0.66, 0.46, 0.44).lerp(Color(0.60, 0.88, 0.36, 0.56), acid_t)
			if undertow:
				dark_body = Color(0.08, 0.34, 0.40, 0.94)
				acid_hi = Color(0.32, 0.95, 1.0, 0.96)
				mist_col = Color(0.42, 0.78, 0.84, 0.48)
			# Layered dark wet-slate splash crown + faster luminous corrosive inner crown.
			_emit(SMOKE, at + Vector3.UP * 0.12, Vector3.UP * 0.35, -1.8, 2.2, at.y + 0.04, 0.38, 0.30, 0.72, F_SPLASH, 4, BILLBOARD,
					dark_body)
			_emit(SMOKE, at + Vector3.UP * 0.10, Vector3.UP * 0.55, -2.4, 2.4, at.y + 0.04, 0.30, 0.22, 0.54, F_SPLASH, 4, BILLBOARD,
					Color(acid_hi.r, acid_hi.g, acid_hi.b, 0.88), 0.0, 0.0, 0.018)
			# Fine arcing acid droplet streaks catching light.
			for i in _n(7, d):
				var v := Vector3(randf_range(-1.3, 1.3), randf_range(2.8, 5.0), randf_range(-1.3, 1.3)) * randf_range(0.85, 1.25)
				_emit(ADD, at + Vector3.UP * 0.05, v, -14.0, 0.40, 0.0, randf_range(0.26, 0.42), 0.032, 0.042, F_STREAK, 1, STREAK,
						Color(acid_hi.r * 1.35, acid_hi.g * 1.35, acid_hi.b * 1.35, 0.88 * fa))
			# Heavy dark corrosive liquid droplets falling back onto the puddle.
			for i in _n(5, d):
				var v := Vector3(randf_range(-1.1, 1.1), randf_range(2.2, 3.8), randf_range(-1.1, 1.1)) * randf_range(0.8, 1.25)
				_emit(SMOKE, at + Vector3.UP * 0.03, v, -14.0, 0.15, at.y - 0.02, randf_range(0.32, 0.48), 0.055, 0.035, F_DROP, 1, BILLBOARD,
						dark_body.lerp(acid_hi, 0.35))
			# Sizzling vapor wisp lifting off the disturbed acid.
			for i in _n(2, d):
				var off := Vector3(randf_range(-0.18, 0.18), 0.06, randf_range(-0.18, 0.18))
				_emit(SMOKE, at + off, Vector3.UP * randf_range(0.55, 0.95), 0.25, 1.4, NO_FLOOR, randf_range(0.65, 1.05),
						0.18, randf_range(0.50, 0.74), F_STEAM + randi() % 4, 1, BILLBOARD, mist_col, 0.0, 0.0, i * 0.04)
			# Corrosive glint over a broken patch of spray.
			_emit(ADD, at + Vector3.UP * 0.06, Vector3.ZERO, 0, 0, NO_FLOOR, 0.08, 0.18, 0.34, F_SOFT, 1, BILLBOARD,
					Color(acid_hi.r, acid_hi.g, acid_hi.b, 0.48 * fa))
			_emit(DECALS, at + Vector3.UP * 0.02, Vector3.UP, 0, 0, 0, 0.65, 0.18, 0.78, F_SPLAT + randi() % 4, 1, DECAL,
					Color(dark_body.lerp(acid_hi, 0.58), 0.78), randf() * TAU)
			_emit(ADD, at + Vector3.UP * 0.025, Vector3.UP, 0, 0, 0, 0.42, 0.12, 0.53, F_SPLAT + randi() % 4, 1, DECAL,
					Color(acid_hi.r, acid_hi.g, acid_hi.b, 0.52 * fa), randf() * TAU)
			return
		"metal":
			_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.32, 0.46, F_GLINT, 1, BILLBOARD, Color(1.6, 1.4, 1.0, fa), randf() * TAU)
			_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.06, 0.25, 0.4, F_SOFT, 1, BILLBOARD, Color(1.4, 0.95, 0.55, 0.8 * fa))
			_sparks(spot, normal, _n(7, d), Color(1.0, 0.8, 0.4))
			_emit(SMOKE, spot, normal * 0.5, 0.3, 2.5, NO_FLOOR, 0.6, 0.08, 0.4, F_SMOKE, 8, BILLBOARD, Color(0.5, 0.5, 0.52, 0.5), randf() * TAU)
			_emit(DECALS, at, normal, 0, 0, 0, 7.0, 0.055, 0.08, F_HOLE, 1, DECAL, Color(0.42, 0.42, 0.46), randf() * TAU)
			return
	var dust := Color(0.68, 0.64, 0.58, 0.85)
	var bits := Color(0.46, 0.44, 0.41, 0.0)
	var hole := Color(0.55, 0.52, 0.5)
	var elong := 1.0
	var chunks := 3
	var spark_count := 2
	match kind:
		"wood":
			dust = Color(0.62, 0.5, 0.36, 0.75)
			bits = Color(0.55, 0.38, 0.22, 0.0)
			hole = Color(0.45, 0.33, 0.22)
			elong = 4.0
			chunks = 4
			spark_count = 0
		"dirt":
			dust = Color(0.42, 0.34, 0.26, 0.85)
			bits = Color(0.25, 0.2, 0.15, 0.0)
			hole = Color(0.3, 0.25, 0.2)
			chunks = 4
			spark_count = 0
	for i in _n(3, d):
		var v := (normal * randf_range(0.6, 1.4) + _jitter(0.45)) + Vector3.UP * 0.2
		_emit(SMOKE, spot, v, -0.5, 2.8, NO_FLOOR, randf_range(0.6, 0.95), 0.12, randf_range(0.6, 0.8), F_SMOKE, 8, BILLBOARD,
				dust, randf() * TAU, 0.0, i * 0.02)
	_emit(SMOKE, spot, normal * 2.2, -3.0, 3.0, NO_FLOOR, 0.24, 0.1, 0.36, F_DUST + randi() % 2, 1, BILLBOARD,
			Color(dust, 1.0), randf() * TAU)
	for i in _n(chunks, d):
		var v := _hemi(normal, 0.75) * randf_range(2.0, 4.0) + Vector3.UP * 1.2
		_chunk(spot, v, -15.0, floor_y, randf_range(1.0, 1.6), randf_range(0.03, 0.055), bits, elong)
	for i in _n(spark_count, d):
		var v := _hemi(normal, 0.8) * randf_range(4.0, 7.0)
		_emit(ADD, spot, v, -9.0, 0.5, 0.0, randf_range(0.1, 0.18), 0.02, 0.03, F_STREAK, 1, STREAK, Color(1.5, 1.0, 0.55, fa))
	_emit(ADD, spot, Vector3.ZERO, 0, 0, NO_FLOOR, 0.05, 0.22, 0.34, F_SOFT, 1, BILLBOARD, Color(1.2, 0.95, 0.65, 0.7 * fa))
	_emit(DECALS, at, normal, 0, 0, 0, 8.0, 0.07, 0.1, F_HOLE, 1, DECAL, hole, randf() * TAU)


func _classify(at: Vector3, dir: Vector3) -> Array:
	if not is_inside_tree():
		return ["concrete", -dir]
	var space := get_world_3d().direct_space_state
	var point := PhysicsPointQueryParameters3D.new()
	point.position = at + Vector3.UP * 0.02
	point.collide_with_areas = true
	point.collide_with_bodies = false
	point.collision_mask = 16
	if not space.intersect_point(point, 1).is_empty():
		return ["water", Vector3.UP]
	var ray := PhysicsRayQueryParameters3D.create(at - dir * 0.3, at + dir * 0.3, 1)
	var hit := space.intersect_ray(ray)
	if hit.is_empty():
		return ["concrete", -dir]
	var normal: Vector3 = hit.normal
	var collider := hit.collider as Node
	var key := collider.get_instance_id() if collider else 0
	var kind: String = _surface_cache.get(key, "")
	if kind.is_empty():
		kind = _surface_of(collider)
		_surface_cache[key] = kind
	if kind == "concrete" and normal.y > 0.7 and _in_forest():
		kind = "dirt"
	return [kind, normal]


const STONE_WORDS := ["stone", "rock", "grave", "wall", "building", "chapel", "outcrop", "brick", "concrete", "curb", "road", "street"]
const WOOD_WORDS := ["wood", "fence", "porch", "crate", "pallet", "log", "cabin", "bench", "stall", "tree", "maple", "pine",
		"gazebo", "shed", "pier", "deck", "dock", "boardwalk", "lean", "barn", "post", "awning", "plank"]
const METAL_WORDS := ["metal", "container", "vehicle", "railing", "sedan", "van", "suv", "truck", "car", "freight", "crane",
		"boat", "grate", "pipe", "lamp", "mailbox", "sign", "barrier", "pump", "tank", "vending", "station", "drum"]
const DIRT_WORDS := ["grass", "lawn", "park", "dirt", "field", "yard", "cemetery", "garden", "trail", "meadow", "campground", "forest", "pumpkin", "hay", "bush", "hedge"]


static func _surface_of(node: Node) -> String:
	var tree := node.get_tree() if node else null
	var depth := 0
	while node and depth < 6 and (tree == null or node != tree.current_scene):
		var label := str(node.name).to_lower()
		for word: String in STONE_WORDS:
			if word in label:
				return "concrete"
		for word: String in DIRT_WORDS:
			if word in label:
				return "dirt"
		for word: String in METAL_WORDS:
			if word in label:
				return "metal"
		for word: String in WOOD_WORDS:
			if word in label:
				return "wood"
		node = node.get_parent()
		depth += 1
	return "concrete"


func _in_forest() -> bool:
	if _forest < 0:
		var scene := get_tree().current_scene if is_inside_tree() else null
		var level := scene.get_node_or_null("Level") if scene else null
		_forest = 1 if level and "maple" in level.scene_file_path else 0
	return _forest == 1


func _sparks(at: Vector3, outward: Vector3, count: int, color: Color) -> void:
	var dir := outward.normalized() if outward.length_squared() > 0.001 else Vector3.UP
	var fa := _flash_alpha()
	count = _n(count, _density(at))
	for i in count:
		var v := _hemi(dir, 0.85) * randf_range(3.5, 8.0)
		var c := color if i % 3 != 2 else Color(0.5, 0.92, 1.0)
		_emit(ADD, at, v, -11.0, 0.6, 0.0, randf_range(0.16, 0.32), 0.022, 0.03, F_STREAK, 1, STREAK, Color(c * 1.6, fa))


func _puff(at: Vector3, color: Color, size: float, life: float) -> void:
	var count := 1 if size < 0.12 else (2 if size < 0.4 else 3)
	count = _n(count, _density(at))
	var tint := Color(color.r, color.g, color.b, clampf(color.a * 1.15, 0.2, 1.0))
	for i in count:
		var off := Vector3.ZERO if i == 0 else _jitter(1.0) * size * 0.6
		_emit(SMOKE, at + off, Vector3.UP * size * 0.6 + off * 0.8, 0.2, 2.0, NO_FLOOR, life * randf_range(1.2, 1.6),
				size * 0.9, size * 2.6, F_SMOKE, 8, BILLBOARD, tint, randf() * TAU, 0.0, i * 0.03)


func _flesh(at: Vector3, dir: Vector3, kind: String, heavy: bool) -> void:
	var palette: Array = ICHOR.get(kind, ICHOR["acid"])
	var glow: Color = palette[0]
	var body: Color = palette[1]
	var dark: Color = palette[2]
	var d := _density(at)
	var fa := _flash_alpha()
	var size := 1.35 if heavy else 1.0
	dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	# Wet spray out of the wound, mostly along the shot.
	_emit(SMOKE, at, dir * 1.2 + Vector3.UP * 0.4, -5.0, 2.5, NO_FLOOR, 0.34, 0.26 * size, 0.8 * size, F_SPRAY, 4, BILLBOARD,
			Color(body, 1.0), randf() * TAU)
	_emit(SMOKE, at, -dir * 0.8 + Vector3.UP * 0.3, -5.0, 2.5, NO_FLOOR, 0.28, 0.16 * size, 0.5 * size, F_SPRAY, 4, BILLBOARD,
			Color(dark, 1.0), randf() * TAU)
	_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.07, 0.3 * size, 0.45 * size, F_SOFT, 1, BILLBOARD, Color(glow * 1.3, 0.75 * fa))
	var floor_y := _floor_below(at, 4.0)
	for i in _n(5, d):
		var v := (dir * randf_range(0.6, 1.4) + _jitter(0.8)) * randf_range(2.5, 5.0) + Vector3.UP * 1.2
		_emit(ADD, at, v, -13.0, 0.4, 0.0, randf_range(0.25, 0.42), 0.03, 0.035, F_STREAK, 1, STREAK, Color(glow * 1.4, 0.9))
	for i in _n(3, d):
		var v := (dir + _jitter(0.9)) * randf_range(1.5, 3.5) + Vector3.UP * 1.5
		_emit(SMOKE, at, v, -13.0, 0.2, floor_y + 0.02, randf_range(0.5, 0.8), 0.07, 0.03, F_DROP, 1, BILLBOARD, Color(dark.lerp(body, 0.3), 1.0))
	for i in _n(2 if heavy else 1, d):
		_chunk(at, _hemi(dir, 0.9) * randf_range(2.0, 3.5) + Vector3.UP * 1.5, -15.0, floor_y, randf_range(1.0, 1.6),
				randf_range(0.045, 0.07), Color(body, 1.5))
	if _raining() > 0.15 or randf() < 0.5 or kind == "acid":
		var steam_tint := Color(0.56, 0.74, 0.46, 0.40) if kind == "acid" else Color(0.62, 0.68, 0.6, 0.34)
		_emit(SMOKE, at + Vector3.UP * 0.05, Vector3.UP * 0.65, 0.4, 1.2, NO_FLOOR, 1.0, 0.22, 0.64, F_STEAM + randi() % 4, 1, BILLBOARD,
				steam_tint)
	if floor_y > NO_FLOOR and (heavy or randf() < 0.45) and at.y - floor_y < 2.4:
		var spot := Vector3(at.x, floor_y, at.z) + Vector3(dir.x, 0, dir.z) * randf_range(0.2, 0.6)
		_emit(DECALS, spot, Vector3.UP, 0, 0, 0, 9.0, 0.08, randf_range(0.28, 0.42) * size, F_SPLAT + randi() % 4, 1, DECAL,
				Color(body.lerp(dark, 0.35), 1.0), randf() * TAU, 0.0, 0.12)
		if kind == "acid":
			_emit(DECALS, spot + Vector3.UP * 0.015, Vector3.UP, 0, 0, 0, 0.45, 0.08, 0.42 * size, F_RING, 1, RING,
					Color(glow.lerp(body, 0.45), 0.62), 0.0, 0.0, 0.10)


func _death(at: Vector3, throw_vec: Vector3, critical: bool, kind: String) -> void:
	var palette: Array = ICHOR.get(kind, ICHOR["acid"])
	var glow: Color = palette[0]
	var body: Color = palette[1]
	var dark: Color = palette[2]
	var d := _density(at)
	var fa := _flash_alpha()
	var center := at + Vector3.UP * (1.55 if critical else 1.0)
	var push := throw_vec.limit_length(3.0)
	var ground := _ground_hit(at + Vector3.UP * 0.5, 4.0)
	var floor_y: float = (ground.position as Vector3).y if not ground.is_empty() else NO_FLOOR
	_emit(ADD, center, Vector3.ZERO, 0, 0, NO_FLOOR, 0.14, 0.8, 1.6, F_SOFT, 1, BILLBOARD, Color(glow * 1.2, 0.8 * fa))
	for i in 3:
		var v := push * 0.6 + _hemi(Vector3.UP, 1.2) * 1.4
		_emit(SMOKE, center + _jitter(0.3) * 0.2, v, -6.0, 2.2, NO_FLOOR, randf_range(0.36, 0.5), 0.45, randf_range(1.2, 1.6),
				F_SPRAY, 4, BILLBOARD, Color(body if i != 1 else dark, 1.0), randf() * TAU, 0.0, i * 0.03)
	var chunk_colors := [Color(body, 1.4), Color(dark, 0.0), Color(body.lerp(dark, 0.5), 0.0), Color(glow, 1.9)]
	for i in _n(12 if critical else 9, d):
		var v := _hemi(Vector3.UP, 1.1) * randf_range(2.0, 4.5) + push * randf_range(0.8, 1.6) + Vector3.UP * 2.0
		_chunk(center + _jitter(0.3) * 0.3, v, -16.0, floor_y, randf_range(2.0, 3.2), randf_range(0.08, 0.15),
				chunk_colors[i % chunk_colors.size()], 1.0 if i % 3 else 1.8)
	for i in _n(12, d):
		var v := _hemi(Vector3.UP, 1.3) * randf_range(3.0, 6.5) + push
		_emit(ADD, center, v, -12.0, 0.6, 0.0, randf_range(0.3, 0.6), 0.035, 0.04, F_STREAK, 1, STREAK, Color(glow * 1.5, 0.95))
	if not ground.is_empty():
		var n: Vector3 = ground.normal
		var spot: Vector3 = ground.position
		_emit(DECALS, spot + Vector3(push.x, 0, push.z) * 0.25, n, 0, 0, 0, 14.0, 0.2, randf_range(1.0, 1.35), F_SPLAT + randi() % 4, 1, DECAL,
				Color(dark.lerp(body, 0.45), 1.0), randf() * TAU, 0.0, 0.25)
		for i in 2:
			var off := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(0.7, 1.3) + Vector3(push.x, 0, push.z) * 0.4
			_emit(DECALS, spot + off, n, 0, 0, 0, 11.0, 0.05, randf_range(0.25, 0.4), F_SPLAT + randi() % 4, 1, DECAL,
					Color(body.lerp(dark, 0.3), 1.0), randf() * TAU, 0.0, 0.35 + i * 0.1)
	# Lingering acid steam, heavier in the rain.
	var steam := _n(3 + roundi(_raining() * 3.0), d)
	for i in steam:
		var off := _jitter(1.0) * 0.4
		off.y = 0.0
		_emit(SMOKE, at + off + Vector3.UP * 0.3, Vector3.UP * randf_range(0.5, 0.9), 0.25, 0.6, NO_FLOOR, randf_range(1.6, 2.4),
				0.4, randf_range(1.1, 1.5), F_STEAM + randi() % 4, 1, BILLBOARD, Color(0.6, 0.66, 0.58, 0.38), 0.0, 0.0, 0.15 + i * 0.25)
	if critical:
		for i in 2:
			_emit(SMOKE, at + Vector3.UP * 1.65, Vector3.UP * 2.5 + _jitter(1.0), -8.0, 1.5, NO_FLOOR, 0.4, 0.2, 0.7,
					F_SPRAY, 4, BILLBOARD, Color(glow, 1.0), randf() * TAU)


func _start_dissolve(model: Node3D, duration: float, kind: String) -> void:
	if not is_instance_valid(model):
		return
	var palette: Array = ICHOR.get(kind, ICHOR["acid"])
	var mat: ShaderMaterial
	if not _web:
		mat = ShaderMaterial.new()
		mat.shader = DISSOLVE_SHADER
		mat.set_shader_parameter("progress", 0.0)
		mat.set_shader_parameter("edge_color", palette[0])
		mat.set_shader_parameter("char_color", (palette[2] as Color).darkened(0.4))
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = mat
	_dissolves.append([model, mat, 0.0, maxf(duration, 0.5), 0.2, palette])
	# Cap active corpses so a mass kill stays cheap.
	while _dissolves.size() > (6 if _web else 14):
		_dissolves.pop_front()


func _tick_dissolves(delta: float) -> void:
	var rain := _raining()
	for i in range(_dissolves.size() - 1, -1, -1):
		var entry: Array = _dissolves[i]
		var model := entry[0] as Node3D
		if not is_instance_valid(model) or model.is_queued_for_deletion():
			_dissolves.remove_at(i)
			continue
		entry[2] += delta
		var t: float = entry[2] / entry[3]
		var mat := entry[1] as ShaderMaterial
		if mat:
			mat.set_shader_parameter("progress", smoothstep(0.12, 0.85, t) * 1.05)
		entry[4] -= delta
		if entry[4] <= 0.0 and t < 0.95:
			entry[4] = lerpf(0.32, 0.16, rain)
			var palette: Array = entry[5]
			var at := model.global_position + Vector3(randf_range(-0.45, 0.45), randf_range(0.05, 0.35), randf_range(-0.45, 0.45))
			_emit(SMOKE, at, Vector3.UP * randf_range(0.5, 0.9), 0.3, 0.8, NO_FLOOR, randf_range(0.9, 1.4), 0.14, randf_range(0.45, 0.7),
					F_STEAM + randi() % 4, 1, BILLBOARD, Color(0.6, 0.66, 0.58, 0.32 + rain * 0.15), 0.0)
			_emit(ADD, at, Vector3.UP * 0.4, 0.0, 1.0, NO_FLOOR, 0.35, 0.05, 0.1, F_SOFT, 1, BILLBOARD, Color((palette[0] as Color) * 1.2, 0.8))
		if t >= 1.0:
			_dissolves.remove_at(i)


func _explosion(at: Vector3, radius: float, style: String, color: Color) -> void:
	var s := clampf(radius / 6.0, 0.6, 1.6)
	var d := clampf(_density(at) * 1.4, 0.4, 1.0)
	var fa := _flash_alpha()
	var ground := _ground_hit(at + Vector3.UP * 0.5, 3.0)
	var floor_y: float = (ground.position as Vector3).y if not ground.is_empty() else at.y - 0.3
	var normal: Vector3 = ground.normal if not ground.is_empty() else Vector3.UP
	var base := Vector3(at.x, floor_y, at.z)
	var electric := style == "rod"
	var tint := Color(1.0, 1.0, 1.0)
	var light_color := Color(1.0, 0.62, 0.3)
	if style == "rocket":
		tint = Color(1.15, 0.62, 1.05)
		light_color = color.lerp(Color(1, 0.6, 0.8), 0.3)
	if electric:
		light_color = Color(0.62, 0.95, 1.0)
	_light(at + Vector3.UP * 1.0, light_color, 9.0, radius * 2.4, 0.4)
	_emit(ADD, at + Vector3.UP * 0.5, Vector3.ZERO, 0, 0, NO_FLOOR, 0.09, 3.0 * s, 4.6 * s, F_STAR + randi() % 4, 1, BILLBOARD,
			Color(light_color.lerp(Color.WHITE, 0.6) * 1.4, fa), randf() * TAU)
	_emit(ADD, at + Vector3.UP * 0.6, Vector3.ZERO, 0, 0, NO_FLOOR, 0.25, 4.5 * s, 6.5 * s, F_SOFT, 1, BILLBOARD,
			Color(light_color, 0.55 * fa))
	_emit(ADD, base, normal, 0, 0, 0, 0.34, 0.6, radius * 1.5, F_RING, 1, RING, Color(light_color.lerp(Color.WHITE, 0.3) * 1.3, 0.85 * fa))
	if electric:
		for i in _n(8, d):
			_emit(ADD, at + Vector3.UP * randf_range(0.3, 1.6) + _jitter(1.0) * 0.8 * s, Vector3.ZERO, 0, 0, NO_FLOOR,
					randf_range(0.1, 0.22), 0.9 * s, 1.3 * s, F_ARC + randi() % 4, 1, BILLBOARD, Color(0.7, 1.1, 1.6, fa), randf() * TAU,
					0.0, randf_range(0.0, 0.12))
		_sparks(at + Vector3.UP * 0.3, Vector3.UP, 18, Color(0.6, 0.95, 1.0))
	else:
		for i in _n(10, d):
			var off := _jitter(1.0) * 0.9 * s
			off.y = absf(off.y) + 0.35
			var v := off * 2.2 + Vector3.UP * randf_range(1.0, 2.4)
			_emit(ADD, at + off, v, 1.2, 1.6, NO_FLOOR, randf_range(0.5, 0.85), 1.3 * s, randf_range(2.8, 3.6) * s, F_FIRE, 8, BILLBOARD,
					Color(tint * 1.25, 1.0), randf() * TAU, 0.0, randf_range(0.0, 0.09))
		for i in _n(26, d):
			var v := _hemi(Vector3.UP, 1.1) * randf_range(6.0, 15.0) * s
			_emit(ADD, at + Vector3.UP * 0.3, v, -9.5, 0.7, 0.0, randf_range(0.45, 1.05), 0.04, 0.05, F_STREAK, 1, STREAK,
					Color(Color(1.6, 0.85, 0.35) * tint, 1.0))
	# Ground dust shoved out by the blast.
	for i in _n(10, d):
		var flat := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		_emit(SMOKE, base + Vector3.UP * 0.25 + flat * 0.4, flat * randf_range(5.0, 8.0) * s + Vector3.UP * 0.6, 0.3, 3.0, floor_y + 0.15,
				randf_range(1.0, 1.6), 0.7 * s, randf_range(2.0, 2.8) * s, F_SMOKE, 8, BILLBOARD, Color(0.52, 0.48, 0.44, 0.85), randf() * TAU)
	# Debris: rubble, dirt and a few hot shrapnel bits.
	var rubble := [Color(0.42, 0.4, 0.38, 0.0), Color(0.3, 0.26, 0.22, 0.0), Color(0.55, 0.52, 0.48, 0.0), Color(1.0, 0.5, 0.18, 1.8)]
	for i in _n(18, d):
		var v := _hemi(Vector3.UP, 0.9) * randf_range(4.0, 10.0) * s + Vector3.UP * 2.0
		_chunk(at + Vector3.UP * 0.25, v, -18.0, floor_y, randf_range(2.2, 3.4), randf_range(0.07, 0.16),
				rubble[i % rubble.size()], 1.0 if i % 4 else 2.0)
	# Smoke column, lit orange by the fireball for its first moments.
	var smoke_tint := Color(0.22, 0.21, 0.22, 1.0) if not electric else Color(0.4, 0.45, 0.5, 0.8)
	for i in _n(14, d):
		var off := _jitter(1.0) * 0.8 * s
		off.y = absf(off.y) * 0.5 + 0.3
		var v := Vector3.UP * randf_range(1.3, 2.8) + off * 1.4
		_emit(SMOKE, at + off, v, 0.6, 0.8, NO_FLOOR, randf_range(3.4, 5.0), 1.4 * s, randf_range(3.8, 4.8) * s, F_SMOKE, 8, BILLBOARD,
				smoke_tint, randf() * TAU, 0.0 if electric else 0.9, randf_range(0.03, 0.5))
	_emit(DECALS, base, normal, 0, 0, 0, 16.0, radius * 0.3, radius * 0.48, F_SCORCH + randi() % 2, 1, DECAL,
			Color(0.12, 0.1, 0.09) if not electric else Color(0.16, 0.2, 0.24), randf() * TAU)
	if electric:
		_emit(DECALS, base, normal, 0, 0, 0, 3.0, radius * 0.25, radius * 0.6, F_RING, 1, RING, Color(0.5, 0.9, 1.0, 0.8))


func _zone_tick(id: String, at: Vector3, radius: float, color: Color) -> void:
	var d := _density(at)
	match id:
		"bleach_bomb":
			for i in _n(2, d):
				var off := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(0.2, radius * 0.85)
				_emit(SMOKE, at + off + Vector3.UP * 0.1, Vector3.UP * randf_range(0.3, 0.7), 0.2, 1.0, NO_FLOOR, randf_range(1.0, 1.6), 0.25,
						randf_range(0.8, 1.2), F_STEAM + randi() % 4, 1, BILLBOARD, Color(color.lerp(Color.WHITE, 0.55), 0.55))
			var bubble := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(0.1, radius * 0.6)
			_emit(SMOKE, at + bubble + Vector3.UP * 0.08, Vector3.UP * 0.4, 0, 1.0, NO_FLOOR, 0.5, 0.06, 0.16, F_SMOKE, 8, BILLBOARD,
					Color(0.92, 1.0, 0.96, 0.95))
		"flare_launcher", "flare_gun":
			var tip := at + Vector3.UP * 0.32
			for i in _n(3, d):
				_emit(ADD, tip, _hemi(Vector3.UP, 0.7) * randf_range(1.5, 3.5), -6.0, 0.5, 0.0, randf_range(0.2, 0.4), 0.016, 0.03,
						F_STREAK, 1, STREAK, Color(color * 1.6, 1.0))
			_emit(SMOKE, tip, Vector3.UP * 0.8, 0.6, 0.6, NO_FLOOR, 1.6, 0.12, 0.7, F_SMOKE, 8, BILLBOARD, Color(0.62, 0.5, 0.48, 0.55),
					randf() * TAU, 0.6)


func _acid_burst(at: Vector3, radius: float, corrosive: bool, normal: Vector3) -> void:
	var s := clampf(radius / 2.5, 0.75, 1.45)
	var d := _density(at)
	var fa := _flash_alpha()
	var up := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var ground := _ground_hit(at + Vector3.UP * 0.45, 3.0)
	var floor_y: float = (ground.position as Vector3).y if not ground.is_empty() else at.y - 0.02
	var base := Vector3(at.x, floor_y, at.z)
	var gnorm: Vector3 = ground.normal if not ground.is_empty() else up

	# Cohesive corrosive puddle palette: dark oil-emerald core + chartreuse-lime glow.
	var glow := Color(0.76, 1.0, 0.24) if corrosive else Color(0.52, 0.96, 0.32)
	var body := Color(0.26, 0.54, 0.12) if corrosive else Color(0.20, 0.50, 0.16)
	var dark := Color(0.05, 0.13, 0.04)
	var mist := Color(0.56, 0.82, 0.32, 0.56) if corrosive else Color(0.44, 0.74, 0.36, 0.48)

	# Core corrosive splash flash + short shared light pulse (respects reduced_flash).
	_emit(ADD, base + up * 0.20, Vector3.ZERO, 0, 0, NO_FLOOR, 0.12, 0.55 * s, 1.15 * s, F_SOFT, 1, BILLBOARD,
			Color(glow.r * 1.2, glow.g * 1.2, glow.b * 1.2, 0.62 * fa))
	_light(base + up * 0.45, glow, 3.2 if corrosive else 2.2, radius * 2.1, 0.18)

	# Heavy dark-emerald splash crown + luminous toxic spray bursts rising clear of the pool.
	_emit(SMOKE, base + up * 0.34, up * 1.15, -3.0, 1.8, floor_y + 0.08, 0.48, 0.62 * s, 1.55 * s, F_SPLASH, 4, BILLBOARD,
			Color(dark.lerp(body, 0.55), 0.98))
	_emit(SMOKE, base + up * 0.28, up * 1.45, -3.5, 2.0, floor_y + 0.08, 0.38, 0.46 * s, 1.20 * s, F_SPLASH, 4, BILLBOARD,
			Color(glow.lerp(body, 0.25), 0.95), 0.0, 0.0, 0.02)
	for i in _n(4, d):
		var v := _hemi(up, 1.15) * randf_range(2.0, 3.6) * s + Vector3.UP * 1.2
		_emit(SMOKE, base + up * 0.24 + _jitter(0.20), v, -7.5, 1.8, floor_y + 0.06, randf_range(0.36, 0.52),
				0.42 * s, randf_range(1.10, 1.55) * s, F_SPRAY, 4, BILLBOARD,
				Color(body if i % 2 == 0 else dark.lerp(body, 0.35), 0.98), randf() * TAU, 0.0, i * 0.02)

	# Sharp multi-droplet arcing acid splatter streaks radiating outward in a wide fountain.
	var arc_count := _n(14 if corrosive else 10, d)
	for i in arc_count:
		var ang := (float(i) / maxf(float(arc_count), 1.0)) * TAU + randf_range(-0.24, 0.24)
		var horiz := Vector3(cos(ang), 0.0, sin(ang)) * randf_range(2.0, 5.4) * s
		var v := horiz + Vector3.UP * randf_range(3.6, 6.4) * s
		_emit(ADD, base + up * 0.14, v, -13.5, 0.35, 0.0, randf_range(0.34, 0.58), 0.048 * s, 0.055, F_STREAK, 1, STREAK,
				Color(glow.r * 1.50, glow.g * 1.50, glow.b * 1.50, 0.92 * fa))

	# Heavy dark-acid droplets & glossy viscous globs arcing onto surrounding pavement.
	for i in _n(8, d):
		var v := _hemi(up, 1.25) * randf_range(2.4, 4.8) * s + Vector3.UP * randf_range(2.0, 3.6)
		_emit(SMOKE, base + up * 0.12, v, -14.0, 0.16, floor_y + 0.03, randf_range(0.45, 0.72), 0.11 * s, 0.055, F_DROP, 1, BILLBOARD,
				Color(dark.lerp(body, 0.45), 1.0))
	for i in _n(4, d):
		var v := _hemi(up, 1.15) * randf_range(2.2, 4.2) * s + Vector3.UP * randf_range(2.2, 3.8)
		_chunk(base + up * 0.16, v, -15.5, floor_y, randf_range(0.65, 1.15), randf_range(0.05, 0.085) * s,
				Color(glow.lerp(body, 0.45), 1.6), 1.5)

	# Rising corrosive sizzling vapor & mist plumes.
	for i in _n(5, d):
		var off := Vector3(randf_range(-0.75, 0.75), 0.16, randf_range(-0.75, 0.75)) * s
		_emit(SMOKE, base + off, Vector3.UP * randf_range(0.95, 1.65) + off * 0.35, 0.35, 1.0, NO_FLOOR,
				randf_range(1.05, 1.65), 0.40 * s, randf_range(1.15, 1.65) * s, F_STEAM + randi() % 4, 1, BILLBOARD,
				mist, 0.0, 0.0, 0.03 + i * 0.04)

	# Keep an irregular patch at the impact and scattered residue where droplets land.
	_emit(DECALS, base + gnorm * 0.02, gnorm, 0, 0, 0, 0.72, 0.34 * s, radius * 0.80, F_SPLAT + randi() % 4, 1, DECAL,
			Color(body.lerp(glow, 0.55), 0.82), randf() * TAU)
	_emit(ADD, base + gnorm * 0.025, gnorm, 0, 0, 0, 0.45, 0.26 * s, radius * 0.64, F_SPLAT + randi() % 4, 1, DECAL,
			Color(glow.r, glow.g, glow.b, 0.58 * fa), randf() * TAU)
	for i in _n(3, d):
		var off := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized() * randf_range(0.25, radius * 0.58)
		_emit(DECALS, base + off, gnorm, 0, 0, 0, 3.8, 0.12 * s, randf_range(0.38, 0.62) * s, F_SPLAT + randi() % 4, 1, DECAL,
				Color(dark.lerp(body, 0.65), 0.92), randf() * TAU, 0.0, 0.08 + i * 0.05)


func _acid_shield_splash(at: Vector3, outward: Vector3, corrosive: bool) -> void:
	var dir := outward.normalized() if outward.length_squared() > 0.001 else Vector3.UP
	var d := _density(at)
	var fa := _flash_alpha()
	var acid_col := Color(0.72, 1.0, 0.24) if corrosive else Color(0.50, 0.96, 0.32)
	var shield_col := Color(0.45, 0.95, 1.0)
	_emit(ADD, at, Vector3.ZERO, 0, 0, NO_FLOOR, 0.12, 0.32, 0.68, F_SOFT, 1, BILLBOARD, Color(shield_col * 1.2, 0.65 * fa))
	_emit(SMOKE, at, dir * 1.1, -4.5, 2.2, NO_FLOOR, 0.34, 0.22, 0.62, F_SPRAY, 4, BILLBOARD, Color(acid_col.lerp(shield_col, 0.35), 0.85), randf() * TAU)
	for i in _n(6, d):
		var v := _hemi(dir, 0.95) * randf_range(2.2, 4.8)
		var c := acid_col if i % 2 == 0 else shield_col
		_emit(ADD, at, v, -12.0, 0.5, 0.0, randf_range(0.20, 0.36), 0.022, 0.032, F_STREAK, 1, STREAK, Color(c * 1.3, 0.82 * fa))
	_emit(SMOKE, at, Vector3.UP * 0.55 + dir * 0.3, 0.2, 1.4, NO_FLOOR, 0.65, 0.20, 0.58, F_STEAM + randi() % 4, 1, BILLBOARD,
			Color(shield_col.lerp(acid_col, 0.45), 0.45))
