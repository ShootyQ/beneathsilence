# Beneath the Silence
## Game design and development plan

**Status:** Pre-production / living design document  
**Engine:** Godot 4, 3D (proposed desktop PC target)  
**Genre:** Open-world marine investigation, exploration, slow-burn psychological horror  
**Working tagline:** Some things were never meant to be found.

This document records the design discussions so far. Core direction is separated from proposed targets and unapproved ideas. It is not a claim that any gameplay systems have already been implemented.

## 1. Vision

The player operates an independent oceanographic research vessel, takes contracts, explores a vast ocean aboard a first-person submersible, and uncovers mysteries that gradually undermine their understanding of the world.

The appeal is the combination of discovery, vastness, isolation, believable maritime technology, investigation and slowly escalating dread. Unlike a traditional survival-crafting game, the player earns money, purchases equipment and hires specialists to expand their operation.

The setting is a fictional, Earth-like region. Mysteries should feel as though they could conceivably be real: lost human civilizations, government secrecy, unexplained marine species and ambiguous paranormal phenomena. Avoid relying on an overt alien premise or a single supernatural explanation for everything.

### Design pillars

- **Overwhelming scale:** the ocean should remain unfamiliar and intimidating even after many expeditions.
- **Curiosity versus fear:** the player chooses to investigate despite risk; darkness, sound and uncertainty create tension.
- **Functional vehicles:** the ship and submarine are central gameplay spaces, not just transport.
- **Grounded mystery:** discoveries have credible scientific, historical or human contexts, with some events deliberately left unexplained.
- **Progression through research:** contracts, equipment, specialists and better access replace crafting and base building.
- **Efficient production:** avoid human character modeling/animation as a core requirement; use vehicle views, portraits, text, intercom and computer interfaces.

## 2. Core gameplay loop

1. Receive a contract, lead, distress signal or coordinates through the onboard communication system, or choose a region to explore independently.
2. Navigate the research ship across the surface to the desired location.
3. Prepare equipment and launch the submarine.
4. Explore from the submarine cockpit using lights, sonar, cameras and navigation instruments.
5. Map terrain, photograph wildlife, investigate structures and wrecks, and collect samples or recoverable objects.
6. Decide whether to continue exploring or return before conditions become unsafe.
7. Recover the submarine and review evidence aboard the ship.
8. Complete contracts, earn income, hire crew, maintain equipment and purchase upgrades.
9. Follow new evidence into deeper, stranger and more remote regions.

The player can explore without a contract. Not every expedition must contain a threat, and not every discovery must advance the main story.

## 3. Three gameplay modes

### A. Research ship — third-person 3D

A medium-sized oceanographic vessel serves as a mobile headquarters and relatively safe home base.

- Controllable surface navigation, with a third-person camera.
- Open ocean, coastlines, ports, islands and weather.
- Ship-based charts and coordinates, route planning and potential autopilot.
- Launch and recover the submarine, preferably without requiring a human animation sequence.
- Receive calls, texts and contracts; manage fuel and supplies if these prove enjoyable.
- Rare surface events: distant vessels, distress calls, fog, unidentified shadows, anomalous navigation and exclusion-zone warnings.

Ports may initially be ship-accessible destinations with menu-based services; no explorable cities or land gameplay are required.

### B. Submarine — first-person 3D

The dive is experienced from the pilot's seat, looking through a physically modeled observation window.

- Six-direction underwater movement, camera look and controllable buoyancy.
- Variable visibility, underwater currents and depth-dependent lighting.
- Active sonar and passive acoustic detection.
- Physical gauges, buttons, switches, displays and alarms.
- Cameras and sample collection, potentially via robotic manipulator.
- Explore seafloor terrain, caves, wrecks, ruins and other points of interest.
- Manage depth rating, power and hull condition; oxygen and emergency recovery are proposed systems, subject to playtesting.
- Surface/recovery transition to research ship.

No player hands or human body animation are necessary. Controls can animate independently. First-person character walking is out of initial scope.

### C. Onboard management and research interface

