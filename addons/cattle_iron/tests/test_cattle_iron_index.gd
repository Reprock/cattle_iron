## Tests for CattleIronIndex, written from the CattleIron tag system spec (sections Index and
## queries, Change notification, Error reporting and Test plan). The internal functions of the
## index and the tag set's attach and detach functions are tested in
## test_cattle_iron_index_internal.gd.
extends GutTest

enum ProbeMode {
	RECORD_COUNT,
	UNREGISTER_SELF,
	REGISTER_IN_OTHER_INDEX,
	REGISTER_OTHER_SET,
	CHANGE_OTHER_SET,
}

const _EXACT: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
const _INCLUDE: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS

var _probe_mode: ProbeMode = ProbeMode.RECORD_COUNT
var _probe_set: CattleIronTagSet = null
var _probe_other_set: CattleIronTagSet = null
var _probe_index: CattleIronIndex = null
var _probe_other_index: CattleIronIndex = null
var _probe_query: CattleIronQuery = null
var _probe_object: RefCounted = null
var _probe_codes: Array[int] = []
var _probe_counts: Array[int] = []


func before_each() -> void:
	_probe_mode = ProbeMode.RECORD_COUNT
	_probe_set = null
	_probe_other_set = null
	_probe_index = null
	_probe_other_index = null
	_probe_query = null
	_probe_object = null
	_probe_codes.clear()
	_probe_counts.clear()


func _build_loaded_registry(paths: Array[StringName]) -> CattleIronRegistry:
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


func _make_pool(pool_size: int) -> Array[RefCounted]:
	var pool: Array[RefCounted] = []
	for _slot: int in pool_size:
		pool.append(RefCounted.new())
	return pool


func _build_set(registry: CattleIronRegistry, tags: Array[int]) -> CattleIronTagSet:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	for tag: int in tags:
		var add_error: Error = tag_set.add(tag)
		if add_error != OK:
			fail_test("test setup: add(%d) failed with %s" % [tag, error_string(add_error)])
	return tag_set


func _add_condition(
		query: CattleIronQuery,
		condition: CattleIronQuery.Condition,
		tags: PackedInt32Array,
		match_mode: CattleIronTagSet.Match,
) -> Error:
	match condition:
		CattleIronQuery.Condition.REQUIRE_ALL:
			return query.require_all(tags, match_mode)
		CattleIronQuery.Condition.REQUIRE_ANY:
			return query.require_any(tags, match_mode)
		CattleIronQuery.Condition.EXCLUDE:
			return query.exclude(tags, match_mode)
		_:
			fail_test("test setup: unknown condition type")
			return ERR_BUG


func _single_query(
		registry: CattleIronRegistry,
		condition: CattleIronQuery.Condition,
		tags: Array[int],
		match_mode: CattleIronTagSet.Match,
) -> CattleIronQuery:
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var add_error: Error = _add_condition(query, condition, PackedInt32Array(tags), match_mode)
	if add_error != OK:
		fail_test("test setup: condition refused with " + error_string(add_error))
	return query


func _register(
		index: CattleIronIndex,
		pool: Array[RefCounted],
		slot: int,
		tag_set: CattleIronTagSet,
) -> void:
	var register_error: Error = index.register(pool[slot], tag_set)
	if register_error != OK:
		fail_test("test setup: register failed with " + error_string(register_error))


func _indices_of(results: Array[Object], pool: Array[RefCounted]) -> Array[int]:
	var indices: Array[int] = []
	for found: Object in results:
		indices.append(pool.find(found))
	return indices


func _run_query(
		index: CattleIronIndex,
		tag_query: CattleIronQuery,
		pool: Array[RefCounted],
) -> Array[int]:
	var results: Array[Object] = []
	var query_error: Error = index.query(tag_query, results)
	if query_error != OK:
		fail_test("test setup: query failed with " + error_string(query_error))
	return _indices_of(results, pool)


func _all_of(index: CattleIronIndex, pool: Array[RefCounted]) -> Array[int]:
	var results: Array[Object] = []
	var all_error: Error = index.get_all(results)
	if all_error != OK:
		fail_test("test setup: get_all failed with " + error_string(all_error))
	return _indices_of(results, pool)


func _connect_probe(tag_set: CattleIronTagSet, mode: ProbeMode) -> void:
	_probe_set = tag_set
	_probe_mode = mode
	var connect_code: int = tag_set.changed.connect(_on_probe_set_changed)
	if connect_code != OK:
		fail_test("test setup: could not connect the changed signal")


