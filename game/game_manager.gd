extends Node
## Autoload "GameManager": host-authoritative run lifecycle, shared decon, scaling,
## interact/ready/pause/tape RPCs, stats, and replicated spore/arc/blast effects.

signal combat_hit(killed: bool, critical: bool)
signal decon_changed(charges: int)
signal run_finished(won: bool, results: Dictionary)
signal banner(text: String, color: Color, seconds: float)
signal tape_choice_changed
signal global_pause_changed(paused: bool, by: String)
signal ready_changed(ready_count: int, needed: int)

const SporeProjectile := preload("res://enemies/mister/spore_projectile.gd")
const MutationRoll := preload("res://game/mutation_roll.gd")
const CrateManager := preload("res://game/crate_manager.gd")
const SporeCloud := preload("res://enemies/mister/spore_cloud.gd")
const FeatTracker := preload("res://game/feat_tracker.gd")
const ENEMY_COUNT_SCALE: Array[float] = [1.0, 1.0, 1.4, 1.75, 2.1]
const ENEMY_ALIVE_SCALE: Array[float] = [1.0, 1.0, 1.2, 1.4, 1.6]
const ENEMY_HEALTH_SCALE: Array[float] = [1.0, 1.0, 1.05, 1.1, 1.15]
const DECON_CHARGES: Array[int] = [4, 4, 5, 6, 7]
const CLEARING_AMMO_FLOOR: float = 0.5
const GENTLE_FIRST_STORM_DRAIN: float = 0.6
const PLAYER_MUTATIONS := {
	"acid_blood": {"name": "ACID BLOOD", "desc": "Taking health damage splashes burning acid around you", "color": Color(0.62, 1.0, 0.25)},
	"chitin_suit": {"name": "CHITIN SUIT", "desc": "+25 max health and suit drains 35% slower in rain", "color": Color(0.45, 0.92, 0.88)},
	"adrenaline_glands": {"name": "ADRENALINE", "desc": "Move 18% faster and jump 20% higher", "color": Color(1.0, 0.72, 0.25)},
	"bone_piercer": {"name": "BONE PIERCER", "desc": "Headshots deal 2.6x damage and shots pierce +1 enemy", "color": Color(1.0, 0.42, 0.56)},
	"reflex_tendons": {"name": "REFLEX TENDONS", "desc": "Reload 35% faster and fire 20% faster", "color": Color(1.0, 0.88, 0.35)},
	"magnet_hands": {"name": "MAGNET HANDS", "desc": "Pull scrap & pickups from 3x range and gain +25% bonus scrap", "color": Color(0.45, 0.82, 1.0)},
	"voltaic_veins": {"name": "VOLTAIC VEINS", "desc": "Every 4th shot arcs lightning to 2 nearby enemies", "color": Color(0.48, 0.94, 1.0)},
	"vampiric_siphon": {"name": "BIO-SIPHON", "desc": "Every kill restores +5 health and +6% suit integrity", "color": Color(0.96, 0.32, 0.62)},
	"blast_glands": {"name": "VOLATILE ROUNDS", "desc": "+30% blast radius & damage; kills can pop a shockwave", "color": Color(1.0, 0.54, 0.22)},
	"hydro_skin": {"name": "HYDRO-SKIN", "desc": "Rain heals +2.5 HP/s while your suit holds; resists Undertow", "color": Color(0.32, 0.88, 0.74)},
	"hyper_focus": {"name": "PREDATOR EYES", "desc": "ADS cuts spread & recoil sharply and deals +25% damage", "color": Color(0.76, 0.58, 1.0)},
}

