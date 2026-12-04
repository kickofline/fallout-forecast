extends Node
## WX-03 receives the same world state as the local visor.
## Radio timing and lesson progress belong to this client.

signal cue_requested(id: StringName, context: Dictionary)
signal tape_prompt_finished

const BANK := "res://assets/audio/dispatch/"
const CRITICAL := 3
const QUEUE_LIMIT := 5
const GLOBAL_GAP := 1.15
const POLL_INTERVAL := 0.12
const CHATTER_PER_WAVE := 3
## Calm chatter waits this long into a wave 2+ Calm, after the drop call.
const CALM_CHATTER_DELAY := 7.5
## Seconds of active storm before the shield dome hint may play.
const DOME_HINT_AFTER := 8.0
const STALE_AFTER := [6.0, 20.0, 10.0, 8.0]
const COOLDOWN := {
	"run_intro": 0.0, "seek_cover": 16.0, "cover_ok": 15.0, "first_exposure": 0.0,
	"puddle_hint": 24.0, "decon_hint": 35.0, "suit_low": 20.0, "suit_critical": 16.0,
	"low_health": 22.0, "med_tin_hint": 30.0, "suit_patch_hint": 30.0,
	"decon_low": 45.0, "decon_empty": 60.0, "cursed_gun": 120.0, "legendary_gun": 180.0,
	"bleach_bomb": 18.0, "bait_radio": 18.0, "sandbag": 18.0, "scrap_ready": 75.0,
	"revive_teammate": 15.0, "you_downed": 10.0, "you_revived": 10.0, "turned": 15.0,
	"you_out": 10.0, "teammate_turned": 18.0, "wipe_risk": 24.0, "airdrop_inbound": 22.0,
	"vending": 32.0, "mutation_draft": 28.0, "wave_clear": 18.0, "downpour": 30.0,
	"lightning_near": 30.0, "district_flavor": 76.0, "calm_chatter": 55.0, "shield_dome": 90.0,
	"armor_flank": 240.0, "kill_streak": 48.0, "out_of_ammo": 40.0,
	"enemy_sleet": 240.0, "enemy_smog": 240.0, "enemy_static": 240.0,
	"enemy_thunderhead": 240.0, "enemy_undertow": 240.0, "enemy_mister": 240.0,
	"enemy_gutter": 240.0,
}
const URGENCY := {"low_health": 1, "you_downed": 2, "turned": 2, "acid_storm": 2,
	"cumulus_spawn": 2, "run_won": 4, "run_lost": 4}
const WAVE_CUES := [&"wave1_advisory", &"wave2_start", &"wave3_start", &"wave4_leak", &"wave5_start"]
const LESSON_GOALS := {
	"seek_cover": 3, "cover_ok": 3, "first_exposure": 3, "puddle_hint": 3,
	"decon_hint": 2, "suit_low": 2, "vending": 2, "airdrop_inbound": 2,
	"mutation_draft": 2, "revive_teammate": 2, "shield_dome": 1, "umbrella": 1,
	"lightning_rod": 1, "bleach_bomb": 1, "bait_radio": 1, "sandbag": 1,
	"med_tin_hint": 1, "suit_patch_hint": 1, "scrap_ready": 2,
}
const GEAR := {
	"shield_dome": "shield_dome", "umbrella": "umbrella", "lightning_rod": "lightning_rod",
	"bleach_bomb": "bleach_bomb", "bait_radio": "bait_radio", "sandbag": "sandbag",
}
const ENEMY_CUES := {
	"Sleet": "enemy_sleet", "Smog": "enemy_smog", "Static": "enemy_static",
	"Thunderhead": "enemy_thunderhead", "Undertow": "enemy_undertow",
	"Mister": "enemy_mister", "Gutter": "enemy_gutter",
}
const MUTATION_CUES := {
	"spores": "mut_spores", "armor": "mut_armor", "swarm": "mut_swarm",
	"runners": "mut_runners", "splitters": "mut_splitters", "conductors": "mut_conductors",
	"molting": "mut_molting", "undertow": "mut_undertow", "static_charge": "mut_static_charge",
	"pressure_front": "mut_pressure_front", "false_clearing": "mut_false_clearing",
	"blackout": "mut_blackout",
}

var _catalog: Dictionary
var _queue: Array[Dictionary] = []
var _last_take := {}
var _heard_chatter := {}
var _chatter_wave := -1
var _chatter_count := 0
var _next_allowed := {}
var _rng := RandomNumberGenerator.new()
var _debug := false
var _clock := 0.0
var _poll_left := 0.0
var _gap_until := 0.0
var _current: Dictionary = {}
var _line_left := 0.0
var _line_length := 0.0
var _crackle_left := 0.0
var _crackle_ready := 0.0
var _voice: AudioStreamPlayer
var _static: AudioStreamPlayer
var _crackle: AudioStreamPlayer
var _squelch: AudioStreamPlayer
var _caption: Label
var _caption_panel: PanelContainer
var _caption_parts: Array[String] = []
var _caption_weights: Array[int] = []
var _caption_weight := 0

