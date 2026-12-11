# Godot Movement and Camera Prototype

A small, generic third-person movement and orbit-camera test for **Godot 4**, written in GDScript. It is a starting point for character controllers: a capsule player, a camera that does not clip into walls, and a test level built entirely from primitive shapes.

![Screenshot of the test level with the HUD](docs/screenshot.png)

## Features

- **Character controller** (`CharacterBody3D`): camera-relative walk, sprint, jump and gravity, plus automatic step-up over low ledges such as stairs.
- **Two movement feels** from one script. Press `Tab` to switch between a *heavy* profile (slow, stiff, low jump, little air control) and a *light* profile (fast, agile, high jump). Each feel is a `MovementProfile` resource with exported parameters, so you can tune it in the Inspector:
  - top speed (walk and sprint)
  - acceleration and deceleration
  - turn rate
  - air control
  - jump velocity and gravity scale
- **Orbit camera** on a `SpringArm3D`: mouse look with pitch limits, scroll-wheel zoom with smoothing, and collision so the camera moves in front of walls instead of going through them.
- **Test level** from primitives: floor and boundary walls, boxes of different sizes for scale, stairs, a gentle and a steep ramp, a raised platform, jump blocks of increasing height, a tunnel and some pillars for camera-collision testing. A small grid shader makes speed and scale easy to read.
- **On-screen HUD** with the controls and a live status line (active profile, speed, camera distance).
- **Combat and pacing slice** in a separate greybox scene, `scenes/battlefield.tscn` (see [Battlefield slice](#battlefield-slice)). The playable character survives by moving, not fighting: creature enemies hunt them, armed NPC allies fight back, and a pacing director decides when the pressure comes.
- **Headless test** that checks the behaviour above automatically.

## Controls

| Input | Action |
| --- | --- |
| `W` `A` `S` `D` / arrow keys | Move (relative to the camera) |
| `Shift` | Sprint |
| `Space` | Jump |
| `C` / right mouse button | Dodge (battlefield scene only) |
| `Tab` | Toggle heavy / light movement |
| Mouse | Look around |
| Scroll wheel | Zoom camera in / out |
| `R` | Respawn at the start |
| `Esc` | Release the mouse (click to capture it again) |

All actions are defined in `project.godot` under the Input Map, so they can be rebound in *Project > Project Settings > Input Map*.

## How to run

1. Install **Godot 4.4 or newer** (standard build, no .NET needed) from <https://godotengine.org/download>.
2. Clone this repository:
   ```
   git clone https://github.com/qumingjie764-gif/godot-movement-camera-prototype.git
   ```
3. Open Godot, choose **Import**, and select `project.godot` in the cloned folder.
4. Press **F5** (Run Project). The main scene is `scenes/main.tscn`.

The project uses the **Compatibility** renderer so it runs on almost any GPU.

### Godot version

Developed and tested with **Godot 4.7.2 stable** (Linux). The project does not use anything newer than Godot 4.4 as far as I know (script `.uid` files and physics interpolation), so 4.4 and later should work, but versions other than 4.7.2 have not been tested.

### Run the automated test

From the project root, with a Godot 4 binary on your path (or substitute the path to it):

```
godot --headless --import
godot --headless --script res://tests/smoke_test.gd
```

The test runs about 45 seconds of simulated gameplay in real time and prints `PASS` or `FAIL` per check. The exit code is `0` when everything passes. It checks that:

- all input actions exist
- the main scene loads
- walk and sprint reach their configured speeds
- the heavy and light profiles differ in top speed, turn speed and jump height
- the player can climb the stairs and the ramp, and a tall box blocks the player
- mouse look and pitch limits work
- scroll-wheel zoom works and is clamped
- a wall behind the player pulls the camera in
- falling out of the world respawns the player
- the Health component, dodge timing and director spawn-distance invariants hold
- the battlefield scene loads and its navmesh bakes
- an enemy spots the survivor, reaches CHASE and closes in on the navmesh
- a telegraphed strike damages and staggers the survivor; post-hit grace blocks a second hit
- dodge i-frames block damage (a direct hit and a real enemy strike), then end; dodge has a cooldown
- lethal damage downs the survivor and an ally revives them
- allied fire hits, staggers and kills an enemy
- the director goes BUILD_UP -> PEAK -> RELAX -> BUILD_UP, spawns during build-up and not while relaxing
- the crescendo trigger forces a PEAK and sends a hunting wave; the safe room pauses spawns and heals
- the debug HUD shows the downed state, director phase and stress
- ambush gates: dormant enemies load out of the camera's view, nothing attacks before the strike trigger, a strike fires once with full windups, no gates run during RELAX or in the safe room, backtracking unloads, and the same seed picks the same live gates

## Battlefield slice

Open `scenes/battlefield.tscn` and press **F6** (Run Current Scene). Everything is greybox and generic.

The route runs from the start (south) to a safe room (north):

1. **Start**: the survivor and two allied fighters (blue). An enemy patrols the first stretch.
2. **Main route** with low walls, crates and pillars for cover, and a **short side branch** (green walls) that leaves and rejoins the main route.
3. **Alarm prop** (red box): touching it sets off a loud noise, which is a **crescendo**. The director forces a PEAK and sends a wave of hunters.
4. A heavier **Brute** guards the last stretch.
5. **Ambush gates**: three wall-and-lintel gates across the route (the last one just before the safe room). Which ones are live this run is decided by the director.
6. **Safe room** (green, behind a narrow doorway): no spawns while inside, stress drains and health slowly returns.

How the pieces work:

- **Health / Hitbox / Hurtbox** (`scripts/combat/`): `Health` holds hit points and emits `damaged`, `died`, `healed` and `health_changed`. A `Hitbox` (Area3D) damages each overlapping `Hurtbox` once per swing while `active`. A `Hurtbox` forwards the hit to its `Health` and emits `hit_received` so its owner can react. Hitscan weapons call `Hurtbox.take_hit()` directly.
- **Survivor** (`scripts/survivor.gd`) extends `Player` without changing it: dodge with i-frames and a cooldown, stagger or knockdown when hit, a short grace period after a hit, a downed state with a slow crawl and a bleed-out timer, and loud footstep noise while sprinting (14 m by default, rebalanced from 26 m; walking is silent).
- **Enemy** (`scripts/ai/enemy.gd`): chases at `chase_speed` (6.0), or 0.8x of that (`sprint_chase_factor`) while the target is sprinting, so a sprinter can hold distance but a walker is caught. IDLE / PATROL, INVESTIGATE (noises), CHASE, WINDUP -> STRIKE -> RECOVER, STAGGER, DEAD, on a `NavigationAgent3D`. During the windup an orange orb grows over its head and the strike area lights up red on the ground. It stops turning halfway through, so a sideways dodge works. The **Brute** (`scenes/brute.tscn`) is the same script with bigger, slower values.
- **AllyFighter** (`scripts/ai/ally_fighter.gd`): follows the survivor, shoots the closest visible enemy (hitscan, with a tracer), revives the downed survivor when no enemy is close, and gets back up a while after being downed.
- **Director** (`scripts/ai/director.gd`): BUILD_UP -> PEAK -> RELAX, plus SAFE. Stress rises with damage taken and with enemies chasing nearby, and falls otherwise. Spawns come from `SpawnPoints` markers inside a distance window that the camera cannot see. Any noise at least `crescendo_loudness` wide starts a crescendo. During BUILD_UP every sprint footstep also pulls the next spawn closer by `noise_spawn_pull` seconds, so sprinting brings the threat sooner while walking does not (0.3 s by default).
- **Gate** (`scripts/battlefield/gate.gd`): a gate across the route with two exported trigger distances. When the survivor is on the approach side and within `load_distance` (about 30 m), the gate fills its hidden `Closets` markers with dormant enemies (`Enemy.AMBUSH`: crouched, ignoring noise and sight, growling every few seconds as a hint). A closet is used only if it is at least `min_load_distance` away and `SightCheck` finds it hidden from the camera at three heights, so the gate keeps retrying until one is. At `strike_distance` (about 6 m) the enemies spring: after a short `spring_delay` they chase and attack through the normal windups, so there is no unavoidable hit. If the survivor backs off beyond `unload_distance` the dormant enemies are removed and the gate resets. A gate that has fired is done. Shooting a dormant enemy wakes it.
- **Gate planning**: at the start of a run the director draws which gates are live (`min_live_gates`..`max_live_gates`, 2 to 3 of the 3 gates by default) and how many enemies each sends (`gate_min_enemies`..`gate_max_enemies`) from a seeded RNG (`gate_seed`, 0 = a new random seed each run, so replays differ). The same seed gives the same plan. At load time the count is scaled down with stress (`gate_stress_scale`) and capped by `max_alive`, and nothing loads or strikes during RELAX or in a safe room. The debug HUD lists each gate's state.
- **NoiseBus** (`scripts/combat/noise_bus.gd`): `NoiseBus.emit(tree, origin, radius, source)` tells every listener in range. Enemies investigate; the director listens for crescendos.
- The navmesh is baked from the level's static colliders when the scene starts (`scripts/battlefield/battlefield.gd`).

Physics layers (also named in *Project Settings > Layer Names > 3D Physics*): 1 world, 2 player, 3 enemy, 4 ally, 5 player hurtbox, 6 enemy hurtbox, 7 ally hurtbox, 8 trigger. `scripts/combat/layers.gd` has the same values as constants.

### Playthrough bot and human-like profiles

`tests/playthrough.gd` drives the survivor through the battlefield headless and prints one `RESULT` JSON line (hits, downs, `wipe`, `safe_time`, gate and profile metrics):

```
godot --headless --path . --fixed-fps 60 --script res://tests/playthrough.gd -- --scenario=walk --seed=1 --gateroute
```

Flags: `--scenario=sprint|walk|hold`, `--seed=N`, `--duration=S`, `--nododge`, `--smartdodge`, `--gateroute`, `--via=x,z`, `--replan`, `--trace[=N]`, `--set=Node:prop=value`, `--eset=prop=value`, and:

- `--profile=novice|casual|competent|skilled` makes the bot and the allies play more like people of that skill (ranges in `tests/bot_profiles.gd`; many are inferred starting values):
  1. a reaction delay (about 1-3 s) after a threat is first seen (on screen with a clear line, or within 3 m) before the bot dodges it, and before an ally's first shot at a new target;
  2. hesitation before gate openings and sharp corners, and a cautious mood after the bot goes down or both allies are down at once (no sprinting, stop-and-go advance, more hesitation);
  3. allies wait before starting a revive (longer when far away or fighting), the bot sometimes strays off the line once per route section, waits for the team to close up while cautious, and the skilled bot pushes on to the goal instead of waiting (abandonment).
- `--profile-stage=1..6` enables only the features up to that stage (default 5). Stage 6 is opt-in spacing discipline: allies follow closer and the bot waits up to 3 s for a standing ally, tighter for higher skill. In 2x45 runs it made the profiles more alike, so it is off by default. Stage 5 adds ally callouts: when an ally targets a threat the bot has not seen, it calls it out with a per-profile chance after a per-profile delay, and the bot then counts it as seen. Stage 4 adds awareness: off-screen threats inside a per-profile hearing radius are noticed with a per-profile chance and an extra delay, and check-behind glances (rare for novice, frequent for skilled) spot nearby threats in the open.
- `--botseed=N` seeds the profile RNG (default derived from `--seed`).

Without `--profile` the bot is unchanged: the profile code draws no random numbers and sets no node property, and the new `AllyFighter` timing exports (`reaction_delay`, `revive_delay_near`, `revive_delay_busy`) default to zero. The harness is not deterministic (physics timing), so compare arms over at least 2x45 runs and treat about 5 downs per 45 runs as noise.

`tests/profile_test.gd` and `tests/check_playthrough.sh` check the profiles and that a run without a profile reports no profile activity; CI runs both.

## Project layout

```
project.godot            Project settings and input map
scenes/
  main.tscn              Entry scene: environment, light, level, player, camera, HUD
  level.tscn             Test level built from primitive boxes
  player.tscn            CharacterBody3D with a capsule and a facing marker
  camera_rig.tscn        Node3D -> SpringArm3D -> Camera3D
  hud.tscn               Help text and status label
  battlefield.tscn       Greybox combat and pacing test route
  survivor.tscn          player.tscn plus Health, Hurtbox and the Survivor script
  enemy.tscn             Creature enemy with hitbox, hurtbox and windup tell
  brute.tscn             Heavier enemy variant (inherits enemy.tscn)
  ally_fighter.tscn      Armed NPC ally
  combat_hud.tscn        Debug HUD: health, state, dodge, director phase and stress
scripts/
  player.gd              Movement, jumping, step-up, profile switching
  movement_profile.gd    Resource with the tunable movement parameters
  camera_rig.gd          Mouse look, zoom, follow, collision setup
  hud.gd                 Status label updates
  survivor.gd            Player + dodge, hit reactions, downed state
  combat/                Health, Hitbox, Hurtbox, HitData, NoiseBus, Layers
  ai/                    Enemy, AllyFighter, Director
  battlefield/           Battlefield (navmesh bake), CrescendoTrigger, SafeRoom, CombatHud, Gate, SightCheck
resources/
  heavy_profile.tres     "Heavy" parameters
  light_profile.tres     "Light" parameters
shaders/grid.gdshader    World-space grid material for the level
tests/smoke_test.gd      Headless behaviour test
docs/screenshot.png      Screenshot used in this README
```

## Tuning tips

- Select `resources/heavy_profile.tres` or `resources/light_profile.tres` in the FileSystem dock and edit the values in the Inspector. Changes apply the next time you run the project.
- `Player` exports `gravity`, `max_step_height` and `kill_height`.
- `CameraRig` exports mouse sensitivity, pitch limits, zoom range and step, and follow smoothing.
- Combat tuning is exported with ranges, grouped in the Inspector: `Survivor` (Evade, Hit reactions, Downed, Noise), `Enemy` (Movement, Perception, Patrol, Attack, Stagger), `Hitbox` (damage, knockback), `AllyFighter` (Movement, Weapon, Support) and `Director` (Stress, Phases, Spawning, Crescendo, Noise, Safe room, Gates), `Gate` (distances, closets, enemy count) and the `Enemy` Ambush group.
- To add a third feel, create another `MovementProfile` resource and extend `Player._unhandled_input` to cycle through it.

## Known limitations

- Step-up is a simple approach: the body lifts over a low ledge and the floor snap settles it, so you may see a small bob on stairs.
- There are no animations, sound or gamepad bindings. The player is a capsule with a red box that shows which way it faces.
- Only keyboard and mouse input is defined.
- Battlefield: there is no finale set piece, no safe-room door, and enemies can follow the survivor into the safe room. Enemies pass through each other (no crowd avoidance). Allies cannot be revived by the survivor; they get up on their own. Placeholder visuals and no animation or sound.

## License

[MIT](LICENSE), copyright 2026 qumingjie764-gif.
