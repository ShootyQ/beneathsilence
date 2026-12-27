# Sunlit shelf reef gardens — Phase 3

The nine original Meshy reef STLs remain unchanged; their optimized vertex-colored GLBs are joined by five original modeled details: orange plate coral, branching red sea fan, seagrass, sea star and pale encrusted limestone rubble. All 14 species use baked vertex colors, randomized yaw and uniform 0.8–1.2 instance scaling. Their bases follow the actual near terrain triangles instead of the analytical noise height alone.

World-space seeded habitat fields make connected sandy channels, colorful coral gardens, limestone ridges, sponge beds and kelp gardens. Real terrain relief raises shallow reef crests by up to 5.2 m, fading toward the continental slope and keeping the starter wreck footprint unchanged. Pale limestone replaces dark basalt on the sunlit shelf; deep terrain and Phase 2 sunlight/weather behavior remain intact. The reef is mostly restricted to the 11–44 m depth band. Sand channels are kept free of reef scatter. Decorative colonies remain non-colliding; the underlying limestone terrain has collision.

Large colonies fill suitable habitats first; smaller details fill their gaps. A spatial hash prevents excessive footprint overlap. Flexible golden fronds, sea fans and seagrass gently sway; the existing daylight caustic projection continues across the reef. The existing fish population is unchanged (expanded schooling and reef ecology are Phase 4).

Performance: spatially subdivided GPU MultiMeshes (up to four per species per near chunk) with distance culling for large colonies at 105 m and smaller details at 72 m, plus fade margins. Meshes generate imported LODs; individual props neither cast shadows nor create collision bodies. Farther terrain retains reef silhouettes. The actual live object count depends on the nine near streamed chunks and visibility; the 25-chunk sample is not all drawn at once.

Headless Godot test, seed 7701: **404** starter-chunk instances in **33** batches, **21,543** placements across 25 sampled chunks, all species and habitat classes represented. Verified deterministic layout and streaming replacement, scale constraints, rooting and depth/wreck/channel exclusion. Maximum sampled reef rise 5.2 m. GPU visual quality and real FPS remain to be tested on player hardware.

Rebuild the original models using `blender --background --factory-startup --python tools/reef_generation/build.py` and the five new ones with `blender --background --factory-startup --python tools/reef_generation/build_living_reef.py`. Verify placement with `godot --headless --path . --script res://tools/reef_generation/test_reef.gd`.

## Phase 3.5 — Coral reef showcase

A deliberately composed **150 × 150 m** shallow reef around world X/Z (18, 28) replaces the sparse Phase 3 scatter inside the launch lagoon. The rest of the ocean retains Phase 3 habitat generation. A curving 16–20 m central passage and a smaller cross-passage separate raised reef banks, terraces, small heads and slope-hugging gardens. Terrain is capped at -11.5 m inside the showcase and the wreck is protected. Near floor resolution increases from 3.2 m to 2 m spacing. The terrain and collision share the same generated relief.

Dense coral placement uses a jittered 1.04 m grid on suitable limestone, with deliberate branch/colony overlap and roots placed on real terrain triangles. Colonies rotate to follow slopes; eight per-instance hues add magenta, orange, gold, violet, turquoise, green, blue and ivory while retaining the original baked mesh shading. Size stays 80–120%. A generated tileable encrusting-coral texture fills gaps and keeps distant limestone colorful. A true 32 m span arch with an open central route, 342 attached colonies and its own collision shape adds vertical exploration to the lagoon. Individual coral remains decorative and non-colliding.

Test seed 7701: **11,908** terrain colonies inside the showcase, of which **8,363** have a growth axis tilted more than ~26 degrees; **342** additional colonies attached to the arch. Starter chunk has 4,584 terrain colonies in 128 GPU batches (previously 404 in 33). Sampled 25-chunk region has 32,534 terrain placements. Dense chunks use 32 m tiles, earlier imported mesh LOD selection, shorter small-detail distance ranges, and no decorative shadow casting. This is a test landscape rather than a rollout of dense reef generation to the whole map; individual FPS and live-render color fidelity still require player testing. Fish ecology, controls and existing day/night lighting remain unchanged.

Regenerate the procedural crust substrate using `python tools/reef_generation/build_reef_crust.py` (NumPy, SciPy, Pillow). Run the reef, lighting and piloting headless tests before extending the showcase.

Phase 4 adds the reef ecosystem without changing the terrain/scatter layout. See [Marine life](marine-life-phase4.md).
