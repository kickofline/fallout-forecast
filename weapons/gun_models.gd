class_name GunModels
## Custom low-poly gun models built from compact data tables in viewmodel space
## (-Z forward, +Y up). Sets "muzzle" and "sight" metas; named pivots animate.

const GUNMETAL := Color("2b3038")
const POLYMER := Color("1c1f25")
const STEEL := Color("5d6670")
const WOOD := Color("6e4a2c")
const WOOD_DARK := Color("4f3420")
const BRASS := Color("d9b45a")
const SAFETY_ORANGE := Color("ff7a2e")
const HAZARD_YELLOW := Color("f2c53d")
const TOXIC_GREEN := Color("9be04a")
const NEON_PINK := Color("ff4fa3")
const NEON_TEAL := Color("4fe6d8")
const Kit := preload("res://weapons/models/model_kit.gd")
const DARK_HOLE := Color("050607")
const DARK_PORT := Color("0b0d10")
const RED_PAINT := Color("e23b2e")
const UPRIGHT := Vector3.ZERO
const BARREL_ROT := Vector3(90, 0, 0)

static var _materials: Dictionary[String, StandardMaterial3D] = {}

static func build(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Gun_" + id
	root.set_meta("sight", Vector3.INF)
	var builders: Dictionary[String, Callable] = {
		"rifle": _rifle, "shotgun": _shotgun, "flare": _flare_gun, "dome": _dome_grenade,
		"bug_bomb": _bug_bomb, "frag": _frag, "revolver": _revolver.bind(false),
		"service_revolver": _revolver.bind(true), "nailgun": _nailgun, "boombox": _boombox,
	}
	if builders.has(id): builders[id].call(root)
	else: push_warning("Unknown gun model " + id)
	for mesh: Node in root.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Kit.finish(root)
	return root

static func _rifle(root: Node3D) -> void:
	var an := Color("30363f")
	var ms := Color("454b52")
	_extrude(root, 0.044, PackedVector2Array([Vector2(0.08, -0.014), Vector2(0.08, 0.024), Vector2(-0.112, 0.024), Vector2(-0.122, 0.016), Vector2(-0.122, -0.014)]), GUNMETAL, 0.55)
	_extrude(root, 0.04, PackedVector2Array([Vector2(0.076, -0.014), Vector2(0.076, -0.044), Vector2(0.05, -0.05), Vector2(0.012, -0.05), Vector2(-0.004, -0.064), Vector2(-0.07, -0.064), Vector2(-0.074, -0.014)]), an, 0.45)
	_extrude(root, 0.036, PackedVector2Array([Vector2(0.15, 0.012), Vector2(0.244, 0.016), Vector2(0.244, -0.06), Vector2(0.226, -0.062), Vector2(0.176, -0.028), Vector2(0.15, -0.024)]), POLYMER)
	_b(root, [[Vector3(0.046, 0.004, 0.2), Vector3(0, -0.0145, -0.021), Color("16191e")], [Vector3(0.026, 0.007, 0.31), Vector3(0, 0.0275, -0.07), POLYMER],
		[Vector3(0.05, 0.008, 0.01), Vector3(0, 0.02, 0.084), STEEL, 0.6], [Vector3(0.012, 0.01, 0.026), Vector3(0, 0.02, 0.07), GUNMETAL, 0.55],
		[Vector3(0.004, 0.018, 0.05), Vector3(0.0225, 0.002, -0.025), DARK_PORT], [Vector3(0.003, 0.016, 0.046), Vector3(0.0245, -0.002, -0.025), STEEL, 0.5],
		[Vector3(0.008, 0.016, 0.012), Vector3(0.026, 0.009, 0.012), GUNMETAL, 0.55], [Vector3(0.002, 0.004, 0.012), Vector3(-0.0215, -0.03, 0.047), SAFETY_ORANGE],
		[Vector3(0.014, 0.012, 0.02), Vector3(0, -0.032, -0.245), POLYMER], [Vector3(0.022, 0.022, 0.02), Vector3(0, 0.002, -0.31), GUNMETAL, 0.6],
		[Vector3(0.003, 0.012, 0.003), Vector3(0, 0.04, -0.31), STEEL, 0.6], [Vector3(0.03, 0.074, 0.034), Vector3(0, -0.087, 0.06), POLYMER, 0.0, Vector3(-22, 0, 0)],
		[Vector3(0.034, 0.008, 0.04), Vector3(0, -0.122, 0.074), POLYMER, 0.0, Vector3(-22, 0, 0)], [Vector3(0.008, 0.005, 0.052), Vector3(0, -0.07, 0.022), GUNMETAL, 0.6],
		[Vector3(0.006, 0.018, 0.005), Vector3(0, -0.056, 0.015), STEEL, 0.6, Vector3(-12, 0, 0)], [Vector3(0.04, 0.078, 0.012), Vector3(0, -0.022, 0.25), Color("121418")],
		[Vector3(0.0365, 0.008, 0.03), Vector3(0, -0.005, 0.2), HAZARD_YELLOW], [Vector3(0.006, 0.014, 0.01), Vector3(0, -0.07, 0.235), STEEL, 0.6],
		[Vector3(0.03, 0.008, 0.044), Vector3(0, 0.037, -0.005), GUNMETAL, 0.6], [Vector3(0.045, 0.0035, 0.022), Vector3(0, 0.079, -0.008), GUNMETAL, 0.6],
		[Vector3(0.002, 0.004, 0.004), Vector3(0.0305, 0.052, 0.002), Color(1, 0.2, 0.15), -1.6]])
	_c(root, [[0.0075, 0.022, Vector3(0.025, 0.008, 0.045), STEEL, 0.6], [0.004, 0.006, Vector3(-0.022, -0.03, 0.045), BRASS, 0.5, Vector3(0, 0, 90)],
		[0.028, 0.17, Vector3(0, -0.001, -0.205), POLYMER, 0.0, Vector3(90, 0, 22.5), 8], [0.03, 0.012, Vector3(0, -0.001, -0.125), GUNMETAL, 0.55, Vector3(90, 0, 22.5), 8],
		[0.024, 0.01, Vector3(0, -0.001, -0.292), GUNMETAL, 0.55, Vector3(90, 0, 22.5), 8], [0.0085, 0.14, Vector3(0, 0, -0.36), STEEL, 0.75],
		[0.0115, 0.042, Vector3(0, 0, -0.433), Color("1a1d22"), 0.5], [0.013, 0.11, Vector3(0, -0.004, 0.135), GUNMETAL, 0.5],
		[0.0055, 0.008, Vector3(0.026, 0.05, 0.002), GUNMETAL, 0.6, Vector3(0, 0, 90)]])
	_rep_b(root, 13, Vector3(0.032, 0.004, 0.011), Vector3(0, 0.0325, 0.074), Vector3(0, 0, -0.0235), STEEL, 0.6)
	_rep_b(root, 3, Vector3(0.031, 0.004, 0.006), Vector3(0, -0.07, 0.04), Vector3(0, -0.017, -0.007), Color("0e1013"), 0.0, Vector3(-22, 0, 0))
	_rep_b(root, 3, Vector3(0.041, 0.003, 0.013), Vector3(0, 0, 0.25), Vector3(0, -0.02, 0), Color("24272c"))
	_sym_b(root, Vector3(0.004, 0.036, 0.008), Vector3(0.008, 0.026, -0.31), GUNMETAL, 0.6, Vector3(0, 0, -14), true)
	_sym_b(root, Vector3(0.003, 0.036, 0.022), Vector3(0.021, 0.06, -0.008), GUNMETAL, 0.6)
	_sym_b(root, Vector3(0.006, 0.006, 0.026), Vector3(0.018, 0.044, -0.008), GUNMETAL, 0.6, Vector3(0, 0, 45), true)
	for s: float in [-1.0, 1.0]: _rep_b(root, 4, Vector3(0.004, 0.011, 0.024), Vector3(s * 0.025, 0.004, -0.155), Vector3(0, 0, -0.034), DARK_PORT)
	for i: int in 3:
		var a := TAU * i / 3.0 + 0.5
		_box(root, Vector3(0.004, 0.004, 0.026), Vector3(cos(a) * 0.0105, sin(a) * 0.0105, -0.437), DARK_HOLE)
	var mag := _pivot(root, "Magazine", Vector3(0, -0.1, -0.035), Vector3(12, 0, 0))
	_b(mag, [[Vector3(0.026, 0.056, 0.044), Vector3(0, 0.02, 0), ms, 0.45], [Vector3(0.026, 0.05, 0.042), Vector3(0, -0.028, -0.006), ms, 0.45, Vector3(10, 0, 0)],
		[Vector3(0.032, 0.008, 0.05), Vector3(0, -0.055, -0.012), POLYMER, 0.0, Vector3(10, 0, 0)], [Vector3(0.0265, 0.006, 0.02), Vector3(0, 0.038, 0), BRASS, 0.6]])
	_sym_b(mag, Vector3(0.003, 0.08, 0.008), Vector3(0.0135, -0.002, 0.008), ms.darkened(0.25), 0.45, Vector3(5, 0, 0))
	var glass := MeshInstance3D.new()
	var lens := QuadMesh.new()
	lens.size = Vector2(0.039, 0.036)
	glass.mesh = lens
	glass.position = Vector3(0, 0.06, -0.015)
	glass.material_override = _glass()
	root.add_child(glass)
	var dot_at := Vector3(0, 0.06, -0.016)
	_dot(root, dot_at, Color(1.0, 0.14, 0.12), 0.0013)
	root.set_meta("sight", dot_at)
	root.set_meta("muzzle", Vector3(0, 0, -0.455))

static func _shotgun(root: Node3D) -> void:
	var bl := Color("262b33")
	_extrude(root, 0.046, PackedVector2Array([Vector2(0.08, -0.03), Vector2(0.08, 0.02), Vector2(0.06, 0.031), Vector2(-0.08, 0.031), Vector2(-0.08, -0.03)]), bl, 0.55)
	_extrude(root, 0.04, PackedVector2Array([Vector2(0.078, 0.014), Vector2(0.11, 0.008), Vector2(0.27, -0.018), Vector2(0.276, -0.104), Vector2(0.24, -0.1), Vector2(0.12, -0.048), Vector2(0.078, -0.032)]), WOOD)
	_b(root, [[Vector3(0.006, 0.022, 0.06), Vector3(0.0235, 0.006, -0.01), DARK_PORT], [Vector3(0.028, 0.006, 0.07), Vector3(0, -0.032, -0.01), DARK_PORT],
		[Vector3(0.002, 0.03, 0.11), Vector3(-0.0235, -0.002, 0), STEEL, 0.6], [Vector3(0.0025, 0.003, 0.09), Vector3(-0.0238, 0.008, 0), BRASS, 0.5],
		[Vector3(0.026, 0.04, 0.012), Vector3(0, -0.002, -0.355), bl, 0.6], [Vector3(0.012, 0.004, 0.37), Vector3(0, 0.03, -0.265), bl, 0.6],
		[Vector3(0.044, 0.092, 0.016), Vector3(0, -0.06, 0.284), Color("16120e"), 0.0, Vector3(-6, 0, 0)], [Vector3(0.045, 0.093, 0.003), Vector3(0, -0.06, 0.2745), Color("e2dccb"), 0.0, Vector3(-6, 0, 0)],
		[Vector3(0.008, 0.006, 0.05), Vector3(0, -0.04, 0.03), GUNMETAL, 0.6], [Vector3(0.006, 0.016, 0.005), Vector3(0, -0.032, 0.026), STEEL, 0.6, Vector3(-12, 0, 0)],
		[Vector3(0.006, 0.03, 0.06), Vector3(-0.026, -0.004, 0), bl, 0.5]])
	_c(root, [[0.011, 0.38, Vector3(0, 0.014, -0.27), STEEL, 0.75, BARREL_ROT, 12], [0.0045, 0.004, Vector3(0, 0.014, -0.4605), DARK_HOLE],
		[0.0095, 0.3, Vector3(0, -0.017, -0.23), bl, 0.6], [0.012, 0.016, Vector3(0, -0.017, -0.386), STEEL, 0.75]])
	_rep_b(root, 14, Vector3(0.004, 0.005, 0.006), Vector3(0, 0.0265, -0.1), Vector3(0, 0, -0.025), bl, 0.6)
	_rep_b(root, 4, Vector3(0.041, 0.003, 0.03), Vector3(0, -0.004, 0.115), Vector3(0, -0.008, 0.002), WOOD_DARK, 0.0, Vector3(-14, 0, 0))
	_sym_b(root, Vector3(0.006, 0.01, 0.008), Vector3(0.007, 0.036, 0.06), GUNMETAL, 0.6)
	for i: int in 4:
		_c(root, [[0.0052, 0.026, Vector3(-0.032, -0.003, -0.024 + i * 0.016), Color("a32c25"), 0.0, UPRIGHT],
			[0.0056, 0.007, Vector3(-0.032, -0.019, -0.024 + i * 0.016), BRASS, 0.6, UPRIGHT]])
	var pump := _pivot(root, "Pump")
	_b(pump, [[Vector3(0.05, 0.04, 0.115), Vector3(0, -0.017, -0.2), WOOD], [Vector3(0.042, 0.012, 0.115), Vector3(0, -0.04, -0.2), WOOD_DARK],
		[Vector3(0.046, 0.034, 0.008), Vector3(0, -0.017, -0.14), bl, 0.6], [Vector3(0.046, 0.034, 0.008), Vector3(0, -0.017, -0.26), bl, 0.6]])
	_rep_b(pump, 6, Vector3(0.052, 0.005, 0.006), Vector3(0, -0.014, -0.155), Vector3(0, 0, -0.018), WOOD_DARK)
	var bead := Vector3(0, 0.034, -0.445)
	_dot(root, bead, Color(1.0, 0.86, 0.45), 0.0032)
	root.set_meta("sight", bead)
	root.set_meta("muzzle", Vector3(0, 0.014, -0.465))

static func _flare_gun(root: Node3D) -> void:
	var barrel := _pivot(root, "Barrel", Vector3(0, 0, -0.02))
	_c(barrel, [[0.02, 0.17, Vector3(0, 0.022, -0.085), SAFETY_ORANGE],
		[0.014, 0.172, Vector3(0, 0.022, -0.085), Color("140c08")], [0.023, 0.02, Vector3(0, 0.022, -0.16), Color("d9581c")]])
	_b(root, [[Vector3(0.034, 0.05, 0.075), Vector3(0, 0.012, 0.025), SAFETY_ORANGE],
		[Vector3(0.032, 0.085, 0.04), Vector3(0, -0.05, 0.055), Color("2a1d18"), 0.0, Vector3(-16, 0, 0)],
		[Vector3(0.008, 0.02, 0.012), Vector3(0, 0.045, 0.06), STEEL, 0.7], [Vector3(0.008, 0.006, 0.04), Vector3(0, -0.02, 0), STEEL, 0.6]])
	_rep_b(root, 4, Vector3(0.034, 0.005, 0.03), Vector3(0, -0.03, 0.05), Vector3(0, -0.016, 0.004), Color("3d2a22"))
	root.set_meta("muzzle", Vector3(0, 0.022, -0.18))

static func _dome_grenade(root: Node3D) -> void:
	_c(root, [[0.034, 0.06, Vector3(0, -0.008, 0), Color("d8dee4"), 0.0, UPRIGHT, 14], [0.0355, 0.008, Vector3(0, -0.036, 0), GUNMETAL, 0.5, UPRIGHT, 14],
		[0.037, 0.012, Vector3(0, 0.026, 0), NEON_TEAL, -2.4, UPRIGHT, 14], [0.03, 0.014, Vector3(0, 0.039, 0), GUNMETAL, 0.6, UPRIGHT, 14],
		[0.017, 0.01, Vector3(0, 0.05, 0), NEON_TEAL, -3.0, UPRIGHT, 12], [0.008, 0.004, Vector3(0, 0.056, 0), Color("e8fffb"), -3.0, UPRIGHT]])
	_b(root, [[Vector3(0.05, 0.014, 0.004), Vector3(0, -0.012, -0.0345), HAZARD_YELLOW], [Vector3(0.05, 0.004, 0.0045), Vector3(0, -0.012, -0.0348), POLYMER],
		[Vector3(0.01, 0.022, 0.03), Vector3(0.036, 0.008, 0), RED_PAINT], [Vector3(0.006, 0.008, 0.012), Vector3(0.042, 0.016, 0), STEEL, 0.6]])
	_radial_b(root, 6, 0.034, -0.01, Vector3(0.006, 0.05, 0.006), Color("aeb6be"))
	_radial_b(root, 8, 0.029, 0.039, Vector3(0.004, 0.012, 0.008), STEEL, 0.6)
	_radial_b(root, 3, 0.03, -0.045, Vector3(0.012, 0.03, 0.012), GUNMETAL, 0.6, 0.0, 0.0, false)
	_radial_b(root, 3, 0.033, -0.06, Vector3(0.014, 0.004, 0.016), POLYMER, 0.0, 0.0, 0.0, false)
	_rep_b(root, 3, Vector3(0.004, 0.004, 0.003), Vector3(-0.01, 0.006, -0.0345), Vector3(0.01, 0, 0), TOXIC_GREEN, -1.8)
	root.set_meta("muzzle", Vector3(0, 0.06, 0))

static func _frag(root: Node3D) -> void:
	var ol := Color("4b5a32")
	var body := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.032
	sp.height = 0.075
	sp.radial_segments = 12
	sp.rings = 7
	body.mesh = sp
	body.material_override = _material(ol, 0.15)
	root.add_child(body)
	for row: int in 4:
		var y := -0.024 + row * 0.016
		var r := sqrt(maxf(0.0, 1.0 - pow(y / 0.0375, 2.0))) * 0.032
		_radial_b(root, 8, r, y, Vector3(0.011, 0.011, 0.006), ol.lightened(0.08), 0.1, 90.0, 0.5 * (row % 2))
	_c(root, [[0.0265, 0.006, Vector3(0, 0.026, 0), HAZARD_YELLOW, 0.0, UPRIGHT, 12],
		[0.013, 0.022, Vector3(0, 0.045, 0), STEEL, 0.7, UPRIGHT], [0.0155, 0.006, Vector3(0, 0.038, 0), STEEL, 0.7, UPRIGHT]])
	_b(root, [[Vector3(0.012, 0.012, 0.03), Vector3(0, 0.054, -0.012), STEEL, 0.7], [Vector3(0.012, 0.062, 0.005), Vector3(0, 0.02, -0.036), STEEL, 0.7, Vector3(-8, 0, 0)],
		[Vector3(0.012, 0.012, 0.005), Vector3(0, -0.013, -0.03), STEEL, 0.7, Vector3(40, 0, 0)], [Vector3(0.008, 0.0025, 0.0025), Vector3(0.01, 0.05, 0), STEEL, 0.7]])
	_ring(root, 0.0085, 0.0115, Vector3(0.018, 0.05, 0), STEEL)
	root.set_meta("muzzle", Vector3(0, 0.06, 0))

static func _bug_bomb(root: Node3D) -> void:
	_c(root, [[0.032, 0.09, Vector3.ZERO, HAZARD_YELLOW, 0.2, UPRIGHT], [0.0325, 0.018, Vector3(0, 0.015, 0), Color("1d1f22"), 0.0, UPRIGHT],
		[0.024, 0.02, Vector3(0, 0.055, 0), STEEL, 0.7, UPRIGHT], [0.008, 0.02, Vector3(0, 0.072, 0), RED_PAINT, 0.0, UPRIGHT]])
	_ring(root, 0.009, 0.013, Vector3(0.018, 0.075, 0), STEEL, 24)
	_dot(root, Vector3(0, 0.02, -0.033), TOXIC_GREEN, 0.006)
	root.set_meta("muzzle", Vector3(0, 0.08, 0))

static func _revolver(root: Node3D, service := false) -> void:
	var sv := int(service)
	var fr: Color = [BRASS, Color("4f5862")][sv]
	var dr: Color = [Color("b4643c"), Color("596875")][sv]
	var m: float = [0.8, 0.65][sv]
	var gw: Color = [Color("2a1a14"), Color("4a3020")][sv]
	_c(root, [[0.0105, 0.1, Vector3(0, 0.02, -0.085), fr, m, BARREL_ROT, 12],
		[0.0045, 0.004, Vector3(0, 0.02, -0.1355), DARK_HOLE], [0.004, 0.03, Vector3(0, 0.012, 0), STEEL, 0.7, Vector3(0, 0, 90)]])
	_b(root, [[Vector3(0.011, 0.008, 0.1), Vector3(0, 0.031, -0.085), fr, m], [Vector3(0.012, 0.012, 0.075), Vector3(0, 0.005, -0.075), fr, m],
		[Vector3(0.003, 0.01, 0.012), Vector3(0, 0.039, -0.128), fr.darkened(0.2), m], [Vector3(0.012, 0.01, 0.07), Vector3(0, 0.033, -0.01), fr, m],
		[Vector3(0.026, 0.044, 0.016), Vector3(0, 0.008, -0.038), fr, m], [Vector3(0.028, 0.048, 0.05), Vector3(0, 0, 0.035), fr, m],
		[Vector3(0.026, 0.012, 0.055), Vector3(0, -0.022, -0.005), fr, m], [Vector3(0.008, 0.024, 0.014), Vector3(0, 0.034, 0.06), STEEL, 0.7, Vector3(-28, 0, 0)],
		[Vector3(0.01, 0.005, 0.014), Vector3(0, 0.046, 0.068), STEEL, 0.7, Vector3(-10, 0, 0)], [Vector3(0.024, 0.07, 0.032), Vector3(0, -0.05, 0.062), fr, m, Vector3(-18, 0, 0)],
		[Vector3(0.031, 0.072, 0.03), Vector3(0, -0.051, 0.064), gw, 0.0, Vector3(-18, 0, 0)], [Vector3(0.026, 0.008, 0.034), Vector3(0, -0.087, 0.075), fr, m, Vector3(-18, 0, 0)],
		[Vector3(0.006, 0.02, 0.028), Vector3(0, -0.03, 0.02), fr, m], [Vector3(0.005, 0.014, 0.004), Vector3(0, -0.028, 0.012), STEEL, 0.7, Vector3(-15, 0, 0)]])
	_rep_b(root, 4, Vector3(0.0115, 0.003, 0.012), Vector3(0, 0.035, -0.05), Vector3(0, 0, -0.022), fr.darkened(0.3), m)
	_rep_b(root, 5, Vector3(0.032, 0.002, 0.024), Vector3(0, -0.032, 0.059), Vector3(0, -0.01, 0.0032), gw.darkened(0.35), 0.0, Vector3(-18, 0, 0))
	_sym_b(root, Vector3(0.003, 0.006, 0.008), Vector3(0.004, 0.04, 0.03), fr.darkened(0.25), m)
	var cyl := _pivot(root, "Cylinder", Vector3(0, 0.012, -0.01), BARREL_ROT)
	_c(cyl, [[0.024, 0.045, Vector3.ZERO, dr, 0.8, UPRIGHT, 12], [0.021, 0.006, Vector3(0, -0.0245, 0), dr.darkened(0.2), 0.8, UPRIGHT, 12]])
	_radial_b(cyl, 6, 0.0235, 0.0, Vector3(0.006, 0.03, 0.004), dr.darkened(0.35), 0.8, 90.0, 0.5)
	for i: int in 6:
		var b := TAU * i / 6.0
		_cylinder(cyl, 0.0048, 0.004, Vector3(cos(b) * 0.0135, -0.0215, sin(b) * 0.0135), [SAFETY_ORANGE, Color("0b0705")][sv], [-0.9, 0.0][sv], UPRIGHT, 8)
	if service: _ring(root, 0.004, 0.0065, Vector3(0, -0.095, 0.085), STEEL, 10, 4)
	else:
		for s: float in [-1.0, 1.0]:
			_c(root, [[0.008, 0.003, Vector3(s * 0.0165, -0.048, 0.062), Color("ffb15a"), -1.3, Vector3(0, 0, 90), 12],
				[0.0095, 0.002, Vector3(s * 0.016, -0.048, 0.062), BRASS, 0.8, Vector3(0, 0, 90), 12]])
	_dot(root, Vector3(0, 0.044, -0.12), Color(1.0, 0.86, 0.45), 0.0025)
	root.set_meta("sight", Vector3(0, 0.044, -0.12))
	root.set_meta("muzzle", Vector3(0, 0.02, -0.14))

static func _nailgun(root: Node3D) -> void:
	var body := HAZARD_YELLOW.darkened(0.05)
	var h := Color("22262b")
	_extrude(root, 0.05, PackedVector2Array([Vector2(0.06, -0.025), Vector2(0.06, 0.03), Vector2(0.02, 0.046), Vector2(-0.11, 0.046), Vector2(-0.14, 0.03), Vector2(-0.14, -0.022), Vector2(-0.02, -0.026)]), body)
	_b(root, [[Vector3(0.052, 0.006, 0.2), Vector3(0, -0.005, -0.04), h], [Vector3(0.0505, 0.018, 0.05), Vector3(0, 0.02, 0.02), Color("ece4c8")],
		[Vector3(0.051, 0.006, 0.05), Vector3(0, 0.02, 0.02), Color("b8322a")], [Vector3(0.032, 0.05, 0.05), Vector3(0, -0.005, -0.165), h],
		[Vector3(0.014, 0.014, 0.05), Vector3(0, -0.012, -0.212), STEEL, 0.7], [Vector3(0.02, 0.006, 0.012), Vector3(0, -0.012, -0.24), STEEL, 0.7],
		[Vector3(0.034, 0.09, 0.04), Vector3(0, -0.065, 0.05), h, 0.0, Vector3(-14, 0, 0)], [Vector3(0.036, 0.06, 0.012), Vector3(0, -0.07, 0.068), Color("141619"), 0.0, Vector3(-14, 0, 0)],
		[Vector3(0.008, 0.022, 0.012), Vector3(0, -0.03, 0.022), body, 0.0, Vector3(-10, 0, 0)], [Vector3(0.03, 0.01, 0.04), Vector3(0, -0.11, 0.06), h, 0.0, Vector3(-14, 0, 0)],
		[Vector3(0.012, 0.024, 0.07), Vector3(0.028, 0.03, 0.02), h], [Vector3(0.003, 0.012, 0.0025), Vector3(0.0625, 0.04, 0.012), Color("e8ffd0"), -2.2, Vector3(0, 0, 30)],
		[Vector3(0.004, 0.03, 0.006), Vector3(0.0255, 0.036, 0.045), DARK_PORT], [Vector3(0.003, 0.005, 0.004), Vector3(0.0225, 0.046, 0.045), Color("ff4b3a"), -1.8],
		[Vector3(0.004, 0.007, 0.004), Vector3(0.006, -0.038, -0.185), TOXIC_GREEN, -1.4], [Vector3(0.004, 0.011, 0.004), Vector3(-0.006, -0.042, -0.155), TOXIC_GREEN, -1.4]])
	_rep_b(root, 5, Vector3(0.0525, 0.004, 0.012), Vector3(0, 0.032, -0.09), Vector3(0, 0, 0.022), h)
	_rep_b(root, 3, Vector3(0.003, 0.005, 0.004), Vector3(0.0225, 0.025, 0.045), Vector3(0, 0.007, 0), TOXIC_GREEN, -1.8)
	_c(root, [[0.009, 0.002, Vector3(0, -0.012, -0.2), STEEL, 0.6], [0.009, 0.002, Vector3(0, -0.012, -0.208), STEEL, 0.6],
		[0.009, 0.002, Vector3(0, -0.012, -0.216), STEEL, 0.6], [0.0195, 0.08, Vector3(0.042, 0.032, 0.02), TOXIC_GREEN, -0.9, BARREL_ROT, 12],
		[0.022, 0.008, Vector3(0.042, 0.032, -0.022), STEEL, 0.6, BARREL_ROT, 12], [0.022, 0.008, Vector3(0.042, 0.032, 0.062), STEEL, 0.6, BARREL_ROT, 12],
		[0.0205, 0.004, Vector3(0.042, 0.032, 0), h, 0.0, BARREL_ROT, 12], [0.0205, 0.004, Vector3(0.042, 0.032, 0.04), h, 0.0, BARREL_ROT, 12],
		[0.0035, 0.04, Vector3(0.032, 0, -0.03), Color("2f6e2a"), 0.0, Vector3(60, 0, 0)]])
	var mag := _pivot(root, "Magazine", Vector3(0, -0.06, -0.12))
	_b(mag, [[Vector3(0.02, 0.1, 0.03), Vector3.ZERO, STEEL, 0.6], [Vector3(0.022, 0.08, 0.004), Vector3(0, 0, 0.0155), h], [Vector3(0.024, 0.012, 0.034), Vector3(0, -0.053, 0), body]])
	_rep_b(mag, 6, Vector3(0.0205, 0.003, 0.026), Vector3(0, -0.04, -0.001), Vector3(0, 0.014, 0), Color("8c939a"), 0.6)
	root.set_meta("muzzle", Vector3(0, -0.01, -0.25))

static func _boombox(root: Node3D) -> void:
	var cc := Color("2b2d36")
	var tr := Color("9aa0a8")
	_b(root, [[Vector3(0.18, 0.1, 0.05), Vector3(0, 0, 0.02), cc], [Vector3(0.182, 0.012, 0.052), Vector3(0, 0.046, 0.02), tr, 0.6],
		[Vector3(0.182, 0.006, 0.052), Vector3(0, -0.047, 0.02), tr, 0.6], [Vector3(0.05, 0.034, 0.004), Vector3(0, -0.01, -0.006), Color("15171c")],
		[Vector3(0.04, 0.016, 0.003), Vector3(0, -0.012, -0.0085), Color("3a2d2a")], [Vector3(0.05, 0.012, 0.004), Vector3(0, 0.02, -0.006), Color("0d1012")],
		[Vector3(0.14, 0.012, 0.012), Vector3(0, 0.065, 0.02), STEEL, 0.7], [Vector3(0.004, 0.012, 0.008), Vector3(0, 0.115, -0.17), GUNMETAL, 0.6],
		[Vector3(0.016, 0.01, 0.008), Vector3(0, 0.114, 0.02), GUNMETAL, 0.6], [Vector3(0.028, 0.05, 0.03), Vector3(0.03, -0.068, 0.03), POLYMER, 0.0, Vector3(-14, 0, 0)]])
	_sym_b(root, Vector3(0.01, 0.02, 0.014), Vector3(0.07, 0.056, 0.02), STEEL, 0.7)
	for s: float in [-1.0, 1.0]:
		var x := s * 0.055
		_c(root, [[0.033, 0.004, Vector3(x, -0.004, -0.006), tr, 0.6, BARREL_ROT, 14], [0.03, 0.006, Vector3(x, -0.004, -0.008), Color("111215"), 0.0, BARREL_ROT, 14],
			[0.026, 0.002, Vector3(x, -0.004, -0.0115), Color("1d1f24"), 0.0, BARREL_ROT, 12], [0.019, 0.002, Vector3(x, -0.004, -0.0119), Color("1d1f24"), 0.0, BARREL_ROT, 12],
			[0.012, 0.002, Vector3(x, -0.004, -0.0123), Color("1d1f24"), 0.0, BARREL_ROT, 12], [0.009, 0.008, Vector3(x, -0.004, -0.013), STEEL, 0.6],
			[0.004, 0.003, Vector3(s * 0.01, -0.012, -0.0095), Color("ece4c8"), 0.0, BARREL_ROT, 8]])
	for i: int in 7:
		var lv := 0.004 + 0.007 * absf(sin(i * 1.7))
		_box(root, Vector3(0.004, lv, 0.003), Vector3(-0.018 + i * 0.006, 0.0155 + lv * 0.5, -0.008), [NEON_TEAL, NEON_PINK][int(i > 4)], -1.8)
	for i: int in 5: _box(root, Vector3(0.01, 0.006, 0.01), Vector3(-0.034 + i * 0.017, 0.054, 0.032), [tr, RED_PAINT][int(i == 2)], 0.4)
	_c(root, [[0.026, 0.24, Vector3(0, 0.085, -0.08), Color("3b3f4a"), 0.4, BARREL_ROT, 12], [0.03, 0.03, Vector3(0, 0.085, 0.045), cc, 0.4, BARREL_ROT, 12],
		[0.02, 0.004, Vector3(0, 0.085, -0.2005), DARK_HOLE, 0.0, BARREL_ROT, 12], [0.028, 0.012, Vector3(0, 0.085, -0.02), STEEL, 0.6, BARREL_ROT, 12],
		[0.028, 0.012, Vector3(0, 0.085, -0.12), STEEL, 0.6, BARREL_ROT, 12], [0.027, 0.02, Vector3(0, 0.085, -0.185), NEON_PINK, -1.4, BARREL_ROT, 12],
		[0.0272, 0.006, Vector3(0, 0.085, -0.16), NEON_PINK, -1.0, BARREL_ROT, 12]])
	root.set_meta("muzzle", Vector3(0, 0.085, -0.2))

static func projectile(id: String) -> Node3D:
	if id in ["bug_bomb", "dome", "frag"]:
		var canister := build(id)
		canister.scale = Vector3.ONE * 1.6
		return canister
	var root := Node3D.new()
	if id == "flare": _cylinder(root, 0.02, 0.07, Vector3.ZERO, Color(1.0, 0.3, 0.2), -3.0)
	elif id == "boombox": _c(root, [[0.03, 0.16, Vector3.ZERO, Color("3b3f4a"), 0.4], [0.031, 0.03, Vector3(0, 0, -0.08), NEON_PINK, -2.0]])
	else: _cylinder(root, 0.01, 0.04, Vector3.ZERO, BRASS, 0.8)
	return root

const B_PAD: Array[Array] = [[0.0, Vector3.ZERO], [Vector3.ZERO], []]
const C_PAD: Array[Array] = [[0.0, BARREL_ROT, 10], [BARREL_ROT, 10], [10], []]
static func _pivot(parent: Node3D, label: String, at := Vector3.ZERO, rot := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = label
	n.position = at
	n.rotation_degrees = rot
	parent.add_child(n)
	return n
static func _b(parent: Node3D, rows: Array[Array]) -> void:
	for r: Variant in rows:
		var p: Array[Variant] = r + B_PAD[r.size() - 3]
		_box(parent, p[0], p[1], p[2], float(p[3]), p[4])
static func _c(parent: Node3D, rows: Array[Array]) -> void:
	for r: Variant in rows:
		var p: Array[Variant] = r + C_PAD[r.size() - 4]
		_cylinder(parent, float(p[0]), float(p[1]), p[2], p[3], float(p[4]), p[5], int(p[6]))
static func _rep_b(parent: Node3D, n: int, size: Vector3, start: Vector3, step: Vector3, color: Color, metal := 0.0, rot := Vector3.ZERO) -> void:
	for i: int in n: _box(parent, size, start + step * i, color, metal, rot)
static func _rep_c(parent: Node3D, n: int, r: float, length: float, start: Vector3, step: Vector3, color: Color, metal := 0.0, rot := BARREL_ROT) -> void:
	for i: int in n: _cylinder(parent, r, length, start + step * i, color, metal, rot)
static func _sym_b(parent: Node3D, size: Vector3, at: Vector3, color: Color, metal := 0.0, rot := Vector3.ZERO, flip_rot := false) -> void:
	for s: float in [-1.0, 1.0]:
		var rs: float = [1.0, s][int(flip_rot)]
		_box(parent, size, Vector3(s * at.x, at.y, at.z), color, metal, Vector3(rot.x, rot.y * rs, rot.z * rs))
static func _radial_b(parent: Node3D, n: int, r: float, y: float, size: Vector3, color: Color, metal := 0.0, rot_off := 0.0, phase := 0.0, orient := true) -> void:
	for i: int in n:
		var a := TAU * (float(i) + phase) / float(n)
		_box(parent, size, Vector3(cos(a) * r, y, sin(a) * r), color, metal, Vector3(0, (-rad_to_deg(a) + rot_off) * float(orient), 0))
static func _ring(parent: Node3D, inner: float, outer: float, at: Vector3, color: Color, rings := 16, segs := 6) -> void:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.rings = rings
	t.ring_segments = segs
	t.inner_radius = inner
	t.outer_radius = outer
	m.mesh = t
	m.position = at
	m.rotation_degrees = Vector3(0, 0, 90)
	m.material_override = _material(color, 0.7)
	parent.add_child(m)
static func _mat(color: Color, metal: float) -> StandardMaterial3D: return _glow(color, -metal) if metal < 0.0 else _material(color, metal)
static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color, metal := 0.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = at
	m.rotation_degrees = rot
	m.material_override = _mat(color, metal)
	parent.add_child(m)
	return m
static func _cylinder(parent: Node3D, radius: float, length: float, at: Vector3, color: Color, metal := 0.0, rot := BARREL_ROT, sides := 10) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = sides
	c.rings = 1
	m.mesh = c
	m.position = at
	m.rotation_degrees = rot
	m.material_override = _mat(color, metal)
	parent.add_child(m)
	return m

static func _extrude(parent: Node3D, width: float, outline: PackedVector2Array, color: Color, metal := 0.0) -> MeshInstance3D:
	var pts := outline.duplicate()
	if Geometry2D.is_polygon_clockwise(pts): pts.reverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var h := width * 0.5
	var faces := Geometry2D.triangulate_polygon(pts)
	for i: int in range(0, faces.size(), 3):
		var f0 := pts[faces[i]]
		var f1 := pts[faces[i + 1]]
		var f2 := pts[faces[i + 2]]
		for v: Vector3 in [Vector3(h, f0.y, f0.x), Vector3(h, f1.y, f1.x), Vector3(h, f2.y, f2.x), Vector3(-h, f0.y, f0.x), Vector3(-h, f2.y, f2.x), Vector3(-h, f1.y, f1.x)]:
			st.add_vertex(v)
	for i: int in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		for v: Vector3 in [Vector3(-h, a.y, a.x), Vector3(h, b.y, b.x), Vector3(h, a.y, a.x), Vector3(-h, a.y, a.x), Vector3(-h, b.y, b.x), Vector3(h, b.y, b.x)]:
			st.add_vertex(v)
	st.generate_normals()
	st.index()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	m.material_override = _material(color, metal)
	parent.add_child(m)
	return m

static func _dot(parent: Node3D, at: Vector3, color: Color, radius: float) -> void:
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 8
	s.rings = 4
	m.mesh = s
	m.position = at
	m.material_override = dot_material(color, false)
	m.set_meta(&"sight_dot", color)
	parent.add_child(m)

static func dot_material(color: Color, through: bool) -> StandardMaterial3D:
	var key := "dot|%s|%s" % [color.to_html(), through]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		m.no_depth_test = through
		m.render_priority = 20 * int(through)
		m.disable_fog = true
		_materials[key] = m
	return _materials[key]
static func _material(color: Color, metal: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), metal]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.metallic = metal
		m.roughness = lerpf(0.8, 0.35, float(metal > 0.0))
		_materials[key] = m
	return _materials[key]
static func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow|%s|%.2f" % [color.to_html(), energy]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
		_materials[key] = m
	return _materials[key]
static func _glass() -> StandardMaterial3D:
	if not _materials.has("glass"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.65, 0.9, 1.0, 0.04)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.disable_fog = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials["glass"] = m
	return _materials["glass"]
