class_name GameIcon
extends Control
## Small geometric pictograms shared by cards, HUD and world signage.

const SCRAP_GEAR := preload("res://weapons/scrap_gear.gd")

static var _scrap_outline := SCRAP_GEAR.outline()

@export var kind := "health":
	set(v):
		if kind != v:
			kind = v
			queue_redraw()
@export var color := Color("#e8e9d5"):
	set(v):
		if color != v:
			color = v
			queue_redraw()
var value := 1.0:
	set(v):
		if not is_equal_approx(value, v):
			value = v
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _draw() -> void:
	var scale_factor := minf(size.x, size.y) / 64.0
	draw_set_transform(size * 0.5, 0.0, Vector2.ONE * scale_factor)
	match kind:
		"health", "regen":
			draw_rect(Rect2(-6, -22, 12, 44), color)
			draw_rect(Rect2(-22, -6, 44, 12), color)
			if kind == "regen":
				draw_line(Vector2(-25, 25), Vector2(25, -25), Color("#ff5689"), 6, true)
		"suit", "armor", "department":
			var shield := PackedVector2Array([Vector2(-23,-23),Vector2(23,-23),Vector2(20,9),Vector2(0,27),Vector2(-20,9)])
			draw_colored_polygon(shield, color * Color(1,1,1,0.2))
			shield.append(shield[0])
			draw_polyline(shield, color, 4, true)
			draw_line(Vector2(0,-15), Vector2(0,14), color, 4, true)
		"spores":
			for i in 7:
				var direction := Vector2.from_angle(i * TAU / 7.0)
				draw_line(direction * 9, direction * 24, color, 3, true)
				draw_circle(direction * 24, 4, color)
			draw_circle(Vector2.ZERO, 11, color)
		"swarm", "enemy":
			var count := 3 if kind == "swarm" else 1
			for i in count:
				var center := Vector2((i - (count - 1)*0.5)*19, -6 if i % 2 == 0 else 6)
				draw_circle(center, 8, color)
				draw_line(center + Vector2(-8,18), center + Vector2(8,18), color, 8, true)
		"runners":
			draw_circle(Vector2(8,-22), 6, color)
			_line([Vector2(0,-12), Vector2(-6,5), Vector2(-22,21)], 6)
			_line([Vector2(-6,5), Vector2(12,10), Vector2(18,24)], 6)
			_line([Vector2(-12,-5), Vector2(0,-12), Vector2(14,-3), Vector2(25,-7)], 4)
		"splitters":
			_line([Vector2(0,-26),Vector2(0,-5),Vector2(-20,20)], 6)
			_line([Vector2(0,-5),Vector2(20,20)], 6)
			draw_circle(Vector2(-20,20), 7, color)
			draw_circle(Vector2(20,20), 7, color)
		"ammo":
			for x in [-16, 0, 16]:
				draw_rect(Rect2(x-5,-12,10,33), color)
				draw_colored_polygon(PackedVector2Array([Vector2(x-5,-12),Vector2(x,-23),Vector2(x+5,-12)]), color)
		"shower":
			_line([Vector2(-20,25),Vector2(-20,-20),Vector2(4,-20),Vector2(15,-8)], 4)
			draw_line(Vector2(3,-7),Vector2(24,-7),color,5,true)
			for x in [6,14,22]:
				draw_line(Vector2(x,1),Vector2(x-4,19),color,3,true)
		"weather":
			for i in 3:
				draw_circle(Vector2(-16+i*16,-12), 10, color)
			for i in ceili(value * 5):
				var x := -22+i*10
				draw_line(Vector2(x,5),Vector2(x-6,23),color,3,true)
		"lever":
			draw_rect(Rect2(-25,12,50,15), color)
			var end := Vector2(18,-23).lerp(Vector2(-18,7),value)
			draw_line(Vector2(0,12),end,color,6,true)
			draw_circle(end,9,Color("#ff5689"))
		"unlock":
			draw_rect(Rect2(-20,-2,40,28),color)
			draw_arc(Vector2(0,-4),15,PI,TAU,20,color,4,true)
		"bus":
			draw_rect(Rect2(-23,-23,46,40),color,false,4)
			draw_rect(Rect2(-15,-15,30,13),color)
			for x in [-15,15]:
				draw_circle(Vector2(x,22),5,color)
		"park":
			draw_colored_polygon(PackedVector2Array([Vector2(0,-27),Vector2(25,12),Vector2(-25,12)]),color)
			draw_rect(Rect2(-4,12,8,17),color)
		# Ping wheel (ui/ping_hud.gd).
		"go":
			draw_arc(Vector2(0,-8), 15, 0, TAU, 24, color, 5, true)
			draw_colored_polygon(PackedVector2Array([Vector2(-13,0),Vector2(13,0),Vector2(0,27)]), color)
			draw_circle(Vector2(0,-8), 5, color)
		"danger":
			var triangle := PackedVector2Array([Vector2(0,-26),Vector2(26,22),Vector2(-26,22)])
			draw_colored_polygon(triangle, color * Color(1,1,1,0.2))
			triangle.append(triangle[0])
			draw_polyline(triangle, color, 5, true)
			draw_line(Vector2(0,-10), Vector2(0,7), color, 6, true)
			draw_circle(Vector2(0,15), 3.5, color)
		"crate":
			draw_rect(Rect2(-22,-18,44,38), color, false, 5)
			draw_line(Vector2(-22,-6), Vector2(22,-6), color, 4, true)
			draw_rect(Rect2(-5,-10,10,9), color)
		"shelter":
			_line([Vector2(-27,4),Vector2(0,-17),Vector2(27,4)], 6)
			draw_line(Vector2(-19,4), Vector2(-19,27), color, 4, true)
			draw_line(Vector2(19,4), Vector2(19,27), color, 4, true)
			for x in [-12, 0, 12]:
				draw_line(Vector2(x+3,-31), Vector2(x,-24), color * Color(1,1,1,0.6), 3, true)
		# HUD status glyphs (ui/hud.gd).
		"rain":
			draw_colored_polygon(PackedVector2Array([Vector2(0,-27),Vector2(15,4),Vector2(10,18),
				Vector2(0,23),Vector2(-10,18),Vector2(-15,4)]), color)
		"skull":
			draw_circle(Vector2(0,-5), 21, color)
			draw_rect(Rect2(-12,8,24,17), color)
			draw_circle(Vector2(-8,-5), 6, Color(0.05,0.08,0.12))
			draw_circle(Vector2(8,-5), 6, Color(0.05,0.08,0.12))
			for x in [-6, 0, 6]:
				draw_line(Vector2(x,15), Vector2(x,25), Color(0.05,0.08,0.12), 2)
		"scrap":
			draw_set_transform(size * 0.5, 0.0, Vector2.ONE * scale_factor * 24.5)
			for i in _scrap_outline.size():
				var a := _scrap_outline[i]
				var b := _scrap_outline[(i + 1) % _scrap_outline.size()]
				draw_colored_polygon(PackedVector2Array([a, b, SCRAP_GEAR.bore_point(b), SCRAP_GEAR.bore_point(a)]), color)
		"check":
			_line([Vector2(-22,0),Vector2(-6,16),Vector2(22,-16)], 7)
		# Extra enemy mutations.
		"conductors":
			_line([Vector2(6,-26), Vector2(-10,-2), Vector2(4,-2), Vector2(-8,26)], 6)
			draw_circle(Vector2(6,-26), 4, color)
			draw_circle(Vector2(-8,26), 4, color)
		"molting":
			_line([Vector2(-22,12), Vector2(0,-22), Vector2(22,12)], 5)
			_line([Vector2(-14,22), Vector2(0,-4), Vector2(14,22)], 4)
			draw_line(Vector2(0,-22), Vector2(0,22), color * Color(1,1,1,0.5), 3, true)
		"undertow":
			draw_arc(Vector2.ZERO, 22, 0.2, PI * 1.4, 20, color, 5, true)
			draw_arc(Vector2.ZERO, 12, PI, TAU + 0.6, 16, color, 4, true)
			draw_circle(Vector2.ZERO, 4, color)
		"static_charge":
			draw_circle(Vector2.ZERO, 16, color, false, 4, true)
			_line([Vector2(3,-12), Vector2(-5,0), Vector2(3,0), Vector2(-3,12)], 4)
			for i in 6:
				var d := Vector2.from_angle(i * TAU / 6.0)
				draw_line(d * 20, d * 27, color, 3, true)
		"pressure_front":
			_line([Vector2(-26,0), Vector2(-9,0)], 5)
			_line([Vector2(-15,-8), Vector2(-8,0), Vector2(-15,8)], 4)
			_line([Vector2(26,0), Vector2(9,0)], 5)
			_line([Vector2(15,-8), Vector2(8,0), Vector2(15,8)], 4)
			draw_rect(Rect2(-5, -20, 10, 40), color)
		"false_clearing":
			draw_arc(Vector2(-8,-8), 11, 0, TAU, 18, color, 4, true)
			draw_circle(Vector2(6,4), 10, color)
			draw_circle(Vector2(-6,8), 9, color)
			draw_circle(Vector2(14,10), 8, color)
			draw_line(Vector2(-20,24), Vector2(22,-18), Color("#ff5689"), 4, true)
		# Player bio-mutations.
		"acid_blood":
			var drop := PackedVector2Array([Vector2(0,-25), Vector2(16,4), Vector2(10,20), Vector2(-10,20), Vector2(-16,4)])
			draw_colored_polygon(drop, color * Color(1,1,1,0.3))
			drop.append(drop[0])
			draw_polyline(drop, color, 4, true)
			draw_circle(Vector2(-22,-6), 4, color)
			draw_circle(Vector2(22,-4), 3.5, color)
		"chitin_suit":
			var hex := PackedVector2Array([Vector2(0,-25), Vector2(22,-12), Vector2(22,12), Vector2(0,25), Vector2(-22,12), Vector2(-22,-12)])
			draw_colored_polygon(hex, color * Color(1,1,1,0.22))
			hex.append(hex[0])
			draw_polyline(hex, color, 4, true)
			draw_line(Vector2(-14,0), Vector2(14,0), color, 4, true)
			draw_line(Vector2(0,-14), Vector2(0,14), color, 4, true)
		"adrenaline_glands":
			_line([Vector2(-20,16), Vector2(0,-4), Vector2(20,16)], 6)
			_line([Vector2(-20,-2), Vector2(0,-22), Vector2(20,-2)], 6)
		"bone_piercer":
			draw_circle(Vector2.ZERO, 15, color, false, 4, true)
			draw_line(Vector2(-26,18), Vector2(24,-18), color, 5, true)
			_line([Vector2(12,-20), Vector2(25,-19), Vector2(21,-6)], 4)
		"reflex_tendons":
			_line([Vector2(-22,-16), Vector2(-4,0), Vector2(-22,16)], 6)
			_line([Vector2(0,-16), Vector2(18,0), Vector2(0,16)], 6)
		"magnet_hands":
			draw_arc(Vector2(0,-2), 18, PI, TAU, 20, color, 6, true)
			draw_line(Vector2(-18,-2), Vector2(-18,18), color, 6, true)
			draw_line(Vector2(18,-2), Vector2(18,18), color, 6, true)
			draw_rect(Rect2(-22, 14, 8, 8), Color("#ff5689"))
			draw_rect(Rect2(14, 14, 8, 8), Color("#5ce8ff"))
		"voltaic_veins":
			_line([Vector2(-22,-16), Vector2(-4,-4), Vector2(-10,8), Vector2(22,18)], 5)
			_line([Vector2(-4,-4), Vector2(18,-18)], 4)
			draw_circle(Vector2(-22,-16), 5, color)
			draw_circle(Vector2(18,-18), 5, color)
			draw_circle(Vector2(22,18), 5, color)
		"vampiric_siphon":
			var siphon := PackedVector2Array([Vector2(0,-24), Vector2(18,4), Vector2(0,24), Vector2(-18,4)])
			draw_colored_polygon(siphon, color * Color(1,1,1,0.28))
			siphon.append(siphon[0])
			draw_polyline(siphon, color, 4, true)
			draw_line(Vector2(-8,2), Vector2(8,2), color, 4, true)
			draw_line(Vector2(0,-6), Vector2(0,10), color, 4, true)
		"blast_glands":
			for i in 8:
				var d := Vector2.from_angle(i * TAU / 8.0)
				draw_line(d * 6, d * (26 if i % 2 == 0 else 17), color, 4, true)
			draw_circle(Vector2.ZERO, 7, color)
		"hydro_skin":
			draw_arc(Vector2.ZERO, 22, 0, TAU, 24, color, 4, true)
			var droplet := PackedVector2Array([Vector2(0,-14), Vector2(10,4), Vector2(0,13), Vector2(-10,4)])
			draw_colored_polygon(droplet, color)
		"hyper_focus":
			draw_circle(Vector2.ZERO, 17, color, false, 4, true)
			draw_circle(Vector2.ZERO, 4, color)
			draw_line(Vector2(0,-26), Vector2(0,-11), color, 4, true)
			draw_line(Vector2(0,11), Vector2(0,26), color, 4, true)
			draw_line(Vector2(-26,0), Vector2(-11,0), color, 4, true)
			draw_line(Vector2(11,0), Vector2(26,0), color, 4, true)
		_:
			draw_circle(Vector2.ZERO, 20, color, false, 4, true)


