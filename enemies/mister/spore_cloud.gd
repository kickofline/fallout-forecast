class_name HazardCloud
extends Area3D
## Damage cloud left by a Mister spore, Smog acid glob, or Spores mutation.
## Merges overlapping same-kind clouds into lobes; Shield Domes block and burn it off.

const ACID_CELL := 0.20
const ACID_STEP := 0.55
const ACID_LIFT := 0.024
const StormArt := preload("res://enemies/boss/fx/storm_art.gd")
const ACID_SURFACE := preload("res://enemies/mister/acid_surface.gdshader")
const ACID_VAPOR := preload("res://weather/puddle_hazard.gdshader")
const VAPOR_CORNERS: Array[Vector2] = [Vector2(-0.5, 0.5), Vector2(0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]
const VAPOR_UVS: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]

class Lobe:
	var offset: Vector3
	var radius: float
	var phase: Vector4
	func _init(o: Vector3, r: float, p: Vector4) -> void:
		offset = o
		radius = r
		phase = p

var damage_per_second := 6.0
var radius := 2.5
var lifetime := 4.0
var source: Node = null
var acid := false
var hazard_id := 0
var settle_on_floor := true
var _age := 0.0
var _damage_time := 0.0
var _steady_acid := false
var _acid_rebuild_pending := false
var _lobes: Array[Lobe] = []
var _shapes: Array[CollisionShape3D] = []
var _hazard_ids: Dictionary[int, bool] = {}
var _mesh_material: StandardMaterial3D
var _acid_material: ShaderMaterial
var _vapor_material: ShaderMaterial
var _fill_mesh: MeshInstance3D
var _vapor: MeshInstance3D
var _spore_rim: MeshInstance3D
var _spore_meshes: Array[MeshInstance3D] = []
static var _hit_frame: Dictionary[int, int] = {}

static func spawn(parent: Node, at: Vector3, is_acid: bool, cloud_radius: float, cloud_lifetime: float,
		dps: float, cloud_source: Variant = null, cloud_hazard_id := 0) -> Node:
	var tree := parent.get_tree()
	if _in_dome(at, tree, cloud_radius * 0.35):
		if StormArt.visible_client(): ShotFX.puff(parent, at + Vector3.UP * 0.3, Color(0.55, 0.95, 1.0, 0.7), 0.4, 0.5)
		return null
	var primary: HazardCloud = null
	for node: Node in tree.get_nodes_in_group("spore_clouds"):
		var other := node as HazardCloud
		if other == null or other.is_queued_for_deletion() or other.acid != is_acid or not other.overlaps_circle(at, cloud_radius): continue
		if primary == null:
			primary = other
			primary._merge(cloud_lifetime, dps, [cloud_hazard_id], [at], [cloud_radius])
		else:
			var ids: Array[int] = [other.hazard_id]
			ids.append_array(other._hazard_ids.keys())
			var pts: Array[Vector3] = []
			var rads: Array[float] = []
			for l: Lobe in other._lobes:
				pts.append(other.global_position + l.offset)
				rads.append(l.radius)
			primary._merge(other.lifetime - other._age, other.damage_per_second, ids, pts, rads)
			other.queue_free()
	if primary != null: return primary
	var cloud := HazardCloud.new()
	cloud.acid = is_acid
	cloud.radius = cloud_radius
	cloud.lifetime = cloud_lifetime
	cloud.damage_per_second = dps
	cloud.hazard_id = cloud_hazard_id
	cloud.source = cloud_source as Node if is_instance_valid(cloud_source) else null
	var spatial := parent as Node3D
	cloud.position = spatial.to_local(at) if spatial != null else at
	parent.add_child(cloud, true)
	return cloud

static func _in_dome(point: Vector3, tree: SceneTree, margin := 0.0) -> bool:
	for dome: WeaponProjectile in tree.get_nodes_in_group("active_flares"):
		if dome.id == "shield_dome" and not dome.is_queued_for_deletion():
			if Vector2(point.x - dome.global_position.x, point.z - dome.global_position.z).length() <= dome.data.effect_radius + margin:
				return true
	return false

func overlaps_circle(point: Vector3, r: float) -> bool:
	for l: Lobe in _lobes:
		if absf(point.y - global_position.y - l.offset.y) * float(acid) <= ACID_STEP \
				and Vector2(point.x - (global_position.x + l.offset.x), point.z - (global_position.z + l.offset.z)).length() < l.radius + r * 0.96:
			return true
	return false

func has_hazard_id(id: int) -> bool: return _hazard_ids.has(id)
func get_lobe_count() -> int: return _lobes.size()
func lobe_world_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for l: Lobe in _lobes: out.append(global_position + l.offset)
	return out