var _player: Player
var _phase := Vector2i(-1, -1)
var _first_run := true
var _run_lessons: Dictionary = {}
var _ending := false
var tape_prompt_ready := false
var _rain := false
var _cover_window := 0.0
var _puddle := false
var _puddle_window := 0.0
var _exposure_announced := false
var _suit := 100.0
var _self_revives := 1
var _states := {}
var _wipe_risk := false
var _acid := false
var _miniboss := false
var _boss := false
var _boss_defeated := false
var _signal_out := false
var _endless := false
var _signal_due := INF
var _flavor_due := INF
var _drop_id := 0
var _drop_open := false
var _scrap := 0
var _near_vending := false
var _revive_target := 0
var _revive_until := -1.0
var _voted_wave := 0
var _needs_decon := false
var _decon_charges := 0
var _decon_until := -1.0
var _gear_announced := {}
var _streak_kills := 0
var _streak_until := 0.0
var _empty_gun_serial := 0
var _health_ratio := 1.0
var _enemies_announced := {}
var _next_enemy_callout := 0.0
var _seen_special_weapons := {}
var _med_tin_count := 0
var _suit_patch_count := 0
var _needs_med_tin := false
var _needs_suit_patch := false
var _scrap_reminded_wave := 0
var _calm_chatter_due := INF
var _storm_since := INF
var _teammate_downed := false


func _ready() -> void:
	if Net.dedicated:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(BANK + "catalog.json"))
	if data is not Dictionary:
		push_error("Dispatch cue catalog is missing or invalid.")
		set_process(false)
		return
	_catalog = data
	_debug = OS.is_debug_build() and OS.get_environment("FALLOUT_DISPATCH_LOG") == "1"
	_rng.randomize()
	_voice = _make_player()
	_voice.finished.connect(_on_voice_finished)
	_static = _make_player()
	_crackle = _make_player()
	_squelch = _make_player()
	_make_caption()
	WeatherManager.phase_changed.connect(_on_phase)
	WeatherManager.lightning_struck.connect(_on_lightning)
	WeatherManager.ambient_lightning_struck.connect(_on_ambient_lightning)
	GameManager.run_finished.connect(_on_finished)
	GameManager.combat_hit.connect(_on_combat_hit)
	GameManager.decon_changed.connect(_on_decon_changed)
	GameManager.mutations.cards_dealt.connect(_on_draft)
	GameManager.mutations.vote_cast.connect(_on_vote)
	GameManager.mutations.mutations_changed.connect(_on_mutations_changed)


## Local callers (including onboarding) can request any published cue ID.
func cue(id: StringName, context := {}) -> void:
	if Net.dedicated:
		return
	cue_requested.emit(id, context.duplicate(true))
	_log("request %s" % id)
	var key := String(id)
	if not _catalog.has(key) or (not is_instance_valid(_player) and not _ending):
		_log("drop %s (unavailable)" % id)
		return
	if _signal_out and key not in ["signal_lost", "signal_restored", "run_won", "run_lost"]:
		_log("drop %s (signal out)" % id)
		return
	if _learned(key):
		_log("drop %s (learned)" % id)
		return
	if _clock < float(_next_allowed.get(key, 0.0)) or _current.get("id") == key:
		_log("drop %s (cooldown)" % id)
		return
	for pending in _queue:
		if pending.id == key:
			_log("drop %s (already queued)" % id)
			return
	var priority: int = int(_catalog[key].priority)
	var request := {
		"id": key, "priority": priority,
		"rank": priority * 10 + int(URGENCY.get(key, 0)),
		"expires": _clock + STALE_AFTER[priority],
		"context": context.duplicate(true),
	}
	# Insert ahead of lower priority, preserving FIFO order among equal ranks.
	var at := _queue.size()
	while at > 0 and _queue[at - 1].rank < request.rank:
		at -= 1
	_queue.insert(at, request)
	if _queue.size() > QUEUE_LIMIT:
		var displaced: Dictionary = _queue.pop_back()
		_log("drop %s (queue full)" % displaced.id)