func _line(points: Array, width: float) -> void:
	draw_polyline(PackedVector2Array(points), color, width, true)


# ------------------------------------------------------------------ helmet visor glyph helper
static func helmet_draw_glyph(canvas: CanvasItem, center: Vector2, kind: String, tint: Color,
		side := 16.0, val := 1.0) -> void:
	var u := side / 32.0
	var ink := Color(BroadcastUI.HELMET_RIM, 0.8 * tint.a)
	var p := func(x: float, y: float) -> Vector2: return center + Vector2(x * u, y * u)
	match kind:
		"filter":
			# Respirator filter cartridge silhouette with intake slots.
			var r := Rect2(p.call(-10, -11), Vector2(20, 22) * u)
			canvas.draw_rect(r, Color(tint, 0.14 * tint.a))
			canvas.draw_rect(r, tint, false, maxf(1.2, 2.0 * u))
			canvas.draw_rect(Rect2(p.call(-5, -15), Vector2(10, 4) * u), tint)
			for y in [-5.0, 0.0, 5.0]:
				canvas.draw_line(p.call(-6, y), p.call(6, y), tint, maxf(1.0, 1.8 * u), true)
		"hazmat_suit":
			var width := maxf(1.4, 2.2 * u)
			# The hood arc meets the shoulders of the one-piece suit.
			canvas.draw_arc(p.call(0, -7.5), 7.0 * u, PI, TAU, 12, tint, width, true)
			canvas.draw_polyline(PackedVector2Array([
				p.call(7, -7.5), p.call(10, -5), p.call(13.5, 1), p.call(10.5, 3.5), p.call(7, 0),
				p.call(7, 5), p.call(8, 11), p.call(8.5, 14.5), p.call(2.5, 14.5), p.call(1.5, 7.5),
				p.call(-1.5, 7.5), p.call(-2.5, 14.5), p.call(-8.5, 14.5), p.call(-8, 11), p.call(-7, 5),
				p.call(-7, 0), p.call(-10.5, 3.5), p.call(-13.5, 1), p.call(-10, -5), p.call(-7, -7.5),
			]), tint, width, true)
			canvas.draw_line(p.call(-4.2, -9.2), p.call(4.2, -9.2), tint.lightened(0.24), maxf(1.0, 1.8 * u), true)
			var seam := Color(tint, 0.65 * tint.a)
			canvas.draw_line(p.call(-6.5, 4.5), p.call(6.5, 4.5), seam, width * 0.8, true)
			canvas.draw_line(p.call(-12.2, -0.8), p.call(-9.1, 1.9), seam, width * 0.8, true)
			canvas.draw_line(p.call(12.2, -0.8), p.call(9.1, 1.9), seam, width * 0.8, true)
		"ecg":
			var pts := PackedVector2Array([
				p.call(-14, 1), p.call(-7, 1), p.call(-4, -9), p.call(0, 10),
				p.call(4, -5), p.call(7, 1), p.call(14, 1)
			])
			canvas.draw_polyline(pts, ink, maxf(2.4, 3.6 * u), true)
			canvas.draw_polyline(pts, tint, maxf(1.2, 2.0 * u), true)
		"geiger":
			canvas.draw_circle(center, 3.0 * u, tint)
			for i in 3:
				var a0 := -PI * 0.5 + i * TAU / 3.0 - 0.38
				var a1 := a0 + 0.76
				canvas.draw_arc(center, 9.5 * u, a0, a1, 8, tint, maxf(2.0, 4.5 * u), true)
		"shelter":
			var roof := PackedVector2Array([p.call(-13, 1), p.call(0, -11), p.call(13, 1)])
			canvas.draw_polyline(roof, ink, maxf(3.0, 4.5 * u), true)
			canvas.draw_polyline(roof, tint, maxf(1.5, 2.4 * u), true)
			canvas.draw_line(p.call(-9, 1), p.call(-9, 12), tint, maxf(1.2, 2.0 * u), true)
			canvas.draw_line(p.call(9, 1), p.call(9, 12), tint, maxf(1.2, 2.0 * u), true)
			canvas.draw_line(p.call(-9, 12), p.call(9, 12), Color(tint, 0.5 * tint.a), maxf(1.0, 1.5 * u), true)
		"rain":
			# Drop with driving streaks beside it: exposed to falling rain.
			var drop := PackedVector2Array([p.call(2, -9), p.call(8, 3), p.call(6, 9), p.call(2, 11), p.call(-2, 9), p.call(-4, 3)])
			canvas.draw_colored_polygon(drop, Color(tint, 0.3 * tint.a))
			var loop := drop.duplicate()
			loop.append(drop[0])
			canvas.draw_polyline(loop, tint, maxf(1.2, 2.0 * u), true)
			canvas.draw_circle(p.call(0, 4), 1.3 * u, Color(1, 1, 1, 0.6 * tint.a))
			var ph := 0.0 if BroadcastUI.reduced_flash() else fmod(float(Time.get_ticks_msec()) / 600.0, 1.0)
			for i in 2:
				var y := -12.0 + i * 9.0 + ph * 4.0
				canvas.draw_line(p.call(-8, y), p.call(-11, y + 6.0), Color(tint, 0.8 * tint.a), maxf(1.0, 1.4 * u), true)
		"puddle":
			var drop2 := PackedVector2Array([p.call(0, -13), p.call(5, -3), p.call(0, 1), p.call(-5, -3)])
			canvas.draw_colored_polygon(drop2, tint)
			canvas.draw_arc(p.call(0, 7), 11.0 * u, PI * 0.12, PI * 0.88, 12, tint, maxf(1.3, 2.0 * u), true)
			canvas.draw_line(p.call(-12, 6), p.call(12, 6), tint, maxf(1.2, 2.0 * u), true)
		"leak":
			var cr := PackedVector2Array([p.call(-5, -12), p.call(2, -3), p.call(-3, 2), p.call(5, 12)])
			canvas.draw_polyline(cr, ink, maxf(3.0, 4.5 * u), true)
			canvas.draw_polyline(cr, tint, maxf(1.5, 2.4 * u), true)
			canvas.draw_circle(p.call(9, 5), 2.5 * u, tint)
		"repair":
			canvas.draw_rect(Rect2(p.call(-3, -10), Vector2(6, 20) * u), tint)
			canvas.draw_rect(Rect2(p.call(-10, -3), Vector2(20, 6) * u), tint)
			canvas.draw_arc(center, 13.0 * u, -PI * 0.75, PI * 0.25, 12, Color(tint, 0.65 * tint.a), maxf(1.0, 1.6 * u), true)
		"flare":
			var flame := PackedVector2Array([p.call(0, -13), p.call(7, -1), p.call(4, 9), p.call(-4, 9), p.call(-7, -1)])
			canvas.draw_colored_polygon(flame, Color(tint, 0.35 * tint.a))
			var fl := flame.duplicate()
			fl.append(flame[0])
			canvas.draw_polyline(fl, tint, maxf(1.2, 2.0 * u), true)
			canvas.draw_line(p.call(-7, 12), p.call(7, 12), tint, maxf(1.4, 2.2 * u), true)
		"shower":
			canvas.draw_polyline(PackedVector2Array([p.call(-10, 12), p.call(-10, -10), p.call(3, -10), p.call(8, -4)]), tint, maxf(1.2, 2.0 * u), true)
			canvas.draw_line(p.call(2, -3), p.call(12, -3), tint, maxf(1.5, 2.4 * u), true)
			for x in [3.0, 7.0, 11.0]:
				canvas.draw_line(p.call(x, 1), p.call(x - 2, 10), tint, maxf(1.0, 1.5 * u), true)
		"static":
			var bolt := PackedVector2Array([p.call(3, -13), p.call(-6, 0), p.call(1, 0), p.call(-3, 13), p.call(7, -2), p.call(0, -2)])
			canvas.draw_colored_polygon(bolt, tint)
		"jam":
			canvas.draw_line(p.call(-9, -9), p.call(9, 9), tint, maxf(1.8, 2.8 * u), true)
			canvas.draw_line(p.call(9, -9), p.call(-9, 9), tint, maxf(1.8, 2.8 * u), true)
			canvas.draw_rect(Rect2(p.call(-11, -11), Vector2(22, 22) * u), Color(tint, 0.7 * tint.a), false, maxf(1.0, 1.5 * u))
		"ammo":
			for x in [-7.0, 0.0, 7.0]:
				canvas.draw_rect(Rect2(p.call(x - 2, -5), Vector2(4, 15) * u), tint)
				canvas.draw_colored_polygon(PackedVector2Array([p.call(x - 2, -5), p.call(x, -11), p.call(x + 2, -5)]), tint)
		"reload":
			canvas.draw_arc(center, 9.5 * u, 0.4, TAU - 0.5, 16, tint, maxf(1.4, 2.2 * u), true)
			canvas.draw_colored_polygon(PackedVector2Array([p.call(10, -5), p.call(5, -11), p.call(12, -10)]), tint)
		"pack":
			var r := Rect2(p.call(-11, -9), Vector2(22, 18) * u)
			canvas.draw_rect(r, tint, false, maxf(1.2, 1.8 * u))
			canvas.draw_line(p.call(-11, -2), p.call(11, -2), tint, maxf(1.0, 1.5 * u), true)
			canvas.draw_line(p.call(-3, -9), p.call(-3, 9), Color(tint, 0.55 * tint.a), maxf(1.0, 1.3 * u), true)
			canvas.draw_line(p.call(3, -9), p.call(3, 9), Color(tint, 0.55 * tint.a), maxf(1.0, 1.3 * u), true)
		"drop_arrow":
			canvas.draw_line(p.call(0, -10), p.call(0, 7), tint, maxf(1.3, 2.0 * u), true)
			canvas.draw_polyline(PackedVector2Array([p.call(-6, 2), p.call(0, 8), p.call(6, 2)]), tint, maxf(1.3, 2.0 * u), true)
			canvas.draw_line(p.call(-8, 11), p.call(8, 11), tint, maxf(1.2, 1.8 * u), true)
		"ready":
			canvas.draw_colored_polygon(PackedVector2Array([p.call(-7, -9), p.call(10, 0), p.call(-7, 9)]), tint)
		"drop":
			canvas.draw_arc(p.call(0, -3), 10.5 * u, PI, TAU, 14, tint, maxf(1.4, 2.2 * u), true)
			canvas.draw_line(p.call(-9, -3), p.call(-4, 4), tint, maxf(1.0, 1.5 * u), true)
			canvas.draw_line(p.call(9, -3), p.call(4, 4), tint, maxf(1.0, 1.5 * u), true)
			canvas.draw_rect(Rect2(p.call(-5, 4), Vector2(10, 8) * u), tint)
		"supply":
			canvas.draw_rect(Rect2(p.call(-10, -10), Vector2(20, 20) * u), tint, false, maxf(1.3, 2.0 * u))
			canvas.draw_line(p.call(-10, -2), p.call(10, -2), tint, maxf(1.2, 1.8 * u), true)
			canvas.draw_rect(Rect2(p.call(-3, -5), Vector2(6, 5) * u), tint)
		"revive":
			canvas.draw_rect(Rect2(p.call(-3, -11), Vector2(6, 22) * u), tint)
			canvas.draw_rect(Rect2(p.call(-11, -3), Vector2(22, 6) * u), tint)
		"skull":
			canvas.draw_circle(p.call(0, -2), 9.5 * u, tint)
			canvas.draw_rect(Rect2(p.call(-5.5, 4), Vector2(11, 7) * u), tint)
			canvas.draw_circle(p.call(-3.5, -2), 2.5 * u, ink)
			canvas.draw_circle(p.call(3.5, -2), 2.5 * u, ink)
		"bite":
			canvas.draw_polyline(PackedVector2Array([p.call(-11, -6), p.call(-6, 5), p.call(-1, -4), p.call(4, 5), p.call(11, -6)]), tint, maxf(1.6, 2.4 * u), true)
		"cam":
			canvas.draw_rect(Rect2(p.call(-12, -8), Vector2(17, 16) * u), tint, false, maxf(1.2, 2.0 * u))
			canvas.draw_colored_polygon(PackedVector2Array([p.call(5, -4), p.call(13, -8), p.call(13, 8), p.call(5, 4)]), tint)
			canvas.draw_circle(p.call(-4, 0), 3.0 * u, tint)
		"scrap":
			canvas.draw_arc(center, 7.0 * u, 0.0, TAU, 12, tint, maxf(1.5, 2.4 * u), true)
			for i in 6:
				var d := Vector2.from_angle(i * TAU / 6.0)
				canvas.draw_line(center + d * (7.0 * u), center + d * (11.5 * u), tint, maxf(1.5, 2.6 * u), true)
		"boss":
			canvas.draw_circle(p.call(-6, -5), 6.0 * u, tint)
			canvas.draw_circle(p.call(1, -7), 7.0 * u, tint)
			canvas.draw_circle(p.call(7, -4), 5.5 * u, tint)
			canvas.draw_polyline(PackedVector2Array([p.call(1, 0), p.call(-4, 6), p.call(2, 6), p.call(-2, 13)]), BroadcastUI.HELMET_AMBER, maxf(1.5, 2.2 * u), true)
		"wx_calm", "wx_drizzle", "wx_downpour", "wx_acid", "wx_clearing", "acid_rain":
			_helmet_weather(canvas, center, kind, tint, u, val)
		"weather":
			for i in 3:
				canvas.draw_circle(p.call(-7 + i * 7, -5), 5.0 * u, tint)
			var drops := clampi(ceili(val * 4.0), 0, 4)
			for i in drops:
				var x := -8.5 + i * 5.5
				canvas.draw_line(p.call(x, 2), p.call(x - 3, 11), tint, maxf(1.2, 1.8 * u), true)
		"award":
			var star := PackedVector2Array()
			for i in 10:
				var rad := (12.0 if i % 2 == 0 else 5.2) * u
				star.append(center + Vector2.from_angle(-PI * 0.5 + i * PI / 5.0) * rad)
			canvas.draw_colored_polygon(star, Color(tint, 0.35 * tint.a))
			var sl := star.duplicate()
			sl.append(star[0])
			canvas.draw_polyline(sl, tint, maxf(1.2, 1.8 * u), true)
		_:
			canvas.draw_circle(center, 7.0 * u, tint, false, maxf(1.2, 1.8 * u), true)



