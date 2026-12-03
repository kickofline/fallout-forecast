extends Control
## Ping input, the radial wheel, on-screen markers and the ping feed.
## Built by PingSystem (game/ping_system.gd) on every peer with a screen.
##
## Controls ("ping": middle mouse, Z, D-pad down):
## - tap: ping what's under the crosshair (enemy, crate, decon,
##   pickup, or GO HERE on the spot). Downed, a tap is REVIVE ME.
## - hold: the wheel opens and the camera freezes. Mouse or right stick
##   picks a slice; release sends it, release in the middle cancels.
##
## Markers are drawn here rather than as Label3Ds: they stay sharp under the
## RetroScreen pixelation, show through walls, and clamp to the screen edge
## as an arrow when the spot is off-screen.

const HOLD := 0.2
const WHEEL_RADIUS := 150.0
const WHEEL_INNER := 46.0
const DEADZONE := 26.0
const EDGE := 44.0
const FEED_TIME := 3.5
const FEED_MAX := 3
## Clockwise from the top. REVIVE ME sits at the bottom.
const SLICES := ["enemy", "crate", "go", "revive", "shelter", "danger"]
const SLICE_LABELS := {"enemy": "HOSTILE", "crate": "DROP", "go": "MOVE",
	"revive": "REVIVE", "shelter": "COVER", "danger": "ALERT"}

var system: PingSystem
var _pinger: Player
var _hold := 0.0
var _open := false
var _select := Vector2.ZERO
var _last_slice := -1
var _pending := ""
var _run_ended := false
var _wheel_icons: Array[GameIcon] = []
## [ping dictionary, GameIcon] for each live marker.
var _markers: Array = []
var _feed: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for kind in SLICES:
		var icon := GameIcon.new()
		icon.kind = PingSystem.KINDS[kind].icon
		icon.size = Vector2(30, 30)
		icon.visible = false
		add_child(icon)
		_wheel_icons.append(icon)
	system.pinged.connect(_on_pinged)
	get_window().focus_exited.connect(_cancel)
	GameManager.run_finished.connect(_on_run_finished)


func _exit_tree() -> void:
	if GameManager.run_finished.is_connected(_on_run_finished):
		GameManager.run_finished.disconnect(_on_run_finished)


func _on_run_finished(_won: bool, _results: Dictionary) -> void:
	_run_ended = true
	_cancel()


func _local() -> Player:
	return get_tree().get_first_node_in_group("local_player") as Player


func _can_ping(player: Player) -> bool:
	return is_instance_valid(player) and player.is_multiplayer_authority() and player.state in ["ok", "downed"] \
		and not _run_ended and GameManager.mutations.stage == "" and not get_tree().paused \
		and not InventoryMenu.blocks_gameplay_actions()


# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if event.is_action("ping") and not event.is_echo():
		if event.is_pressed():
			var player := _local()
			if not is_instance_valid(_pinger) and _can_ping(player):
				_pinger = player
				_hold = 0.0
		elif is_instance_valid(_pinger):
			if event.is_canceled():
				_cancel()
			else:
				_release()
	elif _open and event is InputEventMouseMotion:
		# The wheel eats mouse look while it's open.
		Settings.using_gamepad = false
		_select = (_select + event.relative).limit_length(WHEEL_RADIUS * 0.6)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _can_ping(_local()):
		_cancel()
	elif _open and not is_instance_valid(_pinger):
		_close()
	elif is_instance_valid(_pinger):
		if not _can_ping(_pinger):
			_cancel()
		else:
			_hold += delta
			if not _open and _hold >= HOLD:
				_open = true
				_select = Vector2.ZERO
				_last_slice = -1
				_pinger.look_locked = true
				Sound.play("ui_click", -14.0, 1.4)
			if _open:
				if Settings.using_gamepad:
					_select = Input.get_vector("look_left", "look_right", "look_up", "look_down") * WHEEL_RADIUS * 0.6
				var slice := _slice_index()
				if slice != _last_slice and slice >= 0:
					Sound.play("reel_tick", -16.0, 1.3)
				_last_slice = slice
	for i in range(_feed.size() - 1, -1, -1):
		_feed[i].age += delta
		if _feed[i].age > FEED_TIME:
			_feed.remove_at(i)
	_sync_marker_icons()
	queue_redraw()


func _physics_process(_delta: float) -> void:
	if _pending == "":
		return
	var kind := _pending
	_pending = ""
	var player := _local()
	if not _can_ping(player):
		return
	if kind == "context" and player.state == "downed":
		kind = "revive"
	var ping := system.context_ping(player) if kind == "context" else system.wheel_ping(player, kind)
	system.send(ping.kind, ping.pos, int(ping.enemy_id))


