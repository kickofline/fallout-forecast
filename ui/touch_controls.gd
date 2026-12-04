extends Control
## Touch controls. Each touch index keeps its role until lift/cancel, even if
## it crosses another pad.
##
## Both layouts speak the same visor language: small PAUSE and BAG keys plus a
## contextual READY/SKIP pill top-left, a floating move stick under the left
## thumb, a big FIRE orb at the right thumb's rest with AIM, JUMP, RELOAD,
## CROUCH and the contextual USE fanned on arcs around it, and the HUD hotbar
## itself tappable (slots select, belt pouches ready like Q/F).
##
## Bars (`TouchInput.bars`): the web shell draws the stick and buttons as HTML
## on the black side bars, outside Godot's clipped content rect; this node
## polls that input each frame and mirrors the button set back to the shell.
## Touches on the game view itself tap the hotbar or look.
## Overlay: near-4:3 screens get the same controls drawn over the game.

const LOOK_DEADZONE := 6.0
const MAX_LOOK_STEP := 80.0
const HELD_ACTIONS := [&"fire", &"aim", &"reload", &"interact", &"jump", &"crouch"]
## The arc around FIRE, in order of thumb priority.
const ARC := [&"aim", &"jump", &"reload", &"crouch", &"interact"]
const TAP_ACTIONS := [&"pause", &"loadout", &"ready_up"]
const BAR_BUTTONS := [&"pause", &"loadout", &"ready_up", &"fire", &"aim", &"reload", &"interact", &"jump", &"crouch"]
## Overlay sizes in CSS px.
const KEY := 44.0
const PILL := Vector2(112.0, 44.0)
const ORB := 46.0
const ORB_GAP := 7.0

var pause_menu: CanvasLayer
var inventory: InventoryMenu
var starter_picker: Control
var hotbar: ItemHotbar

var _contacts: Dictionary = {}
var _start_pos: Dictionary = {}
var _last_pos: Dictionary = {}
var _look_dragging: Dictionary = {}
var _actions: Dictionary = {}
var _pending_releases: Array[StringName] = []
## Overlay geometry in CSS px: taps are rects, held actions are circles
## (Vector3 centre x, centre y, radius).
var _keys: Dictionary = {}
var _orbs: Dictionary = {}
var _player: Player
var _player_state := ""
var _active := false
var _stick_radius := 50.0
var _stick_home := Vector2.ZERO
var _stick_center := Vector2.ZERO
var _stick_tip := Vector2.ZERO
var _unit := 1.0
var _bar_hud: Dictionary = {}
## WeatherManager phase/time stamp of the local ready vote, for the pill.
var _ready_sent := -1


func _ready() -> void:
	# Read side-bar input before the player moves or the weapon samples fire.
	process_priority = -100
	process_physics_priority = -100
	TouchInput.interrupted.connect(_cancel_contacts)
	TouchInput.layout_changed.connect(_layout)
	resized.connect(_layout)
	TouchInput.set_run_visible(true)
	_layout()
	hide()


func _exit_tree() -> void:
	_cancel_contacts()
	TouchInput.set_gameplay_active(false)
	TouchInput.set_run_visible(false)


func _view_size() -> Vector2:
	var rect_size := get_viewport_rect().size
	return rect_size if rect_size.x > 0.0 and rect_size.y > 0.0 else size


func _css(at: Vector2) -> Vector2:
	return at / maxf(_unit, 0.001)


