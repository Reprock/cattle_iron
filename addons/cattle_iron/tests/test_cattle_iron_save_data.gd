## Tests for the save data functions of CattleIronTagSet, written from the CattleIron tag
## system spec (sections Save and network integration, Change notification, Error reporting
## and Test plan). The network data functions are tested in test_cattle_iron_network_data.gd.
extends GutTest

enum ProbeMode {
	RECORD,
	TRY_CHANGES,
	COUNT_INDEX,
}

const _EXACT: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
const _INCLUDE: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS

var _probe_mode: ProbeMode = ProbeMode.RECORD
var _probe_set: CattleIronTagSet = null
var _probe_index: CattleIronIndex = null
var _probe_query: CattleIronQuery = null
var _probe_data: Dictionary[StringName, int] = {}
var _probe_tags: Array[int] = []
var _probe_present: Array[bool] = []
var _probe_codes: Array[int] = []
var _probe_counts: Array[int] = []


func before_each() -> void:
	_probe_mode = ProbeMode.RECORD
	_probe_set = null
	_probe_index = null
	_probe_query = null
	_probe_data = {}
	_probe_tags.clear()
	_probe_present.clear()
	_probe_codes.clear()
	_probe_counts.clear()


func _build_registry(
		paths: Array[StringName],
		migrations: Dictionary[StringName, StringName],
		retired: Array[StringName],
) -> CattleIronRegistry:
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	library.paths = paths
	var libraries: Array[CattleIronTagLibrary] = [library]
	var config: CattleIronConfig = CattleIronConfig.new()
	config.libraries = libraries
	config.migrations = migrations
	config.retired = retired
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var load_error: Error = registry.load_config(config)
	if load_error != OK:
		fail_test("test setup: registry did not load, error " + error_string(load_error))
	return registry


func _tree_paths() -> Array[StringName]:
	return [&"a", &"a.b", &"a.b.c", &"a.b.d", &"a.e", &"f"]


func _save_registry() -> CattleIronRegistry:
	var migrations: Dictionary[StringName, StringName] = {
		&"x": &"a.e",
		&"a.old": &"a.b.c",
	}
	var retired: Array[StringName] = [&"gone", &"a.gone"]
	return _build_registry(_tree_paths(), migrations, retired)


func _long_segment_path() -> StringName:
	return StringName("k".repeat(31) + "." + "k".repeat(32))


func _too_long_path() -> StringName:
	return StringName("k".repeat(31) + "." + "k".repeat(33))


func _boundary_registry() -> CattleIronRegistry:
	var paths: Array[StringName] = [
		&"a",
		&"a.b",
		&"a.b.c",
		&"a.b.c.d",
		&"a.b.c.d.e",
		&"a.b.c.d.e.f",
		&"a.b.c.d.e.f.g",
		&"a.b.c.d.e.f.g.h",
		StringName("k".repeat(31)),
		_long_segment_path(),
	]
	var migrations: Dictionary[StringName, StringName] = {}
	var retired: Array[StringName] = []
	return _build_registry(paths, migrations, retired)


func _build_set(registry: CattleIronRegistry, tags: Array[int]) -> CattleIronTagSet:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	for tag: int in tags:
		var add_error: Error = tag_set.add(tag)
		if add_error != OK:
			fail_test("test setup: add(%d) failed with %s" % [tag, error_string(add_error)])
	return tag_set


func _same_data(got: Dictionary[StringName, int], expected: Dictionary[StringName, int]) -> bool:
	if got.size() != expected.size():
		return false
	for path: StringName in expected:
		if not got.has(path):
			return false
		if got[path] != expected[path]:
			return false
	return true


func _connect_probe(tag_set: CattleIronTagSet, mode: ProbeMode) -> void:
	_probe_set = tag_set
	_probe_mode = mode
	var connect_code: int = tag_set.changed.connect(_on_probe_set_changed)
	if connect_code != OK:
		fail_test("test setup: could not connect the changed signal")


func _on_probe_set_changed(tag: int, present: bool) -> void:
	match _probe_mode:
		ProbeMode.RECORD:
			_probe_tags.append(tag)
			_probe_present.append(present)
		ProbeMode.TRY_CHANGES:
			_probe_codes.append(_probe_set.add(0))
			_probe_codes.append(_probe_set.remove(tag))
			_probe_codes.append(_probe_set.clear())
			_probe_codes.append(_probe_set.load_save_data(_probe_data))
			_probe_codes.append(_probe_set.load_network_data(PackedByteArray()))
		ProbeMode.COUNT_INDEX:
			_probe_counts.append(_probe_index.count(_probe_query))
		_:
			pass


