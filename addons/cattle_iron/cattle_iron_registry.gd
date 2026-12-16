@tool
class_name CattleIronRegistry
extends RefCounted
## Loads and validates tag definitions, resolves tag paths to numbers and builds the table hash.
##
## A registry is created unloaded and loads once, on the main thread. A failed load stores
## nothing and may be retried. After a successful load the registry never changes, so every
## read function is safe to call from any thread.
##
## Tags are numbered as a tree: each parent first, then its children in alphabetical order.
## The descendants of a tag occupy the block of numbers directly after it. Numbers are valid
## only within the registry that produced them, for one session.
##
## Invalid input is reported with [method @GlobalScope.push_error], naming the function and the
## problem. The functions [method has_path], [method has_migration] and [method is_retired]
## stay silent about a missing path.

## The core version. It always matches the latest entry in CHANGELOG.md.
const VERSION: String = "0.1.5"

const _SETTING_NAME: String = "cattle_iron/root_library"
const _MAX_TAGS: int = 65535
const _MAX_SEGMENTS: int = 8
const _MAX_PATH_LENGTH: int = 64
const _CODE_DOT: int = 46
const _CODE_UNDERSCORE: int = 95
const _CODE_ZERO: int = 48
const _CODE_NINE: int = 57
const _CODE_LOWER_A: int = 97
const _CODE_LOWER_Z: int = 122

var _loaded: bool = false
var _paths: Array[StringName] = []
var _numbers: Dictionary[StringName, int] = {}
var _parents: PackedInt32Array = PackedInt32Array()
var _block_ends: PackedInt32Array = PackedInt32Array()
var _migrations: Dictionary[StringName, StringName] = {}
var _retired: Dictionary[StringName, bool] = {}
var _table_hash: PackedByteArray = PackedByteArray()


## Validates and loads [param config]. Main thread only. Returns [constant OK], or
## [constant ERR_UNAVAILABLE] (called from another thread), [constant ERR_INVALID_PARAMETER]
## (null config), [constant ERR_ALREADY_EXISTS] (already loaded) or [constant ERR_INVALID_DATA]
## (validation failed; every problem is reported once). A failed load stores nothing.
## Complexity: O(n log n), n being the number of tags.
func load_config(config: CattleIronConfig) -> Error:
	if not _is_main_thread():
		push_error("CattleIronRegistry.load_config: called from another thread.")
		return ERR_UNAVAILABLE
	if config == null:
		push_error("CattleIronRegistry.load_config: config is null.")
		return ERR_INVALID_PARAMETER
	if _loaded:
		push_error("CattleIronRegistry.load_config: the registry is already loaded.")
		return ERR_ALREADY_EXISTS
	var live_paths: Array[StringName] = []
	if not _validate(config, live_paths):
		return ERR_INVALID_DATA
	return _store(config, live_paths)


## Reads the project setting [code]cattle_iron/root_library[/code], loads the config it points
## to, then calls [method load_config]. Main thread only. Returns [constant OK], or
## [constant ERR_UNAVAILABLE] (another thread), [constant ERR_ALREADY_EXISTS] (already loaded),
## [constant ERR_DOES_NOT_EXIST] (setting missing), [constant ERR_INVALID_DATA] (value is not a
## non-empty String, the resource is not a [CattleIronConfig], or validation failed) or
## [constant ERR_FILE_CANT_OPEN] (the file does not load).
## Complexity: O(n log n), n being the number of tags.
func load_from_project_settings() -> Error:
	if not _is_main_thread():
		push_error("CattleIronRegistry.load_from_project_settings: called from another thread.")
		return ERR_UNAVAILABLE
	if _loaded:
		push_error("CattleIronRegistry.load_from_project_settings: already loaded.")
		return ERR_ALREADY_EXISTS
	if not ProjectSettings.has_setting(_SETTING_NAME):
		push_error("CattleIronRegistry.load_from_project_settings: setting %s is missing."
				% _SETTING_NAME)
		return ERR_DOES_NOT_EXIST
	var value: Variant = ProjectSettings.get_setting(_SETTING_NAME)
	if typeof(value) != TYPE_STRING:
		push_error("CattleIronRegistry.load_from_project_settings: setting %s is not a String."
				% _SETTING_NAME)
		return ERR_INVALID_DATA
	var config_path: String = value
	if config_path.is_empty():
		push_error("CattleIronRegistry.load_from_project_settings: setting %s is empty."
				% _SETTING_NAME)
		return ERR_INVALID_DATA
	if not ResourceLoader.exists(config_path):
		push_error("CattleIronRegistry.load_from_project_settings: %s does not exist."
				% config_path)
		return ERR_FILE_CANT_OPEN
	var resource: Resource = ResourceLoader.load(config_path)
	if resource == null:
		push_error("CattleIronRegistry.load_from_project_settings: %s did not load."
				% config_path)
		return ERR_FILE_CANT_OPEN
	var config: CattleIronConfig = resource as CattleIronConfig
	if config == null:
		push_error("CattleIronRegistry.load_from_project_settings: %s is not a CattleIronConfig."
				% config_path)
		return ERR_INVALID_DATA
	return load_config(config)