func _add_lobe(rel: Vector3, lobe_radius: float) -> void:
	var offset := Vector3(rel.x, rel.y * float(acid), rel.z)
	var shape := CollisionShape3D.new()
	var phase := Vector4.ZERO
	if acid:
		var c := global_position + offset
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(Vector2i(roundi(c.x * 32.0), roundi(c.z * 32.0)))
		phase = Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()) * TAU
		var cyl := CylinderShape3D.new()
		cyl.radius = lobe_radius
		cyl.height = 1.5
		shape.shape = cyl
	else:
		var sp := SphereShape3D.new()
		sp.radius = lobe_radius
		shape.shape = sp
	_lobes.append(Lobe.new(offset, lobe_radius, phase))
	shape.position = offset
	add_child(shape)
	_shapes.append(shape)

func _merge(other_left: float, dps: float, ids: Array[int], world_pts: Array[Vector3], radii: Array[float]) -> void:
	lifetime = maxf(lifetime - _age, maxf(other_left, 0.0))
	_age = 0.0
	damage_per_second = maxf(damage_per_second, dps)
	for hid: int in ids:
		if hid > 0:
			hazard_id = [hazard_id, hid][int(hazard_id == 0)]
			_hazard_ids[hid] = true
	var changed := false
	for i: int in mini(world_pts.size(), 8 - _lobes.size()):
		var rel := world_pts[i] - global_position
		var r := radii[i]
		if not _has_dup_lobe(rel, r):
			_add_lobe(rel, r)
			changed = true
	if changed: _rebuild_visuals()

func _has_dup_lobe(rel: Vector3, r: float) -> bool:
	for l: Lobe in _lobes:
		var close := int(Vector2(rel.x - l.offset.x, rel.z - l.offset.z).length() < 0.12) * int(absf(rel.y - l.offset.y) * float(acid) < 0.12) * int(r <= l.radius + 0.01)
		if close == 1: return true
	return false

func _acid_field(point: Vector2) -> Vector2:
	var nearest := 0
	var first := INF
	var second := INF
	var envelope := INF
	for i: int in _lobes.size():
		var l := _lobes[i]
		var rel := point - Vector2(l.offset.x, l.offset.z)
		var dist := rel.length()
		envelope = minf(envelope, dist - l.radius)
		if dist - l.radius > second: continue
		var a := rel.angle()
		var p := l.phase
		var edge := 0.83 + 0.080 * cos(a * 2.0 + p.x) + 0.052 * sin(a * 3.0 + p.y) + 0.025 * cos(a * 5.0 + p.z) + 0.013 * sin(a * 8.0 + p.w)
		var d := dist - l.radius * edge
		if d < first:
			second = first
			first = d
			nearest = i
		else: second = minf(second, d)
	var blend := maxf(0.36 - (second - first), 0.0) / 0.36
	return Vector2(maxf(envelope, first - 0.09 * blend * blend), nearest)

func _acid_floor_height(point: Vector2, lobe_index: int) -> float:
	var cy := _lobes[lobe_index].offset.y
	if not settle_on_floor: return cy
	var at := global_position + Vector3(point.x, cy, point.y)
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(at + Vector3.UP * ACID_STEP, at - Vector3.UP * ACID_STEP, 1))
	return INF if hit.is_empty() else (hit.position as Vector3).y - global_position.y

func _build_acid_fill_mesh() -> ArrayMesh:
	var tiles: Dictionary[Vector2i, bool] = {}
	for l: Lobe in _lobes:
		var c := Vector2(l.offset.x, l.offset.z)
		var ext := l.radius + 0.48
		var lo := Vector2i(((c - Vector2.ONE * ext) / ACID_CELL).floor())
		var hi := Vector2i(((c + Vector2.ONE * ext) / ACID_CELL).ceil())
		for z: int in range(lo.y, hi.y):
			for x: int in range(lo.x, hi.x):
				var t := Vector2i(x, z)
				if ((Vector2(t) + Vector2(0.5, 0.5)) * ACID_CELL).distance_squared_to(c) < ext * ext: tiles[t] = true
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Dictionary[Vector2i, int] = {}
	var ys := PackedFloat32Array()
	for tile: Vector2i in tiles:
		var a := _acid_vertex(tile, verts, ys, surface)
		var b := _acid_vertex(tile + Vector2i.RIGHT, verts, ys, surface)
		var c := _acid_vertex(tile + Vector2i.ONE, verts, ys, surface)
		var d := _acid_vertex(tile + Vector2i.DOWN, verts, ys, surface)
		_emit_acid_tri(a, b, c, ys, surface)
		_emit_acid_tri(a, c, d, ys, surface)
	return surface.commit()

