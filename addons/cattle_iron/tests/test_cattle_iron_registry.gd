## Tests for CattleIronRegistry, CattleIronConfig and CattleIronTagLibrary, written from the
## CattleIron tag system spec (sections Registry and validation, Error reporting, Test plan).
extends GutTest

const _SETTING: String = "cattle_iron/root_library"
const _EMPTY_HASH: String = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
const _HASH_A_AB_B: String = "73a66777cb4449656c338d101757e72c50eb1188aa827f4d2744c65e5da33dab"
const _HASH_EXAMPLE: String = "22cc678d45201704b0f76be1929e81ef92a05eea8a4db24bb701549cdc77d8ca"
const _CHANGELOG_PATH: String = "res://addons/cattle_iron/CHANGELOG.md"

var _saved_setting_exists: bool = false
var _saved_setting_value: Variant = null
var _temp_files: Array[String] = []
var _temp_counter: int = 0


func before_each() -> void:
	_saved_setting_exists = ProjectSettings.has_setting(_SETTING)
	_saved_setting_value = null
	if _saved_setting_exists:
		_saved_setting_value = ProjectSettings.get_setting(_SETTING)
	_temp_files.clear()


func after_each() -> void:
	if _saved_setting_exists:
		ProjectSettings.set_setting(_SETTING, _saved_setting_value)
	else:
		ProjectSettings.set_setting(_SETTING, null)
	for path: String in _temp_files:
		if FileAccess.file_exists(path):
			var remove_error: Error = DirAccess.remove_absolute(path)
			if remove_error != OK:
				fail_test("could not remove temporary file " + path)
	_temp_files.clear()


func _build_library(paths: Array[StringName]) -> CattleIronTagLibrary:
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	library.paths = paths
	return library


func _build_config(
		libraries: Array[CattleIronTagLibrary],
		migrations: Dictionary[StringName, StringName] = {},
		retired: Array[StringName] = [],
) -> CattleIronConfig:
	var config: CattleIronConfig = CattleIronConfig.new()
	config.libraries = libraries
	config.migrations = migrations
	config.retired = retired
	return config


func _build_config_from_paths(
		paths: Array[StringName],
		migrations: Dictionary[StringName, StringName] = {},
		retired: Array[StringName] = [],
) -> CattleIronConfig:
	var libraries: Array[CattleIronTagLibrary] = [_build_library(paths)]
	return _build_config(libraries, migrations, retired)


func _build_loaded_registry(paths: Array[StringName]) -> CattleIronRegistry:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var load_error: Error = registry.load_config(_build_config_from_paths(paths))
	if load_error != OK:
		fail_test("test setup: registry did not load, error " + error_string(load_error))
	return registry


func _example_paths() -> Array[StringName]:
	return [&"state", &"damage_over_time", &"damage.ice", &"damage", &"damage.fire"]


func _chain_paths(depth: int) -> Array[StringName]:
	var paths: Array[StringName] = []
	var path: String = "a"
	for _level: int in depth:
		paths.append(StringName(path))
		path += ".a"
	return paths


func _build_benchmark_paths() -> Array[StringName]:
	var paths: Array[StringName] = []
	for top: int in 10:
		var top_path: String = "t%d" % top
		paths.append(StringName(top_path))
		for child: int in 9:
			var child_path: String = "%s.c%d" % [top_path, child]
			paths.append(StringName(child_path))
			for grandchild: int in 10:
				paths.append(StringName("%s.g%d" % [child_path, grandchild]))
	return paths


func _save_temp_resource(resource: Resource) -> String:
	_temp_counter += 1
	var stamp: int = Time.get_ticks_usec()
	var path: String = "user://cattle_iron_test_%d_%d.tres" % [stamp, _temp_counter]
	var save_error: Error = ResourceSaver.save(resource, path)
	if save_error != OK:
		fail_test("test setup: could not save " + path)
	_temp_files.append(path)
	return path


func _expect_load_invalid(config: CattleIronConfig, total_reports: int, label: String) -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(config), ERR_INVALID_DATA, label)
	assert_false(registry.is_valid(), label)
	assert_push_error_count(total_reports, label)


func _expect_load_ok(config: CattleIronConfig, label: String) -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(config), OK, label)
	assert_true(registry.is_valid(), label)


func _load_config_task(
		registry: CattleIronRegistry,
		config: CattleIronConfig,
		box: Array[int],
) -> void:
	box.append(registry.load_config(config))


func _load_settings_task(registry: CattleIronRegistry, box: Array[int]) -> void:
	box.append(registry.load_from_project_settings())


