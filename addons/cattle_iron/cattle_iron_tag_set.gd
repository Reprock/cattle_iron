class_name CattleIronTagSet
extends RefCounted
## A counted set of tags on an object.
##
## Tags are numbers from a loaded [CattleIronRegistry]. Each tag has a count from 0 to 65,535
## and is present while its count is above 0. Checks can match the tag itself or the tag and
## everything below it.
##
## Tag sets are main thread only, except [method is_valid]. A set created with a null or
## unloaded registry, or on another thread, is invalid: [method is_valid] returns
## [code]false[/code] and every other function is refused.
##
## Invalid input is reported with [method @GlobalScope.push_error], naming the function and
## the problem. Storage is sparse: it grows with the tags the set holds, not with the size of
## the registry.

## Emitted when [param tag] becomes present or absent. Not emitted for count changes that
## leave the tag present. The set and its contents are already final when listeners run. While
## listeners run, calls that change the set return [constant ERR_BUSY].
signal changed(tag: int, present: bool)

## How a check compares a tag with the tags in the set.
enum Match {
	## The tag itself.
	EXACT,
	## The tag or any tag below it.
	INCLUDE_DESCENDANTS,
}

const _MAX_COUNT: int = 65535
const _MAX_DEPTH: int = 8

var _registry: CattleIronRegistry = null
var _valid: bool = false
var _tag_count: int = 0
var _counts: Dictionary[int, int] = {}
var _subtree: Dictionary[int, int] = {}
var _busy: bool = false
var _indexes: Array[WeakRef] = []


## Creates a tag set for [param registry], which must be loaded. Main thread only. A null or
## unloaded registry, or another thread, is reported and leaves the set invalid.
func _init(registry: CattleIronRegistry) -> void:
	if not _is_main_thread():
		push_error("CattleIronTagSet._init: called from another thread.")
		return
	if registry == null:
		push_error("CattleIronTagSet._init: registry is null.")
		return
	if not registry.is_valid():
		push_error("CattleIronTagSet._init: the registry is not loaded.")
		return
	_registry = registry
	_tag_count = registry.get_tag_count()
	_valid = true


## Whether the set was created correctly. Safe from any thread and never reports.
## Complexity: O(1).
func is_valid() -> bool:
	return _valid


## The registry the set was created with, or null when the set is invalid or the call is
## refused. Complexity: O(1).
func get_registry() -> CattleIronRegistry:
	if _check_usable("get_registry") != OK:
		return null
	return _registry


## Adds one to the count of [param tag]. Emits [signal changed] when the tag becomes present.
## Returns [constant OK], or [constant ERR_UNAVAILABLE] (another thread),
## [constant ERR_UNCONFIGURED] (invalid set), [constant ERR_BUSY] (called from a [signal changed]
## listener), [constant ERR_INVALID_PARAMETER] (tag out of range) or
## [constant ERR_PARAMETER_RANGE_ERROR] (count already 65,535).
## Complexity: O(depth).
func add(tag: int) -> Error:
	var gate: Error = _check_mutable("add")
	if gate != OK:
		return gate
	if not _is_tag_in_range("add", tag):
		return ERR_INVALID_PARAMETER
	var count: int = _counts[tag] if _counts.has(tag) else 0
	if count >= _MAX_COUNT:
		push_error("CattleIronTagSet.add: the count of tag %d is already %d."
				% [tag, _MAX_COUNT])
		return ERR_PARAMETER_RANGE_ERROR
	_counts[tag] = count + 1
	if count == 0:
		_adjust_subtree(tag, 1)
		_notify_indexes(tag, true)
		_emit_one(tag, true)
	return OK


## Subtracts one from the count of [param tag]. Emits [signal changed] when the tag becomes
## absent. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another thread),
## [constant ERR_UNCONFIGURED] (invalid set), [constant ERR_BUSY] (called from a [signal changed]
## listener), [constant ERR_INVALID_PARAMETER] (tag out of range) or
## [constant ERR_DOES_NOT_EXIST] (tag not present).
## Complexity: O(depth).
func remove(tag: int) -> Error:
	var gate: Error = _check_mutable("remove")
	if gate != OK:
		return gate
	if not _is_tag_in_range("remove", tag):
		return ERR_INVALID_PARAMETER
	if not _counts.has(tag):
		push_error("CattleIronTagSet.remove: tag %d is not present." % tag)
		return ERR_DOES_NOT_EXIST
	var count: int = _counts[tag] - 1
	if count > 0:
		_counts[tag] = count
		return OK
	var _was_erased: bool = _counts.erase(tag)
	_adjust_subtree(tag, -1)
	_notify_indexes(tag, false)
	_emit_one(tag, false)
	return OK


