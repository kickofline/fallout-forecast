extends "res://enemies/infected_model.gd"
## Cloudburst's damaged storm-response gear follows the standard Mister rig.

const Art := preload("res://enemies/boss/fx/storm_art.gd")
const HOOD := Color("#3b2d50")
const RUBBER := Color("#272331")
const PAINT := Color("#655773")
const METAL := Color("#968394")
const BRASS := Color("#cda66b")
const ACID := Color("#cce65e")
const VISOR := Color("#d4ff80")

var _vapor: ShaderMaterial


func _build_miniboss_trappings(_wave: int) -> void:
	var shoulder := Art.blob(1.0, 7, 3)
	var bottle := CylinderMesh.new()
	bottle.top_radius = 0.40
	bottle.bottom_radius = 0.48
	bottle.radial_segments = 8
	bottle.rings = 0
	bottle.height = 1.0

	_shape(_head, shoulder, Vector3(0.0, 0.07, -0.03), Vector3(0.30, 0.34, 0.28), HOOD)
	_piece(_head, Vector3(0.0, 0.061, -0.275), Vector3(0.48, 0.23, 0.07), RUBBER)
	_piece(_head, Vector3(0.0, 0.088, -0.327), Vector3(0.402, 0.126, 0.043), METAL)
	_piece(_head, Vector3(0.0, 0.066, -0.355), Vector3(0.355, 0.066, 0.025), VISOR, true)
	_piece(_head, Vector3(0.068, 0.066, -0.374), Vector3(0.039, 0.068, 0.014), RUBBER)
	_piece(_head, Vector3(0.0, -0.085, -0.31), Vector3(0.22, 0.124, 0.14), PAINT)

	_piece(_body, Vector3(0.0, 1.14, -0.22), Vector3(0.66, 0.52, 0.19), HOOD)
	_piece(_body, Vector3(0.0, 1.34, -0.336), Vector3(0.34, 0.12, 0.047), RUBBER)
	for i in 3:
		var hazard_tick := _piece(_body, Vector3((i - 1) * 0.085, 1.34, -0.367), Vector3(0.039, 0.087, 0.025), BRASS, true)
		hazard_tick.rotation.z = -0.45

	for side: float in [-1.0, 1.0]:
		var pauldron := _shape(_body, shoulder, Vector3(side * 0.37, 1.49, -0.012), Vector3(0.25, 0.18, 0.26), PAINT)
		pauldron.rotation.z = -side * 0.35
		_piece(_body, Vector3(side * 0.221, 1.20, -0.35), Vector3(0.065, 0.28, 0.045), BRASS)
		_piece(_body, Vector3(side * 0.225, 1.23, -0.38), Vector3(0.09, 0.09, 0.023), METAL)

		var x := side * 0.44
		_shape(_body, bottle, Vector3(x, 1.38, 0.32), Vector3(0.47, 0.86, 0.46), PAINT)
		_shape(_body, bottle, Vector3(x, 1.72, 0.32), Vector3(0.43, 0.13, 0.43), METAL)
		_shape(_body, bottle, Vector3(x, 1.89, 0.32), Vector3(0.19, 0.22, 0.21), RUBBER)
		_shape(_body, bottle, Vector3(x, 1.904, 0.32), Vector3(0.30, 0.057, 0.29), BRASS)
		_piece(_body, Vector3(x + side * 0.10, 1.45, 0.47), Vector3(0.19, 0.46, 0.10), RUBBER)
		_piece(_body, Vector3(x + side * 0.10, 1.42, 0.532), Vector3(0.106, 0.32, 0.033), ACID, true)
		for i in 3:
			_piece(_body, Vector3(x + side * 0.10, 1.32 + 0.105 * i, 0.554), Vector3(0.142, 0.025, 0.020), METAL)
		for i in 2:
			_shape(_head, bottle, Vector3(side * 0.158, -0.09, -0.399 - 0.051 * i),
				Vector3(0.169 - i * 0.035, 0.064, 0.171 - i * 0.042), RUBBER if i == 0 else METAL).rotation.x = PI / 2.0

	# Close the moving chest and face gear around the existing body and jaw.
	_piece(_jaw, Vector3(0.0, -0.051, -0.16), Vector3(0.33, 0.133, 0.24), RUBBER)
	_piece(_jaw, Vector3(0.0, -0.045, -0.306), Vector3(0.135, 0.069, 0.074), BRASS)


func _build_miniboss_mantle() -> void:
	_vapor = Art.veil(Color("#d0d68c"), 0.22, true)
	var steam := QuadMesh.new()
	steam.size = Vector2(0.56, 1.05)
	var jets := MultiMesh.new()
	jets.transform_format = MultiMesh.TRANSFORM_3D
	jets.mesh = steam
	jets.instance_count = 2
	for i in 2:
		var side := i * 2.0 - 1.0
		var basis := Basis.from_euler(Vector3(0.0, side * 0.56, -side * 0.29))
		jets.set_instance_transform(i, Transform3D(basis, Vector3(side * 0.47, 2.21, 0.33)))
	var plumes := MultiMeshInstance3D.new()
	plumes.multimesh = jets
	plumes.material_override = _vapor
	plumes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(plumes)


func _process(delta: float) -> void:
	super._process(delta)
	_vapor.set_shader_parameter("opacity", 0.22 if Settings.reduced_flash else 0.18 + _anticipation * 0.32)
