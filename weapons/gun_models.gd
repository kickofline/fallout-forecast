class_name GunModels
## Custom low-poly gun models, built from boxes and cylinders in code so they
## read as real firearms (not sci-fi blasters) and carry their own sights.
##
## Units are meters at viewmodel scale (about 60% of real size). Forward is -Z,
## up is +Y. Every model sets two metas:
## - "muzzle": where tracers and flashes start.
## - "sight": the point that sits dead center on screen while aiming
##   (Vector3.INF when the gun has no sight).
## Optional named children the WeaponHolder animates: "Pump" (shotgun forend),
## "Barrel" (flare gun break action).

const GUNMETAL := Color("#2b3038")
const POLYMER := Color("#1c1f25")
const STEEL := Color("#5d6670")
const WOOD := Color("#6e4a2c")
const WOOD_DARK := Color("#4f3420")
const BRASS := Color("#d9b45a")
const SAFETY_ORANGE := Color("#ff7a2e")
const HAZARD_YELLOW := Color("#f2c53d")
const TOXIC_GREEN := Color("#9be04a")
const NEON_PINK := Color("#ff4fa3")
const NEON_TEAL := Color("#4fe6d8")

const Kit := preload("res://weapons/models/model_kit.gd")

static var _materials := {}


static func build(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Gun_" + id
	root.set_meta("sight", Vector3.INF)
	match id:
		"rifle":
			_rifle(root)
		"shotgun":
			_shotgun(root)
		"flare":
			_flare_gun(root)
		"dome":
			_dome_grenade(root)
		"bug_bomb":
			_bug_bomb(root)
		"frag":
			_frag(root)
		"revolver":
			_revolver(root)
		"service_revolver":
			_revolver(root, true)
		"nailgun":
			_nailgun(root)
		"boombox":
			_boombox(root)
		_:
			push_warning("Unknown gun model " + id)
	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Kit.finish(root)
	return root


# ------------------------------------------------------------------ guns
## Compact carbine: stepped upper, flared magwell, octagonal handguard, A-post
## front sight, curved steel magazine and a reflex red dot on the top rail.
static func _rifle(root: Node3D) -> void:
	var anodized := Color("#30363f")
	# Upper and lower receivers, extruded from side profiles (z, y).
	_extrude(root, 0.044, [Vector2(0.08, -0.014), Vector2(0.08, 0.024), Vector2(-0.112, 0.024),
		Vector2(-0.122, 0.016), Vector2(-0.122, -0.014)], GUNMETAL, 0.55)
	_extrude(root, 0.04, [Vector2(0.076, -0.014), Vector2(0.076, -0.044), Vector2(0.05, -0.05),
		Vector2(0.012, -0.05), Vector2(-0.004, -0.064), Vector2(-0.07, -0.064), Vector2(-0.074, -0.014)], anodized, 0.45)
	_box(root, Vector3(0.046, 0.004, 0.2), Vector3(0, -0.0145, -0.021), Color("#16191e"))  # parting line
	# Picatinny rail.
	_box(root, Vector3(0.026, 0.007, 0.31), Vector3(0, 0.0275, -0.07), POLYMER)
	for i in 13:
		_box(root, Vector3(0.032, 0.004, 0.011), Vector3(0, 0.0325, 0.074 - i * 0.0235), STEEL, 0.6)
	# Charging handle, forward assist, ejection port and dust cover.
	_box(root, Vector3(0.05, 0.008, 0.01), Vector3(0, 0.02, 0.084), STEEL, 0.6)
	_box(root, Vector3(0.012, 0.01, 0.026), Vector3(0, 0.02, 0.07), GUNMETAL, 0.55)
	_cylinder(root, 0.0075, 0.022, Vector3(0.025, 0.008, 0.045), STEEL, 0.6, Vector3(90, 0, 0))
	_box(root, Vector3(0.004, 0.018, 0.05), Vector3(0.0225, 0.002, -0.025), Color("#0b0d10"))
	_box(root, Vector3(0.003, 0.016, 0.046), Vector3(0.0245, -0.002, -0.025), STEEL, 0.5)
	_box(root, Vector3(0.008, 0.016, 0.012), Vector3(0.026, 0.009, 0.012), GUNMETAL, 0.55)  # deflector
	_cylinder(root, 0.004, 0.006, Vector3(-0.022, -0.03, 0.045), BRASS, 0.5, Vector3(0, 0, 90))  # selector
	_box(root, Vector3(0.002, 0.004, 0.012), Vector3(-0.0215, -0.03, 0.047), SAFETY_ORANGE)
	# Octagonal handguard with vent slots, end cap and hand stop.
	_cylinder(root, 0.028, 0.17, Vector3(0, -0.001, -0.205), POLYMER, 0.0, Vector3(90, 0, 22.5), 8)
	_cylinder(root, 0.03, 0.012, Vector3(0, -0.001, -0.125), GUNMETAL, 0.55, Vector3(90, 0, 22.5), 8)
	_cylinder(root, 0.024, 0.01, Vector3(0, -0.001, -0.292), GUNMETAL, 0.55, Vector3(90, 0, 22.5), 8)
	for side: float in [-1.0, 1.0]:
		for i in 4:
			_box(root, Vector3(0.004, 0.011, 0.024), Vector3(side * 0.025, 0.004, -0.155 - i * 0.034), Color("#0b0d10"))
	_box(root, Vector3(0.014, 0.012, 0.02), Vector3(0, -0.032, -0.245), POLYMER)
	# Barrel, gas block, A-post front sight, slotted flash hider.
	_cylinder(root, 0.0085, 0.14, Vector3(0, 0.0, -0.36), STEEL, 0.75)
	_box(root, Vector3(0.022, 0.022, 0.02), Vector3(0, 0.002, -0.31), GUNMETAL, 0.6)
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.004, 0.036, 0.008), Vector3(side * 0.008, 0.026, -0.31), GUNMETAL, 0.6, Vector3(0, 0, side * -14))
	_box(root, Vector3(0.003, 0.012, 0.003), Vector3(0, 0.04, -0.31), STEEL, 0.6)
	_cylinder(root, 0.0115, 0.042, Vector3(0, 0.0, -0.433), Color("#1a1d22"), 0.5)
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		_box(root, Vector3(0.004, 0.004, 0.026), Vector3(cos(a) * 0.0105, sin(a) * 0.0105, -0.437), Color("#050607"))
	# Magazine: a curved steel box in two stacked sections with a base plate.
	var mag := Node3D.new()
	mag.name = "Magazine"
	mag.position = Vector3(0, -0.1, -0.035)
	mag.rotation_degrees = Vector3(12, 0, 0)
	root.add_child(mag)
	var mag_steel := Color("#454b52")
	_box(mag, Vector3(0.026, 0.056, 0.044), Vector3(0, 0.02, 0), mag_steel, 0.45)
	_box(mag, Vector3(0.026, 0.05, 0.042), Vector3(0, -0.028, -0.006), mag_steel, 0.45, Vector3(10, 0, 0))
	for side: float in [-1.0, 1.0]:
		_box(mag, Vector3(0.003, 0.08, 0.008), Vector3(side * 0.0135, -0.002, 0.008), mag_steel.darkened(0.25), 0.45, Vector3(5, 0, 0))
	_box(mag, Vector3(0.032, 0.008, 0.05), Vector3(0, -0.055, -0.012), POLYMER, 0.0, Vector3(10, 0, 0))
	_box(mag, Vector3(0.0265, 0.006, 0.02), Vector3(0, 0.038, 0.0), BRASS, 0.6)  # top round
	# Pistol grip with finger grooves, trigger and guard.
	_box(root, Vector3(0.03, 0.074, 0.034), Vector3(0, -0.087, 0.06), POLYMER, 0.0, Vector3(-22, 0, 0))
	for i in 3:
		_box(root, Vector3(0.031, 0.004, 0.006), Vector3(0, -0.07 - i * 0.017, 0.04 - i * 0.007), Color("#0e1013"), 0.0, Vector3(-22, 0, 0))
	_box(root, Vector3(0.034, 0.008, 0.04), Vector3(0, -0.122, 0.074), POLYMER, 0.0, Vector3(-22, 0, 0))
	_box(root, Vector3(0.008, 0.005, 0.052), Vector3(0, -0.07, 0.022), GUNMETAL, 0.6)
	_box(root, Vector3(0.006, 0.018, 0.005), Vector3(0, -0.056, 0.015), STEEL, 0.6, Vector3(-12, 0, 0))
	# Buffer tube, stock with cheek riser, rubber butt pad and a hazard stripe.
	_cylinder(root, 0.013, 0.11, Vector3(0, -0.004, 0.135), GUNMETAL, 0.5)
	_extrude(root, 0.036, [Vector2(0.15, 0.012), Vector2(0.244, 0.016), Vector2(0.244, -0.06),
		Vector2(0.226, -0.062), Vector2(0.176, -0.028), Vector2(0.15, -0.024)], POLYMER, 0.0)
	_box(root, Vector3(0.04, 0.078, 0.012), Vector3(0, -0.022, 0.25), Color("#121418"))
	for i in 3:
		_box(root, Vector3(0.041, 0.003, 0.013), Vector3(0, 0.0 - i * 0.02, 0.25), Color("#24272c"))
	_box(root, Vector3(0.0365, 0.008, 0.03), Vector3(0, -0.005, 0.2), HAZARD_YELLOW)
	_box(root, Vector3(0.006, 0.014, 0.01), Vector3(0, -0.07, 0.235), STEEL, 0.6)  # sling loop
	# Reflex sight: low mount, open wide hood, ultra-clear lens, crisp dot.
	_box(root, Vector3(0.03, 0.008, 0.044), Vector3(0, 0.037, -0.005), GUNMETAL, 0.6)
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.003, 0.036, 0.022), Vector3(side * 0.021, 0.060, -0.008), GUNMETAL, 0.6)
		_box(root, Vector3(0.006, 0.006, 0.026), Vector3(side * 0.018, 0.044, -0.008), GUNMETAL, 0.6, Vector3(0, 0, side * 45))
	_box(root, Vector3(0.045, 0.0035, 0.022), Vector3(0, 0.079, -0.008), GUNMETAL, 0.6)
	_cylinder(root, 0.0055, 0.008, Vector3(0.026, 0.05, 0.002), GUNMETAL, 0.6, Vector3(0, 0, 90))  # brightness knob
	_box(root, Vector3(0.002, 0.004, 0.004), Vector3(0.0305, 0.052, 0.002), Color(1, 0.2, 0.15)).material_override = _glow(Color(1, 0.2, 0.15), 1.6)
	var glass := MeshInstance3D.new()
	var lens := QuadMesh.new()
	lens.size = Vector2(0.039, 0.036)
	glass.mesh = lens
	glass.position = Vector3(0, 0.060, -0.015)
	glass.material_override = _glass()
	root.add_child(glass)
	var dot_at := Vector3(0, 0.060, -0.016)
	_dot(root, dot_at, Color(1.0, 0.14, 0.12), 0.0013)
	root.set_meta("sight", dot_at)
	root.set_meta("muzzle", Vector3(0, 0.0, -0.455))


