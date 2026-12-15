## Probe: whether WeakRef.get_ref() returns null after its target is freed, for a RefCounted
## and for a Node.
extends GutTest


func test_get_ref_is_null_after_a_ref_counted_is_freed() -> void:
	var target: RefCounted = RefCounted.new()
	var reference: WeakRef = weakref(target)
	assert_true(reference.get_ref() is Object, "alive before")
	target = null
	assert_false(reference.get_ref() is Object, "null after")


func test_get_ref_is_null_after_a_node_is_freed() -> void:
	var target: Node = Node.new()
	var reference: WeakRef = weakref(target)
	assert_true(reference.get_ref() is Object, "alive before")
	target.free()
	assert_false(reference.get_ref() is Object, "null after free()")


func test_get_ref_is_null_after_a_node_is_queue_freed() -> void:
	var target: Node = Node.new()
	var reference: WeakRef = weakref(target)
	target.queue_free()
	assert_true(reference.get_ref() is Object, "still alive until the end of the frame")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(reference.get_ref() is Object, "null after the frame")