## Removes every tag, then emits [signal changed] once for each tag that was present, in
## ascending tag order. An empty set returns [constant OK] and emits nothing. Returns
## [constant OK], or [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED]
## (invalid set) or [constant ERR_BUSY] (called from a [signal changed] listener).
## Complexity: O(p log p + p), p being the number of present tags.
func clear() -> Error:
	var gate: Error = _check_mutable("clear")
	if gate != OK:
		return gate
	if _counts.is_empty():
		return OK
	var present: Array[int] = _sorted_present_tags()
	_counts.clear()
	_subtree.clear()
	for tag: int in present:
		_notify_indexes(tag, false)
	_busy = true
	for tag: int in present:
		changed.emit(tag, false)
	_busy = false
	return OK


## The count of [param tag], or 0 when the tag is out of range or the call is refused.
## Complexity: O(1) average.
func get_count(tag: int) -> int:
	if _check_usable("get_count") != OK:
		return 0
	if not _is_tag_in_range("get_count", tag):
		return 0
	return _counts[tag] if _counts.has(tag) else 0


## Whether [param tag] is present, compared as [param match_mode] says. Returns false when the
## tag or the match mode is invalid or the call is refused. Complexity: O(1) average.
func has(tag: int, match_mode: Match) -> bool:
	if _check_usable("has") != OK:
		return false
	if not _is_tag_in_range("has", tag):
		return false
	if not _is_match_valid("has", match_mode):
		return false
	return _is_present(tag, match_mode)


## Whether every tag in [param tags] is present. Returns false when the list is empty, a tag
## is out of range, the match mode is invalid or the call is refused. Every listed tag is
## checked first. Duplicates have no effect. Complexity: O(l), l being the listed tags.
func has_all(tags: PackedInt32Array, match_mode: Match) -> bool:
	if _check_usable("has_all") != OK:
		return false
	if not _is_list_valid("has_all", tags, match_mode):
		return false
	for tag: int in tags:
		if not _is_present(tag, match_mode):
			return false
	return true


## Whether at least one tag in [param tags] is present. Rejects the same input as
## [method has_all]. Complexity: O(l), l being the listed tags.
func has_any(tags: PackedInt32Array, match_mode: Match) -> bool:
	if _check_usable("has_any") != OK:
		return false
	if not _is_list_valid("has_any", tags, match_mode):
		return false
	for tag: int in tags:
		if _is_present(tag, match_mode):
			return true
	return false


## Whether no tag in [param tags] is present. Returns false for the same invalid input as
## [method has_all]. Complexity: O(l), l being the listed tags.
func has_none(tags: PackedInt32Array, match_mode: Match) -> bool:
	if _check_usable("has_none") != OK:
		return false
	if not _is_list_valid("has_none", tags, match_mode):
		return false
	for tag: int in tags:
		if _is_present(tag, match_mode):
			return false
	return true


## The present tags, sorted by number. Creates an array: not for every-frame use. Returns an
## empty array when the call is refused. Complexity: O(p log p).
func get_tags() -> PackedInt32Array:
	if _check_usable("get_tags") != OK:
		return PackedInt32Array()
	return PackedInt32Array(_sorted_present_tags())


## Whether no tag is present. Returns true when the call is refused. Complexity: O(1).
func is_empty() -> bool:
	if _check_usable("is_empty") != OK:
		return true
	return _counts.is_empty()


## Fills [param out_tags] with the present tags, unsorted. Used by indexes. The array is
## cleared first, in every outcome. Returns [constant OK], or [constant ERR_UNAVAILABLE]
## (another thread), [constant ERR_UNCONFIGURED] (invalid set) or the error of resizing the
## array. Complexity: O(p).
func _get_present_tags(out_tags: PackedInt32Array) -> Error:
	out_tags.clear()
	var gate: Error = _check_usable("_get_present_tags")
	if gate != OK:
		return gate
	var resize_error: Error = out_tags.resize(_counts.size()) as Error
	if resize_error != OK:
		push_error("CattleIronTagSet._get_present_tags: could not resize the output array.")
		return resize_error
	var index: int = 0
	for tag: int in _counts:
		out_tags[index] = tag
		index += 1
	return OK


## Remembers [param index] weakly so that it is told about every tag change. Used by indexes
## when they register the set. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another
## thread), [constant ERR_UNCONFIGURED] (invalid set), [constant ERR_INVALID_PARAMETER]
## (null index, invalid index, index of another registry or index without a live entry for
## this set) or [constant ERR_ALREADY_EXISTS] (index already attached). Complexity: O(i).
func _attach_index(index: CattleIronIndex) -> Error:
	var gate: Error = _check_usable("_attach_index")
	if gate != OK:
		return gate
	if index == null:
		push_error("CattleIronTagSet._attach_index: index is null.")
		return ERR_INVALID_PARAMETER
	if not index.is_valid():
		push_error("CattleIronTagSet._attach_index: the index is not valid.")
		return ERR_INVALID_PARAMETER
	if index.get_registry() != _registry:
		push_error("CattleIronTagSet._attach_index: the index uses another registry.")
		return ERR_INVALID_PARAMETER
	if not index.is_registered(self):
		push_error("CattleIronTagSet._attach_index: the index has no live entry for the set.")
		return ERR_INVALID_PARAMETER
	if _find_index_position(index) >= 0:
		push_error("CattleIronTagSet._attach_index: the index is already attached.")
		return ERR_ALREADY_EXISTS
	_indexes.append(weakref(index))
	return OK


