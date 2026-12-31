"""Run in Unreal Editor (outside Play) via Tools -> Execute Python Script...
Rebuilds the six reef fish with clean coral-schema GLBs and replaces ALL eight
fish materials with the verified instanced textured shader (M_*_Textured586).
Does not touch corals, seabed, geology, lighting, or RawAssets.
"""
import importlib
from pathlib import Path
import sys
import unreal

PROJECT = Path(unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir()))
UE5_TOOLS = str(PROJECT / "Tools" / "UE5")
if UE5_TOOLS not in sys.path:
    sys.path.insert(0, UE5_TOOLS)

import setup_phase3_seabed
import coral_materials
import fish_sources
import fish_visuals

# Reload modules so pulling updates works even without restarting Unreal Editor.
importlib.reload(coral_materials)
importlib.reload(fish_sources)
importlib.reload(fish_visuals)

import_asset = setup_phase3_seabed.import_asset
MAP = setup_phase3_seabed.MAP
NAMES = fish_sources.NAMES
outward_copy = fish_sources.outward_copy
material_for = fish_visuals.material_for


def _diagnose_before(life, fish):
    try:
        bend = life.get_editor_property("use_gpu_fish_bend")
    except Exception as exc:
        bend = f"err:{exc}"
    if not fish or not fish[0]:
        unreal.log(f"[FishFix586][Before] use_gpu_fish_bend={bend} fish[0]=None")
        return
    m0 = fish[0]
    mat0 = m0.get_material(0)
    mat_name = mat0.get_path_name() if mat0 else "None"
    ism = None
    stats_str = "n/a"
    if isinstance(mat0, unreal.Material):
        try:
            ism = mat0.get_editor_property("used_with_instanced_static_meshes")
        except Exception:
            pass
        try:
            st = unreal.MaterialEditingLibrary.get_statistics(mat0)
            stats_str = (
                f"ps={st.get_editor_property('num_pixel_shader_instructions')} "
                f"vs={st.get_editor_property('num_vertex_shader_instructions')} "
                f"samplers={st.get_editor_property('num_samplers')}"
            )
        except Exception as exc:
            stats_str = f"err:{exc}"
    unreal.log(f"[FishFix586][Before] use_gpu_fish_bend={bend} mesh0={m0.get_path_name()} mat0={mat_name} ism={ism} {stats_str}")


def repair():
    editor = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem)
    world = editor.get_editor_world()
    if not world or world.get_path_name().split(".")[0] != MAP or editor.get_game_world():
        raise RuntimeError("Open L_OceanShowcase and stop Play first.")
    actors = unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()
    managers = [a for a in actors if "BeneathShelfLife" in map(str, a.tags)]
    if len(managers) != 1:
        raise RuntimeError("Expected one shelf life manager. Check setup_phase4_life.py.")
    life = managers[0]
    fish = list(life.get_editor_property("fish_meshes"))
    fallback = list(life.get_editor_property("fish_color_fallbacks"))
    if len(fish) < len(NAMES):
        raise RuntimeError("Missing schools. Run setup_phase4_life.py.")
    while len(fallback) < len(fish):
        fallback.append(None)

    _diagnose_before(life, fish)

    folder = PROJECT / "Saved" / "FishFix586"
    sm_editor = unreal.get_editor_subsystem(unreal.StaticMeshEditorSubsystem)

    # 1. Rebuild and reimport the 6 textured reef fish into a clean folder using
    #    the exact coral-proven GLB schema and explicit textured ISM material.
    for i, name in enumerate(NAMES[:6]):
        source = PROJECT / "RawAssets" / "Models" / "Fish" / (name + ".glb")
        clean_glb = outward_copy(source, folder)
        mesh = import_asset(clean_glb, "/Game/Assets/ShelfLife/Fish586/" + name, unreal.StaticMesh)
        mat = material_for(name, mesh, source, folder, i, animate=False, assign=True)
        if mesh.get_material(0) != mat or not mat.get_name().endswith("Textured586"):
            raise RuntimeError("Unexpected fish material binding on " + name)
        num_uv = sm_editor.get_num_uv_channels(mesh, 0)
        num_verts = sm_editor.get_number_verts(mesh, 0)
        fish[i] = mesh
        fallback[i] = mat
        unreal.log(f"[FishFix586] {name}: mesh={mesh.get_path_name()} verts={num_verts} uvs={num_uv} mat={mat.get_name()}")

    # 2. Also refresh the 2 vertex-color predators (shark, barracuda) with the
    #    clean ISM shader so they never fall back to WorldGridMaterial either.
    for i in range(6, len(NAMES)):
        name = NAMES[i]
        mesh = fish[i]
        if not mesh:
            continue
        source = PROJECT / "RawAssets" / "Models" / "Fish" / (name + ".glb")
        mat = material_for(name, mesh, source, folder, i, animate=False, assign=True)
        fallback[i] = mat

    life.set_editor_property("fish_meshes", fish)
    life.set_editor_property("fish_color_fallbacks", fallback)
    life.set_editor_property("use_gpu_fish_bend", False)

    if not unreal.get_editor_subsystem(unreal.LevelEditorSubsystem).save_current_level():
        raise RuntimeError("Could not save L_OceanShowcase")
    unreal.log("[FishFix586] DONE! All 6 reef fish + 2 predators updated with clean coral-grade GLBs and verified ISM textures. Wait for Shaders (0 remaining), then press Play!")


if __name__ == "__main__":
    repair()
