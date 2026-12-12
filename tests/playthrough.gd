extends SceneTree
## Headless playthrough bot for the battlefield scene. Args after `--`:
##   --scenario=sprint|walk|hold   --seed=N   [--duration=S]   [--nododge]   [--smartdodge]
##   [--gateroute] [--via=x,z] [--replan] [--trace[=N]] [--set=Node:prop=value] [--eset=prop=value]
##   [--profile=novice|casual|competent|skilled]  human-like timing (see tests/bot_profiles.gd)
##   [--profile-stage=1..6]  only enable profile features up to this stage (default 5; stage 6 is opt-in):
##       1 reaction delay (bot dodge, ally first shot)
##       2 + hesitation at gates and corners, cautious mood after a teammate goes down
##       3 + ally revive delay by distance/busyness, straying and regrouping, skilled abandonment
##       4 + hearing off-screen threats and check-behind glances (awareness differs by profile)
##       5 + ally callouts: an ally targeting a threat the bot has not seen may call it out
##       6 + spacing discipline: allies follow closer and the bot waits for them (tighter for skilled)
##   [--botseed=N]  seed of the profile RNG (default derived from --seed)
## With no --profile the bot behaves exactly as before: the profile code draws no random numbers
## and changes no node property.
## Prints one RESULT json line.
## Run: godot --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1

const BotProfiles := preload("res://tests/bot_profiles.gd")
## Metres past the safe room's centre at which a run counts as having reached it.
const GOAL_MARGIN := 1.75
## Metres before the goal within which a skilled bot pushes on instead of regrouping.
const NEAR_GOAL_DISTANCE := 21.0

var field: Node
var survivor: Survivor
var rig: CameraRig
var director: Director
var scenario := "sprint"
var t := 0.0
var duration := 110.0
var use_dodge := true
var path: PackedVector3Array
var path_i := 0
## Gate positions along the route (z, south to north) and the goal z, read from the scene.
var gate_z: Array[float] = []
var goal_z := 0.0
var gateroute := false # --gateroute: pass through the middle of each gate opening in BOTH builds (same route either way)
var via := Vector3.ZERO # --via=x,z: first waypoint (forces the east or west side before the first gate)
var has_via := false
var replan := false # --replan: if the bot stalls, plan a new path from where it stands
var still_t := 0.0
var replans := 0
var stalled_time := 0.0

var hits := 0
var damage := 0.0
var dodges := 0
var downed_count := 0
var downed_time := -1.0
var safe_time := -1.0
var first_peak := -1.0
var crescendo_time := -1.0
var spawned_total := 0
var enemies_killed := 0
var killed_by_ally := 0
var killed_by_other := 0
var enemies_hit_survivor := {}
var ally_downs := 0
var seen := {}
var gave_up_beside := 0
var chase_frames := 0
var chase_lost_frames := 0
# v2 metrics
var windup_start := {}
var ready70 := {}
var min_telegraph := 999.0
var hits_dodge_ready := 0
var hits_dodge_busy := 0
var hits_by_state := {}
var spawn_visible := 0
var spawn_ahead := 0
var min_spawn_dist := 999.0
var intercepts := 0
var heading := Vector3.FORWARD
var first_hit_time := -1.0
var gates_live := 0
var gates_loaded := 0
var gates_fired := 0
var gate_enemies := 0
var hits_gate := 0
var gate_visible_at_load := 0
var gate_min_strike_dist := 999.0
var gate_unloads := 0
var trace := false
var smart_dodge := false
var eset := {}
var trace_every := 30
# Human-like profile
var profile_name := ""
var prof := {}
var stage := 5
var bot_rng: RandomNumberGenerator
var aware_at := {} # enemy -> time the bot may react to it
var reaction_delays := 0
var reaction_delay_sum := 0.0
var dodge_frames_suppressed := 0
var hesitate_p := 0.0
var hesitate_left := 0.0
var hesitated := {} # key -> true once rolled
var hesitations := 0
var hesitation_time := 0.0
var caution_left := 0.0
var cautious_time := 0.0
var caution_triggers := 0
var regroup_left := 0.0
var regroup_waits := 0
var regroup_time := 0.0
var abandons := 0
var strays := 0
var stray_target := Vector3.INF
var stray_section := -1
var bled_out := 0
var pulse_t := 0.0
var hear_radius := 0.0
var hear_chance := 0.0
var glance_rate := 0.0
var glance_left := 0.0
var hear_rolled := {}
var heard := 0
var glances := 0
var glance_spots := 0
var callout_rolled := {}
var callout_at := {} # enemy -> time the callout lands (counts as the bot seeing it)
var callouts := 0
var keep_close := 0.0
var keep_wait_left := 0.0
var keep_cooldown := 0.0
var keep_waits := 0
var keep_wait_time := 0.0