## Pump shotgun: blued receiver, walnut forend and stock, vent rib, brass
## bead, side-saddle shells and a rubber recoil pad.
static func _shotgun(root: Node3D) -> void:
	var blued := Color("#262b33")
	_extrude(root, 0.046, [Vector2(0.08, -0.03), Vector2(0.08, 0.02), Vector2(0.06, 0.031),
		Vector2(-0.08, 0.031), Vector2(-0.08, -0.03)], blued, 0.55)
	_box(root, Vector3(0.006, 0.022, 0.06), Vector3(0.0235, 0.006, -0.01), Color("#0b0d10"))  # ejection port
	_box(root, Vector3(0.028, 0.006, 0.07), Vector3(0, -0.032, -0.01), Color("#0b0d10"))  # loading port
	_box(root, Vector3(0.002, 0.03, 0.11), Vector3(-0.0235, -0.002, 0.0), STEEL, 0.6)  # engraved panel
	_box(root, Vector3(0.0025, 0.003, 0.09), Vector3(-0.0238, 0.008, 0.0), BRASS, 0.5)
	# Barrel, magazine tube, band and cap; ventilated rib.
	_cylinder(root, 0.011, 0.38, Vector3(0, 0.014, -0.27), STEEL, 0.75, Vector3(90, 0, 0), 12)
	_cylinder(root, 0.0045, 0.004, Vector3(0, 0.014, -0.4605), Color("#050607"), 0.0, Vector3(90, 0, 0), 10)
	_cylinder(root, 0.0095, 0.3, Vector3(0, -0.017, -0.23), blued, 0.6)
	_cylinder(root, 0.012, 0.016, Vector3(0, -0.017, -0.386), STEEL, 0.75)
	_box(root, Vector3(0.026, 0.04, 0.012), Vector3(0, -0.002, -0.355), blued, 0.6)
	_box(root, Vector3(0.012, 0.004, 0.37), Vector3(0, 0.03, -0.265), blued, 0.6)
	for i in 14:
		_box(root, Vector3(0.004, 0.005, 0.006), Vector3(0, 0.0265, -0.1 - i * 0.025), blued, 0.6)
	var pump := Node3D.new()
	pump.name = "Pump"
	root.add_child(pump)
	_box(pump, Vector3(0.05, 0.04, 0.115), Vector3(0, -0.017, -0.2), WOOD)
	_box(pump, Vector3(0.042, 0.012, 0.115), Vector3(0, -0.04, -0.2), WOOD_DARK)
	for i in 6:
		_box(pump, Vector3(0.052, 0.005, 0.006), Vector3(0, -0.014, -0.155 - i * 0.018), WOOD_DARK)
	for z: float in [-0.14, -0.26]:
		_box(pump, Vector3(0.046, 0.034, 0.008), Vector3(0, -0.017, z), blued, 0.6)
	# Walnut stock: wrist and butt from one profile, checkering, recoil pad.
	_extrude(root, 0.04, [Vector2(0.078, 0.014), Vector2(0.11, 0.008), Vector2(0.27, -0.018),
		Vector2(0.276, -0.104), Vector2(0.24, -0.1), Vector2(0.12, -0.048), Vector2(0.078, -0.032)], WOOD, 0.0)
	for i in 4:
		_box(root, Vector3(0.041, 0.003, 0.03), Vector3(0, -0.004 - i * 0.008, 0.115 + i * 0.002), WOOD_DARK, 0.0, Vector3(-14, 0, 0))
	_box(root, Vector3(0.044, 0.092, 0.016), Vector3(0, -0.06, 0.284), Color("#16120e"), 0.0, Vector3(-6, 0, 0))
	_box(root, Vector3(0.045, 0.093, 0.003), Vector3(0, -0.06, 0.2745), Color("#e2dccb"), 0.0, Vector3(-6, 0, 0))
	_box(root, Vector3(0.008, 0.006, 0.05), Vector3(0, -0.04, 0.03), GUNMETAL, 0.6)
	_box(root, Vector3(0.006, 0.016, 0.005), Vector3(0, -0.032, 0.026), STEEL, 0.6, Vector3(-12, 0, 0))
	# Side saddle: four red shells with brass heads.
	_box(root, Vector3(0.006, 0.03, 0.06), Vector3(-0.026, -0.004, 0.0), blued, 0.5)
	for i in 4:
		_cylinder(root, 0.0052, 0.026, Vector3(-0.032, -0.003, -0.024 + i * 0.016), Color("#a32c25"), 0.0, Vector3.ZERO)
		_cylinder(root, 0.0056, 0.007, Vector3(-0.032, -0.019, -0.024 + i * 0.016), BRASS, 0.6, Vector3.ZERO)
	# Rear notch: two short posts on the receiver; front brass bead.
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.006, 0.01, 0.008), Vector3(side * 0.007, 0.036, 0.06), GUNMETAL, 0.6)
	var bead_at := Vector3(0, 0.034, -0.445)
	_dot(root, bead_at, Color(1.0, 0.86, 0.45), 0.0032)
	root.set_meta("sight", bead_at)
	root.set_meta("muzzle", Vector3(0, 0.014, -0.465))


