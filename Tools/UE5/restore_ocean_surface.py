"""Restore MainOcean's original UE 5.9 Water_Material_Ocean surface.

Run inside Unreal Engine 5.9 Editor (outside Play) via:
    Tools -> Execute Python Script... -> Tools/UE5/restore_ocean_surface.py

Why:
  Switching WaterBodyOcean's SingleLayerWater material to BLEND_MASKED causes
  UE 5.9's WaterMesh surface to disappear while the Gerstner wave solver keeps
  running. This restores MainOcean back to Epic's original Water_Material_Ocean,
  removes the broken masked copies under /Game/Assets/Ocean/, and saves
  L_OceanShowcase.
"""
import unreal

MAP = "/Game/Maps/L_OceanShowcase"
BROKEN_ASSETS = [
    "/Game/Assets/Ocean/MI_OceanWater_SubMasked",
    "/Game/Assets/Ocean/M_OceanWater_SubMasked",
]
ENGINE_OCEAN_MATERIALS = [
    "/Water/Materials/Water_Material_Ocean.Water_Material_Ocean",
    "/Water/Materials/Water_Material.Water_Material",
]


def log(msg):
    unreal.log("[RestoreOcean] " + str(msg))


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

    ocean_actor, water_comp = find_main_ocean()

    engine_mat = None
    for path in ENGINE_OCEAN_MATERIALS:
        loaded = unreal.EditorAssetLibrary.load_asset(path)
        if loaded:
            engine_mat = loaded
            log("Loaded original ocean material: " + path)
            break
    if not engine_mat:
        raise RuntimeError("Could not load /Water/Materials/Water_Material_Ocean.")

    ocean_actor.modify()
    water_comp.modify()
    water_comp.set_editor_property("water_material", engine_mat)
    # Also ensure the ocean actor & component are visible and unhidden.
    try:
        ocean_actor.set_is_temporarily_hidden_in_editor(False)
        ocean_actor.set_actor_hidden_in_game(False)
    except Exception:
        pass
    try:
        water_comp.set_visibility(True, True)
    except Exception:
        pass

    # Nudge WaterZone / WaterMesh actors in the level to refresh their render state immediately.
    actors = unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    for actor in actors:
        if "WaterZone" in actor.get_class().get_name():
            try:
                actor.modify()
                if hasattr(actor, "mark_for_rebuild"):
                    actor.mark_for_rebuild(0xFF)
            except Exception:
                pass

    # Clean up the broken masked ocean copies so nothing can accidentally reference them.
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
                log("Removed broken masked ocean copy: " + asset_path)

    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")

    log("DONE! MainOcean restored to " + engine_mat.get_path_name() + " and L_OceanShowcase saved.")


if __name__ == "__main__":
    restore()