func _acid_vertex(grid: Vector2i, verts: Dictionary[Vector2i, int], ys: PackedFloat32Array, surface: SurfaceTool) -> int:
	if verts.has(grid): return verts[grid]
	var pt := Vector2(grid) * ACID_CELL
	var field := _acid_field(pt)
	var h := _acid_floor_height(pt, int(field.y))
	var grounded := is_finite(h)
	var idx := ys.size()
	ys.append(h)
	surface.set_uv(Vector2(field.x, float(grounded)))
	surface.add_vertex(Vector3(pt.x, (h if grounded else _lobes[int(field.y)].offset.y) + ACID_LIFT, pt.y))
	verts[grid] = idx
	return idx

static func _emit_acid_tri(a: int, b: int, c: int, ys: PackedFloat32Array, surface: SurfaceTool) -> void:
	var ya := ys[a]
	var yb := ys[b]
	var yc := ys[c]
	if is_finite(ya + yb + yc) and maxf(ya, maxf(yb, yc)) - minf(ya, minf(yb, yc)) > 0.14: return
	surface.add_index(a)
	surface.add_index(b)
	surface.add_index(c)

static func _emit_rim_quad(st: SurfaceTool, q0: Vector2, p0: Vector2, p1: Vector2, q1: Vector2) -> void:
	var vq0 := Vector3(q0.x, 0, q0.y)
	var vp0 := Vector3(p0.x, 0, p0.y)
	var vp1 := Vector3(p1.x, 0, p1.y)
	var vq1 := Vector3(q1.x, 0, q1.y)
	st.set_normal(Vector3.UP)
	st.add_vertex(vq0)
	st.add_vertex(vp0)
	st.add_vertex(vp1)
	st.add_vertex(vq0)
	st.add_vertex(vp1)
	st.add_vertex(vq1)

func _build_spore_rim() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_verts := false
	for i: int in _lobes.size():
		var c_i := Vector2(_lobes[i].offset.x, _lobes[i].offset.z)
		var r_i := _lobes[i].radius
		var r_in := maxf(r_i - 0.09, 0.01)
		for k: int in 36:
			var d0 := Vector2.from_angle(float(k) / 36.0 * TAU)
			var d1 := Vector2.from_angle(float((k + 1) % 36) / 36.0 * TAU)
			var p0 := c_i + d0 * r_i
			var p1 := c_i + d1 * r_i
			if _rim_covered(i, (p0 + p1) * 0.5): continue
			_emit_rim_quad(st, c_i + d0 * r_in, p0, p1, c_i + d1 * r_in)
			has_verts = true
	return st.commit() if has_verts else ArrayMesh.new()

func _rim_covered(skip: int, pm: Vector2) -> bool:
	for j: int in _lobes.size():
		if j != skip and pm.distance_to(Vector2(_lobes[j].offset.x, _lobes[j].offset.z)) < _lobes[j].radius - 0.015: return true
	return false

func _rebuild_visuals() -> void:
	if _acid_material != null:
		if not _acid_rebuild_pending:
			_acid_rebuild_pending = true
			_rebuild_acid.call_deferred()
		return
	if _mesh_material == null: return
	for m: MeshInstance3D in _spore_meshes: m.queue_free()
	_spore_meshes.clear()
	for l: Lobe in _lobes: _spore_meshes.append(StormArt.mount(self, StormArt.blob(l.radius, 12, 6), _mesh_material, l.offset))
	_spore_rim.mesh = _build_spore_rim()

static func _add_vapor_quad(surface: SurfaceTool, pt: Vector2, y: float, s: float) -> void:
	var col := Color(s, 0, 0, 1)
	var v := Vector3(pt.x, y, pt.y)
	surface.set_color(col)
	surface.set_uv(VAPOR_UVS[0])
	surface.set_uv2(VAPOR_CORNERS[0])
	surface.add_vertex(v)
	surface.set_uv(VAPOR_UVS[1])
	surface.set_uv2(VAPOR_CORNERS[1])
	surface.add_vertex(v)
	surface.set_uv(VAPOR_UVS[2])
	surface.set_uv2(VAPOR_CORNERS[2])
	surface.add_vertex(v)
	surface.set_uv(VAPOR_UVS[0])
	surface.set_uv2(VAPOR_CORNERS[0])
	surface.add_vertex(v)
	surface.set_uv(VAPOR_UVS[2])
	surface.set_uv2(VAPOR_CORNERS[2])
	surface.add_vertex(v)
	surface.set_uv(VAPOR_UVS[3])
	surface.set_uv2(VAPOR_CORNERS[3])
	surface.add_vertex(v)

