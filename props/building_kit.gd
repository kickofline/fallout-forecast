class_name BuildingKit
extends RefCounted
## Geometry is authored in metres from the centre of the collision box's floor.
## +Z is the entrance. Each material is one indexed surface of the final mesh.

const CREAM := "f5dfaf"
const INK := "283849"
const CHROME := "afc6c9"
const NIGHT := "294758"
const BLUE_GLASS := "507f89"
const LAMP := "ffcf86"
const RED := "c84448"
const MINT := "9adaca"
const BRICK := "d39278"
const TEXTURES := {
	"brick": preload("res://props/brick.png"),
	"stucco": preload("res://props/stucco.png"),
	"tile": preload("res://props/tile.png"),
	"shingles_teal": preload("res://assets/textures/shingles_teal.png"),
	"siding": preload("res://assets/textures/siding.png"),
	"sidewalk": preload("res://assets/textures/sidewalk.png"),
	"wood": preload("res://assets/textures/wood.png"),
}

var size: Vector3
var front: float
var frame := Transform3D.IDENTITY
var surfaces := {}
static var materials := {}


func _init(dimensions: Vector3) -> void:
	size = dimensions
	front = size.z * 0.5


## Keys combine paint, optional world-triplanar texture, and optional emission
## (e.g. "ffcf86/lit" or "66dfda/lit/1.6").
func surface(key: String) -> SurfaceTool:
	if not surfaces.has(key):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		if not materials.has(key):
			var fields := key.split("/")
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(fields[0])
			mat.roughness = 0.85
			if fields.size() > 1 and fields[1] == "lit":
				mat.emission_enabled = true
				mat.emission = mat.albedo_color
				mat.emission_energy_multiplier = float(fields[2]) if fields.size() > 2 else 0.48
			elif fields.size() > 1 and fields[1] == "metal":
				mat.metallic = 0.55
				mat.roughness = 0.42
			elif fields.size() > 1:
				mat.albedo_texture = TEXTURES[fields[1]]
				mat.uv1_triplanar = true
				mat.uv1_world_triplanar = true
				mat.uv1_scale = Vector3.ONE * 0.52
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			materials[key] = mat
		tool.set_material(materials[key])
		surfaces[key] = tool
	return surfaces[key]


func finish() -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for tool: SurfaceTool in surfaces.values():
		tool.index()
		tool.commit(mesh)
	var model := MeshInstance3D.new()
	model.name = "Architecture"
	model.mesh = mesh
	return model


## Godot's front faces wind clockwise. The supplied outward direction also
## disambiguates the winding of sloped roofs and turned facade sections.
func face(key: String, points: PackedVector3Array, outward: Vector3) -> void:
	var normal := (points[2] - points[0]).cross(points[1] - points[0]).normalized()
	if normal.dot(outward) < 0:
		points.reverse()
		normal = -normal
	var tool := surface(key)
	for i in range(1, points.size() - 1):
		for p: Vector3 in [points[0], points[i], points[i + 1]]:
			tool.set_normal(frame.basis * normal)
			tool.set_uv(Vector2(p.x + p.z, p.y))
			tool.add_vertex(frame * p)


func box(key: String, x: float, y: float, z: float, w: float, h: float, d: float) -> void:
	var lo := Vector3(x - w * 0.5, y - h * 0.5, z - d * 0.5)
	var hi := Vector3(x + w * 0.5, y + h * 0.5, z + d * 0.5)
	var a := Vector3(lo.x, lo.y, hi.z)
	var b := Vector3(hi.x, lo.y, hi.z)
	var c := Vector3(hi.x, hi.y, lo.z)
	var e := Vector3(lo.x, hi.y, lo.z)
	var f := Vector3(lo.x, hi.y, hi.z)
	var g := Vector3(hi.x, lo.y, lo.z)
	face(key, [a, f, hi, b], Vector3.BACK)
	face(key, [lo, g, c, e], Vector3.FORWARD)
	face(key, [lo, e, f, a], Vector3.LEFT)
	face(key, [b, hi, c, g], Vector3.RIGHT)
	face(key, [f, e, c, hi], Vector3.UP)
	face(key, [lo, a, b, g], Vector3.DOWN)


