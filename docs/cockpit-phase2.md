# Cockpit 07 • Phase 2

![Pilot view with the new controls](cockpit-phase2.jpg)

These Blender renders show the assembled geometry exported from Godot. The blue background and blank green screens stand in for the ocean and live feeds. The windows remain open to the world. Any future buildup around the edges should depend on depth or location and fade back to fully clear.

## Try the hardware

Run the main scene with **Use Cockpit V2** enabled. Hide the hints with H and hold the right mouse button to look around. Use V to focus on the instruments.

![Gauge pointers and overhead switches](cockpit-upper.jpg)

Cycle the cabin lights through all three positions. Toggle the floodlights and check the switch travel and lamps. Dive to see the depth needle move.

![Sonar controls with indexed dials](cockpit-sonar.jpg)

Scroll over the sonar range and gain knobs. Range steps through discrete positions while gain moves along the finer scale.

![Helm pedestal and emergency stop](cockpit-center.jpg)

Drag the throttle and ballast levers. Hover over the red stop button to lift its guard. Press Space with the guard closed to stop immediately. The guard and cap animate without delaying the command.

## Rebuild and verify

The checked-in hardware.glb contains 21 reusable parts. Godot mounts them on the existing controls. Blender is optional. The first command regenerates the cabin and helm as well as the hardware.

```sh
blender -b -t 4 -P tools/cockpit_generation/hardware.py
godot --headless --import
godot --headless --script tools/cockpit_generation/test_cabin.gd
godot --headless --script tools/cockpit_generation/test_hardware.gd
```

Both tests passed in Godot 4.8 headless. Check final lighting, screen shaders and mouse targeting in a graphical Forward+ session. Surface wear and final materials are still pending.
