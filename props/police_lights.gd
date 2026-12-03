extends Node3D
## Alternating red/blue light bar for a parked police car. Adds two
## OmniLight3Ds above the car when it loads. Cosmetic, local only.

@export var height := 2.6
@export var flash_rate := 2.5
@export var energy := 3.0
@export var light_range := 9.0

var _red := OmniLight3D.new()
var _blue := OmniLight3D.new()
var _red_mat: StandardMaterial3D
var _blue_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	# Physical 1987 roof lightbar housing + glowing red/blue lenses.
	var bar_y := height - 0.22
	var base := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(1.18, 0.12, 0.28)
	base.mesh = bar_mesh
	base.position = Vector3(0.0, bar_y - 0.05, 0.0)
	var bar_mat := StandardMaterial3D.new()
	bar_mat.albedo_color = Color("#242b33")
	bar_mat.roughness = 0.55
	base.material_override = bar_mat
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(base)

	var pod_mesh := BoxMesh.new()
	pod_mesh.size = Vector3(0.42, 0.18, 0.24)
	_red_mat = _pod_mat(Color(1.0, 0.14, 0.12))
	_blue_mat = _pod_mat(Color(0.18, 0.42, 1.0))
	for spec in [[-0.36, _red_mat], [0.36, _blue_mat]]:
		var pod := MeshInstance3D.new()
		pod.mesh = pod_mesh
		pod.position = Vector3(spec[0], bar_y + 0.06, 0.0)
		pod.material_override = spec[1]
		pod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pod)

	if not OS.has_feature("web"):
		for pair in [[_red, Color(1, 0.1, 0.1), -0.4], [_blue, Color(0.15, 0.3, 1), 0.4]]:
			var light: OmniLight3D = pair[0]
			light.light_color = pair[1]
			light.omni_range = light_range
			light.position = Vector3(pair[2], height, 0)
			add_child(light)
	_t = randf() * 2.0


func _pod_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 3.2
	return m


func _process(delta: float) -> void:
	_t += delta * flash_rate
	var phase := fmod(_t, 2.0)
	var red_on := phase < 1.0
	if _red.is_inside_tree():
		_red.light_energy = energy if red_on else 0.0
		_blue.light_energy = 0.0 if red_on else energy
	if _red_mat:
		_red_mat.emission_energy_multiplier = 3.4 if red_on else 0.15
		_blue_mat.emission_energy_multiplier = 0.15 if red_on else 3.4
