class_name Survivor
extends Player
## A playable character who survives by running, not fighting.
##
## Extends Player (movement, jump, step-up and camera-relative input stay
## exactly as they are) with:
## - an evade/dodge with brief invulnerability frames,
## - a stagger or knockdown when hit,
## - a downed state at zero health (slow crawl, bleed-out timer, revive()),
## - footstep noise while sprinting, which enemies can hear.

signal state_changed(new_state: State, old_state: State)
signal dodged(direction: Vector3)
signal downed
signal revived
## Emitted when a downed survivor is not revived before bleed_out_time.
signal bled_out

enum State { FREE, DODGE, STAGGER, KNOCKDOWN, DOWNED }

const GROUP: StringName = &"survivors"

@export_group("Evade")
## Speed of the dodge burst (m/s).
@export_range(1.0, 40.0, 0.5) var dodge_speed: float = 11.0
## How long the dodge burst lasts (s). Movement input is ignored during it.
@export_range(0.05, 1.5, 0.01) var dodge_duration: float = 0.32:
	set(value):
		dodge_duration = value
		iframe_duration = minf(iframe_duration, dodge_duration)
## Invulnerability window at the start of a dodge (s). Never longer than dodge_duration.
@export_range(0.0, 1.5, 0.01) var iframe_duration: float = 0.24:
	set(value):
		iframe_duration = minf(value, dodge_duration)
## Time after a dodge ends before the next one is allowed (s).
@export_range(0.0, 5.0, 0.05) var dodge_cooldown: float = 0.45

@export_group("Hit reactions")
## Hits that remove at least this many hit points knock the survivor down instead of staggering.
@export_range(1.0, 500.0, 1.0) var knockdown_damage: float = 30.0
## Control is lost for this long after a normal hit (s).
@export_range(0.0, 3.0, 0.05) var stagger_duration: float = 0.35
## Control is lost for this long after a knockdown (s).
@export_range(0.0, 5.0, 0.05) var knockdown_duration: float = 1.1
## Invulnerability after any hit (s), so one attack cannot chain into another.
@export_range(0.0, 5.0, 0.05) var hit_grace_duration: float = 0.6
## How fast knockback slows down (m/s^2).
@export_range(1.0, 200.0, 1.0) var knockback_friction: float = 18.0

@export_group("Downed")
## Crawl speed while downed (m/s).
@export_range(0.0, 5.0, 0.05) var downed_crawl_speed: float = 0.8
## Seconds a downed survivor lasts before bled_out fires and they respawn. 0 disables bleed-out.
@export_range(0.0, 300.0, 1.0) var bleed_out_time: float = 45.0
## Fraction of max health restored by revive().
@export_range(0.05, 1.0, 0.05) var revive_health_fraction: float = 0.3

@export_group("Noise")
## Radius (m) of the footstep noise made while sprinting. 0 makes sprinting silent.
## Keep it below Director.crescendo_loudness (40 m), or every sprint footstep sets off a crescendo.
@export_range(0.0, 100.0, 0.5) var sprint_noise_radius: float = 14.0
## Seconds between sprint footstep noises.
@export_range(0.05, 5.0, 0.05) var sprint_noise_interval: float = 0.5

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox

var state: State = State.FREE

var _state_time_left: float = 0.0
var _dodge_direction: Vector3 = Vector3.ZERO
var _iframes_left: float = 0.0
var _grace_left: float = 0.0
var _dodge_cooldown_left: float = 0.0
var _bleed_out_left: float = 0.0
var _noise_left: float = 0.0


func _ready() -> void:
	super()
	add_to_group(GROUP)
	health.died.connect(_on_died)
	hurtbox.hit_received.connect(_on_hit_received)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("dodge"):
		dodge(_input_direction())
		return
	super(event)


func _physics_process(delta: float) -> void:
	_tick_timers(delta)
	super(delta)
	_emit_footstep_noise(delta)


## Starts a dodge along `direction` (world space; flattened). A zero direction
## dodges backward from the way the model faces. Returns false if not allowed.
func dodge(direction: Vector3 = Vector3.ZERO) -> bool:
	if not can_dodge():
		return false
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		flat = -(_visual.global_basis * MODEL_FORWARD)
		flat.y = 0.0
	_dodge_direction = flat.normalized()
	_iframes_left = iframe_duration
	_set_state(State.DODGE, dodge_duration)
	_update_invulnerability()
	dodged.emit(_dodge_direction)
	return true


