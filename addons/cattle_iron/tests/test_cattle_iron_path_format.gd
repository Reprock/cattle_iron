## Tests for CattleIronRegistry.is_well_formed_path(), written from the CattleIron tag system
## spec (sections Path format, Registry Public API, Error reporting and Test plan).
extends GutTest

var _thread_paths: Array[StringName] = []


func before_each() -> void:
	_thread_paths.clear()


func _repeat(letter: String, times: int) -> String:
	return letter.repeat(times)


func _segments(count: int) -> StringName:
	var text: String = ""
	for position: int in count:
		if position > 0:
			text += "."
		text += "s%d" % position
	return StringName(text)


func _long_path(length: int) -> StringName:
	var first_length: int = 31
	var second_length: int = length - first_length - 1
	return StringName(_repeat("k", first_length) + "." + _repeat("k", second_length))


func _valid_paths() -> Array[StringName]:
	return [
		&"a",
		&"z",
		&"a1",
		&"a_b",
		&"a_1",
		&"a1_b2_c3",
		&"abc_def",
		&"a.b",
		&"a.b_c.d9",
		&"damage.fire",
		&"damage_over_time",
		&"a.b.c.d.e.f.g.h",
		_segments(8),
	]


func _malformed_paths() -> Array[StringName]:
	return [
		&"",
		&"A",
		&"a.B",
		&"aB",
		&"1",
		&"1a",
		&"a.1b",
		&"_a",
		&"a._b",
		&"a_",
		&"a_.b",
		&"a__b",
		&"a___b",
		&".",
		&".a",
		&"a.",
		&"a..b",
		&"..",
		&"a b",
		&" a",
		&"a ",
		&"a-b",
		&"a:b",
		&"a/b",
		&"a\\b",
		&"a,b",
		&"a!",
		StringName("a" + String.chr(233)),
		StringName("a" + String.chr(0x4e2d)),
		StringName("a\n"),
		_segments(9),
		_long_path(65),
	]


func _thread_task(box: Array[int]) -> void:
	for path: StringName in _thread_paths:
		box.append(1 if CattleIronRegistry.is_well_formed_path(path) else 0)


func _thread_results(paths: Array[StringName]) -> Array[int]:
	_thread_paths = paths
	var box: Array[int] = []
	var thread: Thread = Thread.new()
	var start_error: Error = thread.start(_thread_task.bind(box))
	if start_error != OK:
		fail_test("test setup: thread did not start")
		return box
	var _thread_return: Variant = thread.wait_to_finish()
	return box


func test_well_formed_paths_are_accepted() -> void:
	for path: StringName in _valid_paths():
		assert_true(CattleIronRegistry.is_well_formed_path(path), "path '%s'" % path)


func test_malformed_paths_are_refused() -> void:
	for path: StringName in _malformed_paths():
		assert_false(CattleIronRegistry.is_well_formed_path(path), "path '%s'" % path)


func test_an_empty_path_is_refused() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(&""))


func test_uppercase_breaks_the_format() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(&"Damage"))
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage.Fire"))
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage.fiRe"))


func test_a_segment_must_start_with_a_letter() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(&"1damage"))
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage.1fire"))
	assert_true(CattleIronRegistry.is_well_formed_path(&"damage1.fire2"))


func test_underscores_only_sit_between_words() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(&"_damage"), "leading")
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage_"), "trailing")
	assert_false(CattleIronRegistry.is_well_formed_path(&"dam__age"), "repeated")
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage._fire"), "leading in a segment")
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage_.fire"), "trailing in a segment")
	assert_true(CattleIronRegistry.is_well_formed_path(&"dam_age"), "single")


func test_dots_only_sit_between_segments() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(&".damage"), "leading")
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage."), "trailing")
	assert_false(CattleIronRegistry.is_well_formed_path(&"damage..fire"), "empty segment")
	assert_false(CattleIronRegistry.is_well_formed_path(&"."), "only a dot")


func test_other_characters_are_refused() -> void:
	var characters: Array[String] = [" ", "-", ":", "/", "\\", "!", "*", "'", "\"", "\t", "\n"]
	for character: String in characters:
		var path: StringName = StringName("a" + character + "b")
		assert_false(CattleIronRegistry.is_well_formed_path(path), "character code %d"
				% character.unicode_at(0))


func test_non_ascii_letters_are_refused() -> void:
	assert_false(CattleIronRegistry.is_well_formed_path(StringName("a" + String.chr(233))))
	assert_false(CattleIronRegistry.is_well_formed_path(StringName(String.chr(233) + "a")))
	assert_false(CattleIronRegistry.is_well_formed_path(StringName("a" + String.chr(0x4e2d))))


func test_eight_segments_pass_and_nine_fail() -> void:
	assert_true(CattleIronRegistry.is_well_formed_path(_segments(8)), "eight")
	assert_false(CattleIronRegistry.is_well_formed_path(_segments(9)), "nine")
	assert_false(CattleIronRegistry.is_well_formed_path(_segments(12)), "twelve")


func test_64_characters_pass_and_65_fail() -> void:
	assert_eq(String(_long_path(64)).length(), 64)
	assert_eq(String(_long_path(65)).length(), 65)
	assert_true(CattleIronRegistry.is_well_formed_path(_long_path(64)), "64")
	assert_false(CattleIronRegistry.is_well_formed_path(_long_path(65)), "65")


func test_a_single_segment_of_64_characters_passes_and_65_fails() -> void:
	var at_limit: StringName = StringName(_repeat("k", 64))
	var past_limit: StringName = StringName(_repeat("k", 65))
	assert_true(CattleIronRegistry.is_well_formed_path(at_limit), "64")
	assert_false(CattleIronRegistry.is_well_formed_path(past_limit), "65")


func test_the_length_limit_counts_the_dots() -> void:
	var at_limit_text: String = ""
	for _segment: int in 7:
		at_limit_text += _repeat("k", 8) + "."
	at_limit_text += "k"
	var at_limit: StringName = StringName(at_limit_text)
	var past_limit: StringName = StringName(at_limit_text + "k")
	assert_eq(at_limit_text.length(), 64)
	assert_true(CattleIronRegistry.is_well_formed_path(_segments(8)), "eight short segments")
	assert_true(CattleIronRegistry.is_well_formed_path(at_limit), "eight segments, 64 characters")
	assert_false(CattleIronRegistry.is_well_formed_path(past_limit), "eight segments, 65")


func test_checking_paths_never_reports_an_error() -> void:
	for path: StringName in _valid_paths():
		var _was_well_formed: bool = CattleIronRegistry.is_well_formed_path(path)
	for path: StringName in _malformed_paths():
		var _was_malformed: bool = CattleIronRegistry.is_well_formed_path(path)
	assert_push_error_count(0)


func test_the_check_needs_no_registry_instance() -> void:
	assert_true(CattleIronRegistry.is_well_formed_path(&"a.b"))
	assert_false(CattleIronRegistry.is_well_formed_path(&"A.b"))
	assert_push_error_count(0)


func test_results_from_another_thread_match_the_main_thread() -> void:
	var paths: Array[StringName] = []
	var expected: Array[int] = []
	for path: StringName in _valid_paths():
		paths.append(path)
		expected.append(1)
	for path: StringName in _malformed_paths():
		paths.append(path)
		expected.append(0)
	var results: Array[int] = _thread_results(paths)
	assert_eq(results, expected)
	assert_push_error_count(0)