## Whether the registry has loaded successfully. Complexity: O(1).
func is_valid() -> bool:
	return _loaded


## Whether [param path] is well-formed: segments separated by [code].[/code], none empty, each
## lowercase snake_case starting with a letter (only [code]a[/code]-[code]z[/code],
## [code]0[/code]-[code]9[/code] and single [code]_[/code] between words), at most 8 segments and
## at most 64 characters. Static: needs no registry. Never reports, and is safe from any thread.
## Complexity: O(c), c being the number of characters in the path.
static func is_well_formed_path(path: StringName) -> bool:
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


## The number of tags. Returns 0 on an unloaded registry. Complexity: O(1).
func get_tag_count() -> int:
	if not _is_loaded("get_tag_count"):
		return 0
	return _paths.size()


## The number of the tag with [param path], or -1 for an unknown path.
## Complexity: O(1) average.
func resolve(path: StringName) -> int:
	if not _is_loaded("resolve"):
		return -1
	if not _numbers.has(path):
		push_error("CattleIronRegistry.resolve: unknown path '%s'." % path)
		return -1
	return _numbers[path]


## Fills [param out_numbers] with the numbers of [param paths], in the given order. An empty
## [param paths] is valid. All or nothing: on failure every distinct unknown path and every
## distinct duplicated known path is reported once, and [param out_numbers] stays empty.
## [param out_numbers] is cleared first, in every outcome. Resizes [param out_numbers]: for
## setup, not for every frame. Returns [constant OK], [constant ERR_UNCONFIGURED] (unloaded
## registry) or [constant ERR_INVALID_DATA] (an unknown or duplicated path).
## Complexity: O(m) average, m being the number of listed paths.
func resolve_all(paths: Array[StringName], out_numbers: PackedInt32Array) -> Error:
	out_numbers.clear()
	if not _is_loaded("resolve_all"):
		return ERR_UNCONFIGURED
	var found: Array[int] = []
	var unknown_reported: Dictionary[StringName, bool] = {}
	var counts: Dictionary[StringName, int] = {}
	var problems: int = 0
	for path: StringName in paths:
		if not _numbers.has(path):
			if not unknown_reported.has(path):
				unknown_reported[path] = true
				problems += 1
				push_error("CattleIronRegistry.resolve_all: unknown path '%s'." % path)
			continue
		found.append(_numbers[path])
		if counts.has(path):
			counts[path] += 1
			if counts[path] == 2:
				problems += 1
				push_error("CattleIronRegistry.resolve_all: duplicated path '%s'." % path)
		else:
			counts[path] = 1
	if problems > 0:
		return ERR_INVALID_DATA
	var resize_error: Error = out_numbers.resize(found.size()) as Error
	if resize_error != OK:
		push_error("CattleIronRegistry.resolve_all: could not resize the output array.")
		return resize_error
	for index: int in found.size():
		out_numbers[index] = found[index]
	return OK


## Whether [param path] is a live tag. Does not report a missing path.
## Complexity: O(1) average.
func has_path(path: StringName) -> bool:
	if not _is_loaded("has_path"):
		return false
	return _numbers.has(path)


## Whether [param path] is an old path in the migration table. Does not report a missing path.
## Complexity: O(1) average.
func has_migration(path: StringName) -> bool:
	if not _is_loaded("has_migration"):
		return false
	return _migrations.has(path)


## Whether [param path] was removed on purpose. Does not report a missing path.
## Complexity: O(1) average.
func is_retired(path: StringName) -> bool:
	if not _is_loaded("is_retired"):
		return false
	return _retired.has(path)


