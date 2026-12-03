extends CanvasLayer
## Visor-integrated screen juice for the local player:
## - Suit breach alarm beep + subtle elliptical visor gasket pulse (rain beads &
##   glass condensation now live on HelmetVisorShell)
## - Downed view: desaturated vignette (zero screen-copy on WebGL2) + heartbeat
## - Compact visor wave-transition stencil flash (W-03 + icon)
## - Reticle-side diegetic micro-chips (icon + compact value/code for Juice.popup)

var _vignette: ColorRect
var _breach_beep := 0.0
var _desat: ColorRect
var _heart: AudioStreamPlayer
var _overlay: CanvasLayer
var _wave_flash: Control
var _micro_feed: Control
var _clock := 0.0
var _warming := false
var _seen_breach := false
var _seen_downed := false
var _kill_times: Array = []
static var _cached_shaders := {}


class WaveStencilFlash extends Control:
	var code := ""
	var sub := ""
	var acid := false
	var left := 0.0
	var total := 1.75

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		hide()

	func trigger(new_code: String, new_sub: String, is_acid: bool) -> void:
		code = new_code
		sub = new_sub
		acid = is_acid
		left = total
		show()
		queue_redraw()

	func _process(delta: float) -> void:
		if left <= 0.0:
			if visible:
				hide()
			return
		left = maxf(0.0, left - delta)
		if left <= 0.0:
			hide()
		queue_redraw()

	func _draw() -> void:
		if left <= 0.0:
			return
		var elapsed := total - left
		var alpha := minf(clampf(elapsed / 0.16, 0.0, 1.0), clampf(left / 0.38, 0.0, 1.0))
		var accent := BroadcastUI.HELMET_ACID if acid else BroadcastUI.HELMET_AMBER
		var col := Color(accent, alpha)
		var cx := size.x * 0.5
		var w := 220.0
		# Thin horizontal visor stencil ticks.
		draw_line(Vector2(cx - w * 0.5, 4.0), Vector2(cx + w * 0.5, 4.0), Color(col, alpha * 0.5), 1.0)
		draw_line(Vector2(cx - w * 0.5, size.y - 4.0), Vector2(cx + w * 0.5, size.y - 4.0), Color(col, alpha * 0.5), 1.0)
		BroadcastUI.helmet_draw_text(self, Vector2(cx - 120.0, 34.0), code, 34, col, HORIZONTAL_ALIGNMENT_CENTER, 240.0, 0.35)
		if not sub.is_empty():
			var sub_col := Color(BroadcastUI.HELMET_ACID if acid else BroadcastUI.HELMET_CYAN, alpha * 0.9)
			BroadcastUI.helmet_draw_text(self, Vector2(cx - 140.0, 52.0), sub, 16, sub_col, HORIZONTAL_ALIGNMENT_CENTER, 280.0, 0.2)