func _release() -> void:
	if _can_ping(_pinger):
		_pending = _selected_kind(_pinger) if _open else "context"
	_close()


func _cancel() -> void:
	_pending = ""
	_close()


func _close() -> void:
	if _open and is_instance_valid(_pinger):
		_pinger.look_locked = false
	_pinger = null
	_hold = 0.0
	_open = false


func _slice_index() -> int:
	if _select.length() < DEADZONE:
		return -1
	var step := TAU / SLICES.size()
	return posmod(roundi((_select.angle() + PI * 0.5) / step), SLICES.size())


func _selected_kind(player: Player) -> String:
	var index := _slice_index()
	if index < 0 or player == null:
		return ""
	var kind: String = SLICES[index]
	if kind == "revive" and player.state != "downed":
		return ""
	return kind


func _on_pinged(ping: Dictionary) -> void:
	var label: String = PingSystem.KINDS[ping.kind].label
	if ping.kind != "revive" or ping.owner != multiplayer.get_unique_id():
		var icon := GameIcon.new()
		icon.kind = PingSystem.KINDS[ping.kind].icon
		icon.color = ping.color
		icon.size = Vector2(26, 26)
		add_child(icon)
		_markers.append([ping, icon])
	# Feed: teammates' pings only; yours is already on screen.
	if ping.owner != multiplayer.get_unique_id():
		_feed.append({"text": "%s  %s" % [ping.name, label], "color": ping.color, "age": 0.0})
	while _feed.size() > FEED_MAX:
		_feed.pop_front()


func _sync_marker_icons() -> void:
	for i in range(_markers.size() - 1, -1, -1):
		if not system.pings.has(_markers[i][0]):
			(_markers[i][1] as Node).queue_free()
			_markers.remove_at(i)


# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	for entry in _markers:
		if GameManager.mutations.stage == "":
			_draw_marker(entry[0], entry[1], camera)
		else:
			entry[1].visible = false
	if GameManager.mutations.stage == "":
		_draw_feed()
	for icon in _wheel_icons:
		icon.visible = _open
	if _open:
		_draw_wheel()


func _draw_marker(ping: Dictionary, icon: GameIcon, camera: Camera3D) -> void:
	if camera == null:
		icon.visible = false
		return
	var lift := 2.1 if ping.kind == "enemy" or ping.kind == "revive" else 0.9
	var world: Vector3 = ping.pos + Vector3.UP * lift
	var alpha := clampf((ping.life - ping.age) / 0.8, 0.0, 1.0)
	var pop := 1.0 + 0.6 * (1.0 - minf(ping.age / 0.2, 1.0))
	var color: Color = ping.color
	color.a = alpha
	var ink := Color(BroadcastUI.HELMET_RIM, 0.72 * alpha)
	var paper := Color(BroadcastUI.HELMET_PAPER, alpha)
	var meters := "%dm" % roundi(camera.global_position.distance_to(ping.pos))
	var center := size * 0.5
	var bounds := Rect2(Vector2.ONE * EDGE, size - Vector2.ONE * EDGE * 2.0)
	var screen := camera.unproject_position(world)
	var on_screen := not camera.is_position_behind(world) and bounds.has_point(screen)
	var font := BroadcastUI.FONT
	icon.visible = true
	icon.modulate.a = alpha
	icon.color = ping.color
	if on_screen:
		var radius := 16.0 * pop
		var below := screen.y < 108.0
		var at := screen + Vector2(0, 28 if below else -28)
		# Thin etched stem + diamond/ring visor marker.
		draw_line(at, screen, Color(color, alpha * 0.8), 1.4, true)
		draw_circle(screen, 2.5, color)
		var dia := PackedVector2Array([at + Vector2(0, -radius - 2), at + Vector2(radius + 2, 0),
			at + Vector2(0, radius + 2), at + Vector2(-radius - 2, 0)])
		draw_colored_polygon(dia, ink)
		dia.append(dia[0])
		draw_polyline(dia, color, 1.6, true)
		icon.size = Vector2.ONE * radius * 1.25
		icon.position = at - icon.size * 0.5
		_text(font, at + Vector2(-40, radius + 16.0 if below else -radius - 8.0), meters, 80, 15, paper)
		return
	# Off-screen: tactical chevron on the edge, pointing the way to turn.
	var local := camera.global_transform.affine_inverse() * world
	var direction := Vector2(local.x, -local.y)
	if direction.length() < 0.01:
		direction = Vector2.DOWN
	direction = direction.normalized()
	var half := bounds.size * 0.5
	var reach := minf(half.x / maxf(absf(direction.x), 0.001), half.y / maxf(absf(direction.y), 0.001))
	var tip := center + direction * reach
	var side := direction.orthogonal()
	draw_colored_polygon(PackedVector2Array([tip + direction * 12.0, tip + side * 8.0, tip - side * 8.0]), color)
	var body := tip - direction * 24.0
	draw_circle(body, 15.0, ink)
	draw_arc(body, 15.0, 0, TAU, 24, color, 1.6, true)
	icon.size = Vector2(20, 20)
	icon.position = body - icon.size * 0.5
	var caption := body + Vector2(-40, 32) if direction.y < 0.6 else body + Vector2(-40, -20)
	_text(font, caption, meters, 80, 15, paper)