## Storm-state glyphs for the visor forecast strip and hazard lamp. Each state
## has its own silhouette (not just a colour swap) and gentle motion.
static func _helmet_cloud(canvas: CanvasItem, center: Vector2, u: float, tint: Color, fill: float, dy := -4.0) -> void:
	var ink := Color(BroadcastUI.HELMET_RIM, 0.85 * tint.a)
	var lobes := [Vector2(-8, 1), Vector2(-2, -4), Vector2(5, -2), Vector2(10, 2), Vector2(0, 2)]
	var radii := [5.5, 7.0, 6.0, 4.5, 6.0]
	for i in lobes.size():
		canvas.draw_circle(center + (lobes[i] + Vector2(0, dy)) * u, (radii[i] + 1.4) * u, ink)
	# Opaque body (shaded toward the visor glass) so overlapping lobes merge.
	var body := tint.lerp(Color(0.05, 0.08, 0.1), 1.0 - fill)
	body.a = tint.a
	for i in lobes.size():
		canvas.draw_circle(center + (lobes[i] + Vector2(0, dy)) * u, radii[i] * u, body)
	# Flat underside and a lit rim on top so it reads as a cloud, not bubbles.
	canvas.draw_line(center + Vector2(-13, 4.5 + dy) * u, center + Vector2(14, 4.5 + dy) * u, tint, maxf(1.2, 1.8 * u), true)
	canvas.draw_arc(center + Vector2(-2, -4 + dy) * u, 7.0 * u, PI * 1.1, PI * 1.85, 8, Color(1, 1, 1, 0.55 * tint.a), maxf(1.0, 1.2 * u), true)


