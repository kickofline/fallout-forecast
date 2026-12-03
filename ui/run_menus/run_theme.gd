class_name RunTheme
extends RefCounted
## Shared 1987 civil-defense helmet-visor and physical instrument visual kit
## for all in-run menus (starter kit, mutation draft, loadout, vending card,
## pause deck, tape choice, results deck, suit inspector).
##
## Visual rules:
## - Translucent dark smoked visor glass & textured bakelite/brushed steel,
##   never opaque flat web cards or rounded SaaS modals.
## - Amber phosphor primary (#ffb347), cyan telemetry secondary (#5ce1e6),
##   acid green hazards/bio (#a8e858), signal red danger (#ff4d6d).
## - Thin machined strokes, corner calibration brackets, segmented LED gauges,
##   molded keycaps and physical instrument dials. Scanline-friendly.

const FONT := BroadcastUI.FONT

# Core 1987 Civil-Defense / Helmet Visor palette
const AMBER := Color("#ffb347")
const AMBER_HOT := Color("#ffd78a")
const AMBER_DIM := Color("#8c5c1c")
const CYAN := Color("#5ce1e6")
const CYAN_DIM := Color("#276b73")
const ACID := Color("#a8e858")
const DANGER := Color("#ff4d6d")
const PAPER := Color("#ece4cc")
const MUTED := Color("#8ca1ab")

# Physical surfaces
const GLASS := Color(0.028, 0.046, 0.060, 0.78)
const GLASS_DEEP := Color(0.018, 0.030, 0.042, 0.88)
const GLASS_ACTIVE := Color(0.055, 0.088, 0.105, 0.86)
const VISOR_SCRIM := Color(0.012, 0.022, 0.032, 0.54)
const BAKELITE := Color(0.085, 0.095, 0.105, 0.96)
const BAKELITE_DARK := Color(0.048, 0.055, 0.062, 0.98)
const METAL := Color(0.18, 0.21, 0.23, 1.0)
const METAL_HI := Color(0.36, 0.42, 0.46, 1.0)
const INK := Color(0.035, 0.048, 0.060, 1.0)


static func hud_scale() -> float:
	return clampf(Settings.hud_scale if Settings else 1.0, 1.0, 1.15)


## Draw translucent smoked visor glass with faint scanlines, hairline frame
## and machined L-corner reticles (no heavy opaque boxes).
static func draw_visor_glass(canvas: CanvasItem, rect: Rect2, accent: Color,
		highlighted := false, bg_override := Color.TRANSPARENT, corner_len := 12.0) -> void:
	if rect.size.x < 4.0 or rect.size.y < 4.0:
		return
	var fill := bg_override if bg_override.a > 0.0 else (GLASS_ACTIVE if highlighted else GLASS)
	canvas.draw_rect(rect, fill)

	# Subtle top-edge inner glass reflection sheen.
	var sheen := Rect2(rect.position + Vector2(1, 1), Vector2(rect.size.x - 2.0, minf(22.0, rect.size.y * 0.22)))
	canvas.draw_rect(sheen, Color(accent.r, accent.g, accent.b, 0.075 if highlighted else 0.03))

	# Faint horizontal CRT scanlines across the glass.
	var scan_col := Color(0.0, 0.0, 0.0, 0.13)
	var y := rect.position.y + 3.0
	var y_end := rect.end.y - 2.0
	while y < y_end:
		canvas.draw_line(Vector2(rect.position.x + 2.0, y), Vector2(rect.end.x - 2.0, y), scan_col, 1.0)
		y += 4.0

	# Thin machined perimeter hairline.
	var border_col := Color(accent, 0.72 if highlighted else 0.28)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), border_col, false, 1.0)

	# Precision corner reticle brackets.
	var c := minf(corner_len, minf(rect.size.x, rect.size.y) * 0.28)
	var b_col := accent if highlighted else Color(accent, 0.78)
	var w := 2.0 if highlighted else 1.5
	var p0 := rect.position
	var p1 := Vector2(rect.end.x, rect.position.y)
	var p2 := rect.end
	var p3 := Vector2(rect.position.x, rect.end.y)
	canvas.draw_line(p0, p0 + Vector2(c, 0), b_col, w)
	canvas.draw_line(p0, p0 + Vector2(0, c), b_col, w)
	canvas.draw_line(p1, p1 + Vector2(-c, 0), b_col, w)
	canvas.draw_line(p1, p1 + Vector2(0, c), b_col, w)
	canvas.draw_line(p2, p2 + Vector2(-c, 0), b_col, w)
	canvas.draw_line(p2, p2 + Vector2(0, -c), b_col, w)
	canvas.draw_line(p3, p3 + Vector2(c, 0), b_col, w)
	canvas.draw_line(p3, p3 + Vector2(0, -c), b_col, w)


