extends Node
## WX-03 radio dispatch: typed CueSpec table, direct signal hooks, one small continuous
## sensor, priority queue with urgency preemption, radio mix, and timed captions.

signal cue_requested(id: StringName, context: Dictionary)
signal tape_prompt_finished

const BANK: String = "res://assets/audio/dispatch/"
const BOSS_SCRIPT: Script = preload("res://enemies/boss/boss_cumulus.gd")
const STALE_AFTER: Array[float] = [6.0, 20.0, 10.0, 8.0]
const WAVE_CUES: Array[StringName] = [&"wave1_advisory", &"wave2_start", &"wave3_start", &"wave4_leak", &"wave5_start"]
const SIGNAL_BYPASS: Array[StringName] = [&"signal_lost", &"signal_restored", &"run_won", &"run_lost"]
const SELF_CUES: Dictionary[String, StringName] = {"turned": &"turned", "out": &"you_out"}
const TEAM_CUES: Dictionary[String, StringName] = {"downed": &"revive_teammate", "turned": &"teammate_turned"}
## CueSpec table: id -> Vector3i(cooldown_s, urgency, lesson_goal). enemy_*=240s, mut_*=90s, default=12s.
const SPECS: Dictionary[StringName, Vector3i] = {
	&"run_intro": Vector3i(0, 0, 0), &"seek_cover": Vector3i(16, 0, 3), &"cover_ok": Vector3i(15, 0, 3), &"first_exposure": Vector3i(20, 0, 3), &"puddle_hint": Vector3i(24, 0, 3),
	&"decon_hint": Vector3i(35, 0, 2), &"suit_low": Vector3i(20, 0, 2), &"suit_critical": Vector3i(16, 0, 0), &"low_health": Vector3i(22, 1, 0), &"med_tin_hint": Vector3i(30, 0, 1),
	&"suit_patch_hint": Vector3i(30, 0, 1), &"decon_low": Vector3i(45, 0, 0), &"decon_empty": Vector3i(60, 0, 0), &"cursed_gun": Vector3i(120, 0, 0), &"legendary_gun": Vector3i(180, 0, 0),
	&"bleach_bomb": Vector3i(18, 0, 1), &"bait_radio": Vector3i(18, 0, 1), &"sandbag": Vector3i(18, 0, 1), &"umbrella": Vector3i(12, 0, 1), &"lightning_rod": Vector3i(12, 0, 1),
	&"shield_dome": Vector3i(90, 0, 1), &"scrap_ready": Vector3i(75, 0, 2), &"revive_teammate": Vector3i(15, 0, 2), &"you_downed": Vector3i(10, 2, 0), &"you_revived": Vector3i(10, 0, 0),
	&"turned": Vector3i(15, 2, 0), &"you_out": Vector3i(10, 0, 0), &"teammate_turned": Vector3i(18, 0, 0), &"wipe_risk": Vector3i(24, 0, 0), &"airdrop_inbound": Vector3i(22, 0, 2),
	&"vending": Vector3i(32, 0, 2), &"mutation_draft": Vector3i(28, 0, 2), &"wave_clear": Vector3i(18, 0, 0), &"downpour": Vector3i(30, 0, 0), &"lightning_near": Vector3i(30, 0, 0),
	&"district_flavor": Vector3i(76, 0, 0), &"calm_chatter": Vector3i(55, 0, 0), &"armor_flank": Vector3i(240, 0, 0), &"kill_streak": Vector3i(48, 0, 0), &"out_of_ammo": Vector3i(40, 0, 0),
	&"acid_storm": Vector3i(120, 2, 0), &"cumulus_spawn": Vector3i(120, 2, 0), &"run_won": Vector3i(0, 4, 0), &"run_lost": Vector3i(0, 4, 0),
}

class CueSpec extends RefCounted:
	var cooldown: float; var urgency: int; var goal: int
	func _init(v: Vector3i) -> void: cooldown = float(v.x); urgency = v.y; goal = v.z

class CueReq extends RefCounted:
	var id: StringName; var priority: int; var rank: int; var expires: float; var context: Dictionary[String, Variant]
	func _init(cid: StringName, prio: int, rk: int, exp_at: float, ctx: Dictionary) -> void:
		id = cid; priority = prio; rank = rk; expires = exp_at; context = {}; context.assign(ctx)

