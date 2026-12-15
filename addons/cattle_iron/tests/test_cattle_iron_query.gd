## Tests for CattleIronQuery, written from the CattleIron tag system spec (sections
## CattleIronQuery, Tag lists, Error reporting, Internal API and Test plan). Running queries
## against an index is tested with the index.
extends GutTest

const _EXACT: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
const _INCLUDE: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS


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


func _reference_has(
		registry: CattleIronRegistry,
		counts: Array[int],
		tag: int,
		match_mode: CattleIronTagSet.Match,
) -> bool:
	if match_mode == CattleIronTagSet.Match.EXACT:
		return counts[tag] > 0
	var prefix: String = String(registry.get_path(tag)) + "."
	for other: int in counts.size():
		if counts[other] == 0:
			continue
		if other == tag:
			return true
		if String(registry.get_path(other)).begins_with(prefix):
			return true
	return false


func _calls_task(query: CattleIronQuery, tag_set: CattleIronTagSet, box: Array[int]) -> void:
	var list: PackedInt32Array = PackedInt32Array([1])
	box.append(query.require_all(list, _EXACT))
	box.append(query.require_any(list, _EXACT))
	box.append(query.exclude(list, _EXACT))
	box.append(query.clear())
	box.append(1 if query.is_empty() else 0)
	box.append(1 if query.get_registry() == null else 0)
	box.append(query._get_condition_count())
	box.append(query._get_condition_type(0))
	box.append(query._get_condition_match_mode(0))
	box.append(query._get_condition_tags(0).size())
	box.append(1 if query._matches(tag_set) else 0)
	box.append(1 if query.is_valid() else 0)


func _calls_on_thread(query: CattleIronQuery, tag_set: CattleIronTagSet) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_calls_task.bind(query, tag_set, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func _create_task(registry: CattleIronRegistry, box: Array[int]) -> void:
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	box.append(1 if query.is_valid() else 0)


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


func _invalid_match_mode() -> CattleIronTagSet.Match:
	var raw_value: int = 99
	return raw_value as CattleIronTagSet.Match


func test_new_query_with_a_loaded_registry_is_valid_and_empty() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_true(query.is_valid())
	assert_true(query.is_empty())
	assert_eq(query._get_condition_count(), 0)
	assert_push_error_count(0)


func test_get_registry_returns_the_registry_the_query_was_created_with() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_same(query.get_registry(), registry)


func test_new_query_with_null_registry_is_invalid_and_reports_once() -> void:
	var query: CattleIronQuery = CattleIronQuery.new(null)
	assert_false(query.is_valid())
	assert_push_error_count(1)


func test_new_query_with_unloaded_registry_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_false(query.is_valid())
	assert_push_error_count(1, "only the query reports, the registry is checked silently")


func test_query_created_on_another_thread_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	assert_false(_create_on_thread(registry))
	assert_push_error_count(1)


func test_thread_is_checked_before_the_registry_on_creation() -> void:
	assert_false(_create_on_thread(null))
	assert_push_error_count(1, "the first failing check is the only one reported")


func test_invalid_query_refuses_every_function_and_reports_each() -> void:
	var query: CattleIronQuery = CattleIronQuery.new(null)
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var list: PackedInt32Array = PackedInt32Array([1])
	assert_false(query.is_valid(), "is_valid is silent")
	assert_eq(query.require_all(list, _EXACT), ERR_UNCONFIGURED, "require_all")
	assert_eq(query.require_any(list, _EXACT), ERR_UNCONFIGURED, "require_any")
	assert_eq(query.exclude(list, _EXACT), ERR_UNCONFIGURED, "exclude")
	assert_eq(query.clear(), ERR_UNCONFIGURED, "clear")
	assert_true(query.is_empty(), "is_empty")
	assert_null(query.get_registry(), "get_registry")
	assert_eq(query._get_condition_count(), 0, "_get_condition_count")
	assert_eq(query._get_condition_type(0), CattleIronQuery.Condition.REQUIRE_ALL, "type")
	assert_eq(query._get_condition_match_mode(0), _EXACT, "match mode")
	assert_eq(query._get_condition_tags(0).size(), 0, "tags")
	assert_false(query._matches(tag_set), "_matches")
	assert_push_error_count(12, "the constructor and each of the 11 refused calls report once")


func test_require_all_adds_a_condition() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2, 5]), _INCLUDE), OK)
	assert_false(query.is_empty())
	assert_eq(query._get_condition_count(), 1)
	assert_eq(query._get_condition_type(0), CattleIronQuery.Condition.REQUIRE_ALL)
	assert_eq(query._get_condition_match_mode(0), _INCLUDE)
	assert_eq(query._get_condition_tags(0), PackedInt32Array([2, 5]))
	assert_push_error_count(0)