func _thread_task(
		tag_set: CattleIronTagSet,
		data: Dictionary[StringName, int],
		box: Array[int],
) -> void:
	box.append(tag_set.to_save_data().size())
	box.append(tag_set.load_save_data(data))


func _thread_calls(
		tag_set: CattleIronTagSet,
		data: Dictionary[StringName, int],
) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_thread_task.bind(tag_set, data, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func test_to_save_data_of_an_empty_set_is_empty() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = tag_set.to_save_data()
	assert_eq(data.size(), 0)
	assert_push_error_count(0)


func test_to_save_data_lists_present_tags_with_their_counts() -> void:
	var tag_set: CattleIronTagSet = _build_set(_save_registry(), [2, 2, 5, 0])
	var expected: Dictionary[StringName, int] = {&"a": 1, &"a.b.c": 2, &"f": 1}
	var data: Dictionary[StringName, int] = tag_set.to_save_data()
	assert_true(_same_data(data, expected), "got " + str(data))
	assert_push_error_count(0)


func test_to_save_data_returns_a_copy() -> void:
	var tag_set: CattleIronTagSet = _build_set(_save_registry(), [5])
	var data: Dictionary[StringName, int] = tag_set.to_save_data()
	data[&"f"] = 99
	data[&"a"] = 1
	assert_eq(tag_set.get_count(5), 1)
	assert_eq(tag_set.get_count(0), 0)


func test_to_save_data_of_an_invalid_set_is_empty_and_reported() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(invalid_set.to_save_data().size(), 0)
	assert_push_error_count(2, "the constructor and the refused call")


func test_load_save_data_applies_the_counts() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"a.b.c": 2, &"f": 1, &"a": 65535}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_count(2), 2)
	assert_eq(tag_set.get_count(5), 1)
	assert_eq(tag_set.get_count(0), 65535)
	assert_true(tag_set.has(1, _INCLUDE), "descendants are tracked: a.b holds a.b.c")
	assert_false(tag_set.has(1, _EXACT))
	assert_eq(tag_set.get_tags(), PackedInt32Array([0, 2, 5]))
	assert_push_error_count(0)


func test_save_data_round_trips() -> void:
	var registry: CattleIronRegistry = _save_registry()
	var source: CattleIronTagSet = _build_set(registry, [0, 2, 2, 3, 5, 5, 5])
	var target: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(target.load_save_data(source.to_save_data()), OK)
	assert_eq(target.get_tags(), source.get_tags())
	for tag: int in 6:
		assert_eq(target.get_count(tag), source.get_count(tag), "count of tag %d" % tag)
	assert_push_error_count(0)


func test_load_save_data_with_empty_data_is_ok_and_notifies_nothing() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	_connect_probe(tag_set, ProbeMode.RECORD)
	var data: Dictionary[StringName, int] = {}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_true(tag_set.is_empty())
	assert_eq(_probe_tags.size(), 0)
	assert_push_error_count(0)


func test_counts_one_and_65535_are_accepted() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"a": 1, &"f": 65535}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_count(0), 1)
	assert_eq(tag_set.get_count(5), 65535)
	assert_push_error_count(0)


func test_counts_outside_one_to_65535_are_invalid_data_and_reported_once_each() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var bad_counts: Array[int] = [0, -1, 65536, 100000]
	for bad_count: int in bad_counts:
		var data: Dictionary[StringName, int] = {&"a": bad_count}
		assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA, "count %d" % bad_count)
		assert_true(tag_set.is_empty(), "nothing applied for count %d" % bad_count)
	assert_push_error_count(4)


func test_every_malformed_path_is_reported_once() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var bad_paths: Array[StringName] = [
		&"",
		&"A",
		&"a..b",
		&".a",
		&"a.",
		&"a.B",
		&"1a",
		&"a_",
		&"_a",
		&"a__b",
		&"a b",
		&"a-b",
		&"a.b.c.d.e.f.g.h.i",
		_too_long_path(),
	]
	var data: Dictionary[StringName, int] = {}
	for bad_path: StringName in bad_paths:
		data[bad_path] = 1
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty())
	assert_push_error_count(bad_paths.size(), "one report per malformed entry")


func test_a_malformed_path_and_a_bad_count_in_one_entry_report_once() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"A.b": 0}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_push_error_count(1)


func test_paths_of_eight_segments_and_64_characters_pass_the_format_check() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_boundary_registry())
	var data: Dictionary[StringName, int] = {
		&"a.b.c.d.e.f.g.h": 1,
		_long_segment_path(): 2,
	}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_tags().size(), 2)
	assert_push_error_count(0)


