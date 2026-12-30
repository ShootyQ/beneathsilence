# Panoramic exploration camera

Cockpit 07's default V2 view is now a forward, window-first seated perspective. Its camera is still inside the pressure cabin (local eye 0, 0.066, -0.66 m; 52° vertical FOV; level relative to the hull). The structural pressure-window frame remains visible. The suspended overhead assembly and its control meshes are hidden only in the panoramic default view, not removed. All 37 interaction targets and all instrument systems remain in the build.

- **C:** toggle the panoramic view and the original full cockpit with its exact original camera position/FOV. When inspecting a screen, C returns directly to the full instrument view.
- **V:** existing CRT, sonar and overhead close-ups (return to preferred regular camera when cycling back).
- **RMB:** retains assisted steering, thrust and hold behavior. No changes to physics/control state.
- **H:** existing hint-bar visibility toggle.

The cockpit builder hides the separate SuspendedCluster mesh and the live OverheadConsole node only while exploring. Its visibility is restored in full cockpit and inspection modes. Cameras transition smoothly; the original geometry and material assets are unchanged.

The headless test projects a conservative central-window aperture at 1920x1080 (83%), 1280x800 (91%) and 1024x768 (93%), excluding side windows. It verifies all 37 full-view hit targets and overhead visibility restoration. This is geometric projection, not a GPU screenshot assessment. Run `godot --headless --path . --script res://tools/cockpit_generation/test_panorama.gd`.