func _on_probe_set_changed(_tag: int, _present: bool) -> void:
	match _probe_mode:
		ProbeMode.RECORD_COUNT:
			_probe_counts.append(_probe_index.count(_probe_query))
		ProbeMode.UNREGISTER_SELF:
			_probe_codes.append(_probe_index.unregister(_probe_set))
		ProbeMode.REGISTER_IN_OTHER_INDEX:
			_probe_codes.append(_probe_other_index.register(_probe_object, _probe_set))
			_probe_counts.append(_probe_other_index.count(_probe_query))
		ProbeMode.REGISTER_OTHER_SET:
			_probe_codes.append(_probe_index.register(_probe_object, _probe_other_set))
		ProbeMode.CHANGE_OTHER_SET:
			_probe_codes.append(_probe_other_set.add(2))
		_:
			pass


func _calls_task(
		index: CattleIronIndex,
		tag_set: CattleIronTagSet,
		tag_query: CattleIronQuery,
		object: RefCounted,
		box: Array[int],
) -> void:
	var results: Array[Object] = [object]
	box.append(index.register(object, tag_set))
	box.append(index.unregister(tag_set))
	box.append(1 if index.is_registered(tag_set) else 0)
	box.append(index.query(tag_query, results))
	box.append(results.size())
	box.append(index.count(tag_query))
	results.append(object)
	box.append(index.get_all(results))
	box.append(results.size())
	box.append(index.get_entry_count())
	box.append(1 if index.get_registry() == null else 0)
	box.append(1 if index._has_entry(tag_set) else 0)
	box.append(index._apply_tag_change(tag_set, 2, true))
	box.append(1 if index.is_valid() else 0)


func _calls_on_thread(
		index: CattleIronIndex,
		tag_set: CattleIronTagSet,
		tag_query: CattleIronQuery,
		object: RefCounted,
) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(
			_calls_task.bind(index, tag_set, tag_query, object, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func _create_task(registry: CattleIronRegistry, box: Array[int]) -> void:
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	box.append(1 if index.is_valid() else 0)


func _create_on_thread(registry: CattleIronRegistry) -> bool:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_create_task.bind(registry, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return false
	var _thread_return: Variant = thread.wait_to_finish()
	if box.size() != 1:
		fail_test("test setup: thread did not report a result")
		return false
	return box[0] == 1


func test_new_index_with_a_loaded_registry_is_valid_and_empty() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var results: Array[Object] = []
	assert_true(index.is_valid())
	assert_eq(index.get_entry_count(), 0)
	assert_eq(index.get_all(results), OK)
	assert_eq(results.size(), 0)
	assert_push_error_count(0)


func test_get_registry_returns_the_registry_the_index_was_created_with() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_same(index.get_registry(), registry)


func test_new_index_with_null_registry_is_invalid_and_reports_once() -> void:
	var index: CattleIronIndex = CattleIronIndex.new(null)
	assert_false(index.is_valid())
	assert_push_error_count(1)


func test_new_index_with_unloaded_registry_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_false(index.is_valid())
	assert_push_error_count(1, "only the index reports, the registry is checked silently")


func test_index_created_on_another_thread_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	assert_false(_create_on_thread(registry))
	assert_push_error_count(1)


func test_thread_is_checked_before_the_registry_on_creation() -> void:
	assert_false(_create_on_thread(null))
	assert_push_error_count(1, "the first failing check is the only one reported")


func test_invalid_index_refuses_every_function_and_reports_each() -> void:
	var index: CattleIronIndex = CattleIronIndex.new(null)
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var pool: Array[RefCounted] = _make_pool(1)
	var results: Array[Object] = [pool[0]]
	assert_false(index.is_valid(), "is_valid is silent")
	assert_eq(index.register(pool[0], tag_set), ERR_UNCONFIGURED, "register")
	assert_eq(index.unregister(tag_set), ERR_UNCONFIGURED, "unregister")
	assert_false(index.is_registered(tag_set), "is_registered")
	assert_eq(index.query(tag_query, results), ERR_UNCONFIGURED, "query")
	assert_eq(results.size(), 0, "query clears the results when refused")
	assert_eq(index.count(tag_query), 0, "count")
	results.append(pool[0])
	assert_eq(index.get_all(results), ERR_UNCONFIGURED, "get_all")
	assert_eq(results.size(), 0, "get_all clears the results when refused")
	assert_eq(index.get_entry_count(), 0, "get_entry_count")
	assert_null(index.get_registry(), "get_registry")
	assert_false(index._has_entry(tag_set), "_has_entry")
	assert_eq(index._apply_tag_change(tag_set, 2, true), ERR_UNCONFIGURED, "_apply_tag_change")
	assert_push_error_count(11, "the constructor and each of the 10 refused calls report once")


func test_register_adds_a_live_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_false(index.is_registered(tag_set), "silent about a tag set that is not registered")
	assert_eq(index.register(pool[0], tag_set), OK)
	assert_true(index.is_registered(tag_set))
	assert_eq(index.get_entry_count(), 1)
	var expected: Array[int] = [0]
	assert_eq(_all_of(index, pool), expected)
	assert_push_error_count(0)


func test_register_takes_the_tags_the_set_already_holds() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	_register(index, pool, 0, _build_set(registry, [2, 5]))
	_register(index, pool, 1, _build_set(registry, [4]))
	var exact_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2, 5], _EXACT)
	var include_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [0], _INCLUDE)
	var first_only: Array[int] = [0]
	assert_eq(_run_query(index, exact_query, pool), first_only)
	assert_eq(_run_query(index, include_query, pool), [0, 1] as Array[int])


