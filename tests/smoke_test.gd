extends SceneTree
## Headless behaviour test. Run from the project root with:
##   godot --headless --script res://tests/smoke_test.gd
## Exits with code 0 when every check passes, 1 otherwise.

var _failures: int = 0
var _main: Node
var _player: Player
var _rig: CameraRig


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS  ", message)
	else:
		print("FAIL  ", message)
		_failures += 1


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _release_all() -> void:
	for action in ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint"]:
		Input.action_release(action)


func _place_player(pos: Vector3) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()
	_release_all()


func _tap(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)


func _measure_top_speed(sprint: bool) -> float:
	_place_player(Vector3(0, 0.05, 30))
	await _frames(5)
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	await _frames(90)
	var speed := _player.get_horizontal_speed()
	_release_all()
	await _frames(90)
	return speed


func _measure_jump_height() -> float:
	_place_player(Vector3(30, 0.05, 30))
	await _frames(10)
	var start_y := _player.global_position.y
	var peak := start_y
	Input.action_press("jump")
	for i in 120:
		await physics_frame
		peak = maxf(peak, _player.global_position.y)
		Input.action_release("jump")
	return peak - start_y


func _measure_turn_time() -> float:
	# Face -Z (default), then request +X. Returns frames until the visual faces it.
	_place_player(Vector3(0, 0.05, 20))
	await _frames(5)
	var visual: Node3D = _player.get_node("Visual")
	visual.rotation.y = 0.0
	Input.action_press("move_right")
	var frames := 0
	while absf(angle_difference(visual.rotation.y, -PI / 2.0)) > 0.05 and frames < 600:
		await physics_frame
		frames += 1
	_release_all()
	return float(frames)


## Walks forward for `frames` physics frames and returns the highest point reached.
func _walk_and_get_peak_height(start: Vector3, frames: int, sprint: bool = false) -> float:
	_place_player(start)
	await _frames(5)
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	var peak := 0.0
	for i in frames:
		await physics_frame
		peak = maxf(peak, _player.global_position.y)
	_release_all()
	return peak


