## Tests for the network data functions of CattleIronTagSet, written from the CattleIron tag
## system spec (sections Save and network integration, Change notification, Error reporting
## and Test plan). The save data functions are tested in test_cattle_iron_save_data.gd.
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
var _probe_bytes: PackedByteArray = PackedByteArray()
var _probe_tags: Array[int] = []
var _probe_present: Array[bool] = []
var _probe_codes: Array[int] = []
var _probe_counts: Array[int] = []


func before_each() -> void:
	_probe_mode = ProbeMode.RECORD
	_probe_set = null
	_probe_index = null
	_probe_query = null
	_probe_bytes = PackedByteArray()
	_probe_tags.clear()
	_probe_present.clear()
	_probe_codes.clear()
	_probe_counts.clear()


func _build_registry(paths: Array[StringName]) -> CattleIronRegistry:
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	library.paths = paths
	var libraries: Array[CattleIronTagLibrary] = [library]
	var config: CattleIronConfig = CattleIronConfig.new()
	config.libraries = libraries
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var load_error: Error = registry.load_config(config)
	if load_error != OK:
		fail_test("test setup: registry did not load, error " + error_string(load_error))
	return registry


func _tree_paths() -> Array[StringName]:
	return [&"a", &"a.b", &"a.b.c", &"a.b.d", &"a.e", &"f"]


func _large_tree_paths() -> Array[StringName]:
	var paths: Array[StringName] = []
	for top: int in 3:
		var top_path: String = "t%d" % top
		paths.append(StringName(top_path))
		for child: int in 3:
			var child_path: String = "%s.c%d" % [top_path, child]
			paths.append(StringName(child_path))
			for grandchild: int in 3:
				paths.append(StringName("%s.g%d" % [child_path, grandchild]))
	return paths


func _flat_paths(path_count: int) -> Array[StringName]:
	var paths: Array[StringName] = []
	for number: int in path_count:
		paths.append(StringName("t%d" % number))
	return paths


func _build_set(registry: CattleIronRegistry, tags: Array[int]) -> CattleIronTagSet:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	for tag: int in tags:
		var add_error: Error = tag_set.add(tag)
		if add_error != OK:
			fail_test("test setup: add(%d) failed with %s" % [tag, error_string(add_error)])
	return tag_set


func _pairs_to_bytes(pairs: Array[Vector2i]) -> PackedByteArray:
	var values: Array[int] = []
	for pair: Vector2i in pairs:
		values.append(pair.x & 255)
		values.append((pair.x >> 8) & 255)
		values.append(pair.y & 255)
		values.append((pair.y >> 8) & 255)
	return PackedByteArray(values)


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
			var empty_save_data: Dictionary[StringName, int] = {}
			_probe_codes.append(_probe_set.add(0))
			_probe_codes.append(_probe_set.remove(tag))
			_probe_codes.append(_probe_set.clear())
			_probe_codes.append(_probe_set.load_save_data(empty_save_data))
			_probe_codes.append(_probe_set.load_network_data(_probe_bytes))
		ProbeMode.COUNT_INDEX:
			_probe_counts.append(_probe_index.count(_probe_query))
		_:
			pass


func _thread_task(tag_set: CattleIronTagSet, bytes: PackedByteArray, box: Array[int]) -> void:
	box.append(tag_set.to_network_data().size())
	box.append(tag_set.load_network_data(bytes))