func _process(delta: float) -> void:
	var paused := get_tree().paused
	for channel in [_voice, _static, _crackle, _squelch]:
		if channel.has_stream_playback() and channel.stream_paused != paused:
			channel.stream_paused = paused
	_caption_panel.visible = not paused and Settings.dispatch_subtitles and not _current.is_empty()
	if paused:
		return

	var real := delta / maxf(Engine.time_scale, 0.001)
	_clock += real
	_update_run()
	if is_instance_valid(_player) and not _ending and GameManager.victory_locked:
		# Finish the transmission already on air before offering the decision.
		_queue.clear()
		_signal_out = false
		_signal_due = INF
		_boss_defeated = true
		if GameManager.awaiting_tape_choice and not tape_prompt_ready:
			if Settings.voice_volume <= 0.0 and not Settings.dispatch_subtitles:
				_stop_line(false)
				_finish_tape_prompt()
			elif _current.is_empty():
				_offer_tape_choice()
	elif is_instance_valid(_player) and not _ending:
		_cover_window = maxf(0.0, _cover_window - delta)
		_puddle_window = maxf(0.0, _puddle_window - delta)
		_poll_left -= delta
		if _poll_left <= 0.0:
			_poll_left = POLL_INTERVAL
			_poll_world()
		if _clock >= _signal_due:
			_signal_due = INF
			if not _boss_defeated:
				cue(&"signal_lost")
				_signal_out = true
		if _clock >= _flavor_due:
			_flavor_due = _clock + 120.0
			cue(&"district_flavor")

	if not _current.is_empty():
		_line_left = maxf(0.0, _line_left - real)
		_mix_radio(real)
		_update_caption()
	_play_next()


func _play_next() -> void:
	while not _queue.is_empty():
		var request := _queue[0]
		if _clock >= request.expires or not _still_relevant(request):
			_queue.pop_front()
			_log("drop %s (stale)" % request.id)
			continue
		if _current.is_empty():
			if request.priority < CRITICAL and _clock < _gap_until:
				return
		elif request.priority < CRITICAL or request.rank <= _current.rank:
			return
		var take := _choose_take(request)
		var stream := _stream(take.get("file", ""))
		_queue.pop_front()
		if stream == null:
			_log("drop %s (no matching take or missing audio)" % request.id)
			continue
		if not _current.is_empty():
			_log("interrupt %s by %s" % [_current.id, request.id])
			_stop_line(true)
		_start_line(request, take, stream)
		return


func _still_relevant(request: Dictionary) -> bool:
	if request.priority == 0 and _chatter_wave == WeatherManager.wave and _chatter_count >= CHATTER_PER_WAVE:
		return false
	if _signal_out and request.id not in ["signal_lost", "signal_restored", "run_won", "run_lost"]:
		return false
	var context: Dictionary = request.context
	if _learned(request.id) or int(context.get("wave", WeatherManager.wave)) != WeatherManager.wave:
		return false
	if context.has("phase") and int(context.phase) != WeatherManager.phase:
		return false
	if not is_instance_valid(_player):
		return _ending
	match request.id:
		"seek_cover", "first_exposure":
			return not _dry()
		"cover_ok":
			return _dry()
		"puddle_hint":
			return _player.in_puddle
		"decon_hint":
			return _player.suit_integrity <= 70.0 and not WeatherManager.is_storm_active() and GameManager.decon_charges > 0
		"low_health":
			return _player.state == "ok" and _player.health <= _player.max_health * 0.40
		"med_tin_hint":
			return _player.state == "ok" and _player.health < _player.max_health * 0.85 and _slot_count(RunLoot.holder(_player), "med_tin") > 0
		"suit_patch_hint":
			return _player.state == "ok" and _player.suit_integrity < 80.0 and _slot_count(RunLoot.holder(_player), "suit_patch") > 0
		"scrap_ready":
			return WeatherManager.phase == WeatherManager.Phase.CALM and RunLoot.holder(_player).scrap >= 12
		"armor_flank":
			return _sees_hailstone()
		"out_of_ammo":
			return _empty_gun(RunLoot.holder(_player)) == int(context.get("serial", -1))
	return true


func _choose_take(request: Dictionary) -> Dictionary:
	var context: Dictionary = request.context
	var district := str(context.get("district", GameManager.map_id))
	var coop := bool(context.get("coop", not GameManager.is_solo()))
	var candidates: Array[Dictionary] = []
	for take: Dictionary in _catalog[request.id].takes:
		var condition: String = take["when"]
		if (
			condition == ""
			or condition == "district=" + district
			or (condition == "coop" if coop else condition == "solo")
			or (condition == "first_run" and _first_run)
		):
			if _heard_chatter.has(take.file):
				continue
			if take.file == "district_flavor_1" and _last_take.get("run_intro") == "run_intro_1":
				continue
			candidates.append(take)
	if candidates.size() > 1:
		candidates = candidates.filter(func(t: Dictionary): return t.file != _last_take.get(request.id))
	return {} if candidates.is_empty() else candidates[_rng.randi_range(0, candidates.size() - 1)]


func _start_line(request: Dictionary, take: Dictionary, stream: AudioStreamOggVorbis) -> void:
	_current = request
	_last_take[request.id] = take.file
	if request.priority == 0:
		if _chatter_wave != WeatherManager.wave:
			_chatter_wave = WeatherManager.wave
			_chatter_count = 0
		_chatter_count += 1
		if request.id in ["district_flavor", "calm_chatter"]:
			_heard_chatter[take.file] = true
	_next_allowed[request.id] = _clock + float(COOLDOWN.get(request.id, 12.0))
	_line_length = stream.get_length()
	_line_left = _line_length
	_crackle_left = 0.0
	_voice.volume_db = 0.0
	_voice.stream = stream
	if not _static.stream:
		var bed := _stream("static_bed")
		if bed:
			bed.loop = true
			_static.stream = bed
	_mix_radio(0.0)
	_static.play()
	_voice.play()
	_prepare_caption(take.text)
	_update_caption()
	Sound.set_dispatch_active(true)
	_log("play %s take=%s priority=%s wave=%s" % [request.id, take.file, request.priority, WeatherManager.wave])


