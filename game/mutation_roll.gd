extends Node
## Child of GameManager: the Mutation Draft. After a wave 2+ Calm, WeatherManager
## enters Phase.MUTATION_ROLL and the draft holds it. The host rolls the wave's
## forecast ENEMY mutation and deals three PLAYER cards; everyone votes 1/2/3
## (D-pad on a controller). Solo resolves at once; in a session the host tallies
## one vote per peer until all have voted or DRAFT_TIME runs out (most votes wins,
## ties at random). The enemy mutation lasts until Clearing, the player pick for
## the run. The host owns deck, timer and tally and broadcasts every step.
signal cards_dealt(enemy: String, cards: Array)
signal votes_changed(counts: Array)
signal vote_cast(index: int)
signal draft_resolved(index: int)
signal mutations_changed(active: Array)
signal player_mutations_changed(active: Array)
const DRAFT_TIME := 14.0
const RESULT_TIME := 2.2
var table: MutationTable
## Enemy mutations for the current wave (cleared at Clearing).
var active: Array[String] = []
## Player mutations for the current run; the latest draft's grant.
var player_mutations: Array[String] = []
var last_player_mutations: Array[String] = []
## "" | "voting" | "result"
var stage: String = ""
var enemy_pick: String = ""
## Wire: the dealt player mutation ids and their vote counts.
var cards: Array = []
var vote_counts: Array = [0, 0, 0]
var local_pick: int = -1
var time_left: float = 0.0
var _votes: Dictionary[int, int] = {}  # host: peer -> card index
func _ready() -> void: table = load("res://game/mutation_table.tres")
func _process(delta: float) -> void:
	if stage == "": return
	time_left = maxf(0.0, time_left - delta)
	if stage == "voting": _local_input()
	if stage == "result" and time_left <= 0.0:
		# Every peer lifts its own hold; the host moves on into Drizzle.
		stage = ""; WeatherManager.hold = false
		if Net.is_host() and WeatherManager.phase == WeatherManager.Phase.MUTATION_ROLL: WeatherManager.next_phase()
	elif stage == "voting" and time_left <= 0.0 and Net.is_host():
		_resolve()

# ------------------------------------------------------------------ deal & vote
func begin() -> void:
	if not Net.is_host(): return
	var forecast := WeatherManager.wave_modifier()
	var enemy: String = WeatherManager.WavePlan.FORECAST_MUTATION.get(forecast, "")
	var dealt: Array = WeatherManager.WavePlan.DRAFT_COUNTERS.get(forecast, []).filter(func(id: String) -> bool: return not player_mutations.has(id))
	dealt.append_array(_pick_player_mutations(3 - dealt.size(), dealt))
	_deal_rpc(enemy, dealt)
	Net.rpc_to_all(_deal_rpc, [enemy, dealt])
@rpc("authority", "call_remote", "reliable") func _deal_rpc(enemy: String, dealt: Array) -> void:
	WeatherManager.hold = true
	enemy_pick = enemy; cards = dealt; stage = "voting"; vote_counts = [0, 0, 0]; local_pick = -1; _votes.clear()
	# Nothing left to draft (every player mutation owned): just apply the enemy.
	time_left = DRAFT_TIME if not cards.is_empty() else 1.5
	cards_dealt.emit(enemy_pick, cards); votes_changed.emit(vote_counts)
func is_voting() -> bool: return stage == "voting"
## One pick per player per draft; it can change until the draft resolves.
func vote(index: int) -> bool:
	if stage != "voting" or index < 0 or index >= cards.size() or local_pick == index: return false
	local_pick = index
	vote_cast.emit(index)
	if Net.is_host(): _count_vote(multiplayer.get_unique_id() if Net.is_online() else 1, index)
	else: _request_vote.rpc_id(1, index)
	return true
@rpc("any_peer", "call_remote", "reliable") func _request_vote(index: int) -> void:
	if Net.is_host() and stage == "voting": _count_vote(multiplayer.get_remote_sender_id(), clampi(index, 0, cards.size() - 1))
func vote_for_peer(peer: int, index: int) -> void:
	if Net.is_host() and stage == "voting" and index >= 0 and index < cards.size(): _count_vote(peer, index)
func remove_vote(peer: int) -> void:
	if _votes.erase(peer) and stage == "voting": _update_votes()
func _count_vote(peer_id: int, index: int) -> void: _votes[peer_id] = index; _update_votes()
func _update_votes() -> void:
	vote_counts = [0, 0, 0]
	for peer: int in _votes: vote_counts[_votes[peer]] += 1
	votes_changed.emit(vote_counts)
	Net.rpc_to_all(_votes_rpc, [vote_counts])
	# Everyone has picked: resolve after a beat so the last pick shows.
	if _votes.size() >= GameManager.player_count(): time_left = minf(time_left, 0.6)
@rpc("authority", "call_remote", "reliable") func _votes_rpc(counts: Array) -> void: vote_counts = counts; votes_changed.emit(vote_counts)
func _local_input() -> void:
	if Net.dedicated or get_tree().paused or not MenuState.stack.is_empty() or get_tree().get_first_node_in_group("mutation_draft_ui") != null: return
	for i: int in cards.size():
		if Input.is_action_just_pressed("weapon_%d" % (i + 1)): vote(i); return
	if not Settings.using_gamepad: return
	for i: int in 3:
		if Input.is_action_just_pressed(["ui_left", "ui_up", "ui_right"][i]): vote(i); return
