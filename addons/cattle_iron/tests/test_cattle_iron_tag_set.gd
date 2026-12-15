## Tests for CattleIronTagSet, written from the CattleIron tag system spec (sections Tag sets,
## Error reporting and Test plan). Attaching indexes, save data and network data are tested in
## their own stages.
extends GutTest

enum ProbeMode {
	RECORD,
	TRY_ADD,
	TRY_REMOVE,
	TRY_CLEAR,
	TRY_BAD_ADD,
	READ_STATE,
	CHANGE_OTHER,
}

const _MAX_COUNT: int = 65535

var _event_tags: Array[int] = []
var _event_present: Array[bool] = []
var _probe_set: CattleIronTagSet = null
var _other_set: CattleIronTagSet = null
var _probe_mode: ProbeMode = ProbeMode.RECORD
var _probe_codes: Array[int] = []
var _snapshot_counts: Array[int] = []
var _snapshot_sizes: Array[int] = []
var _snapshot_exact: Array[int] = []
var _snapshot_ancestor: Array[int] = []


func before_each() -> void:
	_event_tags.clear()
	_event_present.clear()
	_probe_set = null
	_other_set = null
	_probe_mode = ProbeMode.RECORD
	_probe_codes.clear()
	_snapshot_counts.clear()
	_snapshot_sizes.clear()
	_snapshot_exact.clear()
	_snapshot_ancestor.clear()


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


func _example_paths() -> Array[StringName]:
	return [&"state", &"damage_over_time", &"damage.ice", &"damage", &"damage.fire"]


func _chain_paths(depth: int) -> Array[StringName]:
	var paths: Array[StringName] = []
	var path: String = "a"
	for _level: int in depth:
		paths.append(StringName(path))
		path += ".a"
	return paths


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


func _connect_probe(tag_set: CattleIronTagSet, mode: ProbeMode) -> void:
	_probe_set = tag_set
	_probe_mode = mode
	var connect_code: int = tag_set.changed.connect(_on_probe_set_changed)
	if connect_code != OK:
		fail_test("test setup: could not connect the changed signal")


func _on_probe_set_changed(tag: int, present: bool) -> void:
	_event_tags.append(tag)
	_event_present.append(present)
	if _probe_set == null:
		return
	match _probe_mode:
		ProbeMode.TRY_ADD:
			_probe_codes.append(_probe_set.add(0))
		ProbeMode.TRY_REMOVE:
			_probe_codes.append(_probe_set.remove(2))
		ProbeMode.TRY_CLEAR:
			_probe_codes.append(_probe_set.clear())
		ProbeMode.TRY_BAD_ADD:
			_probe_codes.append(_probe_set.add(-1))
		ProbeMode.READ_STATE:
			_snapshot_counts.append(_probe_set.get_count(tag))
			_snapshot_sizes.append(_probe_set.get_tags().size())
			_snapshot_exact.append(
					1 if _probe_set.has(tag, CattleIronTagSet.Match.EXACT) else 0)
			_snapshot_ancestor.append(
					1 if _probe_set.has(0, CattleIronTagSet.Match.INCLUDE_DESCENDANTS) else 0)
		ProbeMode.CHANGE_OTHER:
			_probe_codes.append(_other_set.add(0))
			_probe_codes.append(_other_set.remove(0))
		_:
			pass


func _calls_task(
		tag_set: CattleIronTagSet,
		out_tags: PackedInt32Array,
		box: Array[int],
) -> void:
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var list: PackedInt32Array = PackedInt32Array([1])
	box.append(tag_set.add(1))
	box.append(tag_set.remove(1))
	box.append(tag_set.clear())
	box.append(tag_set.get_count(1))
	box.append(1 if tag_set.has(1, exact) else 0)
	box.append(1 if tag_set.has_all(list, exact) else 0)
	box.append(1 if tag_set.has_any(list, exact) else 0)
	box.append(1 if tag_set.has_none(list, exact) else 0)
	box.append(tag_set.get_tags().size())
	box.append(1 if tag_set.is_empty() else 0)
	box.append(1 if tag_set.get_registry() == null else 0)
	box.append(tag_set._get_present_tags(out_tags))
	box.append(out_tags.size())
	box.append(1 if tag_set.is_valid() else 0)


