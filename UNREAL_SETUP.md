# Beneath the Silence — Unreal Engine 5.9 Setup Guide

Branch: **`main-unrealengine`** (Godot 4.7.2 version remains untouched on `main`).

## 1. Clone into `C:\GameDev\BeneathGameUnreal`
Open Command Prompt (`cmd.exe`) on Windows and run:

```bat
git clone -b main-unrealengine https://github.com/ShootyQ/beneathsilence.git C:\GameDev\BeneathGameUnreal
```

For future updates:
```bat
git -C C:\GameDev\BeneathGameUnreal pull origin main-unrealengine
```

## 2. First-Time C++ Build & Open (UE 5.9)
> **16 GB RAM Tip:** Before compiling or running UE 5.9 for the first time, close heavy Chrome/Edge tabs so Unreal Build Tool and shader compilation have plenty of free RAM.

1. Make sure **Visual Studio 2022 (17.14+) or Visual Studio 2026** is installed with the **Game development with C++** workload and Windows 11 SDK.
2. Double-click `C:\GameDev\BeneathGameUnreal\BeneathTheSilence.uproject`.
3. When prompted *"Missing BeneathTheSilence Modules — Would you like to rebuild them now?"*, click **Yes**.
   - *(Alternatively, right-click `BeneathTheSilence.uproject` -> **Generate Visual Studio project files**, open the `.sln` / `.slnx`, and build **Development Editor | Win64**.)*

## 3. One-Command Phase 1 Ocean & Ship Setup
Once Unreal Editor 5.9 finishes opening, run the automated builder either way:

- **Easiest (Menu):** Click **Tools -> Execute Python Script...** and pick `C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase1_ocean.py`.
- **Or Output Log:** Open **Window -> Output Log**, leave the bottom-left dropdown on **`Cmd`**, and paste:
  ```bat
  py "C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase1_ocean.py"
  ```

This automatically imports R/V Savvy (`the_savvy_research.glb`) with Nanite, imports the diesel loop audio, creates `/Game/Maps/L_OceanShowcase` with **UE 5.9 `WaterBodyOcean` + Lumen + Volumetric Clouds + SkyAtmosphere + Volumetric Sea Haze**, and places R/V Savvy floating on live waves.

4. Press **Alt + P** (Play) to pilot R/V Savvy!

## 4. Phase 1 Controls
| Input | Action |
| :--- | :--- |
| **`W` / `S`** (or Up/Down) | Throttle Ahead / Astern (up to ~16 knots) |
| **`A` / `D`** (or Left/Right) | Rudder Port / Starboard (with turn heel) |
| **`Space`** | All Stop |
| **Hold Right Mouse + Move** | 360° Smooth Orbit Camera |
| **Mouse Wheel** | Zoom (`18 m` close-up to `115 m` wide ocean vista) |
| **`T`** | Cycle Time-of-Day / Weather (Morning, Noon, Sunset, Storm Fog, Moonlit Night + ship nav/deck lights) |
| **`H`** | Toggle Telemetry HUD |

## 5. Quick Tuning Notes
- If R/V Savvy's bow faces backwards or sits slightly high/low on your UE 5.9 glTF import, select **`RV_Savvy`** in the Outliner and adjust **`Mesh Yaw Offset Deg`** (`0` / `90` / `180` / `-90`) and **`Waterline Offset Cm`** right in the Details panel — it updates live in the viewport!
- When you're ready for Phases 2–4 (coral reefs, fish schools, Cockpit 07 v2), run `py Tools/UE5/import_all_raw_assets.py` to batch-import the rest of `RawAssets/`.


## Phase 3 — Sunlit sandy seabed (no coral yet)

Keep the existing map; do **not** rerun the Phase 1 map creator just to add the seabed.

1. Close Unreal Editor, pull `main-unrealengine`, and rebuild the C++ editor module (floor-clearance code changed).
2. Open `L_OceanShowcase`.
3. Run **Tools → Execute Python Script...** and choose `Tools/UE5/setup_phase3_seabed.py`.
4. The script saves a 500 × 500 m shelf in the current level. It generates a GLB and two seamless sand texture inputs in `Saved/SeabedBuild`, imports them under `/Game/Assets/Seabed`, and replaces only actors tagged `BeneathSeabed` on a repeat run.
5. Play, launch the submarine with F9, and dive around 10–25 m. The original ship spawn is over approximately 22–25 m of water; rounded bare reef banks rise to about 8–14 m below sea level. The outer shelf smoothly slopes down to the existing -120 m backdrop.

