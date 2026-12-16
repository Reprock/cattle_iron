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
const _MAX_SEGMENTS: int = 8
const _MAX_PATH_LENGTH: int = 64
const _NETWORK_ENTRY_SIZE: int = 4
const _CODE_DOT: int = 46
const _CODE_UNDERSCORE: int = 95
const _CODE_ZERO: int = 48
const _CODE_NINE: int = 57
const _CODE_LOWER_A: int = 97
const _CODE_LOWER_Z: int = 122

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


## The present tags as a dictionary from tag path to count, for saving. Creates a dictionary:
## not for every-frame use. Returns an empty dictionary when the call is refused.
## Complexity: O(p), p being the number of present tags.
func to_save_data() -> Dictionary[StringName, int]:
	var data: Dictionary[StringName, int] = {}
	if _check_usable("to_save_data") != OK:
		return data
	for tag: int in _counts:
		data[_registry.get_path(tag)] = _counts[tag]
	return data


## Loads [param data], a dictionary from tag path to count, into an empty set. Everything is
## checked before anything is applied: path format, count between 1 and 65,535, then each path
## resolved by the registry (live, migrated or retired; retired paths are dropped silently,
## unknown paths are reported once each). Entries that end on the same live path add their
## counts; a total above 65,535 is invalid. Empty data is valid and leaves the set empty.
## Follows the change notification order: the set is updated, then indexes, then
## [signal changed] once per present tag in ascending order. Returns [constant OK], or
## [constant ERR_UNAVAILABLE] (another thread), [constant ERR_UNCONFIGURED] (invalid set),
## [constant ERR_BUSY] (called from a [signal changed] listener),
## [constant ERR_ALREADY_EXISTS] (the set is not empty) or [constant ERR_INVALID_DATA].
## Complexity: O(d log d + d * depth * (1 + i)), d being the entries and i the attached indexes.
func load_save_data(data: Dictionary[StringName, int]) -> Error:
	var gate: Error = _check_loadable("load_save_data")
	if gate != OK:
		return gate
	var is_format_valid: bool = true
	for path: StringName in data:
		if not _is_path_well_formed(path):
			push_error("CattleIronTagSet.load_save_data: malformed path '%s'." % path)
			is_format_valid = false
		elif data[path] < 1 or data[path] > _MAX_COUNT:
			push_error("CattleIronTagSet.load_save_data: the count %d of '%s' is outside 1 to %d."
					% [data[path], path, _MAX_COUNT])
			is_format_valid = false
	if not is_format_valid:
		return ERR_INVALID_DATA
	var totals: Dictionary[int, int] = {}
	var is_resolved: bool = true
	for path: StringName in data:
		var number: int = -1
		if _registry.has_path(path):
			number = _registry.resolve(path)
		elif _registry.has_migration(path):
			number = _registry.resolve(_registry.migrate(path))
		elif _registry.is_retired(path):
			continue
		else:
			push_error("CattleIronTagSet.load_save_data: unknown path '%s'." % path)
			is_resolved = false
			continue
		totals[number] = (totals[number] if totals.has(number) else 0) + data[path]
	if not is_resolved:
		return ERR_INVALID_DATA
	var numbers: Array[int] = []
	for number: int in totals:
		numbers.append(number)
	numbers.sort()
	var is_within_limit: bool = true
	for number: int in numbers:
		if totals[number] > _MAX_COUNT:
			push_error("CattleIronTagSet.load_save_data: the total of '%s' is %d, above %d."
					% [_registry.get_path(number), totals[number], _MAX_COUNT])
			is_within_limit = false
	if not is_within_limit:
		return ERR_INVALID_DATA
	_apply_loaded(numbers, totals)
	return OK


## The present tags as bytes, for sending. For each present tag in ascending number order:
## the tag number then the count, each an unsigned 16-bit integer, little-endian, with no
## header. Returns an empty array when the call is refused. Complexity: O(p log p).
func to_network_data() -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	if _check_usable("to_network_data") != OK:
		return bytes
	var present: Array[int] = _sorted_present_tags()
	var resize_error: Error = bytes.resize(present.size() * _NETWORK_ENTRY_SIZE) as Error
	if resize_error != OK:
		push_error("CattleIronTagSet.to_network_data: could not resize the output array.")
		return PackedByteArray()
	var offset: int = 0
	for tag: int in present:
		var count: int = _counts[tag]
		bytes[offset] = tag & 255
		bytes[offset + 1] = (tag >> 8) & 255
		bytes[offset + 2] = count & 255
		bytes[offset + 3] = (count >> 8) & 255
		offset += _NETWORK_ENTRY_SIZE
	return bytes


