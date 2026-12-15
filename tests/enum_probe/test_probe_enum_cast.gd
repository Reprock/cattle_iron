## Probe: whether an enum value with no matching member can be built without a parse error
## when the integer comes from a variable or a function, and whether the value survives.
extends GutTest


func _raw_value() -> int:
	return 99


func test_cast_from_an_int_variable_keeps_the_value() -> void:
	var raw_value: int = 99
	var bad_mode: CattleIronTagSet.Match = raw_value as CattleIronTagSet.Match
	assert_eq(int(bad_mode), 99, "the value is kept")


func test_cast_from_a_function_result_keeps_the_value() -> void:
	var bad_mode: CattleIronTagSet.Match = _raw_value() as CattleIronTagSet.Match
	assert_eq(int(bad_mode), 99, "the value is kept")