- Phone/text-style communications with portraits, incoming notifications and dialogue choices.
- Contract board, investigation log, scientific database and map.
- Evidence review: photographs, video, recovered documents, acoustic recordings and artifacts.
- Financial records, crew hiring, repair and equipment purchase.
- Optional investigation board connecting leads, locations, people and discoveries.

## 4. Cockpit design — selected visual direction

The preferred reference is concept **07**, followed by three variations: clean industrial realism, navy/cream semi-stylized 3D and retro analog research vessel. The exact final materials are not chosen.

Preserve the following layout:
- A large, wide, multi-pane forward observation window.
- Overhead instrument canopy, keeping the central field of view clear.
- Camera monitor on the upper left.
- Central depth, power and hull gauges.
- Sonar display and lighting switches on the upper right.
- Low dashboard with central joystick and modest left/right button clusters.
- Safety grab rails.
- Grounded industrial styling with simple readable surfaces, intentional geometry and restrained wear. Aim for believable in-engine game art rather than overly ornate AI concept-art detail.

A candidate direction is the simplified navy/cream version, optionally combined with subtle retro weathering. This is a recommendation, not a final user-approved palette.

### Diegetic instruments and controls

| Component | Intended behavior |
|---|---|
| Depth gauge | Actual vehicle depth; warning near rated limits |
| Hull gauge | Current hull integrity and damage feedback |
| Power gauge | Battery level / consumption |
| Sonar display | Terrain returns and moving or unidentified contacts |
| Sonar ping button | Emit an active scan |
| Sonar range dial | Adjust scan range |
| Camera monitor and selector | Display live external views; select camera |
| Photo / record control | Capture research evidence |
| Headlight switches | Toggle external lights |
| Interior light switch | Normal, red or blackout mode (proposed) |
| Joystick | Reflect steering inputs |
| Ballast controls | Adjust buoyancy/vertical movement |
| Radio | Contact surface vessel / crew |
| Manipulator | Collect samples or recover objects (later) |
| Emergency control | Trigger the game's emergency ascent/recovery system |
| Power distribution | Allocate power to equipment (later) |
| Autopilot / depth hold | Maintain selected heading or depth (later) |

Each visible control should have a real function or a meaningful status indication. Model interactive components independently. Use raycast interaction with focus highlights/tooltips, animated switches and configurable keyboard shortcuts. Instruments should read shared simulation state, not run unrelated fake logic. Avoid forcing the player to use a mouse for every frequently used action.

Build modular instrument scenes so cockpit panels and equipment can be reused or replaced. Smaller-window, instrument-dependent pressure vessels could be a later progression option for greater depths; not required for the prototype.

## 5. World design and scale

Proposed long-term target: **100 × 100 km** of explorable ocean (10,000 km² surface area) with a maximum depth around 15 km if fictional trench geography supports it. The deeper-than-Earth-known-depth concept is optional, not a requirement. These are design targets, not measured Godot performance guarantees.

- Two or three continental landmasses / coastal regions, proposed subject to map design.
- Islands, coastal ports, international waters and restricted areas.
- Vast open water with substantial continuous seafloor.
- Continental shelves, slopes, mountains, abyssal plains, trenches, volcanic areas, reefs and hydrothermal vents.
- Sunlight and visibility decrease with depth; darkness is an important gameplay and rendering tool.
- Long stretches of emptiness are intentional, but travel needs testing so scale does not become tedious.
- A chart begins partially or wholly unmapped; survey and discovery gradually add detail.
- Creature populations may migrate, and unusual signals or events can appear in previously explored areas.
- Major story sites should be authored; procedural content fills the spaces between them.

### Seafloor and caves

Use a hybrid terrain system instead of a fully volumetric world:
- Seeded heightmap terrain for most seafloor and coastlines.
- Local volumetric meshes, authored modules or procedural cave geometry for tunnels, arches, overhangs and complex chambers.
- Seamless entrances with matching visual and collision geometry.
- Persistent cave networks that remain stable between expeditions.
- Cave types: crevices, winding labyrinths, vertical shafts, large chambers, volcanic caves, nesting habitats, wreck access and archaeological caverns.
- Cave size can vary from small cracks to multi-kilometer systems, depending on generation quality and player navigation.
- Design some narrow entrances to open into enormous chambers beyond sonar or headlight range.

