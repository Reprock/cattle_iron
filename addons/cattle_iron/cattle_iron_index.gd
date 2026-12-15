class_name CattleIronIndex
extends RefCounted
## Registered objects, queryable by tag.
##
## An entry is an object plus its tag set, added with [method register]. The index holds the
## object weakly, so it never keeps the object alive, and the tag set strongly. Results are
## objects in registration order. An object registered with several tag sets appears once per
## matching entry.
##
## An entry whose object has been freed is dead. Dead entries are skipped and removed as the
## functions meet them.
##
## Indexes are main thread only, except [method is_valid]. An index created with a null or
## unloaded registry, or on another thread, is invalid: [method is_valid] returns
## [code]false[/code] and every other function is refused.
##
## Invalid input is reported with [method @GlobalScope.push_error], naming the function and
## the problem. [method query], [method count], [method get_all] and [method get_entry_count]
## create no objects.

const _MAX_DEPTH: int = 8
const _INCLUDE: CattleIronTagSet.Match = CattleIronTagSet.Match.INCLUDE_DESCENDANTS

var _registry: CattleIronRegistry = null
var _valid: bool = false
var _tag_count: int = 0
var _next_number: int = 0
var _entries: Dictionary[CattleIronTagSet, _Entry] = {}
var _by_number: Dictionary[int, _Entry] = {}
var _exact_sets: Array[_EntrySet] = []
var _descendant_sets: Array[_EntrySet] = []
var _scratch_present: PackedInt32Array = PackedInt32Array()
var _scratch_numbers: Array[int] = []
var _scratch_seen: Dictionary[int, bool] = {}
var _scratch_dead: Array[_Entry] = []


## Creates an index for [param registry], which must be loaded. Main thread only. A null or
## unloaded registry, or another thread, is reported and leaves the index invalid.
func _init(registry: CattleIronRegistry) -> void:
	if not _is_main_thread():
		push_error("CattleIronIndex._init: called from another thread.")
		return
	if registry == null:
		push_error("CattleIronIndex._init: registry is null.")
		return
	if not registry.is_valid():
		push_error("CattleIronIndex._init: the registry is not loaded.")
		return
	_registry = registry
	_tag_count = registry.get_tag_count()
	for _tag: int in _tag_count:
		_exact_sets.append(_EntrySet.new())
		_descendant_sets.append(_EntrySet.new())
	_valid = true


## Whether the index was created correctly. Safe from any thread and never reports.
## Complexity: O(1).
func is_valid() -> bool:
	return _valid


## The registry the index was created with, or null when the call is refused.
## Complexity: O(1).
func get_registry() -> CattleIronRegistry:
	if _check_usable("get_registry") != OK:
		return null
	return _registry


## Adds an entry for [param object] and [param tag_set], and attaches the index to the tag
## set. A dead entry of the same tag set is removed first. The new entry gets a new
## registration number. The caller checks that [param object] is not freed: the engine rejects
## a freed object before this function runs. Returns [constant OK], or
## [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED] (invalid index),
## [constant ERR_INVALID_PARAMETER] (null object, null or invalid tag set, tag set of another
## registry) or [constant ERR_ALREADY_EXISTS] (the tag set has a live entry).
## Complexity: O(p * depth + d * P * depth).
func register(object: Object, tag_set: CattleIronTagSet) -> Error:
	var gate: Error = _check_usable("register")
	if gate != OK:
		return gate
	if object == null:
		push_error("CattleIronIndex.register: object is null.")
		return ERR_INVALID_PARAMETER
	if not _is_tag_set_usable("register", tag_set):
		return ERR_INVALID_PARAMETER
	if _entries.has(tag_set):
		var existing: _Entry = _entries[tag_set]
		if _is_alive(existing):
			push_error("CattleIronIndex.register: the tag set already has an entry.")
			return ERR_ALREADY_EXISTS
		var remove_error: Error = _remove_entry(existing)
		if remove_error != OK:
			return remove_error
	var entry: _Entry = _Entry.new()
	entry.object_ref = weakref(object)
	entry.tag_set = tag_set
	entry.number = _next_number
	_next_number += 1
	_entries[tag_set] = entry
	_by_number[entry.number] = entry
	var present_error: Error = tag_set._get_present_tags(_scratch_present)
	if present_error != OK:
		_forget_entry(entry)
		return present_error
	for tag: int in _scratch_present:
		_apply_rule(entry, tag, true)
	var attach_error: Error = tag_set._attach_index(self)
	if attach_error != OK:
		_remove_from_sets(entry)
		_forget_entry(entry)
		return attach_error
	return OK