func _thread_calls(tag_set: CattleIronTagSet, bytes: PackedByteArray) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_thread_task.bind(tag_set, bytes, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func test_to_network_data_of_an_empty_set_is_empty() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	assert_eq(tag_set.to_network_data().size(), 0)
	assert_push_error_count(0)


func test_to_network_data_writes_number_and_count_little_endian_in_ascending_order() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	assert_eq(tag_set.add(5), OK)
	for _step: int in 299:
		assert_eq(tag_set.add(5), OK)
	assert_eq(tag_set.add(2), OK)
	var expected: PackedByteArray = PackedByteArray([2, 0, 1, 0, 5, 0, 44, 1])
	assert_eq(tag_set.to_network_data(), expected, "tag 2 count 1, tag 5 count 300")
	assert_push_error_count(0)


func test_to_network_data_writes_the_largest_count() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	for _step: int in 65535:
		assert_eq(tag_set.add(0), OK)
	var expected: PackedByteArray = PackedByteArray([0, 0, 255, 255])
	assert_eq(tag_set.to_network_data(), expected)


func test_to_network_data_writes_the_largest_tag_number() -> void:
	var registry: CattleIronRegistry = _build_registry(_flat_paths(65535))
	var last_tag: int = registry.get_tag_count() - 1
	assert_eq(last_tag, 65534)
	var tag_set: CattleIronTagSet = _build_set(registry, [last_tag])
	var expected: PackedByteArray = PackedByteArray([254, 255, 1, 0])
	assert_eq(tag_set.to_network_data(), expected)


func test_to_network_data_of_an_invalid_set_is_empty_and_reported() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(invalid_set.to_network_data().size(), 0)
	assert_push_error_count(2, "the constructor and the refused call")


func test_load_network_data_applies_the_counts() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var pairs: Array[Vector2i] = [Vector2i(0, 65535), Vector2i(2, 2), Vector2i(5, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(pairs)), OK)
	assert_eq(tag_set.get_count(0), 65535)
	assert_eq(tag_set.get_count(2), 2)
	assert_eq(tag_set.get_count(5), 1)
	assert_true(tag_set.has(1, _INCLUDE), "descendants are tracked: a.b holds a.b.c")
	assert_false(tag_set.has(1, _EXACT))
	assert_eq(tag_set.get_tags(), PackedInt32Array([0, 2, 5]))
	assert_push_error_count(0)


func test_network_data_round_trips() -> void:
	var registry: CattleIronRegistry = _build_registry(_tree_paths())
	var source: CattleIronTagSet = _build_set(registry, [0, 2, 2, 3, 5, 5, 5])
	var target: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(target.load_network_data(source.to_network_data()), OK)
	assert_eq(target.get_tags(), source.get_tags())
	for tag: int in 6:
		assert_eq(target.get_count(tag), source.get_count(tag), "count of tag %d" % tag)
	assert_eq(target.to_network_data(), source.to_network_data())
	assert_push_error_count(0)


func test_load_network_data_with_empty_data_is_ok_and_notifies_nothing() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.load_network_data(PackedByteArray()), OK)
	assert_true(tag_set.is_empty())
	assert_eq(_probe_tags.size(), 0)
	assert_push_error_count(0)


func test_a_length_that_is_not_a_multiple_of_four_is_invalid_data() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var valid_prefix: Array[Vector2i] = [Vector2i(2, 1)]
	var sizes: Array[int] = [1, 2, 3, 5, 6, 7, 9]
	for extra: int in sizes:
		var bytes: PackedByteArray = _pairs_to_bytes(valid_prefix)
		var padded: Array[int] = []
		for _item: int in extra:
			padded.append(1)
		bytes.append_array(PackedByteArray(padded))
		assert_eq(tag_set.load_network_data(bytes), ERR_INVALID_DATA, "length %d" % bytes.size())
		assert_true(tag_set.is_empty(), "nothing applied")
	assert_push_error_count(sizes.size(), "one report per refused call")


func test_a_tag_number_outside_the_registry_is_invalid_data() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var just_past: Array[Vector2i] = [Vector2i(6, 1)]
	var largest: Array[Vector2i] = [Vector2i(65535, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(just_past)), ERR_INVALID_DATA)
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(largest)), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty())
	assert_push_error_count(2)


func test_the_last_tag_number_is_accepted() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var last: Array[Vector2i] = [Vector2i(5, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(last)), OK)
	assert_eq(tag_set.get_count(5), 1)


