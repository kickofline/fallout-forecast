extends Node3D
## Presentation for supply pickups, owned by RunLoot.

const SCRAP_GEAR := preload("res://weapons/scrap_gear.gd")

@export_enum("ammo", "health", "suit", "supply", "scrap", "scrap_large", "decon", "ammo_box") var kind := "ammo"
var _age := 0.0
var _root := Node3D.new()
var _ring: MeshInstance3D

static var _mat_cache := {}
static var _ring_mats := {}
static var _ring_mesh: TorusMesh
static var _ring_meshes := {}

const SCRAP_AMBER := Color("#ffb33d")
const SCRAP_GOLD := Color("#ffd75e")
const DECON_CYAN := Color("#72f8ef")
const AMMO_AMBER := Color("#ffc96b")


func _ready() -> void:
	add_child(_root)
	var colors := {"ammo": Color("#f6cf64"), "health": Color("#ff6e91"), "suit": Color("#66dfda"), "supply": Color("#b5ef82"),
		"scrap": SCRAP_AMBER, "scrap_large": SCRAP_GOLD}
	var accent: Color = colors.get(kind, Color("#f6cf64"))
	match kind:
		"decon":
			_build_decon_tank()
			_add_ring(DECON_CYAN, 0.30, 0.36, 0.8)
			set_process(false)
			return
		"ammo_box":
			_build_ammo_box()
			_add_ring(AMMO_AMBER, 0.40, 0.45, 0.72)
			set_process(false)
			return
		"scrap":
			_build_scrap(accent)
			_add_ring(accent, 0.26, 0.34, 0.75)
			return
		"scrap_large":
			_build_scrap_cache(accent)
			_add_ring(accent, 0.36, 0.45, 0.85)
			_add_ring(SCRAP_AMBER, 0.52, 0.57, 0.6)
			return
		"health":
			_build_medkit(accent)
		"suit":
			_build_canister(accent)
		"supply":
			_build_supply_case(accent)
		_:
			_build_ammo(accent)
	_ring = MeshInstance3D.new()
	if _ring_mesh == null:
		_ring_mesh = TorusMesh.new()
		_ring_mesh.rings = 24
		_ring_mesh.ring_segments = 6
		_ring_mesh.inner_radius = 0.28
		_ring_mesh.outer_radius = 0.34
	_ring.mesh = _ring_mesh
	_ring.material_override = _ring_mat(accent)
	_ring.position.y = 0.04
	add_child(_ring)


static func _ring_mat(accent: Color, alpha := 0.45) -> StandardMaterial3D:
	var key := "%d_%d" % [accent.to_rgba32(), int(round(alpha * 100.0))]
	if _ring_mats.has(key):
		return _ring_mats[key]
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(accent.r, accent.g, accent.b, alpha)
	_ring_mats[key] = ring_mat
	return ring_mat


## Flat glowing ground ring; meshes are shared per size.
func _add_ring(accent: Color, inner: float, outer: float, alpha: float) -> void:
	var key := "%d_%d" % [int(inner * 100.0), int(outer * 100.0)]
	var mesh: TorusMesh = _ring_meshes.get(key)
	if mesh == null:
		mesh = TorusMesh.new()
		mesh.rings = 24
		mesh.ring_segments = 6
		mesh.inner_radius = inner
		mesh.outer_radius = outer
		_ring_meshes[key] = mesh
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = _ring_mat(accent, alpha)
	ring.position.y = 0.04
	add_child(ring)
	if _ring == null:
		_ring = ring


func _build_scrap(accent: Color) -> void:
	_add_gear(Vector3(0.0, 0.04, 0.0), Vector3(14.0, 0.0, 0.0), 0.225, accent, 0.95)


func _build_scrap_cache(accent: Color) -> void:
	_add_gear(Vector3(-0.08, 0.09, 0.04), Vector3(12.0, 10.0, 0.0), 0.285, accent, 1.3)
	_add_gear(Vector3(0.22, -0.03, -0.12), Vector3(18.0, -24.0, 15.0), 0.16, SCRAP_AMBER, 1.0)