## The path of the tag with [param number], or an empty name when out of range.
## Complexity: O(1).
func get_path(number: int) -> StringName:
	if not _is_loaded("get_path"):
		return &""
	if not _is_in_range("get_path", number):
		return &""
	return _paths[number]


## The number of the parent of the tag with [param number], or -1 for a top-level tag or a
## number out of range. Complexity: O(1).
func get_parent(number: int) -> int:
	if not _is_loaded("get_parent"):
		return -1
	if not _is_in_range("get_parent", number):
		return -1
	return _parents[number]


## Whether the tag [param number] is a descendant of the tag [param ancestor]. A tag is not its
## own descendant. Returns false when either number is out of range. Complexity: O(1).
func is_descendant(number: int, ancestor: int) -> bool:
	if not _is_loaded("is_descendant"):
		return false
	if not _is_in_range("is_descendant", number):
		return false
	if not _is_in_range("is_descendant", ancestor):
		return false
	return number > ancestor and number <= _block_ends[ancestor]


## The live path for [param path]: itself if live, its migration target if migrated, or an empty
## name when it is neither. Complexity: O(1) average.
func migrate(path: StringName) -> StringName:
	if not _is_loaded("migrate"):
		return &""
	if _numbers.has(path):
		return path
	if _migrations.has(path):
		return _migrations[path]
	push_error("CattleIronRegistry.migrate: '%s' is neither a live nor a migrated path." % path)
	return &""


## The SHA-256 hash of the ordered tag paths, joined with newlines. The caller gets a copy.
## Empty on an unloaded registry. Complexity: O(1), the hash has a fixed size.
func get_table_hash() -> PackedByteArray:
	if not _is_loaded("get_table_hash"):
		return PackedByteArray()
	return _table_hash.duplicate()


func _is_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


func _is_loaded(function_name: String) -> bool:
	if _loaded:
		return true
	push_error("CattleIronRegistry.%s: the registry is not loaded." % function_name)
	return false


func _is_in_range(function_name: String, number: int) -> bool:
	if number >= 0 and number < _paths.size():
		return true
	push_error("CattleIronRegistry.%s: number %d is out of range." % [function_name, number])
	return false


func _validate(config: CattleIronConfig, out_live_paths: Array[StringName]) -> bool:
	out_live_paths.clear()
	if config == null:
		push_error("CattleIronRegistry._validate: config is null.")
		return false
	var problems: int = 0
	var seen_libraries: Dictionary[CattleIronTagLibrary, bool] = {}
	var reported_libraries: Dictionary[CattleIronTagLibrary, bool] = {}
	var malformed_reported: Dictionary[StringName, bool] = {}
	var counts: Dictionary[StringName, int] = {}
	for index: int in config.libraries.size():
		var library: CattleIronTagLibrary = config.libraries[index]
		if library == null:
			problems += 1
			push_error("CattleIronRegistry.load_config: library %d is null." % index)
			continue
		if seen_libraries.has(library):
			if not reported_libraries.has(library):
				reported_libraries[library] = true
				problems += 1
				push_error("CattleIronRegistry.load_config: library %d is listed twice." % index)
			continue
		seen_libraries[library] = true
		for path: StringName in library.paths:
			if not is_well_formed_path(path):
				if not malformed_reported.has(path):
					malformed_reported[path] = true
					problems += 1
					push_error("CattleIronRegistry.load_config: malformed tag path '%s'." % path)
				continue
			if counts.has(path):
				counts[path] += 1
				if counts[path] == 2:
					problems += 1
					push_error("CattleIronRegistry.load_config: duplicate tag path '%s'." % path)
			else:
				counts[path] = 1
				out_live_paths.append(path)
	problems += _validate_parents(out_live_paths, counts)
	if out_live_paths.size() > _MAX_TAGS:
		problems += 1
		push_error("CattleIronRegistry.load_config: %d tags, the limit is %d."
				% [out_live_paths.size(), _MAX_TAGS])
	problems += _validate_migrations(config, counts)
	problems += _validate_retired(config, counts)
	return problems == 0


func _validate_parents(live_paths: Array[StringName], live: Dictionary[StringName, int]) -> int:
	var problems: int = 0
	for path: StringName in live_paths:
		var text: String = String(path)
		var last_dot: int = text.rfind(".")
		if last_dot == -1:
			continue
		var parent_path: StringName = StringName(text.substr(0, last_dot))
		if not live.has(parent_path):
			problems += 1
			push_error("CattleIronRegistry.load_config: tag '%s' has no defined parent '%s'."
					% [path, parent_path])
	return problems