func test_numbers_that_do_not_strictly_ascend_are_invalid_data() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var descending: Array[Vector2i] = [Vector2i(5, 1), Vector2i(2, 1)]
	var duplicated: Array[Vector2i] = [Vector2i(2, 1), Vector2i(2, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(descending)), ERR_INVALID_DATA, "down")
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(duplicated)), ERR_INVALID_DATA, "twice")
	assert_true(tag_set.is_empty())
	assert_push_error_count(2)


func test_a_count_of_zero_is_invalid_data_and_nothing_is_applied() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var only_zero: Array[Vector2i] = [Vector2i(2, 0)]
	var valid_then_zero: Array[Vector2i] = [Vector2i(2, 1), Vector2i(5, 0)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(only_zero)), ERR_INVALID_DATA)
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(valid_then_zero)), ERR_INVALID_DATA)
	assert_true(tag_set.is_empty(), "all or nothing")
	assert_push_error_count(2)


func test_several_failures_in_one_data_array_are_reported_once() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var pairs: Array[Vector2i] = [Vector2i(9, 1), Vector2i(8, 0), Vector2i(7, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(pairs)), ERR_INVALID_DATA)
	assert_push_error_count(1, "the first failure only")


func test_a_failed_load_notifies_nothing_and_leaves_an_index_untouched() -> void:
	var registry: CattleIronRegistry = _build_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_index = CattleIronIndex.new(registry)
	_probe_query = CattleIronQuery.new(registry)
	assert_eq(_probe_query.require_any(PackedInt32Array([0]), _INCLUDE), OK)
	var object: RefCounted = RefCounted.new()
	assert_eq(_probe_index.register(object, tag_set), OK)
	_connect_probe(tag_set, ProbeMode.RECORD)
	var bad: Array[Vector2i] = [Vector2i(2, 1), Vector2i(2, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(bad)), ERR_INVALID_DATA)
	assert_eq(_probe_index.count(_probe_query), 0)
	assert_eq(_probe_tags.size(), 0)
	var good: Array[Vector2i] = [Vector2i(2, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(good)), OK)
	assert_eq(_probe_index.count(_probe_query), 1)
	assert_push_error_count(1)


func test_a_set_that_is_not_empty_refuses_the_load_before_the_data_is_read() -> void:
	var tag_set: CattleIronTagSet = _build_set(_build_registry(_tree_paths()), [5])
	var good: Array[Vector2i] = [Vector2i(2, 1)]
	var garbage: PackedByteArray = PackedByteArray([1, 2, 3])
	assert_eq(tag_set.load_network_data(garbage), ERR_ALREADY_EXISTS, "invalid data")
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(good)), ERR_ALREADY_EXISTS, "valid data")
	assert_eq(tag_set.load_network_data(PackedByteArray()), ERR_ALREADY_EXISTS, "empty data")
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "the set is unchanged")
	assert_push_error_count(3)


func test_load_network_data_on_an_invalid_set_is_unconfigured() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(invalid_set.load_network_data(PackedByteArray()), ERR_UNCONFIGURED)
	assert_push_error_count(2, "the constructor and the refused call")


func test_calls_from_another_thread_are_unavailable() -> void:
	var tag_set: CattleIronTagSet = _build_set(_build_registry(_tree_paths()), [5])
	var good: Array[Vector2i] = [Vector2i(2, 1)]
	var results: Array[int] = _thread_calls(tag_set, _pairs_to_bytes(good))
	assert_eq(results, [0, ERR_UNAVAILABLE] as Array[int])
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "nothing changed")
	assert_push_error_count(2)


func test_the_thread_check_comes_before_the_validity_check() -> void:
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	var results: Array[int] = _thread_calls(invalid_set, PackedByteArray())
	assert_eq(results, [0, ERR_UNAVAILABLE] as Array[int])
	assert_push_error_count(3, "the constructor and two refused calls")


func test_changed_is_emitted_once_per_present_tag_in_ascending_order() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	_connect_probe(tag_set, ProbeMode.RECORD)
	var pairs: Array[Vector2i] = [Vector2i(0, 3), Vector2i(2, 1), Vector2i(4, 2), Vector2i(5, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(pairs)), OK)
	assert_eq(_probe_tags, [0, 2, 4, 5] as Array[int])
	assert_eq(_probe_present, [true, true, true, true] as Array[bool])
	assert_push_error_count(0)