func _calls_on_thread(tag_set: CattleIronTagSet, out_tags: PackedInt32Array) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_calls_task.bind(tag_set, out_tags, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func _create_task(registry: CattleIronRegistry, box: Array[int]) -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	box.append(1 if tag_set.is_valid() else 0)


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


func _first_difference(first: Array[int], second: Array[int]) -> int:
	if first.size() != second.size():
		return mini(first.size(), second.size())
	for index: int in first.size():
		if first[index] != second[index]:
			return index
	return -1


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


func _find_mismatch(
		tag_set: CattleIronTagSet,
		registry: CattleIronRegistry,
		counts: Array[int],
		rng: RandomNumberGenerator,
) -> String:
	var modes: Array[CattleIronTagSet.Match] = [
		CattleIronTagSet.Match.EXACT,
		CattleIronTagSet.Match.INCLUDE_DESCENDANTS,
	]
	var present: Array[int] = []
	for tag: int in counts.size():
		if counts[tag] > 0:
			present.append(tag)
		if tag_set.get_count(tag) != counts[tag]:
			return "get_count(%d)" % tag
		for mode: CattleIronTagSet.Match in modes:
			if tag_set.has(tag, mode) != _reference_has(registry, counts, tag, mode):
				return "has(%d, %d)" % [tag, mode]
	if tag_set.get_tags() != PackedInt32Array(present):
		return "get_tags()"
	if tag_set.is_empty() != present.is_empty():
		return "is_empty()"
	for _check: int in 3:
		var list: Array[int] = []
		for _item: int in rng.randi_range(1, 4):
			list.append(rng.randi_range(0, counts.size() - 1))
		var packed: PackedInt32Array = PackedInt32Array(list)
		for mode: CattleIronTagSet.Match in modes:
			var all_expected: bool = true
			var any_expected: bool = false
			for listed: int in list:
				if _reference_has(registry, counts, listed, mode):
					any_expected = true
				else:
					all_expected = false
			if tag_set.has_all(packed, mode) != all_expected:
				return "has_all(%s, %d)" % [str(list), mode]
			if tag_set.has_any(packed, mode) != any_expected:
				return "has_any(%s, %d)" % [str(list), mode]
			if tag_set.has_none(packed, mode) != (not any_expected):
				return "has_none(%s, %d)" % [str(list), mode]
	return ""


func _present_of(counts: Array[int]) -> Array[int]:
	var present: Array[int] = []
	for tag: int in counts.size():
		if counts[tag] > 0:
			present.append(tag)
	return present


func _invalid_match_mode() -> CattleIronTagSet.Match:
	var raw_value: int = 99
	return raw_value as CattleIronTagSet.Match


func test_new_set_with_a_loaded_registry_is_valid_and_empty() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_true(tag_set.is_valid())
	assert_true(tag_set.is_empty())
	assert_eq(tag_set.get_tags().size(), 0)
	assert_push_error_count(0)


func test_get_registry_returns_the_registry_the_set_was_created_with() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_same(tag_set.get_registry(), registry)


func test_set_with_a_registry_of_zero_tags_is_valid_and_refuses_every_tag() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([])
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_true(tag_set.is_valid())
	assert_eq(tag_set.add(0), ERR_INVALID_PARAMETER)
	assert_true(tag_set.is_empty())
	assert_push_error_count(1)


func test_new_set_with_null_registry_is_invalid_and_reports_once() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_false(tag_set.is_valid())
	assert_push_error_count(1)


func test_new_set_with_unloaded_registry_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_false(tag_set.is_valid())
	assert_push_error_count(1, "only the set reports, the registry is checked silently")


func test_set_created_on_another_thread_is_invalid_and_reports_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	assert_false(_create_on_thread(registry))
	assert_push_error_count(1)


func test_thread_is_checked_before_the_registry_on_creation() -> void:
	assert_false(_create_on_thread(null))
	assert_push_error_count(1, "the first failing check is the only one reported")


func test_invalid_set_refuses_every_function_and_reports_each() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(null)
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var list: PackedInt32Array = PackedInt32Array([1])
	var out_tags: PackedInt32Array = PackedInt32Array([7, 8, 9])
	assert_false(tag_set.is_valid(), "is_valid is silent")
	assert_eq(tag_set.add(1), ERR_UNCONFIGURED, "add")
	assert_eq(tag_set.remove(1), ERR_UNCONFIGURED, "remove")
	assert_eq(tag_set.clear(), ERR_UNCONFIGURED, "clear")
	assert_eq(tag_set.get_count(1), 0, "get_count")
	assert_false(tag_set.has(1, exact), "has")
	assert_false(tag_set.has_all(list, exact), "has_all")
	assert_false(tag_set.has_any(list, exact), "has_any")
	assert_false(tag_set.has_none(list, exact), "has_none")
	assert_eq(tag_set.get_tags().size(), 0, "get_tags")
	assert_true(tag_set.is_empty(), "is_empty")
	assert_null(tag_set.get_registry(), "get_registry")
	assert_eq(tag_set._get_present_tags(out_tags), ERR_UNCONFIGURED, "_get_present_tags")
	assert_eq(out_tags.size(), 0, "_get_present_tags clears the output array when refused")
	assert_push_error_count(13, "the constructor and each of the 12 refused calls report once")


func test_add_makes_the_tag_present() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.get_count(2), 1)
	assert_true(tag_set.has(2, CattleIronTagSet.Match.EXACT))
	assert_false(tag_set.is_empty())
	assert_push_error_count(0)