## Removes the entry of [param tag_set], live or dead, and detaches the index from the tag
## set. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another thread),
## [constant ERR_UNCONFIGURED] (invalid index), [constant ERR_INVALID_PARAMETER] (null tag set)
## or [constant ERR_DOES_NOT_EXIST] (no entry for the tag set). Complexity: O(p * depth).
func unregister(tag_set: CattleIronTagSet) -> Error:
	var gate: Error = _check_usable("unregister")
	if gate != OK:
		return gate
	if tag_set == null:
		push_error("CattleIronIndex.unregister: tag_set is null.")
		return ERR_INVALID_PARAMETER
	if not _entries.has(tag_set):
		push_error("CattleIronIndex.unregister: the tag set has no entry.")
		return ERR_DOES_NOT_EXIST
	return _remove_entry(_entries[tag_set])


## Whether [param tag_set] has a live entry. A tag set without an entry is not an error.
## Returns false when the call is refused. Complexity: O(1) average.
func is_registered(tag_set: CattleIronTagSet) -> bool:
	if _check_usable("is_registered") != OK:
		return false
	if tag_set == null:
		push_error("CattleIronIndex.is_registered: tag_set is null.")
		return false
	if not _entries.has(tag_set):
		return false
	return _is_alive(_entries[tag_set])


## Fills [param results] with the live objects whose entries match [param tag_query], in
## registration order. The array is cleared first, in every outcome. Removes the dead entries
## it meets among its candidates. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another
## thread), [constant ERR_UNCONFIGURED] (invalid index) or [constant ERR_INVALID_PARAMETER]
## (null, invalid or empty query, query of another registry, or null results array).
## Creates no objects. Complexity: O(s + s * L + k log k + d * P * depth).
func query(tag_query: CattleIronQuery, results: Array[Object]) -> Error:
	if results != null:
		results.clear()
	var gate: Error = _check_usable("query")
	if gate != OK:
		return gate
	if not _is_query_usable("query", tag_query):
		return ERR_INVALID_PARAMETER
	if results == null:
		push_error("CattleIronIndex.query: results is null.")
		return ERR_INVALID_PARAMETER
	_collect_matches(tag_query)
	_scratch_numbers.sort()
	for number: int in _scratch_numbers:
		var object: Object = _get_object(_by_number[number])
		if object != null:
			results.append(object)
	return OK


## The number of live entries that match [param tag_query], or 0 when the call is refused.
## Removes the dead entries it meets among its candidates. Creates no objects.
## Complexity: O(s + s * L + d * P * depth).
func count(tag_query: CattleIronQuery) -> int:
	if _check_usable("count") != OK:
		return 0
	if not _is_query_usable("count", tag_query):
		return 0
	_collect_matches(tag_query)
	return _scratch_numbers.size()


## Fills [param results] with the object of every live entry, in registration order. The array
## is cleared first, in every outcome. Removes every dead entry. Returns [constant OK], or
## [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED] (invalid index) or
## [constant ERR_INVALID_PARAMETER] (null results array). Creates no objects.
## Complexity: O(e + d * P * depth).
func get_all(results: Array[Object]) -> Error:
	if results != null:
		results.clear()
	var gate: Error = _check_usable("get_all")
	if gate != OK:
		return gate
	if results == null:
		push_error("CattleIronIndex.get_all: results is null.")
		return ERR_INVALID_PARAMETER
	_scratch_dead.clear()
	for tag_set: CattleIronTagSet in _entries:
		var entry: _Entry = _entries[tag_set]
		var object: Object = _get_object(entry)
		if object == null:
			_scratch_dead.append(entry)
		else:
			results.append(object)
	_remove_dead_entries()
	return OK


## The number of live entries, or 0 when the call is refused. Removes every dead entry.
## Creates no objects. Complexity: O(e + d * P * depth).
func get_entry_count() -> int:
	if _check_usable("get_entry_count") != OK:
		return 0
	_scratch_dead.clear()
	for tag_set: CattleIronTagSet in _entries:
		var entry: _Entry = _entries[tag_set]
		if not _is_alive(entry):
			_scratch_dead.append(entry)
	_remove_dead_entries()
	return _entries.size()


