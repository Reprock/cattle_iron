@tool
class_name CattleIronTagLibrary
extends Resource
## A list of tag paths.
##
## A library only names tags. The registry loads the libraries listed in a [CattleIronConfig].
## A library may be empty.

## The dot-path names of the tags this library defines (for example [code]damage.fire[/code]).
@export var paths: Array[StringName] = []