var tape_prompt_ready: bool = false
var _catalog: Dictionary[String, Variant] = {}
var _queue: Array[CueReq] = []
var _current: CueReq = null
var _last_take: Dictionary[StringName, String] = {}
var _heard_chatter: Dictionary[String, bool] = {}
var _next_allowed: Dictionary[StringName, float] = {}
var _lessons: Dictionary[StringName, int] = {}
var _ch: Array[AudioStreamPlayer] = [] # [voice, static, crackle, squelch]
var _caption: Label
var _caption_panel: PanelContainer
var _caption_parts: Array[String] = []
var _caption_ends: PackedInt32Array = PackedInt32Array()
var _player: Player = null
var _ending: bool = false
var _clock: float = 0.0
var _poll_left: float = 0.0
var _gap_until: float = 0.0
var _signal_due: float = INF # -1.0 = signal lost, INF = armed/clear
var _phase_since: float = INF
var _enemy_cd: float = 0.0
var _line: Vector2 = Vector2.ZERO
var _crackle_t: Vector2 = Vector2.ZERO
var _streak: Vector2 = Vector2.ZERO
var _chatter: Vector2i = Vector2i(-1, 0)
var _prev: Vector2i = Vector2i.ZERO # x = decon charges, y = scrap
var _local_state: String = "ok"

func _ready() -> void:
	var data: Variant = null if Net.dedicated else JSON.parse_string(FileAccess.get_file_as_string(BANK + "catalog.json"))
	if data is not Dictionary: set_process(false); return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_catalog.assign(data as Dictionary)
	var ptype: AudioServer.PlaybackType = AudioServer.PLAYBACK_TYPE_STREAM if OS.has_feature("web") else AudioServer.PLAYBACK_TYPE_DEFAULT
	for _i: int in 4:
		var ch: AudioStreamPlayer = AudioStreamPlayer.new()
		ch.bus = &"Voice"; ch.playback_type = ptype; add_child(ch); _ch.append(ch)
	_ch[0].finished.connect(_on_voice_finished)
	var bed: AudioStreamOggVorbis = _stream("static_bed")
	if bed != null: bed.loop = true; _ch[1].stream = bed
	_ch[2].stream = _stream("lightning_crackle"); _ch[2].volume_db = -3.0
	_ch[3].stream = _stream("squelch_out"); _ch[3].volume_db = -6.0
	_make_caption()
	_connect_signals()

func _connect_signals() -> void:
	WeatherManager.phase_changed.connect(_on_phase)
	WeatherManager.storm_changed.connect(func(s: WeatherManager.StormState, _i: float) -> void: cue(&"acid_storm" if not _ending and s == WeatherManager.StormState.ACID_STORM else &""))
	WeatherManager.lightning_struck.connect(_on_lightning)
	WeatherManager.ambient_lightning_struck.connect(func(at: Vector3, s: int) -> void: if is_instance_valid(_player) and _player.global_position.distance_squared_to(at) < 2025.0: _on_lightning(at, s))
	GameManager.run_finished.connect(_on_finished)
	GameManager.combat_hit.connect(_on_combat_hit)
	GameManager.decon_changed.connect(_on_decon_changed)
	GameManager.tape_choice_changed.connect(func() -> void: cue(&"endless_start" if not _ending and GameManager.endless else &""))
	GameManager.mutations.cards_dealt.connect(_on_draft)
	GameManager.mutations.vote_cast.connect(func(_i: int) -> void: _practice(&"mutation_draft"))
	GameManager.mutations.mutations_changed.connect(_on_mutations_changed)
	get_tree().node_added.connect(_on_node_added)

func _spec(id: StringName) -> CueSpec:
	var s: String = String(id)
	return CueSpec.new(SPECS.get(id, Vector3i(240 if s.begins_with("enemy_") else (90 if s.begins_with("mut_") else 12), 0, 0)))

func _can_queue(id: StringName) -> bool:
	return not Net.dedicated and _catalog.has(String(id)) and (is_instance_valid(_player) or _ending) \
		and (_signal_due >= 0.0 or id in SIGNAL_BYPASS) and not _learned(id) \
		and _clock >= _next_allowed.get(id, 0.0) and (_current == null or _current.id != id)

