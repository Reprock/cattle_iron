extends Node
## Reference benchmark for CattleIron. Run benchmark.tscn as the current scene.
##
## Generates the benchmark data with a fixed random seed, times every operation of the
## reference benchmark, prints the results and compares them with baseline.cfg. When the
## baseline file does not exist, the current results are written as the baseline.
##
## Each operation runs in batches until at least one second of measured time has accumulated.
## The result is the average in microseconds per call. A batch is timed as a whole. Work that
## has to happen between repetitions (a fresh registry, a fresh empty tag set) is prepared
## before the batch starts and is not part of the measured time. The loop around each call is
## part of every result, so results are comparable with each other only on the same machine
## and build.

enum Operation {
	REGISTRY_LOAD_CONFIG,
	REGISTRY_RESOLVE,
	TAG_SET_ADD_REMOVE,
	TAG_SET_HAS_EXACT,
	TAG_SET_HAS_DESCENDANTS,
	INDEX_QUERY_Q1,
	INDEX_QUERY_Q2,
	INDEX_QUERY_Q3,
	INDEX_QUERY_Q4,
	INDEX_QUERY_Q5,
	INDEX_COUNT_Q1,
	INDEX_COUNT_Q2,
	INDEX_COUNT_Q3,
	INDEX_COUNT_Q4,
	INDEX_COUNT_Q5,
	INDEX_GET_ALL,
	TAG_SET_TO_SAVE_DATA,
	TAG_SET_TO_NETWORK_DATA,
	TAG_SET_LOAD_SAVE_DATA,
	TAG_SET_LOAD_NETWORK_DATA,
}

const _EXACT: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
const _INCLUDE: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS

const _KEYS: Array[String] = [
	"registry_load_config",
	"registry_resolve",
	"tag_set_add_remove",
	"tag_set_has_exact",
	"tag_set_has_descendants",
	"index_query_q1",
	"index_query_q2",
	"index_query_q3",
	"index_query_q4",
	"index_query_q5",
	"index_count_q1",
	"index_count_q2",
	"index_count_q3",
	"index_count_q4",
	"index_count_q5",
	"index_get_all",
	"tag_set_to_save_data",
	"tag_set_to_network_data",
	"tag_set_load_save_data",
	"tag_set_load_network_data",
]

const _SEED: int = 20261216
const _TOP_COUNT: int = 10
const _CHILD_COUNT: int = 9
const _GRANDCHILD_COUNT: int = 10
const _OBJECT_COUNT: int = 10000
const _TAGS_PER_OBJECT: int = 10
const _MAX_PICK_ATTEMPTS: int = 10000
const _MIN_MEASURED_US: int = 1000000
const _CALIBRATION_US: int = 10000
const _MAX_BATCH: int = 4096
const _MAX_CALIBRATION_STEPS: int = 16
const _MAX_BATCHES: int = 1000000
const _REGRESSION_FACTOR: float = 2.0
const _BASELINE_PATH: String = "res://addons/cattle_iron/tests/benchmark/baseline.cfg"
const _BASELINE_SECTION: String = "baseline"

var _registry: CattleIronRegistry = null
var _config: CattleIronConfig = null
var _index: CattleIronIndex = null
var _queries: Array[CattleIronQuery] = []
var _objects: Array[RefCounted] = []
var _sets: Array[CattleIronTagSet] = []
var _results: Array[Object] = []
var _grandchild_numbers: Array[int] = []
var _probe_set: CattleIronTagSet = null
var _held_tag: int = -1
var _held_top_tag: int = -1
var _free_tag: int = -1
var _resolve_path: StringName = &""
var _save_data: Dictionary[StringName, int] = {}
var _network_data: PackedByteArray = PackedByteArray()
var _failures: int = 0


func _ready() -> void:
	if _build_data():
		_run_all()
	get_tree().quit()