func test_paths_of_nine_segments_and_65_characters_are_invalid_data() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_boundary_registry())
	var nine_segments: Dictionary[StringName, int] = {&"a.b.c.d.e.f.g.h.i": 1}
	var too_long: Dictionary[StringName, int] = {_too_long_path(): 1}
	assert_eq(tag_set.load_save_data(nine_segments), ERR_INVALID_DATA, "nine segments")
	assert_eq(tag_set.load_save_data(too_long), ERR_INVALID_DATA, "65 characters")
	assert_true(tag_set.is_empty())
	assert_push_error_count(2)


func test_format_errors_stop_the_load_before_unknown_paths_are_checked() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"BAD": 1, &"unknown": 1}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_push_error_count(1, "only the malformed entry is reported")


func test_every_unknown_path_is_reported_once_and_nothing_is_applied() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	_connect_probe(tag_set, ProbeMode.RECORD)
	var data: Dictionary[StringName, int] = {
		&"zz": 1,
		&"a": 1,
		&"yy": 1,
		&"f": 2,
		&"xx.yy": 1,
	}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty(), "all or nothing")
	assert_eq(_probe_tags.size(), 0, "nothing notified")
	assert_push_error_count(3, "zz, yy and xx.yy")


func test_a_migrated_path_loads_under_its_new_path_and_adds_to_it() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"x": 2, &"a.e": 3, &"a.old": 1}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_count(4), 5, "x (2) and a.e (3) are the same tag")
	assert_eq(tag_set.get_count(2), 1, "a.old became a.b.c")
	assert_eq(tag_set.get_tags(), PackedInt32Array([2, 4]))
	assert_push_error_count(0)


func test_retired_paths_are_dropped_without_a_report() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"gone": 4, &"a.gone": 1, &"f": 1}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]))
	assert_push_error_count(0)


func test_data_with_only_retired_paths_loads_an_empty_set_and_notifies_nothing() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	_connect_probe(tag_set, ProbeMode.RECORD)
	var data: Dictionary[StringName, int] = {&"gone": 4}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_true(tag_set.is_empty())
	assert_eq(_probe_tags.size(), 0)
	assert_push_error_count(0)


func test_a_total_above_65535_on_one_live_path_is_invalid_data() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"x": 40000, &"a.e": 30000}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty())
	assert_push_error_count(1)


func test_a_total_of_exactly_65535_is_accepted() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"x": 65000, &"a.e": 535}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(tag_set.get_count(4), 65535)
	assert_push_error_count(0)


func test_every_live_path_over_the_limit_is_reported_once() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {
		&"x": 40000,
		&"a.e": 30000,
		&"a.old": 40000,
		&"a.b.c": 30000,
		&"f": 1,
	}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty())
	assert_push_error_count(2, "a.e and a.b.c")


func test_an_unknown_path_stops_the_load_before_the_totals_are_checked() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"x": 40000, &"a.e": 30000, &"unknown": 1}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty())
	assert_push_error_count(1, "only the unknown path is reported, not the total")


func test_the_format_is_checked_before_paths_are_resolved() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var data: Dictionary[StringName, int] = {&"gone": 0}
	assert_eq(tag_set.load_save_data(data), ERR_INVALID_DATA, "a retired path with count 0")
	assert_true(tag_set.is_empty())
	assert_push_error_count(1)


func test_a_set_that_is_not_empty_refuses_the_load_before_the_data_is_read() -> void:
	var tag_set: CattleIronTagSet = _build_set(_save_registry(), [5])
	var bad_data: Dictionary[StringName, int] = {&"BAD": 0}
	var good_data: Dictionary[StringName, int] = {&"a": 1}
	var empty_data: Dictionary[StringName, int] = {}
	assert_eq(tag_set.load_save_data(bad_data), ERR_ALREADY_EXISTS, "invalid data")
	assert_eq(tag_set.load_save_data(good_data), ERR_ALREADY_EXISTS, "valid data")
	assert_eq(tag_set.load_save_data(empty_data), ERR_ALREADY_EXISTS, "empty data")
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "the set is unchanged")
	assert_push_error_count(3)


func test_a_failed_load_can_be_followed_by_a_successful_one() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	var bad_data: Dictionary[StringName, int] = {&"unknown": 1}
	var good_data: Dictionary[StringName, int] = {&"f": 3}
	assert_eq(tag_set.load_save_data(bad_data), ERR_INVALID_DATA)
	assert_eq(tag_set.load_save_data(good_data), OK)
	assert_eq(tag_set.get_count(5), 3)
	assert_push_error_count(1)


