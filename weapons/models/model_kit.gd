extends RefCounted
## Turns GunModels/ItemModels part trees into finished retro gear.

const SHADER := preload("res://weapons/models/gear.gdshader")
const SettingsScript := preload("res://game/settings.gd")
enum Kind { PAINT, METAL, WOOD, POLY, RUBBER, GLOW, FABRIC, DECAL }
const BAND := 0.0045
const KIND_META := &"kit_kind"
const SKIP_META := &"kit_skip"
const MERGE_META := &"kit_merge"

static var _shared: ShaderMaterial
static var _detail: ImageTexture
static var _tinted: Dictionary[int, ShaderMaterial] = {}
static var _kinds: Dictionary[int, int] = {}

static func _clone(params: Dictionary[String, Variant]) -> ShaderMaterial:
	var copy := material().duplicate() as ShaderMaterial
	for k: String in params: copy.set_shader_parameter(k, params[k])
	return copy

static func material() -> ShaderMaterial:
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = SHADER
		_shared.set_shader_parameter("detail", detail_texture())
		_shared.set_shader_parameter("snap", snap_value())
		var s := _settings()
		if s != null: s.video_changed.connect(_refresh_snap)
	return _shared

static func viewmodel_material() -> ShaderMaterial: return _clone({"viewmodel": 1.0, "rim": 0.35, "fill": 0.06})
static func pickup_material(rim: Color) -> ShaderMaterial:
	var key := rim.to_rgba32()
	if not _tinted.has(key): _tinted[key] = _clone({"rim_color": rim, "rim": 0.9, "fill": 0.06, "lift": 0.12})
	return _tinted[key]
static func snap_value() -> float:
	var s := _settings()
	var flat := int(OS.has_feature("web")) + int(WebMaterials.emulate_web_look()) + int(s != null and not s.retro_enabled)
	return 120.0 * float(flat == 0)

static func _settings() -> SettingsScript:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Settings") as SettingsScript if tree else null
static func _refresh_snap() -> void:
	var value := snap_value()
	if _shared: _shared.set_shader_parameter("snap", value)
	for copy: ShaderMaterial in _tinted.values(): copy.set_shader_parameter("snap", value)

static func detail_texture() -> ImageTexture:
	if _detail: return _detail
	var rng := RandomNumberGenerator.new()
	rng.seed = 1987
	var coarse := PackedFloat32Array()
	coarse.resize(256)
	for i: int in 256: coarse[i] = rng.randf()
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for px: int in 4096:
		var x := px & 63
		var y := px >> 6
		var c := coarse[(y / 4 % 16) * 16 + x / 4 % 16] * 0.6 + coarse[((y / 2 + 7) % 16) * 16 + (x / 2 + 3) % 16] * 0.25 + rng.randf() * 0.15
		var warp := sin(float(y) * 0.45 + coarse[(y / 4 % 16) * 16] * 6.0) * 2.0
		var g := clampf((0.5 + 0.5 * sin((float(x) + warp) * 1.3 + coarse[(x / 8) % 16] * 4.0)) * 0.8 + rng.randf() * 0.2, 0.0, 1.0)
		img.set_pixel(x, y, Color(c, g, 0.0, 0.0))
	for _s: int in 22:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 63)
		var dx := rng.randi_range(0, 1) * 2 - 1
		for step: int in rng.randi_range(3, 9):
			var sx := (x + step * dx + 64) & 63
			var sy := (y + step / 3) & 63
			var p := img.get_pixel(sx, sy)
			p.b = rng.randf_range(0.6, 1.0)
			img.set_pixel(sx, sy, p)
	for _d: int in 34:
		var x := rng.randi_range(0, 63)
		var y := rng.randi_range(0, 63)
		var p := img.get_pixel(x, y)
		p.a = 1.0
		img.set_pixel(x, y, p)
		var p2 := img.get_pixel(x, (y + 1) & 63)
		p2.a = maxf(p2.a, 0.95 * float(rng.randi_range(0, 1)))
		img.set_pixel(x, (y + 1) & 63, p2)
	img.generate_mipmaps()
	_detail = ImageTexture.create_from_image(img)
	return _detail

static func tag(mesh: MeshInstance3D, kind: Kind) -> MeshInstance3D:
	_kinds[mesh.get_instance_id()] = kind
	mesh.set_meta(KIND_META, kind)
	return mesh

