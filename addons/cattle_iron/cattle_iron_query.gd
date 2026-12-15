class_name CattleIronQuery
extends RefCounted
## A reusable combination of tag conditions.
##
## A query holds conditions that an entry must all satisfy: [method require_all] (every listed
## tag), [method require_any] (at least one listed tag) and [method exclude] (no listed tag).
## Each condition has a [enum CattleIronTagSet.Match] mode. Queries are built once at setup and
## reused. Each condition stores its own copy of the tag list.
##
## Queries are main thread only, except [method is_valid]. A query created with a null or
## unloaded registry, or on another thread, is invalid: [method is_valid] returns
## [code]false[/code] and every other function is refused.
##
## Invalid input is reported with [method @GlobalScope.push_error], naming the function and
## the problem.

## The kind of a condition.
enum Condition {
	## Every listed tag must be present.
	REQUIRE_ALL,
	## At least one listed tag must be present.
	REQUIRE_ANY,
	## No listed tag may be present.
	EXCLUDE,
}

var _registry: CattleIronRegistry = null
var _valid: bool = false
var _tag_count: int = 0
var _types: Array[int] = []
var _modes: Array[int] = []
var _lists: Array[PackedInt32Array] = []


## Creates a query for [param registry], which must be loaded. Main thread only. A null or
## unloaded registry, or another thread, is reported and leaves the query invalid.
func _init(registry: CattleIronRegistry) -> void:
	if not _is_main_thread():
		push_error("CattleIronQuery._init: called from another thread.")
		return
	if registry == null:
		push_error("CattleIronQuery._init: registry is null.")
		return
	if not registry.is_valid():
		push_error("CattleIronQuery._init: the registry is not loaded.")
		return
	_registry = registry
	_tag_count = registry.get_tag_count()
	_valid = true


## Whether the query was created correctly. Safe from any thread and never reports.
## Complexity: O(1).
func is_valid() -> bool:
	return _valid


## The registry the query was created with, or null when the call is refused.
## Complexity: O(1).
func get_registry() -> CattleIronRegistry:
	if _check_usable("get_registry") != OK:
		return null
	return _registry


## Adds a condition that requires every tag in [param tags] to match. The list is copied.
## Returns [constant OK], or [constant ERR_UNAVAILABLE] (another thread),
## [constant ERR_UNCONFIGURED] (invalid query) or [constant ERR_INVALID_PARAMETER] (empty list,
## tag out of range or invalid match mode). Complexity: O(listed tags).
func require_all(tags: PackedInt32Array, match_mode: CattleIronTagSet.Match) -> Error:
	return _add_condition("require_all", Condition.REQUIRE_ALL, tags, match_mode)


## Adds a condition that requires at least one tag in [param tags] to match. The list is
## copied. Returns the same codes as [method require_all]. Complexity: O(listed tags).
func require_any(tags: PackedInt32Array, match_mode: CattleIronTagSet.Match) -> Error:
	return _add_condition("require_any", Condition.REQUIRE_ANY, tags, match_mode)


## Adds a condition that requires no tag in [param tags] to match. The list is copied.
## Returns the same codes as [method require_all]. Complexity: O(listed tags).
func exclude(tags: PackedInt32Array, match_mode: CattleIronTagSet.Match) -> Error:
	return _add_condition("exclude", Condition.EXCLUDE, tags, match_mode)


## Removes every condition. Returns [constant OK], or [constant ERR_UNAVAILABLE] (another
## thread) or [constant ERR_UNCONFIGURED] (invalid query). Complexity: O(conditions).
func clear() -> Error:
	var gate: Error = _check_usable("clear")
	if gate != OK:
		return gate
	_types.clear()
	_modes.clear()
	_lists.clear()
	return OK


## Whether the query has no conditions. Returns true when the call is refused.
## Complexity: O(1).
func is_empty() -> bool:
	if _check_usable("is_empty") != OK:
		return true
	return _types.is_empty()


## The number of conditions, or 0 when the call is refused. Used by indexes.
## Complexity: O(1).
func _get_condition_count() -> int:
	if _check_usable("_get_condition_count") != OK:
		return 0
	return _types.size()


## The type of the condition at [param position], or [constant Condition.REQUIRE_ALL] when the
## position is out of range or the call is refused. Used by indexes. Complexity: O(1).
func _get_condition_type(position: int) -> Condition:
	if _check_usable("_get_condition_type") != OK:
		return Condition.REQUIRE_ALL
	if not _is_position_valid("_get_condition_type", position):
		return Condition.REQUIRE_ALL
	return _types[position] as Condition


