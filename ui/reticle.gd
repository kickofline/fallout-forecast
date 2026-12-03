extends Control
## Visor-projected optical collimator reticle & tactical status rings:
## - Dynamic angular spread ticks (firearms), corner brackets (shotguns),
##   curved cone arcs (pressure washer / leaf blower), launcher arc, and
##   converging charge sight (Weather-Radio Disruptor — pure optical lock,
##   zero floating "READY" text).
## - Hold-to-interact arc, reload sweep ring, jam strobe, hit/crit/kill ticks,
##   and downed bleed-out dial.

enum Style { CROSS, SHOTGUN, STREAM, LAUNCHER, CHARGE }

var progress := 0.0
var targeted := false
var hit_left := 0.0
var critical := false
var killed := false
var reload := 0.0
var jammed := false
var downed := false
var bleed := 0.0
var bleed_seconds := 0

var style := Style.CROSS
var target_spread := 6.0
var spread_px := 6.0
var charge := 0.0
var charging := false
var ads_tight := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func hit(is_kill: bool, is_critical: bool) -> void:
	if hit_left > 0.0 and killed and not is_kill:
		return
	hit_left = 0.28 if is_kill else 0.13
	critical = is_critical
	killed = is_kill


func _process(delta: float) -> void:
	hit_left = maxf(0.0, hit_left - delta)
	var speed := 26.0 if target_spread > spread_px else 16.0
	spread_px = lerpf(spread_px, target_spread, 1.0 - exp(-speed * delta))
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	if downed:
		_draw_bleed(center)
	else:
		var color := BroadcastUI.HELMET_CYAN if targeted else Color(BroadcastUI.HELMET_PAPER, 0.94 if ads_tight else 0.84)
		if jammed:
			color = BroadcastUI.HELMET_RED
		elif charging and charge >= 1.0:
			color = BroadcastUI.HELMET_AMBER
		elif charging:
			color = BroadcastUI.HELMET_CYAN.lerp(BroadcastUI.HELMET_AMBER, charge)
		_draw_reticle(center, color)

	if progress > 0.0:
		draw_arc(center, 22.0, 0.0, TAU, 36, Color(BroadcastUI.HELMET_RIM, 0.5), 4.0, true)
		draw_arc(center, 22.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, BroadcastUI.HELMET_CYAN, 2.5, true)
	elif charging:
		var ring_r := 18.0
		var ring_col := BroadcastUI.HELMET_AMBER if charge >= 1.0 else BroadcastUI.HELMET_CYAN.lerp(BroadcastUI.HELMET_AMBER, charge)
		draw_arc(center, ring_r, 0.0, TAU, 36, Color(BroadcastUI.HELMET_RIM, 0.52), 3.0, true)
		draw_arc(center, ring_r, -PI * 0.5, -PI * 0.5 + TAU * clampf(charge, 0.0, 1.0), 36, ring_col, 2.0, true)
		if charge >= 1.0:
			# Optical lock diamond instead of "READY" text.
			var dr := 23.0
			var dia := PackedVector2Array([
				center + Vector2(0, -dr), center + Vector2(dr, 0),
				center + Vector2(0, dr), center + Vector2(-dr, 0), center + Vector2(0, -dr)
			])
			draw_polyline(dia, Color(BroadcastUI.HELMET_AMBER, 0.85), 1.4, true)
	elif reload > 0.0:
		draw_arc(center, 16.0, 0.0, TAU, 32, Color(BroadcastUI.HELMET_RIM, 0.55), 3.0, true)
		draw_arc(center, 16.0, -PI * 0.5, -PI * 0.5 + TAU * reload, 32, BroadcastUI.HELMET_AMBER, 2.0, true)

	if hit_left > 0.0:
		var hit_color := BroadcastUI.HELMET_AMBER if critical else (BroadcastUI.HELMET_RED if killed else BroadcastUI.HELMET_PAPER)
		var duration := 0.28 if killed else 0.13
		var pulse := 0.0 if Settings.reduced_flash else (hit_left / duration) * (5.5 if critical or killed else 2.8)
		var inner := (12.0 if killed else 9.0) + pulse
		var outer := inner + (8.5 if critical or killed else 5.5)
		for i in 4:
			var direction := Vector2.from_angle(PI / 4.0 + float(i) * PI / 2.0)
			var tip := center + direction * outer
			draw_line(center + direction * inner, tip, Color(BroadcastUI.HELMET_RIM, 0.9), 4.0, true)
			if killed:
				var cap := direction.orthogonal() * 3.5
				draw_line(tip - cap, tip + cap, Color(BroadcastUI.HELMET_RIM, 0.9), 4.0, true)
				draw_line(tip - cap, tip + cap, hit_color, 2.2, true)
			draw_line(center + direction * inner, tip, hit_color, 2.2, true)


