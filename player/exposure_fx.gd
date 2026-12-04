extends Node3D
## Moment-to-moment suit exposure feedback. Local to each client, never
## networked; every player gets one (not on headless or dedicated peers).
##
## Local player: Geiger ticks at the suit's real drain rate, a faint sizzle
## loop under rain and a bubbling one in a puddle. Both cut the moment the
## suit stops draining, and stepping into shelter after real exposure plays a
## short suit-seal hiss (rate-limited).
##
## Teammates: their suits steam while they're exposed. Clients don't receive
## other players' exposure flags, so it is inferred from the replicated suit
## falling between vitals updates, or local cover once the suit is gone.

const TICK := "res://assets/audio/sfx/geiger_tick.wav"
const SIZZLE := "res://assets/audio/sfx/acid_sizzle.wav"
const BUBBLE := "res://assets/audio/sfx/puddle_bubble.wav"
const SEAL := "res://assets/audio/sfx/suit_seal.wav"
const BUS := &"Foley"
## Seconds of real exposure before reaching shelter earns the relief hiss,
## and the minimum gap between two of them.
const SEAL_MIN_EXPOSURE := 0.75
const SEAL_GAP_MS := 2500
const SIZZLE_GAIN := 0.42
const BUBBLE_GAIN := 0.5
## Vitals arrive every 0.2 s; a fall holds "exposed" a little past the next one.
const FALL_HOLD := 0.5
const SHELTER_LAYER := 1 << 3

var _player: Node3D
var _local := false
var _web := OS.has_feature("web")

# Local audio.
var _tick: AudioStreamPlayer
var _sizzle: AudioStreamPlayer
var _bubble: AudioStreamPlayer
var _seal: AudioStreamPlayer
var _dose_to_tick := 0.0
var _wet := false
var _exposed_time := 0.0
var _last_seal_ms := -100000

# Teammate steam.
var _steam: CPUParticles3D
var _last_suit := -1.0
var _fall_left := 0.0
var _covered := true
var _cover_left := 0.0
var _shelter_query := PhysicsPointQueryParameters3D.new()

static var _puff_texture: ImageTexture
static var _steam_material: StandardMaterial3D


func _ready() -> void:
	_player = get_parent() as Node3D
	_local = _player.is_multiplayer_authority() and _player.get("thin_input") == null
	if _local:
		_tick = _voice(load(TICK), 4)
		_sizzle = _loop_voice(load(SIZZLE))
		_bubble = _loop_voice(load(BUBBLE))
		_seal = _voice(load(SEAL), 1)
	else:
		_shelter_query.collide_with_areas = true
		_shelter_query.collide_with_bodies = false
		_shelter_query.collision_mask = SHELTER_LAYER
		# Chest and shoulders of the third-person suit.
		_steam = make_steam(18, 0.28, Vector3(0.24, 0.18, 0.16), 1.2)
		_steam.position = Vector3(0.0, 1.4, 0.0)
		add_child(_steam)


func _process(delta: float) -> void:
	if _local:
		_local_audio(delta)
	else:
		_teammate_steam(delta)


# ------------------------------------------------------------------ local
func _local_audio(delta: float) -> void:
	var state: String = _player.get("state")
	var hazard: String = _player.call("acid_hazard") if state == "ok" else ""
	var wet := hazard == "rain" or hazard == "puddle"
	var drain: float = _player.call("suit_drain_rate", hazard) if wet else 0.0
	var in_rain: bool = hazard == "rain" or (hazard == "puddle" and not _player.get("sheltered"))
	var in_puddle := hazard == "puddle"
	var storm := WeatherManager.storm_intensity
	# The loops have a short release to avoid a click at an arbitrary sample.
	_fade(_sizzle, SIZZLE_GAIN * lerpf(0.55, 1.0, storm) if in_rain and drain > 0.0 else 0.0, delta)
	_fade(_bubble, BUBBLE_GAIN if in_puddle and drain > 0.0 else 0.0, delta)

	if drain > 0.0:
		# Sample an exponential interval in dose units, so a change of drain
		# rate changes the cadence without truncating the sampled interval.
		_dose_to_tick -= (1.2 + drain * 2.2) * delta
		if _dose_to_tick <= 0.0:
			_dose_to_tick = maxf(0.0, _dose_to_tick - log(maxf(randf(), 0.001)))
			_tick.pitch_scale = randf_range(0.88, 1.14)
			_tick.volume_db = randf_range(-17.0, -13.0)
			_tick.play()
	elif _wet and not wet:
		_dose_to_tick = 0.0
		_tick.stop()

	if drain > 0.0:
		_exposed_time += delta
	elif not wet:
		var now := Time.get_ticks_msec()
		if hazard == "shelter" and _exposed_time >= SEAL_MIN_EXPOSURE and now - _last_seal_ms >= SEAL_GAP_MS:
			_last_seal_ms = now
			_seal.volume_db = -15.0
			_seal.pitch_scale = randf_range(0.96, 1.05)
			_seal.play()
		_exposed_time = 0.0
	_wet = wet