class ReticleMicroFeed extends Control:
	# Each item: {glyph, label, color, age, life}
	var items: Array[Dictionary] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func push(raw_text: String, color: Color) -> void:
		var parsed := _compact(raw_text, color)
		items.append({"glyph": parsed[0], "label": parsed[1], "color": parsed[2], "age": 0.0, "life": 1.15})
		while items.size() > 2:
			items.pop_front()
		queue_redraw()

	func _process(delta: float) -> void:
		if items.is_empty():
			return
		for i in range(items.size() - 1, -1, -1):
			items[i].age += delta
			if items[i].age >= items[i].life:
				items.remove_at(i)
		queue_redraw()

	func _draw() -> void:
		if items.is_empty():
			return
		var hud_s := Settings.hud_scale
		for i in items.size():
			var it: Dictionary = items[i]
			var remain := float(it.life) - float(it.age)
			var alpha := minf(clampf(float(it.age) * 10.0, 0.0, 1.0), clampf(remain / 0.32, 0.0, 1.0))
			var drift := float(it.age) * 8.0
			var y := size.y - float(items.size() - i) * 20.0 * hud_s - drift
			var col := Color(it.color, alpha)
			var x := 0.0
			if not str(it.glyph).is_empty():
				GameIcon.helmet_draw_glyph(self, Vector2(x + 7.0, y + 8.0), str(it.glyph), col, 13.0 * hud_s)
				x += 18.0 * hud_s
			if not str(it.label).is_empty():
				BroadcastUI.helmet_draw_text(self, Vector2(x, y + 14.0), str(it.label), roundi(17.0 * hud_s), col, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.24)

	static func _compact(raw: String, color: Color) -> Array:
		var up := raw.strip_edges().to_upper()
		if up.ends_with(" SCRAP"):
			return ["scrap", up.replace(" SCRAP", "").strip_edges(), BroadcastUI.HELMET_AMBER]
		if up.begins_with("X") and up.substr(1).is_valid_int():
			return ["", up, BroadcastUI.HELMET_AMBER]
		if up.contains("JAMMED"):
			return ["jam", "JAM", BroadcastUI.HELMET_RED]
		if up.contains("POUCH FULL") or up.contains("FULL"):
			return ["jam", "FULL", BroadcastUI.HELMET_AMBER]
		if up.begins_with("NO "):
			return ["jam", "0", BroadcastUI.HELMET_AMBER]
		if up.contains("ALLY SUIT"):
			var pct := up.replace("ALLY SUIT", "").strip_edges()
			return ["filter", pct, BroadcastUI.HELMET_CYAN]
		if up.contains("ACID CLEARED") or up.contains("CLOUD CLEARED"):
			return ["shelter", "CLR", BroadcastUI.HELMET_CYAN]
		if up.contains("EMP"):
			return ["static", "EMP", BroadcastUI.HELMET_CYAN]
		if up.contains("LUCKY"):
			return ["skull", "x1", BroadcastUI.HELMET_AMBER]
		if up.contains("SUIT UNLOCKED"):
			return ["award", "SUIT", BroadcastUI.HELMET_ACID]
		# Keep short tactical combat feedback compact (max 10 chars).
		return ["", up.replace("!", "").left(10), color]


func _ready() -> void:
	layer = 2
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		hide()
		set_process(false)
		return
	_heart = AudioStreamPlayer.new()
	_overlay = CanvasLayer.new()
	_build_screen_layers()
	_overlay.layer = 7
	add_child(_overlay)
	_build_wave_flash()
	add_child(preload("res://ui/tape_choice.gd").new())

	_micro_feed = ReticleMicroFeed.new()
	_micro_feed.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_micro_feed.offset_left = 28.0
	_micro_feed.offset_right = 188.0
	_micro_feed.offset_top = -46.0
	_micro_feed.offset_bottom = -4.0
	_overlay.add_child(_micro_feed)

	Juice.popup_requested.connect(_on_popup)
	WeatherManager.phase_changed.connect(_on_phase)
	GameManager.combat_hit.connect(_on_combat_hit)

	_heart.stream = load("res://assets/audio/sfx/heartbeat.wav")
	if _heart.stream is AudioStreamWAV:
		var wav := (_heart.stream as AudioStreamWAV).duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
		_heart.stream = wav
	_heart.bus = Sound.bus_for("heartbeat")
	_heart.volume_db = -12.0
	if OS.has_feature("web"):
		_heart.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_heart)


func _exit_tree() -> void:
	for pair in [[Juice.popup_requested, _on_popup], [WeatherManager.phase_changed, _on_phase], [GameManager.combat_hit, _on_combat_hit]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])


func _shader_rect(key: String, code: String) -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _cached_shaders.has(key):
		var shader := Shader.new()
		shader.code = code
		_cached_shaders[key] = shader
	var mat := ShaderMaterial.new()
	mat.shader = _cached_shaders[key]
	rect.material = mat
	rect.visible = false
	add_child(rect)
	return rect


## Briefly draw full-screen overlays with amount=0 behind the loading card so
## ANGLE/WebGL2 compiles their shaders during warm-up rather than mid-combat.
func warm_shaders(active: bool) -> void:
	_warming = active
	for rect in [_desat, _vignette]:
		if rect == null:
			continue
		(rect.material as ShaderMaterial).set_shader_parameter("amount", 0.0)
		rect.visible = active
	var hud := get_parent().get_node_or_null("HUD") if get_parent() else null
	if hud and hud.has_method("visor_shell"):
		var shell = hud.visor_shell()
		if shell and shell.has_method("warm_shaders"):
			shell.warm_shaders(active)