## Draw a physical 1987 bakelite / brushed-steel instrument chassis (VCR deck,
## Geiger console, pause deck) with beveled metallic rim and slotted screws.
static func draw_instrument_chassis(canvas: CanvasItem, rect: Rect2, accent: Color,
		screws := true) -> void:
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	# Drop shadow behind physical housing.
	canvas.draw_rect(Rect2(rect.position + Vector2(4, 5), rect.size), Color(0.0, 0.0, 0.0, 0.42))
	# Outer molded bakelite body.
	canvas.draw_rect(rect, BAKELITE)
	# Brushed-metal grain micro-lines.
	var y := rect.position.y + 4.0
	while y < rect.end.y - 3.0:
		canvas.draw_line(Vector2(rect.position.x + 3.0, y), Vector2(rect.end.x - 3.0, y), Color(1, 1, 1, 0.018), 1.0)
		y += 3.0
	# Top metallic bevel highlight & bottom shadow lip.
	canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), METAL_HI, 1.5)
	canvas.draw_line(Vector2(rect.position.x + 1, rect.end.y - 1), rect.end - Vector2(1, 1), Color(0, 0, 0, 0.65), 2.0)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), METAL, false, 1.5)
	# Inner recessed dark instrument faceplate.
	var inner := rect.grow(-6.0)
	canvas.draw_rect(inner, GLASS_DEEP)
	canvas.draw_rect(inner, Color(accent, 0.42), false, 1.0)
	# Top phosphor accent bar on the faceplate.
	canvas.draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2.0)), Color(accent, 0.85))
	if screws:
		var inset := 12.0
		for pt: Vector2 in [
			rect.position + Vector2(inset, inset),
			Vector2(rect.end.x - inset, rect.position.y + inset),
			Vector2(rect.position.x + inset, rect.end.y - inset),
			rect.end - Vector2(inset, inset),
		]:
			draw_screw(canvas, pt, 3.5)


static func draw_screw(canvas: CanvasItem, center: Vector2, radius := 3.5) -> void:
	canvas.draw_circle(center, radius + 0.8, Color(0, 0, 0, 0.65))
	canvas.draw_circle(center, radius, METAL)
	canvas.draw_arc(center, radius, PI * 1.1, PI * 1.9, 8, METAL_HI, 1.0)
	canvas.draw_line(center + Vector2(-radius * 0.65, -radius * 0.45),
		center + Vector2(radius * 0.65, radius * 0.45), BAKELITE_DARK, 1.3)


## Draw a glowing 1987 indicator LED with recessed metallic collar.
static func draw_led(canvas: CanvasItem, center: Vector2, radius: float, color: Color, lit := true) -> void:
	canvas.draw_circle(center, radius + 1.8, Color(0.02, 0.03, 0.04, 0.9))
	canvas.draw_arc(center, radius + 1.4, 0.0, TAU, 14, METAL, 1.2)
	if lit:
		canvas.draw_circle(center, radius + 3.0, Color(color.r, color.g, color.b, 0.22))
		canvas.draw_circle(center, radius, color)
		canvas.draw_circle(center + Vector2(-radius * 0.28, -radius * 0.28), radius * 0.36, color.lightened(0.65))
	else:
		canvas.draw_circle(center, radius, color.darkened(0.75))


