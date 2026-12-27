# Cockpit 07 • Phase 4

Press **N** or click the overhead cabin rocker to cycle the lights. The three Blender previews use positions, colors and mode settings sampled from the Godot rig at 90 m. The blue exterior and illuminated screen placeholders keep the comparison focused on the interior. Actual display feeds, exposure and light falloff will differ in Forward+.

## Warm amber

![Warm task lighting over the helm and gauges](cockpit-phase4-amber.jpg)

The narrow pool of light on the helm is independent of the cluster light. Try **M** to change the CRT palette and watch its reflected color on the left wing. Switching off the camera or sonar bus fades the corresponding spill.

## Red night

![Red night lighting with dimmed displays](cockpit-phase4-night.jpg)

Silent running temporarily changes warm amber to red. Disengaging it restores the selected mode. A manually selected blackout stays dark. Screen output drops to 48% and normal indicator emission to 42%. Warning lamps keep their existing behavior.

## Blackout

![Blackout with only instrument and ocean lighting](cockpit-phase4-blackout.jpg)

Main, helm and overhead lights fade out. The dial faces retain a faint glow, and powered displays stay at 24% output. **L** and **K** still operate the exterior lights independently. Battery depletion cuts the powered interior lights and displays. The blue light reflected from the ocean fades to zero at 155 m. All window openings remain clear.

## Integration and checks

The V2 interior meshes use visual layer 19. Keep that layer visible on the pilot camera and reserved for the cabin. Interior lights only illuminate that layer and contribute no volumetric fog. They use no real-time shadows. The ocean environment, gameplay collision layers and legacy cockpit lighting remain unchanged.

Run from the repository root after importing the project.

```sh
godot --headless -s tools/cockpit_generation/test_cabin.gd
godot --headless -s tools/cockpit_generation/test_hardware.gd
godot --headless -s tools/cockpit_generation/test_lighting.gd
```

For visual review, run the underwater test scene in Forward+, hide the hints with **H**, and cycle the lights at shallow and deep locations. Check gauge readability, live screen contrast, reflected light and frame time with both displays running.