func _arg(name: String, default: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.substr(name.length() + 3)
	return default


func _initialize() -> void:
	scenario = _arg("scenario", "sprint")
	var seed_value := int(_arg("seed", "1"))
	seed(seed_value)
	smart_dodge = OS.get_cmdline_user_args().has("--smartdodge")
	replan = OS.get_cmdline_user_args().has("--replan")
	gateroute = OS.get_cmdline_user_args().has("--gateroute")
	if _arg("via", "") != "":
		has_via = true
		via = Vector3(float(_arg("via", "").get_slice(",", 0)), 0, float(_arg("via", "").get_slice(",", 1)))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--eset="):
			var spec := a.substr(7)
			eset[spec.get_slice("=", 0)] = str_to_var(spec.get_slice("=", 1))
	trace = OS.get_cmdline_user_args().has("--trace") or _arg("trace", "") != ""
	trace_every = int(_arg("trace", "30")) if _arg("trace", "") != "" else 30
	use_dodge = not OS.get_cmdline_user_args().has("--nododge")
	duration = float(_arg("duration", "110"))
	profile_name = _arg("profile", "")
	prof = BotProfiles.lookup(profile_name)
	if profile_name != "" and prof.is_empty() and profile_name != "none":
		quit(2)
		return
	stage = int(_arg("profile-stage", "5"))
	if not prof.is_empty():
		bot_rng = RandomNumberGenerator.new()
		bot_rng.seed = int(_arg("botseed", str(hash([seed_value, profile_name]))))
	field = (load("res://scenes/battlefield.tscn") as PackedScene).instantiate()
	root.add_child(field)
	# --set=NodePath:property=value  (tuning sweeps; value parsed with str_to_var)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--set="):
			var spec := a.substr(6)
			var node_path := spec.get_slice(":", 0)
			var rest := spec.get_slice(":", 1)
			var prop := rest.get_slice("=", 0)
			var node := field.get_node(node_path)
			node.set(prop, str_to_var(rest.get_slice("=", 1)))
	survivor = field.get_node("Survivor")
	rig = field.get_node("CameraRig")
	director = field.get_node("Director")
	director.phase_changed.connect(_on_phase)
	director.crescendo_started.connect(func(_o): crescendo_time = t)
	if director.has_signal("intercept_started"):
		director.connect("intercept_started", func(_n): intercepts += 1)
	_run()


func _on_phase(p: int, _old: int) -> void:
	if p == Director.Phase.PEAK and first_peak < 0.0:
		first_peak = t


func _track_enemies() -> void:
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if seen.has(e):
			if seen[e] == "alive" and e.is_dead():
				seen[e] = "dead"
				enemies_killed += 1
				if e.health.current <= 0.0 and _last_source_is_ally(e):
					killed_by_ally += 1
				else:
					killed_by_other += 1
			continue
		seen[e] = "alive"
		spawned_total += 1
		for k in eset:
			e.set(k, eset[k])
		_record_spawn(e)
		e.state_changed.connect(_on_enemy_state.bind(e))


var last_source := {}
func _last_source_is_ally(e: Enemy) -> bool:
	var s = last_source.get(e)
	return s is AllyFighter


func _on_gate_struck(count: int, g: Node) -> void:
	gates_fired += 1
	gate_enemies += count
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if e.has_meta("gate") and e.get_meta("gate") == g.name and not e.is_dead():
			gate_min_strike_dist = minf(gate_min_strike_dist, e.global_position.distance_to(survivor.global_position))


func _record_spawn(e: Enemy) -> void:
	if t < 1.0:
		return # enemies placed in the scene, not spawned by the Director
	var d := e.global_position.distance_to(survivor.global_position)
	min_spawn_dist = minf(min_spawn_dist, d)
	var cam := root.get_camera_3d()
	if cam != null and cam.is_position_in_frustum(e.global_position + Vector3.UP):
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, e.global_position + Vector3.UP, Layers.WORLD)
		if survivor.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			spawn_visible += 1
			if e.has_meta("gate"):
				gate_visible_at_load += 1
			if trace:
				print("VISIBLE SPAWN t=%.2f at %s player %s cam %s dist %.1f phase %s" % [t, e.global_position, survivor.global_position, cam.global_position, d, director.get_phase_name()])
	var rel := e.global_position - survivor.global_position
	rel.y = 0.0
	if rel.length() > 0.1 and heading.angle_to(rel) < deg_to_rad(50.0) and t > 0.5:
		spawn_ahead += 1