The sand material uses real terrain geometry for dunes, normal-mapped small ripples, fine grain, broad cream/beige variation, and a subtle animated daylight caustic modulation. If the editor's material graph API rejects the optional caustics material, it leaves the embedded GLB PBR sand material in place. No coral or fish are placed. The existing submarine controls, cockpit and ship remain unchanged. The submarine samples the tagged terrain collision mesh for floor clearance, retaining its original deep floor limit outside the shelf.

Generated Unreal assets and the level are local until explicitly added to Git. The scripts are tracked and reproducible; only the editor can create the final assets. To validate geometry without Unreal, run `python Tools/UE5/test_seabed_geometry.py`. 

**Editor verification:** Check the output log for import and material warnings, visually confirm the lighting and ripple scale, dive toward a bank and check floor clearance, and check FPS. This script has not been run in Unreal Editor here; its GLB was independently imported in Blender.

## Phase 3.1 — Assisted submarine driving and sunlit shelf optics

No map regeneration or reimport is needed after pulling this update: rebuild the C++ editor module with Unreal closed, reopen the current map and launch the sub.

- Hold RMB and move the mouse to turn and pitch the actual hull. Forward thrust is automatic. Release RMB to stop and hold the current heading, pitch and depth while submerged.
- W/S forward/reverse, A/D turn, Q/E direct vertical thrusters, Shift boost. R levels/recenters the view. Space all-stop; release movement keys and RMB to rearm. F8 toggles back to the original keyboard thrust and RMB free-look mode. C and all other cockpit functions remain in place.
- Shallow water fog is substantially lighter in daylight, with a local broad transmitted-sunlight fill under the waves. The fill fades from 18–75 m and is disabled at night, on recovery and while above water. The existing surface mood is restored on surfacing. No changes to the shelf mesh or coral placement.

Visual and input acceptance checks: launch at Morning/Noon, verify the shelf is visible at 7–20 m; hold RMB and aim down/up, release mid-dive and confirm stable heading/pitch/depth; press Space while holding RMB and confirm no restart until released; verify Q/E, F8, C and F9; compare night and daylight. Actual Unreal C++ build/render must be validated on a UE machine.

## Phase 3.2 — Shelf daylight and water clarity

