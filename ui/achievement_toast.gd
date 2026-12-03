extends CanvasLayer
## Visor commendation / suit-unlock slip: thin etched phosphor strip that tracks
## in from the right viewport edge (works cleanly on both 4:3 and widescreen).

const HOLD := 3.4
const WIDTH := 316.0
const HEIGHT := 76.0


class CommendationSlip extends Control:
	var tag := ""
	var title := ""
	var desc := ""
	var accent := BroadcastUI.HELMET_AMBER
	var swatch := BroadcastUI.HELMET_AMBER

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(WIDTH, HEIGHT)
		size = Vector2(WIDTH, HEIGHT)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(BroadcastUI.HELMET_RIM, 0.72))
		draw_line(Vector2(0.0, 0.0), Vector2(size.x, 0.0), Color(accent, 0.75), 1.0)
		draw_line(Vector2(0.0, size.y), Vector2(size.x, size.y), Color(accent, 0.75), 1.0)
		BroadcastUI.helmet_draw_brackets(self, rect, accent, 8.0, 1.5)
		# Left color swatch bar + commendation star glyph.
		draw_rect(Rect2(2.0, 4.0, 6.0, size.y - 8.0), swatch)
		GameIcon.helmet_draw_glyph(self, Vector2(26.0, 22.0), "award", accent, 16.0)
		BroadcastUI.helmet_draw_text(self, Vector2(40.0, 20.0), tag, 15, accent, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - 50.0, 0.2)
		BroadcastUI.helmet_draw_text(self, Vector2(18.0, 44.0), title, 24, BroadcastUI.HELMET_PAPER, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - 28.0, 0.25)
		BroadcastUI.helmet_draw_text(self, Vector2(18.0, 64.0), desc, 16, Color(BroadcastUI.HELMET_CYAN, 0.85), HORIZONTAL_ALIGNMENT_LEFT, WIDTH - 28.0, 0.12)


var _queue: Array[String] = []
var _busy := false
var _slip: CommendationSlip


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		hide()
		return
	_slip = CommendationSlip.new()
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_slip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_slip.offset_top = 136.0
	_slip.offset_bottom = 136.0 + HEIGHT
	_slip.offset_left = 12.0
	_slip.offset_right = 12.0 + WIDTH
	root.add_child(_slip)
	_slip.hide()


func show_feat(id: String) -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		return
	_queue.append(id)
	if not _busy:
		_next()


func _next() -> void:
	if _queue.is_empty():
		_busy = false
		_slip.hide()
		return
	_busy = true
	var id: String = _queue.pop_front()
	var feat := Feats.entry(id)
	var reward := Feats.reward_name(id)
	var accent := BroadcastUI.HELMET_ACID if reward != "" else BroadcastUI.HELMET_AMBER
	_slip.tag = ("SUIT  /  " + reward.to_upper()) if reward != "" else "COMMENDATION"
	_slip.title = str(feat.get("name", id)).to_upper()
	_slip.desc = str(feat.get("desc", ""))
	_slip.accent = accent
	_slip.swatch = Cosmetics.color(int(feat.color)) if feat.has("color") else accent
	_slip.queue_redraw()
	_slip.show()
	Sound.play("ui_achievement", -7.0)

	var shown_left := -WIDTH - 22.0
	_slip.offset_left = 12.0
	_slip.offset_right = 12.0 + WIDTH
	_slip.modulate = Color(1, 1, 1, 0)
	var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(_slip, "offset_left", shown_left, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_slip, "offset_right", shown_left + WIDTH, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_slip, "modulate:a", 1.0, 0.16)
	if not Settings.reduced_flash:
		tween.tween_property(_slip, "offset_left", shown_left - 6.0, 0.04)
		tween.parallel().tween_property(_slip, "offset_right", shown_left + WIDTH - 6.0, 0.04)
		tween.tween_property(_slip, "offset_left", shown_left, 0.05)
		tween.parallel().tween_property(_slip, "offset_right", shown_left + WIDTH, 0.05)
	tween.tween_interval(HOLD)
	tween.tween_property(_slip, "modulate:a", 0.0, 0.3)
	tween.tween_callback(_next)
