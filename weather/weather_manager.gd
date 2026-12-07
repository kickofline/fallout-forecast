extends Node
## Autoload "WeatherManager". Host drives phase timers and broadcasts transitions;
## clients ease storm_intensity locally. Negative lightning seeds mark ambient bolts.

signal phase_changed(phase: Phase, wave: int)
signal storm_changed(state: StormState, intensity: float)
signal lightning_struck(position: Vector3, strike_seed: int)
signal ambient_lightning_struck(position: Vector3, strike_seed: int)

enum Phase { CALM, MUTATION_ROLL, DRIZZLE, DOWNPOUR, CLEARING }
enum StormState { CLEAR, DRIZZLE, DOWNPOUR, ACID_STORM }

const PHASE_NAMES: Array[String] = ["Calm", "Mutation Roll", "Drizzle", "Downpour", "Clearing"]
const STORM_NAMES: Array[String] = ["Clear", "Drizzle", "Downpour", "Acid Storm"]
const FINAL_WAVE := 5
const WavePlan := preload("res://enemies/wave_plan.gd")
const PuddleScript := preload("res://weather/puddle.gd")

const STORM_INTENSITY: Array[float] = [0.0, 0.3, 0.7, 1.0]
const ENEMY_BUFF: Array[float] = [1.0, 1.0, 1.3, 1.5]
const SUIT_LOSS_PER_SECOND: Array[float] = [0.0, 1.0, 4.0, 6.0]
const LIGHTNING_BASE: Array[float] = [18.0, 13.0, 9.5, 6.8, 4.4]
const WAIT_PHASES: Array[Phase] = [Phase.CALM, Phase.CLEARING]
const STORM_PHASES: Array[Phase] = [Phase.DRIZZLE, Phase.DOWNPOUR]
const NEXT_PHASE: Array[Phase] = [Phase.DRIZZLE, Phase.DRIZZLE, Phase.DOWNPOUR, Phase.CLEARING, Phase.CALM]

@export var auto_cycle := true
@export var auto_lightning := true
@export var calm_duration := 30.0
@export var first_calm_duration := 12.0
@export var mutation_roll_duration := 16.0
@export var drizzle_duration := 30.0
@export var downpour_min_duration := 40.0
@export var downpour_max_duration := 50.0
@export var clearing_duration := 15.0
@export var intensity_ramp := 0.1
@export var lightning_area := 60.0

var phase: Phase = Phase.CALM
var wave := 1
var phase_time_left := 0.0
var running := false
var storm_intensity := 0.0
var target_intensity := 0.0
var storm_state: StormState = StormState.CLEAR
var hold := false
var intensity_override := -1.0
var _lightning_timer := 0.0

func _ready() -> void: set_process_unhandled_input(OS.is_debug_build())

func _process(delta: float) -> void:
	var before := storm_intensity
	var goal := lerpf(target_intensity, intensity_override, float(intensity_override >= 0.0))
	storm_intensity = move_toward(storm_intensity, goal, intensity_ramp * delta)
	storm_state = _state_for(storm_intensity)
	if storm_intensity != before: storm_changed.emit(storm_state, storm_intensity)
	if not running: return
	phase_time_left = maxf(phase_time_left - delta * (1.0 - float(hold) * float(phase == Phase.CALM)), 0.0)
	if not Net.is_host(): return
	if int(auto_cycle) * int(not hold) * int(phase_time_left <= 0.0) == 1 and _combat_complete(): next_phase()
	if int(auto_lightning) * int(storm_intensity >= 0.25) == 1 and is_storm_active():
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			strike_ambient_lightning()
			_lightning_timer = mean_lightning_interval() * randf_range(0.78, 1.22)

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null: return
	if int(Net.is_host()) * int(key.pressed) * int(not key.echo) * int(not key.shift_pressed) == 0: return
	var actions: Dictionary[int, Callable] = {
		KEY_F1: next_phase, KEY_F2: set_phase.bind(Phase.CALM, FINAL_WAVE), KEY_F6: strike_lightning,
	}
	var action: Callable = actions.get(key.keycode, Callable())
	if action.is_valid(): action.call()