var phase: RunPhase = RunPhase.new()
var decon_charges: int = 4
var decon_max: int = 4
var stats: Dictionary[int, RunPhase.PlayerRunStats] = {}
var endless_score: int = 0
var last_results: Dictionary[String, Variant] = {}
var map_id: String = Maps.DEFAULT_ID
var gentle_first_storm: bool = false
var ready_count: int = 0
var mutations: MutationRoll
var crates: CrateManager
var feats: FeatTracker
var _waves_survived: int = 0
var _drafted_wave: int = 0
var _run_id: int = 0
var _run_started_ms: int = 0
var _lose_check: float = 0.0
var _ready_peers: Dictionary[int, bool] = {}
var _volatile_popping: bool = false
var _hazard_seq: int = 0

var run_active: bool:
	get: return phase.is_active()
	set(v): phase.set_active(v)
var finished: bool:
	get: return phase.is_finished()
	set(v): phase.set_finished(v)
var victory_locked: bool:
	get: return phase.is_victory_locked()
var awaiting_tape_choice: bool:
	get: return phase.state == RunPhase.State.TAPE_CHOICE
var endless: bool:
	get: return phase.state == RunPhase.State.ENDLESS
var global_paused: bool:
	get: return phase.paused
	set(v): phase.set_paused(v, 0, "")
var paused_by: String:
	get: return phase.paused_by

func _ready() -> void:
	WeatherManager.phase_changed.connect(_on_phase_changed)
	WeatherManager.lightning_struck.connect(_on_lightning_struck)
	Net.run_peer_loaded.connect(_on_run_peer_loaded)
	Net.roster_changed.connect(_on_roster_changed)
	mutations = MutationRoll.new(); mutations.name = "MutationRoll"; add_child(mutations)
	crates = CrateManager.new(); crates.name = "CrateManager"; add_child(crates)
	feats = FeatTracker.new(); feats.name = "Feats"; add_child(feats)

func _process(delta: float) -> void:
	_lose_check -= delta if run_active and Net.is_host() else 0.0
	if run_active and Net.is_host() and _lose_check <= 0.0:
		_lose_check = 0.5; _check_lose()

# ------------------------------------------------------------------ run & sync
func start_run() -> void:
	if not Net.is_host(): return
	_waves_survived = 0; _drafted_wave = 0; _run_id += 1; _run_started_ms = Time.get_ticks_msec()
	_set_tape_state(false, false, false)
	stats.clear(); mutations.reset_run(); feats.reset_run()
	for p: Player in players(): p.max_health = 100.0; _stat(p)
	decon_max = DECON_CHARGES[player_count()]; _set_decon(decon_max)
	var loot: RunLoot = RunLoot.find(get_tree())
	loot.begin(_run_id); crates.begin_run(); WeatherManager.start_run()
	for peer: int in Net.run_peers: _on_run_peer_loaded(peer); loot.sync_to_peer(peer)

func _on_run_peer_loaded(peer_id: int) -> void:
	if not Net.is_host() or not run_active: return
	_sync_tape_state.rpc_id(peer_id, awaiting_tape_choice, endless, victory_locked)
	WeatherManager.sync_to_peer(peer_id); _sync_decon.rpc_id(peer_id, decon_charges)
	if global_paused: _sync_pause.rpc_id(peer_id, true, paused_by)
	for p: Player in players().filter(func(pl: Player) -> bool: return pl.peer_id() != peer_id):
		p.sync_transform_to_peer(peer_id)
	mutations.sync_to_peer(peer_id); crates.sync_to_peer(peer_id)
	var spawner := _world().get_node_or_null("Enemies") as EnemySpawner
	if spawner != null: spawner.sync_to_peer(peer_id)
	var boss: Node3D = get_tree().get_first_node_in_group("boss") as Node3D
	if boss != null and not victory_locked: _spawn_boss.rpc_id(peer_id, boss.global_position)
	WeatherManager.sync_puddles_to_peer(peer_id)

