# Assisted piloting

The submarine starts in Assisted mode. All 37 cockpit interactions remain in their original positions.

| Control | Assisted mode |
| --- | --- |
| W / S | Hold forward / reverse, release to brake |
| A / D | Turn left / right (strafe when that switch is enabled) |
| Q / E | Dive / ascend directly, release to hover |
| Tab | Toggle captured mouse steering / free cursor for clicking switches |
| Mouse | Aim nose up/down and turn left/right while holding RMB (or Tab-captured steering with W). |
| RMB | Hold to propel forward and steer with mouse; release to hover and access cockpit controls. |
| Up / Down | Tilt the nose while moving |
| Space | All stop; release movement keys before resuming |
| F8 | Toggle original latched manual throttle/ballast controls |

Assisted mode brakes quickly on release and automatically levels the hull. The existing depth hold and auto level switches control those respective assists. The throttle and ballast levers can still be dragged while held or nudged with the mouse wheel. Other switches, instruments, key shortcuts and camera focus views remain unchanged.

The surface-water fragment exclusion is now a cabin-shaped, hull-local volume, oriented with heading, pitch and roll. It is active during deployment and while piloting, independent of camera depth. The viewports retain clear glass. Recovery disables the exclusion.

Regression test: `godot --headless --path . --script res://tools/cockpit_generation/test_piloting.gd`. The test verifies movement, hover, all-stop, manual throttle, cockpit target count, and the water shader's transform uniforms. Visual inspection in the running ocean scene is still recommended.

## Hold-to-drive update

Hold **right mouse button** to propel forward and steer with mouse movement. No W key is required. Move the mouse up or down to point the nose toward the desired depth, and left or right to turn. Release RMB to brake, auto-level and hover, while restoring the free cursor for the existing cockpit controls (unless Tab captured mode was enabled). W/S, Q/E, A/D and F8 manual mode continue to work. Space all-stop requires releasing RMB before it will drive again.
