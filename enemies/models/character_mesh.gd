extends RefCounted
## Faceted character hulls and a shared texel atlas. Each articulated joint
## bakes to one mesh with an opaque surface and, where needed, a glow surface.

enum Profile { CHAMFER, CLOTH, HOOD, BONE, PLATE, SAC }
enum Grain { FABRIC, SKIN, METAL, SLICK }

const EDGE := [
	Vector2(-.5, -.28), Vector2(-.28, -.5), Vector2(.28, -.5), Vector2(.5, -.28),
	Vector2(.5, .28), Vector2(.28, .5), Vector2(-.28, .5), Vector2(-.5, .28),
]
const WEB_EDGE := [
	Vector2(-.5, -.28), Vector2(-.28, -.5), Vector2(.28, -.5),
	Vector2(.5, -.28), Vector2(.42, .5), Vector2(-.42, .5),
]
# Rings are height, width, depth and forward shift, from sole to crown.
const RINGS := {
	Profile.CHAMFER: [Vector4(-.5, .83, .83, 0), Vector4(.5, 1, 1, 0)],
	Profile.CLOTH: [Vector4(-.5, .70, .75, .025), Vector4(-.22, .87, .96, -.025), Vector4(.26, 1, 1, 0), Vector4(.5, .76, .77, .045)],
	Profile.HOOD: [Vector4(-.5, .59, .67, -.02), Vector4(-.24, .90, 1, -.055), Vector4(.24, 1, .97, 0), Vector4(.5, .60, .68, .06)],
	Profile.BONE: [Vector4(-.5, .56, .64, -.06), Vector4(.04, .74, .82, .05), Vector4(.5, 1, 1, 0)],
	Profile.PLATE: [Vector4(-.5, .40, .51, .08), Vector4(-.12, .87, 1, -.02), Vector4(.27, 1, .81, 0), Vector4(.5, .66, .51, .08)],
	Profile.SAC: [Vector4(-.5, .36, .43, .01), Vector4(-.25, .83, .83, -.06), Vector4(.14, 1, 1, 0), Vector4(.5, .48, .50, .065)],
}

static var _hulls := {}
static var _lit: StandardMaterial3D


static func hull(profile: Profile) -> ArrayMesh:
	if _hulls.has(profile):
		return _hulls[profile]
	var rings: Array = RINGS[profile]
	var edge_loop := EDGE
	if WebMaterials.enabled():
		edge_loop = WEB_EDGE
		# Keep the crown and sole, and let one broad fold carry the outline.
		if profile == Profile.BONE:
			rings = [rings[0], rings[2]]
		elif rings.size() == 4:
			rings = [rings[0], rings[2], rings[3]]
	var vertices: Array[PackedVector3Array] = []
	for ring: Vector4 in rings:
		var points := PackedVector3Array()
		for edge: Vector2 in edge_loop:
			points.append(Vector3(edge.x * ring.y, ring.x, edge.y * ring.z + ring.w))
		vertices.append(points)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := vertices.back() as PackedVector3Array
	var bottom := vertices.front() as PackedVector3Array
	for i in range(1, edge_loop.size() - 1):
		_face(tool, [top[0], top[i], top[i + 1]], Vector3.UP, true)
		_face(tool, [bottom[0], bottom[i + 1], bottom[i]], Vector3.DOWN, true)
	for band in vertices.size() - 1:
		for i in edge_loop.size():
			var next := (i + 1) % edge_loop.size()
			var face: Array[Vector3] = [vertices[band][i], vertices[band][next], vertices[band + 1][next], vertices[band + 1][i]]
			var normal := (face[2] - face[0]).cross(face[1] - face[0]).normalized()
			_face(tool, [face[0], face[1], face[2]], normal, false)
			_face(tool, [face[0], face[2], face[3]], normal, false)
	tool.index()
	var mesh := tool.commit()
	_hulls[profile] = mesh
	return mesh


static func _face(tool: SurfaceTool, points: Array[Vector3], normal: Vector3, end_cap: bool) -> void:
	for point in points:
		var u := point.x + .5 if end_cap or absf(normal.z) >= absf(normal.x) else point.z + .5
		var v := point.z + .5 if end_cap else .5 - point.y
		tool.set_uv(Vector2(u, v))
		tool.set_normal(normal)
		tool.add_vertex(point)