static func kind_of(mesh: MeshInstance3D) -> int:
	var id := mesh.get_instance_id()
	if _kinds.has(id): return _kinds[id]
	var m := mesh.material_override as StandardMaterial3D
	if m == null: return Kind.PAINT
	if m.emission_enabled: return Kind.GLOW
	if m.metallic >= 0.4: return Kind.METAL
	var c := m.albedo_color
	var wood := int(c.h > 0.04) * int(c.h < 0.12) * int(c.s > 0.45) * int(c.v < 0.5)
	return [Kind.PAINT, Kind.WOOD, Kind.POLY][maxi(wood, 2 * int(c.v < 0.17))]

static func finish(root: Node3D, merge_all := false) -> void: _finish_node(root, merge_all)
static func _convertible(mesh: MeshInstance3D) -> bool:
	var m := mesh.material_override as StandardMaterial3D
	if mesh.mesh == null or m == null: return false
	return int(m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED) * int(not m.no_depth_test) \
			* int(int(m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED) + int(m.emission_enabled) > 0) == 1
static func _set_kit(mesh: MeshInstance3D, built: ArrayMesh) -> void:
	mesh.mesh = built
	mesh.material_override = material()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _finish_node(node: Node3D, merge_all: bool) -> void:
	var group: Array[MeshInstance3D] = []
	for child: Node in node.get_children():
		var mesh := child as MeshInstance3D
		if mesh and _convertible(mesh):
			if int(int(merge_all) + int(String(mesh.name).begins_with("@")) > 0) * int(mesh.visible) * int(mesh.get_child_count() == 0) == 1:
				group.append(mesh)
				continue
			var single := Builder.new()
			single.add(mesh, Transform3D.IDENTITY, mesh.get_instance_id(), kind_of(mesh))
			_kinds.erase(mesh.get_instance_id())
			_set_kit(mesh, single.commit())
		if child is Node3D: _finish_node(child as Node3D, merge_all)
	if group.is_empty(): return
	var builder := Builder.new()
	for mesh: MeshInstance3D in group:
		builder.add(mesh, mesh.transform, mesh.get_instance_id(), kind_of(mesh))
		_kinds.erase(mesh.get_instance_id())
		node.remove_child(mesh)
		mesh.free()
	var out := MeshInstance3D.new()
	out.name = "Kit"
	_set_kit(out, builder.commit())
	node.add_child(out)

static func apply(root: Node, mat: Material) -> void:
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.material_override is ShaderMaterial and (mesh.material_override as ShaderMaterial).shader == SHADER:
			mesh.material_override = mat

