class_name SightCheck
extends RefCounted
## A strict "could the camera see this spot?" test, used to place ambushers out of view.
##
## A single ray to one point misses an enemy whose head or feet poke past the edge of cover.
## This samples three heights (feet, chest, head) and calls the spot visible if ANY sample is
## inside the camera's frustum with a clear line of sight.

const SAMPLE_HEIGHTS: PackedFloat32Array = [0.2, 1.1, 2.2]


## True when none of the samples above `point` can be seen from `camera`. With no camera
## there is nobody to see it, so the spot counts as hidden.
static func is_hidden(camera: Camera3D, point: Vector3, collision_mask: int = Layers.WORLD) -> bool:
	if camera == null:
		return true
	var space := camera.get_world_3d().direct_space_state
	for height in SAMPLE_HEIGHTS:
		var sample := point + Vector3.UP * height
		if not camera.is_position_in_frustum(sample):
			continue
		var query := PhysicsRayQueryParameters3D.create(camera.global_position, sample, collision_mask)
		if space.intersect_ray(query).is_empty():
			return false
	return true
