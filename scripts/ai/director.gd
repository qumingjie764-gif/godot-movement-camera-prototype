class_name Director
extends Node
## Pacing director in the style of an "AI Director": it watches how stressed the
## survivor is and decides when to send enemies and when to back off.
##
## Phases:
##   BUILD_UP  Enemies trickle in every build_up_spawn_interval. Stress rises
##             with damage taken and with enemies chasing nearby.
##   PEAK      Entered when stress reaches peak_threshold (or a crescendo noise
##             forces it). Spawns faster for peak_duration seconds.
##   RELAX     No spawns for at least relax_duration and until stress falls
##             below relax_exit_stress. Then back to BUILD_UP.
##   SAFE      The survivor is in a safe room: no spawns, stress drains fast.
##             Leaving the safe room starts a RELAX.
## Any noise at least crescendo_loudness wide (a car alarm, say) is a
## crescendo: an immediate wave of hunters and a long, forced PEAK.

signal phase_changed(new_phase: Phase, old_phase: Phase)
signal enemy_spawned(enemy: Enemy)
signal crescendo_started(origin: Vector3)

enum Phase { BUILD_UP, PEAK, RELAX, SAFE }

## When false the director does nothing at all (no stress, no phases, no spawns).
@export var active: bool = true
## The survivor whose stress is tracked and who spawned enemies hunt.
@export var survivor: Survivor
## Marker3D children of this node are the candidate spawn points.
@export var spawn_points: Node3D
## Spawned enemies are added here (defaults to this node's parent).
@export var enemy_container: Node3D
@export var enemy_scene: PackedScene
## Optional heavier enemy, spawned with brute_chance.
@export var brute_scene: PackedScene
@export_range(0.0, 1.0, 0.01) var brute_chance: float = 0.15

@export_group("Stress")
## Stress added per hit point of damage the survivor takes.
@export_range(0.0, 10.0, 0.05) var stress_per_damage: float = 1.2
## Stress per second for each enemy chasing within proximity_radius.
@export_range(0.0, 100.0, 0.5) var proximity_stress_per_second: float = 5.0
@export_range(0.0, 100.0, 0.5) var proximity_radius: float = 10.0
## Stress lost per second while no enemy is chasing nearby.
@export_range(0.0, 100.0, 0.5) var stress_decay_per_second: float = 4.0
## Stress at which BUILD_UP turns into PEAK. Never above 100.
@export_range(1.0, 100.0, 1.0) var peak_threshold: float = 70.0

@export_group("Phases")
## Seconds after the level starts before the first spawn.
@export_range(0.0, 120.0, 0.5) var initial_delay: float = 6.0
@export_range(0.1, 120.0, 0.1) var build_up_spawn_interval: float = 5.0
@export_range(0.1, 120.0, 0.1) var peak_spawn_interval: float = 2.0
@export_range(0.1, 300.0, 0.5) var peak_duration: float = 8.0
## Minimum length of a RELAX phase (s).
@export_range(0.0, 300.0, 0.5) var relax_duration: float = 20.0
## RELAX ends only once stress is at or below this.
@export_range(0.0, 100.0, 1.0) var relax_exit_stress: float = 25.0
## No new spawns while this many enemies are alive.
@export_range(1, 100, 1) var max_alive: int = 8

@export_group("Spawning")
## Spawn points closer to the survivor than this are skipped (m).
## Raising it past max_spawn_distance raises max_spawn_distance too.
@export_range(0.0, 200.0, 0.5) var min_spawn_distance: float = 14.0:
	set(value):
		min_spawn_distance = value
		max_spawn_distance = maxf(max_spawn_distance, min_spawn_distance)
## Spawn points farther than this are skipped (m). Never below min_spawn_distance.
@export_range(1.0, 500.0, 0.5) var max_spawn_distance: float = 50.0:
	set(value):
		max_spawn_distance = maxf(value, min_spawn_distance)
## Skip spawn points with a living enemy closer than this, so spawns never overlap (m).
@export_range(0.0, 20.0, 0.1) var spawn_clearance: float = 2.5
## Skip spawn points the active camera can see.
@export var hide_spawns_from_camera: bool = true

@export_group("Crescendo")
## Noises at least this wide trigger a crescendo (m).
@export_range(1.0, 500.0, 1.0) var crescendo_loudness: float = 40.0
## Enemies spawned at once when a crescendo starts.
@export_range(0, 50, 1) var crescendo_wave_size: int = 5
## Length of the forced PEAK after a crescendo (s).
@export_range(0.5, 300.0, 0.5) var crescendo_peak_duration: float = 20.0

@export_group("Noise")
## Every sprint footstep the survivor makes during BUILD_UP pulls the next spawn this many
## seconds closer, so a loud runner brings the threat sooner. Walking never does (it is silent).
@export_range(0.0, 5.0, 0.05) var noise_spawn_pull: float = 0.6

@export_group("Safe room")
## Stress lost per second inside a safe room.
@export_range(0.0, 200.0, 1.0) var safe_stress_decay_per_second: float = 20.0

var phase: Phase = Phase.BUILD_UP
## 0..100. How hard things are for the survivor right now.
var stress: float = 0.0

var _phase_time: float = 0.0
var _spawn_timer: float = 0.0
var _current_peak_duration: float = 0.0
var _safe_room_count: int = 0


func _ready() -> void:
	add_to_group(NoiseBus.GROUP)
	_spawn_timer = initial_delay
	_current_peak_duration = peak_duration
	if survivor != null:
		survivor.health.damaged.connect(_on_survivor_damaged)
	if enemy_container == null:
		enemy_container = get_parent() as Node3D


func _physics_process(delta: float) -> void:
	if not active or survivor == null:
		return
	_phase_time += delta
	_update_stress(delta)
	_update_phase()
	_update_spawning(delta)


