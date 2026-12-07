class_name HarborStory
extends Node3D
## Visual-only 1987 Halloween storytelling for Harbor Point: aborted evacuation,
## locked tide gate & cordoned docks. Zero collision/lights; <= 11 draw calls.

const SIGN_TEX: Dictionary[String, Texture2D] = {
	"quarantine": preload("res://assets/textures/story_harbor_quarantine.png"),
	"vessels": preload("res://assets/textures/story_harbor_vessels.png"),
	"biohazard": preload("res://assets/textures/story_harbor_biohazard.png"),
	"chart": preload("res://assets/textures/story_harbor_chart.png"),
}

var _t: float = 0.0
var _storm: float = 0.0
var _b: PropMeshBuilder
var _m_matte: StandardMaterial3D
var _m_metal: StandardMaterial3D
var _m_strobe: StandardMaterial3D
var _m_flare: StandardMaterial3D
var _m_lamp: StandardMaterial3D
var _m_crt: StandardMaterial3D
var _m_glow: ShaderMaterial
var _m_sign: Dictionary[String, StandardMaterial3D] = {}

static func install(level: Node3D) -> void:
	if PropMeshBuilder.should_skip_visuals(level) or level.has_node("HarborStory"): return
	var node: HarborStory = HarborStory.new()
	node.name = "HarborStory"; level.add_child(node); node._build()

func _build() -> void:
	_b = PropMeshBuilder.new(PropMeshBuilder.is_web())
	_m_matte = PropMeshBuilder.make_mat(Color.WHITE, 0.88, 0.0, 0.0, true)
	_m_metal = PropMeshBuilder.make_mat(Color.WHITE, 0.42, 0.35, 0.0, true, true)
	_m_strobe = PropMeshBuilder.make_mat(Color("ff9c24"), 0.32, 0.0, 2.8)
	_m_flare = PropMeshBuilder.make_mat(Color("ff3c2c"), 0.32, 0.0, 2.8)
	_m_lamp = PropMeshBuilder.make_mat(Color("ffdc96"), 0.32, 0.0, 2.35)
	_m_crt = PropMeshBuilder.make_mat(Color("5ce8e6"), 0.32, 0.0, 1.75)
	_m_glow = PropMeshBuilder.make_glow_mat(2.1, 0.7)
	_b.register(_m_matte, "StoryMatte"); _b.register(_m_metal, "StoryMetal")
	_b.register(_m_strobe, "StrobeAmber"); _b.register(_m_flare, "FlareRed")
	_b.register(_m_lamp, "WorklampWarm"); _b.register(_m_crt, "CrtCyan")
	_b.register(_m_glow, "LightPools", false, 2.0)
	for k: String in SIGN_TEX:
		var m: StandardMaterial3D = PropMeshBuilder.make_sign_mat(SIGN_TEX[k], Color(0.76, 0.78, 0.74))
		_m_sign[k] = m; _b.register(m, "Sign" + k.capitalize())
	_place_barricades_and_signals()
	_place_staging_and_cargo()
	_place_walls_and_tapes()
	_b.commit(self)

func _process(delta: float) -> void:
	_t = fmod(_t + delta, 1000.0)
	_m_strobe.emission_energy_multiplier = 2.9 * lerpf(0.14, 1.0, float(fmod(_t * 1.25, 1.0) < 0.36))
	_m_flare.emission_energy_multiplier = 2.85 * clampf(0.82 + 0.14 * sin(_t * 15.3) + 0.09 * sin(_t * 31.7 + 0.8) + 0.05 * sin(_t * 47.1), 0.58, 1.22)
	_m_crt.emission_energy_multiplier = 1.75 * (0.91 + 0.07 * sin(_t * 11.9) + 0.04 * sin(_t * 35.1))
	_storm = move_toward(_storm, clampf(WeatherManager.storm_intensity, 0.0, 1.0), delta * 0.5)
	_m_glow.set_shader_parameter("storm", _storm); _m_glow.set_shader_parameter("clock", _t)

func _tape(a: Vector3, b: Vector3, sag: float, snapped: bool) -> void:
	var c0: Color = Color("f2c62c"); var c1: Color = Color("1c2024")
	if snapped:
		var span: Vector3 = b - a; var dir: Vector3 = span.normalized(); var le: float = clampf(span.length() * 0.27, 0.65, 1.45)
		var segs: int = 4 if _b.web else 6
		for side: int in 2:
			var st: Vector3 = a if side == 0 else b; var sd: Vector3 = dir if side == 0 else -dir; var prev: Vector3 = st
			for i: int in range(1, segs + 1):
				var t: float = float(i) / float(segs); var p: Vector3 = st + sd * (le * t)
				p.y = maxf(0.05, st.y - (st.y - 0.10) * pow(t, 1.45))
				var d: Vector3 = p - prev; var yaw: float = rad_to_deg(atan2(d.x, d.z)) + 90.0
				_b.box(_m_matte, (prev + p) * 0.5, Vector3(d.length() + 0.02, 0.09, 0.015), c0 if (i + side) % 2 == 0 else c1, Vector3(0.0, yaw, -rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))))
				prev = p
		return
	var segs: int = 6 if _b.web else 10; var prev: Vector3 = a
	for i: int in range(1, segs + 1):
		var t: float = float(i) / float(segs); var p: Vector3 = a.lerp(b, t); p.y -= 4.0 * sag * t * (1.0 - t)
		var d: Vector3 = p - prev
		_b.box(_m_matte, (prev + p) * 0.5, Vector3(d.length() + 0.025, 0.09, 0.015), c0 if i % 2 == 0 else c1, Vector3(0.0, rad_to_deg(atan2(d.x, d.z)) + 90.0, 0.0))
		prev = p