func _load_config_on_thread(registry: CattleIronRegistry, config: CattleIronConfig) -> Error:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_load_config_task.bind(registry, config, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return ERR_CANT_CREATE
	var _thread_return: Variant = thread.wait_to_finish()
	if box.size() != 1:
		fail_test("test setup: thread did not report a result")
		return ERR_BUG
	return box[0] as Error


func _load_settings_on_thread(registry: CattleIronRegistry) -> Error:
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_load_settings_task.bind(registry, box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return ERR_CANT_CREATE
	var _thread_return: Variant = thread.wait_to_finish()
	if box.size() != 1:
		fail_test("test setup: thread did not report a result")
		return ERR_BUG
	return box[0] as Error


func test_config_fields_survive_saving_and_loading() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"a"}
	var retired: Array[StringName] = [&"gone"]
	var libraries: Array[CattleIronTagLibrary] = [_build_library([&"a", &"a.b"])]
	var config: CattleIronConfig = _build_config(libraries, migrations, retired)
	var path: String = _save_temp_resource(config)
	var loaded: CattleIronConfig = ResourceLoader.load(
			path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as CattleIronConfig
	if loaded == null:
		fail_test("the saved config did not load back as a CattleIronConfig")
		return
	assert_eq(loaded.libraries.size(), 1, "libraries are saved")
	if loaded.libraries.size() == 1:
		assert_eq(loaded.libraries[0].paths.size(), 2, "library paths are saved")
	assert_eq(loaded.migrations.size(), 1, "migrations are saved")
	assert_true(loaded.migrations.has(&"old_a"), "migration key is saved")
	assert_eq(loaded.retired.size(), 1, "retired paths are saved")


func test_tag_library_paths_survive_saving_and_loading() -> void:
	var library: CattleIronTagLibrary = _build_library([&"a", &"a.b", &"c"])
	var path: String = _save_temp_resource(library)
	var loaded: CattleIronTagLibrary = ResourceLoader.load(
			path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as CattleIronTagLibrary
	if loaded == null:
		fail_test("the saved library did not load back as a CattleIronTagLibrary")
		return
	assert_eq(loaded.paths.size(), 3, "paths are saved")


func test_new_config_and_library_are_empty() -> void:
	var config: CattleIronConfig = CattleIronConfig.new()
	var library: CattleIronTagLibrary = CattleIronTagLibrary.new()
	assert_eq(config.libraries.size(), 0)
	assert_eq(config.migrations.size(), 0)
	assert_eq(config.retired.size(), 0)
	assert_eq(library.paths.size(), 0)


func test_new_registry_is_not_valid() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_false(registry.is_valid())


func test_unloaded_registry_refuses_every_function_and_reports_each() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var out_numbers: PackedInt32Array = PackedInt32Array([1, 2, 3])
	assert_eq(registry.get_tag_count(), 0, "get_tag_count")
	assert_eq(registry.resolve(&"a"), -1, "resolve")
	assert_eq(registry.resolve_all([&"a"], out_numbers), ERR_UNCONFIGURED, "resolve_all")
	assert_eq(out_numbers.size(), 0, "resolve_all clears the output array when refused")
	assert_false(registry.has_path(&"a"), "has_path")
	assert_false(registry.has_migration(&"a"), "has_migration")
	assert_false(registry.is_retired(&"a"), "is_retired")
	assert_eq(registry.get_path(0), &"", "get_path")
	assert_eq(registry.get_parent(0), -1, "get_parent")
	assert_false(registry.is_descendant(1, 0), "is_descendant")
	assert_eq(registry.migrate(&"a"), &"", "migrate")
	assert_eq(registry.get_table_hash().size(), 0, "get_table_hash")
	assert_push_error_count(11, "each refused call reports once, silent functions included")


func test_unloaded_registry_has_the_core_version_constant() -> void:
	var pattern: RegEx = RegEx.new()
	assert_eq(pattern.compile("^\\d+\\.\\d+\\.\\d+$"), OK)
	assert_not_null(pattern.search(CattleIronRegistry.VERSION), "VERSION is MAJOR.MINOR.PATCH")


func test_version_matches_the_latest_changelog_entry() -> void:
	assert_true(FileAccess.file_exists(_CHANGELOG_PATH), "CHANGELOG.md exists")
	var text: String = FileAccess.get_file_as_string(_CHANGELOG_PATH)
	var first_heading: int = text.find("## ")
	var version_heading: int = text.find("## " + CattleIronRegistry.VERSION + " - ")
	assert_ne(version_heading, -1, "CHANGELOG.md has an entry for VERSION")
	assert_eq(version_heading, first_heading, "the VERSION entry is the newest entry")


func test_load_config_with_zero_libraries_is_valid() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var libraries: Array[CattleIronTagLibrary] = []
	assert_eq(registry.load_config(_build_config(libraries)), OK)
	assert_true(registry.is_valid())
	assert_eq(registry.get_tag_count(), 0)
	assert_eq(registry.get_table_hash().hex_encode(), _EMPTY_HASH)
	assert_eq(registry.resolve(&"a"), -1, "every lookup fails normally")
	assert_false(registry.has_path(&"a"))
	assert_push_error_count(1, "only resolve() reports the unknown path")


func test_load_config_with_an_empty_library_is_valid() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var libraries: Array[CattleIronTagLibrary] = [_build_library([])]
	assert_eq(registry.load_config(_build_config(libraries)), OK)
	assert_true(registry.is_valid())
	assert_eq(registry.get_tag_count(), 0)


func test_load_config_with_null_config_is_invalid_parameter() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(null), ERR_INVALID_PARAMETER)
	assert_false(registry.is_valid())
	assert_push_error_count(1)


func test_second_load_after_success_is_already_exists_and_changes_nothing() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([&"a", &"a.b"])
	var other: CattleIronConfig = _build_config_from_paths([&"x", &"y", &"z"])
	assert_eq(registry.load_config(other), ERR_ALREADY_EXISTS)
	assert_eq(registry.get_tag_count(), 2, "the registry keeps its tags")
	assert_true(registry.has_path(&"a"))
	assert_false(registry.has_path(&"x"))
	assert_push_error_count(1)


func test_null_config_on_a_loaded_registry_is_checked_before_state() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([&"a"])
	assert_eq(registry.load_config(null), ERR_INVALID_PARAMETER)
	assert_push_error_count(1)


func test_invalid_config_on_a_loaded_registry_is_checked_before_data() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([&"a"])
	var invalid: CattleIronConfig = _build_config_from_paths([&"A"])
	assert_eq(registry.load_config(invalid), ERR_ALREADY_EXISTS)
	assert_push_error_count(1, "the data is not read, so only the state error is reported")


func test_failed_load_followed_by_successful_load_on_the_same_registry() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(_build_config_from_paths([&"A"])), ERR_INVALID_DATA)
	assert_false(registry.is_valid(), "a failed load stores nothing")
	assert_eq(registry.get_tag_count(), 0)
	assert_eq(registry.load_config(_build_config_from_paths([&"a"])), OK)
	assert_true(registry.is_valid())
	assert_eq(registry.get_tag_count(), 1)
	assert_push_error_count(2, "the malformed path and the refused get_tag_count()")


func test_registry_copies_the_definition_data() -> void:
	var library: CattleIronTagLibrary = _build_library([&"a"])
	var libraries: Array[CattleIronTagLibrary] = [library]
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(_build_config(libraries)), OK)
	library.paths.append(&"b")
	assert_false(registry.has_path(&"b"), "later edits to the library do not reach the registry")
	assert_eq(registry.get_tag_count(), 1)


