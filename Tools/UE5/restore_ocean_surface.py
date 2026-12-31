"""Cleanly rebuild OceanWaterZone + MainOcean in L_OceanShowcase.

Run inside Unreal Engine 5.9 Editor (outside Play) via:
    Tools -> Execute Python Script... -> Tools/UE5/restore_ocean_surface.py

Why:
  WaterBodyOcean's built-in UE 5.9 Water plugin material lives in Engine Plugin
  content (not indexed by EditorAssetLibrary), and is automatically assigned by
  WaterBodyOcean's CDO when spawned. Destroying the broken MI_OceanWater_SubMasked
  MainOcean + OceanWaterZone and spawning fresh ones restores Epic's exact native
  UE 5.9 ocean surface immediately without touching any ship, island, coral, or fish.
"""
import unreal

MAP = "/Game/Maps/L_OceanShowcase"
BROKEN_ASSETS = [
    "/Game/Assets/Ocean/MI_OceanWater_SubMasked",
    "/Game/Assets/Ocean/M_OceanWater_SubMasked",
]


def log(msg):
    unreal.log("[RestoreOcean] " + str(msg))


def warn(msg):
    unreal.log_warning("[RestoreOcean] " + str(msg))


def try_set_prop(obj, name, val):
    try:
        obj.set_editor_property(name, val)
        return True
    except Exception:
        return False


def find_main_ocean():
    actors = unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    for actor in actors:
        cls_name = actor.get_class().get_name()
        if "WaterBodyOcean" in cls_name or actor.get_actor_label() == "MainOcean":
            comp = None
            try:
                comp = actor.get_water_body_component()
            except Exception:
                pass
            if not comp and hasattr(unreal, "WaterBodyComponent"):
                comp = actor.get_component_by_class(unreal.WaterBodyComponent)
            if comp:
                return actor, comp
    raise RuntimeError("Could not find MainOcean (WaterBodyOcean) in L_OceanShowcase.")


def restore():
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    if not world or world.get_path_name().split(".")[0] != MAP or editor.get_game_world():
        raise RuntimeError("Open L_OceanShowcase outside Play first.")

    water_zone_cls = getattr(unreal, "WaterZone", None)
    ocean_cls = getattr(unreal, "WaterBodyOcean", None)
    if ocean_cls is None:
        raise RuntimeError("WaterBodyOcean class missing — ensure the Water plugin is enabled.")

    actor_sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    all_actors = list(actor_sub.get_all_level_actors())

    # 1. Collect stale WaterZone / WaterBodyOcean actors.
    old_oceans = []
    old_zones = []
    for actor in all_actors:
        cls_name = actor.get_class().get_name()
        label = actor.get_actor_label()
        if "WaterBodyOcean" in cls_name or label == "MainOcean":
            old_oceans.append(actor)
            try:
                comp = actor.get_water_body_component()
                mat = comp.get_editor_property("water_material") if comp else None
                log(f"BEFORE ocean '{label}' mat={mat.get_path_name() if mat else None}")
            except Exception:
                pass
        elif "WaterZone" in cls_name or label == "OceanWaterZone":
            old_zones.append(actor)
            log(f"BEFORE zone '{label}'")

    # 2. Destroy stale WaterBodyOcean and WaterZone actors.
    for a in old_oceans:
        log("Removing stale ocean actor: " + a.get_actor_label())
        actor_sub.destroy_actor(a)
    for a in old_zones:
        log("Removing stale water zone actor: " + a.get_actor_label())
        actor_sub.destroy_actor(a)

    # 3. Clean up broken masked ocean material copies if still on disk.
    assets = unreal.EditorAssetLibrary
    asset_editor = unreal.get_editor_subsystem(unreal.AssetEditorSubsystem)
    for asset_path in BROKEN_ASSETS:
        if assets.does_asset_exist(asset_path):
            obj = assets.load_asset(asset_path)
            if obj:
                try:
                    asset_editor.close_all_editors_for_asset(obj)
                except Exception:
                    pass
            if assets.delete_asset(asset_path):
                log("Deleted broken masked ocean copy: " + asset_path)

    # 4. Respawn fresh OceanWaterZone (20 km x 20 km) centered at origin.
    zone = None
    if water_zone_cls is not None:
        zone = actor_sub.spawn_actor_from_class(water_zone_cls, unreal.Vector(0.0, 0.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
        if zone:
            zone.set_actor_label("OceanWaterZone")
            try_set_prop(zone, "zone_extent", unreal.Vector2D(2000000.0, 2000000.0))
            try_set_prop(zone, "b_half_resolution", False)
            log("Spawned fresh OceanWaterZone (20 km x 20 km)")

    # 5. Respawn fresh MainOcean — inherits UE 5.9's native built-in WaterBodyOcean
    #    default material & Gerstner waves automatically from its CDO!
    ocean = actor_sub.spawn_actor_from_class(ocean_cls, unreal.Vector(300000.0, 300000.0, 0.0), unreal.Rotator(0.0, 0.0, 0.0))
    if not ocean:
        raise RuntimeError("Failed to respawn WaterBodyOcean!")
    ocean.set_actor_label("MainOcean")

    water_comp = None
    try:
        water_comp = ocean.get_water_body_component()
    except Exception:
        water_comp = ocean.get_component_by_class(unreal.WaterBodyComponent) if hasattr(unreal, "WaterBodyComponent") else None

    if not water_comp:
        raise RuntimeError("Respawned MainOcean has no WaterBodyComponent!")

    try_set_prop(water_comp, "b_affects_landscape", False)
    try_set_prop(water_comp, "affects_landscape", False)
    try_set_prop(water_comp, "ocean_extents", unreal.Vector2D(1500000.0, 1500000.0))
    try_set_prop(water_comp, "channel_depth", 12000.0)
    try_set_prop(water_comp, "target_wave_mask_depth", 2048.0)

    # Keep stock underwater post-process disabled (Phase 3.3 / 5.8.6 handles submarine optics).
    try:
        settings = water_comp.get_editor_property("underwater_post_process_settings")
        settings.set_editor_property("enabled", False)
        water_comp.set_editor_property("underwater_post_process_settings", settings)
    except Exception as exc:
        warn("Could not disable stock underwater post-process: " + str(exc))

    try:
        water_comp.on_update_body(True)
    except Exception:
        pass

    final_mat = water_comp.get_editor_property("water_material")
    log(f"AFTER MainOcean native CDO mat={final_mat.get_path_name() if final_mat else None}, loc={ocean.get_actor_location()}")

    level_sub = unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)
    if not level_sub.save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")

    # Reload L_OceanShowcase so UE 5.9 initializes WaterZone / WaterMesh tiles fresh.
    level_sub.load_level(MAP)
    log("DONE! Ocean surface restored, saved, and L_OceanShowcase reloaded. Press Play!")


if __name__ == "__main__":
    restore()