func _sawhorse(pos: Vector3, yaw: float, knocked: bool, ring: bool, sign_k: String) -> void:
	var wood: Color = Color("7d6247")
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(80.0, yaw, 5.0)), pos + Vector3(0.0, 0.22, 0.0)) if knocked else Transform3D(PropMeshBuilder.rot(Vector3(0.0, yaw, 0.0)), pos)
	for sx: float in [-0.74, 0.74]:
		_b.box(_m_matte, Vector3(sx, 0.47, 0.17), Vector3(0.09, 0.98, 0.09), wood, Vector3(-16.0, 0.0, 0.0))
		_b.box(_m_matte, Vector3(sx, 0.47, -0.17), Vector3(0.09, 0.98, 0.09), wood, Vector3(16.0, 0.0, 0.0))
		_b.box(_m_matte, Vector3(sx, 0.28, 0.0), Vector3(0.06, 0.07, 0.42), wood)
	_b.box(_m_matte, Vector3(0.0, 0.78, 0.0), Vector3(1.88, 0.26, 0.09), Color("edb932"))
	_b.box(_m_matte, Vector3(0.0, 0.42, 0.0), Vector3(1.62, 0.11, 0.06), wood)
	for i: int in 4:
		_b.box(_m_matte, Vector3(-0.57 + float(i) * 0.38, 0.78, 0.0), Vector3(0.16, 0.27, 0.105), Color("23282e"), Vector3(0.0, 0.0, 22.0))
	_b.box(_m_metal, Vector3(0.68, 0.97, 0.0), Vector3(0.14, 0.14, 0.12), Color("364047"))
	_b.box(_m_strobe, Vector3(0.68, 1.10, 0.0), Vector3(0.15, 0.15, 0.11))
	if ring:
		var saved: Transform3D = _b.frame
		_b.frame = saved * Transform3D(PropMeshBuilder.rot(Vector3(14.0, 22.0 + 14.0 * float(not sign_k.is_empty()), 10.0)), Vector3(-0.88, 0.72, 0.08) if not sign_k.is_empty() else Vector3(-0.62, 0.72, 0.24))
		_b.cyl(_m_matte, Vector3.ZERO, 0.34, 0.11, Color("eb5a2e"), 1.0, Vector3(90.0, 0.0, 0.0), 8)
		_b.cyl(_m_matte, Vector3.ZERO, 0.17, 0.13, Color("1f282e"), 1.0, Vector3(90.0, 0.0, 0.0), 7)
		for a_deg: float in [0.0, 90.0, 180.0, 270.0]:
			var a: float = deg_to_rad(a_deg)
			_b.box(_m_matte, Vector3(cos(a) * 0.26, sin(a) * 0.26, 0.0), Vector3(0.16, 0.09, 0.125), Color("efe6d2"), Vector3(0.0, 0.0, a_deg))
		_b.box(_m_matte, Vector3(0.0, 0.34, 0.0), Vector3(0.14, 0.05, 0.05), Color("cbb082"))
		_b.frame = saved
	if not sign_k.is_empty():
		_b.box(_m_matte, Vector3(0.0, 0.56, 0.10), Vector3(1.30, 0.68, 0.04), Color("2a3236"))
		_b.quad(_m_sign[sign_k], Vector3(0.0, 0.56, 0.125), Vector3.RIGHT * 0.62, Vector3.UP * 0.31, Vector3.BACK)
	_b.frame = Transform3D.IDENTITY

func _cone(pos: Vector3, yaw: float, tipped: bool, beacon: String) -> void:
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(78.0 * float(tipped), yaw, 0.0)), pos + Vector3(0.0, 0.14 * float(tipped), 0.0))
	_b.box(_m_matte, Vector3(0.0, 0.03, 0.0), Vector3(0.38, 0.06, 0.38), Color("23272c"))
	_b.cyl(_m_matte, Vector3(0.0, 0.34, 0.0), 0.17, 0.58, Color("ee6426"), 0.24, Vector3.ZERO, 7)
	_b.cyl(_m_matte, Vector3(0.0, 0.42, 0.0), 0.115, 0.14, Color("ece6d4"), 0.78, Vector3.ZERO, 7)
	if not beacon.is_empty():
		_b.cyl(_m_strobe if beacon == "amber" else _m_flare, Vector3(0.0, 0.68, 0.0), 0.06, 0.12, Color.WHITE, 0.9, Vector3.ZERO, 6)
	_b.frame = Transform3D.IDENTITY

func _flare(pos: Vector3, yaw: float, sf: float) -> void:
	var fwd: Vector3 = PropMeshBuilder.axes(yaw)[1]
	_b.cyl(_m_matte, pos + Vector3(0.0, 0.042, 0.0), 0.03, 0.38, Color("a82c26"), 1.0, Vector3(84.0, yaw, 0.0), 6)
	_b.box(_m_metal, pos + Vector3(0.0, 0.025, 0.0) - fwd * 0.08, Vector3(0.11, 0.05, 0.02), Color("3a4248"), Vector3(0.0, yaw, 0.0))
	var tip: Vector3 = pos + fwd * 0.19 + Vector3(0.0, 0.062, 0.0)
	_b.cyl(_m_flare, tip, 0.044, 0.075, Color.WHITE, 0.65, Vector3(84.0, yaw, 0.0), 6)
	var tint: Color = Color(1.0, 0.22, 0.14)
	_b.halo(_m_glow, tip + Vector3.UP * 0.04, 0.34, tint * 0.24, sf)
	_b.pool(_m_glow, pos + Vector3(0.0, 0.045, 0.0), Vector3.RIGHT * 1.45, Vector3.BACK * 1.45, tint * 0.16, sf)