## Break-action flare pistol: chunky orange frame, wide bore.
static func _flare_gun(root: Node3D) -> void:
	var barrel := Node3D.new()
	barrel.name = "Barrel"
	barrel.position = Vector3(0, 0.0, -0.02)  # hinge
	root.add_child(barrel)
	_cylinder(barrel, 0.02, 0.17, Vector3(0, 0.022, -0.085), SAFETY_ORANGE, 0.0)
	_cylinder(barrel, 0.014, 0.172, Vector3(0, 0.022, -0.085), Color("#140c08"))  # bore
	_cylinder(barrel, 0.023, 0.02, Vector3(0, 0.022, -0.16), Color("#d9581c"))
	_box(root, Vector3(0.034, 0.05, 0.075), Vector3(0, 0.012, 0.025), SAFETY_ORANGE)
	_box(root, Vector3(0.032, 0.085, 0.04), Vector3(0, -0.05, 0.055), Color("#2a1d18"), 0.0, Vector3(-16, 0, 0))
	for i in 4:
		_box(root, Vector3(0.034, 0.005, 0.03), Vector3(0, -0.03 - i * 0.016, 0.05 + i * 0.004), Color("#3d2a22"))
	_box(root, Vector3(0.008, 0.02, 0.012), Vector3(0, 0.045, 0.06), STEEL, 0.7)  # hammer
	_box(root, Vector3(0.008, 0.006, 0.04), Vector3(0, -0.02, 0.0), STEEL, 0.6)  # trigger guard
	root.set_meta("muzzle", Vector3(0, 0.022, -0.18))