func skip_wait() -> void:
	if int(Net.is_host()) * int(not hold) * int(phase in WAIT_PHASES) * int(phase_time_left > 3.0) == 1:
		_broadcast_phase(phase, wave, 3.0)

func set_intensity_override(value: float) -> void:
	if not Net.is_host(): return
	intensity_override = value
	if Net.is_online(): Net.rpc_to_all(_override, [value])

@rpc("authority", "call_remote", "reliable")
func _override(value: float) -> void: intensity_override = value

func start_run() -> void:
	hold = false
	set_intensity_override(-1.0)
	set_phase(Phase.CALM, 1)

func stop() -> void:
	running = false
	hold = false
	intensity_override = -1.0
	target_intensity = 0.0
	storm_intensity = 0.0
	_lightning_timer = 0.0
	phase = Phase.CALM
	wave = 1

func next_phase() -> void:
	if phase == Phase.CLEARING:
		if wave >= FINAL_WAVE and not GameManager.endless:
			running = false
			return
		set_phase(Phase.CALM, wave + 1)
		return
	var nxt: Phase = Phase.MUTATION_ROLL if (phase == Phase.CALM and GameManager.needs_draft(wave)) else NEXT_PHASE[phase]
	set_phase(nxt, wave)

func set_phase(new_phase: Phase, new_wave: int) -> void:
	if not Net.is_host():
		push_warning("WeatherManager.set_phase called on a client")
		return
	var durations: Array[float] = [
		lerpf(calm_duration, first_calm_duration, float(new_wave == 1)),
		mutation_roll_duration, drizzle_duration,
		randf_range(downpour_min_duration, downpour_max_duration), clearing_duration,
	]
	_broadcast_phase(new_phase, new_wave, durations[new_phase])

func _broadcast_phase(new_phase: Phase, new_wave: int, duration: float) -> void:
	if Net.is_online(): Net.rpc_to_all(_receive_phase, [new_phase, new_wave, duration])
	_apply_phase(new_phase, new_wave, duration)

func mean_lightning_interval(for_wave: int = wave, intensity: float = storm_intensity) -> float:
	var base := maxf(2.6, LIGHTNING_BASE[clampi(for_wave - 1, 0, 4)] - float(maxi(0, for_wave - FINAL_WAVE)) * 0.45)
	var t := clampf((intensity - 0.25) / 0.75, 0.0, 1.0)
	return base * lerpf(1.75, 1.0, t) * lerpf(1.0, 0.68, float(wave_modifier() == WavePlan.HEAVY_WEATHER))

func strike_lightning(at: Variant = null) -> void: _emit_strike(at, not (at is Vector3))
func strike_ambient_lightning(at: Variant = null) -> void: _emit_strike(at, true)
func strike_at(at: Vector3) -> void: _emit_strike(at, false)
func trigger_lightning_strike(at: Vector3) -> void: _emit_strike(at, false)

func _ambient_strike_pos() -> Vector3:
	var sites: Array[Node] = get_tree().get_nodes_in_group("enemy_spawn")
	if sites.is_empty(): sites = get_tree().get_nodes_in_group("player_spawn")
	var site := sites.pick_random() as Node3D if not sites.is_empty() else null
	var spread := lightning_area * lerpf(0.32, 0.11, float(wave_modifier() == WavePlan.HEAVY_WEATHER))
	return (site.global_position if site else Vector3.ZERO) + Vector3(randf_range(-spread, spread), 0.0, randf_range(-spread, spread))

func _emit_strike(at: Variant, ambient: bool) -> void:
	if not Net.is_host(): return
	var pos: Vector3 = at as Vector3 if at is Vector3 else _ambient_strike_pos()
	var strike_seed := maxi(1, absi(randi()))
	if Net.is_online(): Net.rpc_to_all(_strike, [pos, strike_seed * (1 - 2 * int(ambient))])
	([lightning_struck, ambient_lightning_struck][int(ambient)] as Signal).emit(pos, strike_seed)

@rpc("authority", "call_remote", "reliable")
func _strike(position: Vector3, strike_seed: int) -> void:
	([lightning_struck, ambient_lightning_struck][int(strike_seed < 0)] as Signal).emit(position, absi(strike_seed))

