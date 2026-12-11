class_name AllyFighter
extends CharacterBody3D
## An armed NPC that escorts a survivor and shoots enemies.
##
## It follows its leader on the navigation mesh, fires a hitscan shot at the
## closest visible enemy every fire_interval, and walks over to revive the
## leader when they are downed and no enemy is close. When its own health runs
## out it is down for recover_time and then gets back up.

signal fired(target: Enemy, hit: bool)
signal state_changed(new_state: State, old_state: State)

enum State { FOLLOW, REVIVE, DOWNED }

const GROUP: StringName = &"allies"
const MODEL_FORWARD: Vector3 = Vector3.FORWARD

## The survivor to escort.
@export var leader: Survivor

@export_group("Movement")
@export_range(0.0, 20.0, 0.1) var move_speed: float = 5.5
@export_range(0.5, 200.0, 0.5) var acceleration: float = 25.0
@export_range(0.1, 40.0, 0.1) var turn_rate: float = 10.0
@export_range(0.0, 100.0, 0.1) var gravity: float = 20.0
## Stays roughly this far from the leader (m).
@export_range(0.5, 30.0, 0.1) var follow_distance: float = 3.5

@export_group("Weapon")
## Enemies farther than this are ignored (m).
@export_range(1.0, 200.0, 0.5) var engage_range: float = 22.0
## Seconds between shots.
@export_range(0.05, 10.0, 0.05) var fire_interval: float = 0.45
@export_range(0.0, 500.0, 0.5) var damage: float = 4.5
## Small push per shot (m/s); enemies ignore it, it is passed on in HitData.
@export_range(0.0, 20.0, 0.1) var knockback: float = 0.5
## Height of the muzzle above the body origin (m).
@export_range(0.0, 5.0, 0.05) var muzzle_height: float = 1.3
## How long the tracer line stays visible (s).
@export_range(0.0, 1.0, 0.01) var tracer_time: float = 0.06

@export_group("Support")
## Time standing next to a downed leader to revive them (s).
@export_range(0.1, 30.0, 0.1) var revive_time: float = 3.0
## Revive only starts if no living enemy is within this distance of the leader (m).
@export_range(0.0, 50.0, 0.5) var revive_safe_radius: float = 8.0
## Seconds this ally stays down before getting back up.
@export_range(0.0, 120.0, 0.5) var recover_time: float = 10.0
## Fraction of max health it gets back up with.
@export_range(0.05, 1.0, 0.05) var recover_health_fraction: float = 0.5

@export_group("Human-like timing")
## Seconds (min, max) between first targeting an enemy and the first shot at it. (0, 0) = instant.
@export var reaction_delay: Vector2 = Vector2.ZERO
## Seconds (min, max) the ally waits after the leader goes down before it starts a revive, when it
## is near the leader and not fighting. (0, 0) = no wait.
@export var revive_delay_near: Vector2 = Vector2.ZERO
## Same, when it is farther than revive_far_distance from the leader or has a target.
@export var revive_delay_busy: Vector2 = Vector2.ZERO
@export_range(0.0, 100.0, 0.5) var revive_far_distance: float = 10.0
## Random source for the delays above; one is made on first use if left empty.
var rng: RandomNumberGenerator

@onready var health: Health = $Health
@onready var hurtbox: Hurtbox = $Hurtbox
@onready var _agent: NavigationAgent3D = $NavigationAgent3D
@onready var _visual: Node3D = $Visual
@onready var _tracer: MeshInstance3D = $Tracer

var state: State = State.FOLLOW
## Enemy currently being shot at, if any.
var current_target: Enemy

var _fire_cooldown: float = 0.0
var _tracer_left: float = 0.0
var _revive_progress: float = 0.0
var _down_left: float = 0.0
var _last_nav_target: Vector3 = Vector3.INF
var _clock: float = 0.0
var _ready_at: Dictionary = {} # enemy instance id -> time the first shot is allowed
var _revive_wait: float = 0.0
var _revive_wait_near: float = -1.0
var _revive_wait_busy: float = 0.0


func _ready() -> void:
	add_to_group(GROUP)
	health.died.connect(_on_died)
	_tracer.top_level = true
	_tracer.visible = false