func test_require_any_and_exclude_add_conditions_of_their_own_type() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_any(PackedInt32Array([3]), _EXACT), OK)
	assert_eq(query.exclude(PackedInt32Array([4]), _INCLUDE), OK)
	assert_eq(query._get_condition_count(), 2)
	assert_eq(query._get_condition_type(0), CattleIronQuery.Condition.REQUIRE_ANY)
	assert_eq(query._get_condition_type(1), CattleIronQuery.Condition.EXCLUDE)
	assert_eq(query._get_condition_match_mode(0), _EXACT)
	assert_eq(query._get_condition_match_mode(1), _INCLUDE)


func test_conditions_keep_the_order_they_were_added_in() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.exclude(PackedInt32Array([1]), _EXACT), OK)
	assert_eq(query.require_all(PackedInt32Array([2, 3]), _INCLUDE), OK)
	assert_eq(query.require_any(PackedInt32Array([4, 5, 0]), _EXACT), OK)
	assert_eq(query._get_condition_type(0), CattleIronQuery.Condition.EXCLUDE)
	assert_eq(query._get_condition_type(1), CattleIronQuery.Condition.REQUIRE_ALL)
	assert_eq(query._get_condition_type(2), CattleIronQuery.Condition.REQUIRE_ANY)
	assert_eq(query._get_condition_tags(0), PackedInt32Array([1]))
	assert_eq(query._get_condition_tags(1), PackedInt32Array([2, 3]))
	assert_eq(query._get_condition_tags(2), PackedInt32Array([4, 5, 0]))


func test_the_same_kind_of_condition_can_be_added_twice() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2]), _EXACT), OK)
	assert_eq(query.require_all(PackedInt32Array([5]), _EXACT), OK)
	assert_eq(query._get_condition_count(), 2)


func test_each_condition_stores_its_own_copy_of_the_tag_list() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var list: PackedInt32Array = PackedInt32Array([1, 2])
	assert_eq(query.require_all(list, _EXACT), OK)
	list[0] = 5
	assert_eq(query._get_condition_tags(0), PackedInt32Array([1, 2]), "the caller's edit")
	var stored: PackedInt32Array = query._get_condition_tags(0)
	assert_eq(stored, query._get_condition_tags(0), "repeated reads give the same list")


func test_duplicate_tags_in_a_list_are_accepted() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2, 2, 5]), _EXACT), OK)
	assert_push_error_count(0)


func test_an_empty_list_is_rejected_by_every_condition_function() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array(), _EXACT), ERR_INVALID_PARAMETER, "all")
	assert_eq(query.require_any(PackedInt32Array(), _EXACT), ERR_INVALID_PARAMETER, "any")
	assert_eq(query.exclude(PackedInt32Array(), _EXACT), ERR_INVALID_PARAMETER, "exclude")
	assert_true(query.is_empty(), "no condition was added")
	assert_push_error_count(3)


func test_a_tag_out_of_range_is_rejected_by_every_condition_function() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var bad_tags: Array[int] = [-1, 6, 100000]
	for bad_tag: int in bad_tags:
		var list: PackedInt32Array = PackedInt32Array([bad_tag])
		assert_eq(query.require_all(list, _EXACT), ERR_INVALID_PARAMETER, "all %d" % bad_tag)
		assert_eq(query.require_any(list, _EXACT), ERR_INVALID_PARAMETER, "any %d" % bad_tag)
		assert_eq(query.exclude(list, _EXACT), ERR_INVALID_PARAMETER, "exclude %d" % bad_tag)
	assert_true(query.is_empty())
	assert_push_error_count(9, "one report per refused call")


