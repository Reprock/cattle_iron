## Probe: whether setting an array slot to null frees its object right away after the object
## was used in different ways in the same function. Each test ends by asking a WeakRef.
extends GutTest


func _consume(object: Object) -> int:
	return object.get_instance_id()


func _build_registry() -> CattleIronRegistry:
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	library.paths = [&"a"]
	var libraries: Array[CattleIronTagLibrary] = [library]
	var config: CattleIronConfig = CattleIronConfig.new()
	config.libraries = libraries
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var load_error: Error = registry.load_config(config)
	if load_error != OK:
		fail_test("probe setup: registry did not load, error " + error_string(load_error))
	return registry


func test_slot_freed_after_it_was_passed_as_an_argument() -> void:
	var pool: Array[RefCounted] = [RefCounted.new()]
	var reference: WeakRef = weakref(pool[0])
	var _passed_id: int = _consume(pool[0])
	pool[0] = null
	assert_false(reference.get_ref() is Object, "the object was freed")


func test_slot_freed_after_a_method_was_called_on_the_element() -> void:
	var pool: Array[RefCounted] = [RefCounted.new()]
	var reference: WeakRef = weakref(pool[0])
	var _called_id: int = pool[0].get_instance_id()
	pool[0] = null
	assert_false(reference.get_ref() is Object, "the object was freed")


func test_slot_freed_after_it_was_read_in_an_and_condition() -> void:
	var pool: Array[RefCounted] = [RefCounted.new()]
	var reference: WeakRef = weakref(pool[0])
	var known_id: int = pool[0].get_instance_id()
	var same_id: bool = pool[0] != null and pool[0].get_instance_id() == known_id
	pool[0] = null
	assert_true(same_id)
	assert_false(reference.get_ref() is Object, "the object was freed")


func test_slot_freed_after_it_was_registered_in_an_index() -> void:
	var registry: CattleIronRegistry = _build_registry()
	var index: CattleIronIndex = CattleIronIndex.new(registry)
	var tag_set: CattleIronTagSet = CattleIronTagSet.new(registry)
	var pool: Array[RefCounted] = [RefCounted.new()]
	var reference: WeakRef = weakref(pool[0])
	assert_eq(index.register(pool[0], tag_set), OK)
	pool[0] = null
	assert_false(reference.get_ref() is Object, "the object was freed")
