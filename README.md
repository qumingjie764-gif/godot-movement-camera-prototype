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
- **Headless test** that checks the behaviour above automatically.

## Controls

| Input | Action |
| --- | --- |
| `W` `A` `S` `D` / arrow keys | Move (relative to the camera) |
| `Shift` | Sprint |
| `Space` | Jump |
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

The test runs about 30 seconds of simulated gameplay in real time and prints `PASS` or `FAIL` per check. The exit code is `0` when everything passes. It checks that:

- all input actions exist
- the main scene loads
- walk and sprint reach their configured speeds
- the heavy and light profiles differ in top speed, turn speed and jump height
- the player can climb the stairs and the ramp, and a tall box blocks the player
- mouse look and pitch limits work
- scroll-wheel zoom works and is clamped
- a wall behind the player pulls the camera in
- falling out of the world respawns the player

## Project layout

```
project.godot            Project settings and input map
scenes/
  main.tscn              Entry scene: environment, light, level, player, camera, HUD
  level.tscn             Test level built from primitive boxes
  player.tscn            CharacterBody3D with a capsule and a facing marker
  camera_rig.tscn        Node3D -> SpringArm3D -> Camera3D
  hud.tscn               Help text and status label
scripts/
  player.gd              Movement, jumping, step-up, profile switching
  movement_profile.gd    Resource with the tunable movement parameters
  camera_rig.gd          Mouse look, zoom, follow, collision setup
  hud.gd                 Status label updates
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
- To add a third feel, create another `MovementProfile` resource and extend `Player._unhandled_input` to cycle through it.

## Known limitations

- Step-up is a simple approach: the body lifts over a low ledge and the floor snap settles it, so you may see a small bob on stairs.
- There are no animations, sound or gamepad bindings. The player is a capsule with a red box that shows which way it faces.
- Only keyboard and mouse input is defined.

## License

[MIT](LICENSE), copyright 2026 qumingjie764-gif.
