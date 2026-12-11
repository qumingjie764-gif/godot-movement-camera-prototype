class_name NoiseBus
## Broadcasts sounds that the AI can react to: footsteps, alarms, explosions.
##
## Any node in the GROUP group with a hear_noise(origin, radius, source) method
## is a listener. Node3D listeners only hear noises within `radius`; other
## listeners (such as the Director) hear every noise.

const GROUP: StringName = &"noise_listeners"


## Sends a noise to every listener in range. Returns how many listeners heard it.
static func emit(tree: SceneTree, origin: Vector3, radius: float, source: Node = null) -> int:
	var heard := 0
	for listener in tree.get_nodes_in_group(GROUP):
		if listener == source or not listener.has_method("hear_noise"):
			continue
		if listener is Node3D and (listener as Node3D).global_position.distance_to(origin) > radius:
			continue
		listener.hear_noise(origin, radius, source)
		heard += 1
	return heard