func _suitcase(pos: Vector3, yaw: float, hex: String, lying: bool) -> void:
	var col: Color = Color(hex); var trim: Color = Color("2c2a28"); var brass: Color = Color("cbb068")
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(0.0, yaw, 90.0 * float(lying))), pos + Vector3(0.0, 0.12 * float(lying), 0.0))
	if lying:
		_b.box(_m_matte, Vector3.ZERO, Vector3(0.22, 0.66, 0.46), col); _b.box(_m_matte, Vector3.ZERO, Vector3(0.24, 0.05, 0.48), trim)
		_b.box(_m_metal, Vector3(0.0, 0.35, 0.0), Vector3(0.06, 0.07, 0.16), trim)
		_b.box(_m_metal, Vector3(0.11, 0.28, -0.15), Vector3(0.03, 0.06, 0.06), brass); _b.box(_m_metal, Vector3(0.11, 0.28, 0.15), Vector3(0.03, 0.06, 0.06), brass)
	else:
		_b.box(_m_matte, Vector3(0.0, 0.24, 0.0), Vector3(0.66, 0.46, 0.22), col); _b.box(_m_matte, Vector3(0.0, 0.24, 0.0), Vector3(0.68, 0.48, 0.05), trim)
		_b.box(_m_metal, Vector3(0.0, 0.50, 0.0), Vector3(0.18, 0.06, 0.06), trim)
		_b.box(_m_metal, Vector3(-0.18, 0.46, 0.11), Vector3(0.06, 0.05, 0.03), brass); _b.box(_m_metal, Vector3(0.18, 0.46, 0.11), Vector3(0.06, 0.05, 0.03), brass)
	_b.frame = Transform3D.IDENTITY

func _luggage(pos: Vector3, yaw: float, variant: int) -> void:
	var pal: PackedStringArray = ["873d40", "425870", "b88e3e", "566848"]
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]
	var c1: String = pal[variant % 4]; var c2: String = pal[(variant + 2) % 4]
	if variant % 3 == 0:
		_suitcase(pos, yaw + 6.0, c1, false); _seabag(pos + right * 0.52 + fwd * 0.10, yaw - 18.0, true); _duffle(pos - right * 0.42 + fwd * 0.28, yaw + 34.0, "6d7454")
	elif variant % 3 == 1:
		_suitcase(pos, yaw - 12.0, c2, true); _suitcase(pos + Vector3(0.0, 0.22, 0.0) + right * 0.06, yaw + 14.0, c1, true); _seabag(pos + right * 0.58 - fwd * 0.12, yaw + 25.0, false)
	else:
		_seabag(pos, yaw + 10.0, true); _suitcase(pos + right * 0.46 + fwd * 0.12, yaw - 8.0, c1, false); _duffle(pos + right * 0.24 - fwd * 0.36, yaw + 72.0, "948462")

func _duffle(pos: Vector3, yaw: float, hex: String) -> void:
	var right: Vector3 = PropMeshBuilder.axes(yaw)[0]
	_b.cyl(_m_matte, pos + Vector3(0.0, 0.16, 0.0), 0.17, 0.68, Color(hex), 0.94, Vector3(0.0, yaw, 90.0), 7)
	_b.cyl(_m_matte, pos - right * 0.16 + Vector3(0.0, 0.16, 0.0), 0.18, 0.05, Color("2a2c26"), 1.0, Vector3(0.0, yaw, 90.0), 7)
	_b.cyl(_m_matte, pos + right * 0.16 + Vector3(0.0, 0.16, 0.0), 0.18, 0.05, Color("2a2c26"), 1.0, Vector3(0.0, yaw, 90.0), 7)

func _seabag(pos: Vector3, yaw: float, up: bool) -> void:
	var rot: Vector3 = Vector3(4.0, yaw, -3.0) if up else Vector3(0.0, yaw, 88.0)
	_b.cyl(_m_matte, pos + Vector3(0.0, 0.34 if up else 0.17, 0.0), 0.21 if up else 0.19, 0.68 if up else 0.70, Color("d4c9b2"), 0.72 if up else 0.76, rot, 7)
	var cp: Vector3 = pos + (Vector3(0.0, 0.60, 0.0) if up else PropMeshBuilder.axes(yaw)[0] * 0.24 + Vector3(0.0, 0.17, 0.0))
	_b.cyl(_m_matte, cp, 0.16, 0.06, Color("9a7d52"), 1.0, rot, 7)

func _clipboard(pos: Vector3, yaw: float) -> void:
	var fwd: Vector3 = PropMeshBuilder.axes(yaw)[1]
	_b.box(_m_matte, pos + Vector3(0.0, 0.012, 0.0), Vector3(0.24, 0.018, 0.33), Color("785236"), Vector3(0.0, yaw, 0.0))
	_b.box(_m_matte, pos + Vector3(0.0, 0.023, 0.0), Vector3(0.20, 0.008, 0.27), Color("e4dcc4"), Vector3(0.0, yaw, 0.0))
	_b.box(_m_metal, pos + fwd * 0.13 + Vector3(0.0, 0.028, 0.0), Vector3(0.10, 0.02, 0.04), Color("8a9498"), Vector3(0.0, yaw, 0.0))

