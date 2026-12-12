class_name Enemy
extends CharacterBody3D
## A large creature that hunts survivors.
##
## State machine:
##   IDLE / PATROL -> (hears a noise) INVESTIGATE -> (sees a target) CHASE
##   CHASE -> (in range) WINDUP -> STRIKE -> RECOVER -> CHASE
##   AMBUSH (dormant, set by a Gate) -> spring() -> CHASE; a hit also wakes it
##   any living state -> STAGGER when enough damage lands quickly (poise break)
##   any state -> DEAD
## The windup is deliberately long and loud: a glowing tell grows over the head
## and the strike area lights up on the ground, and the enemy stops turning
## partway through so a well-timed dodge sideways or backward avoids the hit.
## Movement uses a NavigationAgent3D and falls back to steering straight at the
## destination until the navigation map is ready.

signal state_changed(new_state: State, old_state: State)
## Emitted now and then while waiting in ambush: a hook for a low growl sound, a readable hint.
signal growled

enum State { IDLE, PATROL, INVESTIGATE, AMBUSH, CHASE, WINDUP, STRIKE, RECOVER, STAGGER, DEAD }

const GROUP: StringName = &"enemies"
## Height of the model while crouched in ambush, as a fraction of standing height.
const AMBUSH_CROUCH: float = 0.75
## Direction the model faces at zero rotation.
const MODEL_FORWARD: Vector3 = Vector3.FORWARD

@export_group("Movement")
## Speed while patrolling or investigating (m/s).
@export_range(0.0, 20.0, 0.1) var walk_speed: float = 2.2
## Speed while chasing (m/s). Compare with the survivor's sprint speed: above it, sprinting alone does not shake it off.
@export_range(0.0, 30.0, 0.1) var chase_speed: float = 6.0
## Multiplier on chase_speed while the target is sprinting (1 = no change). Below 1 a sprinter can hold
## distance from a chaser, while a walking target is still caught at chase_speed.
@export_range(0.1, 1.0, 0.05) var sprint_chase_factor: float = 0.8
## How quickly speed changes (m/s^2).
@export_range(0.5, 200.0, 0.5) var acceleration: float = 18.0
## How fast the body turns toward where it is going (rad/s).
@export_range(0.1, 40.0, 0.1) var turn_rate: float = 5.0
@export_range(0.0, 100.0, 0.1) var gravity: float = 20.0

@export_group("Perception")
## How far it can see a target (m).
@export_range(1.0, 200.0, 0.5) var sight_range: float = 22.0
## Full width of the view cone (degrees).
@export_range(1.0, 360.0, 1.0) var sight_angle_degrees: float = 120.0
## Targets this close are noticed even outside the view cone (m).
@export_range(0.0, 20.0, 0.1) var proximity_sense_range: float = 3.0
## Height of the eyes above the body origin, for line-of-sight checks (m).
@export_range(0.0, 10.0, 0.1) var eye_height: float = 1.8
## Scales the radius of every noise it hears. 0 makes it deaf.
@export_range(0.0, 5.0, 0.05) var hearing_multiplier: float = 1.0
## Seconds without seeing the target before the chase becomes a search.
@export_range(0.1, 60.0, 0.1) var lose_target_time: float = 4.0
## Seconds it lingers at an investigated spot before going back to its patrol.
@export_range(0.0, 60.0, 0.5) var investigate_linger_time: float = 3.0

@export_group("Patrol")
## Marker3D children of this node are visited in order. Leave empty to stand guard.
@export var patrol_route: Node3D
## Seconds spent at each patrol point (and in IDLE before patrolling).
@export_range(0.0, 30.0, 0.1) var patrol_wait_time: float = 2.0

@export_group("Attack")
## Starts an attack when the target is within this distance (m).
@export_range(0.5, 20.0, 0.1) var attack_range: float = 2.6
## Telegraph length (s). The readable part of the attack: long enough to react to.
@export_range(0.05, 5.0, 0.05) var windup_time: float = 0.8
## Fraction of the windup during which it still turns to track the target; after that its aim is locked.
@export_range(0.0, 1.0, 0.05) var windup_tracking: float = 0.5
## How long the hitbox is live (s).
@export_range(0.02, 2.0, 0.01) var strike_time: float = 0.18
## Forward lunge speed during the strike (m/s).
@export_range(0.0, 40.0, 0.5) var lunge_speed: float = 7.0
## Vulnerable pause after a strike (s).
@export_range(0.0, 5.0, 0.05) var recovery_time: float = 0.9