Avoid promising a fully destructible voxel world. Cave topology, collisions and chunk seams are significant technical risks and should be proven early.

## 6. Horror and creatures

Horror is built on atmosphere, uncertainty and believable danger rather than constant jump scares.

- Deep darkness outside the headlights.
- Active sonar reveals surroundings but may attract curious or territorial creatures.
- Passive listening provides uncertain information without broadcasting a ping.
- Unidentified sonar contacts could be terrain, debris or living organisms.
- Large silhouettes, distant noises and occasional silent encounters.
- Creature behavior: migration, feeding, curiosity, avoidance and territorial responses.
- Rare equipment failures, poor visibility, storms and acoustic anomalies.
- Claustrophobic caves contrast with exposure in open water.
- No need for combat as a primary mechanic; avoiding, observing and navigating around threats are the intended focus.
- Avoid making every animal hostile. Ordinary wildlife and peaceful exploration help preserve suspense.

Procedural creature placement and behavior are proposed; unique species and major encounters should receive authored designs and careful visual/behavioral tuning.

## 7. Story and discoveries

Four central investigation threads:
1. **Lost civilizations:** submerged settlements, prehistoric structures, unexplained monuments, inscriptions, ancient maritime cultures and artifacts that complicate established historical accounts.
2. **Government conspiracy:** missing expeditions, Cold War research installations, restricted military zones, archived acoustic experiments, unlisted wrecks, whistleblowers and competing explanations.
3. **Unusual marine creatures:** credible speculative biology, gigantic organisms, anomalous behavior, unexplored ecosystems and specimens that defy established classification.
4. **Paranormal activity:** phantom distress calls, unexplained lights, inconsistent recordings, impossible-looking sightings and ambiguous experiences that may or may not have a natural explanation.

The threads can be interconnected, but not every anomaly should have the same cause. Keep the central mystery open until the narrative is designed. Avoid definitive alien/cosmic explanations as the default direction.

Story delivery:
- Texts, calls, intercom conversations and portraits instead of animated characters.
- Recovered audio logs, journals, photographs, government files and environmental clues.
- Coordinates and leads that create a nonlinear chain of discoveries.
- Conflicting interpretations by scientists, contractors, officials and anonymous contacts.
- Some unanswered mysteries and rare optional encounters.

Proposed opening: the player begins with an aging research ship and basic submarine, taking ordinary survey, inspection and recovery contracts. A missing research device and unexpected footage introduce the first larger mystery. The opening, names, exact plot, endings and chronology remain TBD.

## 8. Progression, crew and economy

No crafting grind and no conventional base-building system. Expand the research operation through income, purchases and hiring.

Potential contract types:
- Bathymetric mapping and infrastructure inspection.
- Wildlife photography and sample collection.
- Wreck surveys and lost equipment recovery.
- Historical and archaeological investigations.
- Missing expedition searches.
- Sensitive or restricted research contracts.

Potential expenses: fuel, maintenance, equipment, crew salaries and repairs. Upgrades include stronger sonar, cameras, lights, batteries, propulsion, collection equipment, pressure ratings, and possibly new vessels. Exact costs, balance and failure penalties are TBD.

**Engineer is a key progression idea:** hire a specialist for repairs, installation and upgrades. Crew are primarily represented through text, portraits and voice/intercom, not animated NPCs.

Other proposed specialists: marine biologist, sonar specialist, archaeologist, navigator, meteorologist, intelligence analyst. Each could unlock capabilities or interpret discoveries in distinct ways. Avoid making crew busywork; test whether additional personnel meaningfully change the player experience.

## 9. Technical architecture (proposed)