func test_the_first_and_last_tag_numbers_are_accepted() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([0, 5]), _EXACT), OK)
	assert_push_error_count(0)


func test_a_tag_out_of_range_rejects_the_whole_list_even_after_valid_tags() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2, 99]), _EXACT), ERR_INVALID_PARAMETER)
	assert_true(query.is_empty(), "nothing of the list was stored")
	assert_push_error_count(1)


func test_an_invalid_match_mode_is_rejected_by_every_condition_function() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var bad_mode: CattleIronTagSet.Match = _invalid_match_mode()
	var list: PackedInt32Array = PackedInt32Array([2])
	assert_eq(query.require_all(list, bad_mode), ERR_INVALID_PARAMETER, "all")
	assert_eq(query.require_any(list, bad_mode), ERR_INVALID_PARAMETER, "any")
	assert_eq(query.exclude(list, bad_mode), ERR_INVALID_PARAMETER, "exclude")
	assert_true(query.is_empty())
	assert_push_error_count(3)


func test_parameters_are_checked_left_to_right_and_report_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var bad_mode: CattleIronTagSet.Match = _invalid_match_mode()
	assert_eq(query.require_all(PackedInt32Array(), bad_mode), ERR_INVALID_PARAMETER)
	assert_push_error_count(1, "the empty list, not the match mode")
	assert_eq(query.require_all(PackedInt32Array([99]), bad_mode), ERR_INVALID_PARAMETER)
	assert_push_error_count(2, "the tag out of range, not the match mode")


func test_the_report_for_out_of_range_tags_names_the_first_tag_and_its_position() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var list: PackedInt32Array = PackedInt32Array([2, 99, -5])
	assert_eq(query.require_all(list, _EXACT), ERR_INVALID_PARAMETER)
	assert_push_error("tag 99 at position 1")
	assert_push_error_count(1, "require_all")
	assert_eq(query.require_any(list, _EXACT), ERR_INVALID_PARAMETER)
	assert_push_error("tag 99 at position 1")
	assert_push_error_count(2, "require_any")
	assert_eq(query.exclude(list, _EXACT), ERR_INVALID_PARAMETER)
	assert_push_error("tag 99 at position 1")
	assert_push_error_count(3, "exclude")


func test_clear_removes_every_condition() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2]), _EXACT), OK)
	assert_eq(query.exclude(PackedInt32Array([3]), _EXACT), OK)
	assert_eq(query.clear(), OK)
	assert_true(query.is_empty())
	assert_eq(query._get_condition_count(), 0)
	assert_eq(query.require_any(PackedInt32Array([4]), _EXACT), OK, "the query can be reused")
	assert_eq(query._get_condition_count(), 1)
	assert_push_error_count(0)


func test_clear_on_an_empty_query_is_ok_and_reports_nothing() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.clear(), OK)
	assert_push_error_count(0)


func test_condition_getters_refuse_a_position_out_of_range() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([2]), _INCLUDE), OK)
	var bad_positions: Array[int] = [-1, 1]
	for position: int in bad_positions:
		var label: String = "position %d" % position
		var condition_type: CattleIronQuery.Condition = query._get_condition_type(position)
		assert_eq(condition_type, CattleIronQuery.Condition.REQUIRE_ALL, label)
		assert_eq(query._get_condition_match_mode(position), _EXACT, label)
		assert_eq(query._get_condition_tags(position).size(), 0, label)
	assert_push_error_count(6, "one report per refused call")


func test_condition_getters_refuse_every_position_of_an_empty_query() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query._get_condition_type(0), CattleIronQuery.Condition.REQUIRE_ALL)
	assert_eq(query._get_condition_match_mode(0), _EXACT)
	assert_eq(query._get_condition_tags(0).size(), 0)
	assert_push_error_count(3)