func _build_data() -> bool:
	var paths: Array[StringName] = []
	var grandchild_paths: Array[StringName] = []
	for top: int in _TOP_COUNT:
		var top_path: String = "t%d" % top
		paths.append(StringName(top_path))
		for child: int in _CHILD_COUNT:
			var child_path: String = "%s.c%d" % [top_path, child]
			paths.append(StringName(child_path))
			for grandchild: int in _GRANDCHILD_COUNT:
				var grandchild_path: StringName = StringName("%s.g%d" % [child_path, grandchild])
				paths.append(grandchild_path)
				grandchild_paths.append(grandchild_path)
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	library.paths = paths
	var libraries: Array[CattleIronTagLibrary] = [library]
	_config = CattleIronConfig.new()
	_config.libraries = libraries
	_registry = CattleIronRegistry.new()
	if not _is_ok(_registry.load_config(_config), "load_config"):
		return false
	if _registry.get_tag_count() != paths.size():
		push_error("Benchmark: the registry holds %d tags, expected %d."
				% [_registry.get_tag_count(), paths.size()])
		return false
	for grandchild_path: StringName in grandchild_paths:
		_grandchild_numbers.append(_registry.resolve(grandchild_path))
	_resolve_path = grandchild_paths[grandchild_paths.size() - 1]
	if not _build_objects():
		return false
	if not _build_queries():
		return false
	return _prepare_probe()


func _build_objects() -> bool:
	_index = CattleIronIndex.new(_registry)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _SEED
	for _slot: int in _OBJECT_COUNT:
		var object: RefCounted = RefCounted.new()
		var tag_set: CattleIronTagSet = CattleIronTagSet.new(_registry)
		var picked: Dictionary[int, bool] = {}
		for _attempt: int in _MAX_PICK_ATTEMPTS:
			if picked.size() == _TAGS_PER_OBJECT:
				break
			var pick: int = rng.randi_range(0, _grandchild_numbers.size() - 1)
			picked[_grandchild_numbers[pick]] = true
		if picked.size() != _TAGS_PER_OBJECT:
			push_error("Benchmark: could not pick %d distinct tags." % _TAGS_PER_OBJECT)
			return false
		for tag: int in picked:
			if not _is_ok(tag_set.add(tag), "add"):
				return false
		if not _is_ok(_index.register(object, tag_set), "register"):
			return false
		_objects.append(object)
		_sets.append(tag_set)
	return true


func _build_queries() -> bool:
	var grandchild: int = _number_of("t3.c4.g5")
	var child: int = _number_of("t3.c4")
	var top: int = _number_of("t3")
	var other_top: int = _number_of("t7")
	var three: PackedInt32Array = PackedInt32Array([
		_number_of("t1.c1.g1"),
		_number_of("t5.c2.g3"),
		_number_of("t8.c8.g9"),
	])
	if grandchild < 0 or child < 0 or top < 0 or other_top < 0 or three.has(-1):
		push_error("Benchmark: a query tag path is unknown.")
		return false
	var q1: CattleIronQuery = CattleIronQuery.new(_registry)
	var q2: CattleIronQuery = CattleIronQuery.new(_registry)
	var q3: CattleIronQuery = CattleIronQuery.new(_registry)
	var q4: CattleIronQuery = CattleIronQuery.new(_registry)
	var q5: CattleIronQuery = CattleIronQuery.new(_registry)
	var errors: Array[Error] = [
		q1.require_all(PackedInt32Array([grandchild]), _EXACT),
		q2.require_all(PackedInt32Array([top]), _INCLUDE),
		q3.require_any(three, _EXACT),
		q4.require_all(PackedInt32Array([child]), _INCLUDE),
		q4.exclude(PackedInt32Array([grandchild]), _EXACT),
		q5.exclude(PackedInt32Array([other_top]), _INCLUDE),
	]
	for build_error: Error in errors:
		if not _is_ok(build_error, "query condition"):
			return false
	_queries = [q1, q2, q3, q4, q5]
	return true


func _prepare_probe() -> bool:
	_probe_set = _sets[0]
	var held: PackedInt32Array = _probe_set.get_tags()
	if held.size() != _TAGS_PER_OBJECT:
		push_error("Benchmark: the probe set holds %d tags." % held.size())
		return false
	_held_tag = held[0]
	_held_top_tag = _registry.get_parent(_registry.get_parent(_held_tag))
	for number: int in _grandchild_numbers:
		if not _probe_set.has(number, _EXACT):
			_free_tag = number
			break
	if _free_tag < 0 or _held_top_tag < 0:
		push_error("Benchmark: could not choose the probe tags.")
		return false
	_save_data = _probe_set.to_save_data()
	_network_data = _probe_set.to_network_data()
	return true


