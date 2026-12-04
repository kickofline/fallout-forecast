class_name RadioTower
extends Node3D
## Station 03's broadcast and relay masts sit beyond each district perimeter.

const SITES := {
	"pinecrest": Vector3(77, -0.4, 12),
	"harbor": Vector3(87, -2, 43),
	"maple_hollow": Vector3(66, 1, -76),
}
const HEIGHT := 31.0
const SIGN_Y := 27.0
var _beacon_material: StandardMaterial3D
var _beacon_phase := 0.0


static func install(level: Node3D, district: String) -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless" or not SITES.has(district):
		return
	var tower := RadioTower.new()
	tower.name = "Station03"
	tower.position = SITES[district]
	tower.rotation.y = atan2(-tower.position.x, -tower.position.z)
	tower._build()
	level.add_child(tower)


func _process(delta: float) -> void:
	_beacon_phase = fmod(_beacon_phase + delta, 2.8)
	_beacon_material.emission_energy_multiplier = 2.5 if Settings.reduced_flash or _beacon_phase < 0.55 else 0.3


func _build() -> void:
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	for side: float in [-1.0, 1.0]:
		for depth: float in [-1.0, 1.0]:
			var foot := Vector3(side * 3.0, 0, depth * 3.0)
			var peak := Vector3(side * 0.75, HEIGHT, depth * 0.75)
			_beam(steel, box, foot, peak, 0.38)
	for bay in 7:
		var lower := float(bay) / 7.0
		var upper := float(bay + 1) / 7.0
		for face in 4:
			var turn := Basis(Vector3.UP, face * PI * 0.5)
			var a := turn * Vector3(-lerpf(3.0, 0.75, lower), HEIGHT * lower, lerpf(3.0, 0.75, lower))
			var b := turn * Vector3(-lerpf(3.0, 0.75, upper), HEIGHT * upper, lerpf(3.0, 0.75, upper))
			var c := turn * Vector3(lerpf(3.0, 0.75, lower), a.y, a.z)
			var d := turn * Vector3(lerpf(3.0, 0.75, upper), b.y, b.z)
			_beam(steel, box, a, c, 0.18)
			_beam(steel, box, a, d, 0.13)
			_beam(steel, box, c, b, 0.13)
	_beam(steel, box, Vector3(0, HEIGHT - 2, 0), Vector3(0, HEIGHT + 6, 0), 0.22)
	_beam(steel, box, Vector3(-2, HEIGHT + 2, 0), Vector3(2, HEIGHT + 2, 0), 0.14)
	_beam(steel, box, Vector3(-3.9, SIGN_Y, 2.2), Vector3(3.9, SIGN_Y, 2.2), 0.21)
	for x: float in [-1.0, 1.0]:
		_beam(steel, box, Vector3(x, SIGN_Y, 0.75), Vector3(x, SIGN_Y, 2.2), 0.20)
	var structure := MeshInstance3D.new()
	structure.mesh = steel.commit()
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("#53656a")
	metal.roughness = 0.8
	metal.emission_enabled = true
	metal.emission = Color("#242d34")
	structure.material_override = metal
	structure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(structure)

	var sign := NeonLettering.build("STATION 03", 1.65, Color("#ff648d"))
	sign.position = Vector3(0, SIGN_Y, 2.3)
	add_child(sign)
	var lens := SphereMesh.new()
	lens.radius = 0.28
	lens.height = 0.56
	_beacon_material = StandardMaterial3D.new()
	_beacon_material.albedo_color = Color("#992d21")
	_beacon_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_material.emission_enabled = true
	_beacon_material.emission = Color("#ff6245")
	_beacon_material.emission_energy_multiplier = 2.5
	for at: Vector3 in [Vector3(0, HEIGHT + 6.0, 0), Vector3(0, 18, 2.1)]:
		var beacon := MeshInstance3D.new()
		beacon.mesh = lens
		beacon.position = at
		beacon.material_override = _beacon_material
		beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(beacon)


func _beam(mesh: SurfaceTool, box: BoxMesh, a: Vector3, b: Vector3, width: float) -> void:
	var offset := b - a
	var up := Vector3.FORWARD if absf(offset.normalized().dot(Vector3.UP)) > 0.98 else Vector3.UP
	var basis := Basis.looking_at(offset, up).scaled_local(Vector3(width, width, offset.length()))
	mesh.append_from(box, 0, Transform3D(basis, (a + b) * 0.5))
