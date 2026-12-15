@tool
class_name CattleIronConfig
extends Resource
## The root resource of a CattleIron project: the tag libraries, the migration table and the
## retired paths.
##
## The project setting [code]cattle_iron/root_library[/code] points to this resource.

## The tag libraries the registry loads. A config with no libraries is valid.
@export var libraries: Array[CattleIronTagLibrary] = []

## Renamed tags: old path to new path. Saved data holding an old path loads under the new path.
@export var migrations: Dictionary[StringName, StringName] = {}

## Paths removed on purpose. Saved data holding a retired path loads without it.
@export var retired: Array[StringName] = []
