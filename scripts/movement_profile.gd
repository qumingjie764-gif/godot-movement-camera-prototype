class_name MovementProfile
extends Resource
## A bundle of movement parameters. The player swaps between two of these
## (see resources/heavy_profile.tres and resources/light_profile.tres) to show
## two different movement "feels" using exactly the same code.

## Display name shown in the on-screen status line.
@export var display_name: String = "Profile"

@export_group("Speed")
## Top horizontal speed while walking (m/s). Raising it past sprint_speed raises sprint_speed too.
@export_range(0.5, 30.0, 0.1) var walk_speed: float = 5.0:
	set(value):
		walk_speed = value
		sprint_speed = maxf(sprint_speed, walk_speed)
## Top horizontal speed while the sprint key is held (m/s). Never below walk_speed.
@export_range(0.5, 40.0, 0.1) var sprint_speed: float = 8.0:
	set(value):
		sprint_speed = maxf(value, walk_speed)

@export_group("Responsiveness")
## How quickly speed builds up toward the target while input is held (m/s^2).
@export_range(1.0, 200.0, 0.5) var acceleration: float = 30.0
## How quickly speed drops to zero when there is no input (m/s^2).
@export_range(1.0, 200.0, 0.5) var deceleration: float = 40.0
## How quickly the character turns to face its movement direction (rad/s).
@export_range(0.5, 40.0, 0.1) var turn_rate: float = 12.0
## Fraction of acceleration/deceleration that still applies while airborne.
@export_range(0.0, 1.0, 0.01) var air_control: float = 0.5

@export_group("Jump")
## Upward velocity applied when jumping (m/s).
@export_range(1.0, 20.0, 0.1) var jump_velocity: float = 7.0
## Multiplier on the project gravity while this profile is active.
@export_range(0.25, 3.0, 0.05) var gravity_scale: float = 1.0