func _add_gear(at: Vector3, tilt: Vector3, radius: float, accent: Color, glow: float) -> void:
	var gear := MeshInstance3D.new()
	gear.mesh = SCRAP_GEAR.mesh()
	gear.position = at
	gear.rotation_degrees = tilt
	gear.scale = Vector3.ONE * radius
	gear.material_override = _mat(accent, glow)
	_root.add_child(gear)


func _build_ammo(accent: Color) -> void:
	# Brass/olive ammo tin with three standing cartridges on top.
	_add_box(_root, Vector3(0, 0, 0), Vector3(0.42, 0.22, 0.24), Color("#3c4b39"))
	_add_box(_root, Vector3(0, 0.02, 0), Vector3(0.44, 0.06, 0.26), accent, 0.45)
	for x in [-0.11, 0.0, 0.11]:
		_add_cyl(_root, Vector3(x, 0.18, 0), 0.035, 0.16, accent, 0.5)
		_add_cone(_root, Vector3(x, 0.29, 0), 0.034, 0.07, Color("#d6874a"), 0.35)


func _build_decon_tank() -> void:
	var enamel := Color("#d6ebe4")
	var steel := Color("#203b44")
	_add_cyl(_root, Vector3(0, 0.035, 0), 0.18, 0.07, steel)
	_add_cyl(_root, Vector3(0, 0.273, 0), 0.162, 0.426, enamel)
	_add_cyl(_root, Vector3(0, 0.485, 0), 0.133, 0.068, Color("#328a90"))
	_add_cyl(_root, Vector3(0, 0.105, 0), 0.165, 0.036, Color("#328a90"))
	_add_cyl(_root, Vector3(0, 0.449, 0), 0.165, 0.035, DECON_CYAN, 0.8)
	_add_cyl(_root, Vector3(0, 0.545, 0), 0.05, 0.095, Color("#b7c3b9"))
	_add_box(_root, Vector3(0, 0.589, 0), Vector3(0.21, 0.033, 0.053), steel)
	_add_cyl(_root, Vector3(0, 0.61, 0), 0.039, 0.019, DECON_CYAN, 0.8)
	for side: float in [-1.0, 1.0]:
		_add_box(_root, Vector3(0, 0.312, side * 0.15), Vector3(0.21, 0.15, 0.045), steel)
		_add_box(_root, Vector3(0, 0.259, side * 0.174), Vector3(0.21, 0.043, 0.009), Color("#e4ae4d"))
		for x: float in [-0.071, -0.024, 0.024, 0.071]:
			var stripe := _add_box(_root, Vector3(x, 0.259, side * 0.18), Vector3(0.019, 0.041, 0.004), steel)
			stripe.rotation_degrees.z = 32.0 * side
		_stencil("CD / 87", Vector3(0, 0.334, side * 0.174), side, enamel)


func _build_ammo_box() -> void:
	var olive := Color("#4d573a")
	var dark := Color("#272d24")
	var brass := Color("#c39850")
	_add_box(_root, Vector3(0, 0.133, 0), Vector3(0.60, 0.22, 0.36), olive)
	_add_box(_root, Vector3(0, 0.25, 0), Vector3(0.63, 0.065, 0.39), dark)
	for side: float in [-1.0, 1.0]:
		_add_box(_root, Vector3(side * 0.22, 0.027, 0), Vector3(0.14, 0.054, 0.38), dark)
		_add_box(_root, Vector3(side * 0.24, 0.23, 0), Vector3(0.07, 0.11, 0.397), brass)
		_add_box(_root, Vector3(0, 0.144, side * 0.184), Vector3(0.51, 0.075, 0.011), dark)
		_stencil("CD-87   /   AMMO", Vector3(0, 0.146, side * 0.191), side, AMMO_AMBER)
	for x: float in [-0.145, -0.048, 0.048, 0.145]:
		_add_cyl(_root, Vector3(x, 0.333, -0.016), 0.03, 0.106, brass)
		_add_cone(_root, Vector3(x, 0.405, -0.016), 0.029, 0.043, Color("#bd7349"))
		_add_cyl(_root, Vector3(x, 0.287, -0.016), 0.035, 0.018, AMMO_AMBER)


