extends RefCounted
## Turns GunModels/ItemModels part trees into finished retro gear.
##
## Builders keep adding simple parts (BoxMesh, CylinderMesh, SurfaceTool
## shells) with a solid StandardMaterial3D. `finish(root)` then rebuilds each
## part with painted edge bands and per-part texel UVs, and folds every
## unnamed part under a node into one "Kit" mesh drawn by gear.gdshader.
## Named parts (Pump, Magazine, Cylinder...) and pivots keep their nodes and
## transforms so animation hooks, muzzles and sights are unchanged.
##
## Typical gun: ~45 draw calls before, 3-6 after, with ~4k triangles.

const SHADER := preload("res://weapons/models/gear.gdshader")

enum Kind { PAINT, METAL, WOOD, POLY, RUBBER, GLOW, FABRIC, DECAL }

## Width of the painted edge band, in metres.
const BAND := 0.0045
const KIND_META := &"kit_kind"
const SKIP_META := &"kit_skip"
## Fold this part into its parent's Kit mesh even though it has a name.
const MERGE_META := &"kit_merge"

static var _shared: ShaderMaterial
static var _detail: ImageTexture
static var _tinted: Dictionary = {}
static var _watching := false


# ------------------------------------------------------------------ materials
static func material() -> ShaderMaterial:
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = SHADER
		_shared.set_shader_parameter("detail", detail_texture())
		_shared.set_shader_parameter("snap", snap_value())
		_watch_settings()
	return _shared


## A private copy for one first-person model (rim, wetness, depth squash).
static func viewmodel_material() -> ShaderMaterial:
	var copy := material().duplicate() as ShaderMaterial
	copy.set_shader_parameter("viewmodel", 1.0)
	copy.set_shader_parameter("rim", 0.35)
	copy.set_shader_parameter("fill", 0.06)
	return copy


## Shared world-pickup copy with a coloured rim (rarity) and a little lift.
static func pickup_material(rim: Color) -> ShaderMaterial:
	var key := rim.to_rgba32()
	if not _tinted.has(key):
		var copy := material().duplicate() as ShaderMaterial
		copy.set_shader_parameter("rim_color", rim)
		copy.set_shader_parameter("rim", 0.9)
		copy.set_shader_parameter("fill", 0.06)
		copy.set_shader_parameter("lift", 0.12)
		_tinted[key] = copy
	return _tinted[key]


static func snap_value() -> float:
	if OS.has_feature("web") or WebMaterials.emulate_web_look():
		return 0.0
	var settings := _settings()
	if settings and not bool(settings.get("retro_enabled")):
		return 0.0
	return 120.0


static func _settings() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Settings") if tree and tree.root else null


static func _watch_settings() -> void:
	if _watching:
		return
	var settings := _settings()
	if settings and settings.has_signal("video_changed"):
		_watching = true
		settings.connect("video_changed", _refresh_snap)


static func _refresh_snap() -> void:
	var value := snap_value()
	if _shared:
		_shared.set_shader_parameter("snap", value)
	for copy: ShaderMaterial in _tinted.values():
		copy.set_shader_parameter("snap", value)


## 64x64 painted-detail atlas: R grime, G wood grain, B scratches, A droplets.
static func detail_texture() -> ImageTexture:
	if _detail:
		return _detail
	var size := 64
	var rng := RandomNumberGenerator.new()
	rng.seed = 1987
	var coarse := PackedFloat32Array()
	coarse.resize(16 * 16)
	for i in coarse.size():
		coarse[i] = rng.randf()
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var scratches := PackedFloat32Array()
	scratches.resize(size * size)
	for s in 22:
		var x := rng.randi_range(0, size - 1)
		var y := rng.randi_range(0, size - 1)
		var dx := 1 if rng.randf() < 0.5 else -1
		for step in rng.randi_range(3, 9):
			scratches[((y + step / 3) % size) * size + (x + step * dx + size) % size] = rng.randf_range(0.6, 1.0)
	var drops := PackedFloat32Array()
	drops.resize(size * size)
	for d in 34:
		var x := rng.randi_range(0, size - 1)
		var y := rng.randi_range(0, size - 1)
		drops[y * size + x] = 1.0
		if rng.randf() < 0.5:
			drops[((y + 1) % size) * size + x] = 0.95
	for y in size:
		for x in size:
			# Two octaves of blocky value noise, tiling at 64.
			var c := coarse[(y / 4 % 16) * 16 + x / 4 % 16] * 0.6 \
					+ coarse[((y / 2 + 7) % 16) * 16 + (x / 2 + 3) % 16] * 0.25 + rng.randf() * 0.15
			var warp := sin(float(y) * 0.45 + coarse[(y / 4 % 16) * 16] * 6.0) * 2.0
			var grain := 0.5 + 0.5 * sin((float(x) + warp) * 1.3 + coarse[(x / 8) % 16] * 4.0)
			grain = clampf(grain * 0.8 + rng.randf() * 0.2, 0.0, 1.0)
			image.set_pixel(x, y, Color(c, grain, scratches[y * size + x], drops[y * size + x]))
	image.generate_mipmaps()
	_detail = ImageTexture.create_from_image(image)
	return _detail