func test_matches_single_conditions_with_exact_matching() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var all_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ALL
	var any_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ANY
	var none_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.EXCLUDE
	assert_true(_single_query(registry, all_kind, [2, 5], _EXACT)._matches(tag_set), "all yes")
	assert_false(_single_query(registry, all_kind, [2, 3], _EXACT)._matches(tag_set), "all no")
	assert_false(_single_query(registry, all_kind, [0, 5], _EXACT)._matches(tag_set), "ancestor")
	assert_true(_single_query(registry, any_kind, [3, 5], _EXACT)._matches(tag_set), "any yes")
	assert_false(_single_query(registry, any_kind, [3, 4], _EXACT)._matches(tag_set), "any no")
	assert_true(_single_query(registry, none_kind, [3, 4], _EXACT)._matches(tag_set), "none yes")
	assert_false(_single_query(registry, none_kind, [2], _EXACT)._matches(tag_set), "none no")
	assert_true(_single_query(registry, none_kind, [0], _EXACT)._matches(tag_set), "ancestor")
	assert_push_error_count(0)


func test_matches_single_conditions_with_include_descendants() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var all_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ALL
	var any_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.REQUIRE_ANY
	var none_kind: CattleIronQuery.Condition = CattleIronQuery.Condition.EXCLUDE
	assert_true(_single_query(registry, all_kind, [0, 5], _INCLUDE)._matches(tag_set), "all yes")
	assert_false(_single_query(registry, all_kind, [0, 4], _INCLUDE)._matches(tag_set), "all no")
	assert_true(_single_query(registry, any_kind, [4, 0], _INCLUDE)._matches(tag_set), "any yes")
	assert_false(_single_query(registry, any_kind, [4, 3], _INCLUDE)._matches(tag_set), "any no")
	assert_false(_single_query(registry, none_kind, [0], _INCLUDE)._matches(tag_set), "none no")
	assert_true(_single_query(registry, none_kind, [4], _INCLUDE)._matches(tag_set), "none yes")
	assert_push_error_count(0)


func test_matches_requires_every_condition() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([0]), _INCLUDE), OK)
	assert_eq(query.require_any(PackedInt32Array([2, 3]), _EXACT), OK)
	assert_eq(query.exclude(PackedInt32Array([4]), _EXACT), OK)
	var both: CattleIronTagSet = _build_set(registry, [2, 5])
	var missing_any: CattleIronTagSet = _build_set(registry, [1])
	var excluded: CattleIronTagSet = _build_set(registry, [2, 4])
	var missing_all: CattleIronTagSet = _build_set(registry, [5])
	assert_true(query._matches(both), "satisfies all three")
	assert_false(query._matches(missing_any), "fails the require_any condition")
	assert_false(query._matches(excluded), "fails the exclude condition")
	assert_false(query._matches(missing_all), "fails the require_all condition")
	assert_push_error_count(0)


func test_matches_follows_changes_made_to_the_tag_set_later() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	assert_false(query._matches(tag_set))
	assert_eq(tag_set.add(2), OK)
	assert_true(query._matches(tag_set))
	assert_eq(tag_set.remove(2), OK)
	assert_false(query._matches(tag_set))


func test_matches_on_an_empty_query_is_false_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	assert_false(query._matches(tag_set))
	assert_push_error_count(1)


func test_matches_refuses_a_null_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.EXCLUDE, [2], _EXACT)
	assert_false(query._matches(null))
	assert_push_error_count(1)


func test_matches_refuses_an_invalid_tag_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.EXCLUDE, [2], _EXACT)
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_false(query._matches(invalid_set), "an exclude condition would pass an empty set")
	assert_push_error_count(2, "the invalid set's constructor and the refused call")


func test_matches_refuses_a_tag_set_from_another_registry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var other_registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.EXCLUDE, [2], _EXACT)
	var foreign_set: CattleIronTagSet = CattleIronTagSet.new(other_registry)
	assert_false(query._matches(foreign_set))
	assert_push_error_count(1)


func test_matches_checks_the_tag_set_before_the_empty_query() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_false(query._matches(null))
	assert_push_error_count(1, "one report: parameters are checked before state")


func test_calls_from_another_thread_are_refused_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = _single_query(
			registry, CattleIronQuery.Condition.REQUIRE_ALL, [2], _EXACT)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var results: Array[int] = _calls_on_thread(query, tag_set)
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		1,
		1,
		0,
		CattleIronQuery.Condition.REQUIRE_ALL,
		CattleIronTagSet.Match.EXACT,
		0,
		0,
		1,
	]
	assert_eq(results, expected, "four Error functions, then the reads, then is_valid")
	assert_push_error_count(11, "every function but is_valid reports once")
	assert_eq(query._get_condition_count(), 1, "nothing changed")


