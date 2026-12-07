class_name SuitPicker
extends VBoxContainer
## 1987 Hazmat Locker Suit Inspector + shared swatch/preview helpers for
## SuitRigDrawer and InventoryMenu.

signal changed(color: int, skin: int)

const SurvivorModel := preload("res://player/player_model.gd")
static var force_2d_preview := false

var color := 0
var skin := 0

var _model: SurvivorModel
var _pivot: Node3D
var _viewport: SubViewport
var _preview_2d: _SuitPreview2D
var _swatches: Array[Button] = []
var _taken: Array[int] = []
var _skin_label: Label
var _color_label: Label
var _color_pip: ColorRect


class PreviewRig extends RefCounted:
	var container: SubViewportContainer
	var viewport: SubViewport
	var pivot: Node3D
	var model: SurvivorModel


static func sync_selection(cur_color: int, cur_skin: int, cur_taken: Array[int],
		new_color: int, new_skin: int, taken: Array[int]) -> Vector3i:
	var c := posmod(new_color, Cosmetics.COLORS.size())
	var s := Cosmetics.wrap_skin(new_skin)
	var same := c == cur_color and s == cur_skin and cur_taken == taken
	return Vector3i(c, s, 0 if same else 1)


static func refresh_swatches(swatches: Array[Button], selected_color: int, taken: Array[int],
		sel_border: Color, hover_border: Color, dark_border: Color) -> void:
	for i: int in swatches.size():
		var sw := swatches[i]
		var is_taken := i in taken and i != selected_color
		var sel := i == selected_color
		var bg: Color = (Cosmetics.COLORS[i] as Color).darkened(0.60 if is_taken else 0.0)
		for st: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			var hi := st in ["hover", "focus"]
			var bc := sel_border if sel else (hover_border if hi else dark_border)
			var bw := 3 if sel else (2 if hi else 1)
			sw.add_theme_stylebox_override(st, BroadcastUI.box(bg, bc, bw, 0, 0, bw))
		sw.disabled = is_taken
		sw.text = ""
		var mark := sw.get_node_or_null("Mark") as _SwatchMark
		if mark == null:
			mark = _SwatchMark.new()
			mark.name = "Mark"
			sw.add_child(mark)
		mark.mode = 2 if is_taken else (1 if sel else 0)
		mark.queue_redraw()
		sw.tooltip_text = Cosmetics.COLOR_NAMES[i] + (" (IN USE)" if is_taken else "")


static func make_preview_3d(parent: Control, sz: Vector2i, cam_pos: Vector3, look_at: Vector3,
		col_idx: int, skin_idx: int) -> PreviewRig:
	var rig := PreviewRig.new()
	rig.container = SubViewportContainer.new()
	rig.container.custom_minimum_size = sz
	rig.container.stretch = true
	rig.container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rig.container)
	rig.viewport = SceneMeshKit.make_viewport(rig.container, sz, true)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.416, 0.498, 0.600)
	env.ambient_light_energy = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	rig.viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_energy = 1.35
	rig.viewport.add_child(sun)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-1.2, 2.2, 1.5)
	rim.light_color = RunTheme.AMBER
	rim.light_energy = 1.45
	rim.omni_range = 5.0
	rig.viewport.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 34
	cam.transform = Transform3D(Basis(), cam_pos).looking_at(look_at)
	rig.viewport.add_child(cam)
	rig.pivot = Node3D.new()
	rig.pivot.rotation.y = 0.5
	rig.viewport.add_child(rig.pivot)
	rig.model = SurvivorModel.new()
	rig.model.suit_color = Cosmetics.color(col_idx)
	rig.model.skin = skin_idx
	rig.pivot.add_child(rig.model)
	SceneMeshKit.disable_shadows(rig.model)
	return rig