## Whether the index has an entry for [param tag_set], live or dead. A missing entry is not
## an error: the function is silent about it. Returns false when [param tag_set] is null
## (reported) or the call is refused. Used by tag sets. Complexity: O(1) average.
func _has_entry(tag_set: CattleIronTagSet) -> bool:
	if _check_usable("_has_entry") != OK:
		return false
	if tag_set == null:
		push_error("CattleIronIndex._has_entry: tag_set is null.")
		return false
	return _entries.has(tag_set)


## Applies the membership rule to [param tag] and its ancestors for the entry of
## [param tag_set]. Used by tag sets when a tag becomes present or absent. Returns
## [constant OK], or [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED]
## (invalid index) or [constant ERR_INVALID_PARAMETER] (null tag set, no entry for it, tag out
## of range, or [param present] differs from whether the tag set holds the tag).
## Complexity: O(depth) average.
func _apply_tag_change(tag_set: CattleIronTagSet, tag: int, present: bool) -> Error:
	var gate: Error = _check_usable("_apply_tag_change")
	if gate != OK:
		return gate
	if tag_set == null:
		push_error("CattleIronIndex._apply_tag_change: tag_set is null.")
		return ERR_INVALID_PARAMETER
	if not _entries.has(tag_set):
		push_error("CattleIronIndex._apply_tag_change: the tag set has no entry.")
		return ERR_INVALID_PARAMETER
	if tag < 0 or tag >= _tag_count:
		push_error("CattleIronIndex._apply_tag_change: tag %d is out of range (0 to %d)."
				% [tag, _tag_count - 1])
		return ERR_INVALID_PARAMETER
	if present != tag_set.has(tag, CattleIronTagSet.Match.EXACT):
		push_error("CattleIronIndex._apply_tag_change: present is %s but the tag set differs."
				% str(present))
		return ERR_INVALID_PARAMETER
	_apply_rule(_entries[tag_set], tag, present)
	return OK


func _is_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


func _check_usable(function_name: String) -> Error:
	if not _is_main_thread():
		push_error("CattleIronIndex.%s: called from another thread." % function_name)
		return ERR_UNAVAILABLE
	if not _valid:
		push_error("CattleIronIndex.%s: the index is not valid." % function_name)
		return ERR_UNCONFIGURED
	return OK


func _is_tag_set_usable(function_name: String, tag_set: CattleIronTagSet) -> bool:
	if tag_set == null:
		push_error("CattleIronIndex.%s: tag_set is null." % function_name)
		return false
	if not tag_set.is_valid():
		push_error("CattleIronIndex.%s: the tag set is not valid." % function_name)
		return false
	if tag_set.get_registry() != _registry:
		push_error("CattleIronIndex.%s: the tag set uses another registry." % function_name)
		return false
	return true


func _is_query_usable(function_name: String, tag_query: CattleIronQuery) -> bool:
	if tag_query == null:
		push_error("CattleIronIndex.%s: tag_query is null." % function_name)
		return false
	if not tag_query.is_valid():
		push_error("CattleIronIndex.%s: the query is not valid." % function_name)
		return false
	if tag_query.is_empty():
		push_error("CattleIronIndex.%s: the query has no conditions." % function_name)
		return false
	if tag_query.get_registry() != _registry:
		push_error("CattleIronIndex.%s: the query uses another registry." % function_name)
		return false
	return true


func _is_alive(entry: _Entry) -> bool:
	return entry.object_ref.get_ref() is Object


func _get_object(entry: _Entry) -> Object:
	var held: Variant = entry.object_ref.get_ref()
	if held is Object:
		var found: Object = held
		return found
	return null


func _get_set(tag: int, match_mode: CattleIronTagSet.Match) -> _EntrySet:
	if match_mode == CattleIronTagSet.Match.EXACT:
		return _exact_sets[tag]
	return _descendant_sets[tag]


func _set_member(entry_set: _EntrySet, entry: _Entry, is_member: bool) -> void:
	if is_member:
		entry_set.members[entry.number] = entry
	else:
		var _was_erased: bool = entry_set.members.erase(entry.number)


func _apply_rule(entry: _Entry, tag: int, present: bool) -> void:
	_set_member(_exact_sets[tag], entry, present)
	var current: int = tag
	for _level: int in _MAX_DEPTH:
		if current < 0:
			return
		var includes: bool = entry.tag_set.has(current, _INCLUDE)
		_set_member(_descendant_sets[current], entry, includes)
		current = _registry.get_parent(current)
	if current >= 0:
		push_error("CattleIronIndex._apply_rule: tag %d is deeper than %d levels."
				% [tag, _MAX_DEPTH])