After pulling, close Unreal and rebuild the editor target. Open the existing L_OceanShowcase map outside Play, then run **Tools → Execute Python Script... → Tools/UE5/setup_phase3_lighting.py** once. This only replaces the tagged shelf's material and disables the ocean's stock underwater post-process overlay (the submarine's own depth-graded fog remains); it does not regenerate terrain or alter water waves, ship, cockpit, collision or coral. The original material asset is preserved.

Launch the sub, select Morning/Noon and adjust **Shelf Daylight** (0–6) in the existing right-hand panel. Default 2.5. The sand's texture-aware diffuse illumination approximation dims with actual terrain depth, camera depth, and time of day, and resets on recovery. The supplementary spotlight uses a dedicated lighting channel for the floor. If the ocean overlay could not be changed, disable MainOcean → Underwater Post Process Settings → Enabled manually; re-enable it to restore the original effect. Check Unreal Output Log for material compile or script errors. The Unreal runtime needs visual confirmation.

## Phase 3.3 — Underwater whiteout guard

Pull and rebuild the C++ editor module, then fully restart Unreal (the config also disables the engine's stock underwater post-processing console variable). No map rebuild or material script rerun needed if Phase 3.2 was already installed.

The submarine camera uses fixed EV100 1.5 and minimal bloom. The high-powered local spotlight is temporarily disabled, the sand illumination slider's output is capped at 0.72 and eased in over the first 1.8m, and volumetric fog is temporarily disabled underwater while ordinary distance fog remains. Prior volumetric fog setting is restored on surface, recovery and PIE exit. If still washing out, in PIE console test `r.Fog 0` (restore with `r.Fog 1`), or turn Shelf Daylight to zero; report which removes the whiteout. Visual verification is still needed on Windows/UE.


## Phase 4 — Shelf wildlife and underwater sunlight

After pulling, close Unreal and rebuild the C++ editor target. Open your existing L_OceanShowcase map, then run **Tools → Execute Python Script... → Tools/UE5/setup_phase4_life.py** once, outside Play. This imports the existing eight GLB fish species, creates the feathered sunlight material, and saves one tagged ShelfLife manager in the current level. Re-running replaces only that manager. No coral, terrain regeneration, or engine configuration changes.

- Up to 549 fish grouped into 73 schools and patrols, including three reef sharks and twelve barracuda, using eight mesh instance batches. Meshes retain their imported material colors; fish vary in size and cruise near the banks or in open water. Small fish steer away from the player and predators. Swimming is simple body movement, not skeletal animation; predators do not yet attack or hunt.
- Up to 44 soft sun shafts reach toward the seabed at twelve habitat centers. The crossed additive sheets fade with immersion, depth and the existing weather/time-of-day presets. They are disabled above water and at night. No global volumetric lighting is re-enabled. Subtle animated caustics on the existing sand remain intact.
- In the Outliner select **Shelf Life - Fish Schools and Sunlight** and adjust **Ray Strength** (default 0.12, range 0–0.25) if needed. Wildlife and light sheets spawn during Play; the manager is visible in the editor before Play.
- Check the Output Log for `[ShelfLife]` import messages and `ShelfLife: ... swimming fish` on Play. Test Noon, Morning, Night, F9 recovery, FPS and clearance above the sand. Generated Content assets are local to Unreal. Python syntax and beam texture generation were checked offline, but the C++ compile, material import, and rendered results require validation on the Unreal workstation.

## Phase 5.1 — Starting Archipelago (1 km × 1 km)

Close Unreal, pull the update, rebuild the editor target, then reopen your existing L_OceanShowcase map. Outside Play, run **Tools → Execute Python Script... → Tools/UE5/setup_phase5_1_archipelago.py**. This replaces the *generated* seabed actors and previous habitat markers, not the map, ocean, ship mesh, cockpit or existing fish manager. Back up the local .umap first if you have hand-edited it. No Config files changed. Do not rerun Phase 3's original seabed or lighting scripts after installing the archipelago; rerun this script to refresh the new terrain.

Survey coordinates in meters (east, north): Savvy Cay (350,500), Northwatch Isle (650,780), Lantern Rock (140,220), Blue Hole (710,250). The Savvy starts at (505,500), slightly farther offshore than the concept art so the 36 m ship has sufficient bow clearance; the stern launch faces toward the reef rather than land. The three islands emerge roughly 7–16 m above sea level and have sandy beaches and vertex-tinted rocky/green ground (no actual vegetation). The connected terrain contains rounded banks, sandy passages, the Labyrinth ribs, a ~120 m Blue Hole, and an east shelf descending to ~180 m. The cave, arch and overhang meshes are intentionally deferred to the geological asset phase; there are no coral assets in this update.

Core terrain uses 16 independently imported 250 × 250 m meshes at 2.5 m spacing, plus 20 temporary 100 m transition collar tiles (460,800 triangles total). Borders share exact positions, normals, UVs and colors. The collar meets the moved -200 m optical backdrop. All tiles share one sand/land material with the existing depth-faded daylight system; no volumetric fog is re-enabled. The script validates import dimensions, origin and glTF axis mapping before replacing the original shelf. 12 target points relocate existing Phase 4 shoals and soft sun shafts. The sub samples across tile boundaries and the ship has a coarse shallow-water grounding guard. All tiles are loaded in Phase 5.1; production World Partition streaming, local mesh pivots and dynamic tile registration are a separate later phase.

**Offline check:** `python Tools/UE5/test_archipelago_geometry.py` generates and validates GLBs, matching borders and normals, bathymetry, safe anchorage and all indices. No Unreal installation was available during this work. On Windows check C++ compile, script log, land material, waterline and terrain collision, tile seams, ship movement, F9 launch/recover, fish and sunlight, and the 180 m eastern drop-off. If Phase 4 has not yet been installed, you can run its script after this one; it detects the new habitat markers at Play.

## Phase 5.2 — Thruster sediment wash

Close Unreal, pull and rebuild the editor target. Open the existing map, outside Play, and run **Tools → Execute Python Script... → Tools/UE5/setup_sediment.py** once. This creates only the soft sediment material and texture in `/Game/Assets/Seabed/Sediment`. No level regeneration, Config changes, coral, or lighting reset. Missing effect assets safely disable sediment and log a setup hint.

Pilot within about 6 m of actual tagged seabed (centre of sub), then use RMB/W/S or Q/E. The plume strengthens toward the floor, spreads behind/beside the thrusters, drifts upward and fades over 2.4–4.6 seconds. At a stationary hover emission stops and existing clouds dissipate. F9 clears the pool. Darkness, depth, and night reduce the local tint; the cabin and global water fog are untouched. `Enable Sediment` and `Sediment Strength` (0–2) are editor/Blueprint tunables. The effect is visual only: at most 48 pooled, non-colliding, non-shadowing quads, not simulated grains or terrain deformation. It works on the original shelf and archipelago tagged terrain.

Test in Noon at different heights, boost near the sand, stop and watch it settle, recover/relaunch, and check frame rate; at night compare lights on/off. Python syntax and mask generation were checked offline. Unreal compilation, material graph and visual tuning still require the Windows editor.

## Megalodon — peaceful creature test

Pull, close Unreal, rebuild the editor module, then open L_OceanShowcase outside Play and run **Tools → Execute Python Script... → Tools/UE5/setup_megalodon.py**. The script imports the root `mgladon.glb` into `/Game/Assets/Wildlife/Megalodon` as a skeletal mesh, with its original materials and skeleton. It logs the source skin and animation names, and creates one tagged `Megalodon - Peaceful Roamer` actor. Repeat runs replace only that actor. No other level systems are changed.

In Play, the 18 m shark selects a circular route in sufficiently deep tagged terrain near the spawn, swims around 3 m/s, and has no collisions, chase, damage or player-triggered attacks. Its route is validated against terrain samples before it appears. If an imported animation is named Swim or is the only clip, it loops; otherwise modest procedural bends use posterior skeleton joints when recognizable. The fish's long horizontal axis and named head/tail joints help orient it. In the actor Details panel, adjust **Mesh Yaw Correction** by 180 if it swims backward, **Length Meters**, **Cruise Speed MS**, and **Tail Bend Degrees** (procedural only). Asset bounds, bone names and actual animation appearance must be checked on Windows; the remote GLB blob was too large to inspect here. Python syntax and safe-route search against the archipelago height function were checked offline; no Unreal compiler/runtime was available.

If import does not create a SkeletalMesh, inspect the GLB Interchange options (skeletal mesh and animation enabled), import manually under the same destination, and report the Output Log. If the animal is missing, look for the runtime `Megalodon:` messages in the Output Log. It appears during Play, not in the editor viewport.

## Phase 5.3 — Archipelago geology

After pulling, rebuild the editor target with Unreal closed. Open the existing L_OceanShowcase map outside Play, then run **Tools → Execute Python Script... → Tools/UE5/setup_geology.py**. Phase 5.1 must already be installed. This imports the 23 textured GLBs under `RawAssets/Models/Geology` into separate folders, scales them by measured mesh dimensions, embeds their actual bounds into the sand, and places roughly 218 planned formations. The final count depends on actual imported bounds and safe placement fitting; all 23 variants must be placed or the script aborts before changing the level. The installer replaces only its own tagged geology actors on repeat runs.

Named areas include Savvy Gardens (near launch), Northwatch Ridge, Lantern Gardens, two-sided walls along the Labyrinth channel, the open Blue Hole rim, offshore rock clusters, and four cave landmarks. The ship anchorage, navigation lane, channel and hole mouth stay open. Original textures are preserved. No coral assets, terrain regeneration, fish-manager replacement, or fog changes. Large rock meshes have query-only complex triangle collision, checked with a short capsule sweep of the piloted sub; tiny rubble is visual only. Rock collision is separate from floor-height queries so overhangs are not treated as seabed. The Megalodon route search conservatively avoids rock bounds. Existing small fish can still swim through rocks until their avoidance is updated. Caves/arches use the actual Meshy model openings; there is no automatic hollowing, portal alignment, or guarantee that imported cave modules form a continuous navigable tunnel.

**Offline checks:** `python Tools/UE5/test_geology_layout.py` checks deterministic placements, all categories, protected navigation and bathymetry. Python syntax checked, but the large binary GLBs could not be inspected in this environment and Unreal import, C++ compile, collision, actual final orientation/scale and FPS require Windows verification. If a rock is incorrectly oriented, rotate that actor in the Outliner; rerunning the script replaces generated actors and resets manual adjustments. Preserve the map with a backup before running.

### Directional lighting priority fix
The world sun now explicitly uses forward shading priority 10, while the supplemental fish/reef daylight uses priority 0. This resolves the competing-directional-lights warning in Play without removing fish fill, sun shafts, or changing global water lighting intensity. Pull and rebuild the editor target; no map or asset setup rerun required for this fix. Verify the warning is gone in Play with Morning, Noon and Night.

## Phase 5.4 — Dense textured coral colonies

Pull and rebuild the editor target with Unreal closed. Open L_OceanShowcase outside Play after installing Phase 5.3 geology, then run **Tools → Execute Python Script... → Tools/UE5/setup_coral.py**. This reads the ten uploaded Meshy OBJ/MTL/PNG packages under `RawAssets/Models/Reef`. It creates temporary textured GLBs in Saved/CoralBuild (Meshy Y-up, UV V flipped from OBJ to glTF convention, exact PNG bytes, opaque PBR base color, no tint), imports them into separate per-species folders, and attempts to generate three reduced LODs. The original source assets remain intact. Original plate coral, sea stars and seagrass are optional small accents. The script installs only one tagged coral manager; repeat runs replace only that manager.

At Play, the manager traces actual reef-rock triangles from above and from the sides and grows tightly grouped, mixed but species-dominant colonies using their surface normals. It embeds each measured mesh base instead of placing the pivot on the surface. Clusters also grow on the sand near designated reef habitats, avoiding the ship, Blue Hole and Labyrinth channel when the survey basis is available. Default budget is up to 4,200 instances (79% for rock colonies), using up to 13 hierarchical mesh batches, local spacing, distance culling and LODs; actual totals depend on available geometry/depth and placement. No coral collision or dynamic shadows, no global lighting/fog changes, and no terrain or geology regeneration. If LOD generation fails, installer sets a conservative 2,200 instance cap. Adjust **Max Instances**, **Colony Density**, **Cull Distance Cm** on the manager in the Outliner. All instances are generated only during Play.

**Checks:** All ten material files were inspected and each references its corresponding PNG. `python Tools/UE5/test_reef_obj.py` verifies UV conversion, fallback normals, triangle indices and exact embedded texture bytes on a synthetic OBJ. Python syntax was checked. Actual Meshy orientation, Unreal import, C++ compile, texture color, colony density, fish visibility and FPS still require verification on the Unreal PC. No full-resolution source binary/mesh validation was done here. If an OBJ import fails, inspect the output log for [Coral] messages; the previous manager is preserved until imports finish.

### Phase 5.4.1 — Explicit coral texture material repair
If the coral appears default grey, pull and run `Tools/UE5/repair_coral_textures.py` in the existing map, outside Play. No C++ build, mesh/LOD regeneration, level save, or manager replacement is required. This imports each original OBJ-linked PNG directly into its own material folder, sets sRGB color sampling, explicitly connects UV0 and the texture RGB to an opaque default-lit material's Base Color, enables instanced static mesh shader usage before recompiling, assigns every material slot on the existing ten meshes, validates UV0 and slot assignment, and saves the assets. Wait for shader compilation and launch Play. The fresh setup script now performs the same explicit step. Older optional GLB accents are unchanged. Unreal runtime and shader results require Windows verification. If grey persists, open a textured coral Static Mesh asset in the Content Browser and check its material preview and Output Log for shader errors or [CoralTexture] messages.

## Phase 5.5 — Living reef immersion pass

Close Unreal, pull `main-unrealengine`, rebuild BeneathTheSilenceEditor, reopen L_OceanShowcase outside Play and run **Tools → Execute Python Script → Tools/UE5/setup_reef_immersion.py**. Existing level, geology, original coral textures, cockpit, controls and fish models are preserved. The script saves a new material for the existing terrain tiles, creates a small marine-snow material, and updates the existing coral actor in place. Do not rerun Phase 5.1 or reimport the coral.

* Underwater only: stronger blue-green distance haze and less artificial sand fill. Fixed exposure and the volumetric whiteout guard remain in place. Surface weather still restores on recovery. Existing sunlight shafts remain, with a weaker fish/reef fill.
* Sand: original 2.8m uniform ripple texture replaced with a seamless 12m texture containing interrupted, differently angled and varying ripples, a 45m-scale color variation, and differently scaled moving caustics below the waterline. Collision and terrain geometry are unchanged.
* Coral: surface-area-weighted rock quotas, favoring the starter reef, with randomized top and four-sided traces instead of isolated patches. Larger colonies and tighter spacing, no changes to authored colors. Up to 11,000 instances (5,500 when not all textured meshes have reduced LODs); 91% budget reserved for rock faces, existing HISM batching and distance culling maintained. Actual placement depends on depth, geometry and spacing. Set Max Instances lower if FPS drops.
* Fish: nominal 2,131 fish before depth checks, including existing predators, with most small-fish schools centered near actual starter reef rocks and others distributed at habitat markers. Distant schools pause movement; nearby schools update roughly 15 times per second. Added up to 125 tiny world-space drifting particles; no screen overlay, no particles within 3m of the submarine center. The separate Megalodon actor is untouched.

Checks here: Python syntax and generated PNG sizes verified. Unreal compilation, shader rendering, realized coral coverage, actual fish count and FPS require local Windows verification. Log messages `Coral:`, `ShelfLife:` and `[ReefImmersion]` report realized counts. Compare at Morning and Noon, near a reef and further out, then surface and confirm no haze leak.

## Phase 5.6 — Underwater optics, fish swimming, distant coral

Close Unreal and pull/rebuild the editor. Open the existing L_OceanShowcase outside Play and run **Tools → Execute Python Script → Tools/UE5/setup_underwater_visuals.py** once. No map/mesh regeneration or coral reimport. The script saves an updated copy of each existing fish mesh's material slots, the coral material changes, camera-optics material and actor settings. Wait for shaders to compile before playing.

* Coral: 220m cull distance, fade begins around 143m, temporal dither and dithered LOD transition on the ten explicitly textured coral materials; geometry, density and instancing budget unchanged. LODs and engine screen-size culling still determine visibility for tiny distant geometry. Lower the actor's Cull Distance Cm if frame rate drops.
* Fish: six embedded original PNGs extracted directly from the eight committed GLBs; two predators use original vertex colors. Explicit lit, instancing-compatible materials. The models do not contain animation clips. GPU vertex displacement makes each fish's body/tail bend, using original UV tail weights for reef species and the imported long axis for predators. Per-instance randomized phase, species-specific rates, local-space displacement transformed through each instance matrix. Existing schools/predators unchanged. School path and seabed checks update roughly 10Hz, and transform interpolation plus GPU tail motion render every frame. This is procedural swimming, not skeletal animation.
* Underwater: camera-only after-tonemap scene-depth attenuation and blue-green scattering with a 2.8m clear near region to preserve the cockpit; red attenuates faster than blue and green. Night and deep water remain dark; previous fixed exposure and volumetric whiteout guard stay in place. Surface camera unchanged. More softly feathered sunlight ribbons around actual reefs, stronger but bounded underwater daylight for the fish and coral.

Validation: all eight GLB hashes matched the source assets, six embedded PNGs extracted successfully, predators verified to have vertex colors, Python syntax validated. No UE compiler or renderer was available here: confirm shader compilation (especially instance vertex deformation, fade and camera effects), swimming direction and realized performance on Windows. If shader compilation fails, keep Output Log messages showing the material name, shader error and [FishVisual]/[UnderwaterVisuals] tags. If cockpit appearance changes, check the view from both full and panoramic seats. The separate rigged Megalodon actor remains untouched.

## Phase 5.7 — Tropical shallows and fish color polish

Close Unreal, pull/rebuild the editor, reopen the existing map and rerun **Tools → Execute Python Script → Tools/UE5/setup_underwater_visuals.py**. Wait for the shaders to finish compiling. No geometry regeneration, no coral density/draw-distance change, and no changes to sub controls.

* Water: clearer, brighter aqua-blue scattering and a gentle sunlight-dependent midtone/color lift outside the near cockpit; less red attenuation at close range. Underwater distance still fades into blue, night/deep scenes stay dark, previous volumetric whiteout guard remains.
* Sunlight: a fixed pool of 98 feathered light cards (49 crossed shafts in a seeded 7×7 world grid around the sub) instead of shafts restricted to habitat markers. Update card positions only when the sub crosses a 9.5m grid cell, softly fade near/far from the camera and below the photic zone, no increase in dynamic shadowcasting lights. New tropical sand material strengthens moving caustics and bounded daylight fill on existing terrain tiles.
* Fish: the six original PNGs have explicit UV0, lower specular and controlled daylight-only color fill; sharks keep their original vertex colors. Rebuilt swim deformation with native material nodes rather than custom HLSL and a fresh named shader. If a fish remains gray, stop Play, select the **Shelf Life - Fish Schools and Sunlight** actor, uncheck **Use Gpu Fish Bend** and Play again: the color-only materials keep school movement but disable the vertex tail bend to isolate shader problems. Look for `Fish visual` and `[FishVisual]` in the Output Log. The direct-light contribution can also wash out textures: bow searchlights automatically dim in bright shallow daylight, and regain the original intensity in darkness/depth. The L key is unchanged.

Checks: Python syntax and shallow transmission math validated; Unreal editor compilation, material rendering, actual underwater colors, GPU motion and runtime performance require verification on Windows. The shaft cards are an inexpensive visual approximation, not volumetric ray tracing.

## Phase 5.8.1 — Shared sunlight caustics

With the editor closed, pull and rebuild BeneathTheSilenceEditor. Open L_OceanShowcase outside Play. Run Tools/UE5/setup_underwater_visuals.py once, including when coming directly from 5.6. This includes the 5.7 fish and sunbeam materials and assigns a new sand material without the old UV-scrolling highlights. Wait for shader compilation before Play. The script saves the level and reapplies the 220 m coral cull range, GPU fish bend and 0.34 ray strength.

The pilot camera projects changing wave patterns in world space across visible opaque surfaces. Projection follows refracted sun elevation and yaw. Estimated wave height alters breakup and contrast. The cockpit near region, dark pixels, storm/night and deep water are masked. This is an approximation using scene depth and brightness. Occlusion above the sample is not traced, so bright surfaces under shelves can still catch highlights. The 2048 m coordinate wrap is outside the starter region and will need review before world expansion.

Check Noon at 8–15 m, looking across sand and rock. A moving line should continue across their boundary while the sub is stationary and remain anchored while turning. Test Morning, Night and recovery. To isolate the effect set CausticGain to 0 in M_UnderwaterDistanceOptics. Check GPU frame time on the same view before and after. Offline mask and projection checks run with python Tools/UE5/test_shared_sun.py. They do not compile Unreal shaders.

## Phase 5.8.2 — Living sunbeams

Pull and rebuild the editor, then open L_OceanShowcase outside Play and run Tools/UE5/setup_underwater_visuals.py once. This includes 5.7 and 5.8.1. The installer saves the map, refreshes generated fish and sand materials, enables GPU fish bend, sets 220 m coral culling and restores Ray Strength to 0.34. Wait for shaders to compile.

The previous M_TropicalSunRay asset remains available. M_LivingSunRay uses per-instance phase, tapered soft edges, shifting streaks and subtle width and brightness changes. Wave height adds turbulence and softens shafts. Beam direction follows the same refracted sun slope as the shared caustics. The existing 49 pairs of crossed cards are reused. Terrain and tagged geology clip each shaft along its centre when the sun angle or grid changes. Wide edges may still cross rocks and the separate caustic overlay does not trace shadows. This is an approximation. No volumetric fog or additional shadow lights are enabled.

Check Morning and Noon beside an arch at 8–15 m. Hover for 15 seconds to watch separate beams evolve. Cross the reef slowly to check for abrupt changes, compare Calm and Storm, then check Night and a dive past 48 m for unwanted shafts. Set Ray Strength to zero on the Shelf Life actor for comparison. Run python Tools/UE5/test_living_rays.py for offline grid, projection and envelope checks. Verify shader compilation, frame times and appearance locally.

### Pilot sensitivity and lighting calibration (BTS583)

Close Unreal, pull, rebuild the editor, then reopen L_OceanShowcase outside Play and execute Tools/UE5/setup_underwater_visuals.py once. This saves the level, regenerates the fish materials, restores GPU fish bend, 220 m coral culling and 0.34 Ray Strength. Wait for shader compilation. After launching the submarine, filter Output Log by BTS583. Check for Camera M_ShelfOptics583 and Shafts M_ShelfRays583. These identify asset selection only. Check shader warnings separately.

Assisted RMB input now defaults to 1.5 times previous yaw/pitch sensitivity, with faster pitch smoothing. Manual look and keyboard controls are unchanged. In the console use bts.MouseScale 1 for previous input gain, 1.5 for default or 2 for double. The multiplier is clamped to 0.25–4. Pitch smoothing is independent of this multiplier.

Compare at Morning, 18–20 m, facing sunlit sand. Use bts.SunDetail 0 to disable shafts and caustics, 1 to restore or 2 to emphasize them. The setting leaves water color, fog and exposure alone. Shafts fade by 30 m from the camera and caustics have broader moving patches. If no difference is visible, check the two material names and shader errors. Console adjustments are for the current session.

## Phase 5.8.5 — Living ocean surface

Close Unreal, pull, rebuild the editor and execute Tools/UE5/setup_living_surface.py outside Play. This only saves M_ShelfOptics585. Wait for shaders. Start a fresh Play session and check for BTS585: Camera M_ShelfOptics585. Older optics remain a fallback if the new asset is absent. The shaft material remains M_ShelfRays583.

At 8–15 m in Calm, Morning, face heading 130°, pitch up 46°. At Noon use 145° and pitch up 60–65°. Hover and compare bts.LivingSurface 0 and 1. Look down across a sand/rock boundary for moving shade. Compare Calm, Storm, Storm Fog and Night. Check cockpit edges, recovery, an overhead arch and GPU/CPU times. The disk follows the central refracted sun direction and shifts with swell.

Nine buoyancy queries per submerged frame above 65 m sample an 18 m patch near the entry point. Broad shading uses these heights, wind and the water clock. Fine ripples are procedural. Reflection distortion reuses the rendered image with a depth guard. This camera effect approximates surface visibility from scene depth and mean sea level. It cannot reflect off-screen objects or guarantee occlusion under every shallow overhang. The new surface fades out by 64 m. Weather changes attenuation without raising exposure. Local tests: python Tools/UE5/test_living_surface.py.

## Phase 5.8.6 — Depth-based atmosphere

Close Unreal, pull and rebuild the editor. Execute Tools/UE5/setup_living_surface.py outside Play. Wait for shader compilation, then look for BTS586: Camera M_ShelfOptics586 in Output Log. This only saves the optics material. Older optics are a fallback, without the new full camera grade.

With the sub submerged, hover off a reef. Use bts.DepthPreview 10, 30, 60, 140, 350 and 550 in turn. Use L to compare the floodlights. Reset with bts.DepthPreview -1 to follow the dive. The preview changes lighting, including reef fill and fog, without changing actual depth, geometry, wave position, sound or physics. The lamp mask approximates the two bow cones after tone mapping, so verify the view with the lights off as well. Check actual dives at dawn, noon and night, and resurface to check weather restoration.

Edit Anchors in Source/BeneathTheSilence/Private/Ocean/DepthAtmosphere.h and rebuild to tune the artistic targets. Smooth interpolation runs from tropical water through blue reef, fading sunlight, twilight and darkness to an abyss plateau at 500 m. Sun shafts and surface detail have shorter ranges than ambient light. For offline checks compile Tools/UE5/test_depth_atmosphere.cpp with C++17 and run the executable. Also run python Tools/UE5/test_living_surface.py.

## Phase 5.8.7 — Reef movement and suspended particles

Close Unreal, pull and rebuild the editor. Open L_OceanShowcase outside Play. Execute Tools/UE5/setup_reef_motion.py and wait for shaders. This saves the level with four material overrides on the existing coral manager and a particle material on Shelf Life. Original mesh materials and fish assets remain unchanged. These overrides expect the textured reef kit. If replacing the managers later, run the installer again.

Check Output Log for BTS587, M_SunlitDrift and the animated batch count. Look at sea fan and kelp tips at 5–10 m range. The bottom 12 percent stays fixed in local mesh coordinates. Bubble coral and pink blooms move less. The material uses a shared oscillation and per-instance phase, independent of the physics simulation. Compare bts.CoralSway 0, 1 and 2. The setting updates four times a second while the GPU animates every frame.

At Noon, look across shafts with dark rock behind them. The 343-slot instanced pool fades in beyond 3.1 m and out by 11.5 m. Particles use the clipped beam centre lines and a soft radial falloff, approximating the shaft ribbons. Compare bts.Plankton 0, 1 and 2. Test bts.SunDetail 0 and Night to remove the sunlight contribution, then restore all three settings to 1. Compare frame times in a dense reef. Run python Tools/UE5/test_reef_motion.py for offline checks.

## 5.8.8 — Visible reef motion

Rebuild with the editor closed. No new Python step is required. Six soft species use nearby instance rotation around their original embedded base. Full movement within 18 m tapers to zero at 36 m. Existing 5.8.7 material overrides remain optional for extra tip bend and beam glints. Missing materials fall back to the mesh materials. Rigid species keep their hierarchical batches.

In Play, stop close to a fan or kelp. Set bts.CoralSway 3 for a diagnostic with exaggerated movement and check BTS588 in Output Log every two seconds for a nearby count. Switch to 0 to restore resting poses, then 1 for normal. Test bts.Plankton 3 and restore 1. Check frame times on dense reefs. The new path updates nearby transforms per frame, with a single final render update per changed batch.