func test_numbering_example_produces_exactly_the_documented_table() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.get_tag_count(), 5)
	assert_eq(registry.resolve(&"damage"), 0)
	assert_eq(registry.resolve(&"damage.fire"), 1)
	assert_eq(registry.resolve(&"damage.ice"), 2)
	assert_eq(registry.resolve(&"damage_over_time"), 3)
	assert_eq(registry.resolve(&"state"), 4)
	assert_eq(registry.get_path(0), &"damage")
	assert_eq(registry.get_path(1), &"damage.fire")
	assert_eq(registry.get_path(2), &"damage.ice")
	assert_eq(registry.get_path(3), &"damage_over_time")
	assert_eq(registry.get_path(4), &"state")


func test_parent_of_each_tag_in_the_numbering_example() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.get_parent(0), -1, "top-level tag")
	assert_eq(registry.get_parent(1), 0)
	assert_eq(registry.get_parent(2), 0)
	assert_eq(registry.get_parent(3), -1, "damage_over_time is not a child of damage")
	assert_eq(registry.get_parent(4), -1)


func test_descendant_blocks_in_the_numbering_example() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_true(registry.is_descendant(1, 0))
	assert_true(registry.is_descendant(2, 0))
	assert_false(registry.is_descendant(0, 0), "a tag is not its own descendant")
	assert_false(registry.is_descendant(3, 0), "the block of damage ends at 2")
	assert_false(registry.is_descendant(4, 0))
	assert_false(registry.is_descendant(0, 1), "a parent is not a descendant of its child")
	assert_false(registry.is_descendant(2, 1), "siblings are not descendants of each other")


func test_deep_descendants_include_every_level() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_chain_paths(4))
	assert_true(registry.is_descendant(3, 0), "great-grandchild")
	assert_true(registry.is_descendant(3, 1))
	assert_true(registry.is_descendant(3, 2))
	assert_false(registry.is_descendant(1, 2), "an ancestor is not a descendant")


