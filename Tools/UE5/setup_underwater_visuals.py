"""Phase 5.6: repair fish and extend coral visibility in the existing level."""
from pathlib import Path
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import MAP
from coral_materials import enable_distance_fade
from fish_sources import NAMES
from fish_visuals import material_for
from water_optics import create as create_water_optics

def install():
    world=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    def tagged(tag):
        matches=[a for a in actors if tag in [str(t) for t in a.tags]]
        if len(matches)!=1:
            raise RuntimeError("Expected one existing "+tag+" manager.")
        return matches[0]
    life=tagged("BeneathShelfLife")
    coral=tagged("BeneathCoralColonies")
    fish=list(life.get_editor_property("fish_meshes"))
    if len(fish)<len(NAMES) or any(not m for m in fish[:len(NAMES)]):
        raise RuntimeError("Fish meshes missing; run setup_phase4_life.py first.")
    raw=PROJECT/"RawAssets"/"Models"/"Fish"
    folder=PROJECT/"Saved"/"FishSwimBuild"
    create_water_optics()
    for index,name in enumerate(NAMES):
        material_for(name,fish[index],raw/(name+".glb"),folder,index)
    # Only the explicit textured coral materials, not unrelated optional props.
    seen=set()
    for mesh in list(coral.get_editor_property("coral_meshes"))[:10]:
        if not mesh: continue
        for i in range(len(mesh.get_editor_property("static_materials"))):
            mat=mesh.get_material(i)
            if not isinstance(mat,unreal.Material) or not mat.get_path_name().startswith("/Game/Assets/CoralColonies/ExplicitMaterials/"):
                unreal.log_warning("[UnderwaterVisuals] Coral not explicitly textured: "+mesh.get_name())
                continue
            if mat.get_path_name() not in seen:
                if not mat.get_editor_property("dither_opacity_mask"):
                    enable_distance_fade(mat)
                seen.add(mat.get_path_name())
    coral.set_editor_property("cull_distance_cm",22000)
    life.set_editor_property("ray_strength",.18)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Level save failed; save manually.")
    unreal.log("[UnderwaterVisuals] Eight fish updated, "+str(len(seen))+" coral shaders, 220m draw distance, camera depth optics saved. Wait for shader compilation before Play.")

if __name__=="__main__":
    install()