func _layout() -> void:
	var view_size := _view_size()
	_unit = TouchInput.units_per_css_pixel()
	var w := view_size.x / maxf(_unit, 0.001)
	var h := view_size.y / maxf(_unit, 0.001)
	_keys = {
		&"pause": Rect2(8.0, 8.0, KEY, KEY),
		&"loadout": Rect2(14.0 + KEY, 8.0, KEY, KEY),
		&"ready_up": Rect2(8.0, 16.0 + KEY, PILL.x, PILL.y),
	}
	# The hotbar band (centred along the bottom) is off limits to the arc.
	var hot := Rect2()
	if hotbar != null:
		var hot_units := ItemHotbar.touch_band(view_size, _unit)
		hot = Rect2(_css(hot_units.position), _css(hot_units.size)).grow(ORB_GAP)
	var fire_d := clampf(w * 0.12, 66.0, 96.0)
	var fire := Vector2(w - 10.0 - fire_d * 0.5, h - 14.0 - fire_d * 0.5)
	if _circle_hits_rect(fire, fire_d * 0.5, hot):
		fire.y = hot.position.y - fire_d * 0.5
	_orbs = {&"fire": Vector3(fire.x, fire.y, fire_d * 0.5)}
	var queue := ARC.duplicate()
	var radius := fire_d * 0.5 + ORB * 0.5 + ORB_GAP
	var margin := ORB * 0.5 + 4.0
	while not queue.is_empty() and radius < h:
		var best := Vector2(-1.0, 0.0)
		var run := Vector2(-1.0, 0.0)
		var a := PI * 1.35
		while a >= -PI * 0.35:
			var at := fire + Vector2(cos(a), -sin(a)) * radius
			var ok := at.x >= w * 0.56 and at.x <= w - margin and at.y >= KEY + 20.0 and at.y <= h - margin \
				and not _circle_hits_rect(at, ORB * 0.5, hot)
			if ok:
				if run.x < 0.0:
					run = Vector2(a, a)
				run.y = a
				if best.x < 0.0 or run.x - run.y > best.x - best.y:
					best = run
			else:
				run = Vector2(-1.0, 0.0)
			a -= deg_to_rad(1.0)
		if best.x >= 0.0:
			var spacing := 2.0 * asin(minf(1.0, (ORB + ORB_GAP) / (2.0 * radius)))
			var span := best.x - best.y
			var count := mini(queue.size(), floori(span / spacing + 0.000001) + 1)
			var pitch := minf(span / float(count - 1), spacing * 1.5) if count > 1 else 0.0
			var start := (best.x + best.y) * 0.5 + pitch * float(count - 1) * 0.5
			for i in count:
				var angle := start - pitch * float(i)
				var at := fire + Vector2(cos(angle), -sin(angle)) * radius
				_orbs[queue[i]] = Vector3(at.x, at.y, ORB * (0.54 if queue[i] == &"interact" else 0.5))
			queue = queue.slice(count)
		radius += ORB + ORB_GAP
	_stick_radius = clampf(w * 0.075, 40.0, 60.0)
	var prev_home := _stick_home
	var band_top := hot.position.y if hot.has_area() else h
	_stick_home = Vector2(_stick_radius + 26.0, minf(h - _stick_radius - 26.0, band_top + 28.0 - _stick_radius)) * _unit
	# Publish how far up both clusters reach so the HUD can lift the ammo
	# readout and vitals above them (this layout is idempotent).
	var reach := 0.0
	for orb: Vector3 in _orbs.values():
		reach = maxf(reach, h - (orb.y - orb.z))
	var stick_reach := h - _stick_home.y / _unit + _stick_radius
	if not is_equal_approx(reach, TouchInput.overlay_reach) or not is_equal_approx(stick_reach, TouchInput.overlay_stick_reach):
		TouchInput.overlay_reach = reach
		TouchInput.overlay_stick_reach = stick_reach
		TouchInput.layout_changed.emit.call_deferred()
	if not _has_role(&"move") or _stick_center.is_equal_approx(prev_home):
		_stick_center = _stick_home
		_stick_tip = _stick_home
	queue_redraw()


static func _circle_hits_rect(center: Vector2, r: float, rect: Rect2) -> bool:
	if not rect.has_area():
		return false
	var nearest := Vector2(clampf(center.x, rect.position.x, rect.end.x), clampf(center.y, rect.position.y, rect.end.y))
	return nearest.distance_to(center) < r