# --- Public API ----------------------------------------------------------------

func add_stress(amount: float) -> void:
	stress = clampf(stress + amount, 0.0, 100.0)


## Forces a PEAK and sends a wave of hunters, as if something loud went off at `origin`.
func trigger_crescendo(origin: Vector3) -> void:
	if not active or phase == Phase.SAFE:
		return
	_current_peak_duration = crescendo_peak_duration
	_set_phase(Phase.PEAK)
	stress = maxf(stress, peak_threshold)
	crescendo_started.emit(origin)
	for i in crescendo_wave_size:
		spawn_enemy()
	_spawn_timer = peak_spawn_interval


## Noise listener hook: loud enough noises are crescendos; the survivor's own footsteps
## during BUILD_UP bring the next spawn closer (see noise_spawn_pull).
func hear_noise(origin: Vector3, radius: float, source: Node) -> void:
	if radius >= crescendo_loudness:
		trigger_crescendo(origin)
	elif active and source == survivor and phase == Phase.BUILD_UP:
		_spawn_timer = maxf(0.0, _spawn_timer - noise_spawn_pull)


func enter_safe_room() -> void:
	_safe_room_count += 1
	if _safe_room_count == 1:
		_set_phase(Phase.SAFE)


func exit_safe_room() -> void:
	_safe_room_count = maxi(0, _safe_room_count - 1)
	if _safe_room_count == 0 and phase == Phase.SAFE:
		_set_phase(Phase.RELAX)


func spawns_allowed() -> bool:
	return active and phase != Phase.SAFE and phase != Phase.RELAX and alive_enemy_count() < max_alive


## Spawns one enemy at a valid spawn point and sends it after the survivor.
## Returns null if spawning is not allowed or no spawn point qualifies.
func spawn_enemy() -> Enemy:
	if not spawns_allowed() or enemy_scene == null or survivor == null:
		return null
	var point := _pick_spawn_point()
	if point == null:
		return null
	var scene := enemy_scene
	if brute_scene != null and randf() < brute_chance:
		scene = brute_scene
	var enemy := scene.instantiate() as Enemy
	enemy_container.add_child(enemy)
	enemy.global_position = point.global_position
	enemy.reset_physics_interpolation()
	if phase == Phase.PEAK:
		enemy.hunt(survivor)
	else:
		enemy.investigate(survivor.global_position)
	enemy_spawned.emit(enemy)
	return enemy


func alive_enemy_count() -> int:
	var count := 0
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		if not (node as Enemy).is_dead():
			count += 1
	return count


func get_phase_name() -> String:
	return Phase.keys()[phase]


## Seconds spent in the current phase.
func get_phase_time() -> float:
	return _phase_time


# --- Internals -----------------------------------------------------------------

func _on_survivor_damaged(amount: float, _hit: HitData) -> void:
	if active:
		add_stress(amount * stress_per_damage)


func _update_stress(delta: float) -> void:
	if phase == Phase.SAFE:
		add_stress(-safe_stress_decay_per_second * delta)
		return
	var chasing := 0
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if enemy.target == survivor and enemy.state != Enemy.State.DEAD \
				and enemy.global_position.distance_to(survivor.global_position) <= proximity_radius:
			chasing += 1
	if chasing > 0:
		add_stress(proximity_stress_per_second * chasing * delta)
	else:
		add_stress(-stress_decay_per_second * delta)


func _update_phase() -> void:
	match phase:
		Phase.BUILD_UP:
			if stress >= peak_threshold:
				_current_peak_duration = peak_duration
				_set_phase(Phase.PEAK)
		Phase.PEAK:
			if _phase_time >= _current_peak_duration:
				_set_phase(Phase.RELAX)
		Phase.RELAX:
			if _phase_time >= relax_duration and stress <= relax_exit_stress:
				_set_phase(Phase.BUILD_UP)
		Phase.SAFE:
			pass


func _update_spawning(delta: float) -> void:
	if not spawns_allowed():
		return
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer = peak_spawn_interval if phase == Phase.PEAK else build_up_spawn_interval
	spawn_enemy()


func _set_phase(new_phase: Phase) -> void:
	if new_phase == phase:
		return
	var old := phase
	phase = new_phase
	_phase_time = 0.0
	if new_phase == Phase.PEAK:
		_spawn_timer = 0.0
	elif new_phase == Phase.BUILD_UP:
		_spawn_timer = build_up_spawn_interval
	phase_changed.emit(new_phase, old)


func _pick_spawn_point() -> Node3D:
	if spawn_points == null:
		return null
	var camera := get_viewport().get_camera_3d() if hide_spawns_from_camera else null
	var candidates: Array[Node3D] = []
	for child in spawn_points.get_children():
		var point := child as Node3D
		if point == null:
			continue
		var d := point.global_position.distance_to(survivor.global_position)
		if d < min_spawn_distance or d > max_spawn_distance:
			continue
		if _enemy_within(point.global_position, spawn_clearance):
			continue
		if camera != null and camera.is_position_in_frustum(point.global_position + Vector3.UP) \
				and _visible_from(camera.global_position, point.global_position + Vector3.UP):
			continue
		candidates.append(point)
	if candidates.is_empty():
		return null
	return candidates.pick_random()


func _enemy_within(point: Vector3, radius: float) -> bool:
	for node in get_tree().get_nodes_in_group(Enemy.GROUP):
		var enemy := node as Enemy
		if not enemy.is_dead() and enemy.global_position.distance_to(point) < radius:
			return true
	return false


func _visible_from(from: Vector3, to: Vector3) -> bool:
	var space := survivor.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD)
	return space.intersect_ray(query).is_empty()