## Draw a segmented 1987 VFD / LED bar meter (replaces flat web ProgressBar).
static func draw_segmented_bar(canvas: CanvasItem, rect: Rect2, ratio: float, color: Color,
		segments := 12, gap := 2.0) -> void:
	if rect.size.x < 6.0 or rect.size.y < 2.0 or segments <= 0:
		return
	var r := clampf(ratio, 0.0, 1.0)
	canvas.draw_rect(rect, Color(0.015, 0.025, 0.035, 0.78))
	var inner := rect.grow(-1.0)
	var seg_w := (inner.size.x - gap * float(segments - 1)) / float(segments)
	if seg_w < 1.5:
		canvas.draw_rect(Rect2(inner.position, Vector2(inner.size.x * r, inner.size.y)), color)
		return
	var exact_lit := r * float(segments)
	var full_lit := int(floor(exact_lit))
	var partial := exact_lit - float(full_lit)
	for i in segments:
		var sx := inner.position.x + float(i) * (seg_w + gap)
		var sr := Rect2(sx, inner.position.y, seg_w, inner.size.y)
		if i < full_lit:
			canvas.draw_rect(sr, color)
			canvas.draw_line(sr.position, Vector2(sr.end.x, sr.position.y), color.lightened(0.35), 1.0)
		elif i == full_lit and partial > 0.12:
			canvas.draw_rect(sr, Color(color.r, color.g, color.b, 0.16))
			canvas.draw_rect(Rect2(sr.position, Vector2(sr.size.x * partial, sr.size.y)), color)
		else:
			canvas.draw_rect(sr, Color(color.r, color.g, color.b, 0.13))


## Draw diagonal caution / hazard stripes (subtle civil-defense trim).
static func draw_hazard_stripe(canvas: CanvasItem, rect: Rect2, color_a: Color,
		color_b := Color(0.03, 0.04, 0.05, 0.85), period := 12.0) -> void:
	if rect.size.x < 4.0 or rect.size.y < 2.0:
		return
	canvas.draw_rect(rect, color_b)
	var h := rect.size.y
	var x := rect.position.x - h
	while x < rect.end.x + h:
		var x0 := clampf(x, rect.position.x, rect.end.x)
		var x1 := clampf(x + period * 0.45, rect.position.x, rect.end.x)
		var bx0 := clampf(x + h * 0.65, rect.position.x, rect.end.x)
		var bx1 := clampf(x + h * 0.65 + period * 0.45, rect.position.x, rect.end.x)
		if x1 > x0 or bx1 > bx0:
			var poly := PackedVector2Array([
				Vector2(x0, rect.position.y),
				Vector2(x1, rect.position.y),
				Vector2(bx1, rect.end.y),
				Vector2(bx0, rect.end.y),
			])
			canvas.draw_colored_polygon(poly, color_a)
		x += period


## Draw a physical 1987 molded keycap / gamepad button glyph at `at` (top-left).
## Returns the rendered width so callers can chain glyphs horizontally.
static func draw_keycap(canvas: CanvasItem, at: Vector2, glyph: String, accent := AMBER,
		font_size := 16, active := false) -> float:
	var text_w := FONT.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var w := maxf(text_w + 12.0, float(font_size) + 6.0)
	var h := float(font_size) + 6.0
	var rect := Rect2(at, Vector2(w, h))
	# Molded keycap base shadow (gives tactile physical height).
	canvas.draw_rect(Rect2(at + Vector2(0, 2.0), Vector2(w, h)), Color(0.0, 0.0, 0.0, 0.65))
	var face := accent if active else Color(0.08, 0.11, 0.14, 0.94)
	var border := accent if active else Color(accent, 0.72)
	var fg := INK if active else accent
	canvas.draw_rect(rect, face)
	canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1),
		Color(1, 1, 1, 0.25 if active else 0.12), 1.0)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), border, false, 1.2)
	canvas.draw_string(FONT, at + Vector2(0.0, float(font_size) + 1.0), glyph,
		HORIZONTAL_ALIGNMENT_CENTER, w, font_size, fg)
	return w


## Draw a recessed mechanical split-flap / tape-counter odometer box.
static func draw_odometer(canvas: CanvasItem, rect: Rect2, text: String, color := AMBER,
		font_size := 34) -> void:
	if rect.size.x < 10.0 or rect.size.y < 10.0:
		return
	canvas.draw_rect(rect, BAKELITE_DARK)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), METAL, false, 1.5)
	var chars := text.length()
	if chars <= 0:
		return
	var inner := rect.grow(-3.0)
	var cell_w := inner.size.x / float(chars)
	for i in chars:
		var ch := text.substr(i, 1)
		var cr := Rect2(inner.position.x + float(i) * cell_w + 1.0, inner.position.y, maxf(cell_w - 2.0, 4.0), inner.size.y)
		if ch == ":" or ch == "/":
			canvas.draw_string(FONT, Vector2(cr.position.x, cr.position.y + cr.size.y * 0.74), ch,
				HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, font_size, Color(color, 0.65))
			continue
		# Individual mechanical digit drum cell.
		canvas.draw_rect(cr, Color(0.02, 0.03, 0.04, 0.98))
		canvas.draw_rect(Rect2(cr.position, Vector2(cr.size.x, cr.size.y * 0.18)), Color(0, 0, 0, 0.45))
		canvas.draw_rect(Rect2(Vector2(cr.position.x, cr.end.y - cr.size.y * 0.18), Vector2(cr.size.x, cr.size.y * 0.18)), Color(0, 0, 0, 0.45))
		canvas.draw_line(Vector2(cr.position.x, cr.get_center().y), Vector2(cr.end.x, cr.get_center().y), Color(0, 0, 0, 0.55), 1.0)
		canvas.draw_rect(cr, Color(METAL, 0.55), false, 1.0)
		canvas.draw_string(FONT, Vector2(cr.position.x, cr.position.y + cr.size.y * 0.76), ch,
			HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, font_size, color)


