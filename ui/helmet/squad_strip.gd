class_name HelmetSquadStrip
extends Control
## Left-edge visor co-op squad telemetry strip.
## Draws each teammate with a thin suit-color bracket, callsign, state glyph
## (pulsing medical cross when downed, acid skull when turned), and twin thin
## vital/filter bars — no PanelContainers, no opaque boxes.

const ROW_W := 118.0
const ROW_H := 36.0
const ROW_GAP := 8.0

var _clock := 0.0
var _entries: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(ROW_W, ROW_H * 3.0 + ROW_GAP * 2.0)
	size = custom_minimum_size


func update_squad(local: Player, delta: float) -> void:
	_clock += delta
	_entries.clear()
	for node in get_tree().get_nodes_in_group("players"):
		if node == local or not is_instance_valid(node):
			continue
		var col: Variant = node.get("suit_color")
		_entries.append({
			"name": str(node.get("display_name")).to_upper().left(11),
			"color": col if col is Color else BroadcastUI.HELMET_CYAN,
			"hp": clampf(float(node.get("health")) / maxf(float(node.get("max_health")), 1.0), 0.0, 1.0),
			"suit": clampf(float(node.get("suit_integrity")) / 100.0, 0.0, 1.0),
			"state": str(node.get("state")),
		})
	visible = not _entries.is_empty()
	if visible:
		queue_redraw()


func _draw() -> void:
	if _entries.is_empty():
		return
	var pulse := 1.0 if Settings.reduced_flash else 0.55 + 0.45 * sin(_clock * 8.0)
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		var y := float(i) * (ROW_H + ROW_GAP)
		var state: String = e.state
		var alpha := 0.42 if state == "out" else 0.92
		var suit_col: Color = e.color
		var accent := BroadcastUI.HELMET_RED if state == "downed" else (BroadcastUI.HELMET_ACID if state == "turned" else suit_col)

		# Thin 1px left bracket + subtle visor tint strip.
		draw_rect(Rect2(0.0, y, ROW_W, ROW_H), Color(BroadcastUI.HELMET_RIM, 0.24 * alpha))
		draw_line(Vector2(0.0, y), Vector2(0.0, y + ROW_H), Color(accent, alpha), 2.0, true)
		draw_line(Vector2(0.0, y), Vector2(8.0, y), Color(accent, 0.65 * alpha), 1.0, true)
		draw_line(Vector2(0.0, y + ROW_H), Vector2(8.0, y + ROW_H), Color(accent, 0.65 * alpha), 1.0, true)

		# Callsign + status glyph on row 1.
		BroadcastUI.helmet_draw_text(self, Vector2(7.0, y + 15.0), e.name, 16, Color(suit_col, alpha), HORIZONTAL_ALIGNMENT_LEFT, ROW_W - 26.0, 0.2)
		if state != "ok":
			var gkind := "revive" if state == "downed" else "skull"
			var gcol := Color(BroadcastUI.HELMET_RED, pulse) if state == "downed" else (Color(BroadcastUI.HELMET_ACID, alpha) if state == "turned" else Color(BroadcastUI.HELMET_AMBER_DIM, alpha))
			GameIcon.helmet_draw_glyph(self, Vector2(ROW_W - 11.0, y + 10.0), gkind, gcol, 13.0)

		# Twin thin phosphor bars: health (amber/red) + suit filter (cyan/acid).
		var bw := ROW_W - 14.0
		var hp_bar := Rect2(7.0, y + 21.0, bw, 4.0)
		var hp_col := BroadcastUI.HELMET_RED if (e.hp <= 0.3 or state == "downed") else BroadcastUI.HELMET_AMBER
		draw_rect(hp_bar, Color(BroadcastUI.HELMET_RIM, 0.55 * alpha))
		draw_rect(Rect2(hp_bar.position, Vector2(bw * e.hp, hp_bar.size.y)), Color(hp_col, alpha))

		var st_bar := Rect2(7.0, y + 28.0, bw, 3.0)
		var st_col := BroadcastUI.HELMET_RED if e.suit < 0.25 else BroadcastUI.HELMET_CYAN
		draw_rect(st_bar, Color(BroadcastUI.HELMET_RIM, 0.55 * alpha))
		draw_rect(Rect2(st_bar.position, Vector2(bw * e.suit, st_bar.size.y)), Color(st_col, alpha))