func test_add_twice_counts_two() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 2])
	assert_eq(tag_set.get_count(2), 2)
	assert_eq(tag_set.get_tags(), PackedInt32Array([2]))


func test_remove_counts_down_and_the_last_removal_makes_the_tag_absent() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 2])
	assert_eq(tag_set.remove(2), OK)
	assert_eq(tag_set.get_count(2), 1)
	assert_true(tag_set.has(2, CattleIronTagSet.Match.EXACT))
	assert_eq(tag_set.remove(2), OK)
	assert_eq(tag_set.get_count(2), 0)
	assert_false(tag_set.has(2, CattleIronTagSet.Match.EXACT))
	assert_true(tag_set.is_empty())


func test_remove_of_an_absent_tag_is_does_not_exist_and_the_count_stays_zero() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set.remove(2), ERR_DOES_NOT_EXIST)
	assert_eq(tag_set.get_count(2), 0)
	assert_push_error_count(1)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.remove(2), OK)
	assert_eq(tag_set.remove(2), ERR_DOES_NOT_EXIST, "the count never goes below zero")
	assert_eq(tag_set.get_count(2), 0)
	assert_push_error_count(2)


func test_add_and_remove_with_a_tag_out_of_range_are_invalid_parameter() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var bad_tags: Array[int] = [-1, 6, 7, 100000]
	for bad_tag: int in bad_tags:
		assert_eq(tag_set.add(bad_tag), ERR_INVALID_PARAMETER, "add %d" % bad_tag)
		assert_eq(tag_set.remove(bad_tag), ERR_INVALID_PARAMETER, "remove %d" % bad_tag)
	assert_true(tag_set.is_empty())
	assert_push_error_count(8, "one report per refused call")


func test_the_last_tag_number_is_accepted() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set.add(5), OK)
	assert_eq(tag_set.remove(5), OK)
	assert_push_error_count(0)


func test_parameters_are_checked_before_state_on_remove() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set.remove(6), ERR_INVALID_PARAMETER, "out of range, not does-not-exist")
	assert_push_error_count(1)


func test_count_limit_is_65535_and_one_more_add_is_refused() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	for _step: int in _MAX_COUNT:
		var add_error: Error = tag_set.add(1)
		if add_error != OK:
			fail_test("add failed before the limit with " + error_string(add_error))
			return
	assert_eq(tag_set.get_count(1), _MAX_COUNT)
	assert_eq(tag_set.add(1), ERR_PARAMETER_RANGE_ERROR)
	assert_eq(tag_set.get_count(1), _MAX_COUNT, "a refused add changes nothing")
	assert_true(tag_set.has(1, CattleIronTagSet.Match.EXACT))
	assert_push_error_count(1)
	for _step: int in _MAX_COUNT - 1:
		var remove_error: Error = tag_set.remove(1)
		if remove_error != OK:
			fail_test("remove failed with " + error_string(remove_error))
			return
	assert_eq(tag_set.get_count(1), 1)
	assert_true(tag_set.has(1, CattleIronTagSet.Match.EXACT))
	assert_eq(tag_set.remove(1), OK)
	assert_false(tag_set.has(1, CattleIronTagSet.Match.EXACT))
	var expected_tags: Array[int] = [1, 1]
	var expected_present: Array[bool] = [true, false]
	assert_eq(_event_tags, expected_tags, "changed fires only for presence changes")
	assert_eq(_event_present, expected_present)