# ------------------------------------------------------------------ scaling & mutations
func players() -> Array[Node]: return get_tree().get_nodes_in_group("players")
func player_count() -> int: return clampi(players().size(), 1, 4)
func is_solo() -> bool: return player_count() == 1
func has_mutation(id: String) -> bool: return mutations != null and mutations.has(id)
func has_player_mutation(id: String) -> bool: return mutations != null and mutations.has_player(id)
func is_voting() -> bool: return mutations.is_voting()
func _pm(id: String, on: float, off: float = 1.0) -> float: return on if has_player_mutation(id) else off
func enemy_count_scale() -> float: return ENEMY_COUNT_SCALE[player_count()]
func enemy_spawn_scale() -> float: return ENEMY_COUNT_SCALE[player_count()] * (2.0 if has_mutation("swarm") else 1.0)
func enemy_alive_scale() -> float: return ENEMY_ALIVE_SCALE[player_count()] * (2.0 if has_mutation("swarm") else 1.0)
func enemy_health_scale() -> float: return ENEMY_HEALTH_SCALE[player_count()] * (1.0 + clampf(WeatherManager.wave - WeatherManager.FINAL_WAVE, 0.0, 10.0) * 0.08) * (0.5 if has_mutation("swarm") else 1.0)
func enemy_speed_scale() -> float: return (1.0 + clampf((WeatherManager.wave - WeatherManager.FINAL_WAVE) * 0.025, 0.0, 0.42)) * (1.4 if has_mutation("runners") else 1.0)
func headshot_multiplier() -> float: return _pm("bone_piercer", 2.6, 2.0)
func extra_pierce() -> int: return 1 if has_player_mutation("bone_piercer") else 0
func reload_scale() -> float: return _pm("reflex_tendons", 0.65)
func fire_rate_scale() -> float: return _pm("reflex_tendons", 0.8)
func player_speed_scale() -> float: return _pm("adrenaline_glands", 1.18)
func jump_scale() -> float: return _pm("adrenaline_glands", 1.2)
func ammo_pickup_fraction() -> float: return _pm("magnet_hands", 0.6, 0.4)
func pickup_reach() -> float: return _pm("magnet_hands", 5.0, 1.8)
func scrap_pickup_scale() -> float: return _pm("magnet_hands", 1.25)
func bonus_max_health() -> float: return _pm("chitin_suit", 25.0, 0.0)
func ads_damage_scale() -> float: return _pm("hyper_focus", 1.25)
func explosive_damage_scale() -> float: return (1.35 if has_mutation("pressure_front") else 1.0) * _pm("blast_glands", 1.3)
func explosive_knockback_scale() -> float: return 2.0 if has_mutation("pressure_front") else 1.0
func explosive_radius_scale() -> float: return _pm("blast_glands", 1.3)
func suit_drain_scale() -> float: return _pm("chitin_suit", 0.65) * (GENTLE_FIRST_STORM_DRAIN if gentle_first_storm and WeatherManager.wave == 1 and WeatherManager.phase == WeatherManager.Phase.DRIZZLE else 1.0)
func active_player_mutations() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(mutations.player_mutations.filter(func(k: String) -> bool: return PLAYER_MUTATIONS.has(k)).map(func(k: String) -> Dictionary: return PLAYER_MUTATIONS[k]))
	return out
func player_for_peer(peer: int) -> Player:
	var found: Array[Node] = players().filter(func(p: Player) -> bool: return p.peer_id() == peer)
	return found[0] as Player if not found.is_empty() else null

# ------------------------------------------------------------------ global pause
func request_pause(paused: bool) -> void:
	var who: String = Net.local_name if not Net.local_name.is_empty() else "A PLAYER"
	if Net.is_online() and Net.is_host(): set_pause_for_peer(multiplayer.get_unique_id(), paused, who)
	elif Net.is_online(): _request_pause_rpc.rpc_id(1, paused, who)
@rpc("any_peer", "call_remote", "reliable")
func _request_pause_rpc(paused: bool, who: String) -> void:
	if not Net.is_host(): return
	var s: int = multiplayer.get_remote_sender_id()
	set_pause_for_peer(s, paused, str(Net.roster[s]["name"]) if Net.roster.has(s) and Net.roster[s].has("name") else who)