# ------------------------------------------------------------------ tagging
## Force a surface kind on a part (otherwise inferred from its material).
static func tag(mesh: MeshInstance3D, kind: Kind) -> MeshInstance3D:
	mesh.set_meta(KIND_META, kind)
	return mesh


static func kind_of(mesh: MeshInstance3D) -> int:
	if mesh.has_meta(KIND_META):
		return int(mesh.get_meta(KIND_META))
	var m := mesh.material_override as StandardMaterial3D
	if m == null:
		return Kind.PAINT
	if m.emission_enabled:
		return Kind.GLOW
	if m.metallic >= 0.4:
		return Kind.METAL
	var c := m.albedo_color
	if c.v < 0.17:
		return Kind.POLY
	if c.h > 0.04 and c.h < 0.12 and c.s > 0.45 and c.v < 0.5:
		return Kind.WOOD
	return Kind.PAINT


# ------------------------------------------------------------------ finish
## Convert a whole model in place. Safe to call on any part tree; parts it
## can't convert (glass, sight dots, unshaded FX) are left as they are.
static func finish(root: Node3D) -> void:
	_finish_node(root)


static func _convertible(mesh: MeshInstance3D) -> bool:
	if mesh.mesh == null or mesh.has_meta(SKIP_META):
		return false
	var m := mesh.material_override as StandardMaterial3D
	if m == null:
		return false
	if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or m.no_depth_test:
		return false
	return m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED or m.emission_enabled


static func _finish_node(node: Node3D) -> void:
	var group: Array[MeshInstance3D] = []
	for child in node.get_children():
		var mesh := child as MeshInstance3D
		if mesh and _convertible(mesh):
			if (String(mesh.name).begins_with("@") or mesh.has_meta(MERGE_META)) and mesh.visible and mesh.get_child_count() == 0:
				group.append(mesh)
				continue
			var single := Builder.new()
			single.add(mesh, Transform3D.IDENTITY, mesh.get_instance_id(), kind_of(mesh))
			mesh.mesh = single.commit()
			mesh.material_override = material()
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if child is Node3D:
			_finish_node(child)
	if group.is_empty():
		return
	var builder := Builder.new()
	for mesh in group:
		builder.add(mesh, mesh.transform, mesh.get_instance_id(), kind_of(mesh))
	var out := MeshInstance3D.new()
	out.name = "Kit"
	out.mesh = builder.commit()
	out.material_override = material()
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh in group:
		node.remove_child(mesh)
		mesh.free()
	node.add_child(out)


## Swap every kit surface under `root` to `mat` (first-person or pickup copy).
static func apply(root: Node, mat: Material) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.material_override is ShaderMaterial and (mesh.material_override as ShaderMaterial).shader == SHADER:
			mesh.material_override = mat


