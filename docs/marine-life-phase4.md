# Phase 4 — Living shallow reef

The launch reef now supports a local ecosystem of **639 fish / 89 groups / eight species** (seed 7701; individual groups are only activated when the local bathymetry provides a suitable home).

| Species | Population | Behavior |
| --- | ---: | --- |
| Electric coral tang | 316 | Eight moving schools, 32–48 fish each |
| Moorish idol | 140 | Six smaller schools plus pairs |
| Threadfin butterflyfish | 36 | 18 reef pairs |
| Coral clownfish | 90 | 18 small home-bound families |
| Reef lionfish | 12 | Solitary bottom prowlers |
| Mandarin dragonet | 32 | 16 shy bottom pairs |
| Silver reef shark | 3 | Large solitary edge patrols and brief prey pursuit |
| Silver barracuda | 10 | Four small hunting groups with short bursts |

The original six textured meshes retain their original materials and sizes. Both predator assets use the user-provided root-level STL files. Those STLs contain geometry but no color payload; the Blender conversion normalizes the head/tail axis to the existing swim shader, adds colored silver-gray skin with darker backs and pale bellies, fin/gill/barring accents and dark eyes. STL sources remain unchanged. Rebuild: `blender -b --factory-startup --python tools/fish_generation/build_predators.py`.

The dense reef layout, cockpit, controls and lighting are unchanged. Group homes favor reef habitat or sheltered mid-water; sharks favor reef edges. Schools align, keep separation, and scatter away from passing predators, sonar and sub floodlights. Predators briefly pursue nearby prey-group anchors then enter cooldown. They do not attack the player or consume fish in this phase. The terrain sampler caches the same 2 m triangle interpolation used by near collision terrain, and fish turn/climb ahead of reef walls and avoid the actual arch opening's surrounding limestone tube. Individual coral remains decorative; the fish do not collide with each coral instance.

Performance: eight MultiMesh species batches with shader-driven swimming, automatic imported geometry LODs, a 20 Hz bounded simulation with interpolated render positions, same-school-only neighbor checks, and cached floor sampling. The local anchor is fixed within the showcase; distant reef zones are seeded and groups with no suitable shallow home are hidden. The simulation pauses below 85 m rather than following the submarine into the abyss. This is a local ecosystem, not a persistent world-wide fish simulation.

Headless test: `godot --headless --path . --script res://tools/fish_generation/test_living_reef.gd`. Checks all eight models, counts and groups, deterministic anchoring, movement, predator pursuit, prey reaction, terrain clearance and deep-zone exclusion. In the scratch environment, 12 simulated seconds ran in approximately 2.7–3.1 seconds wall time (not a GPU FPS measurement). Actual rendered appearance and performance should be checked on player hardware.
