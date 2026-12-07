@tool
class_name PropMeshBuilder
extends RefCounted
## Unified procedural mesh batcher: unit primitive caches, SurfaceTool material
## batching, glow/halo/pool helpers, ground raycasts, and headless guard.

const GLOW_SHADER: Shader = preload("res://props/shelter_glow.gdshader")
const _UNIT_UV: Rect2 = Rect2(0.0, 0.0, 1.0, 1.0)
const _QUV: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
const _HOFF: Array[Vector2] = [Vector2(-1.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0)]
const _QIDX: Array[int] = [0, 1, 2, 0, 2, 3]

class Prim extends RefCounted:
	var verts: PackedVector3Array
	var norms: PackedVector3Array
	var uvs: PackedVector2Array
	var idx: PackedInt32Array

class Batch extends RefCounted:
	var mat: Material
	var st: SurfaceTool
	var name: String = ""
	var shadow: bool = false
	var margin: float = 0.0

class RayHit extends RefCounted:
	var ok: bool = false
	var pos: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP

static var _prims: Dictionary[String, Prim] = {}
var frame: Transform3D = Transform3D.IDENTITY
var web: bool = false
var _batches: Dictionary[String, Batch] = {}
var _order: Array[String] = []

func _init(use_web: bool = false) -> void: web = use_web

static func should_skip_visuals(level: Node3D) -> bool:
	return level == null or DisplayServer.get_name() == "headless" or (not Engine.is_editor_hint() and Net.dedicated)

static func is_web() -> bool:
	return OS.has_feature("web") or (not Engine.is_editor_hint() and WebMaterials.enabled())

static func ray_hit(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int = 1) -> RayHit:
	var res: RayHit = RayHit.new()
	var hit: Dictionary[Variant, Variant] = {}
	hit.assign(space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, mask)))
	if not hit.is_empty():
		res.ok = true; res.pos = hit["position"] as Vector3; res.normal = hit["normal"] as Vector3
	return res

static func ground_y(space: PhysicsDirectSpaceState3D, pos: Vector3, top: float = 1.3, bottom: float = -2.0, fallback: float = 0.0) -> float:
	var h: RayHit = ray_hit(space, Vector3(pos.x, top, pos.z), Vector3(pos.x, bottom, pos.z))
	return h.pos.y if h.ok else fallback

static func axes(yaw_deg: float) -> Array[Vector3]:
	var r: float = deg_to_rad(yaw_deg)
	return [Vector3(cos(r), 0.0, -sin(r)), Vector3(sin(r), 0.0, cos(r))]

static func rot(deg: Vector3) -> Basis: return Basis.from_euler(deg * (PI / 180.0))

static func make_mat(col: Color = Color.WHITE, rough: float = 0.86, metal: float = 0.0,
		energy: float = 0.0, vertex_col: bool = false, wet: bool = false) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col; m.roughness = rough; m.metallic = metal
	m.vertex_color_use_as_albedo = vertex_col; m.vertex_color_is_srgb = vertex_col
	if energy > 0.0:
		m.emission_enabled = true; m.emission = col; m.emission_energy_multiplier = energy
	if wet:
		m.set_meta(&"storm_wet_surface", true)
	return m

static func make_glow_mat(energy: float = 2.4, storm: float = 0.0, fade_start: float = 26.0, fade_length: float = 42.0) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = GLOW_SHADER
	m.set_shader_parameter("energy", energy); m.set_shader_parameter("storm", storm)
	m.set_shader_parameter("fade_start", fade_start); m.set_shader_parameter("fade_length", fade_length)
	return m

static func make_sign_mat(tex: Texture2D, tint: Color = Color.WHITE) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex; m.albedo_color = tint
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return m

static func _unit(kind: String, sides: int = 8, top_ratio: float = 1.0) -> Prim:
	var key: String = "c:%d:%.2f" % [sides, top_ratio] if kind == "cyl" else kind
	if _prims.has(key):
		return _prims[key]
	var mesh: PrimitiveMesh
	if kind == "box":
		var bm: BoxMesh = BoxMesh.new(); bm.size = Vector3.ONE; mesh = bm
	elif kind == "prism":
		var pm: PrismMesh = PrismMesh.new(); pm.size = Vector3.ONE; mesh = pm
	else:
		var cm: CylinderMesh = CylinderMesh.new()
		cm.radial_segments = sides; cm.rings = 0; cm.height = 1.0
		cm.bottom_radius = 0.5; cm.top_radius = 0.5 * top_ratio; mesh = cm
	var arr: Array = mesh.get_mesh_arrays()
	var p: Prim = Prim.new()
	p.verts = arr[Mesh.ARRAY_VERTEX]; p.norms = arr[Mesh.ARRAY_NORMAL]
	p.uvs = arr[Mesh.ARRAY_TEX_UV]; p.idx = arr[Mesh.ARRAY_INDEX]
	_prims[key] = p
	return p

func register(mat: Material, batch_name: String = "", cast_shadow: bool = false, extra_cull: float = 0.0) -> SurfaceTool:
	var key: String = "%d|%d" % [mat.get_instance_id(), int(cast_shadow)]
	var b: Batch = _batches.get(key)
	if b == null:
		b = Batch.new(); b.mat = mat; b.st = SurfaceTool.new()
		b.st.begin(Mesh.PRIMITIVE_TRIANGLES); b.shadow = cast_shadow
		_batches[key] = b; _order.append(key)
	if not batch_name.is_empty():
		b.name = batch_name
	b.margin = maxf(b.margin, extra_cull)
	return b.st