func _on_enemy_state(s: int, old: int, e: Enemy) -> void:
	if Enemy.State.keys()[s].contains("WINDUP"):
		windup_start[e] = t
		ready70.erase(e)
	# Gave up a chase while the survivor was alive and close by (lost-sight bug signature).
	if old == Enemy.State.CHASE and (s == Enemy.State.INVESTIGATE or s == Enemy.State.PATROL or s == Enemy.State.IDLE):
		if not survivor.is_downed() and e.global_position.distance_to(survivor.global_position) < 8.0:
			gave_up_beside += 1


func _connect_survivor() -> void:
	for a in field.get_node("Allies").get_children():
		(a as AllyFighter).health.died.connect(func(): ally_downs += 1)
	survivor.hurtbox.hit_received.connect(func(h: HitData, applied: float):
		hits += 1
		damage += applied
		if first_hit_time < 0.0:
			first_hit_time = t
		if h.source is Enemy:
			var src := h.source as Enemy
			enemies_hit_survivor[src] = true
			if src.has_meta("gate"):
				hits_gate += 1
			var sn := src.get_state_name()
			hits_by_state[sn] = int(hits_by_state.get(sn, 0)) + 1
			if windup_start.has(src):
				min_telegraph = minf(min_telegraph, t - float(windup_start[src]))
			if ready70.get(src, true):
				hits_dodge_ready += 1
			else:
				hits_dodge_busy += 1)
	survivor.downed.connect(func():
		downed_count += 1
		if downed_time < 0.0:
			downed_time = t)


func _hook_enemy_damage() -> void:
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if not e.has_meta("hooked"):
			e.set_meta("hooked", true)
			e.health.damaged.connect(func(_amount: float, hit: HitData):
				if hit != null:
					last_source[e] = hit.source)