func test_register_refuses_a_null_object() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(index.register(null, tag_set), ERR_INVALID_PARAMETER)
	assert_false(index.is_registered(tag_set))
	assert_push_error_count(1)


func test_register_refuses_a_null_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	assert_eq(index.register(pool[0], null), ERR_INVALID_PARAMETER)
	assert_eq(index.get_entry_count(), 0)
	assert_push_error_count(1)


func test_register_refuses_an_invalid_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(index.register(pool[0], invalid_set), ERR_INVALID_PARAMETER)
	assert_push_error_count(2, "the invalid set's constructor and the refused call")


func test_register_refuses_a_tag_set_from_another_registry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var other_registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var foreign_set: CattleIronTagSet = CattleIronTagSet.new(other_registry)
	assert_eq(index.register(pool[0], foreign_set), ERR_INVALID_PARAMETER)
	assert_eq(index.get_entry_count(), 0)
	assert_push_error_count(1)


func test_register_reports_once_when_both_parameters_are_null() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_eq(index.register(null, null), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_register_of_a_tag_set_with_a_live_entry_is_already_exists() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_register(index, pool, 0, tag_set)
	assert_eq(index.register(pool[1], tag_set), ERR_ALREADY_EXISTS)
	assert_eq(index.get_entry_count(), 1)
	var expected: Array[int] = [0]
	assert_eq(_all_of(index, pool), expected, "the first entry is unchanged")
	assert_push_error_count(1)


func test_register_checks_parameters_before_state() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_register(index, pool, 0, tag_set)
	assert_eq(index.register(null, tag_set), ERR_INVALID_PARAMETER, "not already-exists")
	assert_push_error_count(1)


func test_the_same_tag_set_can_be_registered_in_several_indexes() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var first_index: CattleIronIndex = CattleIronIndex.new(registry)
	var second_index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_register(first_index, pool, 0, tag_set)
	_register(second_index, pool, 0, tag_set)
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(tag_set.add(2), OK)
	var expected: Array[int] = [0]
	assert_eq(_run_query(first_index, tag_query, pool), expected)
	assert_eq(_run_query(second_index, tag_query, pool), expected)
	assert_eq(tag_set.remove(2), OK)
	assert_eq(first_index.count(tag_query), 0)
	assert_eq(second_index.count(tag_query), 0)
	assert_push_error_count(0)


func test_the_same_object_with_two_tag_sets_appears_once_per_matching_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	_register(index, pool, 0, _build_set(registry, [2]))
	_register(index, pool, 0, _build_set(registry, [2, 5]))
	_register(index, pool, 1, _build_set(registry, [5]))
	var both_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var one_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [5], _EXACT)
	assert_eq(_run_query(index, both_query, pool), [0, 0] as Array[int], "two entries match")
	assert_eq(_run_query(index, one_query, pool), [0, 1] as Array[int], "one entry each")
	assert_eq(index.count(both_query), 2)
	assert_eq(_all_of(index, pool), [0, 0, 1] as Array[int], "get_all lists every entry")
	assert_eq(index.get_entry_count(), 3)


func test_the_index_does_not_keep_a_registered_object_alive() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	assert_eq(index.register(object, tag_set), OK)
	var object_ref: WeakRef = weakref(object)
	object = null
	assert_false(object_ref.get_ref() is Object, "the object was freed")
	assert_push_error_count(0)


func test_the_tag_set_does_not_keep_its_index_alive() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	_register(index, pool, 0, tag_set)
	var index_ref: WeakRef = weakref(index)
	index = null
	assert_false(
			index_ref.get_ref() is Object,
			"the index was freed although a tag set refers to it",
	)
	assert_eq(tag_set.add(2), OK, "a change drops the weak reference without reporting")
	assert_eq(tag_set.add(3), OK)
	assert_push_error_count(0)