func cue(id: StringName, context: Dictionary = {}) -> void:
	if id == &"" or Net.dedicated: return
	cue_requested.emit(id, context.duplicate(true))
	if not _can_queue(id) or _queue.any(func(q: CueReq) -> bool: return q.id == id): return
	var prio: int = int(_catalog[String(id)]["priority"])
	var req: CueReq = CueReq.new(id, prio, prio * 10 + _spec(id).urgency, _clock + STALE_AFTER[prio], context.duplicate(true))
	var at: int = _queue.size()
	while at > 0 and _queue[at - 1].rank < req.rank: at -= 1
	_queue.insert(at, req)
	if _queue.size() > 5: _queue.pop_back()

func _process(delta: float) -> void:
	var paused: bool = get_tree().paused
	for ch: AudioStreamPlayer in _ch: ch.stream_paused = paused
	_caption_panel.visible = not paused and Settings.dispatch_subtitles and _current != null
	if paused: return
	var real: float = delta / maxf(Engine.time_scale, 0.001)
	_clock += real; _sync_run(delta)
	if _current != null: _line.x = maxf(0.0, _line.x - real); _mix_radio(real); _update_caption()
	_play_next()

func _sync_run(delta: float) -> void:
	var p: Player = get_tree().get_first_node_in_group("local_player") as Player
	var live: bool = p != null and WeatherManager.running
	if live and p != _player: _begin(p)
	elif not live and (_ending or is_instance_valid(_player)):
		var scene: Node = get_tree().current_scene
		if not _ending or (_current == null and _queue.is_empty()) or (scene != null and scene.scene_file_path == "res://ui/title.tscn"): _reset_run()
	elif live and not _ending and GameManager.victory_locked:
		_queue.clear(); _signal_due = INF
		if GameManager.awaiting_tape_choice and not tape_prompt_ready:
			if Settings.voice_volume <= 0.0 and not Settings.dispatch_subtitles: _stop_line(false); _finish_tape_prompt()
			elif _current == null: _offer_tape_choice()
	elif live and not _ending:
		_poll_left -= delta
		if _poll_left <= 0.0: _poll_left = 0.15; _sense()

func _sense() -> void:
	if _signal_due >= 0.0 and _clock >= _signal_due: _signal_due = -1.0; cue(&"signal_lost")
	if _player.state != "ok": return
	var h: WeaponHolder = RunLoot.holder(_player)
	var suit: float = _player.suit_integrity; var hp: float = _player.health / maxf(_player.max_health, 1.0)
	var calm: bool = WeatherManager.phase == WeatherManager.Phase.CALM
	var info: Dictionary = _player.targeted_item_info()
	var vending: bool = info.has("source") and info["source"] == "vending"
	if vending and h.scrap < _prev.y: _practice(&"vending"); _practice(&"scrap_ready")
	_prev.y = h.scrap
	var drop: SupplyStation = GameManager.crates.airdrop; var drop_live: bool = is_instance_valid(drop)
	_practice(&"airdrop_inbound" if drop_live and drop.opened and _player.global_position.distance_squared_to(drop.global_position) < 9.0 else &"")
	cue(&"suit_critical" if suit <= 25.0 else (&"low_health" if hp <= 0.35 else (&"suit_low" if suit <= 50.0
		else (&"med_tin_hint" if hp <= 0.75 and _has_slot(h, "med_tin")
		else (&"suit_patch_hint" if suit <= 70.0 and _has_slot(h, "suit_patch")
		else (&"decon_hint" if suit <= 65.0 and not WeatherManager.is_raining() and GameManager.decon_charges > 0
		else (&"shield_dome" if WeatherManager.is_storm_active() and _clock - _phase_since >= 8.0 and h.pouch_count("shield_dome") > 0 and (not _dry() or suit <= 75.0 or WeatherManager.phase == WeatherManager.Phase.DOWNPOUR)
		else (&"vending" if vending else (&"airdrop_inbound" if drop_live and not drop.opened
		else (&"scrap_ready" if calm and WeatherManager.wave >= 2 and not GameManager.is_voting() and h.scrap >= 12
		else (&"calm_chatter" if calm and WeatherManager.wave > 1 and _clock - _phase_since >= 7.5 and _current == null and _queue.is_empty() and not GameManager.is_voting() and GameManager.crates._launch_wave != WeatherManager.wave
		else (&"district_flavor" if _clock >= _next_allowed.get(&"district_flavor", 40.0) else &""))))))))))), {"phase": WeatherManager.phase})
	_sense_enemies(h.camera)

