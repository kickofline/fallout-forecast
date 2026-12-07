extends SceneTree
## Headless smoke test: compiles every project GDScript, instantiates the title,
## main, and district scenes, then runs main.tscn live in the tree (solo run: local
## player physics, a few infected spawned next to each other, one freed mid-grid)
## and requires zero engine/script errors throughout.

const SCENES: Array[String] = [
	"res://ui/title.tscn",
	"res://main.tscn",
	"res://levels/pinecrest/level_pinecrest.tscn",
	"res://levels/harbor/level_harbor.tscn",
	"res://levels/maple_hollow/level_maple_hollow.tscn",
]
const SKIP_DIRS: Array[String] = ["res://.godot", "res://addons", "res://build", "res://export"]
const LIVE_FRAMES: int = 6
const CLUSTER: int = 5
const DRIP_SCENE: String = "res://enemies/drip/drip.tscn"


class SmokeLog extends Logger:
	var _mutex: Mutex = Mutex.new()
	var _errors: PackedStringArray = []

	func _log_error(
		function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		var detail: String = rationale if not rationale.is_empty() else code
		_mutex.lock()
		_errors.append("%s:%d (%s): %s" % [file, line, function, detail])
		_mutex.unlock()

	func snapshot() -> PackedStringArray:
		_mutex.lock()
		var copy: PackedStringArray = _errors.duplicate()
		_mutex.unlock()
		return copy


var _logger: SmokeLog = SmokeLog.new()


func _init() -> void:
	OS.add_logger(_logger)
	# Never let a synthetic run reach production telemetry.
	OS.set_environment("FALLOUT_TELEMETRY_URL", "http://127.0.0.1:1/")
	OS.unset_environment("FALLOUT_TELEMETRY_FORCE")


func _initialize() -> void:
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_logger)


func _run() -> void:
	var script_count: int = _compile_all("res://")
	print("Compiled ", script_count, " scripts")
	for path: String in SCENES:
		var scene: PackedScene = ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene == null or not scene.can_instantiate():
			printerr("CHECK_FAILED: could not load ", path)
			quit(1)
			return
		var instance: Node = scene.instantiate()
		if instance == null:
			printerr("CHECK_FAILED: could not instantiate ", path)
			quit(1)
			return
		if path == "res://ui/title.tscn":
			root.add_child(instance)
			await process_frame
		instance.free()
		print("Instantiated ", path)

	await process_frame
	if not await _tick_main():
		quit(1)
		return
	await process_frame
	var errors: PackedStringArray = _logger.snapshot()
	if not errors.is_empty():
		for entry: String in errors:
			printerr("  ERR: ", entry)
		printerr("CHECK_FAILED: Godot reported ", errors.size(), " error(s)")
		quit(1)
		return
	print("CHECK_OK")
	quit(0)


## Runs main.tscn in the tree for LIVE_FRAMES physics + process ticks, then spawns a
## tight cluster of Drips, frees one while the separation grid still caches it, and
## ticks again. Guards the per-tick touch-assist typing and freed-enemy grid paths.
func _tick_main() -> bool:
	var scene: PackedScene = ResourceLoader.load("res://main.tscn", "PackedScene") as PackedScene
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _ticks(LIVE_FRAMES)
	var player: Node3D = get_first_node_in_group("local_player") as Node3D
	var spawner: Node = main.get_node_or_null("Enemies")
	if player == null or spawner == null:
		printerr("CHECK_FAILED: main.tscn produced no local player or enemy spawner")
		main.free()
		return false
	var drip: PackedScene = load(DRIP_SCENE) as PackedScene
	# One spawn per frame staggers their 3-tick separation updates the way live waves do,
	# so freeing one leaves a stale entry that the others read before the grid rebuilds.
	var enemies: Array[Node] = []
	for i: int in CLUSTER:
		var at: Vector3 = player.global_position + Vector3(9.0 + 0.4 * float(i), 0.0, 0.3 * float(i))
		var enemy: Node = spawner.call("_spawn_near", drip, at, 0.0) as Node
		if enemy != null:
			enemies.append(enemy)
		await _ticks(1)
	if enemies.size() < 3:
		printerr("CHECK_FAILED: spawned only ", enemies.size(), " infected for the live tick")
		main.free()
		return false
	await _ticks(3)
	for i: int in 2:
		enemies[i].queue_free()
		await _ticks(1)
	await _ticks(LIVE_FRAMES)
	print("Ticked main.tscn live: ", LIVE_FRAMES * 2 + CLUSTER + 5, " frames, ", enemies.size(), " infected (2 freed mid-grid)")
	main.queue_free()
	await process_frame
	return true


func _ticks(count: int) -> void:
	for _i: int in count:
		await physics_frame
		await process_frame


func _compile_all(dir_path: String) -> int:
	var count: int = 0
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return 0
	for sub: String in dir.get_directories():
		var sub_path: String = dir_path.path_join(sub)
		if not sub.begins_with(".") and sub_path not in SKIP_DIRS:
			count += _compile_all(sub_path)
	for file: String in dir.get_files():
		if file.get_extension() != "gd":
			continue
		var path: String = dir_path.path_join(file)
		if path == "res://tools/check_godot.gd":
			continue
		var script: GDScript = ResourceLoader.load(path, "GDScript") as GDScript
		if script == null:
			printerr("CHECK_FAILED: could not compile ", path)
		count += 1
	return count
