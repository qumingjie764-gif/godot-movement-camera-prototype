class_name CameraRig
extends Node3D
## Third-person orbit camera.
##
## Hierarchy: CameraRig (yaw) -> SpringArm3D (pitch) -> Camera3D.
## The SpringArm3D shortens itself when geometry is between the target and the
## camera, so the camera never ends up inside walls.

## Node to follow (usually the player).
@export var target: Node3D
## Height above the target's origin that the camera orbits around.
@export_range(0.0, 10.0, 0.05) var pivot_height: float = 1.5

@export_group("Mouse look")
## Radians of rotation per pixel of mouse movement.
@export_range(0.0001, 0.05, 0.0001) var mouse_sensitivity: float = 0.0025
@export_range(-89.0, 0.0, 1.0) var min_pitch_degrees: float = -70.0
@export_range(0.0, 89.0, 1.0) var max_pitch_degrees: float = 60.0

@export_group("Zoom")
## Closest zoom (m). Raising it past max_distance raises max_distance too.
@export_range(0.5, 50.0, 0.1) var min_distance: float = 1.5:
	set(value):
		min_distance = value
		if max_distance < min_distance:
			max_distance = min_distance
## Farthest zoom (m). Lowering it below min_distance lowers min_distance too.
@export_range(0.5, 100.0, 0.1) var max_distance: float = 10.0:
	set(value):
		max_distance = value
		if min_distance > max_distance:
			min_distance = max_distance
## Distance change per scroll-wheel notch.
@export_range(0.05, 5.0, 0.05) var zoom_step: float = 0.75
## Higher is snappier; the arm eases toward the requested distance. Must be above 0 or zoom never moves.
@export_range(0.1, 100.0, 0.1) var zoom_smoothing: float = 12.0
## Initial distance (m); clamped into [min_distance, max_distance] on _ready.
@export_range(0.5, 100.0, 0.1) var start_distance: float = 5.0

@export_group("Follow")
## Higher is snappier; 0 disables smoothing and snaps to the target.
@export_range(0.0, 100.0, 0.1) var follow_smoothing: float = 14.0

@onready var _arm: SpringArm3D = $SpringArm3D

var _yaw: float = 0.0
var _pitch: float = deg_to_rad(-20.0)
var _desired_distance: float


func _ready() -> void:
	# Moved every rendered frame, so opt out of physics interpolation.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_desired_distance = clampf(start_distance, min_distance, max_distance)
	_arm.spring_length = _desired_distance
	if target is CollisionObject3D:
		_arm.add_excluded_object((target as CollisionObject3D).get_rid())
	if target != null:
		global_position = _target_pivot()
	_apply_rotation()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		look(motion.relative * mouse_sensitivity)
	elif event.is_action_pressed("zoom_in"):
		zoom(-zoom_step)
	elif event.is_action_pressed("zoom_out"):
		zoom(zoom_step)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if target != null:
		var goal := _target_pivot()
		if follow_smoothing <= 0.0:
			global_position = goal
		else:
			global_position = global_position.lerp(goal, 1.0 - exp(-follow_smoothing * delta))
	# Ease the arm's maximum length. Collisions still shorten it below this.
	_arm.spring_length = lerpf(_arm.spring_length, _desired_distance, 1.0 - exp(-zoom_smoothing * delta))


## Rotates the camera by a (yaw, pitch) delta in radians.
func look(delta_angles: Vector2) -> void:
	_yaw -= delta_angles.x
	_pitch = clampf(_pitch - delta_angles.y, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))
	_apply_rotation()


## Changes the requested camera distance by `amount` metres (clamped).
func zoom(amount: float) -> void:
	_desired_distance = clampf(_desired_distance + amount, min_distance, max_distance)


func get_desired_distance() -> float:
	return _desired_distance


## Current distance between the pivot and the camera after collision.
func get_actual_distance() -> float:
	return _arm.get_hit_length()


func _apply_rotation() -> void:
	rotation.y = _yaw
	_arm.rotation.x = _pitch


func _target_pivot() -> Vector3:
	# Use the interpolated position so the camera is smooth at any frame rate.
	return target.get_global_transform_interpolated().origin + Vector3.UP * pivot_height