## Shield Dome: a weather-service emitter canister. Ribbed white shell,
## glowing projector ring and lens, charge LEDs and a red arming switch.
static func _dome_grenade(root: Node3D) -> void:
	var shell := Color("#d8dee4")
	_cylinder(root, 0.034, 0.06, Vector3(0, -0.008, 0), shell, 0.0, Vector3.ZERO, 14)
	_cylinder(root, 0.0355, 0.008, Vector3(0, -0.036, 0), Color("#2b3038"), 0.5, Vector3.ZERO, 14)
	for i in 6:
		var a := TAU * i / 6.0
		_box(root, Vector3(0.006, 0.05, 0.006), Vector3(cos(a) * 0.034, -0.01, sin(a) * 0.034), Color("#aeb6be"), 0.0, Vector3(0, -rad_to_deg(a), 0))
	_box(root, Vector3(0.05, 0.014, 0.004), Vector3(0, -0.012, -0.0345), HAZARD_YELLOW)
	_box(root, Vector3(0.05, 0.004, 0.0045), Vector3(0, -0.012, -0.0348), POLYMER)
	var ring := _cylinder(root, 0.037, 0.012, Vector3(0, 0.026, 0), NEON_TEAL, 0.0, Vector3.ZERO, 14)
	ring.material_override = _glow(NEON_TEAL, 2.4)
	_cylinder(root, 0.03, 0.014, Vector3(0, 0.039, 0), Color("#2b3038"), 0.6, Vector3.ZERO, 14)
	for i in 8:
		var a := TAU * i / 8.0
		_box(root, Vector3(0.004, 0.012, 0.008), Vector3(cos(a) * 0.029, 0.039, sin(a) * 0.029), STEEL, 0.6, Vector3(0, -rad_to_deg(a), 0))
	var lens := _cylinder(root, 0.017, 0.01, Vector3(0, 0.05, 0), NEON_TEAL, 0.0, Vector3.ZERO, 12)
	lens.material_override = _glow(NEON_TEAL, 3.0)
	_cylinder(root, 0.008, 0.004, Vector3(0, 0.056, 0), Color("#e8fffb"), 0.0, Vector3.ZERO).material_override = _glow(Color("#e8fffb"), 3.0)
	for i in 3:
		var angle := TAU * i / 3.0
		_box(root, Vector3(0.012, 0.03, 0.012), Vector3(cos(angle) * 0.03, -0.045, sin(angle) * 0.03), Color("#2b3038"), 0.6)  # feet
		_box(root, Vector3(0.014, 0.004, 0.016), Vector3(cos(angle) * 0.033, -0.06, sin(angle) * 0.033), POLYMER)
	for i in 3:
		var led := _box(root, Vector3(0.004, 0.004, 0.003), Vector3(-0.01 + i * 0.01, 0.006, -0.0345), TOXIC_GREEN)
		led.material_override = _glow(TOXIC_GREEN, 1.8)
	_box(root, Vector3(0.01, 0.022, 0.03), Vector3(0.036, 0.008, 0), Color("#e23b2e"))  # arming switch
	_box(root, Vector3(0.006, 0.008, 0.012), Vector3(0.042, 0.016, 0), STEEL, 0.6)
	root.set_meta("muzzle", Vector3(0, 0.06, 0))


## Frag grenade: olive pineapple body, yellow fill band, steel fuse head,
## curved spoon and a pull ring.
static func _frag(root: Node3D) -> void:
	var olive := Color("#4b5a32")
	var body := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.032
	sphere.height = 0.075
	sphere.radial_segments = 12
	sphere.rings = 7
	body.mesh = sphere
	body.material_override = _material(olive, 0.15)
	root.add_child(body)
	# Pineapple segmentation: raised lugs in rows around the body.
	for row in 4:
		var y := -0.024 + row * 0.016
		var r := sqrt(maxf(0.0, 1.0 - pow(y / 0.0375, 2.0))) * 0.032
		for i in 8:
			var a := TAU * (i + 0.5 * (row % 2)) / 8.0
			_box(root, Vector3(0.011, 0.011, 0.006), Vector3(cos(a) * r, y, sin(a) * r), olive.lightened(0.08), 0.1, Vector3(0, -rad_to_deg(a) + 90, 0))
	_cylinder(root, 0.0265, 0.006, Vector3(0, 0.026, 0), HAZARD_YELLOW, 0.0, Vector3.ZERO, 12)
	_cylinder(root, 0.013, 0.022, Vector3(0, 0.045, 0), STEEL, 0.7, Vector3.ZERO, 10)  # fuse head
	_cylinder(root, 0.0155, 0.006, Vector3(0, 0.038, 0), STEEL, 0.7, Vector3.ZERO, 10)
	_box(root, Vector3(0.012, 0.012, 0.03), Vector3(0, 0.054, -0.012), STEEL, 0.7)
	_box(root, Vector3(0.012, 0.062, 0.005), Vector3(0, 0.02, -0.036), STEEL, 0.7, Vector3(-8, 0, 0))  # spoon
	_box(root, Vector3(0.012, 0.012, 0.005), Vector3(0, -0.013, -0.03), STEEL, 0.7, Vector3(40, 0, 0))
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.rings = 16
	torus.ring_segments = 6
	torus.inner_radius = 0.0085
	torus.outer_radius = 0.0115
	ring.mesh = torus
	ring.position = Vector3(0.018, 0.05, 0)
	ring.rotation_degrees = Vector3(0, 0, 90)
	ring.material_override = _material(STEEL, 0.7)
	root.add_child(ring)
	_box(root, Vector3(0.008, 0.0025, 0.0025), Vector3(0.01, 0.05, 0), STEEL, 0.7)  # pin
	root.set_meta("muzzle", Vector3(0, 0.06, 0))