static func bake(joint: Node3D, cast_shadow: bool, cached: ArrayMesh = null) -> ArrayMesh:
	var lit_parts: Array[MeshInstance3D] = []
	var glow_parts: Array[MeshInstance3D] = []
	for child in joint.get_children():
		var part := child as MeshInstance3D
		if part == null or part.mesh == null or not part.visible:
			continue
		var material := part.material_override as StandardMaterial3D
		if material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		if WebMaterials.glows(material) or material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			glow_parts.append(part)
		else:
			lit_parts.append(part)
	if lit_parts.is_empty() and glow_parts.is_empty():
		return null
	var baked := cached
	if baked == null:
		baked = ArrayMesh.new()
		_append_surface(baked, lit_parts, false)
		_append_surface(baked, glow_parts, true)
	var instance := MeshInstance3D.new()
	instance.name = "Shell"
	instance.mesh = baked
	if not cast_shadow:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for parts in [lit_parts, glow_parts]:
		for part: MeshInstance3D in parts:
			joint.remove_child(part)
			part.queue_free()
	joint.add_child(instance)
	return baked


## The map collects its wet surfaces up front. Character shells can arrive
## after that scan, so enroll their shared material after RetroScreen's swap.
static func register_wet_shell(joint: Node3D) -> void:
	if not is_instance_valid(joint) or not joint.is_inside_tree():
		return
	var instance := joint.get_node_or_null("Shell") as MeshInstance3D
	var scene := joint.get_tree().current_scene
	var weather_fx := scene.get_node_or_null("WeatherFX") if scene else null
	if instance and weather_fx:
		var material := instance.get_active_material(0)
		weather_fx._collect_surface(material)
		if material is ShaderMaterial and material.has_meta(&"storm_wet_surface"):
			var wetness := snappedf(WeatherManager.storm_intensity, .025)
			material.set_shader_parameter("wetness", wetness)


static func _append_surface(baked: ArrayMesh, parts: Array[MeshInstance3D], glowing: bool) -> void:
	if parts.is_empty():
		return
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var coordinates := PackedVector2Array()
	var indices := PackedInt32Array()
	for part in parts:
		var arrays := part.mesh.surface_get_arrays(0)
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var source_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var source_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var transform := part.transform
		var normal_transform := transform.basis.inverse().transposed()
		var color := (part.material_override as StandardMaterial3D).albedo_color
		var grain := int(part.get_meta(&"grain", Grain.FABRIC))
		var tile := Vector2(grain % 2, grain >> 1) * .5
		var offset := vertices.size()
		for i in source.size():
			vertices.append(transform * source[i])
			normals.append((normal_transform * source_normals[i]).normalized())
			colors.append(color)
			var uv := source_uvs[i].clamp(Vector2.ZERO, Vector2.ONE)
			coordinates.append(tile + (Vector2.ONE + uv * 14.0) / 32.0)
		if source_indices.is_empty():
			for i in source.size():
				indices.append(offset + i)
		else:
			for index in source_indices:
				indices.append(offset + index)
	var surface := []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = vertices
	surface[Mesh.ARRAY_NORMAL] = normals
	surface[Mesh.ARRAY_COLOR] = colors
	surface[Mesh.ARRAY_INDEX] = indices
	if not glowing:
		surface[Mesh.ARRAY_TEX_UV] = coordinates
	baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	baked.surface_set_material(baked.get_surface_count() - 1, MeshMerge.glow_material() if glowing else _shell_material())


static func _shell_material() -> StandardMaterial3D:
	if _lit == null:
		_lit = StandardMaterial3D.new()
		_lit.vertex_color_use_as_albedo = true
		_lit.vertex_color_is_srgb = true
		_lit.albedo_texture = _atlas()
		_lit.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		_lit.roughness = .52
		_lit.set_meta(&"storm_wet_surface", true)
	return _lit


static func _atlas() -> ImageTexture:
	var atlas := Image.create_empty(32, 32, false, Image.FORMAT_RGB8)
	for y in 32:
		for x in 32:
			var u := x % 16
			var v := y % 16
			var grain := int(x >= 16) + 2 * int(y >= 16)
			var noise := posmod(u * 13 + v * 7 + u * v * 5, 11) / 100.0
			var value := .90 + noise
			match grain:
				Grain.FABRIC:
					if v == 3 + int(u / 4) or v == 11 - int(u / 5):
						value -= .12
				Grain.SKIN:
					if posmod(u + v * 3, 9) < 2 or (v < 4 and u > 8):
						value -= .19
				Grain.METAL:
					if u == 2 or v == 12 or (u > 9 and v == u - 6):
						value -= .16
				Grain.SLICK:
					if u == 5 + int(v / 5) or (u == 11 and v < 9):
						value += .09
					elif u == 8 or v == 10:
						value -= .21
			atlas.set_pixel(x, y, Color(value, value, value))
	atlas.generate_mipmaps()
	return ImageTexture.create_from_image(atlas)
