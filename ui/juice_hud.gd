extends CanvasLayer
## Visor-integrated screen juice: suit breach pulse/beep, downed desaturation
## + heartbeat, wave-transition stencil flash, and reticle-side micro-chips.

var _vignette: ColorRect
var _breach_beep := 0.0
var _desat: ColorRect
var _heart: AudioStreamPlayer
var _overlay: CanvasLayer
var _wave_flash: WaveStencilFlash
var _micro_feed: ReticleMicroFeed
var _clock := 0.0
var _warming := false
var _seen_breach := false
var _seen_downed := false
var _kill_times: Array[float] = []
static var _cached_shaders: Dictionary[String, Shader] = {}


class WaveStencilFlash extends Control:
	var code := ""
	var sub := ""
	var acid := false
	var left := 0.0
	const TOTAL := 1.75

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		hide()

	func trigger(new_code: String, new_sub: String, is_acid: bool) -> void:
		code = new_code
		sub = new_sub
		acid = is_acid
		left = TOTAL
		show()
		queue_redraw()

	func _process(delta: float) -> void:
		if left <= 0.0:
			hide()
			return
		left = maxf(0.0, left - delta)
		if left <= 0.0:
			hide()
		queue_redraw()

	func _draw() -> void:
		if left <= 0.0:
			return
		var alpha := minf(clampf((TOTAL - left) / 0.16, 0.0, 1.0), clampf(left / 0.38, 0.0, 1.0))
		var col := Color(BroadcastUI.HELMET_ACID if acid else BroadcastUI.HELMET_AMBER, alpha)
		var cx := size.x * 0.5
		draw_line(Vector2(cx - 110.0, 4.0), Vector2(cx + 110.0, 4.0), Color(col, alpha * 0.5), 1.0)
		draw_line(Vector2(cx - 110.0, size.y - 4.0), Vector2(cx + 110.0, size.y - 4.0), Color(col, alpha * 0.5), 1.0)
		BroadcastUI.helmet_draw_text(self, Vector2(cx - 120.0, 34.0), code, 34, col, HORIZONTAL_ALIGNMENT_CENTER, 240.0, 0.35)
		if not sub.is_empty():
			var sc := Color(BroadcastUI.HELMET_ACID if acid else BroadcastUI.HELMET_CYAN, alpha * 0.9)
			BroadcastUI.helmet_draw_text(self, Vector2(cx - 140.0, 52.0), sub, 16, sc, HORIZONTAL_ALIGNMENT_CENTER, 280.0, 0.2)


class _Chip extends RefCounted:
	var glyph: String
	var label: String
	var color: Color
	var age := 0.0
	const LIFE := 1.15
	func _init(g: String, l: String, c: Color) -> void:
		glyph = g
		label = l
		color = c


class ReticleMicroFeed extends Control:
	var items: Array[_Chip] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func push(raw_text: String, color: Color) -> void:
		items.append(_compact(raw_text, color))
		while items.size() > 2:
			items.pop_front()
		queue_redraw()

	func _process(delta: float) -> void:
		if items.is_empty():
			return
		for i: int in range(items.size() - 1, -1, -1):
			items[i].age += delta
			if items[i].age >= _Chip.LIFE:
				items.remove_at(i)
		queue_redraw()

	func _draw() -> void:
		var hs := Settings.hud_scale
		for i: int in items.size():
			var it := items[i]
			var alpha := minf(clampf(it.age * 10.0, 0.0, 1.0), clampf((_Chip.LIFE - it.age) / 0.32, 0.0, 1.0))
			var y := size.y - float(items.size() - i) * 20.0 * hs - it.age * 8.0
			var col := Color(it.color, alpha)
			var x := 0.0
			if not it.glyph.is_empty():
				GameIcon.helmet_draw_glyph(self, Vector2(x + 7.0, y + 8.0), it.glyph, col, 13.0 * hs)
				x += 18.0 * hs
			if not it.label.is_empty():
				BroadcastUI.helmet_draw_text(self, Vector2(x, y + 14.0), it.label, roundi(17.0 * hs), col, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.24)

	static func _compact(raw: String, color: Color) -> _Chip:
		var up := raw.strip_edges().to_upper()
		if up.ends_with(" SCRAP"):
			return _Chip.new("scrap", up.replace(" SCRAP", "").strip_edges(), BroadcastUI.HELMET_AMBER)
		if up.begins_with("X") and up.substr(1).is_valid_int():
			return _Chip.new("", up, BroadcastUI.HELMET_AMBER)
		if up.contains("ALLY SUIT"):
			return _Chip.new("filter", up.replace("ALLY SUIT", "").strip_edges(), BroadcastUI.HELMET_CYAN)
		for rule: PackedStringArray in [
			PackedStringArray(["JAMMED", "jam", "JAM"]), PackedStringArray(["FULL", "jam", "FULL"]),
			PackedStringArray(["CLEARED", "shelter", "CLR"]), PackedStringArray(["EMP", "static", "EMP"]),
			PackedStringArray(["LUCKY", "skull", "x1"]),
		]:
			if up.contains(rule[0]):
				var c := BroadcastUI.HELMET_RED if rule[2] == "JAM" else (BroadcastUI.HELMET_CYAN if rule[1] in ["shelter", "static"] else BroadcastUI.HELMET_AMBER)
				return _Chip.new(rule[1], rule[2], c)
		if up.begins_with("NO "):
			return _Chip.new("jam", "0", BroadcastUI.HELMET_AMBER)
		return _Chip.new("", up.replace("!", "").left(10), color)