@export_group("Ambush")
## Seconds between low growls while waiting in ambush (a hint; connect the growled signal to a sound).
@export_range(0.5, 30.0, 0.5) var ambush_growl_interval: float = 4.0
## Seconds a sprung enemy spends rising before it starts to move: a readable beat, no instant rushes.
@export_range(0.0, 3.0, 0.05) var spring_delay: float = 0.4

@export_group("Stagger")
## Damage that must land within poise_window seconds to stagger it.
@export_range(1.0, 5000.0, 1.0) var poise: float = 35.0
@export_range(0.1, 30.0, 0.1) var poise_window: float = 2.0
## How long a stagger lasts (s). Interrupts a windup.
@export_range(0.05, 10.0, 0.05) var stagger_time: float = 1.0

@export_group("Death")
## Seconds the body stays before it is removed.
@export_range(0.0, 60.0, 0.5) var corpse_time: float = 3.0

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox
@onready var hitbox: Hitbox = $Visual/Hitbox
@onready var _agent: NavigationAgent3D = $NavigationAgent3D
@onready var _visual: Node3D = $Visual
@onready var _tell: Node3D = $Visual/Tell
@onready var _strike_zone: Node3D = $Visual/StrikeZone

var state: State = State.IDLE
## Current quarry (a Survivor or, after being shot, an AllyFighter).
var target: Node3D

var _state_time: float = 0.0
var _last_known_position: Vector3
var _lost_timer: float = 0.0
var _investigate_position: Vector3
var _patrol_index: int = 0
var _poise_damage: float = 0.0
var _poise_timer: float = 0.0
var _last_nav_target: Vector3 = Vector3.INF
var _spring_left: float = -1.0
var _growl_left: float = 0.0
var _visual_base_scale: Vector3 = Vector3.ONE


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(NoiseBus.GROUP)
	health.died.connect(_on_died)
	hurtbox.hit_received.connect(_on_hit_received)
	_tell.visible = false
	_strike_zone.visible = false
	_visual_base_scale = _visual.scale
	_enter(State.PATROL if _has_patrol() else State.IDLE)


func _physics_process(delta: float) -> void:
	_state_time += delta
	_poise_timer = maxf(0.0, _poise_timer - delta)
	if _poise_timer <= 0.0:
		_poise_damage = 0.0
	if not is_on_floor():
		velocity.y -= gravity * delta
	match state:
		State.IDLE: _process_idle(delta)
		State.PATROL: _process_patrol(delta)
		State.INVESTIGATE: _process_investigate(delta)
		State.AMBUSH: _process_ambush(delta)
		State.CHASE: _process_chase(delta)
		State.WINDUP: _process_windup(delta)
		State.STRIKE: _process_strike(delta)
		State.RECOVER: _process_recover(delta)
		State.STAGGER: _process_stagger(delta)
		State.DEAD: _brake(delta)
	move_and_slide()


# --- Public API ----------------------------------------------------------------

## Noise listener hook (see NoiseBus.emit). Living, non-busy enemies go and look.
func hear_noise(origin: Vector3, radius: float, _source: Node) -> void:
	if hearing_multiplier <= 0.0 or not _can_be_distracted():
		return
	if global_position.distance_to(origin) > radius * hearing_multiplier:
		return
	investigate(origin)


## Walks over to look at `position` unless already chasing something.
func investigate(position: Vector3) -> void:
	if not _can_be_distracted():
		return
	_investigate_position = position
	_enter(State.INVESTIGATE)


## Starts chasing `new_target` straight away and knows where it is for `memory` seconds
## even without line of sight (used by the Director for hordes).
func hunt(new_target: Node3D, memory: float = 8.0) -> void:
	if state == State.DEAD or new_target == null:
		return
	target = new_target
	_last_known_position = new_target.global_position
	_lost_timer = -memory
	if state in [State.IDLE, State.PATROL, State.INVESTIGATE]:
		_enter(State.CHASE)


## Crouches motionless and ignores sights and noises until spring() or a hit wakes it.
func ambush() -> void:
	if state == State.DEAD:
		return
	_spring_left = -1.0
	_enter(State.AMBUSH)


## Wakes an ambushing enemy: after spring_delay it chases `new_target`.
func spring(new_target: Node3D, memory: float = 8.0) -> void:
	if state != State.AMBUSH or new_target == null:
		return
	target = new_target
	_last_known_position = new_target.global_position
	_lost_timer = -memory
	_spring_left = spring_delay


func is_ambushing() -> bool:
	return state == State.AMBUSH


func is_dead() -> bool:
	return state == State.DEAD


## True when a living enemy is closer than `radius` metres to `point`.
static func any_alive_within(tree: SceneTree, point: Vector3, radius: float) -> bool:
	for node in tree.get_nodes_in_group(GROUP):
		var enemy := node as Enemy
		if not enemy.is_dead() and enemy.global_position.distance_to(point) < radius:
			return true
	return false