func _sense_enemies(camera: Camera3D) -> void:
	if camera == null or _clock < _enemy_cd: return
	for e: EnemyBase in get_tree().get_nodes_in_group("enemies"):
		var cid: StringName = (&"armor_flank" if e.data.display_name == "Hailstone" else StringName("enemy_" + e.data.display_name.to_lower())) if not e.is_queued_for_deletion() and e.health > 0.0 and e.data != null and e.miniboss_wave == 0 else &""
		var core: Vector3 = e.global_position + Vector3.UP * 1.2
		var sight: Vector3 = core - camera.global_position; var d2: float = sight.length_squared()
		if cid != &"" and _catalog.has(String(cid)) and _clock >= _next_allowed.get(cid, 0.0) and (d2 <= 256.0 or (d2 <= 784.0 \
				and sight.normalized().dot(-camera.global_basis.z) > 0.55 and WeaponCombat.clear_path(camera.get_world_3d(), camera.global_position, core))):
			_enemy_cd = _clock + 14.0; cue(cid, {"wave": WeatherManager.wave}); return

# ------------------------------------------------------------------ playback & queue
func _play_next() -> void:
	while not _queue.is_empty():
		var req: CueReq = _queue[0]
		if _clock >= req.expires or not _still_relevant(req): _queue.pop_front(); continue
		if (_current == null and req.priority < 3 and _clock < _gap_until) or (_current != null and (req.priority < 3 or req.rank <= _current.rank)): return
		_queue.pop_front()
		var take: Dictionary[String, String] = _choose_take(req)
		var stream: AudioStreamOggVorbis = _stream(take["file"]) if take.has("file") else null
		if stream != null: _start_line(req, take, stream); return

func _still_relevant(req: CueReq) -> bool:
	var bad: bool = (req.priority == 0 and _chatter.x == WeatherManager.wave and _chatter.y >= 3) \
		or (_signal_due < 0.0 and req.id not in SIGNAL_BYPASS) or _learned(req.id) \
		or (req.context.has("wave") and int(req.context["wave"]) != WeatherManager.wave) \
		or (req.context.has("phase") and int(req.context["phase"]) != WeatherManager.phase)
	if bad or not is_instance_valid(_player): return not bad and _ending
	match req.id:
		&"seek_cover", &"first_exposure": return not _dry()
		&"cover_ok": return _dry()
		&"puddle_hint": return _player.in_puddle
		&"decon_hint": return _player.suit_integrity <= 70.0 and not WeatherManager.is_storm_active() and GameManager.decon_charges > 0
		&"low_health": return _player.state == "ok" and _player.health <= _player.max_health * 0.40
		&"out_of_ammo": return req.context.has("serial") and _empty_gun(RunLoot.holder(_player)) == int(req.context["serial"])
	return true

func _choose_take(req: CueReq) -> Dictionary[String, String]:
	var dist: String = str(req.context["district"]) if req.context.has("district") else GameManager.map_id
	var coop: bool = bool(req.context["coop"]) if req.context.has("coop") else not GameManager.is_solo()
	var takes: Array = _catalog[String(req.id)]["takes"]
	var pool: Array = takes.filter(func(t: Dictionary) -> bool:
		var w: String = str(t["when"]); var f: String = str(t["file"])
		return (w.is_empty() or w == "district=" + dist or w == "first_run" or w == ("coop" if coop else "solo")) \
			and not _heard_chatter.has(f) and not (f == "district_flavor_1" and _last_take.get(&"run_intro", "") == "run_intro_1"))
	var alt: Array = pool.filter(func(t: Dictionary) -> bool: return str(t["file"]) != _last_take.get(req.id, "")) if pool.size() > 1 else pool
	var pick: Array = alt if not alt.is_empty() else pool
	if pick.is_empty(): return {}
	var chosen: Dictionary = pick[randi_range(0, pick.size() - 1)]
	return {"file": str(chosen["file"]), "text": str(chosen["text"])}