## Bug Bomb: a pressurized insecticide canister with a pull ring.
static func _bug_bomb(root: Node3D) -> void:
	_cylinder(root, 0.032, 0.09, Vector3(0, 0, 0), HAZARD_YELLOW, 0.2, Vector3.ZERO)
	_cylinder(root, 0.0325, 0.018, Vector3(0, 0.015, 0), Color("#1d1f22"), 0.0, Vector3.ZERO)  # stripe
	_cylinder(root, 0.024, 0.02, Vector3(0, 0.055, 0), STEEL, 0.7, Vector3.ZERO)
	_cylinder(root, 0.008, 0.02, Vector3(0, 0.072, 0), Color("#e23b2e"), 0.0, Vector3.ZERO)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.rings = 24
	torus.ring_segments = 6
	torus.inner_radius = 0.009
	torus.outer_radius = 0.013
	ring.mesh = torus
	ring.position = Vector3(0.018, 0.075, 0)
	ring.rotation_degrees = Vector3(0, 0, 90)
	ring.material_override = _material(STEEL, 0.7)
	root.add_child(ring)
	_dot(root, Vector3(0, 0.02, -0.033), TOXIC_GREEN, 0.006)  # skull-ish hazard light
	root.set_meta("muzzle", Vector3(0, 0.08, 0))


## Revolvers. Service: blued steel and walnut, lanyard ring. Lucky Penny
## (cursed): polished brass frame, copper cylinder with faintly glowing
## chambers and a lit penny set into the grip.
static func _revolver(root: Node3D, service := false) -> void:
	var frame := Color("#4f5862") if service else BRASS
	var drum := Color("#596875") if service else Color("#b4643c")
	var metal := 0.65 if service else 0.8
	var grip_wood := Color("#4a3020") if service else Color("#2a1a14")
	# Barrel with a full-length top rib and an ejector-rod shroud underneath.
	_cylinder(root, 0.0105, 0.1, Vector3(0, 0.02, -0.085), frame, metal, Vector3(90, 0, 0), 12)
	_box(root, Vector3(0.011, 0.008, 0.1), Vector3(0, 0.031, -0.085), frame, metal)
	for i in 4:
		_box(root, Vector3(0.0115, 0.003, 0.012), Vector3(0, 0.035, -0.05 - i * 0.022), frame.darkened(0.3), metal)
	_box(root, Vector3(0.012, 0.012, 0.075), Vector3(0, 0.005, -0.075), frame, metal)
	_cylinder(root, 0.0045, 0.004, Vector3(0, 0.02, -0.1355), Color("#050607"), 0.0, Vector3(90, 0, 0))
	_box(root, Vector3(0.003, 0.01, 0.012), Vector3(0, 0.039, -0.128), frame.darkened(0.2), metal)  # front blade
	# Frame: window around the cylinder, top strap, rear notch, hammer.
	_box(root, Vector3(0.012, 0.01, 0.07), Vector3(0, 0.033, -0.01), frame, metal)
	_box(root, Vector3(0.026, 0.044, 0.016), Vector3(0, 0.008, -0.038), frame, metal)
	_box(root, Vector3(0.028, 0.048, 0.05), Vector3(0, 0.0, 0.035), frame, metal)
	_box(root, Vector3(0.026, 0.012, 0.055), Vector3(0, -0.022, -0.005), frame, metal)
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.003, 0.006, 0.008), Vector3(side * 0.004, 0.04, 0.03), frame.darkened(0.25), metal)
	_box(root, Vector3(0.008, 0.024, 0.014), Vector3(0, 0.034, 0.06), STEEL, 0.7, Vector3(-28, 0, 0))
	_box(root, Vector3(0.01, 0.005, 0.014), Vector3(0, 0.046, 0.068), STEEL, 0.7, Vector3(-10, 0, 0))
	_cylinder(root, 0.004, 0.03, Vector3(0, 0.012, 0.0), STEEL, 0.7, Vector3(0, 0, 90))  # cylinder pin
	# Cylinder: fluted drum with chamber mouths, swung out on reloads.
	var cylinder := Node3D.new()
	cylinder.name = "Cylinder"
	cylinder.position = Vector3(0, 0.012, -0.01)
	cylinder.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(cylinder)
	_cylinder(cylinder, 0.024, 0.045, Vector3.ZERO, drum, 0.8, Vector3.ZERO, 12)
	_cylinder(cylinder, 0.021, 0.006, Vector3(0, -0.0245, 0), drum.darkened(0.2), 0.8, Vector3.ZERO, 12)
	for i in 6:
		var a := TAU * i / 6.0 + TAU / 12.0
		_box(cylinder, Vector3(0.006, 0.03, 0.004), Vector3(cos(a) * 0.0235, 0.0, sin(a) * 0.0235), drum.darkened(0.35), 0.8, Vector3(0, -rad_to_deg(a) + 90, 0))
		var b := TAU * i / 6.0
		var mouth := _cylinder(cylinder, 0.0048, 0.004, Vector3(cos(b) * 0.0135, -0.0215, sin(b) * 0.0135), Color("#0b0705"), 0.0, Vector3.ZERO, 8)
		if not service:
			mouth.material_override = _glow(Color("#ff7a2e"), 0.9)
	# Grip: wood panels with checkering, a butt cap and either a lanyard ring
	# or the lucky penny.
	_box(root, Vector3(0.024, 0.07, 0.032), Vector3(0, -0.05, 0.062), frame, metal, Vector3(-18, 0, 0))
	_box(root, Vector3(0.031, 0.072, 0.03), Vector3(0, -0.051, 0.064), grip_wood, 0.0, Vector3(-18, 0, 0))
	for i in 5:
		_box(root, Vector3(0.032, 0.002, 0.024), Vector3(0, -0.032 - i * 0.01, 0.059 + i * 0.0032), grip_wood.darkened(0.35), 0.0, Vector3(-18, 0, 0))
	_box(root, Vector3(0.026, 0.008, 0.034), Vector3(0, -0.087, 0.075), frame, metal, Vector3(-18, 0, 0))
	_box(root, Vector3(0.006, 0.02, 0.028), Vector3(0, -0.03, 0.02), frame, metal)  # trigger guard
	_box(root, Vector3(0.005, 0.014, 0.004), Vector3(0, -0.028, 0.012), STEEL, 0.7, Vector3(-15, 0, 0))
	if service:
		var lanyard := MeshInstance3D.new()
		var loop := TorusMesh.new()
		loop.inner_radius = 0.004
		loop.outer_radius = 0.0065
		loop.rings = 10
		loop.ring_segments = 4
		lanyard.mesh = loop
		lanyard.position = Vector3(0, -0.095, 0.085)
		lanyard.rotation_degrees = Vector3(0, 0, 90)
		lanyard.material_override = _material(STEEL, 0.7)
		root.add_child(lanyard)
	else:
		for side: float in [-1.0, 1.0]:
			var penny := _cylinder(root, 0.008, 0.003, Vector3(side * 0.0165, -0.048, 0.062), Color("#d9863f"), 0.0, Vector3(0, 0, 90), 12)
			penny.material_override = _glow(Color("#ffb15a"), 1.3)
			_cylinder(root, 0.0095, 0.002, Vector3(side * 0.016, -0.048, 0.062), BRASS, 0.8, Vector3(0, 0, 90), 12)
	_dot(root, Vector3(0, 0.044, -0.12), Color(1.0, 0.86, 0.45), 0.0025)
	root.set_meta("sight", Vector3(0, 0.044, -0.12))
	root.set_meta("muzzle", Vector3(0, 0.02, -0.14))