func test_unregister_removes_the_entry_and_stops_the_updates() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_register(index, pool, 0, tag_set)
	assert_eq(index.unregister(tag_set), OK)
	assert_false(index.is_registered(tag_set))
	assert_eq(index.get_entry_count(), 0)
	assert_eq(tag_set.add(2), OK, "the tag set no longer notifies the index")
	assert_eq(tag_set.remove(2), OK)
	assert_push_error_count(0)


func test_unregister_of_a_tag_set_without_an_entry_is_does_not_exist() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var other_registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var foreign_set: CattleIronTagSet = CattleIronTagSet.new(other_registry)
	assert_eq(index.unregister(tag_set), ERR_DOES_NOT_EXIST, "never registered")
	assert_eq(index.unregister(foreign_set), ERR_DOES_NOT_EXIST, "from another registry")
	_register(index, pool, 0, tag_set)
	assert_eq(index.unregister(tag_set), OK)
	assert_eq(index.unregister(tag_set), ERR_DOES_NOT_EXIST, "already unregistered")
	assert_push_error_count(3)


func test_unregister_and_is_registered_with_a_null_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_eq(index.unregister(null), ERR_INVALID_PARAMETER)
	assert_false(index.is_registered(null))
	assert_push_error_count(2)


func test_a_tag_set_can_be_registered_again_after_unregister() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(3)
	var first_set: CattleIronTagSet = _build_set(registry, [2])
	var second_set: CattleIronTagSet = _build_set(registry, [2])
	var third_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, first_set)
	_register(index, pool, 1, second_set)
	_register(index, pool, 2, third_set)
	assert_eq(index.unregister(second_set), OK)
	_register(index, pool, 1, second_set)
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var expected: Array[int] = [0, 2, 1]
	assert_eq(_run_query(index, tag_query, pool), expected, "new registration number")


func test_results_come_in_registration_order() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(4)
	var sets: Array[CattleIronTagSet] = []
	for _slot: int in 4:
		sets.append(CattleIronTagSet.new(registry))
	_register(index, pool, 2, sets[0])
	_register(index, pool, 0, sets[1])
	_register(index, pool, 3, sets[2])
	_register(index, pool, 1, sets[3])
	for tag_set: CattleIronTagSet in sets:
		assert_eq(tag_set.add(4), OK)
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [4], _EXACT)
	var expected: Array[int] = [2, 0, 3, 1]
	assert_eq(_run_query(index, tag_query, pool), expected, "query")
	assert_eq(_all_of(index, pool), expected, "get_all")


func test_query_conditions_select_the_right_entries() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(5)
	_register(index, pool, 0, _build_set(registry, [2, 5]))
	_register(index, pool, 1, _build_set(registry, [3]))
	_register(index, pool, 2, _build_set(registry, [4, 5]))
	_register(index, pool, 3, _build_set(registry, []))
	_register(index, pool, 4, _build_set(registry, [1, 5]))
	var all_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ALL
	var any_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ANY
	var none_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.EXCLUDE
	var cases: Array[CattleIronQuery] = [
		_single_query(registry, all_kind, [5], _EXACT),
		_single_query(registry, all_kind, [0], _INCLUDE),
		_single_query(registry, any_kind, [2, 3], _EXACT),
		_single_query(registry, any_kind, [1, 4], _INCLUDE),
		_single_query(registry, none_kind, [5], _EXACT),
		_single_query(registry, none_kind, [0], _INCLUDE),
	]
	var expected: Array[Array] = [[0, 2, 4], [0, 1, 2, 4], [0, 1], [0, 1, 2, 4], [1, 3], [3]]
	for position: int in cases.size():
		var found: Array[int] = _run_query(index, cases[position], pool)
		assert_eq(found.size(), expected[position].size(), "size of case %d" % position)
		assert_eq(str(found), str(expected[position]), "case %d" % position)
		assert_eq(index.count(cases[position]), expected[position].size(), "count %d" % position)
	assert_push_error_count(0)


func test_a_query_combines_all_its_conditions() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(4)
	_register(index, pool, 0, _build_set(registry, [2, 5]))
	_register(index, pool, 1, _build_set(registry, [3, 5]))
	_register(index, pool, 2, _build_set(registry, [2, 4, 5]))
	_register(index, pool, 3, _build_set(registry, [2]))
	var tag_query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(tag_query.require_all(PackedInt32Array([0]), _INCLUDE), OK)
	assert_eq(tag_query.require_any(PackedInt32Array([5]), _EXACT), OK)
	assert_eq(tag_query.exclude(PackedInt32Array([4]), _EXACT), OK)
	var expected: Array[int] = [0, 1]
	assert_eq(_run_query(index, tag_query, pool), expected)
	assert_eq(index.count(tag_query), 2)