func set_pause_for_peer(peer: int, paused: bool, who: String) -> void:
	phase.set_paused(paused, peer, who); _apply_pause(paused, who); _sync_pause.rpc(paused, who)
func clear_pause() -> void:
	if global_paused: set_pause_for_peer(0, false, "")
func _on_roster_changed() -> void:
	if Net.is_host() and global_paused and phase.pause_peer > 1 and not Net.roster.has(phase.pause_peer): clear_pause()
@rpc("authority", "call_remote", "reliable")
func _sync_pause(paused: bool, who: String) -> void: _apply_pause(paused, who)
func _apply_pause(paused: bool, who: String) -> void:
	phase.set_paused(paused, phase.pause_peer, who)
	get_tree().paused = paused or not MenuState.stack.is_empty()
	global_pause_changed.emit(paused, who)

# ------------------------------------------------------------------ ready up & phases
func needs_draft(wave: int) -> bool: return run_active and wave >= 2 and _drafted_wave < wave
func can_ready_up() -> bool: return run_active and not WeatherManager.hold and WeatherManager.phase_time_left > 3.0 and WeatherManager.phase in [WeatherManager.Phase.CALM, WeatherManager.Phase.CLEARING]
func _skip_empty_roll(wave: int) -> void:
	if Net.is_host() and run_active and WeatherManager.phase == WeatherManager.Phase.MUTATION_ROLL and WeatherManager.wave == wave and mutations.stage.is_empty() and not WeatherManager.hold:
		WeatherManager.next_phase()
func ready_up(thin_peer: int = 0) -> void:
	if Net.is_host(): _mark_ready(thin_peer if thin_peer > 0 else Net.local_id())
	elif can_ready_up(): _request_ready.rpc_id(1)
@rpc("any_peer", "call_remote", "reliable")
func _request_ready() -> void: _mark_ready(multiplayer.get_remote_sender_id())
func remove_ready_peer(peer: int) -> void:
	if _ready_peers.erase(peer) and run_active: _broadcast_ready(_ready_peers.size(), player_count())
func _mark_ready(peer: int) -> void:
	if not Net.is_host() or not can_ready_up(): return
	_ready_peers[peer] = true; _broadcast_ready(_ready_peers.size(), player_count())
	if _ready_peers.size() >= player_count(): _ready_peers.clear(); WeatherManager.skip_wait()
func _broadcast_ready(count: int, needed: int) -> void: Net.rpc_to_all(_ready_changed, [count, needed]); _ready_changed(count, needed)
@rpc("authority", "call_remote", "reliable")
func _ready_changed(count: int, needed: int) -> void: ready_count = count; ready_changed.emit(count, needed)

func _on_phase_changed(wphase: int, wave: int) -> void:
	if Net.is_host() and not _ready_peers.is_empty(): _ready_peers.clear(); _broadcast_ready(0, player_count())
	if not Net.is_host() or not run_active: return
	feats.on_phase(wphase, wave)
	match wphase:
		WeatherManager.Phase.DRIZZLE: crates.start_drizzle()
		WeatherManager.Phase.CALM:
			crates.start_calm()
			if decon_charges < decon_max: _set_decon(decon_charges + 1)
		WeatherManager.Phase.MUTATION_ROLL:
			if needs_draft(wave): _drafted_wave = wave; mutations.begin()
			elif mutations.stage.is_empty(): _skip_empty_roll.call_deferred(wave)
		WeatherManager.Phase.DOWNPOUR:
			if wave == WeatherManager.FINAL_WAVE: spawn_boss()
		WeatherManager.Phase.CLEARING:
			crates.end_wave()
			endless_score += (500 + 100 * (wave - WeatherManager.FINAL_WAVE)) if endless and wave > _waves_survived else 0
			_waves_survived = maxi(_waves_survived, wave)
			show_banner("WAVE %d CLEAR" % wave, BroadcastUI.CYAN, 2.2)
			if not endless: mutations.clear()
			for p: Player in players(): RunLoot.holder(p).top_up_ammo(CLEARING_AMMO_FLOOR); p.on_clearing()

