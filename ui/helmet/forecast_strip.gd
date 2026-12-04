class_name HelmetForecastStrip
extends Control
## Top-center 1987 visor barometric / wave / boss telemetry strip:
## - Animated weather glyph + 5-tick barometric storm-intensity bar
## - 5 etched campaign wave diamonds (or Endless counter badge)
## - Compact timer digits between waves, or hairline wave progress + enemy count
## - Ready-up cue as [H] key-cap + play glyph + co-op squad dots (no sentences)
## - 5..1 storm countdown with contracting amber optical ring
## - Boss / miniboss segmented integrity gauge (3 sac cells for Cumulus)

const SIZE := Vector2(400.0, 96.0)
const WEATHER_COLORS := [
	BroadcastUI.HELMET_CYAN,
	Color("#7fd6e8"),
	BroadcastUI.HELMET_AMBER,
	BroadcastUI.HELMET_ACID,
]
const PHASE_TAGS := ["CALM", "DRAFT", "DRIZZLE", "DOWNPOUR", "CLEARING"]

var _clock := 0.0
var _phase := 0
var _last_phase := -1
var _phase_flash := 0.0
var _storm_state := 0
var _intensity := 0.0
var _wave := 1
var _total_waves := 5
var _endless := false
var _seconds := 0
var _between := false
var _countdown := false
var _last_countdown := -1

var _can_ready := false
var _ready_key := "H"
var _ready_count := 0
var _player_count := 1

var _combat_visible := false
var _combat_progress := 0.0
var _combat_left := 0

var _boss_visible := false
var _boss_name := ""
var _boss_sacs := false
var _boss_sac_vals := [1.0, 1.0, 1.0]
var _boss_val := 1.0
var _boss_burning := false

var _strip_alpha := 0.65


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE


func update_forecast(delta: float) -> void:
	_clock += delta
	_phase = WeatherManager.phase
	_storm_state = WeatherManager.storm_state
	_intensity = clampf(WeatherManager.storm_intensity, 0.0, 1.0)
	_seconds = maxi(0, ceili(WeatherManager.phase_time_left))
	# The 5..1 storm ring only counts into Drizzle (wave 1). On wave 2+ Calm
	# hands over to the Mutation Draft, not straight to the storm.
	_countdown = WeatherManager.calm_leads_to_storm() and WeatherManager.running and _seconds in [1, 2, 3, 4, 5]
	if _phase != _last_phase:
		_last_phase = _phase
		_phase_flash = 2.0
	_phase_flash = maxf(0.0, _phase_flash - delta)
	if _countdown and _seconds != _last_countdown:
		Sound.play("storm_countdown", -15.0, lerpf(0.88, 1.16, (5.0 - float(_seconds)) / 4.0))
	_last_countdown = _seconds if _countdown else -1

	_wave = WeatherManager.wave
	_total_waves = WeatherManager.FINAL_WAVE
	_endless = GameManager.endless
	_between = _phase in [WeatherManager.Phase.CALM, WeatherManager.Phase.MUTATION_ROLL]

	_can_ready = not TouchInput.enabled and GameManager.can_ready_up()
	if _can_ready:
		_ready_key = BroadcastUI.input_hint("ready_up")
		_ready_count = GameManager.ready_count
		_player_count = GameManager.player_count()

	var spawner := get_tree().get_first_node_in_group("enemy_spawner")
	var fighting := _phase in [WeatherManager.Phase.DRIZZLE, WeatherManager.Phase.DOWNPOUR] and not GameManager.victory_locked
	var total: int = spawner.wave_total() if spawner and fighting else 0
	_combat_visible = total > 0 and not _countdown
	if _combat_visible:
		_combat_left = spawner.remaining()
		_combat_progress = clampf(1.0 - float(_combat_left) / float(total), 0.0, 1.0)

	# Boss / miniboss check.
	var boss := get_tree().get_first_node_in_group("boss")
	var miniboss := get_tree().get_first_node_in_group("miniboss") if boss == null else null
	_boss_visible = boss != null or miniboss != null
	if _boss_visible:
		if boss:
			_boss_name = "CUMULUS"
			_boss_sacs = not boss.core_exposed()
			if _boss_sacs:
				for i in 3:
					_boss_sac_vals[i] = clampf(float(boss.part_health[i]) / maxf(1.0, float(boss.part_max[i])), 0.0, 1.0)
			else:
				_boss_val = clampf(float(boss.part_health[3]) / maxf(1.0, float(boss.part_max[3])), 0.0, 1.0)
			_boss_burning = boss.is_burning()
		else:
			_boss_name = str(miniboss.get("miniboss_name")).to_upper()
			_boss_sacs = false
			_boss_val = clampf(float(miniboss.get("health")) / maxf(1.0, float(miniboss.get("max_health"))), 0.0, 1.0)
			_boss_burning = false

	var hot := _phase_flash > 0.0 or _countdown or _can_ready or _boss_visible
	_strip_alpha = move_toward(_strip_alpha, 1.0 if hot else 0.72, delta * 3.0)
	queue_redraw()