- Godot 4, desktop 3D, GDScript initially unless there is a measured reason to use a native extension.
- Modular scenes for ship, submarine, cockpit/instruments, environment and points of interest.
- Separate persistent game state from vehicle controllers and display UI.
- Use input actions for keyboard/mouse controls and future controller support.
- Deterministic world generation using a world seed and stable chunk coordinates.
- Stream terrain and local underwater geometry asynchronously as appropriate; use main-thread-safe scene/physics updates.
- Use a floating origin or a validated large-world-coordinate strategy if needed for precision.
- Chunk-based terrain LOD and selective physics/collision generation; visibility and culling tuned by depth.
- Local active creature simulation plus simplified distant population state, not full physics across the map.
- Save the seed, global player/vehicle locations, discoveries, contracts, finances, crew, unlocks and persistent changes rather than every generated mesh.
- Data-driven mission, dialogue and evidence definitions with stable identifiers.
- Instrument systems expose real state to meshes and screen UI (e.g. SubViewport-backed displays where appropriate).
- Start with inexpensive underwater fog, lighting and visibility techniques, then profile before adding heavier shaders or volumetrics.

### Suggested development order

**Milestone 1 — Playable vehicle and cockpit prototype**
- Create a Godot project and an isolated underwater test scene.
- Block out the selected 07 cockpit with primitives or simple meshes.
- Implement first-person look, movement, depth and basic buoyancy.
- Implement underwater fog, lighting and a simple seafloor.
- Wire functional depth, power, hull, sonar and light controls.
- Add keyboard shortcuts and clickable physical controls.
- Establish a simple camera/photograph interaction.
- Verify that the cockpit feels good to pilot before adding content.

**Milestone 2 — Surface ship and expedition loop**
- Third-person drivable research ship and basic ocean surface.
- Launch, dive, return and recover with shared persistent vehicle state.
- Minimal communications UI, one contract, one discovery, one reward.
- Basic save/load and a test upgrade.

**Milestone 3 — World generation**
- Prototype 2 × 2 km seeded streamed terrain.
- Validate chunk seams, collision, loading stutters and memory/frame time.
- Add a cave with seamless entrance and persistent generated geometry.
- Increase scale gradually (e.g. 10 × 10 km, then 20–50 km) only after measurements.
- Implement charting, landmarks, biomes, coastlines and points of interest.
- Test a long-distance surface route and repeatable return to a discovered cave.

**Milestone 4 — Atmosphere, ecology and investigation**
- A small set of recognizable creatures with simple believable AI.
- Sonar, passive listening, rare environmental events and danger cues.
- A handcrafted wreck and a lost-civilization discovery.
- Communication threads, evidence database and first interconnected story arc.
- Start integrating audio, keeping tension driven by the world rather than constant scares.

**Milestone 5 — Progression and content**
- Engineer hiring, repairs, equipment purchase, additional contracts and crew if useful.
- More caves, biomes, shipwrecks, story sites and creature types.
- Iterate on economy, vehicle upgrades, navigation and travel pacing.
- Expand toward the 100 × 100 km target only if measured performance and content quality justify it.

### Initial vertical slice acceptance criteria

The player can control a research ship, arrive at a target, launch a submarine, look through cockpit 07, interact with meaningful controls, explore a dark seafloor and a cave or wreck, record a discovery, return to the ship, read an associated message, get paid and save progress. It should feel atmospheric and satisfying without human character animation or crafting.

## 10. Non-goals and open decisions

- No traditional survival-crafting grind, explorable-city requirement or animated human characters in the initial scope.
- No requirement for combat, multiplayer, destructible terrain or a fully simulated global ocean.
- Exact geography and map size, reality level of the deepest trenches, story canon, player/crew identities, economy, fail states, vehicle designs and final art palette remain open.
- Decide during prototyping how much simulation is genuinely fun versus tedious (fuel, oxygen, pressure, maintenance, travel duration).
- Concept images are visual references, not finished game assets or engineering schematics. Image assets are not included in this initial text-only commit.
- This roadmap is intentionally ambitious; prioritize a small, complete expedition before expanding world content.