func test_require_any_lists_an_entry_once_even_when_it_has_several_listed_tags() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	_register(index, pool, 0, _build_set(registry, [2, 3]))
	_register(index, pool, 1, _build_set(registry, [3]))
	var exact_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ANY, [2, 3, 3], _EXACT)
	var include_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ANY, [0, 1, 2], _INCLUDE)
	assert_eq(_run_query(index, exact_query, pool), [0, 1] as Array[int], "exact")
	assert_eq(_run_query(index, include_query, pool), [0, 1] as Array[int], "include")
	assert_eq(index.count(exact_query), 2)
	assert_eq(index.count(include_query), 2)


func test_query_follows_changes_to_the_tag_sets() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_register(index, pool, 0, tag_set)
	var exact_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var include_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [0], _INCLUDE)
	assert_eq(index.count(exact_query) + index.count(include_query), 0)
	assert_eq(tag_set.add(2), OK)
	assert_eq(index.count(exact_query), 1)
	assert_eq(index.count(include_query), 1)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.remove(2), OK)
	assert_eq(index.count(exact_query), 1, "still present")
	assert_eq(tag_set.remove(2), OK)
	assert_eq(index.count(exact_query) + index.count(include_query), 0)
	assert_eq(tag_set.add(3), OK)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.clear(), OK)
	assert_eq(index.count(exact_query) + index.count(include_query), 0)
	assert_push_error_count(0)


func test_query_clears_the_results_in_every_outcome() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	_register(index, pool, 0, _build_set(registry, [2]))
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [3], _EXACT)
	var results: Array[Object] = [pool[0]]
	assert_eq(index.query(tag_query, results), OK)
	assert_eq(results.size(), 0, "nothing matched")
	results.append(pool[0])
	assert_eq(index.query(null, results), ERR_INVALID_PARAMETER)
	assert_eq(results.size(), 0, "refused")
	results.append(pool[0])
	assert_eq(index.get_all(results), OK)
	assert_eq(results.size(), 1, "get_all fills the array again")
	assert_push_error_count(1)


func test_query_refuses_a_null_invalid_empty_or_foreign_query() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var other_registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	_register(index, pool, 0, _build_set(registry, [2]))
	var results: Array[Object] = []
	var invalid_query: CattleIronQuery = CattleIronQuery.new(null)
	var empty_query: CattleIronQuery = CattleIronQuery.new(registry)
	var foreign_query: CattleIronQuery = _single_query(
			other_registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(index.query(null, results), ERR_INVALID_PARAMETER, "null")
	assert_eq(index.query(invalid_query, results), ERR_INVALID_PARAMETER, "invalid")
	assert_eq(index.query(empty_query, results), ERR_INVALID_PARAMETER, "empty")
	assert_eq(index.query(foreign_query, results), ERR_INVALID_PARAMETER, "another registry")
	assert_eq(index.count(null), 0, "count null")
	assert_eq(index.count(invalid_query), 0, "count invalid")
	assert_eq(index.count(empty_query), 0, "count empty")
	assert_eq(index.count(foreign_query), 0, "count another registry")
	assert_push_error_count(9, "the invalid query's constructor and 8 refused calls")


func test_get_all_clears_the_results_first() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	var results: Array[Object] = [pool[1], pool[1], pool[1]]
	assert_eq(index.get_all(results), OK)
	assert_eq(results.size(), 0)


func test_a_freed_object_makes_its_entry_dead() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	var dead_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, dead_set)
	_register(index, pool, 1, _build_set(registry, [2]))
	pool[0] = null
	assert_false(index.is_registered(dead_set), "a dead entry is not registered")
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(_run_query(index, tag_query, pool), [1] as Array[int])
	assert_eq(index.count(tag_query), 1)
	assert_eq(_all_of(index, pool), [1] as Array[int])
	assert_eq(index.get_entry_count(), 1)
	assert_push_error_count(0)


func test_register_replaces_a_dead_entry_of_the_same_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(3)
	var reused_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, reused_set)
	_register(index, pool, 1, _build_set(registry, [2]))
	pool[0] = null
	pool[0] = RefCounted.new()
	_register(index, pool, 0, reused_set)
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(_run_query(index, tag_query, pool), [1, 0] as Array[int], "new registration number")
	assert_true(index.is_registered(reused_set))
	assert_eq(index.get_entry_count(), 2)
	assert_push_error_count(0)


func test_unregister_of_a_dead_entry_is_ok() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, tag_set)
	pool[0] = null
	assert_eq(index.unregister(tag_set), OK)
	assert_eq(index.unregister(tag_set), ERR_DOES_NOT_EXIST)
	assert_push_error_count(1)