func can_dodge() -> bool:
	return state == State.FREE and _dodge_cooldown_left <= 0.0 and is_on_floor()


func is_downed() -> bool:
	return state == State.DOWNED


## True while hits are ignored (dodge i-frames or post-hit grace).
func is_invulnerable() -> bool:
	return health.invulnerable


## Gets a downed survivor back on their feet with revive_health_fraction of their health.
func revive() -> void:
	if state != State.DOWNED:
		return
	health.revive(revive_health_fraction)
	_grace_left = hit_grace_duration
	_set_state(State.FREE)
	_update_invulnerability()
	revived.emit()


func respawn() -> void:
	super()
	if not is_node_ready():
		return
	health.reset()
	_iframes_left = 0.0
	_grace_left = 0.0
	_dodge_cooldown_left = 0.0
	_set_state(State.FREE)
	_update_invulnerability()


func get_state_name() -> String:
	return State.keys()[state]


## Seconds until the next dodge is allowed (0 when ready).
func get_dodge_cooldown_left() -> float:
	return _dodge_cooldown_left


## Seconds until bleed-out while downed (0 otherwise).
func get_bleed_out_left() -> float:
	return _bleed_out_left if state == State.DOWNED else 0.0


# --- Player hooks -----------------------------------------------------------

func _apply_jump() -> void:
	if state == State.FREE:
		super()


func _apply_horizontal_movement(delta: float) -> void:
	match state:
		State.FREE:
			super(delta)
		State.DODGE:
			_sprinting = false
			velocity.x = _dodge_direction.x * dodge_speed
			velocity.z = _dodge_direction.z * dodge_speed
		State.STAGGER, State.KNOCKDOWN:
			_sprinting = false
			var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, knockback_friction * delta)
			velocity.x = horizontal.x
			velocity.z = horizontal.z
		State.DOWNED:
			_sprinting = false
			var direction := _input_direction()
			var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(
					direction * downed_crawl_speed, knockback_friction * delta)
			velocity.x = horizontal.x
			velocity.z = horizontal.z
			if direction != Vector3.ZERO:
				_turn_toward(direction, delta)


# --- Internals --------------------------------------------------------------

func _input_direction() -> Vector3:
	return _camera_relative_direction(Input.get_vector("move_left", "move_right", "move_forward", "move_back"))


func _tick_timers(delta: float) -> void:
	_iframes_left = maxf(0.0, _iframes_left - delta)
	_grace_left = maxf(0.0, _grace_left - delta)
	if state == State.FREE:
		_dodge_cooldown_left = maxf(0.0, _dodge_cooldown_left - delta)
	if state == State.DOWNED:
		if bleed_out_time > 0.0:
			_bleed_out_left -= delta
			if _bleed_out_left <= 0.0:
				bled_out.emit()
				respawn()
	elif state != State.FREE:
		_state_time_left -= delta
		if _state_time_left <= 0.0:
			if state == State.DODGE:
				_dodge_cooldown_left = dodge_cooldown
			_set_state(State.FREE)
	_update_invulnerability()


func _update_invulnerability() -> void:
	health.invulnerable = _iframes_left > 0.0 or _grace_left > 0.0


func _set_state(new_state: State, duration: float = 0.0) -> void:
	_state_time_left = duration
	if new_state == state:
		return
	var old := state
	state = new_state
	state_changed.emit(new_state, old)


func _emit_footstep_noise(delta: float) -> void:
	if sprint_noise_radius <= 0.0 or not is_sprinting() or not is_on_floor():
		_noise_left = 0.0
		return
	_noise_left -= delta
	if _noise_left <= 0.0:
		_noise_left = sprint_noise_interval
		NoiseBus.emit(get_tree(), global_position, sprint_noise_radius, self)


func _on_hit_received(hit: HitData, applied: float) -> void:
	if state == State.DOWNED:
		return
	_iframes_left = 0.0
	_grace_left = hit_grace_duration
	velocity.x = hit.direction.x * hit.knockback
	velocity.z = hit.direction.z * hit.knockback
	if applied >= knockdown_damage:
		_set_state(State.KNOCKDOWN, knockdown_duration)
	else:
		_set_state(State.STAGGER, stagger_duration)
	_update_invulnerability()


func _on_died() -> void:
	_iframes_left = 0.0
	_grace_left = 0.0
	_bleed_out_left = bleed_out_time
	_set_state(State.DOWNED)
	_update_invulnerability()
	downed.emit()