func test_has_exact_matches_only_the_tag_itself() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_true(tag_set.has(2, exact))
	assert_false(tag_set.has(1, exact), "parent")
	assert_false(tag_set.has(0, exact), "grandparent")
	assert_false(tag_set.has(3, exact), "sibling")
	assert_false(tag_set.has(5, exact), "other branch")


func test_has_include_descendants_matches_the_tag_and_its_ancestors() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_true(tag_set.has(2, include), "the tag itself")
	assert_true(tag_set.has(1, include), "parent")
	assert_true(tag_set.has(0, include), "grandparent")
	assert_false(tag_set.has(3, include), "sibling")
	assert_false(tag_set.has(4, include), "uncle")
	assert_false(tag_set.has(5, include), "other branch")


func test_include_descendants_does_not_look_upward() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [1])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_true(tag_set.has(1, include))
	assert_true(tag_set.has(0, include))
	assert_false(tag_set.has(2, include), "a child is not matched by its parent")
	assert_false(tag_set.has(4, include))


func test_include_descendants_stays_true_until_the_last_descendant_is_removed() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 3])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_eq(tag_set.remove(2), OK)
	assert_true(tag_set.has(1, include))
	assert_true(tag_set.has(0, include))
	assert_eq(tag_set.remove(3), OK)
	assert_false(tag_set.has(1, include))
	assert_false(tag_set.has(0, include))


func test_a_present_parent_and_a_present_child_are_independent() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [1, 2])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_eq(tag_set.remove(1), OK)
	assert_false(tag_set.has(1, exact))
	assert_true(tag_set.has(1, include), "the child keeps the parent matched")
	assert_eq(tag_set.remove(2), OK)
	assert_false(tag_set.has(1, include))
	assert_false(tag_set.has(0, include))


func test_a_repeated_add_counts_once_for_ancestors() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 2])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_eq(tag_set.remove(2), OK)
	assert_true(tag_set.has(0, include), "the tag is still present")
	assert_eq(tag_set.remove(2), OK)
	assert_false(tag_set.has(0, include), "one removal from present to absent clears ancestors")


func test_a_tag_after_the_descendant_block_is_not_a_descendant() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [3])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_false(tag_set.has(0, include), "damage_over_time is not below damage")
	assert_true(tag_set.has(3, include))
	assert_eq(tag_set.add(1), OK)
	assert_true(tag_set.has(0, include), "damage.fire is below damage")


func test_depth_eight_chain_matches_every_ancestor() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_chain_paths(8))
	var tag_set: CattleIronTagSet = _build_set(registry, [7])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	for number: int in 8:
		assert_true(tag_set.has(number, include), "include %d" % number)
		assert_eq(tag_set.has(number, exact), number == 7, "exact %d" % number)
	assert_eq(tag_set.remove(7), OK)
	for number: int in 8:
		assert_false(tag_set.has(number, include), "include after removal %d" % number)


func test_has_with_a_tag_out_of_range_is_false_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	assert_false(tag_set.has(-1, CattleIronTagSet.Match.EXACT))
	assert_false(tag_set.has(6, CattleIronTagSet.Match.INCLUDE_DESCENDANTS))
	assert_eq(tag_set.get_count(-1), 0)
	assert_eq(tag_set.get_count(6), 0)
	assert_push_error_count(4)


func test_has_with_an_invalid_match_mode_is_false_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var bad_mode: CattleIronTagSet.Match = _invalid_match_mode()
	assert_false(tag_set.has(2, bad_mode))
	assert_push_error_count(1)


