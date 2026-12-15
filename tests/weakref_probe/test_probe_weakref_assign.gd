## Probe: whether assigning the Variant from WeakRef.get_ref() to a typed variable, after an
## is check, compiles with no warning (every warning is an error in this project).
extends GutTest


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


func test_assign_after_is_check_for_a_ref_counted_target() -> void:
	var target: CattleIronIndex = CattleIronIndex.new(_build_registry())
	var reference: WeakRef = weakref(target)
	var held: Variant = reference.get_ref()
	var found: CattleIronIndex = null
	if held is CattleIronIndex:
		found = held
	assert_same(found, target, "the typed variable holds the target")


func test_assign_after_is_check_for_a_node_target() -> void:
	var target: Node = Node.new()
	var reference: WeakRef = weakref(target)
	var held: Variant = reference.get_ref()
	var found: Node = null
	if held is Node:
		found = held
	assert_same(found, target, "the typed variable holds the target")
	target.free()


func test_assign_declared_inside_the_is_branch() -> void:
	var target: CattleIronIndex = CattleIronIndex.new(_build_registry())
	var reference: WeakRef = weakref(target)
	var held: Variant = reference.get_ref()
	if held is CattleIronIndex:
		var inner: CattleIronIndex = held
		assert_same(inner, target, "declared and assigned inside the branch")
	else:
		fail_test("the is check failed for a live target")


func test_is_check_is_false_for_a_freed_target() -> void:
	var target: CattleIronIndex = CattleIronIndex.new(_build_registry())
	var reference: WeakRef = weakref(target)
	target = null
	var held: Variant = reference.get_ref()
	assert_false(held is CattleIronIndex, "a freed target fails the is check")
