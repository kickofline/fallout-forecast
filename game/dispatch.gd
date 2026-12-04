extends Node
## Autoload "Dispatch": the squad's radio dispatcher.
##
## Gameplay asks for a radio moment with Dispatch.cue(id, context). For now a
## cue only emits cue_requested and plays a short squelch click: no voice and
## no on-screen text. The planned voiced dispatcher will listen to
## cue_requested (or fill in cue()) and speak the line for each id.
##
## Everything here is local to this client. Cues never cross the network.
##
## Cue ids in use (game/onboarding.gd, first-run training):
## - seek_cover:  first Drizzle, the player is out in the acid rain after the
##                emergency siren. context: {"target": Vector3 nearest cover}
## - cover_ok:    the player reached cover after seek_cover.
## - decon_hint:  the suit dropped below 50% for the first time this run.
##                context: {"target": Vector3 nearest decon shower}
## - puddle_hint: the player stepped into an acid puddle while it rains.

signal cue_requested(id: StringName, context: Dictionary)

const SQUELCH := "radio_squelch"
## The same cue id can't fire twice inside this window (doubled triggers).
const REPEAT_GAP_MS := 600

## Last time each cue fired (msec), and every cue this session, oldest first.
var _last_ms := {}
var history: Array[StringName] = []


func cue(id: StringName, context := {}) -> void:
	if Net.dedicated:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(id, -100000)) < REPEAT_GAP_MS:
		return
	_last_ms[id] = now
	history.append(id)
	Perf.mark("dispatch " + String(id))
	Sound.play(SQUELCH, -14.0, randf_range(0.96, 1.04))
	cue_requested.emit(id, context)