func test_a_failing_parameter_check_reports_once_even_when_two_parameters_are_invalid() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var bad_mode: CattleIronTagSet.Match = _invalid_match_mode()
	assert_false(tag_set.has(-1, bad_mode))
	assert_push_error_count(1)
	assert_false(tag_set.has_all(PackedInt32Array(), bad_mode))
	assert_push_error_count(2)


func test_list_checks_with_exact_matching() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_true(tag_set.has_all(PackedInt32Array([2, 5]), exact))
	assert_false(tag_set.has_all(PackedInt32Array([2, 3]), exact))
	assert_false(tag_set.has_all(PackedInt32Array([0, 5]), exact))
	assert_true(tag_set.has_any(PackedInt32Array([3, 5]), exact))
	assert_false(tag_set.has_any(PackedInt32Array([3, 4]), exact))
	assert_true(tag_set.has_none(PackedInt32Array([3, 4]), exact))
	assert_false(tag_set.has_none(PackedInt32Array([3, 5]), exact))
	assert_true(tag_set.has_none(PackedInt32Array([0]), exact))
	assert_push_error_count(0)


func test_list_checks_with_include_descendants() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_true(tag_set.has_all(PackedInt32Array([0, 5]), include))
	assert_false(tag_set.has_all(PackedInt32Array([0, 4]), include))
	assert_true(tag_set.has_any(PackedInt32Array([4, 0]), include))
	assert_false(tag_set.has_any(PackedInt32Array([4, 3]), include))
	assert_false(tag_set.has_none(PackedInt32Array([0]), include))
	assert_true(tag_set.has_none(PackedInt32Array([4]), include))
	assert_push_error_count(0)


func test_list_checks_on_an_empty_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var list: PackedInt32Array = PackedInt32Array([0, 1])
	assert_false(tag_set.has_all(list, exact))
	assert_false(tag_set.has_any(list, exact))
	assert_true(tag_set.has_none(list, exact))
	assert_push_error_count(0)


func test_duplicates_in_a_list_have_no_effect() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_true(tag_set.has_all(PackedInt32Array([2, 2, 5, 5]), exact))
	assert_false(tag_set.has_any(PackedInt32Array([3, 3]), exact))
	assert_true(tag_set.has_none(PackedInt32Array([3, 3, 4]), exact))
	assert_push_error_count(0)


func test_an_empty_list_is_rejected_by_every_list_check() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_false(tag_set.has_all(PackedInt32Array(), exact), "has_all")
	assert_false(tag_set.has_any(PackedInt32Array(), exact), "has_any")
	assert_false(tag_set.has_none(PackedInt32Array(), exact), "has_none")
	assert_push_error_count(3)


func test_a_tag_out_of_range_anywhere_in_a_list_rejects_the_whole_call_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_false(tag_set.has_all(PackedInt32Array([2, 99]), exact), "has_all")
	assert_false(tag_set.has_any(PackedInt32Array([2, 99]), exact), "has_any")
	assert_false(tag_set.has_none(PackedInt32Array([4, 99]), exact), "has_none")
	assert_push_error_count(3)
	assert_false(tag_set.has_any(PackedInt32Array([99, -5, 2]), exact), "two bad tags")
	assert_push_error_count(4, "a call reports once however many tags are out of range")


func test_an_invalid_match_mode_is_rejected_by_every_list_check() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var bad_mode: CattleIronTagSet.Match = _invalid_match_mode()
	var list: PackedInt32Array = PackedInt32Array([2])
	assert_false(tag_set.has_all(list, bad_mode), "has_all")
	assert_false(tag_set.has_any(list, bad_mode), "has_any")
	assert_false(tag_set.has_none(list, bad_mode), "has_none")
	assert_push_error_count(3)


func test_get_tags_is_sorted_by_number_whatever_the_order_of_adding() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [5, 0, 3, 3])
	assert_eq(tag_set.get_tags(), PackedInt32Array([0, 3, 5]))


func test_get_tags_lists_present_tags_only_not_their_ancestors() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	assert_eq(tag_set.get_tags(), PackedInt32Array([2]))


func test_is_empty_after_adding_and_removing() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [4])
	assert_false(tag_set.is_empty())
	assert_eq(tag_set.remove(4), OK)
	assert_true(tag_set.is_empty())