## The match mode of the condition at [param position], or EXACT when the position is out of
## range or the call is refused. Used by indexes. Complexity: O(1).
func _get_condition_match_mode(position: int) -> CattleIronTagSet.Match:
	if _check_usable("_get_condition_match_mode") != OK:
		return CattleIronTagSet.Match.EXACT
	if not _is_position_valid("_get_condition_match_mode", position):
		return CattleIronTagSet.Match.EXACT
	return _modes[position] as CattleIronTagSet.Match


## The query's own tag list of the condition at [param position], by reference: callers never
## modify it. Returns an empty array when the position is out of range or the call is refused.
## Used by indexes. Complexity: O(1).
func _get_condition_tags(position: int) -> PackedInt32Array:
	if _check_usable("_get_condition_tags") != OK:
		return PackedInt32Array()
	if not _is_position_valid("_get_condition_tags", position):
		return PackedInt32Array()
	return _lists[position]


## Whether [param tag_set] satisfies every condition. Returns false when [param tag_set] is
## null, invalid or from another registry, when the query is empty, or when the call is
## refused. Creates no objects. Used by indexes. Complexity: O(L), L being the total listed
## tags.
func _matches(tag_set: CattleIronTagSet) -> bool:
	if _check_usable("_matches") != OK:
		return false
	if tag_set == null:
		push_error("CattleIronQuery._matches: tag_set is null.")
		return false
	if not tag_set.is_valid():
		push_error("CattleIronQuery._matches: tag_set is not valid.")
		return false
	if tag_set.get_registry() != _registry:
		push_error("CattleIronQuery._matches: tag_set belongs to another registry.")
		return false
	if _types.is_empty():
		push_error("CattleIronQuery._matches: the query has no conditions.")
		return false
	for position: int in _types.size():
		var tags: PackedInt32Array = _lists[position]
		var mode: CattleIronTagSet.Match = _modes[position] as CattleIronTagSet.Match
		match _types[position]:
			Condition.REQUIRE_ALL:
				if not tag_set.has_all(tags, mode):
					return false
			Condition.REQUIRE_ANY:
				if not tag_set.has_any(tags, mode):
					return false
			Condition.EXCLUDE:
				if not tag_set.has_none(tags, mode):
					return false
			_:
				push_error("CattleIronQuery._matches: unknown condition type at %d." % position)
				return false
	return true


func _is_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


func _check_usable(function_name: String) -> Error:
	if not _is_main_thread():
		push_error("CattleIronQuery.%s: called from another thread." % function_name)
		return ERR_UNAVAILABLE
	if not _valid:
		push_error("CattleIronQuery.%s: the query is not valid." % function_name)
		return ERR_UNCONFIGURED
	return OK


func _is_position_valid(function_name: String, position: int) -> bool:
	if position >= 0 and position < _types.size():
		return true
	push_error("CattleIronQuery.%s: position %d is out of range (0 to %d)."
			% [function_name, position, _types.size() - 1])
	return false


func _add_condition(
		function_name: String,
		condition: Condition,
		tags: PackedInt32Array,
		match_mode: CattleIronTagSet.Match,
) -> Error:
	var gate: Error = _check_usable(function_name)
	if gate != OK:
		return gate
	if not _is_list_valid(function_name, tags, match_mode):
		return ERR_INVALID_PARAMETER
	_types.append(condition)
	_modes.append(match_mode)
	_lists.append(tags.duplicate())
	return OK


func _is_list_valid(
		function_name: String,
		tags: PackedInt32Array,
		match_mode: CattleIronTagSet.Match,
) -> bool:
	if tags.is_empty():
		push_error("CattleIronQuery.%s: the tag list is empty." % function_name)
		return false
	for position: int in tags.size():
		var tag: int = tags[position]
		if tag < 0 or tag >= _tag_count:
			push_error("CattleIronQuery.%s: tag %d at position %d is out of range (0 to %d)."
					% [function_name, tag, position, _tag_count - 1])
			return false
	if match_mode == CattleIronTagSet.Match.EXACT:
		return true
	if match_mode == CattleIronTagSet.Match.INCLUDE_DESCENDANTS:
		return true
	push_error("CattleIronQuery.%s: invalid match mode %d." % [function_name, match_mode])
	return false