func _number_of(path: String) -> int:
	return _registry.resolve(StringName(path))


func _is_ok(error: Error, what: String) -> bool:
	if error == OK:
		return true
	push_error("Benchmark: %s failed with %s." % [what, error_string(error)])
	return false


func _run_all() -> void:
	print("CattleIron reference benchmark")
	print("Godot %s, %s, %s build" % [
		_get_engine_version(),
		OS.get_processor_name(),
		"debug" if OS.is_debug_build() else "release",
	])
	print("%d tags, %d objects, %d tags per object, seed %d" % [
		_registry.get_tag_count(), _objects.size(), _TAGS_PER_OBJECT, _SEED,
	])
	var measured: Array[float] = []
	for position: int in _KEYS.size():
		measured.append(_measure(_operation_at(position)))
	_report(measured)


func _get_engine_version() -> String:
	var version_info: Dictionary = Engine.get_version_info()
	var version: Variant = version_info.get("string", "unknown")
	if version is String:
		var text: String = version
		return text
	return "unknown"


func _operation_at(position: int) -> Operation:
	var raw_value: int = position
	return raw_value as Operation


func _measure(operation: Operation) -> float:
	_failures = 0
	var batch_size: int = 1
	for _step: int in _MAX_CALIBRATION_STEPS:
		var calibration_us: int = _run_batch(operation, batch_size)
		if calibration_us >= _CALIBRATION_US or batch_size >= _MAX_BATCH:
			break
		batch_size *= 2
	var measured_us: int = 0
	var measured_calls: int = 0
	for _batch: int in _MAX_BATCHES:
		measured_us += _run_batch(operation, batch_size)
		measured_calls += batch_size
		if measured_us >= _MIN_MEASURED_US:
			break
	if _failures > 0:
		push_error("Benchmark: %d calls of %s returned an error."
				% [_failures, _KEYS[operation]])
	return float(measured_us) / float(measured_calls)


func _run_batch(operation: Operation, batch_size: int) -> int:
	match operation:
		Operation.REGISTRY_LOAD_CONFIG:
			return _batch_load_config(batch_size)
		Operation.REGISTRY_RESOLVE:
			return _batch_resolve(batch_size)
		Operation.TAG_SET_ADD_REMOVE:
			return _batch_add_remove(batch_size)
		Operation.TAG_SET_HAS_EXACT:
			return _batch_has(batch_size, _held_tag, _EXACT)
		Operation.TAG_SET_HAS_DESCENDANTS:
			return _batch_has(batch_size, _held_top_tag, _INCLUDE)
		Operation.INDEX_QUERY_Q1:
			return _batch_query(batch_size, 0)
		Operation.INDEX_QUERY_Q2:
			return _batch_query(batch_size, 1)
		Operation.INDEX_QUERY_Q3:
			return _batch_query(batch_size, 2)
		Operation.INDEX_QUERY_Q4:
			return _batch_query(batch_size, 3)
		Operation.INDEX_QUERY_Q5:
			return _batch_query(batch_size, 4)
		Operation.INDEX_COUNT_Q1:
			return _batch_count(batch_size, 0)
		Operation.INDEX_COUNT_Q2:
			return _batch_count(batch_size, 1)
		Operation.INDEX_COUNT_Q3:
			return _batch_count(batch_size, 2)
		Operation.INDEX_COUNT_Q4:
			return _batch_count(batch_size, 3)
		Operation.INDEX_COUNT_Q5:
			return _batch_count(batch_size, 4)
		Operation.INDEX_GET_ALL:
			return _batch_get_all(batch_size)
		Operation.TAG_SET_TO_SAVE_DATA:
			return _batch_to_save_data(batch_size)
		Operation.TAG_SET_TO_NETWORK_DATA:
			return _batch_to_network_data(batch_size)
		Operation.TAG_SET_LOAD_SAVE_DATA:
			return _batch_load_save_data(batch_size)
		Operation.TAG_SET_LOAD_NETWORK_DATA:
			return _batch_load_network_data(batch_size)
		_:
			push_error("Benchmark._run_batch: unknown operation %d." % operation)
			return 0