func _run() -> void:
	for i in 10: await physics_frame
	_connect_survivor()
	_setup_profile()
	_read_route_markers()
	for g: Gate in get_nodes_in_group(Gate.GROUP):
		if g.armed:
			gates_live += 1
		g.loaded.connect(func(_n): gates_loaded += 1)
		g.struck.connect(_on_gate_struck.bind(g))
	var map := survivor.get_world_3d().navigation_map
	path = _plan_path(survivor.global_position)
	var limit := duration
	while t < limit:
		await physics_frame
		t += 1.0 / 60.0
		_track_enemies()
		_hook_enemy_damage()
		_update_awareness()
		_steer()
		_auto_dodge()
		if trace and int(t * 60.0 + 0.5) % trace_every == 0:
			_trace()
		for n in get_nodes_in_group(Enemy.GROUP):
			var e := n as Enemy
			if e.state == Enemy.State.CHASE:
				chase_frames += 1
				if e._lost_timer > 0.0:
					chase_lost_frames += 1
		if scenario != "hold" and safe_time < 0.0 and survivor.global_position.z < goal_z + GOAL_MARGIN:
			safe_time = t
			break
	var result := {
		"scenario": scenario,
		"seed": int(_arg("seed", "1")),
		"hits": hits,
		"damage": damage,
		"dodges": dodges,
		"downed": downed_count > 0,
		"downed_count": downed_count,
		"downed_time": downed_time,
		"safe_time": safe_time,
		"first_peak": first_peak,
		"crescendo_time": crescendo_time,
		"enemies_spawned": spawned_total,
		"enemies_killed": enemies_killed,
		"killed_by_ally": killed_by_ally,
		"killed_by_other": killed_by_other,
		"enemies_reached_survivor": enemies_hit_survivor.size(),
		"ally_downs": ally_downs,
		"gave_up_chase_beside_survivor": gave_up_beside,
		"chase_lost_sight_fraction": (float(chase_lost_frames) / chase_frames) if chase_frames > 0 else 0.0,
		"end_time": t,
		"first_hit_time": first_hit_time,
		"min_telegraph": min_telegraph if min_telegraph < 900.0 else -1.0,
		"hits_dodge_ready": hits_dodge_ready,
		"hits_dodge_busy": hits_dodge_busy,
		"hits_leap": int(hits_by_state.get("LEAP", 0)),
		"spawn_visible": spawn_visible,
		"spawn_ahead": spawn_ahead,
		"min_spawn_dist": min_spawn_dist if min_spawn_dist < 900.0 else -1.0,
		"intercepts": intercepts,
		"gates_live": gates_live,
		"replans": replans,
		"stalled_time": stalled_time,
		"gate_states": get_nodes_in_group(Gate.GROUP).map(func(g): return "%s=%s" % [g.name, g.get_state_name()]),
		"gates_loaded": gates_loaded,
		"gates_fired": gates_fired,
		"gate_enemies": gate_enemies,
		"hits_gate": hits_gate,
		"gate_visible_at_load": gate_visible_at_load,
		"gate_min_strike_dist": gate_min_strike_dist if gate_min_strike_dist < 900.0 else -1.0,
		"survivor_hp": survivor.health.current,
		"profile": profile_name if not prof.is_empty() else "none",
		"profile_stage": stage if not prof.is_empty() else 0,
		"reaction_delays": reaction_delays,
		"reaction_delay_mean": (reaction_delay_sum / reaction_delays) if reaction_delays > 0 else 0.0,
		"dodge_frames_suppressed": dodge_frames_suppressed,
		"hesitations": hesitations,
		"hesitation_time": hesitation_time,
		"caution_triggers": caution_triggers,
		"cautious_time": cautious_time,
		"regroup_waits": regroup_waits,
		"regroup_time": regroup_time,
		"strays": strays,
		"heard": heard,
		"glances": glances,
		"glance_spots": glance_spots,
		"callouts": callouts,
		"keep_waits": keep_waits,
		"keep_wait_time": keep_wait_time,
		"abandons": abandons,
		"bled_out": bled_out,
		"ended_downed": survivor.is_downed(),
		"wipe": bled_out > 0 or survivor.is_downed(),
		"final_z": survivor.global_position.z,
	}
	print("RESULT " + JSON.stringify(result))
	quit()


## Reads the route layout from the scene: each gate's z, and the safe room's z as the goal.
func _read_route_markers() -> void:
	var gates: Array[Gate] = []
	for node in get_nodes_in_group(Gate.GROUP):
		gates.append(node as Gate)
	gates.sort_custom(func(a: Gate, b: Gate) -> bool: return a.global_position.z > b.global_position.z)
	for gate in gates:
		gate_z.append(gate.global_position.z)
	var safe_room := field.get_node("SafeRoom") as SafeRoom
	goal_z = safe_room.global_position.z


func _plan_path(from: Vector3) -> PackedVector3Array:
	var map := survivor.get_world_3d().navigation_map
	var goals: Array[Vector3] = []
	if has_via and via.z < from.z - 3.0:
		goals.append(via)
	if gateroute:
		for z in gate_z:
			if z < from.z - 3.0:
				goals.append(Vector3(0, 0, z))
	goals.append(Vector3(0, 0, goal_z))
	var result := PackedVector3Array()
	var at := from
	for g in goals:
		var leg := NavigationServer3D.map_get_path(map, at, g, true)
		for i in leg.size():
			if i == 0 and result.size() > 0:
				continue
			result.append(leg[i])
		at = g
	return result