func test_library_and_path_order_do_not_change_numbers_or_hash() -> void:
	var first_a: CattleIronTagLibrary = _build_library([&"damage", &"damage.fire"])
	var first_b: CattleIronTagLibrary = _build_library([&"state", &"damage_over_time"])
	var first_c: CattleIronTagLibrary = _build_library([&"damage.ice"])
	var second_a: CattleIronTagLibrary = _build_library([&"damage.ice", &"damage_over_time"])
	var second_b: CattleIronTagLibrary = _build_library([&"state", &"damage.fire", &"damage"])
	var first_libraries: Array[CattleIronTagLibrary] = [first_a, first_b, first_c]
	var second_libraries: Array[CattleIronTagLibrary] = [second_a, second_b]
	var first: CattleIronRegistry = CattleIronRegistry.new()
	var second: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(first.load_config(_build_config(first_libraries)), OK)
	assert_eq(second.load_config(_build_config(second_libraries)), OK)
	assert_eq(first.get_tag_count(), 5)
	assert_eq(second.get_tag_count(), 5)
	for number: int in 5:
		assert_eq(first.get_path(number), second.get_path(number), "same path at " + str(number))
	assert_eq(first.get_table_hash(), second.get_table_hash())
	assert_eq(first.get_table_hash().hex_encode(), _HASH_EXAMPLE)


func test_table_hash_known_answers() -> void:
	var zero: CattleIronRegistry = _build_loaded_registry([])
	assert_eq(zero.get_table_hash().hex_encode(), _EMPTY_HASH, "zero tags")
	var simple: CattleIronRegistry = _build_loaded_registry([&"b", &"a.b", &"a"])
	assert_eq(simple.get_table_hash().hex_encode(), _HASH_A_AB_B, "a, a.b, b")
	var example: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(example.get_table_hash().hex_encode(), _HASH_EXAMPLE, "numbering example")
	assert_eq(example.get_table_hash().size(), 32, "SHA-256 is 32 bytes")


func test_different_tag_tables_give_different_hashes() -> void:
	var first: CattleIronRegistry = _build_loaded_registry([&"a", &"b"])
	var second: CattleIronRegistry = _build_loaded_registry([&"a", &"c"])
	assert_ne(first.get_table_hash(), second.get_table_hash())


func test_null_library_entry_is_invalid_data() -> void:
	var libraries: Array[CattleIronTagLibrary] = [_build_library([&"a"]), null]
	_expect_load_invalid(_build_config(libraries), 1, "null library entry")


func test_same_library_listed_twice_is_invalid_data() -> void:
	var library: CattleIronTagLibrary = _build_library([&"a"])
	var libraries: Array[CattleIronTagLibrary] = [library, library]
	_expect_load_invalid(_build_config(libraries), 1, "the same library twice")


func test_malformed_tag_paths_are_invalid_data_one_report_each() -> void:
	var malformed: Array[StringName] = [
		&"",
		&".a",
		&"a.",
		&"a..b",
		&"A",
		&"a.B",
		&"a-b",
		&"1a",
		&"a b",
		&"_a",
		&"a_",
		&"a__b",
		&"a._b",
		&"a_.b",
		&"é",
	]
	var total_reports: int = 0
	for path: StringName in malformed:
		total_reports += 1
		_expect_load_invalid(_build_config_from_paths([path]), total_reports, str(path))


func test_well_formed_tag_paths_load() -> void:
	var paths: Array[StringName] = [
		&"a",
		&"a1",
		&"a_b",
		&"a_b2_c",
		&"a.b",
		&"a.b_c",
		&"a.b_c.d9",
		&"z",
	]
	_expect_load_ok(_build_config_from_paths(paths), "well-formed paths")


func test_duplicate_path_across_libraries_is_one_report() -> void:
	var first: CattleIronTagLibrary = _build_library([&"a", &"b"])
	var second: CattleIronTagLibrary = _build_library([&"a"])
	var libraries: Array[CattleIronTagLibrary] = [first, second]
	_expect_load_invalid(_build_config(libraries), 1, "a in two libraries")


func test_path_duplicated_three_times_is_one_report() -> void:
	var first: CattleIronTagLibrary = _build_library([&"a", &"a"])
	var second: CattleIronTagLibrary = _build_library([&"a"])
	var libraries: Array[CattleIronTagLibrary] = [first, second]
	_expect_load_invalid(_build_config(libraries), 1, "a three times")


func test_two_distinct_duplicated_paths_are_two_reports() -> void:
	var paths: Array[StringName] = [&"a", &"a", &"b", &"b"]
	_expect_load_invalid(_build_config_from_paths(paths), 2, "a and b duplicated")


func test_undefined_parent_is_invalid_data() -> void:
	_expect_load_invalid(_build_config_from_paths([&"a.b"]), 1, "parent a is not defined")


