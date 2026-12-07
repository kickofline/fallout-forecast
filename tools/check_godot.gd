extends SceneTree
## Headless smoke test: compiles every project GDScript and instantiates
## the title, main, and district scenes with zero engine/script errors.

const SCENES: Array[String] = [
	"res://ui/title.tscn",
	"res://main.tscn",
	"res://levels/pinecrest/level_pinecrest.tscn",
	"res://levels/harbor/level_harbor.tscn",
	"res://levels/maple_hollow/level_maple_hollow.tscn",
]
const SKIP_DIRS: Array[String] = ["res://.godot", "res://addons", "res://build", "res://export"]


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
	var errors: PackedStringArray = _logger.snapshot()
	if not errors.is_empty():
		for entry: String in errors:
			printerr("  ERR: ", entry)
		printerr("CHECK_FAILED: Godot reported ", errors.size(), " error(s)")
		quit(1)
		return
	print("CHECK_OK")
	quit(0)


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
