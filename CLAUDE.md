# Dumb Golf: hand-off note

Claude Code reads this file automatically when the folder is opened. Keep it up to date as the game changes.

## What it is

A golf game in **Godot 4.6.1**: Tiger Woods-style play from behind the golfer, in a Borderlands-style comic wasteland
with green fairways, rough and greens. Cartoonish, but not too cartoonish. The golfer is a robot who leans over the
ball while aiming, then spins his whole top half to hit it. The ball screams.

- Targets: **Windows and Linux desktop**. The web version is paused; don't spend time on it unless asked.
- One playable hole so far (par 4, 317 yards).

## How the owner likes to work

- He tests the builds himself and reports back. Send playable builds early; don't hold them back for long testing.
- Aim for top-level graphics from the start. Be honest when something looks weak.
- Make mockups only when he asks.
- When he asks for an image or model prompt, give only the complete, ready-to-paste prompt.
- He makes the models in Meshy or finds them online.

## Run and build

Open `project.godot` in Godot 4.6.1, let it import, press F5. If the terrain tools are missing, restart Godot once.

From a terminal, where `godot` is the 4.6.1 executable (on Windows use the `_console.exe` one to see output):

    godot --headless --import                                  # once after cloning
    godot                                                      # play
    godot --headless --fixed-fps 60 --quit-after 3000 -- --auto   # game plays itself; look for SCRIPT ERROR
    godot --headless --export-release Windows                  # to build/windows (create the folder first)
    godot --headless --export-release Linux                    # to build/linux (create the folder first)

Exporting needs the 4.6.1 export templates (Editor > Manage Export Templates). Ship the whole build folder: the
Terrain3D library file sits beside the game. `build/` is not in git.

Test switches, after `--` (all read in `scripts/main.gd`):

| Switch | Does |
|---|---|
| `--shot=PATH.png` | saves one picture at address, then quits; add `--fixed-fps 60` before the `--` |
| `--shot=PATH --flow=240,430` | plays a full-power drive and saves `PATH_240.png` and so on at those frames; wind is off |
| `--ball=0..7`, `--trick=FRAME` | picks a ball; uses its trick at that frame |
| `--club=0..7` | picks a club, driver to putter |
| `--cam=0..3`, `--at=X,Z`, `--aim=RADIANS` | flight camera; start position; aim offset from the flag |
| `--paint=5..10` | test: plays the fairway as another ground; 99 lays them all out in strips |
| `--close`, `--front`, `--pose=0..1`, `--zoom` | close-up; from the front (with `--close`); wind-up amount; aim zoom |

With `--flow`, the game also prints where the ball stopped, which is the quick way to check balance.

## Files

| File | Holds |
|---|---|
| `scripts/main.gd` | game flow, input, swing meter, ball physics, tricks, cameras, motion blur, lighting |
| `scripts/course.gd` | reads the sculpted land, then adds the comic look, water, scenery and buttes. Answers height, slope and surface for the ball |
| `scripts/golfer.gd` | the robot: stance, two-handed grip (arm positions are calculated), lean, spin, club |
| `scripts/balls.gd` | the eight balls: names, numbers, colours, tricks |
| `scripts/hud.gd` | everything on screen, drawn in code |
| `shaders/` | comic lighting (`toon_light.gdshaderinc`), ink outlines (`ink`), ground, sky, blur and so on |
| `addons/terrain_3d/` | Terrain3D 1.1.0 plugin (MIT) |
| `courses/hole1/hole1.tscn` | hole 1's land: sculpt and paint it in the editor, save, press F5. The `Tee` and `Flag` markers can be moved |
| `tools/` | one-off helpers: robot re-skinning, model shrinker |

Controls: A/D aim (Shift = fine), W/S club, 1-8 or B ball, Z or right-click zoom, C camera, Space or click to swing
(three presses) and for the trick in the air, W/A/S/D in the air for spin, R restart, F11 window, Esc quit.
Gamepad works too; see `_setup_input()`.

## Adding a ball model

1. Save it as `models/ball_<id>.glb`. The ids are `screamer`, `boinger`, `boomer`, `dizzy`, `gummy`, `floaty`,
   `classic` (the "Tit-" ball) and `earth`. The last two have their real models; the other six still use the tinted one.
2. That's all the code needs. Size doesn't matter. The face should point along +Z.
3. Without its own file, a ball uses a tinted `models/ball.glb`. That model is only a front half, so the code adds a back.

Meshy files can have a million triangles. Shrink them to about 30,000 with
`python tools/shrink_model.py in.glb out.glb 30000` (needs `pip install bpy`), or in Blender with the Decimate modifier.
Keep a note of the maker and licence of any model found online.

## Painted ground

The Terrain3D texture painted at each spot decides how the ball behaves. The number is its place in the palette
(`Paint` in `course.gd`), so **don't reorder the textures**.

| No. | Paint | Ball |
|---|---|---|
| 0-3 | Rough, Fairway, Green, Sand | as in real golf |
| 4, 5 | Wasteland, Rock | hard ground; rock is bouncier |
| 6 | Water | one stroke penalty. The bed is dug and filled automatically, so paint it on flat ground |
| 7 | Ice | slides a long way |
| 8 | Mud | stops dead, and the next shot is weak |
| 9 | Bouncy | throws the ball back up, up to five times a shot |
| 10 | Boost | speeds up a rolling ball |

Bounce and roll numbers are the `REST`, `TANG`, `FRIC` and `GRIP` lists in `main.gd`, in the order of `Surf`.
Only land inside x -160..160, z -340..60 is played. The game does not show hand-placed Terrain3D meshes yet.

## Things that will bite

- **Renderer is Compatibility (OpenGL) on purpose.** The look was tuned for it; Forward+ came out paler.
- **Ink outlines read the screen**, so see-through things are drawn after them. That is why the grass is marked transparent.
- **Terrain3D 1.1.0 crashes** if `data_directory` is changed on a terrain that is already loaded.
- **The `terrain3d*.res` files in `courses/hole1` hold hole 1's land.** The owner may sculpt them by hand:
  check for his changes first, and only edit them when he asks.
- **The robot uses `models/robot_golfer.scn`, not `robot.fbx`.** It was re-skinned so the legs stay put, the lower bowl
  leans and the dome spins. To redo it: `tools/rig/dump.gd`, then `fix_robot.py /tmp/robdata/`, then `build.gd`.
  Those scripts use `/tmp`, so change the paths on Windows. `fix.py` was for an older golfer that isn't in the game.
- `models/unused/` holds the first golfer. Godot ignores that folder.
- An export can print `Nonexistent function 'get_version'`. The exported game still worked.

## Not checked yet

- The Windows build has not been run by Claude, and nobody but the owner has seen the game moving in real time. Speed,
  blur strength and the feel of the ball camera need his feedback.

## Next jobs

1. Swap in the owner's ball models as they arrive.
2. Show models placed by hand in `hole1.tscn` in the game, with collisions.
3. Better scenery models (rocks, dead trees, bushes, wrecks). The code-made ones are the weakest part of the look.
4. More holes with a gimmick: canyon jump, shipwreck shortcut, mesa green, junkyard. Then a 3-hole round with a scorecard.
5. Sound: there is none yet. The owner makes sounds in ElevenLabs (screams, club hits, wind).
6. A proper putter model; he putts with the iron.
