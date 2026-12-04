extends RefCounted
## Low-poly meshes and shared renderer gates for the local storm effects.

const SURFACE := preload("res://enemies/boss/fx/storm_surface.gdshader")
const VEIL := preload("res://enemies/boss/fx/storm_veil.gdshader")


static func visible_client() -> bool:
	return not Net.dedicated and DisplayServer.get_name() != "headless"


static func desktop() -> bool:
	# StormSurface, StormVeil, AcidSurface and BossWarning are unshaded,
	# texture-free shaders that run fast on WebGL2 / Compatibility too.
	return visible_client()


static func surface(kind: int, dark: Color, mid: Color, light: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("surface_kind", kind)
	material.set_shader_parameter("shadow_color", dark)
	material.set_shader_parameter("mid_color", mid)
	material.set_shader_parameter("rim_color", light)
	var snap := 0.0 if (OS.has_feature("web") or WebMaterials.emulate_web_look() or not Settings.retro_enabled) else 120.0
	material.set_shader_parameter("snap", snap)
	return material


static func veil(tint: Color, opacity: float, curtain := false) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = VEIL
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("opacity", opacity)
	material.set_shader_parameter("curtain", curtain)
	material.set_shader_parameter("steady", Settings.reduced_flash)
	return material


static func blob(radius: float, segments := 12, rings := 7) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = segments
	mesh.rings = rings
	return mesh


static func mount(parent: Node3D, shape: Mesh, mat: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = at
	parent.add_child(instance)
	return instance


## One stepped ribbon, edged in two dimensions. The cross section reads from
## both underneath and beside the cloud.
static func add_arc(tool: SurfaceTool, points: PackedVector3Array, width: float) -> void:
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var dir := (b - a).normalized()
		var across := dir.cross(Vector3.FORWARD).normalized()
		if across.is_zero_approx():
			across = Vector3.RIGHT
		var depth := across.cross(dir)
		for axis in [across, depth]:
			var start: Vector3 = axis * width * lerpf(1.0, 0.25, float(i) / points.size())
			var finish: Vector3 = start * 0.8
			var vertices := [a - start, a + start, b - finish, b - finish, a + start, b + finish]
			for k in [0, 1, 2, 3, 4, 5, 2, 1, 0, 5, 4, 3]:
				tool.set_normal(Vector3.UP)
				tool.add_vertex(vertices[k])