func test_undefined_parent_found_through_a_gap_in_the_chain() -> void:
	var paths: Array[StringName] = [&"a", &"a.b.c"]
	_expect_load_invalid(_build_config_from_paths(paths), 1, "a.b is not defined")


func test_two_tags_with_undefined_parents_are_two_reports() -> void:
	var paths: Array[StringName] = [&"a.b", &"c.d"]
	_expect_load_invalid(_build_config_from_paths(paths), 2, "two undefined parents")


func test_parent_defined_in_another_library_is_valid() -> void:
	var first: CattleIronTagLibrary = _build_library([&"a"])
	var second: CattleIronTagLibrary = _build_library([&"a.b"])
	var libraries: Array[CattleIronTagLibrary] = [second, first]
	_expect_load_ok(_build_config(libraries), "parent in another library")


func test_depth_limit_eight_loads_and_nine_does_not() -> void:
	_expect_load_ok(_build_config_from_paths(_chain_paths(8)), "depth 8")
	_expect_load_invalid(_build_config_from_paths(_chain_paths(9)), 1, "depth 9")


func test_length_limit_64_loads_and_65_does_not() -> void:
	var at_limit: Array[StringName] = [StringName("a".repeat(64))]
	var past_limit: Array[StringName] = [StringName("a".repeat(65))]
	_expect_load_ok(_build_config_from_paths(at_limit), "length 64")
	_expect_load_invalid(_build_config_from_paths(past_limit), 1, "length 65")


func test_tag_count_limit_65535_loads_and_65536_does_not() -> void:
	var at_limit: Array[StringName] = []
	for number: int in 65535:
		at_limit.append(StringName("t%d" % number))
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(_build_config_from_paths(at_limit)), OK, "65,535 tags")
	assert_eq(registry.get_tag_count(), 65535)
	var past_limit: Array[StringName] = at_limit.duplicate()
	past_limit.append(&"t65535")
	_expect_load_invalid(_build_config_from_paths(past_limit), 1, "65,536 tags")


func test_valid_migration_and_retired_paths_load() -> void:
	var migrations: Dictionary[StringName, StringName] = {
		&"old_a": &"a",
		&"old.deep.path": &"a.b",
	}
	var retired: Array[StringName] = [&"gone", &"gone.too"]
	var config: CattleIronConfig = _build_config_from_paths([&"a", &"a.b"], migrations, retired)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(config), OK)
	assert_eq(registry.get_tag_count(), 2, "migrated and retired paths are not tags")
	assert_false(registry.has_path(&"old_a"))
	assert_false(registry.has_path(&"gone"))


func test_migration_with_malformed_old_path_is_invalid_data() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"Old": &"a"}
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations), 1, "malformed old path")


func test_migration_with_malformed_new_path_is_invalid_data() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"A"}
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations), 1, "malformed new path")


func test_migration_old_path_that_is_still_live_is_invalid_data() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"a": &"b"}
	_expect_load_invalid(_build_config_from_paths([&"a", &"b"], migrations), 1, "old path is live")


func test_migration_new_path_that_is_not_live_is_invalid_data() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"missing"}
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations), 1, "new path not live")


func test_migration_chain_is_invalid_data_one_report_per_offending_entry() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"x": &"y", &"y": &"a"}
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations), 1, "x to y to a")


func test_migration_loop_is_invalid_data_one_report_per_offending_entry() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"x": &"y", &"y": &"x"}
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations), 2, "x to y to x")


func test_migration_path_limits_at_the_boundary() -> void:
	var live: Array[StringName] = [&"a"]
	var depth_8: Dictionary[StringName, StringName] = {&"b.b.b.b.b.b.b.b": &"a"}
	var depth_9: Dictionary[StringName, StringName] = {&"b.b.b.b.b.b.b.b.b": &"a"}
	var length_64: Dictionary[StringName, StringName] = {StringName("b".repeat(64)): &"a"}
	var length_65: Dictionary[StringName, StringName] = {StringName("b".repeat(65)): &"a"}
	_expect_load_ok(_build_config_from_paths(live, depth_8), "old path depth 8")
	_expect_load_invalid(_build_config_from_paths(live, depth_9), 1, "old path depth 9")
	_expect_load_ok(_build_config_from_paths(live, length_64), "old path length 64")
	_expect_load_invalid(_build_config_from_paths(live, length_65), 2, "old path length 65")


func test_migration_new_path_may_be_a_64_character_tag() -> void:
	var long_tag: StringName = StringName("a".repeat(64))
	var migrations: Dictionary[StringName, StringName] = {&"old_a": long_tag}
	var live: Array[StringName] = [long_tag]
	_expect_load_ok(_build_config_from_paths(live, migrations), "new path length 64")


