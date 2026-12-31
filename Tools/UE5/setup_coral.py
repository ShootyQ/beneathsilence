"""Install the new textured reef species and one instanced colony manager."""
from pathlib import Path
import sys
import unreal
PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from reef_obj import convert
from setup_phase3_seabed import import_asset, MAP
DEST="/Game/Assets/CoralColonies"
TAG="BeneathCoralColonies"
# Order corresponds to in-game species sizes, not arbitrary directory order.
SPECIES=[
 ("blossom_reef_rock","Blossom_Reef_Rock"),("bubble_coral","Blushing_Bubble_Coral"),
 ("pink_coral","Blushing_Coral_Bloom"),("sea_fan","Crimson_Sea_Fan"),
 ("crimson_sponge","Crimson_Sponge_Vase"),("golden_kelp","Golden_Kelp_Coral"),
 ("golden_tubes","Golden_Tube_Sponge_Cluster"),("maze_coral","Maze_Coral"),
 ("turquoise_coral","Turquoise_Coral_Bloom"),("violet_coral","Violet_Coral_Bloom")]
# Four small original props remain as accents if present.
EXTRAS=["plate_coral","sea_star","seagrass"]

def log(msg): unreal.log("[Coral] "+str(msg))

def lods(mesh,triangles):
    # Preserve full-detail source, use real reduced LODs at viewing distance.
    if triangles<2500: return
    try:
        editor=unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)
        settings=[unreal.StaticMeshReductionSettings(percent_triangles=p,screen_size=s)
                  for p,s in ((1.,1.),(.30,.20),(.10,.075),(.035,.027))]
        options=unreal.StaticMeshReductionOptions(auto_compute_lod_screen_size=False,reduction_settings=settings)
        result=editor.set_lods(mesh,options)
        if result<0: raise RuntimeError("LOD generation failed")
        log("LOD result for "+mesh.get_name()+": "+str(result))
    except Exception as exc:
        unreal.log_warning("[Coral] LOD reduction unavailable for "+mesh.get_name()+": "+str(exc))
        return False
    return True

def install():
    world=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    old=actors.get_all_level_actors()
    if not any("BeneathGeologySolid" in [str(t) for t in a.tags] for a in old):
        raise RuntimeError("Install Phase 5.3 geology before coral.")
    raw=PROJECT/"RawAssets"/"Models"/"Reef"
    work=PROJECT/"Saved"/"CoralBuild"
    cls=unreal.load_class(None,"/Script/BeneathTheSilence.CoralColonies")
    if not cls: raise RuntimeError("Rebuild the C++ editor target and restart Unreal first.")
    meshes=[]; performance_ok=True
    for name,phrase in SPECIES:
        matches=[p for p in raw.glob("*/**/*.obj") if phrase.lower() in p.stem.lower()]
        if len(matches)!=1:
            raise RuntimeError("Expected one textured OBJ for "+phrase+", found "+str(len(matches)))
        glb=work/(name+".glb")
        triangles,size=convert(matches[0],glb)
        mesh=import_asset(glb,DEST+"/"+name,unreal.StaticMesh)
        if not mesh.get_material(0):
            raise RuntimeError("No imported material for "+name)
        log("%s: %d triangles, source dimensions %s"%(name,triangles,size))
        if triangles>=2500 and not lods(mesh,triangles): performance_ok=False
        if not unreal.EditorAssetLibrary.save_loaded_asset(mesh):
            raise RuntimeError("Save failed: "+name)
        meshes.append(mesh)
    # Fixed slots, including absent extras, so the sizes remain predictable.
    for name in EXTRAS:
        path=raw/(name+".glb")
        meshes.append(import_asset(path,DEST+"/"+name,unreal.StaticMesh) if path.is_file() else None)
    new=actors.spawn_actor_from_class(cls,unreal.Vector(0,0,0),unreal.Rotator(0,0,0))
    if not new: raise RuntimeError("Could not create CoralColonies actor")
    try:
        new.set_actor_label("Coral - Dense Reef Colonies")
        new.set_editor_property("tags",[TAG])
        new.set_editor_property("coral_meshes",meshes)
        if not performance_ok:
            new.set_editor_property("max_instances",2200)
            unreal.log_warning("[Coral] Lower instance budget selected because some LODs failed.")
    except Exception:
        actors.destroy_actor(new);raise
    for a in old:
        if TAG in [str(t) for t in a.tags]: actors.destroy_actor(a)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Map save failed; save manually.")
    log("Installed ten textured models and one colony manager. Play to populate rocks.")

if __name__=="__main__":
    install()