func _on_voice_finished() -> void:
	if not _current.is_empty():
		_log("finish %s" % _current.id)
		var offered_choice: bool = _current.id == "tape_offer"
		_stop_line(false)
		if offered_choice:
			_finish_tape_prompt()


func _offer_tape_choice() -> void:
	if not _catalog.has("tape_offer"):
		_finish_tape_prompt()
		return
	var request := {"id": "tape_offer", "priority": CRITICAL, "rank": CRITICAL * 10, "context": {}}
	var take := _choose_take(request)
	var stream := _stream(take.get("file", ""))
	if stream == null:
		_finish_tape_prompt()
		return
	_start_line(request, take, stream)


func _finish_tape_prompt() -> void:
	tape_prompt_ready = true
	tape_prompt_finished.emit()


func _stop_line(interrupted: bool) -> void:
	_voice.stop()
	_voice.stream = null
	_static.stop()
	_crackle.stop()
	_caption_panel.hide()
	_current.clear()
	_gap_until = _clock + GLOBAL_GAP
	Sound.set_dispatch_active(false)
	if interrupted:
		if not _squelch.stream:
			_squelch.stream = _stream("squelch_out")
		_squelch.volume_db = -6.0
		_squelch.play()


func _stream(stem: String) -> AudioStreamOggVorbis:
	if stem.is_empty():
		return null
	return ResourceLoader.load(BANK + stem + ".ogg") as AudioStreamOggVorbis


func _make_player() -> AudioStreamPlayer:
	var channel := AudioStreamPlayer.new()
	channel.bus = &"Voice"
	if OS.has_feature("web"):
		channel.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(channel)
	return channel


func _mix_radio(real: float) -> void:
	_static.volume_db = lerpf(-23.0, -10.0, WeatherManager.storm_intensity)
	if _crackle_left > 0.0:
		_crackle_left = maxf(0.0, _crackle_left - real)
		var recover := 1.0 - exp(-(0.29 - _crackle_left) / 0.145)
		_voice.volume_linear = lerpf(0.071, 1.0, recover * recover)
		if _crackle_left <= 0.0:
			_voice.volume_db = 0.0


func _on_lightning(at: Vector3, _seed: int) -> void:
	if not is_instance_valid(_player) or _ending or get_tree().paused:
		return
	if not _current.is_empty():
		if _clock < _crackle_ready or _line_left < 0.17:
			return
		if not _crackle.stream:
			_crackle.stream = _stream("lightning_crackle")
		_crackle.volume_db = -3.0
		_voice.volume_db = -23.0
		_crackle_left = 0.29
		_crackle_ready = _clock + 1.8
		_crackle.play()
		_log("lightning breakup %s" % _current.id)
	elif _player.global_position.distance_squared_to(at) <= 24.0 * 24.0:
		cue(&"lightning_near")


func _on_ambient_lightning(at: Vector3, seed: int) -> void:
	if is_instance_valid(_player) and _player.global_position.distance_squared_to(at) < 45.0 * 45.0:
		_on_lightning(at, seed)


func _update_run() -> void:
	var player := get_tree().get_first_node_in_group("local_player") as Player
	if player != null and WeatherManager.running:
		if player != _player:
			_begin(player)
	elif _ending:
		var scene := get_tree().current_scene
		if _current.is_empty() and _queue.is_empty() or (scene and scene.scene_file_path == "res://ui/title.tscn"):
			_ending = false
			_reset_run()
	elif _phase.x != -1 or is_instance_valid(_player):
		_reset_run()


func _begin(player: Player) -> void:
	_reset_run()
	_player = player
	_first_run = true
	_suit = player.suit_integrity
	_health_ratio = player.health / maxf(player.max_health, 1.0)
	_self_revives = player.self_revives
	_states[player.get_instance_id()] = player.state
	var holder := RunLoot.holder(player)
	_scrap = holder.scrap
	_med_tin_count = _slot_count(holder, "med_tin")
	_suit_patch_count = _slot_count(holder, "suit_patch")
	_decon_charges = GameManager.decon_charges
	_flavor_due = _clock + 40.0
	cue(&"run_intro")
	_on_phase(WeatherManager.phase, WeatherManager.wave)