func _steer() -> void:
	Input.action_release("move_forward")
	Input.action_release("sprint")
	if scenario == "hold" or survivor.is_downed() or path_i >= path.size() or safe_time >= 0.0:
		return
	var flat_speed := Vector2(survivor.velocity.x, survivor.velocity.z).length()
	still_t = still_t + 1.0 / 60.0 if flat_speed < 0.3 else 0.0
	if still_t > 1.0:
		stalled_time += 1.0 / 60.0
	if replan and still_t > 1.5:
		path = _plan_path(survivor.global_position)
		path_i = mini(1, path.size() - 1)
		replans += 1
		still_t = 0.0
	var p := path[path_i]
	if stray_target != Vector3.INF:
		p = stray_target
	var to := Vector3(p.x - survivor.global_position.x, 0, p.z - survivor.global_position.z)
	if to.length() < 0.8:
		if stray_target != Vector3.INF:
			stray_target = Vector3.INF
		else:
			path_i += 1
		return
	heading = to.normalized()
	rig._yaw = Vector3.FORWARD.signed_angle_to(to, Vector3.UP)
	rig._apply_rotation()
	if not prof.is_empty() and _profile_holds():
		return
	Input.action_press("move_forward")
	if scenario == "sprint" and not (stage >= 2 and caution_left > 0.0):
		Input.action_press("sprint")


func _auto_dodge() -> void:
	if not use_dodge:
		return
	for e in get_nodes_in_group(Enemy.GROUP):
		var en := e as Enemy
		var prog := en.get_windup_progress()
		if prog > 0.7 and not ready70.has(en):
			ready70[en] = survivor.can_dodge()
		# Normal attacks: react within 5 m. A leap is telegraphed from farther away, so react earlier,
		# but only when it is aimed at the survivor.
		var is_leap := en.get_state_name() == "LEAP_WINDUP" and en.target == survivor
		var reach := 12.0 if is_leap else 5.0
		if prog > 0.7 and en.global_position.distance_to(survivor.global_position) < reach:
			if not prof.is_empty() and t < float(aware_at.get(en, INF)):
				if survivor.can_dodge():
					dodge_frames_suppressed += 1
				continue
			var side := (survivor.global_position - en.global_position).cross(Vector3.UP).normalized()
			if smart_dodge and not _clear(side) and _clear(-side):
				side = -side
			if survivor.dodge(side):
				dodges += 1


func _trace() -> void:
	var near := []
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if e.is_dead():
			continue
		var d := e.global_position.distance_to(survivor.global_position)
		if d < 25.0:
			near.append("%s@%.0f(%.0f,%.0f)" % [e.get_state_name().substr(0, 4), d, e.global_position.x, e.global_position.z])
	var gs := []
	for g: Gate in get_nodes_in_group(Gate.GROUP):
		gs.append("%s:%s%s" % [g.name, g.get_state_name().substr(0, 4), "" if g.armed else "(off)"])
	var wp := path[mini(path_i, path.size() - 1)] if path.size() > 0 else Vector3.ZERO
	print("T %.1f %s z=%.1f x=%.1f v=%.1f wp=(%.1f,%.1f) %s hp=%.0f ph=%s st=%.0f %s" % [t, gs, survivor.global_position.z, survivor.global_position.x, Vector3(survivor.velocity.x, 0, survivor.velocity.z).length(), wp.x, wp.z, survivor.get_state_name(), survivor.health.current, director.get_phase_name(), director.stress, near])


func _clear(dir: Vector3) -> bool:
	var from := survivor.global_position + Vector3.UP * 0.8
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 3.8, Layers.WORLD)
	return survivor.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# --- Human-like profile ------------------------------------------------------

func _setup_profile() -> void:
	survivor.bled_out.connect(func(): bled_out += 1)
	if prof.is_empty():
		return
	var allies := field.get_node("Allies").get_children()
	for a in allies:
		var ally := a as AllyFighter
		ally.rng = RandomNumberGenerator.new()
		ally.rng.seed = bot_rng.randi()
		var r: Array = prof["reaction"]
		ally.reaction_delay = Vector2(r[0], r[1])
		if stage >= 3:
			ally.revive_delay_near = Vector2(prof["revive_near"][0], prof["revive_near"][1])
			ally.revive_delay_busy = Vector2(prof["revive_busy"][0], prof["revive_busy"][1])
		if stage >= 2:
			ally.health.died.connect(_on_ally_down)
	if stage >= 2:
		survivor.downed.connect(_start_caution)
		hesitate_p = BotProfiles.draw(bot_rng, prof["hesitate_chance"])
	if stage >= 6:
		keep_close = BotProfiles.draw(bot_rng, prof["keep_close"])
		for a in allies:
			(a as AllyFighter).follow_distance = BotProfiles.draw(bot_rng, prof["ally_spacing"])
	if stage >= 4:
		hear_radius = BotProfiles.draw(bot_rng, prof["hear_radius"])
		hear_chance = BotProfiles.draw(bot_rng, prof["hear_chance"])
		glance_rate = BotProfiles.draw(bot_rng, prof["glance_rate"])


