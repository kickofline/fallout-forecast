class_name MapleHollowStory
extends Node3D
## Visual-only 1987 Halloween storytelling for Maple Hollow: ranger checkpoint,
## chapel evacuation cots, cemetery candle walk, hayride wagon, campsite dinner,
## and trail notices. Zero collision/lights; 3 batched draw calls.

const SIGN_TEX: Texture2D = preload("res://assets/textures/story_maple_hollow_signs.png")
const REGIONS: Dictionary[String, Rect2] = {
	"closed": Rect2(0.0, 0.0, 0.5, 0.25), "chapel": Rect2(0.5, 0.0, 0.5, 0.25),
	"checkpoint": Rect2(0.0, 0.25, 0.5, 0.25), "evac": Rect2(0.5, 0.25, 0.5, 0.25),
	"hayride": Rect2(0.0, 0.5, 0.5, 0.25), "rangers": Rect2(0.5, 0.5, 0.5, 0.25),
	"map": Rect2(0.0, 0.75, 0.25, 0.125), "flyer": Rect2(0.0, 0.875, 0.25, 0.125),
	"roster": Rect2(0.25, 0.75, 0.25, 0.25), "poster": Rect2(0.5, 0.75, 0.25, 0.25),
	"curfew": Rect2(0.75, 0.75, 0.25, 0.25),
}
const WARM: Color = Color(0.42, 0.24, 0.07)
const WARM_POOL: Color = Color(0.22, 0.12, 0.035)
const FLARE: Color = Color(0.50, 0.08, 0.02)
const FLARE_POOL: Color = Color(0.30, 0.045, 0.012)
const BEAM: Color = Color(0.15, 0.135, 0.085)
const RADIO: Color = Color(0.05, 0.40, 0.18)

var _storm: float = 0.0
var _clock: float = 0.0
var _prop_mat: StandardMaterial3D
var _sign_mat: StandardMaterial3D
var _glow_mat: ShaderMaterial
var _b: PropMeshBuilder

static func install(level: Node3D) -> void:
	if PropMeshBuilder.should_skip_visuals(level) or level.has_node("MapleHollowStory"): return
	var node: MapleHollowStory = MapleHollowStory.new()
	node.name = "MapleHollowStory"; level.add_child(node); node.build()

func build() -> void:
	_prop_mat = PropMeshBuilder.make_mat(Color.WHITE, 0.86, 0.0, 0.0, true)
	_sign_mat = PropMeshBuilder.make_sign_mat(SIGN_TEX, Color(0.62, 0.62, 0.6))
	_glow_mat = PropMeshBuilder.make_glow_mat(2.0, 0.0, 24.0, 40.0)
	_b = PropMeshBuilder.new(PropMeshBuilder.is_web())
	_b.register(_prop_mat, "StoryProps"); _b.register(_sign_mat, "StorySigns"); _b.register(_glow_mat, "StoryGlow", false, 2.5)
	_ranger_checkpoint(); _church_hall_evacuation(); _candle_walk()
	_hay_display(); _hayride_wagon(); _campsite_dinner(); _notices_and_flares()
	_b.commit(self)

func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, 1000.0)
	var target: float = clampf(WeatherManager.storm_intensity, 0.0, 1.0)
	_storm = move_toward(_storm, lerpf(0.55, 1.0, target), delta * 0.4)
	_glow_mat.set_shader_parameter("storm", _storm); _glow_mat.set_shader_parameter("clock", _clock)
	var v: float = 0.5 + 0.22 * _storm; _sign_mat.albedo_color = Color(v, v, v * 0.97)

func _box(pos: Vector3, sz: Vector3, hex: String, rot: Vector3 = Vector3.ZERO) -> void: _b.box(_prop_mat, pos, sz, Color(hex), rot)
func _cyl(pos: Vector3, r: float, h: float, hex: String, rot: Vector3 = Vector3.ZERO, sides: int = 8, tr: float = 1.0) -> void: _b.cyl(_prop_mat, pos, r, h, Color(hex), tr, rot, sides)
func _beam(a: Vector3, b: Vector3, th: float, hex: String) -> void: _b.beam(_prop_mat, a, b, th, Color(hex))
func _gbox(pos: Vector3, sz: Vector3, tint: Color, fseed: float, rot: Vector3 = Vector3.ZERO) -> void: _b.glow(_glow_mat, pos, sz, tint, fseed, rot)
func _gcyl(pos: Vector3, r: float, h: float, tint: Color, fseed: float, sides: int = 6, tr: float = 1.0) -> void: _b.glow(_glow_mat, pos, Vector3(r * 2.0, h, r * 2.0), tint, fseed, Vector3.ZERO, true, sides, tr)
func _rpool(c: Vector3, r: float, tint: Color, fseed: float) -> void: _b.pool(_glow_mat, c + Vector3(0.0, 0.012, 0.0), Vector3.RIGHT * r, Vector3.BACK * r, tint, fseed)

func _sign_q(c: Vector3, r: Vector3, u: Vector3, n: Vector3, region: String) -> void:
	var rect: Rect2 = REGIONS[region]; var ins: Vector2 = Vector2(0.5, 0.5) / 256.0
	_b.quad(_sign_mat, c, r, u, n, Color.WHITE, Rect2(rect.position + ins, rect.size - ins * 2.0))

func _board(c: Vector3, yaw: float, region: String, w: float, h: float, tilt: float = 0.0) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	var bas: Basis = PropMeshBuilder.rot(Vector3(tilt, yaw, 0.0))
	var fwd: Vector3 = bas * Vector3.BACK
	_box(c - fwd * 0.03, Vector3(w + 0.06, h + 0.06, 0.04), "4a3a2e", Vector3(tilt, yaw, 0.0))
	_sign_q(c - fwd * 0.005, ax[0] * (w * 0.5), (bas * Vector3.UP) * (h * 0.5), fwd, region)

func _paper(pos: Vector3, yaw: float, region: String, w: float = 0.22, d: float = 0.28) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	_sign_q(pos + Vector3(0.0, 0.006, 0.0), ax[0] * (w * 0.5), ax[1] * (d * 0.5), Vector3.UP, region)