func _init(preview_size := Vector2i(260, 224)) -> void:
	add_theme_constant_override("separation", 7)
	color = posmod(Settings.suit_color, Cosmetics.COLORS.size())
	skin = Cosmetics.wrap_skin(Settings.suit_skin)
	var frame := _MonitorFrame.new()
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(frame)
	if OS.has_feature("web") or force_2d_preview:
		_preview_2d = _SuitPreview2D.new()
		_preview_2d.custom_minimum_size = preview_size
		_preview_2d.set_look(Cosmetics.color(color), skin)
		frame.add_child(_preview_2d)
	else:
		var rig := make_preview_3d(frame, preview_size, Vector3(0, 1.05, -4.2), Vector3(0, 1.0, 0), color, skin)
		_viewport = rig.viewport
		_pivot = rig.pivot
		_model = rig.model
	var col_row := HBoxContainer.new()
	col_row.alignment = BoxContainer.ALIGNMENT_CENTER
	col_row.add_theme_constant_override("separation", 7)
	add_child(col_row)
	_color_pip = ColorRect.new()
	_color_pip.custom_minimum_size = Vector2(12, 12)
	_color_pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_row.add_child(_color_pip)
	_color_label = FrontEndTheme.label("", 19, RunTheme.AMBER, 0)
	col_row.add_child(_color_label)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(grid)
	for i: int in Cosmetics.COLORS.size():
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(clampf((preview_size.x - 24) / 5.0, 40.0, 56.0), 30)
		BroadcastUI.animate_button(sw)
		sw.pressed.connect(func() -> void: _pick(i, skin))
		grid.add_child(sw)
		_swatches.append(sw)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	_arrow(row, "◀", -1)
	_skin_label = FrontEndTheme.label("", 21, RunTheme.PAPER, 0)
	_skin_label.custom_minimum_size.x = 160
	_skin_label.clip_text = true
	_skin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_skin_label)
	_arrow(row, "▶", 1)
	_refresh()


func _ready() -> void:
	visibility_changed.connect(_sync_preview)
	_sync_preview()


func _sync_preview() -> void:
	var shown := is_visible_in_tree()
	set_process(shown)
	if _model:
		_model.set_process(shown)
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if shown else SubViewport.UPDATE_DISABLED
	if _preview_2d:
		_preview_2d.set_process(shown)


func _process(delta: float) -> void:
	if _pivot and not Settings.reduced_flash:
		_pivot.rotation.y += delta * 0.8


func focus_selected() -> void:
	_swatches[color].grab_focus()


func set_value(new_color: int, new_skin: int, taken: Array[int]) -> void:
	var res := sync_selection(color, skin, _taken, new_color, new_skin, taken)
	if res.z == 0:
		return
	color = res.x
	skin = res.y
	_taken = taken
	_refresh()


func _pick(new_color: int, new_skin: int) -> void:
	set_value(new_color, new_skin, _taken)
	changed.emit(color, skin)


func _refresh() -> void:
	refresh_swatches(_swatches, color, _taken, RunTheme.AMBER, RunTheme.CYAN, RunTheme.INK)
	_skin_label.text = Cosmetics.skin_name(skin)
	_color_label.text = Cosmetics.COLOR_NAMES[color]
	_color_pip.color = Cosmetics.color(color)
	if _model:
		_model.set_look(Cosmetics.color(color), skin)
		SceneMeshKit.disable_shadows(_model)
	if _preview_2d:
		_preview_2d.set_look(Cosmetics.color(color), skin)


func _arrow(parent: Control, glyph: String, step: int) -> void:
	var b := Button.new()
	b.text = glyph
	b.custom_minimum_size = Vector2(40, 34)
	RunTheme.style_key_button(b, RunTheme.CYAN, false, true)
	BroadcastUI.animate_button(b)
	b.pressed.connect(func() -> void: _pick(color, skin + step))
	parent.add_child(b)


class _SwatchMark extends Control:
	var mode := 0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _draw() -> void:
		if mode == 0:
			return
		var w := size.x
		var h := size.y
		if mode == 1:
			var pts := PackedVector2Array([Vector2(w * 0.24, h * 0.53), Vector2(w * 0.43, h * 0.72), Vector2(w * 0.77, h * 0.30)])
			draw_polyline(pts, BroadcastUI.INK, 5.8, true)
			draw_polyline(pts, Color.WHITE, 3.0, true)
		elif mode == 2:
			var p := minf(w, h) * 0.28
			draw_line(Vector2(p, p), Vector2(w - p, h - p), BroadcastUI.INK, 5.2, true)
			draw_line(Vector2(w - p, p), Vector2(p, h - p), BroadcastUI.INK, 5.2, true)
			draw_line(Vector2(p, p), Vector2(w - p, h - p), Color(1.0, 0.7, 0.75), 2.8, true)
			draw_line(Vector2(w - p, p), Vector2(p, h - p), Color(1.0, 0.7, 0.75), 2.8, true)


class _MonitorFrame extends PanelContainer:
	func _init() -> void:
		var pad := StyleBoxEmpty.new()
		pad.set_content_margin_all(4)
		add_theme_stylebox_override("panel", pad)
	func _draw() -> void:
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), RunTheme.AMBER, false, Color(0.016, 0.026, 0.036, 0.94), 10.0)
		draw_string(RunTheme.FONT, Vector2(9.0, 16.0), "UNIT CAM", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(RunTheme.AMBER, 0.78))
		RunTheme.draw_led(self, Vector2(size.x - 12.0, 12.0), 2.8, RunTheme.DANGER, true)