func test_clear_removes_every_tag_and_every_count() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 2, 3, 5])
	assert_eq(tag_set.clear(), OK)
	assert_true(tag_set.is_empty())
	assert_eq(tag_set.get_count(2), 0)
	assert_eq(tag_set.get_tags().size(), 0)
	assert_false(tag_set.has(0, CattleIronTagSet.Match.INCLUDE_DESCENDANTS))
	assert_false(tag_set.has(1, CattleIronTagSet.Match.INCLUDE_DESCENDANTS))
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.get_count(2), 1, "counts start again from zero")
	assert_push_error_count(0)


func test_clear_on_an_empty_set_is_ok_and_notifies_nothing() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.clear(), OK)
	assert_eq(_event_tags.size(), 0)
	assert_push_error_count(0)


func test_two_sets_of_one_registry_are_independent() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var first: CattleIronTagSet = _build_set(registry, [2])
	var second: CattleIronTagSet = _build_set(registry, [5])
	assert_true(first.has(2, CattleIronTagSet.Match.EXACT))
	assert_false(first.has(5, CattleIronTagSet.Match.EXACT))
	assert_true(second.has(5, CattleIronTagSet.Match.EXACT))
	assert_false(second.has(2, CattleIronTagSet.Match.EXACT))
	assert_eq(first.clear(), OK)
	assert_true(second.has(5, CattleIronTagSet.Match.EXACT))


func test_changed_is_emitted_when_a_tag_becomes_present_or_absent() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.remove(2), OK)
	var expected_tags: Array[int] = [2, 2]
	var expected_present: Array[bool] = [true, false]
	assert_eq(_event_tags, expected_tags, "only the changed tag, never its ancestors")
	assert_eq(_event_present, expected_present)


func test_changed_is_not_emitted_for_count_changes_that_leave_the_tag_present() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.remove(2), OK)
	assert_eq(_event_tags.size(), 1, "only the first add")
	assert_eq(tag_set.remove(2), OK)
	assert_eq(_event_tags.size(), 2, "and the last remove")


func test_changed_is_not_emitted_for_refused_calls() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.remove(2), ERR_DOES_NOT_EXIST)
	assert_eq(tag_set.add(-1), ERR_INVALID_PARAMETER)
	assert_eq(_event_tags.size(), 0)
	assert_push_error_count(2)


func test_clear_emits_changed_once_per_present_tag_in_ascending_order() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [4, 1, 3, 3])
	_connect_probe(tag_set, ProbeMode.RECORD)
	assert_eq(tag_set.clear(), OK)
	var expected_tags: Array[int] = [1, 3, 4]
	var expected_present: Array[bool] = [false, false, false]
	assert_eq(_event_tags, expected_tags, "ascending, not insertion order")
	assert_eq(_event_present, expected_present)


func test_listeners_see_the_final_state_after_add() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.READ_STATE)
	assert_eq(tag_set.add(2), OK)
	var one: Array[int] = [1]
	assert_eq(_snapshot_counts, one, "count")
	assert_eq(_snapshot_sizes, one, "present tags")
	assert_eq(_snapshot_exact, one, "has exact")
	assert_eq(_snapshot_ancestor, one, "ancestor include")
	assert_push_error_count(0, "reads during notification are allowed")


func test_listeners_see_the_final_state_after_remove() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	_connect_probe(tag_set, ProbeMode.READ_STATE)
	assert_eq(tag_set.remove(2), OK)
	var zero: Array[int] = [0]
	assert_eq(_snapshot_counts, zero, "count")
	assert_eq(_snapshot_sizes, zero, "present tags")
	assert_eq(_snapshot_exact, zero, "has exact")
	assert_eq(_snapshot_ancestor, zero, "ancestor include")


func test_listeners_see_the_final_state_after_clear() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [1, 3, 4])
	_connect_probe(tag_set, ProbeMode.READ_STATE)
	assert_eq(tag_set.clear(), OK)
	var zeros: Array[int] = [0, 0, 0]
	assert_eq(_snapshot_counts, zeros, "counts")
	assert_eq(_snapshot_sizes, zeros, "the whole clear is applied before the first signal")
	assert_eq(_snapshot_ancestor, zeros, "ancestor include")