func test_load_save_data_on_an_invalid_set_is_unconfigured() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	var data: Dictionary[StringName, int] = {&"a": 1}
	assert_eq(invalid_set.load_save_data(data), ERR_UNCONFIGURED)
	assert_push_error_count(2, "the constructor and the refused call")


func test_calls_from_another_thread_are_unavailable() -> void:
	var tag_set: CattleIronTagSet = _build_set(_save_registry(), [5])
	var data: Dictionary[StringName, int] = {&"a": 1}
	var results: Array[int] = _thread_calls(tag_set, data)
	assert_eq(results, [0, ERR_UNAVAILABLE] as Array[int])
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "nothing changed")
	assert_push_error_count(2)


func test_the_thread_check_comes_before_the_validity_check() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	var data: Dictionary[StringName, int] = {&"a": 1}
	var results: Array[int] = _thread_calls(invalid_set, data)
	assert_eq(results, [0, ERR_UNAVAILABLE] as Array[int])
	assert_push_error_count(3, "the constructor and two refused calls")


func test_changed_is_emitted_once_per_present_tag_in_ascending_order() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	_connect_probe(tag_set, ProbeMode.RECORD)
	var data: Dictionary[StringName, int] = {&"f": 1, &"a.e": 2, &"a.b.c": 1, &"a": 3}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(_probe_tags, [0, 2, 4, 5] as Array[int])
	assert_eq(_probe_present, [true, true, true, true] as Array[bool])
	assert_push_error_count(0)


func test_listeners_see_the_final_state_and_an_up_to_date_index() -> void:
	var registry: CattleIronRegistry = _save_registry()
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_index = CattleIronIndex.new(registry)
	_probe_query = CattleIronQuery.new(registry)
	assert_eq(_probe_query.require_all(PackedInt32Array([0]), _INCLUDE), OK)
	var object: RefCounted = RefCounted.new()
	assert_eq(_probe_index.register(object, tag_set), OK)
	_connect_probe(tag_set, ProbeMode.COUNT_INDEX)
	var data: Dictionary[StringName, int] = {&"a.b.c": 1, &"f": 1}
	assert_eq(tag_set.load_save_data(data), OK)
	assert_eq(_probe_counts, [1, 1] as Array[int], "the index matched during both signals")
	assert_eq(_probe_index.count(_probe_query), 1)
	assert_push_error_count(0)


func test_an_index_registered_after_the_load_starts_from_the_loaded_tags() -> void:
	var registry: CattleIronRegistry = _save_registry()
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(tag_query.require_all(PackedInt32Array([2]), _EXACT), OK)
	var data: Dictionary[StringName, int] = {&"a.b.c": 1}
	assert_eq(tag_set.load_save_data(data), OK)
	var object: RefCounted = RefCounted.new()
	assert_eq(index.register(object, tag_set), OK)
	assert_eq(index.count(tag_query), 1)


func test_a_failed_load_leaves_a_registered_index_and_the_listeners_untouched() -> void:
	var registry: CattleIronRegistry = _save_registry()
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_index = CattleIronIndex.new(registry)
	_probe_query = CattleIronQuery.new(registry)
	assert_eq(_probe_query.require_any(PackedInt32Array([0]), _INCLUDE), OK)
	var object: RefCounted = RefCounted.new()
	assert_eq(_probe_index.register(object, tag_set), OK)
	_connect_probe(tag_set, ProbeMode.RECORD)
	var bad_data: Dictionary[StringName, int] = {&"a": 1, &"unknown": 1}
	assert_eq(tag_set.load_save_data(bad_data), ERR_INVALID_DATA)
	assert_eq(_probe_index.count(_probe_query), 0)
	assert_eq(_probe_tags.size(), 0)
	var good_data: Dictionary[StringName, int] = {&"a": 1}
	assert_eq(tag_set.load_save_data(good_data), OK)
	assert_eq(_probe_index.count(_probe_query), 1)
	assert_push_error_count(1)


func test_changes_from_a_listener_return_busy_and_change_nothing() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_save_registry())
	_probe_data = {&"a": 1}
	_connect_probe(tag_set, ProbeMode.TRY_CHANGES)
	var data: Dictionary[StringName, int] = {&"f": 1}
	assert_eq(tag_set.load_save_data(data), OK)
	var expected: Array[int] = [ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY]
	assert_eq(_probe_codes, expected, "add, remove, clear, load_save_data, load_network_data")
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "the set is unchanged")
	assert_push_error_count(5)