func test_query_and_count_remove_only_the_dead_entries_they_meet() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(4)
	var met_set: CattleIronTagSet = _build_set(registry, [2])
	var unmet_set: CattleIronTagSet = _build_set(registry, [5])
	var counted_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, met_set)
	_register(index, pool, 1, unmet_set)
	_register(index, pool, 2, counted_set)
	_register(index, pool, 3, _build_set(registry, [2]))
	pool[0] = null
	pool[1] = null
	pool[2] = null
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(index.count(tag_query), 1, "count meets and removes the dead candidates")
	assert_false(index._has_entry(met_set), "met by count")
	assert_false(index._has_entry(counted_set), "met by count")
	assert_true(index._has_entry(unmet_set), "not a candidate, so it stays")
	assert_eq(_run_query(index, tag_query, pool), [3] as Array[int])
	assert_true(index._has_entry(unmet_set), "query does not meet it either")


func test_query_removes_the_dead_entries_among_its_candidates() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(3)
	var met_set: CattleIronTagSet = _build_set(registry, [2])
	var unmet_set: CattleIronTagSet = _build_set(registry, [5])
	_register(index, pool, 0, met_set)
	_register(index, pool, 1, unmet_set)
	_register(index, pool, 2, _build_set(registry, [2]))
	pool[0] = null
	pool[1] = null
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_eq(_run_query(index, tag_query, pool), [2] as Array[int])
	assert_false(index._has_entry(met_set), "a dead candidate is removed")
	assert_true(index._has_entry(unmet_set), "a dead entry that is not a candidate stays")


func test_an_exclude_only_query_meets_every_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(2)
	var dead_set: CattleIronTagSet = _build_set(registry, [5])
	_register(index, pool, 0, dead_set)
	_register(index, pool, 1, _build_set(registry, [2]))
	pool[0] = null
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.EXCLUDE, [3], _EXACT)
	assert_eq(_run_query(index, tag_query, pool), [1] as Array[int])
	assert_false(index._has_entry(dead_set), "it started from every entry")


func test_get_all_and_get_entry_count_remove_every_dead_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(4)
	var sets: Array[CattleIronTagSet] = []
	for slot: int in 4:
		sets.append(_build_set(registry, [slot]))
		_register(index, pool, slot, sets[slot])
	pool[0] = null
	pool[2] = null
	assert_eq(_all_of(index, pool), [1, 3] as Array[int])
	assert_false(index._has_entry(sets[0]))
	assert_false(index._has_entry(sets[2]))
	pool[1] = null
	assert_eq(index.get_entry_count(), 1)
	assert_false(index._has_entry(sets[1]))
	assert_true(index._has_entry(sets[3]))


func test_a_listener_connected_before_register_sees_an_up_to_date_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	_probe_index = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_query = _single_query(registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	_connect_probe(tag_set, ProbeMode.RECORD_COUNT)
	_register(_probe_index, pool, 0, tag_set)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.remove(2), OK)
	assert_eq(_probe_counts, [1, 0] as Array[int], "after add, then after remove")


func test_a_listener_of_clear_sees_the_index_with_every_change_applied() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	_probe_index = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 3])
	_probe_query = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ANY, [2, 3], _EXACT)
	_register(_probe_index, pool, 0, tag_set)
	_connect_probe(tag_set, ProbeMode.RECORD_COUNT)
	assert_eq(tag_set.clear(), OK)
	assert_eq(_probe_counts, [0, 0] as Array[int], "both tags are gone from the first signal on")


func test_a_listener_can_unregister_its_own_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	_probe_index = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 3])
	_register(_probe_index, pool, 0, tag_set)
	_connect_probe(tag_set, ProbeMode.UNREGISTER_SELF)
	assert_eq(tag_set.clear(), OK)
	assert_eq(_probe_codes, [OK, ERR_DOES_NOT_EXIST] as Array[int], "second signal: already gone")
	assert_false(_probe_index.is_registered(tag_set))
	assert_push_error_count(1)


