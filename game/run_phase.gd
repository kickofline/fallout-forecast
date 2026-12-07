class_name RunPhase
extends RefCounted
## Discriminated-union run lifecycle state machine and typed per-peer run stats.

enum State { IDLE, ACTIVE, VICTORY_LOCKED, TAPE_CHOICE, ENDLESS, FINISHED_WON, FINISHED_LOST }

var state: State = State.IDLE
var paused: bool = false
var paused_by: String = ""
var pause_peer: int = 0

func is_active() -> bool:
	match state:
		State.ACTIVE, State.VICTORY_LOCKED, State.TAPE_CHOICE, State.ENDLESS: return true
		State.IDLE, State.FINISHED_WON, State.FINISHED_LOST: return false
	return false

func is_finished() -> bool:
	match state:
		State.FINISHED_WON, State.FINISHED_LOST: return true
		State.IDLE, State.ACTIVE, State.VICTORY_LOCKED, State.TAPE_CHOICE, State.ENDLESS: return false
	return false

func is_victory_locked() -> bool:
	match state:
		State.VICTORY_LOCKED, State.TAPE_CHOICE, State.FINISHED_WON: return true
		State.IDLE, State.ACTIVE, State.ENDLESS, State.FINISHED_LOST: return false
	return false

func set_active(v: bool) -> void:
	state = State.ACTIVE if v and not is_active() else (State.IDLE if not v and is_active() else state)
func set_finished(v: bool) -> void:
	state = State.FINISHED_LOST if v and not is_finished() else (State.IDLE if not v and is_finished() else state)
func set_paused(value: bool, peer: int, who: String) -> void:
	paused = value; pause_peer = peer if value else 0; paused_by = who if value else ""

static func from_tape(choice: bool, is_endless: bool, locked: bool) -> State:
	return State.ENDLESS if is_endless else (State.TAPE_CHOICE if choice else (State.VICTORY_LOCKED if locked else State.ACTIVE))

class PlayerRunStats extends RefCounted:
	var display_name: String = ""
	var kills: int = 0
	var revives: int = 0
	var turned: int = 0
	var cursed: String = ""
	var weapon: String = ""

	func _init(player_name: String = "") -> void:
		display_name = player_name

	func to_wire() -> Dictionary[String, Variant]:
		var out: Dictionary[String, Variant] = {
			"name": display_name, "kills": kills, "revives": revives, "turned": turned, "cursed": cursed,
		}
		if not weapon.is_empty(): out["weapon"] = weapon
		return out