func _refresh() -> bool:
	var player := get_tree().get_first_node_in_group("local_player") as Player
	var state := player.state if player else ""
	if player != _player or state != _player_state:
		_cancel_contacts()
		_player = player
		_player_state = state
	var muts_busy: bool = GameManager.mutations != null and str(GameManager.mutations.get("stage")) != ""
	var active: bool = TouchInput.enabled and TouchInput.landscape and TouchInput.foreground and is_instance_valid(_player) \
		and GameManager.run_active and not GameManager.finished and Net.can_send_run_rpc() \
		and not get_tree().paused and not InventoryMenu.blocks_gameplay_actions() \
		and not (starter_picker != null and starter_picker.visible) and not GameManager.is_voting() \
		and not muts_busy and not GameManager.awaiting_tape_choice
	if active != _active:
		_active = active
		visible = active
	TouchInput.set_gameplay_active(active)
	return active


func _bars() -> bool:
	return TouchInput.bars and TouchInput.landscape


func _physics_process(_delta: float) -> void:
	if _active and _bars():
		_poll_bars()


func _process(_delta: float) -> void:
	var active := _refresh()
	if _bars():
		_push_bar_hud(active)
	else:
		_bar_hud = {}
	if not active:
		return
	if _bars():
		_poll_bars()
	for action in _pending_releases.duplicate():
		if _action_sampled(action):
			_release_action(action)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag) or not _refresh():
		return
	if _player_state == "out" and event is InputEventScreenTouch and not _contacts.has(event.index):
		var hit: Variant = _target(event.position)
		if hit is int and hit == -1:
			return
	get_viewport().set_input_as_handled()
	if event is InputEventScreenDrag:
		var role: Variant = _contacts.get(event.index)
		if role is StringName:
			if role == &"move":
				_move_stick(event.position)
			elif role == &"look":
				_drag_look(event.index, event.position)
			elif role == &"fire":
				if _has_role(&"look"):
					# Keep live anchor fresh for zero-jump handoff when look lifts.
					_start_pos[event.index] = event.position
					_last_pos[event.index] = event.position
					_look_dragging[event.index] = false
				else:
					_drag_look(event.index, event.position)
		return
	if event.is_canceled():
		_end_contact(event.index, event.position, true)
	elif event.pressed:
		Settings.using_gamepad = false
		_begin_contact(event.index, event.position)
	else:
		_end_contact(event.index, event.position)


func _button_visible(action: StringName) -> bool:
	match action:
		&"aim":
			return _player_state == "ok"
		&"pause":
			return true
		&"loadout":
			return InventoryMenu.can_open()
		&"ready_up":
			return _player_state == "ok" and GameManager.can_ready_up()
		&"interact":
			# Contextual: only while something is in reach (or still held).
			return _player_state in ["ok", "downed"] and is_instance_valid(_player) \
				and (not _player.interact_prompt.is_empty() or _actions.has(&"interact"))
		&"fire", &"jump":
			return _player_state in ["ok", "turned"]
		_:
			return _player_state == "ok"


## What sits under a touch: a tap/held action name, a hotbar cell index, or -1.
func _target(at: Vector2, pad := 4.0) -> Variant:
	if not _bars():
		var at_css := _css(at)
		for action: StringName in _keys:
			var box: Rect2 = _keys[action]
			if _button_visible(action) and box.grow(pad).has_point(at_css):
				return action
		for action: StringName in _orbs:
			var orb: Vector3 = _orbs[action]
			if _button_visible(action) and Vector2(orb.x, orb.y).distance_to(at_css) <= orb.z + pad:
				return action
	return hotbar.touch_cell_at(at) if hotbar != null and _player_state == "ok" else -1


