extends Node
## Makes its parent flicker like a dying neon tube or a bad streetlight.
## Works on a Label3D (fades modulate) or a Light3D (dims light_energy).
## Purely local and cosmetic.

## Average seconds between flicker bursts.
@export var interval := 4.0
## How dark a flicker gets, 0-1 (1 = fully off).
@export var depth := 0.85
## Chance a burst is a long dropout instead of a stutter.
@export var dropout_chance := 0.15

var _base_energy := 1.0
var _base_alpha := 1.0
var _next := 0.0
var _burst := 0.0
var _buzz_phase := 0.0
var _rng := RandomNumberGenerator.new()

static var _seq := 0
static var _active_sign: Node = null
static var _next_sign_ms := 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_seq += 1
	_rng.seed = int(hash(str(get_path()))) ^ (_seq * 2654435761) ^ int(Time.get_ticks_usec())
	var target := get_parent()
	if target is Label3D:
		# Stagger neon signs widely so the street never blinks in unison.
		_next = _rng.randf_range(2.5, maxf(interval * 3.5, 14.0))
		_base_alpha = target.modulate.a
		_buzz_phase = _rng.randf() * TAU
	else:
		_next = _rng.randf_range(0.5, interval * 2.0)
		if target is Light3D:
			_base_energy = target.light_energy


func _exit_tree() -> void:
	if _active_sign == self:
		_active_sign = null


func _process(delta: float) -> void:
	_next -= delta
	_buzz_phase += delta * 46.0
	var level := 1.0
	var target := get_parent()
	var is_sign := target is Label3D
	if _burst > 0.0:
		_burst -= delta
		# Authentic ballast buzz-flicker: rapid stutter with occasional deep dips.
		var stutter := 0.5 + 0.5 * sin(_buzz_phase)
		if _rng.randf() < 0.42:
			level = clampf(1.0 - depth * (0.78 + 0.22 * stutter), 0.04, 1.0)
		else:
			level = clampf(1.0 - depth * (0.18 + 0.42 * stutter), 0.15, 1.0)
		if _burst <= 0.0 and _active_sign == self:
			_active_sign = null
			_next_sign_ms = Time.get_ticks_msec() + _rng.randi_range(2400, 5600)
	elif _next <= 0.0:
		if is_sign:
			var now := Time.get_ticks_msec()
			if (is_instance_valid(_active_sign) and _active_sign != self) or now < _next_sign_ms:
				_next = _rng.randf_range(2.5, 6.0)
			else:
				_active_sign = self
				_next = _rng.randf_range(maxf(interval * 2.5, 10.0), maxf(interval * 5.0, 22.0))
				_burst = _rng.randf_range(0.45, 1.1) if _rng.randf() < dropout_chance else _rng.randf_range(0.10, 0.32)
		else:
			_next = _rng.randf_range(interval * 0.5, interval * 1.5)
			_burst = _rng.randf_range(0.6, 1.8) if _rng.randf() < dropout_chance else _rng.randf_range(0.08, 0.35)
	elif is_sign:
		# Subtle steady 60Hz ballast hum even when lit.
		level = 0.96 + 0.04 * sin(_buzz_phase * 0.4)
	if target is Light3D:
		target.light_energy = _base_energy * level
	elif is_sign:
		target.modulate.a = _base_alpha * level
		if target.has_meta("lettering"):
			var mesh: Node3D = target.get_meta("lettering")
			_apply_neon_level(mesh, level)
			for child in mesh.get_children():
				if child is Node3D and child.has_meta("tube_mat"):
					_apply_neon_level(child as Node3D, level)


func _apply_neon_level(mesh: Node3D, level: float) -> void:
	if mesh.has_meta("tube_mat"):
		var mat := mesh.get_meta("tube_mat") as StandardMaterial3D
		if is_instance_valid(mat):
			var base_col: Color = mesh.get_meta("tube_color", Color.WHITE)
			var base_e: float = float(mesh.get_meta("tube_energy", 3.2))
			mat.emission_energy_multiplier = base_e * level
			mat.albedo_color = base_col.darkened(0.65).lerp(base_col.lightened(0.35), clampf(level, 0.0, 1.0))
	else:
		mesh.visible = level > 0.3
	if mesh.has_meta("glow"):
		var glow := mesh.get_meta("glow") as OmniLight3D
		if is_instance_valid(glow):
			glow.light_energy = 0.9 * level