func test_calls_from_another_thread_to_an_invalid_query_return_unavailable() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var query: CattleIronQuery = CattleIronQuery.new(null)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var results: Array[int] = _calls_on_thread(query, tag_set)
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		1,
		1,
		0,
		CattleIronQuery.Condition.REQUIRE_ALL,
		CattleIronTagSet.Match.EXACT,
		0,
		0,
		0,
	]
	assert_eq(results, expected, "the thread check comes before the validity check")
	assert_push_error_count(12, "the constructor and 11 refused calls; is_valid is silent")


func test_matches_creates_no_objects() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var query: CattleIronQuery = CattleIronQuery.new(registry)
	assert_eq(query.require_all(PackedInt32Array([0, 5]), _INCLUDE), OK)
	assert_eq(query.require_any(PackedInt32Array([2, 3]), _EXACT), OK)
	assert_eq(query.exclude(PackedInt32Array([4]), _EXACT), OK)
	var sink: int = 0
	var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for _repetition: int in 2000:
		if query._matches(tag_set):
			sink += 1
		sink += query._get_condition_count()
		sink += query._get_condition_tags(1).size()
		if query._get_condition_type(2) == CattleIronQuery.Condition.EXCLUDE:
			sink += 1
	var after: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	assert_eq(after, before, "the engine's object count did not change")
	assert_gt(sink, 0, "the calls ran and matched")


func test_matches_agrees_with_a_reference_over_random_queries_and_sets() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_large_tree_paths())
	var tag_count: int = registry.get_tag_count()
	assert_eq(tag_count, 39)
	var modes: Array[CattleIronTagSet.Match] = [_EXACT, _INCLUDE]
	var kinds: Array[CattleIronQuery.Condition] = [
		CattleIronQuery.Condition.REQUIRE_ALL,
		CattleIronQuery.Condition.REQUIRE_ANY,
		CattleIronQuery.Condition.EXCLUDE,
	]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261216
	var mismatch: String = ""
	for iteration: int in 400:
		var counts: Array[int] = []
		for _tag: int in tag_count:
			counts.append(0)
		var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
		for _step: int in rng.randi_range(0, 6):
			var tag: int = rng.randi_range(0, tag_count - 1)
			var add_error: Error = tag_set.add(tag)
			if add_error != OK:
				mismatch = "iteration %d: add failed" % iteration
			counts[tag] += 1
		var query: CattleIronQuery = CattleIronQuery.new(registry)
		var condition_total: int = rng.randi_range(1, 3)
		var expected: bool = true
		for position: int in condition_total:
			var kind: CattleIronQuery.Condition = kinds[rng.randi_range(0, 2)]
			var mode: CattleIronTagSet.Match = modes[rng.randi_range(0, 1)]
			var list: Array[int] = []
			for _item: int in rng.randi_range(1, 4):
				list.append(rng.randi_range(0, tag_count - 1))
			var packed: PackedInt32Array = PackedInt32Array(list)
			if _add_condition(query, kind, packed, mode) != OK:
				mismatch = "iteration %d: condition refused" % iteration
			var all_present: bool = true
			var any_present: bool = false
			for listed: int in list:
				if _reference_has(registry, counts, listed, mode):
					any_present = true
				else:
					all_present = false
			var satisfied: bool = all_present
			if kind == CattleIronQuery.Condition.REQUIRE_ANY:
				satisfied = any_present
			elif kind == CattleIronQuery.Condition.EXCLUDE:
				satisfied = not any_present
			if not satisfied:
				expected = false
			if query._get_condition_type(position) != kind:
				mismatch = "iteration %d: stored type" % iteration
			if query._get_condition_match_mode(position) != mode:
				mismatch = "iteration %d: stored match mode" % iteration
			if query._get_condition_tags(position) != packed:
				mismatch = "iteration %d: stored tags" % iteration
		if query._get_condition_count() != condition_total:
			mismatch = "iteration %d: condition count" % iteration
		if query._matches(tag_set) != expected:
			mismatch = "iteration %d: _matches" % iteration
		if mismatch != "":
			break
	assert_eq(mismatch, "", "every random query agreed with the reference")
	assert_push_error_count(0)