func _run() -> void:
	# --- Input map ---
	for action in ["move_forward", "move_back", "move_left", "move_right", "jump",
			"sprint", "toggle_profile", "respawn", "zoom_in", "zoom_out"]:
		_check(InputMap.has_action(action), "input action defined: %s" % action)

	# --- Scene loads ---
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "main scene loads")
	_main = scene.instantiate()
	root.add_child(_main)
	_player = _main.get_node("Player")
	_rig = _main.get_node("CameraRig")
	await _frames(30)
	_check(_player.is_on_floor(), "player lands and stands on the floor")
	_check(_player.profile == _player.heavy_profile, "starts with the heavy profile")
	_check(get_first_node_in_group("level") != null, "level geometry is in the scene")

	# --- Profile property ---
	var emitted: Array[MovementProfile] = []
	_player.profile_changed.connect(func(p: MovementProfile) -> void: emitted.append(p))
	_player.profile = _player.light_profile
	_check(emitted == [_player.light_profile], "assigning Player.profile emits profile_changed exactly once")
	_player.profile = _player.heavy_profile

	# --- Walking and sprinting ---
	var walk := await _measure_top_speed(false)
	var sprint := await _measure_top_speed(true)
	var heavy_walk := _player.heavy_profile.walk_speed
	_check(absf(walk - heavy_walk) < 0.05, "heavy walk reaches top speed (%.2f vs %.2f)" % [walk, heavy_walk])
	var heavy_sprint := _player.heavy_profile.sprint_speed
	_check(absf(sprint - heavy_sprint) < 0.05, "heavy sprint reaches top speed (%.2f vs %.2f)" % [sprint, heavy_sprint])
	_check(_player.get_horizontal_speed() < 0.01, "player stops when input is released")

	# --- Export invariants ---
	var probe := MovementProfile.new()
	probe.sprint_speed = probe.walk_speed - 1.0
	_check(probe.sprint_speed >= probe.walk_speed, "sprint_speed cannot be set below walk_speed")
	probe.walk_speed = probe.sprint_speed + 5.0
	_check(probe.sprint_speed >= probe.walk_speed, "raising walk_speed past sprint_speed raises sprint_speed")
	var rig_probe := CameraRig.new()
	rig_probe.min_distance = rig_probe.max_distance + 5.0
	_check(rig_probe.min_distance <= rig_probe.max_distance, "raising min_distance past max_distance raises max_distance")
	rig_probe.max_distance = rig_probe.min_distance - 3.0
	_check(rig_probe.min_distance <= rig_probe.max_distance, "lowering max_distance below min_distance lowers min_distance")
	rig_probe.free()
	for profile_resource: MovementProfile in [_player.heavy_profile, _player.light_profile]:
		_check(profile_resource.sprint_speed >= profile_resource.walk_speed,
				"%s: sprint_speed >= walk_speed" % profile_resource.display_name)

	# --- Heavy vs light toggle ---
	var heavy_turn := await _measure_turn_time()
	var heavy_jump := await _measure_jump_height()
	_tap("toggle_profile")
	await _frames(2)
	_check(_player.profile == _player.light_profile, "toggle_profile switches to the light profile")
	var light_walk := await _measure_top_speed(false)
	var light_turn := await _measure_turn_time()
	var light_jump := await _measure_jump_height()
	_check(light_walk > walk + 1.0, "light walks faster than heavy (%.2f > %.2f)" % [light_walk, walk])
	_check(light_turn < heavy_turn, "light turns faster than heavy (%d < %d frames)" % [light_turn, heavy_turn])
	_check(light_jump > heavy_jump, "light jumps higher than heavy (%.2f > %.2f m)" % [light_jump, heavy_jump])
	_check(heavy_jump > 0.3, "heavy jump leaves the ground (%.2f m)" % heavy_jump)
	_tap("toggle_profile")
	await _frames(2)
	_check(_player.profile == _player.heavy_profile, "toggle_profile switches back to heavy")

	# --- Terrain: ramp, stairs ---
	# Gentle ramp (x=-18) rises toward +Z; face +Z by yawing the camera 180 degrees.
	_rig.look(Vector2(-PI, 0.0))
	await _frames(5)
	var ramp_y := await _walk_and_get_peak_height(Vector3(-18, 0.05, 3), 200, true)
	_check(ramp_y > 2.0, "player can walk up the gentle ramp (peak height %.2f m)" % ramp_y)
	# Face -Z again for the stairs at x=-8.
	_rig.look(Vector2(PI, 0.0))
	await _frames(5)
	var stairs_y := await _walk_and_get_peak_height(Vector3(-8, 0.05, -3), 300, false)
	_check(stairs_y > 2.0, "heavy player walks up the 7 stairs without jumping (peak height %.2f m)" % stairs_y)
	# A wall must still block: walk into the high box at (11, -8) which is 3 m tall.
	_place_player(Vector3(11, 0.05, -3))
	await _frames(5)
	Input.action_press("move_forward")
	await _frames(120)
	_check(_player.global_position.y < 0.5, "tall box blocks the player (height %.2f m)" % _player.global_position.y)
	_release_all()

	# --- Model facing ---
	var marker: Node3D = _player.get_node("Visual/FacingMarker")
	_check(marker.position.dot(Player.MODEL_FORWARD) > 0.0,
			"FacingMarker sits on the MODEL_FORWARD side of the model")

	# --- Camera ---
	_place_player(Vector3(0, 0.05, 30))
	await _frames(120)
	_check(_rig.get_actual_distance() > _rig.get_desired_distance() - 0.1,
			"camera at full distance in open space (%.2f m)" % _rig.get_actual_distance())
	var yaw_before := _rig.rotation.y
	_rig.look(Vector2(100.0 * _rig.mouse_sensitivity, 0.0))
	_check(not is_equal_approx(_rig.rotation.y, yaw_before), "mouse look changes the camera yaw")
	_rig.look(Vector2(-100.0 * _rig.mouse_sensitivity, 0.0))
	_rig.look(Vector2(0.0, 1000.0))
	_check(_rig.get_node("SpringArm3D").rotation.x >= deg_to_rad(_rig.min_pitch_degrees) - 0.001,
			"pitch is clamped to the minimum")
	_rig.look(Vector2(0.0, -1000.0))
	_check(_rig.get_node("SpringArm3D").rotation.x <= deg_to_rad(_rig.max_pitch_degrees) + 0.001,
			"pitch is clamped to the maximum")

	var before := _rig.get_desired_distance()
	_tap_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _frames(2)
	_check(_rig.get_desired_distance() < before, "scroll wheel up zooms in")
	_tap_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	_tap_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(2)
	_check(_rig.get_desired_distance() > before, "scroll wheel down zooms out")
	for i in 40:
		_rig.zoom(-1.0)
	_check(is_equal_approx(_rig.get_desired_distance(), _rig.min_distance), "zoom is clamped to the minimum")
	for i in 40:
		_rig.zoom(1.0)
	_check(is_equal_approx(_rig.get_desired_distance(), _rig.max_distance), "zoom is clamped to the maximum")
	_rig.zoom(-_rig.max_distance)
	_rig.zoom(5.0)

	# Camera collision: stand against the south boundary wall with the camera behind us.
	_rig.look(Vector2(0.0, -1000.0))
	_place_player(Vector3(0, 0.05, 39.2))
	await _frames(120)
	_check(_rig.get_actual_distance() < _rig.get_desired_distance() - 1.0,
			"camera is pulled in by a wall behind the player (%.2f of %.2f m)"
			% [_rig.get_actual_distance(), _rig.get_desired_distance()])

	# --- Step snap ---
	_check(is_equal_approx(_player.floor_snap_length, _player.max_step_height + Player.STEP_SNAP_PADDING),
			"floor_snap_length follows max_step_height (%.2f)" % _player.floor_snap_length)
	var authored_step := _player.max_step_height
	_player.max_step_height = 0.6
	_check(is_equal_approx(_player.floor_snap_length, 0.6 + Player.STEP_SNAP_PADDING),
			"changing max_step_height at runtime updates floor_snap_length")
	_player.max_step_height = authored_step

	# --- Respawn ---
	_place_player(Vector3(0, -30, 0))
	await _frames(3)
	_check(_player.global_position.y > -1.0, "falling out of the world respawns the player")

	print("")
	print("%s: %d failure(s)" % ["FAILED" if _failures > 0 else "ALL CHECKS PASSED", _failures])
	quit(1 if _failures > 0 else 0)


func _tap_wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
