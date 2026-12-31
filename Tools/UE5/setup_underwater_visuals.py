"""Phase 5.8.3: install shared caustics and tropical visuals in the existing level."""
from pathlib import Path
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_phase3_seabed import MAP,TAG
from setup_phase3_lighting import create_shelf_material
from natural_sand import make_maps
from coral_materials import enable_distance_fade
from fish_sources import NAMES
from fish_visuals import material_for
from water_optics import create as create_water_optics
from setup_phase4_life import sun_material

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
    optics=create_water_optics()
    rays=sun_material(folder)
    if optics.get_name()!="M_ShelfOptics583" or rays.get_name()!="M_ShelfRays583":
        raise RuntimeError("Old lighting modules loaded. Restart Unreal and rerun setup_underwater_visuals.py.")
    sand_folder=PROJECT/"Saved"/"NaturalSandBuild"
    if not all((sand_folder/n).is_file() for n in ("natural_sand_color.png","natural_sand_normal.png")):
        make_maps(sand_folder)
    sand=create_shelf_material(sand_folder,name="M_Archipelago_SharedSunSand",archipelago=True,natural=True,shared_caustics=True)
    for floor in actors:
        if TAG in [str(t) for t in floor.tags]:
            floor.static_mesh_component.set_material(0,sand)
    fallbacks=[]
    for index,name in enumerate(NAMES):
        material_for(name,fish[index],raw/(name+".glb"),folder,index)
        fallbacks.append(material_for(name,fish[index],raw/(name+".glb"),folder,index,animate=False,assign=False))
    life.set_editor_property("fish_color_fallbacks",fallbacks)
    life.set_editor_property("use_gpu_fish_bend",True)
    life.set_editor_property("sun_ray_material",rays)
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
    life.set_editor_property("ray_strength",.34)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Level save failed; save manually.")
    unreal.log("[BTS583] M_ShelfOptics583 and M_ShelfRays583 installed. Shared caustics, tropical optics, sands, sun shafts and eight fish updated, "+str(len(seen))+" coral shaders, 220m draw distance, camera depth optics saved. Wait for shader compilation before Play.")

if __name__=="__main__":
    install()