func test_retired_malformed_path_is_invalid_data() -> void:
	var retired: Array[StringName] = [&"Gone"]
	_expect_load_invalid(_build_config_from_paths([&"a"], {}, retired), 1, "malformed retired")


func test_retired_path_listed_twice_is_one_report() -> void:
	var retired: Array[StringName] = [&"gone", &"gone"]
	_expect_load_invalid(_build_config_from_paths([&"a"], {}, retired), 1, "retired twice")


func test_retired_path_that_is_still_live_is_invalid_data() -> void:
	var retired: Array[StringName] = [&"a"]
	_expect_load_invalid(_build_config_from_paths([&"a"], {}, retired), 1, "retired but live")


func test_retired_path_that_is_also_an_old_migration_path_is_invalid_data() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"a"}
	var retired: Array[StringName] = [&"old_a"]
	_expect_load_invalid(_build_config_from_paths([&"a"], migrations, retired), 1, "both lists")


func test_retired_path_limits_at_the_boundary() -> void:
	var live: Array[StringName] = [&"a"]
	var depth_8: Array[StringName] = [&"b.b.b.b.b.b.b.b"]
	var depth_9: Array[StringName] = [&"b.b.b.b.b.b.b.b.b"]
	var length_64: Array[StringName] = [StringName("b".repeat(64))]
	var length_65: Array[StringName] = [StringName("b".repeat(65))]
	_expect_load_ok(_build_config_from_paths(live, {}, depth_8), "retired depth 8")
	_expect_load_invalid(_build_config_from_paths(live, {}, depth_9), 1, "retired depth 9")
	_expect_load_ok(_build_config_from_paths(live, {}, length_64), "retired length 64")
	_expect_load_invalid(_build_config_from_paths(live, {}, length_65), 2, "retired length 65")


func test_every_distinct_problem_is_reported_once() -> void:
	var paths: Array[StringName] = [&"A", &"p.q", &"ok"]
	var retired: Array[StringName] = [&"bad-path"]
	_expect_load_invalid(_build_config_from_paths(paths, {}, retired), 3, "three problems")


func test_resolve_known_paths() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.resolve(&"damage.ice"), 2)
	assert_eq(registry.resolve(&"state"), 4)
	assert_push_error_count(0, "known paths do not report")


func test_resolve_unknown_malformed_and_empty_paths_return_minus_one_and_report() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.resolve(&"nope"), -1)
	assert_eq(registry.resolve(&"Damage"), -1)
	assert_eq(registry.resolve(&""), -1)
	assert_push_error_count(3)


func test_resolve_all_returns_numbers_in_the_given_order() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var out_numbers: PackedInt32Array = PackedInt32Array([9, 9, 9, 9])
	var paths: Array[StringName] = [&"state", &"damage.fire", &"damage"]
	assert_eq(registry.resolve_all(paths, out_numbers), OK)
	assert_eq(out_numbers, PackedInt32Array([4, 1, 0]), "output array is cleared first")


func test_resolve_all_with_an_empty_list_is_ok_and_clears_the_output() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var out_numbers: PackedInt32Array = PackedInt32Array([1, 2])
	var paths: Array[StringName] = []
	assert_eq(registry.resolve_all(paths, out_numbers), OK)
	assert_eq(out_numbers.size(), 0)
	assert_push_error_count(0)


func test_resolve_all_reports_each_distinct_unknown_path_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var out_numbers: PackedInt32Array = PackedInt32Array([1, 2])
	var paths: Array[StringName] = [&"x", &"damage", &"y", &"z"]
	assert_eq(registry.resolve_all(paths, out_numbers), ERR_INVALID_DATA)
	assert_eq(out_numbers.size(), 0, "all or nothing: nothing is written")
	assert_push_error_count(3, "x, y and z once each")


func test_resolve_all_rejects_duplicated_paths_and_reports_each_once() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var out_numbers: PackedInt32Array = PackedInt32Array()
	var three_times: Array[StringName] = [&"damage", &"state", &"damage", &"damage"]
	assert_eq(registry.resolve_all(three_times, out_numbers), ERR_INVALID_DATA)
	assert_eq(out_numbers.size(), 0)
	assert_push_error_count(1, "damage three times is one report")
	var two_paths: Array[StringName] = [&"damage", &"damage", &"state", &"state"]
	assert_eq(registry.resolve_all(two_paths, out_numbers), ERR_INVALID_DATA)
	assert_push_error_count(3, "two more reports for two more distinct duplicates")


func test_resolve_all_with_unknown_and_duplicated_paths_reports_both_kinds() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	var out_numbers: PackedInt32Array = PackedInt32Array()
	var paths: Array[StringName] = [&"x", &"damage", &"damage"]
	assert_eq(registry.resolve_all(paths, out_numbers), ERR_INVALID_DATA)
	assert_push_error_count(2, "one unknown path, one duplicated path")