func _drag_look(index: int, at: Vector2) -> void:
	if not bool(_look_dragging.get(index, false)):
		var start_at: Vector2 = _start_pos.get(index, at)
		_last_pos[index] = at
		if at.distance_to(start_at) < LOOK_DEADZONE * _unit:
			return
		_look_dragging[index] = true
		return
	var prev_at: Vector2 = _last_pos.get(index, at)
	_last_pos[index] = at
	var css_delta := _css(at - prev_at).limit_length(MAX_LOOK_STEP)
	if css_delta != Vector2.ZERO and is_instance_valid(_player):
		_player.touch_look(css_delta)


func _begin_contact(index: int, at: Vector2) -> void:
	if _contacts.has(index):
		_end_contact(index, at)
	var view_size := _view_size()
	var role: Variant = _target(at)
	if role is int and role == -1 and _player_state != "out":
		if _bars():
			role = &"look"
		elif at.x < view_size.x * 0.4 and _css(at).y >= _keys[&"ready_up"].end.y:
			role = &"move"
		elif at.x >= view_size.x * 0.4 or _css(at).y >= _keys[&"ready_up"].end.y:
			role = &"look"
	if (role is int and role == -1) or _has_role(role):
		return
	if role is StringName and role == &"look" and _bars() and TouchInput.bar_look_active():
		return
	_contacts[index] = role
	_start_pos[index] = at
	_last_pos[index] = at
	_look_dragging[index] = false
	if role is int:
		if hotbar != null:
			hotbar.select_touch_cell(role, _holder())
			_haptic(6)
	elif role == &"look":
		# Disarm any active in-overlay FIRE drag-look so it defers cleanly.
		for other_idx: int in _contacts:
			if _contacts[other_idx] is StringName and _contacts[other_idx] == &"fire":
				var pos: Vector2 = _last_pos.get(other_idx, _start_pos.get(other_idx, Vector2.ZERO))
				_start_pos[other_idx] = pos
				_last_pos[other_idx] = pos
				_look_dragging[other_idx] = false
		TouchInput.set_canvas_look(true)
	elif role == &"move":
		# Floating stick: centre it under the thumb, kept on screen.
		var margin := _stick_radius * 0.8 * _unit
		_stick_center = Vector2(
			clampf(at.x, margin, maxf(margin, view_size.x * 0.4)),
			clampf(at.y, margin, maxf(margin, view_size.y - margin))
		)
		_stick_tip = _stick_center
		TouchInput.movement = Vector2.ZERO
	elif role in HELD_ACTIONS:
		if _actions.has(role):
			_release_action(role)
		_actions[role] = Vector2i(Engine.get_process_frames(), Engine.get_physics_frames())
		Input.action_press(role)
		_haptic(12 if role == &"fire" else 8)
	elif role in TAP_ACTIONS:
		_haptic(6)


func _has_role(role: Variant) -> bool:
	for active: Variant in _contacts.values():
		if typeof(active) == typeof(role) and active == role:
			return true
	return false


func _haptic(ms: int) -> void:
	Input.vibrate_handheld(ms)


func _end_contact(index: int, at: Vector2, canceled := false) -> void:
	var role: Variant = _contacts.get(index)
	var start_at: Vector2 = _start_pos.get(index, at)
	_start_pos.erase(index)
	_last_pos.erase(index)
	_look_dragging.erase(index)
	if not _contacts.erase(index):
		return
	if role is int:
		return
	if role == &"move":
		_stick_center = _stick_home
		_stick_tip = _stick_home
		TouchInput.movement = Vector2.ZERO
	elif role == &"look":
		if not _has_role(&"look"):
			TouchInput.set_canvas_look(false)
			# Smooth zero-jump handoff to any currently held FIRE finger.
			for other_idx: int in _contacts:
				if _contacts[other_idx] is StringName and _contacts[other_idx] == &"fire":
					var pos: Vector2 = _last_pos.get(other_idx, _start_pos.get(other_idx, Vector2.ZERO))
					_start_pos[other_idx] = pos
					_last_pos[other_idx] = pos
					_look_dragging[other_idx] = true
	elif role in HELD_ACTIONS:
		# Even a down/up pair delivered during one slow Web frame needs to
		# reach the same gameplay polls as a longer button press.
		if _action_sampled(role):
			_release_action(role)
		else:
			_pending_releases.append(role)
	elif role is StringName and not canceled:
		var box: Rect2 = _keys.get(role, Rect2())
		var release_target: Variant = _target(at, 16.0)
		var same_target: bool = release_target is StringName and release_target == role
		if same_target or (at.distance_to(start_at) <= 32.0 * _unit and box.grow(16.0).has_point(_css(at))):
			_tap(role)


