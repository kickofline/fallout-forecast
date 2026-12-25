extends Node
## Autoload "CheckGuard": ends scripted checks (`godot -s check.gd`) that would never exit.
##
## A script error after an `await` abandons the coroutine that was going to call quit(), so
## Godot idles until something kills it. Once a script error is logged the check gets
## ERROR_GRACE_MS to finish by itself, and any check is stopped after FALLOUT_CHECK_TIMEOUT
## seconds (default 300, 0 = no limit). FALLOUT_CHECK_KEEP_GOING=1 tolerates script errors.
## Runs on a thread so a blocked main loop is caught too. Does nothing in the game or server.

const ERROR_GRACE_MS: int = 5000
const QUIT_GRACE_MS: int = 3000
const POLL_MS: int = 50
const DEFAULT_LIMIT_S: int = 300


class ErrorWatch extends Logger:
	var first_error_ms: int = -1

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT and first_error_ms < 0:
			first_error_ms = Time.get_ticks_msec()


var _tree: SceneTree
var _watch: ErrorWatch
var _thread: Thread
var _stopping: bool = false


func _ready() -> void:
	# Only `-s` attaches a script to the main loop. A scripted server runs until it is stopped.
	_tree = get_tree()
	if _tree.get_script() == null or "--server" in OS.get_cmdline_user_args():
		return
	if OS.get_environment("FALLOUT_CHECK_KEEP_GOING") != "1":
		_watch = ErrorWatch.new()
		OS.add_logger(_watch)
	var limit: String = OS.get_environment("FALLOUT_CHECK_TIMEOUT")
	_thread = Thread.new()
	_thread.start(_guard.bind(limit.to_int() if limit.is_valid_int() else DEFAULT_LIMIT_S))


func _exit_tree() -> void:
	_stopping = true
	if _thread != null:
		_thread.wait_to_finish()
	if _watch != null:
		OS.remove_logger(_watch)


func _guard(limit_s: int) -> void:
	var reason: String = ""
	while reason.is_empty():
		if _stopping:
			return
		OS.delay_msec(POLL_MS)
		var now: int = Time.get_ticks_msec()
		if _watch != null and _watch.first_error_ms >= 0 and now - _watch.first_error_ms > ERROR_GRACE_MS:
			reason = "script error above, and the check did not finish"
		elif limit_s > 0 and now > limit_s * 1000:
			reason = "still running after %d s (raise FALLOUT_CHECK_TIMEOUT if that is expected)" % limit_s
	printerr("CHECK_GUARD: stopped, ", reason)
	_tree.quit.call_deferred(1)
	var asked_ms: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - asked_ms < QUIT_GRACE_MS:
		if _stopping:
			return
		OS.delay_msec(POLL_MS)
	# Not OS.kill(): on Windows that exits 0, so a hung check would look like a pass.
	OS.crash("CHECK_GUARD: the main loop is blocked")