func get_state_name() -> String:
	return State.keys()[state]


## Point that ranged attackers aim at.
func get_aim_point() -> Vector3:
	return global_position + Vector3.UP * eye_height * 0.6


## Progress of the current windup, 0..1 (0 when not winding up).
func get_windup_progress() -> float:
	return clampf(_state_time / windup_time, 0.0, 1.0) if state == State.WINDUP else 0.0


# --- States --------------------------------------------------------------------

func _process_idle(delta: float) -> void:
	_brake(delta)
	if _look_for_target():
		return
	if _has_patrol() and _state_time >= patrol_wait_time:
		_enter(State.PATROL)


func _process_patrol(delta: float) -> void:
	if _look_for_target():
		return
	var points := _patrol_points()
	if points.is_empty():
		_enter(State.IDLE)
		return
	var point := points[_patrol_index % points.size()]
	if _flat_distance(point) < 0.8:
		_brake(delta)
		if _state_time >= patrol_wait_time:
			_patrol_index = (_patrol_index + 1) % points.size()
			_state_time = 0.0
		return
	_state_time = 0.0
	_move_to(point, walk_speed, delta)


func _process_investigate(delta: float) -> void:
	if _look_for_target():
		return
	if _flat_distance(_investigate_position) < 1.5:
		_brake(delta)
		if _state_time >= investigate_linger_time:
			_enter(State.PATROL if _has_patrol() else State.IDLE)
		return
	_state_time = 0.0
	_move_to(_investigate_position, walk_speed, delta)


func _process_ambush(delta: float) -> void:
	_brake(delta)
	if _spring_left >= 0.0:
		_spring_left -= delta
		var rise := 1.0 - clampf(_spring_left / maxf(spring_delay, 0.001), 0.0, 1.0)
		_set_crouch(lerpf(AMBUSH_CROUCH, 1.0, rise))
		if _spring_left <= 0.0:
			_spring_left = -1.0
			_resume_after_action()
		return
	_growl_left -= delta
	if _growl_left <= 0.0:
		_growl_left = ambush_growl_interval
		growled.emit()
	_set_crouch(AMBUSH_CROUCH + 0.03 * sin(_state_time * 2.0)) # Slow breathing.


## Speed this enemy chases the given target at: slower (sprint_chase_factor) while it sprints.
func chase_speed_against(chased: Node3D) -> float:
	if chased != null and chased.has_method("is_sprinting") and chased.is_sprinting():
		return chase_speed * sprint_chase_factor
	return chase_speed


func _process_chase(delta: float) -> void:
	if not _is_valid_target(target):
		target = null
		if not _look_for_target():
			_investigate_position = _last_known_position
			_enter(State.INVESTIGATE)
		return
	if _can_see(target):
		_last_known_position = target.global_position
		_lost_timer = minf(_lost_timer, 0.0)
		if _flat_distance(target.global_position) <= attack_range:
			_enter(State.WINDUP)
			return
	else:
		_lost_timer += delta
		if _lost_timer >= lose_target_time:
			_investigate_position = _last_known_position
			target = null
			_enter(State.INVESTIGATE)
			return
		if _lost_timer < 0.0:
			_last_known_position = target.global_position
	_move_to(_last_known_position, chase_speed_against(target), delta)


func _process_windup(delta: float) -> void:
	_brake(delta)
	if _is_valid_target(target) and _state_time < windup_time * windup_tracking:
		_face(target.global_position - global_position, delta)
	var progress := get_windup_progress()
	_tell.scale = Vector3.ONE * lerpf(0.4, 1.4, progress)
	if _state_time >= windup_time:
		_enter(State.STRIKE)


func _process_strike(_delta: float) -> void:
	var forward := _forward()
	velocity.x = forward.x * lunge_speed
	velocity.z = forward.z * lunge_speed
	if _state_time >= strike_time:
		_enter(State.RECOVER)


func _process_recover(delta: float) -> void:
	_brake(delta)
	if _state_time >= recovery_time:
		_resume_after_action()


func _process_stagger(delta: float) -> void:
	_brake(delta)
	if _state_time >= stagger_time:
		_resume_after_action()


# --- Helpers -------------------------------------------------------------------

func _enter(new_state: State) -> void:
	var old := state
	_exit(old)
	state = new_state
	_state_time = 0.0
	match new_state:
		State.AMBUSH:
			_growl_left = ambush_growl_interval * 0.5
			_set_crouch(AMBUSH_CROUCH)
		State.WINDUP:
			_tell.visible = true
			_tell.scale = Vector3.ONE * 0.4
			_strike_zone.visible = true
		State.STRIKE:
			_strike_zone.visible = true
			hitbox.active = true
	if new_state != old:
		state_changed.emit(new_state, old)


