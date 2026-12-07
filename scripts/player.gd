class_name Player
extends CharacterBody3D
## Third-person character controller.
##
## Movement is camera-relative. Two MovementProfile resources provide the
## "heavy" and "light" feels; pressing the toggle action swaps between them.

signal profile_changed(profile: MovementProfile)

## Direction the Visual model faces at zero rotation (the FacingMarker sits on this side).
const MODEL_FORWARD: Vector3 = Vector3.FORWARD

@export var heavy_profile: MovementProfile
@export var light_profile: MovementProfile
## Start with the light profile instead of the heavy one.
@export var start_light: bool = false
## Base gravity in m/s^2 (scaled by the active profile's gravity_scale).
@export_range(0.0, 100.0, 0.1) var gravity: float = 20.0
## Obstacles up to this height are stepped over automatically (stairs, curbs).
@export_range(0.0, 2.0, 0.05) var max_step_height: float = 0.4:
	set(value):
		max_step_height = value
		_sync_floor_snap()
## Falling below this height respawns the player.
@export_range(-1000.0, 0.0, 1.0) var kill_height: float = -25.0

@onready var _visual: Node3D = $Visual

## The active profile. Assign it to switch feels; `profile_changed` fires on every assignment.
var profile: MovementProfile:
	set(value):
		assert(value != null, "Player.profile must not be null; assign a MovementProfile (see heavy_profile / light_profile).")
		profile = value
		profile_changed.emit(profile)

var _spawn_transform: Transform3D
var _sprinting: bool = false

## Extra snap distance beyond max_step_height so the body stays glued to the
## ground when stepping down a step of that height.
const STEP_SNAP_PADDING: float = 0.05


func _ready() -> void:
	assert(heavy_profile != null and light_profile != null,
			"Player needs both heavy_profile and light_profile assigned (see scenes/player.tscn).")
	_spawn_transform = global_transform
	_sync_floor_snap()
	profile = light_profile if start_light else heavy_profile


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_profile"):
		profile = light_profile if profile == heavy_profile else heavy_profile
	elif event.is_action_pressed("respawn"):
		respawn()


func _physics_process(delta: float) -> void:
	_apply_gravity(delta)
	_apply_jump()
	_apply_horizontal_movement(delta)
	_try_step_up(delta)
	move_and_slide()
	if global_position.y < kill_height:
		respawn()


func respawn() -> void:
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	reset_physics_interpolation()


## Horizontal speed in m/s (ignores falling or jumping).
func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_sprinting() -> bool:
	return _sprinting


func _sync_floor_snap() -> void:
	floor_snap_length = max_step_height + STEP_SNAP_PADDING


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * profile.gravity_scale * delta


func _apply_jump() -> void:
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = profile.jump_velocity


func _apply_horizontal_movement(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := _camera_relative_direction(input)
	_sprinting = Input.is_action_pressed("sprint") and direction != Vector3.ZERO

	var top_speed := profile.sprint_speed if _sprinting else profile.walk_speed
	var control := 1.0 if is_on_floor() else profile.air_control
	var rate := (profile.acceleration if direction != Vector3.ZERO else profile.deceleration) * control

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(direction * top_speed, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if direction != Vector3.ZERO:
		_turn_toward(direction, delta)


## Lifts the body over a low ledge directly in its path. The floor snap done by
## move_and_slide() then settles it on top of the step. Slopes and walls are
## left to normal collision handling.
func _try_step_up(delta: float) -> void:
	if not is_on_floor() or velocity.y > 0.0:
		return
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if motion.length_squared() < 0.000001:
		return
	var hit := KinematicCollision3D.new()
	if not test_move(global_transform, motion, hit):
		return
	if hit.get_normal().y >= cos(floor_max_angle):
		return # A walkable slope, not a step.
	var lift := Vector3.UP * max_step_height
	if test_move(global_transform, lift):
		return # Something overhead.
	if test_move(global_transform.translated(lift), motion):
		return # Still blocked: a wall or a ledge that is too high.
	global_position += lift


## Converts a 2D input vector into a world-space direction relative to the
## active camera's yaw. Falls back to world axes if there is no camera.
func _camera_relative_direction(input: Vector2) -> Vector3:
	if input == Vector2.ZERO:
		return Vector3.ZERO
	var yaw_basis := Basis.IDENTITY
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		yaw_basis = Basis(Vector3.UP, camera.global_rotation.y)
	return (yaw_basis * Vector3(input.x, 0.0, input.y)).normalized()


func _turn_toward(direction: Vector3, delta: float) -> void:
	var target_yaw := MODEL_FORWARD.signed_angle_to(direction, Vector3.UP)
	var diff := angle_difference(_visual.rotation.y, target_yaw)
	var step := profile.turn_rate * delta
	_visual.rotation.y += clampf(diff, -step, step)
