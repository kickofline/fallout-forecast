class_name SceneMeshKit
extends RefCounted
## Shared low-poly primitive/material/viewport kit for CommandRoom3D & LobbyBay3D.

var _mats: Dictionary[Vector2i, StandardMaterial3D] = {}
var _box := BoxMesh.new()
var _cyl := CylinderMesh.new()

func _init() -> void:
	_cyl.top_radius = 0.5
	_cyl.bottom_radius = 0.5
	_cyl.height = 1.0
	_cyl.radial_segments = 12
	_cyl.rings = 0

func mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var key := Vector2i(color.to_rgba32(), int(glow * 100.0))
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.78 if glow <= 0.0 else 0.35
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	_mats[key] = m
	return m

func box(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO, glow := 0.0) -> MeshInstance3D:
	return _add(parent, _box, at, sz, color, rot, glow)

func cyl(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	return _add(parent, _cyl, at, sz, color, rot, 0.0)

func _add(parent: Node3D, mesh: Mesh, at: Vector3, sz: Vector3, color: Color, rot: Vector3, glow: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.scale = sz
	mi.rotation = rot
	mi.material_override = mat(color, glow)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

static func disable_shadows(node: Node) -> void:
	for mesh: Node in node.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func make_viewport(parent: Control, sz: Vector2i, transparent := false) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = sz
	vp.own_world_3d = true
	vp.transparent_bg = transparent
	vp.msaa_3d = Viewport.MSAA_DISABLED if WebMaterials.enabled() or OS.has_feature("web") else Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	parent.add_child(vp)
	return vp