# ------------------------------------------------------------------ interact & decon
func interact(target: Node, player: Node) -> void:
	if Net.is_host(): _do_interact(target as Interactable, player as Player)
	else: _request_interact.rpc_id(1, target.get_path())
@rpc("any_peer", "call_remote", "reliable")
func _request_interact(path: NodePath) -> void:
	_do_interact(get_node_or_null(path) as Interactable, player_for_peer(multiplayer.get_remote_sender_id()) if Net.is_host() else null)
func _do_interact(target: Interactable, player: Player) -> void:
	if target != null and player != null and player.global_position.distance_to(target.global_position) <= target.radius + 1.5 and target.can_interact(player):
		target.interact(player)
func use_decon(node: Node) -> void:
	var p: Player = node as Player
	if p == null or decon_charges <= 0 or p.suit_integrity >= 99.0: return
	p.suit_integrity = 100.0; feats.on_decon(p); _set_decon(decon_charges - 1)
func add_decon_charge(amount: int = 1) -> void: _set_decon(decon_charges + amount)
func _set_decon(value: int) -> void: _sync_decon(maxi(value, 0)); Net.rpc_to_all(_sync_decon, [decon_charges])
@rpc("authority", "call_remote", "reliable")
func _sync_decon(value: int) -> void: decon_charges = value; decon_changed.emit(value)

# ------------------------------------------------------------------ stats & mutation procs
func _stat(player: Player) -> RunPhase.PlayerRunStats:
	var peer: int = player.peer_id()
	if not stats.has(peer):
		stats[peer] = RunPhase.PlayerRunStats.new(player.display_name if not player.display_name.is_empty() else "Player %d" % peer)
	return stats[peer]

func record_kill(source: Node, at: Vector3 = Vector3.INF, elite: bool = false, _miniboss: bool = false) -> void:
	var p: Player = source as Player
	if not Net.is_host() or p == null: return
	_stat(p).kills += 1; endless_score += (250 if elite else 100) if endless else 0
	var sip: float = 1.0 if has_player_mutation("vampiric_siphon") else 0.0
	p.heal(5.0 * sip); p.suit_integrity = minf(100.0, p.suit_integrity + 6.0 * sip)
	if has_player_mutation("blast_glands") and at != Vector3.INF and not _volatile_popping and randf() < 0.25: _pop_volatile(p, at)

func _pop_volatile(p: Player, at: Vector3) -> void:
	_volatile_popping = true
	var r: float = 3.8 * explosive_radius_scale(); var dmg: float = 35.0 * explosive_damage_scale()
	for e: EnemyBase in get_tree().get_nodes_in_group("enemies").filter(func(x: EnemyBase) -> bool: return x.health > 0.0 and x.global_position.distance_to(at) <= r):
		e.take_blast(dmg, p, at, Vector3(e.global_position.x - at.x, 0.0, e.global_position.z - at.z).normalized() * 6.0 * explosive_knockback_scale())
	broadcast_blast(at + Vector3.UP * 0.6, r * 0.35, Color(1.0, 0.54, 0.22, 0.85)); _volatile_popping = false

func _nearest_enemy(at: Vector3, max_dist: float, exclude: Array[EnemyBase], flat: bool) -> EnemyBase:
	var best: EnemyBase = null; var best_d: float = max_dist
	for e: EnemyBase in get_tree().get_nodes_in_group("enemies"):
		var delta: Vector3 = e.global_position - at
		var d: float = Vector2(delta.x, delta.z).length() if flat else delta.length()
		if e.health > 0.0 and e not in exclude and d < best_d: best_d = d; best = e
	return best