func _rebuild_acid() -> void:
	_acid_rebuild_pending = false
	if not is_inside_tree() or is_queued_for_deletion(): return
	_fill_mesh.mesh = _build_acid_fill_mesh()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_steam := false
	for i: int in _lobes.size():
		var l := _lobes[i]
		for j: int in 5:
			var pt := Vector2(l.offset.x, l.offset.z) + Vector2.from_angle(l.phase.x + j * 2.4) * lerpf(0.19, 0.63, float(j) / 4.0) * l.radius
			var field := _acid_field(pt)
			var h := _acid_floor_height(pt, i) if int(field.x < 0.0) * int(int(field.y) == i) == 1 else INF
			if not is_finite(h): continue
			has_steam = true
			_add_vapor_quad(surface, pt, h + ACID_LIFT, fposmod(l.phase.y / TAU + j * 0.21, 1.0))
	if not has_steam:
		_vapor.mesh = null
		return
	var mesh := surface.commit()
	mesh.custom_aabb = mesh.get_aabb().grow(2.1)
	_vapor.mesh = mesh

static func _unshaded(col: Color, alpha: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.transparency = [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA][int(alpha)]
	return m

func _ready() -> void:
	add_to_group("spore_clouds")
	add_to_group("enemy_hazards")
	collision_layer = 0
	collision_mask = 1 << 1
	monitorable = false
	if hazard_id > 0: _hazard_ids[hazard_id] = true
	_add_lobe(Vector3.ZERO, radius)
	if not StormArt.visible_client(): return
	if acid:
		_steady_acid = Settings.reduced_flash
		_acid_material = ShaderMaterial.new()
		_acid_material.shader = ACID_SURFACE
		_acid_material.set_shader_parameter("bleed_width", 0.28)
		_acid_material.set_shader_parameter("steady", _steady_acid)
		_vapor_material = ShaderMaterial.new()
		_vapor_material.shader = ACID_VAPOR
		_vapor_material.set_shader_parameter("growth", 1.0)
		_vapor_material.set_shader_parameter("acid", 1.0)
		_vapor_material.set_shader_parameter("steam_color", Color(0.69, 0.83, 0.32, 0.51))
		_vapor_material.set_shader_parameter("steady", _steady_acid)
		_fill_mesh = StormArt.mount(self, null, _acid_material)
		_vapor = StormArt.mount(self, null, _vapor_material)
		_vapor.sorting_offset = 0.5
	else:
		_mesh_material = _unshaded(Color(0.45, 0.9, 0.25, 0.35), true)
		_spore_rim = StormArt.mount(self, null, _unshaded(Color(0.7, 1.0, 0.3), false), Vector3.UP * 0.075)
	_rebuild_visuals()

func _in_acid(foot: Vector3) -> bool:
	var pt := Vector2(foot.x - global_position.x, foot.z - global_position.z)
	var field := _acid_field(pt)
	var lobe_idx := int(field.y)
	var floor_y := _acid_floor_height(pt, lobe_idx) if field.x <= 0.0 else INF
	if not is_finite(floor_y) or absf(foot.y - (global_position.y + floor_y)) > 0.20: return false
	var clear := Vector3.UP * (ACID_STEP + 0.04)
	return get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(global_position + _lobes[lobe_idx].offset + clear, foot + clear, 1)).is_empty()

func _physics_process(delta: float) -> void:
	_age += delta
	var tree := get_tree()
	for l: Lobe in _lobes:
		if _in_dome(global_position + l.offset, tree):
			_age += delta * 6.0
			break
	var left := clampf(1.0 - _age / lifetime, 0.0, 1.0)
	if _acid_material != null:
		if _steady_acid != Settings.reduced_flash:
			_steady_acid = Settings.reduced_flash
			_acid_material.set_shader_parameter("steady", _steady_acid)
			_vapor_material.set_shader_parameter("steady", _steady_acid)
		_acid_material.set_shader_parameter("opacity", lerpf(0.46, 0.86, smoothstep(0.0, 0.24, left)))
	elif _mesh_material != null: _mesh_material.albedo_color.a = 0.35 * left
	if int(_age >= lifetime) + int(GameManager.victory_locked) + int(GameManager.finished) > 0:
		queue_free()
		return
	if int(Net.is_host()) * int(damage_per_second > 0.0) == 0: return
	_damage_time += delta
	if _damage_time >= 0.2:
		_tick_damage(damage_per_second * _damage_time, tree)
		_damage_time = 0.0

func _tick_damage(amount: float, tree: SceneTree) -> void:
	var now := Time.get_ticks_msec()
	for body: Node3D in get_overlapping_bodies():
		var player := body as Player
		if player == null or now - _hit_frame.get(player.get_instance_id(), -100000) < 190: continue
		if _in_dome(player.global_position, tree) or (acid and not _in_acid(player.global_position)): continue
		_hit_frame[player.get_instance_id()] = now
		player.take_damage(amount, source if is_instance_valid(source) else null, true)
	if _hit_frame.size() > 64: _hit_frame.clear()