func _crt(pos: Vector3, yaw: float, tilted: bool) -> void:
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(14.0, yaw, -24.0)), pos + Vector3(0.0, 0.18, 0.0)) if tilted else Transform3D(PropMeshBuilder.rot(Vector3(0.0, yaw, 0.0)), pos + Vector3(0.0, 0.22, 0.0))
	_b.box(_m_metal, Vector3.ZERO, Vector3(0.56, 0.42, 0.44), Color("3b4440"))
	_b.box(_m_metal, Vector3(-0.04, 0.02, 0.22), Vector3(0.42, 0.32, 0.04), Color("1c2226"))
	_b.box(_m_crt, Vector3(-0.04, 0.02, 0.245), Vector3(0.35, 0.25, 0.025))
	_b.cyl(_m_metal, Vector3(0.21, -0.08, 0.23), 0.032, 0.04, Color("d4b464"), 1.0, Vector3(90.0, 0.0, 0.0), 6)
	_b.cyl(_m_metal, Vector3(0.21, 0.04, 0.23), 0.032, 0.04, Color("d4b464"), 1.0, Vector3(90.0, 0.0, 0.0), 6)
	_b.cyl(_m_metal, Vector3(0.18, 0.42, -0.10), 0.014, 0.46, Color("9aa6a8"), 0.6, Vector3.ZERO, 5)
	_b.frame = Transform3D.IDENTITY

func _table(pos: Vector3, yaw: float, overturned: bool) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(78.0, yaw, 6.0)), pos + Vector3(0.0, 0.42, 0.0)) if overturned else Transform3D(PropMeshBuilder.rot(Vector3(0.0, yaw, 0.0)), pos + Vector3(0.0, 0.78, 0.0))
	_b.box(_m_matte, Vector3.ZERO, Vector3(1.86, 0.07, 0.82), Color("8e8878"))
	_b.box(_m_metal, Vector3(0.0, -0.04, 0.0), Vector3(1.80, 0.04, 0.76), Color("465054"))
	for sx: float in [-0.76, 0.76]:
		_b.cyl(_m_metal, Vector3(sx, -0.40, -0.30), 0.024, 0.74, Color("687478"), 1.0, Vector3.ZERO, 5)
		_b.cyl(_m_metal, Vector3(sx, -0.40, 0.30), 0.024, 0.74, Color("687478"), 1.0, Vector3.ZERO, 5)
		if not overturned: _b.beam(_m_metal, Vector3(sx, -0.54, -0.30), Vector3(sx, -0.54, 0.30), 0.025, Color("687478"))
	_b.frame = Transform3D.IDENTITY
	if overturned:
		var cc: Vector3 = pos + fwd * 0.85 - right * 0.25 + Vector3(0.0, 0.022, 0.0); var cr: Basis = PropMeshBuilder.rot(Vector3(0.0, yaw + 18.0, 0.0))
		_b.box(_m_matte, cc - Vector3(0.0, 0.008, 0.0), Vector3(0.86, 0.012, 0.58), Color("cfc6ac"), Vector3(0.0, yaw + 18.0, 0.0))
		_b.quad(_m_sign["chart"], cc, cr * Vector3(0.42, 0.0, 0.0), cr * Vector3(0.0, 0.0, -0.28), Vector3.UP)
		_clipboard(pos + fwd * 0.62 + right * 0.58, yaw - 35.0); _clipboard(pos + fwd * 1.10 + right * 0.25, yaw + 48.0)
		_crt(pos + fwd * 0.55 + right * 0.92, yaw - 32.0, true)
	else:
		var cr: Basis = PropMeshBuilder.rot(Vector3(0.0, yaw - 6.0, 0.0))
		_b.quad(_m_sign["chart"], pos - right * 0.36 + Vector3(0.0, 0.822, 0.0), cr * Vector3(0.45, 0.0, 0.0), cr * Vector3(0.0, 0.0, -0.30), Vector3.UP)
		_crt(pos + right * 0.46 - fwd * 0.08 + Vector3(0.0, 0.815, 0.0), yaw - 18.0, false)
		_clipboard(pos + right * 0.06 + fwd * 0.20 + Vector3(0.0, 0.815, 0.0), yaw + 24.0); _clipboard(pos - right * 0.65 + fwd * 0.62, yaw - 42.0)

func _antenna(pos: Vector3, yaw: float, fallen: bool) -> void:
	_b.frame = Transform3D(PropMeshBuilder.rot(Vector3(82.0 * float(fallen), yaw, 10.0 * float(fallen))), pos + Vector3(0.0, 0.16 * float(fallen), 0.0))
	for i: int in 3:
		var a: float = float(i) * TAU / 3.0
		_b.beam(_m_metal, Vector3(cos(a) * 0.46, 0.0, sin(a) * 0.46), Vector3(0.0, 0.82, 0.0), 0.032, Color("4e5a46"))
	_b.box(_m_metal, Vector3(0.0, 0.86, 0.0), Vector3(0.24, 0.26, 0.18), Color("4e5a46"))
	_b.cyl(_m_metal, Vector3(0.0, 1.88, 0.0), 0.018, 1.85, Color("8b989a"), 0.35, Vector3.ZERO, 5)
	_b.cyl(_m_strobe, Vector3(0.0, 2.82, 0.0), 0.04, 0.07, Color.WHITE, 1.0, Vector3.ZERO, 5)
	_b.frame = Transform3D.IDENTITY