func test_a_listener_can_register_the_set_in_another_index_and_it_sees_the_final_state() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	_probe_other_index = CattleIronIndex.new(registry)
	_probe_object = RefCounted.new()
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_probe_query = _single_query(registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	_connect_probe(tag_set, ProbeMode.REGISTER_IN_OTHER_INDEX)
	assert_eq(tag_set.add(2), OK)
	assert_eq(_probe_codes, [OK] as Array[int])
	assert_eq(_probe_counts, [1] as Array[int], "the new index starts from the final state")
	assert_eq(_probe_other_index.count(_probe_query), 1)
	assert_push_error_count(0)


func test_a_listener_can_register_and_change_other_tag_sets() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	_probe_index = CattleIronIndex.new(registry)
	_probe_object = RefCounted.new()
	_probe_other_set = CattleIronTagSet.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.REGISTER_OTHER_SET)
	assert_eq(tag_set.add(2), OK)
	assert_eq(_probe_codes, [OK] as Array[int])
	assert_true(_probe_index.is_registered(_probe_other_set))
	_probe_codes.clear()
	_probe_mode = ProbeMode.CHANGE_OTHER_SET
	assert_eq(tag_set.add(3), OK)
	assert_eq(_probe_codes, [OK] as Array[int], "a change to another set is not busy")
	assert_eq(_probe_other_set.get_count(2), 1)
	assert_push_error_count(0)


func test_calls_from_another_thread_are_refused_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	_register(index, pool, 0, tag_set)
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var results: Array[int] = _calls_on_thread(index, tag_set, tag_query, pool[0])
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		0,
		ERR_UNAVAILABLE,
		0,
		0,
		ERR_UNAVAILABLE,
		0,
		0,
		1,
		0,
		ERR_UNAVAILABLE,
		1,
	]
	assert_eq(results, expected, "register, unregister, is_registered, query, count, get_all ...")
	assert_push_error_count(10, "every function but is_valid reports once")
	assert_eq(index.get_entry_count(), 1, "nothing changed")
	assert_true(index.is_registered(tag_set))


func test_calls_from_another_thread_to_an_invalid_index_return_unavailable() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(null)
	var pool: Array[RefCounted] = _make_pool(1)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var tag_query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var results: Array[int] = _calls_on_thread(index, tag_set, tag_query, pool[0])
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		0,
		ERR_UNAVAILABLE,
		0,
		0,
		ERR_UNAVAILABLE,
		0,
		0,
		1,
		0,
		ERR_UNAVAILABLE,
		0,
	]
	assert_eq(results, expected, "the thread check comes before the validity check")
	assert_push_error_count(11, "the constructor and 10 refused calls; is_valid is silent")


func test_queries_and_tag_changes_create_no_objects() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_large_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var pool: Array[RefCounted] = _make_pool(30)
	var sets: Array[CattleIronTagSet] = []
	for slot: int in 30:
		var tags: Array[int] = [slot % 39, (slot * 7) % 39, (slot * 11) % 39]
		var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
		for tag: int in tags:
			assert_eq(tag_set.add(tag), OK)
		sets.append(tag_set)
		_register(index, pool, slot, tag_set)
	var tag_query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(tag_query.require_any(PackedInt32Array([0, 1, 2, 3, 4]), _INCLUDE), OK)
	assert_eq(tag_query.exclude(PackedInt32Array([8]), _EXACT), OK)
	var results: Array[Object] = []
	assert_eq(index.query(tag_query, results), OK)
	assert_eq(index.get_all(results), OK)
	var sink: int = 0
	var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for repetition: int in 300:
		if index.query(tag_query, results) == OK:
			sink += results.size()
		sink += index.count(tag_query)
		if index.get_all(results) == OK:
			sink += results.size()
		sink += index.get_entry_count()
		var tag_set: CattleIronTagSet = sets[repetition % 30]
		if tag_set.add(38) == OK and tag_set.remove(38) == OK:
			sink += 1
	var after: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	assert_eq(after, before, "the engine's object count did not change")
	assert_gt(sink, 0, "the calls ran")
	assert_push_error_count(0)


