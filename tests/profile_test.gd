extends SceneTree
## Headless checks for the playthrough bot profiles (tests/bot_profiles.gd) and the opt-in
## AllyFighter timing knobs. Run: godot --headless --path . --script res://tests/profile_test.gd

const BotProfiles := preload("res://tests/bot_profiles.gd")
const RANGE_KEYS: Array[String] = ["reaction", "hesitate_chance", "hesitate_time", "caution_time", "revive_near",
		"revive_busy", "stray_chance", "stray_dist", "regroup_time", "hear_radius", "hear_chance", "hear_delay", "glance_rate", "callout_chance", "callout_delay", "ally_spacing", "keep_close"]

var _failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	print("%s: %s" % ["PASS" if condition else "FAIL", message])
	if not condition:
		_failures += 1


func _run() -> void:
	# --- Profile table ---
	_check(BotProfiles.lookup("").is_empty() and BotProfiles.lookup("none").is_empty(),
			"no profile resolves to an empty profile (bot unchanged)")
	for profile_name in BotProfiles.NAMES:
		var p := BotProfiles.lookup(profile_name)
		var ok := not p.is_empty()
		for key in RANGE_KEYS:
			ok = ok and p.has(key) and p[key].size() == 2 and float(p[key][0]) <= float(p[key][1]) and float(p[key][0]) >= 0.0
		_check(ok, "%s profile has every range, each min <= max" % profile_name)
		_check(float(p["reaction"][0]) >= 1.0 and float(p["reaction"][1]) <= 3.0, "%s reaction delay is within 1-3 s" % profile_name)
	_check(BotProfiles.lookup("skilled")["abandon_near_goal"] and not BotProfiles.lookup("casual")["abandon_near_goal"],
			"only the skilled profile abandons near the goal")
	_check(float(BotProfiles.lookup("novice")["reaction"][0]) >= float(BotProfiles.lookup("skilled")["reaction"][0])
			and float(BotProfiles.lookup("novice")["hesitate_chance"][0]) > float(BotProfiles.lookup("skilled")["hesitate_chance"][1]),
			"novice reacts no faster and hesitates more than skilled")
	# Awareness must rise with skill: strictly increasing hearing radius, hearing chance and glance rate,
	# and a strictly shorter extra delay for heard threats.
	for i in BotProfiles.NAMES.size() - 1:
		var lo := BotProfiles.lookup(BotProfiles.NAMES[i])
		var hi := BotProfiles.lookup(BotProfiles.NAMES[i + 1])
		for key: String in ["hear_radius", "hear_chance", "glance_rate", "callout_chance"]:
			_check(float(hi[key][0]) > float(lo[key][0]) and float(hi[key][1]) > float(lo[key][1]),
					"%s %s is above %s" % [BotProfiles.NAMES[i + 1], key, BotProfiles.NAMES[i]])
		_check(float(hi["hear_delay"][1]) < float(lo["hear_delay"][1]),
				"%s hears faster than %s" % [BotProfiles.NAMES[i + 1], BotProfiles.NAMES[i]])
		_check(float(hi["ally_spacing"][1]) < float(lo["ally_spacing"][1]) and float(hi["keep_close"][1]) < float(lo["keep_close"][1]),
				"%s keeps tighter spacing than %s" % [BotProfiles.NAMES[i + 1], BotProfiles.NAMES[i]])
		_check(float(hi["callout_delay"][1]) < float(lo["callout_delay"][1]),
				"%s team calls out faster than %s" % [BotProfiles.NAMES[i + 1], BotProfiles.NAMES[i]])
	_check(float(BotProfiles.lookup("skilled")["hear_chance"][1]) <= 1.0 and float(BotProfiles.lookup("skilled")["callout_chance"][1]) <= 1.0,
			"hearing and callout chances are probabilities")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var all_in := true
	for i in 200:
		var v := BotProfiles.draw(rng, [1.0, 3.0])
		all_in = all_in and v >= 1.0 and v <= 3.0
	_check(all_in, "draw stays inside the range")

	# --- AllyFighter timing knobs: defaults keep today's behaviour ---
	var ally: AllyFighter = (load("res://scenes/ally_fighter.tscn") as PackedScene).instantiate()
	_check(ally.reaction_delay == Vector2.ZERO and ally.revive_delay_near == Vector2.ZERO and ally.revive_delay_busy == Vector2.ZERO,
			"ally timing knobs default to zero")
	var enemy: Enemy = (load("res://scenes/enemy.tscn") as PackedScene).instantiate()
	_check(ally._target_ready(enemy), "with no reaction delay an ally may fire at a new target at once")
	_check(ally.rng == null, "with no reaction delay an ally draws no random numbers")
	_check(ally._revive_wait_done(), "with no revive delay an ally may start a revive at once")
	ally.reaction_delay = Vector2(1.0, 1.0)
	_check(not ally._target_ready(enemy), "with a 1 s reaction delay the first shot at a new target waits")
	ally._clock += 1.01
	_check(ally._target_ready(enemy), "after the reaction delay the ally may fire")
	ally.free()
	enemy.free()

	print("")
	print("%s: %d failure(s)" % ["FAILED" if _failures > 0 else "ALL CHECKS PASSED", _failures])
	quit(1 if _failures > 0 else 0)