func _spill(pos: Vector3, yaw: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]; var rim: Color = Color("2c3438")
	var tp: Vector3 = pos + Vector3(0.0, 0.29, 0.0)
	_b.cyl(_m_metal, tp, 0.29, 0.92, Color("ebb828"), 1.0, Vector3(0.0, yaw, 90.0), 8)
	_b.cyl(_m_metal, tp - right * 0.26, 0.305, 0.055, rim, 1.0, Vector3(0.0, yaw, 90.0), 8)
	_b.cyl(_m_metal, tp + right * 0.26, 0.305, 0.055, rim, 1.0, Vector3(0.0, yaw, 90.0), 8)
	_b.cyl(_m_metal, pos + right * 0.62 + Vector3(0.0, 0.014, 0.0), 0.58, 0.014, Color("3a4d32"), 1.0, Vector3.ZERO, 8)
	_b.cyl(_m_metal, pos + right * 0.92 + fwd * 0.18 + Vector3(0.0, 0.016, 0.0), 0.36, 0.014, Color("6e7e34"), 1.0, Vector3.ZERO, 7)
	var sp: Vector3 = pos - right * 0.45 - fwd * 0.48 + Vector3(0.0, 0.46, 0.0)
	_b.cyl(_m_metal, sp, 0.28, 0.92, Color("35667a"), 1.0, Vector3.ZERO, 8)
	_b.cyl(_m_metal, sp + Vector3(0.0, 0.24, 0.0), 0.295, 0.05, rim, 1.0, Vector3.ZERO, 8)
	_b.cyl(_m_metal, sp - Vector3(0.0, 0.22, 0.0), 0.295, 0.05, rim, 1.0, Vector3.ZERO, 8)
	var bc: Vector3 = pos + fwd * 0.68 - right * 0.22 + Vector3(0.0, 0.11, 0.0)
	for i: int in 8:
		var a0: float = float(i) * TAU / 8.0; var a1: float = float(i + 1) * TAU / 8.0
		_b.beam(_m_matte, bc + Vector3(cos(a0) * 0.46, 0.0, sin(a0) * 0.46), bc + Vector3(cos(a1) * 0.46, 0.0, sin(a1) * 0.46), 0.17, Color("ec6824") if i % 2 == 0 else Color("e8b62c"))

func _fish_crates(pos: Vector3, yaw: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]
	_b.box(_m_matte, pos + Vector3(0.0, 0.26, 0.0), Vector3(0.84, 0.52, 0.58), Color("b68152"), Vector3(0.0, yaw, 0.0))
	_b.box(_m_matte, pos + Vector3(0.0, 0.53, 0.0), Vector3(0.76, 0.04, 0.50), Color("36444a"), Vector3(0.0, yaw, 0.0))
	var sc: Vector3 = pos + right * 0.72 + fwd * 0.18
	_b.box(_m_matte, sc + Vector3(0.0, 0.24, 0.0), Vector3(0.78, 0.48, 0.54), Color("8c603c"), Vector3(14.0, yaw + 28.0, 76.0))
	for i: int in 4:
		_b.box(_m_matte, sc + fwd * (0.34 + float(i) * 0.11) + right * (float(i % 2) * 0.24 - 0.08) + Vector3(0.0, 0.04, 0.0), Vector3(0.24, 0.07, 0.10), Color("95b4bc"), Vector3(0.0, yaw + float(i) * 41.0, 0.0))
	var rc: Vector3 = pos - right * 0.62 + fwd * 0.32 + Vector3(0.0, 0.06, 0.0)
	for i: int in 7:
		var a0: float = float(i) * TAU / 7.0; var a1: float = float(i + 1) * TAU / 7.0
		_b.beam(_m_matte, rc + Vector3(cos(a0) * 0.34, 0.0, sin(a0) * 0.34), rc + Vector3(cos(a1) * 0.34, 0.0, sin(a1) * 0.34), 0.09, Color("cab082"))

func _worklamp(pos: Vector3, yaw: float, pdist: float, prad: float, sf: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]; var ycol: Color = Color("eab228")
	var rad: float = deg_to_rad(yaw); var collar: Vector3 = pos + Vector3(0.0, 0.62, 0.0)
	for i: int in 3:
		var a: float = float(i) * TAU / 3.0 + rad
		_b.beam(_m_metal, pos + Vector3(cos(a) * 0.44, 0.0, sin(a) * 0.44), collar, 0.036, ycol)
	_b.cyl(_m_metal, pos + Vector3(0.0, 1.18, 0.0), 0.028, 1.22, Color("262d32"), 0.88, Vector3.ZERO, 6)
	var top: Vector3 = pos + Vector3(0.0, 1.78, 0.0)
	_b.box(_m_metal, top, Vector3(0.68, 0.055, 0.055), ycol, Vector3(0.0, yaw, 0.0))
	for sx: float in [-0.22, 0.22]:
		var hp: Vector3 = top + right * sx + Vector3(0.0, 0.11, 0.0)
		_b.box(_m_metal, hp, Vector3(0.24, 0.20, 0.14), ycol, Vector3(18.0, yaw, 0.0))
		_b.box(_m_lamp, hp + fwd * 0.075 - Vector3(0.0, 0.02, 0.0), Vector3(0.19, 0.14, 0.035), Color.WHITE, Vector3(18.0, yaw, 0.0))
	var warm: Color = Color(1.0, 0.64, 0.28)
	_b.halo(_m_glow, top + fwd * 0.12 + Vector3(0.0, 0.10, 0.0), 0.58, warm * 0.20, sf)
	_b.pool(_m_glow, pos + fwd * pdist + Vector3(0.0, 0.05, 0.0), right * prad, fwd * (prad * 1.12), warm * 0.22, sf)