func _draw() -> void:
	var cx := SIZE.x * 0.5
	var acid := _storm_state == WeatherManager.StormState.ACID_STORM and _phase == WeatherManager.Phase.DOWNPOUR
	var accent: Color = BroadcastUI.HELMET_AMBER if _countdown else WEATHER_COLORS[clampi(_storm_state, 0, WEATHER_COLORS.size() - 1)]
	var a := _strip_alpha

	# --- Row 1: Weather glyph + 5-tick barometric gauge | Wave diamonds | Timer | Ready cap ---
	var row_y := 13.0
	var items_w := 0.0
	var show_tag := _phase_flash > 0.0 or acid
	var phase_tag: String = "ACID" if acid else str(PHASE_TAGS[clampi(_phase, 0, PHASE_TAGS.size() - 1)])
	var tag_w := BroadcastUI.FONT.get_string_size(phase_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 6.0 if show_tag else 0.0
	var timer_str := "%d:%02d" % [_seconds / 60, _seconds % 60] if _between else ""
	var endless_str := "E%d" % maxi(1, _wave - _total_waves) if _endless else ""
	var wave_w := 68.0 if not _endless else BroadcastUI.FONT.get_string_size(endless_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 8.0
	var timer_w := BroadcastUI.FONT.get_string_size(timer_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 8.0 if not timer_str.is_empty() else 0.0
	var ready_w := (42.0 + (float(_player_count) * 8.0 if _player_count > 1 else 0.0)) if _can_ready else 0.0
	items_w = 42.0 + tag_w + wave_w + timer_w + ready_w

	var x := cx - items_w * 0.5

	# Weather icon + 5 vertical barometric pressure/intensity ticks.
	GameIcon.helmet_draw_glyph(self, Vector2(x + 9.0, row_y), _weather_glyph(acid), Color(accent, a), 23.0, _intensity)
	for i in 5:
		var bx := x + 21.0 + float(i) * 3.5
		var bh := 4.0 + float(i) * 1.8
		var lit := _intensity >= float(i + 1) / 5.5
		var bcol := Color(accent, a * (0.95 if lit else 0.22))
		draw_rect(Rect2(bx, row_y + 6.0 - bh, 2.2, bh), bcol)
	x += 42.0

	# Brief transient phase tag ONLY during phase change or Acid Storm.
	if show_tag:
		var tag_a := a * (1.0 if acid else clampf(_phase_flash * 1.4, 0.0, 1.0))
		BroadcastUI.helmet_draw_text(self, Vector2(x, row_y + 5.0), phase_tag, 16, Color(accent, tag_a), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.2)
		x += tag_w

	# Wave progress diamonds (or Endless E# badge).
	if not _endless:
		var step := 13.0
		var wx0 := x + 6.0
		for i in _total_waves:
			var at := Vector2(wx0 + float(i) * step, row_y)
			var pts := PackedVector2Array([at + Vector2(0, -4.5), at + Vector2(4.5, 0), at + Vector2(0, 4.5), at + Vector2(-4.5, 0)])
			var n := i + 1
			if n < _wave:
				draw_colored_polygon(pts, Color(BroadcastUI.HELMET_CYAN, a * 0.9))
			elif n == _wave:
				var pulse := 1.0 if Settings.reduced_flash else 0.65 + 0.35 * sin(_clock * 4.5)
				draw_colored_polygon(pts, Color(BroadcastUI.HELMET_AMBER, a * pulse))
			else:
				pts.append(pts[0])
				draw_polyline(pts, Color(BroadcastUI.HELMET_AMBER_DIM, a * 0.55), 1.0, true)
		x += wave_w
	else:
		BroadcastUI.helmet_draw_text(self, Vector2(x, row_y + 5.0), endless_str, 17, Color(BroadcastUI.HELMET_AMBER, a))
		x += wave_w

	# Calm / draft countdown timer digits.
	if not timer_str.is_empty():
		var tcol := BroadcastUI.HELMET_AMBER if _countdown else BroadcastUI.HELMET_PAPER
		BroadcastUI.helmet_draw_text(self, Vector2(x, row_y + 6.0), timer_str, 18, Color(tcol, a))
		x += timer_w

	# Ready-up key-cap + play glyph + co-op dots (ZERO "READY" text clutter!).
	if _can_ready:
		var rcol := Color(BroadcastUI.HELMET_CYAN, a)
		var kw := BroadcastUI.helmet_draw_key_cap(self, Vector2(x, row_y - 9.0), _ready_key, 13, rcol)
		GameIcon.helmet_draw_glyph(self, Vector2(x + kw + 9.0, row_y - 1.0), "ready", rcol, 11.0)
		if _player_count > 1:
			for i in _player_count:
				var dc := Vector2(x + kw + 20.0 + float(i) * 7.5, row_y - 1.0)
				if i < _ready_count:
					draw_circle(dc, 2.5, rcol)
				else:
					draw_arc(dc, 2.5, 0.0, TAU, 10, Color(rcol, 0.45), 1.0, true)

	# --- Row 2: Thin combat wave-clear hairline + remaining enemy pip ---
	if _combat_visible:
		var bw := 148.0
		var bx := cx - bw * 0.5
		var by := 27.0
		draw_rect(Rect2(bx, by, bw, 3.0), Color(BroadcastUI.HELMET_RIM, 0.55))
		draw_rect(Rect2(bx, by, bw * _combat_progress, 3.0), Color(BroadcastUI.HELMET_RED, 0.85))
		# Tiny end ticks.
		draw_line(Vector2(bx, by - 2.0), Vector2(bx, by + 5.0), Color(BroadcastUI.HELMET_RED, 0.55), 1.0)
		draw_line(Vector2(bx + bw, by - 2.0), Vector2(bx + bw, by + 5.0), Color(BroadcastUI.HELMET_RED, 0.55), 1.0)
		if _combat_left <= 5:
			BroadcastUI.helmet_draw_text(self, Vector2(bx + bw + 6.0, by + 5.0), str(_combat_left), 15, BroadcastUI.HELMET_RED)

	# --- Storm 5..1 Countdown Optical Ring ---
	if _countdown:
		var center := Vector2(cx, 62.0)
		var frac := fmod(WeatherManager.phase_time_left, 1.0)
		var ring_r := lerpf(16.0, 26.0, frac) if not Settings.reduced_flash else 20.0
		draw_arc(center, ring_r, 0.0, TAU, 32, Color(BroadcastUI.HELMET_AMBER, 0.55), 1.5, true)
		BroadcastUI.helmet_draw_text(self, center + Vector2(-24.0, 12.0), str(_seconds), 36, BroadcastUI.HELMET_AMBER, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 0.4)

	# --- Boss / Miniboss Segmented Integrity Gauge ---
	if _boss_visible:
		var by := 42.0
		var bw := 320.0
		var bx := cx - bw * 0.5
		var bcol := BroadcastUI.HELMET_ACID
		if _boss_burning:
			bcol = Color(1.0, 0.55 + 0.25 * sin(_clock * 16.0), 0.28)
		GameIcon.helmet_draw_glyph(self, Vector2(cx - 48.0, by + 4.0), "boss", bcol, 15.0)
		BroadcastUI.helmet_draw_text(self, Vector2(cx - 34.0, by + 9.0), _boss_name, 16, bcol, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.25)
		var bar_y := by + 14.0
		if _boss_sacs:
			var gap := 6.0
			var sw := (bw - gap * 2.0) / 3.0
			for i in 3:
				var sr := Rect2(bx + float(i) * (sw + gap), bar_y, sw, 6.0)
				draw_rect(sr, Color(BroadcastUI.HELMET_RIM, 0.55))
				draw_rect(Rect2(sr.position, Vector2(sr.size.x * _boss_sac_vals[i], sr.size.y)), bcol)
				draw_rect(sr, Color(bcol, 0.65), false, 1.0)
		else:
			var br := Rect2(bx, bar_y, bw, 7.0)
			draw_rect(br, Color(BroadcastUI.HELMET_RIM, 0.55))
			draw_rect(Rect2(br.position, Vector2(br.size.x * _boss_val, br.size.y)), bcol)
			draw_rect(br, Color(bcol, 0.7), false, 1.0)
			# Etched quarter ticks.
			for t in range(1, 4):
				var tx := bx + bw * (float(t) / 4.0)
				draw_line(Vector2(tx, bar_y), Vector2(tx, bar_y + 7.0), Color(BroadcastUI.HELMET_RIM, 0.75), 1.0)


func _weather_glyph(acid: bool) -> String:
	if acid:
		return "wx_acid"
	match _phase:
		WeatherManager.Phase.DRIZZLE:
			return "wx_drizzle"
		WeatherManager.Phase.DOWNPOUR:
			return "wx_downpour"
		WeatherManager.Phase.CLEARING:
			return "wx_clearing"
	return "wx_calm"