class _SuitPreview2D extends Control:
	const _RUBBER := Color(0.137, 0.161, 0.188)
	const _OUTLINE := Color(0.043, 0.071, 0.110)
	const _TAPE := Color(0.914, 0.949, 0.769)
	var suit_color := Color(0.902, 0.722, 0.235)
	var skin_id := 0
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_look(new_color: Color, new_skin: int) -> void:
		suit_color = new_color
		skin_id = new_skin
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		if size.x <= 2.0 or size.y <= 2.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.018, 0.028, 0.038, 1.0))
		var grid_col := Color(RunTheme.CYAN, 0.12)
		for g: int in range(1, 8):
			draw_line(Vector2(size.x * float(g) / 8.0, 0.0), Vector2(size.x * float(g) / 8.0, size.y), grid_col, 1.0)
			draw_line(Vector2(0.0, size.y * float(g) / 8.0), Vector2(size.x, size.y * float(g) / 8.0), grid_col, 1.0)
		for sy: int in range(0, int(size.y), 4):
			draw_line(Vector2(0.0, float(sy)), Vector2(size.x, float(sy)), Color(0, 0, 0, 0.14), 1.0)
		var cx := size.x * 0.5
		var s := minf(size.x / 220.0, size.y / 238.0)
		var top := size.y * 0.36 + (0.0 if Settings.reduced_flash else sin(_t * 2.4) * 2.5)
		draw_set_transform(Vector2(cx, minf(size.y * 0.36 + 132.0 * s, size.y - 12.0)), 0.0, Vector2(1.0, 0.24))
		draw_circle(Vector2.ZERO, 54.0 * s, Color(0.03, 0.05, 0.07, 0.85))
		draw_arc(Vector2.ZERO, 54.0 * s, 0.0, TAU, 32, Color(RunTheme.AMBER, 0.45), 2.0)
		draw_set_transform(Vector2.ZERO)
		_draw_pack_and_body(cx, top, s)
		_draw_head(cx, top, s)

	func _draw_pack_and_body(cx: float, top: float, s: float) -> void:
		var trim := suit_color.darkened(0.42)
		match skin_id:
			0: _box(Rect2(cx - 34 * s, top + 6 * s, 68 * s, 54 * s), trim)
			2: _box(Rect2(cx - 26 * s, top + 4 * s, 52 * s, 56 * s), Color(0.851, 0.867, 0.878))
			3:
				_box(Rect2(cx - 32 * s, top + 4 * s, 26 * s, 54 * s), Color(0.722, 0.878, 0.816))
				_box(Rect2(cx + 6 * s, top + 4 * s, 26 * s, 54 * s), Color(0.722, 0.878, 0.816))
				draw_line(Vector2(cx - 24 * s, top + 6 * s), Vector2(cx - 24 * s, top - 48 * s), Color(0.239, 0.275, 0.314), 3.0 * s)
				draw_circle(Vector2(cx - 24 * s, top - 50 * s), 4.5 * s, RunTheme.DANGER)
			4:
				_box(Rect2(cx - 38 * s, top - 6 * s, 76 * s, 64 * s), Color(0.212, 0.255, 0.294))
				draw_rect(Rect2(cx - 28 * s, top + 2 * s, 56 * s, 10 * s), RunTheme.CYAN)
		var hip := top + 64 * s
		for side: float in [-1.0, 1.0]:
			var lx := cx + side * 16 * s - 12 * s
			_box(Rect2(lx, hip, 24 * s, 58 * s), suit_color)
			_box(Rect2(lx - 2 * s, hip + 52 * s, 28 * s, 16 * s), _RUBBER)
			draw_rect(Rect2(lx, hip + 42 * s, 24 * s, 5 * s), _TAPE if skin_id == 2 else trim)
		_box(Rect2(cx - 30 * s, top, 60 * s, 66 * s), suit_color)
		draw_rect(Rect2(cx - 28 * s, top + 2 * s, 12 * s, 62 * s), suit_color.darkened(0.26))
		for side: float in [-1.0, 1.0]:
			var ax := cx + side * 40 * s - 10 * s
			_box(Rect2(ax, top + 4 * s, 20 * s, 52 * s), suit_color)
			_box(Rect2(ax, top + 52 * s, 20 * s, 14 * s), _RUBBER)
			if skin_id == 3:
				_box(Rect2(ax - 3 * s, top + 2 * s, 26 * s, 10 * s), trim)
			if skin_id == 2:
				draw_rect(Rect2(ax, top + 38 * s, 20 * s, 5 * s), _TAPE)
		match skin_id:
			0: draw_rect(Rect2(cx + 12 * s, top + 6 * s, 10 * s, 10 * s), FrontEndTheme.AMBER_BRIGHT)
			1:
				draw_line(Vector2(cx - 26 * s, top + 4 * s), Vector2(cx + 26 * s, top + 60 * s), _RUBBER, 7.0 * s)
				_box(Rect2(cx - 36 * s, hip - 4 * s, 14 * s, 24 * s), trim)
			2:
				draw_rect(Rect2(cx - 30 * s, top + 14 * s, 60 * s, 6 * s), _TAPE)
				draw_rect(Rect2(cx - 30 * s, top + 50 * s, 60 * s, 6 * s), _TAPE)
				draw_rect(Rect2(cx - 3 * s, top + 6 * s, 6 * s, 54 * s), _RUBBER)
			3: draw_rect(Rect2(cx - 46 * s, top + 34 * s, 10 * s, 14 * s), RunTheme.ACID)
			4:
				draw_rect(Rect2(cx - 16 * s, top + 14 * s, 32 * s, 18 * s), Color(0.141, 0.188, 0.227))
				draw_rect(Rect2(cx - 12 * s, top + 19 * s, 24 * s, 8 * s), BroadcastUI.CYAN)
		_box(Rect2(cx - 22 * s, top + 36 * s, 68 * s, 10 * s), Color(0.188, 0.220, 0.251))
		draw_rect(Rect2(cx + 38 * s, top + 38 * s, 20 * s, 5 * s), Color(0.682, 0.718, 0.749))

	func _draw_head(cx: float, top: float, s: float) -> void:
		var hy := top - 42 * s
		_box(Rect2(cx - 22 * s, hy, 44 * s, 42 * s), suit_color.darkened(0.08) if skin_id == 2 else suit_color)
		match skin_id:
			1:
				_box(Rect2(cx - 18 * s, hy + 8 * s, 36 * s, 28 * s), _RUBBER)
				for side: float in [-1.0, 1.0]:
					draw_circle(Vector2(cx + side * 9 * s, hy + 18 * s), 7 * s, Color(0.420, 0.451, 0.486))
					draw_circle(Vector2(cx + side * 9 * s, hy + 18 * s), 5 * s, RunTheme.AMBER)
				_box(Rect2(cx - 8 * s, hy + 28 * s, 16 * s, 14 * s), Color(0.373, 0.420, 0.322))
			2:
				_box(Rect2(cx - 16 * s, hy + 14 * s, 32 * s, 20 * s), Color(0.498, 0.839, 0.922))
				var helm := suit_color.lightened(0.08)
				_box(Rect2(cx - 28 * s, hy - 2 * s, 56 * s, 10 * s), helm)
				_box(Rect2(cx - 22 * s, hy - 14 * s, 44 * s, 14 * s), helm)
				_box(Rect2(cx - 6 * s, hy - 12 * s, 12 * s, 12 * s), Color(0.847, 0.698, 0.227))
				draw_rect(Rect2(cx - 22 * s, hy - 4 * s, 44 * s, 4 * s), _TAPE)
			3:
				_box(Rect2(cx - 18 * s, hy + 10 * s, 36 * s, 24 * s), Color(0.561, 0.910, 1.0))
				_box(Rect2(cx - 8 * s, hy - 6 * s, 16 * s, 8 * s), Color(0.165, 0.184, 0.212))
				draw_rect(Rect2(cx - 5 * s, hy - 4 * s, 10 * s, 4 * s), FrontEndTheme.AMBER_BRIGHT)
			4:
				_box(Rect2(cx - 17 * s, hy + 11 * s, 34 * s, 18 * s), RunTheme.CYAN)
				draw_rect(Rect2(cx - 25 * s, hy + 12 * s, 5 * s, 16 * s), Color(0.165, 0.196, 0.231))
				draw_rect(Rect2(cx + 20 * s, hy + 12 * s, 5 * s, 16 * s), Color(0.165, 0.196, 0.231))
			_:
				_box(Rect2(cx - 16 * s, hy + 9 * s, 32 * s, 17 * s), Color(0.435, 0.824, 0.910))
				_box(Rect2(cx - 9 * s, hy + 28 * s, 18 * s, 11 * s), _RUBBER)
				for side: float in [-1.0, 1.0]:
					_box(Rect2(cx + side * 13 * s - 4 * s, hy + 29 * s, 8 * s, 8 * s), Color(0.239, 0.275, 0.314))

	func _box(rect: Rect2, fill: Color) -> void:
		draw_rect(rect, fill)
		draw_rect(rect, _OUTLINE, false, 1.6)
