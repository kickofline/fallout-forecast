class_name WeaponAction
extends RefCounted
## Discriminated-union state machine for mutually exclusive weapon actions + selection state.

enum Kind { IDLE, EQUIPPING, RELOADING, CHARGING, USING, JAMMED }

var kind: Kind = Kind.IDLE
var remaining: float = 0.0
var total: float = 0.0
var serial: int = 0
var started_at: float = 0.0

static func make(next_kind: Kind, duration: float, item_serial: int = 0, clock: float = 0.0) -> WeaponAction:
	var a: WeaponAction = WeaponAction.new()
	a.kind = next_kind
	a.remaining = maxf(duration, 0.0)
	a.total = maxf(duration, 0.01)
	a.serial = item_serial
	a.started_at = clock
	return a

func reset() -> void:
	kind = Kind.IDLE
	remaining = 0.0
	total = 0.0
	serial = 0
	started_at = 0.0

func is_kind(target: Kind) -> bool:
	return kind == target

## Charge progress for CHARGING (clock-based); countdown progress for timed kinds.
func progress(now: float = 0.0) -> float:
	if kind == Kind.IDLE:
		return 0.0
	var done: float = (now - started_at) if kind == Kind.CHARGING else (total - remaining)
	return clampf(done / maxf(total, 0.01), 0.0, 1.0)

## Counts down timed kinds; returns the kind that just finished (IDLE when none did).
func tick(delta: float) -> Kind:
	if kind == Kind.IDLE or kind == Kind.CHARGING:
		return Kind.IDLE
	remaining = maxf(0.0, remaining - delta)
	if remaining > 0.0:
		return Kind.IDLE
	var done: Kind = kind
	reset()
	return done

class Selection extends RefCounted:
	var slot: int = 0
	var pouch: String = ""
	var pending_pouch: String = ""
	var pouch_ack_left: float = 0.0

	func is_pouch() -> bool:
		return not pouch.is_empty()

	func held_pouch() -> String:
		return pending_pouch if pouch_ack_left > 0.0 else pouch