func test_adding_from_a_handler_is_busy() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.TRY_ADD)
	assert_eq(tag_set.add(2), OK)
	var expected_codes: Array[int] = [ERR_BUSY]
	assert_eq(_probe_codes, expected_codes)
	assert_eq(_event_tags.size(), 1, "the refused call emits nothing")
	assert_false(tag_set.has(0, CattleIronTagSet.Match.EXACT))
	assert_push_error_count(1)


func test_removing_from_a_handler_is_busy() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	_connect_probe(tag_set, ProbeMode.TRY_REMOVE)
	assert_eq(tag_set.add(5), OK)
	var expected_codes: Array[int] = [ERR_BUSY]
	assert_eq(_probe_codes, expected_codes)
	assert_eq(tag_set.get_count(2), 1, "the refused remove changed nothing")
	assert_push_error_count(1)


func test_clearing_from_a_handler_is_busy() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.TRY_CLEAR)
	assert_eq(tag_set.add(1), OK)
	var expected_codes: Array[int] = [ERR_BUSY]
	assert_eq(_probe_codes, expected_codes)
	assert_true(tag_set.has(1, CattleIronTagSet.Match.EXACT))
	assert_push_error_count(1)


func test_busy_is_checked_before_parameters() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.TRY_BAD_ADD)
	assert_eq(tag_set.add(2), OK)
	var expected_codes: Array[int] = [ERR_BUSY]
	assert_eq(_probe_codes, expected_codes, "busy, not invalid parameter")
	assert_push_error_count(1)


func test_the_set_stays_busy_during_every_emission_of_a_clear() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [1, 3, 4])
	_connect_probe(tag_set, ProbeMode.TRY_ADD)
	assert_eq(tag_set.clear(), OK)
	var expected_codes: Array[int] = [ERR_BUSY, ERR_BUSY, ERR_BUSY]
	assert_eq(_probe_codes, expected_codes)
	assert_true(tag_set.is_empty(), "no refused add got in")
	assert_push_error_count(3)


func test_the_set_accepts_changes_again_after_the_emission() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.TRY_ADD)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set.add(3), OK, "no longer busy")
	assert_eq(tag_set.remove(3), OK)
	assert_eq(tag_set.clear(), OK)
	assert_push_error_count(4, "one refused add per emission: 2 adds, a remove and a clear")


func test_changing_another_set_from_a_handler_is_allowed() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_other_set = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.CHANGE_OTHER)
	assert_eq(tag_set.add(2), OK)
	var expected_codes: Array[int] = [OK, OK]
	assert_eq(_probe_codes, expected_codes)
	assert_push_error_count(0)


func test_get_present_tags_fills_the_array_with_the_present_tags() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [4, 1, 3, 3])
	var out_tags: PackedInt32Array = PackedInt32Array()
	assert_eq(tag_set._get_present_tags(out_tags), OK)
	out_tags.sort()
	assert_eq(out_tags, PackedInt32Array([1, 3, 4]), "present tags only, order not promised")


func test_get_present_tags_clears_the_array_first() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var out_tags: PackedInt32Array = PackedInt32Array([9, 9, 9])
	assert_eq(tag_set._get_present_tags(out_tags), OK)
	assert_eq(out_tags.size(), 0)
	assert_eq(tag_set.add(2), OK)
	assert_eq(tag_set._get_present_tags(out_tags), OK)
	assert_eq(out_tags, PackedInt32Array([2]), "ancestors are not listed")
	assert_push_error_count(0)


func test_calls_from_another_thread_are_refused_and_reported() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [1])
	var out_tags: PackedInt32Array = PackedInt32Array([7, 8])
	var results: Array[int] = _calls_on_thread(tag_set, out_tags)
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		0,
		0,
		0,
		0,
		0,
		0,
		1,
		1,
		ERR_UNAVAILABLE,
		0,
		1,
	]
	assert_eq(results, expected, "add, remove, clear, then the reads, then is_valid")
	assert_push_error_count(12, "every function but is_valid reports once")
	assert_eq(tag_set.get_count(1), 1, "nothing changed")
	assert_eq(tag_set.get_tags(), PackedInt32Array([1]))