func _on_lightning_struck(position: Vector3, _seed: int) -> void:
	var cur: EnemyBase = _nearest_enemy(position, 20.0, [], true) if Net.is_host() and run_active and has_mutation("conductors") else null
	var hit: Array[EnemyBase] = []; var points: Array[Vector3] = [position + Vector3.UP * 10.0]
	while cur != null and cur.health > 0.0 and hit.size() < 4:
		hit.append(cur); var c: Vector3 = cur.global_position + Vector3.UP; points.append(c)
		cur.reveal(3.0); cur.stagger(0.45); cur.take_damage(35.0, null); cur = _nearest_enemy(c, 11.0, hit, false)
	broadcast_arc(points, Color(0.45, 0.95, 1.0))

func record_revive(reviver: Node, revived: Node = null) -> void:
	var p: Player = reviver as Player
	if Net.is_host() and p != null: _stat(p).revives += 1; feats.on_revive(p, revived)
func record_turned(player: Node) -> void:
	var p: Player = player as Player
	if Net.is_host() and p != null: _stat(p).turned += 1; feats.on_turned(p)
func record_cursed(player: Node, weapon_name: String) -> void:
	var p: Player = player as Player
	if Net.is_host() and p != null: _stat(p).cursed = weapon_name
func achievement_event(event: String, player: Node, value: int = 0) -> void:
	if Net.is_host(): feats.on_event(event, player, value)

# ------------------------------------------------------------------ boss, tape choice & finish
func spawn_boss() -> void:
	var anchor: Node3D = get_tree().get_first_node_in_group("boss_anchor") as Node3D
	if not Net.is_host() or victory_locked or anchor == null or not _spawn_boss_node(anchor.global_position): return
	Net.rpc_to_run(_spawn_boss, [anchor.global_position])
	WeatherManager.hold = true; WeatherManager.set_intensity_override(1.0)
	show_banner("CUMULUS", Color(0.561, 0.839, 0.353), 2.2)

func _spawn_boss_node(at: Vector3) -> bool:
	var spawner: Node3D = _world().get_node_or_null("Enemies") as Node3D
	if spawner == null or not get_tree().get_nodes_in_group("boss").is_empty(): return false
	Perf.mark("spawn boss cumulus")
	var boss: Node3D = (load("res://enemies/boss/boss_cumulus.tscn") as PackedScene).instantiate() as Node3D
	boss.name = "BossCumulus"; boss.position = spawner.to_local(at); spawner.add_child(boss, true); return true

@rpc("authority", "call_remote", "reliable")
func _spawn_boss(at: Vector3) -> void: _spawn_boss_node(at)

func boss_defeated() -> void:
	if not Net.is_host() or victory_locked or finished or endless: return
	_waves_survived = WeatherManager.FINAL_WAVE; feats.on_boss_defeated()
	_set_tape_state(false, false, true); WeatherManager.set_intensity_override(0.0); WeatherManager.hold = true
	show_banner("STORM CLEARED", Color(0.4, 1.0, 0.6), 2.5)
	for enemy: EnemyBase in get_tree().get_nodes_in_group("enemies"): enemy.take_damage(99999.0, null)
	var run: int = _run_id
	get_tree().create_timer(2.6, false).timeout.connect(func() -> void:
		if run == _run_id and run_active: _set_tape_state(true, false, true))

func tape_decider() -> int: return 1 if Net.roster.has(1) or not Net.is_online() else (0 if Net.roster.is_empty() else int(Net.roster.keys()[0]))
func choose_tape(keep_playing: bool) -> void:
	if awaiting_tape_choice and Net.is_host(): _apply_tape_choice(1, keep_playing)
	elif awaiting_tape_choice and multiplayer.get_unique_id() == tape_decider(): _request_tape_choice.rpc_id(1, keep_playing)