## Draw an animated 1987 VHS cassette tape spool.
static func draw_cassette_reel(canvas: CanvasItem, center: Vector2, radius: float,
		angle: float, accent := AMBER, tape_fill := 0.72) -> void:
	# Outer cassette window cutout.
	canvas.draw_circle(center, radius + 3.0, Color(0.015, 0.02, 0.028, 0.96))
	# Wound magnetic tape pack ring.
	var pack_r := lerpf(radius * 0.48, radius * 0.96, clampf(tape_fill, 0.1, 1.0))
	canvas.draw_circle(center, pack_r, Color(0.06, 0.055, 0.05, 1.0))
	canvas.draw_arc(center, pack_r, 0.0, TAU, 28, Color(0.16, 0.14, 0.12, 0.8), 1.2)
	# White/cream VHS plastic hub.
	var hub_r := radius * 0.46
	canvas.draw_circle(center, hub_r, PAPER.darkened(0.12))
	canvas.draw_circle(center, hub_r * 0.55, BAKELITE_DARK)
	# 6 rotating drive teeth.
	for i in 6:
		var a := angle + float(i) * TAU / 6.0
		var d := Vector2.from_angle(a)
		canvas.draw_line(center + d * (hub_r * 0.45), center + d * (hub_r * 0.94), BAKELITE_DARK, 2.2)
	# Accent alignment mark on the spool so rotation reads immediately.
	var mark_d := Vector2.from_angle(angle)
	canvas.draw_circle(center + mark_d * (hub_r * 0.74), maxf(1.8, radius * 0.07), accent)
	canvas.draw_arc(center, radius + 2.5, 0.0, TAU, 28, Color(accent, 0.45), 1.2)


## Draw visor telemetry horizon rails (top and bottom thin calibration hairlines
## that ground floating overlays inside the gas-mask visor without boxing them).
static func draw_visor_rails(canvas: CanvasItem, rect: Rect2, accent := AMBER,
		margin_x := 28.0, top_y := 18.0, bottom_y := 18.0) -> void:
	var w := rect.size.x
	var h := rect.size.y
	if w < 120.0 or h < 120.0:
		return
	var line_col := Color(accent, 0.24)
	var tick_col := Color(accent, 0.45)
	# Top horizontal calibration rail with center break.
	var ty := rect.position.y + top_y
	var by := rect.end.y - bottom_y
	var mid := rect.get_center().x
	canvas.draw_line(Vector2(margin_x, ty), Vector2(mid - 160.0, ty), line_col, 1.0)
	canvas.draw_line(Vector2(mid + 160.0, ty), Vector2(w - margin_x, ty), line_col, 1.0)
	canvas.draw_line(Vector2(margin_x, by), Vector2(mid - 140.0, by), line_col, 1.0)
	canvas.draw_line(Vector2(mid + 140.0, by), Vector2(w - margin_x, by), line_col, 1.0)
	# Small reticle ticks at corners.
	for x: float in [margin_x, w - margin_x]:
		canvas.draw_line(Vector2(x, ty), Vector2(x, ty + 10.0), tick_col, 1.5)
		canvas.draw_line(Vector2(x, by), Vector2(x, by - 10.0), tick_col, 1.5)