func sync_to_peer(peer_id: int) -> void:
	if Net.is_host():
		_receive_phase.rpc_id(peer_id, phase, wave, phase_time_left)
		_receive_intensity.rpc_id(peer_id, storm_intensity)
		_override.rpc_id(peer_id, intensity_override)

func replicate_puddle_growth(values: Dictionary) -> void:
	if Net.is_host() and not values.is_empty(): Net.rpc_to_run(_sync_puddles, [GameManager.plain(values)])

func sync_puddles_to_peer(peer_id: int) -> void:
	if not Net.is_host(): return
	var wet: Dictionary[NodePath, float] = {}
	for node: Node in get_tree().get_nodes_in_group("puddles"):
		var puddle := node as PuddleScript
		if puddle != null: wet[puddle.get_path()] = puddle.growth
	_sync_puddles.rpc_id(peer_id, GameManager.plain(wet))

@rpc("authority", "call_remote", "reliable")
func _sync_puddles(wet: Dictionary) -> void:
	for path: Variant in wet:
		var puddle := get_node_or_null(NodePath(path)) as PuddleScript
		if puddle != null: puddle.set_growth(float(wet[path]))

func calm_leads_to_storm() -> bool: return phase == Phase.CALM and wave < 2
func phase_name() -> String: return PHASE_NAMES[phase]
func wave_modifier() -> String: return WavePlan.modifier(wave)
func storm_name() -> String: return STORM_NAMES[storm_state]
func is_storm_active() -> bool: return [phase in STORM_PHASES, intensity_override > 0.001][int(intensity_override >= 0.0)]
func is_raining() -> bool: return storm_intensity > 0.02 and is_storm_active()
func enemy_buff() -> float: return ENEMY_BUFF[storm_state]

func suit_loss_per_second() -> float:
	var i: int = 1 + int(storm_intensity > STORM_INTENSITY[1]) + int(storm_intensity > STORM_INTENSITY[2])
	var rate := lerpf(SUIT_LOSS_PER_SECOND[i - 1], SUIT_LOSS_PER_SECOND[i], clampf(inverse_lerp(STORM_INTENSITY[i - 1], STORM_INTENSITY[i], storm_intensity), 0.0, 1.0))
	return rate * float(is_storm_active())

@rpc("authority", "call_remote", "reliable")
func _receive_phase(new_phase: Phase, new_wave: int, time_left: float) -> void: _apply_phase(new_phase, new_wave, time_left)

@rpc("authority", "call_remote", "reliable")
func _receive_intensity(value: float) -> void: storm_intensity = value

func _apply_phase(new_phase: Phase, new_wave: int, time_left: float) -> void:
	var changed := (int(not running) + int(new_phase != phase) + int(new_wave != wave)) > 0
	phase = new_phase
	wave = new_wave
	phase_time_left = time_left
	running = true
	var downpour_target := STORM_INTENSITY[StormState.DOWNPOUR + int(new_wave >= FINAL_WAVE)]
	target_intensity = [0.0, 0.0, STORM_INTENSITY[StormState.DRIZZLE], downpour_target, 0.0][new_phase]
	if not changed: return
	var drizzle_t := mean_lightning_interval(new_wave, maxf(target_intensity, 0.3)) * randf_range(0.55, 0.95)
	_lightning_timer = [_lightning_timer, _lightning_timer, drizzle_t, randf_range(2.0, 4.5), _lightning_timer][new_phase]
	Perf.mark("phase %s wave %d" % [PHASE_NAMES[new_phase], new_wave])
	phase_changed.emit(phase, wave)

static func _state_for(value: float) -> StormState:
	return (int(value >= STORM_INTENSITY[1] - 0.001) + int(value >= STORM_INTENSITY[2] - 0.001) + int(value >= STORM_INTENSITY[3] - 0.001)) as StormState

func _combat_complete() -> bool:
	if phase != Phase.DOWNPOUR or not GameManager.run_active: return true
	var scene := get_tree().current_scene
	var spawner := scene.get_node_or_null("Enemies") as EnemySpawner if scene else null
	return spawner == null or spawner.can_finish_wave()
