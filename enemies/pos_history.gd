class_name PosHistory
extends RefCounted
## Fixed-cap timestamped position buffer for host hitscan lag compensation.

const LIMIT: int = 24
var _times: PackedInt64Array = PackedInt64Array()
var _points: PackedVector3Array = PackedVector3Array()

func clear() -> void:
	_times.clear()
	_points.clear()

func record(pos: Vector3) -> void:
	if _times.size() >= LIMIT:
		_times.remove_at(0)
		_points.remove_at(0)
	_times.append(Time.get_ticks_msec())
	_points.append(pos)

func sample(target_ms: int, fallback: Vector3) -> Vector3:
	var n: int = _times.size()
	if n == 0:
		return fallback
	if target_ms >= _times[n - 1]:
		return _points[n - 1]
	if target_ms <= _times[0]:
		return _points[0]
	for i: int in range(n - 1, 0, -1):
		var t0: int = _times[i - 1]
		var t1: int = _times[i]
		if target_ms >= t0 and target_ms <= t1:
			var span: float = float(t1 - t0)
			return _points[i - 1].lerp(_points[i], clampf(float(target_ms - t0) / span, 0.0, 1.0) if span > 0.0 else 0.0)
	return fallback