## A threat counts as seen when it is on screen with a clear line from the camera, or within 3 m.
## The bot may react to it only after the profile's reaction delay.
func _update_awareness() -> void:
	if prof.is_empty():
		return
	var cam := root.get_camera_3d()
	var space := survivor.get_world_3d().direct_space_state
	var head := survivor.global_position + Vector3.UP * 1.5
	if stage >= 4:
		if glance_left > 0.0:
			glance_left -= 1.0 / 60.0
		elif bot_rng.randf() < glance_rate / 60.0:
			glance_left = BotProfiles.GLANCE_TIME
			glances += 1
	for n in get_nodes_in_group(Enemy.GROUP):
		var e := n as Enemy
		if aware_at.has(e) or e.is_dead():
			continue
		var aim := e.get_aim_point()
		var d := e.global_position.distance_to(survivor.global_position)
		var seen := d < 3.0
		var extra := 0.0
		if callout_at.has(e) and t >= float(callout_at[e]):
			seen = true
		if not seen and d < 30.0 and cam != null and cam.is_position_in_frustum(aim):
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, aim, Layers.WORLD)
			seen = space.intersect_ray(q).is_empty()
		if not seen and stage >= 4 and e.state != Enemy.State.AMBUSH:
			# Check-behind glance: any threat in the open nearby is spotted.
			if glance_left > 0.0 and d < BotProfiles.GLANCE_RANGE:
				seen = space.intersect_ray(PhysicsRayQueryParameters3D.create(head, aim, Layers.WORLD)).is_empty()
				if seen:
					glance_spots += 1
			# Hearing: one roll per threat when it first comes inside the hearing radius.
			if not seen and d < hear_radius and not hear_rolled.has(e):
				hear_rolled[e] = true
				if bot_rng.randf() < hear_chance:
					seen = true
					heard += 1
					extra = BotProfiles.draw(bot_rng, prof["hear_delay"])
		if not seen and stage >= 5 and not callout_rolled.has(e) and _ally_targets(e):
			callout_rolled[e] = true
			if bot_rng.randf() < BotProfiles.draw(bot_rng, prof["callout_chance"]):
				callout_at[e] = t + BotProfiles.draw(bot_rng, prof["callout_delay"])
				callouts += 1
		if seen:
			var delay := BotProfiles.draw(bot_rng, prof["reaction"]) + extra
			aware_at[e] = t + delay
			reaction_delays += 1
			reaction_delay_sum += delay


## Allies go down often here, so only a near-wipe (both allies down at once) makes the bot cautious;
## the survivor going down always does.
func _on_ally_down() -> void:
	for a in field.get_node("Allies").get_children():
		if (a as AllyFighter).state != AllyFighter.State.DOWNED and not (a as AllyFighter).health.is_dead():
			return
	_start_caution()


func _nearest_standing_ally() -> float:
	var best := INF
	for a in field.get_node("Allies").get_children():
		var ally := a as AllyFighter
		if ally.state != AllyFighter.State.DOWNED:
			best = minf(best, ally.global_position.distance_to(survivor.global_position))
	return best


func _ally_targets(e: Enemy) -> bool:
	for a in field.get_node("Allies").get_children():
		var ally := a as AllyFighter
		if ally.state != AllyFighter.State.DOWNED and ally.current_target == e:
			return true
	return false


func _start_caution() -> void:
	caution_triggers += 1
	caution_left = maxf(caution_left, BotProfiles.draw(bot_rng, prof["caution_time"]))


func _near_goal() -> bool:
	return survivor.global_position.z < goal_z + NEAR_GOAL_DISTANCE