## Loads [param data], bytes written by [method to_network_data], into an empty set. The data
## is untrusted. Before anything is applied, the length must be a multiple of 4, every tag
## number in range, numbers strictly ascending and every count at least 1; the first failure
## is reported once. Empty data is valid and leaves the set empty. Follows the change
## notification order. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another thread),
## [constant ERR_UNCONFIGURED] (invalid set), [constant ERR_BUSY] (called from a
## [signal changed] listener), [constant ERR_ALREADY_EXISTS] (the set is not empty) or
## [constant ERR_INVALID_DATA]. Complexity: O(d * depth * (1 + i)), d being the entries and i
## the attached indexes.
func load_network_data(data: PackedByteArray) -> Error:
	var gate: Error = _check_loadable("load_network_data")
	if gate != OK:
		return gate
	if data.size() % _NETWORK_ENTRY_SIZE != 0:
		push_error("CattleIronTagSet.load_network_data: the length %d is not a multiple of %d."
				% [data.size(), _NETWORK_ENTRY_SIZE])
		return ERR_INVALID_DATA
	var entry_count: int = floori(float(data.size()) / float(_NETWORK_ENTRY_SIZE))
	var numbers: Array[int] = []
	var loaded: Dictionary[int, int] = {}
	var previous: int = -1
	for entry: int in entry_count:
		var offset: int = entry * _NETWORK_ENTRY_SIZE
		var number: int = data[offset] | (data[offset + 1] << 8)
		var count: int = data[offset + 2] | (data[offset + 3] << 8)
		if number >= _tag_count:
			push_error("CattleIronTagSet.load_network_data: tag %d at entry %d is out of range "
					% [number, entry] + "(0 to %d)." % (_tag_count - 1))
			return ERR_INVALID_DATA
		if number <= previous:
			push_error("CattleIronTagSet.load_network_data: tag %d at entry %d does not follow "
					% [number, entry] + "tag %d in ascending order." % previous)
			return ERR_INVALID_DATA
		if count < 1:
			push_error("CattleIronTagSet.load_network_data: tag %d at entry %d has count 0."
					% [number, entry])
			return ERR_INVALID_DATA
		numbers.append(number)
		loaded[number] = count
		previous = number
	_apply_loaded(numbers, loaded)
	return OK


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


func _check_loadable(function_name: String) -> Error:
	var gate: Error = _check_mutable(function_name)
	if gate != OK:
		return gate
	if not _counts.is_empty():
		push_error("CattleIronTagSet.%s: the tag set is not empty." % function_name)
		return ERR_ALREADY_EXISTS
	return OK


func _is_path_well_formed(path: StringName) -> bool:
	var text: String = String(path)
	var length: int = text.length()
	if length == 0 or length > _MAX_PATH_LENGTH:
		return false
	var segment_count: int = 1
	var segment_length: int = 0
	var last_was_underscore: bool = false
	for index: int in length:
		var code: int = text.unicode_at(index)
		if code == _CODE_DOT:
			if segment_length == 0 or last_was_underscore:
				return false
			segment_count += 1
			segment_length = 0
			last_was_underscore = false
			continue
		var is_letter: bool = code >= _CODE_LOWER_A and code <= _CODE_LOWER_Z
		var is_digit: bool = code >= _CODE_ZERO and code <= _CODE_NINE
		if code == _CODE_UNDERSCORE:
			if segment_length == 0 or last_was_underscore:
				return false
			last_was_underscore = true
		elif is_letter:
			last_was_underscore = false
		elif is_digit and segment_length > 0:
			last_was_underscore = false
		else:
			return false
		segment_length += 1
	if segment_length == 0 or last_was_underscore:
		return false
	return segment_count <= _MAX_SEGMENTS


func _apply_loaded(numbers: Array[int], loaded: Dictionary[int, int]) -> void:
	for number: int in numbers:
		_counts[number] = loaded[number]
		_adjust_subtree(number, 1)
	for number: int in numbers:
		_notify_indexes(number, true)
	_busy = true
	for number: int in numbers:
		changed.emit(number, true)
	_busy = false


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