func _tap(role: StringName) -> void:
	match role:
		&"pause":
			if pause_menu:
				pause_menu.toggle_pause()
		&"loadout":
			if inventory:
				inventory.toggle()
		&"ready_up":
			GameManager.ready_up()
			_ready_sent = _ready_stamp()


func _ready_stamp() -> int:
	return WeatherManager.wave * 16 + int(WeatherManager.phase)


## Apply what the shell's side bars collected since the last poll:
## {"m": stick [x, y], "l": look CSS delta, "h": {action: [down, presses]},
## "t": taps ("pause", "loadout", "ready_up")}.
func _poll_bars() -> void:
	var raw := TouchInput.poll_bars()
	if raw.is_empty():
		return
	var data: Variant = JSON.parse_string(raw)
	if not data is Dictionary:
		return
	Settings.using_gamepad = false
	if data.has("m"):
		var m: Array = data["m"]
		var stick := Vector2(float(m[0]), float(m[1])).limit_length()
		TouchInput.movement = stick if _player_state != "out" else Vector2.ZERO
	if data.has("l") and is_instance_valid(_player):
		var l: Array = data["l"]
		var css_delta := Vector2(float(l[0]), float(l[1]))
		if css_delta != Vector2.ZERO:
			_player.touch_look(css_delta)
	if data.has("fl") and is_instance_valid(_player) and not _has_role(&"look"):
		var fl: Array = data["fl"]
		var fire_delta := Vector2(float(fl[0]), float(fl[1]))
		if fire_delta != Vector2.ZERO:
			_player.touch_look(fire_delta)
	if data.has("h"):
		var held: Dictionary = data["h"]
		for key: String in held:
			var action := StringName(key)
			if not action in HELD_ACTIONS:
				continue
			var entry: Array = held[key]
			var down := bool(entry[0])
			if int(entry[1]) > 0 and _button_visible(action):
				if _actions.has(action):
					_pending_releases.erase(action)
				else:
					_actions[action] = Vector2i(Engine.get_process_frames(), Engine.get_physics_frames())
					Input.action_press(action)
			if not down and _actions.has(action):
				if _action_sampled(action):
					_release_action(action)
				elif not action in _pending_releases:
					_pending_releases.append(action)
	if data.has("t"):
		for tap: Variant in data["t"]:
			var tap_name := StringName(str(tap))
			if tap_name in TAP_ACTIONS and _button_visible(tap_name):
				_tap(tap_name)


## Ready pill caption: [label, sub, already voted]. Alone (solo or a squad
## of one) the vote simply skips the calm; a squad shows its vote tally.
func _ready_caption() -> Array:
	var voted := _ready_sent == _ready_stamp() and (GameManager.ready_count > 0 or not Net.is_online())
	var squad := GameManager.player_count() if Net.is_online() else 1
	if squad > 1:
		return ["READY", "%d/%d" % [GameManager.ready_count, squad], voted]
	return ["SKIP", "", voted]


## FIRE's glyph: BITE while Turned, THROW with a belt pouch readied.
func _fire_mode() -> String:
	if _player_state == "turned":
		return "BITE"
	var holder := _holder()
	return "THROW" if holder != null and not str(holder.active_pouch).is_empty() else "FIRE"


func _push_bar_hud(active: bool) -> void:
	var state := {"a": active}
	if active:
		var buttons: Array = []
		for action: StringName in BAR_BUTTONS:
			if _button_visible(action):
				buttons.append(String(action))
		state["s"] = _player_state
		state["b"] = buttons
		state["r"] = _ready_caption()
		state["f"] = _fire_mode()
	if state != _bar_hud:
		_bar_hud = state
		TouchInput.push_bar_hud(state)