func _voice(stream: AudioStream, polyphony: int) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.stream = stream
	voice.bus = BUS
	voice.max_polyphony = polyphony
	if _web:
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(voice)
	return voice


func _loop_voice(source: AudioStreamWAV) -> AudioStreamPlayer:
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	var voice := _voice(stream, 1)
	voice.volume_linear = 0.0
	return voice


func _fade(voice: AudioStreamPlayer, goal: float, delta: float) -> void:
	# Fast attack, near-instant release.
	var rate := 9.0 if goal > voice.volume_linear else 135.0
	voice.volume_linear = lerpf(voice.volume_linear, goal, 1.0 - exp(-rate * delta))
	var audible := goal > 0.0 or voice.volume_linear > 0.004
	if audible and not voice.playing:
		voice.play(randf() * voice.stream.get_length())
	elif not audible and voice.playing:
		voice.stop()
		voice.volume_linear = 0.0


# ------------------------------------------------------------------ teammates
func _teammate_steam(delta: float) -> void:
	var state: String = _player.get("state")
	var raining := WeatherManager.is_raining()
	var suit: float = _player.get("suit_integrity")
	var crouched: bool = _player.get("is_crouching")
	_fall_left = maxf(0.0, _fall_left - delta)
	if raining and _last_suit >= 0.0 and suit < _last_suit - 0.001:
		_fall_left = FALL_HOLD
	elif not raining or suit > _last_suit + 0.5:
		_fall_left = 0.0
	_last_suit = suit
	_cover_left -= delta
	if _cover_left <= 0.0 and raining and (suit <= 0.0 or state == "downed"):
		_cover_left = 0.2
		_covered = _check_cover(0.6 if state == "downed" else (1.0 if crouched else 1.6))
	# Once vitals stop carrying information about suit loss, use local cover.
	var exposed := raining and state in ["ok", "downed"] and (
		_fall_left > 0.0 or ((suit <= 0.0 or state == "downed") and not _covered))
	if _steam.emitting != exposed:
		_steam.emitting = exposed
	if exposed:
		var shoulder_height := 0.48 if state == "downed" else (0.94 if crouched else 1.4)
		_steam.position.y = move_toward(_steam.position.y, shoulder_height, 4.0 * delta)
		var acid := WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM
		var tint := Color(0.82, 0.92, 0.78) if not acid else Color(0.7, 0.98, 0.45)
		_steam.color = Color(tint, lerpf(0.55, 1.0, WeatherManager.storm_intensity))


## The same test the owner uses: its roof ray (it keeps updating on remote
## copies), a layer-4 shelter area at head height, or a Shield Dome.
func _check_cover(head_height: float) -> bool:
	var roof := _player.get_node_or_null("RoofCheck") as RayCast3D
	if roof and roof.is_colliding():
		return true
	if WeaponProjectile.protects(_player.global_position + Vector3.UP, get_tree()):
		return true
	_shelter_query.position = _player.global_position + Vector3.UP * head_height
	return not _player.get_world_3d().direct_space_state.intersect_point(_shelter_query, 1).is_empty()


# ------------------------------------------------------------------ steam
## A small pool of low-res billboard puffs rising off a suit or glove.
## World-space particles, so a moving wearer leaves the steam behind.
static func make_steam(amount: int, size: float, extents: Vector3, lifetime: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Steam"
	p.emitting = false
	p.amount = amount
	p.lifetime = lifetime
	p.randomness = 0.5
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = extents
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0.0, size * 2.5, 0.0)
	p.initial_velocity_min = size * 1.2
	p.initial_velocity_max = size * 3.0
	p.damping_min = size * 0.5
	p.damping_max = size * 1.5
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.45))
	grow.add_point(Vector2(1.0, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.15, Color(1, 1, 1, 0.64))
	fade.add_point(0.55, Color(1, 1, 1, 0.36))
	p.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.material = _puff_material()
	p.mesh = quad
	return p


static func _puff_material() -> StandardMaterial3D:
	if _steam_material:
		return _steam_material
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_texture = _puff()
	mat.disable_receive_shadows = true
	_steam_material = mat
	return mat


## An 8x8 nearest-filtered puff so steam keeps the low-res look.
static func _puff() -> ImageTexture:
	if _puff_texture:
		return _puff_texture
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in 8:
		for x in 8:
			var d := Vector2(x - 3.5, y - 3.5).length() / 3.6
			var n := fposmod(sin(x * 12.9898 + y * 78.233) * 43758.5453, 1.0)
			var a := clampf(1.0 - d, 0.0, 1.0) * (0.7 + 0.3 * n)
			image.set_pixel(x, y, Color(1, 1, 1, a if a > 0.15 else 0.0))
	_puff_texture = ImageTexture.create_from_image(image)
	return _puff_texture