func _pumpkin(pos: Vector3, s: float, yaw: float, fseed: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	_cyl(pos + Vector3(0.0, 0.17 * s, 0.0), 0.25 * s, 0.34 * s, "d8661f", Vector3(0.0, yaw + 22.5, 0.0), 8, 0.86)
	_cyl(pos + Vector3(0.0, 0.17 * s, 0.0), 0.22 * s, 0.36 * s, "c25a1b", Vector3(0.0, yaw, 0.0), 8, 0.8)
	_cyl(pos + Vector3(0.0, 0.39 * s, 0.0), 0.035 * s, 0.12 * s, "4a5e34", Vector3(12.0, yaw, 0.0), 5, 0.7)
	var face: Vector3 = pos + ax[1] * (0.235 * s)
	_gbox(face - ax[0] * (0.08 * s) + Vector3(0.0, 0.22 * s, 0.0), Vector3(0.07, 0.06, 0.02) * s, WARM, fseed, Vector3(0.0, yaw, 0.0))
	_gbox(face + ax[0] * (0.08 * s) + Vector3(0.0, 0.22 * s, 0.0), Vector3(0.07, 0.06, 0.02) * s, WARM, fseed, Vector3(0.0, yaw, 0.0))
	_gbox(face + Vector3(0.0, 0.11 * s, 0.0), Vector3(0.19, 0.05, 0.02) * s, WARM, fseed, Vector3(0.0, yaw, 0.0))
	_b.halo(_glow_mat, face + Vector3(0.0, 0.17 * s, 0.0) + ax[1] * 0.04, 0.32 * s, WARM_POOL, fseed)
	_rpool(pos, 1.1 * s, WARM_POOL, fseed)

func _lantern(pos: Vector3, fseed: float, hex: String = "9c3a2e", pool_r: float = 1.4) -> void:
	_cyl(pos + Vector3(0.0, 0.05, 0.0), 0.085, 0.1, hex, Vector3.ZERO, 8, 0.9)
	_gcyl(pos + Vector3(0.0, 0.17, 0.0), 0.06, 0.14, WARM, fseed, 6)
	_cyl(pos + Vector3(0.0, 0.265, 0.0), 0.09, 0.05, hex, Vector3.ZERO, 8, 0.6)
	_beam(pos + Vector3(-0.07, 0.27, 0.0), pos + Vector3(0.0, 0.36, 0.0), 0.012, "2a2c30")
	_beam(pos + Vector3(0.07, 0.27, 0.0), pos + Vector3(0.0, 0.36, 0.0), 0.012, "2a2c30")
	_b.halo(_glow_mat, pos + Vector3(0.0, 0.18, 0.0), 0.34, WARM_POOL, fseed)
	if pool_r > 0.0: _rpool(pos, pool_r, WARM_POOL, fseed)

func _camp_chair(pos: Vector3, yaw: float, fabric: String) -> void:
	var rot: Vector3 = Vector3(-80.0, yaw, 6.0); var bas: Basis = PropMeshBuilder.rot(rot); var o: Vector3 = pos + Vector3(0.0, 0.2, 0.0)
	for sx: float in [-0.24, 0.24]:
		_box(o + bas * Vector3(sx, 0.2, 0.18), Vector3(0.03, 0.4, 0.03), "b8c2c8", rot)
		_box(o + bas * Vector3(sx, 0.2, -0.2), Vector3(0.03, 0.4, 0.03), "b8c2c8", rot)
		_box(o + bas * Vector3(sx, 0.62, -0.24), Vector3(0.03, 0.5, 0.03), "b8c2c8", rot)
	_box(o + bas * Vector3(0.0, 0.41, -0.01), Vector3(0.48, 0.03, 0.4), fabric, rot)
	_box(o + bas * Vector3(0.0, 0.68, -0.24), Vector3(0.48, 0.38, 0.03), fabric, rot)

func _hay_bale(pos: Vector3, yaw: float, on_end: bool = false) -> void:
	var rot: Vector3 = Vector3(0.0, yaw, 90.0 * float(on_end)); var c: Vector3 = pos + Vector3(0.0, lerpf(0.225, 0.5, float(on_end)), 0.0)
	var bas: Basis = PropMeshBuilder.rot(rot)
	_box(c, Vector3(1.0, 0.45, 0.5), "c9a95a", rot)
	_box(c + bas * Vector3(-0.26, 0.0, 0.0), Vector3(0.025, 0.462, 0.512), "8a6a3a", rot)
	_box(c + bas * Vector3(0.26, 0.0, 0.0), Vector3(0.025, 0.462, 0.512), "8a6a3a", rot)
	_box(c + bas * Vector3(0.0, 0.229, 0.0), Vector3(0.9, 0.012, 0.4), "d9bd6e", rot)

func _ranger_checkpoint() -> void:
	var t: Vector3 = Vector3(-4.6, 0.0, 43.2); var yaw: float = 180.0
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var right: Vector3 = ax[0]; var fwd: Vector3 = ax[1]; var y: float = 0.78
	for sx: float in [-0.68, 0.68]:
		_box(t + right * sx - fwd * 0.3 + Vector3(0.0, 0.38, 0.0), Vector3(0.04, 0.76, 0.04), "3a443e", Vector3(0.0, yaw, 0.0))
		_box(t + right * sx + fwd * 0.3 + Vector3(0.0, 0.38, 0.0), Vector3(0.04, 0.76, 0.04), "3a443e", Vector3(0.0, yaw, 0.0))
		_box(t + right * sx + Vector3(0.0, 0.24, 0.0), Vector3(0.03, 0.03, 0.6), "3a443e", Vector3(0.0, yaw, 0.0))
	_box(t + Vector3(0.0, 0.76, 0.0), Vector3(1.55, 0.04, 0.76), "84694c", Vector3(0.0, yaw, 0.0))
	var map_c: Vector3 = t - right * 0.2 + Vector3(0.0, y, 0.0)
	_paper(map_c, yaw + 5.0, "map", 0.6, 0.3)
	_box(map_c + right * 0.24 + fwd * 0.1 + Vector3(0.0, 0.02, 0.0), Vector3(0.07, 0.03, 0.07), "a08a52", Vector3(0.0, yaw + 20.0, 0.0))
	var cb: Vector3 = t - right * 0.56 - fwd * 0.14 + Vector3(0.0, y, 0.0)
	_box(cb + Vector3(0.0, 0.006, 0.0), Vector3(0.24, 0.012, 0.32), "6a4a2e", Vector3(0.0, yaw - 16.0, 0.0))
	_paper(cb + Vector3(0.0, 0.008, 0.01), yaw - 16.0, "roster", 0.2, 0.26)
	_box(cb + PropMeshBuilder.axes(yaw - 16.0)[1] * 0.15 + Vector3(0.0, 0.022, 0.0), Vector3(0.09, 0.018, 0.035), "9ea6ac", Vector3(0.0, yaw - 16.0, 0.0))
	_cyl(cb + right * 0.16 + Vector3(0.0, 0.012, 0.0), 0.006, 0.14, "2a3a80", Vector3(90.0, yaw + 40.0, 0.0), 4)
	_ranger_radio(t, right, fwd, yaw, y)
	_cyl(t + right * 0.05 - fwd * 0.26 + Vector3(0.0, y + 0.13, 0.0), 0.045, 0.26, "a83a32", Vector3.ZERO, 6)
	_cyl(t - right * 0.08 - fwd * 0.24 + Vector3(0.0, y + 0.045, 0.0), 0.04, 0.09, "4d7874", Vector3.ZERO, 6)
	var hat: Vector3 = t + right * 0.66 - fwd * 0.26 + Vector3(0.0, y, 0.0)
	_cyl(hat + Vector3(0.0, 0.008, 0.0), 0.2, 0.016, "6a5a3a", Vector3.ZERO, 10)
	_cyl(hat + Vector3(0.0, 0.07, 0.0), 0.1, 0.11, "6a5a3a", Vector3.ZERO, 8, 0.75)
	_box(hat + Vector3(0.0, 0.03, 0.0), Vector3(0.21, 0.025, 0.21), "3a2e22", Vector3(0.0, 45.0, 0.0))
	_camp_chair(t - fwd * 1.25 + right * 0.2, yaw + 160.0, "3e5a46")
	_sawhorse(Vector3(-5.3, 0.0, 41.75), yaw, "checkpoint")
	for fl: Vector4 in [Vector4(-6.3, 0.044, 39.7, 198.0), Vector4(-3.4, 0.0, 42.35, 128.0)]:
		var fp: Vector3 = Vector3(fl.x, fl.y, fl.z); var fax: Array[Vector3] = PropMeshBuilder.axes(fl.w); var fs: float = 0.36 if fl.x < -5.0 else 0.42
		_cyl(fp + Vector3(0.0, 0.03, 0.0), 0.026, 0.22, "c9a02a", Vector3(90.0, fl.w, 0.0), 6)
		_cyl(fp + fax[1] * 0.12 + Vector3(0.0, 0.038, 0.0), 0.038, 0.05, "25292d", Vector3(90.0, fl.w, 0.0), 6, 0.8)
		_gbox(fp + fax[1] * 0.148 + Vector3(0.0, 0.038, 0.0), Vector3(0.06, 0.06, 0.01), BEAM * 2.0, fs, Vector3(0.0, fl.w, 0.0))
		_b.halo(_glow_mat, fp + fax[1] * 0.17 + Vector3(0.0, 0.04, 0.0), 0.16, BEAM, fs)
		_b.pool(_glow_mat, fp + fax[1] * 1.1 + Vector3(0.0, 0.012, 0.0), fax[0] * 0.55, fax[1], BEAM, fs)
	_board(Vector3(-1.7, 0.0, 47.72) + PropMeshBuilder.axes(-160.0)[1] * 0.42 + Vector3(0.0, 1.6, 0.0), -160.0, "rangers", 1.0, 0.5, -3.0)
	for fp: Vector4 in [Vector4(-11.4, 0.044, 38.6, 22.0), Vector4(-13.6, 0.044, 38.1, -38.0), Vector4(-6.9, 0.044, 38.4, 70.0)]:
		_paper(Vector3(fp.x, fp.y, fp.z), fp.w, "flyer", 0.22, 0.11)

func _ranger_radio(t: Vector3, right: Vector3, fwd: Vector3, yaw: float, y: float) -> void:
	var rp: Vector3 = t + right * 0.42 + fwd * 0.02 + Vector3(0.0, y, 0.0)
	var rr: Vector3 = Vector3(0.0, yaw - 18.0, 0.0); var rax: Array[Vector3] = PropMeshBuilder.axes(yaw - 18.0)
	_box(rp + Vector3(0.0, 0.13, 0.0), Vector3(0.36, 0.26, 0.22), "475845", rr)
	_box(rp + rax[1] * 0.112 + Vector3(0.0, 0.14, 0.0), Vector3(0.28, 0.16, 0.02), "20261f", rr)
	_gbox(rp + rax[1] * 0.124 + rax[0] * 0.06 + Vector3(0.0, 0.17, 0.0), Vector3(0.08, 0.035, 0.01), RADIO * 2.0, 0.71, rr)
	_gbox(rp + rax[1] * 0.124 - rax[0] * 0.09 + Vector3(0.0, 0.17, 0.0), Vector3(0.02, 0.02, 0.01), FLARE * 2.0, 0.83, rr)
	_cyl(rp + rax[1] * 0.13 - rax[0] * 0.02 + Vector3(0.0, 0.1, 0.0), 0.022, 0.025, "15191b", Vector3(90.0, yaw - 18.0, 0.0), 6)
	_cyl(rp + rax[1] * 0.13 + rax[0] * 0.04 + Vector3(0.0, 0.1, 0.0), 0.022, 0.025, "15191b", Vector3(90.0, yaw - 18.0, 0.0), 6)
	_b.halo(_glow_mat, rp + rax[1] * 0.14 + Vector3(0.0, 0.17, 0.0), 0.09, RADIO * 0.7, 0.71)
	_beam(rp + rax[0] * 0.13 + Vector3(0.0, 0.26, 0.0), rp + rax[0] * 0.3 - rax[1] * 0.12 + Vector3(0.0, 1.5, 0.0), 0.014, "1f2428")
	var edge: Vector3 = t + right * 0.25 + fwd * 0.38 + Vector3(0.0, y, 0.0); var hs: Vector3 = t + right * 0.2 + fwd * 0.39 + Vector3(0.0, 0.5, 0.0)
	_beam(rp + rax[1] * 0.11 + Vector3(0.0, 0.05, 0.0), edge, 0.012, "15191b")
	_beam(edge, hs + Vector3(0.0, 0.1, 0.0), 0.012, "15191b")
	_box(hs, Vector3(0.06, 0.2, 0.05), "1d2124", Vector3(8.0, yaw, 14.0))

func _sawhorse(pos: Vector3, yaw: float, region: String) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	for sx: float in [-0.74, 0.74]:
		_box(pos + ax[0] * sx - ax[1] * 0.17 + Vector3(0.0, 0.43, 0.0), Vector3(0.08, 0.9, 0.08), "6c533c", Vector3(15.0, yaw, 0.0))
		_box(pos + ax[0] * sx + ax[1] * 0.17 + Vector3(0.0, 0.43, 0.0), Vector3(0.08, 0.9, 0.08), "6c533c", Vector3(-15.0, yaw, 0.0))
		_box(pos + ax[0] * sx + Vector3(0.0, 0.3, 0.0), Vector3(0.06, 0.06, 0.4), "4f3e2e", Vector3(0.0, yaw, 0.0))
	_box(pos + Vector3(0.0, 0.84, 0.0), Vector3(1.9, 0.2, 0.07), "e0ae30", Vector3(0.0, yaw, 0.0))
	for i: int in 4:
		_box(pos + ax[0] * (-0.6 + float(i) * 0.4) + Vector3(0.0, 0.84, 0.0), Vector3(0.13, 0.21, 0.075), "1c2024", Vector3(0.0, yaw, 22.0))
	_board(pos + ax[1] * 0.08 + Vector3(0.0, 1.27, 0.0), yaw, region, 1.2, 0.6)
	_box(pos + ax[1] * 0.04 + Vector3(0.0, 1.0, 0.0), Vector3(0.08, 0.3, 0.04), "4a3a2e", Vector3(0.0, yaw, 0.0))

func _church_hall_evacuation() -> void:
	_board(Vector3(18.455, 1.5, -39.95), -90.0, "evac", 1.2, 0.6)
	var cot_z: PackedFloat32Array = [-42.9, -45.3, -47.7]; var cot_c: PackedStringArray = ["6e4a3a", "4a5a72", "7a3a34"]; var cot_r: PackedFloat32Array = [0.0, 0.08, -0.05]
	for i: int in 3:
		var pos: Vector3 = Vector3(17.3, 0.0, cot_z[i]); var r: float = cot_r[i]; var bc: String = cot_c[i]
		for sz: float in [-0.88, 0.88]:
			_beam(pos + Vector3(-0.28, 0.0, sz), pos + Vector3(0.3, 0.38, sz), 0.025, "6a7470")
			_beam(pos + Vector3(0.28, 0.0, sz), pos + Vector3(-0.3, 0.38, sz), 0.025, "6a7470")
		_box(pos + Vector3(-0.32, 0.38, 0.0), Vector3(0.035, 0.035, 1.95), "6a7470")
		_box(pos + Vector3(0.32, 0.38, 0.0), Vector3(0.035, 0.035, 1.95), "6a7470")
		_box(pos + Vector3(0.0, 0.37, 0.0), Vector3(0.62, 0.02, 1.86), "5a6a4a")
		_box(pos + Vector3(0.0, 0.43, 0.72), Vector3(0.44, 0.08, 0.26), "d8d2c0", Vector3(0.0, 4.0, 0.0))
		_box(pos + Vector3(0.06 + r, 0.415, -0.2), Vector3(0.66, 0.05, 1.2), bc, Vector3(0.0, 3.0, 0.0))
		_box(pos + Vector3(0.38 + r, 0.26, -0.2), Vector3(0.04, 0.3, 1.0), bc, Vector3(0.0, 3.0, -12.0))
	_box(Vector3(18.19, 0.92, -50.3), Vector3(0.12, 1.9, 0.66), "5a6a4a", Vector3(0.0, 0.0, -15.0))
	_box(Vector3(16.35, 0.02, -46.6), Vector3(0.9, 0.04, 0.7), "4a5a72", Vector3(0.0, 28.0, 0.0))
	_cyl(Vector3(16.45, 0.11, -44.1), 0.11, 0.2, "e0782a", Vector3.ZERO, 8, 1.15)
	_beam(Vector3(16.34, 0.2, -44.1), Vector3(16.45, 0.32, -44.1), 0.012, "20201e")
	_beam(Vector3(16.56, 0.2, -44.1), Vector3(16.45, 0.32, -44.1), 0.012, "20201e")
	_lantern(Vector3(16.55, 0.0, -48.85), 0.27, "3d6c52", 1.6)
	var drum: Vector3 = Vector3(17.05, 0.0, -52.4)
	_cyl(drum + Vector3(0.0, 0.43, 0.0), 0.29, 0.86, "c99a2c", Vector3.ZERO, 10)
	_cyl(drum + Vector3(0.0, 0.43, 0.0), 0.296, 0.18, "22262b", Vector3.ZERO, 10)
	_cyl(drum + Vector3(0.0, 0.865, 0.0), 0.27, 0.02, "4e565e", Vector3.ZERO, 10)
	_box(drum + Vector3(0.0, 0.43, -0.295), Vector3(0.22, 0.1, 0.01), "e8e0c8")
	_beam(drum + Vector3(0.05, 0.88, 0.0), drum + Vector3(0.22, 1.02, 0.12), 0.018, "9ea6ac")
	_cyl(drum + Vector3(0.0, 0.9, 0.04), 0.05, 0.05, "9ea6ac", Vector3.ZERO, 6)
	var crate: Vector3 = Vector3(17.15, 0.0, -54.1); _box(crate + Vector3(0.0, 0.22, 0.0), Vector3(0.7, 0.44, 0.5), "7a5e44", Vector3(0.0, 6.0, 0.0))
	var bcols: PackedStringArray = ["6e4a3a", "4a5a72", "7a3a34", "5a6a4a"]
	for i: int in 4:
		_box(crate + Vector3(0.0, 0.47 + float(i) * 0.065, 0.0), Vector3(0.56, 0.06, 0.42), bcols[i], Vector3(0.0, 6.0 + float(i % 2) * 7.0, 0.0))
	for w: Vector4 in [Vector4(18.33, -41.3, -90.0, 1.0), Vector4(18.33, -45.1, -90.0, 0.0), Vector4(18.33, -48.9, -90.0, 2.0),
			Vector4(18.33, -52.7, -90.0, 1.0), Vector4(29.67, -41.3, 90.0, 0.0), Vector4(29.67, -45.1, 90.0, 1.0), Vector4(29.67, -48.9, 90.0, 0.0)]:
		_window_cover(Vector3(w.x, 3.7, w.y), w.z, int(w.w))
	_tape_x(Vector3(24.0, 5.15, -36.89), 0.0, 1.2, 1.2)
	for cab: Vector4 in [Vector4(2.0, 0.0, -51.0, 8.0), Vector4(-28.0, 0.0, 21.0, 172.0)]:
		var cax: Array[Vector3] = PropMeshBuilder.axes(cab.w)
		_tape_x(Vector3(cab.x, 1.95, cab.z) + cax[0] * 1.5 + cax[1] * 2.2, cab.w, 1.36, 0.96)

func _tape_x(c: Vector3, yaw: float, w: float, h: float) -> void:
	var fwd: Vector3 = PropMeshBuilder.axes(yaw)[1]; var diag: float = Vector2(w, h).length(); var ang: float = rad_to_deg(atan2(h, w))
	_box(c, Vector3(diag, 0.075, 0.012), "d6ccb4", Vector3(0.0, yaw, ang))
	_box(c + fwd * 0.006, Vector3(diag, 0.075, 0.012), "cec4ac", Vector3(0.0, yaw, -ang))

func _window_cover(c: Vector3, yaw: float, mode: int) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	if mode != 1: _tape_x(c + ax[1] * 0.004, yaw, 1.2, 2.5)
	if mode == 0: return
	var ys: PackedFloat32Array = [-0.85, -0.1, 0.7]; var zs: PackedFloat32Array = [3.0, -4.0, 2.0]; var cs: PackedStringArray = ["87694a", "7b5e41", "8c6d4e"]
	for i: int in 3:
		if mode == 2 and i == 1: continue
		var p: Vector3 = c + ax[1] * (0.105 + float(i) * 0.006) + Vector3(0.0, ys[i], 0.0)
		_box(p, Vector3(2.0, 0.22, 0.04), cs[i], Vector3(0.0, yaw, zs[i]))
		_box(p - ax[0] * 0.9 + ax[1] * 0.024, Vector3(0.03, 0.03, 0.012), "22262a", Vector3(0.0, yaw, 0.0))
		_box(p + ax[0] * 0.9 + ax[1] * 0.024, Vector3(0.03, 0.03, 0.012), "22262a", Vector3(0.0, yaw, 0.0))

func _candle_walk() -> void:
	var i: int = 0
	for zi: int in 9:
		var z: float = -41.6 + float(zi) * 3.4
		for side: float in [-1.0, 1.0]:
			var x: float = 47.0 + side * 1.22; var idx: int = i; i += 1
			if Vector2(x - 46.0, z + 34.0).length() < 1.5 or Vector2(x - 46.0, z + 16.0).length() < 1.5: continue
			var pos: Vector3 = Vector3(x, 0.042, z + side * 0.25); var yaw: float = float((idx * 37) % 30 - 15)
			var fs: float = fmod(0.05 + float(idx) * 0.123, 0.45)
			if (idx * 7 + 3) % 11 == 0:
				_box(pos + Vector3(0.0, 0.065, 0.0), Vector3(0.15, 0.13, 0.24), "d8ccb0", Vector3(0.0, yaw, 0.0))
				_cyl(pos + PropMeshBuilder.axes(yaw)[1] * 0.2 + Vector3(0.0, 0.03, 0.0), 0.03, 0.1, "e8dfc8", Vector3(90.0, yaw + 30.0, 0.0), 5)
			elif idx % 5 == 3:
				_box(pos + Vector3(0.0, 0.12, 0.0), Vector3(0.15, 0.24, 0.12), "cfc3a6", Vector3(0.0, yaw, 0.0))
			else:
				_gbox(pos + Vector3(0.0, 0.12, 0.0), Vector3(0.15, 0.24, 0.12), WARM * 0.55, fs, Vector3(0.0, yaw, 0.0))
				_b.halo(_glow_mat, pos + Vector3(0.0, 0.16, 0.0), 0.22, WARM_POOL, fs); _rpool(pos, 0.8, WARM_POOL * 0.8, fs)
	for sp: Vector4 in [Vector4(45.72, -11.45, 0.16, 0.18), Vector4(45.86, -11.2, 0.11, 0.31), Vector4(48.3, -11.4, 0.14, 0.24), Vector4(48.15, -11.2, 0.09, 0.4)]:
		var cp: Vector3 = Vector3(sp.x, 0.042, sp.y)
		_cyl(cp + Vector3(0.0, sp.z * 0.5, 0.0), 0.035, sp.z, "e8dfc8", Vector3.ZERO, 6)
		_gcyl(cp + Vector3(0.0, sp.z + 0.035, 0.0), 0.014, 0.06, WARM, sp.w, 4, 0.2)
		_b.halo(_glow_mat, cp + Vector3(0.0, sp.z + 0.05, 0.0), 0.12, WARM_POOL, sp.w)

func _hay_display() -> void:
	_hay_bale(Vector3(33.4, 0.0, 5.15), 2.0); _hay_bale(Vector3(33.55, 0.45, 5.12), -4.0)
	_hay_bale(Vector3(34.85, 0.0, 6.15), 28.0); _hay_bale(Vector3(36.25, 0.0, 5.55), 82.0, true)
	for k: int in 5:
		_box(Vector3(34.2 + float(k) * 0.5, 0.01, 6.9 + float(k % 2) * 0.35), Vector3(0.5, 0.02, 0.24), "cdb062", Vector3(0.0, float(k) * 31.0, 0.0))
	var sc: Vector3 = Vector3(35.3, 0.0, 7.55); var ax: Array[Vector3] = PropMeshBuilder.axes(74.0)
	_box(sc + Vector3(0.0, 0.07, 0.0), Vector3(0.5, 0.14, 0.62), "7a2e2a", Vector3(0.0, 74.0, 0.0))
	_box(sc + Vector3(0.0, 0.08, 0.0), Vector3(0.08, 0.15, 0.64), "2a3a5a", Vector3(0.0, 74.0, 0.0))
	_cyl(sc + ax[1] * 0.45 + Vector3(0.0, 0.12, 0.0), 0.13, 0.24, "c8b086", Vector3(90.0, 74.0, 0.0), 7)
	var hat: Vector3 = sc + ax[1] * 0.85 + ax[0] * 0.3
	_cyl(hat + Vector3(0.0, 0.015, 0.0), 0.24, 0.03, "b8963e", Vector3(6.0, 74.0, 0.0), 10)
	_cyl(hat + Vector3(0.0, 0.08, 0.0), 0.12, 0.12, "a8863a", Vector3(6.0, 74.0, 0.0), 8, 0.8)
	for sx: float in [-1.0, 1.0]:
		_box(sc + ax[0] * (0.42 * sx) + ax[1] * 0.12 + Vector3(0.0, 0.05, 0.0), Vector3(0.42, 0.09, 0.12), "7a2e2a", Vector3(0.0, 74.0 + sx * 18.0, 0.0))
		_box(sc + ax[0] * (0.12 * sx) - ax[1] * 0.5 + Vector3(0.0, 0.06, 0.0), Vector3(0.14, 0.11, 0.5), "3a4a6a", Vector3(0.0, 74.0 + sx * 6.0, 0.0))
	_beam(sc - ax[1] * 0.2 + Vector3(0.0, 0.18, 0.0), sc + ax[1] * 1.1 + Vector3(0.0, 0.05, 0.0), 0.08, "5c4630")
	_box(Vector3(33.15, 0.35, 6.25), Vector3(0.09, 0.7, 0.09), "5c4630", Vector3(0.0, 0.0, 9.0))
	_pumpkin(Vector3(33.55, 0.9, 5.15), 0.85, 180.0, 0.21); _pumpkin(Vector3(36.75, 0.0, 6.75), 0.95, 150.0, 0.34)
	for k: int in 4:
		var a: float = float(k) * 1.7
		_box(Vector3(34.05 + cos(a) * 0.22, 0.04, 7.35 + sin(a) * 0.18), Vector3(0.2, 0.08, 0.14), "d8661f", Vector3(20.0 * float(k), float(k) * 50.0, 0.0))
	for cx: float in [32.55, 37.05]:
		_cyl(Vector3(cx, 0.78, 4.86), 0.24, 1.6, "b49a52", Vector3(-7.0, 0.0, 0.0), 7, 0.25)
		_box(Vector3(cx, 0.62, 4.88), Vector3(0.5, 0.05, 0.5), "8a6a3a", Vector3(-7.0, 0.0, 0.0))
	_tree_notice(Vector3(37.9, 0.0, 5.71), 0.42, 90.0, "poster", 1.55, 4.0)

func _hayride_wagon() -> void:
	var o: Vector3 = Vector3(48.85, 0.0, 9.1); var deck: float = 0.82
	for sz: float in [-1.35, 1.35]:
		_box(o + Vector3(0.0, 0.38, sz), Vector3(1.86, 0.08, 0.08), "2a2c2e")
		for sx: float in [-0.93, 0.93]:
			var hub: Vector3 = o + Vector3(sx, 0.38, sz)
			_cyl(hub, 0.38, 0.1, "3a3430", Vector3(0.0, 0.0, 90.0), 12); _cyl(hub + Vector3(0.06 * sx, 0.0, 0.0), 0.1, 0.06, "8a3a2e", Vector3(0.0, 0.0, 90.0), 8)
	_box(o + Vector3(0.0, deck, 0.0), Vector3(1.9, 0.08, 4.0), "7a5a3c"); _box(o + Vector3(0.0, deck - 0.12, 0.0), Vector3(1.6, 0.16, 3.6), "3a2e24")
	for sx: float in [-0.92, 0.92]:
		_box(o + Vector3(sx, deck + 0.26, 0.0), Vector3(0.06, 0.12, 3.9), "9a3a2e")
		_box(o + Vector3(sx, deck + 0.5, 0.0), Vector3(0.06, 0.1, 3.9), "9a3a2e")
		for k: int in 5:
			_box(o + Vector3(sx, deck + 0.3, -1.8 + float(k) * 0.9), Vector3(0.07, 0.56, 0.07), "5a4030")
	_box(o + Vector3(0.0, deck + 0.26, 1.96), Vector3(1.9, 0.44, 0.06), "9a3a2e")
	var hitch: Vector3 = o + Vector3(0.0, 0.05, -3.5)
	_beam(o + Vector3(0.0, 0.38, -1.45), hitch, 0.1, "5a4030"); _box(hitch, Vector3(0.2, 0.06, 0.12), "2a2c2e")
	var bed: Vector3 = o + Vector3(0.0, deck + 0.04, 0.0)
	for hb: Vector4 in [Vector4(0.4, 0.0, 1.1, 90.0), Vector4(-0.4, 0.0, 1.0, 88.0), Vector4(0.4, 0.0, -0.4, 92.0), Vector4(-0.45, 0.0, -1.3, 90.0), Vector4(-0.4, 0.45, 1.0, 80.0)]:
		_hay_bale(bed + Vector3(hb.x, hb.y, hb.z), hb.w)
	for k: int in 6:
		_box(bed + Vector3(-0.5 + float(k % 3) * 0.5, 0.01, -0.3 + float(k / 3) * 0.6), Vector3(0.45, 0.02, 0.3), "d0b468", Vector3(0.0, float(k) * 41.0, 0.0))
	_pumpkin(bed + Vector3(-0.4, 0.9, 1.0), 0.75, -90.0, 0.15); _pumpkin(bed + Vector3(0.4, 0.45, -0.4), 0.8, -110.0, 0.39)
	_cyl(bed + Vector3(-0.3, 0.18, -0.2), 0.2, 0.3, "d8661f", Vector3(0.0, 0.0, 80.0), 8, 0.86)
	var pole: Vector3 = o + Vector3(-0.92, 0.0, -1.8)
	_box(pole + Vector3(0.0, deck + 0.9, 0.0), Vector3(0.06, 0.6, 0.06), "5a4030")
	_beam(pole + Vector3(0.0, deck + 1.18, 0.0), pole + Vector3(-0.3, deck + 1.22, 0.0), 0.03, "2a2c30")
	_lantern(pole + Vector3(-0.3, deck + 0.82, 0.0), 0.12, "2c3438", 0.0); _rpool(Vector3(pole.x - 0.3, 0.0, pole.z), 1.6, WARM_POOL, 0.12)
	_sign_q(o + Vector3(-0.96, deck + 0.42, 0.4), Vector3.BACK * 0.64, Vector3.UP * 0.32, Vector3.LEFT, "hayride")
	_cyl(Vector3(47.35, 0.06, 7.5), 0.1, 0.12, "e0782a", Vector3(78.0, 30.0, 0.0), 8, 1.15)
	_box(Vector3(47.5, 0.02, 7.7), Vector3(0.05, 0.03, 0.04), "7a2aa0", Vector3(0.0, 20.0, 0.0))
	_box(Vector3(47.3, 0.02, 7.85), Vector3(0.05, 0.03, 0.04), "2a8a3a", Vector3(0.0, -10.0, 0.0))
	_cyl(Vector3(47.45, 0.012, 11.4), 0.24, 0.024, "1e1a22", Vector3.ZERO, 10)
	_cyl(Vector3(47.45, 0.16, 11.4), 0.11, 0.3, "1e1a22", Vector3(0.0, 0.0, 14.0), 8, 0.05)

func _campsite_dinner() -> void:
	var g: Vector3 = Vector3(-4.0, 0.44, -30.0)
	for k: int in 5: _box(g + Vector3(-0.4 + float(k) * 0.2, 0.0, 0.0), Vector3(0.02, 0.02, 0.9), "2a2c2e")
	_box(g + Vector3(0.0, 0.0, -0.44), Vector3(0.9, 0.025, 0.025), "2a2c2e"); _box(g + Vector3(0.0, 0.0, 0.44), Vector3(0.9, 0.025, 0.025), "2a2c2e")
	_beam(g + Vector3(-0.44, 0.0, 0.0), g + Vector3(-0.58, -0.12, 0.0), 0.025, "2a2c2e"); _beam(g + Vector3(0.44, 0.0, 0.0), g + Vector3(0.58, -0.12, 0.0), 0.025, "2a2c2e")
	var pan: Vector3 = g + Vector3(-0.22, 0.03, -0.12); _cyl(pan, 0.16, 0.05, "1e1e20", Vector3.ZERO, 10); _box(pan + Vector3(0.28, 0.01, 0.0), Vector3(0.22, 0.02, 0.03), "1e1e20")
	for k: int in 3: _cyl(pan + Vector3(-0.06 + float(k) * 0.06, 0.035, 0.0), 0.016, 0.16, "b0503a", Vector3(90.0, 0.0, 0.0), 5)
	var pot: Vector3 = g + Vector3(0.24, 0.0, 0.16)
	_cyl(pot + Vector3(0.0, 0.11, 0.0), 0.07, 0.2, "9aa2a8", Vector3.ZERO, 8, 0.8); _cyl(pot + Vector3(0.0, 0.23, 0.0), 0.02, 0.04, "5a6066", Vector3.ZERO, 6); _box(pot + Vector3(-0.09, 0.12, 0.0), Vector3(0.03, 0.12, 0.02), "2a2c2e")
	for pl: Vector4 in [Vector4(-4.6, 0.5, -26.8, 1.0), Vector4(-3.2, 0.5, -26.78, 0.0), Vector4(-0.8, 0.5, -30.55, 1.0)]:
		var pp: Vector3 = Vector3(pl.x, pl.y, pl.z)
		_cyl(pp + Vector3(0.0, 0.008, 0.0), 0.11, 0.016, "b8c0c4", Vector3.ZERO, 10)
		if pl.w > 0.5: _cyl(pp + Vector3(0.02, 0.02, 0.0), 0.055, 0.016, "7a3a22", Vector3.ZERO, 8)
		_cyl(pp + Vector3(-0.02, 0.03, 0.03), 0.018, 0.14, "b0503a", Vector3(90.0, 70.0, 0.0), 5)
	_cyl(Vector3(-3.85, 0.545, -26.82), 0.04, 0.09, "4a6a8a", Vector3.ZERO, 6); _cyl(Vector3(-2.75, 0.58, -26.8), 0.035, 0.16, "b8262a", Vector3.ZERO, 6, 0.6)
	_cyl(Vector3(-0.78, 0.545, -30.95), 0.04, 0.09, "8a4a3a", Vector3.ZERO, 6); _box(Vector3(-0.8, 0.53, -29.35), Vector3(0.18, 0.06, 0.24), "ece6d8", Vector3(0.0, 18.0, 0.0))
	for k: int in 3: _box(Vector3(-0.72 + float(k) * 0.05, 0.52, -29.12 + float(k % 2) * 0.05), Vector3(0.04, 0.04, 0.04), "f4f0e4", Vector3(0.0, float(k) * 25.0, 0.0))
	_beam(Vector3(-5.75, 0.021, -31.2), Vector3(-4.75, 0.72, -30.55), 0.018, "6a5038"); _box(Vector3(-4.75, 0.72, -30.55), Vector3(0.05, 0.05, 0.05), "f2ead6")
	_beam(Vector3(-5.85, 0.021, -29.1), Vector3(-4.9, 0.68, -29.55), 0.018, "6a5038"); _box(Vector3(-4.9, 0.68, -29.55), Vector3(0.05, 0.05, 0.05), "f2ead6")
	_camp_chair(Vector3(-6.7, 0.021, -31.6), 62.0, "b86434")
	_cyl(Vector3(-6.1, 0.029, -28.85), 0.11, 0.016, "b8c0c4", Vector3.ZERO, 10); _box(Vector3(-6.0, 0.024, -28.65), Vector3(0.26, 0.006, 0.16), "7a3a22", Vector3(0.0, 30.0, 0.0))
	var cooler: Vector3 = Vector3(-6.95, 0.021, -27.55)
	_box(cooler + Vector3(0.0, 0.18, 0.0), Vector3(0.56, 0.36, 0.36), "c4443a", Vector3(0.0, 24.0, 0.0))
	_box(cooler + Vector3(0.0, 0.33, 0.0), Vector3(0.5, 0.04, 0.3), "5a8aa0", Vector3(0.0, 24.0, 0.0))
	_box(cooler - PropMeshBuilder.axes(24.0)[1] * 0.3 + Vector3(0.0, 0.2, 0.0), Vector3(0.58, 0.36, 0.06), "ebe3d2", Vector3(-62.0, 24.0, 0.0))
	var tent: Vector3 = Vector3(-7.7, 0.021, -33.35); var tax: Array[Vector3] = PropMeshBuilder.axes(40.0)
	_box(tent + tax[0] * 0.38 + Vector3(0.0, 0.42, 0.0), Vector3(0.04, 1.0, 1.9), "6a7a3a", Vector3(0.0, 40.0, 32.0))
	_box(tent - tax[0] * 0.5 + Vector3(0.0, 0.2, 0.0), Vector3(0.04, 0.95, 1.8), "5e6c34", Vector3(0.0, 44.0, -72.0))
	_beam(tent + tax[1] * 0.95, tent + tax[1] * 0.95 + Vector3(0.0, 0.92, 0.0) - tax[0] * 0.06, 0.03, "5a4030")
	_beam(tent - tax[1] * 0.95, tent - tax[1] * 0.7 + Vector3(0.0, 0.25, 0.0) - tax[0] * 0.5, 0.03, "5a4030")
	_box(tent + tax[1] * 1.35 + tax[0] * 0.05 + Vector3(0.0, 0.06, 0.0), Vector3(0.62, 0.1, 1.3), "3a5a8a", Vector3(0.0, 48.0, 0.0))
	_lantern(Vector3(-6.35, 0.021, -32.55), 0.29, "b83c32", 1.3)

func _tree_notice(trunk: Vector3, r: float, yaw: float, region: String, y: float, roll: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var c: Vector3 = trunk + ax[1] * (r + 0.025) + Vector3(0.0, y, 0.0)
	var up: Vector3 = Vector3.UP.rotated(ax[1], deg_to_rad(roll)); var right: Vector3 = ax[0].rotated(ax[1], deg_to_rad(roll))
	var h: float = 0.17 if region == "flyer" else 0.34
	_sign_q(c, right * 0.17, up * (h * 0.5), ax[1], region)
	_box(c + up * (h * 0.5 - 0.02) + ax[1] * 0.004, Vector3(0.03, 0.012, 0.01), "b8bcc0", Vector3(0.0, yaw, roll))

func _notices_and_flares() -> void:
	var signs_p: Array[Vector4] = [Vector4(-7.45, 5.0, 0.0, 0.0), Vector4(16.7, 24.7, 90.0, 0.0), Vector4(-40.7, -5.8, 90.0, 1.0), Vector4(-41.3, -31.8, 90.0, 1.0)]
	var sreg: PackedStringArray = ["chapel", "closed"]
	for s: Vector4 in signs_p:
		var bp: Vector3 = Vector3(s.x, 0.0, s.y); var fwd: Vector3 = PropMeshBuilder.axes(s.z)[1]
		_box(bp + Vector3(0.0, 0.875, 0.0) - fwd * 0.08, Vector3(0.1, 1.75, 0.1), "5a4636", Vector3(0.0, s.z, 0.0))
		_board(bp + Vector3(0.0, 1.385, 0.0), s.z, sreg[int(s.w)], 1.3, 0.65)
	var tn_pos: Array[Vector3] = [Vector3(18.07, 1.5, 35.33), Vector3(24.44, 1.62, 6.91), Vector3(25.38, 1.45, -1.64),
		Vector3(1.66, 1.58, -18.98), Vector3(-18.63, 1.5, -24.91), Vector3(-6.14, 1.62, -17.13), Vector3(-37.84, 1.52, -9.88)]
	var tn_meta: Array[Vector3] = [Vector3(0.36, -162.0, -3.0), Vector3(0.36, -98.0, 5.0), Vector3(0.36, -95.0, -6.0),
		Vector3(0.36, 30.0, 3.0), Vector3(0.36, 90.0, -4.0), Vector3(0.42, -90.0, 2.0), Vector3(0.36, 3.0, -5.0)]
	var tn_reg: PackedStringArray = ["curfew", "poster", "curfew", "curfew", "poster", "curfew", "curfew"]
	for i: int in tn_pos.size():
		_tree_notice(Vector3(tn_pos[i].x, 0.0, tn_pos[i].z), tn_meta[i].x, tn_meta[i].y, tn_reg[i], tn_pos[i].y, tn_meta[i].z)
	for f: Vector4 in [Vector4(-56.2, 30.6, 95.0, 0.11), Vector4(-57.6, 33.4, 70.0, 0.27), Vector4(56.4, 16.0, -100.0, 0.19),
			Vector4(57.4, 18.4, -75.0, 0.38), Vector4(-0.4, 31.2, 160.0, 0.44)]:
		var fp: Vector3 = Vector3(f.x, 0.046, f.y); var fwd: Vector3 = PropMeshBuilder.axes(f.z)[1]
		_cyl(fp + Vector3(0.0, 0.025, 0.0), 0.024, 0.3, "b5302a", Vector3(90.0, f.z, 0.0), 6)
		_gcyl(fp + fwd * 0.17 + Vector3(0.0, 0.03, 0.0), 0.03, 0.06, FLARE * 1.6, f.w, 5, 0.4)
		_b.halo(_glow_mat, fp + fwd * 0.18 + Vector3(0.0, 0.08, 0.0), 0.38, FLARE, f.w)
		_rpool(fp + fwd * 0.18, 1.7, FLARE_POOL, f.w)