func _action_sampled(action: StringName) -> bool:
	var start: Vector2i = _actions[action]
	return Engine.get_process_frames() > start.x and Engine.get_physics_frames() > start.y


func _release_action(action: StringName) -> void:
	Input.action_release(action)
	_actions.erase(action)
	_pending_releases.erase(action)


func _cancel_contacts() -> void:
	if _actions.has(&"fire"):
		var holder := _holder()
		if holder:
			holder.cancel_touch_fire()
	for action: StringName in _actions:
		Input.action_release(action)
	_actions.clear()
	_pending_releases.clear()
	_contacts.clear()
	_start_pos.clear()
	_last_pos.clear()
	_look_dragging.clear()
	TouchInput.set_canvas_look(false)
	TouchInput.reset_bars()
	_stick_center = _stick_home
	_stick_tip = _stick_home
	TouchInput.movement = Vector2.ZERO


func _holder() -> WeaponHolder:
	return _player.get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder if is_instance_valid(_player) else null


func _move_stick(at: Vector2) -> void:
	var r := _stick_radius * _unit
	var step := ((at - _stick_center) / r).limit_length()
	_stick_tip = _stick_center + step * r
	TouchInput.movement = step.normalized() * remap(maxf(step.length(), 0.12), 0.12, 1.0, 0.0, 1.0)


func _draw() -> void:
	if not _active or _bars():
		return
	var u := _unit
	var line := maxf(1.0, 1.5 * u)
	if _player_state != "out":
		var moving := _has_role(&"move")
		var r := _stick_radius * u
		var ring_alpha := 0.85 if moving else 0.4
		draw_circle(_stick_center, r, Color(BroadcastUI.HELMET_RIM, 0.42 if moving else 0.22), true, -1.0, true)
		draw_arc(_stick_center, r, 0.0, TAU, 48, Color(BroadcastUI.HELMET_CYAN, ring_alpha), line, true)
		for i in 4:
			var d := Vector2.from_angle(float(i) * PI * 0.5)
			draw_line(_stick_center + d * (r - 9.0 * u), _stick_center + d * (r - 3.0 * u), Color(BroadcastUI.HELMET_AMBER, 0.55 * ring_alpha / 0.85), line, true)
		var knob := r * 0.4
		draw_circle(_stick_tip, knob, Color(BroadcastUI.HELMET_AMBER, 0.32 if moving else 0.16), true, -1.0, true)
		draw_arc(_stick_tip, knob, 0.0, TAU, 28, Color(BroadcastUI.HELMET_AMBER, 0.95 if moving else 0.5), line, true)
	for action: StringName in _keys:
		if not _button_visible(action):
			continue
		var box: Rect2 = _keys[action]
		box = Rect2(box.position * u, box.size * u)
		var pressed := _has_role(action)
		if action == &"ready_up":
			_draw_ready_pill(box, pressed)
			continue
		var accent := BroadcastUI.HELMET_AMBER if action == &"loadout" else BroadcastUI.HELMET_CYAN
		draw_rect(box, Color(accent, 0.3) if pressed else Color(BroadcastUI.HELMET_RIM, 0.5))
		draw_rect(box, Color(accent, 0.28), false, maxf(1.0, u))
		BroadcastUI.helmet_draw_brackets(self, box, Color(accent, 0.9), 6.0 * u, maxf(1.2, 1.6 * u))
		_draw_icon(&"bag" if action == &"loadout" else action, box.get_center(), box.size.y * 0.55,
			BroadcastUI.HELMET_PAPER if pressed else Color(accent, 0.9), maxf(1.4, 2.2 * u))
	for action: StringName in _orbs:
		if not _button_visible(action):
			continue
		var orb: Vector3 = _orbs[action]
		var center := Vector2(orb.x, orb.y) * u
		var radius := orb.z * u
		var pressed := _has_role(action)
		var accent := _accent(action)
		if pressed:
			radius *= 0.94
		draw_circle(center, radius, Color(accent, 0.28) if pressed else Color(BroadcastUI.HELMET_RIM, 0.5), true, -1.0, true)
		draw_arc(center, radius, 0.0, TAU, 48, Color(accent, 0.75), maxf(1.4, (2.0 if action == &"fire" else 1.5) * u), true)
		if action == &"fire":
			draw_arc(center, radius - 6.0 * u, 0.0, TAU, 48, Color(accent, 0.22), maxf(1.0, u), true)
		var icon: StringName = StringName(_fire_mode().to_lower()) if action == &"fire" else action
		_draw_icon(icon, center, radius * (1.05 if action == &"fire" else 1.15),
			BroadcastUI.HELMET_PAPER if pressed else accent, maxf(1.4, 2.0 * u))