func _physics_process(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_clock += delta
	_tick_revive_wait(delta)
	_tracer_left -= delta
	if _tracer_left <= 0.0:
		_tracer.visible = false
	if not is_on_floor():
		velocity.y -= gravity * delta
	match state:
		State.DOWNED:
			_brake(delta)
			_down_left -= delta
			if _down_left <= 0.0:
				health.revive(recover_health_fraction)
				_visual.rotation.x = 0.0
				_set_state(State.FOLLOW)
		State.FOLLOW:
			_update_follow(delta)
			_update_weapon()
		State.REVIVE:
			_update_revive(delta)
	move_and_slide()


## Fires one hitscan shot at `enemy` if it is in range and visible. Returns true if it hit.
func shoot_at(enemy: Enemy) -> bool:
	if enemy == null or enemy.is_dead() or _fire_cooldown > 0.0:
		return false
	_fire_cooldown = fire_interval
	var muzzle := _muzzle_position()
	var aim := enemy.get_aim_point()
	var query := PhysicsRayQueryParameters3D.create(muzzle, aim, Layers.WORLD | Layers.ENEMY_HURTBOX, [get_rid()])
	query.collide_with_areas = true
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	var end: Vector3 = result.position if not result.is_empty() else aim
	_show_tracer(muzzle, end)
	var hurtbox_hit := result.get("collider") as Hurtbox
	var landed := false
	if hurtbox_hit != null:
		landed = hurtbox_hit.take_hit(HitData.create(damage, self, aim - muzzle, knockback))
	fired.emit(enemy, landed)
	return landed


func get_state_name() -> String:
	return State.keys()[state]


## 0..1 progress of an ongoing revive.
func get_revive_progress() -> float:
	return clampf(_revive_progress / revive_time, 0.0, 1.0)


func _update_follow(delta: float) -> void:
	if leader == null:
		_brake(delta)
		return
	if leader.is_downed() and _revive_wait_done() and not _enemy_near(leader.global_position, revive_safe_radius):
		_revive_progress = 0.0
		_set_state(State.REVIVE)
		return
	if _flat_distance(leader.global_position) > follow_distance:
		_move_to(leader.global_position, move_speed, delta)
	else:
		_brake(delta)


func _update_weapon() -> void:
	current_target = _pick_target()
	if current_target == null:
		return
	_face_instant(current_target.global_position - global_position)
	if _fire_cooldown <= 0.0 and _target_ready(current_target):
		shoot_at(current_target)


func _update_revive(delta: float) -> void:
	if leader == null or not leader.is_downed():
		_set_state(State.FOLLOW)
		return
	if _enemy_near(leader.global_position, revive_safe_radius):
		_revive_progress = 0.0
		_set_state(State.FOLLOW)
		return
	if _flat_distance(leader.global_position) > 1.5:
		_revive_progress = 0.0
		_move_to(leader.global_position, move_speed, delta)
		return
	_brake(delta)
	_revive_progress += delta
	if _revive_progress >= revive_time:
		leader.revive()
		_revive_progress = 0.0
		_set_state(State.FOLLOW)


func _draw(range_value: Vector2) -> float:
	if rng == null:
		rng = RandomNumberGenerator.new()
	return rng.randf_range(range_value.x, range_value.y)


## False until the reaction delay for a newly targeted enemy has passed.
func _target_ready(enemy: Enemy) -> bool:
	if reaction_delay.y <= 0.0:
		return true
	var id := enemy.get_instance_id()
	if not _ready_at.has(id):
		_ready_at[id] = _clock + _draw(reaction_delay)
	return _clock >= float(_ready_at[id])


func _tick_revive_wait(delta: float) -> void:
	if leader == null or not leader.is_downed():
		_revive_wait = 0.0
		_revive_wait_near = -1.0
		return
	if _revive_wait_near < 0.0:
		_revive_wait_near = _draw(revive_delay_near) if revive_delay_near.y > 0.0 else 0.0
		_revive_wait_busy = _draw(revive_delay_busy) if revive_delay_busy.y > 0.0 else 0.0
	_revive_wait += delta


## True once the ally has waited long enough to start a revive (always true with no delays set).
func _revive_wait_done() -> bool:
	if revive_delay_near.y <= 0.0 and revive_delay_busy.y <= 0.0:
		return true
	var busy := current_target != null or _flat_distance(leader.global_position) > revive_far_distance
	return _revive_wait >= (_revive_wait_busy if busy else _revive_wait_near)


func _pick_target() -> Enemy:
	var best: Enemy
	var best_distance := engage_range
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy == null or enemy.is_dead():
			continue
		var d := global_position.distance_to(enemy.global_position)
		if d <= best_distance and _has_line_of_fire(enemy):
			best = enemy
			best_distance = d
	return best


func _has_line_of_fire(enemy: Enemy) -> bool:
	var query := PhysicsRayQueryParameters3D.create(_muzzle_position(), enemy.get_aim_point(), Layers.WORLD, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _enemy_near(point: Vector3, radius: float) -> bool:
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy != null and not enemy.is_dead() and enemy.global_position.distance_to(point) <= radius:
			return true
	return false


func _muzzle_position() -> Vector3:
	return global_position + Vector3.UP * muzzle_height + _forward() * 0.4


func _show_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if tracer_time <= 0.0 or length < 0.01:
		return
	_tracer.global_transform = Transform3D(Basis.IDENTITY, (from + to) * 0.5)
	if not (to - from).normalized().cross(Vector3.UP).is_zero_approx():
		_tracer.look_at((from + to) * 0.5 + (to - from), Vector3.UP)
	_tracer.scale = Vector3(1.0, 1.0, length)
	_tracer.visible = true
	_tracer_left = tracer_time


func _move_to(destination: Vector3, speed: float, delta: float) -> void:
	var next := destination
	if NavigationServer3D.map_get_iteration_id(_agent.get_navigation_map()) > 0:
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
		if current_target == null:
			_face(desired, delta)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(desired, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _brake(delta: float) -> void:
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _face(direction: Vector3, delta: float) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	var target_yaw := MODEL_FORWARD.signed_angle_to(flat, Vector3.UP)
	rotation.y += clampf(angle_difference(rotation.y, target_yaw), -turn_rate * delta, turn_rate * delta)


func _face_instant(direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() > 0.0001:
		rotation.y = MODEL_FORWARD.signed_angle_to(flat, Vector3.UP)


func _forward() -> Vector3:
	return global_basis * MODEL_FORWARD


func _flat_distance(point: Vector3) -> float:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length()


func _set_state(new_state: State) -> void:
	if new_state == state:
		return
	var old := state
	state = new_state
	state_changed.emit(new_state, old)


func _on_died() -> void:
	current_target = null
	_down_left = recover_time
	_visual.rotation.x = deg_to_rad(-80.0)
	_set_state(State.DOWNED)