func test_listeners_see_the_final_state_and_an_up_to_date_index() -> void:
	var registry: CattleIronRegistry = _build_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_index = CattleIronIndex.new(registry)
	_probe_query = CattleIronQuery.new(registry)
	assert_eq(_probe_query.require_all(PackedInt32Array([0]), _INCLUDE), OK)
	var object: RefCounted = RefCounted.new()
	assert_eq(_probe_index.register(object, tag_set), OK)
	_connect_probe(tag_set, ProbeMode.COUNT_INDEX)
	var pairs: Array[Vector2i] = [Vector2i(2, 1), Vector2i(5, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(pairs)), OK)
	assert_eq(_probe_counts, [1, 1] as Array[int], "the index matched during both signals")
	assert_eq(_probe_index.count(_probe_query), 1)
	assert_push_error_count(0)


func test_changes_from_a_listener_return_busy_and_change_nothing() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(_build_registry(_tree_paths()))
	var inner: Array[Vector2i] = [Vector2i(1, 1)]
	_probe_bytes = _pairs_to_bytes(inner)
	_connect_probe(tag_set, ProbeMode.TRY_CHANGES)
	var pairs: Array[Vector2i] = [Vector2i(5, 1)]
	assert_eq(tag_set.load_network_data(_pairs_to_bytes(pairs)), OK)
	var expected: Array[int] = [ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY, ERR_BUSY]
	assert_eq(_probe_codes, expected, "add, remove, clear, load_save_data, load_network_data")
	assert_eq(tag_set.get_tags(), PackedInt32Array([5]), "the set is unchanged")
	assert_push_error_count(5)


func test_random_data_never_crashes_and_only_ok_or_invalid_data_come_back() -> void:
	var registry: CattleIronRegistry = _build_registry(_large_tree_paths())
	var tag_count: int = registry.get_tag_count()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261218
	var expected_reports: int = 0
	var accepted: int = 0
	var rejected: int = 0
	var mismatch: String = ""
	for round_number: int in 400:
		var bytes: PackedByteArray = PackedByteArray()
		if round_number % 2 == 0:
			var raw: Array[int] = []
			for _byte: int in rng.randi_range(0, 40):
				raw.append(rng.randi_range(0, 255))
			bytes = PackedByteArray(raw)
		else:
			var pairs: Array[Vector2i] = []
			var number: int = rng.randi_range(0, 5)
			for _entry: int in rng.randi_range(0, 6):
				pairs.append(Vector2i(number, rng.randi_range(1, 65535)))
				number += rng.randi_range(1, 6)
			if pairs.size() > 0 and rng.randi_range(0, 3) == 0:
				var victim: int = rng.randi_range(0, pairs.size() - 1)
				match rng.randi_range(0, 2):
					0:
						pairs[victim] = Vector2i(pairs[victim].x, 0)
					1:
						pairs[victim] = Vector2i(tag_count + rng.randi_range(0, 5), 1)
					_:
						pairs[victim] = Vector2i(0, pairs[victim].y)
			bytes = _pairs_to_bytes(pairs)
		var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
		var load_error: Error = tag_set.load_network_data(bytes)
		if load_error == ERR_INVALID_DATA:
			rejected += 1
			expected_reports += 1
			if not tag_set.is_empty():
				mismatch = "round %d: a refused load changed the set" % round_number
		elif load_error == OK:
			accepted += 1
			if tag_set.to_network_data() != bytes:
				mismatch = "round %d: an accepted load does not encode back" % round_number
		else:
			mismatch = "round %d: unexpected code %s" % [round_number, error_string(load_error)]
		if mismatch != "":
			break
	assert_eq(mismatch, "")
	assert_gt(accepted, 0, "some random data was accepted")
	assert_gt(rejected, 0, "some random data was refused")
	assert_push_error_count(expected_reports, "one report per refused load")