## Profile reasons to not press forward this frame (true = hold still). Stage 2+ only.
func _profile_holds() -> bool:
	var dt := 1.0 / 60.0
	if stage < 2:
		return false
	var z := survivor.global_position.z
	var skilled_push := bool(prof["abandon_near_goal"]) and _near_goal() and stage >= 3
	if caution_left > 0.0:
		caution_left -= dt
		cautious_time += dt
	# Straying: once per route section, maybe wander sideways off the line, then come back.
	if stage >= 3 and stray_target == Vector3.INF:
		var section := 0
		for gz in gate_z:
			if z < gz:
				section += 1
		if section != stray_section:
			stray_section = section
			if bot_rng.randf() < BotProfiles.draw(bot_rng, prof["stray_chance"]):
				var side := heading.cross(Vector3.UP).normalized() * (1.0 if bot_rng.randf() < 0.5 else -1.0)
				var want := survivor.global_position + side * BotProfiles.draw(bot_rng, prof["stray_dist"]) + heading * 3.0
				var map := survivor.get_world_3d().navigation_map
				stray_target = NavigationServer3D.map_get_closest_point(map, want)
				strays += 1
	# Hesitation: pause before a gate opening (doorway) or a sharp corner on the path.
	if hesitate_left > 0.0:
		hesitate_left -= dt
		hesitation_time += dt
		return true
	if not skilled_push:
		var key := ""
		for gz in gate_z:
			if z > gz and z - gz < 4.0:
				key = "g%.0f" % gz
		if key == "" and path_i > 0 and path_i < path.size() - 1:
			var a := path[path_i] - path[path_i - 1]
			var b := path[path_i + 1] - path[path_i]
			a.y = 0.0
			b.y = 0.0
			if a.length() > 0.5 and b.length() > 0.5 and a.angle_to(b) > deg_to_rad(45.0) \
					and survivor.global_position.distance_to(path[path_i]) < 2.0:
				key = "c%d" % path_i
		if key != "" and not hesitated.has(key):
			hesitated[key] = true
			var p := hesitate_p + (0.2 if caution_left > 0.0 else 0.0)
			if key.begins_with("c"):
				p *= 0.5
			if bot_rng.randf() < p:
				hesitations += 1
				hesitate_left = BotProfiles.draw(bot_rng, prof["hesitate_time"])
				return true
	# Spacing discipline: wait (at most KEEP_CLOSE_WAIT s at a time) for a standing ally to close in.
	if stage >= 6 and not skilled_push:
		keep_cooldown = maxf(0.0, keep_cooldown - dt)
		if keep_wait_left > 0.0:
			keep_wait_left -= dt
			keep_wait_time += dt
			if _nearest_standing_ally() <= keep_close * 0.6:
				keep_wait_left = 0.0
			if keep_wait_left <= 0.0:
				keep_cooldown = 2.0
			else:
				return true
		elif keep_cooldown <= 0.0 and _nearest_standing_ally() > keep_close:
			keep_waits += 1
			keep_wait_left = BotProfiles.KEEP_CLOSE_WAIT
			return true
	# Cautious: advance in short bursts and keep the team close.
	if caution_left > 0.0 and not skilled_push:
		if stage >= 3:
			if regroup_left > 0.0:
				regroup_left -= dt
				regroup_time += dt
				if _team_close():
					regroup_left = 0.0
				return regroup_left > 0.0
			if not _team_close():
				regroup_waits += 1
				regroup_left = BotProfiles.draw(bot_rng, prof["regroup_time"])
				return true
		pulse_t = fmod(pulse_t + dt, 1.2)
		return pulse_t > 0.8
	if skilled_push and caution_left > 0.0 and not _team_close():
		if regroup_left == 0.0:
			abandons += 1
			regroup_left = -1.0
	return false


## True when every ally that is up is within 6 m (downed allies count as far for non-skilled bots).
func _team_close() -> bool:
	for a in field.get_node("Allies").get_children():
		var ally := a as AllyFighter
		if ally.state == AllyFighter.State.DOWNED and ally.global_position.distance_to(survivor.global_position) > 15.0:
			continue # too far back to wait for
		if ally.global_position.distance_to(survivor.global_position) > 6.0:
			return false
	return true