func _stencil(text: String, at: Vector3, side: float, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font = preload("res://assets/fonts/VT323-Regular.ttf")
	label.font_size = 32
	label.pixel_size = 0.00155
	label.outline_size = 0
	label.modulate = color
	label.position = at
	label.rotation.y = PI if side < 0.0 else 0.0
	_root.add_child(label)


func _build_medkit(accent: Color) -> void:
	# White medical case with raised red/pink 3D cross on front, back and top + handle.
	_add_box(_root, Vector3.ZERO, Vector3(0.44, 0.3, 0.18), Color("#eff2ea"), 0.2)
	_add_box(_root, Vector3(0, 0.19, 0), Vector3(0.18, 0.06, 0.06), Color("#263444"))
	for z in [-0.095, 0.095]:
		_add_box(_root, Vector3(0, 0, z), Vector3(0.2, 0.065, 0.03), accent, 0.7)
		_add_box(_root, Vector3(0, 0, z), Vector3(0.065, 0.2, 0.03), accent, 0.7)
	_add_box(_root, Vector3(0, 0.155, 0), Vector3(0.16, 0.02, 0.055), accent, 0.6)
	_add_box(_root, Vector3(0, 0.155, 0), Vector3(0.055, 0.02, 0.14), accent, 0.6)


func _build_canister(accent: Color) -> void:
	# Pressurized cyan suit-repair canister with dark collar, valve cap and glowing level strip.
	_add_cyl(_root, Vector3(0, 0.04, 0), 0.14, 0.4, Color("#1f3542"))
	_add_cyl(_root, Vector3(0, 0.04, 0), 0.146, 0.22, accent, 0.65)
	_add_cyl(_root, Vector3(0, 0.26, 0), 0.11, 0.06, Color("#263444"))
	_add_cyl(_root, Vector3(0, 0.32, 0), 0.05, 0.08, Color("#d4dde0"))
	_add_box(_root, Vector3(0, 0.35, 0), Vector3(0.16, 0.03, 0.04), accent, 0.5)


func _build_supply_case(accent: Color) -> void:
	# Open field supply case with angled lid and visible ammo + med + canister inside.
	_add_box(_root, Vector3(0, -0.02, 0), Vector3(0.62, 0.24, 0.42), Color("#2b3a36"))
	_add_box(_root, Vector3(0, 0.09, 0), Vector3(0.64, 0.05, 0.44), accent, 0.4)
	var lid := Node3D.new()
	lid.position = Vector3(0, 0.1, -0.21)
	lid.rotation_degrees.x = -62.0
	_root.add_child(lid)
	_add_box(lid, Vector3(0, 0, 0.2), Vector3(0.62, 0.05, 0.42), Color("#364a42"))
	# Miniature contents peeking out of the open case.
	for x in [-0.19, -0.11]:
		_add_cyl(_root, Vector3(x, 0.17, 0.04), 0.03, 0.15, Color("#f6cf64"), 0.45)
	_add_box(_root, Vector3(0.02, 0.16, 0.02), Vector3(0.16, 0.14, 0.12), Color("#eff2ea"), 0.2)
	_add_box(_root, Vector3(0.02, 0.16, 0.085), Vector3(0.09, 0.03, 0.02), Color("#ff6e91"), 0.7)
	_add_box(_root, Vector3(0.02, 0.16, 0.085), Vector3(0.03, 0.09, 0.02), Color("#ff6e91"), 0.7)
	_add_cyl(_root, Vector3(0.2, 0.19, 0.02), 0.065, 0.22, Color("#66dfda"), 0.6)


static func _mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var key := "%d_%d" % [color.to_rgba32(), int(round(glow * 100.0))]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	_mat_cache[key] = m
	return m


func _add_box(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = at
	mi.material_override = _mat(color, glow)
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, at: Vector3, radius: float, height: float, color: Color, glow := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 10
	mi.mesh = cyl
	mi.position = at
	mi.material_override = _mat(color, glow)
	parent.add_child(mi)


func _add_cone(parent: Node3D, at: Vector3, radius: float, height: float, color: Color, glow := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.004
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 10
	mi.mesh = cyl
	mi.position = at
	mi.material_override = _mat(color, glow)
	parent.add_child(mi)


func _process(delta: float) -> void:
	_age += delta
	_root.position.y = 0.36 + sin(_age * 3.0) * 0.07
	_root.rotation.y += delta * 1.4