func _start_line(req: CueReq, take: Dictionary[String, String], stream: AudioStreamOggVorbis) -> void:
	if _current != null: _stop_line(true)
	_current = req; _last_take[req.id] = take["file"]; _next_allowed[req.id] = _clock + _spec(req.id).cooldown
	_chatter = Vector2i(WeatherManager.wave, (_chatter.y if _chatter.x == WeatherManager.wave else 0) + 1) if req.priority == 0 else _chatter
	if req.id in [&"district_flavor", &"calm_chatter"]: _heard_chatter[take["file"]] = true
	_line = Vector2(stream.get_length(), stream.get_length()); _crackle_t.x = 0.0
	_ch[0].volume_db = 0.0; _ch[0].stream = stream
	_mix_radio(0.0); _ch[1].play(); _ch[0].play()
	_prepare_caption(take["text"]); _update_caption(); Sound.set_dispatch_active(true)

func _stop_line(interrupted: bool) -> void:
	_ch[0].stop(); _ch[0].stream = null; _ch[1].stop(); _ch[2].stop(); _caption_panel.hide()
	_current = null; _gap_until = _clock + 1.15; Sound.set_dispatch_active(false)
	if interrupted: _ch[3].play()

func _on_voice_finished() -> void:
	var offered: bool = _current != null and _current.id == &"tape_offer"
	_stop_line(false)
	if offered: _finish_tape_prompt()

func _offer_tape_choice() -> void:
	var req: CueReq = CueReq.new(&"tape_offer", 3, 30, INF, {})
	var take: Dictionary[String, String] = _choose_take(req) if _catalog.has("tape_offer") else {}
	var stream: AudioStreamOggVorbis = _stream(take["file"]) if take.has("file") else null
	if stream == null: _finish_tape_prompt()
	else: _start_line(req, take, stream)

func _finish_tape_prompt() -> void: tape_prompt_ready = true; tape_prompt_finished.emit()
func _stream(stem: String) -> AudioStreamOggVorbis: return ResourceLoader.load(BANK + stem + ".ogg") as AudioStreamOggVorbis if not stem.is_empty() else null

func _mix_radio(real: float) -> void:
	_ch[1].volume_db = lerpf(-23.0, -10.0, WeatherManager.storm_intensity)
	if _crackle_t.x > 0.0:
		_crackle_t.x = maxf(0.0, _crackle_t.x - real)
		var rec: float = 1.0 - exp(-(0.29 - _crackle_t.x) / 0.145)
		_ch[0].volume_linear = lerpf(0.071, 1.0, rec * rec) if _crackle_t.x > 0.0 else 1.0

# ------------------------------------------------------------------ run & signal hooks
func _begin(player: Player) -> void:
	_reset_run(); _player = player; _local_state = player.state
	var h: WeaponHolder = RunLoot.holder(player); _prev = Vector2i(GameManager.decon_charges, h.scrap)
	player.exposed_changed.connect(_on_exposed)
	h.weapon_changed.connect(_on_weapon_changed); h.thrown.connect(_on_thrown); h.fired.connect(_on_fired)
	for p: Player in GameManager.players(): _watch_player(p)
	cue(&"run_intro"); _on_phase(WeatherManager.phase, WeatherManager.wave)

func _reset_run() -> void:
	_stop_line(false); _ch[3].stop(); _queue.clear(); _next_allowed.clear(); _heard_chatter.clear(); _lessons.clear()
	_player = null; _ending = false; tape_prompt_ready = false; _signal_due = INF; _phase_since = INF
	_enemy_cd = 0.0; _chatter = Vector2i(-1, 0); _streak = Vector2.ZERO; _local_state = "ok"; _gap_until = _clock

func _watch_player(p: Player) -> void:
	if not p.state_changed.is_connected(_on_player_state): p.state_changed.connect(_on_player_state.bind(p))
func _on_node_added(node: Node) -> void:
	if not is_instance_valid(_player) or _ending: return
	if node is Player: _watch_player(node as Player)
	elif node.get_script() == BOSS_SCRIPT: node.ready.connect(_on_boss_ready.bind(node), CONNECT_ONE_SHOT)
	elif node is EnemyBase and (node as EnemyBase).miniboss_wave > 0:
		cue(&"cloudburst_warning")
		node.tree_exiting.connect(func() -> void: cue(&"cloudburst_down" if not _ending and not GameManager.victory_locked else &""))

## Cumulus joins the "boss" group in its own _ready (preview copies never do), so wait for it.
func _on_boss_ready(node: Node) -> void:
	if is_instance_valid(_player) and not _ending and node.is_in_group("boss"):
		cue(&"cumulus_spawn")
		_signal_due = _clock + 10.0