static func _helmet_weather(canvas: CanvasItem, center: Vector2, kind: String, tint: Color, u: float, val: float) -> void:
	var t := float(Time.get_ticks_msec()) / 1000.0
	if BroadcastUI.reduced_flash():
		t = 0.0
	var w := maxf(1.2, 1.8 * u)
	var p := func(x: float, y: float) -> Vector2: return center + Vector2(x * u, y * u)
	match kind:
		"wx_calm":
			# Crescent moon with a twinkling star: the eye of the storm.
			canvas.draw_arc(p.call(1, -1), 7.5 * u, deg_to_rad(75), deg_to_rad(285), 20, tint, 5.0 * u, true)
			canvas.draw_arc(p.call(1, -1), 10.0 * u, deg_to_rad(95), deg_to_rad(265), 16, Color(1, 1, 1, 0.35 * tint.a), maxf(1.0, 1.2 * u), true)
			var tw := 0.55 + 0.45 * sin(t * 3.0)
			canvas.draw_line(p.call(9, 4), p.call(9, 12), Color(tint, tw * tint.a), w, true)
			canvas.draw_line(p.call(5, 8), p.call(13, 8), Color(tint, tw * tint.a), w, true)
		"wx_drizzle":
			# Thin cloud outline, two light slanted dashes that fall slowly.
			_helmet_cloud(canvas, center, u, tint, 0.35)
			for i in 2:
				var ph := fmod(t * 0.9 + i * 0.5, 1.0)
				var x := -5.0 + i * 9.0
				var y := 3.0 + ph * 8.0
				canvas.draw_line(p.call(x, y), p.call(x - 1.5, y + 3.5), Color(tint, (1.0 - ph) * tint.a), w, true)
		"wx_downpour":
			# Heavy filled cloud with dense driving streaks and splash ticks.
			_helmet_cloud(canvas, center, u, tint, 0.9)
			for i in 4:
				var ph := fmod(t * 2.2 + i * 0.27, 1.0)
				var x := -9.0 + i * 6.0
				var y := 2.0 + ph * 7.0
				canvas.draw_line(p.call(x, y), p.call(x - 3.0, y + 7.0), tint, w, true)
			canvas.draw_line(p.call(-12, 14), p.call(12, 14), Color(tint, 0.45 * tint.a), maxf(1.0, 1.2 * u), true)
		"wx_acid":
			# Bruised cloud with a forked bolt and fat acid drops that bubble.
			_helmet_cloud(canvas, center, u, tint, 0.85, -6.0)
			canvas.draw_polyline(PackedVector2Array([p.call(2, -1), p.call(-2, 5), p.call(2, 5), p.call(-1, 11)]),
				Color(1.0, 1.0, 0.75, tint.a), maxf(1.4, 2.0 * u), true)
			for i in 2:
				var ph := fmod(t * 1.3 + i * 0.5, 1.0)
				var x := -8.0 + i * 15.0
				var y := 1.0 + ph * 6.0
				var drop := PackedVector2Array([p.call(x, y), p.call(x + 3.2, y + 5.0), p.call(x, y + 7.5), p.call(x - 3.2, y + 5.0)])
				canvas.draw_colored_polygon(drop, tint)
				canvas.draw_circle(p.call(x - 1.0, y + 4.5), 0.9 * u, Color(1, 1, 1, 0.7 * tint.a))
				canvas.draw_arc(p.call(x + 2.5, 14.5 - ph * 2.0), (1.0 + ph * 1.5) * u, 0, TAU, 8, Color(tint, (1.0 - ph) * tint.a), maxf(1.0, 1.2 * u), true)
		"wx_clearing":
			# Low sun with rays breaking past a small trailing cloud.
			for i in 5:
				var ang := PI + PI * (0.1 + 0.2 * i)
				var r0 := 9.0 + 1.0 * sin(t * 2.0 + i)
				canvas.draw_line(p.call(-3, 6) + Vector2.from_angle(ang) * r0 * u, p.call(-3, 6) + Vector2.from_angle(ang) * 14.0 * u, tint, w, true)
			canvas.draw_arc(p.call(-3, 6), 7.0 * u, PI, TAU, 12, tint, maxf(1.6, 2.4 * u), true)
			canvas.draw_line(p.call(-14, 6), p.call(10, 6), tint, w, true)
			var cloud_tint := Color(tint.lightened(0.3), 0.9 * tint.a)
			for o in [Vector2(7, 1), Vector2(11, -1), Vector2(14, 2)]:
				canvas.draw_circle(center + o * u, 3.5 * u, cloud_tint)
		"acid_rain":
			# Hazard-lamp drop: a fat acid drop with a hazard trefoil and a drip.
			var drop := PackedVector2Array([p.call(0, -13), p.call(8, 1), p.call(6, 9), p.call(0, 12), p.call(-6, 9), p.call(-8, 1)])
			canvas.draw_colored_polygon(drop, Color(tint, 0.35 * tint.a))
			var loop := drop.duplicate()
			loop.append(drop[0])
			canvas.draw_polyline(loop, tint, w, true)
			for i in 3:
				var a0 := -PI * 0.5 + i * TAU / 3.0
				canvas.draw_circle(p.call(0, 4) + Vector2.from_angle(a0) * 3.6 * u, 2.1 * u, tint)
			canvas.draw_circle(p.call(0, 4), 1.2 * u, Color(BroadcastUI.HELMET_GLASS, tint.a))
			var ph := fmod(t * 1.1, 1.0)
			canvas.draw_circle(p.call(9, 6 + ph * 7.0), 1.6 * u, Color(tint, (1.0 - ph) * tint.a))