func _draw_wheel() -> void:
	var center := size * 0.5
	var player := _local()
	var color := PingSystem.color_of(player)
	var count := SLICES.size()
	var step := TAU / count
	var selected := _slice_index()
	var font := BroadcastUI.FONT
	# Subtle translucent visor ring + outer registration circle.
	draw_circle(center, WHEEL_RADIUS + 4.0, Color(BroadcastUI.HELMET_RIM, 0.58))
	draw_arc(center, WHEEL_RADIUS + 4.0, 0.0, TAU, 48, Color(BroadcastUI.HELMET_CYAN, 0.45), 1.0, true)
	for i in count:
		var kind: String = SLICES[i]
		var mid := -PI * 0.5 + i * step
		var enabled := kind != "revive" or (player != null and player.state == "downed")
		var points := PackedVector2Array()
		var gap := 0.035
		for j in 9:
			points.append(center + Vector2.from_angle(mid - step * 0.5 + gap + (step - gap * 2.0) * j / 8.0) * WHEEL_RADIUS)
		for j in 9:
			points.append(center + Vector2.from_angle(mid + step * 0.5 - gap - (step - gap * 2.0) * j / 8.0) * WHEEL_INNER)
		var fill := Color(BroadcastUI.HELMET_GLASS, 0.42)
		if i == selected and enabled:
			fill = Color(color, 0.34)
		elif not enabled:
			fill = Color(BroadcastUI.HELMET_RIM, 0.35)
		draw_colored_polygon(points, fill)
		var outline := points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, color if i == selected and enabled else Color(BroadcastUI.HELMET_CYAN_DIM, 0.6), 1.6 if i == selected and enabled else 1.0, true)
		var label_at := center + Vector2.from_angle(mid) * (WHEEL_INNER + WHEEL_RADIUS) * 0.5
		var icon := _wheel_icons[i]
		icon.color = color if enabled else Color(0.5, 0.55, 0.6, 0.35)
		icon.position = label_at - Vector2(15, 15)
	draw_circle(center, WHEEL_INNER - 4.0, Color(BroadcastUI.HELMET_RIM, 0.85))
	draw_arc(center, WHEEL_INNER - 4.0, 0, TAU, 32, BroadcastUI.HELMET_AMBER, 1.4, true)
	var picked := _selected_kind(player)
	var hub: String = SLICE_LABELS.get(picked, "") if picked != "" else "×"
	_text(font, center + Vector2(-44, 6), hub, 88, 15 if hub.length() > 6 else 17, BroadcastUI.HELMET_AMBER if picked != "" else Color(BroadcastUI.HELMET_CYAN, 0.65))
	draw_circle(center + _select, 3.5, color)


func _draw_feed() -> void:
	var font := BroadcastUI.FONT
	var right := size.x - 24.0
	for i in _feed.size():
		var line: Dictionary = _feed[i]
		var alpha := clampf((FEED_TIME - line.age) / 0.6, 0.0, 1.0)
		var y := 152.0 + i * 22.0
		var width := 220.0
		var color: Color = line.color
		draw_line(Vector2(right - 2.0, y - 14.0), Vector2(right - 2.0, y + 3.0), Color(color, alpha), 2.0, true)
		BroadcastUI.helmet_draw_text(self, Vector2(right - width - 8.0, y), line.text, 16, Color(BroadcastUI.HELMET_PAPER, alpha), HORIZONTAL_ALIGNMENT_RIGHT, width, 0.18)


func _text(font: Font, at: Vector2, text: String, width: float, font_size: int, color: Color) -> void:
	BroadcastUI.helmet_draw_text(self, at, text, font_size, color, HORIZONTAL_ALIGNMENT_CENTER, width, 0.22)