func _batch_load_config(batch_size: int) -> int:
	var fresh: Array[CattleIronRegistry] = []
	for _slot: int in batch_size:
		fresh.append(CattleIronRegistry.new())
	var start: int = Time.get_ticks_usec()
	for target: CattleIronRegistry in fresh:
		var load_error: Error = target.load_config(_config)
		if load_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _batch_resolve(batch_size: int) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var _number: int = _registry.resolve(_resolve_path)
	return Time.get_ticks_usec() - start


func _batch_add_remove(batch_size: int) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var add_error: Error = _probe_set.add(_free_tag)
		var remove_error: Error = _probe_set.remove(_free_tag)
		if add_error != OK or remove_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _batch_has(batch_size: int, tag: int, match_mode: CattleIronTagSet.Match) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var _is_present: bool = _probe_set.has(tag, match_mode)
	return Time.get_ticks_usec() - start


func _batch_query(batch_size: int, query_position: int) -> int:
	var tag_query: CattleIronQuery = _queries[query_position]
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var query_error: Error = _index.query(tag_query, _results)
		if query_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _batch_count(batch_size: int, query_position: int) -> int:
	var tag_query: CattleIronQuery = _queries[query_position]
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var _match_count: int = _index.count(tag_query)
	return Time.get_ticks_usec() - start


func _batch_get_all(batch_size: int) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var all_error: Error = _index.get_all(_results)
		if all_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _batch_to_save_data(batch_size: int) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var _data: Dictionary[StringName, int] = _probe_set.to_save_data()
	return Time.get_ticks_usec() - start


func _batch_to_network_data(batch_size: int) -> int:
	var start: int = Time.get_ticks_usec()
	for _call: int in batch_size:
		var _bytes: PackedByteArray = _probe_set.to_network_data()
	return Time.get_ticks_usec() - start


func _batch_load_save_data(batch_size: int) -> int:
	var fresh: Array[CattleIronTagSet] = []
	for _slot: int in batch_size:
		fresh.append(CattleIronTagSet.new(_registry))
	var start: int = Time.get_ticks_usec()
	for target: CattleIronTagSet in fresh:
		var load_error: Error = target.load_save_data(_save_data)
		if load_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _batch_load_network_data(batch_size: int) -> int:
	var fresh: Array[CattleIronTagSet] = []
	for _slot: int in batch_size:
		fresh.append(CattleIronTagSet.new(_registry))
	var start: int = Time.get_ticks_usec()
	for target: CattleIronTagSet in fresh:
		var load_error: Error = target.load_network_data(_network_data)
		if load_error != OK:
			_failures += 1
	return Time.get_ticks_usec() - start


func _report(measured: Array[float]) -> void:
	var baseline: ConfigFile = ConfigFile.new()
	var has_baseline: bool = FileAccess.file_exists(_BASELINE_PATH)
	if has_baseline:
		var load_error: Error = baseline.load(_BASELINE_PATH)
		if load_error != OK:
			push_error("Benchmark: could not read %s: %s"
					% [_BASELINE_PATH, error_string(load_error)])
			return
	var regressions: int = 0
	for position: int in _KEYS.size():
		var key: String = _KEYS[position]
		var current_us: float = snappedf(measured[position], 0.001)
		if not has_baseline:
			baseline.set_value(_BASELINE_SECTION, key, current_us)
			print("%-28s %12.3f us" % [key, current_us])
			continue
		var stored: Variant = baseline.get_value(_BASELINE_SECTION, key, null)
		if not stored is float:
			print("%-28s %12.3f us   no baseline" % [key, current_us])
			continue
		var baseline_us: float = stored
		var ratio: float = current_us / baseline_us if baseline_us > 0.0 else 0.0
		var verdict: String = ""
		if baseline_us > 0.0 and current_us > baseline_us * _REGRESSION_FACTOR:
			verdict = "   REGRESSION"
			regressions += 1
		print("%-28s %12.3f us   baseline %12.3f us   x%.2f%s"
				% [key, current_us, baseline_us, ratio, verdict])
	if has_baseline:
		print("%d regression(s)." % regressions)
		return
	var save_error: Error = baseline.save(_BASELINE_PATH)
	if save_error != OK:
		push_error("Benchmark: could not write %s: %s"
				% [_BASELINE_PATH, error_string(save_error)])
		return
	print("No baseline existed: wrote %s." % _BASELINE_PATH)
