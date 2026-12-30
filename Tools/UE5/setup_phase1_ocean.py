r"""
Beneath the Silence — UE 5.9 Phase 1 Automated Level & Asset Builder
====================================================================
Run inside Unreal Engine 5.9 Editor via Tools -> Execute Python Script...
or in Output Log (keep dropdown on Cmd):
    py "C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase1_ocean.py"

What this script does automatically:
  1. Imports RawAssets/Models/Ship/the_savvy_research.glb -> /Game/Assets/Ship (enables Nanite)
  2. Imports RawAssets/Audio/Ship/ship_diesel_idle_loop.wav & underwater ambience -> /Game/Assets/Audio
  3. Builds & saves /Game/Maps/L_OceanShowcase with:
       - DirectionalLight (Sun) + SkyAtmosphere + VolumetricCloud + Real-Time SkyLight
       - ExponentialHeightFog (Volumetric sea haze tuned for mid-tier GPU)
       - Unbound PostProcessVolume (Lumen GI/Reflections + Filmic ACES clamping)
       - Deep seafloor optical backdrop (-120 m) so SingleLayerWater absorption looks rich
       - UE 5.9 WaterZone + WaterBodyOcean (spectral Gerstner waves)
       - R/V Savvy (C++ AResearchShip) floating on the waves with mesh & diesel loop wired
  4. Sets /Game/Maps/L_OceanShowcase as Editor & Game Default Map.
"""

import os
import unreal


PROJECT_DIR = unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir())
MAP_PATH = "/Game/Maps/L_OceanShowcase"


def log(msg: str) -> None:
    unreal.log(f"[BeneathPhase1] {msg}")


def warn(msg: str) -> None:
    unreal.log_warning(f"[BeneathPhase1] {msg}")


def try_set_prop(obj, prop_name: str, value) -> bool:
    if obj is None:
        return False
    try:
        obj.set_editor_property(prop_name, value)
        return True
    except Exception:
        return False


def import_file(rel_source_path: str, dest_content_path: str) -> list:
    full_path = os.path.normpath(os.path.join(PROJECT_DIR, rel_source_path))
    if not os.path.isfile(full_path):
        warn(f"Missing raw asset: {full_path}")
        return []

    task = unreal.AssetImportTask()
    task.filename = full_path
    task.destination_path = dest_content_path
    task.automated = True
    task.replace_existing = True
    task.save = True

    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    asset_tools.import_asset_tasks([task])

    imported = list(task.imported_object_paths) if task.imported_object_paths else []
    log(f"Imported {rel_source_path} -> {dest_content_path} ({len(imported)} asset(s))")
    return imported


def find_primary_static_mesh(content_folder: str):
    asset_paths = unreal.EditorAssetLibrary.list_assets(content_folder, recursive=True, include_folder=False)
    best_mesh = None
    best_volume = -1.0

    for path in asset_paths:
        asset = unreal.EditorAssetLibrary.load_asset(path)
        if isinstance(asset, unreal.StaticMesh):
            try:
                bounds = asset.get_bounding_box()
                size = bounds.max - bounds.min
                vol = abs(size.x * size.y * size.z)
            except Exception:
                vol = 0.0
            if vol > best_volume:
                best_volume = vol
                best_mesh = asset

    return best_mesh


def enable_nanite_on_mesh(static_mesh) -> None:
    if static_mesh is None:
        return
    try:
        nanite_settings = static_mesh.get_editor_property("nanite_settings")
        nanite_settings.set_editor_property("enabled", True)
        static_mesh.set_editor_property("nanite_settings", nanite_settings)
        unreal.EditorAssetLibrary.save_loaded_asset(static_mesh)
        log(f"Enabled Nanite on {static_mesh.get_path_name()}")
    except Exception as exc:
        warn(f"Could not toggle Nanite automatically on {static_mesh.get_name()}: {exc}")


def find_sound_wave(content_folder: str, name_hint: str):
    asset_paths = unreal.EditorAssetLibrary.list_assets(content_folder, recursive=True, include_folder=False)
    for path in asset_paths:
        if name_hint.lower() in path.lower():
            asset = unreal.EditorAssetLibrary.load_asset(path)
            if isinstance(asset, unreal.SoundBase):
                try_set_prop(asset, "looping", True)
                unreal.EditorAssetLibrary.save_loaded_asset(asset)
                return asset
    return None