func _reset_run() -> void:
	_stop_line(false)
	_squelch.stop()
	_queue.clear()
	_next_allowed.clear()
	_states.clear()
	_gear_announced.clear()
	_heard_chatter.clear()
	_run_lessons.clear()
	_enemies_announced.clear()
	_seen_special_weapons.clear()
	_next_enemy_callout = 0.0
	_health_ratio = 1.0
	_med_tin_count = 0
	_suit_patch_count = 0
	_needs_med_tin = false
	_needs_suit_patch = false
	_scrap_reminded_wave = 0
	_calm_chatter_due = INF
	_storm_since = INF
	_teammate_downed = false
	_chatter_wave = -1
	_chatter_count = 0
	_streak_kills = 0
	_streak_until = 0.0
	_empty_gun_serial = 0
	_ending = false
	tape_prompt_ready = false
	_player = null
	_phase = Vector2i(-1, -1)
	_gap_until = _clock
	_poll_left = 0.0
	_rain = false
	_puddle = false
	_cover_window = 0.0
	_puddle_window = 0.0
	_exposure_announced = false
	_wipe_risk = false
	_acid = false
	_miniboss = false
	_boss = false
	_boss_defeated = false
	_signal_out = false
	_endless = false
	_signal_due = INF
	_drop_id = 0
	_drop_open = false
	_near_vending = false
	_revive_target = 0
	_revive_until = -1.0
	_voted_wave = 0
	_announced_mut_wave.clear()
	_needs_decon = false
	_decon_until = -1.0


func _on_phase(phase: int, wave: int) -> void:
	if not is_instance_valid(_player) or _phase == Vector2i(phase, wave) or _ending:
		return
	_phase = Vector2i(phase, wave)
	_calm_chatter_due = INF
	match phase:
		WeatherManager.Phase.CALM:
			# Wave 2+ Calm is a breather: the supply drop calls in first, then
			# the desk chats once the channel is quiet.
			if wave > 1:
				_calm_chatter_due = _clock + CALM_CHATTER_DELAY
		WeatherManager.Phase.MUTATION_ROLL:
			if GameManager.is_voting():
				cue(&"mutation_draft", {"phase": phase})
		WeatherManager.Phase.DRIZZLE:
			if wave <= WAVE_CUES.size():
				cue(WAVE_CUES[wave - 1], {"wave": wave})
			else:
				cue(&"endless_wave", {"wave": wave})
		WeatherManager.Phase.DOWNPOUR:
			if wave != WeatherManager.FINAL_WAVE:
				cue(&"downpour", {"phase": phase})
		WeatherManager.Phase.CLEARING:
			if not _boss_defeated:
				cue(&"wave_clear", {"wave": wave})


func _poll_world() -> void:
	_poll_calm_chatter()
	_poll_hazards()
	_poll_players()
	_poll_supplies()
	_poll_enemies()
	if _clock >= float(_next_allowed.get("armor_flank", 0.0)) and _sees_hailstone():
		cue(&"armor_flank")
		# Back off polling while the call is queued or if it expires.
		_next_allowed["armor_flank"] = _clock + 12.0
	var acid := WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM
	if acid and not _acid:
		cue(&"acid_storm")
	_acid = acid
	var boss := get_tree().get_first_node_in_group("boss") != null
	if boss and not _boss:
		cue(&"cumulus_spawn")
		_signal_due = _clock + 10.0
	_boss = boss
	var miniboss := get_tree().get_first_node_in_group("miniboss") != null
	if miniboss != _miniboss:
		cue(&"cloudburst_warning" if miniboss else &"cloudburst_down")
	_miniboss = miniboss
	if GameManager.endless and not _endless:
		cue(&"endless_start")
	_endless = GameManager.endless


func _sees_hailstone() -> bool:
	if _player.state != "ok":
		return false
	var camera := RunLoot.holder(_player).camera
	for enemy: EnemyBase in get_tree().get_nodes_in_group("enemies"):
		if not enemy.has_method("blocks_impact") or enemy.is_queued_for_deletion():
			continue
		var core := enemy.global_position + Vector3.UP * 1.4
		var sight := core - camera.global_position
		if sight.length_squared() < 24.0 * 24.0 and sight.normalized().dot(-camera.global_basis.z) > 0.72 \
				and WeaponCombat.clear_path(camera.get_world_3d(), camera.global_position, core):
			return true
	return false


func _poll_enemies() -> void:
	if _player.state != "ok" or _clock < _next_enemy_callout:
		return
	var camera := RunLoot.holder(_player).camera
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as EnemyBase
		if enemy == null or enemy.is_queued_for_deletion() or enemy.health <= 0.0 or enemy.data == null:
			continue
		if enemy.is_in_group("miniboss") or enemy.is_in_group("boss"):
			continue
		var cue_name: String = ENEMY_CUES.get(enemy.data.display_name, "")
		if cue_name.is_empty() or _enemies_announced.has(cue_name):
			continue
		var core := enemy.global_position + Vector3.UP * 1.2
		var sight := core - camera.global_position
		var d2 := sight.length_squared()
		var spotted := d2 <= 16.0 * 16.0 or (
			d2 <= 28.0 * 28.0
			and sight.normalized().dot(-camera.global_basis.z) > 0.55
			and WeaponCombat.clear_path(camera.get_world_3d(), camera.global_position, core)
		)
		if spotted:
			_enemies_announced[cue_name] = true
			_next_enemy_callout = _clock + 14.0
			cue(StringName(cue_name), {"wave": WeatherManager.wave})
			return