func _accent(action: StringName) -> Color:
	match action:
		&"fire":
			match _fire_mode():
				"BITE":
					return BroadcastUI.HELMET_ACID
				"THROW":
					return BroadcastUI.HELMET_AMBER
			return BroadcastUI.HELMET_RED
		&"interact":
			return BroadcastUI.HELMET_AMBER
		&"aim":
			return Color("#ffd98e")
		_:
			return BroadcastUI.HELMET_CYAN


func _draw_ready_pill(box: Rect2, pressed: bool) -> void:
	var caption := _ready_caption()
	var voted := bool(caption[2])
	var accent := BroadcastUI.HELMET_PAPER if voted else BroadcastUI.HELMET_ACID
	var pulse := 0.0 if voted or BroadcastUI.reduced_flash() else 0.5 + 0.5 * sin(Time.get_ticks_msec() / 260.0)
	var r := box.size.y * 0.5
	var fill := Color(accent, 0.3) if pressed else Color(0.07, 0.13, 0.03, 0.82)
	draw_circle(box.position + Vector2(r, r), r, fill, true, -1.0, true)
	draw_circle(box.end - Vector2(r, r), r, fill, true, -1.0, true)
	draw_rect(Rect2(box.position + Vector2(r, 0.0), Vector2(box.size.x - 2.0 * r, box.size.y)), fill)
	var edge := Color(accent, 0.45 + 0.35 * pulse)
	var w := maxf(1.0, 1.2 * _unit)
	draw_arc(box.position + Vector2(r, r), r, PI * 0.5, PI * 1.5, 20, edge, w, true)
	draw_arc(box.end - Vector2(r, r), r, -PI * 0.5, PI * 0.5, 20, edge, w, true)
	draw_line(box.position + Vector2(r, 0.0), Vector2(box.end.x - r, box.position.y), edge, w)
	draw_line(Vector2(box.position.x + r, box.end.y), box.end - Vector2(r, 0.0), edge, w)
	var icon_at := box.position + Vector2(r * 0.95, r)
	_draw_icon(&"ready", icon_at, box.size.y * 0.42, accent, w)
	var text := str(caption[0]) + ("  " + str(caption[1]) if str(caption[1]) != "" else "")
	BroadcastUI.helmet_draw_text(self, Vector2(icon_at.x + r * 0.55, box.position.y + box.size.y * 0.5 + 7.0 * _unit),
		text, roundi(19.0 * _unit), accent, HORIZONTAL_ALIGNMENT_CENTER, box.end.x - icon_at.x - r * 0.9, 0.2)


