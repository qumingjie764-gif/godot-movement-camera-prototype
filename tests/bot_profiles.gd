extends RefCounted
## Human-like behaviour profiles for the playthrough bot (tests/playthrough.gd --profile=NAME).
##
## Every value is a [min, max] range; the harness draws inside it with its own seeded
## RandomNumberGenerator, never the global one, so a run without --profile is unchanged.
## Timings come from notes on recorded co-op shooter play sessions (creator videos and
## livestreams, four skill tiers). Values marked "inferred" were not measured directly and are
## starting points to tune; the rest are rough visual estimates from the recordings.

const NAMES: Array[String] = ["novice", "casual", "competent", "skilled"]

const PROFILES := {
	"novice": {
		"reaction": [2.0, 3.0],          # s from first seeing a threat to reacting (dodge / first shot)
		"hesitate_chance": [0.6, 0.8],   # inferred: chance to stop at a gate opening or blind corner
		"hesitate_time": [1.0, 3.0],     # inferred: s
		"caution_time": [30.0, 60.0],    # inferred: s of cautious mood after a teammate goes down
		"revive_near": [5.0, 9.0],       # inferred: s before an ally starts a revive, near and free
		"revive_busy": [16.0, 22.0],     # inferred: s, far away or fighting
		"stray_chance": [0.3, 0.5],      # inferred: chance per route section to wander off the line
		"stray_dist": [3.0, 10.0],       # m
		"regroup_time": [10.0, 20.0],    # s, longest wait for the team to close up
		"abandon_near_goal": false,
	},
	"casual": {
		"reaction": [1.0, 3.0],
		"hesitate_chance": [0.4, 0.6],   # inferred
		"hesitate_time": [1.0, 3.0],     # inferred
		"caution_time": [20.0, 60.0],    # inferred
		"revive_near": [3.0, 9.0],
		"revive_busy": [12.0, 22.0],
		"stray_chance": [0.25, 0.4],     # inferred
		"stray_dist": [5.0, 15.0],
		"regroup_time": [5.0, 30.0],
		"abandon_near_goal": false,
	},
	"competent": {
		"reaction": [1.0, 2.0],
		"hesitate_chance": [0.2, 0.4],   # inferred
		"hesitate_time": [0.5, 2.0],     # inferred
		"caution_time": [10.0, 30.0],    # inferred
		"revive_near": [0.0, 5.0],
		"revive_busy": [5.0, 12.0],
		"stray_chance": [0.1, 0.2],      # inferred
		"stray_dist": [3.0, 15.0],
		"regroup_time": [5.0, 10.0],
		"abandon_near_goal": false,
	},
	"skilled": {
		"reaction": [1.0, 2.0],
		"hesitate_chance": [0.0, 0.1],
		"hesitate_time": [0.0, 0.5],     # inferred
		"caution_time": [0.0, 20.0],     # inferred
		"revive_near": [0.0, 5.0],       # inferred
		"revive_busy": [5.0, 10.0],      # inferred
		"stray_chance": [0.0, 0.1],
		"stray_dist": [5.0, 15.0],
		"regroup_time": [2.0, 5.0],      # inferred
		"abandon_near_goal": true,
	},
}


## Returns the profile for `profile_name`, or an empty Dictionary for "" / "none".
## Pushes an error and returns an empty Dictionary for an unknown name.
static func lookup(profile_name: String) -> Dictionary:
	if profile_name == "" or profile_name == "none":
		return {}
	if not PROFILES.has(profile_name):
		push_error("unknown --profile '%s' (expected one of %s)" % [profile_name, NAMES])
		return {}
	return PROFILES[profile_name]


## Uniform draw inside a [min, max] range.
static func draw(rng: RandomNumberGenerator, range_value: Array) -> float:
	return rng.randf_range(float(range_value[0]), float(range_value[1]))
