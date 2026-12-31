"""Repair texture bindings on the existing coral manager, without replacing it."""
from pathlib import Path
import sys
import unreal

PROJECT=Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
sys.path.insert(0,str(PROJECT/"Tools"/"UE5"))
from setup_coral import SPECIES,TAG
from coral_materials import source_for,make_material,bind_material
from setup_phase3_seabed import MAP

def repair():
    world=unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0]!=MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play.")
    actors=unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    managers=[a for a in actors if TAG in [str(t) for t in a.tags]]
    if len(managers)!=1:
        raise RuntimeError("Expected one installed coral manager; run setup_coral.py first.")
    meshes=managers[0].get_editor_property("coral_meshes")
    if len(meshes)<len(SPECIES):
        raise RuntimeError("Coral mesh array incomplete; run setup_coral.py first.")
    raw=PROJECT/"RawAssets"/"Models"/"Reef"
    pending=[]
    # Create and validate all ten shader graphs before changing the mesh slots.
    for index,(name,phrase) in enumerate(SPECIES):
        mesh=meshes[index]
        if not isinstance(mesh,unreal.StaticMesh):
            raise RuntimeError("No mesh assigned to "+name)
        obj=source_for(raw,phrase)
        pending.append((mesh,make_material(name,obj)))
    for mesh,mat in pending:
        bind_material(mesh,mat)
    unreal.log("[CoralTexture] Repaired all ten textured species. Existing placements, LODs and manager unchanged. Start Play after shaders finish compiling.")

if __name__=="__main__":
    repair()
