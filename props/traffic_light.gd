extends Node3D
## Cycles three lamp meshes (children named Red, Amber, Green) and blinks
## amber during the Acid Storm, like the grid is failing. Cosmetic, local only.

@export var green_time := 6.0
@export var amber_time := 2.0
@export var red_time := 6.0

var _t := 0.0
var _lamps := {}


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var visor_st := SurfaceTool.new()
	visor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var any_visor := false
	for lamp_name in ["Red", "Amber", "Green"]:
		var lamp := get_node_or_null(lamp_name) as MeshInstance3D
		if lamp:
			var material := StandardMaterial3D.new()
			material.emission_enabled = true
			material.disable_fog = true
			lamp.material_override = material
			_lamps[lamp_name] = material
			# Sheet-metal glare visor over each traffic lamp.
			var p := lamp.position
			visor_st.append_from(box, 0, Transform3D(Basis.from_scale(Vector3(0.36, 0.05, 0.24)), p + Vector3(0.0, 0.15, 0.08)))
			for sx in [-0.16, 0.16]:
				visor_st.append_from(box, 0, Transform3D(Basis.from_scale(Vector3(0.04, 0.18, 0.18)), p + Vector3(sx, 0.06, 0.05)))
			any_visor = true
	if any_visor:
		var visors := MeshInstance3D.new()
		visors.name = "Visors"
		visors.mesh = visor_st.commit()
		var vm := StandardMaterial3D.new()
		vm.albedo_color = Color("#1d242a")
		vm.roughness = 0.65
		visors.material_override = vm
		visors.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visors)


func _process(delta: float) -> void:
	_t += delta
	var lit := ""
	if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM:
		lit = "Amber" if fmod(_t, 1.0) < 0.5 else ""
	else:
		var cycle := fmod(_t, green_time + amber_time + red_time)
		lit = "Green" if cycle < green_time else ("Amber" if cycle < green_time + amber_time else "Red")
	var colors := {"Red": Color(1, 0.1, 0.05), "Amber": Color(1, 0.6, 0.05), "Green": Color(0.1, 1, 0.3)}
	for lamp_name in _lamps:
		var m: StandardMaterial3D = _lamps[lamp_name]
		var on: bool = lamp_name == lit
		m.albedo_color = colors[lamp_name] if on else colors[lamp_name] * 0.15
		m.emission = colors[lamp_name] if on else Color.BLACK
		m.emission_energy_multiplier = 3.0 if on else 0.0
