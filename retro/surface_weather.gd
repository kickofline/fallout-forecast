extends Node
## Local run clock for the PS1 surface shader. Web keeps its folded
## StandardMaterial3D shaders and uses WeatherFX's existing wet-surface path.

const STORM_INTENSITY := &"ff_storm_intensity"
const ACID_RESIDUE := &"ff_acid_residue"
const WET_SURFACE := &"storm_wet_surface" # WeatherFX material metadata.

static var _registered := false
var _intensity := -1.0
var _residue := 0.0
var _sent_residue := -1.0


func _ready() -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	if not _registered:
		RenderingServer.global_shader_parameter_add(STORM_INTENSITY, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		RenderingServer.global_shader_parameter_add(ACID_RESIDUE, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		_registered = true
	_update_shader(WeatherManager.storm_intensity)


func _process(delta: float) -> void:
	var intensity := WeatherManager.storm_intensity
	# At full acid, a clean surface reaches its maximum stain in about a minute.
	# Clearing dries the surface without washing the residue away between waves.
	_residue = minf(1.0, _residue + smoothstep(0.28, 1.0, intensity) * delta * 0.018)
	_update_shader(intensity)


func _exit_tree() -> void:
	if _intensity >= 0.0:
		RenderingServer.global_shader_parameter_set(STORM_INTENSITY, 0.0)
		RenderingServer.global_shader_parameter_set(ACID_RESIDUE, 0.0)


func _update_shader(intensity: float) -> void:
	if not is_equal_approx(_intensity, intensity):
		_intensity = intensity
		RenderingServer.global_shader_parameter_set(STORM_INTENSITY, intensity)
	var residue := snappedf(_residue, 0.005)
	if not is_equal_approx(_sent_residue, residue):
		_sent_residue = residue
		RenderingServer.global_shader_parameter_set(ACID_RESIDUE, residue)


## Rain film strength for authored exterior textures. Diffuse surfaces such
## as leaves, dirt and canvas take on much less sheen than sealed metal.
static func profile(material: StandardMaterial3D) -> float:
	var texture := material.albedo_texture
	if texture == null:
		return 0.0
	var path := texture.resource_path
	if not path.begins_with("res://assets/textures/") and path.get_base_dir() != "res://props":
		return 0.0
	match path.get_file():
		"diamond_plate.png", "quay_steel.png":
			return 0.95
		"asphalt.png", "pavers.png", "shingles_teal.png", "tile.png":
			return 0.78
		"sidewalk.png", "brick.png", "siding.png", "stucco.png", "wood.png":
			return 0.58
		"awning_pink.png", "awning_cyan.png", "canopy.png", "forest_floor.png", "dirt_trail.png", "grass.png":
			return 0.32
	return 0.0