# ------------------------------------------------------------------ geometry
class Builder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	# Per-part state while appending.
	var _xform := Transform3D.IDENTITY
	var _nbasis := Basis.IDENTITY
	var _color := Color.WHITE
	var _offset := Vector2.ZERO
	var _glow := 0.0

	func add(mesh: MeshInstance3D, xform: Transform3D, part_seed: int, kind: int) -> void:
		var m := mesh.material_override as StandardMaterial3D
		_xform = xform
		_nbasis = xform.basis.inverse().transposed()
		_color = Color(m.albedo_color, (kind + 0.5) / 8.0)
		_glow = m.emission_energy_multiplier / 4.0 if kind == Kind.GLOW else 0.0
		var h := hash(part_seed)
		_offset = Vector2(float(h % 997) / 997.0, float((h / 997) % 991) / 991.0) * 0.37
		var shape := mesh.mesh
		if shape is BoxMesh:
			_box((shape as BoxMesh).size)
		elif shape is CylinderMesh:
			var c := shape as CylinderMesh
			_cylinder(c.top_radius, c.bottom_radius, c.height, maxi(c.radial_segments, 8))
		else:
			_generic(shape)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = indices
		var out := ArrayMesh.new()
		if not verts.is_empty():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return out

	func _vertex(p: Vector3, n: Vector3, uv: Vector2, edge: float) -> int:
		verts.append(_xform * p)
		normals.append((_nbasis * n).normalized())
		colors.append(_color)
		uvs.append(uv + _offset)
		uv2s.append(Vector2(edge, _glow))
		return verts.size() - 1

	## Godot front faces wind clockwise seen from outside.
	func _quad(a: int, b: int, c: int, d: int) -> void:
		indices.append_array([a, c, b, a, d, c])

	## Each face is a 3x3 grid; its outer ring carries the edge band.
	func _box(size: Vector3) -> void:
		var half := size * 0.5
		for axis in 3:
			for sgn: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = sgn
				var ua := (axis + 1) % 3
				var va := (axis + 2) % 3
				if sgn < 0:
					var swap := ua
					ua = va
					va = swap
				var hu: float = half[ua]
				var hv: float = half[va]
				var eu := minf(BAND, hu * 0.45)
				var ev := minf(BAND, hv * 0.45)
				var us := [-hu, -hu + eu, hu - eu, hu]
				var vs := [-hv, -hv + ev, hv - ev, hv]
				var grid := PackedInt32Array()
				for j in 4:
					for i in 4:
						var p := Vector3.ZERO
						p[axis] = sgn * half[axis]
						p[ua] = us[i]
						p[va] = vs[j]
						var edge := 1.0 if (i == 0 or i == 3 or j == 0 or j == 3) else 0.0
						grid.append(_vertex(p, n, Vector2(us[i], -vs[j]), edge))
				for j in 3:
					for i in 3:
						var a := grid[j * 4 + i]
						_quad(a, a + 1, grid[(j + 1) * 4 + i + 1], grid[(j + 1) * 4 + i])

	## Smooth sides with edge bands at both rims, banded caps.
	func _cylinder(top: float, bottom: float, height: float, sides: int) -> void:
		var hh := height * 0.5
		var e := minf(BAND, hh * 0.45)
		var ys := [-hh, -hh + e, hh - e, hh]
		var slope := (bottom - top) / maxf(height, 0.0001)
		var rows := []
		for j in 4:
			var t: float = (ys[j] + hh) / maxf(height, 0.0001)
			var r := lerpf(bottom, top, t)
			var row := PackedInt32Array()
			for i in sides + 1:
				var a := TAU * i / sides
				var dir := Vector3(cos(a), 0, sin(a))
				var n := (dir + Vector3.UP * slope).normalized()
				row.append(_vertex(dir * r + Vector3.UP * ys[j], n, Vector2(a * maxf(top, bottom), -ys[j]), 1.0 if j == 0 or j == 3 else 0.0))
			rows.append(row)
		for j in 3:
			var lo: PackedInt32Array = rows[j]
			var hi: PackedInt32Array = rows[j + 1]
			for i in sides:
				_quad(lo[i + 1], lo[i], hi[i], hi[i + 1])
		for cap: float in [-1.0, 1.0]:
			var r := top if cap > 0 else bottom
			if r <= 0.0005:
				continue
			var y := hh * cap
			var inner := maxf(r - BAND, r * 0.55)
			var n := Vector3.UP * cap
			var center := _vertex(Vector3(0, y, 0), n, Vector2.ZERO, 0.0)
			var ring_in := PackedInt32Array()
			var ring_out := PackedInt32Array()
			for i in sides + 1:
				var a := TAU * i / sides
				var dir := Vector3(cos(a), 0, sin(a))
				ring_in.append(_vertex(dir * inner + Vector3.UP * y, n, Vector2(dir.x, dir.z) * inner, 0.0))
				ring_out.append(_vertex(dir * r + Vector3.UP * y, n, Vector2(dir.x, dir.z) * r, 1.0))
			for i in sides:
				if cap > 0:
					indices.append_array([center, ring_in[i], ring_in[i + 1]])
					_quad(ring_in[i], ring_in[i + 1], ring_out[i + 1], ring_out[i])
				else:
					indices.append_array([center, ring_in[i + 1], ring_in[i]])
					_quad(ring_in[i + 1], ring_in[i], ring_out[i], ring_out[i + 1])

	## Shells, profiles, spheres and tori: planar UVs from the dominant axis.
	func _generic(shape: Mesh) -> void:
		if shape == null or shape.get_surface_count() == 0:
			return
		var arrays := shape.surface_get_arrays(0)
		var src_v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var src_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var src_i: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var base := verts.size()
		for k in src_v.size():
			var p := src_v[k]
			var n := src_n[k] if k < src_n.size() else Vector3.UP
			var a := n.abs()
			var uv := Vector2(p.z, -p.y) if a.x >= a.y and a.x >= a.z else (Vector2(p.x, p.z) if a.y >= a.z else Vector2(p.x, -p.y))
			_vertex(p, n, uv, 0.0)
		if src_i.is_empty():
			for k in src_v.size():
				indices.append(base + k)
		else:
			for k in src_i:
				indices.append(base + k)