func test_random_operations_match_a_brute_force_reference() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_large_tree_paths())
	var tag_count: int = registry.get_tag_count()
	assert_eq(tag_count, 39)
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261217
	var modes: Array[CattleIronTagSet.Match] = [_EXACT, _INCLUDE]
	var kinds: Array[CattleIronQuery.Condition] = [
		CattleIronQuery.Condition.REQUIRE_ALL,
		CattleIronQuery.Condition.REQUIRE_ANY,
		CattleIronQuery.Condition.EXCLUDE,
	]
	var pool: Array[RefCounted] = _make_pool(8)
	var sets: Array[CattleIronTagSet] = []
	for _slot: int in 6:
		sets.append(CattleIronTagSet.new(registry))
	var queries: Array[CattleIronQuery] = []
	for _query_number: int in 5:
		var random_query: CattleIronQuery = CattleIronQuery.new(registry)
		for _condition: int in rng.randi_range(1, 2):
			var list: Array[int] = []
			for _item: int in rng.randi_range(1, 3):
				list.append(rng.randi_range(0, tag_count - 1))
			var kind: CattleIronQuery.Condition = kinds[rng.randi_range(0, 2)]
			var mode: CattleIronTagSet.Match = modes[rng.randi_range(0, 1)]
			assert_eq(_add_condition(random_query, kind, PackedInt32Array(list), mode), OK)
		queries.append(random_query)
	var entry_sets: Array[int] = []
	var entry_refs: Array[WeakRef] = []
	var expected_reports: int = 0
	var mismatch: String = ""
	for step: int in 500:
		var roll: int = rng.randi_range(0, 99)
		var set_number: int = rng.randi_range(0, sets.size() - 1)
		var slot: int = rng.randi_range(0, pool.size() - 1)
		var entry_position: int = entry_sets.find(set_number)
		var entry_alive: bool = entry_position >= 0 and _is_ref_alive(entry_refs[entry_position])
		if roll < 25:
			if sets[set_number].add(rng.randi_range(0, tag_count - 1)) != OK:
				mismatch = "step %d: add failed" % step
		elif roll < 38:
			var present: PackedInt32Array = sets[set_number].get_tags()
			if not present.is_empty():
				var tag: int = present[rng.randi_range(0, present.size() - 1)]
				if sets[set_number].remove(tag) != OK:
					mismatch = "step %d: remove failed" % step
		elif roll < 42:
			if sets[set_number].clear() != OK:
				mismatch = "step %d: clear failed" % step
		elif roll < 62:
			if pool[slot] != null:
				var register_error: Error = index.register(pool[slot], sets[set_number])
				if entry_alive:
					expected_reports += 1
					if register_error != ERR_ALREADY_EXISTS:
						mismatch = "step %d: register over a live entry" % step
				elif register_error != OK:
					mismatch = "step %d: register failed" % step
				else:
					if entry_position >= 0:
						entry_sets.remove_at(entry_position)
						entry_refs.remove_at(entry_position)
					entry_sets.append(set_number)
					entry_refs.append(weakref(pool[slot]))
		elif roll < 72:
			if entry_alive:
				if index.unregister(sets[set_number]) != OK:
					mismatch = "step %d: unregister failed" % step
				entry_sets.remove_at(entry_position)
				entry_refs.remove_at(entry_position)
			elif entry_position < 0:
				expected_reports += 1
				if index.unregister(sets[set_number]) != ERR_DOES_NOT_EXIST:
					mismatch = "step %d: unregister without an entry" % step
		elif roll < 80:
			if pool[slot] != null:
				var freed_ref: WeakRef = weakref(pool[slot])
				pool[slot] = null
				if _is_ref_alive(freed_ref):
					mismatch = "step %d: slot %d was set to null but its object is alive" % [
						step, slot]
		elif roll < 88:
			if pool[slot] == null:
				pool[slot] = RefCounted.new()
		if mismatch == "":
			mismatch = _compare_with_reference(
					index, queries, sets, pool, entry_sets, entry_refs, step)
		if mismatch != "":
			break
	assert_eq(mismatch, "", "the index matched the reference after every step")
	assert_push_error_count(expected_reports, "one report per refused register or unregister")


func _is_ref_alive(reference: WeakRef) -> bool:
	return reference.get_ref() is Object


func _compare_with_reference(
		index: CattleIronIndex,
		queries: Array[CattleIronQuery],
		sets: Array[CattleIronTagSet],
		pool: Array[RefCounted],
		entry_sets: Array[int],
		entry_refs: Array[WeakRef],
		step: int,
) -> String:
	var live_indices: Array[int] = []
	var live_positions: Array[int] = []
	for position: int in entry_sets.size():
		var held: Variant = entry_refs[position].get_ref()
		if held is Object:
			var live_object: Object = held
			live_indices.append(pool.find(live_object))
			live_positions.append(position)
	for query_number: int in queries.size():
		var expected: Array[int] = []
		for live_number: int in live_positions.size():
			var tag_set: CattleIronTagSet = sets[entry_sets[live_positions[live_number]]]
			if queries[query_number]._matches(tag_set):
				expected.append(live_indices[live_number])
		var found: Array[int] = _run_query(index, queries[query_number], pool)
		if found != expected:
			return "step %d: query %d returned %s, expected %s" % [
				step, query_number, str(found), str(expected)]
		if index.count(queries[query_number]) != expected.size():
			return "step %d: count of query %d" % [step, query_number]
	for set_number: int in sets.size():
		var position: int = entry_sets.find(set_number)
		var expected_registered: bool = live_positions.has(position)
		if index.is_registered(sets[set_number]) != expected_registered:
			return "step %d: is_registered of set %d" % [step, set_number]
	if step % 7 == 0:
		if _all_of(index, pool) != live_indices:
			return "step %d: get_all" % step
		if index.get_entry_count() != live_indices.size():
			return "step %d: get_entry_count" % step
	return ""
