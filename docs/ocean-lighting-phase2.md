# Living Shallows — Phase 2: light and water

The standard expedition now starts in **Calm / Noon** for a clear, welcoming first dive. Morning, Sunset, Night, Atlantic, Gale and Fog are still accessible using the existing ship controls. Balanced rendering quality and the submarine cockpit controls have not been changed.

## Depth and weather palette

The new OceanLightingProfile evaluates smooth curves through 0, 15, 40, 80, 150 and 300 metres. Clear daylight creates turquoise visibility, warm direct sunlight and broad pale ambient fill on the shelf. The continental slope turns blue and the depths progressively lose both direct and ambient surface light. Sky reflections are disabled when fully submerged and restored when returning to the surface. Weather/fog and night independently dim sunlight and increase attenuation.

- Warm, pale shelf sand preserves the existing ripple/normal detail. Deep volcanic terrain and silt keep their dark coloring.
- Brighter water palettes, depth-dependent Fresnel/refraction, clearer optical absorption and a smoothly fading refraction distance reveal the shelf from above.
- Looking up underwater shows a rippling Snell window and refracted daylight that fades with depth and at night. The existing hull-local water exclusion and synchronized wave physics are untouched.
- Refracted light directions and moving caustic patterns match between sand and coral. Golden fronds and kelp maintain movement; foliage and fish color cues respond to sunlight rather than glowing at night.
- 22 crossed soft sunlight columns use a single mesh; the corrected additive composition lets light shafts show without doubling alpha. Shafts fade by 70 m and disappear at night.
- Tiny, soft, world-wrapped suspended motes use one MultiMesh with 192 instances at Balanced quality, fewer on Laptop. They fade nearby, near the water surface, and below the light zone.

## Verification

Run `godot --headless --path . --script res://tools/ocean_lighting/test_lighting_profile.gd` to verify depth curves, weather/night, surface restoration, reflection isolation, optical uniforms, ray/mote visibility and fish daylight. Headless tests validate the behavior and Godot resource wiring; final art tuning and hardware performance require a rendered game session. Reef density and fish population changes are intentionally deferred to Phases 3 and 4.