func _window(pos: Vector3, n: Vector3, w: float, h: float, ply: bool) -> void:
	var right: Vector3 = Vector3.UP.cross(n).normalized(); _b.frame = Transform3D(Basis(right, Vector3.UP, n), pos)
	_b.box(_m_metal, Vector3(0.0, 0.0, 0.025), Vector3(w + 0.14, h + 0.14, 0.05), Color("283a42"))
	_b.box(_m_metal, Vector3(0.0, 0.0, 0.045), Vector3(w, h, 0.025), Color("1c2d34"))
	if ply:
		var ph: float = h * 0.28; var pa: Color = Color("c69660"); var pb: Color = Color("a67948")
		_b.box(_m_matte, Vector3(0.0, -h * 0.28, 0.085), Vector3(w * 1.04, ph, 0.045), pa, Vector3(0.0, 0.0, 1.8))
		_b.box(_m_matte, Vector3(0.0, 0.02, 0.085), Vector3(w * 1.06, ph, 0.045), pb, Vector3(0.0, 0.0, -2.4))
		_b.box(_m_matte, Vector3(0.0, h * 0.29, 0.085), Vector3(w * 1.02, ph, 0.045), pa, Vector3(0.0, 0.0, 1.2))
		_b.box(_m_matte, Vector3(0.0, 0.0, 0.125), Vector3(w * 0.92, ph * 0.72, 0.038), pb, Vector3(0.0, 0.0, 24.0))
	else:
		var d: float = sqrt(w * w + h * h) * 0.88; var ang: float = rad_to_deg(atan2(h, w)); var tc: Color = Color("e4dcc6")
		_b.box(_m_matte, Vector3(0.0, 0.0, 0.068), Vector3(d, 0.095, 0.015), tc, Vector3(0.0, 0.0, -ang))
		_b.box(_m_matte, Vector3(0.0, 0.0, 0.068), Vector3(d, 0.095, 0.015), tc, Vector3(0.0, 0.0, ang))
		_b.box(_m_matte, Vector3(0.0, 0.0, 0.072), Vector3(w * 0.86, 0.075, 0.015), tc)
	_b.frame = Transform3D.IDENTITY

func _place_barricades_and_signals() -> void:
	var sh_p: Array[Vector4] = [Vector4(-31.8, 1.5, -34.0, 3.0), Vector4(-41.6, -34.2, 28.0, 0.0), Vector4(35.4, -32.8, -16.0, 3.0),
		Vector4(-34.7, -11.4, 84.0, 1.0), Vector4(-9.4, -3.7, 18.0, 3.0), Vector4(34.4, -3.85, -16.0, 0.0), Vector4(10.8, 25.8, -74.0, 2.0),
		Vector4(-53.75, 28.0, 76.0, 0.0), Vector4(-53.6, 30.8, 112.0, 3.0), Vector4(49.15, 16.4, -78.0, 2.0), Vector4(10.6, 59.6, 164.0, 2.0)]
	var sh_s: PackedStringArray = ["", "biohazard", "", "", "", "quarantine", "quarantine", "vessels", "", "quarantine", "vessels"]
	for i: int in sh_p.size():
		var f: int = int(sh_p[i].w); _sawhorse(Vector3(sh_p[i].x, 0.0, sh_p[i].y), sh_p[i].z, (f & 1) != 0, (f & 2) != 0, sh_s[i])
	var cones: Array[Vector4] = [Vector4(-30.9, 2.5, 15.0, 1.0), Vector4(-42.9, -33.7, 10.0, 1.0), Vector4(-40.0, -33.6, -24.0, 4.0),
		Vector4(34.2, -31.9, 20.0, 2.0), Vector4(36.4, -32.1, -12.0, 1.0), Vector4(9.65, -8.0, 32.0, 4.0), Vector4(-35.2, -9.8, 12.0, 1.0),
		Vector4(46.8, -7.6, -22.0, 1.0), Vector4(-8.4, -3.2, 0.0, 1.0), Vector4(-10.5, -3.2, 34.0, 2.0), Vector4(-8.6, 3.35, -18.0, 1.0),
		Vector4(-9.8, 3.65, 40.0, 4.0), Vector4(11.2, 27.2, 14.0, 1.0), Vector4(-50.0, 25.3, 18.0, 1.0), Vector4(-50.1, 39.6, -25.0, 2.0),
		Vector4(48.8, 14.3, 12.0, 2.0), Vector4(49.2, 21.1, -20.0, 1.0), Vector4(8.7, 60.2, 25.0, 2.0)]
	var bks: PackedStringArray = ["", "amber", "red"]
	for c: Vector4 in cones:
		var m: int = int(c.w); _cone(Vector3(c.x, 0.0, c.y), c.z, m >= 4, bks[m % 4])
	for f: Vector4 in [Vector4(-32.2, 2.8, 42.0, 0.21), Vector4(-41.2, -33.1, 15.0, 0.31), Vector4(33.4, -31.8, -45.0, 0.38),
			Vector4(10.1, -8.5, 160.0, 0.45), Vector4(-34.6, -9.2, -20.0, 0.19), Vector4(-9.1, -2.95, 78.0, 0.27), Vector4(33.2, -3.15, -65.0, 0.44),
			Vector4(10.4, 27.6, -112.0, 0.29), Vector4(-50.6, 25.6, 35.0, 0.33), Vector4(-50.8, 40.0, -140.0, 0.41), Vector4(-32.5, 30.1, 15.0, 0.24),
			Vector4(48.3, 14.8, 64.0, 0.35), Vector4(8.9, 59.5, -35.0, 0.39), Vector4(17.2, 60.4, 48.0, 0.17)]:
		_flare(Vector3(f.x, 0.0, f.y), f.z, f.w)

