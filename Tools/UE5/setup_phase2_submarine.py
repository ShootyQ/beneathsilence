r"""
Beneath the Silence — UE 5.9 Phase 2 Cockpit 07 v2 Importer
===========================================================
Run inside Unreal Engine 5.9 Editor via Tools -> Execute Python Script...
and select:
    C:\GameDev\BeneathGameUnreal\Tools\UE5\setup_phase2_submarine.py

What this script imports automatically:
  1. RawAssets/Models/Cockpit/cockpit_v2/pressure_cabin.glb -> /Game/Assets/CockpitV2/Cabin
  2. RawAssets/Models/Cockpit/cockpit_v2/edge_wear.glb      -> /Game/Assets/CockpitV2/EdgeWear
  3. RawAssets/Models/Cockpit/cockpit_v2/helm.glb           -> /Game/Assets/CockpitV2/Helm
  4. RawAssets/Audio/Cockpit/*.wav                          -> /Game/Assets/Audio/Cockpit
     (sets looping = True on sub_ambience.wav)
"""

import os
import unreal


PROJECT_DIR = unreal.Paths.convert_relative_path_to_full(unreal.Paths.project_dir())


def log(msg: str) -> None:
    unreal.log(f"[BeneathPhase2] {msg}")


def warn(msg: str) -> None:
    unreal.log_warning(f"[BeneathPhase2] {msg}")


def import_file(rel_source_path: str, dest_content_path: str) -> list:
    full_path = os.path.normpath(os.path.join(PROJECT_DIR, rel_source_path))
    if not os.path.isfile(full_path):
        warn(f"Missing raw asset: {full_path}")
        return []

    task = unreal.AssetImportTask()
    task.filename = full_path
    task.destination_path = dest_content_path
    task.automated = True
    task.replace_existing = True
    task.save = True

    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    asset_tools.import_asset_tasks([task])

    imported = list(task.imported_object_paths) if task.imported_object_paths else []
    log(f"Imported {rel_source_path} -> {dest_content_path} ({len(imported)} asset(s))")
    return imported


def count_static_meshes(folder: str) -> int:
    paths = unreal.EditorAssetLibrary.list_assets(folder, recursive=True, include_folder=False)
    count = 0
    for p in paths:
        asset = unreal.EditorAssetLibrary.load_asset(p)
        if isinstance(asset, unreal.StaticMesh):
            count += 1
    return count


def setup_submarine_assets():
    log("=== Importing Cockpit 07 v2 Submarine Assets (UE 5.9) ===")

    import_file("RawAssets/Models/Cockpit/cockpit_v2/pressure_cabin.glb", "/Game/Assets/CockpitV2/Cabin")
    import_file("RawAssets/Models/Cockpit/cockpit_v2/edge_wear.glb", "/Game/Assets/CockpitV2/EdgeWear")
    import_file("RawAssets/Models/Cockpit/cockpit_v2/helm.glb", "/Game/Assets/CockpitV2/Helm")

    audio_files = [
        "RawAssets/Audio/Cockpit/water_splash.wav",
        "RawAssets/Audio/Cockpit/sub_ambience.wav",
        "RawAssets/Audio/Cockpit/sonar_ping.wav",
        "RawAssets/Audio/Cockpit/switch_click.wav",
        "RawAssets/Audio/Cockpit/button_press.wav",
        "RawAssets/Audio/Cockpit/knob_tick.wav",
        "RawAssets/Audio/Cockpit/alarm_beep.wav",
        "RawAssets/Audio/Cockpit/camera_snap.wav",
    ]
    for wav in audio_files:
        import_file(wav, "/Game/Assets/Audio/Cockpit")

    # Ensure cabin ambience loops seamlessly
    amb_paths = unreal.EditorAssetLibrary.list_assets("/Game/Assets/Audio/Cockpit", recursive=True, include_folder=False)
    for p in amb_paths:
        if "sub_ambience" in p.lower():
            snd = unreal.EditorAssetLibrary.load_asset(p)
            if isinstance(snd, unreal.SoundBase):
                try:
                    snd.set_editor_property("looping", True)
                    unreal.EditorAssetLibrary.save_loaded_asset(snd)
                    log(f"Enabled looping on {p}")
                except Exception:
                    pass

    cabin_meshes = count_static_meshes("/Game/Assets/CockpitV2/Cabin")
    edge_meshes = count_static_meshes("/Game/Assets/CockpitV2/EdgeWear")
    helm_meshes = count_static_meshes("/Game/Assets/CockpitV2/Helm")

    summary = (
        f"Cockpit 07 v2 Submarine Assets Ready!\n\n"
        f"Pressure Cabin meshes: {cabin_meshes}\n"
        f"Edge Wear meshes: {edge_meshes}\n"
        f"Helm Yoke meshes: {helm_meshes}\n"
        f"Cockpit Audio WAVs imported to /Game/Assets/Audio/Cockpit\n\n"
        f"Press Alt + P (Play), then click LAUNCH COCKPIT 07 SUB [F9]!"
    )
    log(summary.replace("\n", " | "))
    try:
        unreal.EditorDialog.show_message("Beneath the Silence — Cockpit 07 v2 Ready", summary, unreal.AppMsgType.OK)
    except Exception:
        pass


if __name__ == "__main__":
    setup_submarine_assets()
