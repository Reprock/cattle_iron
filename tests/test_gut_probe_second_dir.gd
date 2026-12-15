## Throwaway probe: lives in res://tests/ to show that GUT runs several test directories.
extends GutTest


func test_second_directory_runs() -> void:
	pass_test("res://tests was picked up")
