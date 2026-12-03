class_name MutationCard
extends Button
## Diegetic 1987 civil-defense bio-specimen card. Displays a strong central
## emblem, specimen index, uppercase name and visual stat-delta gauges instead
## of paragraph descriptions.

var symbol := GameIcon.new()
var heading := Label.new()
var caption := Label.new()
var entry_id := ""
var canceled := false
var badge_text := ""
var _accent := RunTheme.ACID
var _deltas: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(228, 286)
	theme = BroadcastUI.theme()
	var empty := StyleBoxEmpty.new()
	for st: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, empty)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 14
	box.offset_right = -14
	box.offset_top = 38
	box.offset_bottom = -14
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	var icon_center := CenterContainer.new()
	icon_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_center.custom_minimum_size = Vector2(0, 108)
	box.add_child(icon_center)
	symbol.custom_minimum_size = Vector2(64, 64)
	icon_center.add_child(symbol)

	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	BroadcastUI.text(heading, 24, RunTheme.PAPER, 2)
	box.add_child(heading)

	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.visible = false
	BroadcastUI.text(caption, 16, RunTheme.MUTED)
	box.add_child(caption)
	disabled = true


func show_entry(entry: MutationData, landed: bool, badge := "") -> void:
	entry_id = entry.id
	badge_text = badge
	_accent = entry.color.lightened(0.1)
	symbol.kind = entry.id
	symbol.color = _accent
	heading.text = entry.display_name.to_upper() if landed else ""
	heading.add_theme_color_override("font_color", _accent)
	_deltas = MutationGlyphs.player_deltas(entry.id)
	var summary := MutationGlyphs.compact_summary(entry.id, _deltas.is_empty())
	caption.text = summary if landed else ""
	caption.visible = landed and _deltas.is_empty() and not summary.is_empty()
	tooltip_text = entry.description
	queue_redraw()


func cross_out() -> void:
	canceled = true
	modulate.a = 0.42
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var active := not disabled and (is_hovered() or has_focus())
	RunTheme.draw_visor_glass(self, rect, _accent, active, Color.TRANSPARENT, 12.0)

	if not badge_text.is_empty():
		RunTheme.draw_keycap(self, Vector2(12, 10), badge_text, _accent, 15, active)

	var code := MutationGlyphs.player_code(entry_id) if not _deltas.is_empty() else "HAZARD"
	draw_string(RunTheme.FONT, Vector2(0, 24), code, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 14.0, 15, Color(_accent, 0.78))

	# Concentric bio-specimen reticle behind icon.
	var icon_center := Vector2(size.x * 0.5, 92.0)
	draw_circle(icon_center, 44.0, Color(0.015, 0.026, 0.036, 0.85))
	draw_arc(icon_center, 44.0, 0.0, TAU, 32, Color(_accent, 0.45 if active else 0.25), 1.5)
	draw_arc(icon_center, 34.0, 0.0, TAU, 24, Color(_accent, 0.20), 1.0)

	# Visual stat-delta gauge rows near bottom.
	var dy := size.y - 78.0
	for i in mini(_deltas.size(), 2):
		MutationGlyphs.draw_delta_row(self, Rect2(14.0, dy + float(i) * 33.0, size.x - 28.0, 29.0),
			_deltas[i], _accent, true)

	if canceled:
		draw_line(Vector2(14, 14), size - Vector2(14, 14), RunTheme.DANGER, 5.0, true)
		draw_line(Vector2(size.x - 14, 14), Vector2(14, size.y - 14), RunTheme.DANGER, 5.0, true)