func _place_staging_and_cargo() -> void:
	for tb: Vector4 in [Vector4(-40.95, 2.25, 86.0, 0.0), Vector4(29.8, -35.8, -16.0, 1.0), Vector4(12.35, 14.4, -86.0, 0.0), Vector4(49.05, 59.65, -88.0, 0.0)]:
		_table(Vector3(tb.x, 0.032 * float(tb.x < -30.0), tb.y), tb.z, tb.w > 0.5)
	for ant: Vector4 in [Vector4(-41.2, 0.85, 140.0, 1.0), Vector4(27.9, -37.1, 52.0, 1.0), Vector4(15.6, -1.85, 160.0, 2.0), Vector4(12.55, 16.55, -110.0, 1.0), Vector4(47.4, 60.6, -40.0, 1.0)]:
		_antenna(Vector3(ant.x, 2.85 * float(ant.w > 1.5) + 0.032 * float(ant.x < -30.0), ant.y), ant.z, int(ant.w) == 1)
	_clipboard(Vector3(14.8, 2.85, -1.92), 32.0)
	var lp_p: Array[Vector3] = [Vector3(-42.0, 0.032, 3.65), Vector3(-37.6, 0.0, -37.6), Vector3(27.5, 0.0, -34.2), Vector3(12.25, 0.0, -8.8),
		Vector3(11.8, 0.0, -3.25), Vector3(12.75, 0.0, 12.65), Vector3(-53.95, 0.0, 26.2), Vector3(44.45, 0.0, 17.4), Vector3(13.1, 0.0, 59.3)]
	var lp_m: Array[Vector4] = [Vector4(72.0, 1.9, 2.5, 0.14), Vector4(-32.0, 2.3, 2.9, 0.25), Vector4(68.0, 2.4, 3.0, 0.34),
		Vector4(-135.0, 2.3, 2.6, 0.42), Vector4(-38.0, 2.2, 2.8, 0.36), Vector4(-148.0, 2.3, 2.7, 0.16), Vector4(54.0, 2.8, 3.1, 0.20),
		Vector4(76.0, 2.9, 3.1, 0.28), Vector4(-152.0, 2.2, 2.9, 0.22)]
	for i: int in lp_p.size(): _worklamp(lp_p[i], lp_m[i].x, lp_m[i].y, lp_m[i].z, lp_m[i].w)
	for sp: Vector3 in [Vector3(-39.6, -37.0, 22.0), Vector3(44.2, -37.2, -38.0), Vector3(9.75, -13.2, 18.0),
			Vector3(13.8, -3.35, 12.0), Vector3(-34.6, 31.0, 30.0), Vector3(49.0, 22.8, -58.0)]:
		_spill(Vector3(sp.x, 0.0, sp.y), sp.z)
	for fc: Vector3 in [Vector3(-9.65, 30.8, 16.0), Vector3(3.1, 29.8, -115.0), Vector3(46.2, 61.1, 130.0)]:
		_fish_crates(Vector3(fc.x, 0.0, fc.y), fc.z)
	for sb: Vector3 in [Vector3(32.8, -33.4, 14.0), Vector3(47.2, -9.8, 90.0), Vector3(44.6, 21.4, 84.0)]:
		var right: Vector3 = PropMeshBuilder.axes(sb.z)[0]
		for r: int in 2:
			for i: int in 3 - r:
				_b.box(_m_matte, Vector3(sb.x, 0.11 + float(r) * 0.20, sb.y) + right * ((float(i) - float(2 - r) * 0.5) * 0.58), Vector3(0.56, 0.22, 0.34), Color("a28f70") if (i + r) % 2 == 0 else Color("877558"), Vector3(0.0, sb.z + float((i * 11 + r * 5) % 9 - 4), 0.0))
	for lg: Vector4 in [Vector4(-37.8, 7.6, 175.0, 2.0), Vector4(13.15, 18.8, -88.0, 0.0), Vector4(11.6, 20.6, -76.0, 1.0),
			Vector4(-49.65, 31.4, -94.0, 0.0), Vector4(-49.65, 33.0, -82.0, 2.0), Vector4(-49.65, 34.6, -98.0, 1.0), Vector4(-49.65, 36.4, -86.0, 0.0),
			Vector4(-49.65, 38.0, -78.0, 2.0), Vector4(-32.2, 28.8, -62.0, 1.0), Vector4(9.4, 61.5, 178.0, 0.0), Vector4(11.6, 61.7, 168.0, 1.0), Vector4(18.2, 61.4, -172.0, 2.0)]:
		_luggage(Vector3(lg.x, 0.032 * float(lg.y < 10.0), lg.y), lg.z, int(lg.w))