func test_has_path_has_migration_and_is_retired_are_silent() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"a"}
	var retired: Array[StringName] = [&"gone"]
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var config: CattleIronConfig = _build_config_from_paths([&"a", &"a.b"], migrations, retired)
	assert_eq(registry.load_config(config), OK)
	assert_true(registry.has_path(&"a"))
	assert_true(registry.has_path(&"a.b"))
	assert_false(registry.has_path(&"old_a"))
	assert_false(registry.has_path(&"gone"))
	assert_false(registry.has_path(&"Bad Path"))
	assert_true(registry.has_migration(&"old_a"))
	assert_false(registry.has_migration(&"a"))
	assert_false(registry.has_migration(&"gone"))
	assert_true(registry.is_retired(&"gone"))
	assert_false(registry.is_retired(&"a"))
	assert_false(registry.is_retired(&"old_a"))
	assert_push_error_count(0, "silent by design")


func test_get_path_out_of_range_returns_empty_and_reports() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.get_path(-1), &"")
	assert_eq(registry.get_path(5), &"")
	assert_eq(registry.get_path(4), &"state", "last valid number")
	assert_push_error_count(2)


func test_get_parent_out_of_range_returns_minus_one_and_reports() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_eq(registry.get_parent(-1), -1)
	assert_eq(registry.get_parent(5), -1)
	assert_push_error_count(2)


func test_is_descendant_out_of_range_returns_false_and_reports() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry(_example_paths())
	assert_false(registry.is_descendant(-1, 0))
	assert_false(registry.is_descendant(1, -1))
	assert_false(registry.is_descendant(5, 0))
	assert_false(registry.is_descendant(1, 5))
	assert_push_error_count(4)


func test_migrate_returns_live_migrated_and_empty_paths() -> void:
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"a"}
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var config: CattleIronConfig = _build_config_from_paths([&"a"], migrations, [&"gone"])
	assert_eq(registry.load_config(config), OK)
	assert_eq(registry.migrate(&"a"), &"a", "a live path migrates to itself")
	assert_eq(registry.migrate(&"old_a"), &"a", "an old path migrates to its new path")
	assert_push_error_count(0)
	assert_eq(registry.migrate(&"gone"), &"", "a retired path has no live path")
	assert_eq(registry.migrate(&"nope"), &"", "an unknown path has no live path")
	assert_push_error_count(2)


func test_load_from_project_settings_loads_the_config_from_a_plain_path() -> void:
	var path: String = _save_temp_resource(_build_config_from_paths(_example_paths()))
	ProjectSettings.set_setting(_SETTING, path)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), OK)
	assert_true(registry.is_valid())
	assert_eq(registry.get_tag_count(), 5)
	assert_eq(registry.resolve(&"damage.ice"), 2)


func test_load_from_project_settings_already_loaded_is_checked_first() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([&"a"])
	ProjectSettings.set_setting(_SETTING, null)
	assert_eq(registry.load_from_project_settings(), ERR_ALREADY_EXISTS)
	assert_push_error_count(1)


func test_load_from_project_settings_missing_setting_is_does_not_exist() -> void:
	ProjectSettings.set_setting(_SETTING, null)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_DOES_NOT_EXIST)
	assert_false(registry.is_valid())
	assert_push_error_count(1)


func test_load_from_project_settings_value_that_is_not_a_string_is_invalid_data() -> void:
	ProjectSettings.set_setting(_SETTING, 5)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_INVALID_DATA)
	assert_push_error_count(1)


func test_load_from_project_settings_empty_string_is_invalid_data() -> void:
	ProjectSettings.set_setting(_SETTING, "")
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_INVALID_DATA)
	assert_push_error_count(1)


func test_load_from_project_settings_file_that_does_not_load_is_file_cant_open() -> void:
	ProjectSettings.set_setting(_SETTING, "user://cattle_iron_missing_file.tres")
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_FILE_CANT_OPEN)
	assert_false(registry.is_valid())
	assert_push_error_count(1)


func test_load_from_project_settings_resource_that_is_not_a_config_is_invalid_data() -> void:
	var path: String = _save_temp_resource(_build_library([&"a"]))
	ProjectSettings.set_setting(_SETTING, path)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_INVALID_DATA)
	assert_false(registry.is_valid())
	assert_push_error_count(1)


func test_load_from_project_settings_validation_failure_is_invalid_data() -> void:
	var path: String = _save_temp_resource(_build_config_from_paths([&"A"]))
	ProjectSettings.set_setting(_SETTING, path)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_from_project_settings(), ERR_INVALID_DATA)
	assert_false(registry.is_valid())
	assert_push_error_count(1, "the malformed path is the only report")