func _emit(mat: Material, p: Prim, xf: Transform3D, col: Color, uv_rect: Rect2, glow_seed: float, shadow: bool) -> void:
	var st: SurfaceTool = register(mat, "", shadow)
	var w: Transform3D = frame * xf
	var nb: Basis = w.basis.inverse().transposed()
	var is_glow: bool = glow_seed >= 0.0
	var vc: Color = Color(col.r, col.g, col.b, glow_seed) if is_glow else col
	for i: int in p.idx:
		st.set_normal((nb * p.norms[i]).normalized()); st.set_color(vc)
		st.set_uv(Vector2(0.5, 0.5) if is_glow else uv_rect.position + p.uvs[i] * uv_rect.size)
		if is_glow:
			st.set_uv2(Vector2.ZERO)
		st.add_vertex(w * p.verts[i])

func box(mat: Material, pos: Vector3, size: Vector3, col: Color = Color.WHITE, rot_deg: Vector3 = Vector3.ZERO, shadow: bool = false, uv_rect: Rect2 = _UNIT_UV) -> void:
	_emit(mat, _unit("box"), Transform3D(rot(rot_deg).scaled_local(size), pos), col, uv_rect, -1.0, shadow)

func prism(mat: Material, base: Vector3, size: Vector3, col: Color = Color.WHITE, yaw_deg: float = 0.0) -> void:
	var b: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg + 90.0)).scaled_local(Vector3(size.z, size.y, size.x))
	_emit(mat, _unit("prism"), Transform3D(b, base + Vector3(0.0, size.y * 0.5, 0.0)), col, _UNIT_UV, -1.0, false)

func cyl(mat: Material, pos: Vector3, radius: float, height: float, col: Color = Color.WHITE, top_ratio: float = 1.0, rot_deg: Vector3 = Vector3.ZERO, sides: int = 8, shadow: bool = false, uv_rect: Rect2 = _UNIT_UV) -> void:
	var s: int = maxi(5, sides - 2) if web and sides > 6 else sides
	_emit(mat, _unit("cyl", s, top_ratio), Transform3D(rot(rot_deg).scaled_local(Vector3(radius * 2.0, height, radius * 2.0)), pos), col, uv_rect, -1.0, shadow)

func beam(mat: Material, a: Vector3, b: Vector3, thick: float, col: Color = Color.WHITE, shadow: bool = false, uv_rect: Rect2 = _UNIT_UV) -> void:
	var d: Vector3 = b - a; var length: float = d.length()
	if length < 0.002:
		return
	var dir: Vector3 = d / length
	var q: Quaternion = Quaternion(Vector3.UP, dir) if dir.y > -0.999 else Quaternion(Vector3.RIGHT, PI)
	_emit(mat, _unit("box"), Transform3D(Basis(q).scaled_local(Vector3(thick, length, thick)), (a + b) * 0.5), col, uv_rect, -1.0, shadow)

## Glow quads (halo/pool) carry UV2 like glow boxes; plain quads never set it, so they can share
## a SurfaceTool batch with boxes without a vertex-format mismatch.
func quad(mat: Material, c: Vector3, r: Vector3, u: Vector3, n: Vector3, col: Color = Color.WHITE, uv_rect: Rect2 = _UNIT_UV, billboard: bool = false, is_glow: bool = false) -> void:
	var st: SurfaceTool = register(mat)
	var wc: Vector3 = frame * c; var wr: Vector3 = frame.basis * r; var wu: Vector3 = frame.basis * u
	var wn: Vector3 = (frame.basis.orthonormalized() * n).normalized(); var rad: float = wr.length()
	var pts: Array[Vector3] = [wc - wr + wu, wc + wr + wu, wc + wr - wu, wc - wr - wu]
	for i: int in _QIDX:
		st.set_normal(wn); st.set_color(col); st.set_uv(uv_rect.position + _QUV[i] * uv_rect.size)
		if is_glow: st.set_uv2(_HOFF[i] * rad if billboard else Vector2.ZERO)
		st.add_vertex(wc if billboard else pts[i])

func glow(mat: Material, pos: Vector3, size: Vector3, tint: Color, fseed: float, rot_deg: Vector3 = Vector3.ZERO, is_cyl: bool = false, sides: int = 6, top_ratio: float = 1.0) -> void:
	_emit(mat, _unit("cyl" if is_cyl else "box", sides, top_ratio), Transform3D(rot(rot_deg).scaled_local(size), pos), tint, _UNIT_UV, fseed, false)

func halo(mat: Material, pos: Vector3, radius: float, tint: Color, fseed: float) -> void:
	quad(mat, pos, Vector3.RIGHT * radius, Vector3.UP * radius, Vector3.BACK, Color(tint.r, tint.g, tint.b, fseed), _UNIT_UV, true, true)

func pool(mat: Material, pos: Vector3, r: Vector3, f: Vector3, tint: Color, fseed: float) -> void:
	quad(mat, pos, r, f, Vector3.UP, Color(tint.r, tint.g, tint.b, fseed), _UNIT_UV, false, true)

func commit(parent: Node3D, cast_shadow: bool = false, disable_gi: bool = false) -> int:
	var calls: int = 0
	for key: String in _order:
		var b: Batch = _batches[key]; var mesh: ArrayMesh = b.st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = b.name if not b.name.is_empty() else "Batch_%d" % calls
		mi.mesh = mesh; mi.material_override = b.mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (b.shadow or cast_shadow) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if disable_gi:
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if b.margin > 0.0:
			mi.extra_cull_margin = b.margin
		parent.add_child(mi); calls += 1
	_batches.clear(); _order.clear()
	return calls