## Leaky Nailgun (cursed): a hazard-yellow framing nailer with a cracked
## toxic canister, a glowing fill gauge and green drips under the nose.
static func _nailgun(root: Node3D) -> void:
	var body := HAZARD_YELLOW.darkened(0.05)
	var housing := Color("#22262b")
	_extrude(root, 0.05, [Vector2(0.06, -0.025), Vector2(0.06, 0.03), Vector2(0.02, 0.046),
		Vector2(-0.11, 0.046), Vector2(-0.14, 0.03), Vector2(-0.14, -0.022), Vector2(-0.02, -0.026)], body, 0.0)
	_box(root, Vector3(0.052, 0.006, 0.2), Vector3(0, -0.005, -0.04), housing)
	for i in 5:
		_box(root, Vector3(0.0525, 0.004, 0.012), Vector3(0, 0.032, -0.09 + i * 0.022), housing)  # motor vents
	_box(root, Vector3(0.0505, 0.018, 0.05), Vector3(0, 0.02, 0.02), Color("#ece4c8"))  # label
	_box(root, Vector3(0.051, 0.006, 0.05), Vector3(0, 0.02, 0.02), Color("#b8322a"))
	# Nose: housing, contact tip with a spring and the steel driver channel.
	_box(root, Vector3(0.032, 0.05, 0.05), Vector3(0, -0.005, -0.165), housing)
	_box(root, Vector3(0.014, 0.014, 0.05), Vector3(0, -0.012, -0.212), STEEL, 0.7)
	_box(root, Vector3(0.02, 0.006, 0.012), Vector3(0, -0.012, -0.24), STEEL, 0.7)
	for i in 3:
		_cylinder(root, 0.009, 0.002, Vector3(0, -0.012, -0.2 - i * 0.008), STEEL, 0.6)
	# Handle with rubber overmold, trigger.
	_box(root, Vector3(0.034, 0.09, 0.04), Vector3(0, -0.065, 0.05), housing, 0.0, Vector3(-14, 0, 0))
	_box(root, Vector3(0.036, 0.06, 0.012), Vector3(0, -0.07, 0.068), Color("#141619"), 0.0, Vector3(-14, 0, 0))
	_box(root, Vector3(0.008, 0.022, 0.012), Vector3(0, -0.03, 0.022), body, 0.0, Vector3(-10, 0, 0))
	_box(root, Vector3(0.03, 0.01, 0.04), Vector3(0, -0.11, 0.06), housing, 0.0, Vector3(-14, 0, 0))
	# Stick magazine of collated nails.
	var mag := Node3D.new()
	mag.name = "Magazine"
	mag.position = Vector3(0, -0.06, -0.12)
	root.add_child(mag)
	_box(mag, Vector3(0.02, 0.1, 0.03), Vector3.ZERO, STEEL, 0.6)
	_box(mag, Vector3(0.022, 0.08, 0.004), Vector3(0, 0.0, 0.0155), housing)
	for i in 6:
		_box(mag, Vector3(0.0205, 0.003, 0.026), Vector3(0, -0.04 + i * 0.014, -0.001), Color("#8c939a"), 0.6)
	_box(mag, Vector3(0.024, 0.012, 0.034), Vector3(0, -0.053, 0), body)
	# Toxic canister: bracket, cracked glass tank, glowing fill and gauge.
	_box(root, Vector3(0.012, 0.024, 0.07), Vector3(0.028, 0.03, 0.02), housing)
	var tank := _cylinder(root, 0.0195, 0.08, Vector3(0.042, 0.032, 0.02), TOXIC_GREEN, 0.0, Vector3(90, 0, 0), 12)
	tank.material_override = _glow(TOXIC_GREEN, 0.9)
	for z: float in [-0.022, 0.062]:
		_cylinder(root, 0.022, 0.008, Vector3(0.042, 0.032, z), STEEL, 0.6, Vector3(90, 0, 0), 12)
	for z: float in [0.0, 0.04]:
		_cylinder(root, 0.0205, 0.004, Vector3(0.042, 0.032, z), housing, 0.0, Vector3(90, 0, 0), 12)
	_box(root, Vector3(0.003, 0.012, 0.0025), Vector3(0.0625, 0.04, 0.012), Color("#e8ffd0"), 0.0, Vector3(0, 0, 30)).material_override = _glow(Color("#e8ffd0"), 2.2)  # crack
	_box(root, Vector3(0.004, 0.03, 0.006), Vector3(0.0255, 0.036, 0.045), Color("#0b0d10"))
	for i in 4:
		var cell := _box(root, Vector3(0.003, 0.005, 0.004), Vector3(0.0225, 0.025 + i * 0.007, 0.045), TOXIC_GREEN)
		cell.material_override = _glow(TOXIC_GREEN if i < 3 else Color("#ff4b3a"), 1.8)
	_cylinder(root, 0.0035, 0.04, Vector3(0.032, 0.0, -0.03), Color("#2f6e2a"), 0.0, Vector3(60, 0, 0))  # feed hose
	for i in 2:
		var drip := _box(root, Vector3(0.004, 0.007 + i * 0.004, 0.004), Vector3(0.006 - i * 0.012, -0.038 - i * 0.004, -0.185 + i * 0.03), TOXIC_GREEN)
		drip.material_override = _glow(TOXIC_GREEN, 1.4)
	root.set_meta("muzzle", Vector3(0, -0.01, -0.25))


