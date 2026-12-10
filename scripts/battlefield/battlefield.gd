class_name Battlefield
extends Node3D
## Root of the greybox battlefield. Bakes the navigation mesh from the level's
## static colliders when the scene starts, so moving a box in the editor never
## leaves a stale navmesh behind.

## Emitted after the navigation mesh has been baked.
signal navigation_baked

@export var navigation_region: NavigationRegion3D


func _ready() -> void:
	if navigation_region == null:
		navigation_region = get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	assert(navigation_region != null, "Battlefield needs a NavigationRegion3D.")
	navigation_region.bake_finished.connect(navigation_baked.emit, CONNECT_ONE_SHOT)
	navigation_region.bake_navigation_mesh(false)
