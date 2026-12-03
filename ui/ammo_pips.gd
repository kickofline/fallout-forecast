extends Control
## Etched visor chamber / magazine pip rack with reload sweep & jam alert.

var rounds := 0
var capacity := 6
var reload_progress := 0.0
var jammed := false
var low := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var count := mini(maxi(capacity, 1), 16)
	var gap := 2.5
	var w := size.x
	var step := (w - gap * float(count - 1)) / float(count)
	var fill_col := BroadcastUI.HELMET_RED if jammed else (BroadcastUI.HELMET_AMBER if low else BroadcastUI.HELMET_AMBER)
	if not low and not jammed:
		fill_col = BroadcastUI.HELMET_PAPER
	var dim_col := Color(BroadcastUI.HELMET_AMBER_DIM, 0.32)

	for i in count:
		var filled := float(rounds) / maxf(float(capacity), 1.0) >= float(i + 1) / float(count) - 0.001
		var rx := float(i) * (step + gap)
		var r := Rect2(rx, 2.0, maxf(step, 2.0), 8.0)
		if filled:
			draw_rect(r, fill_col)
			# Subtle cartridge primer notch at bottom of each lit round.
			draw_rect(Rect2(rx, 8.5, maxf(step, 2.0), 1.5), Color(BroadcastUI.HELMET_AMBER, 0.65))
		else:
			draw_rect(Rect2(rx, 4.0, maxf(step, 2.0), 4.0), dim_col)

	if reload_progress > 0.0:
		var ry := 14.0
		draw_line(Vector2(0.0, ry), Vector2(w, ry), Color(BroadcastUI.HELMET_CYAN_DIM, 0.45), 2.0, true)
		draw_line(Vector2(0.0, ry), Vector2(w * clampf(reload_progress, 0.0, 1.0), ry), BroadcastUI.HELMET_CYAN, 2.5, true)
