# FM27 Optimizer

[한국어](README.md) | **English**

A tool that makes Football Manager 27 sharper and smoother on a Mac. It does not change the game's files or your saves, and you can turn it off at any time to go back to the original game.

- **Sharp fullscreen**: the game looks blurry on Retina screens. This shows it at the resolution you chose in the game.
- **Smoother 3D matches**: less work to draw the crowd, the pitch, and the shadows.
- **Fewer brief stutters**: fewer hiccups caused by the game's error reporting and by loading faces and logos.
- **A simple app**: a switch for every feature, and one button that restores the defaults.

## What you need

- An Apple silicon Mac (M1 or later)
- Football Manager 27 bought on Steam

## Install

1. Click [**Download FM27 Optimizer**](https://github.com/ssh0012/fm27-mac-patch/releases/latest/download/FM27-Optimizer.zip). You do not need a GitHub account.
2. Double-click the downloaded file to unzip it, move the app to your **Applications** folder, and open it.
3. If macOS blocks it the first time, click **Done**. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. This is needed once for each download.
4. In the app, click **Install**.
5. Click the **Copy** button that appears next. In your Steam library, right-click Football Manager 27 and paste it into **Properties > General > Launch Options**.

From now on, start the game from Steam as usual.

## Using it

The default settings are fine for most people. If you want to change something, use the app.

| When | In the app |
|---|---|
| 3D matches are slow | Set **Display > Drawing resolution** to `Faster (50%)` |
| 3D matches look soft | Set **Display > Drawing resolution** to `Sharper (67%)` |
| The frame rate jumps around once the Mac is hot | Set **Stutter & Heat > Limit to 30 fps** to `When the Mac is hot` |
| The match looks wrong | Turn off the switches under **Display** and **Stadium** one at a time |
| You are not sure what you changed | **Restore defaults** on the first page |
| You want the original game | Turn off **Use FM27 Optimizer** on the first page and restart the game |

Change the app's language with EN / KR at the bottom left.

## Update and uninstall

**Update**: download the new version from the link above, replace the app, open it, and click **Update**. Your settings are kept.

**Uninstall**: **first clear** the game's Launch Options in Steam. Then use **Advanced > Uninstall FM27 Optimizer** in the app and move the app to the Trash. If any text is left in the launch options, the game will not start.

## Questions

**The game does not start.**
Clear the game's Launch Options in Steam and the original game will start. To use the tool again, copy the launch option from the app and paste it in once more. If the app shows no Copy button, quit Steam and reopen the app.

**What do I do when the game is updated?**
Keep using it as usual. Features that do not fit the new version are built to turn themselves off. If the picture looks wrong, turn the tool off in the app.

**It says the game's error reporting is off. What does that mean?**
The game sends error records to its developer. Doing so is one of the causes of brief stutters during matches, so it is off by default. You can turn it back on under **Stutter & Heat > The game's error reporting**.

**How do I report a problem?**
**Before you start the game again**, copy `render.log`, which you can find under **Advanced > Log of the last run** in the app. It is overwritten every time the game starts. Attach it to an [issue](https://github.com/ssh0012/fm27-mac-patch/issues) with your Mac model, macOS version, and game version.

## Details

This part is for developers. Click a title to open it.

<details>
<summary><b>Structure and requirements</b></summary>

Two dylibs are loaded into the game's process with `DYLD_INSERT_LIBRARIES`. The game's files, its signature, and Steam's settings files are not changed.

| Module | What it does |
|---|---|
| `fm27_fsfix.dylib` | Draws and outputs the whole picture at the chosen resolution in Retina fullscreen |
| `fm27_render.dylib` | Draws only the 3D match at a lower resolution and restores it with MetalFX Temporal; cuts the cost of floodlight shadows, the crowd, and the pitch |

- Apple silicon Mac (no Intel, no Rosetta)
- Football Manager 27 from Steam
- Xcode Command Line Tools, only for building
- Tested on: M4 MacBook Air, macOS 27.3.1, game 27.2.1.2536568

</details>

<details>
<summary><b>Building from source</b></summary>

```bash
xcode-select --install   # only if you do not have the Command Line Tools
git clone https://github.com/ssh0012/fm27-mac-patch.git
cd fm27-mac-patch
./fm27patch.sh install
```

This does the same as the **Install** button in the downloaded app. The app carries the finished dylibs, the launcher, and the default `render.cfg` in `Contents/Resources/patch`, and copies them to `~/Library/fm27_fsfix`. If the installed files differ from the ones in the app, it shows an **Update** button. The script's messages are in Korean.

When it is done, put the line it prints into Steam > Football Manager 27 > Properties > General > Launch Options. It has to be an absolute path; `~` does not work.

```
/Users/<user name>/Library/fm27_fsfix/FM27Fix.app %command%
```

After that, start the game from Steam as usual. The install location is always `~/Library/fm27_fsfix`, because the render module reads its settings from there. The settings app goes to `~/Applications/FM27 Optimizer.app`.

Installing again keeps the values in an existing `render.cfg` and only appends keys that are new in this version.

</details>

<details>
<summary><b>The settings app</b></summary>

`~/Applications/FM27 Optimizer.app` (shown as "FM27 최적화" in Finder when the system language is Korean) switches the whole tool, its two modules, and the entries of `render.cfg`. It only edits `render.cfg` and the switch files, never the files of the game or Steam.

| Page | Contents | Takes effect |
|---|---|---|
| FM27 Optimizer | Install and update, everything on or off, fullscreen resolution fix, 3D match optimization, restore defaults, status (whether the game is running, last match, game version, Steam launch option) | When the game restarts |
| Display | `upscale`, `scale`, `motion` | Right away |
| Stadium | `crowd`, `pitch`, `shadowcache`, `softshadow` | Right away |
| Stutter & Heat | `reports`, `imagecache`, `hotcap` | Right away (restart only when `reports` leaves `0`) |
| Advanced | `hsm`, location of the settings and log files, uninstall | `hsm` needs a restart |

"Restore defaults" sets the values in `render.cfg` back to the shipped ones and turns every switch back on.

Changing a value rewrites only that value in `render.cfg`, so comments and lines you added stay. Edits made in a text editor show up in the app within a second.

The language is chosen with EN/KR at the bottom left. At first it is Korean if the first entry in the system's language list is Korean, and English otherwise. The app's own text changes at once; the menus macOS provides (Edit, Window, and so on) change the next time the app is opened.

</details>

<details>
<summary><b>Turning it on and off from the command line</b></summary>

| Command | Effect |
|---|---|
| `./fm27patch.sh on` | Everything on |
| `./fm27patch.sh off` | Everything off. Nothing is injected and the original game starts |
| `./fm27patch.sh off 3d` | Only the 3D match optimization off |
| `./fm27patch.sh off fullscreen` | Only the fullscreen fix off. 3D upscaling rests too if the game's Pixel Density is set to Performance |
| `./fm27patch.sh status` | Current state, game and macOS versions, log of the last run |
| `./fm27patch.sh uninstall` | Removes it. **Clear the Steam launch option first** |

In Finder, double-click `on.command` or `off.command`. Switching takes effect at the next start. Internally it depends on whether the files `OFF`, `OFF.fullscreen`, and `render/OFF` exist; the launcher checks them when it starts.

If the tool is removed while `FM27Fix.app` is still in the launch options, Steam cannot start the game. `install` moves the files it replaces to `backup_patch_<date>/`, and `uninstall` deletes only files this tool created.

</details>

<details>
<summary><b>Settings file and environment variables</b></summary>

When `~/Library/fm27_fsfix/render/render.cfg` is saved, it is read again within 0.25 seconds, even during a match. A restart is needed only for `hsm` and for changing `reports` from `0` to another value. The comments inside the file are in Korean.

| Key | Default | Description |
|---|---|---|
| `upscale` | `1` | Low-resolution rendering of 3D matches, restored with MetalFX |
| `scale` | `0.6` | Render scale, `0.5` to `1.0`. Higher is sharper and slower |
| `motion` | `1` | Computes motion vectors itself. `0` uses the ones from the game |
| `shadowcache` | `1` | Reuses the shadows of stadium parts that do not move |
| `softshadow` | `1` | Matches the floodlight shadow filter to the game's shadow option |
| `crowd` | `1` | Computes the spectators' poses once and reuses them. `0` lets the game compute them every frame |
| `pitch` | `1` | Drops the calculations the current match does not use from the pitch shader. `0` uses the game's shader |
| `reports` | `0` | The game's error reporting (Backtrace). `0` is off, `1` is on but merges attribute updates to one per key per second, `2` is the game's own behavior |
| `imagecache` | `128` | How much of the face and logo textures that left the screen to keep, in MB. `0` is off |
| `hotcap` | `0` | `1` limits 3D matches to 30 fps from the moment thermal pressure reaches heavy until the Mac has cooled down, `2` always limits them |
| `hsm` | `0` | Experimental skipping of shadow filtering. No gain on an M4 |
| `mipbias` | `0` | Texture mip bias (not in the default file) |
| `autoexposure` | `0` | MetalFX auto exposure (not in the default file) |

There are environment variables as well. Steam for macOS does not support the `VARIABLE=value %command%` form in launch options, so keep Steam running and call the launcher from Terminal.

| Variable | Effect |
|---|---|
| `FM27_PATCH_OFF=1` | Everything off for this run |
| `FM27_RENDER_OFF=1` | 3D optimization off for this run |
| `FM27_KEEP_RETINA_CAP=1` | Leaves the game's Retina render cap in place |
| `FM27_RENDER_SCALE=<scale>` | Sets the pixels per point of the fullscreen drawable directly |

```bash
FM27_RENDER_OFF=1 ~/Library/fm27_fsfix/FM27Fix.app/Contents/MacOS/FM27Fix ~/Library/Application\ Support/Steam/steamapps/common/Football\ Manager\ 27/fm.app
```

</details>

<details>
<summary><b>How it works</b></summary>

### Launch

```
Steam ─ FM27Fix.app (bash) ─ exec ─ fm.app
                                     ├─ fm27_fsfix.dylib
                                     └─ fm27_render.dylib
```

- On macOS, Steam's launch options can only run an `.app`. A shell script gives `OS Error 0`, and the `VARIABLE=value` form gives `OS Error 260`. That is why the script is wrapped in an `.app`.
- The launcher `exec`s the game, so Steam keeps tracking the same process.
- The game's executable has the `allow-dyld-environment-variables` and `disable-library-validation` entitlements, so injection works without re-signing.

### Fullscreen fix (`src/fsfix`)

The game's fullscreen mode has two problems.

1. **The output is not at the chosen resolution.** The game draws at the chosen resolution, but Unity sets the drawable to `window size x backingScaleFactor`, so the picture is enlarged once more at the end (2560x1600 → 2940x1846). The module hooks `-[CAMetalLayer setDrawableSize:]`, keeps the window's aspect ratio, and matches the width to the chosen resolution.
2. **With Pixel Density on Performance the whole frame is drawn at half resolution.** This comes from `ApplyRetinaRenderScaleCap`, added in 27.1, and it includes the UI. The module hooks `-[NSWindow backingScaleFactor]` and returns `1.0` only when the return address is inside `GameAssembly.dylib`. UnityPlayer still gets the real value.

Pixel Density is an item in the game under Preferences > Detailed > Display, with the choices Performance and Quality. The game shows it only on Retina screens, so it disappears while the fix is on, and the game draws as with Quality even if Performance is stored.

When the resolution is changed in fullscreen, Unity only stores it in PlayerPrefs. Changing just the drawable would put it out of step with Unity's internal size, and input would stop working. So the module checks the value every 0.5 seconds and, when it changes, shrinks the view by 1 pt and restores it to go through Unity's own resize path.

### 3D upscaling (`src/render/fm27_render.m`, `managed.inc`)

Classes, fields, and methods are looked up **by name** through the IL2CPP exports, and methods of Metal objects are swizzled. If a required name is missing, upscaling stays off.

1. When `MainCamera` becomes active, the module lowers URP's `renderScale` and turns on the TAA path. The UI takes a separate path and keeps its full resolution.
2. It replaces the `TemporalAA.s_JitterFunc` delegate and cycles through 32 Halton(2,3) jitter offsets.
3. To pair the main thread's jitter with the render thread's frame, the frame number travels in `_TaaFrameInfluence` as `1 - tag / 2^20`. To the shader this still means "use only the current frame".
4. `MTLFXTemporalScaler` runs after the TAA pass. If no later pass runs at render resolution, the image is restored before bloom.
5. When the camera changes a lot (direction, position, field of view), the history is dropped.

Upscaling rests when the fullscreen fix is off and the game's Pixel Density is set to Performance. The game then uses `ScalableBufferManager` to draw everything at 50%, and URP turns TAA off for cameras with dynamic resolution. The other optimizations keep working. With Quality, upscaling works without the fix too.

### Motion vectors (`motion.inc`)

The game's build lacks URP's camera motion shader, so the pitch, the crowd, and the players have no motion. Restoring the image that way would cause ghosting.

- The MSL of the players' vertex shader is turned into a function at run time and evaluated twice, with the bone textures of the current and the previous frame. The difference is the players' motion.
- This happens in place of the depth-normals prepass. Only the decal pass reads that prepass, and the match view had no decals to draw. If any other pass reads the result, the original prepass comes back.
- For the remaining pixels a compute pass uses depth and the camera matrices. The ball is tracked separately through the position of `BallPrefab(Clone)`.

### Floodlight shadows (`shadow.inc`, `managed.inc`)

- **`shadowcache`**: the game redraws even the parts of the stadium that never move into the shadow atlas every frame. Instances whose matrices stay the same for a while are treated as static and kept in a separate depth texture. Each frame starts from that copy and draws only what moves. In measurements this skipped 82–88% of the shadow triangles. The cache is cleared when the lighting or the tile layout changes.
- **`softshadow`**: the game's shadow option only affects sun shadows, and floodlights always use the most expensive filter. The module adjusts `m_SoftShadowQuality` to match the option. It never raises it above the original value.

### Crowd (`crowd.inc`)

Each spectator plays one frame of a fixed animation table (23 bones, 10,089 frames in total). Distant spectators use only two meshes (339 and 340 triangles). Yet every frame, for every vertex of every spectator, the game reads the bone matrices, computes the pose again, and passes about 20 floats per vertex to the pixel shader.

- For each mesh, a compute pass works out the pose for every frame of the table at once (10 bytes per vertex, about 35 MB per mesh). After that the vertex shader only reads the pose and multiplies it by the seat matrix.
- Normals, colors, and UVs are passed as 16-bit values, and the pixel shader recovers the world position from depth. Lighting uses the game's own pixel shader unchanged.
- The number of triangles, the animations, the number of spectators, and the LOD choice stay the same.
- The shader is replaced only when the vertex shader's SHA-1, the vertex format, and the pixel shader's inputs all match what was checked. Otherwise the game draws as usual.
- Close LODs with more than 512 vertices are drawn by the game. In a broadcast view that was 56 of 2,883 spectators.
- The poses are computed 30 frames after a mesh is first seen. If it is not drawn for 5 seconds they are dropped and computed again next time. Until they are ready, the game draws.

### Pitch (`pitch.inc`)

The pitch is a single quad drawn with a pixel shader of about 3,300 lines. Rain, snow, detail layers, probe volumes, and three kinds of shadow filter are all in that one shader. In a broadcast view it covers about 75% of all pixels. From the game's own source, the module builds a short shader that fits the current match.

- **Material values become constants**: the values of `UnityPerMaterial` are written into the shader, so the compiler removes whole layers whose strength is 0 (rain, snow, and so on).
- **Lights are looped over directly**: the game looks up lights in Forward+ clusters for every pixel, but floodlights reach the entire pitch. The CPU splits the lights into two groups (diffuse only; with highlights and shadows) and passes only their indices. Positions, colors, and shadow matrices are read from the game's buffers.
- **Reflection probes**: a pixel outside a probe's box skips it before reading the texture.
- **Pitch lines**: the distance to the nearest line is estimated first, and pixels no line can reach skip the line calculation. That calculation uses differences between neighboring pixels, so each 2×2 block decides together.

The material values and the light setup are compared right before every draw. If anything differs, for example because it starts to rain, the game's shader takes over, and once the values have been stable for 20 frames a new shader is built in the background (always within a second in tests). The game uses different versions of the pitch shader for evening matches, sunny day matches, and so on. The four versions differ slightly in the shadow part; the rest is the same calculation with different register names, so the names at the places to replace are read from the surrounding code. If the SHA-1 is not one of the four known versions, or the code to replace is not found exactly, the game draws as usual.

### Error reporting (`report.inc`)

The match engine updates the Backtrace attribute `commentary.bad_id_count` every time a commentary event has the ID `-1`. Each call goes through managed code and copies the entire attribute list (130–180 entries). When events pile up, as they do when highlights change, it is called up to more than a hundred times in one frame, and that frame takes more than twice as long.

- The module replaces the three function pointers (attribute, report, breadcrumb) that `game_plugin` uses to call managed code. It finds the pointers by decoding three instructions of the exported setters, and leaves them alone if they look different.
- **`reports=0` (default)**: these calls are dropped at once, and when `BacktraceClient` is created it is turned off the way the SDK provides, in this order: native crash capture and hang detection (`Disable`), the breadcrumb file, resending stored reports (`BacktraceDatabase`), the client. If hang detection is not turned off first, it reports the missing frame signals as a hang.
- **`reports=1`**: reporting stays on. The first value of each key is sent right away, and after that only the latest value once per second. All pending values are handed over right before a report is sent. In a native crash, attribute values can be up to 1 second old.
- With `reports=0`, SI does not receive crashes and errors from this device, nor the attributes sent with them (including `build.integrity.state`). The integrity check itself is not touched. The client is created while the game initializes (about 40 seconds after launch in tests), so errors before that and the SDK's session start event can still be sent. macOS's own crash records (`~/Library/Logs/DiagnosticReports`) are separate.

### Faces and logos (`images.inc`)

`LocalTextureResourceProvider` reads and decodes a file on the main thread every time an image is needed, and discards it as soon as it leaves the screen. Switching between the dashboard and the 3D view therefore reads the same faces again and again. The module replaces the vtable entries of `Provide` and `Release`, keeps up to `imagecache` MB of discarded textures, and returns them when the same file is requested. The least recently used go first, and a file is read again if its size or modification time has changed. Without custom graphics this has no effect.

### Heat (`hot.inc`)

The module reads macOS's `com.apple.system.thermalpressurelevel` and sets `OnDemandRendering.m_RenderFrameInterval` to 2 when it reaches heavy (2). Input and game logic keep running at 60 Hz, and only every other frame is rendered. The limit is lifted when the level is back at 0 (nominal). It gives up peak fps, so it is off by default.

### Safety (`guard.inc`)

MetalFX Temporal uses the Neural Engine (ANE). During development, creating two scalers at the same time once hung the ANE firmware, which led to a GPU timeout and ended the game. The system log showed `getL2SpillBufferAddr failed`. It happens only occasionally even under the same conditions.

- There is only ever one scaler. It is replaced only after all frames using the old one have finished.
- If restoring a frame takes longer than 1 second, the CPU signals the pending `MTLSharedEvent` to free the GPU, and upscaling rests for 10 seconds before starting again with a new scaler. After three such stalls in a row within 10 minutes, or after a GPU error, it stays off until the next start. In a test with a simulated fault, the game paused for about 1 second and went on at its original resolution.
- If the game ends abnormally twice in a row, the next start runs without the render module (`render/unclean_exits`).

</details>

<details>
<summary><b>Measurements</b></summary>

M4 MacBook Air, macOS 27.3.1, 2560x1600 fullscreen, graphics options with low shadows and low crowd. Settings were alternated while measuring the interval between frames shown on screen, with the Mac already warm.

- With `scale=0.6`, a paused view differs from the original by 1.77/255 per pixel on average. The grass texture becomes slightly softer.
- MetalFX itself costs 3.3–3.8 ms per frame.

### Crowd

Only `crowd` was alternated, at a scale of 0.6 (low shadows, low crowd).

| Scene | Visible spectators | Frame | Vertex stage of the main pass |
|---|---|---|---|
| Paused broadcast view (8 runs each, mean) | About 3,000 (counted in a similar view) | 16.4 → 15.3 ms | 2.97 → 2.16 ms |
| Stadium behind the half-time screen (5 pairs) | Up to 25,000 | 35.3 → 31.8 ms | 13.1 → 9.3 ms |
| Sequence before kick-off (7 pairs) | About 3,000 or more | 29.6 → 28.5 ms | 7.7 → 6.2 ms |

- The camera keeps changing in the half-time and pre-match scenes, so only sections where the "off" readings before and after agreed within 8% were used. The vertex stage takes 0–42% less time, depending on the visible crowd.
- The vertex stage also includes the stadium and the players.
- Comparing the stands in a paused broadcast view gives a mean difference of 0.61–0.75/255 per pixel. Comparing the same setting with itself also gives 0.34–0.56/255.

### Pitch

Only `pitch` was alternated in paused broadcast views at a scale of 0.6 (median of 9 runs each in the evening and 7 each by day, all other features on).

| Scene | Frame | Fragment stage of the main pass |
|---|---|---|
| Evening match, broadcast view 1 | 19.4 → 16.6 ms (60 fps cap) | 8.1 → 6.4 ms |
| Evening match, broadcast view 2 | 21.4 → 19.0 ms | 9.2 → 6.6 ms |
| Sunny day match, broadcast view | 20.9 → 19.4 ms | 5.1 → 3.7 ms |
| Rainy day match, broadcast view | 16.5 → 16.5 ms (both at the 60 fps cap) | 2.6 → 2.0 ms |
| Rainy day match, high view with a large crowd | 25.9 → 24.7 ms | 4.3 → 3.6 ms |

- The fragment stage also includes the stands and the players. Redrawing only the captured pitch takes 57.7% of the original time.
- In 188 tests that redrew three captured scenes (two evening, one day with sun shadows) and compared them with the original, every pixel was identical (maximum difference 0). The tests covered all four shader versions with varying rain, snow, detail layers, sunlight, shadow filter types, pitch sizes, line widths, and zoom levels.
- In the day matches tested, the floodlights cast no shadows on the pitch, so less time was saved than in the evening.
- On the real screen, the difference between on and off (mean of 0.19–0.34/255 in the pitch area) cannot be told apart from the difference between two runs of the same setting (0.17–0.35/255). This was measured in the evening, on a sunny day, on a rainy day, and on a soaked pitch.
- In a test that slowly raised the wetness (`_WetnessAmount`) during a match, the game's shader drew while the value was changing, and the new shader took over 0.9 seconds after it stopped.

### Brief stutters

Test match Arsenal v Dortmund, stack sampling every 2.25 ms.

| Cause | Off | On | Method |
|---|---|---|---|
| Frames with 40 or more error-report attribute calls | Median 47.2 ms, p95 67.2 ms (59 frames) | Median 18.0 ms, p95 31.6 ms (116 frames) | `reports=2` and `1` alternated every 2 seconds in the same match. With `0`, no attribute calls reached the game during the first half |
| Loading images when the view changes | Up to 133 ms per frame | 0–23 ms | On and off in different sections of the same match |

When the view changes, UI Toolkit's layout and data binding still cost 40–100 ms. That part could not be reduced.

### Effect of heat

On the fanless M4 Air, the falling GPU clock is the biggest factor in sustained fps. The work per frame stays nearly constant at about 22M cycles, but over about 4 minutes the clock went from 1470 MHz to 560 MHz and GPU power from 12 W to 2.7 W, so GPU time per frame rose from 16 ms to 40 ms. The game's CPU power was 0.6 W (measured on the full-time screen). There are also spells of 1–2 seconds where the clock falls to 338 MHz, and frames then exceed 100 ms. Other apps share the same power budget. One desktop app that was open and busy used 7–14% of GPU time during a match, so close other apps when measuring.

Once the Mac is hot, `hotcap` lets you choose between peak fps and an even frame rate. These are results from alternating it at every highlight of the same match.

| Thermal pressure 1–2 | Mean | p95 | Over 70 ms | GPU power | Thermal pressure change |
|---|---|---|---|---|---|
| No limit (24.0 s) | 37 fps | 44 ms | 4 times | 4.0 W | 1 → 2 |
| 30 fps limit (24.5 s) | 30 fps | 35 ms | 0 times | 2.0 W | 2 → 1 |

When the whole second half was played with `hotcap=1`, all six scenes ran at 1.9–2.5 W, and thermal pressure did not return to 2 after the first scene.

</details>

<details>
<summary><b>Logs and troubleshooting</b></summary>

The logs are in `~/Library/fm27_fsfix/` and are overwritten every time the game starts. If something goes wrong, copy them **before starting the game again**.

| File | Contents |
|---|---|
| `steam_wrapper.log` | Arguments passed by Steam, injected modules |
| `fm27_fsfix.log` | Changes of the drawable size |
| `render/render.log` | What the render module did |

| In `render.log` | Meaning |
|---|---|
| `managed side ready` | All required game classes were found |
| `managed side INCOMPLETE`, `field ... missing` | A game update changed the structure. Upscaling is off |
| `match camera found ... scale 0.60` | 3D upscaling is working |
| `crowd pipeline ... ready`, `mesh of ... posed` | The crowd optimization is working |
| `crowd's shaders are not the ones` | Normal if `mesh of ... posed` is there too (one variant is left out on purpose). Otherwise a game update changed the crowd shader, and the game draws the crowd as usual |
| `pitch shader for this match ready` | The pitch optimization is working |
| `pitch shader ... failed`, `layout was not understood`, `unknown pitch shader` | The pitch shader could not be built or is an unknown version. The game draws the pitch as usual |
| `UPS: resting` | The fullscreen fix is off and the game's Pixel Density is set to Performance, so the game already draws at half resolution. Only upscaling rests |
| `giving up` | Restoring kept failing, so the original path is used again |
| `did not answer for ...` | A restored frame was more than 1 second late. With `rests for a moment` it starts again by itself after 10 seconds; with `off until the next start` it stays off until the game restarts |
| `ended abnormally twice` | This run started without the render module |
| `something else draws in the game's window` | A performance HUD or an overlay draws in the same window. It is left alone |

If the picture is broken, set `upscale`, `motion`, `shadowcache`, `softshadow`, `crowd`, and `pitch` to `0` one at a time to narrow down the cause. In an issue, include the logs above, the game and macOS versions, and your Mac model.

</details>

<details>
<summary><b>Limits</b></summary>

- Views with a large crowd do not reach 60 fps. Even the lowest LOD has 340 triangles per spectator. With the crowd option on low, a scene showing about 17,000 people has about 5.8 million. This is vertex cost, so lowering `scale` does not help. `crowd` keeps the number of people and triangles and only lowers the cost per person.
- `crowd` uses about 70 MB more GPU memory during a match. The more spectators use close LODs, the smaller the gain.
- `pitch` rests by itself if the game changes its pitch shader. `pitch.inc` then has to be adapted to the new shader before it works again.
- Online matches were not tested.
- After a game update, check `./fm27patch.sh status` and `render.log` first.

</details>

<details>
<summary><b>Development</b></summary>

```
fm27patch.sh              build, install, on/off, uninstall, package
on.command, off.command   on/off from Finder
config/render.cfg         default settings
README.md                 Korean guide
src/app/                  settings app (SwiftUI)
  App.swift               window, sidebar, icons
  Pages.swift             contents of each page
  Patch.swift             reads and writes render.cfg, switch files, logs
  Install.swift           install, update and uninstall inside the app
  Language.swift          language choice; texts are written in place as t("한국어", "English")
  en.lproj, ko.lproj      app name
  icon.swift              script that draws AppIcon.icns (not used by the build)
src/launcher/             launcher for Steam (FM27Fix.app)
src/fsfix/                fullscreen fix
src/render/
  fm27_render.m           entry point, Metal hooks, scaler
  managed.inc             IL2CPP access, camera, jitter, URP settings
  motion.inc              motion vectors
  shadow.inc              static shadow cache
  crowd.inc               reuse of crowd poses
  pitch.inc               per-match pitch shader
  guard.inc               watches the scaler
  report.inc              turns error reporting off or merges it
  images.inc              keeps faces and logos
  hot.inc                 30 fps limit when hot
  msl_patch.inc           MSL changes for hsm
  il2.h                   IL2CPP export bindings
```

`./fm27patch.sh build` only writes to `build/` and installs nothing. `./fm27patch.sh package` makes `build/FM27-Optimizer.zip`, the file for a release. The download link in the README uses that name, so keep it. All `.inc` files are included by `fm27_render.m`, which is a single translation unit.

Keep `README.md` and `README.en.md` in step. GitHub shows text between two `~` in one paragraph as struck through, so write ranges as `\~` in Korean and with an en dash in English.

The settings app uses the same public SwiftUI parts as System Settings (`NavigationSplitView`, a sidebar `List`, `Form` in the grouped style). Since the macOS 27 SDK, `@State` needs a macro plugin that only the full Xcode has, so the app sticks to `ObservableObject` and `@StateObject` to build with just the Command Line Tools. Run it with `FM27_FIX_DIR=<folder>` to read and write that folder instead of the installed settings. To add an entry, change `Patch.defaults`, `Pages.swift`, and `config/render.cfg` together.

With `FM27_LAB_DIR=<folder>`, the render module reads its settings and writes its log in that folder, and saves the MSL the game compiles to `msl/`. It also turns off the protection that skips the module after two abnormal exits. `lab_main()` is the entry point for profiling and captures; the loader that calls it is not in this repository. Do not commit the saved shaders.

Tried and dropped:

- **Mesh shaders for the crowd**: when redrawing a captured scene, the original took about 11 ms and mesh shaders 13–64 ms depending on their size, always slower
- **Drawing only the visible crowd triangles** (compute): scenes with a large crowd drop from 13.1 to 7.9 ms, but ordinary views gain nothing. Precomputing the poses is faster without an extra pass (13.9 → 7.4 ms), which made this unnecessary
- **Half precision for the pitch lighting**: 67.5% versus 67%, no gain, and the picture changes slightly
- **One trilinear read instead of two mip reads for the pitch textures**: saves only 1 percentage point, and the picture changes slightly
- **HSM** (skipping the shadow filter for pixels whose result is obvious): 24.0 ms versus 24.1 ms, no difference, so it is off by default
- **Asynchronous restoring, one frame late**: the same 44.5 fps, so it was removed
- **Turning off DecalRendererFeature**: breaks the pitch
- **Limiting 3D to 30 fps behind the statistics screen**: the half-time screen covers almost all of the 3D view, but rendering goes on. Alternating it on a hot Mac gave a GPU power of 4.8 W → 3.8 W → 3.9 W → 3.8 W (limit off → on → off → on), almost no difference
- **Faster duplicate search in graphics lists** (replacing `InternalStringComparer.IndexOf`): at every launch the game calls `List<string>.Contains` for each record of `config.xml` (`SI.Core.EnumerateLocalAssetsOp`). Two lists that assign one picture to more than 50,000 teams caused about 3.1 billion string comparisons. A hash table saves 19 seconds of CPU time, but checking about 1.4 million image files remains, so the job finishes 92–100 seconds after launch instead of 102–110 (one run each). It has nothing to do with matches and gains little, so it was left out. If you quit before the job is done, the game does not close until it finishes

</details>
