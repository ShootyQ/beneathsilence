# Sunlit shelf reef gardens

Nine original Meshy reef STLs have been converted into scaled, optimized GLB models with authored vertex colors, since the uploaded STL files have no color payload. The originals remain unchanged. Each model has a distinct natural base height (0.85–2.10 m) and repeat instances have a uniform scale factor from 0.8 to 1.2, randomized yaw and a slightly buried base.

Seeded colonies populate nearby streamed chunks wherever the seabed is between 11 and 44 m below sea level. The sunlit starter shelf has denser colonies; placement thins at the continental slope. The placement system leaves sand channels, steeps and the wreck clear. It keeps neighboring footprints apart and re-creates the same layout on revisit. Each species is batched with MultiMesh per chunk, with optimized geometry (~1700–2600 triangles per mesh). The six existing fish species continue to swim through the reefs. Animated daylight caustics illuminate all nine species; golden fronds sway gently while remaining anchored to the seabed. The new scatter is decorative, with no individual coral collision bodies.

Run `blender --background --factory-startup --python tools/reef_generation/build.py` to rebuild the nine GLBs from the original STL models. Verify placement with `godot --headless --path . --script res://tools/reef_generation/test_reef.gd`.