func _remove_from_sets(entry: _Entry) -> void:
	var present_error: Error = entry.tag_set._get_present_tags(_scratch_present)
	if present_error != OK:
		push_error("CattleIronIndex._remove_from_sets: could not read the present tags: %s"
				% error_string(present_error))
		return
	for tag: int in _scratch_present:
		_set_member(_exact_sets[tag], entry, false)
		var current: int = tag
		for _level: int in _MAX_DEPTH:
			if current < 0:
				break
			_set_member(_descendant_sets[current], entry, false)
			current = _registry.get_parent(current)


func _forget_entry(entry: _Entry) -> void:
	var _was_erased: bool = _entries.erase(entry.tag_set)
	var _was_number_erased: bool = _by_number.erase(entry.number)


func _remove_entry(entry: _Entry) -> Error:
	_remove_from_sets(entry)
	_forget_entry(entry)
	var detach_error: Error = entry.tag_set._detach_index(self)
	if detach_error != OK:
		push_error("CattleIronIndex._remove_entry: could not detach from the tag set: %s"
				% error_string(detach_error))
	return detach_error


func _remove_dead_entries() -> void:
	for entry: _Entry in _scratch_dead:
		var _detach_error: Error = _remove_entry(entry)
	_scratch_dead.clear()


func _get_candidate_size(tag_query: CattleIronQuery, position: int) -> int:
	var condition_type: CattleIronQuery.Condition = tag_query._get_condition_type(position)
	var match_mode: CattleIronTagSet.Match = tag_query._get_condition_match_mode(position)
	var tags: PackedInt32Array = tag_query._get_condition_tags(position)
	var total: int = 0
	var smallest: int = -1
	for tag: int in tags:
		var size: int = _get_set(tag, match_mode).members.size()
		total += size
		if smallest < 0 or size < smallest:
			smallest = size
	if condition_type == CattleIronQuery.Condition.REQUIRE_ALL:
		return smallest
	return total


func _consider(entry: _Entry, tag_query: CattleIronQuery) -> void:
	if not _is_alive(entry):
		_scratch_dead.append(entry)
		return
	if tag_query._matches(entry.tag_set):
		_scratch_numbers.append(entry.number)


func _collect_from_all(tag_query: CattleIronQuery) -> void:
	for tag_set: CattleIronTagSet in _entries:
		_consider(_entries[tag_set], tag_query)


func _collect_from_condition(tag_query: CattleIronQuery, position: int) -> void:
	var condition_type: CattleIronQuery.Condition = tag_query._get_condition_type(position)
	var match_mode: CattleIronTagSet.Match = tag_query._get_condition_match_mode(position)
	var tags: PackedInt32Array = tag_query._get_condition_tags(position)
	if condition_type == CattleIronQuery.Condition.REQUIRE_ALL:
		var smallest_set: _EntrySet = null
		for tag: int in tags:
			var candidate_set: _EntrySet = _get_set(tag, match_mode)
			if smallest_set == null:
				smallest_set = candidate_set
			elif candidate_set.members.size() < smallest_set.members.size():
				smallest_set = candidate_set
		if smallest_set == null:
			push_error("CattleIronIndex._collect_from_condition: the condition has no tags.")
			return
		for number: int in smallest_set.members:
			_consider(smallest_set.members[number], tag_query)
		return
	for tag: int in tags:
		var union_set: _EntrySet = _get_set(tag, match_mode)
		for number: int in union_set.members:
			if _scratch_seen.has(number):
				continue
			_scratch_seen[number] = true
			_consider(union_set.members[number], tag_query)


func _collect_matches(tag_query: CattleIronQuery) -> void:
	_scratch_numbers.clear()
	_scratch_seen.clear()
	_scratch_dead.clear()
	var best_position: int = -1
	var best_size: int = 0
	for position: int in tag_query._get_condition_count():
		if tag_query._get_condition_type(position) == CattleIronQuery.Condition.EXCLUDE:
			continue
		var size: int = _get_candidate_size(tag_query, position)
		if best_position < 0 or size < best_size:
			best_position = position
			best_size = size
	if best_position < 0:
		_collect_from_all(tag_query)
	else:
		_collect_from_condition(tag_query, best_position)
	_remove_dead_entries()


class _Entry extends RefCounted:
	var object_ref: WeakRef = null
	var tag_set: CattleIronTagSet = null
	var number: int = 0


class _EntrySet extends RefCounted:
	var members: Dictionary[int, _Entry] = {}
