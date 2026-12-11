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
		"hear_radius": [4.0, 6.0],    # inferred: m, an off-screen threat this close can be heard
		"hear_chance": [0.3, 0.5],    # inferred: chance a threat inside hear_radius is noticed
		"hear_delay": [1.0, 2.0],     # inferred: s added to the reaction delay for a heard threat
		"glance_rate": [0.01, 0.03],  # inferred: check-behind glances per second
		"callout_chance": [0.1, 0.2], # inferred: chance an ally calls out a threat it targets that the bot has not seen
		"callout_delay": [2.0, 4.0],  # inferred: s from the ally targeting it to the callout
		"ally_spacing": [5.0, 7.0],    # inferred: m, allies follow this close (scene default 3.5)
		"keep_close": [13.0, 16.0],     # inferred: m, the bot waits (up to 3 s) when no standing ally is this close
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
		"hear_radius": [6.0, 8.0],    # inferred: m, an off-screen threat this close can be heard
		"hear_chance": [0.5, 0.7],    # inferred: chance a threat inside hear_radius is noticed
		"hear_delay": [0.5, 1.5],     # inferred: s added to the reaction delay for a heard threat
		"glance_rate": [0.03, 0.06],  # inferred: check-behind glances per second
		"callout_chance": [0.3, 0.5], # inferred: chance an ally calls out a threat it targets that the bot has not seen
		"callout_delay": [1.5, 3.0],  # inferred: s from the ally targeting it to the callout
		"ally_spacing": [4.0, 6.0],    # inferred: m, allies follow this close (scene default 3.5)
		"keep_close": [10.0, 13.0],     # inferred: m, the bot waits (up to 3 s) when no standing ally is this close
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
		"hear_radius": [8.0, 11.0],    # inferred: m, an off-screen threat this close can be heard
		"hear_chance": [0.7, 0.85],    # inferred: chance a threat inside hear_radius is noticed
		"hear_delay": [0.3, 1.0],     # inferred: s added to the reaction delay for a heard threat
		"glance_rate": [0.08, 0.12],  # inferred: check-behind glances per second
		"callout_chance": [0.6, 0.75], # inferred: chance an ally calls out a threat it targets that the bot has not seen
		"callout_delay": [1.0, 2.0],  # inferred: s from the ally targeting it to the callout
		"ally_spacing": [3.0, 4.0],    # inferred: m, allies follow this close (scene default 3.5)
		"keep_close": [7.0, 10.0],     # inferred: m, the bot waits (up to 3 s) when no standing ally is this close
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
		"hear_radius": [10.0, 14.0],    # inferred: m, an off-screen threat this close can be heard
		"hear_chance": [0.85, 1.0],    # inferred: chance a threat inside hear_radius is noticed
		"hear_delay": [0.0, 0.5],     # inferred: s added to the reaction delay for a heard threat
		"glance_rate": [0.15, 0.25],  # inferred: check-behind glances per second
		"callout_chance": [0.85, 0.95], # inferred: chance an ally calls out a threat it targets that the bot has not seen
		"callout_delay": [0.5, 1.0],  # about 1 s seen in a skilled recording; range inferred: s from the ally targeting it to the callout
		"ally_spacing": [2.0, 3.0],    # inferred: m, allies follow this close (scene default 3.5)
		"keep_close": [5.0, 7.0],     # inferred: m, the bot waits (up to 3 s) when no standing ally is this close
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


## Seconds a check-behind glance lasts.
const GLANCE_TIME := 0.6
## How far a glance can spot a threat (m).
const GLANCE_RANGE := 20.0


## Longest single wait for the team to close up under keep_close (s).
const KEEP_CLOSE_WAIT := 3.0


## Uniform draw inside a [min, max] range.
static func draw(rng: RandomNumberGenerator, range_value: Array) -> float:
	return rng.randf_range(float(range_value[0]), float(range_value[1]))
