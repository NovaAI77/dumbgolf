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
| `--ball=0..5`, `--trick=FRAME` | picks a ball; uses its trick at that frame |
| `--cam=0..3`, `--at=X,Z`, `--aim=RADIANS` | flight camera; start position; aim offset from the flag |
| `--close`, `--front`, `--pose=0..1`, `--zoom` | close-up; from the front (with `--close`); wind-up amount; aim zoom |

With `--flow`, the game also prints where the ball stopped, which is the quick way to check balance.

## Files

| File | Holds |
|---|---|
| `scripts/main.gd` | game flow, input, swing meter, ball physics, tricks, cameras, motion blur, lighting |
| `scripts/course.gd` | hole 1, made in code: ground, surfaces, water, scenery, buttes. Answers height, slope and surface for the ball |
| `scripts/golfer.gd` | the robot: stance, two-handed grip (arm positions are calculated), lean, spin, club |
| `scripts/balls.gd` | the six balls: names, numbers, colours, tricks |
| `scripts/hud.gd` | everything on screen, drawn in code |
| `shaders/` | comic lighting (`toon_light.gdshaderinc`), ink outlines (`ink`), ground, sky, blur and so on |
| `addons/terrain_3d/` | Terrain3D 1.1.0 plugin (MIT) |
| `courses/hole1/hole1.tscn` | hole 1 as land that can be sculpted by hand; **not connected to the game yet** |
| `tools/` | one-off helpers: terrain converter, robot re-skinning, model shrinker |

Controls: A/D aim (Shift = fine), W/S club, 1-6 or B ball, Z or right-click zoom, C camera, Space or click to swing
(three presses) and for the trick in the air, W/A/S/D in the air for spin, R restart, F11 window, Esc quit.
Gamepad works too; see `_setup_input()`.

## Adding a ball model

1. Save it as `models/ball_<id>.glb`. The ids are `screamer`, `boinger`, `boomer`, `dizzy`, `gummy`, `floaty`.
2. That's all the code needs. Size doesn't matter. The face should point along +Z.
3. Without its own file, a ball uses a tinted `models/ball.glb`. That model is only a front half, so the code adds a back.

Meshy files can have a million triangles. Shrink them to about 30,000 with
`python tools/shrink_model.py in.glb out.glb 30000` (needs `pip install bpy`), or in Blender with the Decimate modifier.
Keep a note of the maker and licence of any model found online.

## Things that will bite

- **Renderer is Compatibility (OpenGL) on purpose.** The look was tuned for it; Forward+ came out paler.
- **Ink outlines read the screen**, so see-through things are drawn after them. That is why the grass is marked transparent.
- **Terrain3D 1.1.0 crashes** if `data_directory` is changed on a terrain that is already loaded.
- **`tools/make_hole_terrain.tscn` overwrites** `courses/hole1`, including any hand sculpting.
- **The robot uses `models/robot_golfer.scn`, not `robot.fbx`.** It was re-skinned so the legs stay put, the lower bowl
  leans and the dome spins. To redo it: `tools/rig/dump.gd`, then `fix_robot.py /tmp/robdata/`, then `build.gd`.
  Those scripts use `/tmp`, so change the paths on Windows. `fix.py` was for an older golfer that isn't in the game.
- `models/unused/` holds the first golfer. Godot ignores that folder.
- An export can print `Nonexistent function 'get_version'`. The exported game still worked.

## Not checked yet

- The Windows build has not been run by Claude, and nobody but the owner has seen the game moving in real time. Speed,
  blur strength and the feel of the ball camera need his feedback.
- The Terrain3D sculpting tools have not been tried by hand.

## Next jobs

1. Swap in the owner's ball models as they arrive.
2. Connect the Terrain3D land to the game: ball bounces, lies, comic look, scenery and water should all read from it.
   `course.gd`'s `height()`, `gradient()`, `normal()`, `surface()`, `grass_depth()` and `in_water()` are what the ball uses.
3. Better scenery models (rocks, dead trees, bushes, wrecks). The code-made ones are the weakest part of the look.
4. More holes with a gimmick: canyon jump, shipwreck shortcut, mesa green, junkyard. Then a 3-hole round with a scorecard.
5. Sound: there is none yet. The owner makes sounds in ElevenLabs (screams, club hits, wind).
6. A proper putter model; he putts with the iron.