func _on_combat_hit(killed: bool, _critical: bool) -> void:
	if not killed or not is_instance_valid(_player) or _ending:
		return
	_streak_kills = _streak_kills + 1 if _clock <= _streak_until else 1
	_streak_until = _clock + 5.0
	if _streak_kills == 3:
		cue(&"kill_streak")
		_streak_kills = 0


func _poll_calm_chatter() -> void:
	if _clock < _calm_chatter_due:
		return
	if WeatherManager.phase != WeatherManager.Phase.CALM or GameManager.is_voting():
		_calm_chatter_due = INF
		return
	# Never step on the drop call (or anything else on air or queued).
	var crates: Node = GameManager.crates
	var drop_due: bool = crates != null and int(crates.get("_launch_wave")) == WeatherManager.wave
	if not _current.is_empty() or not _queue.is_empty() or drop_due:
		return
	_calm_chatter_due = INF
	cue(&"calm_chatter", {"phase": WeatherManager.Phase.CALM})


func _poll_hazards() -> void:
	var rain := WeatherManager.is_raining()
	var storm := WeatherManager.is_storm_active() and WeatherManager.phase in [
		WeatherManager.Phase.DRIZZLE, WeatherManager.Phase.DOWNPOUR]
	if not storm:
		_storm_since = INF
	elif _storm_since == INF:
		_storm_since = _clock
	if _player.state == "ok":
		if rain and not _rain:
			_cover_window = 5.0
			if not _dry():
				cue(&"seek_cover", {"phase": WeatherManager.phase})
		if rain and _cover_window > 0.0 and _dry():
			_cover_window = 0.0
			if _rain:
				cue(&"cover_ok")
			_practice("seek_cover")
			_practice("cover_ok")
			_practice("first_exposure")
		if rain and not _dry() and not _exposure_announced:
			_exposure_announced = true
			cue(&"first_exposure", {"phase": WeatherManager.phase})
		if _player.in_puddle and not _puddle:
			_puddle_window = 3.0
			cue(&"puddle_hint")
		if _puddle and not _player.in_puddle and _puddle_window > 0.0:
			_practice("puddle_hint")
		if _suit > 25.0 and _player.suit_integrity <= 25.0:
			cue(&"suit_critical")
		elif _suit > 50.0 and _player.suit_integrity <= 50.0:
			cue(&"suit_low")
		var hp_ratio := _player.health / maxf(_player.max_health, 1.0)
		if _health_ratio > 0.35 and hp_ratio <= 0.35:
			cue(&"low_health")
		_health_ratio = hp_ratio
		if _player.suit_integrity >= 99.0 and _suit < 99.0 and _clock < _decon_until:
			_decon_until = -1.0
			_practice("decon_hint")
			if _suit <= 55.0:
				_practice("suit_low")
		var needs_decon := _player.suit_integrity <= 65.0 and not rain and GameManager.decon_charges > 0
		if needs_decon and not _needs_decon:
			cue(&"decon_hint")
		_needs_decon = needs_decon
	_suit = _player.suit_integrity
	_rain = rain
	_puddle = _player.in_puddle


func _poll_players() -> void:
	var states := {}
	var standing := 0
	var downed := 0
	var target: Node = _player.get("_hold_target")
	if is_instance_valid(target) and target.get_script() == Player.ReviveSpot and _player.interact_progress >= 0.9:
		_revive_target = target.get_parent().get_instance_id()
		_revive_until = _clock + 0.85
	for player: Player in GameManager.players():
		var key := player.get_instance_id()
		var state := player.state
		var before: String = _states.get(key, "ok")
		states[key] = state
		standing += int(state == "ok")
		downed += int(state == "downed")
		if state == before:
			continue
		if player == _player:
			match state:
				"downed":
					cue(&"you_downed" if not GameManager.is_solo() or player.can_self_revive() else &"wipe_risk")
				"ok":
					if before == "downed":
						cue(&"you_revived")
				"turned":
					cue(&"turned")
				"out":
					cue(&"you_out")
		else:
			match state:
				"downed":
					cue(&"revive_teammate")
				"turned":
					cue(&"teammate_turned")
				"ok":
					if before == "downed" and key == _revive_target and _clock < _revive_until:
						_practice("revive_teammate")
	_states = states
	_teammate_downed = downed > int(_player.state == "downed")
	var risk := not GameManager.is_solo() and standing == 1 and downed > 0 and _player.state == "ok"
	if (risk and not _wipe_risk) or (_player.self_revives == 0 and _self_revives > 0 and GameManager.is_solo()):
		cue(&"wipe_risk")
	_wipe_risk = risk
	_self_revives = _player.self_revives