func shell(key: String) -> void:
	box(key, 0, size.y * 0.5, 0, size.x, size.y, size.z)


## Set a work plane for front, back and side joinery. Distances along its Z
## axis are measured outwards from the wall surface.
func wall(yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var distance := front if absf(basis.z.z) > 0.5 else size.x * 0.5
	frame = Transform3D(basis, basis.z * distance)


func window(
	x: float, y: float, w: float, h: float, panes: int, trim: String, glass: String, sash := false
) -> void:
	box(trim, x, y, 0.055, w, h, 0.12)
	box(glass, x, y, 0.125, w - 0.16, h - 0.16, 0.045)
	for i in range(1, panes):
		box(trim, x - w * 0.5 + w * i / panes, y, 0.16, 0.075, h - 0.11, 0.055)
	if sash:
		box(trim, x, y + h * 0.1, 0.175, w - 0.12, 0.075, 0.05)
	box(trim, x, y - h * 0.5, 0.11, w + 0.14, 0.11, 0.24)


func door(x: float, paint: String, trim: String, glazed := true, floor_y := 0.0) -> void:
	box(trim, x, floor_y + 1.16, 0.06, 1.28, 2.32, 0.13)
	box(paint, x, floor_y + 1.08, 0.14, 1.07, 2.16, 0.06)
	if glazed:
		box(BLUE_GLASS, x, floor_y + 1.55, 0.183, 0.78, 0.93, 0.035)
	box(trim, x, floor_y + 0.5, 0.185, 0.79, 0.61, 0.04)
	box(paint, x, floor_y + 0.5, 0.21, 0.65, 0.47, 0.03)
	box(CHROME, x + 0.35, floor_y + 1.01, 0.24, 0.07, 0.19, 0.11)


func disc(key: String, x: float, y: float, z: float, radius: float, sides := 12) -> void:
	var pts := PackedVector3Array()
	for i in sides:
		var a := TAU * i / sides
		pts.append(Vector3(x + radius * cos(a), y + radius * sin(a), z))
	face(key, pts, Vector3.BACK)


## Hipped ends are controlled by ridge_inset. Offset the ridge for a saltbox,
## or rotate the work frame to turn the gable towards the street.
func ridge_roof(
	x: float,
	y: float,
	z: float,
	w: float,
	d: float,
	rise: float,
	ridge_inset: float,
	offset: float,
	roof: String,
	gable: String
) -> void:
	var fl := Vector3(x - w / 2, y, z + d / 2)
	var fr := Vector3(x + w / 2, y, z + d / 2)
	var bl := Vector3(x - w / 2, y, z - d / 2)
	var br := Vector3(x + w / 2, y, z - d / 2)
	var left := Vector3(x - w / 2 + ridge_inset, y + rise, z + offset)
	var right := Vector3(x + w / 2 - ridge_inset, y + rise, z + offset)
	face(roof, [fl, left, right, fr], Vector3.UP)
	face(roof, [bl, br, right, left], Vector3.UP)
	var end := roof if ridge_inset > 0.01 else gable
	face(end, [fl, bl, left], Vector3.LEFT)
	face(end, [fr, right, br], Vector3.RIGHT)
	box(gable, x, y - 0.08, z, w, 0.16, d)


## Four pitched faces between two rectangular courses (mansards / gambrels).
func slope_course(
	x: float, y: float, z: float, w: float, d: float, top_w: float, top_d: float, rise: float, key: String
) -> void:
	var ring := PackedVector3Array()
	var top := PackedVector3Array()
	for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		ring.append(Vector3(x + corner.x * w / 2, y, z + corner.y * d / 2))
		top.append(Vector3(x + corner.x * top_w / 2, y + rise, z + corner.y * top_d / 2))
	for i in 4:
		var j := (i + 1) % 4
		face(key, [ring[i], ring[j], top[j], top[i]], (ring[i] + ring[j]) * 0.5 - Vector3(x, y, z))
	face(key, top, Vector3.UP)


func rooftop_unit(x: float, z: float, width := 1.4) -> void:
	frame = Transform3D.IDENTITY
	var y := size.y
	box(INK, x, y + 0.09, z, width + 0.13, 0.18, 1.16)
	box(CHROME, x, y + 0.43, z, width, 0.56, 1.05)
	for i in 4:
		box(INK, x, y + 0.24 + i * 0.105, z + 0.535, width - 0.22, 0.055, 0.055)
	# Exhaust fan shroud & duct elbow on top of the AC unit.
	box(INK, x - width * 0.18, y + 0.74, z, width * 0.46, 0.09, 0.62)
	box(CHROME, x + width * 0.28, y + 0.52, z - 0.58, 0.34, 0.30, 0.38)


func roof_vent(x: float, z: float, radius := 0.22, height := 0.52) -> void:
	frame = Transform3D.IDENTITY
	var y := size.y
	box(INK, x, y + 0.06, z, radius * 2.5, 0.12, radius * 2.5)
	box(CHROME, x, y + height * 0.5 + 0.08, z, radius * 1.4, height, radius * 1.4)
	box(INK, x, y + height + 0.13, z, radius * 2.2, 0.10, radius * 2.2)


func roof_antenna(x: float, y_base: float, z: float, height := 2.4) -> void:
	frame = Transform3D.IDENTITY
	var mast_col := "4c5c66/metal"
	box(mast_col, x, y_base + height * 0.5, z, 0.06, height, 0.06)
	# Crossbar boom + Yagi dipole elements.
	var top := y_base + height - 0.15
	box(mast_col, x, top, z, 1.35, 0.05, 0.05)
	for i in 4:
		var dx := -0.52 + float(i) * 0.35
		var span := 0.96 - float(i) * 0.16
		box(CHROME, x + dx, top, z, 0.04, 0.04, span)
	box(mast_col, x, top - 0.38, z, 0.05, 0.05, 0.76)


func porch_lantern(x: float, y: float, z := 0.18) -> void:
	box(INK, x, y, z - 0.06, 0.14, 0.34, 0.08)
	box(INK, x, y + 0.14, z + 0.04, 0.24, 0.06, 0.22)
	box(LAMP + "/lit/1.5", x, y - 0.02, z + 0.04, 0.16, 0.24, 0.16)
	box(INK, x, y - 0.16, z + 0.04, 0.20, 0.05, 0.20)


## Draped side curtains + top valance layered cleanly between glass and mullions.
func window_curtains(x: float, y: float, w: float, h: float, fabric: String) -> void:
	var inner_w := w - 0.20
	var inner_h := h - 0.20
	var drape_w := clampf(inner_w * 0.22, 0.18, 0.44)
	# Top valance
	box(fabric, x, y + inner_h * 0.5 - 0.08, 0.152, inner_w, 0.16, 0.016)
	# Left & right curtains
	for side in [-1.0, 1.0]:
		box(fabric, x + side * (inner_w * 0.5 - drape_w * 0.5), y, 0.152, drape_w, inner_h, 0.016)


## Half-drawn horizontal venetian blinds inside a window.
func window_blinds(x: float, y: float, w: float, h: float, slat: String, coverage := 0.42) -> void:
	var inner_w := w - 0.22
	var inner_h := h - 0.22
	var band_h := inner_h * coverage
	var top := y + inner_h * 0.5
	var slats := maxi(2, int(band_h / 0.14))
	for i in slats:
		var sy := top - 0.07 - float(i) * (band_h / float(slats))
		box(slat, x, sy, 0.152, inner_w, 0.055, 0.014)


## Backlit interior silhouette ("bat", "cat", "lamp", "pumpkin") for Halloween 1987 windows.
func window_silhouette(x: float, y: float, w: float, h: float, kind: String) -> void:
	var cy := y - h * 0.12
	match kind:
		"lamp":
			# Interior table lamp shade + stand silhouette.
			box(INK, x, cy - 0.16, 0.153, 0.08, 0.24, 0.016)
			box(INK, x, cy + 0.06, 0.153, 0.34, 0.22, 0.016)
		"bat":
			# Paper Halloween bat taped inside an amber window.
			box(INK, x, y + 0.06, 0.153, 0.16, 0.18, 0.016)
			for side in [-1.0, 1.0]:
				box(INK, x + side * 0.22, y + 0.10, 0.153, 0.28, 0.12, 0.016)
				box(INK, x + side * 0.38, y + 0.04, 0.153, 0.14, 0.09, 0.016)
		"cat":
			# Hissing Halloween cat silhouette on the sill.
			var sy := y - h * 0.5 + 0.26
			box(INK, x, sy, 0.153, 0.28, 0.24, 0.016)
			box(INK, x - 0.12, sy + 0.18, 0.153, 0.16, 0.16, 0.016)
			box(INK, x + 0.20, sy + 0.12, 0.153, 0.07, 0.28, 0.016)
		"pumpkin":
			# Glowing jack-o'-lantern perched on the interior sill.
			var sy := y - h * 0.5 + 0.24
			box("df6a22", x, sy, 0.154, 0.30, 0.26, 0.02)
			box("ffdf7a/lit/1.6", x - 0.06, sy + 0.03, 0.168, 0.05, 0.05, 0.01)
			box("ffdf7a/lit/1.6", x + 0.06, sy + 0.03, 0.168, 0.05, 0.05, 0.01)
			box("ffdf7a/lit/1.6", x, sy - 0.06, 0.168, 0.14, 0.04, 0.01)


## Retro 1987 CRT television in a shop window playing the Fallout Forecast radar.
func crt_tv(x: float, y: float, z: float, scale_f := 1.0, screen_tint := "5ce3e8") -> void:
	var w := 0.68 * scale_f
	var h := 0.54 * scale_f
	# Woodgrain/charcoal cabinet
	box("47362e", x, y, z, w, h, 0.14 * scale_f)
	box(INK, x - 0.05 * scale_f, y, z + 0.072 * scale_f, w * 0.72, h * 0.76, 0.02 * scale_f)
	# Glowing phosphor CRT tube
	box(screen_tint + "/lit/1.55", x - 0.05 * scale_f, y, z + 0.084 * scale_f, w * 0.64, h * 0.66, 0.016 * scale_f)
	# Weather radar storm-band graphic across the phosphor screen
	box("ff5d78/lit/1.7", x - 0.02 * scale_f, y + 0.03 * scale_f, z + 0.095 * scale_f, w * 0.26, h * 0.22, 0.01 * scale_f)
	box("ffd864/lit/1.5", x - 0.12 * scale_f, y - 0.06 * scale_f, z + 0.095 * scale_f, w * 0.18, h * 0.14, 0.01 * scale_f)
	# Channel dials on the right bezel + rabbit-ear antennas on top
	for dy in [-0.08, 0.08]:
		box(CHROME, x + w * 0.36, y + dy * scale_f, z + 0.08 * scale_f, 0.07 * scale_f, 0.07 * scale_f, 0.03 * scale_f)
	for side in [-1.0, 1.0]:
		box(CHROME, x + side * 0.14 * scale_f, y + h * 0.5 + 0.14 * scale_f, z, 0.025 * scale_f, 0.28 * scale_f, 0.025 * scale_f)


## Glowing horizontal neon accent bar mounted on standoffs.
func neon_bar(x: float, y: float, z: float, w: float, color_hex: String, energy := 1.65) -> void:
	box(INK, x, y, z - 0.02, w + 0.06, 0.10, 0.04)
	box("%s/lit/%.2f" % [color_hex, energy], x, y, z + 0.02, w, 0.065, 0.05)


func chimney(x: float, z: float, top: float, width: float, masonry: String) -> void:
	var bottom := size.y - 0.15
	box(masonry, x, (bottom + top) * 0.5, z, width, top - bottom, 0.76)
	box(CREAM, x, top, z, width + 0.17, 0.18, 0.92)
	box(INK, x, top + 0.13, z, width * 0.64, 0.13, 0.52)
	# Twin clay flue pots crowning the chimney.
	for dx in [-width * 0.18, width * 0.18]:
		box(BRICK, x + dx, top + 0.27, z, 0.18, 0.20, 0.18)