func _on_phase(phase: int, wave: int) -> void:
	_phase_since = _clock
	if _ending: return
	var cid: StringName = &"mutation_draft" if phase == WeatherManager.Phase.MUTATION_ROLL and GameManager.is_voting() \
		else ((WAVE_CUES[wave - 1] if wave <= WAVE_CUES.size() else &"endless_wave") if phase == WeatherManager.Phase.DRIZZLE \
		else (&"downpour" if phase == WeatherManager.Phase.DOWNPOUR and wave != WeatherManager.FINAL_WAVE \
		else (&"wave_clear" if phase == WeatherManager.Phase.CLEARING and not GameManager.victory_locked else &"")))
	cue(cid, {"wave": wave} if phase in [WeatherManager.Phase.DRIZZLE, WeatherManager.Phase.CLEARING] else {"phase": phase})
	cue(&"seek_cover" if is_instance_valid(_player) and phase == WeatherManager.Phase.DRIZZLE and _player.state == "ok" and not _dry() else &"", {"phase": phase})

func _on_thrown(id: String) -> void: _practice(&"med_tin_hint" if id == "med_tin" else (&"suit_patch_hint" if id == "suit_patch" else StringName(id)))
func _on_fired(_d: WeaponData) -> void: _check_empty_gun()
func _check_empty_gun() -> void:
	var s: int = _empty_gun(RunLoot.holder(_player)) if is_instance_valid(_player) and not _ending else 0
	cue(&"out_of_ammo" if s > 0 else &"", {"serial": s})
func _on_weapon_changed(_d: WeaponData) -> void:
	var def: ItemDefinition = RunLoot.holder(_player).selected_definition() if is_instance_valid(_player) and not _ending else null
	cue((&"legendary_gun" if def.legendary else (&"cursed_gun" if def.is_cursed() else (StringName(def.id) if def.id != "shield_dome" and _catalog.has(def.id) else &""))) if def != null else &"")
	_check_empty_gun()
func _on_exposed(is_exposed: bool) -> void:
	if not is_instance_valid(_player) or _ending or _player.state != "ok" or not WeatherManager.is_raining(): return
	if is_exposed: cue(&"puddle_hint" if _player.in_puddle else &"first_exposure", {"phase": WeatherManager.phase})
	else: cue(&"cover_ok"); _practice(&"seek_cover"); _practice(&"cover_ok"); _practice(&"first_exposure"); _practice(&"puddle_hint")

func _on_player_state(new_state: String, p: Player) -> void:
	if not is_instance_valid(_player) or _ending: return
	if p == _player:
		var prev: String = _local_state; _local_state = new_state
		cue((&"you_downed" if not GameManager.is_solo() or p.can_self_revive() else &"wipe_risk") if new_state == "downed" \
			else ((&"wipe_risk" if GameManager.is_solo() and p.self_revives == 0 else &"you_revived") if new_state == "ok" and prev == "downed" else SELF_CUES.get(new_state, &"")))
		return
	cue(TEAM_CUES.get(new_state, &""))
	cue(&"wipe_risk" if new_state == "downed" and not GameManager.is_solo() and _player.state == "ok" \
		and not GameManager.players().any(func(o: Player) -> bool: return o != _player and o.state == "ok") else &"")
	_practice(&"revive_teammate" if new_state == "ok" and _player.global_position.distance_squared_to(p.global_position) < 9.0 else &"")

func _on_lightning(at: Vector3, _s: int) -> void:
	if not is_instance_valid(_player) or _ending or get_tree().paused: return
	if _current != null and _clock >= _crackle_t.y and _line.x >= 0.17:
		_ch[0].volume_db = -23.0; _crackle_t = Vector2(0.29, _clock + 1.8); _ch[2].play()
	elif _current == null and _player.global_position.distance_squared_to(at) <= 576.0: cue(&"lightning_near")
func _on_combat_hit(killed: bool, _c: bool) -> void:
	_streak = Vector2(_streak.x + 1.0 if _clock <= _streak.y else 1.0, _clock + 5.0) if killed and not _ending else _streak
	if int(_streak.x) >= 3: cue(&"kill_streak"); _streak.x = 0.0
func _on_decon_changed(charges: int) -> void:
	if is_instance_valid(_player) and charges < _prev.x:
		_practice(&"decon_hint"); _practice(&"suit_low" if _player.suit_integrity <= 55.0 else &"")
		cue(&"decon_low" if charges == 1 else (&"decon_empty" if charges == 0 else &""))
	_prev.x = charges