func _ready() -> void:
	layer = 2
	if RunTheme.is_server_only():
		hide()
		set_process(false)
		return
	_heart = AudioStreamPlayer.new()
	_overlay = CanvasLayer.new()
	_build_screen_layers()
	_overlay.layer = 7
	add_child(_overlay)
	_wave_flash = WaveStencilFlash.new()
	_wave_flash.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_wave_flash.offset_left = -150.0
	_wave_flash.offset_right = 150.0
	_wave_flash.offset_top = 148.0
	_wave_flash.offset_bottom = 208.0
	_wave_flash.pivot_offset = Vector2(150.0, 0.0)
	_wave_flash.scale = Vector2.ONE * Settings.hud_scale
	_overlay.add_child(_wave_flash)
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
	if Juice.popup_requested.is_connected(_on_popup):
		Juice.popup_requested.disconnect(_on_popup)
	if WeatherManager.phase_changed.is_connected(_on_phase):
		WeatherManager.phase_changed.disconnect(_on_phase)
	if GameManager.combat_hit.is_connected(_on_combat_hit):
		GameManager.combat_hit.disconnect(_on_combat_hit)


func _shader_rect(key: String, code: String) -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _cached_shaders.has(key):
		var sh := Shader.new()
		sh.code = code
		_cached_shaders[key] = sh
	var mat := ShaderMaterial.new()
	mat.shader = _cached_shaders[key]
	rect.material = mat
	rect.visible = false
	add_child(rect)
	return rect


func warm_shaders(active: bool) -> void:
	_warming = active
	for rect: ColorRect in [_desat, _vignette]:
		if rect != null:
			(rect.material as ShaderMaterial).set_shader_parameter("amount", 0.0)
			rect.visible = active
	var shell := get_parent().get_node_or_null("HUD/VisorShell") as HelmetVisorShell if get_parent() else null
	if shell != null:
		shell.warm_shaders(active)


func _build_screen_layers() -> void:
	var desat_code := """shader_type canvas_item;
uniform float amount = 0.0;
void fragment(){ vec2 p=(UV-0.5)*vec2(0.92,1.05); COLOR=vec4(0.06,0.025,0.035,(0.26+0.52*smoothstep(0.18,0.72,length(p)))*amount); }""" if OS.has_feature("web") else """shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float amount = 0.0;
void fragment(){ vec3 c=texture(screen,SCREEN_UV).rgb; float g=dot(c,vec3(0.3,0.59,0.11)); float v=1.0-smoothstep(0.25,0.75,length((UV-0.5)*vec2(0.92,1.05))); COLOR=vec4(mix(c,vec3(g)*vec3(1.0,0.84,0.84),amount)*mix(1.0,v,amount*0.68),1.0); }"""
	_desat = _shader_rect("desat_web" if OS.has_feature("web") else "desat", desat_code)
	_vignette = _shader_rect("vignette", """shader_type canvas_item;
uniform float amount = 0.0;
void fragment(){ COLOR=vec4(0.95,0.14,0.16,smoothstep(0.38,0.76,length((UV-0.5)*vec2(0.90,1.06)))*amount); }""")


func _on_phase(phase: int, wave: int) -> void:
	if phase != WeatherManager.Phase.DRIZZLE:
		return
	var sub := WeatherManager.wave_modifier().replace("_", " ").to_upper()
	var is_acid := wave == WeatherManager.FINAL_WAVE and not GameManager.endless
	if is_acid:
		sub = "ACID STORM" if sub.is_empty() else "ACID / " + sub
	var code := "E-%02d" % (wave - WeatherManager.FINAL_WAVE) if GameManager.endless else "W-%02d" % wave
	_wave_flash.trigger(code, sub, is_acid)


func _on_combat_hit(killed: bool, critical: bool) -> void:
	if not killed:
		return
	_kill_times.append(_clock)
	_kill_times = _kill_times.filter(func(t: float) -> bool: return _clock - t < 1.5)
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
	var me := get_tree().get_first_node_in_group("local_player") as Player
	if me == null or _warming:
		return
	var breach := me.state == "ok" and me.suit_integrity < 25.0 and me.acid_hazard() in ["rain", "puddle"]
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
	var downed := me.state == "downed"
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