@rpc("any_peer", "call_remote", "reliable")
func _request_tape_choice(keep_playing: bool) -> void: _apply_tape_choice(multiplayer.get_remote_sender_id(), keep_playing)
func _apply_tape_choice(peer: int, keep_playing: bool) -> void:
	if not Net.is_host() or not awaiting_tape_choice or peer != tape_decider(): return
	feats.on_tape_choice(keep_playing)
	if not keep_playing: _set_tape_state(false, false, true); finish(true); return
	for p: Player in players(): p.on_clearing(); p.revive(null)
	endless_score = 0; _set_tape_state(false, true, false)
	WeatherManager.hold = false; WeatherManager.set_intensity_override(-1.0)
	WeatherManager.set_phase(WeatherManager.Phase.CALM, WeatherManager.FINAL_WAVE + 1)
func _set_tape_state(choice: bool, is_endless: bool, locked: bool) -> void:
	Net.rpc_to_all(_sync_tape_state, [choice, is_endless, locked]); _sync_tape_state(choice, is_endless, locked)
@rpc("authority", "call_remote", "reliable")
func _sync_tape_state(choice: bool, is_endless: bool, locked: bool) -> void:
	var was_choice: bool = awaiting_tape_choice
	phase.state = RunPhase.from_tape(choice, is_endless, locked); endless_score = endless_score if endless else 0
	if was_choice != awaiting_tape_choice: tape_choice_changed.emit()

func _check_lose() -> void:
	var all: Array[Node] = players()
	if not victory_locked and not all.is_empty() and not all.any(func(p: Player) -> bool: return p.state == "ok" or (p.state == "downed" and p.can_self_revive())):
		finish(false)

## Deep-copies typed Arrays/Dictionaries into untyped ones so RPC payloads carry no container type headers.
static func plain(value: Variant) -> Variant:
	if value is Array:
		var out := []
		for item: Variant in value: out.append(plain(item))
		return out
	if value is Dictionary:
		var map := {}
		for key: Variant in value: map[plain(key)] = plain(value[key])
		return map
	return value

func finish(won: bool) -> void:
	if finished or not Net.is_host(): return
	feats.on_finish()
	var was_endless: bool = endless
	phase.state = RunPhase.State.FINISHED_WON if won else RunPhase.State.FINISHED_LOST
	for p: Player in players():
		var w: WeaponData = RunLoot.holder(p).selected_weapon()
		_stat(p).weapon = w.display_name if w != null else _stat(p).weapon
	var rows: Dictionary[int, Dictionary] = {}
	for peer: int in stats: rows[peer] = stats[peer].to_wire()
	var squad: Array[String] = []
	squad.assign(mutations.player_mutations.filter(func(k: String) -> bool: return PLAYER_MUTATIONS.has(k)).map(func(k: String) -> String: return str(PLAYER_MUTATIONS[k]["name"])))
	var results: Dictionary[String, Variant] = {
		"won": won, "map_id": map_id, "waves": _waves_survived, "wave_reached": WeatherManager.wave,
		"endless": was_endless, "endless_score": endless_score,
		"seconds": int((Time.get_ticks_msec() - _run_started_ms) / 1000.0) if _run_started_ms > 0 else 0,
		"squad_mutations": squad, "players": rows,
	}
	var wire := plain(results) as Dictionary
	Net.rpc_to_all(_finish, [won, wire]); _finish(won, wire)

@rpc("authority", "call_remote", "reliable")
func _finish(won: bool, results: Dictionary) -> void:
	phase.state = RunPhase.State.FINISHED_WON if won else RunPhase.State.FINISHED_LOST
	last_results.assign(results); run_finished.emit(won, results)

# ------------------------------------------------------------------ shared effects
func broadcast_arc(points: Array, color: Color) -> void:
	if points.size() >= 2: Net.rpc_to_all(_draw_arc, [points, color]); _draw_arc(points, color)
