# Assisted piloting

The submarine starts in Assisted mode. All 37 cockpit interactions remain in their original positions.

| Control | Assisted mode |
| --- | --- |
| W / S | Hold forward / reverse, release to brake |
| A / D | Turn left / right (strafe when that switch is enabled) |
| Q / E | Dive / ascend directly, release to hover |
| Tab | Toggle captured mouse steering / free cursor for clicking switches |
| Mouse | While steering, look up/down to aim the nose and left/right to turn; hold W to travel in the aimed direction |
| RMB | Look around in free-cursor mode; while holding W/S, steer instead. In captured mode, hold RMB to look around. |
| Up / Down | Tilt the nose while moving |
| Space | All stop; release movement keys before resuming |
| F8 | Toggle original latched manual throttle/ballast controls |

Assisted mode brakes quickly on release and automatically levels the hull. The existing depth hold and auto level switches control those respective assists. The throttle and ballast levers can still be dragged while held or nudged with the mouse wheel. Other switches, instruments, key shortcuts and camera focus views remain unchanged.

The surface-water fragment exclusion is now a cabin-shaped, hull-local volume, oriented with heading, pitch and roll. It is active during deployment and while piloting, independent of camera depth. The viewports retain clear glass. Recovery disables the exclusion.

Regression test: `godot --headless --path . --script res://tools/cockpit_generation/test_piloting.gd`. The test verifies movement, hover, all-stop, manual throttle, cockpit target count, and the water shader's transform uniforms. Visual inspection in the running ocean scene is still recommended.