## Style a Button as a physical 1987 mechanical instrument switch / VCR key.
static func style_key_button(button: Button, accent := AMBER, primary := false, quiet := false) -> void:
	var pad_y := 6 if quiet else 9
	var pad_x := 12 if quiet else 16
	var left_w := 5 if primary else (2 if quiet else 4)
	var bg_norm := Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.22, 0.92) if primary else (Color(0.06, 0.08, 0.10, 0.78) if quiet else Color(0.08, 0.10, 0.12, 0.94))
	var bg_hov := Color(accent.r * 0.34, accent.g * 0.34, accent.b * 0.34, 0.96) if primary else Color(accent.r * 0.20, accent.g * 0.20, accent.b * 0.20, 0.95)
	var bg_prs := Color(accent.r * 0.14, accent.g * 0.14, accent.b * 0.14, 0.98)
	var bg_dis := Color(0.04, 0.05, 0.06, 0.72)
	var b_norm := accent if primary else Color(accent, 0.38 if quiet else 0.52)
	button.add_theme_stylebox_override("normal", _mech_box(bg_norm, b_norm, left_w, pad_y, pad_x))
	button.add_theme_stylebox_override("hover", _mech_box(bg_hov, accent, left_w + 1, pad_y, pad_x))
	button.add_theme_stylebox_override("pressed", _mech_box(bg_prs, accent.lightened(0.2), left_w, pad_y + 1, pad_x))
	button.add_theme_stylebox_override("disabled", _mech_box(bg_dis, Color(MUTED, 0.22), left_w, pad_y, pad_x))
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = accent
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_font_override("font", FONT)
	button.add_theme_font_size_override("font_size", 20 if quiet else 24)
	button.add_theme_color_override("font_color", PAPER if not primary else accent.lightened(0.35))
	button.add_theme_color_override("font_focus_color", accent.lightened(0.2))
	button.add_theme_color_override("font_hover_color", accent.lightened(0.25))
	button.add_theme_color_override("font_pressed_color", PAPER)
	button.add_theme_color_override("font_disabled_color", Color(MUTED, 0.45))


static func _mech_box(bg: Color, border: Color, left_w: int, pad_y: int, pad_x: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.border_width_left = left_w
	s.border_width_top = 1
	s.border_width_right = 1
	s.border_width_bottom = 2
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


## Lightweight SegmentedBar Control for layout containers where a ProgressBar
## previously lived (e.g. vitals, timers, stat rows).
class SegmentedBar extends Control:
	var value := 0.0:
		set(v):
			if not is_equal_approx(value, v):
				value = v
				queue_redraw()
	var max_value := 1.0:
		set(v):
			if not is_equal_approx(max_value, v):
				max_value = maxf(v, 0.001)
				queue_redraw()
	var color := RunTheme.AMBER:
		set(v):
			if color != v:
				color = v
				queue_redraw()
	var segments := 12:
		set(v):
			if segments != v:
				segments = maxi(1, v)
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		RunTheme.draw_segmented_bar(self, Rect2(Vector2.ZERO, size), value / maxf(max_value, 0.001), color, segments)


## Reusable horizontal glyph hint bar: renders molded keycaps + 1-word tags
## instead of prose sentences. Pass `items` as [[key_glyph, label, color], ...].
class KeyGlyphBar extends Control:
	var items: Array = []:
		set(v):
			items = v
			queue_redraw()
	var font_size := 16

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 26)

	func _draw() -> void:
		if items.is_empty():
			return
		var total_w := 0.0
		var sep := 18.0
		var widths: Array[float] = []
		for entry in items:
			var key_s: String = str(entry[0])
			var lbl_s: String = str(entry[1])
			var kw := maxf(RunTheme.FONT.get_string_size(key_s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 12.0, float(font_size) + 6.0)
			var lw := 0.0 if lbl_s.is_empty() else (6.0 + RunTheme.FONT.get_string_size(lbl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
			widths.append(kw + lw)
			total_w += kw + lw
		total_w += sep * float(maxi(0, items.size() - 1))
		var x := (size.x - total_w) * 0.5
		var y := (size.y - (float(font_size) + 6.0)) * 0.5
		for i in items.size():
			var entry: Array = items[i]
			var key_s: String = str(entry[0])
			var lbl_s: String = str(entry[1])
			var col: Color = entry[2] if entry.size() > 2 else RunTheme.AMBER
			var kw := RunTheme.draw_keycap(self, Vector2(x, y), key_s, col, font_size, false)
			x += kw
			if not lbl_s.is_empty():
				x += 6.0
				draw_string(RunTheme.FONT, Vector2(x, y + float(font_size) + 1.0), lbl_s,
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, RunTheme.MUTED)
				x += RunTheme.FONT.get_string_size(lbl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			x += sep