## Line-art glyphs matching the web shell's SVG icons (24-unit grid).
func _draw_icon(kind: StringName, center: Vector2, extent: float, color: Color, width: float) -> void:
	var s := extent / 24.0
	var o := center - Vector2(12.0, 12.0) * s
	var p := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s
	var poly := func(points: Array) -> void:
		var packed := PackedVector2Array()
		for q: Vector2 in points:
			packed.append(p.call(q.x, q.y))
		draw_polyline(packed, color, width, true)
	match kind:
		&"fire":
			draw_arc(center, 6.5 * s, 0.0, TAU, 32, color, width, true)
			for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(center + d * 10.5 * s, center + d * 4.5 * s, color, width, true)
			draw_circle(center, 1.4 * s, color, true, -1.0, true)
		&"throw":
			# Grenade lobbed along an arc.
			draw_arc(p.call(7.5, 16.5), 4.5 * s, 0.0, TAU, 24, color, width, true)
			poly.call([Vector2(7.5, 12), Vector2(7.5, 10.5)])
			poly.call([Vector2(10, 8.5), Vector2(13, 5.6), Vector2(16.5, 4.6), Vector2(20, 5.5)])
			poly.call([Vector2(17, 2.5), Vector2(20, 5.5), Vector2(16.8, 8)])
		&"bite":
			poly.call([Vector2(4, 8), Vector2(6.5, 12), Vector2(9, 8), Vector2(12, 12), Vector2(15, 8), Vector2(17.5, 12), Vector2(20, 8)])
			poly.call([Vector2(4, 17), Vector2(6.5, 13), Vector2(9, 17), Vector2(12, 13), Vector2(15, 17), Vector2(17.5, 13), Vector2(20, 17)])
		&"aim":
			poly.call([Vector2(3, 8), Vector2(3, 3), Vector2(8, 3)])
			poly.call([Vector2(16, 3), Vector2(21, 3), Vector2(21, 8)])
			poly.call([Vector2(21, 16), Vector2(21, 21), Vector2(16, 21)])
			poly.call([Vector2(8, 21), Vector2(3, 21), Vector2(3, 16)])
			draw_arc(center, 3.5 * s, 0.0, TAU, 24, color, width, true)
		&"reload":
			draw_arc(center, 7.5 * s, deg_to_rad(-40.0), deg_to_rad(265.0), 32, color, width, true)
			poly.call([Vector2(19.5, 3.5), Vector2(19.5, 8.5), Vector2(14.5, 8.5)])
		&"jump":
			poly.call([Vector2(5, 12), Vector2(12, 5), Vector2(19, 12)])
			poly.call([Vector2(5, 19), Vector2(12, 12), Vector2(19, 19)])
		&"crouch":
			poly.call([Vector2(5, 5), Vector2(12, 12), Vector2(19, 5)])
			poly.call([Vector2(4, 18.5), Vector2(20, 18.5)])
		&"interact":
			# Open hand reaching for the target.
			poly.call([Vector2(9, 13), Vector2(9, 5), Vector2(12, 5), Vector2(12, 11)])
			poly.call([Vector2(12, 11), Vector2(12, 4), Vector2(15, 4), Vector2(15, 11)])
			poly.call([Vector2(15, 11), Vector2(15, 6.5), Vector2(18, 6.5), Vector2(18, 14), Vector2(16, 19), Vector2(11.5, 21), Vector2(8, 20), Vector2(3.5, 14), Vector2(5, 12.5), Vector2(9, 16)])
		&"pause":
			poly.call([Vector2(8, 5), Vector2(8, 19)])
			poly.call([Vector2(16, 5), Vector2(16, 19)])
		&"bag":
			draw_rect(Rect2(p.call(4.5, 7.0), Vector2(15, 14) * s), color, false, width)
			poly.call([Vector2(9, 7), Vector2(9, 5), Vector2(11, 3), Vector2(13, 3), Vector2(15, 5), Vector2(15, 7)])
			draw_rect(Rect2(p.call(8.5, 13.0), Vector2(7, 4) * s), color, false, width)
		&"ready":
			draw_colored_polygon(PackedVector2Array([p.call(3, 5.5), p.call(11, 12), p.call(3, 18.5)]), color)
			draw_colored_polygon(PackedVector2Array([p.call(12, 5.5), p.call(20, 12), p.call(12, 18.5)]), color)
