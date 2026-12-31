"""Import the rigged mgladon.glb and install one harmless roaming shark."""
from pathlib import Path
import json
import struct
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
DEST = "/Game/Assets/Wildlife/Megalodon"
TAG = "BeneathMegalodon"
MAP = "/Game/Maps/L_OceanShowcase"

def install():
    world = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    if not world or world.get_path_name().split(".")[0] != MAP:
        raise RuntimeError("Open L_OceanShowcase outside Play first.")
    source = PROJECT / "mgladon.glb"
    if not source.is_file():
        raise RuntimeError("Missing root mgladon.glb; pull main-unrealengine.")
    # Log original skin/clip metadata without loading its binary texture data.
    with source.open("rb") as file:
        magic, version, size = struct.unpack("<4sII", file.read(12))
        length, kind = struct.unpack("<I4s",file.read(8))
        if magic != b"glTF" or version != 2 or kind != b"JSON" or length > size - 20:
            raise RuntimeError("Not a valid GLB v2.")
        gltf = json.loads(file.read(length))
    unreal.log("[Megalodon] Source: %d skins, clips: %s" % (
        len(gltf.get("skins",[])), [a.get("name","unnamed") for a in gltf.get("animations",[])]))
    if not gltf.get("skins"):
        raise RuntimeError("This GLB does not contain a skin/rig. Export the rigged version from Meshy.")
    task = unreal.AssetImportTask()
    task.filename = str(source)
    task.destination_path = DEST
    task.automated = True
    task.replace_existing = True
    task.save = True
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks([task])
    paths = set(str(p) for p in task.imported_object_paths)
    # Interchange can omit secondary animation assets from the task result.
    paths.update(unreal.EditorAssetLibrary.list_assets(DEST, recursive=True, include_folder=False))
    imports = [unreal.EditorAssetLibrary.load_asset(p) for p in sorted(paths)]
    meshes = [a for a in imports if isinstance(a,unreal.SkeletalMesh)]
    if not meshes:
        raise RuntimeError("GLB import returned no SkeletalMesh. Check Interchange import settings and import the rig as skeletal, not static.")
    mesh = meshes[0]
    if len(meshes) != 1:
        raise RuntimeError("Multiple skeletal meshes imported; choose/combine the shark mesh before installing.")
    skeleton = mesh.get_editor_property("skeleton")
    clips = [a for a in imports if isinstance(a,unreal.AnimSequence) and a.get_editor_property("skeleton") == skeleton]
    swim = next((a for a in clips if "swim" in a.get_name().lower()),None)
    if swim is None and len(clips)==1:
        swim = clips[0]
    cls = unreal.load_class(None,"/Script/BeneathTheSilence.MegalodonRoamer")
    if not cls:
        raise RuntimeError("MegalodonRoamer class missing; close Unreal, rebuild C++, restart.")
    actor_sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    previous = [a for a in actor_sub.get_all_level_actors() if TAG in [str(t) for t in a.tags]]
    actor = actor_sub.spawn_actor_from_class(cls,unreal.Vector(0,0,0),unreal.Rotator(0,0,0))
    if not actor:
        raise RuntimeError("Could not spawn Megalodon.")
    try:
        actor.set_actor_label("Megalodon - Peaceful Roamer")
        actor.set_editor_property("tags",[TAG])
        actor.set_editor_property("shark_mesh",mesh)
        actor.set_editor_property("swim_animation",swim)
        for asset in [mesh,skeleton]+clips:
            if asset:
                unreal.EditorAssetLibrary.save_loaded_asset(asset)
    except Exception:
        actor_sub.destroy_actor(actor)
        raise
    for old in previous:
        actor_sub.destroy_actor(old)
    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Map save failed; save manually.")
    unreal.log("[Megalodon] Installed %s; animation: %s. Play to see it swimming." % (mesh.get_name(),swim.get_name() if swim else "procedural tail"))

if __name__ == "__main__":
    install()
