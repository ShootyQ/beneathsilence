"""In-place Phase 5.5 polish. No terrain regeneration, source models untouched."""
from pathlib import Path
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import MAP,TAG
from setup_phase3_lighting import create_shelf_material
from natural_sand import make_maps

def make_marine_snow():
    folder="/Game/Assets/ShelfLife/Lighting"
    name="M_MarineSnow"
    assets=unreal.EditorAssetLibrary
    path=folder+"/"+name
    mat=assets.load_asset(path) if assets.does_asset_exist(path) else unreal.AssetToolsHelpers.get_asset_tools().create_asset(name,folder,unreal.Material,unreal.MaterialFactoryNew())
    if not mat:
        raise RuntimeError("Could not create marine snow material.")
    mat.set_editor_property("shading_model",unreal.MaterialShadingModel.MSM_DEFAULT_LIT)
    mat.set_editor_property("used_with_instanced_static_meshes",True)
    edit=unreal.MaterialEditingLibrary
    edit.delete_all_material_expressions(mat)
    color=edit.create_material_expression(mat,unreal.MaterialExpressionConstant3Vector,-300,0)
    color.set_editor_property("constant",unreal.LinearColor(.32,.44,.41,1))
    if not edit.connect_material_property(color,"",unreal.MaterialProperty.MP_BASE_COLOR):
        raise RuntimeError("Could not wire marine snow material.")
    edit.recompile_material(mat)
    if not assets.save_loaded_asset(mat):
        raise RuntimeError("Could not save marine snow material.")

def install():
    world=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    floors=[a for a in actors if TAG in [str(t) for t in a.tags]]
    managers=[a for a in actors if "BeneathCoralColonies" in [str(t) for t in a.tags]]
    if not floors or len(managers)!=1:
        raise RuntimeError("Install the archipelago and coral before this polish.")
    if not any("BeneathShelfLife" in [str(t) for t in a.tags]):
        unreal.log_warning("[ReefImmersion] No fish manager; run setup_phase4_life.py to enable fish.")
    folder=PROJECT/"Saved"/"NaturalSandBuild"
    make_maps(folder)
    material=create_shelf_material(folder,name="M_Archipelago_NaturalSand",archipelago=True,natural=True)
    make_marine_snow()
    for actor in floors:
        actor.static_mesh_component.set_material(0,material)
    manager=managers[0]
    # If the previous installer detected failed LOD generation, remain cautious.
    # Inspect imported mesh LODs so repeated invocations do not unexpectedly raise the budget.
    editor=unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
    meshes=list(manager.get_editor_property("coral_meshes"))[:10]
    reliable=True
    for mesh in meshes:
        if mesh and editor.get_lod_count(mesh)<2:
            reliable=False
    budget=11000 if reliable else 5500
    manager.set_editor_property("max_instances",budget)
    manager.set_editor_property("colony_density",1.35)
    manager.set_editor_property("cull_distance_cm",22000)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Level save failed; save manually.")
    unreal.log("[ReefImmersion] Sand refreshed on "+str(len(floors))+" existing tiles; coral budget "+str(budget)+". Play after shaders compile.")

if __name__=="__main__":
    install()
