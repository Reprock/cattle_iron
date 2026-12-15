## Tests for the internal functions that connect CattleIronTagSet and CattleIronIndex, written
## from the CattleIron tag system spec (sections Index and queries, Change notification and
## Error reporting): the tag set's attach and detach functions and the index's entry check and
## tag change functions. The public functions are tested in test_cattle_iron_index.gd.
extends GutTest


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


func _build_set(registry: CattleIronRegistry, tags: Array[int]) -> CattleIronTagSet:
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	for tag: int in tags:
		var add_error: Error = tag_set.add(tag)
		if add_error != OK:
			fail_test("test setup: add(%d) failed with %s" % [tag, error_string(add_error)])
	return tag_set


func _register(index: CattleIronIndex, object: RefCounted, tag_set: CattleIronTagSet) -> void:
	var register_error: Error = index.register(object, tag_set)
	if register_error != OK:
		fail_test("test setup: register failed with " + error_string(register_error))


func _tag_set_task(
		tag_set: CattleIronTagSet,
		index: CattleIronIndex,
		box: Array[int],
) -> void:
	box.append(tag_set._attach_index(index))
	box.append(tag_set._detach_index(index))


func _tag_set_calls_on_thread(
		tag_set: CattleIronTagSet,
		index: CattleIronIndex,
) -> Array[int]:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_tag_set_task.bind(tag_set, index, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func test_attach_refuses_a_second_attachment_of_the_same_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	assert_eq(tag_set._attach_index(index), ERR_ALREADY_EXISTS, "register attached it already")
	assert_push_error_count(1)


func test_attach_refuses_a_null_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set._attach_index(null), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_attach_refuses_an_invalid_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var invalid_index: CattleIronIndex = CattleIronIndex.new(null)
	assert_eq(tag_set._attach_index(invalid_index), ERR_INVALID_PARAMETER)
	assert_push_error_count(2, "the index's constructor and the refused call")


func test_attach_refuses_an_index_of_another_registry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var other_registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var other_index: CattleIronIndex = CattleIronIndex.new(other_registry)
	assert_eq(tag_set._attach_index(other_index), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_attach_refuses_an_index_that_has_no_entry_for_the_set() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set._attach_index(index), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_attach_on_an_invalid_tag_set_is_unconfigured_before_the_parameters() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(invalid_set._attach_index(null), ERR_UNCONFIGURED)
	assert_eq(invalid_set._attach_index(index), ERR_UNCONFIGURED)
	assert_push_error_count(3, "the set's constructor and the two refused calls")


func test_attach_and_detach_from_another_thread_are_unavailable() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var results: Array[int] = _tag_set_calls_on_thread(tag_set, index)
	var expected: Array[int] = [ERR_UNAVAILABLE, ERR_UNAVAILABLE]
	assert_eq(results, expected)
	assert_push_error_count(2)


func test_detach_refuses_a_null_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set._detach_index(null), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_detach_refuses_an_invalid_index() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var invalid_index: CattleIronIndex = CattleIronIndex.new(null)
	assert_eq(tag_set._detach_index(invalid_index), ERR_INVALID_PARAMETER)
	assert_push_error_count(2, "the index's constructor and the refused call")


func test_detach_refuses_while_the_index_still_has_an_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	assert_eq(tag_set._detach_index(index), ERR_INVALID_PARAMETER)
	assert_true(index.is_registered(tag_set), "the entry is untouched")
	assert_push_error_count(1)


func test_detach_refuses_while_a_dead_entry_remains() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	object = null
	assert_eq(tag_set._detach_index(index), ERR_INVALID_PARAMETER)
	assert_true(index._has_entry(tag_set), "the dead entry is still there")
	assert_push_error_count(1)


func test_detach_after_the_entry_is_removed_is_does_not_exist() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var removed_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var dead_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	var dead_object: RefCounted = RefCounted.new()
	_register(index, object, removed_set)
	_register(index, dead_object, dead_set)
	assert_eq(index.unregister(removed_set), OK)
	dead_object = null
	assert_eq(index.get_entry_count(), 0, "removes the dead entry")
	assert_eq(removed_set._detach_index(index), ERR_DOES_NOT_EXIST, "after unregister")
	assert_eq(dead_set._detach_index(index), ERR_DOES_NOT_EXIST, "after the dead entry went")
	assert_push_error_count(2)


func test_detach_of_an_index_that_was_never_attached_is_does_not_exist() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(tag_set._detach_index(index), ERR_DOES_NOT_EXIST)
	assert_push_error_count(1)


func test_detach_on_an_invalid_tag_set_is_unconfigured() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var invalid_set: CattleIronTagSet = CattleIronTagSet.new(null)
	assert_eq(invalid_set._detach_index(index), ERR_UNCONFIGURED)
	assert_push_error_count(2, "the set's constructor and the refused call")


func test_has_entry_is_true_for_live_and_dead_entries_and_false_otherwise() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var live_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var dead_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var other_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	var dead_object: RefCounted = RefCounted.new()
	_register(index, object, live_set)
	_register(index, dead_object, dead_set)
	dead_object = null
	assert_true(index._has_entry(live_set), "live")
	assert_true(index._has_entry(dead_set), "dead")
	assert_false(index._has_entry(other_set), "never registered")
	assert_push_error_count(0, "a missing entry is not an error")


func test_has_entry_with_a_null_tag_set_reports() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_false(index._has_entry(null))
	assert_push_error_count(1)


func test_apply_tag_change_accepts_a_change_the_index_already_has() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	var tag_query: CattleIronQuery = CattleIronQuery.new(registry)
	var include: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS
	assert_eq(tag_query.require_all(PackedInt32Array([0]), include), OK)
	assert_eq(index._apply_tag_change(tag_set, 2, true), OK, "tag 2 is present")
	assert_eq(index._apply_tag_change(tag_set, 2, true), OK, "applying it again changes nothing")
	assert_eq(index._apply_tag_change(tag_set, 3, false), OK, "tag 3 is absent")
	assert_eq(index.count(tag_query), 1)
	assert_push_error_count(0)


func test_apply_tag_change_refuses_a_state_the_set_does_not_have() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = _build_set(registry, [2])
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	assert_eq(index._apply_tag_change(tag_set, 2, false), ERR_INVALID_PARAMETER, "is present")
	assert_eq(index._apply_tag_change(tag_set, 3, true), ERR_INVALID_PARAMETER, "is absent")
	assert_push_error_count(2)


func test_apply_tag_change_refuses_a_tag_outside_the_registry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var object: RefCounted = RefCounted.new()
	_register(index, object, tag_set)
	assert_eq(index._apply_tag_change(tag_set, -1, false), ERR_INVALID_PARAMETER, "negative")
	assert_eq(index._apply_tag_change(tag_set, 6, false), ERR_INVALID_PARAMETER, "tag count")
	assert_push_error_count(2)


func test_apply_tag_change_refuses_a_null_tag_set_or_one_without_an_entry() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(index._apply_tag_change(null, 2, true), ERR_INVALID_PARAMETER, "null")
	assert_eq(index._apply_tag_change(tag_set, 2, false), ERR_INVALID_PARAMETER, "no entry")
	assert_push_error_count(2)


func test_apply_tag_change_reports_once_when_several_parameters_are_wrong() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	assert_eq(index._apply_tag_change(null, -1, true), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_apply_tag_change_on_an_invalid_index_is_unconfigured_before_the_parameters() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_tree_paths())
	var invalid_index: CattleIronIndex = CattleIronIndex.new(null)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	assert_eq(invalid_index._apply_tag_change(null, -1, true), ERR_UNCONFIGURED)
	assert_eq(invalid_index._apply_tag_change(tag_set, 2, true), ERR_UNCONFIGURED)
	assert_push_error_count(3, "the index's constructor and the two refused calls")