func _draw_reticle(center: Vector2, color: Color) -> void:
	var outline := Color(BroadcastUI.HELMET_RIM, 0.82)
	var glow := Color(color.r, color.g, color.b, color.a * 0.24)
	# Crisp collimator center dot.
	draw_circle(center, 2.6, outline)
	draw_circle(center, 1.5, color)
	match style:
		Style.SHOTGUN:
			var r := clampf(spread_px, 14.0, 92.0)
			var arm := clampf(r * 0.34, 6.0, 14.0)
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var corner := center + Vector2(sx * r, sy * r)
					var h_end := corner + Vector2(-sx * arm, 0.0)
					var v_end := corner + Vector2(0.0, -sy * arm)
					draw_line(h_end, corner, outline, 3.6, true)
					draw_line(corner, v_end, outline, 3.6, true)
					draw_line(h_end, corner, color, 1.6, true)
					draw_line(corner, v_end, color, 1.6, true)
			# Subtle rangefinder micro-ticks at 12/3/6/9 o'clock.
			for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(center + d * (r - 2.0), center + d * (r + 2.5), glow, 1.2, true)
		Style.STREAM:
			var r := clampf(spread_px, 16.0, 84.0)
			var span := 0.56
			for base_angle in [0.0, PI]:
				draw_arc(center, r, base_angle - span, base_angle + span, 16, outline, 3.6, true)
				draw_arc(center, r, base_angle - span, base_angle + span, 16, color, 1.6, true)
		Style.LAUNCHER:
			var r := clampf(spread_px, 13.0, 32.0)
			draw_arc(center, r, PI * 0.16, PI * 0.84, 20, outline, 3.4, true)
			draw_arc(center, r, PI * 0.16, PI * 0.84, 20, color, 1.6, true)
			for side in [-1.0, 1.0]:
				var p0 := center + Vector2(side * (r + 3.0), 0.0)
				var p1 := center + Vector2(side * (r + 9.0), 0.0)
				draw_line(p0, p1, outline, 3.4, true)
				draw_line(p0, p1, color, 1.6, true)
		Style.CHARGE:
			var gap := lerpf(clampf(spread_px, 12.0, 26.0), 5.0, charge) if charging else clampf(spread_px, 8.0, 26.0)
			var tick_len := 7.0 if charging else 6.0
			for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(center + direction * gap, center + direction * (gap + tick_len), outline, 3.4, true)
				draw_line(center + direction * gap, center + direction * (gap + tick_len), color, 1.6, true)
		_:
			var gap := clampf(spread_px, 4.5, 76.0)
			var tick_len := 6.0 if ads_tight else 7.5
			for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(center + direction * gap, center + direction * (gap + tick_len), outline, 3.4, true)
				draw_line(center + direction * gap, center + direction * (gap + tick_len), color, 1.6, true)


func _draw_bleed(center: Vector2) -> void:
	var radius := 31.0
	draw_arc(center, radius, 0.0, TAU, 48, Color(BroadcastUI.HELMET_RIM, 0.68), 6.0, true)
	draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * clampf(bleed, 0.0, 1.0), 48, BroadcastUI.HELMET_RED, 3.2, true)
	# Etched dial quadrant ticks.
	for i in 4:
		var d := Vector2.from_angle(float(i) * PI * 0.5)
		draw_line(center + d * (radius - 4.0), center + d * (radius + 4.0), Color(BroadcastUI.HELMET_RED, 0.7), 1.2, true)
	var text := str(bleed_seconds)
	BroadcastUI.helmet_draw_text(self, center + Vector2(-24.0, 9.0), text, 28, BroadcastUI.HELMET_RED, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 0.35)