## Forgets [param index]. Used by indexes when they remove the entry of the set. Returns
## [constant OK], or [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED]
## (invalid set), [constant ERR_INVALID_PARAMETER] (null or invalid index, or the index still
## has an entry for this set) or [constant ERR_DOES_NOT_EXIST] (index not attached).
## Complexity: O(i).
func _detach_index(index: CattleIronIndex) -> Error:
	var gate: Error = _check_usable("_detach_index")
	if gate != OK:
		return gate
	if index == null:
		push_error("CattleIronTagSet._detach_index: index is null.")
		return ERR_INVALID_PARAMETER
	if not index.is_valid():
		push_error("CattleIronTagSet._detach_index: the index is not valid.")
		return ERR_INVALID_PARAMETER
	if index._has_entry(self):
		push_error("CattleIronTagSet._detach_index: the index still has an entry for the set.")
		return ERR_INVALID_PARAMETER
	var position: int = _find_index_position(index)
	if position < 0:
		push_error("CattleIronTagSet._detach_index: the index is not attached.")
		return ERR_DOES_NOT_EXIST
	_indexes.remove_at(position)
	return OK


func _is_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


func _check_usable(function_name: String) -> Error:
	if not _is_main_thread():
		push_error("CattleIronTagSet.%s: called from another thread." % function_name)
		return ERR_UNAVAILABLE
	if not _valid:
		push_error("CattleIronTagSet.%s: the tag set is not valid." % function_name)
		return ERR_UNCONFIGURED
	return OK


func _check_mutable(function_name: String) -> Error:
	var gate: Error = _check_usable(function_name)
	if gate != OK:
		return gate
	if _busy:
		push_error("CattleIronTagSet.%s: the tag set is emitting changed." % function_name)
		return ERR_BUSY
	return OK


func _is_tag_in_range(function_name: String, tag: int) -> bool:
	if tag >= 0 and tag < _tag_count:
		return true
	push_error("CattleIronTagSet.%s: tag %d is out of range (0 to %d)."
			% [function_name, tag, _tag_count - 1])
	return false


func _is_match_valid(function_name: String, match_mode: Match) -> bool:
	if match_mode == Match.EXACT or match_mode == Match.INCLUDE_DESCENDANTS:
		return true
	push_error("CattleIronTagSet.%s: invalid match mode %d." % [function_name, match_mode])
	return false


func _is_list_valid(function_name: String, tags: PackedInt32Array, match_mode: Match) -> bool:
	if tags.is_empty():
		push_error("CattleIronTagSet.%s: the tag list is empty." % function_name)
		return false
	for position: int in tags.size():
		var tag: int = tags[position]
		if tag < 0 or tag >= _tag_count:
			push_error("CattleIronTagSet.%s: tag %d at position %d is out of range (0 to %d)."
					% [function_name, tag, position, _tag_count - 1])
			return false
	return _is_match_valid(function_name, match_mode)


func _is_present(tag: int, match_mode: Match) -> bool:
	if match_mode == Match.EXACT:
		return _counts.has(tag)
	return _subtree.has(tag)


func _adjust_subtree(tag: int, delta: int) -> void:
	var current: int = tag
	for _level: int in _MAX_DEPTH:
		if current < 0:
			return
		var value: int = (_subtree[current] if _subtree.has(current) else 0) + delta
		if value > 0:
			_subtree[current] = value
		else:
			var _was_erased: bool = _subtree.erase(current)
		current = _registry.get_parent(current)
	if current >= 0:
		push_error("CattleIronTagSet._adjust_subtree: tag %d is deeper than %d levels."
				% [tag, _MAX_DEPTH])


func _sorted_present_tags() -> Array[int]:
	var present: Array[int] = []
	for tag: int in _counts:
		present.append(tag)
	present.sort()
	return present


func _find_index_position(index: CattleIronIndex) -> int:
	for position: int in _indexes.size():
		var held: Variant = _indexes[position].get_ref()
		if held is CattleIronIndex:
			var candidate: CattleIronIndex = held
			if candidate == index:
				return position
	return -1


func _notify_indexes(tag: int, present: bool) -> void:
	var has_dead: bool = false
	for weak_index: WeakRef in _indexes:
		var held: Variant = weak_index.get_ref()
		if not held is CattleIronIndex:
			has_dead = true
			continue
		var found: CattleIronIndex = held
		var update_error: Error = found._apply_tag_change(self, tag, present)
		if update_error != OK:
			push_error("CattleIronTagSet._notify_indexes: an index refused tag %d: %s"
					% [tag, error_string(update_error)])
	if not has_dead:
		return
	var total: int = _indexes.size()
	for reverse_position: int in total:
		var position: int = total - 1 - reverse_position
		if not _indexes[position].get_ref() is CattleIronIndex:
			_indexes.remove_at(position)


func _emit_one(tag: int, present: bool) -> void:
	_busy = true
	changed.emit(tag, present)
	_busy = false
