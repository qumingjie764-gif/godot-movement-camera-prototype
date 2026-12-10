class_name Gate
extends Node3D
## A gate or checkpoint ambush.
##
## While the survivor approaches, the gate quietly loads a few enemies into hidden "closet"
## spots near it, where they crouch dormant. When the survivor gets close, they spring out and
## attack with the normal readable windups.
##
## States:
##   IDLE      Waiting. Loads once the survivor is within load_distance, on the approach side,
##             and the Director allows it (no RELAX, no safe room).
##   LOADED    Enemies crouch dormant in closets that the camera cannot see. If the survivor
##             backtracks past unload_distance they are removed and the gate goes back to IDLE.
##   FIRED     The survivor came within strike_distance: the enemies sprang. Done for good.
##   STOOD_DOWN  Skipped (survivor slipped past unloaded, or the Director said no at the last
##             moment). Done for good.
##
## The gate faces down its local -Z: the approach side is +Z, so the survivor is "before" the
## gate while its local z is positive. Closets are Marker3D children of `closets`.

signal state_changed(new_state: State, old_state: State)
## Enemies were placed in their closets.
signal loaded(count: int)
## The ambush sprang with `count` enemies.
signal struck(count: int)

enum State { IDLE, LOADED, FIRED, STOOD_DOWN }

const GROUP: StringName = &"gates"
## Seconds between attempts to load while the camera might still see every closet.
const LOAD_RETRY_TIME: float = 0.2
## Least gap between strike_distance and load_distance (m).
const TRIGGER_GAP: float = 5.0

## When false the gate does nothing.
@export var active: bool = true
@export var survivor: Survivor
## Optional. Decides if the gate may load or strike and how many enemies it sends.
@export var director: Director
@export var enemy_scene: PackedScene
## Marker3D children are the hiding spots (closets) near the gate.
@export var closets: Node3D
## Where loaded enemies are added (defaults to the Director's container, then to this node's parent).
@export var enemy_container: Node3D

@export_group("Triggers")
## The gate loads its enemies once the survivor is this close (m). Raising it never leaves it
## nearer than strike_distance + 5 m.
@export_range(10.0, 80.0, 0.5) var load_distance: float = 30.0:
	set(value):
		load_distance = maxf(value, strike_distance + TRIGGER_GAP)
		unload_distance = maxf(unload_distance, load_distance + 1.0)
## The enemies spring once the survivor is this close (m). Raising it past load_distance - 5 raises load_distance.
@export_range(1.0, 20.0, 0.5) var strike_distance: float = 6.0:
	set(value):
		strike_distance = value
		load_distance = maxf(load_distance, strike_distance + TRIGGER_GAP)
## If the survivor backs off past this (m), dormant enemies are removed and the gate resets.
## Never below load_distance + 1 m.
@export_range(11.0, 150.0, 0.5) var unload_distance: float = 45.0:
	set(value):
		unload_distance = maxf(value, load_distance + 1.0)

@export_group("Ambush")
## Enemies to load when no Director is deciding (a Director planning the run overrides this).
@export_range(1, 8, 1) var enemy_count: int = 2
## Closets nearer than this to the survivor when loading are skipped (m).
@export_range(0.0, 100.0, 0.5) var min_load_distance: float = 14.0
## Closets with a living enemy closer than this are skipped (m).
@export_range(0.0, 10.0, 0.1) var closet_clearance: float = 2.0
## Only use closets the camera cannot see (see SightCheck).
@export var hide_from_camera: bool = true

## Set by the Director: false means this gate is not live on this run.
var armed: bool = true
## Set by the Director: how many enemies this gate sends (0 = use enemy_count).
var planned_count: int = 0
var state: State = State.IDLE
var enemies: Array[Enemy] = []

var _retry_left: float = 0.0


func _ready() -> void:
	add_to_group(GROUP)


func _physics_process(delta: float) -> void:
	if not active or survivor == null or is_done():
		return
	_prune()
	if survivor.is_downed():
		return
	var distance := flat_distance()
	match state:
		State.IDLE:
			if not armed or distance > load_distance:
				return
			if not is_before_gate():
				_set_state(State.STOOD_DOWN)
				return
			_retry_left -= delta
			if _retry_left <= 0.0:
				_retry_left = LOAD_RETRY_TIME
				load_enemies()
		State.LOADED:
			if distance <= strike_distance:
				strike()
			elif distance > unload_distance:
				unload()