@rpc("authority", "call_remote", "unreliable")
func _draw_arc(points: Array, color: Color) -> void:
	var world: Node = _world()
	if Net.dedicated or points.size() < 2 or world == null: return
	for i: int in range(points.size() - 1): ShotFX.tracer(world, points[i], points[i + 1], color); ShotFX.sparks(world, points[i + 1], Vector3.UP, 4)
	ShotFX.flash(world, points[points.size() - 1], color, 5.0, 0.08); Sound.play_at("dome_deploy", points[0], -14.0, 1.8)

func broadcast_blast(at: Vector3, size: float, color: Color) -> void: Net.rpc_to_all(_draw_blast, [at, size, color]); _draw_blast(at, size, color)
@rpc("authority", "call_remote", "unreliable")
func _draw_blast(at: Vector3, size: float, color: Color) -> void:
	var world: Node = _world()
	if Net.dedicated or world == null: return
	ShotFX.puff(world, at, color, size, 0.35); ShotFX.sparks(world, at, Vector3.UP, 8)
	ShotFX.flash(world, at, color, 6.0, 0.1); Sound.play_at("explosion", at, -12.0, 1.35)

func spawn_spore(from: Vector3, to: Vector3, flight: float, damage_per_second: float, acid: bool = false, source: Node = null, cloudburst: bool = false) -> void:
	_hazard_seq += 1; Net.rpc_to_run(_spawn_spore, [_hazard_seq, from, to, flight, damage_per_second, acid, cloudburst])
	_make_spore(_hazard_seq, from, to, flight, damage_per_second, acid, source, cloudburst)
@rpc("authority", "call_remote", "reliable")
func _spawn_spore(id: int, from: Vector3, to: Vector3, flight: float, damage_per_second: float, acid: bool, cloudburst: bool) -> void:
	_make_spore(id, from, to, flight, damage_per_second, acid, null, cloudburst)
func _make_spore(id: int, from: Vector3, to: Vector3, flight: float, damage_per_second: float, acid: bool, source: Node, cloudburst: bool) -> void:
	var world: Node = _world()
	if world == null: return
	var spore: SporeProjectile = SporeProjectile.new()
	spore.damage_per_second = damage_per_second; spore.acid = acid; spore.hazard_id = id; spore.source = source; spore.cloudburst = cloudburst
	world.add_child(spore); spore.launch(from, to, flight)

func spawn_cloud(at: Vector3, damage_per_second: float, radius: float = 2.5) -> void:
	_hazard_seq += 1; Net.rpc_to_run(_spawn_cloud, [_hazard_seq, at, damage_per_second, radius]); _spawn_cloud(_hazard_seq, at, damage_per_second, radius)
@rpc("authority", "call_remote", "reliable")
func _spawn_cloud(id: int, at: Vector3, damage_per_second: float, radius: float) -> void:
	var world: Node = _world()
	if world != null: SporeCloud.spawn(world, at, false, radius, 4.0, damage_per_second, null, id)

func disperse_cloud(cloud: Node) -> void:
	var sc: SporeCloud = cloud as SporeCloud
	if sc != null: Net.rpc_to_run(_disperse_cloud, [sc.hazard_id]); sc.queue_free()
@rpc("authority", "call_remote", "reliable")
func _disperse_cloud(id: int) -> void:
	var hits: Array[Node] = get_tree().get_nodes_in_group("spore_clouds").filter(func(c: SporeCloud) -> bool: return c.has_hazard_id(id))
	if not hits.is_empty(): hits[0].queue_free()

func show_banner(text: String, color: Color, seconds: float = 3.0) -> void: Net.rpc_to_all(_banner, [text, color, seconds]); _banner(text, color, seconds)
@rpc("authority", "call_remote", "reliable")
func _banner(text: String, color: Color, seconds: float) -> void: banner.emit(text, color, seconds)
func _world() -> Node:
	var scene: Node = get_tree().current_scene
	return scene if scene != null else get_tree().root.get_child(get_tree().root.get_child_count() - 1)