func _exit(old_state: State) -> void:
	match old_state:
		State.AMBUSH:
			_set_crouch(1.0)
		State.WINDUP:
			_tell.visible = false
			_strike_zone.visible = false
		State.STRIKE:
			hitbox.active = false
			_strike_zone.visible = false


func _set_crouch(fraction: float) -> void:
	_visual.scale.y = _visual_base_scale.y * fraction


func _resume_after_action() -> void:
	if _is_valid_target(target):
		_enter(State.CHASE)
	elif not _look_for_target():
		_investigate_position = _last_known_position
		_enter(State.INVESTIGATE)


## Picks the closest visible survivor. Returns true if it switched to CHASE.
func _look_for_target() -> bool:
	var best: Node3D
	var best_distance := INF
	for candidate: Node3D in get_tree().get_nodes_in_group(Survivor.GROUP):
		if not _is_valid_target(candidate) or not _can_see(candidate):
			continue
		var d := global_position.distance_to(candidate.global_position)
		if d < best_distance:
			best = candidate
			best_distance = d
	if best == null:
		return false
	target = best
	_last_known_position = best.global_position
	_lost_timer = 0.0
	_enter(State.CHASE)
	return true


func _is_valid_target(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node) or not node.is_inside_tree():
		return false
	var node_health := node.get_node_or_null("Health") as Health
	return node_health == null or not node_health.is_dead()


func _can_see(node: Node3D) -> bool:
	var to_target := node.global_position - global_position
	var distance := to_target.length()
	if distance > sight_range:
		return false
	if distance > proximity_sense_range:
		var flat := Vector3(to_target.x, 0.0, to_target.z)
		if flat.length_squared() > 0.0001 and _forward().angle_to(flat) > deg_to_rad(sight_angle_degrees) * 0.5:
			return false
	var eye := global_position + Vector3.UP * eye_height
	var query := PhysicsRayQueryParameters3D.create(eye, node.global_position + Vector3.UP, Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _can_be_distracted() -> bool:
	return state in [State.IDLE, State.PATROL, State.INVESTIGATE]


func _has_patrol() -> bool:
	return not _patrol_points().is_empty()


func _patrol_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	if patrol_route != null:
		for child in patrol_route.get_children():
			if child is Node3D:
				points.append((child as Node3D).global_position)
	return points


func _move_to(destination: Vector3, speed: float, delta: float) -> void:
	var next := destination
	if _navigation_ready():
		if _last_nav_target.distance_squared_to(destination) > 0.25:
			_agent.target_position = destination
			_last_nav_target = destination
		if not _agent.is_navigation_finished():
			next = _agent.get_next_path_position()
	var to_next := next - global_position
	to_next.y = 0.0
	var desired := Vector3.ZERO
	if to_next.length() > 0.05:
		desired = to_next.normalized() * speed
		_face(desired, delta)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(desired, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _navigation_ready() -> bool:
	return NavigationServer3D.map_get_iteration_id(_agent.get_navigation_map()) > 0


func _brake(delta: float) -> void:
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, acceleration * 2.0 * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _face(direction: Vector3, delta: float) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	var target_yaw := MODEL_FORWARD.signed_angle_to(flat, Vector3.UP)
	var diff := angle_difference(rotation.y, target_yaw)
	var step := turn_rate * delta
	rotation.y += clampf(diff, -step, step)


func _forward() -> Vector3:
	return global_basis * MODEL_FORWARD


func _flat_distance(point: Vector3) -> float:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length()


func _on_hit_received(hit: HitData, applied: float) -> void:
	if state == State.DEAD:
		return
	_poise_damage += applied
	_poise_timer = poise_window
	var attacker := hit.source as Node3D
	if state == State.AMBUSH:
		# Shot while waiting: the ambush is blown. Rise at once and go for the attacker.
		_spring_left = 0.0
		if _is_valid_target(attacker):
			target = attacker
			_last_known_position = attacker.global_position
			_lost_timer = -lose_target_time
	elif _is_valid_target(attacker) and (target == null or not _is_valid_target(target)):
		hunt(attacker, lose_target_time)
	if _poise_damage >= poise:
		_poise_damage = 0.0
		_enter(State.STAGGER)


func _on_died() -> void:
	_enter(State.DEAD)
	target = null
	collision_layer = 0
	collision_mask = Layers.WORLD
	hurtbox.set_deferred("monitorable", false)
	_visual.rotation.x = deg_to_rad(-80.0)
	if corpse_time > 0.0:
		get_tree().create_timer(corpse_time, false).timeout.connect(queue_free)