func _on_draft(enemy: String, _cards: Array) -> void:
	var mid: String = "blackout" if enemy.is_empty() and WeatherManager.wave_modifier() == WeatherManager.WavePlan.BLACKOUT else enemy
	cue(StringName("mut_" + mid) if not mid.is_empty() else &"", {"wave": WeatherManager.wave})
	cue(&"mutation_draft" if mid.is_empty() or not _catalog.has("mut_" + mid) or not _learned(&"mutation_draft") else &"", {"phase": WeatherManager.phase})
func _on_mutations_changed(active: Array) -> void:
	var hit: Array = active.filter(func(m: Variant) -> bool: return _catalog.has("mut_" + str(m)))
	cue(StringName("mut_" + str(hit[0])) if not hit.is_empty() else &"", {"wave": WeatherManager.wave})
func _on_finished(won: bool, _results: Dictionary) -> void:
	if is_instance_valid(_player): _ending = true; _queue.clear(); cue((&"run_won" if won else &"run_lost") if not won or not GameManager.victory_locked else &"")

# ------------------------------------------------------------------ helpers & captions
func _dry() -> bool: return _player.sheltered and not _player.in_puddle
func _learned(id: StringName) -> bool: var g: int = _spec(id).goal; return g > 0 and _lessons.get(id, 0) >= g
func _practice(id: StringName) -> void:
	if id != &"" and not _learned(id): _lessons[id] = _lessons.get(id, 0) + 1
func _has_slot(h: WeaponHolder, id: String) -> bool:
	return h.slots.any(func(it: ItemInstance) -> bool: return it != null and it.id == id and it.count > 0)
func _empty_gun(h: WeaponHolder) -> int:
	var it: ItemInstance = h.selected() if _player.state == "ok" and h.active_pouch.is_empty() else null
	var d: ItemDefinition = h.selected_definition() if it != null and it.count <= 0 and h.selected_reserve() <= 0 else null
	return it.serial if d != null and d.kind == ItemDefinition.Kind.GUN and not d.ammo_type.is_empty() else 0

func _make_caption() -> void:
	var layer: CanvasLayer = CanvasLayer.new(); layer.layer = 12; add_child(layer)
	var anchor: CenterContainer = CenterContainer.new(); anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE; layer.add_child(anchor)
	anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); anchor.offset_top = -134; anchor.offset_bottom = -102
	_caption_panel = PanelContainer.new(); _caption_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = BroadcastUI.panel(Color(0.02, 0.054, 0.064, 0.89), Color(0.39, 0.87, 0.85, 0.57))
	style.border_width_left = 2; style.content_margin_left = 9; style.content_margin_right = 10; style.content_margin_top = 3; style.content_margin_bottom = 3
	_caption_panel.add_theme_stylebox_override("panel", style); anchor.add_child(_caption_panel)
	var row: HBoxContainer = HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_theme_constant_override("separation", 10); _caption_panel.add_child(row)
	var cs: Label = Label.new(); cs.text = "WX-03"; BroadcastUI.text(cs, 19, BroadcastUI.CYAN, 0); row.add_child(cs)
	_caption = Label.new(); BroadcastUI.text(_caption, 19, BroadcastUI.AMBER, 0); row.add_child(_caption); _caption_panel.hide()

func _prepare_caption(line: String) -> void:
	_caption_parts.clear(); _caption_ends.clear()
	var font: Font = _caption.get_theme_font("font"); var sz: int = _caption.get_theme_font_size("font_size"); var part: String = ""; var wsum: int = 0
	for w: String in line.split(" ", false):
		var next: String = w if part.is_empty() else part + " " + w
		if not part.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > 370.0:
			_caption_parts.append(part); wsum += part.length(); _caption_ends.append(wsum); part = w
		else: part = next
	if not part.is_empty(): _caption_parts.append(part); wsum += part.length(); _caption_ends.append(wsum)

func _update_caption() -> void:
	var at: float = clampf((_line.y - _line.x - 0.115) / maxf(_line.y - 0.277, 0.01), 0.0, 1.0) * (_caption_ends[_caption_ends.size() - 1] if not _caption_ends.is_empty() else 0)
	for i: int in _caption_parts.size():
		if at <= _caption_ends[i]: _caption.text = _caption_parts[i]; break
	_caption_panel.visible = Settings.dispatch_subtitles
