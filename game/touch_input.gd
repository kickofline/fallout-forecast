extends Node
## Browser input mode and the shared cursor policy. Godot still emulates a
## single mouse for GUI controls outside the live touch overlay.
##
## The game is always 4:3 (stretch aspect KEEP). On wide landscape phones the
## web shell draws the move stick and action buttons as HTML
## over the black side bars, outside Godot's clipped content rect, and
## `bars` is true. TouchControls polls that input every frame.

signal interrupted
signal layout_changed

var enabled := false
var landscape := true
var foreground := true
var gameplay_active := false
var movement := Vector2.ZERO
## The web shell owns the side-bar controls (wide landscape touch screens).
var bars := false
## Overlay mode: CSS px from the bottom edge that the FIRE cluster reaches,
## so the HUD can lift the ammo readout above it. 0 when not laid out.
var overlay_reach := 0.0
## Overlay mode: CSS px from the bottom edge the resting move stick reaches.
var overlay_stick_reach := 0.0

var _css_height := 0.0
var _backing_scale := 1.0
var _browser: JavaScriptObject
var _browser_callback: JavaScriptObject
var _interrupt_callback: JavaScriptObject


func _ready() -> void:
	if not OS.has_feature("web"):
		return
	_browser = JavaScriptBridge.get_interface("falloutTouch")
	if _browser == null:
		return
	_browser_callback = JavaScriptBridge.create_callback(_on_browser_change)
	_interrupt_callback = JavaScriptBridge.create_callback(_on_browser_interrupt)
	# Rely on browser window blur / pagehide / visibilitychange instead of
	# get_window().focus_exited, which fires on in-page canvas blur when
	# touching HTML side-bar controls or triggering iOS switch haptics.
	_browser.subscribe(_browser_callback, _interrupt_callback)
	get_viewport().size_changed.connect(layout_changed.emit)


func _on_browser_interrupt(_args: Array) -> void:
	interrupt()


func _on_browser_change(args: Array) -> void:
	var new_enabled := bool(args[0])
	var new_landscape := bool(args[1])
	var new_foreground := bool(args[2])
	var new_css_height := float(args[3])
	var new_backing_scale := maxf(float(args[4]), 1.0)
	var new_bars := args.size() > 5 and bool(args[5])
	var changed := new_enabled != enabled or new_landscape != landscape or new_foreground != foreground \
		or new_bars != bars or not is_equal_approx(new_css_height, _css_height) \
		or not is_equal_approx(new_backing_scale, _backing_scale)
	if not changed:
		return
	var lose_touch := not new_enabled or not new_landscape or not new_foreground
	var mode_flipped := new_enabled != enabled or new_landscape != landscape or new_bars != bars
	enabled = new_enabled
	landscape = new_landscape
	foreground = new_foreground
	bars = new_bars
	_css_height = new_css_height
	_backing_scale = new_backing_scale
	if lose_touch or mode_flipped:
		interrupt()
	if enabled and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	layout_changed.emit()


func set_run_visible(value: bool) -> void:
	if _browser != null:
		_browser.setRunVisible(value)


func interrupt() -> void:
	movement = Vector2.ZERO
	interrupted.emit()


func set_gameplay_active(value: bool) -> void:
	if gameplay_active == value:
		return
	gameplay_active = value
	if not value:
		interrupt()
	Input.emulate_mouse_from_touch = not value


## Pending side-bar input as compact JSON, or "" when nothing changed.
func poll_bars() -> String:
	if _browser == null or not bars:
		return ""
	var raw: Variant = _browser.poll()
	return raw if raw is String else ""


## Mirrors the visible in-run actions and captions into the side bars.
func push_bar_hud(state: Dictionary) -> void:
	if _browser != null:
		_browser.setHud(JSON.stringify(state))


## Drop the shell's held side-bar contacts (focus loss, state change, menus).
func reset_bars() -> void:
	if _browser != null:
		_browser.reset()


## Tell the web shell whether a canvas finger is actively looking so side-bar
## FIRE drags defer to it and hand off cleanly when it lifts.
func set_canvas_look(active: bool) -> void:
	if _browser != null:
		_browser.setCanvasLook(active)


## True while a dedicated look finger is active on the HTML right bar.
func bar_look_active() -> bool:
	return _browser != null and bars and bool(_browser.isLookActive())


## `_css_height` is the CSS height of the 4:3 content rect, not the canvas.
func units_per_css_pixel() -> float:
	return get_viewport().get_visible_rect().size.y / maxf(_css_height, 1.0) if _css_height > 0.0 else 1.0


func look_delta(css_relative: Vector2) -> Vector2:
	return css_relative * (3.0 * Settings.mouse_sensitivity)


func capture_pointer() -> void:
	if not enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func release_pointer() -> void:
	set_gameplay_active(false)
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func combat_pointer_active() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or gameplay_active