func test_load_from_project_settings_failed_then_successful_on_the_same_registry() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	ProjectSettings.set_setting(_SETTING, null)
	assert_eq(registry.load_from_project_settings(), ERR_DOES_NOT_EXIST)
	var path: String = _save_temp_resource(_build_config_from_paths([&"a"]))
	ProjectSettings.set_setting(_SETTING, path)
	assert_eq(registry.load_from_project_settings(), OK)
	assert_true(registry.is_valid())
	assert_push_error_count(1)


func test_load_config_from_another_thread_is_unavailable_and_changes_nothing() -> void:
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	var config: CattleIronConfig = _build_config_from_paths([&"a"])
	assert_eq(_load_config_on_thread(registry, config), ERR_UNAVAILABLE)
	assert_false(registry.is_valid())
	assert_push_error_count(1)
	assert_eq(registry.load_config(config), OK, "the main thread can still load")


func test_thread_check_comes_before_parameter_and_state_checks() -> void:
	var registry: CattleIronRegistry = _build_loaded_registry([&"a"])
	assert_eq(_load_config_on_thread(registry, null), ERR_UNAVAILABLE)
	assert_push_error_count(1)


func test_load_from_project_settings_from_another_thread_is_unavailable() -> void:
	var path: String = _save_temp_resource(_build_config_from_paths([&"a"]))
	ProjectSettings.set_setting(_SETTING, path)
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(_load_settings_on_thread(registry), ERR_UNAVAILABLE)
	assert_false(registry.is_valid())
	assert_push_error_count(1)


func _run_reader(
		registry: CattleIronRegistry,
		paths: Array[StringName],
		parents: PackedInt32Array,
		descendant_flags: PackedInt32Array,
		expected_hash: PackedByteArray,
) -> int:
	var mismatches: int = 0
	var count: int = paths.size()
	for _repetition: int in 20:
		for number: int in count:
			if registry.resolve(paths[number]) != number:
				mismatches += 1
			if registry.get_path(number) != paths[number]:
				mismatches += 1
			if not registry.has_path(paths[number]):
				mismatches += 1
			if registry.get_parent(number) != parents[number]:
				mismatches += 1
			var ancestor: int = (number * 7) % count
			var flag: int = 1 if registry.is_descendant(number, ancestor) else 0
			if flag != descendant_flags[number]:
				mismatches += 1
			if registry.migrate(paths[number]) != paths[number]:
				mismatches += 1
		if registry.get_table_hash() != expected_hash:
			mismatches += 1
		if registry.get_tag_count() != count:
			mismatches += 1
		if not registry.is_valid():
			mismatches += 1
		if registry.has_path(&"not_a_tag"):
			mismatches += 1
		if not registry.has_migration(&"old_a"):
			mismatches += 1
		if registry.migrate(&"old_a") != &"t0.c0.g0":
			mismatches += 1
		if not registry.is_retired(&"gone"):
			mismatches += 1
	return mismatches


func test_concurrent_reads_from_several_threads_match_the_main_thread() -> void:
	var paths: Array[StringName] = _build_benchmark_paths()
	var migrations: Dictionary[StringName, StringName] = {&"old_a": &"t0.c0.g0"}
	var retired: Array[StringName] = [&"gone"]
	var registry: CattleIronRegistry = CattleIronRegistry.new()
	assert_eq(registry.load_config(_build_config_from_paths(paths, migrations, retired)), OK)
	assert_eq(registry.get_tag_count(), 1000)
	var sorted_paths: Array[StringName] = []
	for number: int in registry.get_tag_count():
		sorted_paths.append(registry.get_path(number))
	var parent_list: Array[int] = []
	var flag_list: Array[int] = []
	for number: int in sorted_paths.size():
		parent_list.append(registry.get_parent(number))
		var ancestor: int = (number * 7) % sorted_paths.size()
		flag_list.append(1 if registry.is_descendant(number, ancestor) else 0)
	var parents: PackedInt32Array = PackedInt32Array(parent_list)
	var descendant_flags: PackedInt32Array = PackedInt32Array(flag_list)
	var expected_hash: PackedByteArray = registry.get_table_hash()
	var threads: Array[Thread] = []
	for _index: int in 4:
		var thread: Thread = Thread.new()
		var start_error: Error = thread.start(
				_run_reader.bind(registry, sorted_paths, parents, descendant_flags, expected_hash))
		assert_eq(start_error, OK, "thread started")
		threads.append(thread)
	for thread: Thread in threads:
		var mismatches: int = thread.wait_to_finish()
		assert_eq(mismatches, 0, "no result differed from the main thread")
	assert_push_error_count(0, "valid reads never report")