func _validate_migrations(config: CattleIronConfig, live: Dictionary[StringName, int]) -> int:
	var problems: int = 0
	for old_path: StringName in config.migrations:
		var new_path: StringName = config.migrations[old_path]
		var reasons: Array[String] = []
		if not is_well_formed_path(old_path):
			reasons.append("the old path is malformed")
		elif live.has(old_path):
			reasons.append("the old path is still a live tag")
		if not is_well_formed_path(new_path):
			reasons.append("the new path is malformed")
		elif not live.has(new_path):
			reasons.append("the new path is not a live tag")
		if config.migrations.has(new_path):
			reasons.append("the new path is itself an old path")
		if not reasons.is_empty():
			problems += 1
			push_error("CattleIronRegistry.load_config: migration '%s' to '%s': %s."
					% [old_path, new_path, ", ".join(PackedStringArray(reasons))])
	return problems


func _validate_retired(config: CattleIronConfig, live: Dictionary[StringName, int]) -> int:
	var problems: int = 0
	var counts: Dictionary[StringName, int] = {}
	var order: Array[StringName] = []
	for path: StringName in config.retired:
		if counts.has(path):
			counts[path] += 1
		else:
			counts[path] = 1
			order.append(path)
	for path: StringName in order:
		var reasons: Array[String] = []
		if not is_well_formed_path(path):
			reasons.append("the path is malformed")
		if counts[path] > 1:
			reasons.append("the path is listed more than once")
		if live.has(path):
			reasons.append("the path is still a live tag")
		if config.migrations.has(path):
			reasons.append("the path is also an old path in the migrations")
		if not reasons.is_empty():
			problems += 1
			push_error("CattleIronRegistry.load_config: retired path '%s': %s."
					% [path, ", ".join(PackedStringArray(reasons))])
	return problems


func _store(config: CattleIronConfig, live_paths: Array[StringName]) -> Error:
	if config == null:
		push_error("CattleIronRegistry._store: config is null.")
		return ERR_INVALID_PARAMETER
	var sorted_texts: Array[String] = []
	for path: StringName in live_paths:
		sorted_texts.append(String(path))
	sorted_texts.sort()
	var count: int = sorted_texts.size()
	var paths: Array[StringName] = []
	var numbers: Dictionary[StringName, int] = {}
	for number: int in count:
		var path: StringName = StringName(sorted_texts[number])
		paths.append(path)
		numbers[path] = number
	var parent_list: Array[int] = []
	var end_list: Array[int] = []
	for number: int in count:
		end_list.append(number)
		var text: String = sorted_texts[number]
		var last_dot: int = text.rfind(".")
		if last_dot == -1:
			parent_list.append(-1)
			continue
		var parent_path: StringName = StringName(text.substr(0, last_dot))
		if not numbers.has(parent_path):
			push_error("CattleIronRegistry._store: parent of '%s' is missing." % text)
			return ERR_BUG
		parent_list.append(numbers[parent_path])
	for offset: int in count:
		var number: int = count - 1 - offset
		var parent: int = parent_list[number]
		if parent >= 0 and end_list[number] > end_list[parent]:
			end_list[parent] = end_list[number]
	var context: HashingContext = HashingContext.new()
	var start_error: Error = context.start(HashingContext.HASH_SHA256)
	if start_error != OK:
		push_error("CattleIronRegistry._store: could not start the hash.")
		return start_error
	if count > 0:
		var joined: PackedByteArray = "\n".join(PackedStringArray(sorted_texts)).to_utf8_buffer()
		var update_error: Error = context.update(joined)
		if update_error != OK:
			push_error("CattleIronRegistry._store: could not update the hash.")
			return update_error
	var migrations: Dictionary[StringName, StringName] = {}
	for old_path: StringName in config.migrations:
		migrations[old_path] = config.migrations[old_path]
	var retired: Dictionary[StringName, bool] = {}
	for path: StringName in config.retired:
		retired[path] = true
	_paths = paths
	_numbers = numbers
	_parents = PackedInt32Array(parent_list)
	_block_ends = PackedInt32Array(end_list)
	_migrations = migrations
	_retired = retired
	_table_hash = context.finish()
	_loaded = true
	return OK