func _build_screen_layers() -> void:
	if OS.has_feature("web"):
		_desat = _shader_rect("desat_web", """shader_type canvas_item;
uniform float amount = 0.0;
void fragment(){
	vec2 p = (UV - 0.5) * vec2(0.92, 1.05);
	float vig = smoothstep(0.18, 0.72, length(p));
	COLOR = vec4(0.06, 0.025, 0.035, (0.26 + 0.52 * vig) * amount);
}""")
	else:
		_desat = _shader_rect("desat", """shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float amount = 0.0;
void fragment(){
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.3, 0.59, 0.11));
	vec2 d = (UV - 0.5) * vec2(0.92, 1.05);
	float vig = 1.0 - smoothstep(0.25, 0.75, length(d));
	COLOR = vec4(mix(c, vec3(g) * vec3(1.0, 0.84, 0.84), amount) * mix(1.0, vig, amount * 0.68), 1.0);
}""")
	_vignette = _shader_rect("vignette", """shader_type canvas_item;
uniform float amount = 0.0;
void fragment(){
	vec2 p = (UV - 0.5) * vec2(0.90, 1.06);
	float r = length(p);
	COLOR = vec4(0.95, 0.14, 0.16, smoothstep(0.38, 0.76, r) * amount);
}""")


func _build_wave_flash() -> void:
	_wave_flash = WaveStencilFlash.new()
	_wave_flash.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_wave_flash.offset_left = -150.0
	_wave_flash.offset_right = 150.0
	_wave_flash.offset_top = 148.0
	_wave_flash.offset_bottom = 208.0
	_wave_flash.pivot_offset = Vector2(150.0, 0.0)
	_wave_flash.scale = Vector2.ONE * Settings.hud_scale
	_overlay.add_child(_wave_flash)


func _on_phase(phase: int, wave: int) -> void:
	if phase != WeatherManager.Phase.DRIZZLE:
		return
	var subtitle := WeatherManager.wave_modifier().replace("_", " ").to_upper()
	var is_acid := wave == WeatherManager.FINAL_WAVE and not GameManager.endless
	if is_acid:
		subtitle = "ACID STORM" if subtitle.is_empty() else "ACID / " + subtitle
	var code := "E-%02d" % (wave - WeatherManager.FINAL_WAVE) if GameManager.endless else "W-%02d" % wave
	_wave_flash.trigger(code, subtitle, is_acid)


func _on_combat_hit(killed: bool, critical: bool) -> void:
	if not killed:
		return
	var now := _clock
	_kill_times.append(now)
	_kill_times = _kill_times.filter(func(t): return now - float(t) < 1.5)
	if _kill_times.size() >= 3:
		Juice.popup("x%d" % _kill_times.size(), BroadcastUI.HELMET_AMBER)
		Sound.play("multikill", -8.0)
	else:
		Sound.play("kill_confirm", -10.0)
	Juice.hit_stop(45.0 if critical else 25.0)


func _on_popup(text: String, color: Color) -> void:
	if _micro_feed:
		_micro_feed.push(text, color)


func _process(delta: float) -> void:
	_clock += delta
	var me := get_tree().get_first_node_in_group("local_player")
	if me == null or _warming:
		return
	var state := str(me.get("state"))
	var suit := float(me.get("suit_integrity")) if me.get("suit_integrity") != null else 100.0
	var hazard: String = me.acid_hazard()

	# Suit breach gasket pulse + audio warning.
	var breach := state == "ok" and suit < 25.0 and hazard in ["rain", "puddle"]
	_vignette.visible = breach
	if breach:
		if not _seen_breach:
			_seen_breach = true
			Perf.mark("hud first suit breach")
		(_vignette.material as ShaderMaterial).set_shader_parameter("amount", 0.08 if Settings.reduced_flash else 0.16 + 0.06 * sin(_clock * 6.0))
		_breach_beep -= delta
		if _breach_beep <= 0.0:
			_breach_beep = 0.8
			Sound.play("suit_beep", -10.0)

	# Downed view.
	var downed := state == "downed"
	_desat.visible = downed
	if downed:
		if not _seen_downed:
			_seen_downed = true
			Perf.mark("hud first downed overlay")
		(_desat.material as ShaderMaterial).set_shader_parameter("amount", 0.48 if Settings.reduced_flash else 0.78)
		if not _heart.playing:
			_heart.play()
	elif _heart.playing:
		_heart.stop()