func _poll_supplies() -> void:
	var holder := RunLoot.holder(_player)
	var empty_serial := _empty_gun(holder)
	if empty_serial > 0 and empty_serial != _empty_gun_serial:
		cue(&"out_of_ammo", {"serial": empty_serial})
	_empty_gun_serial = empty_serial
	var vending: bool = _player.targeted_item_info().get("source") == "vending"
	if vending and not _near_vending:
		cue(&"vending")
	if (vending or _near_vending) and holder.scrap < _scrap:
		_practice("vending")
		_practice("scrap_ready")
	_scrap = holder.scrap
	_near_vending = vending
	if (
		WeatherManager.phase == WeatherManager.Phase.CALM
		and WeatherManager.wave >= 2
		and not GameManager.is_voting()
		and holder.scrap >= 12
		and _scrap_reminded_wave != WeatherManager.wave
	):
		_scrap_reminded_wave = WeatherManager.wave
		cue(&"scrap_ready", {"phase": WeatherManager.Phase.CALM})
	var drop := GameManager.crates.airdrop as SupplyStation
	if is_instance_valid(drop):
		var id := drop.get_instance_id()
		if id != _drop_id and not drop.opened:
			cue(&"airdrop_inbound")
		elif (
			id == _drop_id
			and drop.opened
			and not _drop_open
			and _player.global_position.distance_squared_to(drop.global_position) < 3.0 * 3.0
		):
			_practice("airdrop_inbound")
		_drop_id = id
		_drop_open = drop.opened
	for id: String in GEAR:
		var available := holder.pouch_count(id)
		for item in holder.slots:
			if item and item.id == id:
				available += item.count
		var had: int = _gear_announced.get(id, 0)
		if id == "shield_dome":
			# Starter kits carry a dome, so never call it at round start: wait
			# until the squad has been in the storm a while and needs a roof.
			if available > 0 and _dome_moment():
				cue(&"shield_dome", {"phase": WeatherManager.phase})
		elif available > 0 and had == 0:
			cue(StringName(GEAR[id]))
		if available < had:
			_practice(GEAR[id])
		_gear_announced[id] = available
	var med_tins := _slot_count(holder, "med_tin")
	if med_tins < _med_tin_count:
		_practice("med_tin_hint")
	var needs_med_tin := med_tins > 0 and _player.state == "ok" and _player.health <= _player.max_health * 0.75
	if needs_med_tin and not _needs_med_tin:
		cue(&"med_tin_hint")
	_needs_med_tin = needs_med_tin
	_med_tin_count = med_tins
	var patches := _slot_count(holder, "suit_patch")
	if patches < _suit_patch_count:
		_practice("suit_patch_hint")
	var needs_suit_patch := patches > 0 and _player.state == "ok" and _player.suit_integrity <= 70.0
	if needs_suit_patch and not _needs_suit_patch:
		cue(&"suit_patch_hint")
	_needs_suit_patch = needs_suit_patch
	_suit_patch_count = patches
	for item in holder.slots:
		if item == null:
			continue
		var definition := ItemCatalog.definition(item.id)
		if definition == null:
			continue
		if definition.legendary and not _seen_special_weapons.has("legendary_" + item.id):
			_seen_special_weapons["legendary_" + item.id] = true
			cue(&"legendary_gun")
		elif definition.is_cursed() and not _seen_special_weapons.has("cursed_" + item.id):
			_seen_special_weapons["cursed_" + item.id] = true
			cue(&"cursed_gun")


## Mid-storm only: the squad has been under Drizzle/Downpour for a while and
## this player is exposed, a teammate is down, the suit is wearing, or the
## Downpour has arrived.
func _dome_moment() -> bool:
	if _storm_since == INF or _player.state != "ok" or _clock - _storm_since < DOME_HINT_AFTER:
		return false
	return not _dry() or _teammate_downed or _player.suit_integrity <= 75.0 		or WeatherManager.phase == WeatherManager.Phase.DOWNPOUR


func _slot_count(holder: WeaponHolder, id: String) -> int:
	var total := 0
	for item in holder.slots:
		if item and item.id == id:
			total += item.count
	return total


func _empty_gun(holder: WeaponHolder) -> int:
	if _player.state != "ok" or not holder.active_pouch.is_empty():
		return 0
	var item := holder.selected()
	if item == null or item.count > 0 or holder.selected_reserve() > 0:
		return 0
	var definition := holder.selected_definition()
	return item.serial if definition.kind == ItemDefinition.Kind.GUN and not definition.ammo_type.is_empty() else 0


func _on_decon_changed(charges: int) -> void:
	if is_instance_valid(_player) and charges < _decon_charges:
		_decon_until = _clock + 0.95
		if charges == 1:
			cue(&"decon_low")
		elif charges == 0:
			cue(&"decon_empty")
	_decon_charges = charges


var _announced_mut_wave := {}


