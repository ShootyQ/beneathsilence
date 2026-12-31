"""Run in Unreal outside Play. Only the six reef species are replaced."""
from pathlib import Path
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import import_asset, MAP
from fish_sources import NAMES, outward_copy
from fish_visuals import material_for

def repair():
    editor=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world=editor.get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP or editor.get_game_world():
        raise RuntimeError("Open L_OceanShowcase and stop Play first.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    managers=[a for a in actors if "BeneathShelfLife" in map(str,a.tags)]
    if len(managers)!=1:
        raise RuntimeError("Expected one shelf life manager. Check setup_phase4_life.py.")
    life=managers[0]
    fish=list(life.get_editor_property("fish_meshes"))
    fallback=list(life.get_editor_property("fish_color_fallbacks"))
    if len(fish)<len(NAMES):
        raise RuntimeError("Missing schools. Run setup_phase4_life.py.")
    while len(fallback)<len(fish):
        fallback.append(None)
    folder=PROJECT/"Saved"/"FishSwimBuild"
    for i,name in enumerate(NAMES[:6]):
        source=PROJECT/"RawAssets"/"Models"/"Fish"/(name+".glb")
        mesh=import_asset(outward_copy(source,folder),"/Game/Assets/ShelfLife/Fish584/"+name,unreal.StaticMesh)
        swim=material_for(name,mesh,source,folder,i)
        fallback[i]=material_for(name,mesh,source,folder,i,animate=False,assign=False)
        if mesh.get_material(0)!=swim or not swim.get_name().endswith("Swim584"):
            raise RuntimeError("Unexpected swim material. Restart Unreal and rerun repair.")
        fish[i]=mesh
        unreal.log("[Fish584] "+mesh.get_path_name()+" -> "+swim.get_name())
    life.set_editor_property("fish_meshes",fish)
    life.set_editor_property("fish_color_fallbacks",fallback)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")
    unreal.log("[Fish584] Six reef meshes replaced. Wait for shaders before Play.")

if __name__=="__main__":
    repair()