func test_calls_from_another_thread_to_an_invalid_set_return_unavailable() -> void:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(null)
	var out_tags: PackedInt32Array = PackedInt32Array([7, 8])
	var results: Array[int] = _calls_on_thread(tag_set, out_tags)
	var expected: Array[int] = [
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		ERR_UNAVAILABLE,
		0,
		0,
		0,
		0,
		0,
		0,
		1,
		1,
		ERR_UNAVAILABLE,
		0,
		0,
	]
	assert_eq(results, expected, "the thread check comes before the validity check")
	assert_push_error_count(13, "the constructor and 12 refused calls; is_valid is silent")


func test_the_report_for_out_of_range_tags_names_the_first_tag_and_its_position() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	assert_false(tag_set.has_all(PackedInt32Array([2, 99, -5]), exact))
	assert_push_error("tag 99 at position 1")
	assert_push_error_count(1)


func test_every_frame_functions_create_no_objects() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = _build_set(registry, [2, 5])
	var exact: CattleIronTagSet.Match = CattleIronTagSet.Match.EXACT
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	var list: PackedInt32Array = PackedInt32Array([1, 2, 5])
	var sink: int = 0
	var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for _repetition: int in 2000:
		sink += tag_set.get_count(2)
		if tag_set.has(0, include):
			sink += 1
		if tag_set.has(2, exact):
			sink += 1
		if tag_set.has_all(list, include):
			sink += 1
		if tag_set.has_any(list, exact):
			sink += 1
		if tag_set.has_none(list, exact):
			sink += 1
		if not tag_set.is_empty():
			sink += 1
		var add_error: Error = tag_set.add(3)
		var remove_error: Error = tag_set.remove(3)
		if add_error != OK or remove_error != OK:
			sink -= 1000000
	var after: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	assert_eq(after, before, "the engine's object count did not change")
	assert_gt(sink, 0, "the calls ran and succeeded")


func test_random_operations_match_a_reference_model() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_large_tree_paths())
	var tag_count: int = registry.get_tag_count()
	assert_eq(tag_count, 39)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	_connect_probe(tag_set, ProbeMode.RECORD)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261215
	var counts: Array[int] = []
	for _tag: int in tag_count:
		counts.append(0)
	var expected_tags: Array[int] = []
	var expected_present: Array[bool] = []
	var expected_reports: int = 0
	var first_mismatch: String = ""
	for step: int in 600:
		var roll: int = rng.randi_range(0, 99)
		var tag: int = rng.randi_range(0, tag_count - 1)
		if roll < 50:
			if tag_set.add(tag) != OK:
				first_mismatch = "step %d: add(%d) failed" % [step, tag]
				break
			counts[tag] += 1
			if counts[tag] == 1:
				expected_tags.append(tag)
				expected_present.append(true)
		elif roll < 90:
			var present: Array[int] = _present_of(counts)
			if not present.is_empty() and rng.randi_range(0, 9) < 9:
				tag = present[rng.randi_range(0, present.size() - 1)]
			var remove_error: Error = tag_set.remove(tag)
			if counts[tag] == 0:
				expected_reports += 1
				if remove_error != ERR_DOES_NOT_EXIST:
					first_mismatch = "step %d: remove(%d) of an absent tag" % [step, tag]
					break
			else:
				if remove_error != OK:
					first_mismatch = "step %d: remove(%d) failed" % [step, tag]
					break
				counts[tag] -= 1
				if counts[tag] == 0:
					expected_tags.append(tag)
					expected_present.append(false)
		elif roll == 90:
			if tag_set.clear() != OK:
				first_mismatch = "step %d: clear failed" % step
				break
			for present_tag: int in _present_of(counts):
				expected_tags.append(present_tag)
				expected_present.append(false)
				counts[present_tag] = 0
		var mismatch: String = _find_mismatch(tag_set, registry, counts, rng)
		if mismatch != "":
			first_mismatch = "step %d: %s" % [step, mismatch]
			break
	assert_eq(first_mismatch, "", "the set matched the reference after every step")
	assert_eq(_first_difference(_event_tags, expected_tags), -1, "changed tags")
	assert_eq(_event_present, expected_present, "changed present flags")
	assert_push_error_count(expected_reports, "one report per refused remove")