## Boombox Launcher (cursed): a twin-speaker 80s boombox with a launch tube
## bolted on top, a cassette window and an EQ meter that counts rockets.
static func _boombox(root: Node3D) -> void:
	var case_color := Color("#2b2d36")
	var trim := Color("#9aa0a8")
	_box(root, Vector3(0.18, 0.1, 0.05), Vector3(0, 0, 0.02), case_color)
	_box(root, Vector3(0.182, 0.012, 0.052), Vector3(0, 0.046, 0.02), trim, 0.6)
	_box(root, Vector3(0.182, 0.006, 0.052), Vector3(0, -0.047, 0.02), trim, 0.6)
	for side: float in [-1.0, 1.0]:
		var x := side * 0.055
		_cylinder(root, 0.033, 0.004, Vector3(x, -0.004, -0.006), trim, 0.6, Vector3(90, 0, 0), 14)
		_cylinder(root, 0.03, 0.006, Vector3(x, -0.004, -0.008), Color("#111215"), 0.0, Vector3(90, 0, 0), 14)
		for ring in 3:
			_cylinder(root, 0.026 - ring * 0.007, 0.002, Vector3(x, -0.004, -0.0115 - ring * 0.0004), Color("#1d1f24"), 0.0, Vector3(90, 0, 0), 12)
		_cylinder(root, 0.009, 0.008, Vector3(x, -0.004, -0.013), STEEL, 0.6, Vector3(90, 0, 0), 10)
	# Cassette deck with window and reels, EQ meter, buttons.
	_box(root, Vector3(0.05, 0.034, 0.004), Vector3(0, -0.01, -0.006), Color("#15171c"))
	_box(root, Vector3(0.04, 0.016, 0.003), Vector3(0, -0.012, -0.0085), Color("#3a2d2a"))
	for side: float in [-1.0, 1.0]:
		_cylinder(root, 0.004, 0.003, Vector3(side * 0.01, -0.012, -0.0095), Color("#ece4c8"), 0.0, Vector3(90, 0, 0), 8)
	_box(root, Vector3(0.05, 0.012, 0.004), Vector3(0, 0.02, -0.006), Color("#0d1012"))
	for i in 7:
		var level := 0.004 + 0.007 * absf(sin(i * 1.7))
		var bar := _box(root, Vector3(0.004, level, 0.003), Vector3(-0.018 + i * 0.006, 0.0155 + level * 0.5, -0.008), NEON_TEAL)
		bar.material_override = _glow(NEON_PINK if i > 4 else NEON_TEAL, 1.8)
	for i in 5:
		_box(root, Vector3(0.01, 0.006, 0.01), Vector3(-0.034 + i * 0.017, 0.054, 0.032), trim if i != 2 else Color("#e23b2e"), 0.4)
	_box(root, Vector3(0.14, 0.012, 0.012), Vector3(0, 0.065, 0.02), STEEL, 0.7)  # handle
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.01, 0.02, 0.014), Vector3(side * 0.07, 0.056, 0.02), STEEL, 0.7)
	# Launch tube with clamps, pink warning bands and a rear flare.
	_cylinder(root, 0.026, 0.24, Vector3(0, 0.085, -0.08), Color("#3b3f4a"), 0.4, Vector3(90, 0, 0), 12)
	_cylinder(root, 0.03, 0.03, Vector3(0, 0.085, 0.045), Color("#2b2d36"), 0.4, Vector3(90, 0, 0), 12)
	_cylinder(root, 0.02, 0.004, Vector3(0, 0.085, -0.2005), Color("#050607"), 0.0, Vector3(90, 0, 0), 12)
	for z: float in [-0.02, -0.12]:
		_cylinder(root, 0.028, 0.012, Vector3(0, 0.085, z), STEEL, 0.6, Vector3(90, 0, 0), 12)
	var stripe := _cylinder(root, 0.027, 0.02, Vector3(0, 0.085, -0.185), NEON_PINK, 0.0, Vector3(90, 0, 0), 12)
	stripe.material_override = _glow(NEON_PINK, 1.4)
	_cylinder(root, 0.0272, 0.006, Vector3(0, 0.085, -0.16), NEON_PINK, 0.0, Vector3(90, 0, 0), 12).material_override = _glow(NEON_PINK, 1.0)
	_box(root, Vector3(0.004, 0.012, 0.008), Vector3(0, 0.115, -0.17), GUNMETAL, 0.6)  # front sight
	_box(root, Vector3(0.016, 0.01, 0.008), Vector3(0, 0.114, 0.02), GUNMETAL, 0.6)
	# Pistol grip under the deck.
	_box(root, Vector3(0.028, 0.05, 0.03), Vector3(0.03, -0.068, 0.03), POLYMER, 0.0, Vector3(-14, 0, 0))
	root.set_meta("muzzle", Vector3(0, 0.085, -0.2))