class Builder:
	const FACES: Array[Vector3i] = [Vector3i(0, 1, 2), Vector3i(0, 2, 1), Vector3i(1, 2, 0), Vector3i(1, 0, 2), Vector3i(2, 0, 1), Vector3i(2, 1, 0)]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var _xf := Transform3D.IDENTITY
	var _nb := Basis.IDENTITY
	var _col := Color.WHITE
	var _off := Vector2.ZERO
	var _glow := 0.0
	func add(mesh: MeshInstance3D, xform: Transform3D, part_seed: int, kind: int) -> void:
		var m := mesh.material_override as StandardMaterial3D
		_xf = xform
		_nb = xform.basis.inverse().transposed()
		_col = Color(m.albedo_color, (kind + 0.5) / 8.0)
		_glow = m.emission_energy_multiplier / 4.0 * float(kind == Kind.GLOW)
		var h := hash(part_seed)
		_off = Vector2(float(h % 997) / 997.0, float((h / 997) % 991) / 991.0) * 0.37
		var s := mesh.mesh
		if s is BoxMesh: _box((s as BoxMesh).size)
		elif s is CylinderMesh:
			var c := s as CylinderMesh
			_cylinder(c.top_radius, c.bottom_radius, c.height, maxi(c.radial_segments, 8))
		else: _generic(s)
	func commit() -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_TEX_UV2] = uv2s
		a[Mesh.ARRAY_INDEX] = indices
		var out := ArrayMesh.new()
		if not verts.is_empty(): out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		return out
	func _v(p: Vector3, n: Vector3, uv: Vector2, edge: float) -> int:
		verts.append(_xf * p)
		normals.append((_nb * n).normalized())
		colors.append(_col)
		uvs.append(uv + _off)
		uv2s.append(Vector2(edge, _glow))
		return verts.size() - 1
	func _quad(a: int, b: int, c: int, d: int) -> void: indices.append_array([a, c, b, a, d, c])
	func _box(size: Vector3) -> void:
		var half := size * 0.5
		for fi: int in 6:
			var f := FACES[fi]
			var sgn := 1.0 - 2.0 * float(fi & 1)
			var n := Vector3.ZERO
			n[f.x] = sgn
			var hu: float = half[f.y]
			var hv: float = half[f.z]
			var eu := minf(BAND, hu * 0.45)
			var ev := minf(BAND, hv * 0.45)
			var us: Array[float] = [-hu, -hu + eu, hu - eu, hu]
			var vs: Array[float] = [-hv, -hv + ev, hv - ev, hv]
			var base := verts.size()
			for idx: int in 16:
				var i := idx & 3
				var j := idx >> 2
				var p := Vector3.ZERO
				p[f.x] = sgn * half[f.x]
				p[f.y] = us[i]
				p[f.z] = vs[j]
				_v(p, n, Vector2(us[i], -vs[j]), float(i * (3 - i) * j * (3 - j) == 0))
			for idx: int in 9:
				var a := base + (idx / 3) * 4 + (idx % 3)
				_quad(a, a + 1, a + 5, a + 4)
	func _cylinder(top: float, bottom: float, height: float, sides: int) -> void:
		var hh := height * 0.5
		var e := minf(BAND, hh * 0.45)
		var hs := maxf(height, 0.0001)
		var ys: Array[float] = [-hh, -hh + e, hh - e, hh]
		var slope := (bottom - top) / hs
		var dirs: Array[Vector3] = []
		var stride := sides + 1
		var base := verts.size()
		for i: int in stride:
			var a := TAU * i / sides
			dirs.append(Vector3(cos(a), 0, sin(a)))
		for idx: int in 4 * stride:
			var j := idx / stride
			var i := idx % stride
			var r := lerpf(bottom, top, (ys[j] + hh) / hs)
			_v(dirs[i] * r + Vector3.UP * ys[j], (dirs[i] + Vector3.UP * slope).normalized(),
				Vector2(TAU * i / sides * maxf(top, bottom), -ys[j]), float(j * (3 - j) == 0))
		for q: int in 3 * sides:
			var a := base + (q / sides) * stride + (q % sides)
			_quad(a + 1, a, a + stride, a + stride + 1)
		for cap_r: Vector2 in [Vector2(-1.0, bottom), Vector2(1.0, top)]:
			if cap_r.y <= 0.0005: continue
			var y := hh * cap_r.x
			var r := cap_r.y
			var inner := maxf(r - BAND, r * 0.55)
			var n := Vector3.UP * cap_r.x
			var ctr := _v(Vector3(0, y, 0), n, Vector2.ZERO, 0.0)
			for i: int in stride:
				var d := dirs[i]
				_v(d * inner + Vector3.UP * y, n, Vector2(d.x, d.z) * inner, 0.0)
				_v(d * r + Vector3.UP * y, n, Vector2(d.x, d.z) * r, 1.0)
			var o := int(cap_r.x > 0.0)
			for i: int in sides:
				var ia := ctr + 1 + (i + 1 - o) * 2
				var ib := ctr + 1 + (i + o) * 2
				indices.append_array([ctr, ia, ib])
				_quad(ia, ib, ib + 1, ia + 1)
	func _generic(shape: Mesh) -> void:
		if shape == null or shape.get_surface_count() == 0: return
		var a := shape.surface_get_arrays(0)
		var sv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var sn := PackedVector3Array()
		var si := PackedInt32Array(range(sv.size()))
		if a[Mesh.ARRAY_NORMAL] != null: sn = a[Mesh.ARRAY_NORMAL]
		else:
			sn.resize(sv.size())
			sn.fill(Vector3.UP)
		if a[Mesh.ARRAY_INDEX] != null and (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0: si = a[Mesh.ARRAY_INDEX]
		var base := verts.size()
		for k: int in sv.size():
			var p := sv[k]
			var n := sn[k]
			var uvs3: Array[Vector2] = [Vector2(p.z, -p.y), Vector2(p.x, p.z), Vector2(p.x, -p.y)]
			_v(p, n, uvs3[n.abs().max_axis_index()], 0.0)
		for k: int in si: indices.append(base + k)