def configure_water_ocean(actor_sub):
    water_zone_cls = getattr(unreal, "WaterZone", None)
    ocean_cls = getattr(unreal, "WaterBodyOcean", None)

    if ocean_cls is None:
        warn("WaterBodyOcean class not found — make sure the 'Water' plugin is enabled in Edit -> Plugins.")
        return None

    # Spawn a wide WaterZone covering 20 km x 20 km around the research ship
    if water_zone_cls is not None:
        zone = actor_sub.spawn_actor_from_class(water_zone_cls, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
        if zone:
            zone.set_actor_label("OceanWaterZone")
            try_set_prop(zone, "zone_extent", unreal.Vector2D(2000000.0, 2000000.0))
            try_set_prop(zone, "b_half_resolution", False)
            log("Spawned OceanWaterZone (20 km x 20 km)")

    # Offset WaterBodyOcean's default island spline center 3 km away so (0,0,0) is pure deep open ocean
    ocean = actor_sub.spawn_actor_from_class(ocean_cls, unreal.Vector(300000.0, 300000.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if ocean is None:
        warn("Failed to spawn WaterBodyOcean.")
        return None

    ocean.set_actor_label("MainOcean")
    water_comp = None
    try:
        water_comp = ocean.get_water_body_component()
    except Exception:
        water_comp = ocean.get_component_by_class(unreal.WaterBodyComponent) if hasattr(unreal, "WaterBodyComponent") else None

    if water_comp:
        # Decouple from Landscape so pure open-ocean works immediately without a terrain heightmap
        try_set_prop(water_comp, "b_affects_landscape", False)
        try_set_prop(water_comp, "affects_landscape", False)
        try_set_prop(water_comp, "ocean_extents", unreal.Vector2D(1500000.0, 1500000.0))
        try_set_prop(water_comp, "channel_depth", 12000.0)
        try_set_prop(water_comp, "target_wave_mask_depth", 2048.0)

        # Assign Epic's built-in Ocean material & Gerstner waves asset if present in Engine /Water content
        ocean_mat_candidates = [
            "/Water/Materials/Water_Material_Ocean.Water_Material_Ocean",
            "/Water/Materials/Water_Material.Water_Material",
        ]
        for mat_path in ocean_mat_candidates:
            mat = unreal.EditorAssetLibrary.load_asset(mat_path)
            if mat:
                if try_set_prop(water_comp, "water_material", mat):
                    log(f"Assigned Ocean Material: {mat_path}")
                    break

        wave_candidates = [
            "/Water/Waves/WaterWaves_Ocean.WaterWaves_Ocean",
            "/Water/Waves/WaterWaves_Gerstner.WaterWaves_Gerstner",
        ]
        for wave_path in wave_candidates:
            wave_asset = unreal.EditorAssetLibrary.load_asset(wave_path)
            if wave_asset:
                if try_set_prop(ocean, "water_waves", wave_asset) or try_set_prop(water_comp, "water_waves", wave_asset):
                    log(f"Assigned Ocean Waves Asset: {wave_path}")
                    break

    log("Spawned UE5 WaterBodyOcean (MainOcean)")
    return ocean


def build_ocean_level():
    log("=== Starting Beneath the Silence Phase 1 Setup (UE 5.9) ===")

    # 1. Import Phase 1 Ship + Audio assets
    import_file("RawAssets/Models/Ship/the_savvy_research.glb", "/Game/Assets/Ship")
    import_file("RawAssets/Audio/Ship/ship_diesel_idle_loop.wav", "/Game/Assets/Audio/Ship")
    import_file("RawAssets/Audio/Abyss/underwater_ambience_loop.wav", "/Game/Assets/Audio/Abyss")

    ship_mesh = find_primary_static_mesh("/Game/Assets/Ship")
    if ship_mesh:
        enable_nanite_on_mesh(ship_mesh)
        bounds = ship_mesh.get_bounding_box()
        size = bounds.max - bounds.min
        log(
            f"Ship StaticMesh '{ship_mesh.get_name()}' bounds: "
            f"L={size.x/100.0:.2f}m W={size.y/100.0:.2f}m H={size.z/100.0:.2f}m "
            f"(minZ={bounds.min.z:.1f}cm, maxZ={bounds.max.z:.1f}cm)"
        )
    else:
        warn("Ship StaticMesh was not found in /Game/Assets/Ship — you can drag RawAssets/Models/Ship/the_savvy_research.glb into Content Browser manually.")

    diesel_sound = find_sound_wave("/Game/Assets/Audio/Ship", "diesel")

    # 2. Create fresh map
    level_sub = unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    actor_sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)

    if not level_sub.new_level(MAP_PATH):
        warn(f"new_level({MAP_PATH}) returned False; continuing in current level.")

    # 3. Sun DirectionalLight
    sun = actor_sub.spawn_actor_from_class(unreal.DirectionalLight, unreal.Vector(0.0, 0.0, 1200.0), unreal.Rotator(-22.0, -50.0, 0.0))
    if sun:
        sun.set_actor_label("SunLight")
        lc = sun.light_component
        lc.set_mobility(unreal.ComponentMobility.MOVABLE)
        lc.set_intensity(9.5)
        lc.set_light_color(unreal.LinearColor(1.0, 0.91, 0.78, 1.0))
        try_set_prop(lc, "atmosphere_sun_light", True)
        try_set_prop(lc, "cast_shadows_on_clouds", True)
        try_set_prop(lc, "cast_shadows_on_atmosphere", True)
        try_set_prop(lc, "cast_cloud_shadows", True)
        try_set_prop(lc, "volumetric_scattering_intensity", 1.35)

    # 4. Physical SkyAtmosphere
    sky_atmo = actor_sub.spawn_actor_from_class(unreal.SkyAtmosphere, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if sky_atmo:
        sky_atmo.set_actor_label("OceanSkyAtmosphere")

    # 5. Real-Time SkyLight (drives crisp sky & cloud reflections on ocean waves)
    sky_light = actor_sub.spawn_actor_from_class(unreal.SkyLight, unreal.Vector(0.0, 0.0, 800.0), unreal.Rotator(0.0, 0.0, 0.0))
    if sky_light:
        sky_light.set_actor_label("OceanSkyLight")
        slc = sky_light.light_component
        slc.set_mobility(unreal.ComponentMobility.MOVABLE)
        try_set_prop(slc, "real_time_capture", True)
        try_set_prop(slc, "intensity", 1.0)

    # 6. Volumetric Clouds
    clouds = actor_sub.spawn_actor_from_class(unreal.VolumetricCloud, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if clouds:
        clouds.set_actor_label("OceanVolumetricClouds")

    # 7. ExponentialHeightFog with Volumetric Sea Haze
    fog = actor_sub.spawn_actor_from_class(unreal.ExponentialHeightFog, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if fog:
        fog.set_actor_label("OceanAtmosphericFog")
        fc = fog.component
        try_set_prop(fc, "fog_density", 0.007)
        try_set_prop(fc, "fog_height_falloff", 0.14)
        try_set_prop(fc, "fog_inscattering_color", unreal.LinearColor(0.42, 0.55, 0.66, 1.0))
        try_set_prop(fc, "enable_volumetric_fog", True)
        try_set_prop(fc, "volumetric_fog_scattering_distribution", 0.45)
        try_set_prop(fc, "volumetric_fog_extinction_scale", 0.85)
        try_set_prop(fc, "volumetric_fog_distance", 12000.0)

    # 8. Unbound PostProcessVolume (ACES filmic exposure + subtle maritime bloom)
    ppv = actor_sub.spawn_actor_from_class(unreal.PostProcessVolume, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if ppv:
        ppv.set_actor_label("OceanPostProcess")
        try_set_prop(ppv, "unbound", True)
        settings = ppv.get_editor_property("settings")
        try_set_prop(settings, "override_auto_exposure_min_brightness", True)
        try_set_prop(settings, "auto_exposure_min_brightness", 0.25)
        try_set_prop(settings, "override_auto_exposure_max_brightness", True)
        try_set_prop(settings, "auto_exposure_max_brightness", 2.4)
        try_set_prop(settings, "override_bloom_intensity", True)
        try_set_prop(settings, "bloom_intensity", 0.42)
        try_set_prop(ppv, "settings", settings)

    # 9. Deep Seafloor Optical Backdrop (-120 m) so SingleLayerWater depth absorption renders rich ocean blue
    seafloor_plane_mesh = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/Plane.Plane")
    if seafloor_plane_mesh:
        floor_actor = actor_sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0.0, 0.0, -12000.0), unreal.Rotator(0.0, 0.0, 0.0))
        if floor_actor:
            floor_actor.set_actor_label("DeepSeafloorBackdrop")
            smc = floor_actor.static_mesh_component
            smc.set_static_mesh(seafloor_plane_mesh)
            floor_actor.set_actor_scale3d(unreal.Vector(12000.0, 12000.0, 1.0))
            dark_mat = unreal.EditorAssetLibrary.load_asset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial")
            if dark_mat:
                smc.set_material(0, dark_mat)

    # 10. UE 5.9 WaterZone + WaterBodyOcean
    configure_water_ocean(actor_sub)

    # 11. Spawn C++ R/V Savvy Pawn
    ship_class = unreal.load_class(None, "/Script/BeneathTheSilence.ResearchShip")
    if ship_class:
        ship = actor_sub.spawn_actor_from_class(ship_class, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
        if ship:
            ship.set_actor_label("RV_Savvy")
            if ship_mesh:
                ship.set_ship_static_mesh(ship_mesh)
                # Auto-calibrate waterline offset if mesh pivot sits at bottom instead of center
                bounds = ship_mesh.get_bounding_box()
                if bounds.min.z > -100.0:
                    # Pivot is near keel; sink by ~3.35 m so waterline sits naturally along the hull
                    try_set_prop(ship, "waterline_offset_cm", -335.0)
                else:
                    try_set_prop(ship, "waterline_offset_cm", 265.0)
            if diesel_sound:
                ship.set_diesel_loop_sound(diesel_sound)
            log("Spawned R/V Savvy (AResearchShip) with mesh & diesel audio wired!")
    else:
        warn("Could not find C++ class /Script/BeneathTheSilence.ResearchShip — make sure the C++ project compiled first!")

    # 12. Set WorldSettings GameMode override to ABeneathGameMode
    world = None
    try:
        unreal_editor_sub = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
        world = unreal_editor_sub.get_editor_world()
    except Exception:
        world = unreal.EditorLevelLibrary.get_editor_world()
    if world:
        gm_class = unreal.load_class(None, "/Script/BeneathTheSilence.BeneathGameMode")
        if gm_class:
            try_set_prop(world.get_world_settings(), "default_game_mode", gm_class)
            log("Assigned ABeneathGameMode as Level GameMode Override.")

    # 13. Save level and register as Editor Startup Map
    level_sub.save_current_level()
    try:
        maps_settings = unreal.get_default_object(unreal.GameMapsSettings)
        try_set_prop(maps_settings, "editor_startup_map", unreal.SoftObjectPath(f"{MAP_PATH}.L_OceanShowcase"))
        try_set_prop(maps_settings, "game_default_map", unreal.SoftObjectPath(f"{MAP_PATH}.L_OceanShowcase"))
        maps_settings.save_config()
    except Exception as exc:
        warn(f"Could not save EditorStartupMap automatically: {exc}")

    summary = (
        f"Phase 1 Ocean Level Ready!\n\n"
        f"Map saved: {MAP_PATH}\n"
        f"Ship Mesh: {ship_mesh.get_name() if ship_mesh else 'Not imported (check Output Log)'}\n"
        f"Diesel Audio: {diesel_sound.get_name() if diesel_sound else 'Not imported (check Output Log)'}\n\n"
        f"Press Alt + P (Play) to pilot R/V Savvy!"
    )
    log("=== Phase 1 Setup Complete! Press Alt+P (Play) to pilot R/V Savvy on the Unreal 5.9 Ocean! ===")
    try:
        unreal.EditorDialog.show_message("Beneath the Silence — Phase 1 Ready", summary, unreal.AppMsgType.OK)
    except Exception:
        pass


if __name__ == "__main__":
    build_ocean_level()