func _on_draft(enemy: String, _cards: Array) -> void:
	if not is_instance_valid(_player):
		return
	var mut_id := enemy
	if mut_id.is_empty() and WeatherManager.wave_modifier() == WeatherManager.WavePlan.BLACKOUT:
		mut_id = "blackout"
	var called := _cue_enemy_mutation(mut_id)
	if not called or not _learned("mutation_draft"):
		cue(&"mutation_draft", {"phase": WeatherManager.phase})


func _on_mutations_changed(active: Array) -> void:
	if not is_instance_valid(_player) or active.is_empty():
		return
	for mut_id in active:
		if _cue_enemy_mutation(str(mut_id)):
			return


func _cue_enemy_mutation(mut_id: String) -> bool:
	var cue_name: String = MUTATION_CUES.get(mut_id, "")
	if cue_name.is_empty():
		return false
	var key := "%d:%s" % [WeatherManager.wave, mut_id]
	if _announced_mut_wave.has(key):
		return false
	_announced_mut_wave[key] = true
	cue(StringName(cue_name), {"wave": WeatherManager.wave})
	return true


func _on_vote(_index: int) -> void:
	if is_instance_valid(_player) and WeatherManager.wave != _voted_wave:
		_voted_wave = WeatherManager.wave
		_practice("mutation_draft")


func _on_finished(won: bool, _results: Dictionary) -> void:
	if not is_instance_valid(_player):
		return
	_ending = true
	_queue.clear()
	# Leaving after Cumulus already has a complete broadcast and choice.
	if not won or not GameManager.victory_locked:
		cue(&"run_won" if won else &"run_lost")


func _dry() -> bool:
	return _player.sheltered and not _player.in_puddle


func _learned(id: String) -> bool:
	return LESSON_GOALS.has(id) and int(_run_lessons.get(id, 0)) >= int(LESSON_GOALS[id])


func _practice(id: String) -> void:
	if _learned(id):
		return
	_run_lessons[id] = int(_run_lessons.get(id, 0)) + 1
	if _learned(id):
		_log("retire %s lesson=%d" % [id, _run_lessons[id]])


func _make_caption() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 12
	add_child(layer)
	var anchor := CenterContainer.new()
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(anchor)
	anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	anchor.offset_top = -134
	anchor.offset_bottom = -102
	_caption_panel = PanelContainer.new()
	_caption_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.054, 0.064, 0.89)
	style.border_color = Color(0.39, 0.87, 0.85, 0.57)
	style.border_width_left = 2
	style.content_margin_left = 9
	style.content_margin_right = 10
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	_caption_panel.add_theme_stylebox_override("panel", style)
	anchor.add_child(_caption_panel)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption_panel.add_child(row)
	row.add_theme_constant_override("separation", 10)
	var callsign := Label.new()
	callsign.text = "WX-03"
	BroadcastUI.text(callsign, 19, Color("#6ae1dc"), 0)
	row.add_child(callsign)
	_caption = Label.new()
	BroadcastUI.text(_caption, 19, Color("#ffd289"), 0)
	row.add_child(_caption)
	_caption_panel.hide()


func _prepare_caption(line: String) -> void:
	_caption_parts.clear()
	_caption_weights.clear()
	_caption_weight = 0
	var font := _caption.get_theme_font("font")
	var size := _caption.get_theme_font_size("font_size")
	const MAX_WIDTH := 370.0
	# Split into sentence/clause phrases first so lines never strand a dangling word.
	var phrases: Array[String] = []
	var cur := ""
	for word in line.split(" ", false):
		cur = word if cur.is_empty() else cur + " " + word
		if word.ends_with(".") or word.ends_with("?") or word.ends_with("!") or word.ends_with("—") or word.ends_with(","):
			phrases.append(cur)
			cur = ""
	if not cur.is_empty():
		phrases.append(cur)
	var part := ""
	for phrase in phrases:
		var combined := phrase if part.is_empty() else part + " " + phrase
		if font.get_string_size(combined, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= MAX_WIDTH:
			part = combined
			continue
		if not part.is_empty():
			_add_caption_part(part)
			part = ""
		if font.get_string_size(phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= MAX_WIDTH:
			part = phrase
			continue
		for word in phrase.split(" ", false):
			var next := word if part.is_empty() else part + " " + word
			if not part.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > MAX_WIDTH:
				_add_caption_part(part)
				part = word
			else:
				part = next
	if not part.is_empty():
		_add_caption_part(part)


func _add_caption_part(text: String) -> void:
	_caption_parts.append(text)
	_caption_weight += text.length()
	_caption_weights.append(_caption_weight)


func _update_caption() -> void:
	var progress := clampf((_line_length - _line_left - 0.115) / maxf(_line_length - 0.277, 0.01), 0.0, 1.0)
	var at := progress * _caption_weight
	for i in _caption_parts.size():
		if at <= _caption_weights[i]:
			_caption.text = _caption_parts[i]
			break
	_caption_panel.visible = Settings.dispatch_subtitles


func _log(message: String) -> void:
	if _debug:
		print("[dispatch %7.2f] %s" % [_clock, message])
