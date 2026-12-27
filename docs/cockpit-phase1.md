# Cockpit 07 • Phase 1

![Pilot-seat geometry check](cockpit-phase1.jpg)

This Blender review render uses the cockpit exported from the running Godot scene, neutral lighting, blank display placeholders and a plain blue background. In Godot, the windows look directly onto the underwater test world and the two displays keep their camera and sonar shaders.

## Try it

Open the project in Godot and run the underwater test scene (the main scene). The new cabin is enabled by default. Use H to hide the hint strip, RMB to look, Tab for crosshair mode and V for instrument focus. For comparison, disable **Use Cockpit V2** on the Submarine instance before running. The original cockpit retains its own glass shader.

The window openings in V2 contain no glass polygons, grime maps, tint, distortion or condensation. The metal and rubber lips are modeled around the openings. Underwater visibility still depends on the surrounding ocean. The defogger switch retains its state but has no optical effect in V2. Future edge effects should respond to location or depth, fade to fully clear and stay independent of the frame mesh.

## Asset workflow

The two GLBs under `assets/models/cockpit_v2/` are ready to import. Blender is only required to regenerate them. The cabin groups the canopy, walls, overhead cluster, instrument wings and pedestal. The helm is a separate asset under the existing animated pivot. Existing Godot interaction areas, gauges, screens and control callbacks remain in the builder. The new cabin uses simple material colors. UVs, weathering, final surface materials and lighting are deferred.

From the repository root, run the following to rebuild and test.

```sh
blender -b -t 4 -P tools/cockpit_generation/build.py
godot --headless --import
godot --headless --script tools/cockpit_generation/test_cabin.gd
```

Geometry is authored in metres, with local +Y up and -Z forward. The generator converts to Blender coordinates before glTF export. Keep instrument mounting transforms in sync with the builder. The camera constants live in submarine_controller.gd. Verify a 16:9 view, the three focus modes and free look after geometry changes.

Tested with Blender 4.3.2 and Godot 4.8 headless. The project still declares Godot 4.7. Check final real-time rendering, shader appearance and frame rate in the target desktop build.
