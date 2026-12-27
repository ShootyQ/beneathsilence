# Cockpit 07 • Phase 3

![Pilot view of weathered cockpit](cockpit-phase3.jpg)

Compare the [Phase 2 pilot view](cockpit-phase2.jpg). The sea-green enamel now has fine abrasions and scattered patches of oxidation. Thin strips of exposed metal follow the panel bevels and the opaque pressure frame. The window openings stay completely clear. Any future optical effects should depend on location or depth.

![Gauge cluster and switchgear](cockpit-phase3-upper.jpg)

The brass and steel share a scratched alloy finish with separate tints. Printed faces, lamp lenses and screen feeds retain their original materials.

![Instrument wing](cockpit-phase3-sonar.jpg)

![Helm and switch plates](cockpit-phase3-center.jpg)

These are Blender review renders of the assembled Godot geometry. Box projection approximates Godot's local triplanar mapping. The blue background, neutral lighting and blank green screen placeholders are for material review. Check reflections, texture filtering, performance and live displays in Forward+.

## Working with the finishes

The assets are ready to import. Run the main scene with **Use Cockpit V2** enabled. Turn the helm, operate both levers and hover over switches. Wear should follow each part while the indicators and hover feedback stay readable.

Adjust tints, tile density and normal strength in `scripts/submarine/cockpit_finishes.gd`. The three tile sets contain base color, tangent-space normal and packed surface maps. Green holds roughness and blue holds metallic. The separate edge mesh has shadows disabled. It is generated from the same contours as the structure.

To regenerate the assets from the repository root, run the following. The Blender command also rebuilds the cabin, helm and controls.

```sh
blender -b -t 4 -P tools/cockpit_generation/hardware.py
godot --headless -s tools/cockpit_generation/finishes.gd
godot --headless --import
godot --headless -s tools/cockpit_generation/test_cabin.gd
godot --headless -s tools/cockpit_generation/test_hardware.gd
```