## What a thrown or launched round looks like in flight.
static func projectile(id: String) -> Node3D:
	if id == "bug_bomb" or id == "dome" or id == "frag":
		var canister := build(id)
		canister.scale = Vector3.ONE * 1.6
		return canister
	var root := Node3D.new()
	match id:
		"flare":
			var shell := _cylinder(root, 0.02, 0.07, Vector3.ZERO, SAFETY_ORANGE, 0.0)
			shell.material_override = _glow(Color(1.0, 0.3, 0.2), 3.0)
		"boombox":
			_cylinder(root, 0.03, 0.16, Vector3.ZERO, Color("#3b3f4a"), 0.4)
			var tip := _cylinder(root, 0.031, 0.03, Vector3(0, 0, -0.08), NEON_PINK, 0.0)
			tip.material_override = _glow(NEON_PINK, 2.0)
		_:
			_cylinder(root, 0.01, 0.04, Vector3.ZERO, BRASS, 0.8)
	return root


# ------------------------------------------------------------------ parts
static func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color, metal := 0.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = at
	mesh.rotation_degrees = rot
	mesh.material_override = _material(color, metal)
	parent.add_child(mesh)
	return mesh


## Cylinders lie along -Z by default (barrels); pass rot = Vector3.ZERO to
## stand one upright.
static func _cylinder(parent: Node3D, radius: float, length: float, at: Vector3, color: Color, metal := 0.0, rot := Vector3(90, 0, 0), sides := 10) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = length
	cylinder.radial_segments = sides
	cylinder.rings = 1
	mesh.mesh = cylinder
	mesh.position = at
	mesh.rotation_degrees = rot
	mesh.material_override = _material(color, metal)
	parent.add_child(mesh)
	return mesh


## A slab extruded along X from a side outline of (Z, Y) points.
static func _extrude(parent: Node3D, width: float, outline: Array, color: Color, metal := 0.0) -> MeshInstance3D:
	var points := PackedVector2Array(outline)
	if Geometry2D.is_polygon_clockwise(points):
		points.reverse()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var half := width * 0.5
	var faces := Geometry2D.triangulate_polygon(points)
	for i in range(0, faces.size(), 3):
		for k: int in [faces[i], faces[i + 1], faces[i + 2]]:
			st.add_vertex(Vector3(half, points[k].y, points[k].x))
		for k: int in [faces[i], faces[i + 2], faces[i + 1]]:
			st.add_vertex(Vector3(-half, points[k].y, points[k].x))
	for i in points.size():
		var j := (i + 1) % points.size()
		var a := points[i]
		var b := points[j]
		for v: Vector3 in [Vector3(-half, a.y, a.x), Vector3(half, b.y, b.x), Vector3(half, a.y, a.x),
				Vector3(-half, a.y, a.x), Vector3(-half, b.y, b.x), Vector3(half, b.y, b.x)]:
			st.add_vertex(v)
	st.generate_normals()
	st.index()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = _material(color, metal)
	parent.add_child(mesh)
	return mesh


## A small glowing sphere drawn over everything: the red dot or a bead.
static func _dot(parent: Node3D, at: Vector3, color: Color, radius: float) -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	mesh.mesh = sphere
	mesh.position = at
	mesh.material_override = dot_material(color, false)
	mesh.set_meta(&"sight_dot", color)
	parent.add_child(mesh)


## Sight dots draw over everything only on the first-person model (ItemPose
## swaps them); dropped and third-person guns keep normal depth.
static func dot_material(color: Color, through: bool) -> StandardMaterial3D:
	var key := "dot|%s|%s" % [color.to_html(), through]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		material.no_depth_test = through
		material.render_priority = 20 if through else 0
		material.disable_fog = true
		_materials[key] = material
	return _materials[key]


static func _material(color: Color, metal: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), metal]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.metallic = metal
		material.roughness = 0.35 if metal > 0.0 else 0.8
		_materials[key] = material
	return _materials[key]


static func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow|%s|%.2f" % [color.to_html(), energy]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = energy
		_materials[key] = material
	return _materials[key]


static func _glass() -> StandardMaterial3D:
	if not _materials.has("glass"):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.65, 0.9, 1.0, 0.04)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.disable_fog = true
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials["glass"] = material
	return _materials["glass"]