# --- Public API ----------------------------------------------------------------

## True once the gate has fired or been skipped.
func is_done() -> bool:
	return state == State.FIRED or state == State.STOOD_DOWN


## Distance from the gate to the survivor on the ground plane (m).
func flat_distance() -> float:
	if survivor == null:
		return INF
	var offset := survivor.global_position - global_position
	return Vector2(offset.x, offset.z).length()


## True while the survivor has not yet passed through the gate.
func is_before_gate() -> bool:
	return survivor != null and to_local(survivor.global_position).z > 0.0


## Places enemies in the closets that pass the hidden-from-camera and distance checks.
## Returns false (and does nothing) if the Director says no, or no closet qualifies yet.
func load_enemies() -> bool:
	if state != State.IDLE or enemy_scene == null or closets == null or survivor == null:
		return false
	var wanted := _requested_count()
	if wanted <= 0:
		return false
	var points := hidden_closets()
	if points.is_empty():
		return false
	points.shuffle()
	var parent := _container()
	for i in mini(wanted, points.size()):
		var point := points[i]
		var enemy := enemy_scene.instantiate() as Enemy
		parent.add_child(enemy)
		enemy.global_position = point.global_position
		enemy.global_rotation.y = point.global_rotation.y
		enemy.reset_physics_interpolation()
		enemy.set_meta(&"gate", name)
		enemy.ambush()
		enemies.append(enemy)
	_set_state(State.LOADED)
	loaded.emit(enemies.size())
	return true


## The closets usable right now: far enough from the survivor, clear of other enemies and out of
## the camera's view.
func hidden_closets() -> Array[Node3D]:
	var result: Array[Node3D] = []
	if closets == null or survivor == null:
		return result
	var camera := get_viewport().get_camera_3d() if hide_from_camera else null
	for child in closets.get_children():
		var point := child as Node3D
		if point == null:
			continue
		var offset := point.global_position - survivor.global_position
		if Vector2(offset.x, offset.z).length() < min_load_distance:
			continue
		if _enemy_within(point.global_position, closet_clearance):
			continue
		if hide_from_camera and not SightCheck.is_hidden(camera, point.global_position):
			continue
		result.append(point)
	return result


## Springs every dormant enemy at the survivor. The gate is done afterwards.
## Returns how many enemies sprang.
func strike() -> int:
	if state != State.LOADED:
		return 0
	if director != null and not director.gate_allowed():
		stand_down()
		return 0
	var sprung := 0
	for enemy in enemies:
		if is_instance_valid(enemy) and not enemy.is_dead():
			enemy.spring(survivor)
			sprung += 1
	enemies.clear()
	_set_state(State.FIRED)
	struck.emit(sprung)
	return sprung


## Removes dormant enemies and skips this gate for good.
func stand_down() -> void:
	if is_done():
		return
	_free_enemies()
	_set_state(State.STOOD_DOWN)


## Removes dormant enemies and goes back to waiting (the survivor backed off).
func unload() -> void:
	if state != State.LOADED:
		return
	_free_enemies()
	_set_state(State.IDLE)


func get_state_name() -> String:
	return State.keys()[state]


## One line for the debug HUD.
func get_status_text() -> String:
	match state:
		State.IDLE:
			return "%s: %s" % [name, "waiting (%d planned)" % _planned() if armed else "off this run"]
		State.LOADED:
			return "%s: LOADED, %d dormant" % [name, enemies.size()]
		State.FIRED:
			return "%s: FIRED" % name
	return "%s: skipped" % name


# --- Internals -----------------------------------------------------------------

func _planned() -> int:
	return planned_count if planned_count > 0 else enemy_count


func _requested_count() -> int:
	if director == null:
		return _planned()
	return director.request_gate_enemies(self)


func _container() -> Node3D:
	if enemy_container != null:
		return enemy_container
	if director != null and director.enemy_container != null:
		return director.enemy_container
	return get_parent() as Node3D


func _prune() -> void:
	enemies = enemies.filter(func(e: Enemy) -> bool: return is_instance_valid(e) and not e.is_dead())


func _free_enemies() -> void:
	for enemy in enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	enemies.clear()


func _enemy_within(point: Vector3, radius: float) -> bool:
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if not enemy.is_dead() and enemy.global_position.distance_to(point) < radius:
			return true
	return false


func _set_state(new_state: State) -> void:
	if new_state == state:
		return
	var old := state
	state = new_state
	state_changed.emit(new_state, old)