func _place_walls_and_tapes() -> void:
	var sg_p: Array[Vector3] = [Vector3(-41.35, 1.80, -0.80), Vector3(-26.0, 1.90, -38.72), Vector3(-10.0, 1.95, -38.72),
		Vector3(48.0, 1.90, -38.72), Vector3(12.80, 1.78, -12.2), Vector3(42.20, 1.78, -11.2), Vector3(-13.6, 1.78, 1.80)]
	var sg_n: Array[Vector3] = [Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD]
	var sg_s: Array[Vector2] = [Vector2(2.1, 1.05), Vector2(2.1, 1.05), Vector2(2.2, 1.10), Vector2(2.1, 1.05), Vector2(2.0, 1.0), Vector2(2.0, 1.0), Vector2(2.1, 1.05)]
	var sg_k: PackedStringArray = ["quarantine", "biohazard", "quarantine", "vessels", "biohazard", "quarantine", "vessels"]
	for i: int in sg_p.size():
		var n: Vector3 = sg_n[i]; var r: Vector3 = Vector3.UP.cross(n).normalized(); _b.frame = Transform3D(Basis(r, Vector3.UP, n), sg_p[i])
		_b.box(_m_metal, Vector3(0.0, 0.0, 0.02), Vector3(sg_s[i].x + 0.08, sg_s[i].y + 0.08, 0.04), Color("2c3438"))
		_b.quad(_m_sign[sg_k[i]], Vector3(0.0, 0.0, 0.046), Vector3.RIGHT * (sg_s[i].x * 0.5), Vector3.UP * (sg_s[i].y * 0.5), Vector3.BACK)
	_b.frame = Transform3D.IDENTITY
	var w_p: Array[Vector3] = [Vector3(-39.5, 2.55, -38.88), Vector3(-30.5, 2.55, -38.88), Vector3(-44.0, 5.75, -38.88), Vector3(-26.0, 5.75, -38.88),
		Vector3(-10.0, 5.75, -38.88), Vector3(8.0, 5.75, -38.88), Vector3(34.5, 2.55, -38.88), Vector3(43.5, 2.55, -38.88), Vector3(30.0, 5.75, -38.88),
		Vector3(48.0, 5.75, -38.88), Vector3(7.85, 2.03, 16.22), Vector3(10.15, 2.03, 16.22), Vector3(54.85, 1.90, 9.64),
		Vector3(51.4, 2.50, 54.78), Vector3(53.65, 2.50, 54.78), Vector3(56.0, 2.50, 54.78)]
	var w_s: Array[Vector3] = [Vector3(2.0, 1.18, 1.0), Vector3(2.0, 1.18, 0.0), Vector3(2.6, 1.05, 1.0), Vector3(2.6, 1.05, 0.0),
		Vector3(2.6, 1.05, 0.0), Vector3(2.6, 1.05, 1.0), Vector3(2.0, 1.18, 1.0), Vector3(2.0, 1.18, 0.0), Vector3(2.6, 1.05, 1.0),
		Vector3(2.6, 1.05, 0.0), Vector3(1.02, 0.68, 0.0), Vector3(1.02, 0.68, 0.0), Vector3(4.75, 1.28, 0.0),
		Vector3(1.65, 1.28, -1.0), Vector3(1.65, 1.28, -2.0), Vector3(1.65, 1.28, -1.0)]
	for i: int in w_p.size():
		var wz: float = w_s[i].z; _window(w_p[i], Vector3.FORWARD if wz < 0.0 else Vector3.BACK, w_s[i].x, w_s[i].y, wz == 1.0 or wz == -1.0)
	var ta: Array[Vector3] = [Vector3(-33.36, 1.08, 0.76), Vector3(-42.5, 0.92, -34.2), Vector3(9.08, 2.55, -7.15), Vector3(9.08, 1.08, -7.20),
		Vector3(-35.92, 1.05, -7.1), Vector3(42.08, 2.55, -7.2), Vector3(42.08, 1.05, -7.2), Vector3(-2.4, 0.85, 29.0),
		Vector3(-54.4, 0.86, 32.0), Vector3(-36.4, 0.86, 27.0), Vector3(49.75, 0.88, 13.8), Vector3(48.4, 0.88, 19.0), Vector3(8.0, 0.86, 62.9)]
	var tb: Array[Vector3] = [Vector3(-40.0, 1.08, -1.0), Vector3(-48.8, 0.92, -33.4), Vector3(12.92, 2.55, -7.15), Vector3(12.92, 1.08, -7.20),
		Vector3(-40.0, 1.05, -5.0), Vector3(47.92, 2.55, -7.2), Vector3(47.92, 1.05, -7.2), Vector3(2.4, 0.85, 29.0),
		Vector3(-49.6, 0.86, 32.0), Vector3(-31.6, 0.86, 27.0), Vector3(48.4, 0.88, 19.0), Vector3(49.75, 0.88, 23.6), Vector3(9.7, 0.86, 59.6)]
	var ts: PackedFloat32Array = [-0.18, -0.18, 0.16, -0.16, -0.18, 0.22, -0.18, -0.18, -0.20, -0.18, 0.20, 0.20, -0.16]
	for i: int in ta.size(): _tape(ta[i], tb[i], absf(ts[i]), ts[i] < 0.0)