func _resolve() -> void:
	var top: Array[int] = []
	var best := -1
	for i: int in cards.size():
		if vote_counts[i] > best: best = vote_counts[i]; top.clear()
		if vote_counts[i] == best: top.append(i)
	var pick: int = top[RNG.rng.randi_range(0, top.size() - 1)] if not top.is_empty() else -1
	var enemy_list: Array = active.duplicate() if GameManager.endless else []
	if not enemy_pick.is_empty() and enemy_pick not in enemy_list: enemy_list.append(enemy_pick)
	var granted: Array = [cards[pick]] if pick >= 0 and not player_mutations.has(cards[pick]) else []
	var updated: Array[String] = player_mutations.duplicate()
	if not granted.is_empty():
		updated.append(str(granted[0]))
	_apply_player_grant_effects(granted)
	_result_rpc(pick, enemy_list, updated, granted)
	Net.rpc_to_all(_result_rpc, [pick, enemy_list, updated, granted])
## Clients apply the result quietly, like the host: the draft strip already showed both picks.
@rpc("authority", "call_remote", "reliable") func _result_rpc(pick: int, enemy_list: Array, player_list: Array, granted: Array) -> void:
	Perf.mark("mutation apply enemy=%s squad=%s" % [enemy_pick, str(granted[0]) if not granted.is_empty() else "none"])
	stage = "result"; time_left = RESULT_TIME
	active.assign(enemy_list); player_mutations.assign(player_list); last_player_mutations.assign(granted)
	draft_resolved.emit(pick); mutations_changed.emit(active); player_mutations_changed.emit(player_mutations)

# ------------------------------------------------------------------ run scope
## Clear wave-scoped enemy mutations (at Clearing). Player mutations persist.
func clear() -> void:
	if Net.is_host(): _clear_rpc(); Net.rpc_to_all(_clear_rpc)
@rpc("authority", "call_remote", "reliable") func _clear_rpc() -> void:
	if stage != "": WeatherManager.hold = false
	active.clear(); stage = ""; cards.clear()
	mutations_changed.emit(active)
## Clear enemy and player mutations when starting or resetting a run.
func reset_run() -> void:
	if Net.is_host(): _reset_run_rpc(); Net.rpc_to_all(_reset_run_rpc)
@rpc("authority", "call_remote", "reliable") func _reset_run_rpc() -> void:
	last_player_mutations.clear(); cards.clear(); stage = ""
	_sync_active([], [])
## Late joiner: the mutations in play and any open draft.
func sync_to_peer(peer_id: int) -> void:
	if not Net.is_host(): return
	_sync_active.rpc_id(peer_id, active, player_mutations)
	if stage == "voting": _deal_rpc.rpc_id(peer_id, enemy_pick, cards)
@rpc("authority", "call_remote", "reliable") func _sync_active(enemy_list: Array, player_list: Array) -> void:
	active.assign(enemy_list); player_mutations.assign(player_list)
	mutations_changed.emit(active); player_mutations_changed.emit(player_mutations)
func has(id: String) -> bool: return active.has(id)
func has_player(id: String) -> bool: return player_mutations.has(id)

# ------------------------------------------------------------------ dev helpers
## Dev: activate one enemy mutation immediately.
func force_enemy_mutation(id: String) -> void:
	var entry := table.get_entry(id)
	if not Net.is_host() or entry == null: return
	if not active.has(id): active.append(id)
	Net.rpc_to_all(_sync_active, [active, player_mutations])
	mutations_changed.emit(active)
	GameManager.show_banner(entry.display_name.to_upper(), entry.color, 2.5)
## Dev: add one unowned player mutation.
func grant_random_player_mutation() -> String:
	var picked := _pick_player_mutations(1 if Net.is_host() else 0)
	if picked.is_empty(): return ""
	player_mutations.append(picked[0]); last_player_mutations.assign(picked)
	_apply_player_grant_effects(picked)
	Net.rpc_to_all(_sync_active, [active, player_mutations])
	player_mutations_changed.emit(player_mutations)
	var info: Dictionary = GameManager.PLAYER_MUTATIONS[picked[0]]
	GameManager.show_banner(str(info.name).to_upper(), info.color, 2.6)
	return picked[0]
func _pick_player_mutations(count: int, exclude: Array = []) -> Array[String]:
	var pool: Array[String] = []
	for id: String in GameManager.PLAYER_MUTATIONS:
		if not player_mutations.has(id) and id not in exclude: pool.append(id)
	var picked: Array[String] = []
	while picked.size() < count and not pool.is_empty(): picked.append(pool.pop_at(RNG.rng.randi_range(0, pool.size() - 1)))
	return picked
func _apply_player_grant_effects(granted: Array) -> void:
	if Net.is_host() and "chitin_suit" in granted:
		for p: Player in GameManager.players(): p.apply_max_health_bonus(25.0)
